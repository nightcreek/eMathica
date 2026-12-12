# AudioCreation Development

## 2026-11-06 — Revalidate Audio, Notebook, Document, and App integration

- Current macOS SwiftPM suites passed: AudioCreation **39**, AudioFeature **47**, AudioPlayback **6**, Notebook **86**, and Document **13** tests.
- The macOS App and test targets passed `xcodebuild build-for-testing` with isolated DerivedData at `/tmp/eMathica-notebook-archive-v2-20261106`; App XCTest execution was not part of this checkpoint. Package tests do not verify audible device output, route/interruption behavior, or UI acceptance.
- Frontend API coverage, design-set validation, and `git diff --check` passed. This checkpoint does not include a new iOS Simulator build or execution.

## 2026-11-06 — Add direct single-note rendering

- Added `AudioNoteRenderer.render` and a cancellable `AudioRenderJob.start(note:timbre:...)` overload. Both reuse the song scheduler so a note retains musical start/duration, timbre tuning, ADSR or envelope override, velocity, note gain, DC policy, Nyquist validation, and explicit work budgets.
- The focused `FourierSynthesisTests/singleNoteRendererAndCancellableJobMatchOneNoteSong` passed. It verifies sample-for-sample equality with the equivalent one-note song, a nonzero musical start, and frame-budget rejection.
- A second focused test verifies immediate cancellation returns no PCM and reports a terminal cancelled update with a completed prefix; invalid tempo and notes below one-frame resolution fail synchronously.
- The API contract documents the direct route; direct track rendering and cancellable audition now reuse the full song scheduler, while full-song rendering remains the authored-song path.

## 2026-11-06 — Make song timbre DC handling explicit

- Added source-compatible `removeDC: Bool = true` to synchronous and cancellable song rendering. When false, each timbre's DC contributes per note under ADSR, velocity, note gain and master gain; the default preserves previous output.
- Added a DC-only timbre test for silent default output, explicit constant DC output, and exact sync/job parity. `swift test --package-path 02-Packages/AudioCreation`: **34 Swift Testing cases passed**.
- The resulting `PCMBuffer` does not retain policy metadata; the request owner must keep that selection. AudioFeature's cache key now includes it.
- `swift build --triple arm64-apple-ios17.0-simulator` passed for AudioCreation, AudioFeature, Notebook, AudioPlayback, and Document after this API change; simulator runtime and hardware audio remain unverified.

## 2026-11-06 — Verify Fourier sampled normalization semantics

- Added a focused check that `FourierSeries.normalized(acPeak:evaluationCount:)` reaches the requested peak on its selected phase grid while preserving the DC component.
- `swift test --package-path 02-Packages/AudioCreation`: **33 Swift Testing cases passed** on macOS arm64. The API contract explicitly limits this result to the sampled grid, not a continuous peak guarantee.

## 2026-11-06 — Connect WAVE publication and Notebook resource revisions at the App boundary

- Added App-owned `AudioWaveFilePublisher` so AudioCreation continues to return WAVE bytes while the App publishes an artifact to a host-selected local URL. The focused Swift Testing suite verifies exact bytes/metadata, extension validation, and atomic replacement.
- The App's `AudioNotebookPersistenceCoordinator` couples one new Audio library version to its Notebook resource reference, persists undo/redo snapshots, checks exact expected workspace snapshots, and surfaces both publication and cleanup diagnostics on rollback failure. This host layer is documented in the Audio and Notebook contracts; it does not make file I/O or DocumentRuntime a production dependency of AudioCreation.
- Latest focused Xcode action passed 18 App tests. WAVE destination/security scope selection, fsync durability, third-party decoder compatibility, cross-process revision coordination, real audio output, and general multi-domain transactions remain unverified or absent.

## 2026-11-06 — Add App-owned versioned Audio library storage

- Added `eMathica/AudioNotebookLibraryFileStore.swift` as the App host implementation of `AudioNotebookLibraryResourceProvider`. It writes bounded version-1 `AudioLibrarySnapshot` JSON to UUID-derived library/version paths, resolves exact resource versions, appends updates only from an existing base version, and deletes all versions for a library.
- Immutable versioning keeps older Notebook references loadable after an update. Invalid keys resolve as unknown, deleted snapshots as missing, and corrupt/oversized data as typed diagnostics. The host selects the root URL and access scope.
- Added focused file-store and composition tests for catalog registration, immutable version roundtrip, invalid/deleted references, stale-base rejection, and corrupt archive diagnostics. Together with six adapter tests, `xcodebuild test` passed all ten focused App tests on macOS.
- File visibility is atomic. App file storage does not provide fsync durability, cross-process coordination, or a transaction with Document revisions/Notebook workspace publication.

