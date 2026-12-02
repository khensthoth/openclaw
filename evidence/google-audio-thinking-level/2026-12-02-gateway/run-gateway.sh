#!/usr/bin/env bash
# Gateway proof for openclaw/openclaw#205949.
# Starts an isolated source-built Gateway (own config, own empty state, loopback
# port 18799), sends one voice note through chat.send as an attachment, waits for
# the agent turn, and saves the Gemini request capture plus the chat history.
#
#   PROOF_MODE=stub ./run-gateway.sh   transcription request is captured and answered
#                                     locally; no Gemini key needed (agent turn fails)
#   PROOF_MODE=live ./run-gateway.sh   real Gemini calls; needs GEMINI_API_KEY in env
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="${OPENCLAW_REPO:-$PWD}"   # built OpenClaw source checkout; run from there
NODE="${NODE:-node}"            # Node 24.16+ (this run: 24.22.1)
MODE="${PROOF_MODE:-stub}"
PORT=18799
OUT="$HERE/$MODE"
mkdir -p "$OUT"
rm -f "$OUT"/*.jsonl "$OUT"/*.json "$OUT"/*.log
STATE="$(mktemp -d "$HERE/state/$MODE-XXXX")"

if [ "$MODE" = live ] && [ -z "${GEMINI_API_KEY:-}" ]; then
  echo "GEMINI_API_KEY is not set" >&2
  exit 1
fi

export OPENCLAW_VITEST_RUNTIME=node
export OPENCLAW_CONFIG_PATH="$HERE/openclaw.json"
export OPENCLAW_STATE_DIR="$STATE"
export OPENCLAW_GATEWAY_TOKEN="proof-$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')"
export PROOF_MODE="$MODE"
export PROOF_OUT="$OUT/gemini-requests.jsonl"
[ "$MODE" = live ] || export GEMINI_API_KEY="stub-not-a-key"

cd "$REPO"
oc() { "$NODE" scripts/run-node.mjs "$@"; }

NODE_OPTIONS="--import=file:///$(cygpath -m "$HERE/capture-gemini.mjs")" \
  "$NODE" scripts/run-node.mjs gateway run --port "$PORT" --auth token --bind loopback \
  >"$OUT/gateway.log" 2>&1 &
GW=$!
trap 'kill $GW 2>/dev/null || true; wait $GW 2>/dev/null || true' EXIT

for _ in $(seq 1 90); do
  if oc gateway call health --port "$PORT" --json >/dev/null 2>&1; then break; fi
  kill -0 $GW 2>/dev/null || { echo "gateway exited; see $OUT/gateway.log" >&2; exit 1; }
  sleep 2
done

AUDIO_B64="$(base64 -w0 "$HERE/voice-note.ogg")"
PARAMS="$(printf '{"sessionKey":"main","message":"(voice note)","idempotencyKey":"proof-%s","attachments":[{"type":"audio","mimeType":"audio/ogg","fileName":"voice-note.ogg","content":"%s"}]}' "$(date +%s)" "$AUDIO_B64")"
oc gateway call chat.send --port "$PORT" --json --timeout 60000 --params "$PARAMS" >"$OUT/chat-send.json" 2>&1

# Wait for the agent turn to finish (an assistant entry or an error appears).
for _ in $(seq 1 60); do
  sleep 3
  oc gateway call chat.history --port "$PORT" --json --params '{"sessionKey":"main"}' >"$OUT/chat-history.json" 2>/dev/null || true
  if grep -q '"role": *"assistant"' "$OUT/chat-history.json" 2>/dev/null; then break; fi
  if [ "$MODE" = stub ] && [ -s "$PROOF_OUT" ] && grep -qiE 'error|failed' "$OUT/gateway.log"; then sleep 5; break; fi
done
oc gateway call chat.history --port "$PORT" --json --params '{"sessionKey":"main"}' >"$OUT/chat-history.json" 2>/dev/null || true
echo "done: $OUT"
