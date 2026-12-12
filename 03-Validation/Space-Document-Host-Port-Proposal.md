# Space Document Host Port Proposal

Status: **APPROVED WITH CONDITIONS; BOUNDED IMPLEMENTATION RECORDED 2026-10-26**. The implementation below records the approved API/dependency migration. Archive schema and D03 status remain unchanged.

## Decision requested

Approve, reject, or revise the proposed boundary for moving Space document panels, sandbox access, and file I/O to the eMathica App host while leaving Space responsible for its author snapshot, domain codecs, restore validation, and Document acknowledgement.

The user approved `DocumentPartitionPayload` in DocumentModel and the App-host direction. The narrow transfer contract is now implemented; evidence and remaining limits are recorded at the end of this proposal.

## Evidence and invariants

- `SpaceFeatureHomeView` currently owns `NSOpenPanel`, `NSSavePanel`, security-scoped folder access, and document feedback.
- `SpaceSpatialPointStore` owns `DocumentHistory<SpaceDocumentContent>`, Space/Geometry partition codecs, archive candidate validation, restore installation, and calls to `DurableFilePublisher`.
- `DurableFilePublisher` owns coordinated disk reads/writes, archive envelope encoding/decoding, expected-snapshot conflict checks, atomic replacement and durability receipt creation.
- `DocumentHistory.acknowledgeSave` requires the receipt to match the captured destination, document, revision and operation and to report `.fileAndDirectorySynced`.
- A successful decode or encode alone must not install a restore or mark a revision saved. Restore is installed only after Space and Geometry candidates validate. Failed open retains the old author state.
- Save captures the committed revision before encoding. If newer edits occur while publication is in flight, acknowledging the captured revision must leave those newer edits dirty.
- Existing opaque partitions must continue to round-trip unchanged.

## Recommended boundary

1. Introduce a storage-mechanics-neutral partition transfer value in `DocumentModel`, under a name such as `DocumentPartitionPayload`:

   ```swift
   public struct DocumentPartitionPayload: Equatable, Sendable {
       public let identifier: String
       public let contentType: String
       public let version: UInt32
       public let bytes: [UInt8]
   }
   ```

   `Persistence.PartitionPayload` can remain the current archive-facing type, or become a deprecated type alias if source-compatible after implementation review. This value is only a typed transfer DTO; archive encoding, byte limits, schema compatibility, admission policy, and file I/O remain outside DocumentModel.

   **Ownership impact requiring review:** `Persistence/Design.md` §18 currently identifies `PartitionPayload` as a DRAFT Persistence API. The proposal intentionally separates the neutral transfer value from the archive adapter type; it changes that current ownership statement and must update the Persistence design if approved. It must not make DocumentModel depend on Persistence.

2. Add a read-only projection on the existing non-forgeable `DocumentSaveCapture` in DocumentRuntime. The proposed metadata contains only `destination`, `documentID`, `revision`, and `operationID`; callers cannot construct a capture from that projection.

3. Change `GeometryPersistence`'s public archive-admission value boundary to accept/return the neutral `DocumentPartitionPayload` (and `DocumentSnapshot<[DocumentPartitionPayload]>`) instead of leaking `Persistence.PartitionPayload`. GeometryPersistence remains responsible for Geometry decoding/admission. Its target may still depend on Persistence for low-level archive limits or codecs where needed; SpaceFeature must not directly import Persistence. Keep compatibility overloads/type aliases only where compilation proves they preserve existing consumers.

4. Add a Space-owned App-host port in `SpaceFeatureApple`. The names below are illustrative and remain subject to review:

   ```swift
   @MainActor
   public protocol SpaceDocumentHost: AnyObject {
       func chooseAndReadDocument() async throws -> SpaceOpenedDocument?
       func chooseSaveDestination(for currentURL: URL?) async throws -> SpaceDocumentDestination?
       func publish(
           _ request: SpaceDocumentSaveRequest,
           to destination: SpaceDocumentDestination
       ) async throws -> DocumentSavePublicationReceipt
       func releaseFeatureAccess()
   }
   ```

   `SpaceOpenedDocument` carries the selected URL, destination identity, decoded `DocumentSnapshot<[DocumentPartitionPayload]>`, and an opaque access lease. The host keeps the lease alive while that document is active. Space retains the old lease until a newly read archive passes Space/Geometry validation and installs successfully; on failure, the candidate lease is released and the old document remains active.

   `SpaceDocumentDestination` carries the URL and host-normalized `SaveDestinationIdentity`. `SpaceDocumentSaveRequest` carries the encoded partition snapshot, the capture metadata projection, and the exact expected previously stored snapshot. Its implementation privately retains the real `DocumentSaveCapture` so Space can acknowledge only the request that produced the receipt.

5. Add a `DurableFilePublisher` overload consuming the transfer snapshot plus capture metadata. The App host maps the neutral DTO to the archive-facing `Persistence.PartitionPayload` value, publishes through `PersistenceFileSystem`, and returns the existing formal `DocumentSavePublicationReceipt`. The publisher checks metadata against the snapshot and normalized destination, preserves current coordination/conflict/durability behavior, and Space passes the receipt and original request to `DocumentHistory.acknowledgeSave`. The existing capture-based publisher can remain available to current consumers until migration is complete.

