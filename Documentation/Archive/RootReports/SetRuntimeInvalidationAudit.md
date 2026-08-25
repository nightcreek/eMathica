# Set Runtime Invalidation Architecture Audit

Scope: Phase 5K-8D-0. This is a source-only audit performed on 2026-08-11. No runtime code, tests, sampling code, renderer code, CAS code, or MathInput code was changed.

## Executive conclusion

An edit made through `SetObjectEditTransaction` atomically persists the new `MathExpression` and `SetDefinition`, preserves the set object's UUID, and is undoable/redoable. It does **not** emit a Set-runtime invalidation event, own a runtime artifact cache, rebuild `SetDependencyGraph`, or call either overload of `SetEvaluationEngine.invalidate`.

Therefore the architecture has the required *explicit invalidation primitives*, but it does not yet have the Workspace lifecycle connection that invokes them after a Set edit, Undo, or Redo. Existing Plane scene construction generally avoids reuse of a stale in-memory artifact by allocating a fresh local `SetArtifactCache` for every scene construction, but that is recomputation on scene construction rather than managed invalidation. It is not a general automatic refresh contract for retained Set, Geometry, or sampling artifacts.

## 1. Current runtime flow

```text
Formula edit / SetObjectEditTransaction
  |
  | commitSetObjectEdit(.valid)
  v
WorkspaceState.performRecordedDocumentMutation
  |
  | document.apply(.updateSetObject)
  v
EMathicaDocument.objects[index]
  |                         \
  |                          \-- MathObject.id is retained
  |                              expression + setDefinition replaced together
  v
Workspace undo snapshot recorded

Missing: Workspace Set-runtime change event / runtime-cache owner
  |
  +-- not connected --> SetDependencyGraph rebuild/update
  +-- not connected --> SetEvaluationEngine.invalidate(...)
  +-- not connected --> SetArtifactCache.invalidate(...)
  +-- not connected --> GeometrySamplingArtifactCache.invalidate(...)
  +-- not connected --> retained Plane-region invalidation

Separately, whenever the Plane view constructs a new scene:
MathObject.set
  -> PlaneRenderSceneConstructionService (fresh local SetArtifactCache)
  -> SetEvaluationEngine.evaluate
  -> representation generation / RegionSampler2D
  -> SampleSet2D
  -> PlaneSampleSetSceneAdapter
  -> immutable PlaneRenderScene
  -> PlaneObjectRendererView
```

The bottom branch is a demand-driven scene build. It is not invoked by a runtime invalidation coordinator and does not retain the cache needed for cross-edit invalidation.

## 2. Document mutation path

### Actual mutation

- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetObjectEditTransaction.swift` defines the prevalidated edit payload.
- `WorkspaceState.commitSetObjectEdit(_:)` verifies that the target exists and is `.set`, then calls `performRecordedDocumentMutation(title: "编辑集合")`.
- `SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/DocumentCommand.swift` contains `.updateSetObject(id:patch:)`.
- `EMathicaDocument.apply(_:)` accepts that command only for a `.set` object and replaces `expression` and `setDefinition` in the same indexed-object write.

This establishes document atomicity: an expression-only command cannot leave the persisted Set definition behind.

### Emissions and observers

`WorkspaceState.document` has a `didSet`, but it only calls `refreshReadOnlyFormulaDiagnostics()` inside `#if DEBUG`. Searches of the mutation path found no production notification, `NotificationCenter` event, revision publisher, runtime event object, or Set observer emitted by `.updateSetObject`.

`WorkspaceState` is `@Observable`, so SwiftUI consumers that read `workspaceState.document` can be invalidated at the UI-observation level. That does not carry an affected-Set list, previous/new definition identity, artifact keys, or dependency traversal; it is not runtime cache invalidation.

## 3. Object identity and revision

### Identity

`MathObject.id` is not replaced by `.updateSetObject`; rename-safe object references therefore retain their object identity through the edit.

### Persisted revision

There is no stored `MathObject` content revision or `SetDefinition` revision field updated by document mutation. `SetDefinition` and its contained expressions are syntactic value data (`Hashable`); their hash is not a semantic proof of mathematical equivalence and is not an observable revision system.

### Runtime identity

`SetArtifactKey` is correctly scoped as:

```text
(sourceSetID, definitionRevision, contextFingerprint)
```

The Plane scene builder derives `definitionRevision` using `SetVisualizationIdentity.fingerprint(definition, seed: contentIdentity)`, so a *new evaluation request* for a changed definition uses a different artifact key.

However, `PlaneRenderSceneConstructionService.contentIdentity(for:parameters:)` serializes `MathObject.expression`, type, name, and parameter values; it does not serialize `setDefinition` itself. The Phase 5K-8C Set edit transaction updates both representations together, so its normal edit path changes both inputs. A caller that mutates only `setDefinition` outside that transaction would not change `PlaneContentIdentity` even though the later artifact definition fingerprint would change. The future runtime coordinator should use an explicit Set-definition revision/fingerprint, not only renderer content identity.

