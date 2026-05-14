# TeleFollower

TeleFollower is a native macOS app for script delivery. It displays a script, listens to the speaker, and advances a highlighted cursor only when the aligner has structural, lexical, or semantic evidence that the speaker has moved through the script.

The app is designed for recording workflows where another application may also be using the microphone. It reads from the shared macOS input path, streams 16 kHz mono PCM16 audio to Deepgram Nova-3, and keeps presentation mode free of debug UI.

## Current Status

TeleFollower currently includes:

- Native macOS SwiftUI shell with AppKit `NSTextView` rendering for per-word highlighting.
- Script loading, recent-script persistence, manual cursor relocation, presentation mode, and global hotkeys.
- Local microphone capture with conservative VAD and downsampling to 16 kHz PCM16.
- Deepgram Nova-3 WebSocket transcription client with interim/final transcript handling, keepalive, reconnect, and keyterm prompting.
- Local deterministic script preprocessing with content-hash cache under Application Support.
- Group-aware alignment engine with explicit `TRACKING`, `GROUP_INTERIOR`, `PARKED`, `SEARCHING`, `JUMPING`, and `RECOVERING` states.
- Automatic off-script hold and ahead-of-cursor lexical recovery when the speaker returns after skipped script.
- XCTest coverage for the critical alignment and markdown-import rules.

Live listening requires a valid Deepgram key and microphone permission. Without Deepgram credentials, live listening does not start. OpenAI credentials are optional for cloud-backed paths that use embeddings.

## Requirements

- macOS 14 or newer
- Xcode 26 or newer
- XcodeGen
- Deepgram API key
- OpenAI API key, optional

Install XcodeGen with Homebrew if needed:

```sh
brew install xcodegen
```

## Build

The checked-in project source is `Project.yml`. The Xcode project is generated and intentionally ignored.

```sh
xcodegen generate
xcodebuild -project TeleFollower.xcodeproj -scheme TeleFollower -destination 'platform=macOS' build
```

## Test

```sh
xcodegen generate
xcodebuild -project TeleFollower.xcodeproj -scheme TeleFollower -destination 'platform=macOS' test
```

## Run

Enter credentials in the app settings window. They are stored locally at `~/Library/Application Support/TeleFollower/Credentials.json` with user-only file permissions, which avoids repeated Keychain prompts in debug builds. Deepgram is required for listening; OpenAI is optional.

Environment variables are also supported before launching from a terminal:

```sh
export DEEPGRAM_API_KEY='...'
export OPENAI_API_KEY='...'
xcodegen generate
xcodebuild -project TeleFollower.xcodeproj -scheme TeleFollower -destination 'platform=macOS' build
open ~/Library/Developer/Xcode/DerivedData/TeleFollower-*/Build/Products/Debug/TeleFollower.app
```

For environment variables to be inherited reliably, launch the app binary directly from the same shell:

```sh
~/Library/Developer/Xcode/DerivedData/TeleFollower-*/Build/Products/Debug/TeleFollower.app/Contents/MacOS/TeleFollower
```

## Documentation

- [Architecture](docs/ARCHITECTURE.md)
- [Engineering Notes](docs/ENGINEERING.md)
- [Runtime Configuration](docs/RUNTIME.md)

## Repository Hygiene

Generated and local-only material belongs under `.dev/` or is ignored by `.gitignore`. Do not commit API keys, `.env` files, Xcode derived data, or generated Xcode projects.

## License

No license has been declared.
