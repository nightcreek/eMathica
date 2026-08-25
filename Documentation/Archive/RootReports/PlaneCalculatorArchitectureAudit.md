# Plane Calculator Architecture Audit — Phase 1

**Audit date:** 2026-08-08  
**Scope:** the 2D Plane calculator from formula editing through semantic classification, numerical sampling, viewport interaction, rendering, preview capture, and export/animation boundaries.  
**Change policy:** read-only audit. No implementation code, tests, or configuration were modified.

The repository is a multi-repository workspace. Paths below are relative to
/Users/night_creek/开发/eMathica-main. Evidence was obtained by inspecting the
current source and related tests; a new build or simulator run was not required
for this architecture audit. No tests or application runtime traces were run in
this read-only pass.

Status terms used below:

- **Implemented:** source-backed behavior is present in the current tree.
- **Partial:** a capability exists for some intents or code paths, but not as a complete Plane contract.
- **Not integrated:** a supporting package or type exists, but the live Plane pipeline does not consume it.
- **Planned:** explicitly reserved in product capability/scope documents, with no current implementation.

## Executive summary

The Plane calculator has a working semantic graph pipeline, but it currently has
two plotting routes:

1. a structured AST → semantic value → GraphIntent route, used for restricted,
   parametric, polar, implicit, piecewise, primitive, conic, and inequality
   previews/objects; and
2. a legacy AlgebraCore route, still used for common explicit y/x curves and as
   a fallback.

This split is the dominant architectural risk. It means that the same formula
can have different parsing, sampling, viewport, discontinuity, styling, and
preview behavior depending on which route is selected. Inequalities have a
semantic representation and a rectangular region sampler, but general
predicate/Boolean-region rendering is not yet present. A bounded midpoint
refinement capability exists for some curves; it should not be described as a
complete adaptive sampler.

The live Plane renderer is SwiftUI Canvas-based and is separate from the
Core Graphics project-preview renderer. PNG data can be captured internally,
but there is no user-facing deterministic export layer. SVG, GIF/MP4, and
sequence-frame export are explicitly planned rather than implemented.

Recommended order: freeze one canonical semantic/plot contract, unify the
viewport and cache identity, complete curve adaptivity and region semantics,
introduce a renderer-neutral Plane scene, then add SVG and deterministic frame
generation on that scene.

## 1. Current architecture

```mermaid
flowchart LR
    A["Formula input / keyboard"] --> B["MathEditorState + MathNode AST"]
    B --> C["FormulaInputState+Sync"]
    C --> D["MathNodeSemanticLowering"]
    D --> E["SemanticValue: Expr / Set / Sequence"]
    E --> F["GraphClassifier"]
    F --> G["GraphIntent"]

    A --> L["AlgebraCore legacy parser/classifier"]
    L --> M["AlgebraAnalysisResult"]

    G --> N["PlaneFallbackSamplingService"]
    N --> O["GraphIntentSampler2D"]
    O --> P["SampleSet2D"]

    M --> Q["PlaneLegacyExplicitSampling / Plane ParametricCurveSampler"]
    Q --> R["PlotSegment / legacy geometry"]

    P --> S["PlaneObjectRendererView"]
    R --> S
    S --> T["SwiftUI Canvas: paths, fills, points, lines"]

    E --> U["SetDefinition"]
    U --> V["SetSamplingDomainAdapter + RegionSampler2D"]
    V --> W["RegionCellTree / SampleSet2D"]
    W -. not wired to live Plane object rendering .-> S

    X["CanvasState / GraphCamera / visible world rect"] --> N
    X --> Q
    X --> S

    S --> Y["Live canvas pixels"]
    Y --> Z["WorkspaceCanvasSnapshotSession PNG"]
    AA["ProjectPreviewRenderer Core Graphics"] --> AB["Internal preview PNG"]
    T -. separate renderer path .-> AA
```

### 1.1 Formula input → AST → semantic → GraphIntent

1. WorkspaceState receives keyboard/text actions. Incremental edits preserve
   the structured editor tree; non-incremental text can rebuild a simpler
   character/sequence tree.
