# Surface Sampling V3 Development Status

> **Archive note (Phase 8A-2.5A):** this document is a historical development
> status snapshot. Since the V1/V2 product runtime was removed, V3 is the only
> surface runtime; statements below that describe V2 as the visible default or
> the cutover gate as pending are no longer the active architecture. Keep for
> history; do not treat as the current production description.

**Architecture source of truth:** `SurfaceSamplingV3ArchitectureSpecification.md`  
**Current phase:** Phase 7 — Controlled Cutover preparation (all available SamplingEngine and renderer-bridge automatic gates passed; an opt-in V3 renderer-writer path requires product compilation and one batched iPad device session).  
**V2 product-path status:** V2 remains the visible default. `v3Shadow` retains the V2-visible comparison route; `v3Runtime` is an opt-in V3 sampling and renderer-writer route with `legacy` retained for rollback.

## Phase 0 — Contract Freeze

Completed. The frozen contract defines canonical dyadic sampling, versioned tick-scale resolution, Regular/Special boundaries, SharedBoundaryTopology ownership, CAS-first semantics, Camera/Sampling separation, FullGeneration/GenerationDelta, and atomic topology publication.

## Phase 1 — Foundation

### Implemented in this phase

- `DyadicCoordinateV3`, `SamplingTickScaleV3`, canonical `SamplingBlockIDV3`, and Camera-free `SurfaceSamplingIdentityV3`.
- `SamplingTickScaleResolverPolicyV1`, including explicit/implicit/parametric anchor selection.
- `DyadicSampleStoreV3`: isolated actor-backed LRU sample cache keyed by mathematical identity plus exact dyadic coordinates.
- `SharedBoundaryTopologyStoreV3`: canonical vertex/edge/face ownership and canonical non-dyadic mathematical topology events.
- `SurfaceGenerationCoordinatorV3`: FullGeneration/GenerationDelta classification, stale/cancel retention, and `AtomicTopologyUpdateGroupV3` publication validation.

### Required focused tests

- dyadic coordinate/sample identity;
- ResolverPolicyV1 fixture;
- canonical boundary ownership and non-dyadic event registration;
- retained/added block delta accounting;
- stale/failed/incomplete generation retention;
- no-work delta for an unchanged active block set.

### Verification

- `swift test --filter SurfaceSamplingV3FoundationTests`: 9/9 passed.
- `swift test`: 425 tests across 66 suites passed (2026-08-13); pre-existing V2 deprecation warnings remain, with no new failures.

### Phase gate

**Completed.** The Foundation is isolated, deterministic, Camera-free, and does not modify V2 behavior or the active product path.

## Phase 2 — Explicit Regular Path

### Implemented in this phase

- `RegularExplicitBlockSamplerV3`: one uniform dyadic grid per complete 2D tick-sized block; a block never locally subdivides.
- Regular admission refuses outside, boundary, undefined, or unresolved input and routes it to `requiresSpecial`; it never fabricates a bridge mesh.
- `RegularBlockFidelityPolicyV3` and `RegularBlockRefinementSelectorV3`: whole-block integer-exponent refinement only, capped at the frozen initial `+3` policy limit.
- Regular samples are keyed by `DyadicSampleKeyV3`, so neighboring blocks reuse their mathematically identical dyadic edge samples through the V3 LRU store.

### Verification

- `swift test --filter RegularExplicitSamplingV3Tests`: 5/5 passed.
- `swift test`: 429 tests across 67 suites passed (2026-08-13); existing V2 deprecation warnings remain and no V3 failure was introduced.

### Phase gate

**Implementation gate complete; product comparison gate pending.** The isolated V3 regular path produces deterministic whole-block meshes. It is now wired behind the opt-in `v3Runtime` product flag; an iPad corpus comparison remains a required migration gate, not a substitute for this unit-level verification.

## Phase 3 — Shared Boundary Topology & Deterministic Transition

### Implemented in this phase

