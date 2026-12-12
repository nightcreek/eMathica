## 2026-11-06 — Persist and restore Plane function resources for Notebook modules

- Added the App-owned `PlaneNotebookFunctionFileStore` and connected it as the default resolver path in `AudioNotebookBackendComposition`. Immutable version resources now archive explicit, parametric, and polar typed `CurveSamplingDefinition` values, the parameter name, optional domain condition, function identity, source revision, and Document/Entity identity. The expression AST is encoded as a bounded Codable value, never as Notebook configuration text or a parallel evaluator.
- Plane resource restoration preserves version references, reports missing/unknown/invalid resources explicitly, and hands the restored typed value to the existing Plane live sampling coordinator. Parameter symbols are rebound into a fresh runtime `SymbolScope`. App/test value declarations are explicitly nonisolated so persistence/conversion does not become main-actor-bound.
- Updated `NOTEBOOK-FRONTEND-API.md`, `NOTEBOOK-UI-INTEGRATION-GUIDE.md`, `Status.md`, and the unified report with the default resource-backed call path and its ownership limits.
- Validation: `sh 03-Validation/scripts/test_plane_notebook_module_adapter.sh` passed **11 tests** including explicit/parametric/polar round trips and persisted Plane/Audio workspace restore-to-sampling; `swift test --package-path 02-Packages/Notebook` passed **91 tests**; `xcodebuild build-for-testing` passed using isolated DerivedData at `/tmp/eMathica-plane-function-store-20261106`; public API coverage, design-set validation, and `git diff --check` passed. This does not run App XCTest or verify visual rendering.
- At that checkpoint, the standalone Plane authoring identity still lacked a durable Document `EntityID` bridge and the resource/workspace commits were separate. The subsequent coordinator entry below closes resource publication, exact snapshot commit, rollback cleanup and undo/redo; the authoring identity bridge remains open.

## 2026-11-06 — Coordinate Plane module insertion, definition revisions, and history

- Added `PlaneNotebookPersistenceCoordinator` alongside the specialized Audio coordinator. `insertFunctionModule` allocates an immutable function resource and adds the Plane module, object reference, and positioned canvas window in one exact workspace revision. `replaceFunction` publishes later versions with the module reference; `undo`/`redo` restore the resource version in the corresponding snapshot and reload the adapter session. Dependency subscribers receive workspace and source change events.
- If candidate construction or exact-snapshot save fails after resource publication, the coordinator discards the never-referenced resource. A regression simulates an external same-basis workspace commit, verifies the new Plane file is removed, and confirms both the coordinator's local basis and external snapshot are preserved.
- Updated the API and scenario guide to use the coordinator as the normal UI-host path. Direct store/adapter operations remain documented as lower-level calls that require equivalent commit and cleanup handling.
- Validation: the source-identity-checked Plane harness passed **13 tests**, including insert/update/restore/undo/redo, dependency source notification and conflict cleanup; Notebook package passed **91 tests**; `xcodebuild build-for-testing` including the coordinator returned exit code 0 using isolated DerivedData at `/tmp/eMathica-plane-coordinator-20261107`; API coverage, design-set validation, and `git diff --check` passed. This compiles App/test targets but does not run App XCTest.
- Remaining integration work: map the standalone Plane authoring identity to a durable Document `EntityID`, and validate the committed module through the eventual embedded visual host. No App XCTest execution is claimed.

## 2026-11-06 — Connect restored Plane inputs to live sampling

- Added `PlaneNotebookEmbeddedSamplingSession`, which submits the restored typed function input and its exact identity/revision basis to PlaneFeature's existing `PlaneLiveFunctionSamplingCoordinator`. The host still supplies sampling domain, quality, budget, evaluator capability and optional sampling viewport; Notebook does not implement or reinterpret sampling.
- A newer module load and explicit release stop the prior embedded sampling sessions. The mixed Plane/Audio persisted-workspace test now restores the Plane module and verifies its input produces an accepted current Plane sampling result through that session.
- Validation: `sh 03-Validation/scripts/test_plane_notebook_module_adapter.sh` passed all **9 adapter tests** using byte-identity-checked source copies; `git diff --check` passed. This proves test-resolver-to-Plane-sampling flow after workspace reopen, not production Document entity lookup or durable function-definition storage.

## 2026-11-06 — Verify embedded media storage for every binary media kind

- Added `NotebookMediaFileStoreTests.embeddedMediaRoundTripsAndRejectsWrongKind` for embedded image, PDF, audio, and video bytes. Each case checks versioned reference creation, exact-kind resolution, explicit wrong-kind failure, and removal.
- Added `03-Validation/scripts/test_notebook_media_store.sh`. It copies the current App store and test sources, verifies byte identity, then runs them in a focused SwiftPM harness.
- Validation: the harness passed all **4 parameterized cases**. This tests opaque byte persistence/integrity only; decoding or rendering the media formats remains a platform consumer responsibility.

## 2026-11-06 — Preserve no-op semantics for empty point-range erases

- A focused regression showed `erasingStroke(objectID:strokeID:from:)` split a stroke and changed its identity for an empty half-open range. The API now returns the original page unchanged after validating that the empty range is in bounds.
- Added coverage for empty ranges at the beginning, middle, and end of the stroke, plus an out-of-bounds empty range. The focused test and full `swift test --package-path 02-Packages/Notebook` suite passed **88 tests** on macOS arm64.
- Updated the frontend API and UI integration guide to state empty-range and invalid-range behavior.
- The macOS App and test targets also compiled against the updated Notebook package with `xcodebuild build-for-testing` using isolated DerivedData at `/tmp/eMathica-notebook-empty-erase-20261106`. App XCTest execution and runtime behavior were not part of this check; the build emitted the existing unreachable-default warning in `MathKeyboardFormulaKeycap.swift:162`.

## 2026-11-06 — Verify the frontend workflow through public Notebook imports

- Added `NotebookPublicAPIAcceptanceTests.publicAPIAuthorsObservesSavesAndReopensWorkspace` using `import Notebook` (not `@testable import Notebook`). The test discovers/creates a module through the catalog, loads it, observes its state event, edits canvas text, commits the immutable candidate through `DocumentHistory`, saves with exact-snapshot protection, reopens the file, and restores the module through the catalog.
- Validation: at that checkpoint the focused test passed; the full `swift test --package-path 02-Packages/Notebook` suite passed **87 tests** on macOS arm64.
- This establishes a public-module API compile/use path with a deterministic test adapter. It does not claim App UI consumption, production Plane entity resolution, or runtime view integration.

## 2026-11-06 — Coordinate explicit module page transitions

- Added `NotebookModuleCatalog.transitionPage(from:to:in:retention:resolving:)` to restore destination modules in page order and optionally release the prior page afterward. Retention is explicit: `.keepPreviousLoaded` or `.releasePreviousAfterLoadAttempt`.
- Cancellation preserves prior page sessions; non-cancellation unavailable/failed outcomes stay in the destination report and do not cancel the caller's chosen release policy. Same-page transitions do not release the page.
- Added a deterministic resolver gate regression for cancellation and a policy regression for unavailable target providers. `swift test --package-path 02-Packages/Notebook` passed **86 tests**.

## 2026-11-06 — Add page-scoped module lifecycle operations

- Added `NotebookModuleCatalog.loadModules(onPage:in:resolving:)` and `releaseModules(onPage:in:)`. Loads follow saved page order and return an outcome for every module instance, preserving sibling results when one provider is unavailable or fails; the host continues to resolve Document entities and resources.
- Page release returns ordered per-instance outcomes and distinguishes an unregistered provider from a provider without on-demand-release capability. The APIs do not mutate the workspace or choose page-switch eviction ordering.
- Added a regression covering ordered results, an unavailable provider, typed release outcomes, and missing-page rejection. At that checkpoint `swift test --package-path 02-Packages/Notebook` passed **85 tests**.

