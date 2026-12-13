# Notebook UI Integration Guide

This guide describes how a future host/UI can use the current Notebook backend
and identifies its remaining host and platform integration gaps.
It does not prescribe screen layout, gestures, materials, or view types.

## Capability status

| Capability | Current state |
|---|---|
| Multiple pages, titles, ordering, module placement | Implemented as immutable `NotebookWorkspace` values |
| Committed save, reload, undo, redo | Implemented through `DocumentHistory` and the workspace snapshot file store; App has specialized Audio and Plane resource coordinators |
| Formula authoring value and Formula edits | Implemented for formula blocks and page canvas objects |
| Handwriting strokes and recognition provider boundary | Page canvas stores styled/grouped strokes, point-range and circular local-coordinate erase; no recognition model |
| Plane embedded calculator adapter | App backend adapter restores viewport and immutable versioned Plane function resources by default; an injected Document resolver is also supported; rendering remains host/UI work |
| Audio embedded calculator adapter | Implemented in the App host; resource loading and Audio-specific revision publication are tested |
| General positioned canvas objects, transforms, text, shapes, tables, mind maps | Implemented as device-independent values and immutable candidates; multi-selection has a shared pivot scale/rotate/translate operation |
| Embedded and linked media resource access | App host stores embedded bytes and webpage URL records; linked files use Foundation bookmarks and temporary security-scoped leases. Permission-picking UI and media presentation remain host work |
| Group transforms/removal and batch stroke transform | Implemented as explicit-ID immutable candidates; UI still supplies selection/member IDs |
| Frame hit candidates, automatic selection and screen/view-space eraser mapping | Frame containment candidates implemented; selection ranking, content-specific hit testing and screen-to-local gesture mapping remain host/UI work |
| UI, gestures, rendering and platform resource presentation | Deliberately left to the future UI/platform host |

## Common session pattern (implemented subset)

1. Load a `NotebookWorkspaceSnapshot` with `try await workspaceStore.load(at: workspaceURL)`.
2. Use `snapshot.content.pages` and `snapshot.content.moduleInstances` to enumerate
   pages and embedded module metadata. These are immutable values.
3. Build edits with `addingPage`, `renamingPage`, `movingPage`,
   `addingModuleInstance`, `movingModuleInstance`, `replacingModuleInstance`, or
   the corresponding removal/reorder operations. Each returns a candidate; it
   does not commit it.
4. Commit through the host-owned `DocumentHistory<NotebookWorkspace>` using the
   current revision. For file-backed Audio library updates, use
   `AudioNotebookPersistenceCoordinator` supplied by the App composition.
5. Publish the exact committed snapshot through
   `NotebookWorkspaceFileStore.save(_:at:condition:)`. Use
   `.replaceExact(expectedSnapshot:)` when the full captured basis must match.
6. Treat conflicts and adapter outcomes as typed results. Do not update visible
   committed state from an uncommitted candidate.

## User taps a canvas location

Convert the UI point into page coordinates using the host viewport transform,
then request frame candidates:

```swift
let candidates = try page.canvas.objects(containingPagePoint: pointInPageCoordinates)
```

The query inverse-transforms through each rotated object frame and returns
matches in stored canvas order. It is a broad frame query, not a test against
ink paths, shape paths, glyphs, transparent media, or calculator controls. The
UI chooses overlap ranking, exact content hit behavior, selection membership,
and gesture handling. Invalid arithmetic returns
`NotebookCanvasError.invalidGeometry`.

The Notebook package does not currently provide one generic session actor that
combines all of those calls into a transaction.

## User creates a page

- Read `workspace.pages` and select an insertion index in host state.
- Construct `NotebookPage(title:)`, then call `workspace.addingPage(_:at:)`.
- Commit the returned workspace through the Document history and save the
  resulting snapshot. Handle `NotebookWorkspaceError` for duplicate IDs,
  invalid positions, and configured limits.
- To rename or reorder, call `renamingPage(id:to:)` or `movingPage(id:to:)`,
  then commit the candidate in the same way.