- `CanonicalEdgeProfileV3` is now owned by `SharedBoundaryTopologyStoreV3`; competing profiles for the same canonical edge are rejected.
- `DeterministicDyadicTransitionPolicyV3` produces a renderer-neutral, orientation-aware regular-path transition plan from canonical dyadic edge order (validated for 1:4); generic Delaunay/ear-clipping is not used.
- `RegularExplicitBlockSampleV3` exposes canonical vertex IDs, and `CanonicalMeshAssemblerV3` merges adjacent block fragments through those IDs with stable block and vertex ordering.

### Verification

- `swift test --filter RegularTransitionTopologyV3Tests`: 3/3 passed.
- Combined V3 focus (`SurfaceSamplingV3FoundationTests`, `RegularExplicitSamplingV3Tests`, `RegularTransitionTopologyV3Tests`): 17/17 passed.

### Gate status

**Per-route and first mixed-boundary topology gates complete.** Regular, Special, implicit, and the admitted Regular/Special mixed route each publish only topology-admitted artifacts through `SurfaceGenerationCoordinatorV3`. The mixed route accepts only an exactly matching dyadic boundary profile and no owner-scoped non-dyadic event on that shared edge; it defers the entire affected update group otherwise. Product selection remains intentionally deferred to the controlled-cutover gate.

## Phase 5 foundations — CAS FeatureMap + Special Block

### Implemented before runtime routing

- `CASMathematicalFeatureMapAnalyzerV3`: adapts existing MathCore semantic analysis into a typed V3 map without duplicating CAS or treating its domain analysis as a geometric solver. Its `partial` and `unknown` results remain explicit.
- `BlockFeatureClassifierV3`: combines typed semantic information with numerical probe classifications; unknown CAS semantics conservatively route to Special/`unresolved`, and `ImplicitCrossingState` remains orthogonal to `BlockFeatureClass`.
- `SpecialRefinementFieldV3`: anchored local dyadic quadtree with the frozen initial `+3` cap, deterministic 2:1 balance closure, and canonical block-boundary profile publication. Its initial scaffold now exactly follows the frozen formula `h = T * 2^(baseExponent - R)`: the default `baseExponent = -3` therefore begins with `8×8` leaves, not one `T`-wide leaf.
- `SpecialExplicitTopologyPlannerV3`: deterministic local topology for an admitted explicit Special field. It fans only explicitly `connected` leaves over every adjacent dyadic boundary endpoint; `disconnected`, `excluded`, and `uncertain` leaves publish no guessed triangle. The resulting plan retains canonical vertex identity and rejects unsplit vertices on triangle edges.
- `SpecialExplicitTopologyMesherV3` and `SpecialExplicitSurfaceRuntimeV3`: evaluate only canonical plan vertices through the V3 LRU, defer the whole pending candidate if any vertex is not mathematically admitted, retain the prior active artifact, and publish a complete Special target set atomically through `SurfaceGenerationCoordinatorV3`. When owner-scoped domain-boundary evidence is present, the runtime instead publishes the boundary-conforming event-vertex fragment in that same generation.
- `DomainBoundarySpecialCriterionV3`: numeric fallback for partial/unknown domain analysis. It uses `SurfaceEvaluator` classification only to bisect a canonical dyadic leaf edge, then publishes the localized (potentially non-dyadic) boundary point as an owner-scoped `MathematicalTopologyEventV3`, never as a floating sampling key. Such events now travel with a validated Special generation and enter `SharedBoundaryTopologyStoreV3` atomically.
- `SurfaceTopologyVertexIDV3`/`TopologyMeshAssemblerV3`: explicit topology meshes may now reference either a dyadic sampling vertex or an owner-scoped non-dyadic event. Assembly deduplicates only by those canonical identities, never by floating proximity.
- `DomainBoundaryPolygonMesherV3`: boundary-conforming local polygon mesh for the initial unambiguous domain-boundary case. It consumes the numeric criterion's canonical-edge events as event vertices and accepts exactly one local component (two edge crossings); zero, four, or otherwise ambiguous crossings defer rather than guessing a connection.
- `AxisAlignedSpecialCutCriterionV3` and `TangentAxisAlignedSpecialCutResolverV3`: direct-variable `tan(x)` / `tan(y)` discontinuities resolve the algebraic `π/2 + nπ` cuts in the relevant tick block, refine only an anchored dyadic Special neighborhood through the frozen `+3` limit, and exclude the terminal leaves. An asymptote has no finite height, so this path intentionally emits no fabricated surface/event vertex and no triangle may cross it.
- `PointSpecialExclusionCriterionV3` and `DirectOriginSingularityResolverV3`: the initial exact corpus case `1/(x²+y²)` refines and excludes the local dyadic neighborhood of the known origin singularity. Every leaf incident to an exact dyadic singular point is excluded, so neighboring conforming fans cannot reintroduce an undefined endpoint.
- `PiecewiseAxisAlignedSpecialCutResolverV3`: direct `x relation c` / `y relation c` piecewise branch conditions resolve to an exact parameter-space cut and use the same local dyadic exclusion strategy; no jump bridge is created.
- `DefaultSpecialExplicitRequestResolverV3`: the isolated CAS/numeric-to-request seam constructs complete `SpecialExplicitBlockRequestV3` values only for blocks intersecting the supported boundary/tangent/origin-singularity/axis-aligned-piecewise feature. Proven unaffected blocks explicitly return `regular` and retain the Regular admission check; unsupported `tan(g(x,y))`, transformed singularities, non-axis-aligned piecewise conditions, and unresolved semantics return an explicit deferred result and never silently fall through to Regular.
- `RegularExplicitFidelityEstimatorV3`: Camera-free position/normal/oscillation evidence against the next dyadic lattice level. The estimator is policy-versioned, reuses probes through the V3 LRU, and now drives whole-block exponent selection in both isolated Regular and mixed Explicit runtimes after deterministic unequal-exponent transitions were admitted.
- `RegularSurfaceSamplingBenchmarkV3`: renderer-free benchmark record covering block/sample/unique-vertex/triangle/cache/time dimensions. It does not claim to measure Metal or device FPS.
- `SpecialSurfaceSamplingBenchmarkV3`: equivalent renderer-free benchmark over a pre-classified Special topology plan.