2. MathEditorState stores the recursive MathNode AST. Template nodes cover
   fractions, roots, powers, functions, matrices, piecewise/cases, and
   parametric forms.
3. FormulaInputState+Sync.swift serializes the AST to source, display LaTeX,
   and compute text, then calls MathNodeSemanticLowering.
4. MathNodeSemanticLowering.swift lowers supported nodes to Expr; it also
   recognizes set definitions and sequence semantic values. Placeholder or
   unsupported symbolic constructs produce diagnostics/unknown values rather
   than a valid graph intent.
5. GraphClassifier normalizes/simplifies Expr and classifies it as a
   GraphIntent: explicit Y/X, restricted function, inequality region,
   implicit curve, parametric, polar, point, circle/conic, piecewise, or
   unknown.
6. The semantic state is persisted with source maps, diagnostics, the AST JSON,
   and optional parameter metadata. On commit, WorkspaceState also persists
   the semantic graph kind and parameter range in MathExpression.

Important limitations in this stage:

- PlaneDraftPreviewService still invokes AlgebraCore.analyzePlaneLatex and
  keeps the legacy AlgebraAnalysisResult alongside the semantic state.
- The legacy Algebra parser/classifier is useful for explicit curves, but it
  does not provide the general inequality relation model used by
  GraphClassifier.
- Preview selection deliberately keeps explicit Y/X on the legacy path in
  PlaneSemanticPreviewPolicy; the semantic path is favored for the other
  graph intents.
- A committed PlaneSemanticIntentResolver decodes the AST and lowers an
  expression, but its expression-only lowering does not itself resolve a
  SetDefinition. Set rendering is handled by a separate bridge and
  sampling-artifact contract.

### 1.2 Input/intent file locations

| Responsibility | Current location |
|---|---|
| Editor AST and templates | SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorAST.swift |
| Editor state/cursor | SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/MathEditorState.swift |
| Formula input state | SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Keyboard/FormulaInputState.swift |
| AST synchronization and semantic-state construction | SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/FormulaInputState+Sync.swift |
| AST → Expr/Set/Sequence lowering | SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/MathNodeSemanticLowering.swift |
| Workspace dispatch/commit and persisted metadata | SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift |
| Semantic graph types/classification | SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/GraphCore/GraphIntent.swift and SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/GraphCore/GraphClassifier.swift |
| Legacy LaTeX analysis | SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore (parser, simplifier, and PlaneAlgebraClassifier) |
| Plane semantic intent resolution | eMathica/eMathica/CalculatorModules/Plane/Services/PlaneSemanticIntentResolver.swift |
| Plane draft orchestration | eMathica/eMathica/CalculatorModules/Plane/Services/PlaneDraftPreviewService.swift |

### 1.3 Sampling, viewport, renderer, and export locations

| Responsibility | Current location |
|---|---|
| GraphIntent samplers and SampleSet2D | SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SamplingCore/Sampling2D/ |
| Generic Set membership/region sampling | SharedLibraries/EMathicaSamplingEngine/Sources/EMathicaSamplingEngine/RegionSampler2D.swift and SamplingDomain.swift |
| Set adaptive tree/generation | SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/RegionCellTree.swift and SetRepresentationGeneration.swift |
| Plane fallback/quality/viewport policy | eMathica/eMathica/CalculatorModules/Plane/Services/PlaneFallbackSamplingService.swift, PlaneSamplingQualityPolicy.swift, and PlaneSamplingViewportResolver.swift |
| Plane legacy sampling | eMathica/eMathica/CalculatorModules/Plane/Services/PlaneLegacyExplicitSampling.swift and CalculatorModules/Plane/Rendering/ParametricCurveSampler.swift |
| Canvas camera/state | SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CanvasState.swift, Viewport/Viewport.swift, and eMathica/eMathica/CalculatorModules/Plane/Views/PlaneCanvasView.swift |
| Live Plane render layers | eMathica/eMathica/CalculatorModules/Plane/Views/PlaneGridRendererView.swift, PlaneAxisRendererView.swift, and PlaneObjectRendererView.swift |
| Set-to-Plane render bridge | eMathica/eMathica/CalculatorModules/Plane/Services/SetRegionRenderingBridge.swift |
| Persisted object/math/style | SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/MathExpression.swift, MathObject.swift, and MathStyle.swift |
| Internal preview/snapshot PNG | eMathica/eMathica/CoreHome/Preview/ProjectPreviewRenderer.swift and SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceWindowSnapshot.swift |
| Export capability registry and Plane scope | eMathica/eMathica/AI/Data/CapabilityRegistry.json and eMathica/eMathica/AI/ProductDesign/Plane_v1.0_Scope.md |
| Animation metadata/playback | SharedLibraries/EMathicaArtisticSampling/Sources/EMathicaArtisticSampling/AnimationFoundation.swift and SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift |

## 2. Curve and region sampling architecture

### 2.1 Curve dispatch

GraphIntentSampler2D dispatches semantic intents to specialized samplers:

| Graph intent | Sampler | Current behavior |
|---|---|---|
| explicit Y / explicit X | ExplicitFunctionSampler2D | Uniform samples; optional recursive midpoint refinement; undefined and large-jump splits |
| restricted function | PiecewiseSampler2D with one branch | Branch-condition evaluation and branch-change splitting; no equivalent recursive refinement |
| parametric 2D | ParametricCurveSampler2D | Uniform samples plus midpoint refinement in world or screen space |
| polar | PolarCurveSampler2D | Converts r(t) to parametric x/y, then delegates |
| implicit equality | ImplicitCurveSampler2D | Fixed regular field grid and Marching-Squares-like edge interpolation |
| piecewise | PiecewiseSampler2D | Explicit-Y branches only; branch changes split segments |
| point/circle primitive | PrimitiveSampler2D | Point primitive or circle through parametric sampling |
| canonical conic | ConicSampler2D | Ellipse/hyperbola/parabola sampling and rotated-coordinate transforms |
| x-interval inequality | InequalityRegionSampler2D | One rectangular filled region over the requested x/y ranges |

PlaneFallbackSamplingService selects a semantic intent, applies quality
limits, and returns diagnostics plus a SampleSet2D. For implicit curves it
also imposes a bounded grid/evaluation budget. SampleSet2D is renderer
neutral: it carries curve segments, optional regions, issues, dimensions,
source IDs, artifact IDs, and revisions.

The Plane module also has a separate
CalculatorModules/Plane/Rendering/ParametricCurveSampler.swift and
PlaneLegacyExplicitSampling.swift. These are used by the renderer when the
semantic sample set is unavailable or when the legacy Algebra route is chosen.
They use fixed/uniform sampling and are not the same algorithm as the
MathCore samplers.

### 2.2 Adaptive sampling capability

CurveSamplingOptions2D exposes four profiles:

- preview: uniform, approximately 256 initial/max samples, no refinement;
- balanced: basic midpoint refinement, approximately 512→1024 samples,
  shallow depth and a pixel tolerance;
- precise: screen-space midpoint refinement, approximately 768→4096 samples,
  deeper depth and tighter tolerance;
- exploratory: a hybrid profile with larger budgets.

The explicit and parametric MathCore samplers recursively test a midpoint for
world-space or projected screen-space chord error, while also checking
non-finite values and jump thresholds. This is useful bounded refinement, but
it is not a full adaptive plotting algorithm:

- no singularity/pole analysis, derivative/curvature estimate, interval
  enclosure, or domain-partition discovery;
- no shared probing strategy across explicit, parametric, polar, conic,
  piecewise, and implicit samplers;
- piecewise sampling remains essentially uniform;
- implicit sampling remains a fixed grid rather than adaptive contour refinement;
- the Plane legacy samplers bypass the semantic policy;
- the exploratory profile still falls back to the same midpoint-style
  mechanisms; its high-frequency/domain-hint behavior is not implemented;
