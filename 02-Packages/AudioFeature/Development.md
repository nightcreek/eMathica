## 2026-11-06 — Add explicit finite-window PCM criteria

- Added `AudioPCMQualityTarget` for caller-declared sample-rate/frame-count checks and optional sample-magnitude/absolute-mean bounds. `AudioPCMQualityAssessment` reports each independently as passed, failed, unknown, or not checked; empty windows stay unknown and incomplete evidence cannot pass. Unrequested measurements are not represented as a synthetic threshold.
- Assessment delegates to `AudioCreation.PCMBuffer.levelMeasurements` and leaves samples unchanged. It does not infer playback/export acceptance or claim continuous-peak, loudness, spectral, or audible-output quality.
- `swift test --package-path 02-Packages/AudioFeature`: **37 Swift Testing cases passed** on macOS arm64.

## 2026-11-06 — Serialize preview playback with preview revocation

- Added `AudioPreviewPlaybackCoordinator`, a MainActor owner of a private `DocumentAuthoringRuntime<AudioLibrarySnapshot>` and `AudioPlaybackController`. Preview replacement, commit/cancel, undo/redo, close, and transport controls share one command boundary; replacement stops current playback before awaiting validation, pending validation blocks starts, and generation checks reject late render/start work.
- Added detached WAVE candidate encoding and source-bound playback sessions/observation. The coordinator rechecks the capture permit, then prepares and starts without another suspension. Its guarantee applies only when all authoring and playback operations use that coordinator.
- Fake-engine tests cover start, observed state, stop before suspended replacement validation, stale-handle rejection, pending-start rejection, cancel, explicit commit, undo, and redo.
- `swift test --package-path 02-Packages/AudioFeature`: **30 Swift Testing cases passed**. Real device output/routes/interruptions were not exercised.

## 2026-11-06 — Add cancellable, progress-reporting preview renders

- Added `AudioPreviewSongRenderJob` and AudioFeature-owned frame updates for a fixed accepted preview capture. Exact cache hits complete without rerender; misses forward the cancellable AudioCreation job and cache only complete PCM after revalidating the preview permit.
- Connected `AudioPreviewPlaybackCoordinator.startPreviewSongRender` to the job. It cancels the active render when another preview candidate is published or the authoring lifecycle ends, and exposes `validateCurrentness(of:)` because its Document runtime is private.
- Added coverage for streamed completion, cache reuse, explicit cancellation without partial cache insertion, replacement-driven cancellation while async validation is suspended, and stale result rejection.
- `swift test --package-path 02-Packages/AudioFeature`: **33 Swift Testing cases passed**. This does not implement target-quality acceptance, a general source/resource closure, or App-wide presentation orchestration.

# AudioFeature Development

## 2026-11-06 — Revalidate feature and host integration suites

- Current macOS SwiftPM suites passed: AudioCreation **39**, AudioFeature **47**, AudioPlayback **6**, Notebook **86**, and Document **13** tests.
- The macOS App and test targets passed `xcodebuild build-for-testing` with isolated DerivedData at `/tmp/eMathica-notebook-archive-v2-20261106`; App XCTest execution was not part of this checkpoint. Fake-engine tests do not prove audible hardware playback.
- Public API coverage, design-set validation, and `git diff --check` passed. No new iOS Simulator build or test execution was part of this checkpoint.

## 2026-11-06 — Preserve explicit DC policy for song rendering

- Added `removeDC` to AudioCreation song sync/cancellable renders and the AudioFeature render service, committed/preview wrappers, preview coordinator, and exact cache key. The existing default removes timbre DC; `false` includes it under per-note envelope/velocity/gain/master gain. This aligns song rendering with the existing direct-series DC policy while preserving default samples.
- Tests compare removed/preserved DC values across synchronous and cancellable renders, verify AudioFeature service output, and prove the cache key separates the two requests. `swift test --package-path 02-Packages/AudioFeature`: **41 Swift Testing cases passed**; AudioCreation: **34 passed**.
- PCM remains a value without embedded policy metadata; callers must retain the request/capture basis. This does not add a full render-plan receipt.

## 2026-11-06 — Allow host-owned preview playback transport

- Added an `AudioPreviewPlaybackCoordinator` initializer that accepts a host-owned `AudioPlaybackController`; the existing default and fake-engine initializers remain available. The injected controller is now stopped when the preview coordinator closes, keeping preview revocation on the same transport when the host shares it.
- Added a test that prepares the shared controller, observes its asset through the coordinator, closes the coordinator, and confirms that the same transport is stopped. `swift test --package-path 02-Packages/AudioFeature`: **42 Swift Testing cases passed**.

## 2026-11-06 — Add whole-library Audio authoring session