## 2026-11-06 — Focused architecture review

- **Verdict: Needs Evidence for complete product integration.** The core ownership split is consistent: Notebook persists page/canvas values and calculator references; Formula owns notation/edit semantics; module adapters own typed restore/runtime values; media providers own bytes or temporary access leases; DocumentRuntime owns committed revision and in-session history.
- Clarified the placement authority: an embedded calculator's page-space position, size, rotation and layer come only from its `NotebookCanvasObject` transform/z-index. `NotebookModuleInstance.layout` is validated, round-tripped and copied, but no code interprets it as page geometry, so it must not become a second window geometry source.
- **Open integration evidence at that review checkpoint:** the catalog then exposed per-instance lifecycle calls only. The App composition still had no authoritative Document entity store or production resolver, so production Plane reference resolution was absent. (The Plane authoring host existed; its `AuthoringObjectIdentity` was not mapped to a durable Document `EntityID`.) Existing injected-resolver integration tests did not prove production lookup.
- No code change was needed for those host-owned gaps: the checkout has no owning Document repository, and the objective does not define a page eviction/retention policy. Inventing either would add a second authority or silently choose lifecycle behavior.

- **Source-trace clarification:** `eMathica/PlaneCompositionView.swift` owns a live `PlaneRealtimePlotModel`; that model constructs and uses `PlaneFunctionDefinitionHost` and exposes its current downstream input to the standalone Plane page. The host tracks `AuthoringObjectIdentity` and a session `DocumentHistory<FunctionDefinition?>`, not a persisted `DocumentModel.EntityID` bridge. `Document/Design.md` §0.1–0.2 assigns typed domain values to their domain and says host adapters connect them; it does not provide a generic entity-value registry. Thus a live Plane authoring view is confirmed, while Notebook's production resolver and embedded-session consumer remain unconnected. No transient identity map was added as a substitute for durable Document-owned resolution.

## 2026-11-06 — Migrate workspace archives from version 1 to version 2

- Bumped the workspace/snapshot archive envelope to version 2 now that page-owned canvas data is part of the persisted contract. Version-1 workspace and snapshot envelopes remain readable; missing legacy page canvases become empty, while earlier development archives with canvas fields preserve their content. Unknown versions still fail explicitly.
- Encoding always writes version 2. `NotebookWorkspaceFileStore.load` does not rewrite files; a normal committed save publishes the migrated value and preserves Document identity/revision progression.
- Added regressions for v1 canvas-less workspace restore, v1 canvas-bearing archive preservation, v1 snapshot identity/revision migration, v2 re-encoding through the file store, and rejecting unknown future versions.
- Validation: `swift test --package-path 02-Packages/Notebook` passed **84 tests**.

## 2026-11-06 — Verify the complete whiteboard edit and reopen path

- Added a Scenario A integration test that starts from one page containing ink, Formula, text and a shape; edits the Formula through Formula's own edit result and mapping, moves and edits text/shape values, locally erases a stroke into identity-preserving fragments, commits through `DocumentHistory<NotebookWorkspace>`, verifies undo/redo, then saves and reopens with `NotebookWorkspaceFileStore`.
- The reopened snapshot retains Document/revision, page/object IDs, edited text and shape transforms, Formula notation, stroke fragments and their point/style values. This exercises the package API and local file adapter together without a UI.
- Validation: `swift test --package-path 02-Packages/Notebook` passed **81 tests**.

## 2026-11-06 — Verify multi-page copy, reorder, removal and reopen

- Added a Scenario B integration test with different content on two pages: handwriting and shared media on one, Formula and text on the other. It copies the first page, confirms object/group/stroke identities are remapped while the media reference remains shared, reorders the copy, then deletes the original and verifies the shared resource is not reported for cleanup.
- The test commits the candidate through `DocumentHistory`, checks undo/redo, persists it through `NotebookWorkspaceFileStore`, and reopens both remaining pages with their IDs, order, payloads, transform and media reference intact.
- Validation: `swift test --package-path 02-Packages/Notebook` passed **82 tests**.

## 2026-11-06 — Restore embedded Plane and Audio from the saved workspace

- Strengthened the App composition integration test to load the Plane and Audio module instances decoded from the saved Notebook snapshot, resolve their persisted object/resource references through the catalog, and verify both adapters load.
- The restored Plane function input is passed into `PlaneCurveSamplingConsumer` and sampled; the restored Audio instance resolves its saved library snapshot. `03-Validation/scripts/test_plane_notebook_module_adapter.sh` verified the copied App source/test files byte-for-byte and passed all **9 adapter tests**.
- `xcodebuild build-for-testing` compiled the App and test targets at `/tmp/eMathica-audio-notebook-scenario-c-20261106`. A focused `xcodebuild test` action exited successfully but its `.xcresult` reports `unknown` with zero tests. It is not counted as execution evidence; the source-identity-checked SwiftPM harness is the test evidence for this change.

## 2026-11-06 — Expose immutable canvas layer edits

- The canvas stored `zIndex` and preserved it during edits, but had no explicit layer-change operation for frontends. Added `NotebookCanvasObject.settingZIndex(_:)`, `NotebookCanvas.settingZIndex(for:to:)`, and `NotebookPage.settingCanvasObjectZIndex(id:to:)`; the page candidate preserves identity, array order, transform, group and payload, and missing IDs fail explicitly.
- Added a UI integration-guide path and a regression for state preservation plus missing-ID behavior. `swift test --package-path 02-Packages/Notebook` passes **80 tests**. The App and test targets pass `xcodebuild build-for-testing`; public API coverage has no undocumented methods, labels, properties or cases; design-set validation and `git diff --check` pass. App XCTest execution was not part of this checkpoint.

## 2026-11-06 — Validate standalone workspace contract decoding

- A follow-on audit found synthesized decoders could bypass public construction invariants for `NotebookLayoutMetadata`, `NotebookObjectReference`, and `NotebookDataDependency` when callers decoded those values outside a containing workspace. Added decoders that validate finite positive layout dimensions, nonempty reference/dependency roles, and pinned revision tokens.
- Three direct-decoding regressions first failed, then passed after the fix. `swift test --package-path 02-Packages/Notebook` passes **79 tests**.

## 2026-11-06 — Validate canvas values during direct decoding

- Public initializers validated media dimensions, canvas colors, stroke/fill styles, grid spacing, text styles, and shape geometry, but synthesized `Codable` decoding could bypass those invariants for standalone values. Added decoders that call the same validating initializers, preserving the values accepted in workspace archives while rejecting malformed values at every public decode boundary.
- Regressions first reproduced invalid standalone media, style, and shape decoding, then passed after the fix. `swift test --package-path 02-Packages/Notebook` passes **76 tests**.

## 2026-11-06 — Validate selected files while capturing linked-media bookmarks

- File-link creation now starts a picker-provided security-scoped URL before checking readability and writing the Foundation bookmark, then stops access before returning the opaque reference. Missing or unreadable sources return `sourceUnavailable`; a regression test verifies a missing file leaves no provider directory/manifest.
- Validation: `xcodebuild build-for-testing` compiled the App and test targets after this change. `swift test --package-path 02-Packages/Notebook` passed **73 tests**. The App's prior complete `eMathicaTests` run passed 47 tests including the earlier linked-media tests; managed rerun result bundles report `unknown` with zero tests because `testmanagerd` invalidated its control connection, and direct `xctest` cannot load the bundle without the App host dylib. Added `03-Validation/scripts/test_notebook_media_link_store.sh`, which copies the current App source/test files and verifies byte identity before running them against the real Notebook package in SwiftPM; all **3 linked-media store tests passed**, including the missing-source regression. This focused harness does not replace the broader App unit target.

