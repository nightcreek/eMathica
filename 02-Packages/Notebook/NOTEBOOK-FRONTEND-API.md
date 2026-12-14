# Notebook Frontend API

This document describes the implemented Notebook backend in this branch. It provides immutable workspace/page/module-instance values, a page-owned platform-neutral canvas object model, formula-block values, a fixed host-supplied module catalog, versioned workspace/content/handwriting codecs, and host-side Document history integration guidance. It contains no UI or layout engine. General Document transactions, resource resolution, filesystem destination selection, and session-specific provider lifetime remain host responsibilities. Scenario-by-scenario UI call paths and unsupported interactions are in [NOTEBOOK-UI-INTEGRATION-GUIDE.md](NOTEBOOK-UI-INTEGRATION-GUIDE.md).

The eMathica App target supplies `PlaneNotebookModuleAdapter`, `AudioNotebookModuleAdapter`, `AudioNotebookLibraryFileStore`, `PlaneNotebookFunctionFileStore`, and `AudioNotebookBackendComposition` (`eMathica/PlaneNotebookModuleAdapter.swift`, `eMathica/PlaneNotebookFunctionFileStore.swift`, `eMathica/AudioNotebookModuleAdapter.swift`, `eMathica/AudioNotebookLibraryFileStore.swift`, `eMathica/AudioNotebookBackendComposition.swift`). Constructing `AudioNotebookBackendComposition(libraryRootURL:planeFunctionResolver:additionalModuleAdapters:)` registers the Plane `plane.plot` adapter and Audio `audio.library` adapter, plus optional host adapters. By default, Plane uses the App-owned immutable function-definition store: the host publishes a typed `PlaneFunctionDownstreamInput` using a Document ID and Entity ID, associates the returned versioned resource with the Plane module, and calls `loadPlaneModule(_:)` after workspace restore. The resolver-injection overload remains available to host an authoritative Document entity store instead. Plane resource persistence and reload are covered by the focused App-source harness, including immutable versions and missing-version reporting. The standalone Plane authoring page's `AuthoringObjectIdentity` still has no durable Document `EntityID` mapping, so automatic transfer from that authoring host into the Notebook resource store remains host integration work. Duplicate module IDs fail composition through `NotebookModuleCatalogError.duplicateModuleType`. The composition also creates one shared App-scoped `AudioPlaybackController`. The App entry point constructs and retains this composition at startup using its Application Support directory; construction failures are retained as `AudioNotebookBackendStartupState.unavailable(message)` rather than crashing launch. It injects that startup state as `EnvironmentValues.audioNotebookBackend` for future feature owners; no view consumes it yet. Audio feature owners can use the composition's `makePreviewPlaybackCoordinator(library:renderService:)` to route preview revocation through that same controller as committed playback. Tests verify coordinator close stops an injected controller; edit revocation, audio-session/route policy, and audible output remain unverified.

`PlaneNotebookModuleAdapter` persists finite mathematical viewport ranges in module configuration and reconstructs PlaneFeature's `PlaneViewportConfiguration` using the host's current content size. Pan/zoom updates must be returned to Notebook by calling `replacingViewport(_:in:)` and committing that module-instance candidate through the containing workspace/Document. Resizing creates a view configuration at the new size without persisting device dimensions. Document object references are carried unchanged and require complete, role-matching resolution. With the default App resource store, the module also names an exact immutable Plane function version; `PlaneNotebookFunctionFileStore` persists all three `CurveSamplingDefinition` forms (explicit, parametric and polar), the parameter, optional domain condition, function identity and source revision as a bounded typed archive. The injected `PlaneNotebookFunctionResolver` remains available when the host resolves values from its authoritative Document entity store. The adapter retains the restored typed inputs only in the loaded module session and exposes them through `loadedFunctionInputs(for:)` and `embeddedSamplingSessions(for:)`; each loaded sampling session submits the same typed value and `FunctionDefinitionBasis` to PlaneFeature’s `PlaneLiveFunctionSamplingCoordinator`, while the host supplies domain, quality, budget, evaluator capability, and optional sampling viewport. Releasing or reloading the module cancels its prior sampling session. A missing resource returns `.requiredResourceMissing`; an invalid archive reports a typed failed diagnostic. Plane supports create/restore/shared-reference copy/state events/release; independent domain copy is not advertised. Focused App-source tests cover typed persistence/versioning, viewport restore at a different host size, missing resource outcomes, workspace snapshot round trip and shared-reference page copy followed by Plane sampling. Sampling execution and Plane rendering remain Plane/host responsibilities; automatic bridge from the standalone Plane authoring identity and joint workspace/resource publication remain host work; Data/Space adapters are absent.

Plane session loads are latest-request-wins. Starting another load for the same module instance invalidates the earlier load token and clears values from the prior session; an older resolver completion returns `.cancelled` and cannot publish its inputs or state. `release(instanceID:moduleType:)` also invalidates pending loads, so a late resolver completion cannot reopen the released session. Hosts must still gate session-value reads on that load call's `.loaded` result. The exact App adapter tests `olderOverlappingRestoreCannotReplaceTheLatestPlaneFunctionSession` and `releasedPlaneRestoreCannotReopenItsSessionWhenResolutionFinishes` run in the App target or through `03-Validation/scripts/test_plane_notebook_module_adapter.sh` (source-identity-checked SwiftPM harness).

For coordinated Plane edits, construct `PlaneNotebookPersistenceCoordinator` through `AudioNotebookBackendComposition.makePlanePersistenceCoordinator(snapshot:planeInstanceID:workspaceURL:)`. Call `insertFunctionModule(_:entityID:onPage:viewport:windowTransform:at:basedOn:)` to create the initial typed resource, module instance, object reference, positioned canvas window and committed workspace revision as one host operation. For a later accepted edit, call `replaceFunction(_:for:basedOn:)`; it publishes an immutable new version and commits the exact candidate workspace revision. Both calls return `PlaneNotebookCommitResult` with the committed snapshot and the module restore result; `.loaded` confirms that the just-committed value reached the Plane adapter, while unavailable/failed results remain explicit. `undo()` and `redo()` publish the corresponding saved Plane resource reference as a new workspace revision and reload that exact version; `canUndo()` and `canRedo()` report session history. `reloadFromDisk()` reconciles after an external save and resets the in-memory undo/redo stack. Dependency consumers can use `subscribeToDependencyChanges(for:)` and `acknowledgeDependencyResync(for:)`.

The coordinator rejects a stale in-memory revision before allocating a Plane resource and uses `.replaceExact(expectedSnapshot:)` as the visibility point. If resource creation succeeds but candidate construction or the workspace save fails, it removes the unreferenced version; cleanup failure is surfaced as `.rollbackFailed(publicationFailure:cleanupFailure:)`. Older committed versions remain readable for undo/redo. The lower-level `planeFunctionStore.create/publish` and `planeAdapter.addingFunctionResource` calls remain available for custom host workflows, but those callers must provide equivalent exact-snapshot publication and cleanup. Direct resource removal must account for all retained workspaces/history before calling `discardUnreferencedVersion(_:)`.

```swift
let planeID = NotebookModuleInstanceID()
let coordinator = try backend.makePlanePersistenceCoordinator(
    snapshot: committedNotebook,
    planeInstanceID: planeID,
    workspaceURL: notebookURL
)
let inserted = try await coordinator.insertFunctionModule(
    acceptedPlaneInput,
    entityID: functionEntityID,
    onPage: pageID,
    viewport: viewport,
    windowTransform: windowFrame,
    basedOn: committedNotebook.revision
)
let updated = try await coordinator.replaceFunction(
    editedPlaneInput,
    for: functionEntityID,
    basedOn: inserted.snapshot.revision
)
let restored = try await coordinator.undo()
```

The Audio adapter stores a Notebook resource reference in instance configuration, requires the catalog's one-to-one resource resolution, and loads an immutable `AudioLibrarySnapshot` through the provider. The file store creates immutable UUID-keyed library/version resources, retains old versions on publish, resolves exact versions, and deletes a library's versions. Audio supports create, restore, shared-reference copy, bounded lifecycle state events, and on-demand release; it does not claim independent copy or dependency edges. Its `observe(instanceID:)` stream replays the latest known lifecycle state to new subscribers and buffers the newest eight events per subscriber. It reports loading, loaded, cancelled, unavailable, failed, and released states; it does not report synthesis or playback changes. `observeLibraryContent(instanceID:)` is a separate App adapter stream: it replays the currently loaded resource when subscribed and publishes the new resource after a successful Audio Notebook commit/undo/redo updates that loaded snapshot. On an event, call `loadedLibrary(for:)` to read the complete snapshot; the stream buffers the newest eight resource events. A concurrently reloaded/newer resource is not overwritten by an update for an older basis. The host chooses the store root URL and owns access scope. The App composition also exposes a specialized persistence coordinator for publishing an edited Audio library together with the containing Notebook snapshot, described below. This integration is App-owned and is not part of the Notebook SwiftPM package. Notebook snapshot publication uses atomic visibility and a local sidecar lock for mutations through the file-store adapter; it does not provide fsync durability, coordinate clients that bypass the adapter, or guarantee advisory locking on every filesystem.

### App Audio and Notebook revision publication

`AudioNotebookBackendComposition.makePersistenceCoordinator(snapshot:audioInstanceID:workspaceURL:)` creates an App host actor backed by the composition's Audio library and Notebook workspace stores. Call `replaceAudioLibrary(with:basedOn:)` with the complete immutable library candidate and the current `DocumentRevision`. The coordinator rejects a stale revision before storage changes, publishes a new immutable Audio library version, replaces the matching Audio module's configuration/resource in a candidate workspace, and commits that complete workspace as the next Document revision. The Notebook snapshot file is the visibility commit point: readers see either the old snapshot referencing the old Audio version or the new snapshot referencing the already-published version. If Notebook publication fails, the newly published but unreferenced Audio version is discarded. After the exact snapshot save succeeds, the coordinator advances its in-memory history before awaiting notifications, so an event consumer that reenters the coordinator sees the committed revision. An already-loaded matching Audio module session then receives the complete snapshot and a content event; no event is sent when the session has been released or now names a different resource. The coordinator also owns a `NotebookDependencyEventHub` initialized from the supplied workspace. Call `subscribeToDependencyChanges(for:)` to receive bounded events for a consumer. Successful commits, undo, redo, and `reloadFromDisk()` first replace the hub workspace and emit `.workspaceChanged`; Audio resource revision changes then report `.sourceChanged` to `.followSource` consumers, while pinned edges are excluded by the Notebook router. Source events for edits/history are emitted only after the workspace snapshot save succeeds. `undo()` and `redo()` publish their restored workspace values through exact-snapshot replacement, each as a new Document revision, and synchronize an already-loaded session from the exact retained Audio version; old Audio versions remain available so restored Notebook references still resolve. `reloadFromDisk()` reloads the current file after an external edit, requires the same Document and Notebook workspace identities and the coordinator's Audio module to remain present, replaces in-memory history and clears its undo/redo stack, synchronizes an already-loaded Audio module, and updates dependency subscribers. A different Notebook identity under the same Document ID is rejected without changing the session. Use it to recover after a stale exact-snapshot conflict. `canUndo()` and `canRedo()` report the in-session history state.

```swift
let coordinator = try backend.makePersistenceCoordinator(
    snapshot: committedNotebook,
    audioInstanceID: audioModuleID,
    workspaceURL: notebookURL
)
let nextSnapshot = try await coordinator.replaceAudioLibrary(
    with: editedLibrary,
    basedOn: committedNotebook.revision
)
let undoSnapshot = try await coordinator.undo()
let redoSnapshot = try await coordinator.redo()
```

