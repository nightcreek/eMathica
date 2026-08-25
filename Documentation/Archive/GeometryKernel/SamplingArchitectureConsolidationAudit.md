# V2 Runtime Architecture Consolidation Audit

Date: 2026-07-30  
Scope: read-only source and test-path audit. No runtime, sampling, LOD,
publication, rendering, or Metal behavior was changed.

## Current Architecture

```text
Surface input
  -> SurfaceSamplingRequest
  -> AdaptiveSurfaceRefinementRun
       owns session, cache, tree records, queue, ledger, history
       initialize / refine / refine(quantum:) / makeSnapshot
  -> SurfaceLODController
       owns mode/profile/quantum intent and artifact publication requests
  -> SurfaceLODArtifactStore
  -> SurfaceLODArtifact
  -> EMathicaSurfaceRenderingBridge
  -> MathematicalRenderPrimitive / Rendering admission
  -> existing MetalRenderBackend and host-owned GPU cache

EMathicaSurfaceRuntimeBenchmark
  -> observes public APIs and published artifacts only
```

`AdaptiveSurfaceRefinementRun` is the only V2 owner of evaluator/session,
coordinate cache, patch records, priority queue, budget ledger, scheduler
history, and current view/quality state. The scheduler loop is in
`AdaptiveSurfaceRefinementRun.refine`; `refine(quantum:)` is the bounded
progress entry used by the controller.

## Runtime Path Inventory

| File | Path / responsibility | Status | Consolidation recommendation |
|---|---|---|---|
| `AdaptiveSurfaceSamplerV2.swift` | `AdaptiveSurfaceRefinementRun` lifecycle and scheduler | Keep | Canonical V2 runtime path. |
| `AdaptiveSurfaceSamplerV2.swift` | `AdaptiveSurfaceSamplerV2.debugSnapshot` | Keep temporarily | Compatibility facade only: creates a Run, calls `initialize`, `refine`, `makeSnapshot`; it does **not** retain a second scheduler loop. Migrate most direct tests to Run APIs; retain one facade-equivalence regression. |
| `AdaptiveSurfaceMeshPrototype.swift` | `ConformingMeshAssembler.assemble(run:)` / `Run.makeCommittedMesh()` | Keep | Canonical cache-backed assembly. It obtains points via `SurfaceEvaluationSession.point(for:)`, never evaluates the source. |
| `AdaptiveSurfaceMeshPrototype.swift` | `debugMesh` -> `debugSnapshot` -> `assemble(snapshot:source)` | Migrate, then candidate for removal | This is the remaining evaluator-based debug/prototype assembly path. `assemble(snapshot:source)` calls its local source evaluator and can duplicate evaluation outside a persistent Run. |
| `SurfaceLODController.swift` | Candidate -> transaction/store publication | Keep, repair separately | Only controller publication path found. It has no direct renderer/Metal call. Phase 6B-1A showed a freshness gap between current Run assembly and retained validated artifact; do not remove code before that repair is designed. |
| `SurfaceLODArtifactStore.swift` / `SurfaceLODArtifactCommit.swift` | Conditional and validated lanes | Keep | The last-known-good policy is intentional. It needs a future current-run revision/freshness invariant, not deletion. |
| `SurfaceArtifactRenderingBridge.swift` | Artifact -> primitive | Keep | V2's only bridge package exit. It does not expose Run, tree, queue, evaluator, or budget. |

## Deprecated / Prototype Paths

### `AdaptiveSurfaceSamplerV2.debugSnapshot`

Status: **facade, not an independent runtime**.

The method is still a one-shot API, but its implementation is now exactly:

```text
create Run -> initialize -> refine -> makeSnapshot
```

Therefore it is not safe to describe it as a duplicate scheduler. It remains
useful for compatibility and deterministic one-shot harness tests. Its test
callers should be reduced to a small facade-equivalence suite after lifecycle
coverage has been migrated to direct Run APIs.

### `AdaptiveSurfaceSamplerV2.debugMesh`

Status: **real migration candidate**.

It creates a one-shot debug snapshot and sends that snapshot plus the geometry
source to `ConformingMeshAssembler.assemble(snapshot:source)`. The latter has
a local evaluator path (`source.evaluate`) and is not cache-backed by a
persistent Run. This conflicts with the current assembly rule:

```text
AdaptiveSurfaceRefinementRun -> retained evaluation cache -> assemble(run:)
```

This path is test/prototype-only and is not production-selected, but it should
be migrated before any removal. Its focused test users are currently in
`AdaptiveSurfaceMeshPrototypeTests.swift`; `AdaptiveSurfaceSamplerV2Tests.swift`
also contains the one-shot snapshot facade coverage.

