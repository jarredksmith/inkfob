# Pager firmware for the Elecrow CrowPanel 2.13" e-ink board

Shows iPhone notifications on the e-ink screen over Bluetooth (Apple ANCS).

## Flash
Write `pager-crowpanel213.bin` at address `0x0` (ESP32-S3, 8MB flash).

## Build
PlatformIO: `pio run`. The merged image is made with `esptool.py merge_bin`
(bootloader 0x0, partitions 0x8000, boot_app0 0xe000, firmware 0x10000).

## Controls
- Home (clock): rocker up or press opens notifications, rocker down opens Now Playing, MENU opens the main menu, EXIT does a clean-up refresh
- Main menu: Notifications, Library, Now Playing, Tools, Settings, Sleep now
- Two-button controls (v2.0): `btn2=1` (app Settings, or Settings > Controls) ignores the wheel. Tap MENU = up, tap EXIT = down (swapped in v2.1), double-tap either or press both = select, hold EXIT = back, hold MENU = menu.
- Text fit (v1.9): small centred lines longer than 40 characters tighten their gaps or wrap to a second line; large text steps down a size when it would run off the screen.
- Notification timeout (v1.8): a notification that pops up by itself goes away after `popup=` (until dismissed, 10 s, 30 s, 1 min, 5 min; default 30 s) and stays marked new.
- More of everything (v1.7): Custom face with a chosen fact in each corner (`corners=` setting), Today screen fed by the `J` (countdown, reminder, ticker) and `Q` (line for the day) commands, Find my phone (`B` event to the app), Pomodoro, tally, tip split, converter, Morse, Hangman, Minesweeper, and flashcard decks (files ending `.cards`, one `question | answer` per line).
- Faces and games (v1.6): six home screen faces (Settings > Home face, or the app), a photo face sent as `face.img` (250 x 122, 1 bit, 1 = black), steps line, Snake and 2048 under Tools, hold the wheel to keep scrolling.
- App link (v1.5): a private Bluetooth service (1F0B0001-8A4E-4C1B-9E2D-5B7A1C3D9F10) for the
  Inkfob iPhone app. Control characteristic ...0002 takes one command per write (first byte):
  `I` home lines (weather\nevent\nevent), `S` key=value setting, `G` get settings, `L` list files,
  `N` + size(u32 LE) + name starts a file, `F` + size(u32 LE) + md5 hex starts a firmware update,
  `D` name deletes, `C` cancels. Bytes then go to ...0004; replies arrive as notifications on ...0003:
  `A` ready, `P` + bytes received, `K` done, `X` + reason, `g`/`h` settings, `l`/`m` file list,
  `R` "please send fresh weather and calendar". Files live in LittleFS on the 1.5 MB data partition
  and show under Main menu > My files. Firmware updates use the second app slot; after one, a cable
  flash at 0x10000 may not be the slot that boots, so use the full image at 0x0 for cable recovery.
- Tools (v1.1): Timer, Stopwatch, Camera remote (sends the Volume Up media key
  over the existing HID service), My card (QR code; edit `src/personal.h`),
  Oracle, Dice, Coin flip. Settings > "Sleep screen" picks Status or My card.
  A running timer or stopwatch holds off automatic sleep.
- Sleep (v1.0): Settings > "Sleep after" (Never, 1, 5, 15, 30 min, 1 hour) puts
  the chip into deep sleep after that long with no button press. Any button
  wakes it (it restarts, about 2-3 seconds). Settings > "Asleep, check phone"
  (Off, 5, 15, 30 min, 1 hour) makes it wake by itself, reconnect, and only
  light the screen up if a notification arrived since it went to sleep.
  The power-on shortcuts (hold MENU / EXIT) are ignored on a wake from sleep.
- Notifications: rocker moves, press opens, EXIT goes home
- Message: rocker scrolls, press or EXIT goes back, MENU dismisses it on the phone
- Now Playing: press is play/pause, rocker is volume (or skip tracks after MENU), EXIT goes home
- Library: rocker moves, press opens, EXIT goes up a level
- Reader: rocker turns pages (and runs on into the next entry), press or EXIT goes back to the list, MENU goes home. The place is saved as "Continue".
- Drawings: each has a page of its own. A tall one scrolls with the rocker before the page turns. Press zooms in (header shows "+" when a larger version exists); zoomed in, the rocker scrolls, MENU moves sideways, and press or EXIT zooms back out.
- Hold MENU while powering on: switch to the other screen type
- Hold EXIT while powering on: forget the paired phone