- no unified cache key includes expression/intent, viewport, quality profile,
  style-independent geometry revision, and parameter values.

There is a second, generic Set sampling architecture:

- RegionSampler2D samples a regular grid from a tri-state SamplingDomain;
- BoundaryDetector2D probes cell corners and center and classifies cells;
- RegionCellTree and RegionRefinementEngine can subdivide boundary/unknown
  cells under depth and budget limits;
- SetMembershipToAdaptiveSamplingGenerator can retain an adaptive tree.

That adaptive Set generator currently keeps the regular SampleSet2D as its
output data boundary; tree refinement does not yet reconstruct a refined
boundary polygon for the live Plane renderer. SetRegionRenderingBridge also
has no confirmed call site in PlaneObjectRendererView. Therefore generic Set
adaptivity is package capability, not current Plane inequality rendering.

### 2.3 Region/inequality behavior

The current Plane inequality path is intentionally narrow:

- GraphClassifier recognizes an x-variable symbolic interval constraint and
  produces GraphIntent.inequalityRegion.
- InequalityRegionSampler2D evaluates the interval endpoints and creates a
  single rectangle spanning the requested y range. It emits vertical boundary
  segments with included/excluded flags.
- It does not render a general predicate such as y > f(x), a conjunction or
  disjunction of predicates, multiple disconnected components, holes,
  curved boundaries, or a robust unbounded-region clipping contract.
- The generic Set/region path has richer membership and boundary-cell metadata,
  but it is not wired through the semantic Plane object renderer.

## 3. Discontinuity handling

### 3.1 What is implemented

Semantic explicit and parametric samplers split paths when:

- evaluation is undefined or non-finite;
- adjacent points exceed a configurable jump distance;
- midpoint refinement detects excessive world/screen-space error.

They report issues such as evaluationUndefined, nonFinitePoint, and
possibleDiscontinuity. Piecewise sampling also splits at branch changes and
condition-evaluation failures. The legacy explicit sampler uses expanded world
bounds and a scale-relative jump threshold.

The implicit sampler omits cells whose field evaluation is undefined, but it
does not perform topological singularity analysis. Conics use parameterized
branches; hyperbola parameter ranges are bounded rather than derived from a
complete asymptote/viewport analysis.

### 3.2 Current limits

- There is no explicit pole/asymptote detector or certified domain partition.
- A discontinuity can be missed if both endpoints and the midpoint look finite
  and the jump threshold is not exceeded.
- Thresholds differ between semantic and legacy paths, so the same formula can
  bridge or split differently.
- Disconnected pieces are represented as separate numeric segments, but there
  is no stable mathematical branch identity carried from the intent into every
  renderer/export path.
- Undefined/unknown region cells are diagnostic data rather than a complete
  boundary reconstruction.

eMathica/eMathicaTests/PlaneExplicitFunctionDiscontinuityTests.swift covers
representative 1/x, shifted reciprocal, tangent-asymptote, continuous-function,
and preview-vs-committed cases. Those tests provide regression evidence for the
tested path; they do not establish mathematical completeness for all
singularities or all sampler backends.

## 4. Zoom, pan, and viewport relationship

### 4.1 Canonical interaction state

CanvasState stores the pixel-space origin offset and points-per-unit scale,
with min/max scale limits. Its GraphCamera derives the world center and
visible mathematical rectangle. PlaneCanvasView applies:

- drag gestures to origin;
- magnification gestures to scale, preserving the world point under the zoom
  anchor;
- the same world/screen transform (including y-axis inversion) for the grid,
  axes, objects, and hit testing.

The canvas state is persisted in the document; interaction flags are runtime
state.

### 4.2 Mismatch risks

- The draft semantic path in PlaneDraftPreviewService uses a fixed
  1024×640-equivalent world half-size (512/scale, 320/scale) around the
  origin. It does not always use the actual CanvasState.visibleWorldRect(in:)
  for the current canvas size.
- PlaneSamplingViewportResolver can project against actual pixel dimensions,
  but its input ranges may already have been created from those fixed values.
