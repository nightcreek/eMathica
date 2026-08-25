# Plane Rendering Pipeline Final Audit

**Audit date:** 2026-08-09  
**Scope:** PlaneRenderScene, live Canvas rendering, PNG/SVG export, animation
frames, frame sequences, video encoding, and the boundary to Space 3D.  
**Change policy:** read-only architecture audit. No production code, sampler,
persistence, renderer, or configuration was modified by this audit.

## Executive verdict

The main committed Plane geometry path has crossed the intended renderer-neutral
boundary:

`MathObject snapshot → PlaneRenderSceneConstructionService → PlaneRenderScene → Canvas / Core Graphics / SVG`

Animation frames also construct one immutable scene and render PNG and SVG from
that scene. The Canvas object renderer, Core Graphics renderer, SVG renderer,
and video encoder do not perform semantic resolution or sampling.

The migration is not yet a fully closed pipeline. The remaining gaps are
architectural rather than a missing renderer type:

1. `PlaneRenderSceneConstructionService` still owns all semantic, fallback, and
   legacy sampling decisions. This is an acceptable construction boundary, but
   it is not yet a single canonical sampling route.
2. Live grid and axes are separate SwiftUI layers; they are not scene content.
   PNG has independent guide drawing, while SVG has no grid/axis output.
3. Draft previews and hit testing still consume `PlotSegment`/
   `SampleSet2D`-shaped data and can disagree with committed scene geometry.
4. The live scene source revision is derived from the viewport token, and
   object revisions are not populated. Scene/cache identity is therefore not
   sufficient for content invalidation.
5. Video encoding is generic and Plane-independent, but there is no production
   adapter from `PlaneFrameSequenceExportResult` to `VideoFrameSequence` and no
   production call site.
6. The Plane scene is not Codable/Hashable because it retains a runtime
   `GraphIntent`; this prevents direct archival and makes cache identity a
   caller responsibility.

The recommendation is to close these Plane contracts before attempting to
reuse the abstraction for Space 3D.

## 1. Final architecture

```mermaid
flowchart TD
    Input["Formula input / MathObject snapshot"] --> Build["PlaneRenderSceneConstructionService"]
    Build --> Semantic["GraphClassifier + PlaneSemanticIntentResolver"]
    Semantic --> Sample["GraphIntentSampler2D / PlaneFallbackSamplingService"]
    Build --> Legacy["PlaneLegacyExplicitSampling + ParametricCurveSampler"]
    Sample --> Adapt["PlaneSampleSetSceneAdapter"]
    Legacy --> LegacyAdapt["PlaneLegacyGeometrySceneAdapter"]
    Build --> Direct["Points / segments / lines / rays / circles / arcs"]
    Adapt --> Scene["Immutable PlaneRenderScene\nidentity + intent + geometry + topology + style + viewport + diagnostics"]
    LegacyAdapt --> Scene
    Direct --> Scene

    Scene --> Canvas["PlaneCanvasSceneRenderer\nSwiftUI Canvas"]
    Scene --> PNG["PlaneCoreGraphicsRenderer\nPNG / CGImage"]
    Scene --> SVG["PlaneSVGRenderer\ndeterministic SVG"]

    PNG --> Preview["PlaneExportService\nProjectPreviewRenderer"]
    Scene --> Frame["PlaneAnimationFrameRenderer"]
    Frame --> Sequence["PlaneFrameSequenceExporter\nin-memory PNG/SVG frames"]
    Sequence -. "missing Plane-to-generic adapter" .-> VideoFrames["VideoFrameSequence"]
    VideoFrames --> Video["VideoEncoder / AVAssetWriter\nMP4 or MOV"]

    CanvasView["PlaneCanvasView"] --> Guides["PlaneGridRendererView + PlaneAxisRendererView"]
    CanvasView --> Host["PlaneCanvasSceneHost"]
    Host --> Scene
    CanvasView --> Overlay["PlaneInteractionOverlayView\ndraft/construction previews"]
    CanvasView --> Hit["PlaneHitTestService\nlegacy sampling/hit geometry"]

    LegacyCode["Retained compatibility helpers\nProjectPreviewRenderer legacy builders"] -. "not active Plane PNG path" .-> Legacy
```