## Library content
`data/library.bin` is built by `tools/build_library.py` and embedded in the firmware by `src/library_blob.S`.

    git clone --depth 1 https://github.com/ligi/SurvivalManual.wiki.git ligi-wiki
    git clone --depth 1 https://github.com/everyday3d/esp32-cyd-survival-wiki cyd
    python3 tools/build_library.py ligi-wiki cyd/sdcard/wiki data/library.bin
    python3 tools/check_library.py data/library.bin show "Debris Hut"

Sources: the chaptered US Army Survival Manual text (FM 3-05.70 / FM 21-76, public domain) curated by the ligi SurvivalManual project, and 118 field guides from the esp32-cyd-survival-wiki project by Everyday3D (MIT licence). All 188 drawings from both sources are included as 1-bit bitmaps in two sizes.

The build needs Pillow (`pip install pillow`). `tools/pio_depends.py` makes PlatformIO rebuild the embedded copy whenever `data/library.bin` changes.

## Updating
Flash `firmware.bin` at `0x10000` to keep settings and pairing. The merged
image at `0x0` wipes them.

## Notes
- The board ships with one of two e-ink panels (SSD1680 on V1.0 hardware, a
  different controller on V1.2). The firmware detects which at boot.
- Serial log at 115200 baud on the USB-C port.
- Power saving (v2.2, untested on hardware): built on Arduino core 3.3 through pioarduino with the core libraries rebuilt (`custom_sdkconfig` in `platformio.ini`) so power management, tickless idle and Bluetooth modem sleep are on. The chip light-sleeps between jobs, stays awake while drawing and during transfers, asks the phone for a 180-210 ms link when idle and a 15-30 ms link during transfers, and polls the buttons every 20 ms when none is down. Holding MENU at power-on, or three crashes in a row, leaves power saving off for that boot.
- Recovery: `release/recovery/` holds v2.1. Over USB, write `otadata-blank.bin` at `0xE000` and `pager-firmware-v2.1.bin` at `0x10000`.
- Reader (v2.3): files over 30 KB show an "Opening" screen with a progress bar while pages are worked out; reading goes through a 512-byte buffer; the page list is kept while the same file is reopened. `read=0/1/2` (Settings > Reading, or the app) picks wide, tall or tall-flipped pages for notes and books sent from the app (19 columns by 23 lines when tall). The place in a file is now saved as a byte offset (`o` + hash) so it survives a layout change.
- Off-grid (v2.4, untested on hardware): `exped=1` (Settings > Expedition mode, or the app) stops advertising, drops the phone, sleeps after one minute and wakes on a button only; the home screen becomes a clock. Waypoints: the app sends `W` + `lat,lon,accuracy m,age s` with every push and `M` + name to save the latest fix; the pager keeps the fix and up to eight spots in NVS (`fix`, `wpts`) and shows distance and bearing under Tools > Waypoints. Tools > Knots and lashings lists the rope chapters already in the built-in library.
- To-do list (v2.5, untested on hardware): the file `todo.list` holds one item per line (`- item` open, `x item` done; hidden from file lists). Tools > To-do list, or home face 7 ("To-do"), shows it six rows at a time; select ticks an item, which greys and strikes it and rewrites the file. The app sends the list from Files > To-do list. Ticks are not sent back to the phone.
- Menus (v2.6): main menu is Notifications, Today, To-do list, Reading >, Phone >, Tools >, Sleep now, Settings. Reading holds the survival library, My files and the knots list; Phone holds Now playing, Find my phone, Camera remote and My card; Tools is down to the timers, calculators, Morse, Waypoints and Games. EXIT returns to whichever list a screen was opened from.
- Home shortcuts (v2.7): `up=` and `down=` (0-12; Settings > Up opens / Down opens, or the app) choose what the wheel opens from the home screen: notifications, now playing, Today, to-do, timer, stopwatch, waypoints, tools, library, files, camera remote, card, find my phone. Defaults are the old behaviour (0 and 1).
- Writing (v2.8, untested on hardware): Tools > Write a note. Four-group typing: wheel up = a-f, wheel down = g-n, MENU = o-s, EXIT = t-z, one press per letter; press the wheel to pick from up to eight matching words (`src/words.h`, 8000 words by frequency, built by `tools/build_words.py`; with this split the first guess is right for about 82% of words by usage). Pressing the wheel with nothing typed opens a menu: phrases, punctuation, delete word, spell, new line, save (appends to `notes.txt`), quit. Phrases are lines with slots, `[a|b|c]`, `[mins]`, `[time]`; a file `phrases.list` replaces the built-in set. The draft is kept in NVS (`draft`) across sleep.
- LoRa radio (v2.9, untested on hardware): a Reyax RYLR998 on the 4-pin header (VDD-3V3, GND-GND, RXD-IO40, TXD-IO41, NRST open), driven over Serial1 at 115200 with AT commands. Tools > Radio messages turns it on (probes with `AT`, then MODE=0, BAND=915000000, NETWORKID=18, PARAMETER=9,7,1,12, ADDRESS from the chip id). Messages are broadcasts: `M~id~hops~name~text`, sent three times 1.8 s apart; a pager that hears a new id shows it, answers `A~id~name`, and relays it with one hop less (start 3). Write a note > Send by radio composes one. While the radio is on the pager does not deep-sleep; it light-sleeps and the radio's first byte wakes it (IO41 low-level GPIO wake), which is why sends are repeated. The inbox (last 8) is in RAM only.
- Brand-new board: `release/inkfob-full.bin` is the whole flash image (bootloader, partition table, firmware) for a board that has never run Inkfob. Write it at address `0x0` over USB, for example with https://espressif.github.io/esptool-js/ in Chrome. `pager-firmware.bin` is the app alone, for updates from the phone.
- Radio and writing flow (v2.13): Radio is the first main-menu item (rows: Send a ping, Write a message, Inbox, Radio on/off, last-sent status, plus a counter line `sent/ok/heard/junk`). While the radio is on the chip holds its awake lock (no light sleep). The writing tool opens on its menu: Type words, Phrases, Send by radio, punctuation, delete word, spell, new line, save, clear; EXIT there leaves and keeps the draft, and after a phrase or with text present the cursor waits on Send.
- Radio v2 (v2.14, both pagers must run it): payloads are `M~id~hops~fromNumber~fromName~toNumber~text`, `A~id~fromNumber~fromName` and `H~fromNumber~fromName`; text is capped at 140 characters. A message is shown only by the pager it is for (or by all when `toNumber` is 0) but relayed by any. Pagers heard are kept as contacts (NVS `rcon`, up to 12) and the Radio screen's "To:" row steps through them. The sender keeps its last four messages: one for a single pager is retried on a widening schedule until seen, and anything unseen is sent again when that pager says hello (it does on radio-on), for 12 hours. The inbox is saved in `radio.list`. Phone bridge on the app link: command `T` + `number<tab>text` sends (reply event `t` + id, 0 = radio off), `U` asks for `u` + `number<tab>name<tab>on` and one `c` + `number<tab>name` per contact; the pager pushes `r` + `from<tab>name<tab>to<tab>rssi<tab>text` for each message and `s` + `id<tab>names` when one is seen.
- Radio tidy-up (v2.15, works with v2.14 pagers): replies from the module are found anywhere in a line and unprintable bytes are dropped, because stray bytes in front of `+OK` and `+RCV` were being counted as junk (and losing messages). The last junk line is shown on the Radio screen. Timing no longer collides with itself: copies go at 0, about 3.5 s and about 7.5 s; the reply goes 250 to 650 ms after hearing; a relay goes once, 1.2 to 1.8 s after hearing, and is dropped if the addressee is heard replying; a broadcast that has been answered sends only one more copy. The gap between transmissions follows the length of the last one. A card name still set to the placeholder gives the radio name `FobNNN`.
- v2.16: the radio's replies to the app (`u`, `c`, `t`) are spaced 40 ms apart and `u` is sent again after the contacts; sent back to back they reached the phone as one and the app decided the radio was off. App 0.15 no longer blocks sending on that flag.
- v2.17: the Radio screen shows the signal-to-noise figure of the last packet beside its strength (range fault-finding), and transmit power is set to the maximum (`AT+CRFOP=22`) each time the radio comes on.
- v2.18: a phone is optional. The home screen is a clock with or without one (pairing steps moved to Settings > Phone), the clock can be set by hand (Settings > Set clock), and every menu is redrawn: five larger rows, a rounded selection bar, values and counts on the right, icons on the main menu, a scroll marker, and the time in the corner.
- v2.19: the Radio section is tidied. Its main screen is six plain rows in one font (Messages, New message, Send a ping, To, Radio, Details); the signal figures and counters moved to a Details screen; and the inbox is now one conversation of speech bubbles, received on the left and sent on the right with who has seen each.
- v2.20: every list loops. Scrolling down past the last row returns to the first, and up past the first goes to the last.
- v2.21: the radio's RXD wire can go to the TXD pad of the UART connector (IO43) instead of IO40, for a board whose IO40 pad is damaged. The fob tries IO40 first, then the UART pad, and remembers which one answered. Radio > Details shows "UART pad" when that one is in use.
- v2.22: with Flip screen on, the wheel is flipped too, so rolling it toward the top of the screen still moves up.
- v2.23: the clock survives a flat battery. The last known time is saved, and after a power cut the clock carries on from there (behind by however long the fob was dead) until a phone or Set clock corrects it. The home screen says "check clock" until then.
