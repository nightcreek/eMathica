# Plane Render Scene Foundation Design

**Design date:** 2026-08-09  
**Basis:** PlaneCalculatorArchitectureAudit.md and read-only inspection of the
current Plane, MathCore, WorkspaceKit, preview, and animation boundaries.  
**Constraint:** this is a foundation design only. No production code, sampling
algorithm, Package manifest, renderer, or persistence schema is modified.

## Decision summary

Introduce an immutable, renderer-neutral PlaneRenderScene between mathematical
objects/sampling and any output backend:

    MathObject snapshot + GraphIntent + existing sampled result
        -> PlaneRenderSceneBuilder
        -> PlaneRenderScene
        -> Canvas / Core Graphics PNG / SVG / animation-frame targets

The scene owns the association that is currently missing between object identity,
GraphIntent, sampled geometry, region topology, style, z-order, viewport, and
diagnostics. It must not own a sampling algorithm and must not store SwiftUI
Path, Core Graphics path, UIKit color, or a platform view.

The first migration should be an adapter-only change: keep all existing
samplers and legacy fallbacks, convert their outputs into the scene, and
validate scene output beside the current renderer. Only after parity is
established should PlaneObjectRendererView draw from the scene.

## 1. Existing boundary audit

### 1.1 SampleSet2D

Current location:
SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SamplingCore/Sampling2D/SampleSet2D.swift

Current contents:

- segments of SampleSegment2D, each containing world-space SamplePoint2D values;
- regions of SampleRegion2D, each containing a polygon, boundary segments, an
  included/excluded flag per boundary, and a cell classification;
- SamplingIssue values;
- optional sourceDomainID, sourceArtifactID, representationID, samplingRevision,
  sampling dimensions, boundary-cell count, and classification summary.

Strengths:

- renderer-neutral numeric values;
- region boundary inclusion is already explicit;
- provenance fields are available for Set-backed sampling;
- no SetDefinition is copied into the numerical payload.

Gaps for a render scene:

- no MathObject identity or z-order;
- no GraphIntent association;
- no viewport or camera token;
- no style;
- no stable path/branch identity;
- regions are polygons/cells, not an explicit component/outer-ring/hole
  topology;
- issues are sampling-focused and do not identify an object, path, region, or
  render stage;
- a SampleSet2D is a sampling result, not a complete immutable render artifact.

Design disposition: retain SampleSet2D at the sampling boundary. Add a pure
adapter that normalizes it into scene geometry and region topology. Do not turn
SampleSet2D into a universal object/viewport/style payload.

### 1.2 MathObject

Current location:
SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/MathObject.swift

MathObject already supplies:

- stable UUID identity and display name;
- MathObjectType and MathExpression;
- optional point/parameter/geometry/set/sequence data;
- visibility;
- MathStyle;
- geometry dependencies and dependency status.

It does not currently supply:

- an explicit revision counter;
- an explicit z-order;
- a resolved GraphIntent value;
- a sampled geometry snapshot;
- a viewport-specific render identity.

MathExpression contains both legacy AlgebraAnalysisResult and semantic graph
metadata. That dual representation must remain visible during migration rather
than being silently collapsed by the scene layer.

Design disposition: use MathObject.id as the base identity and keep the
persisted MathObject schema unchanged in the first scene phase. Derive a
scene-level source revision and intent fingerprint from the document/object
snapshot. A future persistence change may add object revision or explicit
z-order, but it is not required to establish the scene abstraction.

### 1.3 MathStyle

Current location:
SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/MathStyle.swift

MathStyle is a suitable persisted base style:

- colorToken;
- opacity and fillOpacity;
- lineWidth and pointSize;
- solid/dashed lineStyle;
- decoding defaults and sanitization.

The current live renderer resolves color tokens in the UI layer and applies
additional selected-state styling. Region fill opacity is partly hard-coded in
PlaneObjectRendererView, so the current output is not a complete projection of
MathStyle.