The important separation is now visible: the render targets consume a scene,
while semantic resolution, sampling, clipping, and legacy compatibility are
upstream in construction. The dashed paths are remaining compatibility or
integration seams, not calls made by `PlaneCanvasSceneRenderer` or the export
renderers.

## 2. File and responsibility map

| Area | Current location | Audit status |
|---|---|---|
| Renderer-neutral scene model | `SharedLibraries/EMathicaPlaneRenderCore/Sources/EMathicaPlaneRenderCore/PlaneRenderScene.swift` and adjacent `PlaneRender*.swift` files | Implemented |
| SampleSet2D → scene adapter | `SharedLibraries/EMathicaPlaneRenderCore/Sources/EMathicaPlaneRenderCore/PlaneRenderSceneAdapter.swift` | Implemented; topology is conservative classified-cell data |
| Application scene construction | `eMathica/eMathica/CalculatorModules/Plane/Services/PlaneRenderSceneConstructionService.swift` | Implemented; still coordinates multiple sampling routes |
| Committed Canvas host | `eMathica/eMathica/CalculatorModules/Plane/Views/PlaneCanvasSceneHost.swift` | Implemented; scene is built outside the Canvas body |
| Committed Canvas consumer | `eMathica/eMathica/CalculatorModules/Plane/Views/PlaneObjectRendererView.swift` and `PlaneCanvasSceneRenderer.swift` | Scene-only object rendering |
| Live guides | `PlaneGridRendererView.swift`, `PlaneAxisRendererView.swift` | Separate from scene |
| Interaction/draft overlay | `PlaneInteractionOverlayView.swift` | Legacy transient payloads remain |
| PNG renderer | `eMathica/eMathica/CoreHome/Preview/PlaneCoreGraphicsRenderer.swift` | Implemented; UIKit-gated |
| PNG export boundary | `eMathica/eMathica/CoreHome/Preview/PlaneExportService.swift` | Implemented |
| SVG renderer | `eMathica/eMathica/CoreHome/Preview/PlaneSVGRenderer.swift` | Implemented scene serializer; guide policy incomplete |
| Animation frame renderer | `eMathica/eMathica/CoreHome/Preview/PlaneAnimationFrameRenderer.swift` | Implemented; immutable request/snapshot |
| Frame sequence | `eMathica/eMathica/CoreHome/Preview/PlaneFrameSequenceExporter.swift` | Implemented in memory; names are generated but files are not written |
| Video encoding | `eMathica/eMathica/CoreHome/VideoEncoding.swift` | Generic backend implemented; Plane integration absent |
| Project preview entry | `eMathica/eMathica/CoreHome/Preview/ProjectPreviewRenderer.swift` | Plane path uses scene; old helpers remain |

## 3. Renderer dependency boundaries

### 3.1 Correct boundaries

- `PlaneCanvasSceneRenderer` imports SwiftUI and scene/style support only. It
  draws strokes, markers, clipped line/ray primitives, region components, and
  classified cells. It does not call `GraphIntentSampler2D`,
  `PlaneFallbackSamplingService`, AlgebraCore, or semantic resolution.
- `PlaneCoreGraphicsRenderer` consumes `PlaneRenderScene` and a render size and
  owns only target-specific background, guide, path, marker, and region drawing.
- `PlaneSVGRenderer` consumes only scene geometry, topology, style, and the
  viewport token. It serializes path kinds as metadata and uses deterministic
  number formatting and ordering.
- `VideoEncoder` consumes only generic raster frame data plus format/settings.
  It has no Plane, GraphIntent, MathObject, sampler, or Canvas dependency.
- `PlaneObjectRendererView` is now a thin scene consumer. Scene construction is
  performed by `PlaneCanvasSceneHost` before the body renders.

### 3.2 Boundaries that remain intentionally upstream