For an independent Audio module copy, call `copyAudioLibraryIndependently(to:at:as:basedOn:)` on the coordinator. It reads the exact source Audio resource, uses `AudioLibrarySnapshot.independentCopy()` to remap all domain identities and internal timbre references, allocates a new versioned Audio library resource, and adds a new `audio.library` instance to the requested page. The optional insertion index is the final position in that page; the instance ID can be supplied or generated. Source display configuration and layout metadata are preserved. The candidate becomes visible only after exact-snapshot Notebook replacement succeeds. If instance creation or snapshot publication fails, the new library is deleted; cleanup failure is returned with the publication error in `.rollbackFailed`.

```swift
let independentCopy = try await coordinator.copyAudioLibraryIndependently(
    to: destinationPageID,
    at: 0,
    basedOn: currentSnapshot.revision
)
let copiedModuleID = independentCopy.moduleInstanceID
let committedWorkspace = independentCopy.snapshot
```

The coordinator rejects `staleRevision`, `targetModuleMissing`, `targetIsNotAudioLibrary`, and `sourceLibraryUnavailable(_:)` through `AudioNotebookPersistenceCoordinatorError`; exact-snapshot/storage failures propagate as `NotebookWorkspaceFileStoreError`, Notebook placement/identity failures propagate as `NotebookWorkspaceError`, and Audio version publication errors propagate from the file store. `undo()`/`redo()` propagate `DocumentHistoryError.noUndo`/`.noRedo` and storage conflicts. If Notebook publication fails and deleting the unreferenced Audio version also fails, `.rollbackFailed(publicationFailure:cleanupFailure:)` exposes both diagnostics; the external Notebook snapshot remains unchanged, and the orphaned Audio file needs later cleanup. `subscribeToDependencyChanges(for:)` returns the Notebook package's `NotebookDependencySubscription`; subscribers must handle `.workspaceChanged`, `.sourceChanged`, and `.resyncRequired`, reload current source/workspace state as appropriate, and call `acknowledgeDependencyResync(for:)` after a resync reload. Delivery is session-local and bounded, not persisted.

Implementation: `eMathica/AudioNotebookPersistenceCoordinator.swift`, `eMathica/AudioNotebookBackendComposition.swift`, and `eMathica/AudioNotebookLibraryFileStore.swift`. Automated App tests cover successful cross-store publication, exact old/new resource resolution, persisted undo/redo, stale-revision rejection before Audio version allocation, same-revision external conflict preservation with cleanup of the unreferenced Audio version, disk reload after that conflict with history reset and workspace notification, external Audio resource reload with loaded-module and follow-source refresh, rejection of a different Notebook identity under the same Document ID, surfaced rollback-cleanup failure, follow-source event delivery with pinned-edge exclusion after a committed resource revision, and independent-copy identity/resource separation plus cleanup after an external snapshot conflict. This coordinator owns one restored `DocumentHistory` and dependency hub for the supplied session; after process restart, construct it from the latest loaded Notebook snapshot. It coordinates only this Audio module update route. Direct external writes that bypass `NotebookWorkspaceFileStore`, multiple domain stores, crash durability, and fsync-qualified save acknowledgement still need a shared host persistence service; adapter mutations of the same local workspace path use the store's advisory sidecar lock.


For ordinary page and canvas editing, the App backend exposes `createNotebookEditingSession(_:at:)`
and `openNotebookEditingSession(at:)`. From the returned `NotebookWorkspaceEditingSession`, take
`state()` (snapshot, revision-qualified basis, undo/redo flags) together, apply the existing immutable
Notebook operations to the snapshot content, then `commit(_:basedOn:)` with that basis. Similarly,
`undo(basedOn:)` and `redo(basedOn:)` publish the resulting snapshot before changing the live session.
A no-op does not add history or rewrite the archive, but still checks that disk matches. Overlapping
mutations on one session explicitly report busy while a save is in flight; independent sessions resolve
the race with an exact-snapshot check. Reconcile an external edit with `reloadFromDisk(basedOn:)`;
a changed snapshot with matching identities and a nondecreasing revision resets local history and
invalidates older callbacks. Reopening restores the latest document, not the old session’s undo stack.
No views or file picker use these entry points yet. This is ordinary workspace-value editing, not a
multi-provider transaction or a durability-qualified save; specialized Audio/Plane resource operations
remain separate and never share the session’s in-memory history.

The App composition also provides `createAudioNotebookWorkspace(title:pageTitle:library:workspaceURL:)`. It publishes a new versioned Audio library, creates a single-page workspace containing an `audio.library` module instance, saves the initial `NotebookWorkspaceSnapshot` with create-only collision protection, and loads the created instance through the module catalog. It returns an `AudioNotebookWorkspaceSession` containing the committed snapshot, Audio instance ID, typed `moduleLoadResult`, and ready-to-use persistence coordinator. The normal file-backed path returns `.loaded`; if the catalog reports a typed unavailable/failed result, the workspace remains saved and the caller can inspect/observe or retry module loading. If initial workspace construction or publication fails after library creation, the host removes that newly allocated library; if cleanup also fails, `AudioNotebookBackendCompositionError.creationRollbackFailed` retains both diagnostics. This is a convenience for creating a new Audio-backed Notebook and does not replace the general `NotebookWorkspaceFileStore` or resolve domain modules beyond Audio.

```swift
let session = try await backend.createAudioNotebookWorkspace(
    title: "Fourier studies",
    pageTitle: "Synthesis",
    library: initialAudioLibrary,
    workspaceURL: notebookURL
)
let committed = try await session.persistenceCoordinator.replaceAudioLibrary(
    with: editedLibrary,
    basedOn: session.snapshot.revision
)
```

Automated App tests cover create/reload, the returned coordinator's first Audio update, and cleanup when the target workspace URL already exists. Implementation: `eMathica/AudioNotebookBackendComposition.swift` and `eMathica/AudioNotebookLibraryFileStore.swift`.

## Quick start

```swift
import DocumentRuntime
import Notebook

let page = try NotebookPage(title: "Main")
let workspace = try NotebookWorkspace(title: "Analysis", pages: [page])
let catalog = try NotebookModuleCatalog(adapters: hostAdapters)
let instance = try catalog.makeInstance(of: NotebookModuleTypeID(rawValue: "plane.plot"))
let candidate = try workspace.addingModuleInstance(instance, to: page.id)
let bytes = try NotebookWorkspaceArchive.encode(candidate)
let restored = try NotebookWorkspaceArchive.decode(bytes)

var history = DocumentHistory(content: restored)
let edited = try restored.renaming(to: "Analysis results")
let committed = try history.commit(edited, basedOn: history.current.revision)
let savedBytes = try NotebookWorkspaceArchive.encode(committed)
// The host may pass this committed snapshot to NotebookWorkspaceFileStore.
```

All edits below return new values. A successful candidate is not a committed Document revision or a durable save.

## Identity, configuration, references, and layout metadata

- `NotebookID`, `NotebookPageID`, `NotebookModuleInstanceID`, and `NotebookDependencyID` are stable UUID-backed identities. IDs identify Notebook values and do not replace `DocumentModel.EntityID` for domain objects.
- `NotebookModuleTypeID(rawValue:)` names an adapter-provided module type.
- `NotebookModuleConfiguration(schemaVersion:jsonPayload:)` stores bounded JSON bytes (1 MiB); the payload must be valid JSON. `.empty` is `{}` at schema version 1.
- `NotebookLayoutMetadata(x:y:width:height:zIndex:)` stores finite position/size/z-index metadata and requires positive size. It is only data; Notebook does not calculate or render layout. For a calculator actually embedded on a page, `NotebookCanvasObject.transform` is the sole page-space position, size and rotation authority. `NotebookModuleInstance.layout` is validated, round-tripped and preserved by copy operations, but no code interprets it as page geometry; do not use it as an alternate embedded-window frame.
- `NotebookObjectReference(entityID:role:)` names a Document entity and its expected semantic role; its role remains nonempty during direct Codable decoding as well as workspace restore. `NotebookLayoutMetadata` preserves finite position and positive size requirements during direct decoding. `NotebookResourceReference(provider:key:version:)` uses an owning service key, never a URL or absolute filesystem path; construction and Codable decoding reject URL-like or absolute-path key/version values so temporary locations cannot become durable resource identity. Relative opaque service keys remain provider-defined. `NotebookDataDependency` likewise rejects empty roles and empty pinned revision tokens when decoded directly.
- `NotebookModuleInstance` records stable ID, type/version, module-owned and display configuration, references/resources, and optional round-tripped layout metadata. It does not own the referenced mathematical object or an embedded window's page-space transform.

Constructor validation errors are `NotebookWorkspaceError.invalidModuleConfiguration`, `.invalidLayoutMetadata`, `.invalidReferenceRole`, `.invalidResourceReference`, `.invalidModuleIdentity`, and `.duplicateModuleReference`. These construction rules are exercised indirectly by workspace/archive tests; malformed constructor boundaries do not yet have exhaustive individual test cases.

Implementation: `Sources/Notebook/NotebookWorkspace.swift`. Automated coverage: `Tests/NotebookTests/NotebookWorkspaceTests.swift` exercises instances/configuration through workspace edits and round trips.

## Workspace and page operations

`NotebookWorkspace(title:pages:moduleInstances:dependencies:)` creates an immutable value. Each instance must appear in exactly one page, every placement must refer to a known instance, and all identities and dependency endpoints must be unique and valid. Limits are 10,000 pages, 100,000 instances, and 500,000 dependencies. `validating()` reruns these structural invariants and throws the corresponding `NotebookWorkspaceError`; it is also called by the archive, change-set, and dependency-routing boundaries.

Read operations: `page(id:)`, `moduleInstance(id:)`, and the public ordered arrays `pages`, `moduleInstances`, `dependencies`.

`copying(as:title:)` creates a new `NotebookID` while preserving page/module/dependency IDs within the new Notebook scope and sharing referenced Document objects/resources. `renaming(to:)` returns a candidate with the same Notebook identity. Deleting a saved Notebook is a host storage operation; this value package has no file catalog to remove.

Candidate operations:

- `addingPage(_:at:)`, `renamingPage(id:to:)`, `movingPage(id:to:)`, `removingPage(id:)` (only empty pages can be removed).
- `addingModuleInstance(_:to:at:)`, `replacingModuleInstance(_:)`, `movingModuleInstance(id:to:at:)`, `copyingModuleInstance(id:as:to:at:)`, `copyingEmbeddedCalculator(objectID:as:moduleCopy:)`, `removingModuleInstance(id:dependencyPolicy:)`, `reorderingModuleInstances(on:as:)`.
- `addingDependency(_:)`, `removingDependency(id:)`.

Move retains identity and references. When a module moves across pages, `movingModuleInstance(id:to:at:)` also moves every canvas window on the source page that refers to that instance, preserving each object identity, transform, z-index and group. Same-page reordering leaves canvas objects in place. The result is one valid workspace candidate; no module data or external resource is copied. `NotebookWorkspace.copyingModuleInstance` is the structural value operation: it creates a new instance ID and shares the same object/resource references; it does not clone domain objects or automatically duplicate dependency edges. Before offering a shared copy for a module type, call `NotebookModuleCatalog.prepareSharedReferenceCopy(of:as:)`. It requires the adapter's `.sharedReferenceCopy` capability and returns the copied instance value without publishing it or changing workspace placements/dependencies. For an owning-module independent copy use `NotebookModuleCatalog.prepareIndependentCopy(of:as:)`; this returns a provider-produced candidate and complete identity maps, and does not itself publish domain objects or rewrite the workspace. Removing an instance rejects incident dependencies by default. `.removeIncidentDependencies` explicitly removes incident edges and returns their IDs in `NotebookWorkspaceEdit`.

`removingModuleInstance(id:dependencyPolicy:)` removes the instance and all canvas windows that reference it from the candidate, and returns their IDs in `removedModuleInstanceIDs`, `removedCanvasObjectIDs`, and `removedDependencyIDs`. With `.rejectIfReferenced`, incident dependencies cause `.moduleHasDependencies` and no candidate is returned; `.removeIncidentDependencies` removes and reports those edges. `unreferencedResourceCandidates` contains module resources and removed resource dependency sources that have no remaining references anywhere in the candidate workspace. These are post-commit cleanup candidates, not permission to delete external bytes: the host must include every durable workspace and retained history owner before calling a media/module provider's removal operation.

