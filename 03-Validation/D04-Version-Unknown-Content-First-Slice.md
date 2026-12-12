# D04 Version & Unknown Content First Slice

Date: 2026-10-10. This is an isolated compatibility validation slice. It does not freeze the
`.emathica` schema or promote fixture JSON into a production wire format. The canonical decision
state is maintained in the [Architecture Decision Status table](Architecture-Decision-Status.md).

## Result

Historical prototype snapshot (2026-10-10): `D04_VERSION_UNKNOWN_CONTENT_FIRST_SLICE_READY` was met for the bounded V1/V2 scenarios below.
The executable validation model demonstrates compatibility decisions, opaque preservation,
durable resave/reopen, and one explicit migration. The initial status review classified that
evidence as `PROTOTYPED`. Later formal admission integration and its independent review advanced
the current canonical status to `VERTICAL_SLICE_VALIDATED`; see the current [Architecture Decision
Status](Architecture-Decision-Status.md). The historical prototype test results and validation
schemas below remain unchanged and are not production schema claims.

The proof uses the existing formal `SnapshotArchive` envelope (experimental envelope version 0)
and injected validation-only codecs. The V1/V2 values below are validation schemas inside that
envelope, not a production container or a proposed final manifest.

## Audited boundaries

| Layer | Current fact | Used here |
|---|---|---|
| Formal Persistence API | `PartitionPayload` stores identifier, content type, version, and bytes. `SnapshotArchive` bounds and frames payloads but does not understand their domain meaning. | Reused for archives, size checks, disk decode, and descriptor retention. |
| Validation domain codecs | `ReopenSupport` codecs remain validation-only. A separate formal `GeometryPersistence` integration codec now exists; neither codec freezes a wire contract. | Validation model uses its bounded V1-known codecs; the production admission slice is documented below. |
| Durable publisher | `DurableFilePublisher` is a validation adapter over formal Document capture/receipt/acknowledgement and current filesystem primitives. | Used for durable publication; not described as a production Persistence API. |
| D04 envelope/index | V1/V2 manifest/index types, future tags, resource declarations, and migration remain local to `ReopenSupport`. | Compatibility experiment only; not promoted to a production schema. |

## Validation schemas

Both schemas use the current `SnapshotArchive` envelope. The validation index has
`manifestVersion = 1` and an explicit `documentSchemaVersion`.

| Property | V1 | V2 |
|---|---|---|
| Notebook | Known Formula author-content codec | Same supported payload; future Formula tag can be added |
| Geometry | V1 typed points/circles codec | Adds an unknown `futureField`; descriptor version remains 1 for unknown-field testing |
| Future partition | Absent | `future.partition`, content type `org.future.integration.payload`, descriptor version 2, arbitrary non-JSON bytes |
| Resource relation | None | Index explicitly says `future.partition` owns/references `resource.future-1`; raw resource bytes have descriptor version 3 |
| Document schema | 1 | 2 |
| Semantic identities | Host-mapped scope/declaration references | Same payload, so downgrade/resave must retain declaration correspondence |

The differences are structural, not just a version-number change. The experiment separately
adds an unknown Formula node tag to a known Notebook payload.

## Eligibility and disposition

`D04CompatibilityAssessment` keeps these questions separate:

- `canReadKnownContent`
- `editablePartitionIdentifiers`
- `canResaveEntireArchive`
- `opaquePartitionIdentifiers`
- dispositions including `supported`, `preservedOpaque`, `readOnly`, `migrationRequired`,
  `incompatible`, and `unsafeToResave`

The V1 reader decodes only payloads whose identifier, content type, and codec version match a
supported V1 descriptor. Unknown partition payloads are not passed to a domain decoder. Their
identifier, content type, version, and bytes remain in the immutable snapshot.

### impactUnknown

