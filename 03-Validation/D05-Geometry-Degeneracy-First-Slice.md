# D05 Geometry Degeneracy & Deletion First Slice

Date: 2026-10-11. This report records a bounded real Geometry/Document/Persistence slice. Canonical decision values are maintained in the [Architecture Decision Status](Architecture-Decision-Status.md); this report does not freeze the public Geometry API.

## Result

The formal Geometry package now derives a consumer-visible circle outcome from the current immutable `GeometryContent` snapshot. A circle remains defined only by its center and through-point references. Radius and semantic classification are derived; neither radius, rendered path, sampled points, nor prior evaluation output is persisted as author authority.

For the current exact-rational point model, classification is exact and needs no tolerance:

- Equal x and y coordinates prove `degenerateZeroRadius`, with exact radius zero.
- Any unequal coordinate pair proves `regularCircle`. Radius is returned as an exact rational/integer Expr when the bounded arithmetic can reduce it, otherwise as a structural square-root Expr.
- Unresolvable center/through references return `missingReference` carrying the original point identity. They are not classified as degenerate.

The result type also distinguishes `classificationUnknown`, `undefinedCoordinate`, and `unsupported`, but current `FreePointDefinition` only stores valid `ExactNumber` coordinates. Those three outcomes therefore have no producing fixture in this slice. Approximate-coordinate evidence and its classification policy remain unverified.

## Implementation and checks

The implementation is in [GeometryObjects.swift](../02-Packages/Geometry/Sources/Geometry/GeometryObjects.swift). `GeometryContent.evaluateCircle(_:)` resolves references by key against one immutable value, compares exact coordinate pairs for the zero case, and derives a radius expression for the regular case. Checked rational arithmetic recognizes perfect rational squares; overflow falls back to a typed symbolic Expr rather than a floating-point guess. The calculation never applies a global epsilon.

The circle identity and definition are untouched by evaluation or point movement. `removingPoint` continues to retain dependent circles and their original references. Reintroducing the exact original EntityID lets a new GeometryContent resolve the circle again; a same-label, new-ID point does not.

Test evidence:

- `swift test --package-path 02-Packages/Geometry`: passed. Geometry core: 11 tests; GeometryPersistence: 13 tests, including exact radius 5, `sqrt(2)`, zero radius, history undo/redo, snapshot reopen, missing-reference reopen, same-name non-rebinding, and explicit same-ID restore.
- `swift test --package-path 02-Packages/Document`: passed, 8 tests.
- `swift test --package-path 03-Validation/Document-Runtime-Reopen-Slice`: passed, 35 tests across 8 suites.
- [D05 process probe](Document-Runtime-Reopen-Slice/Scripts/run_d05_circle_process_probe.sh): passed in Release. A fresh process reopened regular state; the admitted Geometry edit moved B onto A, durably published revision 1 with the opaque D04 partition/resource retained, and a fresh process recomputed zero-radius state. A separately saved dangling-reference circle reopened with `missingReference` and its original reference intact.

The Document history test establishes one commit for one changed point snapshot, followed by undo to regular and redo to degenerate; C identity and definition remain constant and classification is recomputed from each snapshot. The process probe uses the existing D04 admission, durable publication, receipt, and acknowledgement path. It does not assert hardware power-loss guarantees beyond that existing publication contract.

## State distinctions and boundaries

| State | Evidence in this slice | Meaning |
|---|---|---|
| `regularCircle` | Verified: (0,0)→(3,4) gives exact 5; (0,0)→(1,1) gives `sqrt(2)` | Resolved references and a proof of positive radius |
| `degenerateZeroRadius` | Verified: coincident exact coordinates give exact 0 | Circle definition and identity remain; mathematical set is the center point |
| `missingReference` | Verified after delete and reopen | Circle and reference remain; no same-name repair |
| `classificationUnknown` | Type-level outcome only; no current exact-coordinate fixture | Reserved for evidence unable to prove zero or positive, such as future approximate coordinates |
| `undefinedCoordinate` | Type-level outcome only | Not constructible through current valid exact point model |
| `unsupported` | Type-level outcome only | No unsupported coordinate representation is admitted by this slice |

The renderer does not participate in classification. A consumer deciding not to draw a zero-radius circumference must preserve the semantic state. This slice did not implement Canvas rendering or Sampling; a future Sampling consumer must explicitly choose whether it accepts a single-point set.

## Compatibility and identity review

- **D01: no friction.** EntityID and typed references remain authoritative. Deletion leaves the original reference; a replacement with the same label does not bind to it. Restoring the same ID is explicit.
- **D03: no friction.** DocumentHistory owns snapshots and undo/redo. Persistence stores Geometry definitions; restore/reopen derives the state again in a fresh process. No evaluation cache or runtime object is reused.
- **D04: no friction.** The changed geometry passes through GeometryArchiveAdmission. The independent opaque partition and required resource survived durable publication and reopen exactly. The edit was allowed only under the existing understood independent-impact and resource-closure evidence.

## Remaining limits

- Exact coordinate input is the only implemented coordinate evidence. `classificationUnknown` behavior for approximate values, interval overlap, or unknown errors remains unverified.
- Bounded ExactNumber arithmetic can overflow while building a compact radius Expr; in that case the returned structural Expr is exact notation but is not simplified. No numerical approximation is attempted.
- `undefinedCoordinate` and operation-level `unsupported` are explicit result categories but have no current input path or integration fixture.
- No generic Geometry evaluator, Canvas rendering, circle Sampling, or product-level edit interaction was implemented.

## Review follow-up

The bounded evidence demonstrates the exact circle lifecycle across typed definitions, Document history, D04 admission, durable publication, and independent-process reopen. Keep the reviewed scope limited to exact-rational through-point circles: regular, coincident zero-radius, and missing-reference states. Approximate classification, other geometric degeneracies, rendering, Sampling, and a general evaluator remain outside this slice. The independent review and current decision value are recorded in the canonical status table.

The next smallest useful validation is an approximate-coordinate design/probe that proves when positive radius, zero radius, or unknown can be claimed without a global epsilon; it should not be folded into this exact-rational implementation.