## 2026-11-06 — Expose the startup backend through typed environment injection

- Added `EnvironmentValues.audioNotebookBackend` and inject the App-retained startup state into the existing WindowGroup environment. This exposes the catalog/store composition to future feature owners without adding or changing any views.
- Added a unit test that reads the composed catalog through the environment value. The focused App suites now pass **11 tests**: 6 adapter, 4 store/composition, and 1 environment injection test.
- No view consumes the environment value yet; this completes backend availability plumbing, not frontend work.

## 2026-11-06 — Document public value fields in Audio API contract

- Added a field and typed-variant reference for public model, capture-basis, progress, cache, PCM-measurement, tuning, envelope, song, playback snapshot, and error values across AudioCreation, AudioFeature, and AudioPlayback.
- Extended `validate_frontend_api_coverage.py` to check public enum case names as well as explicit public property names, method names, and argument labels. Audio currently has 0 missing names across 70 methods, 62 labels, 126 properties, and 120 enum cases; this remains a lexical check, not a semantic completeness proof.
- The API validator, design-set validator, and `git diff --check` passed.

## 2026-11-06 — Clarify Fourier job progress input in frontend contract

- Documented the `progressIntervalWork` default, positivity requirement, progress cadence role, and synchronous error for invalid values in `AUDIO-FRONTEND-API.md`.
- Added a repeatable lexical API coverage check at `03-Validation/scripts/validate_frontend_api_coverage.py`; the current Audio contract contains all 70 public method names and 62 external argument labels. This does not establish semantic documentation completeness.
- The validator and `git diff --check` passed.

## 2026-11-06 — Accept zero PCM magnitude thresholds

- Updated finite-window measurement so a zero magnitude limit represents an exact digital-silence check. Negative and non-finite limits still throw.
- Added tests confirming digital silence passes the zero limit and nonzero samples are counted above it.
- `swift test --package-path 02-Packages/AudioCreation`: **32 Swift Testing cases passed** on macOS arm64.

## 2026-11-06 — Verify note editing lifecycle

- Added one focused track contract test that inserts a note, changes its musical position/pitch/duration, replaces it by stable ID, copies it under a fresh ID, and removes the original while preserving track identity.
- `swift test --package-path 02-Packages/AudioCreation`: **31 Swift Testing cases passed** on macOS arm64.

## 2026-11-06 — Add finite-window PCM level evidence

- Added `PCMBuffer.levelMeasurements(maximumSampleMagnitude:)` for sample peak, arithmetic mean/DC estimate, RMS, maximum adjacent sample step, and over-limit sample count. At the original implementation, the caller provided a finite positive magnitude limit; the later zero-limit update below extends this to exact digital-silence checks. Measuring leaves PCM unchanged and reports undefined empty/single-window metrics as `nil`.
- The measurements describe discrete samples only. They do not establish continuous reconstruction peak, loudness, absence of clipping in a later conversion, or playback/export target acceptance. That policy remains with the use-case owner.
- Revalidation: `swift test --package-path 02-Packages/AudioCreation` passed **30 Swift Testing cases** on macOS arm64.

## 2026-11-06 — Keep WAVE file publication at the host boundary

- Removed the package-local `WaveFileDestination` writer after the ownership audit found that AudioCreation's design assigns file destination, access scope, and publication to the host/Export boundary. The format-specific `WaveFileEncoder` remains because it creates the mono Float32 WAVE artifact returned by the audio backend.
- The `AVAudioFile` fixture test writes the artifact bytes from the test harness; this validates the encoded fixture without adding file-system authority to AudioCreation. The frontend contract now describes the host/Export handoff and no longer claims create-only/replace-existing publication is package-provided.
- Revalidation: `swift test --package-path 02-Packages/AudioCreation` passed **27 Swift Testing cases** on macOS arm64; the package no longer exposes destination file writing. Destination selection, file publication, and durability are not verified here.

## 2026-11-06 — Verify encoded WAVE through AVFoundation

- Added a macOS test harness that writes the in-memory Float32 WAVE artifact to a temporary file, opens it with `AVAudioFile`, and checks sample rate, mono channel count, frame count, and exact decoded Float32 samples.
- This verifies Apple framework parsing for the fixture; it does not verify third-party decoder compatibility, destination publication policy, or audible playback.
- At the time of this entry, before destination file writing was removed from AudioCreation, `swift test --package-path 02-Packages/AudioCreation` reported **28 Swift Testing cases passed**. Current suite count is recorded by the newest development entry after revalidation.

## 2026-11-06 — Verify host Document history integration

