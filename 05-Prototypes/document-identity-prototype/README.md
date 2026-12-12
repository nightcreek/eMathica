# Document Identity Prototype

This is an isolated SwiftPM experiment for D01, not a product Package or frozen API. It asks whether stable document/entity identity can be composed with a Geometry reference contract without making Geometry import Document.

**Evidence correction:** this early experiment stores `references` in `IdentityRecord` only to exercise identity remapping. That array is not an accepted relationship authority and does not prove that a real Geometry or Notebook payload can be rewritten. The later [Document Foundation prototype](../document-foundation-prototype/README.md) removes references from the identity record and verifies extraction/remapping against domain-owned payloads.

The package separates three targets:

- `DocumentIdentityPrototype` defines typed `DocumentID` and `EntityID`, an immutable document-scoped identity index, reference diagnostics, copy/remap, archive/reopen, and a small undo probe.
- `GeometryReferenceContract` defines generic point references constrained only by `Hashable`, `Codable`, and `Sendable`. It has no dependency on the Document target or its identity module.
- `IdentityGeometryIntegration` specializes the generic Geometry key with `EntityID`, modeling where the product host can compose both sides.

The tests cover document scope, internal-reference remapping during copy, preserving external/missing references, archive/reopen identity, identity restoration after undo, collision rejection, and the generic Geometry integration. Copying a subset preserves references outside the subset and missing references as explicit IDs; that is a prototype policy, not a settled product rule.

Run on the available Apple Swift toolchain with:

```sh
swift test --disable-sandbox --scratch-path /private/tmp/emathica-identity-swiftpm
```

The six tests passed with Apple Swift 6.4 on macOS 27 SDK in this workspace. The prototype does not validate real Geometry payloads, Document transactions, deletion UX, migration formats, persistence publication, collaboration, non-Apple targets, or performance. In particular, `EntityID` is scoped by the identity snapshot that resolves it; this does not decide whether final IDs are globally unique or document-local on disk.