- PlaneObjectRendererView resolves committed semantic samples using the
  actual visible world rectangle and actual canvas dimensions, but it currently
  requests the balanced profile synchronously during Canvas rendering.
- Draft preview uses a preview profile during typing/interactions, while
  committed semantic rendering uses balanced quality. There is no shared
  viewport token, cancellation generation, or cache identity across these
  phases.
- lastValidPreviewSamples and lastValidPreviewRegions are not keyed by
  expression/intent identity. A semantic failure can therefore reuse geometry
  from a previous formula unless the surrounding draft state invalidates it.

The practical result is that pan/zoom transforms are coherent at the renderer
level, but sampling bounds, pixel tolerance, and retained preview geometry can
diverge between draft, committed, legacy, and semantic paths.

## 5. Mathematical representation layer

The representation stack has useful separation, but not one canonical plot
artifact:

| Layer | Role |
|---|---|
| Expr | Symbolic expression tree containing integers, rationals, decimals, operations, functions, equations, relations, piecewise, tuples, vectors, matrices, collections, and unknowns |
| ExprEvaluator | Finite numeric evaluation with environment bindings and undefined/non-finite issues |
| SemanticValue | Distinguishes expression, SetDefinition, and sequence semantic IR |
| GraphIntent | Mathematical graph category used for sampler dispatch; it is not screen geometry |
| MathExpression | Persisted document expression with legacy algebra analysis plus AST/source/compute/display and semantic metadata |
| MathObject / MathStyle | Document object identity, type, expression or SetDefinition, parameters, dependencies, and visual style |
| SampleSet2D | Numeric, renderer-neutral snapshot of segments/regions/diagnostics with provenance IDs and revisions |

The dual MathExpression representation preserves compatibility, but it also
allows legacy algebra and semantic metadata to disagree. SampleSet2D does not
embed the original expression or GraphIntent, so downstream code must maintain
its own association. There is no first-class immutable Plane render scene that
combines object ID, intent, sampled geometry, z-order, style, viewport identity,
and diagnostics for all consumers.

The current inequality recognizer is also less general than the SetCore
representation: it is primarily an x-interval constraint, while the generic
Set path has tri-state membership and higher-dimensional domain adapters.

## 6. Renderer architecture

### 6.1 Live Plane renderer

PlaneCanvasView composes independent SwiftUI Canvas layers:

1. PlaneGridRendererView;
2. PlaneAxisRendererView;
3. PlaneObjectRendererView.

Gestures are attached at the Plane canvas level. The object renderer:

- draws construction previews and draft sample segments/regions;
- draws semantic SampleSet2D segments and region polygons when the AST can be
  resolved to a supported GraphIntent;
- draws filled regions and included/excluded boundaries, but uses renderer-side
  opacity values rather than a complete style/export contract;
- falls back to legacy Algebra analysis, PlaneLegacyExplicitSampling, or the
  Plane-specific parametric sampler when semantic sampling is unavailable;
- clips line/ray primitives to the current visible world rectangle.

The renderer is immediate-mode Canvas drawing. It does not persist a reusable
path/scene artifact, and it recomputes semantic samples synchronously in the
view body in the current implementation.

### 6.2 Preview renderer

CoreHome/Preview/ProjectPreviewRenderer.swift is a separate Core Graphics
redraw path used for internal project preview PNG data. It has its own bounds,
geometry extraction, and thumbnail behavior. Its semantic handling focuses on
curve segments and does not provide the live Plane region path as a general
export scene. It can therefore differ from the live Canvas in sampling,
styling, axes/grid policy, and object coverage.

WorkspaceCanvasSnapshotSession can capture the live canvas view to PNG. This
captures canvas pixels, not a renderer-neutral mathematical representation,
and is separate from an export API.

## 7. Current export feasibility