`PlaneRenderSceneConstructionService` is the application-facing construction
boundary. It imports WorkspaceKit/MathCore and calls semantic resolution,
`PlaneFallbackSamplingService`, legacy explicit/parametric samplers, geometry
resolvers, and the SampleSet/legacy adapters. This is not a renderer violation;
it is the remaining source-selection and sampling policy boundary.

The interaction path is not scene-only: `PlaneHitTestService` samples and
adapts geometry independently, and `PlaneInteractionOverlayView` draws draft
`PlotSegment`/`SampleRegion2D` payloads. These are currently outside committed
object rendering, but they are duplicate geometry consumers.

## 4. Scene ownership correctness

### Correctness achieved

- Scene values use immutable `let` properties and value-type geometry, styles,
  topology, diagnostics, and viewport tokens.
- `PlaneRenderScene` sorts objects by z-order and stable object UUID, providing
  deterministic traversal for all scene consumers.
- The Canvas host owns the scene and keeps interaction overlays separate.
- PNG export, animation PNG, and animation SVG use the same constructed scene;
  no target re-enters sampling.
- Sample adapters preserve finite points, split continuity at non-finite data,
  preserve boundary inclusion, and never invent holes/components.
- Provenance and diagnostics survive the SampleSet-to-scene conversion.

### Ownership and identity debt

1. **Source and camera revisions are conflated in live construction.**
   `PlaneRenderSceneConstructionService` creates `PlaneViewportToken.cameraRevision`
   from Canvas origin/scale/size and then uses that value as the scene
   `sourceRevision` and each object identity's `sourceRevision`. A changed
   expression, parameter, visibility, or style with the same camera can
   therefore receive the same scene/object revision. The animation wrapper
   supplies a source revision at the scene root, but its object identities are
   still constructed from the viewport revision.
2. **MathObject has no explicit content revision in the scene path.**
   A stable content fingerprint or document/object revision must be part of
   identity before scene caches or retained previews are trusted.
3. **Scene archival is deliberately incomplete.**
   `PlaneRenderScene` and `PlaneRenderObject` are not Codable/Hashable because
   `PlaneGraphIntentPayload` retains runtime `GraphIntent`; the payload is also
   marked `@unchecked Sendable`. This is acceptable for an in-process scene,
   but not for durable cache keys or cross-process export jobs.
4. **Render options are outside the scene.** Grid, axes, labels, selection,
   palette, and background policy are split between `PlaneRenderOptions`, the
   live parent view, and target renderers. A scene can be geometrically equal
   while Canvas, PNG, SVG, and animation output differ in guides or labels.
5. **Legacy geometry loses semantic association.**
   `PlaneLegacyGeometrySceneAdapter` marks provenance as
   `legacy-plane-geometry-v1`, but fallback objects have no GraphIntent payload
   and only limited diagnostics. This should remain visibly distinct from a
   semantically sampled object.

## 5. Export pipeline completeness

| Capability | Current result | Remaining gap |
|---|---|---|
| Live Canvas | Committed objects render from `PlaneRenderScene`; viewport transform parity tests exist | Grid/axes are separate views; draft and hit-test geometry remain legacy; live styling differs from export styling in places |
| PNG | `PlaneExportService` constructs a scene and `PlaneCoreGraphicsRenderer` emits deterministic PNG/CGImage; custom size, transparency, grid, and axes are covered by tests | Core Graphics implementation is UIKit-gated; guide drawing is renderer-local rather than scene-owned |
| SVG | Deterministic scene-only document/data; strokes, markers, clipped line/ray primitives, region fill rules, and included/excluded boundaries are serialized | No high-level object-to-SVG export service; no grid/axes/labels option; animation SVG ignores its `includeGrid`/`includeAxes` request flags |
| Animation frame | Fixed viewport, deterministic frame identity, parameter snapshot, no WorkspaceState/undo mutation; PNG and SVG share the scene | PNG and SVG are not visually equivalent when guides are requested; frame result is in memory only |
| Frame sequence | Deterministic frame range, numbering, ordering, and optional in-memory PNG/SVG data | No filesystem writer in this layer; sequence contains Plane-specific frame records rather than the generic video input type |
| Video | AVFoundation writer supports H.264 MP4/MOV, FPS, ordered timestamps, dimensions, and fixed compression settings | No production adapter/call site from Plane frame sequences; only generic frame-plan tests; codec/container byte reproducibility across OS/AVFoundation versions is not guaranteed |