Design disposition: copy a sanitized MathStyle into each scene object and keep
color resolution target-specific. Add scene-level boundary/fill-rule metadata
without changing MathStyle in the first phase.

### 1.4 PlaneObjectRendererView

Current location:
eMathica/eMathica/CalculatorModules/Plane/Views/PlaneObjectRendererView.swift

The view currently does all of the following in one Canvas body:

- computes the screen transform from CanvasState;
- draws construction previews and draft samples;
- resolves semantic GraphIntent and synchronously invokes balanced sampling;
- adapts SampleSet2D to PlotSegment;
- draws regions, including open/closed boundaries;
- falls back to AlgebraAnalysisResult and PlaneLegacyExplicitSampling;
- invokes the Plane-specific parametric sampler;
- draws circles, arcs, segments, lines, rays, and points;
- applies color, opacity, line style, selection overlays, and labels.

This is the direct SampleSet2D → SwiftUI Canvas dependency the design must
remove. It also means sampling, fallback selection, viewport construction,
style resolution, and drawing are coupled to SwiftUI invalidation.

Design disposition: make the view a target adapter. It may retain a temporary
legacy fallback during migration, but its final responsibility is projection
of an already built PlaneRenderScene.

## 2. Ownership and non-goals

The proposed ownership boundary is:

| Layer | Owns | Does not own |
|---|---|---|
| Math/semantic | MathObject, MathExpression, SetDefinition, GraphIntent | pixels, paths, z-order policy |
| Sampling | existing curve/region samplers and SampleSet2D | SwiftUI/Core Graphics/SVG types |
| Scene | object association, normalized geometry, topology, style snapshot, z-order, viewport, diagnostics | sampling algorithms, UI state mutation |
| Render targets | Canvas, Core Graphics, SVG, frame encoding | semantic classification or sampling policy |
| Animation orchestration | immutable frame request, parameter snapshot, scene lifecycle | live document/undo mutation |

Non-goals for this design:

- no adaptive-sampling change;
- no new inequality predicate or boundary-reconstruction algorithm;
- no change to GraphClassifier or MathNodeSemanticLowering;
- no change to MathObject persistence;
- no replacement of the current SwiftUI Canvas in this document;
- no claim that SVG, high-resolution PNG, or animation export becomes
  implemented merely by introducing the scene model.

## 3. Proposed data structures

The following is Swift-like design notation, not production code. All scene
model values should be Foundation/MathCore value types and Sendable. No type
below should import SwiftUI, UIKit, Core Graphics, or a concrete SVG library.

### 3.1 Scene root

```swift
struct PlaneRenderScene: Sendable {
    let sceneID: UUID
    let sourceRevision: UInt64
    let viewport: PlaneViewportToken
    let objects: [PlaneRenderObject]       // sorted by zOrder, then object ID
    let globalDiagnostics: [PlaneSceneDiagnostic]
    let background: PlaneSceneBackground
}

struct PlaneSceneBackground: Hashable, Codable, Sendable {
    let mode: PlaneBackgroundMode
    let colorToken: String?
}

enum PlaneBackgroundMode: String, Codable, Sendable {
    case transparent
    case solid
    case theme
}

struct PlaneRenderObject: Sendable {
    let identity: PlaneRenderObjectIdentity
    let intent: PlaneGraphIntentPayload?   // nil for pure construction geometry
    let geometry: PlaneSampledGeometry
    let regionTopology: PlaneRegionTopology?
    let style: PlaneRenderStyle
    let zOrder: Int
    let provenance: PlaneGeometryProvenance
    let diagnostics: [PlaneSceneDiagnostic]
}
```

Scene identity is runtime identity. Export reproducibility and cache lookup use
the source revision, object identity, intent fingerprint, geometry provenance,
and viewport token; they must not rely on sceneID alone.

### 3.2 Object identity and semantic payload

```swift
struct PlaneRenderObjectIdentity: Hashable, Codable, Sendable {
    let objectID: UUID
    let sourceRevision: UInt64
    let objectRevision: UInt64?
}

struct PlaneGraphIntentPayload: Sendable {
    let value: GraphIntent
    let kind: SemanticGraphKind
    let intentFingerprint: String
    let parameterSymbols: [String]
}
```

