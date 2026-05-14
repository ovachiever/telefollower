# Architecture

TeleFollower has three runtime layers: capture and transcription, script structure and alignment, and rendering.

## Capture And Transcription

`AudioCaptureEngine` reads the default macOS input with `AVAudioEngine`. It does not request exclusive device access. The input stream is mixed to mono, gated with conservative VAD, downsampled to 16 kHz, converted to signed PCM16, and sent to Deepgram.

`DeepgramStreamingClient` owns the WebSocket connection to `wss://api.deepgram.com/v1/listen`. It configures Nova-3 with `linear16`, `sample_rate=16000`, interim results, VAD events, utterance end events, and script-derived `keyterm` parameters. It parses Deepgram word timestamps, finality flags, and word confidence into `TranscriptionEvent`.

The client sends keepalive control messages and reconnects after transient failures. Missing credentials are a blocked runtime state, not a fallback path.

## Script Structure

`ScriptProcessor` keys preprocessing by SHA-256 of the script body. Cached structural scripts are stored under Application Support.

The app's default loading path uses `HeuristicScriptAnnotator` for fast local sentence ranges, parenthetical groups, repeated-marker groups, anchors, and keyterms. `ScriptProcessor` caches the resulting structural script by content hash.

`OpenAIClient` is available for cloud-backed structured annotation and can request JSON describing:

- sentence ranges
- structural groups
- group items
- marker tokens
- distinguishing content tokens
- optional parentheticals
- anchors and keyterms

Sentence embeddings can be computed with the configured embedding model and attached to each structural sentence. Semantic recovery only runs when those sentence embeddings exist.

## Alignment

`AlignmentEngine` tracks a `StructuralCursor`, not a raw word pointer. The cursor records the current block, active group, active group item, offset, committed word index, and provisional word index.

The state machine includes:

- `TRACKING`
- `GROUP_INTERIOR`
- `PARKED`
- `SEARCHING`
- `JUMPING`
- `RECOVERING`

Lexical matching uses a Needleman-Wunsch style dynamic-programming score over the immediate forward region. Exact matches, stems, and phonetic approximations are weighted by Deepgram confidence. Transcript insertions are cheap because off-script speech is expected; script deletions are allowed but more expensive.

When local tracking fails, the engine parks immediately and keeps looking for a phrase-level match ahead of the cursor. This lets the cursor resume after off-script speech or skipped script without a manual mode.

Group movement is gated by structural rules. Repeated markers such as `through` do not advance the cursor unless the item's distinguishing content is present. Exiting a group requires content from the suffix after the group.

Semantic matching is available when sentence embeddings exist and a phrase-length live transcript window has an embedding. Semantic jumps require score and margin thresholds before the cursor relocates. Recovery requires confirming lexical evidence before normal tracking resumes.

## Rendering

`ScriptTextView` wraps AppKit `NSTextView` for attributed per-word styling. Committed words receive solid highlighting and dimmed text. Provisional words receive a lighter highlight. Optional group text is visually subdued until spoken.

Auto-scroll keeps the current word near the upper third of the visible region. Clicking a word manually relocates the cursor.

## Persistence

Runtime settings, recent scripts, and cached preprocessing artifacts are stored under:

```text
~/Library/Application Support/TeleFollower/
```

Credentials are read from the private Application Support credentials file first, then environment variables. The app does not read from macOS Keychain.