### Verification

- `swift test --filter MathematicalFeatureMapV3Tests`: 4/4 passed.
- `swift test --filter SpecialRefinementFieldV3Tests`: 3/3 passed.
- `swift test --filter SpecialExplicitTopologyV3Tests`: 4/4 passed (mixed local-depth topology, determinism, no unsplit triangle-edge vertex, connectivity exclusion, LRU reuse, and benchmark record).
- `swift test --filter SpecialExplicitSurfaceRuntimeV3Tests`: 4/4 passed (atomic publish/no-work reuse, deferred delta retaining the actual active artifact, canonical topology-event publication, and runtime boundary-event mesh publication).
- `swift test --filter DomainBoundarySpecialCriterionV3Tests`: 3/3 passed (numeric domain boundary localization, canonical edge event ownership, and event-vertex polygon assembly).
- `swift test --filter AxisAlignedSpecialCutCriterionV3Tests`: 7/7 passed (algebraic tangent cut resolution, dyadic refinement/exclusion, no cross-asymptote triangle, direct-origin singular exclusion, direct axis-aligned piecewise cut, automatic Special request routing/defer boundary, adjacent-block atomic topology group, and renderer-free Special benchmark record).
- `swift test --filter RegularExplicitFidelityEstimatorV3Tests`: 2/2 passed (flat base exponent and oscillatory whole-block refinement request).
- Combined V3 Special/mixed/corpus/runtime/topology regression: 23/23 passed.
- `swift test` in `EMathicaSamplingEngine`: 485 tests across 82 suites passed (2026-08-13), including the initial `8×8` Special scaffold, automatic block-local Regular/Special tangent routing, non-dyadic shared-event deferral, full-generation invalidation, generation benchmark schema, and unequal-Regular-exponent transition coverage. Existing V2 deprecation warnings remain; no V3 failure was introduced.

