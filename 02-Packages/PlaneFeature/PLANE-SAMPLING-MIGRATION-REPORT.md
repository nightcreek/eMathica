# Plane Sampling Contract Migration Report

**Date:** 2026-10-28
**Branch:** `nightcreek/sampling-autonomous-optimization`
**Recovery point:** `95a65170` — `Prevent diagnostics from satisfying curve bounds`

## Outcome

**Conditional — Plane's production Sampling path has been fully replaced with the public `CurveSamplingContractRequest` / `PiecewiseCurveSamplingContractRequest` contracts and native producer results.** Plane production sources no longer reference the legacy `CurveSamplingRequest`, `CurveSamplingResult`, or legacy piecewise request/result types. Plane no longer stores a mapped legacy result alongside contract geometry. The legacy API remains available in Sampling for other consumers, and old long-running Plane research fixtures remain opt-in historical experiments; neither is a Plane production route.

The public Sampling facade still uses the existing producer internally. This migration did not add a second algorithm or an ongoing dual-run switch. D06/D07 status and SpaceFeature were not changed.

## Audit and admission

The audited path is:

`Formula / FunctionDefinition → Plane request construction → evaluator capability → Sampling producer → Plane freshness acceptance → Canvas projection → Plane plot`

- Explicit, parametric, polar, and piecewise definitions now construct native requests. The Apple Plane model continues to own scheduling and freshness checks.
- Source identity/revision, evaluator identity/revision/method, request identity, domain/condition, and view snapshot participate in Plane's acceptance basis. Coordinator generation and cancellation checks continue to reject stale or late results after edits, deletions, policy changes, and viewport changes.
- Sampling returns native geometry, branch status, parameter coverage, diagnostics, evidence, assessment, budget counts, and provenance. Piecewise results preserve branch identities and share the request budget.
- Unknown conditions and unexecuted regions do not become connections. Confirmed discontinuities retain separate segments. Partial results remain candidates for Plane acceptance and display according to Plane state; a quality assessment does not grant freshness.
- Canvas now receives coverage atoms, quality assessment facts, diagnostic codes, provenance, and native segments. It does not manufacture a mathematical proof. A follow-up regression found and fixed branch identity being lost in Canvas projection.
- A finite diagnostic cannot be promoted to an error bound by lowering the caller's evidence threshold. Matching viewport-pixel evidence can meet a pixel target; pixel evidence does not certify world-distance or end-to-end Binary64 accuracy.
- Keyboard-triggered formula updates, request competition, viewport resampling/reprojection, deletion, and late completion were exercised in core and Apple tests. Persistence/reopen is not claimed by this migration validation.

Admission passed for the Plane needs above. The app path did not require a change to mathematical-definition authority or transfer of freshness ownership to Sampling.

## Legacy path disposition

| Former Plane path | Disposition |
|---|---|
| Explicit live function sampling | Replaced with native curve contract result and Plane acceptance |
| Parametric and polar consumers | Replaced; native geometry/evidence and partial status projected to Canvas |
| Piecewise/Cases consumer | Replaced with native piecewise request/result; branch identity preserved through Canvas |
| Canvas legacy result adapter | Removed from Plane projection; Canvas accepts display facts only |
| Live async task, fallback, and acceptance state | Converted to contract-native results; latest-wins remains Plane-owned |
| Legacy Sampling API | Retained in Sampling for consumers outside Plane |
| Long-duration legacy Plane research tests | Kept as opt-in historical research fixtures and excluded from normal migration regression; not represented as current-path validation |
| Plane request-local memo characterization | Converted to a native Piecewise contract request/result; its differential check compares branch geometry, execution state, evaluation count, and refinement count rather than random evidence IDs |

## Validation

### Regression suites

Ran `scripts/sampling-regression.sh -c debug` after the final Sampling contract changes: **33/33 passed**. Coverage includes explicit/parametric/polar/piecewise entrypoints, coverage partitions and exclusions, unknown and undefined regions, singularities, evidence matching, budget/cancellation, continuation, duplicate branch identity, floating-point resolution, and interval-bound fixtures.

Ran `scripts/plane-sampling-regression.sh debug` after the final Plane/Canvas changes:

- Plane consumer/coordinator/presentation: **24/24 passed**.
- Product plot frame freshness and interaction: **30/30 passed**.

Ran `scripts/plane-sampling-regression.sh release`:

- Plane consumer/coordinator/presentation: **24/24 passed**.
- Product plot frame freshness and interaction: **30/30 passed**.

Both runs include deterministic late-result rejection, definition and evaluator revision changes, condition changes, viewport changes, deletion, fallback status, explicit/polar/parametric/piecewise projection, and paired migration measurements.

The Sampling Release regression previously passed **33/33** against the final native contract implementation. The subsequent change only corrected the Plane Canvas branch projection and its Plane expectation; Sampling code did not change afterward.

### App and platform evidence

- The macOS `eMathica` scheme built successfully with `xcodebuild` using the isolated derived-data directory `/tmp/emathica-plane-sampling-migration-derived`.
- Launched that exact build, opened Plane, entered and confirmed an edit, observed a semantic-rejection state retain the previous accepted definition, removed the rejected staged token, then observed `current` and a completed sampling duration in the window. Closed only the temporary app process launched from that derived-data path.
- Apple product tests ran on macOS. iPadOS/device execution and a save-close-reopen persistence cycle were not run; those are the reason for **Conditional** rather than an unconditional platform-wide claim.
- The shell build emitted existing warnings in MathKeyboard and test helpers; they did not fail the build or these suites.

### Follow-up: initial viewport-resize race