6. The App supplies a macOS `SpaceDocumentHost` implementation. Only that host owns AppKit panels, security-scoped URL lifetimes, archive envelope reads/writes, and `PersistenceFileSystem`. It maps archive partition values to/from the neutral transfer DTO; it does not decode Space or Geometry domain partitions. `ContentView` injects it into `SpaceFeatureHomeView`. Space keeps its dirty-document confirmation and user-facing operation feedback, but has no AppKit panel or filesystem adapter code.

## Proposed dependency changes

```text
eMathica App ──> SpaceFeatureApple ──> SpaceFeature + Document + Canvas + math/UI packages
      │
      └────────> PersistenceFileSystem ──> Persistence ──> Document
SpaceFeature ──X──> Persistence / PersistenceFileSystem
```

- Add the App's direct `Persistence` and `PersistenceFileSystem` product dependencies in the Xcode project.
- Remove production-target direct `Persistence` / `PersistenceFileSystem` dependencies from SpaceFeatureApple after `GeometryPersistence` no longer exposes Persistence types. Keep any needed Persistence dependency test-only only where current fixtures directly test the envelope/publisher; prefer moving publisher conformance tests to the host/integration target.
- Update the package map only after the DTO owner and public port have been reviewed. The package map has been updated to the verified App-owned `PersistenceFileSystem` edge; see the dated implementation record below.

## Trade-offs and alternatives

| Option | Result | Assessment |
|---|---|---|
| Keep `PartitionPayload` in Persistence and expose it through Space's host port | Minimal code movement, but Space's public API still depends on a package it is forbidden to import | Reject: does not resolve the boundary conflict |
| Pass raw archive bytes from App to Space | Space must parse or encode Persistence's envelope, or App must interpret Space's domain partitions | Reject: assigns the envelope/codec to the wrong owner and weakens the intended division |
| Put a neutral partition transfer DTO in DocumentModel, migrate GeometryPersistence's public admission values to it, and keep envelope/file operations in Persistence/App | Space and App exchange typed domain-neutral payloads; GeometryPersistence continues to own Geometry admission; Persistence/App own the archive | Recommend for review; changes the current DRAFT owner of the partition transfer value and requires a compatible GeometryPersistence API migration plus a DocumentRuntime metadata projection |

## Migration and verification gates

After approval, migrate in small steps and retain current behavior at each step:

1. Add the neutral transfer DTO and DocumentRuntime capture metadata projection; test existing Persistence API compatibility.
2. Migrate GeometryPersistence admission inputs/outputs to the neutral DTO and prove identical admission/freshness/opaque preservation semantics.
3. Add the publisher overload and prove same-document/revision/operation/destination receipt matching, conflict rejection, and durability status remain unchanged.
4. Inject the App host, move panels/security-scoped access there, and remove Space production imports of Persistence.
5. Test failed open preservation, successful open lease replacement, canceled panels, Save As folder scoping, symlink containment, expected-snapshot conflicts, Save As from a stale session, and edits made during an in-flight save.
6. Build the integrated eMathica App and verify open/save/reopen in a real isolated App window. Close and verify the isolated process after the check.
7. Update Space Design/Status, Persistence Design, Geometry Design, the package map and D03 decision status with the verified scope. Do not promote D03 beyond `VERTICAL_SLICE_VALIDATED` or call the archive format final.

## Review boundary

Approval is requested only for the proposed DTO ownership and host-port direction. It does not approve a final `.emathica` format, a general-purpose storage API, cross-platform file handling, or broader D03 freeze claims.


## 2026-10-26 implementation record (bounded; D03 unchanged)

Implemented the reviewed direction: `DocumentPartitionPayload` is owned by DocumentModel; receipt ownership remains DocumentRuntime; SpaceFeatureApple defines the host port and retains the original capture; eMathica App owns the macOS adapter and directly links Persistence and PersistenceFileSystem; Persistence/GeometryPersistence perform their explicit conversions. SpaceFeatureApple production no longer imports Persistence or PersistenceFileSystem.

Security-scope lifecycle: the App lease activates with the original panel URL, is retained by the candidate/current destination, and stops access in deinit. An in-flight App publication retains the destination. Space replaces an active destination only after successful receipt acknowledgement, and replaces an open candidate only after all validation succeeds. Failed publication or restore does not mutate the active Space state.

Verification performed: SpaceFeature (71), Geometry (45), and Persistence (12) package tests passed; the integrated eMathica macOS Debug build succeeded; isolated real-window Save As to `/private/tmp/space-port-roundtrip.emathica`, Open of that file, and Save of the opened file all reported success. The temporary archive was removed and the exact isolated app process was closed. A second real-window pass saved and reopened `z=x²+y²`; the formula and `40×40 grid · 3,200 triangles` appeared after reopen. This was a same-process reopen, not a cold launch.

This validates the persistence host port only. D03 remains `VERTICAL_SLICE_VALIDATED`; no final wire schema, all-platform durability claim, Sampling contract, or device interaction acceptance is implied.

Follow-up invariant: before acknowledging a publication, Space checks that the returned destination identity matches the destination retained by the original save capture. A mismatch is rejected before any document state changes. This hardens the host-port boundary without changing the receipt owner or D03 scope.
