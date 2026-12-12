# Document typed partition interface experiment

Status: **prototype only; not product source and not an accepted public API**.

This experiment tests one narrow question: can a Swift caller use a `PartitionKey<Value>` to read and replace immutable typed values while Document stores only stable partition metadata and opaque payload bytes, and can unknown partitions survive decode/re-encode without their domain codec?

The experiment currently provides:

- Generic typed keys with stable identifier, type identifier, schema version and an explicitly injected `Sendable` codec.
- Immutable `Sendable` snapshots. Replacing a value returns a new candidate and leaves prior snapshots readable.
- A `Codable` transport envelope for opaque partition bytes. The envelope does not use Swift type names as persisted identifiers.
- A `PartitionDocument` actor that serializes commits and rejects a stale base revision. Its async return of `PartitionSnapshot` also makes Swift 6 check that snapshots are `Sendable` across the actor boundary.
- Swift Testing cases for typed read/write, snapshot immutability, type/schema mismatch, unknown payload round-trip, duplicate identifiers and stale commit rejection.

It does not establish schema migration, cross-platform compilation, resource leases, observation ordering, editor previews, result basis acceptance, atomic filesystem publication, or performance. JSON exists only in the test codecs; the model accepts any injected codec. The experiment supports actor-isolated writes and immutable `Sendable` reads as the current Swift-facing concurrency contract; actor-per-document storage and its performance remain to be measured.

Run with the available Swift toolchain:

```sh
swift test --disable-sandbox --scratch-path /private/tmp/emathica-document-swiftpm
```

The isolated scratch path avoids writing Swift/Clang caches outside the authorized workspace. Five tests passed on Apple Swift 6.4, macOS 14 target, 2026-10-07.