## 2026-11-06 — Verify linked file leases for every media kind

- Added parameterized App-store coverage for image, PDF, audio, and video file bookmarks: each kind yields a lease to the selected file, rejects lookup under a different kind, blocks deletion while leased, and resolves as missing after removal.
- Validation: `sh 03-Validation/scripts/test_notebook_media_link_store.sh` passed the four parameterized cases and existing webpage, PDF lease, and missing-source cases. This is source-identity-checked SwiftPM harness evidence; it does not exercise a platform picker or media decoding.

## 2026-11-06 — Extend public API persistence acceptance to handwriting

- The public-import acceptance test now constructs a timestamped, pressure-aware stroke, erases an interior point range through the page API, then commits and reopens the exact snapshot. It verifies the leading fragment preserves the original identity and the trailing fragment gets a new identity while both retain their point metadata and style.
- Validation: `swift test --package-path 02-Packages/Notebook --filter NotebookPublicAPIAcceptanceTests` passed. `python3 03-Validation/scripts/validate_frontend_api_coverage.py` found no undocumented public names for Notebook or Audio, and `git diff --check` passed. The full Notebook test suite has not yet been rerun after this extension.

## 2026-11-06 — Report stale handwriting targets precisely

- Both point-range and circular page erasure now distinguish a missing canvas object (`objectNotFound`) from a missing stroke identity (`strokeNotFound`); attempting handwriting erasure on another content kind reports `invalidStroke`.
- Validation: focused missing-target test and the full Notebook SwiftPM suite passed (**89 tests**). Public API coverage and diff formatting checks pass.

## 2026-11-06 — Add reference-driven triangle and complete enum coverage

- The feature audit of GeoGebra Notes identified triangles as a basic shape; `NotebookShapeKind.triangle` now validates three non-collinear vertices and supports the same stroke/fill payload as the other shapes.
- Fixed the frontend API coverage scanner to include cases in single-line public enum declarations. That wider scan surfaced undocumented grid styles and media kinds/access modes, which are now listed in `NOTEBOOK-FRONTEND-API.md`.
- Validation: full Notebook suite passed (**89 tests**); `swift build --package-path 02-Packages/Notebook --build-tests --triple arm64-apple-ios18.0-simulator` compiled the package and test targets; the expanded Audio/Notebook API coverage scan reports zero undocumented method names, argument labels, properties, and enum cases; `git diff --check` passed.

## 2026-11-06 — Coordinate workspace mutations across store instances

- Added a persistent hidden sibling lock using BSD `flock` around Notebook file-store create/replace and delete operations. Exact-snapshot read/check/replacement now serializes across independent store actors using the same local workspace path. Lock acquisition errors are explicit; the stable sidecar is retained so replacement of the workspace file does not replace the lock inode.
- Added a concurrency regression with two independent `NotebookWorkspaceFileStore` actors racing from one exact base snapshot; exactly one candidate is saved and the other receives `staleRevision`.
- Validation: full Notebook SwiftPM suite passed (**91 tests**); iOS Simulator package and test targets compiled; API coverage reports no missing public names/cases; `git diff --check` passed. The C lock primitive was also verified against a separate macOS child process that blocks while the parent owns the lock and acquires only after release. A complete two-process race through two `NotebookWorkspaceFileStore` saves and fsync durability remain unverified. Advisory coordination applies only to writes through this adapter and compatible local filesystems.

## 2026-11-06 — Implement App linked media bookmark storage

- Added App-owned `NotebookMediaLinkFileStore` to the shared backend composition. It stores opaque provider/key references, Foundation file bookmarks and webpage URL records outside Notebook archives, restores file URLs into temporary security-scoped leases, refreshes stale bookmarks, and reports permission-required/missing/unknown/failed results explicitly.
- Linked-resource removal now checks the caller's complete retained-reference set and refuses while any lease remains active. Webpage leases are tracked for the same lifetime rule. The API and UI guide document reselection when access renewal still requires user permission. No picker, decoder, network fetch, or presentation UI was added.
- Focused App tests cover webpage archive isolation, file bookmark resolution, active-lease refusal, retained-reference refusal, and removal after release.

## 2026-11-06 — Define linked media access and permission leases

- Added the platform-neutral `NotebookMediaLinkProvider` contract for binding a transient user-selected file/webpage URL to an opaque stable Notebook resource reference, acquiring access on reopen, explicitly requesting permission renewal, and releasing temporary leases. Archive values retain the opaque reference; lease URLs are temporary and non-Codable.
- Source validation requires HTTP(S) for webpage links and file URLs for image/PDF/audio/video. A fixture-provider test covers the source rules, opaque key, permission-required and renewed outcomes, and lease release.
- Validation: `swift test --package-path 02-Packages/Notebook` passed **73 tests**. The repository still lacks a concrete platform bookmark/security-scope provider; the new API establishes the host contract only.

## 2026-11-06 — Remove embedded calculator windows with their module

- Fixed `NotebookWorkspace.removingModuleInstance(id:dependencyPolicy:)` so a removal candidate also removes every canvas window that references the module. The returned edit now reports removed module/window/dependency identities and workspace-unreferenced module/resource-dependency references for post-commit cleanup. Shared resources retained elsewhere are excluded.
- Default dependency rejection remains unchanged; explicit incident-edge removal now returns a valid candidate with windows and dependencies removed together. Added a regression covering two windows, one exclusive resource, one shared resource, and a removed resource dependency.
- Validation: `swift test --package-path 02-Packages/Notebook` passed **72 tests**.

## 2026-11-06 — Move embedded calculator windows with their module

- Fixed `NotebookWorkspace.movingModuleInstance(id:to:at:)` so a cross-page module move transfers every canvas window on the source page that references the instance. The candidate preserves window IDs, transforms, z-order, group IDs, module identity, references and dependencies. Same-page ordering still leaves the canvas unchanged.
- Added a workspace regression with two windows for one module, checking source preservation, destination placement and full workspace validation. Updated the design baseline, API contract and UI operation guide with the same-page placement invariant.
- Validation: `swift test --package-path 02-Packages/Notebook` passed **71 tests**.

## 2026-11-06 — Copy an embedded calculator window with its module

- Added `NotebookWorkspace.copyingEmbeddedCalculator(objectID:as:moduleCopy:)`. The host prepares a shared-reference copy through the owning module catalog; the workspace verifies the copy retains the source module contract, then inserts its new instance and linked canvas window in one immutable candidate.
- Tests cover fresh module/window identities, page membership, transform/z-index retention, ungrouped copy behavior, source immutability and invalid-copy rejection. API and UI integration docs now describe the copy semantics and commit path.
- Validation: `swift test --package-path 02-Packages/Notebook` passed **70 tests**.

# Notebook Development

## 2026-11-06 — Prevent stale Plane restore completions

- Plane's App adapter could previously publish resolver results after a newer load for the same module instance had already started, or after the instance was released. Added per-instance load tokens so only the currently active load may publish terminal state or typed function inputs. A superseded or released pending load returns `.cancelled`; beginning a load clears the previous session values.
- Added deterministic continuation-controlled regressions for out-of-order overlapping loads and release during resolution. `03-Validation/scripts/test_plane_notebook_module_adapter.sh` copies the real adapter and test sources, verifies byte identity, and executes them with SwiftPM; all **9 Plane adapter tests passed**.
- This closes the adapter's local race only. The startup composition still has no authoritative Document entity store for production Plane function resolution.