Implemented: page values, stable IDs, ordering, rename, archive and snapshot
storage. To duplicate a page, ask the catalog for an adapter-approved shared
reference copy for every placed module, then pass that complete ID-to-instance
map to `workspace.copyingPage(id:moduleCopies:)`. Canvas object, ink, mind-map,
group, and embedded module IDs are remapped; external media/domain resources
remain shared. Independent resource copies need the owning adapter's copy and
host publication flow. To delete page contents, call
`removingPageAndContents(id:dependencyPolicy:)`; the default rejects incident
dependency edges, while `.removeIncidentDependencies` returns their IDs.
Removed module/object IDs and resource references that become unreferenced
are returned as cleanup candidates. The host must release adapters and decide
resource deletion after successful Document commit; the value package deletes
no external bytes.

## User moves an embedded calculator to another page

Call `workspace.movingModuleInstance(id:to:at:)` with the module instance ID,
destination page ID and destination module-order index. For a cross-page move,
the returned candidate removes every canvas window referencing that instance
from the source page and inserts those same window values on the destination
page. Window IDs, transforms, z-index and group IDs stay intact; module identity,
configuration, references and dependencies also stay intact. Same-page module
reordering leaves windows in place. Commit the returned workspace once through
Document history and persist that snapshot. Invalid page/index or placement
state throws a `NotebookWorkspaceError` and publishes no partial move.

## User removes an embedded calculator

Call `workspace.removingModuleInstance(id:dependencyPolicy:)`. The default
`.rejectIfReferenced` policy returns `.moduleHasDependencies` if the instance is
connected to dependency edges. If the user confirms removal of those links, use
`.removeIncidentDependencies`; the returned `NotebookWorkspaceEdit` contains a
candidate with the module, all its canvas windows and the incident edges
removed. It reports `removedModuleInstanceIDs`, `removedCanvasObjectIDs`, and
`removedDependencyIDs` for host cleanup. Commit that candidate through
Document history first. Then release the adapter session and consider
`unreferencedResourceCandidates` for storage cleanup only after checking all
durable Notebook workspaces and retained history snapshots; shared resources
must remain available while any owner still references them.

## User writes on the page

Create an empty `.handwriting` object when the page needs its first stroke.
For each gesture, initialize `NotebookStrokeCapture` with the first validated
`NotebookStrokePoint`, style, order and optional group ID; append later points
in timestamp order. `capture.stroke()` returns the current immutable
`NotebookStyledStroke` snapshot, retaining pressure, style and a stable stroke
ID across the gesture. After the gesture, call
`page.appendingStroke(objectID:stroke:)`, then
`workspace.replacingPage(pageCandidate)`; commit the workspace through Document
history and save its snapshot. Duplicate stroke IDs and decreasing timestamps
fail explicitly. The host still owns point capture and conversion into stroke
local coordinates. Raw strokes retain timestamps and optional normalized
pressure. The independent
`NotebookHandwritingSample` / recognition-provider path remains available for
recognition requests; it does not replace the page canvas object.

The value API validates finite points, monotone timestamps, pressure in 0...1,
unique stroke identities and valid style values. The immutable canvas candidate
is the undo basis. The host still supplies view-to-object coordinate
conversion, selection and rendering.

## User erases part of a stroke

For a point-index selection, call
`page.erasingStroke(objectID:strokeID:from:)` with a half-open range. An empty
in-bounds range is an immutable no-op. For a nonempty range, the candidate
retains the old stroke ID on its leading segment when present and assigns a new
ID to a trailing segment. Commit it through Document history;
undo restores the original stroke from the prior snapshot. Invalid indices or
unknown objects fail explicitly.

For a circular eraser in stroke-local coordinates, call
`page.erasingStroke(objectID:strokeID:centeredAt:radius:)`, supplying the
eraser center and a finite positive radius in the stroke's coordinate units.
The backend clips each line segment against the circle and interpolates the
surviving boundary points, including timestamp and pressure values. The first
surviving fragment keeps the original stroke ID; subsequent fragments receive
fresh IDs and consecutive order values while preserving style and group. A
stroke fully covered by the circle is removed, and a circle that misses the
stroke returns the unchanged page. Invalid radii and unknown objects fail
explicitly. The host still maps pointer/view coordinates into stroke-local
coordinates and commits the immutable page candidate through Document
history; that prior snapshot is the undo record.

