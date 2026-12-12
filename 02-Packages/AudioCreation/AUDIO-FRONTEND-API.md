# Audio Frontend API

This contract records the public API that exists today. It is a usable offline Fourier and basic composition backend, but not the complete Audio Calculator contract requested for eventual UI design. AudioCreation's value and analysis APIs are platform independent; the cancellable render job uses Swift concurrency. AudioPlayback is a separate platform package. There is no UI.

## Implemented API

### `FourierHarmonic`

Represents one real harmonic as `cosine * cos(kθ) + sine * sin(kθ)`.

```swift
let h = try FourierHarmonic.fromAmplitudePhase(order: 2, amplitude: 0.7, phase: .pi / 3)
let a = h.cosine
let b = h.sine
let polar = h.amplitudePhase // (amplitude, phase), with A cos(kθ − phase)
```

`init(order:cosine:sine:)` requires a positive order and finite coefficients. `fromAmplitudePhase(order:amplitude:phase:)` requires finite phase and nonnegative amplitude. `amplitudePhase` returns `hypot(a,b)` and `atan2(b,a)`. Invalid values throw `FourierError`.

Implementation: `Sources/AudioCreation/FourierSeries.swift`. Automated coverage: `amplitudePhaseAndCartesianCoefficientsRoundTrip`.

### `FourierSeries`

An immutable finite periodic real series with a DC mean and ordered unique harmonics. `value(at:)` evaluates one phase in radians. `normalized(acPeak:evaluationCount:)` scales AC coefficients to the sampled maximum over the requested evaluation grid; it does not assert a continuous-time peak bound. The DC coefficient remains unchanged.

```swift
let series = try FourierSeries(dc: 0.1, harmonics: [h])
let sampleAtPhase = series.value(at: .pi / 4)
let normalized = try series.normalized(acPeak: 0.8)
```

Implementation: `Sources/AudioCreation/FourierSeries.swift`. Automated coverage verifies known coefficient reconstruction and that sampled AC peak normalization reaches the requested sampled peak while preserving DC. Normalization is based on the caller-selected finite phase grid, not a continuous-time peak guarantee.

### `FourierAnalyzer.analyze(onePeriod:through:maximumMultiplyAccumulates:)`

Analyzes uniformly spaced samples covering exactly one period. This computes Fourier-series coefficients, not a general audio-window spectrum. Returns DC, coefficients, reconstructed samples at the original phases, RMS error, and maximum absolute error. The operation budget bounds the harmonic multiply-accumulate count. The highest supported order is below the discrete Nyquist bin so the special Nyquist coefficient convention is not ambiguous.

```swift
let result = try FourierAnalyzer.analyze(
    onePeriod: samples,
    through: 8,
    maximumMultiplyAccumulates: 1_000_000
)
print(result.series, result.rmsError, result.maximumAbsoluteError)
```

Implementation: `Sources/AudioCreation/FourierSeries.swift`. Automated coverage: known two-harmonic input, coefficient signs/scales, reconstruction error, non-finite input, order and budget boundaries.

`FourierAnalyzer.validateRequest(sampleCount:order:maximumMultiplyAccumulates:)` exposes the same count/order/work preflight used by `analyze`, so source adapters can reject excessive requests before evaluating their inputs. It performs validation only and returns `Void` or a typed `FourierError`.

### `FourierAnalysisJob.start(...)`

Starts a cancellable one-period analysis and returns a `Sendable` handle with a UUID, bounded `updates` stream, `value()`, and `cancel()`. `onePeriod` supplies the uniformly spaced samples, `through` is the maximum harmonic order, and `maximumMultiplyAccumulates` bounds coefficient work; these are validated synchronously. `progressIntervalWork` must be positive and defaults to 2,048; it controls chunk/report cadence, while the update stream may coalesce intermediate progress. The update phase is one of `.validatingSamples`, `.calculatingCoefficients`, `.reconstructing`, or `.measuringError`; each update carries completed/total work units for that phase. Sample finiteness is checked cooperatively in the job. Cancellation is checked at most every 1,024 work units. Cancelling the handle or an awaiting task stops the job. `value()` returns a complete `FourierAnalysis` or throws `FourierAnalysisTaskError.cancelled(phase:completedWorkUnits:totalWorkUnits:)`; no partial coefficient set or reconstruction is returned. A failure wraps its `FourierError` together with phase and completed-prefix evidence. A nonpositive progress interval throws `FourierError.analysisBudgetExceeded` before a job is created.

```swift
let job = try FourierAnalysisJob.start(
    onePeriod: samples, through: 8,
    maximumMultiplyAccumulates: 1_000_000,
    progressIntervalWork: 2_048
)
for await update in job.updates {
    // State and phase-local progress; intermediate values may be coalesced.
}
let analysis = try await job.value()
```

Implementation: `Sources/AudioCreation/FourierAnalysisTask.swift` and the cooperative worker in `FourierSeries.swift`. Automated coverage compares all analysis fields with the synchronous API, cancels during reconstruction, and checks non-finite sample failure and prefix evidence.

### `WaveformDownsampler.envelope(samples:bucketCount:)`

Splits a finite mono sample array into `bucketCount` contiguous, nonempty frame ranges and returns each range's minimum and maximum. Boundaries are `floor(i × sampleCount / bucketCount)`. This peak-preserving envelope is display data; it is not an audio resampler and carries no new time samples. `bucketCount` must be between 1 and the sample count. Non-finite samples are rejected with their source index.

```swift
let envelope = try WaveformDownsampler.envelope(samples: pcm.samples, bucketCount: 800)
// Each bucket contains frameRange, minimum, maximum.
```

Implementation: `Sources/AudioCreation/SignalAnalysis.swift`. Automated coverage checks frame partitioning, narrow positive/negative peaks, and non-finite rejection.

### `AudioSpectrumAnalyzer.analyze(...)`

Computes a bounded, one-sided direct DFT for a finite mono audio window. It reports bins `0...throughBin` (or through Nyquist by default), with `frequencyHz = bin × sampleRate / frameCount`. `.rectangular` applies unit weights; `.hann` applies the periodic Hann window `0.5 − 0.5 cos(2πn/N)`. `amplitude` is coherent sinusoid amplitude normalized by the sum of window weights; interior positive-frequency bins are doubled, while DC and an even-length Nyquist bin are not. `phaseRadians` follows the complex DFT convention. This is not Fourier-series coefficient analysis, PSD, or an anti-aliasing/quality certificate. Work is O(frameCount × binCount) and is rejected if it exceeds `maximumComplexMultiplyAccumulates` sample/bin pairs.

```swift
let spectrum = try AudioSpectrumAnalyzer.analyze(
    samples: pcm.samples, sampleRate: pcm.sampleRate,
    throughBin: 2_000, window: .hann,
    maximumComplexMultiplyAccumulates: 20_000_000
)
```

Implementation: `Sources/AudioCreation/SignalAnalysis.swift`. Automated coverage checks bin frequency, calibrated amplitude/phase for a bin-centered sinusoid, and budget/non-finite failures. The direct DFT is bounded but may be too expensive for large high-resolution requests; no FFT acceleration or PSD is provided.

### `OfflineHarmonicSynthesizer.render(...)`

Renders a Fourier series as mono planar Float32 PCM using an absolute frame index, fixed fundamental frequency, sample rate, initial phase, gain, and an explicit DC policy. Harmonics at or above Nyquist are rejected; they are not silently dropped or aliased. The caller supplies `maximumFrameCount` as the memory/work budget. This synchronous convenience API does not expose cancellation or progress; use `AudioRenderJob` for that path.

```swift
let pcm = try OfflineHarmonicSynthesizer.render(
    series,
    fundamentalFrequency: 440,
    sampleRate: 48_000,
    frameCount: 24_000,
    maximumFrameCount: 48_000,
    initialPhase: 0,
    gain: 0.25,
    removeDC: true
)
```

`PCMBuffer` exposes `sampleRate`, `samples`, `frameCount`, `duration`, and sampled `peak`. `levelMeasurements(maximumSampleMagnitude:)` returns finite-window sample peak, arithmetic mean (DC estimate), RMS, maximum adjacent sample step, and the count of samples exceeding the caller's explicit magnitude limit. The limit must be finite and nonnegative; zero tests exact digital silence. Empty windows return `nil` for peak/mean/RMS/step; one-sample windows have no adjacent-step value. This method does not alter PCM. These are discrete finite-window diagnostics: sample peak is not continuous reconstruction peak, RMS is not loudness, and exceeding the supplied limit does not itself clip or normalize samples or decide playback/export acceptance. Implementation: `Sources/AudioCreation/OfflineSynthesis.swift` and `Sources/AudioCreation/PCMLevelMeasurements.swift`. Automated coverage includes known metrics, empty/single-sample windows, zero-threshold silence detection, invalid limits, and preservation of input samples.

### `AudioRenderJob.start(...)`

