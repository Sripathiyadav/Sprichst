"""Real learner sentences and their teacher corrections from the MERLIN corpus.

MERLIN (Boyd et al. 2014), CC BY-SA 4.0: https://www.merlin-platform.eu/
Download merlin-text-v1.2.zip from there, unzip, and run:

    python3 finetune/merlin_pairs.py <unzipped>/merlin-text-v1.2

Writes finetune/data/merlin_train.jsonl and merlin_test.jsonl (git-ignored, the
corpus is not redistributed here). One row per sentence:
{"bad": learner sentence, "good": target hypothesis 1, "explanation": "", "level": "b1"}.
About 10% of learners go to the test file, so no learner is in both.
"""
import difflib
import json
import random
import re
import sys
from pathlib import Path

OUT = Path(__file__).with_name("data")
TOKEN = re.compile(r"\w+(?:-\w+)*|[^\w\s]")
LEVEL = {"A1": "a1", "A2": "a2", "B1": "b1", "B2": "b2", "C1": "b2"}
ARTICLES = {"der", "die", "das", "den", "dem", "des", "ein", "eine", "einen", "einem", "einer",
            "eines", "kein", "keine", "keinen", "keinem", "keiner", "mein", "meine", "meinen",
            "meinem", "meiner", "dein", "deine", "deinen", "deinem", "deiner"}
SKIP = re.compile(r"\d|@|Sehr geehrte|Liebe|Lieber|Grüß|Gruß|Hallo|Dein |Deine |Ihr |Ihre |Stadt X|"
                  r"[\"„“”«»()]")


def section(text, name):
    m = re.search(name + r":\s*\n(.*?)(?:\n-{6,}|\Z)", text, re.S)
    return m.group(1).strip() if m else None


def detok(tokens):
    s = " ".join(tokens)
    s = re.sub(r" ([.,!?;:])", r"\1", s)
    return re.sub(r"\s+", " ", s).strip()


def sentences(toks):
    out, start = [], 0
    for k, t in enumerate(toks):
        if t in ".?!":
            out.append((start, k + 1))
            start = k + 1
    return out


def explain(bad, good):
    """One English sentence naming each change. Only states what changed, never a rule."""
    a, b = TOKEN.findall(bad), TOKEN.findall(good)
    if sorted(a) == sorted(b):
        return f"Word order: {good}"
    parts = []
    for op, i1, i2, j1, j2 in difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes():
        if op == "equal":
            continue
        x, y = detok(a[i1:i2]), detok(b[j1:j2])
        if all(not t.isalnum() for t in a[i1:i2] + b[j1:j2]):
            continue  # punctuation only: the app does not mark commas
        if op == "insert":
            parts.append(f"add '{y}'")
        elif op == "delete":
            parts.append(f"leave out '{x}'")
        elif x.lower() == y.lower():
            parts.append(f"write {y} with a {'capital' if y[:1].isupper() else 'small'} letter")
        elif (i2 - i1 == 1 and j2 - j1 == 1 and difflib.SequenceMatcher(None, x, y).ratio() > 0.75
              and x.lower() not in ARTICLES and y.lower() not in ARTICLES
              and not (x.lower().startswith(y.lower()[:-1]) or y.lower().startswith(x.lower()[:-1]))):
            # shortcut: a changed ending (neuen → neue) is grammar, so it gets the plain wording below
            parts.append(f"spelling: {x} → {y}")
        else:
            parts.append(f"write '{y}', not '{x}'")
    if not parts or len(parts) > 3:
        return None
    s = "; ".join(parts)
    return s[0].upper() + s[1:] + "."


def pairs_from(path):
    text = path.read_text(encoding="utf-8", errors="replace")
    level = LEVEL.get((re.search(r"Overall CEFR rating:\s*(\w+)", text) or [None, ""])[1])
    learner, target = section(text, "Learner text"), section(text, "Target hypothesis 1")
    if not (level and learner and target):
        return []
    a, b = TOKEN.findall(learner), TOKEN.findall(target)
    ops = difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes()
    # Map target-token boundaries to learner positions; only exact (equal-block) boundaries count.
    to_learner = {}
    for op, i1, i2, j1, j2 in ops:
        if op == "equal":
            for d in range(j2 - j1 + 1):
                to_learner[j1 + d] = i1 + d
    rows = []
    for s, e in sentences(b):
        if s not in to_learner or e not in to_learner:
            continue
        bad, good = detok(a[to_learner[s]:to_learner[e]]), detok(b[s:e])
        n = len(TOKEN.findall(good))
        if not 4 <= n <= 20 or SKIP.search(bad) or SKIP.search(good) or not bad[:1].isalpha():
            continue
        if bad == good:
            rows.append({"bad": bad, "good": good, "explanation": "", "level": level})
            continue
        sim = difflib.SequenceMatcher(None, bad.split(), good.split()).ratio()
        why = explain(bad, good)
        if why and sim >= 0.6:  # skip rewrites: the app fixes mistakes, it does not restyle
            rows.append({"bad": bad, "good": good, "explanation": why, "level": level})
    return rows


def main():
    root = Path(sys.argv[1]) / "meta_ltext_THs" / "german"
    files = sorted(root.glob("*.txt"))
    rng = random.Random(7)
    rng.shuffle(files)
    n_test = len(files) // 10
    OUT.mkdir(exist_ok=True)
    for name, chunk in (("test", files[:n_test]), ("train", files[n_test:])):
        rows = [r for f in chunk for r in pairs_from(f)]
        with (OUT / f"merlin_{name}.jsonl").open("w") as fh:
            for r in rows:
                fh.write(json.dumps(r, ensure_ascii=False) + "\n")
        fixed = sum(1 for r in rows if r["explanation"])
        print(name, len(rows), "sentences,", fixed, "with a correction")


if __name__ == "__main__":
    assert explain("Ich bin für neuen Aufgaben ofen.", "Ich bin für neue Aufgaben offen.") == \
        "Write 'neue', not 'neuen'; spelling: ofen → offen."
    assert explain("Ich habe ein Hund.", "Ich habe einen Hund.") == "Write 'einen', not 'ein'."
    assert explain("Ich freue mich schon euch zu sehen.", "Ich freue mich schon, euch zu sehen.") is None
    main()
