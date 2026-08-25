# Runtime Cache Ownership Audit

Scope: Phase 5K-8E-3A. Source-only audit performed on 2026-08-11. No application, renderer, sampler, MathInput, CAS, or SetEvaluator source was changed.

## Executive conclusion

WorkspaceKit already has the right *runtime ownership candidate*:
`WorkspaceState` creates one `WorkspaceSetRuntimeInvalidationCoordinator` for the Workspace lifetime, and that coordinator owns a `SetArtifactCache`, a `SetDependencyGraph`, and a `GeometrySamplingArtifactCache`.

Plane does not use that owner. Every call to `PlaneRenderSceneConstructionService.makeSceneUsingViewport` creates a new local `SetArtifactCache`; its artifacts and membership/sampling representations leave scope with scene construction. The current Phase 5K-8E-2 event consumer can request a new immutable Plane scene, but it cannot reuse or invalidate the local cache that a previous scene used.

Therefore the caches can move from Plane-local construction to Workspace runtime ownership without changing Set semantics, sampling algorithms, or renderer architecture. The minimal migration is dependency injection of a Workspace-owned artifact facade into Plane scene construction, not a renderer cache and not document persistence.

## 1. Current ownership diagram

```text
WorkspaceState (one instance per open Workspace)
  |
  +-- WorkspaceSetRuntimeInvalidationCoordinator
  |     |
  |     +-- SetDependencyGraph
  |     +-- SetArtifactCache
  |     +-- GeometrySamplingArtifactCache
  |     `-- SetEvaluationEngine (stateless orchestration helper)
  |
  `-- WorkspaceRuntimeInvalidationStore
          `-- PlaneRuntimeInvalidationConsumer (event consumer only)

PlaneCanvasSceneHost
  `-- PlaneRenderSceneConstructionService.makeSceneUsingViewport(...)
          `-- local var SetArtifactCache()       <-- separate, per build
              `-- SetEvaluationEngine + representation generation
                  `-- immutable PlaneRenderScene
                      `-- PlaneObjectRendererView

GeometrySetSamplingPipeline
  `-- requires caller-supplied inout GeometrySamplingArtifactCache
      `-- no application production call site found in this audit
```

### Actual owners and lifetimes

| Runtime value | Current owner | Lifetime | Plane-independent? | Evidence |
| --- | --- | --- | --- | --- |
| `SetArtifactCache` | Coordinator **and** Plane local variable | Workspace session vs. one scene construction | Yes | `WorkspaceSetRuntimeInvalidationCoordinator`; `PlaneRenderSceneConstructionService` |
| `GeometrySamplingArtifactCache` | Coordinator; otherwise caller supplied | Workspace session when inserted; otherwise caller lifetime | Yes | `WorkspaceSetRuntimeInvalidationCoordinator`, `GeometrySetSamplingPipeline` |
| `SetDependencyGraph` | Coordinator | Workspace session; rebuilt on document replacement | Yes, except its `MathObject` snapshot input | `WorkspaceSetRuntimeInvalidationCoordinator.reconcile` |
| `SetEvaluationEngine` | Value helper held by coordinator and allocated by Plane | Call / owner lifetime; no stored artifacts | Yes | `SetEvaluationEngine` |
| `PlaneRenderScene` | `PlaneCanvasSceneHost` | Immutable scene-view value | No: Plane presentation result | `PlaneCanvasSceneHost` |

## 2. Set runtime cache and dependency behavior

### `SetArtifactCache`

`SetArtifactCache` is a synchronous, in-memory value cache keyed by:

```text
SetArtifactKey = (sourceSetID, definitionRevision, contextFingerprint)
```

It stores `SetArtifact`, materializes bounded membership-cache snapshots on insertion, and supports explicit invalidation. Invalidation clears membership cache entries, sets the artifact state to `invalidated`, removes representations/dependencies, and retains the invalidated record under the same key. It has no persistence or scheduling behavior.

`SetEvaluationEngine` is intentionally not a cache owner. It queries/inserts into a cache passed by `inout`, delegates mathematics to existing `SetEvaluator`, and reuses only `.ready` artifacts with an exactly matching key. Its invalidation overloads mark the changed Set and transitive Set dependents invalidated; the Geometry overload also invalidates Geometry artifacts that consumed the exact previous `SetArtifact.artifactID`.

### `SetDependencyGraph`

The graph records Set-to-Set edges and a limited Set-to-Geometry consumer edge. It is not a general Workspace DAG. `transitiveDependents(of:)` intentionally traverses Set dependencies only; Geometry cache invalidation is handled by artifact provenance (`domainArtifactID`), not by treating Geometry as a Set dependent.

This is Plane-independent runtime state and is correctly located in WorkspaceKit.

### Workspace lifecycle currently available