**Independent case:** The understood index declares V2's unknown partition independent of
known editable content, and its resource manifest is complete. V1 reads the supported Notebook,
Geometry when no future field is present, and symbol-bearing semantic payload; it may edit the
Notebook and resave the whole archive. The V1 edit changes only Notebook bytes. The unknown
partition, resource, future Geometry field when present, and symbol reference payload remain
byte-for-byte unchanged.

**Unknown relationship case:** If the index says relationships are unknown, or the index itself
has an unknown impact-policy field, V1 can read its known content but enters read-only mode. It
rejects the edit proposal and reports `unsafeToResave`; byte retention alone is not taken as
proof that edits are safe.

## Known partition with unknown content

The selected policy is **preserve the complete raw partition opaque and deny edits to that
partition**. For the V2 Geometry payload, V1 sees the unrecognized `futureField`; it does not
partially decode and re-encode the known subset. The original descriptor and bytes are retained.
An independent Notebook edit remains eligible and a durable resave retains the Geometry payload
exactly. This intentionally sacrifices Geometry typed editing for this V1 session.

If a compatibility-index field is unknown, its impact meaning is not inferred: known content
may be read, but edit and full resave are blocked. Explicit migration rejects unknown index fields
instead of silently dropping them.

## Unknown Formula node/tag

The V2 test adds a `futureIntegral` tag inside the Notebook Formula payload. V1 preflights the
tag, does not invoke the Notebook/Formula decoder for that payload, retains the whole partition
opaque, and removes Notebook from the editable set. No node is dropped, replaced by empty content,
or mapped to a default. Other known content can be independently eligible when its descriptor and
impact/resource closure are understood.

## Downgrade and process-level resave

The required lifecycle ran as distinct executable processes against a real temporary file:

```text
V2 seed process
→ V1 reopen/read
→ edit known Notebook Formula and commit Document revision 1
→ same-directory temp write, file sync, atomic replace, parent-directory sync
→ matching publication receipt and Document acknowledgeSave
→ process exits
→ new V2 verifier decodes the published archive
```

Observed Release output:

```text
seed-v2 revision=0
v1-resaved revision=1 bytes=5648 durable=published(fileAndDirectorySynced)
v2-reopen revision=1 unknown=preserved field=preserved symbols=restored
```

The V2 verifier confirmed the V2 document schema stayed at 2, the future partition descriptor
and bytes stayed exact, the resource bytes stayed exact, the future Geometry field/payload stayed
exact, the known Formula edit was present, and the semantic Symbol references restored with D01
correspondence. This is **opaque-preserving resave**, not a conversion to V1. A request to
downgrade schema 2 to 1 without a named migration returns `migrationRequired`; no automatic field,
node, or partition deletion path exists.

## Explicit migration

The only implemented migration is a narrow immutable `V1 → V2` candidate transformation:

- caller supplies `from = 1`, `to = 2`;
- V1 index and Geometry descriptor must match, and unknown index fields reject migration;
- a new candidate adds `coordinateModel = "exact-rational-v2"` and advances its Document revision;
- Notebook, Geometry object IDs/references, and semantic declaration payload are preserved;
- the source snapshot and source bytes remain unchanged;
- migration output is bounded by `SnapshotArchive.encode` before publication.

An injected failure before atomic replace left the old V1 archive byte-for-byte intact and reopenable.
The success path published the candidate with a durable receipt; a fresh verifier reopened schema 2,
the new Geometry field/version, and the same symbol declaration correspondence. This is one migration,
not a general migration engine.

## Resource closure

The V2 manifest associates `resource.future-1` with the unknown `future.partition` owner. V1 may
claim full-archive resave only when the manifest is understood and complete and both owner and
resource payloads are present. Incomplete manifests, missing resource bytes, or unknown impact
relationships preserve read access to known content but set `readOnly` and `unsafeToResave`.
The safe case preserves payload and referenced resource bytes together. No resource-sidecar
transaction or general resource resolver was added.

## D01 / D03 invariants