GraphIntent is currently Equatable and Sendable, but not Codable/Hashable.
Therefore the runtime scene can carry the actual GraphIntent value, while the
descriptor carries a versioned, canonical fingerprint for cache keys,
diagnostics, and future archives. The fingerprint must be based on canonical
semantic serialization, not only GraphIntentDebugPrinter output.

Pure construction objects such as a manually created line or segment may have
no GraphIntent. They still have a stable object identity, a geometry kind, and
an explicit diagnostic or source descriptor. The scene must not manufacture an
unknown GraphIntent merely to fill a field.

### 3.3 Sampled geometry

```swift
struct PlaneSampledGeometry: Sendable {
    let strokes: [PlaneStrokePath]
    let markers: [PlanePointMarker]
    let clippedPrimitives: [PlaneClippedPrimitive]
}

struct PlaneStrokePath: Sendable {
    let pathID: String
    let points: [WorldPoint]
    let kind: PlaneStrokeKind
    let isClosed: Bool
    let sourceSegmentIndex: Int?
}

enum PlaneStrokeKind: String, Codable, Sendable {
    case curve
    case parametricBranch
    case implicitContour
    case conic
    case line
    case ray
    case arc
    case construction
}

struct PlanePointMarker: Sendable {
    let markerID: String
    let position: WorldPoint
    let label: String?
}

enum PlaneClippedPrimitive: Sendable {
    case line(PlaneStrokePath)
    case ray(PlaneStrokePath)
}
```

Geometry is always world-space numeric data. Infinite lines/rays are clipped to
the scene viewport by the scene builder, but their source kind remains in the
primitive metadata. Renderer adapters do not need to repeat mathematical
clipping logic.

Conversion rules from the current payload:

- each non-empty SampleSet2D segment becomes one PlaneStrokePath;
- pathID is stable for the scene build, for example
  object identity + sampler revision + source segment index;
- a one-point segment becomes a marker rather than a stroked path;
- finite construction points/lines use the same normalized geometry types;
- non-finite points are omitted and produce a scene diagnostic;
- no smoothing, resampling, or adaptive refinement is introduced by this
  conversion.

### 3.4 Region topology

```swift
struct PlaneRegionTopology: Sendable {
    let components: [PlaneRegionComponent]
    let classifiedCells: [PlaneRegionCell]
    let fillRule: PlaneFillRule
    let topologyQuality: PlaneTopologyQuality
}

struct PlaneRegionComponent: Sendable {
    let componentID: String
    let outer: PlaneRegionContour
    let holes: [PlaneRegionContour]
}

struct PlaneRegionContour: Sendable {
    let contourID: String
    let points: [WorldPoint]
    let isClosed: Bool
    let boundaryInclusion: PlaneBoundaryInclusion
}

struct PlaneRegionCell: Sendable {
    let cellID: String
    let polygon: [WorldPoint]
    let boundaries: [PlaneRegionBoundary]
    let classification: RegionCellClassification
}

struct PlaneRegionBoundary: Sendable {
    let points: [WorldPoint]
    let inclusion: PlaneBoundaryInclusion
}

enum PlaneBoundaryInclusion: String, Codable, Sendable {
    case included
    case excluded
    case unknown
}

enum PlaneFillRule: String, Codable, Sendable {
    case nonZero
    case evenOdd
}

enum PlaneTopologyQuality: String, Codable, Sendable {
    case polygonal
    case classifiedCells
    case mixed
    case unavailable
}
```

The current SampleRegion2D model maps conservatively:

- each polygon becomes a component candidate when it is a valid closed
  contour;
- each SampleRegionBoundary2D becomes an explicit boundary contour or cell
  boundary with its included flag preserved;
- holes are not inferred from winding or adjacency in the first adapter;
- when a component/hole relationship cannot be proven, retain the data as
  classifiedCells and set topologyQuality to classifiedCells or mixed;