## User edits individual strokes

Strokes are addressed by the containing canvas object's ID and the stable
stroke ID. `movingStroke` adds a local-coordinate delta;
`transformingStroke` applies scale/rotation around an object-local pivot and
then translation. `copyingStroke` inserts a fresh-ID, ungrouped copy at the
next order value. `removingStroke` deletes one stroke, and
`settingStrokeGroup(objectID:strokeIDs:to:)` applies or clears a shared group
ID. `replacingStroke(objectID:with:)` supports an authored style/point/order
replacement while requiring the old stable stroke ID. Each call returns a new
page value; chain the desired changes, place the final page with
`workspace.replacingPage`, then commit through Document history for undo/redo.
Unknown stroke IDs produce `.strokeNotFound`; malformed point/style values
produce `NotebookCanvasError` or `NotebookHandwritingError` during construction.
For a selected set in one handwriting object, use
`transformingStrokes(objectID:strokeIDs:around:scale:rotationRadians:translation:)`;
for all strokes with one handwriting group ID, use
`transformingStrokeGroup(objectID:groupID:around:scale:rotationRadians:translation:)`
or `removingStrokeGroup(objectID:groupID:)`. These are immutable candidates.
The UI still determines the selected IDs; group metadata does not perform
hit testing or automatically select members.

## User duplicates a selected set of canvas objects

After selection, allocate one new UUID per selected canvas object and pass the
complete map to `page.copyingCanvasObjects(ids:withIDs:at:)`. The backend copies
in source page order and inserts the whole set as one page candidate. It
remaps canvas object/group IDs and nested handwriting/mind-map identities;
media and embedded calculator references remain shared. The operation does
not create another calculator module instance. Commit the new page through
`workspace.replacingPage` and Document history. Missing or reused IDs fail with
`.invalidCanvasObjectCopyMapping`; an invalid insertion index fails with
`.invalidObjectOrder`. The original page value remains the undo basis.

To duplicate and transform a selection in one undoable page candidate, call
`copyingAndTransformingCanvasObjects(ids:withIDs:around:scale:rotationRadians:translation:at:)`
with the complete new-ID map, desired page-space pivot, scale, rotation,
translation and optional insertion index. It leaves the originals unchanged
and applies the transform only to the copied objects. Invalid geometry rejects
the whole candidate, so no partially copied value escapes.

```swift
let copiedPage = try page.copyingAndTransformingCanvasObjects(
    ids: selectedObjectIDs,
    withIDs: freshIDBySelectedID,
    around: selectionPivotInPageCoordinates,
    scale: 1.2,
    rotationRadians: .pi / 18,
    translation: try NotebookCanvasPoint(x: 12, y: -6),
    at: insertionIndex
)
let candidateWorkspace = try workspace.replacingPage(copiedPage)
```

Commit `candidateWorkspace` through the host's Document history and save path;
undo restores the prior immutable workspace snapshot.

## User duplicates a canvas group

Read the selected canvas group's member IDs with
`page.canvas.objectIDs(inGroup:)`, allocate a fresh ID for each, and pass the
complete map to `page.copyingCanvasGroup(_:withIDs:at:)`:

```swift
let memberIDs = page.canvas.objectIDs(inGroup: groupID)
let freshIDs = Dictionary(uniqueKeysWithValues: memberIDs.map { ($0, UUID()) })
let candidatePage = try page.copyingCanvasGroup(groupID, withIDs: freshIDs, at: insertionIndex)
let candidateWorkspace = try workspace.replacingPage(candidatePage)
```

The copy stays grouped under a new group ID; source objects and unrelated page
objects remain unchanged. Missing groups, incomplete identity maps, and invalid
insertion indexes return `NotebookCanvasError`. Commit the containing workspace
through Document history so the entire group copy is one undoable edit. Embedded
calculator references remain shared; this operation does not copy their module
instances.