The Fourier-series overload starts bounded single-tone synthesis. The song overload accepts `song`, `timbres`, frame/note/operation budgets, optional `region`, and `masterGain`; it prepares and validates a fixed schedule before returning a job, then mixes full-song or cropped-region audio on the concurrent executor in frame chunks. Both overloads return a `Sendable` job handle with a UUID, `updates: AsyncStream<AudioRenderUpdate>`, `value()`, and `cancel()`. Progress updates report `.rendering`, `.completed`, `.cancelled`, or `.failed`, plus completed and total frames. `progressIntervalFrames` requests update cadence; chunks are capped at 1,024 frames for cancellation checks. Song progress counts only a prefix after every overlapping note has been mixed. The stream buffers only the newest update, so intermediate progress may be coalesced; terminal status is yielded before stream completion. Cancelling the job or cancelling a task awaiting `value()` cancels the render. A cancelled job throws `AudioRenderTaskError.cancelled(completedFrameCount:totalFrameCount:)`; it never returns a partial `PCMBuffer`. Invalid input/budget is rejected synchronously by `start`, before a job is returned. Dropping an observation iterator alone does not cancel the job.

```swift
let job = try AudioRenderJob.start(
    series: series, fundamentalFrequency: 440, sampleRate: 48_000,
    frameCount: 240_000, maximumFrameCount: 240_000
)
for await update in job.updates {
    // Update progress/status; intermediate rendering updates may be coalesced.
}
let pcm = try await job.value()
```

Implementation: `Sources/AudioCreation/AudioRenderTask.swift` and the cooperative chunk loop in `OfflineSynthesis.swift`. Automated coverage compares async and synchronous samples, observes terminal completion, direct cancellation with exact completed-prefix reporting, and cancellation propagation from an awaiting task.

```swift
let songJob = try AudioRenderJob.start(
    song: song, timbres: timbres, sampleRate: 48_000,
    maximumFrameCount: 480_000, maximumScheduledNotes: 2_000,
    maximumSynthesisOperations: 50_000_000, region: loopRegion
)
let renderedRegion = try await songJob.value()
```

The song overload is implemented by `Sources/AudioCreation/CompositionRender.swift`. Tests compare synchronous and async region samples exactly and cancel a long song after a completed mixed-frame prefix.

For song requests, `removeDC` defaults to `true`, preserving the existing renderer output. Set it to `false` to include each bound timbre's `FourierSeries.dc` in every note under that note's ADSR, velocity, gain, and the song master gain. Both `AudioSongRenderer.render` and `AudioRenderJob.start(song:...)` accept this policy; the cancellable route produces the same samples as the synchronous route. The returned `PCMBuffer` does not retain request metadata, so the caller must keep the selected policy with the render request/capture.

### `AudioRenderCache` (`AudioFeature`)

`AudioRenderCacheKey` is an exact in-memory render request key. The single-series key includes the series, frequency, phase, gain, DC policy, sample rate, requested frame count and frame budget. The song key includes the immutable song, complete key-to-timbre mapping (canonicalized by timbre ID), region, master gain, DC policy, sample rate, and frame/note/operation budgets. Changing a keyed input produces a miss. Progress cadence is excluded because it does not change samples.

`AudioRenderCache` is an actor with most-recently-used eviction, bounded by entry count and total cached frames. `value(for:)` retrieves an entry; `store(_:for:)` accepts a completed PCM value after the caller's render succeeds; `renderOrReuse(for:render:)` runs a supplied async renderer on a miss and inserts only its successful complete result; `invalidate(_:)` removes one key; `invalidateAll()` clears entries; `statistics()` reports entry/frame counts and cumulative hits/misses. A sample-rate or frame-limit mismatch throws `resultDoesNotMatchRequest`. A result larger than cache capacity returns `.notStoredOverCapacity`, without changing the render outcome. Negative capacities throw `invalidCapacity`. Concurrent misses for the same key may call the renderer more than once; callers that need request coalescing must provide it at their job/session layer. `renderOrReuse` does not expose progress; use `AudioRenderJob` directly and call `store` after success when progress observation is needed.

The cache does not run render jobs, persist PCM, capture Document values, determine currentness, or grant playback permission. Callers must store only the artifact produced for the supplied key. A cache hit can reuse samples, but still requires current capture, quality, and target checks. Automated coverage: exact-input hit/change miss, timbre-map key canonicalization, LRU and frame eviction, targeted/global invalidation, oversized admission, and result metadata rejection.

Implementation: `02-Packages/AudioFeature/Sources/AudioFeature/AudioRenderCache.swift`. Automated coverage: `02-Packages/AudioFeature/Tests/AudioFeatureTests/AudioRenderCacheTests.swift` (13 tests across cache and typed service), including request-field invalidation (including song DC policy), failed-render and caller-cancellation non-caching, successful renders when cache admission is declined, and typed harmonic/song render integration.

`AudioRenderService` provides typed `renderHarmonicSeries` and `renderSong` calls that build these keys, run the corresponding cancellable `AudioRenderJob` on a miss, and reuse exact cache hits:

```swift
let cache = AudioRenderCache(
    capacity: try AudioRenderCacheCapacity(maximumEntryCount: 16, maximumCachedFrameCount: 2_000_000)
)
let service = AudioRenderService(cache: cache)
let pcm = try await service.renderHarmonicSeries(
    series,
    fundamentalFrequency: 440,
    sampleRate: 48_000,
    frameCount: 24_000,
    maximumFrameCount: 48_000
)
```

The song overload accepts an immutable `AudioSong`, its complete timbre map, sample and work budgets, optional region/master gain, and `removeDC` (default `true`). Setting it to `false` includes each timbre's DC under its note envelope and gain. `renderTrack(_:timbre:beatsPerMinute:timeSignature:sampleRate:maximumFrameCount:maximumSynthesisOperations:region:masterGain:removeDC:progressIntervalFrames:)` applies the matching exact-key cache route for one track and its bound timbre, preserving song-relative ticks using the supplied tempo/signature. Both methods return only a complete `PCMBuffer`; cancelling the calling task propagates through the render job. These convenience calls do not expose the job's progress stream; use `AudioRenderJob` directly when progress is needed, then explicitly store the completed PCM under the matching request key. Concurrent identical cache misses can still render more than once.

Implementation: `02-Packages/AudioFeature/Sources/AudioFeature/AudioRenderService.swift`. Automated coverage: `AudioRenderCacheTests.renderServiceConnectsHarmonicAndSongJobsToExactKeyCache` verifies the harmonic/song routes; `renderServiceCachesSingleTrackByAllTrackInputs` verifies track render reuse under an exact key. These plain value calls do not capture Document state or create a playback permit.

#### Standalone timbre audition

To preview one timbre outside a song, render its Fourier series at a caller-selected fundamental, duration, sample rate, phase, and gain. Encode the complete PCM to the supported mono Float32 WAVE artifact and pass the bytes to the playback controller:

```swift
@MainActor
func audition(
    _ timbre: AudioTimbre,
    service: AudioRenderService,
    controller: AudioPlaybackController
) async throws {
    let pcm = try await service.renderHarmonicSeries(
        timbre.series,
        fundamentalFrequency: 440,
        sampleRate: 48_000,
        frameCount: 24_000,
        maximumFrameCount: 48_000
    )
    let artifact = try WaveFileEncoder.encode(pcm)
    let asset = try PlaybackAsset(data: artifact.data)
    _ = try controller.prepare(asset)
    _ = try controller.play()
}
```

`AudioCommittedPlaybackTests.standaloneTimbreCanRenderEncodeAndReachPlaybackController` exercises the complete offline render → WAVE → `PlaybackAsset` → fake-engine prepare/play composition. Separate AudioCreation coverage verifies WAVE decoding through macOS `AVAudioFile`. These tests do not establish audible device output. This convenience route is value-based: it does not capture or revalidate a Document revision, provide the song/track preview coordinator's revocable permit, or select an audition pitch/duration on the caller's behalf. For a single pitched note with musical time, tuning, and ADSR semantics, use `AudioNoteRenderer.render` instead.

### Committed song capture and render qualification (`AudioFeature`)

`AudioCommittedSongCapture(history:songID:)` reads one `DocumentHistory<AudioLibrarySnapshot>` value and retains its `DocumentSnapshot`, runtime-qualified `DocumentCallbackBasis`, selected immutable `AudioSong`, and complete timbre map. An unknown song identity throws `AudioCommittedSongCaptureError.songNotFound`. `AudioRenderService.renderCommittedSong` renders that fixed capture through the exact-key cache and returns `AudioCommittedSongRenderResult` containing both the capture basis and complete PCM. It forwards `removeDC` (default `true`) to the song renderer; false preserves timbre DC in the note signal. The async result cannot drift to a later song/timbre edit.

```swift
var history = DocumentHistory(content: audioLibrary)
let capture = try AudioCommittedSongCapture(history: history, songID: songID)
let result = try await audioRenderService.renderCommittedSong(
    capture,
    sampleRate: 48_000,
    maximumFrameCount: 240_000,
    maximumScheduledNotes: 20_000,
    maximumSynthesisOperations: 100_000_000
)
try result.validateCurrentness(in: history)
```