- unsupported/unknown cells remain visible in diagnostics and are not silently
  converted to inside fill.

This preserves current rendering capability while leaving a correct place for
future boundary reconstruction. The scene model must not claim topology that
the sampler did not establish.

### 3.5 Style snapshot

```swift
struct PlaneRenderStyle: Sendable {
    let colorToken: String
    let opacity: Double
    let fillOpacity: Double
    let lineWidth: Double
    let pointSize: Double
    let lineStyle: MathLineStyle
    let selection: PlaneSelectionState
    let boundaryStyle: PlaneBoundaryStyle
}

enum PlaneSelectionState: String, Codable, Sendable {
    case normal
    case selected
}

struct PlaneBoundaryStyle: Sendable {
    let includedLineStyle: MathLineStyle
    let excludedLineStyle: MathLineStyle
    let unknownLineStyle: MathLineStyle
}
```

MathStyle remains the persisted source of base color, opacity, fillOpacity,
line width, point size, and line style. The scene stores a sanitized copy of
those primitive fields rather than retaining the persistence type directly.
Color-token resolution is delegated to each target through a palette resolver:
live Canvas can use the current theme, while SVG/PNG export must receive an
explicit deterministic palette. Selection is scene state, not a mutation of
MathObject.style.

Region fill opacity must be computed from the scene fillOpacity and the target
selection policy. The current hard-coded region opacity in
PlaneObjectRendererView is therefore a migration defect to remove from the
target adapter, not a new MathStyle field.

### 3.6 Viewport token

```swift
struct PlaneViewportToken: Hashable, Codable, Sendable {
    let worldRect: WorldRect
    let pixelWidth: Double
    let pixelHeight: Double
    let pointsPerUnit: Double
    let yAxisDirection: PlaneYAxisDirection
    let cameraRevision: UInt64
    let projectionVersion: String
}

enum PlaneYAxisDirection: String, Codable, Sendable {
    case worldUpScreenDown
}
```

The builder creates this token from the actual CanvasState camera and canvas
size. It must use CanvasState.visibleWorldRect(in:) rather than fixed
512/scale and 320/scale ranges. The token is part of the scene because every
target must agree on world bounds, pixel dimensions, scale, and y orientation.

High-resolution PNG or SVG is created by building a scene with a new,
explicitly requested pixel size and viewport token. A target must not silently
change the world rectangle behind the scene.

### 3.7 Provenance and diagnostics

```swift
struct PlaneGeometryProvenance: Sendable {
    let sourceDomainID: UUID?
    let sourceArtifactID: UUID?
    let representationID: UUID?
    let samplingRevision: UInt64?
    let samplingWidth: Int?
    let samplingHeight: Int?
    let samplerVersion: String
}

struct PlaneSceneDiagnostic: Hashable, Codable, Sendable {
    let code: String
    let severity: PlaneDiagnosticSeverity
    let stage: PlaneDiagnosticStage
    let message: String
    let objectID: UUID?
    let pathID: String?
    let regionID: String?
    let sourceIssue: String?
}

enum PlaneDiagnosticSeverity: String, Codable, Sendable {
    case info
    case warning
    case error
}

enum PlaneDiagnosticStage: String, Codable, Sendable {
    case semantic
    case sampling
    case geometry
    case topology
    case viewport
    case style
    case scene
    case rendering
}
```

SampleSet2D.issues map to sampling/geometry/topology diagnostics. Resolver,
fallback, source-identity, unsupported-domain, stale-generation, and style
issues use the same typed envelope. A failure state is not represented by an
empty successful object.

## 4. Scene construction pipeline

```mermaid
flowchart LR
    A["MathObject snapshot"] --> B["Semantic intent resolver"]
    B --> C["GraphIntent + semantic diagnostics"]
    A --> D["Existing geometry/legacy path"]
    C --> E["Existing sampler"]
    E --> F["SampleSet2D"]
    F --> G["SampleSet2D scene adapter"]
    D --> H["Legacy geometry adapter"]
    G --> I["PlaneRenderSceneBuilder"]
    H --> I
    A --> I
    C --> I
    I --> J["PlaneRenderScene"]
    J --> K["SwiftUI Canvas target"]
    J --> L["Core Graphics PNG target"]
    J --> M["SVG target"]
    J --> N["Animation frame target"]
```