`NotebookWorkspace.addingDependency(_:)` is a structural candidate operation. Before offering a new edge to a module instance, the host should call `NotebookModuleCatalog.validateDependencyConsumer(of:in:)`; this requires a registered consumer adapter advertising `.dependencies`. The check is read-only. It does not add the edge, publish a Document revision, or change how existing archived edges are preserved.

Errors identify duplicate/missing identities, invalid indexes/order, placements, dependency problems, page occupancy, workspace limits, or unhandled dependent edges through `NotebookWorkspaceError`. No operation deletes a referenced Document entity or resource.

```swift
let moved = try workspace.movingModuleInstance(id: instanceID, to: anotherPageID, at: 0)
let sharedCopy = try moved.copyingModuleInstance(id: instanceID, to: anotherPageID)
let reordered = try sharedCopy.reorderingModuleInstances(on: anotherPageID, as: orderedIDs)
```

For a visible calculator-window copy, prepare the new module value with `NotebookModuleCatalog.prepareSharedReferenceCopy(of:as:)`, then call `NotebookWorkspace.copyingEmbeddedCalculator(objectID:as:moduleCopy:)`. It verifies the prepared value retains the source module type, version, configuration, display configuration, object/resource references and layout, and returns one candidate containing a fresh module instance and a fresh canvas window on the same page. The window keeps its transform and z-index and starts outside any group. The source workspace is unchanged. This is a shared-reference copy: it does not clone calculator data, dependency edges, or publish a Document revision. A mismatched copy throws `.invalidModuleConfiguration`; a missing/non-calculator source reports `.objectNotFound`; a reused window ID throws `.invalidCanvasObjectCopyMapping`. `NotebookCanvasTests.copyingEmbeddedCalculatorCopiesWindowAndSharedModuleAtomically` covers the new identities, retained window transform, unchanged source and invalid copies.

Implementation: `Sources/Notebook/NotebookWorkspace.swift`. Automated coverage: workspace tests cover rename/workspace-title preservation, move, shared-reference copy shape, reorder, dependency rejection/removal, history, and archive round trip. `NotebookWorkspaceTests.removingEmbeddedModuleRemovesWindowsAndReportsOnlyUnreferencedResources` checks window removal, dependency rejection, returned cleanup IDs, and retention of a resource still referenced by a surviving module. Invalid-index and every duplicate/error branch are not exhaustive yet.

`NotebookWorkspaceChangeSet(from:to:)` produces a deterministic stable-ID diff for two valid workspace snapshots that share the same `NotebookID`. It reports title changes; inserted, removed, or updated page IDs; inserted/removed/moved/updated module-instance IDs; and inserted/removed/updated dependency IDs. IDs follow the candidate/before array order, so a host can persist or display changes without diffing serialized JSON.

```swift
let candidate = try workspace.movingModuleInstance(id: instanceID, to: pageID, at: 0)
let changes = try NotebookWorkspaceChangeSet(from: workspace, to: candidate)
let movedIDs = changes.movedModuleInstanceIDs
```

Implementation: `Sources/Notebook/NotebookWorkspaceChangeSet.swift`. Automated coverage verifies stable IDs for page/module placement and dependency insertion, unchanged values, and cross-Notebook rejection.

`NotebookWorkspaceChangeRecord(from:to:cause:recordedAt:)` binds that diff to one committed snapshot transition. The record carries its own ID, Document and Notebook IDs, base and resulting revisions, cause (`.edit`, `.undo`, `.redo`, or `.reload`), timestamp, and Codable change set. Construction rejects a different Document/Notebook identity, a non-advancing revision, or a non-finite timestamp. Decode repeats the revision, timestamp, and workspace/change-set identity checks. Create the record only after the Document commit and any required snapshot save succeed; the Notebook package does not choose or persist a log location.

```swift
let before = history.current
let candidate = try before.content.renaming(to: "Updated workspace")
let committed = try history.commit(candidate, basedOn: before.revision)
let record = try NotebookWorkspaceChangeRecord(from: before, to: committed, cause: .edit)
let recordData = try JSONEncoder().encode(record) // host stores beside its committed snapshot/log
```

Implementation: `Sources/Notebook/NotebookWorkspaceChangeSet.swift`. Automated tests cover a committed revision transition and record archive round trip, plus rejection of same-revision edits and cross-Document/Notebook transitions. The record is a portable audit value, not an automatically appended operation log.

## Page canvas objects

`NotebookPage.canvas` is now a page-owned `NotebookCanvas`; it persists in the ordinary workspace snapshot archive. Every `NotebookCanvasObject` has one stable UUID, a common `NotebookCanvasTransform`, z-index, optional group ID, and a typed content payload. Local coordinates are normalized to the object's unit square; the transform applies width/height scale, rotation in radians, then page-space translation. `pagePoint(fromLocal:)` and `localPoint(fromPage:)` are inverse conversions. Width, height and all numeric geometry must be finite and positive where applicable. `NotebookCanvas.objectIDs(inGroup:)` and `NotebookHandwritingContent.strokeIDs(inGroup:)` expose group members for host selection and editing.

`NotebookCanvasObject.settingZIndex(_:)` and `NotebookPage.settingCanvasObjectZIndex(id:to:)` change an object's layer without rebuilding its content or placement. The returned page candidate retains object identity, array order, transform, and group. Larger z-index values represent higher visual layers; the host chooses how to draw ties. An unknown object ID throws `NotebookCanvasError.objectNotFound`. Commit the page through `workspace.replacingPage(_:)` and Document history like other canvas edits.

Payloads are `.text`, `.formula`, `.handwriting`, `.shape`, `.media`, `.embeddedCalculator`, `.table`, and `.mindMap`. Text has paragraphs/runs, optional inline style and ordered/unordered list kind. Formula payloads retain the existing `Formula` notation. Ink carries validated point samples, timestamps, optional pressure, stable stroke ID/order, optional stroke group ID, and pen/highlighter color/width/opacity. `NotebookHandwritingContent` exposes `replacingStroke(_:)`, `movingStroke(id:by:)`, `transformingStroke(id:around:scale:rotationRadians:translation:)`, `transformingStrokes(ids:around:scale:rotationRadians:translation:)`, `transformingGroup(_:around:scale:rotationRadians:translation:)`, `copyingStroke(id:as:)`, `removingStroke(id:)`, `removingGroup(_:)`, and `settingGroup(_:forStrokeIDs:)`; the containing `NotebookCanvasObject.replacingHandwriting(_:)` preserves object identity/transform. Page-level wrappers expose the corresponding candidates. Stroke coordinates/pivots are in the handwriting object's local plane. Editing returns immutable values suitable for Document history; stroke copy allocates a new ID/order and clears group membership, while whole-object copy remaps group IDs and preserves within-object group relationships. Shapes support line, polyline, triangle, rectangle, ellipse, circle, and arrow with shared stroke/fill styles. Media contains type, stable `NotebookResourceReference`, ownership/access intent, and optional original-size/type/title metadata; optional original dimensions must be positive finite values on construction and direct Codable decoding. Display size is represented by the shared canvas object transform, not duplicated in media metadata. Canvas colors, stroke/fill styles, grid spacing, text styles, shape geometry, and media dimensions are validated during both construction and direct Codable decoding. Media stores no absolute path or media bytes. Tables are rectangular content matrices with optional Formula cells. Mind maps store stable node IDs, parent edges, text and positions; cycles and absent parents are rejected. Embedded calculator content refers to its `NotebookModuleInstanceID`; the workspace validates that the instance is placed on the same page.

Text edits are immutable and addressed by paragraph/run indexes: `NotebookTextContent.insertingParagraph(_:at:)`, `replacingParagraph(at:with:)` and `removingParagraph(at:)`; `NotebookTextParagraph.insertingRun(_:at:)`, `replacingRun(at:with:)` and `removingRun(at:)`. `NotebookCanvasObject.replacingText(_:)` installs the new text payload while preserving its ID, transform, z-index and group. Out-of-range indexes throw `NotebookCanvasError.textIndexOutOfBounds`; replacing a non-text payload throws `.invalidTextContent`. Use `page.replacingCanvasObject(editedObject)`, then commit the containing workspace through Document history.

Canvas Formula edits use Formula-owned `FormulaEditResult`: call `page.replacingCanvasFormula(objectID:expectedBasis:with:)` with the Formula basis captured before editing. The page rejects a missing object, a non-Formula object, or a stale source basis; it also verifies the Formula-provided mapping and caret target the returned Formula. The resulting `NotebookCanvasFormulaUpdate` contains the edited page candidate and the original Formula edit result, including caret/mapping, while preserving canvas object ID, transform, z-index and group. Commit `update.page` through the normal workspace/Document history route. Errors are `objectNotFound`, `invalidFormulaContent`, `staleFormulaBasis` or `invalidFormulaEditResult`.

`NotebookShapeContent` requires geometry matching its kind: `.line` and `.arrow` take exactly two distinct endpoints; `.polyline` takes at least two points and must contain a nonzero segment; `.triangle` takes exactly three non-collinear vertices; `.rectangle` and `.ellipse` take opposite bounding-box corners with nonzero width and height; `.circle` takes a center and a distinct point on its circumference. Invalid point counts or degenerate geometry throw `NotebookCanvasError.invalidShape`. Shapes carry shared stroke and optional fill styles; geometric measurement remains outside Notebook and belongs to an owning calculator capability.

`NotebookPageBackground.plain` is the white no-grid background. A custom background uses `NotebookPageBackground(color:grid:)`; `NotebookGridConfiguration(kind:spacing:color:)` supports `.lines`, `.dots`, and `.isometric` and requires finite positive spacing. Change it with `NotebookPage.settingBackground(_:)` and commit the returned page candidate through workspace history. `NotebookMediaKind` is `.image`, `.pdf`, `.audio`, `.video`, or `.webpage`; `NotebookResourceAccess` is `.embedded` for provider-owned immutable bytes, `.linked` for an opaque external bookmark/URL reference with runtime lease, or `.hostManaged` when an owning host capability manages resolution. These tags describe storage/access ownership; none imply decoding or presentation support in Notebook.

Tables expose `rowCount`, `columnCount`, `insertingRow(_:at:)`, `removingRow(at:)`, `insertingColumn(_:at:)`, `removingColumn(at:)` and `replacingCell(atRow:column:with:)`. Edits return a new rectangular `NotebookTableContent`; inserted rows/columns must match the existing width/height, and at least one row and column must remain. Invalid indexes throw `.tableIndexOutOfBounds`; a ragged edit or removal of the final row/column throws `.invalidTable`. Install the result using `NotebookPage.replacingCanvasTable(objectID:with:)`, which preserves the canvas object's ID and spatial/group metadata.

Mind maps expose `insertingNode(_:)`, `replacingNode(_:)`, `movingNode(id:to:)` and `removingSubtree(id:)`. Each result revalidates unique node IDs, existing parent IDs, finite positions and acyclic parent links using a linear parent-chain traversal; subtree deletion builds a child index and visits each removed node once. Subtree deletion removes descendants with their root so it cannot leave dangling children. Missing nodes throw `.mindMapNodeNotFound`; duplicate IDs throw `.duplicateIdentity`; invalid parent/cycle values throw `.invalidMindMap`. Install an edited value with `NotebookPage.replacingCanvasMindMap(objectID:with:)`, preserving the canvas object identity and placement. Neither table nor mind-map editing performs layout or calculation.

