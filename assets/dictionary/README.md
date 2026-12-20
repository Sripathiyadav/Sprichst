# German word list

`de_words.txt.gz` lists about 478,000 German word forms, one per line, sorted
by their lowercase form. The coach uses it on the phone to check spelling and
capital letters (`lib/domain/learning/german_spelling.dart`).

Source: the German entries of English Wiktionary (https://en.wiktionary.org),
as extracted by kaikki.org (https://kaikki.org/dictionary/German/). Wiktionary
text is licensed under the Creative Commons Attribution-ShareAlike 4.0 licence
(https://creativecommons.org/licenses/by-sa/4.0/) and the GNU Free
Documentation License. This word list is a derived work and is shared under
CC BY-SA 4.0.

Rebuild it with:

    python3 -I scripts/build_german_words.py kaikki.org-dictionary-German.jsonl

Spellings Wiktionary marks as pre-1996 or as misspellings (muß, daß, paßt)
are left out on purpose.