The builder should be a pure orchestration boundary:

1. take an immutable object/document snapshot and source revision;
2. resolve GraphIntent where available, preserving diagnostics;
3. accept the existing SampleSet2D or legacy geometry result without changing
   how it was sampled;
4. normalize all finite numeric geometry into PlaneSampledGeometry;
5. convert current regions into conservative PlaneRegionTopology;
6. sanitize MathStyle and attach selection state;
7. derive deterministic object z-order;
8. create PlaneViewportToken from actual camera/size;
9. validate finite coordinates and source identity;
10. sort objects and return one immutable scene.

The builder should not live inside a SwiftUI View body. It should be invoked by
Plane draft/committed orchestration, cache its result by scene identity, and
publish a complete scene snapshot to the view. That change is lifecycle
orchestration only; it does not alter sampler algorithms.

### 4.1 Scene builder inputs

Conceptual input contract:

```swift
struct PlaneRenderSceneBuildInput: Sendable {
    let sourceRevision: UInt64
    let objects: [MathObject]
    let semanticIntents: [UUID: PlaneGraphIntentPayload]
    let sampledResults: [UUID: SampleSet2D]
    let legacyGeometry: [UUID: PlaneSampledGeometry]
    let viewport: PlaneViewportToken
    let zOrder: [UUID: Int]
    let selectedObjectID: UUID?
    let parameterValues: [String: Double]
}
```

The exact orchestration type can remain app-owned initially. The scene core
should only receive already resolved values and should not reach into
WorkspaceState or perform object lookup.

### 4.2 Draft and committed scenes

DraftMathObject should become a scene object with:

- a draft object identity derived from the input/source revision;
- preview style and z-order;
- preview geometry and regions;
- semantic/sampling diagnostics;
- an explicit stale/last-valid state.

Last-valid geometry must be keyed by source revision, expression/intent
fingerprint, viewport token, and quality profile. The scene layer must not
accept a previous formula's geometry as a current object merely because the
new SampleSet2D is empty.

## 5. Render target interfaces

The scene is consumed by target-specific adapters. A minimal conceptual
interface is:

```swift
protocol PlaneSceneRenderer {
    associatedtype Output

    func render(
        scene: PlaneRenderScene,
        options: PlaneRenderOptions
    ) throws -> Output
}

struct PlaneRenderOptions: Sendable {
    let includeBackground: Bool
    let includeGrid: Bool
    let includeAxes: Bool
    let includeLabels: Bool
    let includeSelection: Bool
    let colorPaletteID: String
}
```

The options control presentation policy only. They do not change scene
geometry or sampling. A high-resolution export creates a scene with a
high-resolution viewport token, then renders it with matching options.

### 5.1 Live Canvas

Proposed target:
PlaneCanvasSceneRenderer inside the Plane UI module.

Responsibilities:

- transform world points using PlaneViewportToken;
- resolve colorToken through the live theme;
- draw strokes, markers, clipped primitives, region components/cells, and
  included/excluded boundaries;
- apply selection overlays only when requested;
- draw axes/grid as separate non-object layers using the same viewport token.

PlaneObjectRendererView then supplies a GraphicsContext and delegates drawing.
It no longer calls GraphIntentSampler2D, PlaneFallbackSamplingService, or
PlaneSampleSetAdapter from the Canvas body.

### 5.2 PNG

Proposed target:
PlaneCoreGraphicsRenderer, initially app-owned and later reusable by
EMathicaExportKit.

It consumes the same scene and uses a deterministic palette, line dash policy,
fill rule, and world-to-pixel transform. ProjectPreviewRenderer can become an
adapter that builds a preview scene and calls this target. Existing
WorkspaceCanvasSnapshotSession remains a live-pixel capture fallback for
canvas-only previews; it is not the source of mathematical export geometry.