- Geometry object owner/EntityID/reference data are retained verbatim in the unknown-field case;
  the explicit migration changes only the schema field/version and compares the serialized
  points/circles reference arrays with the V1 source.
- `plane-expression-with-scope` is retained byte-for-byte through downgrade/resave and migration;
  the fresh verifier restores repeated references to the same new runtime declaration and keeps
  same-name distinct declarations separate. Runtime scope basis is newly restored, not persisted.
- Active known values remain typed when admitted. Unknown content uses only the narrow opaque
  payload carrier. Persistence continues to frame bytes without interpreting Geometry, Formula,
  Expr, symbols, or resource relationships.
- No D01/D03 status or contract file was modified.

## Evidence matrix

| Scenario | Open/read known | Known edit | Full resave eligible / executed | Future data preserved | Result |
|---|---|---|---|---|---|
| V2, independent unknown partition + complete resource closure | Yes | Notebook: yes | Yes / **durable cross-process resave passed** | Yes; exact payload descriptor/bytes and resource bytes | `supported`, `preservedOpaque`, `migrationRequired` (schema still V2) |
| V2, relationship impact unknown | Yes | No | No / rejected before publication | Source snapshot remains available; no destructive resave attempted | `readOnly`, `unsafeToResave` |
| V2, known Geometry payload with unknown field | Yes; Geometry remains opaque | Notebook: yes; Geometry: no | Yes / preserved during durable independent Notebook resave | Yes; Geometry descriptor and bytes exact | `preservedOpaque` |
| V2, Formula payload with unknown node tag | Other recognized payloads: yes | No implemented V1 edit target remains in this fixture | Archive may be carried without destructive interpretation; no changed resave was claimed | Yes; full Notebook payload exact | `preservedOpaque` |
| V2, unknown impact field in compatibility index | Yes | No | No / rejected | Index bytes retained; no resave attempted | `readOnly`, `unsafeToResave` |
| No recognized typed partition | No | No | Not applicable | Raw opaque payloads remain in candidate snapshot | `incompatible`, `preservedOpaque` |
| V1 → V2 explicit migration | Yes | Migration creates new candidate | Yes / durable publication passed | IDs/declaration correspondence retained | explicit migration supported |
| V2 → V1 without explicit migration | Read decision remains separate | No implicit downgrade | No | No data is removed | `migrationRequired` |
| Unknown resource relation / absent or incomplete bytes | Yes | No | No / rejected | Available bytes remain in source candidate | `readOnly`, `unsafeToResave` |

## Verification (prototype snapshot, 2026-10-10)

- D04 targeted compatibility tests: 7 passed.
- Full `Document-Runtime-Reopen-Slice` Swift test package: 35 tests passed across 8 suites.
- Release `D04CompatibilityProbe` build: passed.
- Separate-process V2→V1 edit/resave→V2 reopen: passed.
- Separate-process V1→V2 explicit migration/publication/reopen: passed.
- Pre-replace migration fault: source bytes unchanged; V1 reopen remained valid.
- D01 identity proof: stable owner-local references preserved; no name-based reconstruction.
- Formal Persistence/Document/Formula/Geometry APIs and architecture status files: unchanged.

## Scope limits and next smallest blocker

This evidence covers only the current experimental envelope and one validation V1/V2 schema pair.
It does not validate arbitrary future versions, production Formula codec, all domain node tags,
unknown-field preservation for every index/partition shape, Windows, cloud/collaboration, or
multi-file atomic resources. It does not freeze compression, container, or migration APIs.

At the time of this prototype snapshot, the next smallest D04 step was to connect compatibility
admission to formal Persistence/Document integration with one typed domain and one opaque
partition. That follow-up slice is recorded below; this historical prototype evidence is not itself
the production integration evidence.

## Production compatibility admission vertical slice (2026-10-10)

The first formal consumer is `GeometryPersistence`, a separate integration target in the Geometry
Package. It consumes real `GeometryContent<EntityID>`, formal `PartitionPayload`,
`DocumentHistory`, `SnapshotArchive`, and the D03 publication capture/receipt contract. Geometry core
remains independent of Document/Persistence.