### Deliberate limitations

- The existing MathCore `DomainAnalyzer` supplies semantic predicates but explicitly does not solve them into boundary geometry. V3 therefore marks those results `partial` and retains numerical Special routing; no exact boundary triangulation has been claimed.
- The first explicit Special topology solver requires a feature-specific connectivity/exclusion map from a boundary/cut/singularity criterion. It now handles the deliberately narrow, provable initial corpus listed above, including direct-variable tangent, direct-origin reciprocal singularity, and direct axis-aligned piecewise conditions. Multi-component/non-convex domain boundaries, `tan(g(x,y))`, transformed/non-point singularities, non-axis-aligned or multi-condition piecewise cuts, and CAS/numeric unresolved features still defer. No such unresolved Special artifact may enter the product renderer.

## Phase 6 foundations — Implicit Strategy + Controlled Cutover Guard

### Implemented in the isolated V3 path

- `ImplicitCornerEvidenceV3` and `ImplicitCrossingDetectorV3` make numerical implicit crossing evidence explicit while keeping it orthogonal to `BlockFeatureClassV3`.
- `ImplicitBlockTopologyV3` supplies canonical `T³` corners and faces; adjacent implicit blocks register exactly one shared face in `SharedBoundaryTopologyStoreV3`.
- `ImplicitMeshingStrategyV3` is a typed, Camera-free, renderer-free extension seam. `DeferredImplicitMeshingStrategyV3` remains the safe default and never silently routes through V2's implicit sampler.
- `MarchingTetrahedraImplicitMeshingStrategyV3` is the first selected V3 strategy for a complete non-degenerate `T³` block. It consumes a typed scalar-field evaluator, caches finite and undefined corner evidence by `SurfaceSamplingIdentityV3 + DyadicSampleKeyV3`, emits owner-scoped canonical-edge implicit-zero events, and defers undefined/zero-contact cases rather than guessing their topology.
- `ImplicitSurfaceRuntimeV3` applies the same full/delta, retained-active-artifact, canonical event registration, and atomic publication rules to the chosen implicit strategy. It remains isolated from the product renderer and V2 facade.
- `ImplicitSurfaceSamplingBenchmarkV3` records only deterministic scalar-cache and canonical mesh work; it makes no GPU, frame-time, watertightness, or device claim.
- `SurfaceTopologyValidatorV3` is a renderer-free pre-publication admission check used by all isolated V3 runtimes. It rejects invalid indices, duplicate/degenerate triangles, non-finite vertices, and non-manifold edges; it reports (but does not misclassify) expected mathematical open edges.
- `BlockSamplingStrategyV3` has a typed default router: explicit Regular blocks take the Regular route, any non-Regular feature takes Special, and implicit `candidate`/`confirmed` crossings take the independent implicit route. These three dimensions therefore cannot collapse into an untyped sampler payload.
- `SurfaceSamplingV3CutoverGate` encodes the phase-7 preconditions: regular/special/implicit corpus, topology and benchmark gates, device visual flow, Camera-only trace, and verified V2 rollback are all mandatory before any product flag may select V3.

### Verification