## 2026-11-06 — Query objects by transformed frame

- Added `NotebookCanvas.objects(containingPagePoint:)`, which inverse-transforms a page point into each rotated object frame and returns all unit-square frame matches in stored page order. It provides broad selection candidates while leaving topmost ranking and content-specific hit rules with the host.
- Added a regression case where an AABB broad-phase hit is outside the rotated local frame, plus boundary/order coverage. The API and UI guide now state the exact frame-only semantics and limitations.
- Validation: `swift test --package-path 02-Packages/Notebook` passed **69 tests**.

## 2026-11-06 — Copy canvas groups as one edit

- Added `NotebookPage.copyingCanvasGroup(_:withIDs:at:)`. It selects all objects carrying the requested group ID, validates a complete fresh object-ID map through the existing batch-copy path, and returns the copies under a fresh shared group ID in page order. External resources and calculator instances remain shared.
- Tests verify source and unrelated-object preservation, new group identity, insertion order, incomplete-map rejection, and missing-group rejection. The frontend API and operation guide include the call path through Document history.
- Validation: `swift test --package-path 02-Packages/Notebook` passed **68 tests**.

## 2026-11-06 — Copy and transform a canvas selection atomically

- Added `NotebookPage.copyingAndTransformingCanvasObjects(...)` for a complete selected-ID/new-ID map plus page-space pivot, scale, rotation, translation, and insertion index. It derives one immutable result, remaps groups/nested identities using the existing copy path, then transforms only the copies; original values remain untouched if validation fails.
- Added regression coverage for the shared pivot transform, ordering, group remapping, source preservation, and invalid-scale rejection. Updated the frontend API and operation guide.
- Validation: `swift test --package-path 02-Packages/Notebook` passed **67 tests**; Notebook plus tests compiled for arm64 iOS 18 Simulator. Public API coverage found no undocumented Notebook/Audio symbols, design-set validation passed, `git diff --check` passed, and the full App `eMathicaTests` macOS unit target passed with isolated DerivedData.

## 2026-11-06 — Revalidate backend suites and frontend contract coverage

- Current macOS SwiftPM suites passed: AudioCreation (39), AudioFeature (47), AudioPlayback (6), Notebook (66), and Document (13) tests.
- The full App `eMathicaTests` unit target passed with isolated DerivedData. Notebook and test targets compiled for the arm64 iOS 18 simulator target; simulator execution and UI behavior remain unverified.
- Frontend API coverage found no missing Notebook or Audio public symbols. Design-set validation and `git diff --check` passed.
- At that earlier checkpoint, the App composition had no production Plane resource store and its empty default resolver left function-backed restore unavailable. This was superseded by the 2026-11-06 immutable Plane function resource follow-up documented above.

## 2026-11-06 — Geometry erase and expose history resource reachability

- Added circular stroke erasure in stroke-local coordinates. The operation clips each polyline segment to a circle, interpolates surviving boundary timestamps/pressure, retains the original ID for the first fragment and allocates fresh IDs/orders for later fragments. A miss is a no-op; a fully erased stroke is removed. Invalid or numerically overflowing geometry is rejected.
- Added `DocumentHistory.retainedContents`, a read-only view of current, undo and redo values. Hosts can union `NotebookWorkspace.allResourceReferences` across those values when assembling the live-session portion of media deletion protection. This does not discover other workspace files or separately persisted history.
- Updated the frontend API and UI integration guide with the circular eraser coordinate contract, undo flow, and media-retention aggregation. Plane guide text now distinguishes the tested injected resolver-to-sampler path from production Document resolution and live view integration.
- Validation: Notebook Swift Testing passed **53 tests**; Document Runtime passed **13 tests**; complete App `eMathicaTests` macOS target passed. Frontend API coverage, design-set validation and `git diff --check` passed.
- Extended the App media-store deletion test to derive its protection set directly from `DocumentHistory<NotebookWorkspace>.retainedContents`: after removing the media page from the current revision, the media store refuses deletion because the undo value still references it. The focused App test passed with an isolated DerivedData build.

## 2026-11-06 — Add structured text paragraph and run edits

- Added immutable insert/replace/remove operations for paragraphs and text runs, plus `NotebookCanvasObject.replacingText(_:)` to preserve the canvas object's ID and spatial/group metadata during content replacement. Invalid indexes and wrong content kinds return explicit canvas errors.
- Added a UI integration guide path from structured text edit through page replacement and Document history, while leaving caret/range state, layout, and mixed inline Formula rendering to later UI work.
- Validation: `swift test --package-path 02-Packages/Notebook` passed **54 tests**; complete App `eMathicaTests` macOS suite passed with isolated DerivedData; API coverage, design-set validation, and `git diff --check` passed. The shared DerivedData cache still exposes an older DocumentRuntime module interface, so the App verification used the isolated build directory containing the updated `retainedContents` API.

## 2026-11-06 — Copy selected canvas objects atomically

- Added `NotebookPage.copyingCanvasObjects(ids:withIDs:at:)`, which copies a selected set in page order as one candidate. It requires a complete fresh object-ID map, remaps shared canvas groups and nested handwriting/mind-map identities, retains Formula runtime-base renewal, and shares external media/calculator references.
- Added tests for ordering, shared-but-fresh group identity, nested stroke identity renewal, shared media references, atomic source preservation and invalid map rejection. Updated the API and scenario guide with shared-reference semantics.
- Validation: Notebook Swift Testing passed **55 tests**; the complete App `eMathicaTests` macOS suite passed using isolated DerivedData; API coverage, design-set validation and `git diff --check` pass.

## 2026-11-06 — Support incremental stroke capture

- Added `NotebookStrokeCapture` for stable-identity, ordered point collection during one pen/highlighter gesture, with immutable stroke snapshots; added `NotebookHandwritingContent.appendingStroke(_:)` and the page-level `appendingStroke(objectID:stroke:)` candidate.
- The guide now describes the live capture-to-Document commit path while keeping actual platform point capture and coordinate conversion with the host.
- Validation: Notebook Swift Testing passed **56 tests**, including pressure/timestamp preservation, same-time samples, duplicate identity rejection, decreasing-time rejection and immutable page semantics. The complete App `eMathicaTests` macOS suite passed using isolated DerivedData; API coverage, design-set validation and `git diff --check` passed.

## 2026-11-06 — Validate basic shape geometry

- Tightened `NotebookShapeContent` so each supported shape requires renderable geometry: two distinct endpoints for line/arrow, a nondegenerate point sequence for polyline, opposite corners for rectangle/ellipse, and center plus circumference point for circle.
- Documented these contracts and failure behavior in the API and UI integration guide.
- Validation: Notebook Swift Testing passed **57 tests**, including valid construction for each shape kind and rejection of malformed/degenerate geometry. The complete App `eMathicaTests` macOS suite passed with isolated DerivedData; API coverage, design-set validation and `git diff --check` passed.

## 2026-11-06 — Expose transformed canvas bounds

- Added `NotebookCanvasBounds` and `NotebookCanvasTransform.pageBounds()` for finite rotated object extents, plus tolerance-aware point containment. This gives the host a page-space broad-phase geometry primitive while leaving hit selection policy to UI.
- Validation: Notebook Swift Testing passed **58 tests**, including a 90-degree rotated bounds fixture, extents, edge containment, tolerance behavior and invalid tolerance.

## 2026-11-06 — Validate decoded canvas geometry

