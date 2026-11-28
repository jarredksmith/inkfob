#!/usr/bin/env python3
"""Builds src/words.h: the 8000 most used English words, most frequent first,
one per line, for the pager's four-group predictive typing.

Needs `pip install wordfreq`. The word data comes from the wordfreq project
(https://github.com/rspeer/wordfreq), which shares it under CC BY-SA 4.0;
check that licence before shipping this list in a product.
"""
import re
from wordfreq import top_n_list

BLOCK = set(open(__file__.replace("build_words.py", "words_block.txt")).read().split())
words = [w for w in top_n_list("en", 12000)
         if re.fullmatch(r"[a-z]+('[a-z]+)?", w) and len(w) <= 12 and w not in BLOCK
         and not (len(w) == 1 and w not in "ai")][:8000]
out = ["// Common English words, most used first, for the pager's predictive typing.",
       "// Built by tools/build_words.py from the wordfreq project's English list",
       "// (https://github.com/rspeer/wordfreq; its data is under CC BY-SA 4.0).",
       "#pragma once", "static const char WORD_LIST[] ="]
line = '    "'
for w in words:
    piece = w + "\\n"
    if len(line) + len(piece) > 110:
        out.append(line + '"')
        line = '    "'
    line += piece
out.append(line + '";')
open(__file__.replace("tools/build_words.py", "src/words.h"), "w").write("\n".join(out) + "\n")
print(len(words), "words")