## User transforms a multi-object selection

After the UI has selected a set of object IDs and computed a page-space pivot,
call:

```swift
let candidatePage = try page.transformingCanvasObjects(
    ids: selectedObjectIDs,
    around: pivotInPageCoordinates,
    scale: 1.25,
    rotationRadians: .pi / 12,
    translation: try NotebookCanvasPoint(x: 8, y: -4)
)
let candidateWorkspace = try workspace.replacingPage(candidatePage)
```

This changes the selected objects' origins and local bases together while
preserving IDs, payloads, z-order and group IDs. The host commits the workspace
candidate through Document history and saves the resulting snapshot; undo uses
the previous snapshot. Empty/unknown selections and invalid geometry fail with
`NotebookCanvasError`. Notebook does not perform hit testing or choose the
selection set. For an existing canvas group ID, use
`transformingCanvasGroup(_:around:scale:rotationRadians:translation:)` or
`removingCanvasGroup(_:)`; both operate on the group as one candidate. Group
membership does not automatically expand a UI selection. Canvas-object groups
and handwriting stroke groups have separate operations.

## User writes and edits text

Construct `NotebookTextContent` from ordered `NotebookTextParagraph` values;
paragraphs contain `NotebookTextRun` strings with optional `NotebookTextStyle`
and optional ordered/unordered list semantics. Edit the nested values immutably
with `replacingRun`, `insertingRun`, `removingRun`, and the corresponding
paragraph methods. Index errors return
`NotebookCanvasError.textIndexOutOfBounds`. Install the candidate on the same
canvas object with `object.replacingText(editedText)`; this preserves object
identity, transform, z-index, and group. Place it in a page using
`page.replacingCanvasObject`, then update and commit the workspace through
Document history. A wrong content kind returns `.invalidTextContent`.

The backend stores structured text and styles; it does not provide text layout,
selection ranges, caret state, or a platform editing session. Inline Formula
mixing within text runs is not implemented.

## User creates a basic shape

Create `NotebookShapeContent` with kind-specific local geometry: line and
arrow use two distinct endpoints; polyline uses at least two points with at
least one nonzero segment; triangle uses exactly three non-collinear vertices;
rectangle and ellipse use opposite bounding-box corners; circle uses center and
circumference point. Supply the shared stroke
style and optional fill, wrap the shape in a positioned canvas object, then
insert or replace it on the page and commit through Document history. Empty,
degenerate or wrong-sized point sets fail with
`NotebookCanvasError.invalidShape`. The UI owns drawing gestures, view-space
conversion and visual rendering.

## User inserts a mathematical formula

- Create a `Formula` using the existing Formula notation APIs and place it in a
  `.formula` `NotebookCanvasObject` with a page transform. Insert it through
  `page.insertingCanvasObject`. To edit, capture the current Formula basis,
  apply a Formula edit to get `FormulaEditResult`, then call
  `page.replacingCanvasFormula(objectID:expectedBasis:with:)`. Handle stale
  basis/type errors and use the returned caret/mapping with the Formula editor;
  commit the returned page candidate through Document history. Object ID,
  transform, z-index and group are preserved.
- The App editing session exposes `insertFormulaBlock(_:on:transform:zIndex:basedOn:)`
  and `commitFormulaEdit(_:objectID:on:basedOn:)` for canvas formulas. They
  publish one revision through the existing file-backed history, then return
  the placed object ID or validated caret/mapping. Pass the captured document
  basis as well as the Formula-produced edit; failure leaves history untouched.
- An editor that accumulates several edits before saving can pass their ordered
  Formula-produced results to `commitFormulaEdits(_:objectID:on:basedOn:)`.
  It verifies the full chain, then publishes it under one revision and undo step.
  An empty or broken chain cannot publish partial edits. The receipt's mapping
  belongs to the last edit only; use its caret to restore the final selection.