`NotebookCanvasTransform.pageBounds()` returns a finite `NotebookCanvasBounds` enclosing the transformed local unit square, including rotation. Bounds expose `minX`, `minY`, `maxX`, `maxY`, `width`, `height`, and `contains(_:tolerance:)` for a page-space point. Public constructors and Codable decoding enforce the same invariants: transforms require finite origins/rotation and positive finite dimensions; bounds require finite, ordered endpoints and finite extents. Invalid/non-finite extents or negative/non-finite tolerance throw `NotebookCanvasError.invalidGeometry` from geometry operations, while malformed decoded values throw `DecodingError.dataCorrupted`. This is an axis-aligned geometric primitive; selection ranking and hit-test policy remain with the UI host.

For a frame-based pointer candidate query, call `NotebookCanvas.objects(containingPagePoint:)`. It inverse-transforms the page point into each object's normalized local square and returns every containing object in stored canvas order, including correct handling for rotated frames. Arithmetic overflow throws `NotebookCanvasError.invalidGeometry`. This only tests the shared object frame: it does not inspect handwriting paths, shape geometry, text glyphs, media alpha, or calculator interaction regions, and it does not choose the topmost/selected result. `NotebookCanvasTests.canvasFrameHitCandidatesUseRotatedLocalFramesAndPreservePageOrder` verifies rotated-frame filtering and deterministic page order.

For incremental handwriting capture, `NotebookStrokeCapture(firstPoint:style:order:)` starts a stroke with a stable ID and optional group ID; `append(_:)` accepts validated, nondecreasing-timestamp samples; `stroke()` materializes the current immutable `NotebookStyledStroke`. Call `page.appendingStroke(objectID:stroke:)` to add the completed stroke to an existing handwriting canvas object while retaining the old immutable page as the undo basis. Decreasing timestamps throw `NotebookCanvasError.invalidStroke`; duplicate stroke IDs throw `.duplicateIdentity`. The host supplies gesture events and coordinate conversion; capture does not run a platform input loop or renderer.

`NotebookPage.insertingCanvasObject`, `replacingCanvasObject`, `replacingCanvasObjects`, `movingCanvasObject`, `settingCanvasObjectZIndex(id:to:)`, `transformingCanvasObjects(ids:around:scale:rotationRadians:translation:)`, `transformingCanvasGroup(_:around:scale:rotationRadians:translation:)`, `removingCanvasGroup(_:)`, `replacingStroke`, `movingStroke`, `transformingStroke`, `transformingStrokes`, `transformingStrokeGroup`, `copyingStroke`, `removingStroke`, `removingStrokeGroup`, `settingStrokeGroup`, `removingCanvasObject`, `copyingCanvasObject`, `groupingCanvasObjects`, `settingBackground`, and `erasingStroke` return immutable page candidates. Stroke transform coordinates and pivots are in the handwriting object's local coordinate plane. Batch canvas transforms operate on selected objects or every member of one canvas group, applying one positive uniform scale, rotation and translation around the supplied page-space pivot; they preserve object IDs, content, z-order, and group IDs. `removingCanvasGroup(_:)` removes all objects with the requested group ID in one undoable candidate. Empty/unknown selections or missing groups throw `NotebookCanvasError.invalidObjectOrder`; missing stroke IDs throw `.strokeNotFound`, invalid numeric transforms throw `invalidGeometry`. Membership is explicit: group IDs do not automatically enter a UI selection or combine canvas-object groups with handwriting stroke groups. To commit a candidate, call `workspace.replacingPage(_:)`, then commit through Document history and save the resulting `NotebookWorkspaceSnapshot`. Batch replacement validates duplicate IDs before changing the candidate. Single-object copy gives the object a fresh ID while sharing its payload/resource reference.

`NotebookWorkspace.copyingPage(id:as:title:at:moduleCopies:)` duplicates a page only after the host prepares a complete module-instance copy map through each owning adapter's shared-reference copy capability. It remaps copied page, module, canvas object, handwriting stroke, mind-map node and group IDs; internal copied dependencies follow remapped module IDs while dependencies to outside sources remain shared. Formula values are recreated from Formula notation to obtain fresh runtime bases. Media resource references remain shared. The operation rejects an incomplete or aliased module map and does not publish adapter resources or a Document revision.

`NotebookPage.copyingCanvasObjects(ids:withIDs:at:)` copies an explicit selection in source page order as one immutable candidate. `withIDs` must map every selected object ID to a distinct ID not already on the page; invalid or incomplete maps throw `.invalidCanvasObjectCopyMapping`, and an invalid insertion index throws `.invalidObjectOrder`. Canvas group IDs are remapped together so copied members stay grouped without joining the originals. Nested handwriting strokes and mind-map nodes receive fresh identities; Formula values receive fresh runtime bases. Media references and embedded calculator module references remain shared. This method does not duplicate calculator modules or publish a Document revision.

`NotebookPage.copyingAndTransformingCanvasObjects(ids:withIDs:around:scale:rotationRadians:translation:at:)` performs that same copy and applies a shared page-pivot transform to the new objects before returning one candidate. Source objects are unchanged; copied identities, remapped groups and nested identities follow the same rules as `copyingCanvasObjects`. Invalid copy maps, insertion indexes, selections or geometry throw the corresponding `NotebookCanvasError`. The operation does not commit a Document revision.

`NotebookPage.copyingCanvasGroup(_:withIDs:at:)` copies all objects currently in one explicit canvas group using the complete source-to-new-object ID map. It inserts the copied members as one candidate, preserves their page order, assigns a fresh shared group ID, and follows `copyingCanvasObjects` rules for nested content and shared external references. A group with no members throws `.invalidObjectOrder`; an incomplete/reused ID map throws `.invalidCanvasObjectCopyMapping`; an invalid insertion index throws `.invalidObjectOrder`. This does not create or copy calculator module instances. `NotebookCanvasTests.copyingCanvasGroupCreatesOneFreshGroupCandidate` covers ordering, fresh group identity, unchanged source/unrelated values and invalid-map/missing-group errors.

`removingPageAndContents(id:dependencyPolicy:)` returns a `NotebookWorkspaceEdit` containing the new workspace, removed module/Canvas/dependency identities, and resource references that have no remaining page/module references. `.rejectIfReferenced` fails when incident dependency edges exist; `.removeIncidentDependencies` reports and removes those edges. These are post-commit cleanup candidates: the Notebook value layer never releases a calculator session or deletes resource bytes. Ordinary `removingPage(id:)` remains restricted to an empty page.

Point-range erasure uses half-open indices. The original stroke ID remains on its leading segment when present; a trailing segment receives a fresh ID and the adjacent order value, with the prior group ID retained on both parts. Circular local-coordinate erasure uses `erasingStroke(objectID:strokeID:centeredAt:radius:)`, clips polyline segments against a finite positive radius, interpolates surviving boundary point timestamps and pressure, retains the original ID on the first surviving fragment and allocates fresh IDs/orders for later fragments. A miss is an immutable no-op; full coverage removes the stroke. If the canvas object is missing, erasure throws `.objectNotFound`; if the object exists but the requested stroke identity is stale or absent, it throws `.strokeNotFound`; a non-handwriting object throws `.invalidStroke`. The UI/host still maps view-space pointer coordinates into the stroke-local plane. `transformingStrokes` applies one affine operation to an explicit stroke ID set; `transformingStrokeGroup` and `removingStrokeGroup` operate on all strokes with the specified group ID inside one handwriting object. These return candidates only, so prior Document snapshots are the undo basis. Multi-object copy can optionally transform the new objects in the same candidate via `copyingAndTransformingCanvasObjects`; hit-tested selection, provider-independent resource resolution, cross-workspace media-byte ownership coordination and richer text/formula mixing remain incomplete.

The `NotebookCanvas` decoder and workspace page decoder revalidate unique object identities and object payload structure. Workspace archive schema version 2 includes page canvases. The decoder migrates version-1 workspace/snapshot archives: an absent canvas becomes empty, while canvas fields present in earlier development archives are retained. Document ID, revision, Notebook/page/object IDs, and resource identities are preserved. Encoding always emits version 2; loading does not rewrite a file until the host commits a normal save. Unsupported versions are rejected. Formula runtime bases are regenerated by the Formula codec, as with formula blocks. Tests exercise version-1 migration, version-2 output, workspace/file round trips for content and spatial state, coordinate round trips, atomic candidate editing, and stroke split identity/history basis.

## Formula block content

`NotebookContent` is an immutable ordered sequence of `NotebookBlock`; the current first slice supports `.formula(FormulaBlock)` only. Each `FormulaBlock` carries a stable Notebook-local `NotebookBlockID` and one Formula-owned notation value. `block(id:)` and `formulaBlock(id:)` read content; `removingBlock(id:)` returns a candidate. Text, embedded-calculator, audio, and general rich-content blocks are not implemented in this type.

Formula edits remain owned by the Formula package. Apply a `FormulaEdit` to the captured formula, then submit its `FormulaEditResult` to `replacingFormula(blockID:expectedBasis:with:)`. Notebook verifies that the block and Formula basis are current and that Formula's mapping/caret target the returned Formula; it preserves the Notebook block ID and returns `NotebookFormulaUpdate(content:editResult:)`. The host commits the content candidate through `DocumentHistory<NotebookContent>` or `DocumentAuthoringRuntime<NotebookContent>`; the candidate itself is not a committed revision.

```swift
import DocumentRuntime
import Formula
import Notebook

let formula = try Formula(content: [.symbol("x")])
let blockID = NotebookBlockID()
let content = try NotebookContent(blocks: [.formula(FormulaBlock(id: blockID, formula: formula))])
var history = DocumentHistory(content: content)
guard let current = history.current.content.formulaBlock(id: blockID) else {
    throw NotebookContentError.blockNotFound(blockID)
}
let insertion = try current.formula.position(at: FormulaAddress(location: .sequenceGap(1)))
let editResult = try current.formula.apply(.insert([.symbol("y")], at: insertion))
let update = try content.replacingFormula(
    blockID: blockID,
    expectedBasis: current.formula.basis,
    with: editResult
)
let committed = try history.commit(update.content, basedOn: history.current.revision)
```

`NotebookContentArchive.encode(_:)` writes a committed `NotebookSnapshot` using a sorted-key version-1 JSON envelope capped at 64 MiB; `decodeSnapshot(_:)` preserves Document ID/revision and validates unique block IDs. Formula archives contain author notation, not runtime `FormulaBasis`; decoding deliberately creates fresh Formula bases. Any caret, selection, mapping, or edit result from before reload is stale and must be rebuilt against the decoded Formula. The archive performs no URL selection or file publication. Implementation: `Sources/Notebook/NotebookContent.swift` and `Sources/Notebook/NotebookContentArchive.swift`. Automated tests cover block-ID preservation, formula author-notation/revision roundtrip with a fresh basis, duplicate-ID rejection on construction and direct Codable decode, identity-preserving replacement/mapping, and stale-basis/deleted-block rejection.

### Dependency source invalidation routing

`NotebookDependencySourceChange(source:revision:)` is the host's explicit report that a module instance, Document entity, or provider resource key has advanced. The source identity strips the resource's optional version pin so updates to the same provider/key can be matched. `NotebookDependencyRouter.route(_:in:)` validates the workspace and returns `NotebookDependencyRefresh` values for matching `.followSource` edges, in workspace dependency order. Each result names the dependency, consumer module instance, source revision, and semantic role. Notebook does not recompute, mutate configuration, or deliver the event directly to a module.

`pinSourceRevision` dependencies do not receive refresh notifications. This records follow-versus-pin intent only; it does not preserve source bytes or guarantee an old revision remains available. The host must arrange durable versioned source resolution when it needs a true pinned snapshot. Module `observe` streams remain the owning adapter's runtime lifecycle notifications; the host should translate an actual source content/revision change into this router input.

```swift
let change = try NotebookDependencySourceChange(
    source: .moduleInstance(sourceInstanceID), revision: "revision-12"
)
let affectedConsumers = try NotebookDependencyRouter.route(change, in: workspace)
// Resolve the new source revision and notify each owning adapter/host consumer.
```