- `swift test --filter ImplicitSurfaceStrategyV3Tests`: 8/8 passed (crossing classification, shared faces, explicit deferred default, canonical crossing-event mesh, adjacent-face event reuse, lifecycle retention, dyadic scalar LRU reuse, and renderer-free benchmark record).
- `swift test --filter SurfaceSamplingV3CorpusTests`: 3/3 passed, now including renderer-free implicit sphere-quarter and offset-cone fragments with finite event vertices and non-degenerate triangle indices.
- `swift test --filter SurfaceSamplingCutoverGateV3Tests`: 2/2 passed.
- `swift test --filter BlockSamplingStrategyV3Tests`: 1/1 passed.
- `swift test --filter 'ImplicitSurfaceStrategyV3Tests|RegularSurfaceRuntimeV3Tests|SpecialExplicitSurfaceRuntimeV3Tests'`: 15/15 passed, including adjacent-block implicit topology admission.
- `swift test --filter SurfaceTopologyValidationV3Tests`: 2/2 passed (duplicate/degenerate triangle and non-finite-vertex rejection).
- `swift test` in `EMathicaSamplingEngine`: 472 tests across 80 suites passed (2026-08-13) after the direct negative admission tests; existing V2 deprecation warnings remain.

### Deliberate limitations

- The initial selected V3 strategy is intentionally restricted to a single complete, non-degenerate block. It does not yet provide adaptive octree refinement, cross-block watertightness proof, special-feature cuts/exclusions, or device performance evidence; those remain cutover gates. The existing V2 tetrahedral sampler is not an implicit-strategy implementation.
- The cutover gate is an executable admission contract, not evidence that its inputs are currently true. `v3Runtime` is a deliberately narrow opt-in writer for supported explicit surfaces; V2 remains the default until the full product/device corpus has passed.

## Regression note

- The focused V3 renderer-bridge and DisplayCube Metal tests pass. A full `EMathicaRenderingCore` run on this dirty shared workspace still has one pre-existing `RenderingCoreTests` fixture failure: it attempts to admit a `.surface` primitive containing one point and no triangle indices, which current renderer admission correctly rejects as invalid surface topology. This is outside the V3 change set; it is recorded rather than silently weakened or rewritten here.

## Phase 4 — Renderer / Lifecycle Integration

### Implemented in this phase

- `MathematicalDisplayCube` is renderer-only state in `EMathicaRenderingCore`. `MathematicalMetalViewHost` forwards it to Metal as six world-space fragment clipping planes; it does not alter CPU mesh topology, sampling identity, or GPU mesh resource identity.
- `SurfaceRenderArtifactV3` carries a validated generation plus renderer-neutral `TriangleMesh`. `SurfaceRenderArtifactRenderingBridgeV3` is the one-way bridge to the existing `MathematicalRenderPrimitive` admission boundary; it owns neither Camera, DisplayCube, GPU resource, cache, nor mutable view state.
- `RegularExplicitSurfaceRuntimeV3` is an isolated, Camera-free executable lifecycle shell for the explicit Regular path. It plans complete blocks from mathematical bounds, uses FullGeneration/GenerationDelta, retains a stable active artifact, keeps its canonical topology authority across deltas, performs no-work reuse for an unchanged block set, and routes any non-Regular block to Special without publishing a partial mesh. A declared mathematical `invalidatedBlock` now upgrades to FullGeneration as required by the frozen contract rather than partially replacing a retained block.
- `RegularAdaptiveMeshAssemblerV3` consumes whole-block exponent choices and replaces only a coarse block's boundary-adjacent cell triangles with deterministic canonical-edge fans when its neighbor is finer. It never locally subdivides a Regular block; a focused 1:4 adjacent-block fixture verifies the assembled mesh has no T-junction and retains canonical shared samples.
- `RegularExplicitSurfaceRuntimeV3` now accepts a versioned `RegularBlockFidelityPolicyV3` in addition to its fixed-exponent fixture initializer. The policy path selects a single Camera-free exponent per complete block, then publishes the adaptive regular transition atomically with its shared-boundary profile.

### Verification

- `swift test --filter DisplayCubeMetalClippingV3Tests`: 2/2 passed (Metal shader compilation and mesh-resource identity reuse included).
- `swift test --filter SurfaceRenderArtifactRenderingBridgeV3Tests`: 1/1 passed.
- `swift test --filter RegularSurfaceRuntimeV3Tests`: 2/2 passed.
- `swift test` in `EMathicaSurfaceRenderingBridge`: 45 tests across 12 suites passed (2026-08-13).