- For formula block editing, `NotebookContent.formulaBlock(id:)` reads the
  block and `replacingFormula(blockID:expectedBasis:with:)` applies a
  Formula-produced `FormulaEditResult` while checking the captured
  `FormulaBasis`.
- Commit page canvas changes through `workspace.replacingPage` and Document
  history; workspace archive round trips the Formula notation. `NotebookContent`
  blocks use their own content archive and remain a separate structure.
- To paste a formula snapshot from another workspace or calculator, use
  `Formula(content: source.content)` for a new Formula basis and a new canvas object ID.
  On macOS, Plane's `PlaneWorkspaceModel.copySelectedCommittedFormula()` supplies
  the confirmed notation of the selected explicit row without committing its draft.
  Pass a non-nil copy into `insertFormulaBlock`; parametric and polar rows are not
  represented by a single formula in this bridge. No row selection or draft is changed.
  This copies notation without linking to the source; it does not copy a rendered image or parse LaTeX.
- The archive persists notation but not the runtime Formula basis. A no-op reload of
  unchanged storage preserves the live editor basis and undo history; a same-revision
  external change of persisted notation still conflicts with an exact save.
- For recognized handwriting, only hand a candidate Formula to the existing
  Formula interpretation route after constructing a matching
  `NotebookRecognitionConfirmation`; Notebook does not parse source strings.

Implemented: Formula-owned notation and edit semantics, plus a Formula canvas
object with page transform and persistence. Canvas Formula edits validate the
captured basis and return Formula's caret/mapping while preserving object
identity and spatial state. Mixed text/formula
paragraphs and a platform rich-text editing lifecycle remain unimplemented.

## User edits a table or mind map

- For a table, create a valid `NotebookTableContent`, then apply
  `insertingRow`, `removingRow`, `insertingColumn`, `removingColumn`, or
  `replacingCell`. Handle invalid index and shape errors; a table always keeps
  at least one row and column. Pass the edited value to
  `page.replacingCanvasTable(objectID:with:)`.
- For a mind map, use `insertingNode`, `replacingNode`, or `movingNode` to
  produce a candidate. `removingSubtree(id:)` removes the selected node and its
  descendants together. Invalid parent/cycle edits are rejected. Install it
  with `page.replacingCanvasMindMap(objectID:with:)`.
- Both page methods preserve the canvas object identity and spatial metadata.
  Commit the returned page through `workspace.replacingPage` and Document
  history; previous immutable snapshots are the undo basis.

Implemented: structured table cell/row/column edits and mind-map node edits,
with rectangularity and graph integrity checked on construction, edit, and
decode. Automatic mind-map layout and Data-style cell computation are not
implemented.

## User inserts or recovers media

Ask the App host to inject a `NotebookMediaResourceProvider` capability. Use
`mediaProvider.create(data:kind:)` to persist imported bytes. Put its
stable reference in `NotebookMediaResource(access: .embedded, ...)`, wrap that
payload in a positioned `NotebookCanvasObject`, then call
`page.insertingCanvasObject`, `workspace.replacingPage`, commit through Document
history, and save the workspace snapshot. On restore, call
`mediaProvider.resolve(reference, kind:)`; handle `.missing`, `.unknown`, and
`.failed` explicitly. If a user reselects a missing file,
`restore(data:kind:for:)` writes it under the same reference. `remove` requires a
complete retained-reference set covering every durable workspace and history
owner; a page's local cleanup candidates alone cannot authorize deletion. For
the current in-memory Document session, include
`Set(history.retainedContents.flatMap { $0.allResourceReferences })`; this
covers current, undo, and redo workspace values. Add references from every
other durable workspace and any separately persisted history before deleting.
The App's `NotebookMediaFileStore` implements the embedded-byte contract, and
`NotebookMediaLinkFileStore` implements the linked-resource contract; a view
package receives both capabilities from its composition owner. Media decoding
and presentation remain host/platform work.