### 5.3 SVG

Proposed target:
PlaneSVGRenderer.

It serializes scene strokes, markers, region paths, clipping, styles, and
diagnostics metadata. It must use the scene viewport token and deterministic
decimal precision. It must preserve excluded boundaries as dashed paths and
use explicit even-odd/non-zero fill rules. Unknown topology is exported as a
diagnostic or conservative classified-cell representation, not silently
flattened into a false hole/component.

### 5.4 Animation frames

Proposed target:
PlaneAnimationFrameRenderer, driven by an immutable ArtisticFrameRequest.

For each frame:

1. construct a parameter-only object snapshot;
2. resolve or reuse semantic intents;
3. reuse the existing sampler through the same scene builder;
4. create a scene with a fixed frame viewport token;
5. render PNG or SVG;
6. associate diagnostics with the frame identity.

ArtisticFrameIdentity remains the frame cache identity. The scene cache key
must add source revision, object/intent fingerprints, viewport token, sampler
profile/version, and parameter values. The renderer must not mutate live
WorkspaceState or the undo stack.

## 6. Proposed module placement

The preferred long-term location is a new platform-neutral target:

SharedLibraries/EMathicaPlaneRenderCore/Sources/EMathicaPlaneRenderCore/

Suggested files:

- PlaneRenderScene.swift
- PlaneRenderGeometry.swift
- PlaneRenderRegionTopology.swift
- PlaneRenderStyle.swift
- PlaneRenderViewport.swift
- PlaneRenderDiagnostics.swift
- PlaneRenderSceneBuilderContracts.swift
- PlaneRenderSceneIdentity.swift

Dependencies should be limited to Foundation, EMathicaMathCore, and the
minimum semantic/value packages. This target must not depend on SwiftUI,
UIKit, Core Graphics, EMathicaThemeKit, or WorkspaceState.

Initially, the builder and target adapters may remain in the application:

- PlaneRenderSceneBuilder.swift in CalculatorModules/Plane/Services;
- PlaneCanvasSceneRenderer.swift in CalculatorModules/Plane/Views or Rendering;
- PlaneCoreGraphicsRenderer.swift and PlaneSVGRenderer.swift in a future
  export module.

The model should move to the new target before export and animation are
implemented, otherwise the export layer will inherit the app/UI dependency.

## 7. Migration strategy

### Phase 0 — Contract freeze

- Add the design-level model and mapping rules in documentation/tests only.
- Decide the canonical intent fingerprint version and viewport token format.
- Define diagnostic codes and the conservative region-topology policy.
- Confirm that no sampler API or MathObject persistence change is required.

### Phase 1 — Adapter-only dual path

- Add an adapter from SampleSet2D to PlaneSampledGeometry and
  PlaneRegionTopology.
- Add an adapter from existing legacy PlotSegment/primitive drawing inputs to
  the same geometry model.
- Build scenes beside the existing PlaneObjectRendererView output.
- Compare path counts, finite coordinates, boundary inclusion, style values,
  viewport projection, and z-order.
- Keep the current renderer as the visible path and retain fallback behavior.

No curve or region sampler is changed in this phase.

### Phase 2 — Canvas consumes the scene

- Move scene construction out of PlaneObjectRendererView.body.
- Make PlaneObjectRendererView consume a complete scene snapshot.
- Keep a temporary legacy scene adapter for explicit Algebra objects and
  manually constructed geometry.
- Keep construction previews and interaction overlays as explicit scene layers
  or a separate overlay target, not hidden direct sampling.

Acceptance gate: semantic and legacy formulas render with no geometry
regression, no stale-object reuse, and no viewport mismatch.

### Phase 3 — Preview/PNG parity

- Build the project-preview scene through the same scene builder.
- Route ProjectPreviewRenderer through the Core Graphics scene target.
- Keep WorkspaceCanvasSnapshotSession only for live-canvas capture scenarios.
- Define preview camera/background/grid policy explicitly.

