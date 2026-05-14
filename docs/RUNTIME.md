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

Optional for cloud-backed paths that use script models or sentence embeddings. Core script loading currently uses local deterministic preprocessing.

Environment variable:

```text
OPENAI_API_KEY
```

Default settings:

- preprocessing model: `gpt-5.5`
- embedding model: `text-embedding-3-small`

Without OpenAI credentials, the app still loads scripts and follows them with local preprocessing and lexical alignment.

## Credentials

Credentials entered through app settings are stored in:

```text
~/Library/Application Support/TeleFollower/Credentials.json
```

The file is written with user-only permissions so debug builds do not trigger Keychain prompts. Environment variables are still supported. Launch the app binary directly from the configured shell when using environment variables:

```sh
export DEEPGRAM_API_KEY='...'
export OPENAI_API_KEY='...'
~/Library/Developer/Xcode/DerivedData/TeleFollower-*/Build/Products/Debug/TeleFollower.app/Contents/MacOS/TeleFollower
```

The app does not read credentials from macOS Keychain.

## Permissions

macOS microphone permission is required for listening. If permission is denied, transcription does not start and the app reports the error.

## Presentation Mode

Presentation mode hides controls and leaves only the script view. Use it for recording-day operation after the script and credentials are configured.