For a linked file or webpage, construct `NotebookMediaLinkSource(kind:url:)`
from the transient platform selection and pass it to the injected
`NotebookMediaLinkProvider.createLink(for:)`. Save only its opaque reference in
a `.linked` media payload. On reopen call `acquire(_:kind:)`; if it returns
`.permissionRequired`, let the platform host reacquire permission through
`renewAccess(for:kind:)`. Use the returned temporary lease URL only while the
lease is active, then call `release(_:)`. Do not encode or log the selected URL
or lease URL. The App provider persists file bookmarks or webpage URL records
under its own opaque key. File access is held by a temporary Foundation
security-scoped lease when the operating system grants one. If renewal still
returns `.permissionRequired`, ask the platform for a new source, create a new
link, replace the canvas payload, commit the workspace, then remove the old
reference after checking all durable workspace/history owners. `remove`
refuses while a lease is active or while the caller's retained-reference set
contains the resource. These backend tests do not exercise a real permission
picker, remote web loading, or media presentation.

## User inserts a Plane calculator window

`AudioNotebookBackendComposition.moduleCatalog` registers `plane.plot` and, by
default, owns a `PlaneNotebookFunctionFileStore`. Assign the function's stable
Document `EntityID`, choose a module instance ID, and create a
`PlaneNotebookPersistenceCoordinator` from the current committed snapshot. Then
call `insertFunctionModule(_:entityID:onPage:viewport:windowTransform:at:basedOn:)`
with Plane's accepted typed input, the target page, a device-independent Plane
viewport and the canvas object transform. The coordinator writes the immutable
function resource, module/reference/window values and exact next workspace
revision; it removes the new resource if candidate creation or snapshot save
fails. Check `result.moduleLoadResult == .loaded` before asking for the live
Plane session. For a later accepted definition edit, call
`replaceFunction(_:for:basedOn:)`; it preserves function identity, requires a
newer source revision, commits the new resource reference, and reloads Plane.
The returned `PlaneNotebookCommitResult` contains the committed snapshot and
restore outcome. `undo()`/`redo()` restore the exact resource version named by
the history snapshot; `reloadFromDisk()` reconciles an external commit and resets
session undo/redo. The injected `planeFunctionResolver` remains an alternative
when an authoritative Document entity store can resolve the saved identity.