`validateCurrentness(in:)` calls `DocumentHistory.validateCallback` and throws its stale-revision or stale-runtime error if the capture no longer names the live committed basis. This is a point-in-time freshness check, not a lease: the host must revalidate at its serialized acceptance/start boundary. It does not certify source quality, represent `capturePreview`, accept PCM into a Document target, or authorize AudioPlayback. Cancellation propagates through the render service; only a complete PCM result is returned. Implementation: `AudioFeature/Sources/AudioFeature/AudioCommittedRender.swift`. Automated tests cover capture identity, unknown song rejection, rendering, currentness success, and stale-revision rejection after an edit.

`AudioCommittedTrackCapture(history:songID:trackID:)` captures one track together with its parent song's BPM/time signature, referenced timbre, and committed Document basis. Missing song, track, or timbre produce typed capture errors. `AudioRenderService.renderCommittedTrack` uses the exact-key cache while preserving track offsets and returns `AudioCommittedTrackRenderResult`; `validateCurrentness(in:)` rejects a result after the committed revision changes. The result can be passed to `AudioCommittedPlaybackCandidate(render:)` and the same serialized prepare/start handoff as a committed song.

```swift
let trackCapture = try AudioCommittedTrackCapture(history: history, songID: songID, trackID: trackID)
let trackResult = try await audioRenderService.renderCommittedTrack(
    trackCapture, sampleRate: 48_000, maximumFrameCount: 240_000,
    maximumSynthesisOperations: 100_000_000
)
try trackResult.validateCurrentness(in: history)
let candidate = try AudioCommittedPlaybackCandidate(render: trackResult)
// Pass candidate to AudioCommittedPlayback.prepareAndStart on the playback actor.
```

Implementation: `AudioFeature/Sources/AudioFeature/AudioCommittedRender.swift`, `AudioRenderService.swift`, and `AudioCommittedPlayback.swift`. Automated tests cover song-relative offset preservation, exact revision freshness, WAVE candidate preparation, and playback handoff. This does not establish audible device output.

### Accepted preview song capture and render (`DocumentRuntime` + `AudioFeature`)

`DocumentAuthoringRuntime<Content>` is the additive actor-owned DocumentRuntime session surface. It owns its `DocumentHistory`, allows one author session, accepts a complete candidate only after the supplied async validation closure returns, and publishes an opaque candidate basis. A more recent candidate that validates first wins; late earlier validation returns `.superseded`. Validation failure preserves the last accepted candidate. Cancellation of the validation task returns `.cancelled` without publishing. `capturePreview(session:candidate:)` returns an immutable, whole-value `DocumentPreviewCapture`; `validatePreviewCapture(_:)` checks its revocable permit. A later accepted candidate, commit, cancel, or runtime close revokes the old capture. Commit names the exact accepted candidate. Save capture/acknowledgement continue to use committed history, so a save started during preview contains the committed value.

```swift
let runtime = DocumentAuthoringRuntime(history: DocumentHistory(content: library))
let edit = try await runtime.beginEdit()
let publication = try await runtime.preview(proposedLibrary, session: edit) { base, candidate in
    try validateAudioLibrary(candidate, relativeTo: base.content)
}
guard case .accepted(let candidateBasis) = publication else { return }
let fixedPreview = try await runtime.capturePreview(session: edit, candidate: candidateBasis)
let capture = try AudioPreviewSongCapture(preview: fixedPreview, songID: songID)
let rendered = try await audioRenderService.renderPreviewSong(
    capture, sampleRate: 48_000, maximumFrameCount: 240_000,
    maximumScheduledNotes: 2_000, maximumSynthesisOperations: 50_000_000
)
try await rendered.validateCurrentness(using: runtime) // recheck at each consumption boundary
```

`AudioPreviewSongCapture` resolves one selected song and its complete timbre map from the fixed preview `AudioLibrarySnapshot`; `renderPreviewSong` returns complete cached/rendered mono PCM tied to that capture and forwards `removeDC` (default `true`). `AudioPreviewPlaybackCoordinator.startPreviewSongRender` and its `renderPreviewSong` convenience also expose this policy. `AudioPreviewSongRenderJob` returns a job ID, fixed capture, newest-one `updates` stream, `value()`, and explicit `cancel()`. `AudioPreviewSongRenderUpdate` reports render state and completed/total frames. Exact cache hits emit a completed update; misses stream the cancellable AudioCreation render and cache only complete PCM whose preview permit is still current. Cancelling the awaiting task also cancels the job; dropping the update iterator alone does not cancel it. Replacing the candidate or ending the author session cancels the coordinator's active preview job. `validateCurrentness(of:)` lets a caller recheck a completed result against the coordinator's private runtime before another use.

Track audition uses `AudioPreviewTrackCapture(preview:songID:trackID:)`, which binds the selected track and its referenced timbre to the parent song's tempo/time signature and the same revocable preview permit. `AudioRenderService.startPreviewTrackRender` supplies bounded progress, cancellation, exact-key reuse, and currentness checks. `AudioPreviewPlaybackCoordinator.startPreviewTrackRender` and `renderPreviewTrack` apply generation checks and cancel the active job when another candidate is previewed, committed, cancelled, undone, redone, or closed. `AudioPreviewPlaybackCandidate.encode(_:)` accepts either song or track render results and retains a typed `.song`/`.track` source capture for the shared source-qualified playback handoff. The `AudioPreviewTrackRenderJob` lifecycle matches the song job; capture errors distinguish missing song, track, or timbre. Neither route performs target audio-quality acceptance. These remain value-only captures: they do not enumerate external resource closures or implement per-section Document reads. Implementations: `Document/Sources/DocumentRuntime/DocumentAuthoringRuntime.swift` and `AudioFeature/Sources/AudioFeature/AudioPreviewRender.swift`, with lifecycle ownership in `AudioFeature/Sources/AudioFeature/AudioPreviewPlayback.swift`. Automated tests cover progress completion, exact cache reuse, explicit cancellation without partial cache admission, accepted-candidate replacement cancellation for song and track renders, track-offset preservation, typed source retention in the playback candidate, stale result rejection, fixed preview values and Document capture revocation after replacement/cancel/commit/close.

### Explicit PCM level target assessment (`AudioFeature`)

`AudioPCMQualityTarget` requires at least one caller-declared criterion: `expectedSampleRate` (positive), `expectedFrameCount` (nonnegative), `maximumSampleMagnitude` (finite, nonnegative; zero means exact digital silence), `maximumAbsoluteMean` (finite, nonnegative), and/or `maximumAdjacentSampleStep` (finite, nonnegative). `assess(_:)` checks sample rate and frame count exactly, and computes finite-window sample measurements through AudioCreation. Each criterion is reported independently as `.passed`, `.failed`, `.unknown`, or `.notChecked`; the step status is `adjacentSampleStep`. Empty windows yield `.unknown` for requested peak/DC criteria; empty or one-frame windows yield `.unknown` for a requested adjacent-step criterion, while dimensions remain checkable. Unrequested criteria remain `.notChecked`. `allRequestedCriteriaPassed` is true only when all requested criteria passed. The adjacent-step limit checks only differences between neighboring discrete samples within this PCM buffer; it cannot establish continuity at joins to other buffers or continuous-time smoothness.

```swift
let target = try AudioPCMQualityTarget(
    expectedSampleRate: 48_000,
    expectedFrameCount: 24_000,
    maximumSampleMagnitude: 0.95,
    maximumAbsoluteMean: 0.01
)
let assessment = try target.assess(rendered.pcm)
guard assessment.allRequestedCriteriaPassed else {
    // Keep the result diagnostic; choose an explicit attenuation/re-render policy.
    return
}
```

This evaluates only the requested sample rate, frame count, discrete sample-magnitude, arithmetic-mean, and adjacent-sample-step criteria. It does not mutate or normalize PCM and does not establish continuous reconstruction peak, loudness, spectral quality, absence of distortion after later conversion, continuity across buffer boundaries, or audible playback. It does not automatically authorize playback/export; the host must apply its use-case policy and may require additional evidence. Implementation: `AudioFeature/Sources/AudioFeature/AudioPCMQualityAssessment.swift`; it composes `AudioCreation.PCMBuffer.levelMeasurements`. Automated tests cover independent pass/fail results, dimension mismatch, not-requested/empty/short-window statuses, zero-peak digital silence, no PCM mutation, and invalid targets.

### Serialized preview playback coordinator (`AudioFeature` + `AudioPlayback`)

