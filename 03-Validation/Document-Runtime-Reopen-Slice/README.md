# Document runtime / Persistence reopen slice

Decision states remain in the [canonical architecture status table](../Architecture-Decision-Status.md).

This validation package consumes the production Document, Persistence, Notebook, Formula,
MathSemantics, Geometry and (in tests) FormulaUI / PlaneFeature packages. It does not import the old
prototype targets. `TypedPartitions` is a two-payload host composition for the experiment;
it is not a proposed universal mathematical DTO or the final Document partition API.

The separate `SymbolPersistenceProbe` executable and `run_symbol_reopen.py` exercise a
domain-side stable scope/declaration mapping. The host supplies the expected persisted scope
owner when decoding; the producer exits before a verifier process decodes, restores fresh
MathSemantics identities, validates Expr/Condition references and re-encodes the archive.
See [the integration report](../Semantic-Symbol-Identity-Persistence-Integration.md) and
`Results/symbol-cross-process-reopen.json`. This remains a validation codec, not a production
schema or a global symbol registry.

The `GeometryPersistenceProbe` is a separate producer/verifier executable pair for the formal
Geometry point/circle value. It checks same-document copy in `Results/geometry-cross-process-reopen.json`
and D1→D2 closed-subgraph copy in `Results/geometry-cross-document-copy.json`. The cross-document
producer writes only D2's typed snapshot/archive and exits; a fresh verifier restores owner-qualified
`EntityID` references without D1, checks rewritten references and delete/missing-reference behavior,
then re-encodes. The codec is host-composed and does not change Persistence's opaque-payload boundary.

The bounded D04 V1/V2 compatibility experiment is documented in
[D04 Version & Unknown Content First Slice](../D04-Version-Unknown-Content-First-Slice.md). It adds
only validation-local readers, fixtures, and a narrow migration over the existing experimental
envelope. Run the independent-process durable downgrade/resave and migration/reopen path with
`Scripts/run_d04_compatibility_process_probe.sh` after building this package; it does not define a
production `.emathica` schema.

A stores `PartitionPayload` arrays, decoding on active reads and encoding edited partitions.
B stores the two immutable typed values and serializes at the Persistence boundary.
C was added after A's repeated decoding cost and B's unknown-partition installation failure
were reproduced. It adds only an opaque unknown byte carrier to B. Unknown impact blocks
all edits in this limited harness; no lazy/inactive cache or resource inference exists.

`FixtureCodecs.swift` provides temporary tagged JSON domain codecs for fair runtime comparison.
This is not a production Formula wire codec or a replacement of the LaTeX-like research direction.
The initial Plane payload fixture rejected Symbol-bearing Expr because runtime scope/declaration
tokens were not persisted. The later controlled semantic identity integration adds a host-owned
stable-reference mapping; it restores correspondence into fresh runtime identities without making
Persistence understand symbols. Symbol-free exact values also round-trip structurally without evaluation.

## Run

From the repository root (Swift 6.2+):

```sh
export CLANG_MODULE_CACHE_PATH=/private/tmp/emathica-d03-modulecache
export SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/emathica-d03-modulecache
swift test --disable-sandbox --package-path 03-Validation/Document-Runtime-Reopen-Slice --scratch-path /private/tmp/emathica-d03-build --cache-path /private/tmp/emathica-d03-cache
swift build -c release -debug-info-format none --disable-sandbox --package-path 03-Validation/Document-Runtime-Reopen-Slice --scratch-path /private/tmp/emathica-d03-release --cache-path /private/tmp/emathica-d03-cache
```

Run the semantic identity cross-process proof separately:

```sh
swift build --product SymbolPersistenceProbe --disable-sandbox --package-path 03-Validation/Document-Runtime-Reopen-Slice --scratch-path /private/tmp/emathica-d03-build --cache-path /private/tmp/emathica-d03-cache
python3 03-Validation/Document-Runtime-Reopen-Slice/run_symbol_reopen.py /private/tmp/emathica-d03-build/out/Products/Debug/SymbolPersistenceProbe
swift build --product GeometryPersistenceProbe --disable-sandbox --package-path 03-Validation/Document-Runtime-Reopen-Slice --scratch-path /private/tmp/emathica-d03-build --cache-path /private/tmp/emathica-d03-cache
python3 03-Validation/Document-Runtime-Reopen-Slice/run_geometry_reopen.py /private/tmp/emathica-d03-build/out/Products/Debug/GeometryPersistenceProbe
```

Use the built executable path reported by your SwiftPM build system; the recorded Apple
Swift 6.4 swiftbuild path is `/private/tmp/emathica-d03-release/out/Products/Release/ReopenBenchmark`:

```sh
python3 03-Validation/Document-Runtime-Reopen-Slice/run_measurements.py --binary /private/tmp/emathica-d03-release/out/Products/Release/ReopenBenchmark
python3 03-Validation/Document-Runtime-Reopen-Slice/summarize_results.py
```

The runner writes archives to a temporary directory, lets the producer exit, and invokes a
new verifier process which reads disk bytes and genuinely decodes fresh runtime values. It
compares document/block raw identities, saved revision, canonical author-notation bytes and
exact semantic-structure bytes. The verifier also re-encodes its newly decoded typed snapshot;
the runner compares the full original/re-encoded archives byte for byte. FNV fingerprints
are supplementary experiment checks, not cryptographic integrity guarantees. Archives are removed after the run; numerical evidence
is retained under `Results/`.

Latency runs are sequential: three warmups, 21 samples, median/p95; tiny getters/publication
use batches documented in JSON. Each memory observation comes from a separate optimized
process; five runs per candidate/size. The C unknown run adds a 1 MiB opaque payload and is
read-only. The C memory shim samples live heap, resident bytes and process RSS high-water;
only its Apple implementation has run. JSON results retain all observations.

Snapshot publication times include the existing synchronous `DocumentHistory` comparison/history
update, not actor hops, whole-document validation or final app transactions. Disk write/fsync latency,
crash durability, malicious-domain-JSON depth safety and full D04 compatibility are outside this slice.
