# Runtime Configuration

TeleFollower uses two external services.

## Deepgram

Required for live transcription.

Environment variable:

```text
DEEPGRAM_API_KEY
```

Runtime settings:

- model: `nova-3`
- language: `en-US`
- encoding: `linear16`
- sample rate: `16000`
- channels: `1`
- interim results enabled
- VAD events enabled
- script keyterms passed as Nova-3 `keyterm` query parameters

## OpenAI

Required for cloud-backed script preprocessing and sentence embeddings.

Environment variable:

```text
OPENAI_API_KEY
```

Default settings:

- preprocessing model: `gpt-4.1`
- embedding model: `text-embedding-3-small`

If OpenAI is unavailable, the app uses local deterministic segmentation and reports degraded mode in the status area.

## Credentials

Credentials can be entered through app settings or supplied by environment variables. Launch the app binary directly from the configured shell when using environment variables:

```sh
export DEEPGRAM_API_KEY='...'
export OPENAI_API_KEY='...'
~/Library/Developer/Xcode/DerivedData/TeleFollower-*/Build/Products/Debug/TeleFollower.app/Contents/MacOS/TeleFollower
```

## Permissions

macOS microphone permission is required for listening. If permission is denied, transcription does not start and the app reports the error.

## Presentation Mode

Presentation mode hides controls and leaves only the script view. Use it for recording-day operation after the script and credentials are configured.