- A focused architecture review found that synthesized Codable decoding bypassed the public constructor invariants for standalone `NotebookCanvasTransform` and `NotebookCanvasBounds` values. Canvas object decoding later revalidated transforms, but callers could still decode invalid values outside a canvas.
- Added validating decoding for both types and direct malformed/round-trip tests. The frontend API documents the decode error boundary.
- Validation: `swift test --package-path 02-Packages/Notebook` passed **59 tests**.

## 2026-11-06 — Apply Formula edit results to canvas objects

- Added `NotebookPage.replacingCanvasFormula(objectID:expectedBasis:with:)`, which verifies the captured Formula basis and Formula-provided caret/mapping, returns the Formula edit result to the host, and preserves the canvas object's identity and spatial/group state.
- Updated the scenario guide to show the full Formula canvas editing call path; Notebook block editing remains a separate API.
- Validation: `swift test --package-path 02-Packages/Notebook` passed **60 tests**, including successful edit, preserved spatial metadata, stale-basis rejection and wrong-content rejection.

## 2026-11-06 — Require typed Plane function restoration values

- Added `PlaneNotebookFunctionResolver` to the App composition. A Plane function reference is loadable only when the host returns a `PlaneNotebookResolvedFunction` tagged with the same `EntityID` and containing the existing Plane `PlaneFunctionDownstreamInput`; the adapter keeps that value in its loaded session, never in Notebook persistence.
- Missing typed values now return `NotebookModuleUnavailableReason.requiredObjectValueUnavailable`; mismatched entity IDs fail explicitly. Hosts may read `loadedFunctionInputs(for:)` only after the latest catalog load returns `.loaded`. The App entry point has no production Document entity resolver yet and retains the empty default.
- Validation: App `eMathicaTests` macOS target passed **45 tests**, including typed value restoration, missing input, identity mismatch and Plane+Audio workspace restoration. The Notebook suite remains **51 passing tests**; the arm64 iOS 18 simulator test build passed.

## 2026-11-06 — Include dependency resources in workspace retention closure

- `NotebookWorkspace.allResourceReferences` now includes resources referenced only by `.resource` dependency sources, in addition to module and canvas resources. Deleting a page also returns removed resource dependency sources as cleanup candidates and excludes any key still referenced by the remaining workspace.
- Validation: added coverage for dependency-only cleanup and a resource shared with a surviving page. `swift test --package-path 02-Packages/Notebook` passed **51 tests**.
- Scope: this computes the current workspace closure; the host still unions other workspaces and retained history before deleting shared external bytes.

## 2026-11-06 — Verify archive compatibility and unavailable module restoration

- Added a legacy version-1 workspace fixture with the optional page `canvas` field omitted; decode preserves workspace/page IDs and initializes an empty canvas. Added a future module-version case proving saved metadata remains intact when catalog load reports `.unsupportedModuleVersion`.
- Added a Plane adapter cancellation case: a cancelled restore reports `.cancelled` and leaves the immutable saved instance unchanged.
- Validation: `swift test --package-path 02-Packages/Notebook` passed **50 tests**; the App `eMathicaTests` macOS target passed **45 tests**. Notebook test sources also compile for the arm64 iOS 18 simulator target.
- Architecture review found Plane restoration still receives only reference metadata and cannot materialize/use the Document-owned `FunctionDefinition`; see the focused review in the combined development report.

## 2026-11-06 — Add immutable batch and group editing operations

- Added one affine transform for an explicit stroke ID set and whole handwriting-group transform/removal, plus canvas-object group lookup, transform and removal. `NotebookPage` exposes candidate wrappers for these operations; group membership remains explicit and does not choose UI selection.
- Validation: batch transform and grouped transform/removal are covered alongside multi-object group transform/removal; `swift test --package-path 02-Packages/Notebook` passed **48 tests**.
- Limits: automatic hit-tested selection and spatial intersection erasing remain unimplemented.

## 2026-11-06 — Add immutable individual-stroke editing operations

- Added move, affine transform, copy, replace, remove and group assignment/clear operations to `NotebookHandwritingContent`, with page-level wrappers that preserve the containing canvas object ID and return immutable candidates. Stroke-copy creates a fresh ID/order and clears group membership; erase retains the group ID on both split pieces. Whole-object copy remaps stroke group IDs while preserving within-object relationships.
- `NotebookStyledStroke` now has an optional Codable group ID, with strict decode validation for stroke points/order and duplicate stroke IDs. Archives that predate the optional group field remain readable.
- Validation: move/transform math, pressure/time preservation, copied ID/order/group policy, group remapping, removal, unknown stroke handling and Codable legacy/invalid cases are covered. `swift test --package-path 02-Packages/Notebook` passed **48 tests**.
- Limits: UI hit testing and point-range-to-screen eraser mapping remain out of scope; group and batch candidate operations are tracked in the follow-up above.

## 2026-11-06 — Add one affine transform operation for multi-selection

- Added `NotebookCanvas.transforming(ids:around:scale:rotationRadians:translation:)` and the page-level `transformingCanvasObjects` API. A selected set receives one uniform positive scale, rotation and translation around an explicit page-space pivot; local object bases compose rotation and scale while stable IDs, content, z-index, group IDs and unselected objects remain unchanged.
- Validation: the new regression test checks exact pivot behavior for differently sized objects, preservation of stable metadata, unchanged unselected values and rejection of unknown IDs. `swift test --package-path 02-Packages/Notebook` passed **46 tests**.
- Limits: the operation does not perform hit testing or select objects, and group membership does not automatically expand into a selected set. Per-stroke geometry transforms and transform-plus-copy remain future APIs.

## 2026-11-06 — Add App-owned embedded media persistence and recovery

- Added `NotebookMediaFileStore` under the App host composition. It imports immutable embedded bytes under a UUID-keyed provider/key/version reference, resolves exact versions with explicit found/missing/unknown/failed outcomes, restores missing bytes using the same saved reference, enforces a 512 MiB input/resource limit, and protects deletion with a caller-supplied complete retained-reference set.
- Added focused App tests for byte round trip, missing resource reporting, same-reference restore, duplicate restore rejection, retention protection and rejection of foreign providers. Updated `NOTEBOOK-FRONTEND-API.md` and the UI integration guide with a complete import/place/save/recover call path.
- Limits: linked files and webpages remain platform-host responsibilities; the store does not decode or present media and cannot independently prove the host's retained-reference inventory is complete.

## 2026-11-06 — Add page-owned canvas object values

- Added `NotebookCanvas` to each `NotebookPage` and connected immutable page replacement to `NotebookWorkspace`. Canvas objects share one UUID/transform/z-index/group envelope and cover text, Formula, styled handwriting, basic graphics, media references, calculator instance references, tables, and mind maps. Transform coordinates map a normalized object-local unit square through width/height scale, rotation and page translation.
- Added candidate operations for insert, replace/batch replace, reorder, copy, group, remove, background change and point-range stroke erasure. Erasure keeps the original identity on a leading segment and assigns a fresh ID to the trailing segment. Calculator-instance placement is validated against its page; a convenience operation returns one workspace candidate containing both instance and window.
- Added `NOTEBOOK-UI-INTEGRATION-GUIDE.md` with user-task paths and explicit unsupported states. Updated the public API contract and current design/status.
- Validation: `swift test --package-path 02-Packages/Notebook` passed **42 tests** including archive round trip for text/Formula/shape/media, transform inversion, erasure identity, workspace candidate/history and table/mind-map structure. This is macOS SwiftPM package evidence only.
- Remaining: no real Plane adapter, no media resource store/resolver or ownership transaction, no full device-independent ink selection/transform/group editing, page copy, UI, generic multi-domain publication or runtime resource-loss recovery. The objective's Plane+Audio integration and broad exceptional recovery scenarios remain incomplete.
- Follow-up: `NotebookWorkspace.copyingPage` now applies a complete adapter-prepared shared-reference module map while remapping internal object, group, stroke, mind-map and module IDs and recreating Formula bases. `removingPageAndContents` returns removed module/object/dependency identities and only resource keys unreferenced by the resulting workspace; it performs no external cleanup. A regression test verifies dependency rejection/removal and delayed cleanup candidates for a shared media key. The package suite now passes **45 tests**. Plane adapter, resource resolution and broader gesture-level edits remain incomplete.