An independent Data/App review reported `failureWithoutFallback` while the window resized. Reproduction in this worktree found the precise startup race: the first view-size callback could cancel the constructor's sampling task before its definition reached the coordinator; Plane's replacement viewport task then called `updateSamplingPolicy`, which threw `noCurrentDefinition`. The viewport path now re-admits the same current FunctionDefinition basis with the new view basis through `acceptDefinition`.

The new deterministic Apple regression first failed with `samplingWithoutFallback` and no current ticket, then passed after the fix. The full Plane regression now passes in Debug and Release: **24 Plane consumer/coordinator tests and 31 Apple plot/freshness tests** per configuration. A rebuilt macOS App cold-start in Plane now reaches `current` without a keyboard edit; the window still shows `sampling —` for this resize-first route because that path does not currently fill the timing label. The accepted current graph is confirmed by the Apple regression, which checks the active view basis and source identity. This fixes the reported failed Plane scenario, but does not demonstrate concurrent Data CPU training in this App.

### Performance and tradeoff

The paired Release fixture used the same x² expression, evaluator, budget, and request shape over 31 alternating legacy/native-contract runs. Both routes produced 17 evaluations and 17 points; the native result's quality remained `unknown` because the target required stronger evidence than the available producer supplied.

| Route | Median | P95 |
|---|---:|---:|
| Legacy direct Sampling API | 0.011791 ms | 0.031208 ms |
| Native contract API | 0.033625 ms | 0.091833 ms |

For this small fixture, the native contract route cost about **2.85× median** and **2.94× P95** (roughly +0.0218 ms median). This is a measured migration overhead, not a general prediction: contract validation, coverage/evidence mapping, and result construction add work. The absolute cost is small in this local microbenchmark. The run does not establish a geometry-accuracy improvement; the two paths matched evaluation and point counts, and the test asserts equivalent geometry/status. It does not measure peak memory or claim an application-wide frame-time change.

The repeated three-branch trig characterization also ran through the native Piecewise contract in Debug. Both memo-off and memo-on executions made 238 evaluator callbacks per run and retained identical geometry and counts. The observed median was 175.39 ms without memo and 184.53 ms with the local memo; this fixture provides no evidence for retaining that memoization strategy as a speed optimization.

## Known limits

- The producer's geometric estimates are not an end-to-end proof of Binary64 evaluator accuracy. Only producer evidence whose method, metric, frame/view, branch, and covered atom match the target can satisfy that target.
- Functions outside the supported symbolic/interval analysis remain conditional or unknown. Sparse observations cannot guarantee detection of arbitrary narrow features or oscillations.
- Cooperative cancellation limits waste but does not replace Plane's generation and basis checks.
- iPadOS device behavior, persistence/reopen, and long-duration research benchmark coverage were not run. Research fixtures excluded from normal regressions must stay labeled as such.

## Reproduction

From the repository root:

```sh
scripts/sampling-regression.sh -c debug
scripts/plane-sampling-regression.sh debug
scripts/plane-sampling-regression.sh release
xcodebuild -project eMathica/eMathica.xcodeproj -scheme eMathica -configuration Debug -destination 'platform=macOS' -derivedDataPath /tmp/emathica-plane-sampling-migration-derived build
```

The cost comparison is `planeNativeContractPathPreservesLegacyGeometryAndReportsPairedCost` in `PlaneSamplingMigrationCostTests.swift`; the test prints the raw fixture medians/P95 and verifies equivalent output. Keep in mind that benchmark timings vary with machine load.

## Integration follow-up: 2026-11-26

The full-project integration resumed the staged Sampling merge and aligned every Plane production consumer with the public contract. `Sampling/Design.md` now identifies Plane's current contract path and retains Legacy overloads only for compatibility, differential research, and historical benchmark consumers. A stale Plane `CurveSamplingResult` observation DTO was replaced with contract coverage atoms, evidence, diagnostics, quality assessments, and native status/provenance. Contract request cancellation remains Plane-owned; budget exhaustion with qualified segments is accepted as a current partial, while a zero-refinement result with no segments remains an explicit budget failure and is not rendered as invented uniform geometry. Plane derives the real continuous domain `x > 0` for self-power `x^x` and passes that condition through the normal Sampling contract evaluator.

Validation in the integrated worktree, before committing the Sampling merge:

- `swift test --package-path 02-Packages/Sampling`: **293 tests passed** (about 649 seconds).
- `swift test --package-path 02-Packages/PlaneFeature`: **105 tests in 11 suites and 61 tests in 3 Apple suites passed**.
- `xcodebuild -project eMathica/eMathica.xcodeproj -scheme eMathica -configuration Release -destination 'platform=macOS' ... build`: **BUILD SUCCEEDED**.
- `xcodebuild test ... -only-testing:eMathicaTests`: **179 passed, 0 failed** on macOS 27.2.
- The Plane Sampling inspection controller suite was also rerun independently: **10 passed**; it verifies that plugin records use native coverage/evidence/diagnostic/assessment facts rather than legacy sample-observation events.

The App unit-test run launched its test host, but did not launch the production app as a visible window. App UI tests, iPadOS/device execution, persistence/reopen, and long-duration research fixtures were not run. The test commands and Release build log were stored under `/tmp` and `/private/tmp`; the raw Sampling result remains in the repository's versioned experiment history.

## Git state

This work is isolated on `nightcreek/sampling-autonomous-optimization`. `95a65170` is the pre-migration recovery point. The migration commit is `2010eaf6` (`Migrate Plane sampling to native curve contracts`); the follow-up cold-start race fix is `b670cf00` (`Re-admit Plane definition during initial viewport resize`). The final report/evidence update is committed separately after the rebuilt App window check; no merge or push is performed.
