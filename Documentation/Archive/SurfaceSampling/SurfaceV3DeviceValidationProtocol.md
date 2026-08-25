# Surface Sampling V3 — Device Validation Protocol

## Scope and truth conditions

> Status update (Phase 8A-2.5A): the V1/V2 product runtime has been removed.
> `v3Runtime` is now the only surface runtime; `EMATHICA_SURFACE_RUNTIME_MODE`
> is no longer read, and `v3Shadow`/`v2Validation`/`legacy` modes no longer
> exist. The paragraphs below that describe the two-path comparison are kept
> as historical context for archived logs.

This protocol supports one product path: `v3Runtime`, where V3 is the renderer
writer through the validated V3 artifact bridge. In a Debug build the V3 trace
is enabled by default and can be overridden with `EMATHICA_SURFACE_V3_TRACE`.
The V3 trace must contain `[SurfaceRuntimeV3Writer] disposition=published` and
a V3 `rendererBoundary` record with `rendererWriter=v3Runtime`,
`v3RendererIntegration=available`, and `metalClipping=available`.

All trace records begin with `[SurfaceV3Trace]` followed by JSONL.  Save the
complete console log; do not hand-copy individual counters.

## One-pass device procedure

1. Launch with the two environment variables above and enter Space with
   `z=sin(x*y)`. Wait until it settles, then leave it idle for five seconds.
2. Rotate horizontally, vertically, obliquely, near top-down, then return to
   the initial direction for about ten seconds total.  This produces
   `cameraInvariant`; it must show zero V3 sampling/generation/mesh/artifact
   deltas.
3. Make a small mathematical zoom that stays inside the active whole-block
   set.  This must produce `sameBlockSetInvariant` with generation type
   `none`, zero sample evaluations, and zero mesh rebuilds.
4. Continue mathematical zoom/pan until only a small ring of sampling blocks
   is crossed.  Check `deltaInvariant`: retained blocks must not be resampled
   and retained fragments must be reused.
5. Continue until `SamplingTickScale` changes.  The current shadow harness
   explicitly reports the absence of visible-artifact and cross-identity
   canonical-cache proof; treat this as `NOT IMPLEMENTED`, not as a pass.
6. Return to the region from step 3.  The current sample LRU remains visible
   in `sampleCache`; a returned-set trace reports mesh-LRU absence as
   `NOT IMPLEMENTED` rather than fabricating reuse.
7. Inspect `sin(x*y)` closely at outer edges and transitions for cracks,
   holes, serration, flicker, or popping. Repeat steps 1–7 for `z=0`,
   `z=x^2+y^2`, `z=sin(x)sin(y)`, `z=1/(x^2+y^2+0.1)`,
   `z=sqrt(1-x^2-y^2)`, and `tan(x)`. Special paths that defer are expected
   to record a truthful deferred outcome; they are not a successful render.

## Offline summary

From `SharedLibraries/EMathicaSamplingEngine` run:

```sh
swift run SurfaceV3TraceAnalyzer /absolute/path/to/device-log.txt
```

It emits a machine-readable `V3 Device Validation Summary` including Camera,
same-block, delta, LRU, tick-scale, and topology verdicts plus the latest
available cache/mesh/frame fields. It additionally reports sampling-context,
generation-lifecycle, V3-renderer, Metal-clipping, and frame-timing verdicts.
`notObserved` means the required scenario was not recorded; it is neither a
pass nor a failure. `notImplemented` means the trace recorded a known missing
V3 capability; `notApplicable` means the question belongs to a V3 renderer
writer while this run intentionally used the V3 shadow sampler. Neither state
is a pass.

Every mathematical viewport refresh must emit `samplingContext` with the
canonical active-block-set signature and whether it equals the preceding set.
Every V3 generation path must emit `generationLifecycle` (`published`,
`noWorkReuse`, cancellation/deferred/rejection) with cumulative lifecycle
counters. These two records make missing or stale device scenarios diagnosable
instead of inferring them from an FPS overlay.

The optional geometric T-junction trace audit has a bounded work budget. For
large meshes its `tJunctionCount` is `notObservedWorkBudget`; this means the
canonical topology admission passed but the deliberately O(E×V) geometric
debug scan was skipped so it cannot delay artifact publication. It is not a
claim that the large-mesh scan passed.

## Return to the engineering task

Provide the complete log, a settled `sin(x*y)` screenshot, a post-rotation
screenshot, close screenshots of any crack/hole, the FPS/frame-interval HUD,
and (if practical) a short recording covering rotation and mathematical zoom.
Also state whether rotation, zoom, or tick changes felt stalled and whether
you saw artifact popping. Do not summarize counters manually.

## Known, intentionally disclosed limits

- `v3Shadow` deliberately does not own the product renderer. In `v3Runtime`,
  V3 owns the visible primitive writer and DisplayCube clipping is activated
  in the existing Metal host, but GPU resource replacement, upload bytes, and
  frame timing remain `notInstrumented` until Metal-host telemetry is bridged
  into V3 JSONL.
- The current dyadic cache key includes sampling identity. Cross-tick-scale
  canonical reuse is therefore not proven and is reported as `NOT IMPLEMENTED`.
- The sample LRU is instrumented; an LRU for removed mesh fragments is not yet
  implemented and is reported as such.

---

# Phase 8A-4 — Device Validation Results (Progressive Zoom Pipeline)

