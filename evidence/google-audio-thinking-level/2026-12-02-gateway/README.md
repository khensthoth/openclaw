# Gateway proof: a voice-note attachment is transcribed with `thinkingLevel: "low"`

For openclaw/openclaw#205949 (related: #181086). PR head `ffede383a` on base `a48488cc6`. This answers the open review note asking for an end-to-end run through a real Gateway with a real agent and model; the earlier proof (`../2026-11-26/`) used `openclaw infer audio transcribe`.

## What was run

A source-built Gateway from this checkout (Windows 11, Node 24.22.1), isolated from any other install:

- `openclaw gateway run --port 18799 --auth token --bind loopback`, with its own `OPENCLAW_CONFIG_PATH` (`openclaw.json` here) and a fresh empty `OPENCLAW_STATE_DIR`.
- `openclaw.json`: agent model `google/gemini-4-neon`; one `tools.media.models[]` entry `google/gemini-4-neon` with `capabilities: ["audio"]` and `providerOptions.google.thinkingLevel: "low"`.
- One `openclaw gateway call chat.send` to session `main` with message `(voice note)` and one attachment: `voice-note.ogg`, 15,634 bytes, Ogg/Opus mono 16 kHz, 11.6 s. It is synthetic Windows text-to-speech, not customer audio. The Gateway stores it as inbound media, the media pipeline transcribes it before the agent turn, and the agent answers using the transcript.
- `capture-gemini.mjs` (same wrapper as the CLI proof) records each Gemini `generateContent` body with the audio bytes replaced by their length and no headers, so the API key is not written. Agent model calls pass through untouched.

`run-gateway.sh` does all of the above (`PROOF_MODE=stub` or `live`). It uses `cygpath`, so as written it runs under Git Bash on Windows.

## Results

| Run  | Files              | Transcription call                                                                 | Agent turn                                                    |
| ---- | ------------------ | ---------------------------------------------------------------------------------- | ------------------------------------------------------------- |
| Stub | `stub/`            | Answered locally. Body has `generationConfig.thinkingConfig.thinkingLevel: "low"`. | Failed on purpose: a placeholder key, so no model call.       |
| Live | `live/`            | HTTP 200, `modelVersion: gemini-4-neon`, 3.6 s, `thoughtsTokenCount: 126`, 350 audio tokens. Transcript matches the spoken text word for word. | Replied in the same session with the order taken from the transcript (`live/agent-reply.md`). |

Live transcript: "Hi, this is Mr. Tan from Golden Hall. Please send three kilos of astragalus and two boxes of red dates on Thursday. Thanks."

The live run is one call, a contract check rather than a benchmark. The speed and cost comparison stays in the PR description.

Not covered: a channel plugin (WhatsApp, Telegram and others) delivering the attachment. `chat.send` attachments go through the same inbound media and `tools.media` runner. Video description is not wired (see the PR), and `thinkingBudget` is covered by unit tests only.
