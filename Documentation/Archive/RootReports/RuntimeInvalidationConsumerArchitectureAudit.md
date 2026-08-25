# Runtime Invalidation Consumer Architecture Audit

Scope: Phase 5K-8E-0. Source-only audit performed on 2026-08-11. No renderer, sampling, CAS, MathInput, or SetEvaluator code was changed.

## Executive conclusion

Plane refresh is currently document-state driven, while the new Set invalidation result is only observable state. No Plane, Space, Notebook, or Geometry consumer reads it. Plane also uses a fresh local SetArtifactCache for every scene construction rather than the Workspace-owned cache.

The recommended next boundary is a unified, typed Workspace runtime invalidation event envelope. It should contain the Set-specific result as an optional payload, be owned by WorkspaceKit, and expose a monotonic observable revision. Document mutation stays independent of renderers: consumers decide whether an event requires a later demand-driven scene request.

## 1. Current architecture

### Workspace observation and Plane refresh

WorkspaceView stores WorkspaceState in @State; WorkspaceState is @MainActor @Observable. WorkspaceView.canvasLayer reads state.document.canvasState and state.document.objects, then creates WorkspaceCanvasContext.

PlaneWorkspaceModuleProvider.makeCanvasView transfers that object array to PlaneCanvasView. PlaneCanvasView creates PlaneCanvasSceneHost. The host initializer immediately calls PlaneRenderSceneConstructionService.makeScene, and PlaneObjectRendererView receives only the immutable PlaneRenderScene.

    WorkspaceState.document changes
      -> Observation invalidates WorkspaceView
      -> WorkspaceView.canvasLayer reads document.objects
      -> WorkspaceCanvasContext(objects: ...)
      -> PlaneWorkspaceModuleProvider -> PlaneCanvasView
      -> PlaneCanvasSceneHost.init
      -> PlaneRenderSceneConstructionService.makeScene
      -> immutable PlaneRenderScene -> PlaneObjectRendererView

This is broad-grained: the canvas reads the whole object array, so it has no Set-specific affected-object filter.

### Set invalidation beside refresh

WorkspaceState.document.didSet first reconciles the WorkspaceSetRuntimeInvalidationCoordinator from old and new documents and stores lastSetRuntimeInvalidation. The coordinator compares Set fingerprints, updates its graph, and marks its owned Set/Geometry caches invalidated. It neither evaluates, samples, nor renders.

Plane does not read lastSetRuntimeInvalidation. The coordinator cache and Plane scene builder are therefore distinct ownership domains.

### Current cache path

    PlaneRenderSceneConstructionService.makeSceneUsingViewport
      -> local var SetArtifactCache
      -> evaluate and generate representations for one scene build
      -> return PlaneRenderScene
      -> local cache leaves scope

Plane identities are rebuilt from current objects, viewport, and sample provenance. No retained Plane scene artifact store exists.

## 2. Runtime invalidation result lifecycle

Existing state:

- WorkspaceSetRuntimeInvalidationResult contains changed, added, removed, affected Set IDs plus invalidated Set and Geometry artifact keys.
- The coordinator stores lastResult; WorkspaceState exposes lastSetRuntimeInvalidation as observable state.
- Publication is synchronous with WorkspaceState.document.didSet.

Missing lifecycle features:

- No event ID or monotonic revision distinguishes successive equivalent results.
- No subscription, callback, stream, or module-consumer protocol exists.
- WorkspaceCanvasContext carries no invalidation revision, affected IDs, cache access, or refresh token.
- No consumer records which invalidation revision it has handled.
- No current module consumes the Workspace-owned cache.
- NotificationCenter is used only for Plane export; it is not a runtime lifecycle system.

A single latest-value property is diagnostic state, but is not a complete event contract. A consumer that must react to every invalidation needs a revision even if two result payloads compare equal.

## 3. Recommended event model

Use a unified WorkspaceKit event envelope, with a Set-specific detail payload:

    WorkspaceRuntimeInvalidationEvent
      revision: UInt64
      cause: documentMutation | undo | redo | parameterChange | ...
      affectedObjectIDs: Set<UUID>
      set: WorkspaceSetRuntimeInvalidationResult?
      geometry: future typed payload
      notebook: future typed payload

The syntax is illustrative. Ownership should be:

- Workspace creates an event after a successful document/runtime transition.
- The Set coordinator remains responsible for Set cache invalidation and provides the Set payload.
- Module runtime consumers decide whether they are affected and whether to request a fresh representation.
- Renderers continue to draw immutable scenes and do not subscribe to Workspace events or inspect SetDefinition.

    Document transition
      -> Workspace runtime event, revision N
      -> Plane runtime consumer decides relevance
      -> next immutable Plane scene requested on demand
      -> renderer displays the scene