`AudioPreviewPlaybackCoordinator` is a `@MainActor` owner for one `DocumentAuthoringRuntime<AudioLibrarySnapshot>` and one `AudioPlaybackController`. The default initializer creates a private controller; `init(library:renderService:playbackController:)` uses a host-owned controller so committed and preview playback can share one transport. The App's `AudioNotebookBackendComposition.makePreviewPlaybackCoordinator(library:renderService:)` supplies its app-scoped controller. All preview authoring and transport commands must go through the returned coordinator for its revocation guarantees to apply. It accepts `beginEdit`, complete-value `preview` with an async validator, progress-capable `startPreviewSongRender`/`startPreviewTrackRender` and `renderPreviewSong`/`renderPreviewTrack` conveniences, `validateCurrentness(of:)`, source-qualified `prepareAndStart`, session-qualified play/pause/seek/stop and a synchronous `playbackSnapshot()`, `currentSnapshot()` for the committed `DocumentSnapshot<AudioLibrarySnapshot>`, explicit commit/cancel, undo/redo outside an author session, and close. Replacement begins by stopping the active transport and cancelling the coordinator's active render job before candidate validation awaits. Playback start rechecks the private revocable capture; generation checks reject results invalidated during actor suspension, and no suspension occurs between final permit validation and controller preparation/start. Playback control is blocked while candidate validation is pending. Commit, cancel, undo, redo, and close stop playback and cancel active rendering before changing runtime eligibility. If the shared controller is replaced by another owner, asset-qualified preview sessions are revoked by the existing stale-control checks.

`AudioPreviewPlaybackCandidate.encode(_:)` asynchronously runs Float32 WAVE encoding on a detached task so buffer copying does not occupy MainActor. The coordinator returns `AudioPreviewPlaybackReceipt` containing separate prepared and post-start snapshots plus an `AudioPreviewPlaybackSessionHandle`. Commands with a stale handle throw `.stalePlaybackSession`; `observe(_:)` returns source-tagged state or permit/asset revocation events through a newest-one bounded stream. Render and codec work remains away from the real-time audio engine callback; the coordinator only handles state and transport commands.

```swift
@MainActor
func auditionDraft(
    library: AudioLibrarySnapshot,
    songID: AudioSongID,
    service: AudioRenderService
) async throws {
    let coordinator = AudioPreviewPlaybackCoordinator(library: library, renderService: service)
    let session = try await coordinator.beginEdit()
    let publication = try await coordinator.preview(library, session: session) { _, _ in }
    guard case .accepted = publication else { return }
    let render = try await coordinator.renderPreviewSong(
        songID: songID,
        sampleRate: 48_000,
        maximumFrameCount: 240_000,
        maximumScheduledNotes: 2_000,
        maximumSynthesisOperations: 50_000_000,
        removeDC: true
    )
    let encoded = try await AudioPreviewPlaybackCandidate.encode(render)
    let receipt = try await coordinator.prepareAndStart(encoded)
    _ = try coordinator.pause(receipt.session)
    _ = try await coordinator.cancel(session: session) // stops before revoking the preview
}
```

For an individual draft track, pass both stable IDs to `renderPreviewTrack`, encode its completed result, and use the same playback handoff:

```swift
let trackRender = try await coordinator.renderPreviewTrack(
    songID: songID,
    trackID: trackID,
    sampleRate: 48_000,
    maximumFrameCount: 240_000,
    maximumSynthesisOperations: 50_000_000
)
let candidate = try await AudioPreviewPlaybackCandidate.encode(trackRender)
let receipt = try await coordinator.prepareAndStart(candidate)
```

`AudioPreviewPlaybackError` covers missing/mismatched author state, pending validation, superseded work, non-prepared transport, session ending, and stale playback handles; capture errors distinguish missing song/track/timbre, while `DocumentAuthoringRuntimeError`, `AudioPlaybackError`, and render errors remain typed. Package tests use a fake engine to verify song and track preview render/encode/start, replacement cancellation before awaited validation completes, replacement stopping and revoking source-qualified controls, rejection of stale controls/restart while validation is pending, cancel stop, and commit/undo/redo. This proves command ordering inside one coordinator owner only; audible output, route/interruption behavior, hardware stop latency, app ownership policy, and platform integration remain unverified.

### Committed timbre edit proposal (`AudioFeature`)

`AudioTimbreEditCandidate(history:timbreID:)` begins an immutable proposal from one committed audio-library revision. `replacingProposal(with:)` accepts a validated `AudioTimbre` only when it preserves the original timbre ID. Creating or replacing a proposal does not mutate history; dropping it cancels the edit. `commit(into:)` validates both the captured runtime and revision, replaces that timbre in a new `AudioLibrarySnapshot`, and commits the complete value. A stale revision/runtime throws the corresponding `DocumentHistoryError`; a no-change proposal does not advance revision or create undo history.

```swift
let edit = try AudioTimbreEditCandidate(history: history, timbreID: timbreID)
let changedTimbre = try edit.proposed.replacing(series: editedSeries)
let candidate = try edit.replacingProposal(with: changedTimbre)
let committed = try candidate.commit(into: &history)
```

Errors are `AudioTimbreEditCandidateError.timbreNotFound`, `.replacementIdentityMismatch`, and host `DocumentHistoryError` stale-runtime/revision errors. This proposal remains useful for a small synchronous one-timbre edit. For a multi-field authoring session with speculative validation, explicit commit/cancel, and revocable preview values, use `AudioLibraryAuthoringSession`.

### Whole-library authoring (`AudioFeature` + `DocumentRuntime`)

`AudioLibraryAuthoringSession` owns one serialized `DocumentAuthoringRuntime<AudioLibrarySnapshot>`. Initialize it from a committed `DocumentHistory<AudioLibrarySnapshot>` or an initial snapshot. Begin an edit, build an immutable complete library candidate with AudioCreation's value operations, and submit it to `preview`. The optional async validator is caller policy; validation does not move Audio computation into the session. `DocumentAuthoringRuntime` rejects superseded validation, prevents commit while validation is pending, and accepts only an explicitly selected candidate basis. A preview capture is revocable and cannot be used as a save input. Commit advances one Document revision for all included timbre/song changes; cancel discards the preview. `undo`, `redo`, committed-only save capture, save acknowledgement, unsaved-change query, and `close` are forwarded through the same owner.

```swift
let authoring = AudioLibraryAuthoringSession(history: history)
let session = try await authoring.beginEdit()
let candidate = try currentLibrary
    .replacingTimbre(id: timbreID, with: changedTimbre)
    .replacingSong(id: songID, with: changedSong)
let publication = try await authoring.preview(candidate, session: session) { committed, proposed in
    try await validateAudioLibraryCandidate(committed: committed.content, proposed: proposed)
}
guard case .accepted(let basis) = publication else { return }
let preview = try await authoring.capturePreview(session: session, candidate: basis)
try await authoring.validatePreviewCapture(preview)
let committed = try await authoring.commit(session: session, candidate: basis)
```

The typed names `AudioLibraryEditSession`, `AudioLibraryAcceptedCandidateBasis`, `AudioLibraryPreviewCapture`, and `AudioLibraryPreviewPublication` alias the corresponding DocumentRuntime values. `CandidateValidator` receives the committed `DocumentSnapshot<AudioLibrarySnapshot>` and full proposed library. Validator errors propagate; author-session lifecycle and preview failures use `DocumentAuthoringRuntimeError`; history and save calls propagate `DocumentHistoryError`/`SaveAcknowledgement` outcomes. `captureCommittedForSave(to:)` captures only committed content for one destination while a preview is active. The host passes its publication receipt to `acknowledgeSave(_:receipt:)`; DocumentRuntime checks destination/document/revision/operation identity and requires `.published(.fileAndDirectorySynced)` to acknowledge durable save. Atomic-visibility-only publication throws `saveNotDurable`. `hasUnsavedChanges(for:)` queries save state for that destination. The App's Audio library file store provides atomic file visibility only and therefore is not sufficient to issue this durable Document save receipt. The session takes a value copy of the supplied history and becomes that authoring workflow's history owner; read later revisions through `currentSnapshot()`, and do not mutate an independent history copy as though it were shared. It performs no file I/O or Audio/Notebook cross-document transaction.

Implementation: `AudioFeature/Sources/AudioFeature/AudioLibraryAuthoringSession.swift`, backed by `Document/Sources/DocumentRuntime/DocumentAuthoringRuntime.swift`. Automated coverage in `AudioFeature/Tests/AudioFeatureTests/AudioLibraryAuthoringSessionTests.swift` verifies a single revision containing both timbre and song edits, explicit commit, undo/redo, cancel, revocable preview capture, and committed-only save capture. The synchronous `AudioTimbreEditCandidate` API remains separately tested for explicit one-field commit.

### Committed render playback handoff (`AudioFeature` + `AudioPlayback`)

`AudioCommittedPlaybackCandidate(render:)` converts a complete committed-song render into an immutable Float32 WAVE `PlaybackAsset`. Construct it off the main actor because WAVE encoding allocates/copies the PCM payload. `AudioCommittedPlayback.prepareAndStart(_:validateCurrentness:controller:loop:)` is main-actor isolated and requires the host's existing owner-scoped `AudioPlaybackController`. It validates the captured Document runtime/revision, prepares the asset, validates again, then issues the start command without an intervening `await`. If the second currentness check fails after preparation, it stops the controller and throws. Playback-engine or encoding errors remain their typed `WaveFileError`/`AudioPlaybackError` values; a controller that does not enter `.prepared` throws `AudioCommittedPlaybackError.didNotEnterPreparedState`.