## 4. Set runtime lifecycle

### Existing capabilities

`SetArtifactCache` is a synchronous in-memory value cache. Its explicit `invalidate(_:)` implementation:

1. Clears any membership-cache store.
2. Sets state to `.invalidated`.
3. Removes representations and representation dependencies.
4. Retains the invalidated artifact under its key.

`SetEvaluationEngine.invalidate(sourceSetID:dependencyGraph:cache:)` computes the changed Set plus every `SetDependencyGraph.transitiveDependents(of:)`, then invalidates cache entries for each. Its overload receiving a `GeometrySamplingArtifactCache` additionally invalidates geometry artifacts which consumed the exact prior domain artifact IDs. Both functions explicitly do not recompute or resample.

`SetArtifact`, semantic, membership, spatial, and sampling representations are runtime structures; they are not document persistence state.

### Missing lifecycle owner

No `WorkspaceState` property owns `SetArtifactCache`, `SetDependencyGraph`, or `GeometrySamplingArtifactCache`; no call site connects `commitSetObjectEdit`, `performUndo`, or `performRedo` to the engine's invalidation APIs. Consequently existing stale retained artifacts are not marked invalidated automatically after a document change.

## 5. Sampling path

```text
new Set evaluation request
  -> SetArtifactKey includes definitionRevision/context
  -> SetEvaluationEngine.evaluate
  -> membership/spatial/sampling representation generation
  -> SamplingDomain
  -> RegionSampler2D
  -> SampleSet2D
```

`RegionSampler2D` consumes membership through the existing sampling-domain boundary. `SampleSet2D` carries provenance such as `sourceDomainID`, `sourceArtifactID`, `representationID`, sampling revision, and refinement metadata. It is a sampled snapshot, not the truth of the Set.

There is no registry of all `SampleSet2D` snapshots and no Set-edit hook that invalidates one. A subsequent evaluation with a new key will not reuse an old-definition artifact under the new key, but an already retained `SampleSet2D` is not actively invalidated by a Set edit.

## 6. Plane rendering path

### Existing scene construction connection

`PlaneCanvasSceneHost.init` receives `[MathObject]` and constructs an immutable scene. `PlaneRenderSceneConstructionService.makeSceneUsingViewport` allocates `var setArtifactCache = SetArtifactCache()` inside the method, then for every visible `.set` calls `makeSetRenderLayerObjects`.

```text
MathObject.set
  -> RegionSemanticAnalyzer
  -> SetRenderLayer
  -> makeSetArtifact
  -> SetEvaluationEngine.evaluate(preserveStructuredOperations: true)
  -> SetRepresentationGenerationPipeline / RegionSampler2D
  -> SampleSet2D
  -> PlaneSampleSetSceneAdapter
  -> PlaneRenderObject(s)
  -> PlaneRenderScene
  -> PlaneObjectRendererView
```

Region, point, and boundary layers remain separate until their corresponding `PlaneRenderObject` instances are created.

### What happens after an edit

If the observable Workspace/document update causes the owning SwiftUI view to construct a new `PlaneCanvasSceneHost`, the new scene receives the changed `MathObject` and creates a fresh local Set cache. It therefore evaluates and samples from the new definition during that scene construction. This is the only observed refresh mechanism in the current Plane path.

Its limits are:

- No Set-specific invalidation signal requires that scene rebuild.
- The local cache is discarded at the end of scene construction, so it cannot be invalidated or reused across scene builds.
- `SetRegionRenderingBridge.invalidate` exists and is unit-tested, but no production call connects a Set edit to it.
- There is no retained Plane-region artifact/cache ownership in this path for a Set edit to invalidate.

Accordingly, Plane display may refresh as an incidental consequence of SwiftUI observation and deterministic scene reconstruction, but the application does not yet guarantee runtime invalidation of all consumers.

## 7. Undo and Redo

`performRecordedDocumentMutation` captures complete before/after `EMathicaDocument` snapshots. `performUndo` assigns `step.before`; `performRedo` assigns `step.after`. The Set edit transaction tests already establish that both the `MathExpression` and `SetDefinition` return together.

Undo/Redo trigger the same `WorkspaceState.document.didSet` behaviour as a forward edit: DEBUG formula diagnostics and observable state change only. They do not calculate affected Set IDs, rebuild a dependency graph, invalidate a Set artifact, invalidate a geometry sampling artifact, or request Plane content invalidation.

## 8. Dependency propagation

`SetDependencyGraph(objects:)` can reconstruct Set-to-Set edges by resolving `SetExpression` references against a workspace snapshot. It supports direct and transitive dependents, cycles, and queryable Set-to-Geometry edges.