> Executed on physical iPad Pro 11-inch (4th generation), DEBUG build, with
> `EMATHICA_SURFACE_RUNTIME_MODE=v3Runtime`, `EMATHICA_SURFACE_V3_TRACE=1`,
> `EMATHICA_RENDER_TRACE=1` injected at launch via
> `devicectl device process launch -e` with `--console` capture. No code was
> modified during validation. Since Phase 8A-3A.4, Metal-host telemetry is
> bridged into V3 JSONL as `drawableTelemetry` / `frameSummary` /
> `rendererTelemetry` (the coordinator-side `rendererBoundary` record still
> truthfully reports `notInstrumented` for its own GPU fields).

## Session 1 — Case A (first load `z=x²+y²`) + Case B (zoom out `[-5,5]→[-20,20]→[-40,40]`)

Log: `/tmp/eMathica-device-run.log` (892 V3 records, 153 drawable requests).

| Observation | Verdict | Evidence |
| --- | --- | --- |
| Camera-aware preview ordering | PASS | `previewPriority` rank 0–3 at `dist=0.707` (center band), rank 4+ at `dist=1.581` (near) |
| First load coverage | PASS | `generationPlan` `coverageExpansion`(100 blocks)+`full`, `priorityPolicy=cameraDistanceFirst` |
| Zoom keeps old surface | PASS | `generationDeltaInvariant=pass`, `sameBlockSetInvariant=pass` (retained blocks not resampled) |
| Zoom fills new area block-by-block | PASS | `viewportCoverage` missing `140→252→0`; zoom window center-band blocks ranked first |
| No blank gaps | PASS | user reported none; `missing=0` at settle; `metalClipping=pass`, `topology=pass`, `frameTiming=pass` |
| Drawable health | See verdict below | first window `req=33 success=30 nilFail=3`; windows 2–5 `120/120` success, `nilFail` flat |

## Session 2 — zoom in first, then zoom out (shrink `[-5,5]→[-1.03,1.03]`, expand back to `[-9.77,9.77]`)

Log: `/tmp/eMathica-device-zoominout.log` (1162 V3 records, 363 drawable requests).

| Observation | Verdict | Evidence |
| --- | --- | --- |
| Zoom-in shrink is clean | PASS | `viewportCoverage` `missing=0` throughout shrink (inner region fully covered); no stale outer artifacts |
| Zoom-out re-expands progressively | PASS | `missing` `160→48→128→180→0`, all `coverageExpansion` + `cameraDistanceFirst` |
| Preview shells counted during re-expansion | PASS | one `drawableTelemetry` window reported `previewObj=180` with `tri=47232` (the re-expansion peak) |
| Re-covered blocks reuse | DISCLOSED | `meshReuseRate=0` — re-expanded blocks are re-sampled; mesh LRU is `NOT IMPLEMENTED` |
| Drawable health | See verdict below | `nilFail` flat at 3 across all 12 windows; 330 subsequent requests with 0 failures |

## CAMetalLayer `nextDrawable returning nil` verdict

Across both sessions the only nil failures are **3, all confined to the launch
window (the first 33 drawable requests)**; every subsequent request — including
the heaviest zoom churn (127–140 buffer replacements/window, up to 709 KB
upload/window, 20 fps interaction, one 125 ms frame) — succeeded.

- **A. Excessive frame scheduling — NOT the cause.** Total requests are tiny
  (153 / 363); the host is display-driven (`isPaused=true`, draws coalesce;
  first load reached only `drawFrame=9`). The most frame-dense interaction
  produced zero failures.
- **B. GPU resource pressure — NOT the cause.** Total upload 2.1–3.6 MB,
  `presentFail=0`, no command-buffer errors; the heaviest allocation windows
  had zero failures.
- **C. SwiftUI host recreation — NOT the cause.** `hostInstanceIndex` constant
  at 1 across every telemetry window.

**Conclusion: the observed failures are a launch-window transient** — the
CAMetalLayer has not established its drawable pool before the first few
on-screen frames. Attribution is consistent with the instrumentation designed
in Phase 8A-3A.4 and does not indicate a sustained scheduling, resource, or
lifecycle pathology.

## Instrumentation gaps found during validation

1. `[Metal Drawable Failed]` per-failure log lines are gated behind
   `EMATHICA_SURFACE_DETAILED_TRACE=1` (the counters are not gated). To pin the
   exact frame of the 3 launch failures, re-run with that variable set.
2. `previewObjectCount` is only nonzero in windows where preview shells are
   live at emission time (observed 0 in idle windows, 180 at re-expansion
   peak) — correct but requires an active preview to observe.
3. `drawableTelemetry` needs 30 drawable grants to emit; the display-driven
   host can take tens of seconds to reach 30 frames while idle. Frame-timing
   windows therefore include idle gaps (avgMs up to 1375 ms in window 1).

## Re-confirmed known limits (not regressions)

- `samplingTickScaleInvariant=fail` — cross-tick-scale canonical reuse is
  `NOT IMPLEMENTED` (protocol step 5).
- `lruReuseInvariant=notImplemented`, `meshReuseRate=0` — no LRU for removed
  mesh fragments; zoom-out back re-samples re-covered blocks.
- `previewToSettledSampleReuseRate≈0.25` — preview-to-settled sample reuse is
  modest; most settled samples are re-evaluated.