`WorkspaceState` constructs one coordinator from the opening document. On every `document.didSet`, it reconciles old/new documents, rebuilds the graph, compares explicit Set-definition fingerprints, invalidates the coordinator-owned caches, then publishes `WorkspaceRuntimeInvalidationEvent`.

That establishes an authoritative *invalidation* owner. It does not yet establish an authoritative producer/consumer route for the artifacts built by Plane.

## 3. Geometry sampling cache behavior

`GeometrySamplingArtifactCache` is also a synchronous in-memory dictionary. A `GeometrySamplingArtifact` is separate from `SetArtifact` and contains Geometry provenance plus `CurveSampleResult` or `SurfaceSampleResult`.

`GeometrySetSamplingPipeline.sampleCurve` and `.sampleSurface` accept an `inout GeometrySamplingArtifactCache`, check it before sampling, and insert the result afterward. They retain legacy Geometry sampling when no Set domain exists; when a Set domain is used, they include its artifact/representation provenance in the request and reject missing finite bounds.

The coordinator exposes `insertGeometrySamplingArtifact(_:)` and can invalidate stored Geometry artifacts. Searches of application and WorkspaceKit source found no production construction/call of `GeometrySetSamplingPipeline`; the concrete call sites are tests. Thus the cache has a valid ownership and invalidation contract but is not yet an active Geometry runtime cache in the application.

## 4. Plane scene construction audit

`PlaneRenderSceneConstructionService.makeSceneUsingViewport` creates:

```swift
var setArtifactCache = SetArtifactCache()
```

once per scene construction. It passes this cache to both direct Set rendering and Geometry-related construction within that call. For a 2D Set it:

```text
MathObject.set
  -> SetVisualizationIntent / SetRenderLayer
  -> SetEvaluationEngine.evaluate
  -> SetRepresentationGenerationPipeline
  -> membership + sampling representation
  -> SampleSet2D
  -> PlaneSampleSetSceneAdapter
  -> immutable PlaneRenderObject(s) / PlaneRenderScene
```

The local cache can deduplicate work only during that one scene build. It is discarded before the immutable `PlaneRenderScene` reaches `PlaneObjectRendererView`; no Plane scene cache is present. `makePreviewScene` invokes scene construction twice and each invocation receives a new local cache.

The Phase 5K-8E-2 `PlaneRuntimeInvalidationConsumer` correctly remains a lifecycle consumer: it filters Workspace events by object IDs and makes a new scene request. It does not own artifacts and does not call a renderer, evaluator, or sampler.

## 5. What should persist at each boundary

| Value | Recommended lifetime / owner | Rationale |
| --- | --- | --- |
| `SetDefinition` | Persisted document | Mathematical source of truth. |
| `SetArtifact` + semantic/membership/spatial/sampling representations | Workspace runtime owner, keyed by context | Reusable runtime work; invalidated by Set dependency changes; never saved in `.emathica`. |
| Bounded membership cache | Inside its membership representation / Workspace artifact | It is contextual acceleration data, not document data. |
| `GeometrySamplingArtifact` | Workspace runtime owner, keyed by Geometry/domain sampling identity | It can be invalidated by the exact Set artifact it consumed. |
| `PlaneRenderScene` | Plane scene host only | Immutable presentation value; rebuilding it is demand-driven and it must not become a Set cache. |
| Render style / selection state | Plane scene construction / renderer input only | Styling must not invalidate mathematical or sampling artifacts. |

## 6. Cache-key and identity assessment

### Set artifact key

The Set key separates the mathematical source object, its definition revision, and all values encoded in `SetEvaluationContext.contextFingerprint`:

- `SetSpace`
- explicit bounds
- resolution
- consumer kind (`plane`, `geometry`, `sampling`, etc.)

This correctly prevents reuse across different numeric windows, resolutions, or consumer classes. Rendering style is intentionally absent: it affects the `PlaneRenderObject` style, not mathematical evaluation or `SampleSet2D` content.

Plane currently derives `definitionRevision` from `SetVisualizationIdentity.fingerprint(definition, seed: PlaneContentIdentity.fingerprint)`. Since Plane content identity includes the object name, expression, type, and parameter values, a rename can prevent cache reuse even when the mathematical Set definition is unchanged. This is conservative and correct but broader than the intended mathematical-definition boundary. A Workspace owner should use the explicit `SetDefinition` fingerprint already used by the invalidation coordinator, while parameter-dependent contexts remain part of a separately explicit context/revision policy.

### Geometry artifact key

`GeometrySamplingArtifactKey` contains:

```text
(geometryID, geometryRevision,
 domainArtifactID, domainRevision,
 samplingContextFingerprint)
```

The context fingerprint separates Set space, bounds, resolution, and consumer. Geometry render style is appropriately absent.

Two provenance fields carried by `GeometrySamplingRequest`/`GeometrySamplingArtifact` are **not** in the key:

- `domainRepresentationID`
- `samplingRevision`

