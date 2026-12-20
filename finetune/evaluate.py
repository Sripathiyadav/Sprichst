"""Score a tutor GGUF on the held-out test set (finetune/data/test.jsonl).

Runs the model with llama.cpp's llama-server under the same settings as the app
(JSON schema output, temperature 0.2, 320 tokens max) and reports:

- json:        answers that parse and have every required field
- false alarm: correct sentences the model changed, which is what the app shows (lower is better)
- wrong flag:  correct sentences left unchanged but flagged incorrect (the app ignores the flag)
- fixed:       mistaken sentences corrected to exactly the right sentence, per mistake kind
- translation: exact matches and chrF (character n-gram F-score, 0-100)
- chat:        corrected sentence right, reply has no question, follow-up is one question

Usage:
    python3 finetune/evaluate.py path/to/model.gguf [--limit 200] [--port 8099]
"""

from __future__ import annotations

import argparse
import json
import random
import subprocess
import sys
import time
import urllib.request
from collections import Counter, defaultdict
from pathlib import Path

TEST = Path(__file__).with_name("data") / "test.jsonl"

SCHEMAS = {
    "correction": ["correct", "corrected", "explanation", "followUp", "followUpTranslation"],
    "chat": ["corrected", "explanation", "reply", "followUp", "followUpTranslation"],
    "translation": ["translation"],
}


def schema(task):
    props = {k: {"type": "boolean" if k == "correct" else "string"} for k in SCHEMAS[task]}
    return {"type": "object", "properties": props, "required": SCHEMAS[task]}


def ask(port, messages, task):
    body = json.dumps({
        "messages": messages,
        "temperature": 0.2,
        "max_tokens": 320,
        "seed": 7,
        # Qwen3.5 / SmolLM3 think by default and spend the whole budget on it; the app needs the answer.
        "chat_template_kwargs": {"enable_thinking": False},
        "response_format": {"type": "json_schema", "json_schema": {"schema": schema(task)}},
    }).encode()
    req = urllib.request.Request(f"http://127.0.0.1:{port}/v1/chat/completions", body,
                                 {"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=120) as r:
        return json.loads(r.read())["choices"][0]["message"]["content"]


def chrf(hyp: str, ref: str, n: int = 6, beta: float = 2.0) -> float:
    def grams(s, k):
        s = s.replace(" ", "")
        return Counter(s[i:i + k] for i in range(len(s) - k + 1))
    precs, recs = [], []
    for k in range(1, n + 1):
        h, r = grams(hyp, k), grams(ref, k)
        if not h or not r:
            continue
        overlap = sum((h & r).values())
        precs.append(overlap / sum(h.values()))
        recs.append(overlap / sum(r.values()))
    if not precs:
        return 0.0
    p, r = sum(precs) / len(precs), sum(recs) / len(recs)
    return 0.0 if p + r == 0 else 100 * (1 + beta**2) * p * r / (beta**2 * p + r)


def norm(s: str) -> str:
    return " ".join(s.strip().split())


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("model")
    ap.add_argument("--limit", type=int, default=0, help="score a fixed random sample of this size")
    ap.add_argument("--port", type=int, default=8099)
    ap.add_argument("--data", type=Path, default=TEST, help="e.g. data/merlin_eval.jsonl")
    args = ap.parse_args()

    rows = [json.loads(l) for l in args.data.read_text().splitlines()]
    if args.limit:
        rows = random.Random(11).sample(rows, min(args.limit, len(rows)))

    server = subprocess.Popen(
        ["llama-server", "-m", args.model, "--port", str(args.port), "-c", "2048", "-ngl", "99",
         "--jinja", "-np", "1"],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        for _ in range(120):
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{args.port}/health", timeout=2)
                break
            except Exception:
                time.sleep(1)
        stats = defaultdict(Counter)
        chrfs = []
        misses = []
        start = time.time()
        for i, row in enumerate(rows, 1):
            task, kind = row["task"], row["kind"]
            want = json.loads(row["messages"][2]["content"])
            try:
                got = json.loads(ask(args.port, row["messages"][:2], task))
                ok = all(k in got for k in SCHEMAS[task])
            except Exception:
                got, ok = {}, False
            stats["json"]["ok" if ok else "bad"] += 1
            if not ok:
                continue
            if task == "correction":
                same = norm(got["corrected"]) == norm(want["corrected"])
                if kind == "none":
                    # The app trusts the sentence, not the flag (parseCoachReply),
                    # so only a changed sentence reaches the learner.
                    alarm = not same
                    stats["false_alarm"]["yes" if alarm else "no"] += 1
                    stats["wrong_flag"]["yes" if same and got["correct"] is False else "no"] += 1
                    if alarm:
                        misses.append((kind, want["corrected"], got["corrected"]))
                else:
                    stats[f"fixed:{kind}"]["yes" if same else "no"] += 1
                    stats["fixed:all"]["yes" if same else "no"] += 1
                    if not same:
                        misses.append((kind, want["corrected"], got["corrected"]))
            elif task == "translation":
                stats["translation_exact"]["yes" if norm(got["translation"]) == norm(want["translation"]) else "no"] += 1
                chrfs.append(chrf(got["translation"], want["translation"]))
            else:
                stats["chat_corrected"]["yes" if norm(got["corrected"]) == norm(want["corrected"]) else "no"] += 1
                good_shape = "?" not in got["reply"] and got["followUp"].strip().endswith("?") \
                    and got["followUp"].count("?") == 1
                stats["chat_shape"]["yes" if good_shape else "no"] += 1
            if i % 25 == 0:
                print(f"  {i}/{len(rows)} ({time.time() - start:.0f}s)", file=sys.stderr)
    finally:
        server.terminate()
        server.wait()

    def pct(c, key="yes"):
        total = sum(c.values())
        return f"{100 * c[key] / total:5.1f}% of {total}" if total else "   n/a"

    print(f"\nModel: {args.model}  ({len(rows)} test items)")
    print(f"json valid       {pct(stats['json'], 'ok')}")
    print(f"false alarm      {pct(stats['false_alarm'])}   (lower is better)")
    print(f"wrong flag only  {pct(stats['wrong_flag'])}   (ignored by the app)")
    for k in sorted(k for k in stats if k.startswith("fixed:")):
        print(f"{k:<16} {pct(stats[k])}")
    print(f"translation      exact {pct(stats['translation_exact'])}, chrF "
          f"{sum(chrfs) / len(chrfs):.1f}" if chrfs else "translation      n/a")
    print(f"chat corrected   {pct(stats['chat_corrected'])}")
    print(f"chat shape       {pct(stats['chat_shape'])}")
    print("\nSome misses (kind | want | got):")
    for kind, w, g in misses[:12]:
        print(f"  {kind:<8} | {w} | {g}")


if __name__ == "__main__":
    main()