## Artifact Publication Audit

No artifact publication route bypassing `SurfaceLODController.commitArtifact`
and `SurfaceLODArtifactStore` was found in the audited V2 sources.

However, Phase 6B-1A's read-only paraboloid audit established a separate
freshness risk:

```text
current Run cache-backed mesh: 79 vertices / 125 triangles
published validated artifact: 9 vertices / 8 triangles
```

The store correctly preserves a validated artifact over a later conditional
candidate, but current publication identity has no explicit current-Run mesh
revision proof. This is a **publication freshness** issue, not a sampling,
requirement-planning, cache-backed assembly, bridge, or Metal issue.

Do not remove the conditional/validated dual-lane policy. A later repair must
first define the relation between Run revision, candidate freshness, and the
last-known-good publication rule.

## Rendering Boundary Audit

The target V2 boundary is respected:

```text
SurfaceLODArtifact -> SurfaceArtifactRenderingBridge
  -> MathematicalRenderPrimitive -> admission -> MetalRenderBackend
```

Neither `EMathicaRenderingCore` nor `EMathicaSurfaceRenderingBridge` references
`AdaptiveSurfaceRefinementRun`, `AdaptiveSurfaceSamplerV2`, or
`SurfaceLODController`.

Important qualification: `EMathicaRenderingCore` already imports
`EMathicaSamplingEngine` for existing generic sampling contracts such as
`SurfaceSampleResult` and `TriangleMesh`. This is a pre-existing module
dependency, not V2 lifecycle leakage. It should be addressed only by a
separate package-boundary decision; it is out of scope for V2 runtime cleanup.

## Test Dependency Audit

| Classification | Tests / path | Action |
|---|---|---|
| Keep | `LegacySurfaceSamplingBaselineTests`, Legacy facade/telemetry regression | Preserve as production baseline and failure-semantics guard. |
| Keep | Run lifecycle, budget/pause-resume, view context, quality-profile, LOD and artifact store tests in `AdaptiveSurfaceSamplerV2Tests` | Canonical persistent-runtime regression. |
| Keep | `EMathicaSurfaceRuntimeBenchmark` fixtures and artifact coverage audit | Observer-only runtime evidence and end-to-end diagnostics. |
| Migrate | `AdaptiveSurfaceMeshPrototypeTests` calls to `debugMesh` | Replace with explicit Run initialization/refinement followed by `makeCommittedMesh()`; retain topology assertions. |
| Migrate | Most direct `debugSnapshot` tests | Move lifecycle assertions to direct Run operations. Retain one facade-equivalence test. |
| Remove only after migration | Source-evaluating `assemble(snapshot:source)` and `debugMesh` | Remove only after the direct Run/cache-backed tests prove equivalent coverage and no external public compatibility requirement remains. |

## Safe Removal / Migration Order

1. **Repair publication freshness first** in a dedicated phase. The current
   stale-artifact evidence must not be hidden by a cleanup migration.
2. Add direct Run-based replacements for each `debugMesh` topology fixture,
   comparing deterministic mesh/topology results and asserting no assembly
   evaluation.
3. Keep a single `debugSnapshot` facade equivalence test; migrate the rest of
   its lifecycle tests to `AdaptiveSurfaceRefinementRun`.
4. After test migration and public-API review, deprecate/remove `debugMesh`
   and the source-evaluating `assemble(snapshot:source)` overload together.
5. Review `debugSnapshot` as a compatibility API separately. It is a harmless
   facade today, not an urgent deletion target.
6. Never remove `LegacyAdaptiveSampler` in this consolidation; it remains the
   production regression and compatibility baseline.

## Risk Assessment

| Candidate | Risk | Why |
|---|---|---|
| Migrate `debugMesh` tests | Medium | Tests currently rely on a source-evaluating prototype path; cache-backed setup changes fixture lifecycle and expected evaluation evidence. |
| Remove `debugMesh` / snapshot-source assembly | Medium | Public/test harness compatibility must be checked and direct Run equivalents must cover all topology fixtures first. |
| Reduce `debugSnapshot` call sites | Low | It is already a thin facade over Run; retain facade-equivalence coverage. |
| Change artifact store now | High | It is tied to the active freshness defect and must be handled in its own transactional design phase. |
| Remove Legacy sampler | High / prohibited | It remains the frozen production baseline. |

## Audit Conclusion

There is no second V2 persistent scheduler runtime. The remaining substantive
legacy/prototype execution path is `debugMesh` plus source-evaluating snapshot
assembly. The immediate correctness priority is not deletion: it is the
published-artifact freshness invariant identified by the paraboloid audit.