- Added `AudioLibraryAuthoringSession`, a typed wrapper around `DocumentAuthoringRuntime<AudioLibrarySnapshot>` for multi-field Audio library editing. Frontends construct candidate values through AudioCreation, then use one async preview validation, revocable capture, explicit commit/cancel, undo/redo, and committed-only save capture/acknowledgement flow.
- The actor owns its copied `DocumentHistory` workflow; callers read the authoritative result through `currentSnapshot()` instead of mutating a separate history value. The session adds no Audio computation, file I/O, or cross-Document transaction behavior.
- Added tests for one-revision timbre+song commit and undo/redo, plus cancel/revocation and committed-only save capture. `swift test --package-path 02-Packages/AudioFeature`: **40 Swift Testing cases passed** on macOS arm64.
- Updated `AUDIO-FRONTEND-API.md` with public session APIs, lifecycle/error behavior, a usage example, implementation/test locations, and the distinction from the existing synchronous single-timbre candidate.

## 2026-11-06 — Qualify finite PCM adjacent-sample steps

- Added optional `maximumAdjacentSampleStep` to `AudioPCMQualityTarget`. The result reports `adjacentSampleStep` independently as passed/failed/unknown/notChecked; empty and one-frame PCM are unknown when that criterion is requested.
- This threshold observes neighboring discrete samples within one buffer only; it does not certify continuous-time smoothness or joins across buffers.
- Extended the existing quality-target tests for below/above threshold, empty/one-frame windows, omitted criteria, and negative/non-finite bounds.
- `swift test --package-path 02-Packages/AudioFeature`: **38 Swift Testing cases passed** on macOS arm64.

## 2026-11-06 — Allow exact digital-silence acceptance

- Changed the finite-window sample-magnitude threshold to allow zero. A zero threshold has a precise use-case meaning: every sample must have zero magnitude; any nonzero PCM sample fails it.
- Added AudioCreation measurement and AudioFeature quality-target tests for exact silence and nonzero sample rejection; negative and non-finite thresholds remain invalid.
- `swift test --package-path 02-Packages/AudioCreation` and `swift test --package-path 02-Packages/AudioFeature`: **32 and 38 Swift Testing cases passed**, respectively, on macOS arm64.

## 2026-11-06 — Add explicit finite-window PCM criteria

- Added `AudioPCMQualityTarget` for caller-declared sample-magnitude and/or absolute-mean bounds. `AudioPCMQualityAssessment` reports each independently as passed, failed, unknown, or not checked; empty windows stay unknown and incomplete evidence cannot pass.
- Assessment delegates to `AudioCreation.PCMBuffer.levelMeasurements` and leaves samples unchanged. It does not infer playback/export acceptance or claim continuous-peak, loudness, spectral, or audible-output quality.
- `swift test --package-path 02-Packages/AudioFeature`: **37 Swift Testing cases passed** on macOS arm64.

## 2026-11-06 — Connect committed render to AudioPlayback

- Added `AudioCommittedPlaybackCandidate` to encode completed committed-song PCM as a Float32 WAVE `PlaybackAsset` away from the playback actor.
- Added main-actor `AudioCommittedPlayback.prepareAndStart`, which checks the Document runtime/revision before preparation and again before start, calls the host-supplied controller without an intervening suspension, and preserves prepared versus post-command snapshots in its receipt. This does not claim audible output or create a long-lived permit.
- Added source/asset-bound `AudioCommittedPlaybackSession` controls (`snapshot`, `play`, `pause`, `seek`, `stop`) and newest-one state observation. Stale sessions reject commands after the shared controller switches assets; cancelling observation does not stop transport.
- Added fake-engine tests for WAVE preparation/start, stale-source rejection before prepare, failed second validation stopping the prepared asset, session controls/observation, and replacement-asset isolation.
- Added a deterministic cancellation check: ending a session's observation does not stop the playback controller.
- `swift test --package-path 02-Packages/AudioFeature`: **27 Swift Testing cases passed**.

## 2026-11-06 — Add committed timbre edit candidates

- Added `AudioTimbreEditCandidate`, which keeps an edit separate from committed author content, preserves the edited timbre identity, and commits only against the original Document runtime/revision. Dropping a proposal has no side effect; no-change commits do not create a revision.
- Added coverage for explicit commit/undo, no-change, identity mismatch, and stale revision/runtime rejection.
- `swift test --package-path 02-Packages/AudioFeature`: **22 Swift Testing cases passed**.

## 2026-11-06 — Capture and revalidate committed Audio renders

- Added a production `DocumentRuntime`/`DocumentModel` dependency within the AudioFeature boundary. `AudioCommittedSongCapture` binds one selected song and its full timbre map to one committed `AudioLibrarySnapshot`, `DocumentSnapshot`, and runtime-qualified callback basis.
- Added `AudioRenderService.renderCommittedSong` and `AudioCommittedSongRenderResult.validateCurrentness(in:)`. A render uses the fixed captured values and is rejected as stale after a history revision/runtime change; this point check is not a persistent acceptance or playback permit.
- Added tests for complete fixed-source rendering, currentness, stale revision rejection, and missing song identity.
- `swift test --package-path 02-Packages/AudioFeature`: **19 Swift Testing cases passed**.