Persistence now returns four behavior classifications: `typedKnown`, `opaquePreserved`,
`unsupportedRequired`, and `incompatible`. It separately reports decode, preserve, edit, and
full-resave eligibility. Admission is bound to the exact archive snapshot and integration evidence;
changed payload/descriptor/resource/evidence makes the old result stale. No global capability flag
or schema registry was introduced.

The Geometry integration record supplies required partition identifiers, relationship impact,
resource requirements/manifest completeness, and its conservative unknown-field policy. Entity
reference summaries are compared with the concrete edited `EntityID`; an intersection is
`knownAffected`, while a complete non-intersecting summary can establish independence for that edit.
The Geometry codec decodes only its exact supported descriptor and shape. A future field causes the
whole Geometry payload to remain opaque; malformed known content is classified incompatible.
Persistence does not infer Geometry relationship or resource semantics.

### Edit and resave cases

- **Independent opaque partition with complete resources:** the host admitted typed Geometry plus
  opaque `future.partition`; a point-coordinate edit committed a new typed snapshot while retaining
  the opaque descriptor, bytes, and resource payload. Full-resave eligibility was recomputed after
  the edit. Durable publication returned the D03 `fileAndDirectorySynced` receipt, which was
  acknowledged against the matching Document capture.
- **`impactUnknown`:** known Geometry remained readable, but the edit was rejected before a new
  committed revision and could not enter publication. Opaque bytes remained available in the source
  candidate.
- **`knownAffected`:** an opaque dependency without a rewrite path likewise blocks the Geometry
  edit; no generic opaque-reference rewrite was added.
- **Missing resource:** known Geometry remains readable and the independent edit may remain locally
  eligible, but full-archive resave is denied with a required-resource diagnostic.
- **Required unsupported partition:** the host refuses editable installation rather than treating
  it as optional or synthesizing a typed value.
- **Unknown Geometry field:** the whole Geometry partition becomes `opaquePreserved`; Geometry
  editing is unavailable and the raw payload is not partially re-encoded.

### Durable independent-process evidence

The Release process probe ran as three separate executable invocations:

```text
seed revision 0
→ reopen and admit typed Geometry + opaque future.partition/resource
→ edit point A and publish revision 1
→ acknowledge matching durable receipt
→ fresh process reopens and verifies
```

Verifier output confirmed point A changed to `(9,7)`, circle references still resolve through the
same owner-local EntityIDs, and `future.partition` plus its required resource retained exact
identifier/content type/version/bytes. The reopened value was newly decoded; no old runtime object
was reused.

### Evidence and boundary

- Persistence: 8 tests passed, including independent eligibility, required unsupported,
  incompatibility, unknown-field fallback, and snapshot-bound freshness.
- Document: 8 tests passed, including immutable history and destination/capture-bound durable
  acknowledgement.
- Geometry core plus GeometryPersistence: 16 tests passed (9 core reference tests and 7 admission
  integration tests).
- Document/Persistence reopen integration: 35 tests passed across 8 suites.
- Release `GeometryAdmissionProbe`: build and seed/edit-resave/fresh-verify process chain passed.

Formal integration now covers the requested `archive → admission → typed+opaque install → edit
accept/reject → full-resave decision → durable publication → independent reopen` path. The filesystem
publisher remains in the D03 validation layer; this is real syscall and receipt-contract evidence,
not a claim that a production cross-platform publication adapter API is finished. The compatibility
record and Geometry wire payload are bounded integration formats, not a frozen `.emathica` schema.

This formal integration evidence was subsequently considered in the independent D04 status review
and status commit recorded in the [canonical Architecture Decision Status](Architecture-Decision-Status.md).
The experimental V1/V2 schema in this report remains validation-only and does not freeze the final
container, descriptor API, or migration API.