Implementation: `Sources/Notebook/NotebookDependencyRouter.swift`. Automated coverage verifies module, Document entity, and provider/key resource routing with stable dependency/consumer IDs, excludes pinned edges, and rejects an empty revision. `NotebookDependencyEventHub` below supplies bounded event delivery, but it does not observe sources or perform consumer recomputation.

`NotebookDependencyEventHub` provides the host-facing event stream over that router. Create one for a workspace, call `subscribe(to:)` for each consumer, then forward host-observed `NotebookDependencySourceChange` values to `publish(_:)`. The bounded stream emits `.sourceChanged(sequence:refresh:)`; `replaceWorkspace(_:)` emits `.workspaceChanged` so consumers reload after a committed graph change. `close()` finishes all streams. A slow consumer whose buffer overflows receives `.resyncRequired` and the hub suppresses later events for that subscription until the consumer reloads current dependencies and calls `acknowledgeResync(for:)`. Sequence numbers are per subscription. The hub is session-local: it does not observe source packages itself, retain source history, persist events, or calculate dependent modules.

```swift
let hub = try NotebookDependencyEventHub(workspace: workspace, maximumBufferedEvents: 64)
let subscription = await hub.subscribe(to: consumerInstanceID)
let change = try NotebookDependencySourceChange(source: .moduleInstance(sourceID), revision: revisionToken)
_ = try await hub.publish(change) // host calls this when it observes the authoritative revision change
for await event in subscription.updates {
    switch event {
    case .sourceChanged(_, let refresh): print(refresh.dependencyID, refresh.revision)
    case .workspaceChanged: _ = await hub.currentWorkspace() // read the current workspace graph; resolve its sources in the host
    case .resyncRequired:
        _ = await hub.currentWorkspace() // fully resynchronize graph and source state before acknowledging
        await hub.acknowledgeResync(for: subscription)
    }
}
```

`NotebookDependencyEventHub.init(workspace:maximumBufferedEvents:)` rejects a nonpositive buffer limit; `replaceWorkspace(_:)` rejects a different Notebook identity. Automated coverage verifies delivery, bounded overflow/resync, acknowledgement, resumed delivery, committed workspace replacement notification, invalid buffer capacity, and Notebook identity protection. The host still supplies the authoritative source change signal and consumer adapters; the print/reload comments above stand in for host-specific adapter and Document calls.

## Single active Notebook page (host-owned)

The backend `NotebookPageModuleSession` is for one immutable workspace value and an explicitly
exclusive adapter scope. Start it with no sessions already loaded, then call `activate(pageID)`.
It loads target modules in saved order, adopts the new page once destination restoration succeeds
or supplies non-cancellation diagnostics, and releases the prior page. A same-page call is a no-op.
Cancelling before adoption leaves the earlier page intact and recovers successful cold-target loads.
A second activation or deactivation during the previous operation is rejected explicitly rather than
overlapping two release paths. Providers that can restore but not release are refused before loading;
unknown/non-restorable providers remain per-module diagnostics.
Call `deactivate()` before discarding an owner or replacing its workspace, including when swapping
in a newer Document revision. Do not share an adapter namespace with an existing standalone or
Notebook workspace session, or bypass this owner by using its catalog directly. This contract
does not install a product navigator, retain a page cache, or manage cross-provider resources.

The App backend factory `makeEmbeddedPageSession(for:)` supplies that exclusive scope for persisted
Plane and Audio modules. Create one owner per window, even for the same saved Notebook identity. The
owners share versioned file stores, not catalogs, adapter session state, sampling leases or playback
transport. A missing version is a per-module outcome and does not prevent its sibling from opening.
The factory deliberately does not reuse standalone adapters, injected resolvers or extra providers.
This is a backend entry point, not a change to App navigation or audio playback ownership.

## Module discovery, creation, load, release, and state events

A host constructs `NotebookModuleCatalog(adapters:)` for the operation/session lifetime. It has no global registry. Each `NotebookModuleAdapter` supplies a `NotebookModuleDescriptor`, including versions, configuration schema versions, capabilities, and display name. The protocol provides `makeInstance`, `validate`, async `load`, async `release`, `observe`, and `prepareIndependentCopy`. Adapter loading is cooperatively cancellable: adapters should check Swift task cancellation during long work and avoid publishing partial state. `NotebookModuleLoadResult.cancelled` is returned if the catalog's caller is cancelled before loading begins or cancellation is observed after the adapter returns. If a late adapter result arrives after cancellation, the catalog calls `release` when `.onDemandRelease` is advertised. An adapter that ignores cancellation cannot be interrupted by the catalog while its async call remains suspended.

`NotebookModuleRuntimeState` can represent `loading`, `loaded`, `cancelled`, `unavailable`, `failed`, or `released`. The adapter owns its `observe(instanceID:)` event production and is responsible for keeping those events consistent with its actual module lifecycle; catalog load results are returned to that call's caller and are not automatically broadcast into the adapter's stream.

Catalog entry points:

- `descriptors`, `descriptor(for:)`, `modules(supporting:)` discover registered adapters and advertised capabilities. `.dependencies` means the module type can consume host-routed dependency refreshes; the edge's source may be another module, a Document object, or a resource.
- `makeInstance(of:id:configuration:displayConfiguration:)` delegates creation and validates advertised schema/capability. An unregistered type throws `NotebookModuleLoadError.unavailable`; a registered adapter without `.create` throws `NotebookModuleCatalogError.creationCapabilityNotSupported`.
- `validate(_:)` returns provider diagnostics or a version/schema diagnostic; an unregistered provider returns `NotebookModuleDiagnostic(code: "provider_not_registered", message: moduleType.rawValue)`, while load and observe retain their typed unavailable outcomes.
- `load(_:resolvedReferences:resolvedResources:)` requires `.restore`, checks module/configuration and display-configuration schema versions, requires one-to-one resolution results for every saved object and resource reference, checks object role plus missing/unknown object or resource states, calls adapter validation, then delegates loading with both resolved sets. Result is `.loaded`, `.cancelled`, `.unavailable(reason)`, or `.failed(diagnostics)`; incomplete, duplicate, or extraneous resource results are unavailable rather than being silently ignored.
- `release(instanceID:moduleType:)` delegates only when the registered adapter advertises `.onDemandRelease`; unknown or unsupported types are a no-op.
- `loadModules(onPage:in:resolving:)` validates the workspace/page and visits its module instances in saved page order. The host resolver returns a `NotebookModuleReferenceResolutionSet` for each instance; the catalog still validates complete object/resource resolution before the adapter is called. `NotebookModulePageLoadReport.outcomes` has one `NotebookModulePageLoadOutcome` per page instance, including independent `.unavailable`, `.failed`, and `.cancelled` results, so one broken module does not conceal sibling outcomes. If the caller task is cancelled, unfinished instances are reported cancelled; a resolver that ignores cancellation must return before the catalog can proceed.
- `releaseModules(onPage:in:)` validates the same page and returns one ordered `NotebookModulePageReleaseOutcome` per instance. Its `disposition` has type `NotebookModuleReleaseDisposition` and is `.delegated` or `.ignored(reason:)`, where `NotebookModuleReleaseIgnoredReason` distinguishes `.providerNotRegistered` and `.capabilityNotSupported`. A delegated call is not evidence that an OS/platform resource was physically freed. The host chooses when to load the destination page and release the previous page; these batch APIs do not impose an eviction policy or mutate Notebook state.
- `transitionPage(from:to:in:retention:resolving:)` validates both named pages, loads the destination in page order, and returns a `NotebookModulePageTransitionReport` containing `targetPageLoad` and optional `previousPageRelease`. `NotebookModulePageTransitionRetention.keepPreviousLoaded` leaves prior sessions alone; `.releasePreviousAfterLoadAttempt` delegates release after all destination outcomes have been returned, including non-cancellation unavailable/failed outcomes. A cancelled task or any `.cancelled` destination outcome suppresses previous-page release. Transitioning to the same page never releases it. This operation does not change the active UI page or commit workspace state. `NotebookWorkspaceTests.pageTransitionUsesExplicitRetentionPolicyAndPreservesPreviousSessionsOnCancellation` covers retention, unavailable destination modules, and cancellation preservation.
- A host that owns an initially unloaded destination exclusively for this attempt can pass
  `targetCancellation: .releaseLoadedTargetIfCancelled`. On cancellation, successful destination
  loads are rolled back in page order and reported in `cancelledTargetCleanup`. Unsupported releases
  are reported as ignored, and the prior page is left alone. A same-page refresh never rolls back
  the page. The default `.keepTargetSessions` preserves earlier successful destination loads for a
  potentially warm target. An adapter finishing after cancellation is cleaned up by its individual
  load path, not released a second time by the page rollback. Cleanup is awaited but runs outside
  the cancelled load task's cancellation state. This is not a cache, an active-page owner, or a
  promise of physical platform resource release.
- `observe(instanceID:moduleType:)` returns the adapter's `AsyncStream<NotebookModuleStateEvent>`. An unknown provider emits one `.unavailable(.providerNotRegistered)` event and finishes. A registered provider without `.stateEvents` emits `.unavailable(.capabilityNotSupported(.stateEvents))` and finishes.
- `validateDependencyConsumer(of:in:)` checks that the dependency consumer exists in the supplied, structurally valid workspace, has a registered adapter, and that its descriptor contains `.dependencies`. It returns `Void`; unknown consumers throw `NotebookWorkspaceError.moduleNotFound`, unregistered providers throw `NotebookModuleLoadError.unavailable(.providerNotRegistered)`, and unsupported providers throw `NotebookModuleCatalogError.dependencyCapabilityNotSupported`. It is a preflight only; `workspace.addingDependency(_:)` still constructs the immutable candidate, and the host commits it through Document. Loading an older workspace does not discard edges solely because a provider is currently unavailable.
- `prepareSharedReferenceCopy(of:as:)` requires `.sharedReferenceCopy`, a supported source module/configuration version, no provider validation diagnostics, and an instance ID distinct from the source. It creates only a new module-instance value that retains the source references/configuration/layout. It does not duplicate dependency edges or publish a workspace edit. `prepareIndependentCopy(of:as:)` likewise requires a distinct instance ID.
- `prepareIndependentCopy(of:as:)` requires `.independentCopy` capability and verifies returned instance ID/type plus complete, one-to-one object/resource identity maps whose values do not reuse source identities. Domain object/resource publication and atomic Document transaction remain host responsibilities.

A provider receives only public configuration and resolved references; Notebook does not read calculator internals. `followSource` dependencies signal that consumers follow source updates; `.pinSourceRevision(sourceRevision:)` stores a source revision token only and does not snapshot source bytes. External source change notifications are provider/host events, not generated by Notebook itself.

Failures use `NotebookModuleCatalogError`, `NotebookModuleLoadError`, `NotebookModuleUnavailableReason`, or provider `NotebookModuleDiagnostic`. Adapter creation, resolution mismatch, load/release/stream, and independent-copy branches are not all covered by automated tests. Current tests verify object-reference resolution-set mismatch (missing, duplicate, and extraneous results), missing/unknown/role-mismatched/resolved objects, resource resolution-set mismatch (missing, duplicate, and extraneous results), missing/unknown/resolved resources, capability-gated shared copy preserving identities/configuration/layout and rejecting reused IDs, dependency-consumer capability acceptance/rejection and unregistered-provider handling, unsupported versions and provider validation diagnostics, a registered fake adapter creating/loading, cancelled late load results triggering release when supported, an adapter without `.restore` being rejected, and independent-copy acceptance with fresh mapped object/resource identities plus rejection of reused instance IDs and source-aliased object/resource mappings. The unregistered-provider test also verifies a `provider_not_registered` validation diagnostic and terminal unavailable load/state outcomes. Cancellation is cooperative and no real module provider is included.