## 2026-11-06 — Register a Plane viewport/reference adapter beside Audio

- Added the App-owned `PlaneNotebookModuleAdapter` for `plane.plot` and registered it in `AudioNotebookBackendComposition` beside Audio. Plane configuration stores finite mathematical visible ranges and reconstructs `PlaneFeature.PlaneViewportConfiguration` using a host-provided current size, so saved state is device-size independent.
- The adapter validates the host's one-to-one object-resolution results and carries Document references without copying or computing `FunctionDefinition` values. Updated camera values return a module instance candidate for the containing workspace/Document transaction. Capabilities include create, restore, shared-reference copy, lifecycle events and release; independent domain copies are unsupported.
- Focused App tests passed **6 cases** covering catalog discovery beside Audio, viewport persistence at a different size, invalid saved-range rejection, missing function reference, embedded Plane window archive/load/shared-page-copy flow, and one saved workspace restoring both Plane and Audio modules. This is backend integration evidence, not rendered Plane UI or function-authoring acceptance.

## 2026-11-06 — Coordinate an Audio version update with its Notebook snapshot

- Added `NotebookWorkspaceFileSaveCondition.replaceExact(expectedSnapshot:)`, which checks both Document identity/revision and the entire stored snapshot before publishing a later revision. A direct conflict test writes a different same-revision snapshot and verifies that exact replacement preserves it.
- Added App-owned `AudioNotebookPersistenceCoordinator` and exposed a factory from `AudioNotebookBackendComposition`. It publishes a new immutable Audio library version, updates the matching Notebook module resource/configuration, and atomically makes the complete next Notebook snapshot visible. The Notebook file is the visibility commit point; failures remove the newly published version when it is still unreferenced.
- The App persistence coordinator now owns a per-session `NotebookDependencyEventHub`, exposes dependency subscription/resync acknowledgement, and updates its graph after committed edits and history restores. Audio resource revisions notify `.followSource` consumers only after the workspace snapshot save succeeds; pinned dependencies receive no source refresh. The focused App integration test verifies workspace and source events and pinned-edge exclusion.
- App tests cover success with old/new resource resolution, persisted coordinator undo/redo, stale-revision rejection before Audio allocation, same-revision external content preservation with Audio version cleanup, and explicit reporting when cleanup itself fails. `swift test --package-path 02-Packages/Notebook`: **32 Swift Testing cases passed**. The latest combined focused Xcode action passed **19 App tests** across WAVE publication, Audio storage, module adapter, and coordinator suites.

## 2026-11-06 — Hand confirmed structured recognition candidates to Formula

- Extended `NotebookRecognitionCandidate` with an optional Formula-owned structure alongside the provider's source text. `NotebookConfirmedExpressionSource` exposes that structure only after candidate-ID confirmation; source text is not parsed or claimed equivalent to the structure.
- A Notebook integration test confirms a structured candidate, then passes its Formula through the existing `Formula.interpret(as:in:)` expression route. No recognition model or provider result is introduced.
- Verification: `swift test --package-path 02-Packages/Notebook` passed **33 tests**; `swift build --package-path 02-Packages/Notebook --build-tests --triple arm64-apple-ios18.0-simulator` compiled package and test targets.

## 2026-11-06 — Record committed workspace transitions

- Added Codable `NotebookWorkspaceChangeRecord` values tying a stable-ID change set to its Document/Notebook identities, base and resulting revisions, cause, and timestamp. Record construction requires a same-identity, revision-advancing committed snapshot pair; decoding revalidates key invariants.
- This is a portable trace value. A host must create it after commit/save and append it to its own persistence log; Notebook does not silently claim to provide an operation-log store.
- Verification: `swift test --package-path 02-Packages/Notebook` passed **35 tests**, including archive round-trip and rejection of non-advancing and cross-identity transitions.
- Added `AudioNotebookPersistenceCoordinator.reloadFromDisk()` so a live Audio workspace session can recover after an exact-snapshot conflict. It preserves Document and Notebook identities, resets undo/redo history to disk, refreshes loaded Audio content/resource and dependency subscribers; integration tests verify external resource reload, follow-source notification, and rejection of a replacement Notebook identity.
- This is a specialized single-Audio-resource visibility workflow. It does not provide fsync durability, cross-process CAS, general multi-domain transactions, or migration; cleanup failures surface both the publication and cleanup diagnostics and can leave an unreferenced version for later cleanup.

## 2026-11-06 — Create a persisted Audio-backed Notebook

- Added `AudioNotebookBackendComposition.createAudioNotebookWorkspace(title:pageTitle:library:workspaceURL:)` to publish a new Audio library, construct a one-page workspace with its `audio.library` module instance, save the initial snapshot create-only, load the module through the catalog, and return a `AudioNotebookWorkspaceSession` with the typed load result and next-revision coordinator.
- If workspace construction or create-only save fails after Audio resource creation, the host deletes that newly allocated library. A rollback failure returns both the workspace-publication and cleanup diagnostics.
- Focused App tests passed **7 cases**, covering creation/reload, an Audio update from the returned coordinator, and destination-collision cleanup. This first-session path is Audio-specific; other module adapters and multi-domain creation transactions remain out of scope.

## 2026-11-06 — Publish Audio module lifecycle events

- `AudioNotebookModuleAdapter` now advertises `.stateEvents` and returns a per-instance bounded stream with latest-state replay. It emits loading, loaded, cancelled, unavailable, failed, and released lifecycle states; domain edits and playback state remain outside this stream.
- Added tests for subscriber replay/order and provider-unavailable outcomes. All 7 adapter tests pass; the combined App suite count is recorded in the development report after its full focused run.

## 2026-11-06 — Back Audio module resources with versioned App storage

- Added the App-owned `AudioNotebookLibraryFileStore`, which implements the resource provider used by the Audio Notebook adapter. Resource keys/versions are UUID validated before path construction; published snapshots are immutable and new edits return a new version reference.
- The Notebook API now documents this host integration without making AudioCreation a Notebook package dependency. The App composition guide also distinguishes it from startup registration and UI, which are still absent.
- The separate App file-store suite passed 3 tests, and the existing 6 adapter tests passed in the same focused Xcode run. Notebook's package suite had separately passed 31 tests after the create-only save fix.

## 2026-11-06 — Preserve files during create-only save races

- Tightened `NotebookWorkspaceFileStore.save(..., condition: .createOnly)` to write the encoded snapshot to a same-directory temporary file and move it into the destination only after the preflight check. If the destination appears before publication, the operation reports `destinationAlreadyExists`; it does not write the new bytes over that destination.
- Added regression coverage that a repeated create-only save is rejected and the original snapshot remains loadable. `swift test --package-path 02-Packages/Notebook`: **31 Swift Testing cases passed** on macOS arm64.
- Replacement still uses atomic data replacement after in-process identity/revision checks; cross-process compare-and-swap and fsync durability are not claimed.

## 2026-11-06 — Add App-owned Audio library adapter

