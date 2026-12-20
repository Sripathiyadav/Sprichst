"""Builds assets/dictionary/de_words.txt.gz, the German word list the coach's
spell check uses (lib/domain/learning/german_spelling.dart).

usage: python3 -I scripts/build_german_words.py kaikki.org-dictionary-German.jsonl

Input: the German part of English Wiktionary as extracted by kaikki.org
(https://kaikki.org/dictionary/German/), CC BY-SA 4.0 and GFDL. Every headword
and inflected form of one word becomes a line; spellings Wiktionary marks as
pre-1996 or misspellings (muß, daß, paßt) are left out so they are not taken
as correct. Lines are sorted by their lowercase form, then exactly, which is
the order the app's binary search expects.
"""
import gzip
import json
import re
import sys
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "assets/dictionary/de_words.txt.gz"
TOKEN = re.compile(r"^[A-Za-zÄÖÜäöüßéèàáâêîôûçñ'-]+$")
SKIP_FORM_TAGS = {"table-tags", "inflection-template", "class", "romanization",
                  "archaic", "obsolete", "nonstandard"}
DEPRECATED = re.compile(
    r"(obsolete|archaic|dated|former|pre-reform|misspelling|nonstandard)[^.]*(spelling|form) of"
    r"|Formerly standard spelling")


def main(src: str) -> None:
    words, dead, alive = set(), set(), set()
    with open(src, encoding="utf-8") as f:
        for line in f:
            e = json.loads(line)
            if e.get("lang_code") != "de":
                continue
            senses = e.get("senses") or [{}]
            if all(DEPRECATED.search(" ".join(s.get("glosses") or [""])) for s in senses):
                dead.add(e.get("word", ""))
                continue
            alive.add(e.get("word", ""))
            candidates = [e.get("word", "")]
            for form in e.get("forms") or []:
                if SKIP_FORM_TAGS & set(form.get("tags", [])):
                    continue
                candidates.append(form.get("form", ""))
            for c in candidates:
                for t in c.replace("(", " ").replace(")", " ").split():
                    t = t.strip(".,;:!?\"“”„")
                    if 1 < len(t) <= 40 and TOKEN.match(t) and t[0] != "-" and t[-1] != "-":
                        words.add(t)
    words -= dead - alive
    ordered = sorted(words, key=lambda w: (w.lower(), w))
    OUT.parent.mkdir(parents=True, exist_ok=True)
    with gzip.open(OUT, "wt", encoding="utf-8", compresslevel=9) as f:
        f.write("\n".join(ordered))
    print(len(ordered), "words ->", OUT)


if __name__ == "__main__":
    main(sys.argv[1])