Implementation: `Sources/Notebook/NotebookModuleCatalog.swift`; page lifecycle coverage: `NotebookWorkspaceTests.pageModuleLifecycleRestoresInPageOrderAndReportsUnavailableAndIgnoredRelease` and `NotebookWorkspaceTests.pageTransitionUsesExplicitRetentionPolicyAndPreservesPreviousSessionsOnCancellation`; other catalog coverage: `Tests/NotebookTests/NotebookWorkspaceTests.swift`.

## Workspace archive, reload, revision, undo, and redo

`NotebookWorkspaceArchive.encode(_:)` and `decode(_:)` provide a deterministic sorted-key JSON value envelope, schema version 2, and 64 MiB byte cap. Decode accepts and migrates version-1 workspace/snapshot archives, supplying an empty canvas when an old page omitted it and preserving any canvas already present in a development archive. Decode rejects malformed archives, versions outside 1 and 2, and invalid workspace values. Encoding always writes version 2; `NotebookWorkspaceFileStore.load` does not modify disk, and the next committed save writes the migrated state. The workspace overload is useful for templates; the snapshot overload `encode(_ snapshot:)` and `decodeSnapshot(_:)` preserve Document ID, revision, and workspace value for host-managed reload. The codecs do not choose a URL. `NotebookWorkspaceFileStore` adds host-directed local file operations for snapshot load/save/copy/delete, but Document persistence identity and app security-scope policy remain host choices.

```swift
let store = NotebookWorkspaceFileStore()
let saved = try await store.save(
    snapshot,
    at: notebookURL,
    condition: .createOnly
)
let reloaded = try await store.load(at: notebookURL)
let independentCopy = try await store.copy(from: notebookURL, to: copyURL)
_ = try await store.delete(
    at: copyURL,
    expectingDocumentID: independentCopy.documentID,
    expectedRevision: independentCopy.revision
)
```

For edits, build the next `NotebookWorkspaceSnapshot` with the same Document ID and a strictly newer revision, then call `save(_:at:condition:)` with `.replace(documentID:expectedRevision:)` or `.replaceExact(expectedSnapshot:)`. Use the latter when the complete basis matters, including detection of untracked same-revision content changes. `copy(from:to:)` creates fresh Notebook and Document identities while preserving the copied workspace's semantic references; domain adapters still define whether any referenced resources are shared or independently copied. The existing file-store tests cover create/reload, replacement conflict behavior, independent identities, and guarded deletion.

`NotebookWorkspaceSnapshot` aliases `DocumentSnapshot<NotebookWorkspace>`. Notebook does not import DocumentRuntime in its production target. A simple synchronous host may use `DocumentHistory<NotebookWorkspace>` and its `current`, `canUndo`, `canRedo`, `commit(_:basedOn:)`, `undo(basedOn:)`, and `redo(basedOn:)` APIs. Calls are synchronous; stale revisions and empty undo/redo propagate `DocumentHistoryError`. Restoring a snapshot with `DocumentHistory(restoring:)` creates fresh runtime history state according to DocumentRuntime rules.

For an interactive author session with validated previews, the host may instead own `DocumentAuthoringRuntime<NotebookWorkspace>` from DocumentRuntime. This is a generic Document service, not a Notebook dependency: the caller creates immutable candidates using the Workspace APIs, validates the complete candidate in the async `preview(_:session:validate:)` closure, retrieves the accepted value using `capturePreview(session:candidate:)`, and calls `commit(session:candidate:)` only on explicit commit. `cancel(session:)` discards the author session; `undo()`/`redo()` reject while that session is active. Save capture remains committed-only. This actor currently has no state-change event stream, so the host should update its own operation state from returned publications and snapshots. The host remains responsible for durable save adapters and transactional coordination with any newly-created domain objects.

```swift
var history = DocumentHistory(content: workspace)
let candidate = try workspace.renamingPage(id: pageID, to: "Results")
let committed = try history.commit(candidate, basedOn: history.current.revision)
let previous = try history.undo(basedOn: committed.revision)
```

Interactive preview path:

```swift
let authoring = DocumentAuthoringRuntime(content: workspace)
let session = try await authoring.beginEdit()
let candidate = try workspace.movingModuleInstance(id: instanceID, to: pageID, at: 0)
let publication = try await authoring.preview(candidate, session: session) { base, value in
    guard base.content.id == value.id else { throw NotebookWorkspaceError.invalidModuleIdentity }
}
if case .accepted(let basis) = publication {
    let preview = try await authoring.capturePreview(session: session, candidate: basis)
    // Consume this fixed candidate as a preview; it is not committed or saved.
    _ = preview.content
    _ = try await authoring.commit(session: session, candidate: basis)
}
```

Implementation: `Sources/Notebook/NotebookWorkspaceArchive.swift`, workspace operations, and the host-owned `DocumentRuntime.DocumentHistory` / `DocumentAuthoringRuntime`. Tests cover workspace and snapshot roundtrips, malformed/unknown-version archive rejection, restored revision with empty runtime history, synchronous commit/stale-revision/undo/redo, and an async Notebook author session that previews a candidate, commits explicitly, then undoes/redoes it. `NotebookPublicAPIAcceptanceTests.publicAPIAuthorsObservesSavesAndReopensWorkspace` imports `Notebook` without `@testable` and exercises catalog instance creation/load/state observation, canvas text editing and partial stroke erasure, DocumentHistory commit, exact-snapshot save, file reload, stroke-fragment identity/metadata restoration, and module restoration using only public APIs. The file adapter in `Sources/Notebook/NotebookWorkspaceFileStore.swift` provides `load(at:)`, `save(_:at:condition:)`, `copy(from:to:)`, and `delete(at:expectingDocumentID:expectedRevision:)`. `createOnly` encodes to a same-directory temporary file and moves it into place; a destination collision returns `destinationAlreadyExists` without replacing the existing snapshot. `.replace(documentID:expectedRevision:)` checks stored identity/revision; `.replaceExact(expectedSnapshot:)` also requires the entire stored snapshot to match the caller's basis, rejecting an untracked same-revision content change before replacing it. Delete is identity/revision guarded. The host supplies an existing parent folder and access-scoped URL. File writes use atomic visibility, not a directory/file fsync durability receipt. Mutating operations coordinate through a persistent hidden sidecar lock using BSD `flock`, so independent `NotebookWorkspaceFileStore` instances/processes targeting the same local path serialize read-check-replace and delete; clients that bypass this adapter and filesystems without compatible advisory-lock semantics are not coordinated. The two-instance workspace race is tested in one process, and a separate macOS child-process test confirms the lock primitive blocks until release. A full cross-process race through separate workspace actors and crash durability have not been separately verified. Tests also cover save/reload of a mixed canvas containing handwriting, Formula, text, shapes, table, mind map, media reference and an embedded Plane module while preserving snapshot/document revisions, object IDs and transforms; create-only collision preservation, exact-snapshot same-revision conflict rejection, stale revision and same-revision mutation rejection, copy identities, and delete.

`NotebookWorkspaceFileSaveCondition` is `.createOnly`, `.replace(documentID:expectedRevision:)`, or `.replaceExact(expectedSnapshot:)`; `NotebookWorkspaceFileStoreError` distinguishes existing destination, missing source, stale document, identity mismatch, stale revision, and `coordinationFailed(code:)` when its sidecar lock cannot be acquired. Workspace and formula-content archives use separate value types: `NotebookWorkspaceArchiveError` and `NotebookContentArchiveError` distinguish size limit, unsupported version, and malformed data.

## Handwriting stroke persistence and recognition provider

`NotebookStrokePoint`, `NotebookStroke`, and `NotebookHandwritingSample` represent raw coordinates, timestamps, optional normalized pressure, stroke order, sample identity, and coordinate-space name. Constructors validate finite values, timestamp order, unique stroke identities, and non-empty strokes. `NotebookHandwritingArchive.encode/decode` stores raw strokes independently in version-1 JSON with a 32 MiB cap; recognition output never overwrites the source sample.

`NotebookHandwritingRecognitionProvider` reports `capability`, asynchronously recognizes a `NotebookRecognitionRequest`, exposes `events(for requestID:)` as an `AsyncStream<NotebookRecognitionEvent>`, and supports `cancel(requestID:)`. Use the request's `id` with both methods to observe or cancel that request. `cancel` is async and returns `Void`; the provider reports its resulting state through recognition results/events, and an implementation must document its cancellation cooperation and terminal-event behavior. The included unavailable provider has no work to cancel and emits one terminal unavailable event. States include queued, running progress, completed candidates, unavailable, failed, and cancelled. A `NotebookRecognitionCandidate` contains expression source text, optional 0...1 confidence, metadata, and an optional structural `Formula` value for a provider that can emit the existing notation model. It is only a candidate. After an explicit user action, the frontend constructs `NotebookRecognitionConfirmation(candidateID:confirmedAt:)`; `NotebookConfirmedExpressionSource(candidate:confirmation:)` verifies that the confirmation names that exact candidate before exposing its source text and optional Formula value. When present, pass the confirmed Formula directly to `Formula.interpret(as:in:)` with the current `SymbolScope`; Formula owns interpretation to a typed `Expr` or diagnostic. This path does not parse `expressionSource` into Formula, and the API does not claim the source text and structure have matching semantics. The confirmation/source pair is an ephemeral non-Codable handoff, not a UI or proof of a human gesture; the API requires caller code to construct it only after the user action. Notebook does not parse or commit candidate math.

`NotebookUnavailableRecognitionProvider` explicitly reports and returns unavailable because no model is installed. It fabricates no candidate. No recognition model is downloaded, trained, or substituted.

```swift
let sample = try NotebookHandwritingSample(strokes: strokes, coordinateSpace: "page")
let rawStrokeArchive = try NotebookHandwritingArchive.encode(sample)
let request = NotebookRecognitionRequest(sample: sample, languageHint: "zh-Hans")
let updates = provider.events(for: request.id)
let state = await provider.recognize(request) // may be .unavailable / .failed
if shouldCancelRecognition { await provider.cancel(requestID: request.id) }
for await event in updates { /* filter by requestID and update operation state */ }
```

For a provider that returns a structural Formula candidate, retain the confirmation boundary before interpretation:

```swift
let candidate = try NotebookRecognitionCandidate(
    expressionSource: "1 + 2",
    formula: Formula(content: [.number("1"), .typedOperation(.add), .number("2")])
)
let confirmed = try NotebookConfirmedExpressionSource(
    candidate: candidate,
    confirmation: NotebookRecognitionConfirmation(candidateID: candidate.id)
)
if let formula = confirmed.formula {
    let outcome = formula.interpret(as: .expression, in: symbolScope)
    // Handle .expression(result) or .failure(diagnostic); commit remains host-owned.
}
```

Implementation: `Sources/Notebook/NotebookHandwriting.swift`. Automated coverage verifies valid raw stroke roundtrip, unavailable result with original strokes intact, one matching terminal `.unavailable` event and cancellation on the no-work provider, constructor rejection for non-finite points and out-of-range confidence, and matching/mismatched candidate confirmation. No real provider exists, so queued/running/completed/failure event sequences and cancellation of active recognition remain unverified.

## Ownership and integration boundaries

Notebook owns workspace/page/module-instance/dependency metadata and handwriting input samples. Calculator modules own their math and module-specific object state. Document owns committed revisions and undo/redo. The host resolves Document entities/resources, constructs the operation-local catalog, commits complete workspace/domain candidates atomically, performs durable file I/O, and coordinates provider lifetimes. Formula/Expr remains the parser/semantic route after an explicitly user-confirmed candidate. Layout fields are future UI-readable configuration; no layout engine exists.

Audio UI calls AudioCreation for timbre/score/Fourier/render values and AudioPlayback for device state. A Notebook module instance can retain an Audio module type/configuration and references. The App host provides specialized, tested Audio-library and Plane-function persistence coordinators; Data/Space integrations and cross-domain transactions remain future host work. This package does not run calculator computations.

## App host media resource store