- Added a test-target-only `DocumentRuntime` dependency and verified a committed `AudioLibrarySnapshot` edit, stale-revision rejection, undo/redo, and JSON archive round trip. The AudioCreation production target remains Document-free.
- Updated `AUDIO-FRONTEND-API.md` with the host composition path and explicit durable-save ownership.
- `swift test --package-path 02-Packages/AudioCreation`: **26 Swift Testing cases passed**.

## 2026-11-06 — Add stable-ID track arrangement edits

- Added final-index track movement and exact-permutation reordering to immutable `AudioSong` values; malformed reorder lists and invalid indices return typed errors.
- `swift test --package-path 02-Packages/AudioCreation`: **25 Swift Testing cases passed**, including stable identity/order and invalid reorder boundaries.

## 2026-11-06 — Add note-local timbre articulation controls

- Extended `AudioNote` with finite nonnegative linear gain and optional ADSR override; score-edit methods and copies retain those values, and older note JSON defaults to gain 1 with inherited track timbre envelope.
- The renderer schedules release duration from the effective envelope and mixes the override and note gain without cloning or mutating the referenced reusable timbre.
- `swift test --package-path 02-Packages/AudioCreation`: **24 Swift Testing cases passed**, including direct Codable rejection for invalid note gain and a two-note shared-timbre rendering check for gain/envelope behavior.

## 2026-11-06 — Implement and extend the audio value/DSP backend

- Implemented real Fourier coefficient and amplitude/phase values, single-period series analysis/reconstruction/error metrics, timbre/ADSR and musical score models, presets/library snapshots, offline harmonic and polyphonic rendering, waveform/spectrum summaries, cancellable jobs, and mono IEEE Float32 WAVE byte encoding.
- Musical ticks convert to PCM frames at render boundary. Render requests validate explicit budgets and reject harmonics at/above Nyquist; Fourier series and general-window DFT remain distinct operations.
- Added the `AUDIO-FRONTEND-API.md` public contract. WAVE output remains in-memory data; file destination/publication belongs to a host/Export adapter.

### Verification

- `swift test --package-path 02-Packages/AudioCreation`: **23 Swift Testing cases passed** on macOS arm64 at the earlier baseline, covering coefficients, analysis/reconstruction, score/timbre snapshots, offline mix, envelope, budgets, cancellation/progress, spectrum/waveform and exact WAVE sample bytes.
- AudioCreation tests do not validate listening quality, external decoder compatibility, device output, general function evaluation, or geometric sound mapping.

## 2026-11-06 — Add direct single-track rendering

- Added `AudioTrackRenderer.render` and `AudioRenderJob.start(track:...)` as direct single-track routes through the existing song scheduler. They preserve song-relative tick positions, validate the supplied track/timbre identity, and reuse the song renderer's tempo conversion, envelopes, Nyquist check, frame and operation budgets, and cancellable progress behavior.
- Updated `AUDIO-FRONTEND-API.md` with typed inputs, sync/job behavior, errors, an example, source locations, and test evidence.

### Verification

- `swift test --package-path 02-Packages/AudioCreation`: **37 tests passed**, including exact sample parity with an equivalent one-track song, preserved offsets/inter-note silence, cancellable route parity, and mismatched timbre rejection.
- `python3 03-Validation/scripts/validate_frontend_api_coverage.py`: no missing public names; Audio contract now covers 64 argument labels.
- `python3 03-Validation/scripts/validate_design_set.py`: passed, acyclic design graph, 68 allowed edges, 26 designs/packages, and 999 valid links.
- `git diff --check`: passed.

## 2026-11-06 — Add identity-safe track and song duplication

- Added `AudioTrack.copy(as:)` and `AudioSong.copy(as:title:)`. Copies receive fresh track/note identities (and a fresh song identity for a song copy) while retaining shared timbre references and preserving timing, tempo, meter, and loop region.
- `swift test --package-path 02-Packages/AudioCreation`: **38 tests passed**, including disjoint source/copy identity checks, retained timbre bindings, preserved musical parameters, and coexistence in one validated library snapshot.
- Updated `AUDIO-FRONTEND-API.md` and package status with the copy semantics.

## 2026-11-06 — Clone a complete Audio library independently

- Added `AudioLibrarySnapshot.independentCopy()`. It regenerates timbre/song/track/note IDs, remaps copied tracks to copied timbres, keeps all synthesis and score values equivalent, and marks copied timbres as user-defined.
- `swift test --package-path 02-Packages/AudioCreation`: **39 tests passed**, including identity disjointness at every level, internal reference remapping, source/copy coexistence in one snapshot, and exact PCM render equivalence.
- This is a platform-neutral Audio value operation. A host must still allocate the new persisted resource and publish its Notebook reference.