- Added `eMathica/AudioNotebookModuleAdapter.swift`, a host integration for Notebook module type `audio.library`. It stores one typed Notebook resource reference, requires exact resource resolution, loads immutable Audio library snapshots through an injected host provider, and supports create/restore/shared-reference copy/on-demand release.
- At the time of this initial adapter slice, it did not yet claim independent copy, dependencies, state events, or durable storage. The provider and persistence implementation remain host responsibilities. Notebook package remains free of AudioCreation dependencies. A later follow-up added bounded adapter lifecycle events; domain content events remain outside its scope.
- Added six App unit tests. `xcodebuild test -project eMathica/eMathica.xcodeproj -scheme eMathica -destination 'platform=macOS' -only-testing:eMathicaTests/AudioNotebookModuleAdapterTests` passed all six tests on macOS.
- The Notebook frontend API and design now distinguish the App-owned adapter from built-in Notebook package adapters.

## 2026-11-06 — Document public workspace and provider fields

- Added exact public field names and meanings for module descriptors, workspace edits/change sets, independent-copy identity maps, recognition sources, and public configuration/archive limits, plus typed error and state variants in `NOTEBOOK-FRONTEND-API.md`.
- Extended `validate_frontend_api_coverage.py` to include explicit public properties and public enum case names; Notebook currently has 0 missing names across 47 methods, 34 labels, 88 properties, and 107 enum cases. The check is lexical and does not replace semantic review.
- The API validator, design-set validator, and `git diff --check` passed.

## 2026-11-06 — Synchronize legacy Notebook audit status

- Reconciled `Status.md` with the recovered MathAnalysisAI source audit already documented in `NOTEBOOK-FRONTEND-API.md` and the unified backend report. Confirmed the inspected C# source files are present in the recovered checkout's nested `MathAnalysisAI.Server` project.
- Recorded the transferable patterns without claiming code reuse; the recovered Git object database remains incomplete and the legacy test suite was not run. No implementation or architecture decision changed.
- `git diff --check`: passed after the documentation update.

## 2026-11-06 — Report unregistered providers during validation

- `NotebookModuleCatalog.validate(_:)` now returns the `provider_not_registered` diagnostic instead of an empty list when an instance's module type has no registered adapter. Loading and observation keep their typed unavailable outcomes.
- Extended the existing unregistered-provider test to verify the diagnostic, load state, and terminal event together; `swift test --package-path 02-Packages/Notebook`: **31 Swift Testing cases passed** on macOS arm64.

## 2026-11-06 — Gate new dependency edges by consumer capability

- Added `NotebookModuleCatalog.validateDependencyConsumer(of:in:)` as a host preflight that requires the edge's consumer to exist and its registered adapter to advertise `.dependencies`; it does not mutate or publish a workspace.
- Kept `NotebookWorkspace.addingDependency(_:)` a structural value operation so saved graph preservation does not depend on currently registered providers. Documented host routing and the read-only gate.
- Added supported, unsupported, and unregistered-provider coverage. `swift test --package-path 02-Packages/Notebook`: **31 Swift Testing cases passed** on macOS arm64.

## 2026-11-06 — Clarify recognition cancellation and audit contract symbols

- Documented that `events(for:)` and async `cancel(requestID:)` are keyed by the request ID, that cancellation returns no result and provider events/results carry state, and that active-provider cancellation cooperation remains unverified.
- Added the repeatable API symbol/argument-label validator; at that checkpoint the Notebook contract contained all 46 public method names and 34 external argument labels. This is a lexical check, not a semantic API review.
- `python3 03-Validation/scripts/validate_frontend_api_coverage.py` passed.

## 2026-11-06 — Require independent copy identity maps

- The catalog now rejects adapter copy results whose object/resource identity maps reuse source identities or collapse multiple sources onto one destination, in addition to requiring complete maps and a distinct module-instance ID.
- Expanded the positive fixture to copy a module with both object and resource references and verify fresh mapped identities; an adversarial fixture verifies source aliasing is rejected.
- `swift test --package-path 02-Packages/Notebook`: **30 Swift Testing cases passed** on macOS arm64. `git diff --check`, package-map JSON parsing, and design-set validation also passed.

## 2026-11-06 — Enforce shared-reference copy capability

- Added `NotebookModuleCatalog.prepareSharedReferenceCopy(of:as:)`; it rejects unregistered/unsupported providers, unsupported source versions, provider validation failures, and reused instance IDs, and otherwise returns a new module-instance ID while preserving module configuration, display configuration, source/resource references, and layout. Independent-copy candidates are also rejected if they reuse the source instance ID.
- Kept workspace placement/dependency edits separate from the returned instance candidate; the catalog does not clone domain objects or publish a workspace transaction. Independent copy remains an owning-adapter operation.
- Added tests for capability rejection and value/identity preservation.
- `swift test --package-path 02-Packages/Notebook`: **30 Swift Testing cases passed** on macOS arm64.

## 2026-11-06 — Verify module object and resource restoration outcomes

- Added catalog tests for missing, duplicate, extraneous, correctly resolved, unknown, and role-mismatched object-reference results; tested the corresponding resource-set mismatch and missing/unknown/resolved outcomes.
- Updated the frontend contract to describe which resolver outcomes have direct fake-adapter coverage.
- `swift test --package-path 02-Packages/Notebook`: **29 Swift Testing cases passed** on macOS arm64.

## 2026-11-06 — Persist formula-block content snapshots

- Added Codable validation for immutable `NotebookContent` so direct decode cannot bypass duplicate block identity checks.
- Added bounded version-1 `NotebookContentArchive` for committed `NotebookSnapshot` values, preserving Document ID/revision and Formula author notation. Decode creates fresh FormulaBasis runtime identities by Formula's contract; caret positions and edit mappings must be rebuilt after reload.
- Added coverage for snapshot roundtrip, block ID and formula notation retention, fresh bases, and duplicate identity rejection through direct Codable decode.
- `swift test --package-path 02-Packages/Notebook`: **28 Swift Testing cases passed** on macOS arm64. Archive codecs do not publish files; the host owns destination I/O and durability.

## 2026-11-06 — Add bounded dependency event delivery

- Added a session-owned `NotebookDependencyEventHub` that publishes host-reported source revision changes to per-consumer streams and broadcasts committed workspace graph replacement.
- Bounded streams signal `resyncRequired` on overflow and suppress subsequent events until the consumer reloads and acknowledges; streams are finished on hub close. Source observation remains the host/source adapter responsibility.
- Added tests for module, Document-entity, and versioned-resource source routing; source delivery, buffer overflow, resync acknowledgement, resumed delivery, committed workspace replacement notification, invalid capacity, and Notebook identity protection.
- `swift test --package-path 02-Packages/Notebook`: **26 Swift Testing cases passed**.

## 2026-11-06 — Route explicit source revision changes

- Added `NotebookDependencyRouter` to match host-reported module, Document entity, or resource-key revisions against workspace dependencies and emit refresh records for `.followSource` consumers in deterministic dependency order. Pinned edges are intentionally excluded; pinning remains a revision token, not captured source bytes.
- Added test coverage for follow-versus-pin routing and invalid empty revision values.
- `swift test --package-path 02-Packages/Notebook`: **26 Swift Testing cases passed**.

## 2026-11-06 — Add stable-ID workspace change records

- Added `NotebookWorkspaceChangeSet(from:to:)` for two valid values with the same Notebook identity. It reports page additions/removals/updates, module additions/removals/moves/updates, dependency additions/removals/updates, and title changes in deterministic workspace order.
- Added tests for moved IDs (including shifted neighboring placements), affected pages, inserted dependencies, no-op comparison, and cross-Notebook rejection.
- `swift test --package-path 02-Packages/Notebook`: **26 Swift Testing cases passed**.

