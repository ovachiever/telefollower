# TeleFollower

TeleFollower is a native macOS app for script delivery. It displays a script, listens to the speaker, and advances a highlighted cursor only when the aligner has structural or semantic evidence that the speaker has moved through the script.

The app is designed for recording workflows where another application may also be using the microphone. It reads from the shared macOS input path, streams 16 kHz mono PCM16 audio to Deepgram Nova-3, and keeps presentation mode free of debug UI.

## Current Status

TeleFollower currently includes:

- Native macOS SwiftUI shell with AppKit `NSTextView` rendering for per-word highlighting.
- Script loading, recent-script persistence, manual cursor relocation, presentation mode, and global hotkeys.
- Local microphone capture with conservative VAD and downsampling to 16 kHz PCM16.
- Deepgram Nova-3 WebSocket transcription client with interim/final transcript handling, keepalive, reconnect, and keyterm prompting.
- OpenAI Responses preprocessing path for structured script annotation and OpenAI embeddings for sentence vectors.
- Content-hash preprocessing cache under Application Support.
- Group-aware alignment engine with explicit `TRACKING`, `GROUP_INTERIOR`, `PARKED`, `SEARCHING`, `JUMPING`, and `RECOVERING` states.
- XCTest coverage for the critical group-alignment rules.

Runtime cloud paths require valid API keys and microphone permission. Without OpenAI credentials, preprocessing falls back to deterministic local segmentation and lexical alignment with a visible degraded status. Without Deepgram credentials, live listening does not start.

## Requirements

- macOS 14 or newer
- Xcode 26 or newer
- XcodeGen
- Deepgram API key
- OpenAI API key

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

Set credentials in the environment before launching from a terminal, or enter them in the app settings window.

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