The most important export gap is the missing explicit seam:

`PlaneFrameSequenceExportResult.pngFrames → VideoFrameSequence → VideoEncoder`.

The encoder correctly does not know Plane, but the application currently does
not provide the thin adapter that connects the two layers.

## 6. Remaining legacy rendering paths

### Active paths

- **Construction fallback:** semantic sampling can fall back to legacy explicit
  and parametric sampling in `PlaneRenderSceneConstructionService`.
- **Draft preview:** `PlaneDraftPreviewService` still maintains
  `previewSamples`, `lastValidPreviewSamples`, `previewRegions`, and legacy
  AlgebraAnalysisResult data. `PlaneInteractionOverlayView` draws these values
  directly.
- **Hit testing:** `PlaneHitTestService` calls semantic/legacy sampling and
  performs its own screen-space tests rather than querying the committed scene.
  This can produce selection results that do not exactly match visible scene
  geometry.
- **Guide layers:** `PlaneGridRendererView` and `PlaneAxisRendererView` remain
  separate Canvas renderers driven directly by `CanvasState`.
- **Compatibility adapters:** `PlaneSampleSetAdapter`,
  `PlaneLegacyGeometrySceneAdapter`, and `SetRegionRenderingBridge` preserve
  old payload contracts for draft, hit-test, or compatibility callers.

### Retained but not active for Plane PNG

`ProjectPreviewRenderer.swift` still contains the earlier `PreviewScene`,
`buildSceneDraft`, `geometrySegments`, and direct fallback sampling helpers.
The current Plane `renderPNGData` entry calls `PlaneExportService`; the old
Plane preview builders are therefore compatibility/dead code rather than the
active Plane preview path. They should be removed or quarantined after their
regression tests are migrated.

## 7. Migration completion status

| Migration area | Status | Evidence / interpretation |
|---|---|---|
| Renderer-neutral Plane scene model | **Complete** | Shared `EMathicaPlaneRenderCore` model, adapters, provenance, topology, diagnostics |
| SampleSet/legacy adapter boundary | **Complete for committed rendering** | No renderer consumes SampleSet2D directly; construction still chooses old inputs |
| Committed Canvas object rendering | **Complete** | `PlaneObjectRendererView` and `PlaneCanvasSceneRenderer` consume scenes |
| Live Canvas guides/interaction | **Partial** | Guides, draft previews, and hit tests remain separate legacy consumers |
| Plane PNG export / project preview | **Complete for Plane path** | Scene construction → Core Graphics → PNG; Space preview intentionally remains separate |
| SVG export | **Scene renderer complete; export contract partial** | Deterministic serializer exists, but no guide-aware high-level export boundary |
| Animation frames | **Complete in-memory** | Fixed viewport and immutable parameter snapshot; no live state mutation |
| Frame sequence | **Complete in-memory** | Deterministic ordering and naming; no file sequence writer |
| Video encoding | **Backend complete; pipeline integration partial** | Generic AVFoundation layer exists, but no Plane adapter or production call site |
| Legacy renderer retirement | **Incomplete** | Draft/hit-test/guides and compatibility code remain |
| Space 3D reuse | **Not started** | Space has parallel scene/mesh abstractions, not a shared dimensional contract |

## 8. Technical debt priority

### P0 — before trusting caches or cross-target parity

1. Separate document/object content revision from viewport/camera revision.
   Include source fingerprint, object revision, parameter values, viewport token,
   sampling/representation version, and style-independent geometry identity.
2. Define one render-option/background policy for Canvas, PNG, SVG, and frames.
   Decide whether grid/axes/labels are scene primitives or an explicit shared
   overlay policy; do not leave them as target-specific behavior.
3. Add a Plane-to-generic-frame adapter and an integration test that feeds
   `PlaneFrameSequenceExporter` output into `VideoEncoder`.

### P1 — before declaring the migration finished