```swift
let playbackCandidate = try AudioCommittedPlaybackCandidate(render: renderResult) // encode away from MainActor

@MainActor func startAudition(
    _ candidate: AudioCommittedPlaybackCandidate,
    validateCurrentness: AudioPlaybackCurrentnessValidator,
    controller: AudioPlaybackController
) throws -> AudioCommittedPlaybackReceipt {
    try AudioCommittedPlayback.prepareAndStart(
        candidate,
        validateCurrentness: validateCurrentness,
        controller: controller
    )
}
```

The injected `AudioPlaybackCurrentnessValidator` must read the host's authoritative live Document state on each invocation. A closure that captures an old copied snapshot defeats the second revalidation.

`AudioCommittedPlaybackReceipt.preparedState` and `.stateAfterStartCommand` preserve the two controller snapshots separately. Its `session` is a main-actor `AudioCommittedPlaybackSession`, with a stable session UUID and the captured Document callback basis. The session provides `snapshot()`, `play(loop:)`, `pause()`, `seek(to:)`, `stop()`, and `observe()`. Each command checks that the shared controller still names the session's asset; an older session throws `controllerAssetChanged` rather than controlling a replacement asset. Observation emits source-tagged state snapshots or an asset-change event through a newest-one bounded stream. Cancelling the observation ends forwarding without stopping playback. `.playing` means the playback engine accepted the command according to `AudioPlaybackController`; it is not evidence of audible output or user perception. The host supplies controller ownership, reads authoritative Document state in the injected validator, and owns revocation/stop policy when edits, close, or owner changes occur. The bridge does not implement preview capture, revocable permits, route/interruption handling, or stop barriers.

```swift
let receipt = try startAudition(playbackCandidate, validateCurrentness: validateLiveDocument, controller: controller)
let progress = receipt.session.observe()
// A task may consume `progress`; cancelling that task only cancels observation.
let paused = try receipt.session.pause()
let repositioned = try receipt.session.seek(to: 1.25)
let stopped = try receipt.session.stop()
```

Implementation: `AudioFeature/Sources/AudioFeature/AudioCommittedPlayback.swift`. Automated tests use a fake `AudioPlaybackEngine` to verify WAVE preparation/start ordering, stale-source rejection before prepare, the second validation stop path, session controls/observation, and refusal to control a replacement asset. Real device behavior remains unverified.

### Function source to Fourier series (`AudioFeature`)

`FunctionSourceFourierRequest` combines an existing one-real-parameter `FunctionDefinition`, an explicit finite interval `[lowerBound, upperBound)` designated by the caller as one period, a sample count and maximum sample count, a Fourier order/work budget, and scalar/condition evaluation budgets. The request initializer preflights interval, sample/order, and Fourier work constraints before any expression evaluation.

`FunctionSourceFourierAnalyzer.analyze(_:)` evaluates the existing typed `Expr` through `NumericalComputation.RealScalarEvaluator`; if the function has a typed `Condition`, it uses `RealConditionEvaluator` at every sample. A false condition, unresolved condition, undefined/unsupported/non-finite value, unrepresentable interval sampling, or Fourier analysis failure returns a typed error with the sample index and input when applicable. A result retains the function identity, exact sampled values and interval, discrete domain evidence, Fourier coefficients, reconstruction samples, and fit errors.

```swift
let request = try FunctionSourceFourierRequest(
    function: definition,
    lowerBound: 0,
    upperBound: 1,
    sampleCount: 512,
    maximumSampleCount: 2_048,
    maximumHarmonicOrder: 32,
    maximumMultiplyAccumulates: 2_000_000
)
let result = try FunctionSourceFourierAnalyzer.analyze(request)
let timbre = try AudioTimbre(name: "Function source", series: result.analysis.series)
```

The interval is a caller declaration, not a periodicity proof; the algorithm analyzes the periodic extension of sampled `[lowerBound, upperBound)` values. A condition reported true was observed only at the finite sample points, not proven over the continuous interval. The synchronous `analyze(_:)` call is bounded by explicit sample, per-expression, condition, and Fourier work limits. For longer requests, `FunctionSourceFourierAnalysisJob.start(_:progressIntervalSamples:progressIntervalFourierWork:)` provides a UUID, coalesced `updates` stream, `value()`, and `cancel()`. Updates identify the sampling or Fourier phase and phase-local completed/total work. Cancellation is checked between sample evaluations and by the existing Fourier job; failures retain the phase-local prefix, and partial samples/coefficients are never returned. Dropping the update iterator does not cancel the job; call `cancel()` or cancel a task awaiting `value()` to stop it. The job does not assign physical frequency units to the function parameter or create a playback permit.

```swift
let job = try FunctionSourceFourierAnalysisJob.start(request, progressIntervalSamples: 64)
for await update in job.updates {
    // Sampling/Fourier phase state and coalescible progress.
}
let completeResult = try await job.value()
```

Implementation: `02-Packages/AudioFeature/Sources/AudioFeature/FunctionSourceFourierAnalysis.swift`, reusing `FunctionDefinitions` and `NumericalComputation` plus `AudioCreation.FourierAnalyzer` and `FourierAnalysisJob`. Automated coverage: `FunctionSourceFourierAnalysisTests` checks known cosine coefficients/reconstruction, one-period endpoint policy, true/false/unresolved conditions, undefined values, sample/Fourier budget rejection, complete async results, progress terminal state, and cancellation without partial output.

### Timbre and composition model

