import SwiftUI
import UIKit
import UserNotifications

/// Messages sent between pagers over their LoRa radios, read and written from the phone.
/// The pager does the radio work; the app is its keyboard, screen and history.
final class RadioStore: ObservableObject {
    struct Message: Identifiable, Codable, Equatable {
        var id = UUID()
        var thread: Int          // 0 = everyone, otherwise the other pager's number
        var mine: Bool
        var fromName: String
        var text: String
        var date = Date()
        var rssi: Int?
        var radioId: Int?        // the pager's id for a message this phone sent
        var status = ""          // for sent messages: "Sending", "Sent", "Seen by ..." or a failure
    }

    struct Contact: Identifiable, Codable, Equatable {
        var number: Int
        var name: String
        var nickname = ""
        var id: Int { number }
        var shown: String { !nickname.isEmpty ? nickname : (!name.isEmpty ? name : "Fob #\(number)") }
    }

    @Published var messages: [Message] = [] { didSet { save() } }
    @Published var contacts: [Contact] = [] { didSet { save() } }
    /// Contacts the user deleted. The pager keeps its own list and would hand them straight back.
    private var removed: Set<Int> = [] { didSet { save() } }
    @Published var myNumber = 0
    @Published var myName = ""
    @Published var radioOn = false
    @Published var unread: [Int: Int] = [:]
    var openThread: Int?

    private var loading = true