### Delivery choice

For the next minimal phase, use an @Observable @MainActor runtime event store with latestEvent, a monotonic revision incremented on every publication, and an explicit publish method used by WorkspaceState after Set reconciliation.

Do not initially use NotificationCenter (untyped/global), Combine (no existing runtime publisher model), AsyncStream (needs explicit background cancellation and scheduling), or Command (commands request transitions; invalidation is a post-transition fact). A stream can later be derived from the same revisioned source once background consumers are designed.

## 4. Set-specific versus unified events

A Set-only top-level event is too narrow:

| Future consumer | Relevant dimensions |
| --- | --- |
| Plane | Set definitions, Geometry domains, parameters, viewport/profile |
| Space | Set domains, Geometry artifacts, 3D viewport/LOD/profile |
| Notebook | referenced MathObject identities and embedded-cell output revisions |
| Geometry | parameter-domain artifacts and object-definition changes |
| Animation | parameter/frame revision and coalescing policy |

The unified event must remain typed and compositional, not a generic dictionary. The Set payload remains independently testable and is present only for Set lifecycle changes.

## 5. Cache ownership

### Option A: demand-driven rebuild only

Keep the local cache inside Plane scene construction. This is simple and prevents cross-scene stale cache reuse, but offers no representation reuse and gives Workspace invalidation no cache that Plane actually consumes. Repeated document or viewport rebuilds repeat Set representation work.

### Option B: persistent Workspace runtime cache owner

Use the coordinator-owned cache as the authoritative Set artifact store. Module runtime consumers request representations from it on demand. Existing Set-to-Set and Set-to-Geometry invalidation then has cross-scene effect, while context fingerprints still isolate Plane, Geometry, and future consumers.

### Recommendation

Choose Option B for artifacts, while retaining demand-driven scene construction:

    persistent artifacts/representations: Workspace runtime owner
    scene construction: module runtime consumer, on demand
    drawing: immutable renderer input

Do not make the renderer retain caches. Do not make document mutation construct a scene.

## 6. Missing connections

1. WorkspaceCanvasContext has no invalidation event/revision.
2. PlaneCanvasView and PlaneCanvasSceneHost have no module runtime-consumer abstraction; they rebuild directly from objects.
3. PlaneRenderSceneConstructionService owns a temporary SetArtifactCache instead of the coordinator cache.
4. No consumer filters affectedSetIDs or invalidatedGeometryArtifactKeys.
5. No coalescing policy exists for repeated parameter/animation changes.
6. SetRegionRenderingBridge.invalidate has no Workspace-runtime event caller; it should remain disconnected until a retained Plane-region owner exists.

## 7. Future extensibility

Space should consume the same event envelope and decide whether a Set/Geometry payload invalidates a retained surface/domain artifact; it must not inspect SetDefinition directly.

Notebook cells should declare consumed object IDs/artifact keys and compare them with affectedObjectIDs, rather than observing the full document.

Parameters need a second typed payload and a coalescing policy. Animation must not publish full document-size events every frame; frame/parameter revisions need a later scheduling and cancellation phase.

## 8. Minimal next implementation phase

Phase 5K-8E-1: Workspace Runtime Invalidation Event Foundation

1. Add WorkspaceRuntimeInvalidationEvent and a main-actor observable store in WorkspaceKit.
2. Give every publication a monotonic revision and initial causes documentMutation, undo, and redo.
3. Wrap the existing WorkspaceSetRuntimeInvalidationResult as an optional typed payload; do not replace it.
4. Publish from WorkspaceState.document.didSet after Set reconciliation.
5. Add unit tests for revision progression, cause, Set payload preservation, and repeated equivalent results.

Defer renderer subscriptions, sampling/evaluation/scene construction from document mutation, persistent Plane scene caches, async streams, animation coalescing, and Space/Notebook consumer implementations.

## Files inspected

- SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift
- SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceView.swift
- SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceModuleProviding.swift
- SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceSetRuntimeInvalidationCoordinator.swift
- eMathica/eMathica/CalculatorModules/Plane/PlaneWorkspaceModuleProvider.swift
- eMathica/eMathica/CalculatorModules/Plane/Views/PlaneCanvasView.swift
- eMathica/eMathica/CalculatorModules/Plane/Views/PlaneCanvasSceneHost.swift
- eMathica/eMathica/CalculatorModules/Plane/Services/PlaneRenderSceneConstructionService.swift
- eMathica/eMathica/CalculatorModules/Plane/Services/SetRegionRenderingBridge.swift
- eMathica/eMathica/CalculatorModules/Space/SpaceWorkspaceModuleProvider.swift