Acceptance gate: the same scene produces equivalent geometry and style across
live Canvas and Core Graphics for the supported fixture set.

### Phase 4 — SVG target

- Implement SVG serialization from PlaneRenderScene only.
- Add structural SVG tests for paths, regions, dashes, fill rules, clipping,
  and deterministic ordering.
- Mark unsupported/unknown regions in diagnostics and export metadata.

This phase still does not require a new sampling algorithm.

### Phase 5 — Animation frame target

- Add a scene-build request keyed by ArtisticFrameRequest.
- Ensure parameter snapshots are immutable and do not mutate live workspace
  state.
- Render deterministic PNG/SVG frames and add sequence/GIF/video encoders only
  as separate downstream concerns.

## 8. Affected files

### Directly affected during migration

| File | Design impact |
|---|---|
| SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SamplingCore/Sampling2D/SampleSet2D.swift | No immediate schema change; remains sampling output consumed by an adapter |
| SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/MathObject.swift | No immediate schema change; scene identity/z-order are derived initially |
| SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/MathStyle.swift | Remains persisted base style; scene stores sanitized snapshot |
| eMathica/eMathica/CalculatorModules/Plane/Views/PlaneObjectRendererView.swift | Becomes a scene consumer; removes direct sampling/drawing orchestration incrementally |
| eMathica/eMathica/CalculatorModules/Plane/Services/PlaneSampleSetAdapter.swift | Evolves from PlotSegment conversion to scene geometry/topology conversion |
| eMathica/eMathica/CalculatorModules/Plane/Services/SetRegionRenderingBridge.swift | Provides region state/provenance to PlaneRegionTopology adapter |
| eMathica/eMathica/CalculatorModules/Plane/Services/PlaneDraftPreviewService.swift | Produces a draft scene snapshot instead of only raw preview samples |
| eMathica/eMathica/CalculatorModules/Plane/Services/PlaneFallbackSamplingService.swift | Remains sampler owner; exposes results to scene orchestration without changing algorithms |
| eMathica/eMathica/CalculatorModules/Plane/Services/PlaneSemanticIntentResolver.swift | Remains intent resolver; passes GraphIntent payload and diagnostics to builder |
| eMathica/eMathica/CoreHome/Preview/ProjectPreviewRenderer.swift | Becomes a Core Graphics scene target/scene consumer |
| SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceWindowSnapshot.swift | Remains pixel-capture path; no longer treated as the mathematical export abstraction |
| SharedLibraries/EMathicaArtisticSampling/Sources/EMathicaArtisticSampling/AnimationFoundation.swift | Supplies frame identity/request metadata to scene-frame orchestration |

### New design-level files/targets

| Proposed location | Responsibility |
|---|---|
| SharedLibraries/EMathicaPlaneRenderCore/.../PlaneRenderScene.swift | Scene root and object model |
| SharedLibraries/EMathicaPlaneRenderCore/.../PlaneRenderGeometry.swift | Strokes, markers, clipped primitives, provenance |
| SharedLibraries/EMathicaPlaneRenderCore/.../PlaneRenderRegionTopology.swift | Components, holes, cells, boundaries, fill rules |
| SharedLibraries/EMathicaPlaneRenderCore/.../PlaneRenderViewport.swift | Platform-neutral viewport token and projection contract |
| SharedLibraries/EMathicaPlaneRenderCore/.../PlaneRenderDiagnostics.swift | Typed scene diagnostics |
| SharedLibraries/EMathicaPlaneRenderCore/.../PlaneRenderSceneBuilderContracts.swift | Immutable builder input/output contracts |
| eMathica/eMathica/CalculatorModules/Plane/Rendering/PlaneCanvasSceneRenderer.swift | SwiftUI Canvas adapter |
| eMathica/eMathica/CoreHome/Preview/PlaneCoreGraphicsRenderer.swift | PNG/Core Graphics adapter |
| Future EMathicaExportKit/PlaneSVGRenderer.swift | SVG adapter |
| Future PlaneAnimationFrameRenderer.swift | Frame orchestration and output adapter |

