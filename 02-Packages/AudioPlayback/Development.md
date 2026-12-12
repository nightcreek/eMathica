# AudioPlayback Development

## 2026-11-06 — Revalidate transport and App integration

- `swift test` passed for AudioPlayback (**6**), AudioCreation (**39**), AudioFeature (**47**), Notebook (**86**), and Document (**13**) tests on macOS arm64.
- The macOS App and test targets passed `xcodebuild build-for-testing` with isolated DerivedData at `/tmp/eMathica-notebook-archive-v2-20261106`; App XCTest execution was not part of this checkpoint. The AVAudioPlayer fixture verifies command acceptance only; audible output, route changes, interruptions, and physical-device behavior remain unverified.

## 2026-11-06 — Add single-asset playback control

- Added a platform-independent WAVE `PlaybackAsset`, controller state/control surface, fakeable engine contract, coalesced observation stream, and AVAudioPlayer-backed macOS/iOS adapter.
- Supports prepare, play, pause/resume, seek, stop, whole-asset repeat and state snapshots. It does not promise audible confirmation, seamless replacement, interruption policy, or audio-session ownership.

### Verification

- `swift test --package-path 02-Packages/AudioPlayback`: **3 Swift Testing cases passed** using a fake engine for transport transitions, invalid requests/observation, and failed-prepare preservation.
- macOS arm64 compile succeeded through package tests. Real hardware, iOS session behavior, route changes and interruptions remain unverified.

## 2026-11-06 — Preserve completed position when restart is rejected

- `play(loop:)` previously sought a completed asset to zero before validating a repeat count or confirming that the platform engine accepted playback. Invalid or rejected restart calls could therefore mutate the observable transport position while throwing.
- Loop policy is now validated before transport mutation. For a completed asset, a failed engine start restores the completed position; successful restart behavior is unchanged.
- Added fake-engine regression cases for invalid repeat count and rejected engine start after completion. `swift test --package-path 02-Packages/AudioPlayback`: **5 Swift Testing cases passed**. This does not add device evidence or change interruption/ownership behavior.

## 2026-11-06 — Verify playback observation transitions

- Strengthened the public observation-stream test to consume and assert `idle`, `prepared`, `playing`, `paused`, seek-position, and `stopped` snapshots in order. This confirms the transitions emitted by explicit controller calls; it does not verify platform callback completion, route, interruption, or device playback.
- `swift test --package-path 02-Packages/AudioPlayback`: **5 Swift Testing cases passed**.
- `swift build --package-path 02-Packages/AudioPlayback --triple arm64-apple-ios18.0-simulator` compiled successfully. This is an iOS Simulator target build, not execution of tests in the simulator.

## 2026-11-06 — Exercise the default AVAudioPlayer command path

- Added a macOS package test that builds a short digital-silence PCM16 WAVE fixture, prepares it with the default `AudioPlaybackController`, and verifies accepted start, pause, and stop transitions. The fixture is silent so the test does not intentionally emit audible content.
- `swift test --package-path 02-Packages/AudioPlayback`: **6 tests passed**, including this platform-adapter path and the existing fake-engine state/error tests.
- This establishes AVAudioPlayer adapter command acceptance in the macOS test environment. It does not establish audible output, physical-device routing, interruptions, or iOS runtime behavior.