| Output | Current status | Evidence and boundary |
|---|---|---|
| Internal preview PNG | **Implemented, limited** | ProjectPreviewRenderer.renderPNGData and WorkspaceCanvasSnapshotSession provide preview/snapshot data |
| User-facing PNG export | **Partial/planned** | Plane v1 scope requires PNG, transparent PNG, and high-resolution export, but no public export layer/options are present |
| SVG | **Planned / not implemented** | CapabilityRegistry.json marks export.vector.svg planned; no SVG encoder or current-location implementation |
| GIF / MP4 / sequence frames | **Planned / not implemented** | Plane v1 scope reserves these for later phases; no timeline/frame file pipeline |
| Interactive parameter playback | **Implemented, not export** | WorkspaceState has an approximately 30 fps slider playback loop that mutates live parameters and schedules previews |

### 7.1 SVG export requirements

SVG should not be implemented by scraping SwiftUI Canvas pixels. A viable
export contract needs:

1. **Deterministic export options:** world rectangle or camera, output pixel
   dimensions, scale/precision, background, axes/grid/labels, visible layers,
   selection policy, and transparent-background behavior.
2. **A renderer-neutral scene:** stable object IDs and z-order plus finite
   points, polylines, clipped infinite primitives, region polygons, holes or
   components, open/closed boundary markers, styles, and diagnostics.
3. **Unified geometry generation:** one semantic/sampling policy shared by live
   rendering and export, with a cache key containing source revision, intent,
   parameters, viewport, and quality profile.
4. **Region semantics:** correct fill opacity, clipping to export bounds,
   included versus excluded boundaries, and explicit handling of unknown or
   unsupported cells.
5. **Safe serialization:** finite numeric validation, deterministic decimal
   precision, path ordering, line caps/joins/dashes, and optional expression
   metadata.

### 7.2 Animation frame generation requirements

Interactive slider playback is not a frame renderer. A deterministic frame
pipeline should accept:

- an immutable document/object snapshot;
- a frame index, time, and parameter map (the existing
  ArtisticFrameRequest/frame-identity foundation can supply this metadata);
- an explicit camera/visible world rectangle, output size, scale, and quality
  profile;
- a parameter-only evaluation context that does not mutate the live document
  or undo history.

It must then produce a renderer-neutral scene and PNG/SVG frame with stable
sampling/cache identity, cancellation, progress, diagnostics, and deterministic
handling of discontinuities and regions. A later encoder can assemble frames
into an image sequence, GIF, or video with fixed frame rate, duration, loop or
ping-pong policy. Current playback does none of these file-oriented steps.

## 8. Existing limitations and architectural risks

1. **Two semantic authorities.** Structured AST/GraphIntent and AlgebraCore
   classify overlapping formulas independently.
2. **Inconsistent plotting backends.** MathCore samplers, Plane legacy
   samplers, live Canvas, and Core Graphics preview do not share one geometry
   contract.
3. **Adaptive terminology overstates coverage.** Midpoint refinement is
   bounded and intent-specific; piecewise/implicit/legacy paths remain largely
   uniform.
4. **Discontinuity detection is heuristic.** Jump thresholds and finite-value
   checks are not a certified singularity/domain analysis.
5. **Inequalities are narrow.** Current Plane rendering covers a rectangular
   x-interval region, not general y-dependent predicates or Boolean sets.
6. **Set adaptivity is disconnected.** Generic boundary-cell trees and
   refinement exist, but the refined tree does not become a live Plane region
   geometry artifact.
7. **Viewport identity is fragmented.** Draft fixed ranges, committed actual
   ranges, and preview/legacy quality policies can disagree.
8. **Stale preview risk.** Retained last-valid geometry lacks an expression/intent
   identity key.
9. **No shared render scene.** Export, preview, Canvas drawing, hit testing, and
   animation cannot currently consume the same immutable geometry/style object.
10. **Export is not deterministic yet.** There is no public camera/options
    contract, vector encoder, high-resolution/transparent PNG policy, or frame
    sequence implementation.

## 9. Recommended next phases (design and validation only)

### Phase 1A — Canonical pipeline and boundary freeze

- Decide whether semantic GraphIntent becomes the canonical plot authority for
  all supported Plane intents, with AlgebraCore explicitly retained only as a
  compatibility fallback.