`domainRepresentationID` should be added to the key, or the pipeline must explicitly prove that a different representation ID cannot alter the sampling payload for an otherwise equal context. The current code does neither. `samplingRevision` is acceptable outside the key only if it is strictly output/provenance sequencing and never changes the requested sampling policy; that invariant is not currently encoded in the type.

### Plane identities

`PlaneContentIdentity` models mathematical display content; `PlaneViewportIdentity` models camera/projection; `PlaneRepresentationIdentity` models provenance (`sourceArtifactID`, `representationID`, sampling revision/resolution, boundary summary, sampler version). This is a useful separation for immutable scene values.

However, `PlaneRenderSceneConstructionService.contentIdentity(for:parameters:)` serializes `MathExpression`, type, name, and parameter values, not `SetDefinition` directly. The normal Set edit transaction updates expression and definition atomically, so supported edits change the content path. Any future direct Set-definition mutation must still publish an explicit Set-definition revision/event; it must not rely only on Plane content identity.

## 7. Problems in the current design

1. **Split authority:** Workspace owns invalidatable caches while Plane evaluates into a separate ephemeral cache.
2. **No cross-scene reuse:** viewport changes, selection-driven scene reconstruction, and preview fitting cannot reuse Plane Set artifacts even when the context is unchanged.
3. **Invalidation cannot reach Plane artifacts:** the coordinator can invalidate only artifacts inserted into its own cache; Plane never inserts its locally built artifacts there.
4. **Geometry cache is not yet live application state:** the owner and key exist, but no production Geometry sampling consumer uses it.
5. **Geometry representation identity gap:** `domainRepresentationID` is recorded as provenance but omitted from `GeometrySamplingArtifactKey`.
6. **No persistent Plane scene cache is needed:** adding one would incorrectly mix presentation lifetime with Set/Geometry runtime identity. The missing piece is artifact-provider injection, not a retained `PlaneRenderScene` cache.

## 8. Recommended Workspace runtime ownership model

```text
WorkspaceState
  `-- WorkspaceRuntimeArtifactStore (runtime-only, not Codable)
        |
        +-- SetDependencyGraph
        +-- SetArtifactCache
        +-- GeometrySamplingArtifactCache
        +-- demand-driven Set evaluation / representation API
        `-- demand-driven Geometry sampling artifact API

WorkspaceRuntimeInvalidationEvent
  `-- PlaneRuntimeInvalidationConsumer
        `-- asks for a fresh immutable scene when relevant

PlaneRenderSceneConstructionService
  `-- injected artifact-provider protocol
        `-- requests context-specific artifact/representation
              `-- returns immutable sample/provenance to scene construction
                    `-- PlaneRenderScene -> existing renderer
```

The existing `WorkspaceSetRuntimeInvalidationCoordinator` can be the initial store implementation; a new facade/protocol should hide mutable `inout` cache details from Plane. The facade belongs in WorkspaceKit and exposes only demand-driven artifact resolution and insertion. It must not let renderers observe Workspace state or store scenes.

## 9. Minimal migration steps

1. **Extract a runtime artifact-provider facade in WorkspaceKit.** Back it with the coordinator's existing Set/Geometry caches and graph. Keep `SetEvaluationEngine` and all sampler algorithms unchanged.
2. **Inject the facade through `WorkspaceCanvasContext` to the Plane module.** Pass a narrow protocol, not `WorkspaceState`, raw document mutation APIs, or renderer dependencies.
3. **Make Plane scene construction request artifacts from that facade.** Replace only the local `SetArtifactCache()` allocation and `inout` use. The result remains a freshly constructed immutable `PlaneRenderScene`.
4. **Route GeometrySetSamplingPipeline through the same facade when an application Geometry consumer is connected.** Insert its resulting `GeometrySamplingArtifact` into the coordinator-owned cache; do not invent a second Geometry cache.
5. **Tighten Geometry cache identity before enabling reuse.** Include `domainRepresentationID`, and document/decide whether `samplingRevision` is provenance-only or key material.
6. **Add focused ownership tests.** Verify same Workspace/context reuse, viewport/context separation, Set-edit invalidation followed by a cache miss, dependent-Set invalidation, Geometry domain artifact invalidation, and that Plane scenes themselves are never retained by the runtime store.

## Files inspected

- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetArtifactCache.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetArtifact.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetArtifactRepresentation.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetEvaluationEngine.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetDependencyGraph.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceSetRuntimeInvalidationCoordinator.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/GeometrySetSamplingIntegration.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SetEvaluationContext.swift`
- `eMathica/eMathica/CalculatorModules/Plane/Services/PlaneRenderSceneConstructionService.swift`
- `SharedLibraries/EMathicaPlaneRenderCore/Sources/EMathicaPlaneRenderCore/PlaneRenderIdentity.swift`
- `SharedLibraries/EMathicaPlaneRenderCore/Sources/EMathicaPlaneRenderCore/PlaneRenderViewport.swift`