### Deliberate limitations

- `v3Runtime` selects V3 at `SpaceCanvasView`'s sampling boundary and publishes only validated V3 artifacts through `SurfaceRenderArtifactRenderingBridgeV3` into `Mathematical3DView`. `v3Shadow` remains V2-visible evidence-only; V2 remains the default path.
- The Metal test proves shader compilation, uniform wiring, and cached-resource reuse. It is not a visual/device proof that all six planes produce the desired on-screen clipping.
- The automatic regular path is renderer-neutral. Metal/device visual correctness and measured GPU/frame cost remain device gates; package topology checks do not replace them.

## Product V3 integration — controlled-cutover preparation

### Implemented

- `SurfaceRuntimeMode.v3Shadow` is the opt-in V2-visible comparison flag, while `SurfaceRuntimeMode.v3Runtime` selects V3 sampling plus the V3 renderer writer through `EMATHICA_SURFACE_RUNTIME_MODE=v3runtime`. The default remains `v2Validation`; `legacy` remains the explicit rollback mode.
- `SurfaceRuntimeV3ShadowCoordinator` consumes the actual visible Space function objects and mathematical display viewport. It derives `AxisTickContextV3` from `MathematicalViewport3D.majorTickStep`, resolves the versioned dyadic `SamplingTickScaleResolverPolicyV1`, and constructs a Camera-free `SurfaceSamplingIdentityV3`.
- Both V3 modes use `MixedExplicitSurfaceRuntimeV3` for supported explicit `z=f(x,y)` inputs. `DefaultSpecialExplicitRequestResolverV3` yields per-block Special requests only where a supported feature intersects the block; all unaffected blocks remain Regular. The mixed runtime atomically assembles the two classes only when their dyadic shared profile is identical and contains no owner-scoped non-dyadic event; otherwise it defers the full group. In `v3Runtime`, the admitted artifact crosses `SurfaceRenderArtifactRenderingBridgeV3` into `Mathematical3DView`; `MathematicalMetalViewHost` receives the renderer-only DisplayCube as six fragment clip planes. Camera remains outside V3 sampling identity.
- The initial `v3Runtime` publication deliberately uses the frozen Regular base exponent `-3`. The engine's adaptive-fidelity strategy remains implemented and tested, but a full initial cube-wide fidelity sweep is not allowed to delay the first visible artifact; a future settled replacement generation must be scheduled explicitly and traced as such.
- A Camera drag does not call the Space sampling entry point, and the shadow coordinator is invoked only from the existing object/viewport sampling boundary. It therefore creates no V3 sampling work for a Camera-only change.
- Trace output is `[SurfaceV3Trace]` JSONL. It records the selected dyadic tick, `mixed-published` per-class block counts, triangle count, `rendererBoundary`, or an explicit `mixed-deferred`/failure reason. `v3Runtime` additionally emits `[SurfaceRuntimeV3Writer]` when the admitted artifact is written to the existing renderer boundary.

### Verification and environment boundary

- `SurfaceGenerationBenchmarkV3` extends the renderer-free record with `generationType`, retained/added/removed/invalidated block counts, reused/new samples, reused/rebuilt mesh fragments, shared-topology updates, and atomic topology-group count. The delta fixture proves one retained + one added block is reported as reuse rather than a full rebuild; a separate fixture proves a mathematical invalidation becomes FullGeneration and retains its invalidated-block count for the benchmark record.
- SamplingEngine automatic V3 coverage passed in full: 491 tests across 83 suites (2026-08-14). The focused Regular set is 8 tests across 3 suites, and the focused Special/mixed set is 23 tests across 6 suites, including unequal `1:4` whole-block transitions, `8×8` Special base scaffolding, a strict T-junction scan, and a real block-local `tan(x)` Regular/Special split.
- `swift test` in `EMathicaSurfaceRenderingBridge` passed: 45 tests across 12 suites (2026-08-13), after compiling all 25 V3 SamplingEngine source files from a clean bridge build directory. The V3 artifact bridge continues to cross the existing renderer admission boundary without owning Camera, DisplayCube, or GPU resources.
- An iOS product compile was attempted through `xcodebuild -showdestinations -derivedDataPath /private/tmp/emathica-v3-xcode-dd`. Package resolution succeeded, but this host has no eligible iOS destination: the scheme requires iOS 26.5 and Xcode reports that platform is not installed. A macOS destination is not offered by the iOS-only scheme. The product source integration therefore remains **uncompiled in this environment**; package success must not be treated as product/device validation.