    init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: "radioMessages"),
           let saved = try? JSONDecoder().decode([Message].self, from: data) { messages = saved }
        if let data = defaults.data(forKey: "radioContacts"),
           let saved = try? JSONDecoder().decode([Contact].self, from: data) { contacts = saved }
        removed = Set(defaults.array(forKey: "radioRemoved") as? [Int] ?? [])
        loading = false
    }

    private func save() {
        guard !loading else { return }
        let defaults = UserDefaults.standard
        defaults.set(try? JSONEncoder().encode(Array(messages.suffix(400))), forKey: "radioMessages")
        defaults.set(try? JSONEncoder().encode(contacts), forKey: "radioContacts")
        defaults.set(Array(removed), forKey: "radioRemoved")
    }

    func name(of number: Int) -> String {
        if number == 0 { return "Everyone" }
        return contacts.first { $0.number == number }?.shown ?? "#\(number)"
    }

    func meet(number: Int, name: String, heard: Bool = false) {
        guard number != 0, number != myNumber, !name.isEmpty else { return }
        if removed.contains(number) {
            guard heard else { return }          // only a real message brings a deleted contact back
            removed.remove(number)
        }
        if let at = contacts.firstIndex(where: { $0.number == number }) {
            if contacts[at].name != name { contacts[at].name = name }
        } else {
            contacts.append(Contact(number: number, name: name))
        }
    }

    /// Add a pager by its number, or change the name an existing one is saved under.
    /// Returns nil on success, or a sentence saying what is wrong.
    @discardableResult
    func saveContact(number: Int, nickname: String) -> String? {
        let nickname = nickname.trimmingCharacters(in: .whitespaces)
        guard (1...65535).contains(number) else { return "A fob number is between 1 and 65535." }
        guard number != myNumber else { return "That is this pager's own number." }
        removed.remove(number)
        if let at = contacts.firstIndex(where: { $0.number == number }) {
            contacts[at].nickname = nickname
        } else {
            contacts.append(Contact(number: number, name: "", nickname: nickname))
        }
        return nil
    }

    func delete(_ number: Int) {
        contacts.removeAll { $0.number == number }
        removed.insert(number)
    }

    func thread(_ number: Int) -> [Message] { messages.filter { $0.thread == number } }

    // "from<tab>name<tab>to<tab>rssi<tab>text"
    func received(_ body: String) {
        let parts = body.split(separator: "\t", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 5, let from = Int(parts[0]), let to = Int(parts[2]) else { return }
        radioOn = true
        meet(number: from, name: parts[1], heard: true)
        let thread = to == 0 ? 0 : from
        messages.append(Message(thread: thread, mine: false, fromName: name(of: from), text: parts[4], rssi: Int(parts[3])))
        if openThread != thread || UIApplication.shared.applicationState != .active {
            unread[thread, default: 0] += 1
            let content = UNMutableNotificationContent()
            content.title = to == 0 ? "\(name(of: from)) to everyone" : name(of: from)
            content.body = parts[4]
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    /// The pager's answer to a send: its id for the message, or 0 if the radio is off.
    func sendAnswered(_ body: String) {
        guard let at = messages.lastIndex(where: { $0.mine && $0.status == "Sending" }) else { return }
        let id = Int(body) ?? 0
        messages[at].radioId = id == 0 ? nil : id
        messages[at].status = id == 0 ? "Not sent: the pager's radio is off" : "Sent"
        if id != 0 { radioOn = true }
    }

    // "id<tab>names"
    func seen(_ body: String) {
        let parts = body.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, let id = Int(parts[0]),
              let at = messages.lastIndex(where: { $0.mine && $0.radioId == id }) else { return }
        messages[at].status = "Seen by \(parts[1])"
    }

    // "number<tab>name<tab>on"
    func aboutMe(_ body: String) {
        let parts = body.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 3 else { return }
        myNumber = Int(parts[0]) ?? 0
        myName = parts[1]
        radioOn = parts[2] == "1"
    }

    // "number<tab>name"
    func contact(_ body: String) {
        let parts = body.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, let number = Int(parts[0]) else { return }
        meet(number: number, name: parts[1])
    }

    func failPending() {
        for at in messages.indices where messages[at].mine && messages[at].status == "Sending" {
            messages[at].status = "Not sent: no answer from the pager"
        }
    }
}

struct RadioView: View {
    @EnvironmentObject var link: PagerLink
    @EnvironmentObject var radio: RadioStore
    @State private var editing: ContactDraft?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if !link.isReady {
                        Text("Connect the pager to send and receive.").foregroundStyle(.secondary)
                    } else if !radio.radioOn {
                        Text("The pager's radio is off or not fitted. Turn it on from the pager: Menu > Radio > Radio: Off.")
                            .font(.callout)
                    } else {
                        LabeledContent("This pager", value: "\(radio.myName)  #\(radio.myNumber)")
                    }
                }
                Section("Conversations") {
                    row(number: 0, title: "Everyone", detail: "All pagers in range")
                    ForEach(radio.contacts) { contact in
                        row(number: contact.number, title: contact.shown, detail: "#\(contact.number)")
                            .swipeActions {
                                Button("Delete", role: .destructive) { radio.delete(contact.number) }
                                Button("Edit") {
                                    editing = ContactDraft(number: String(contact.number), nickname: contact.nickname,
                                                           heardAs: contact.name, isNew: false)
                                }.tint(.blue)
                            }
                    }
                    Button {
                        editing = ContactDraft(number: "", nickname: "", heardAs: "", isNew: true)
                    } label: {
                        Label("Add a contact", systemImage: "person.badge.plus")
                    }
                }
                Section {
                    EmptyView()
                } footer: {
                    Text("Other pagers appear here once this one has heard them, or add one yourself by its fob number, shown as \"My number\" on that fob's Radio screen. Names you give are saved on this phone only. Messages travel pager to pager by radio, with no phone signal or internet, up to 140 characters each. A private message is only shown on the pager it is for, but it is not encrypted. If the other pager is off, your pager sends the message again when that pager comes back on, for up to 12 hours.")
                }
            }
            .navigationTitle("Radio")
            .onAppear {
                link.requestRadio()
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            }
            .onChange(of: link.state) { _, _ in link.requestRadio() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editing = ContactDraft(number: "", nickname: "", heardAs: "", isNew: true)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add a contact")
                }
            }
            .sheet(item: $editing) { draft in
                ContactEditor(draft: draft)
            }
        }
    }

    private func row(number: Int, title: String, detail: String) -> some View {
        NavigationLink {
            RadioChat(number: number)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(radio.thread(number).last?.text ?? detail)
                        .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if let count = radio.unread[number], count > 0 {
                    Text("\(count)").font(.footnote.bold()).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(.tint))
                }
            }
        }
    }
}