## 2026-11-06 — Exercise Notebook author sessions through DocumentRuntime

- Added a package integration test that constructs an immutable workspace candidate, validates and publishes it through `DocumentAuthoringRuntime<NotebookWorkspace>`, verifies preview does not mutate committed content, commits explicitly, then exercises undo/redo.
- Expanded `NOTEBOOK-FRONTEND-API.md` with the interactive async author-session route while keeping DocumentRuntime out of Notebook production dependencies. The host consumes returned publications/snapshots because the current generic author runtime has no state event stream; Notebook dependency state changes have their separate `NotebookDependencyEventHub`.
- `swift test --package-path 02-Packages/Notebook`: **26 Swift Testing cases passed**.

## 2026-11-06 — Add workspace, persistence, adapter, and handwriting backend slice

- Added immutable Notebook/page/module-instance/dependency values with stable identities, validated configuration, object/resource references, ordering, and optional layout metadata.
- Added a fixed operation-local adapter catalog for capability discovery, module creation, module/configuration/display-version checks, restore capability enforcement, one-to-one object and resource reference resolution (including missing/unknown resource outcomes), load/release, observation streams, and provider-owned independent copies. Regular copies retain shared object/resource references. Adapter load is cooperatively cancellable; late results are rejected and released when supported.
- Added versioned bounded workspace and Document snapshot JSON archives plus a URL-directed local snapshot store for create-only save, revision-checked atomic replacement, reload, copy, and guarded delete. Atomic visibility is not fsync durability; no cross-process lock or Document multi-partition transaction is provided.
- Kept Notebook production dependencies at DocumentModel/Formula; host-side DocumentRuntime history is exercised by the test target without adding a production runtime dependency.
- Added independently archived raw strokes and recognition request/state/provider/candidate types. The explicit unavailable provider returns no candidate. A confirmation record must match candidate identity before expression source can be handed to an external Formula/Expr route.
- Added deterministic coverage that the unavailable provider returns `.unavailable`, emits one matching terminal event, and accepts cancellation when it has no active work.
- Corrected a page rename defect that had replaced the workspace title.

### Verification

- `swift test --package-path 02-Packages/Notebook`: **26 Swift Testing cases passed**. Coverage includes structural operations, dependency removal policy, adapter create/load/state-event forwarding/cancellation and late-result release/unavailable/restore-capability rejection/object and resource resolution/independent copy, archive and snapshot identity/revision round trips, local save/reload/revision and same-revision mutation rejection/copy/delete, history undo/redo/stale revision, change-set stable IDs/order, module/entity/resource follow-source routing, event delivery/resynchronization, workspace replacement notification, raw stroke round trip, unavailable-provider terminal event/cancel behavior, confirmation identity checks, and direct Codable validation.
- `git diff --check`: passed. `python3 03-Validation/scripts/validate_design_set.py`: passed; acyclic graph, 68 allowed edges, 26 detailed designs/packages, 999 valid local links.
- No App, UI, real provider, cross-process file, fsync durability, or live domain-adapter behavior was exercised.

## 2026-11-06 — Allow host-supplied adapters in App composition

- `AudioNotebookBackendComposition` now accepts additional `NotebookModuleAdapter` values and combines them with its required Audio adapter in the operation-local catalog. Duplicate module type IDs fail at catalog construction instead of silently replacing a provider.
- App tests verify supplemental adapter descriptor discovery/instance creation and duplicate `audio.library` type rejection. The latest focused `AudioNotebookLibraryFileStoreTests` action passed **9 tests**.
- This makes the host composition extensible without implementing adapters for calculator packages outside this task; Plane/Data adapters are still not supplied.


## 2026-11-06 — Add structured table and mind-map editing

- Added immutable rectangular table row/column insertion/removal and cell replacement, with guards against ragged rows and deleting the final row/column. Added mind-map node insertion/replacement/movement and subtree deletion, preserving graph integrity without introducing auto-layout.
- Added page-level table/mind-map replacement that preserves the common canvas object's identity and spatial/group metadata. Direct Codable decoding now validates standalone table shape and mind-map graph constraints.
- Updated API and UI scenario documentation with operations, boundaries and failures.
- Validation: `swift test --package-path 02-Packages/Notebook` passed **63 tests**, including invalid direct-decode rejection, rectangular shape preservation, graph-cycle rejection, subtree semantics, and canvas identity/spatial preservation.

## 2026-11-06 — Exercise the complete math-board authoring loop

- Expanded `canvasEditHistoryAndWorkspaceArchiveCloseTheAuthoringLoop` from isolated ink/formula/text/shape values to an integrated page with multiple strokes, Formula editing, text replacement, shape transform, table growth, mind-map node replacement, and a media resource reference.
- The test commits the combined immutable page candidate through `DocumentHistory`, archives/reopens the workspace, checks all stable canvas IDs, payload edits and spatial state, then verifies undo restores the original ink/formula/table and redo restores the final page.
- Validation: `swift test --package-path 02-Packages/Notebook` passed **63 tests**; the integrated acceptance case runs within the page-canvas suite.


## 2026-11-06 — Verify mixed canvas through the workspace file store

- Added a filesystem integration test that saves and reloads a real versioned workspace snapshot containing handwriting, Formula, text, shape, table, mind map, media reference, and an embedded Plane module. It verifies Document/revision/workspace identity, canvas object IDs/transforms, payload values, module placement/reference, and resource closure after actual file I/O.
- Updated the frontend API's persistence evidence to distinguish this mixed-payload file-store integration from codec-only roundtrips.
- Validation: focused `workspaceFileStoreReopensMixedCanvasObjectsAndEmbeddedModule` passed; full Notebook package suite passed **64 tests**; Notebook and test targets also compiled for arm64 iOS 18 Simulator.


## 2026-11-06 — Keep mind-map graph edits linear in graph size

- Replaced repeated ancestry rescans in cycle validation with completed-path tracking, and replaced repeated whole-node-list scans in subtree deletion with a child index plus breadth-first traversal. Both operations now process each node/edge a bounded number of times.
- Added a 10,000-node chain regression covering successful validation, cycle creation rejection, full-root removal, and half-subtree removal.
- Validation: the focused deep-chain test passed in 0.032 seconds; the full Notebook package suite passed **65 tests**, and Notebook/test targets built for arm64 iOS 18 Simulator.


## 2026-11-06 — Publish a host-injected media resource capability

- Added public `NotebookMediaResourceProvider`, `NotebookMediaAsset`, resolution/diagnostic values, and typed resource errors to the Notebook package. A future UI host can import, resolve, restore, and remove media through an injected async capability without depending on App-internal storage types or filesystem URLs.
- Adapted the App's embedded media file store to the protocol and changed the frontend guide examples to use an injected provider value. The App integration test now exercises calls through `any NotebookMediaResourceProvider`.
- Validation: Notebook package passed **65 tests**; focused App media-provider test passed; API coverage now reports zero undocumented methods, labels, properties, and enum cases; design-set validation passed.


## 2026-11-06 — Reject location-shaped resource identities

- `NotebookResourceReference` now rejects URL-like and absolute path key/version values during direct construction and Codable decoding. This enforces its stable owner-key contract so temporary filesystem locations cannot be persisted as cross-session resource identity; relative opaque keys remain provider-defined.
- Added direct construction/decode regression coverage for valid opaque IDs, absolute paths, URL keys, and URL versions.
- Validation: `swift test --package-path 02-Packages/Notebook` passed **66 tests**.
