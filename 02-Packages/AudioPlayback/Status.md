# AudioPlayback Status

状态：**DRAFT / macOS/iOS 单制品 WAVE 播放控制首片已实现并由 fake engine 测试；真实设备、路由、中断和跨平台状态证据未取得。**

## Current Stage

- `PlaybackAsset(data:)` 接受受限 RIFF/WAVE；`AudioPlaybackController` 提供 prepare/play/pause/seek/stop、整制品循环、snapshot 与 AsyncStream observation。
- 一个 controller 同时持有一个制品；不同制品在当前传输未停止时返回 busy。LoopRegion 由 AudioCreation 预裁制品后使用。
- macOS/iOS 使用 AVAudioPlayer adapter；iOS audio-session 策略仍由宿主负责。
- 本包当前 6 项 fake-engine Swift Testing 通过；观察测试逐项读取 idle/prepared/playing/paused/seek/stopped 转换，回归项覆盖完成后非法 loop 请求及引擎拒绝重启时保留原播放位置；不等价于实际可听输出。
- App integration test also passes a real Float32 WAVE from `WaveFileEncoder` through the default AVAudioPlayer adapter's prepare path and checks asset identity, duration, and prepared position without issuing play. This verifies macOS decode/prepare only; it does not verify speaker output or iOS runtime behavior.
- Shared controller and AVFoundation adapter compile for `arm64-apple-ios18.0-simulator`; the SwiftPM test suite has not been executed on that simulator target in this validation pass.

## Completed

- Bounded WAV input decoding and typed playback asset metadata.
- Single loaded asset control, state snapshots and bounded/coalesced progress observation.
- Fakeable engine boundary and failure-preserving prepare behavior.

## Developing

- Device route/interruption evidence, platform state callbacks, seamless asset replacement and concurrent preparation are not implemented.
- Host-level ownership permits, stop barriers and Document-bound audition target qualification are not connected.
- Platform callbacks, route/interruption handling, resource leases and cross-platform device evidence remain unimplemented.

## Blocked

- No package test blocker. Real device/audio route validation was not available in the package test scope.

## Next

- Validate on actual macOS/iOS device/session when host integration is approved and available.
- Keep mixing/synthesis in AudioCreation and session arbitration in host/AudioFeature; do not add UI or math to this package.