### Remaining cutover work

- `v3Runtime` now selects V3 as the renderer writer, bridges a validated V3 artifact into `Mathematical3DView`, and enables the existing Metal DisplayCube clip planes. GPU resource replacement, upload-byte, and frame-timing counters are still not bridged into V3 JSONL, so they remain device instrumentation work rather than a pass.
- The initial `v3Runtime` product route accepts only explicit `z=f(x,y)`. Other explicit orientations, parametric, and implicit product lowering remain explicitly deferred.
- The implemented initial mixed route intentionally does not claim a general event-aware or unequal-density Regular/Special transition solver. A non-dyadic event or refined Special profile on a Regular shared edge is deferred, as required to avoid guessed crack repair. Shadow remains evidence-only, and no renderer selection/cutover claim is made.

## Human Device Gate — Phase 7 shadow/cutover evidence

**Prerequisite:** install the iOS 26.5 platform in Xcode (Settings → Components), then build the `eMathica` scheme for the target iPad. Launch once with `EMATHICA_SURFACE_RUNTIME_MODE=v3runtime` and `EMATHICA_SURFACE_V3_TRACE=1`; use `v3shadow` for the paired V2-visible comparison, and `legacy` only to verify rollback.

**One batched session:** for each available quality profile, enter `z=0`, `z=x²+y²`, `z=sin(x)sin(y)`, `z=sin(xy)`, `z=1/(x²+y²+0.1)`, `z=sqrt(1-x²-y²)`, and `tan(x)`. Capture front, oblique, and top views; rotate the Camera without changing the mathematical viewport; zoom within one ActiveBlockSet, cross one block boundary, change the sampling tick, then return to the prior region. Capture the corresponding V2 run for the same inputs. If the product currently accepts a direct piecewise formula, add one axis-aligned cut case.

**Collect:** `[SurfaceV3Trace]` JSONL (including `mixed-published`/`mixed-deferred` and `rendererBoundary`), `[SurfaceRuntimeV3Writer]`, `[SurfaceRuntimeFacadeV2]`, `[SurfaceSamplingDemandV2]`, Metal/runtime trace, FPS/frame interval overlay, and screenshots or a screen recording covering the `sin(xy)` perimeter, domain boundary, tangent cut, DisplayCube edges, generation replacement, and rollback to `legacy`/V2. Record the DisplayCube ranges, major AxisTicks, selected profile, device model, OS/build number, and any visual hole, crack, flicker, artifact pop, or frame stall.

**Pass criteria:** Camera-only rotation emits no V3 sampling trace and no sample/mesh rebuild; unchanged ActiveBlockSet has zero new sampling; a single-block expansion produces only delta work; return-pan demonstrates cache reuse; `v3Runtime` emits `[SurfaceRuntimeV3Writer] disposition=published` and V3 `rendererBoundary` records with renderer/clipping available; Special work reports valid/deferred disposition rather than fabricated geometry; six-plane clipping is visually correct; `v3Shadow` leaves V2 visible and unchanged; rollback restores the prior V2/legacy output; and no crack/T-junction/flicker or unacceptable frame-time regression appears in the recorded corpus. Any failure is a concrete diagnosis input, not evidence for cutover.

## Architecture exceptions

None identified.