## 2026-11-06 — Add cancellable function-source analysis jobs

- Added `FunctionSourceFourierAnalysisJob` with a bounded, coalesced progress stream across source sampling and AudioCreation Fourier phases, UUID, cancellation, and complete-result-only semantics.
- Sampling checks cancellation at each expression sample and yields at the requested progress interval; Fourier work uses the existing cancellable `FourierAnalysisJob`. Errors retain the phase-local work prefix.
- Added success/progress and cancellation tests confirming no partial source-analysis result escapes.
- `swift test --package-path 02-Packages/AudioFeature`: **17 Swift Testing cases passed**.

## 2026-11-06 — Analyze bounded periodic function sources

- Added typed AudioFeature requests to sample a `FunctionDefinition` over a caller-designated finite one-period interval, with explicit sample/expression/condition/Fourier budgets.
- Existing NumericalComputation scalar and condition evaluators handle expressions; false, unresolved, undefined, unsupported, non-finite, and over-budget states remain typed failures. Successful sampled values feed the existing AudioCreation Fourier analyzer. Results preserve source identity, interval, samples, discrete condition evidence, coefficient series, reconstruction, and errors.
- No symbolic periodicity, continuous condition proof, function-parameter physical units, or playback permission is inferred. Added public Fourier request preflight for rejecting coefficient budgets before source evaluation.
- `swift test --package-path 02-Packages/AudioFeature`: **15 Swift Testing cases passed**, including three function-source tests.

## 2026-11-06 — Connect typed render requests to AudioCreation jobs

- Added `AudioRenderService.renderHarmonicSeries` and `renderSong` so callers provide typed immutable requests and do not manually bridge request construction, `AudioRenderJob`, and exact-key cache operations.
- Both routes preserve AudioCreation validation and work budgets, cache only complete PCM, and propagate calling-task cancellation through `AudioRenderJob.value()`. The service returns PCM only; it does not expose progress, capture Document state, decide currentness, or authorize playback.
- Added coverage for both render paths and exact-key hit reuse.
- `swift test --package-path 02-Packages/AudioFeature`: **12 Swift Testing cases passed**.

## 2026-11-06 — Add bounded exact-key PCM cache

- Added exact render request keys for harmonic-series and complete-song renders, including timbre bindings, sample rate, relevant budgets and loop/master-gain input.
- Added an entry/frame-bounded LRU actor, request/result metadata checking, targeted/global invalidation, statistics, and cache-first `renderOrReuse` operation. The cache does not own source capture, target freshness, playback or persistence.

### Verification

- `swift test --package-path 02-Packages/AudioFeature`: **11 Swift Testing cases passed** for canonical timbre keys, changed-input misses, capacity/LRU, result metadata, cache hits, successful misses and non-caching of errors/cancellation.
- Geometry source mapping, Document coordination, player lifecycle and UI-facing presentation contracts remain design-only.

## 2026-11-06 — Capture and play a committed Audio track

- Added committed track capture from an `AudioLibrarySnapshot` revision. It includes the parent song timing and the track's referenced timbre; missing song/track/timbre identities fail explicitly.
- Added exact-key cached track rendering and a committed track render result with Document currentness validation. The result now has the same WAVE candidate and currentness-checked playback handoff as a committed song.
- Verification: `swift test --package-path 02-Packages/AudioFeature` passed **45 tests**, including preservation of nonzero song-relative start time, stale revision rejection, and preparation/start through a fake-engine playback adapter. A follow-up exact-key cache test verifies track renders reuse PCM only under the same complete request key. This does not verify audible device output.

## 2026-11-06 — Add revocable preview-track audition

- Added `AudioPreviewTrackCapture` bound to an accepted library preview, parent-song timing, selected track, and referenced timbre. Added progress/cancellation job and exact-key cached preview-track rendering with permit checks before and after render/cache access.
- Extended the preview playback coordinator to start and cancel track render jobs with the same generation/replacement lifecycle as song previews. A replacement, commit, cancel, undo, redo, or close invalidates the active track render and playback. Encoded playback candidates retain whether their source capture was a song or track.
- `swift test --package-path 02-Packages/AudioFeature`: **46 tests passed**, including track offset and source retention, preview transport handoff, and candidate-replacement cancellation without partial cache admission.

## 2026-11-06 — Verify standalone timbre audition flow

- Added an end-to-end fake-engine test for standalone timbre audition: cached harmonic-series render, Float32 WAVE encode/decode into a playback asset, then controller prepare/play. This confirms the value-level route composes; it does not carry the preview coordinator's revocable Document permit or prove device output. `swift test --package-path 02-Packages/AudioFeature`: **47 tests passed**.
