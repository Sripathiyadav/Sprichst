#!/bin/sh
# usage: tool/coach_eval/run.sh model.gguf test.jsonl transcript.txt [port]
# Starts llama-server with the app's settings (context 2048, no thinking) and
# runs the coach eval against it. Extra llama-server arguments (a LoRA, say) go
# in LLAMA_ARGS.
set -e
MODEL=$1; TEST=$2; OUT=$3; PORT=${4:-8299}
cd "$(dirname "$0")/../.."
llama-server -m "$MODEL" --port "$PORT" -c 2048 -ngl 99 --jinja -np 1 \
  --reasoning-budget 0 $LLAMA_ARGS >/dev/null 2>&1 &
SRV=$!
trap 'kill $SRV' EXIT
until curl -sf "http://127.0.0.1:$PORT/health" >/dev/null; do
  kill -0 $SRV 2>/dev/null || { echo "llama-server failed to start" >&2; exit 1; }; sleep 1
done
EVAL_PORT=$PORT EVAL_TEST="$TEST" EVAL_OUT="$OUT" EVAL_MODEL="$MODEL" \
  flutter test tool/coach_eval/coach_eval_test.dart --reporter=compact