The UI host receives a `NotebookMediaResourceProvider` capability from its composition; the App-owned `NotebookMediaFileStore` is one implementation. The protocol exposes `maximumResourceBytes`, async `create`, `resolve`, `restore`, and `remove` operations without exposing a storage URL. `create(data:kind:)` writes a new immutable resource and returns a `NotebookMediaAsset`; put its `reference` and `kind` in `NotebookMediaResource(access: .embedded, ...)`. The App implementation uses provider `notebook.media` and UUID key/version values, never an absolute path. A private manifest records media kind, byte count, and SHA-256 digest. `resolve(_:kind:)` returns `.found(asset)`, `.missing(reference)`, `.unknown(reference)`, or `.failed(reference, diagnostic)`; missing, unreadable, wrong-kind, and integrity-mismatched data remain explicit. `restore(data:kind:for:)` fills a missing exact version only when its bytes match the preserved manifest, without changing the saved canvas reference, and rejects overwrite. The App implementation limits resources to 512 MiB; hosts can inspect the provider's declared limit. `remove(_:retainedReferences:)` removes one exact version only if the supplied complete retained-reference set excludes it. `DocumentHistory.retainedContents` exposes the live current value plus every in-memory undo and redo value; for Notebook history, build the session portion with `Set(history.retainedContents.flatMap(\.allResourceReferences))`. Union that with references from every other durable workspace, reopened history archive, and owner in the storage domain before deletion. A reloaded `DocumentHistory` intentionally starts without prior undo/redo values, so any separately persisted history must be scanned by its owner too. The provider cannot discover other owners by itself. The exact `NotebookMediaResourceError` cases are `.invalidReference`, `.resourceAlreadyExists`, `.resourceNotFound`, `.resourceStillReferenced`, `.restorationContentMismatch`, and `.resourceTooLarge`. Resolution failures carry a `NotebookMediaResourceDiagnostic`; filesystem errors also propagate from throwing operations. The protocol does not expose progress or cancellation. The App composition exposes `NotebookMediaFileStore` for embedded byte payloads and separately exposes `NotebookMediaLinkFileStore` through `backend.mediaLinkStore` for linked file/webpage references. The latter stores webpage URLs in App-owned records and file bookmarks behind temporary access leases. Permission-picking UI and media decoding/presentation remain platform host work; linked-resource acquisition itself is implemented in the App store.

```swift
let stored = try await mediaProvider.create(data: imageBytes, kind: .image)
let payload = NotebookMediaResource(
    kind: .image,
    reference: stored.reference,
    access: .embedded,
    metadata: try NotebookMediaMetadata(originalWidth: 1200, originalHeight: 800)
)
let object = NotebookCanvasObject(
    transform: try NotebookCanvasTransform(x: 40, y: 60, width: 240, height: 160),
    content: .media(payload)
)
let editedPage = try page.insertingCanvasObject(object)
let editedWorkspace = try workspace.replacingPage(editedPage)
```

Implementation: `Sources/Notebook/NotebookMediaResourceProvider.swift` defines the frontend capability; `eMathica/eMathica/NotebookMediaFileStore.swift` implements it in the App host; the live history retention accessor is `02-Packages/Document/Sources/DocumentRuntime/DocumentHistory.swift`. Automated App tests cover the concrete store and protocol-typed import/resolve, missing resolution after payload loss, same-reference restore with digest matching, different-byte restore rejection, duplicate restore rejection, retained-reference deletion protection, and foreign-provider rejection. A source-identity-checked SwiftPM harness runs `NotebookMediaFileStoreTests.embeddedMediaRoundTripsAndRejectsWrongKind` for image, PDF, audio, and video bytes, checking kind-qualified restore and deletion. Notebook/Document tests verify that references removed from the current workspace remain available through the in-memory history retention view. The tests do not exercise large resources, security-scoped files through the embedded-byte path, media decoding, or a complete project-wide retention index.

## Linked files and webpage access

`NotebookMediaLinkSource(kind:url:)` is a transient host input: `.webpage` requires an HTTP(S) URL with a host; image/PDF/audio/video links require a file URL. Its `kind` and `url` fields are not persisted. The host calls `NotebookMediaLinkProvider.createLink(for:)` and stores only its returned opaque `NotebookResourceReference` in `NotebookMediaResource(access: .linked, ...)`. The selected URL itself must not enter the Notebook archive. On reopen, call `acquire(_:kind:)`; handle `.granted(lease)`, `.permissionRequired`, `.missing`, `.unknown`, and `.failed` distinctly. `NotebookMediaLinkFileStore` stores webpage URL records in App-owned storage and file links as Foundation bookmarks, refreshing stale bookmark data on resolution; granted file leases start and stop security-scoped access when the OS grants it. `renewAccess(for:kind:)` repeats resolution and can refresh stale bookmarks. If access still requires user selection, the host must reselect the source, create a new opaque link, replace the canvas reference, and commit before removing the prior link. Release every granted lease with `release(_:)` after its presentation or processing lifetime. A `NotebookMediaAccessLease` contains `id`, `reference`, `kind`, and a temporary `url` which may contain a local absolute path and is deliberately not `Codable`. `remove(_:retainedReferences:)` refuses deletion while any workspace/history owner retains the reference or while a lease remains active. The App host exposes this store as `backend.mediaLinkStore`; its focused harness tests webpage archive isolation and retained deletion, successful file bookmark leases for image/PDF/audio/video (including wrong-kind rejection and lease-protected removal), and missing-source rejection before a manifest is written. It runs via `03-Validation/scripts/test_notebook_media_link_store.sh`, which verifies source/test copies and executes them with SwiftPM against Notebook. This backend has no permission picker or media presentation. `NotebookMediaLinkProviderError` distinguishes `.invalidReference`, `.invalidSource`, `.resourceNotFound`, `.resourceStillReferenced`, `.resourceInUse`, `.unsupportedKind`, and `.sourceUnavailable`. Package fixture tests separately cover HTTP/file source validation and the permission-required/renewed provider contract.

## Legacy MathAnalysisAI findings applied

A read-only source audit of the recovered MathAnalysisAI checkout found several transferable data/workflow patterns: stable block identities in nested documents, schema and component-payload validation, bounded structured edits, revision-checked saves/undo, personal copies isolated from published course releases, and human-reviewed AI suggestions before course publication. The current workspace model carries those ideas as stable Notebook/page/module/dependency IDs, validated bounded configuration, immutable edit candidates, revision-qualified Document history, explicit shared-reference versus adapter-produced independent copies, and candidate confirmation before Formula/Expr handoff. The legacy service's complete rich-text block editor, server release pipeline, and application-specific rendering are not dependencies of this API. Source locations inspected include the recovered `UserNotebook`, `NotebookRelease`, `NotebookDocumentValidator`, `UserNotebookPersistenceService`, `NotebookToolService`, their focused tests, and course `.notebook.json` examples; no legacy code was copied. This is source audit evidence only: the recovered checkout's Git object database was incomplete and its tests were not run.

## Known gaps

- No general multi-domain Document transaction or create-domain-object-plus-workspace-instance adapter is included. The App host's tested coordinator covers only immutable Audio library version updates referenced by one Notebook snapshot.
- No host-independent resource resolver, adapter-to-hub event bridge or concrete consumer dispatcher, handwriting file-store adapter, or fsync-qualified workspace publication adapter is included. The App media store resolves only its embedded byte resources; workspace mutations use a sidecar advisory lock across independent adapter instances on the same local path, but clients that bypass the adapter are not coordinated.
- No general text/comment content node, generalized migration framework beyond workspace archive version 1 to 2, persistent operation-log service, AI editing agent, expression confirmation UI, or recognition model/provider implementation is included. `NotebookContentArchive` and `NotebookHandwritingArchive` still reject unsupported versions rather than migrating them. `NotebookWorkspaceChangeRecord` supplies the structured transition value; the host must append and retain records with its persistence policy.
- Layout is metadata only. There is no visual arrangement, renderer, Notebook UI, or interactive control implementation.
- Legacy MathAnalysisAI is a different .NET server/editor/storage architecture. Its recovered source was audited for transferable data/workflow patterns only; no code was copied and no legacy tests were run.

## Supporting public types

- Dependency records: `NotebookDataSource` identifies a module instance, Document object reference, or resource; `NotebookDependencyUpdatePolicy` is `.followSource` or `.pinSourceRevision(sourceRevision:)`; `NotebookDataDependency` binds source, consumer, semantic role, and policy; `NotebookDependencyRemovalPolicy` is `.rejectIfReferenced` or `.removeIncidentDependencies`; `NotebookWorkspaceEdit` returns the changed workspace and removed edge IDs.
- Change routing: `NotebookDependencySourceIdentity` identifies a module, Document entity, or unpinned provider/key; `NotebookDependencyRouterError.emptySourceRevision` rejects empty source revisions. `NotebookDependencyHubEvent` carries `.sourceChanged`, `.workspaceChanged`, or `.resyncRequired`; `NotebookDependencySubscription` exposes its ID, consumer ID, and bounded updates stream. `NotebookDependencyEventHubError` reports invalid capacity or a changed Notebook identity.
- Module catalog: `NotebookModuleCapability` lists create, restore, shared/independent copy, dependencies, state events, and on-demand release. `NotebookObjectResolution` distinguishes resolved role, missing, role mismatch, and unknown; `NotebookResourceResolution` distinguishes resolved, missing, and unknown. Their `NotebookResolvedObjectReference` and `NotebookResolvedResourceReference` wrappers pair each outcome with its requested reference. `NotebookIndependentCopyCandidate` returns the adapter-produced instance and object/resource identity maps.
- Formula content: `NotebookBlockID`, `FormulaBlock`, `NotebookBlock`, `NotebookContent`, `NotebookFormulaUpdate`, and the `NotebookSnapshot` alias are defined in the Formula block section above. `NotebookContentError` distinguishes duplicate/missing block IDs, stale Formula basis, and an invalid Formula edit result.
- Recognition: `NotebookRecognitionCapability` is `.available(providerID:modelVersion:supportedLanguages:)` or `.unavailable(reason:)`; `NotebookRecognitionTaskState` is queued, running, completed candidates, unavailable, failed, or cancelled. `NotebookRecognitionCandidate` may carry a structural Formula value alongside source text; `NotebookConfirmedExpressionSource` exposes it only after matching confirmation. `NotebookHandwritingError` covers invalid stroke/request/confirmation and candidate mismatch; `NotebookHandwritingArchiveError` covers size, version, and malformed-archive failures.

### Public value fields

- `NotebookModuleDescriptor` exposes `typeID`, `displayName`, `currentVersion`, `supportedModuleVersions`, `currentConfigurationSchemaVersion`, `supportedConfigurationSchemaVersions`, and `capabilities`; the current versions must be members of their supported sets.
- `NotebookModuleInstance.moduleVersion` identifies the serialized module contract version; `objectReferences` is the instance's ordered set of Document entity references. `NotebookPage.moduleInstanceIDs` is that page's ordered placement list. `NotebookDataDependency.updatePolicy` distinguishes follow-source notifications from a pinned revision token.
- `NotebookWorkspaceEdit.removedDependencyIDs` lists edges removed by a structural edit. `NotebookWorkspaceChangeSet` exposes `workspaceID`, `titleChanged`, `insertedPageIDs`, `removedPageIDs`, `updatedPageIDs`, `insertedModuleInstanceIDs`, `removedModuleInstanceIDs`, `movedModuleInstanceIDs`, `updatedModuleInstanceIDs`, `insertedDependencyIDs`, `removedDependencyIDs`, `updatedDependencyIDs`, and `isEmpty`; these arrays retain deterministic before/candidate order as described above.
- `NotebookWorkspaceChangeRecord` exposes `id`, `documentID`, `workspaceID`, `baseRevision`, `revision`, `recordedAt`, `cause`, and `changes`; it binds one post-commit stable-ID diff to its containing identities and revision transition.
- `NotebookIndependentCopyCandidate.objectReferenceMap` and `resourceReferenceMap` map every source identity to its fresh independent-copy identity. They are validated by the catalog before the candidate is returned.
- `NotebookRecognitionCandidate.expressionSource` is unparsed candidate notation and `.formula` is optional provider-supplied Formula structure. `NotebookConfirmedExpressionSource.expressionSource` and `.formula` expose the same candidate outputs only after candidate-ID confirmation.
- Public bounds and schema constants are `NotebookModuleConfiguration.maximumPayloadBytes` (1 MiB), `NotebookWorkspace.maximumPages` (10,000), `maximumModuleInstances` (100,000), `maximumDependencies` (500,000), `NotebookHandwritingSample.maximumStrokes` (100,000), `NotebookWorkspaceArchive.currentVersion` (2), `NotebookWorkspaceArchive.maximumArchiveBytes` (64 MiB), `NotebookContentArchive.currentVersion` (1), and `NotebookHandwritingArchive.currentVersion` (1); workspace/content archives cap at 64 MiB and handwriting archives at 32 MiB. Workspace and handwriting decoders throw their typed `resourceLimitExceeded` error before decoding archives larger than their respective limits.