1. Make hit testing consume the same committed scene geometry, or document a
   deliberate interaction-only geometry contract with parity tests.
2. Move draft/construction preview payloads toward a transient
   `PlaneRenderScene` overlay rather than direct PlotSegment/region drawing.
3. Decide whether scene archives need a Codable semantic representation. If so,
   archive an intent fingerprint/payload DTO rather than the runtime GraphIntent
   value, and remove the need for `@unchecked Sendable` at the archive boundary.
4. Add an explicit high-level SVG export request and test guide/background
   parity against PNG where parity is promised.

### P2 — cleanup and platform hardening

1. Delete or quarantine the retained Plane preview builders in
   `ProjectPreviewRenderer` after compatibility tests move to scene fixtures.
2. Rename `PlaneCanvasSceneRenderer` from its temporary validation wording once
   the scene path is considered final.
3. Move generic video encoding and generic scene metadata into a shared package
   if other modules will consume them; keep AVFoundation/Core Graphics behind
   platform-specific targets.

## 9. Recommendations before Space 3D reuse

### What Space already has

- `SpaceWireframeScene` and `SpaceWireframeRenderer` provide a value-like
  points/segments/polygons/labels model for the Canvas overlay.
- `Mathematical3DView` in `EMathicaRenderingCore` is already a renderer-neutral,
  Codable/Hashable/Sendable store with object identity, source revisions,
  validation admission, stale-update rejection, and selection state.
- The V2 surface path separates sampling sessions, representation artifacts,
  viewport clipping, and the renderer-facing `Mathematical3DView` consumer.

### What must not be copied directly

`PlaneRenderScene` should not become the 3D model. Its path/region topology,
2D viewport, GraphIntent payload, and fill rules are Plane-specific. Likewise,
`SpaceWireframeScene` should not be the cross-target contract because it stores
already projected screen coordinates and therefore cannot independently drive
Metal, PNG, SVG, or another camera.

### Shared abstraction opportunity

Evolve `EMathicaRenderingCore` or introduce a small
`EMathicaRenderSceneCore` package containing only cross-dimensional contracts:

- stable object/representation identity and source/sampling revisions;
- viewport token with pixel size, world/display bounds, projection version, and
  camera revision;
- render options/background policy and deterministic z-order/ordering rules;
- provenance, validation, and diagnostic records;
- renderer-neutral scene snapshots and stale-update semantics.

Keep dimensional payloads as separate adapters:

- Plane: 2D paths, markers, clipped primitives, region topology, GraphIntent
  metadata;
- Space wireframe: 3D points/segments/polygons plus camera projection inputs;
- Space surfaces: validated triangle meshes, LOD/patch identity, clipping
  bounds, and representation provenance.

### Recommended Space sequence

1. Close the Plane P0 identity and render-option contracts.
2. Define the generic scene/viewport/provenance protocol without importing
   GraphIntent, MathStyle, SwiftUI, UIKit, Core Graphics, Metal, or samplers.
3. Adapt Space wireframe geometry to an unprojected immutable 3D scene while
   preserving the current Canvas consumer as an adapter.
4. Adapt validated surface mesh artifacts and retain region/LOD revisions in
   the scene identity; keep sampling and Metal ownership outside the scene.
5. Add Canvas/Metal parity tests for object identity, camera projection,
   viewport clipping, stale updates, and selection.
6. Only then add PNG or other export targets. SVG for 3D requires an explicit
   projection policy and should not be inferred from the 2D SVG renderer.

## 10. Validation note

The source and test inventory contains focused coverage for scene construction,
Canvas parity, Core Graphics PNG output, SVG determinism/topology, animation
identity, frame-sequence ordering, and video-plan validation. This audit did
not modify or run production code. The latest recorded shared
`EMathicaPlaneRenderCore` package run passed 11 tests; full app test execution
is environment-blocked when the requested iOS 26.5 Simulator runtime is not
installed.

**Final disposition:** Plane's committed renderer boundary is established, but
the migration should be considered **substantially complete, not closed**.
Resolve identity, guide/export parity, interaction geometry, and Plane-to-video
integration before treating the scene abstraction as ready for Space reuse.