Discover Plane through `descriptors`. For a custom lower-level workflow, encode
an initial `PlaneNotebookViewportValue` with
`planeAdapter.moduleConfiguration(viewport:)`, create an instance through
`moduleCatalog.makeInstance`, add Document objects with
`planeAdapter.addingObjectReferences(_:to:)`, and place the window plus instance
atomically in a candidate workspace using
`addingEmbeddedCalculator(_:object:to:at:)`. If publishing a function resource
directly through `planeFunctionStore.create/publish`, the host must also commit
the matching resource reference and clean an unused version after a failed
save. On reopen, call `composition.loadPlaneModule(_:)` to resolve the exact
persisted function resource and restore the module (or call `catalog.load` with
the injected resolver's complete object/resource resolution sets). The adapter
retains the resolved `PlaneFunctionDownstreamInput` in its loaded module session.
Only after the latest `catalog.load` returns `.loaded`, request
`planeAdapter.embeddedSamplingSessions(for:)`. For each loaded function session,
call `start(domain:quality:budget:using:samplingViewport:)` with the current host
sampling policy and evaluator capability. This delegates acceptance, latest-wins
sampling and result freshness to PlaneFeature’s existing
`PlaneLiveFunctionSamplingCoordinator`; the host can await
`waitUntilSettled(for:)` for an explicit result. Releasing or reloading the Plane
module stops the prior sessions. `loadedFunctionInputs(for:)` remains available for
read-only typed-value inspection. Never reuse a prior session value after the
latest load returns unavailable, failed or cancelled. The adapter emits bounded
lifecycle events and reports missing, unknown, role-mismatched, unavailable
typed values, cancelled and failed outcomes explicitly. The current default
store persists the mathematical input in an immutable Plane function resource;
the Notebook snapshot stores its exact resource version and the loaded input is
then exposed as a live module-session value. Mapping the standalone Plane
authoring host's identity to the Document `EntityID` supplied to this workflow
remains host integration work.

If the host starts another load for the same module instance before the first
resolver call finishes, the newer load supersedes the earlier one. The older
call returns `.cancelled` and cannot publish its inputs or state. Releasing the
module also invalidates pending resolver work. These latest-load-wins and
release-during-load cases are covered by deterministic Plane adapter tests.

For an attached view size, call
`planeAdapter.viewportConfiguration(for:size:)`. Use PlaneFeature's pan/zoom
operations, then convert a changed viewport back to a Notebook module
candidate with `replacingViewport(_:in:)` and commit that containing workspace.
Viewport ranges persist; logical device width/height do not. To duplicate a
page with a shared Plane source, call `catalog.prepareSharedReferenceCopy`
first, then `workspace.copyingPage` with the complete module copy map.

Verified: App-source harness tests cover catalog discovery beside Audio,
viewport save/restore at a different host size, missing metadata and resource
outcomes, typed function input retention, immutable resource versions, stale
revision rejection, cancellation, and a Plane window workspace archive/load/
shared-copy round trip followed by Plane sampling. Function interpretation,
sampling and computation remain owned by PlaneFeature. The adapter
does not provide Plane rendering, a function editing view, or a Plane-independent
domain clone. Data and Space remain unavailable.

## User inserts or edits Audio

The App composition registers `AudioNotebookModuleAdapter` and its versioned
resource store. Discover the `audio.library` descriptor, create/load through
the catalog, and use `AudioNotebookPersistenceCoordinator` for a committed
library update tied to the containing Notebook snapshot revision. A stale
revision or snapshot conflict is an explicit failure. Existing tests cover the
Audio resource adapter and this host-specific save/undo/redo route.

This is an Audio library backend integration, not a general calculator view
embedding API. No UI component or on-screen window is supplied.

## User duplicates an embedded calculator window

Ask `moduleCatalog.prepareSharedReferenceCopy(of:as:)` for a shared-reference
copy of the window's module instance, then pass that value and the source
canvas object ID to `workspace.copyingEmbeddedCalculator(objectID:as:moduleCopy:)`.
The result is one immutable candidate containing the new module instance and a
new window object on the same page. It preserves the window's transform and
z-index, assigns fresh identities, and leaves the source unchanged. It shares
the calculator's referenced data/resources and does not duplicate dependency
edges; use a module-owned independent-copy workflow when those values must be
cloned. Commit the single candidate through Document history and persist its
snapshot. A stale or invalid candidate must not be published.

## User changes an object's layer

Call `page.settingCanvasObjectZIndex(id:to:)` with the selected canvas object ID
and the target integer z-index. Higher values are higher visual layers. The
candidate preserves the object's ID, array position, transform, group and
payload; an unknown object ID throws `NotebookCanvasError.objectNotFound`. The
host chooses how equal z-index values are ordered for rendering. Replace the
page in the workspace, commit through Document history, and save the snapshot
to make the layer edit undoable and persistent.

## User resizes or transforms an embedded window or selection

An embedded calculator window is a page canvas object, so its rectangle and
rotation live in `NotebookCanvasObject.transform`. For a single object, create a
validated `NotebookCanvasTransform` with the new page-space origin, width,
height and rotation, then call `object.moving(to:)`,
`page.replacingCanvasObject`, and `workspace.replacingPage`. For a selection,
call `page.transformingCanvasObjects(ids:around:scale:rotationRadians:translation:)`
with the UI-selected IDs and pivot. This returns an immutable candidate and
preserves content, IDs, z-order and group IDs. Empty/unknown IDs and invalid or
non-finite geometry return `NotebookCanvasError` cases. Commit through Document
history and save the workspace snapshot to make the operation undoable.

The calculator's own viewport/configuration is separate from its page window
transform. For Plane, call `replacingViewport(_:in:)` and commit the containing
module instance candidate as described above. Group IDs do not automatically
select their members; the UI passes the member ID set. Hit testing, selection
gestures, visual bounds and rendering remain UI work.

For an object's rotated axis-aligned page extent, call
`object.transform.pageBounds()`. The returned `NotebookCanvasBounds` contains
finite minimum/maximum coordinates and a `contains(_:tolerance:)` primitive.
The host may use it for broad-phase selection/layout, then apply its own exact
selection and rendering policy.

## User changes page and returns

Read the target page from the current committed workspace. Module instances
remain values in the workspace and their IDs are listed by each page. To restore
the target page, call `moduleCatalog.transitionPage(from:to:in:retention:resolving:)`
with a host resolver that returns the complete object/resource outcome set for
each instance. Choose `.keepPreviousLoaded` to retain current sessions or
`.releasePreviousAfterLoadAttempt` to release the previous page after all
destination results arrive. Cancellation preserves the previous sessions;
unavailable or failed module outcomes remain visible, and the release policy
still applies after a non-cancelled attempt. Inspect the ordered
`targetPageLoad.outcomes`; observe each adapter with
`moduleCatalog.observe(instanceID:moduleType:)` for later lifecycle changes.
The transition report includes an optional per-instance
`NotebookModulePageReleaseOutcome` list. This does not change or save the
Notebook workspace, and it does not select the visible UI page.

Audio's tested adapter emits replaying lifecycle events. The default App Plane
path persists immutable explicit, parametric or polar function definitions and
restores the exact version saved by the module instance; an injected resolver
can still be used for an authoritative Document entity store. The standalone
Plane authoring identity is not yet automatically bridged into that store.
`PlaneNotebookPersistenceCoordinator` coordinates function resource publication,
exact workspace snapshot commits, undo/redo and conflict cleanup. Focused
source-identity tests verify insertion/update/restore and Plane sampling, not
embedded visual rendering.

## User saves and reopens a Notebook

- Save a committed `NotebookWorkspaceSnapshot` with the host-selected URL and
  an explicit `NotebookWorkspaceFileSaveCondition`.
- On reopen, load the snapshot and construct a catalog from currently available
  adapters. Resolve every persisted object/resource reference; the catalog
  rejects missing, duplicate, extraneous or unknown resolution results.
- Restore each module instance using `catalog.load`. Preserve unsupported or
  missing modules as unavailable state; do not discard their saved metadata.
- Use `DocumentHistory` for in-session undo/redo, or the App Audio/Plane
  persistence coordinator for the corresponding specialized durable resource
  revision path. Reopened workspace
  snapshots preserve Document and Notebook identities and revision.

Implemented: version-2 bounded workspace/snapshot archive and file store; the
decoder migrates version-1 workspace/snapshot values, defaulting a missing page
canvas to empty while preserving prior development archives that already contain
canvas data. The next committed file-store save publishes version 2. Revision
checks, a persistent sidecar lock coordinating mutations made by independent
file-store instances on the same local path, Audio and Plane resource version
retention, and specialized Audio/Plane coordinated publication are implemented.
Locking is
advisory; clients that write around the adapter or filesystems without compatible
`flock` behavior are not coordinated. Not implemented: migrations for other
archive schemas, fsync-grade durability, generic multi-domain transactions, or a
persisted operation-log service. A macOS child-process test verifies the C lock
primitive blocks until release, while the two-store snapshot race test is
in-process; a full two-process revision-conflict exercise through separate
workspace file-store actors remains outstanding. `NotebookWorkspaceChangeRecord`
is a portable value; the host must store it if an audit log is required.

## Errors and event handling

Handle `NotebookWorkspaceError` as rejected structural edits;
`NotebookModuleLoadError` and `NotebookModuleCatalogError` as adapter,
capability, schema or reference failures; archive/store errors as persistence
failures; and Document revision errors as stale edits. For module state,
consume the adapter's `AsyncStream<NotebookModuleStateEvent>` and surface its
loading, loaded, unavailable, failed, cancelled or released outcome. The
dependency event hub is session-local and bounded; on `.resyncRequired`, read
the current workspace/dependency state before acknowledging resynchronization.

The current API has no unified page-content event stream. Hosts can use
committed return values/change records for current state updates; no event
should claim to report UI rendering or user gesture state.