### Additional public enum cases

These exact cases complement the typed error and state summaries above:

- `NotebookWorkspaceError`: `.emptyWorkspaceTitle`, `.emptyPageTitle(NotebookPageID)`, `.duplicatePageIdentity(NotebookPageID)`, `.duplicateModuleIdentity(NotebookModuleInstanceID)`, `.duplicateDependencyIdentity(NotebookDependencyID)`, `.dependencyNotFound(NotebookDependencyID)`, `.duplicatePageModule(NotebookPageID)`, `.duplicateDependencyEdge`, `.pageNotFound(NotebookPageID)`, `.pageNotEmpty(NotebookPageID)`, `.moduleAlreadyPlaced(NotebookModuleInstanceID)`, `.modulePlacementMissing(NotebookModuleInstanceID)`, `.invalidPageIndex(Int)`, `.invalidModuleIndex(Int)`, `.invalidModuleOrder(NotebookPageID)`, `.selfDependency(NotebookModuleInstanceID)`, `.missingDependencyEndpoint(NotebookModuleInstanceID)`, `.invalidDependencyRole`, `.invalidSnapshotRevision`, `.workspaceLimitExceeded`, `.changeSetAcrossDifferentWorkspaces`, `.changeRecordAcrossDocuments`, `.changeRecordAcrossWorkspaces`, `.changeRecordDidNotAdvanceRevision`, `.invalidChangeRecordDate`, `.invalidChangeRecord`, `.moduleHasDependencies(NotebookModuleInstanceID, [NotebookDependencyID])`, and `.independentCopyRequiresModuleProvider(NotebookModuleTypeID)`.
- `NotebookContentError`: `.duplicateBlockIdentity(NotebookBlockID)`, `.staleFormulaBasis`, `.invalidFormulaEditResult`.
- `NotebookModuleCatalogError`: `.invalidDescriptor(NotebookModuleTypeID)`, `.duplicateModuleType(NotebookModuleTypeID)`, `.moduleTypeMismatch(expected: NotebookModuleTypeID, actual: NotebookModuleTypeID)`, `.independentCopyUnsupported(NotebookModuleTypeID)`, `.sharedReferenceCopyUnsupported(NotebookModuleTypeID)`, `.invalidIndependentCopy`, `.invalidSharedReferenceCopy`, and `.invalidCreatedInstance(NotebookModuleTypeID)`.
- `NotebookModuleUnavailableReason`: `.providerDisabled`, `.unsupportedModuleVersion(String)`, `.unsupportedConfigurationVersion(Int)`, `.requiredObjectMissing(EntityID)`, `.requiredObjectRoleMismatch(EntityID, actualRole: String)`, `.requiredObjectResolutionUnknown(EntityID)`, `.requiredObjectValueUnavailable(EntityID)`, `.resolutionSetMismatch`, `.requiredResourceMissing(NotebookResourceReference)`, `.requiredResourceResolutionUnknown(NotebookResourceReference)`, and `.resourceResolutionSetMismatch`. `.requiredObjectValueUnavailable` distinguishes a metadata-resolved identity whose owner cannot supply its typed domain value. `NotebookObjectResolution.roleMismatch(actualRole:)` retains the resolver's actual role.
- Archive errors `NotebookWorkspaceArchiveError`, `NotebookContentArchiveError`, and `NotebookHandwritingArchiveError` each distinguish `.resourceLimitExceeded`, `.unsupportedVersion(Int)`, and `.malformedArchive`.
- `NotebookWorkspaceFileStoreError`: `.destinationAlreadyExists`, `.sourceNotFound`, `.staleDocument`, `.documentIdentityMismatch`, `.staleRevision`, and `.coordinationFailed(code:)`. `NotebookDependencyEventHubError` is `.invalidBufferCapacity` or `.workspaceIdentityChanged`.
- Dependency source enums include `NotebookDataSource.documentObject(NotebookObjectReference)` and `NotebookDependencySourceIdentity.documentObject(EntityID)`; the former stores a role-bearing object reference, while the latter is the source key used for revision routing.
- `NotebookHandwritingError`: `.invalidPoint`, `.invalidStroke`, `.invalidSample`, `.invalidRequest`, `.confirmationCandidateMismatch`, and `.invalidConfirmation`.

### Canvas API symbol index

`NotebookCanvasError` also includes `.invalidTextContent` for a text replacement against a non-text object and `.textIndexOutOfBounds` for paragraph/run edit indexes.

`erasingStroke(objectID:strokeID:from:)` takes a half-open point-index range. An empty in-bounds range returns the unchanged page; an empty range outside the stroke's valid indices throws `.eraseIndexOutOfBounds`. This avoids creating a new stroke identity when no samples were erased.

`NotebookCanvasColor` exposes `red`, `green`, `blue`, and `alpha`; `NotebookCanvasTransform` exposes `rotationRadians`; `NotebookPageBackground` exposes `grid` and `plain`; `NotebookGridConfiguration` exposes `spacing`; text style exposes `fontFamily`, `pointSize`, `bold`, `italic`, and `underline`; text paragraphs expose `listKind`; mind-map content/nodes expose `nodes` and `parentID`; media metadata exposes `originalWidth`, `originalHeight`, and `mediaType`; canvas objects expose `groupID`; strokes expose their optional `groupID`. Canvas errors include `invalidGeometry`, `invalidStyle`, `invalidStroke`, `invalidShape`, `invalidFormulaContent`, `staleFormulaBasis`, `invalidFormulaEditResult`, `invalidTable`, `tableIndexOutOfBounds`, `invalidMindMap`, `mindMapNodeNotFound`, `duplicateIdentity`, `objectNotFound`, `strokeNotFound`, `invalidObjectOrder`, and `eraseIndexOutOfBounds`; workspace errors include `canvasCalculatorNotPlaced` and `pageHasCanvasObjects`. Additional editing entry points include `replacingCanvasObjects(replacements:)`, `replacingCanvasTable(objectID:with:)`, `replacingCanvasMindMap(objectID:with:)`, `replacingCanvasFormula(objectID:expectedBasis:with:)`, `transformingCanvasObjects(ids:around:scale:rotationRadians:translation:)`, `transformingCanvasGroup(_:around:scale:rotationRadians:translation:)`, `removingCanvasGroup(_:)`, `replacingStroke(objectID:with:)`, `movingStroke(objectID:strokeID:by:)`, `transformingStroke(objectID:strokeID:around:scale:rotationRadians:translation:)`, `transformingStrokes(objectID:strokeIDs:around:scale:rotationRadians:translation:)`, `transformingStrokeGroup(objectID:groupID:around:scale:rotationRadians:translation:)`, `copyingStroke(objectID:strokeID:as:)`, `removingStroke(objectID:strokeID:)`, `removingStrokeGroup(objectID:groupID:)`, `settingStrokeGroup(objectID:strokeIDs:to:)`, `copyingCanvasObject(id:as:at:)`, `groupingCanvasObjects(_:as:)`, `addingEmbeddedCalculator(_:object:to:at:)`, and `copyingEmbeddedCalculator(objectID:as:moduleCopy:)`.
The corresponding call labels include `settingBackground(background:)`, `erasingStroke(objectID:strokeID:from:)`, `erasingStroke(objectID:strokeID:centeredAt:radius:)`, and `groupingCanvasObjects(objectIDs:as:)`. The circular eraser clips a stroke against a circle in stroke-local coordinates, interpolates surviving boundary points and preserves timestamp/pressure data. First fragment keeps the original stroke ID; later fragments receive fresh IDs. Radius must be finite and positive; a miss is an immutable no-op and a fully covered stroke is removed. The host converts pointer coordinates into stroke-local coordinates and commits the returned page candidate through Document history. `NotebookCanvasStrokeStyle.brush` selects `.pen` or `.highlighter`; `NotebookCanvas.background` contains the page's `NotebookPageBackground`.
The API also exposes `copyingPage(id:as:title:at:moduleCopies:)`, `copyingCanvasGroup(_:withIDs:at:)`, `copyingAndTransformingCanvasObjects(ids:withIDs:around:scale:rotationRadians:translation:at:)`, and `removingPageAndContents(id:dependencyPolicy:)`. `NotebookWorkspaceEdit` contains `removedModuleInstanceIDs`, `removedCanvasObjectIDs`, and `unreferencedResourceCandidates`; `NotebookPageRemovalPolicy` is `.rejectIfReferenced` or `.removeIncidentDependencies`; errors include `pageHasDependencies` and `invalidPageCopyModuleMapping`.
`NotebookWorkspace.allResourceReferences` includes de-duplicated resource keys from module-owned resources, page media objects, and `.resource` dependency sources; `NotebookCanvas.resourceReferences` enumerates page media resources. Page deletion includes removed resource dependency sources in its cleanup candidates and subtracts references that remain elsewhere in the candidate workspace. These values are workspace-local evidence only; the host must union references from every durable workspace and retained history snapshot before deleting shared bytes. `NotebookCanvasError.missingCalculatorCopy` identifies an embedded calculator whose copied module ID is absent from the supplied page-copy map.

### Mixed-text formula publication (Notebook v9 candidate)

Formula paragraphs are structured notation inside an ordinary text object. The page-level `replacingCanvasTextFormula(objectID:paragraphIndex:expectedBasis:with:)` validates the live formula basis and edit mapping. The host's `NotebookWorkspaceEditingSession.commitTextFormulaEdits(_:objectID:paragraphIndex:on:basedOn:)` applies consecutive edits to one formula paragraph and atomically publishes the candidate against the exact expected document snapshot. It returns one revision and the last caret/mapping only after save; a broken edit chain or competing writer cannot publish a prefix. This is a backend command, not an inline-layout or UI entry point.

For a new formula paragraph, the host command `insertTextFormula(_:objectID:at:on:basedOn:)` takes a zero-based paragraph boundary (including the end) from the expected document revision. It snapshots the Formula into an independent runtime identity and publishes the insertion as one undoable revision within the original text object. It does not place a formula inside a text run.

`removeTextFormula(objectID:paragraphIndex:expectedFormulaBasis:on:basedOn:)` removes only the matching Formula paragraph. It rejects text paragraphs and mismatched Formula identity even at a valid index. The containing object, position and other paragraphs are preserved even if no paragraphs remain.

The paragraph decoder also accepts legacy text paragraphs without a `formula` key. A formula paragraph cannot carry text runs or a list marker; such a payload is rejected at the paragraph boundary, including standalone decoding.

### Notebook CSV file import (isolated App candidate)

`NotebookTableContent(rows:sourceName:)` optionally stores a display-only origin label, not a path or a file lease. Older tables without it decode unchanged; cell/row/column edits and object copies retain the label. Notebook's existing canvas import picker converts a local UTF-8 CSV into a new table object. The first record is the header and all field values are literal text, including expression-looking values and leading zeros. Edits in the table use Notebook's workspace history and never write back to the imported file.