For `A = region` and `B = A union C`, the graph and `SetEvaluationEngine.invalidate` **can** invalidate `A` and `B` if supplied the same graph and artifact cache. This is a callable capability, not automatic Workspace behavior.

The graph documentation deliberately says that geometry consumers are not traversed as Set dependents. Geometry cache invalidation instead relies on the engine overload collecting previously consumed domain artifact IDs. Neither mechanism is wired to document mutations today.

## 9. Findings matrix

| Question | Result | Evidence |
| --- | --- | --- |
| Atomic Set edit | Yes | `.updateSetObject` replaces `expression` and `setDefinition` in one document mutation. |
| Stable object identity | Yes | Existing `MathObject.id` is retained. |
| Undo/Redo restore both forms | Yes | Whole-document before/after snapshots are assigned. |
| Set mutation notification/event | No | `document.didSet` has only DEBUG formula diagnostics; no runtime event found. |
| Explicit artifact invalidation API | Yes | `SetArtifactCache.invalidate` and two `SetEvaluationEngine.invalidate` overloads exist. |
| Automatic Set artifact invalidation after edit | No | No Workspace-owned cache/graph or edit/Undo/Redo call site. |
| Automatic dependent Set invalidation (`A -> B`) | No | Graph supports it but is not invoked from document mutation. |
| Geometry sampling cache invalidation primitive | Yes | Engine overload calls `GeometrySamplingArtifactCache.invalidate(domainArtifactID:)`. |
| Automatic geometry artifact invalidation after Set edit | No | No mutation-to-engine connection. |
| Plane new-scene recomputation | Yes, when a new scene is constructed | Scene builder creates a new local cache and derives a new Set definition fingerprint. |
| Plane retained-region invalidation | No | `SetRegionRenderingBridge.invalidate` has no production edit caller. |

## 10. Recommended architecture

Add one Workspace-runtime owner, for example `WorkspaceSetRuntimeInvalidationCoordinator`. It belongs in `EMathicaWorkspaceKit`, because it needs document snapshots, object identities, `SetDependencyGraph`, and runtime cache ownership, while MathCore must remain independent of Workspace state.

```text
Document mutation observation (forward edit / Undo / Redo)
  -> compare before and after SetDefinition fingerprints by MathObject.id
  -> rebuild or incrementally update SetDependencyGraph from the new snapshot
  -> SetEvaluationEngine.invalidate(changedSetID, graph, setCache,
                                    geometrySamplingCache)
  -> publish a small runtime invalidation result
       (changed IDs, affected Set IDs, invalidated artifact keys)
  -> consumers decide when to request fresh representations
```

Important constraints:

- Invalidate only; do not call `SetEvaluator`, `RegionSampler2D`, or renderer code directly from the document transaction.
- Treat Undo and Redo as the same before/after Set-definition diff source.
- Keep Plane scene construction demand-driven. If a persistent Plane cache is introduced later, key it by explicit Set-definition revision and consume the coordinator's invalidation result.
- Rebuild the graph from the new snapshot before invalidation where changed references can alter dependency edges; preserve unresolved-reference diagnostics rather than treating them as no dependency.

## 11. Minimal next implementation phase

**Phase 5K-8D-1: Workspace Set Runtime Invalidation Coordinator**

Minimal scope:

1. Own one runtime `SetArtifactCache`, `SetDependencyGraph`, and optional `GeometrySamplingArtifactCache` at the Workspace runtime boundary.
2. Observe all document replacement paths centrally, including `commitSetObjectEdit`, `performUndo`, and `performRedo`.
3. Diff old/new Set definitions by stable object ID and explicit definition fingerprint.
4. Rebuild/update the graph and call the existing explicit invalidation API.
5. Expose an invalidation result for consumers; do not resample or render.

Recommended tests for that next phase:

- Edit `A`; artifacts for `A` and `B = A union C` become `.invalidated`.
- Undo and Redo each invalidate the corresponding prior artifacts.
- A Geometry sampling artifact using A's old domain artifact is invalidated.
- An unrelated Set artifact remains reusable.
- A new evaluation after an edit has a new definition revision/key and cannot reuse the old sampling representation.
- A direct SetDefinition-only mutation is detected independently of Plane content identity.

## Files inspected

- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetObjectEditTransaction.swift`
- `SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/DocumentCommand.swift`
- `SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/DocumentObjectPatch.swift`
- `SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/EMathicaDocument.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetArtifact.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetArtifactCache.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetEvaluationEngine.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetDependencyGraph.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetArtifactRepresentation.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetRepresentationGeneration.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/GeometrySetSamplingIntegration.swift`
- `eMathica/eMathica/CalculatorModules/Plane/Views/PlaneCanvasSceneHost.swift`
- `eMathica/eMathica/CalculatorModules/Plane/Services/PlaneRenderSceneConstructionService.swift`
- `eMathica/eMathica/CalculatorModules/Plane/Services/SetRegionRenderingBridge.swift`

