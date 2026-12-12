# Space Viewport-Constrained Sampling Domain — Implementation Report

Date: 2026-10-26
Branch: `nightcreek/space-autonomous-dev`
Base architecture decision: `Space-Viewport-Constrained-Sampling-Domain-Decision.md` (`96184d08`)

## Delivered in this slice

- Added a SpaceFeatureApple-private immutable view-domain value and constructor for perspective frusta and orthographic prisms. The current SceneKit rig supplies a perspective camera snapshot, backing-pixel viewport dimensions, configurable target ratio, display-height mapping, and explicit depth coefficients. Invalid camera basis, viewport, projection, non-forward near depth, and unrepresentable corners return distinct failures.
- The default screen target is the center square at 80% of the viewport short side. Perspective world extent scales with camera distance; orthographic extent stays fixed for a fixed orthographic world height. The depth coefficients are currently an internal, configurable preview integration policy (`0.25`, `1.5`), not an accepted product default.
- Connected domain refresh to SceneKit layout, camera drag/orbit, scroll zoom, and camera-control changes. Domain notifications are deferred to the next main-actor turn so SwiftUI observation cannot invalidate AppKit constraints during `layout()`.
- Added a view-only explicit-surface preview path. It intersects the authored finite x/y ranges with the domain-corner parameter envelope, re-samples at the existing bounded grid resolution after a 120 ms interaction debounce, cancels superseded sampler work, and clips sampled triangles against the finite convex volume. The authored definition ranges remain unchanged. Clipping interpolants are mesh-preview vertices, not exact surface/domain intersections.
- Kept the shared Sampling and Geometry public contracts untouched. This preview remains local, empirical mesh sampling and does not claim continuous-geometry error guarantees or complete parameter coverage.

## Verification evidence

- SpaceFeature package suite: **81 tests passed**, including the six viewport-domain tests.
- Viewport tests cover perspective zoom scale and target pixel size, pan/rotation orientation, orthographic scale, live SceneKit camera refresh, finite-volume triangle clipping, degenerate basis/range rejection, and a large finite coordinate scale (`1e200`).
- eMathica Debug App build: `xcodebuild ... -scheme eMathica ... build CODE_SIGNING_ALLOWED=NO` succeeded.
- Real window: launched the built App, opened Space → Explicit Surface, exercised camera-control zoom/pan/orbit buttons and viewport wheel zoom. The final build remained open through the full sequence and displayed the updated clipped surface preview. An earlier callback implementation crashed while changing observable model state from AppKit `layout()`; the crash report identified this path. Deferring the callback fixed it. The formula keyboard overlays much of the 3D viewport in this layout, limiting visual judgment of mesh detail.
- `git diff --check` passed after the final source and report edits.

## Scope and known limits

- The current 3D preview still uses Space's existing regular-grid explicit-surface sampler; there is no shared 3D Sampling request/result, parameter-coverage record, mathematical quality certificate, or shared cache protocol. The preview's maximum remains the existing 256 intervals per axis (65,536 grid evaluations before undefined points), so it is finite but not yet driven by a measured pixel-error target.
- The finite-depth coefficients are configurable in the Space view adapter but their effective values have not been calibrated against representative objects or declared as product defaults.
- The second comparison camera does not own the primary sampling lifecycle and currently displays the shared source mesh rather than starting a competing domain-sampling request.
- Interactive wall-clock, evaluation, allocation, and peak-memory measurements were not collected; no performance improvement is claimed. Superseded sampling requests are debounced and cancellation-aware, including periodic cancellation checks during mesh clipping.
- Real mouse drag was not separately exercised with a right-button gesture through the available computer-control API; the actual viewport wheel path and camera control buttons were exercised.

## Remaining upstream dependencies

- Reviewed shared Sampling contract for 3D curves/surfaces, finite parameter windows and progressive exploration, spatial-domain constraint consumption, independent Execution/Coverage/Quality results, cancellation/budget behavior, and cache reuse.
- Any Geometry-owned finite convex-volume value and Sampling → Geometry dependency require their separate package reviews and authorization.
- After those contracts land, replace the local explicit-surface preview adapter with the accepted shared request/result while preserving Space's current camera-domain conversion and view-result lifecycle.

## State

This is a partial implementation slice, not completion of the full architecture decision or release acceptance. `SpaceFeature` remains blocked on the upstream 3D Sampling contract and related reviewed Geometry dependency. No shared package API, package dependency, authoritative `Design.md`, or main branch was changed.
