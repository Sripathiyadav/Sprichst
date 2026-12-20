"""Scores tutor chat over whole conversations, the way the app runs them.

usage: python3 finetune/chat_eval.py model.gguf transcript.txt [--judged failed.txt] [--port 8099]
       [--test finetune/chat_test_v2.jsonl]

Each learner message in finetune/chat_test.jsonl is sent with the app's chat
prompt and the conversation so far (the last 8 turns; a tutor turn is its reply
plus its follow-up question, as the app stores it). A turn passes when:

- correction: a real mistake is fixed as expected (the test may list more than
  one right fix); a correct sentence is left as it is;
- shape: the reply is a statement of 3+ words, the follow-up is one question,
  no formal "Sie";
- fresh: the follow-up does not repeat an earlier one (word overlap >= 60%);
- judged: a person reading the transcript did not list the turn in --judged
  (reply makes no sense, ignores what the learner said, wrong mood, not real
  German, asks something already answered, or the explanation is wrong).
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from build_dataset import chat_prompt, system_prompt  # noqa: E402
from evaluate import ask  # noqa: E402

TEST = Path(__file__).with_name("chat_test.jsonl")
FORMAL = re.compile(r"(?<!^)\b(Sie|Ihnen|Ihr|Ihre|Ihren)\b")


def norm(s: str) -> str:
    return re.sub(r"\s+", " ", s).strip().rstrip(".!?").strip()


def words(s: str) -> set[str]:
    return set(re.findall(r"\w+", s.lower()))


def repeats(q: str, earlier: list[str]) -> bool:
    w = words(q)
    return any(w and len(w & words(e)) / len(w | words(e)) >= 0.6 for e in earlier)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("model")
    p.add_argument("transcript")
    p.add_argument("--judged", help="file with the ids of turns a reader failed, e.g. 3.4")
    p.add_argument("--port", type=int, default=8099)
    p.add_argument("--test", default=str(TEST), help="conversations to run (default chat_test.jsonl)")
    args = p.parse_args()
    test = Path(args.test)

    srv = subprocess.Popen(
        ["llama-server", "-m", args.model, "--port", str(args.port), "-c", "2048", "-ngl", "99",
         "--jinja", "-np", "1",
         # Gemma 4 otherwise opens a thinking block under the JSON grammar and runs out of tokens.
         "--reasoning-budget", "0"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        for _ in range(120):
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{args.port}/health", timeout=1)
                break
            except Exception:
                time.sleep(1)
        lines, fails = [], {}
        for ci, line in enumerate(test.read_text().splitlines(), 1):
            convo = json.loads(line)
            level = convo["level"]
            turns, asked = [], []
            lines.append(f"\n===== {ci}: {level} =====")
            for ti, (msg, want) in enumerate(convo["turns"], 1):
                tid = f"{ci}.{ti}"
                prompt = [{"role": "system", "content": system_prompt(level, None, None, [], [])},
                          {"role": "user", "content": chat_prompt(msg, turns[-8:])}]
                why = []
                try:
                    r = json.loads(ask(args.port, prompt, "chat"))
                except Exception as e:
                    r, why = {}, [f"json {e}"]
                got = r.get("corrected", "").strip() or msg
                reply, fu = r.get("reply", "").strip(), r.get("followUp", "").strip()
                wants = want if isinstance(want, list) else [want or msg]
                if norm(got) not in {norm(w) for w in wants}:
                    why.append("correction")
                if len(reply.split()) < 3 or "?" in reply or fu.count("?") != 1 \
                        or FORMAL.search(reply) or FORMAL.search(fu):
                    why.append("shape")
                if repeats(fu, asked):
                    why.append("repeat")
                if why:
                    fails[tid] = why
                asked.append(fu)
                lines.append(f"[{tid}] L: {msg}")
                if norm(got) != norm(msg):
                    lines.append(f"       fix: {got}  ({r.get('explanation', '')})")
                lines.append(f"       T: {reply}  ||  {fu}  [{r.get('followUpTranslation', '')}]"
                             + (f"   <-- {', '.join(why)}" if why else ""))
                turns += [(True, msg), (False, " ".join(x for x in (reply, fu) if x))]
        total = sum(len(json.loads(l)["turns"]) for l in test.read_text().splitlines())
        judged = set()
        if args.judged and Path(args.judged).exists():
            judged = set(Path(args.judged).read_text().split())
            for tid in judged:
                fails.setdefault(tid, []).append("judged")
        auto = sum(1 for w in fails.values() if w != ["judged"])
        head = [f"Model: {args.model}",
                f"turns {total}   automatic fails {auto}   judged fails {len(judged)}",
                f"ACCURACY {100 * (total - len(fails)) / total:.1f}%"
                + ("" if args.judged else "   (automatic checks only; add --judged)")]
        Path(args.transcript).write_text("\n".join(head + lines) + "\n")
        print("\n".join(head))
    finally:
        srv.terminate()


if __name__ == "__main__":
    main()