- Publish an intent truth table covering AST lowering, commit, draft preview,
  committed rendering, hit testing, project preview, and export.
- Define error/unknown/unsupported behavior and stable source/intent identity.

### Phase 1B — Viewport contract and sampling identity

- Derive all sampling bounds from the actual CanvasState camera and canvas
  pixel size.
- Define a viewport token containing world rectangle, pixel dimensions,
  points-per-unit, y orientation, and camera revision.
- Define cache keys including expression/intent revision, parameters,
  viewport token, quality profile, and sampler version.
- Add generation/cancellation rules before moving more work into Canvas redraw.
- Key retained preview geometry by expression/intent identity.

### Phase 2 — Unified adaptive curve sampling

- Create one strategy interface for explicit, parametric, polar, conic, and
  piecewise curves.
- Add bounded domain probing, asymptote/pole hints, curvature or interval
  estimates, screen-space error, deterministic segment boundaries, and
  evaluation budgets.
- Treat implicit contours separately with adaptive cell refinement rather than
  pretending a fixed Marching-Squares grid is equivalent.
- Shadow-compare the strategy with the current samplers on regression fixtures
  before changing the live policy.

### Phase 3 — General inequality and region rendering

- Define a general 2D membership/predicate contract for x/y relations,
  conjunction/disjunction, complements, and tri-state evaluation.
- Integrate SetSamplingDomainAdapter, boundary classification, and adaptive
  cell refinement into the Plane object lifecycle.
- Produce boundary polygons/components/holes with included/excluded semantics,
  clipping, diagnostics, source IDs, and revisions.
- Add fixtures for curved boundaries, disconnected components, holes,
  boundary-on-grid cases, and unknown membership.

### Phase 4 — Renderer-neutral Plane scene

- Introduce an immutable PlaneRenderScene (or equivalent) containing
  geometry primitives, region topology, object identity, z-order, style,
  camera, and diagnostics.
- Make live SwiftUI Canvas, Core Graphics preview, hit testing, and future
  exporters adapters of that scene.
- Remove renderer-specific opacity and sampling decisions from the semantic
  geometry contract.

### Phase 5 — SVG and robust PNG export

- Implement export options and deterministic scene snapshots.
- Encode curves, clipped primitives, region fills, open/closed boundaries,
  styles, axes/grid policy, and optional metadata.
- Add structural SVG tests, pixel/golden PNG tests, and large/high-resolution
  budget tests.

### Phase 6 — Deterministic animation frames

- Evaluate immutable object snapshots at (frameIndex, time, parameters).
- Reuse the scene/sampling cache with frame identity and cancellation.
- Render frames to PNG/SVG, then add sequence/GIF/video encoding as separate
  layers. Define FPS, duration, looping, parameter interpolation, and
  discontinuity policy.

### Phase 7 — Acceptance validation

- AST → GraphIntent fixtures for every supported template and relation.
- Curve quality/zoom consistency and no-bridge discontinuity fixtures.
- Inequality topology/open-closed-boundary fixtures.
- Renderer parity tests between live Canvas, preview PNG, and SVG scene data.
- Deterministic animation hash/frame-count tests.
- Run app-target visual tests on a compatible simulator/device and report
  source, test, and runtime evidence separately.

## 10. Read-only evidence reviewed

Representative tests and documents inspected during this audit:

- eMathica/eMathicaTests/PlaneExplicitFunctionDiscontinuityTests.swift
- eMathica/eMathicaTests/PlaneFallbackSamplingServiceTests.swift
- eMathica/eMathicaTests/PlaneSemanticPreviewPolicyTests.swift
- eMathica/eMathica/AI/Data/CapabilityRegistry.json
- eMathica/eMathica/AI/ProductDesign/Plane_v1.0_Scope.md
- SharedLibraries/EMathicaSamplingEngine/Sources/EMathicaSamplingEngine/RegionSamplingRequest.swift
- SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetRepresentationGeneration.swift
- SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/RegionCellTree.swift

This document records the current architecture and boundaries; it does not
claim that the recommended phases have been implemented.