- `MusicalTime(ticks:)` uses integer ticks at `MusicalTime.ticksPerQuarterNote` (960); negative positions throw.
- `TimeSignature(numerator:denominator:)` stores a positive numerator and power-of-two denominator.
- `PitchTuning` converts MIDI pitches using an explicit equal-tempered reference; default MIDI 69 is 440 Hz.
- `ADSREnvelope` stores attack/decay/release in seconds and sustain in `[0,1]`.
- `AudioTimbre` has stable `AudioTimbreID`, Fourier series, tuning, and envelope. `renaming`, `replacing(series:)`, `replacing(tuning:)`, `replacing(envelope:)`, and `copy(as:named:)` return validated values.
- `AudioTimbrePresets.builtIn` provides finite Sine, Square, and Triangle starter definitions. Copies become `.userDefined`; preset origin is metadata, not a locked/read-only rule.
- `AudioNote` has stable ID, MIDI pitch, start, positive duration ticks, velocity, nonnegative finite linear `gain`, and an optional note-local `envelopeOverride` (nil inherits the referenced timbre's ADSR). `moving`, `changingPitch`, `changingDuration`, `changingVelocity`, `changingGain`, `changingEnvelopeOverride`, and `copy(as:)` preserve or explicitly replace identity. Older serialized notes without these optional fields decode as gain 1 and inherited envelope.
- `AudioTrack` references one timbre and stores simultaneous notes. `changingTimbre(to:)` returns a validated track with the same identity/notes and a new timbre reference; `inserting`, `replacingNote`, `removingNote`, and `copyingNote` return validated tracks. `copy(as:)` creates a track with a fresh track ID and fresh note IDs while retaining the timbre reference.
- `AudioSong` has stable ID, title, quarter-note BPM, time signature, ordered tracks, and optional `LoopRegion`. `insertingTrack`, `replacingTrack`, `removingTrack`, `movingTrack(id:to:)`, and `reorderingTracks(as:)` return validated song values. Reordering requires an exact permutation of current track IDs; movement uses the final zero-based index. `changingTempo`, `changingTimeSignature`, and `changingLoopRegion` also return validated values. `copy(as:title:)` creates a fresh song ID plus fresh track/note IDs while preserving timbre references, BPM, meter, loop region, note timing, and other musical values.
- `AudioLibrarySnapshot` validates unique timbre/song IDs and all track-to-timbre references. `encodedData()` writes a JSON value archive at schema version 1; `decode(_:)` validates it. `independentCopy()` creates fresh identities for every timbre/song/track/note, remaps each copied track to the corresponding copied timbre, and preserves the composition and synthesis values. Copied timbres have `.userDefined` origin. It does not perform file I/O or commit a Document transaction; a host can persist it through a new library resource.
- Library values support `addingTimbre`, `replacingTimbre`, `removingTimbre`, `addingSong`, `replacingSong`, and `removingSong`; removal rejects a timbre still used by any song track.

```swift
let timbre = try AudioTimbre(name: "Sine", series: series)
let note = try AudioNote(
    midiPitch: 69,
    start: MusicalTime(ticks: 0),
    durationTicks: 960,
    velocity: 100,
    gain: 0.8,
    envelopeOverride: nil // inherit the timbre ADSR
)
let track = try AudioTrack(name: "Lead", timbreID: timbre.id, notes: [note])
let song = try AudioSong(title: "Example", beatsPerMinute: 120, tracks: [track])
let independentArrangement = try song.copy(title: "Example variation")
let snapshot = try AudioLibrarySnapshot(timbres: [timbre], songs: [song])
let independentLibrary = try snapshot.independentCopy()
let restored = try AudioLibrarySnapshot.decode(snapshot.encodedData())
```

Automated `independentCopy()` coverage verifies source/copy ID disjointness at every level, internal timbre-reference remapping, preserved track/note values, that both libraries can coexist in one containing snapshot, and sample-for-sample render equivalence. This is an Audio value-layer clone; it does not by itself create a Notebook module instance or publish a new host resource.

Implementation: `Sources/AudioCreation/MusicModel.swift`, `AudioTimbrePresets.swift`, `AudioLibrarySnapshot.swift`, and `CompositionRender.swift`. Per-note gain multiplies velocity and master gain; the optional envelope override controls that note's attack/decay/sustain/release and scheduled release length without changing the reusable timbre. Automated coverage: tick-to-frame conversion, overlapping notes, note-local gain and envelope rendering, identity-preserving edit/copy, preset origin, reference-safe library mutation, archive round-trip, legacy note decoding defaults, invalid decoded values, and unknown archive version.

#### Host Document history and persistence boundary

The AudioCreation product deliberately does not depend on Document. A host can use `DocumentHistory<AudioLibrarySnapshot>` so one validated audio-library value is the authoring unit for revisioned commit, undo, and redo. Serialize the committed `AudioLibrarySnapshot` with `encodedData()` inside the host's Document/Persistence adapter; restore it with `decode(_:)` and validate references before installing it. The host owns save capture, durable publication, and save acknowledgement. The AudioCreation test target imports `DocumentRuntime` only to verify the history integration; the production target remains Document-free.

```swift
import AudioCreation
import DocumentRuntime

var history = DocumentHistory(content: library)
let base = history.current
let editedTimbre = try timbre.renaming(to: "Edited")
let candidate = try base.content.replacingTimbre(id: timbre.id, with: editedTimbre)
let committed = try history.commit(candidate, basedOn: base.revision)
let archiveBytes = try committed.content.encodedData()
let previous = try history.undo(basedOn: committed.revision)
```

This is value-level history integration, not a filesystem writer or a transactional bridge to Notebook module placement. Automated coverage commits an edit, checks stale-revision rejection, undoes/redoes it, and round-trips the committed audio value archive.

`AudioNoteRenderer.render(note:timbre:beatsPerMinute:sampleRate:maximumFrameCount:maximumSynthesisOperations:masterGain:removeDC:)` and the matching `AudioRenderJob.start(note:timbre:beatsPerMinute:sampleRate:maximumFrameCount:maximumSynthesisOperations:...)` overload provide a direct single-note path. Both delegate to the normal one-track song scheduler, so note start/duration ticks, pitch tuning, envelope override or timbre ADSR, velocity, note gain, DC policy, master gain, Nyquist validation, and synthesis budgets have the same semantics as a song. The async job exposes the standard bounded `AudioRenderUpdate` stream, `value()`, and `cancel()` lifecycle:

```swift
let noteJob = try AudioRenderJob.start(
    note: note,
    timbre: timbre,
    beatsPerMinute: 120,
    sampleRate: 48_000,
    maximumFrameCount: 48_000,
    maximumSynthesisOperations: 1_000_000
)
let notePCM = try await noteJob.value()
```

A timbre audition is an explicit one-note composition so pitch, velocity, duration, tuning, envelope, and tempo remain visible inputs rather than hidden preview defaults:

```swift
let note = try AudioNote(
    midiPitch: 69, start: MusicalTime(ticks: 0), durationTicks: 960, velocity: 112
)
let track = try AudioTrack(name: "Audition", timbreID: timbre.id, notes: [note])
let previewSong = try AudioSong(title: "Timbre audition", beatsPerMinute: 120, tracks: [track])
let job = try AudioRenderJob.start(
    song: previewSong, timbres: [timbre.id: timbre], sampleRate: 48_000,
    maximumFrameCount: 48_000, maximumScheduledNotes: 1,
    maximumSynthesisOperations: 1_000_000
)
let auditionPCM = try await job.value()
```

For a track audition, use `AudioTrackRenderer.render` or `AudioRenderJob.start(track:...)`; for full playback, pass the authored song. Rendered PCM can then follow the WAVE/AudioPlayback path below. The public API does not choose an audition pitch, note length, or velocity on the caller's behalf.

Implementation: `Sources/AudioCreation/AudioNoteRenderer.swift` and the single-note overload in `Sources/AudioCreation/AudioRenderTask.swift`. Automated coverage verifies exact sample equivalence with a one-note song, preservation of a nonzero musical start, note/timbre/master gain and envelope behavior, cancellable-job output equality, frame-budget rejection, cancellation with completed-prefix and terminal-state evidence, invalid tempo, and sub-frame note rejection.

### `AudioSongRenderer.render(...)`

Renders all notes and tracks into one mono Float32 PCM buffer. Music ticks convert to PCM frames only at this boundary, using quarter-note BPM and nearest-away-from-zero integer rounding. Notes too short to occupy one frame fail. Per-note harmonics and ADSR are evaluated in the note's local sample time. Summation is linear; the renderer does not clip or normalize the mix.

```swift
let pcm = try AudioSongRenderer.render(
    song: song,
    timbres: [timbre.id: timbre],
    sampleRate: 48_000,
    maximumFrameCount: 480_000,
    maximumScheduledNotes: 512,
    maximumSynthesisOperations: 50_000_000,
    masterGain: 0.5
)
```

The renderer rejects missing timbres, Nyquist violations, invalid configurations, and exceeded frame/note/operation budgets. A stored loop region does not cause repeated rendering. Implementation: `Sources/AudioCreation/CompositionRender.swift`. Automated coverage: quarter-note duration, polyphonic summation without clipping, ADSR release length, and work-budget rejection.

### `AudioTrackRenderer.render(...)` and `AudioRenderJob.start(track:...)`

Render one authored track at its original song-relative musical positions. Supply the track's timbre, BPM, optional time signature and loop region, frame/operation budgets, and optional master gain/DC policy. The synchronous route returns the complete `PCMBuffer`; the job route exposes the standard bounded progress stream, cancellation, and complete-result-only semantics. A mismatched timbre ID fails as `MusicModelError.missingTimbre`; timing, Nyquist, synthesis-budget, and sample semantics come from the shared song renderer.

```swift
let pcm = try AudioTrackRenderer.render(
    track: track, timbre: timbre, beatsPerMinute: song.beatsPerMinute,
    sampleRate: 48_000, maximumFrameCount: 480_000,
    maximumSynthesisOperations: 50_000_000
)
let job = try AudioRenderJob.start(
    track: track, timbre: timbre, beatsPerMinute: song.beatsPerMinute,
    sampleRate: 48_000, maximumFrameCount: 480_000,
    maximumSynthesisOperations: 50_000_000
)
let asyncPCM = try await job.value()
```

Implementation: `Sources/AudioCreation/AudioTrackRenderer.swift` and the track overload in `Sources/AudioCreation/AudioRenderTask.swift`. Automated coverage compares both routes sample-for-sample with an equivalent one-track song, verifies preserved start offsets and inter-note silence, and checks mismatched timbre rejection.

### `WaveFileEncoder.encode(_:)`

Encodes a complete mono `PCMBuffer` as RIFF/WAVE IEEE Float32 and returns an in-memory `WaveFileArtifact` with `Data`, sample rate, frame count, and encoding tag. The encoder preserves each finite Float32 sample bit pattern and rejects sizes exceeding classic RIFF limits. The host or Export adapter owns destination selection, security scope, and file publication; AudioCreation does not perform file I/O.

```swift
let artifact = try WaveFileEncoder.encode(pcm)
let bytesForHostExport = artifact.data // hand to the host/Export file-publication adapter
```

Implementation: `Sources/AudioCreation/WaveFileEncoder.swift`. Automated coverage checks RIFF/WAVE/fmt/fact/data structure fields and exact sample bytes; a macOS test writes the returned bytes from the test harness, opens them with `AVAudioFile`, and checks exact decoded Float32 values. The App host also provides `AudioWaveFilePublisher.publish(_:to:)` for a caller-selected local `.wav`/`.wave` URL. It writes atomically off the caller's executor and returns the standardized URL and artifact metadata. The host selects the destination and manages security-scoped access. Cancellation before the detached write begins prevents publication; once the atomic write starts, it runs to completion and may publish even if the awaiting task is cancelled. This does not establish third-party decoder compatibility, fsync durability, or target application behavior.

```swift
let artifact = try WaveFileEncoder.encode(pcm)
let receipt = try await AudioWaveFilePublisher.publish(artifact, to: destinationURL)
```

The App publisher is implemented in `eMathica/eMathica/AudioWaveFilePublisher.swift`. Its Swift Testing coverage verifies bytes and metadata at the selected destination, case-insensitive WAVE extensions, atomic replacement, and extension rejection.

### Playback API in `AudioPlayback`

`PlaybackAsset(data:)` accepts an immutable RIFF/WAVE byte value. Create an `AudioPlaybackController` on the main actor, `prepare` an asset, then call `play(loop:)`, `pause()`, `seek(to:)`, or `stop()`. `snapshot()` returns the current asset identity, state, position, duration, and loop policy. `observe()` returns an `AsyncStream<PlaybackSnapshot>` with an immediate initial value and coalesced progress values while playing.

```swift
let asset = try PlaybackAsset(data: waveArtifact.data)
let playback = AudioPlaybackController()
_ = try playback.prepare(asset)
_ = try playback.play(loop: .forever)
let updates = playback.observe()
// for await state in updates { ... }
```

`.repeatCount(n)` means n additional full-asset repetitions. Playback uses an AVAudioPlayer adapter on macOS/iOS; the public API does not expose AVFoundation types. It controls one loaded asset per controller: preparing a different asset while it is playing, paused, prepared, or completed throws `transportBusy`; stop the current asset first. An invalid loop count is rejected before transport mutation. Restarting a completed asset seeks to its beginning only for an accepted start; if the engine rejects the restart, the completed position is restored. Looping applies to the full supplied asset. To loop a musical region, render that region as a cropped asset, then encode and play it:

```swift
let regionPCM = try AudioSongRenderer.render(
    song: song, timbres: timbres, sampleRate: 48_000,
    maximumFrameCount: 240_000, maximumScheduledNotes: 10_000,
    maximumSynthesisOperations: 10_000_000, region: loopRegion
)
let regionWave = try WaveFileEncoder.encode(regionPCM)
let asset = try PlaybackAsset(data: regionWave.data)
```

Implementation: `02-Packages/AudioPlayback/Sources/AudioPlayback/AudioPlaybackController.swift`. Automated coverage includes five fake-engine tests for prepare/control/seek/repeat, invalid requests, ordered idle/prepared/playing/paused/seek/stopped observation, failed-prepare preservation, and completed-position preservation on invalid/rejected restart, plus a macOS test that feeds a 100 ms digital-silence PCM16 WAVE through the default AVAudioPlayer adapter's prepare, start, pause, and stop commands. An App integration test also prepares a generated Float32 WAVE and checks asset ID, duration, and position. Platform command acceptance does not prove audible output or physical-device routing; iOS runtime/test execution, route/interruption behavior, and iOS audio-session policy remain unverified/host-owned.

## Supporting public result and state types

- Waveform preview: `WaveformBucket` contains a half-open `frameRange`, minimum, and maximum sample. `WaveformError` reports an invalid bucket count or the index of a non-finite sample. `WaveformDownsampler.envelope` returns display summaries, never resampled playback PCM.
- General-window spectrum: `SpectrumWindow` is `.rectangular` or `.hann`; `SpectrumBin` contains bin index, frequency, coherent sinusoid amplitude, and phase; `AudioSpectrum` contains sample rate, frame count, selected window, and ordered bins. `SpectrumError` distinguishes invalid sample rate/frame count/bin count/budget, exhausted work budget, and non-finite input index.
- Fourier analysis progress: `FourierAnalysisPhase` identifies validating samples, calculating coefficients, reconstructing, or measuring error. `FourierAnalysisJobState` is running/completed/cancelled/failed. `FourierAnalysisUpdate` provides phase-local completed/total work and fraction. `FourierAnalysisTaskError` reports cancellation or Fourier failure with phase-local prefix evidence.
- Offline render progress: `AudioRenderJobState` is rendering/completed/cancelled/failed; `AudioRenderUpdate` contains completed and total output frames plus fraction; `AudioRenderTaskError.cancelled` includes the completed prefix and total. These states are yielded through `AudioRenderJob.updates`; cancellation returns no partial PCM.
- PCM measurements: `PCMLevelMeasurementError.invalidMaximumSampleMagnitude` rejects a negative or non-finite caller-supplied sample threshold.
- Song identity and timbre provenance: `AudioTrackID` and `AudioNoteID` are UUID-backed stable identities. `AudioTimbreOrigin` distinguishes `.builtInPreset` from `.userDefined`; it records provenance and does not lock preset values.
- WAVE output: `WaveFileArtifact.Encoding.ieeeFloat32Mono` names the exact encoded format. `WaveFileError` reports classic RIFF size overflow or sample-rate bounds. `WaveFileEncoder.encode(_:)` returns bytes and metadata only; the host or Export layer publishes them.
- Render cache: `AudioRenderCacheKey.TimbreBinding` pairs a timbre ID/value for canonical key construction. `AudioRenderCacheError` reports invalid capacity or PCM metadata that disagrees with the key. `AudioRenderCacheStoreResult` is `.stored` or `.notStoredOverCapacity`; `AudioRenderCacheStatistics` exposes entry/frame counts and hit/miss totals. A declined cache admission still returns successful render PCM.
- Function-source analysis: `FunctionSourceDomainEvidence` is `.noCondition` or `.observedTrueAtEverySample(count:)`, explicitly finite-sample evidence. `FunctionSourceFourierResult` retains function identity, interval, exact samples, that evidence, and Fourier analysis. `FunctionSourceFourierError` reports invalid definition/interval/budget, unrepresentable sampling, false/unresolved conditions, scalar evaluation failure, Fourier failure, or unexpected failure. `FunctionSourceFourierJobPhase` names sampling or a Fourier phase; `FunctionSourceFourierJobState` is running/completed/cancelled/failed; `FunctionSourceFourierUpdate` reports phase-local progress; `FunctionSourceFourierJobError` retains cancellation/failure prefix evidence.
- Captured render results: `AudioPreviewSongCaptureError.songNotFound` identifies a missing selected song. `AudioPreviewSongRenderResult` pairs complete PCM with its revocable capture. `AudioCommittedSongRenderResult` pairs PCM with its Document basis. Currentness validation is point-in-time; it is not a durable lease or quality approval.
- Playback observation: `PlaybackAssetID` is a UUID-backed asset identity; `PlaybackLoopPolicy` is once, finite repeat count, or forever; `PlaybackStatus` distinguishes idle, prepared, playing, paused, stopped, and completed. `AudioCommittedPlaybackEvent` reports source-basis-tagged state or controller asset change. `AudioPreviewPlaybackEvent` reports accepted-candidate-tagged state or revocation; `AudioPreviewPlaybackRevocationReason` identifies permit revocation or controller asset change. These are command/engine snapshots, not proof of audible output.
- PCM assessment: `AudioPCMQualityAssessmentError` reports no criteria or invalid requested bounds/dimensions. `AudioPCMQualityCriterionStatus` is `.notChecked`, `.unknown`, `.passed`, or `.failed`; `AudioPCMQualityAssessment.adjacentSampleStep` gives the requested adjacent-step outcome. `allRequestedCriteriaPassed` does not assert any criterion the target did not request.

### Public value fields

- `AudioTimbreID`, `AudioTrackID`, `AudioNoteID`, `AudioSongID`, and `PlaybackAssetID` expose UUID `rawValue`s; callers should use the typed ID for comparisons and references.
- `FourierAnalysis.reconstructedSamples` is the sample-aligned series reconstruction. `AudioRenderUpdate.completedFraction`, `FourierAnalysisUpdate.completedFraction`, `FunctionSourceFourierUpdate.completedFraction`, and `AudioPreviewSongRenderUpdate.completedFraction` are progress fractions in `[0, 1]` for their reported work.
- `PCMLevelMeasurements` reports optional `samplePeak`, `arithmeticMean`, and `rootMeanSquare`, plus `sampleCountAboveMagnitudeLimit` and its derived `exceedsMagnitudeLimit`. `AudioPCMQualityAssessment` returns the same optional measurements, optional threshold count, and independent `sampleMagnitude` / `absoluteMean` criterion statuses; absent measurements remain `nil` and unrequested/incomplete criteria retain their documented status.
- `PitchTuning.referenceMIDINote` and `referenceFrequencyHz` define the tuning reference. `ADSREnvelope.attackSeconds`, `decaySeconds`, `sustainLevel`, and `releaseSeconds` are its four stage values; `.flat` is the immediate full-level envelope. `AudioSong.timeSignature` carries numerator/denominator independently of BPM and tick position.
- `FunctionSourceFourierRequest.scalarEvaluationBudget` and `maximumConditionNodes` bound typed source evaluation. `FunctionSourceFourierResult.functionIdentity`, `inputSamples`, and `domainEvidence` identify the analyzed definition, retain the exact sampled values, and state only finite-point condition evidence.
- `AudioPreviewSongCapture.callbackBasis`, `AudioCommittedSongCapture.callbackBasis`, `AudioTimbreEditCandidate.callbackBasis`, `AudioCommittedPlaybackCandidate.callbackBasis`, and `AudioCommittedPlaybackEvent.callbackBasis` carry the Document runtime/revision basis used for stale-result checks; these are point-in-time qualification values, not durable leases.
- `Operation.requestedFrameCount` is present for frame-bounded render cache operations. `AudioRenderCacheStatistics.entryCount`, `cachedFrameCount`, `hitCount`, and `missCount` report current in-memory cache usage and counters.
- `PlaybackSnapshot.assetID` is optional when no asset is loaded; `currentTime` is the engine-reported asset position in seconds; `loopPolicy` is the current whole-asset repeat policy. `AudioLibrarySnapshot.currentSchemaVersion` names the supported value archive schema.

### Additional public enum cases

These exact cases complement the typed error, task-state, and playback-state summaries above:

- `FourierError`: `.invalidHarmonicOrder(Int)`, `.duplicateHarmonic`, `.nonFiniteCoefficient`, `.invalidAmplitudePhase`, `.invalidSampleCount`, `.invalidOrder`, `.orderExceedsResolvableRange`, `.nonFiniteSample(Int)`, `.invalidNormalization`, `.renderBudgetExceeded`, `.invalidAudioFormat`, and `.harmonicAtOrAboveNyquist(order: Int)`.
- `MusicModelError`: `.negativeMusicalTime`, `.invalidTimeSignature`, `.invalidTuning`, `.invalidPitch(Int)`, `.invalidEnvelope`, `.emptyTimbreName`, `.invalidNoteDuration`, `.invalidVelocity(Int)`, `.invalidNoteGain`, `.duplicateNoteIdentity`, `.duplicateTrackIdentity`, `.invalidTrackIndex(Int)`, `.trackOrderMismatch`, `.invalidLoopRegion`, `.invalidTempo`, `.missingTimbre(AudioTimbreID)`, `.noteNotFound(AudioNoteID)`, `.trackNotFound(AudioTrackID)`, `.invalidRenderConfiguration`, `.renderBudgetExceeded`, and `.timeResolutionTooCoarse(AudioNoteID)`.
- `SpectrumError`: `.invalidSampleRate`, `.invalidFrameCount`, `.invalidBinCount`, `.invalidBudget`, `.budgetExceeded`, and `.nonFiniteSample(Int)`. `WaveformError` is `.invalidBucketCount` or `.nonFiniteSample(Int)`.
- `WaveFileError`: `.sizeExceedsRIFFLimit` and `.sampleRateOutOfRange`. `AudioLibraryError`: `.duplicateTimbreIdentity`, `.duplicateSongIdentity`, `.missingTimbre(AudioTimbreID)`, `.unsupportedSchemaVersion(Int)`, and `.timbreInUse(AudioTimbreID)`.
- `FunctionSourceFourierError`: `.invalidFunctionDefinition`, `.invalidPeriodInterval`, `.invalidBudget`, `.periodNotRepresentableAtRequestedSampleCount`, `.conditionObservedFalse(sampleIndex: Int, input: Double)`, `.conditionUnresolved(sampleIndex: Int, input: Double, result: RealConditionEvaluation)`, `.functionEvaluationFailed(sampleIndex: Int, input: Double, result: RealScalarEvaluation)`, `.fourierAnalysisFailed(FourierError)`, and `.unexpectedFailure`. `FunctionSourceFourierJobPhase.fourier(FourierAnalysisPhase)` identifies the delegated analysis phase; job errors include `.invalidProgressInterval`, `.sourceFailed(FunctionSourceFourierError, completedWorkUnits: Int, totalWorkUnits: Int)`, and `.fourierFailed(FourierError, phase: FourierAnalysisPhase, completedWorkUnits: Int, totalWorkUnits: Int)`.
- `AudioPCMQualityAssessmentError`: `.noCriteriaRequested`, `.invalidExpectedSampleRate`, `.invalidExpectedFrameCount`, `.invalidMaximumAbsoluteMean`, and `.invalidMaximumAdjacentSampleStep`.
- `AudioPlaybackError`: `.invalidAudioAsset`, `.noPreparedAsset`, `.invalidLoopCount(Int)`, `.invalidSeekTime`, `.engineRejectedStart`, and `.enginePreparationFailed(String)`. `AudioPreviewPlaybackError` includes `.noActiveEdit`, `.wrongEditSession`, `.noAcceptedCandidate`, `.operationSuperseded`, `.previewValidationPending`, `.sessionEnding`, and `.editSessionActive`; `AudioPreviewPlaybackRevocationReason.previewPermitRevoked` identifies that revocation cause.
- `AudioRenderCacheKey.Operation.harmonicSeries` identifies a single-series render cache operation; `.song` identifies an immutable song/timbre render including its `removeDC` policy.

## Errors, state, and ownership

AudioCreation calls throw typed `FourierError`, `FourierAnalysisTaskError`, `MusicModelError`, `AudioLibraryError`, `WaveFileError`, and `AudioRenderTaskError` values for invalid definitions, missing references, unresolvable order, invalid sample data, unsupported archive version, operation-budget exhaustion, RIFF size limits, harmonics at or above Nyquist, and task cancellation/failure with completed-prefix evidence. AudioPlayback calls throw `AudioPlaybackError` for invalid assets, busy transports, invalid seeks/repeat counts, and engine failures. Document authoring calls throw `DocumentAuthoringRuntimeError` for active/missing/mismatched sessions, pending preview validation, missing accepted candidates, revoked captures, or a closed runtime; validation closures propagate their typed domain error. `AudioPreviewPlaybackCoordinator` adds owner/session, pending-validation, superseded-work, preparation, session-ending, and stale-playback-handle errors through `AudioPreviewPlaybackError`, while forwarding `AudioPlaybackError` and Document errors. Preview task cancellation returns `.cancelled`; a validation failure preserves the prior accepted candidate and permit. Playback, render, and analysis updates use bounded `AsyncStream`s with coalesced progress. AudioCreation jobs expose UUIDs and explicit cancellation, but no task registry. `AudioFeature.AudioRenderCache` is an in-memory bounded PCM value cache; the caller owns input values and returned analysis/PCM arrays, and neither `FourierAnalysis` nor `PCMBuffer` is a durable file resource handle. Codable models are serializable values, but durable Document save/reload is not wired.

## Not yet implemented

AudioFeature can capture committed songs and accepted whole-value `AudioLibrarySnapshot` previews, render fixed candidates, and revalidate revocable permits. `AudioPreviewPlaybackCoordinator` supplies a tested owner-scoped MainActor boundary: candidate replacement/commit/cancel/close stops playback before revoking the private Document preview; late renders/starts are generation-checked; a final permit check is followed by synchronous prepare/start; stale session controls are rejected and observation reports revocation. All author and playback mutations must use this coordinator for those guarantees. The App composition factory gives it the same controller used for committed playback, centralizing transport state without establishing audio-session policy or audible output. General resource-closure capture and target quality acceptance remain absent. The App host has a separate tested coordinator for publishing one Audio library version through a Notebook snapshot; it is not an AudioFeature/Document authoring transaction, a general cross-domain transaction, or a durable-save guarantee. Device route/interruption notifications, seamless hardware replacement, and real-device stop latency remain unverified. WAVE file publication belongs to the host or Export adapter; AudioCreation returns bytes only. Cache invalidation exists for exact request keys and all entries. Region playback is implemented as offline cropping followed by full-asset looping; the player has no arbitrary in-place region seek/loop API. The current versioned JSON snapshot is not a Document persistence adapter, and WAVE bytes or fake-engine `.playing` state do not prove audible output.

## Notebook host integration

The App target's `AudioNotebookModuleAdapter` (`eMathica/eMathica/AudioNotebookModuleAdapter.swift`) embeds an Audio library as a Notebook module through a host-owned `NotebookResourceReference`. `AudioNotebookBackendComposition(libraryRootURL:)` (`eMathica/eMathica/AudioNotebookBackendComposition.swift`) creates the file store, registers the adapter in a fixed `NotebookModuleCatalog`, and owns one App-scoped `AudioPlaybackController` using AudioPlayback's AVAudioPlayer engine. Feature owners can retrieve the composition from `EnvironmentValues.audioNotebookBackend`; `makePreviewPlaybackCoordinator(library:renderService:)` connects preview revocation to that same transport. This centralizes transport state without adding audio-session/route policy or audible-output validation. Create a module instance using `moduleConfiguration(for:)`, then let Notebook resolve the exact resource and call `load`. The App-owned `AudioNotebookLibraryFileStore` (`eMathica/eMathica/AudioNotebookLibraryFileStore.swift`) implements `AudioNotebookLibraryResourceProvider` and supplies `create(_:)`, `publish(_:updating:)`, `loadAudioLibrary(for:)`, and `deleteLibrary(referencedBy:)`. Each publish writes a versioned JSON snapshot under a UUID-derived path; updating requires a previously published base version and returns a new resource reference while previous versions remain readable. Invalid resource keys return `.unknown`, removed versions `.missing`, and unreadable/oversized archives return a diagnostic instead of an empty library. For loaded modules, `observeLibraryContent(instanceID:)` replays/publishes resource revisions and `loadedLibrary(for:)` returns the full current value; the App persistence coordinator updates that value after commit/undo/redo only if the loaded session still names the expected prior resource. `AudioNotebookPersistenceCoordinator.copyAudioLibraryIndependently(to:at:as:basedOn:)` is the host path for an independent Notebook copy: it loads the exact source resource, calls `AudioLibrarySnapshot.independentCopy()`, allocates a fresh Audio resource and module ID, adds the instance to the requested page, and publishes it through an exact-basis Notebook snapshot save. A failed snapshot save deletes the newly allocated library; the returned result carries the committed snapshot, instance ID, and resource. This operation does not change the generic adapter's copy capability declaration. The host chooses the store root URL and owns its access scope. File publication and Notebook replacement provide a logical visibility transaction, without fsync durability or cross-process compare-and-swap.
