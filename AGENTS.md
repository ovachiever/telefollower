# TeleFollower Project Guide

This repository contains a native macOS SwiftUI/AppKit application generated with XcodeGen.

## Stack

- SwiftUI application shell with AppKit `NSTextView` for per-word attributed script rendering.
- AVFoundation microphone capture, downsampled locally to 16 kHz mono PCM16.
- Deepgram Nova-3 streaming WebSocket for transcription.
- OpenAI Responses API for one-time structured preprocessing and OpenAI embeddings for sentence vectors.
- XCTest for core alignment and preprocessing behavior.

## Commands

- Generate the Xcode project: `xcodegen generate`
- Build: `xcodebuild -project TeleFollower.xcodeproj -scheme TeleFollower -destination 'platform=macOS' build`
- Test: `xcodebuild -project TeleFollower.xcodeproj -scheme TeleFollower -destination 'platform=macOS' test`

## Runtime Configuration

The app reads API keys from the macOS Keychain first, then environment variables:

- `DEEPGRAM_API_KEY`
- `OPENAI_API_KEY`

Missing keys must not crash the app. The UI should show degraded status, and cloud-backed paths should fail closed.

## Engineering Rules

- Keep the group-aware alignment model first class. Do not flatten groups into a token-only cursor.
- Do not advance the committed cursor from token coincidence alone.
- Treat network and credential errors as visible runtime state, not silent fallbacks.
- Keep `Project.yml` as the editable project source; regenerate `TeleFollower.xcodeproj` instead of hand-editing it.