The exact package target name is a release-planning decision. The
platform-neutral model should not be placed inside PlaneObjectRendererView or
inside an export backend.

## 9. Validation plan

The foundation should be accepted before changing any sampler:

1. SampleSet2D adapter tests preserve every finite point, segment boundary,
   region polygon, included/excluded flag, classification, and provenance ID.
2. Object identity tests prove that different objects with equal expressions do
   not collide.
3. Intent-fingerprint tests cover explicit, restricted, inequality, implicit,
   parametric, polar, conic, piecewise, and unknown intents.
4. Viewport tests prove that scene projection uses actual CanvasState visible
   rectangles and pixel dimensions, including y-axis inversion.
5. Z-order tests prove deterministic ordering independent of dictionary/order
   accidents.
6. Style tests prove MathStyle sanitization, fillOpacity usage, dash policy,
   selection policy, and deterministic color-token resolution.
7. Region tests preserve current rectangular inequality output and
   unknown/unsupported diagnostics without inventing holes.
8. Target parity tests compare normalized scene geometry before Canvas,
   Core Graphics, SVG, and frame rendering.
9. Stale-scene tests reject a previous source revision, object identity,
   viewport token, or intent fingerprint.
10. Frame tests prove identical ArtisticFrameRequest values produce identical
    scene/cache identity and do not mutate live workspace state.

## 10. Risks and mitigations

| Risk | Consequence | Mitigation |
|---|---|---|
| GraphIntent is not Codable/Hashable | Scene archive/cache identity cannot use the raw enum directly | Keep raw GraphIntent in the runtime payload; add versioned canonical descriptor/fingerprint |
| SampleSet2D does not encode topology | SVG/filled-region output can claim false holes/components | Preserve classified cells and boundary flags; only promote to components when topology is proven |
| MathObject has no revision/z-order | Stale or unstable scene identity/order | Derive source revision and deterministic object-ID tie-break initially; plan explicit fields later |
| Legacy and semantic paths diverge | Same formula can produce different scenes | Build both through adapters; retain source diagnostics and add parity fixtures before switching Canvas |
| Scene builder runs in a View body | UI stalls and repeated sampling | Build outside the body, publish immutable snapshots, and cache by complete scene identity |
| ColorToken is theme-dependent | PNG/SVG differs from live Canvas | Require explicit target palette and record palette ID in render options |
| Selection is mixed with style | Export can accidentally include editor overlays | Keep selection as scene render state and expose target includeSelection policy |
| Viewport token is incomplete | Zoom/pan and export do not match | Include world rectangle, pixel size, scale, y direction, camera revision, and projection version |
| Region failure is represented as empty geometry | Unsupported/failed domains look valid | Carry typed diagnostics and explicit topology quality/state |
| Animation changes live objects | Undo/history and frame reproducibility break | Build immutable parameter snapshots from ArtisticFrameRequest |
| Target adapters reimplement math | Canvas, PNG, and SVG drift again | Restrict targets to geometry/style/viewport projection; keep semantic and sampling ownership upstream |
| New module boundary is too early | Package churn and duplicated types | Start with adapter-only app types, then move the stable model to a platform-neutral target before export |

## 11. Design invariants

The migration is complete only when these statements are true:

- no output target reads SampleSet2D directly;
- no output target resolves GraphIntent or invokes a sampler;
- every renderable object has stable identity, z-order, viewport, style, and
  diagnostics;
- semantic graph objects carry the actual GraphIntent plus a canonical
  descriptor;
- region inclusion and unknown/unsupported state survive scene conversion;
- live Canvas and export targets consume the same scene geometry;
- animation frames are built from immutable requests;
- sampling algorithms remain unchanged until a separately approved sampling
  phase;
- MathObject persistence remains backward compatible through the migration.

This foundation provides the missing ownership boundary without claiming that
adaptive curves, general inequalities, SVG serialization, or animation export
are already implemented.