struct ContactDraft: Identifiable {
    let id = UUID()
    var number: String
    var nickname: String
    var heardAs: String
    var isNew: Bool
}

/// Add a pager by number, or change the name one is saved under.
struct ContactEditor: View {
    @EnvironmentObject var radio: RadioStore
    @Environment(\.dismiss) private var dismiss
    @State var draft: ContactDraft
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name or nickname", text: $draft.nickname)
                        .textInputAutocapitalization(.words)
                    if draft.isNew {
                        TextField("Fob number", text: $draft.number)
                            .keyboardType(.numberPad)
                    } else {
                        LabeledContent("Fob number", value: "#\(draft.number)")
                        if !draft.heardAs.isEmpty {
                            LabeledContent("Calls itself", value: draft.heardAs)
                        }
                    }
                } footer: {
                    if let problem {
                        Text(problem).foregroundStyle(.red)
                    } else if draft.isNew {
                        Text("The number is shown as \"My number\" at the bottom of that fob's Radio screen.")
                    } else {
                        Text("Leave the name empty to go back to what the fob calls itself.")
                    }
                }
            }
            .navigationTitle(draft.isNew ? "New contact" : "Edit contact")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let number = Int(draft.number.trimmingCharacters(in: .whitespaces)) else {
                            problem = "Enter the fob's number."
                            return
                        }
                        if draft.isNew && draft.nickname.trimmingCharacters(in: .whitespaces).isEmpty {
                            problem = "Give the contact a name."
                            return
                        }
                        problem = radio.saveContact(number: number, nickname: draft.nickname)
                        if problem == nil { dismiss() }
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct RadioChat: View {
    let number: Int
    @EnvironmentObject var link: PagerLink
    @EnvironmentObject var radio: RadioStore
    @State private var draft = ""

    private var canSend: Bool {
        link.isReady && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { scroller in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(radio.thread(number)) { message in
                            bubble(message).id(message.id)
                        }
                    }
                    .padding()
                }
                .onChange(of: radio.messages.count) { _, _ in
                    if let last = radio.thread(number).last { scroller.scrollTo(last.id, anchor: .bottom) }
                }
                .onAppear {
                    if let last = radio.thread(number).last { scroller.scrollTo(last.id, anchor: .bottom) }
                }
            }
            Divider()
            HStack(alignment: .bottom) {
                TextField("Message", text: $draft, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                    .onChange(of: draft) { _, now in if now.count > 140 { draft = String(now.prefix(140)) } }
                Button("Send") { send() }.disabled(!canSend)
            }
            .padding(10)
            if !link.isReady || !radio.radioOn {
                Text(link.isReady ? "The pager has not said its radio is on. You can still try to send." : "The pager is not connected.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.bottom, 6)
            }
        }
        .navigationTitle(radio.name(of: number))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { radio.openThread = number; radio.unread[number] = 0; link.requestRadio() }
        .onDisappear { radio.openThread = nil }
    }

    private func bubble(_ message: RadioStore.Message) -> some View {
        VStack(alignment: message.mine ? .trailing : .leading, spacing: 2) {
            if !message.mine && number == 0 {
                Text(message.fromName).font(.caption).foregroundStyle(.secondary)
            }
            Text(message.text)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 14).fill(message.mine ? Color.accentColor.opacity(0.85) : Color(.secondarySystemBackground)))
                .foregroundStyle(message.mine ? Color.white : Color.primary)
            Text(caption(message)).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: message.mine ? .trailing : .leading)
    }

    private func caption(_ message: RadioStore.Message) -> String {
        let time = message.date.formatted(date: .omitted, time: .shortened)
        if message.mine { return message.status.isEmpty ? time : "\(time)  \(message.status)" }
        if let rssi = message.rssi { return "\(time)  signal \(rssi)" }
        return time
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        radio.messages.append(RadioStore.Message(thread: number, mine: true, fromName: radio.myName,
                                                 text: PagerLink.plain(text, limit: 140), status: "Sending"))
        link.sendRadio(to: number, text: text)
        draft = ""
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { radio.failPending() }
    }
}
