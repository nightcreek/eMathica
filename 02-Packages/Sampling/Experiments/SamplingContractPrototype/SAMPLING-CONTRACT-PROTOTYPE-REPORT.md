# Sampling Internal Contract — Reliability and Cost Review

**Date:** 2026-10-28
**Scope:** `SamplingContractPrototype` only. No public API migration, formal Plane sampling-path change, or SpaceFeature restoration. Formal decision statuses remain owned by the [canonical architecture decision table](../../../../03-Validation/Architecture-Decision-Status.md).

## Decision

The internal prototype is ready to inform a **restricted public API design discussion**, but not API implementation, freeze, or production integration. Coverage, evidence strength, assumption review, assessment outcomes, and budget-enforcement labels have stable tested meanings for the supported subset. A public design can state that subset explicitly and represent unsupported or unverified inputs as unknown/rejected. It must not imply that the prototype certifies arbitrary domains, provider code, Binary64 execution, or three-dimensional embedding.

The prototype keeps a single contract authority in this package; its Curve and Surface ledgers retain dimension-specific domains and adapters. No second contract or bridge was added. This work did not modify any formal decision record; the canonical table remains authoritative.

## Phase A — parameter-domain topology

`SurfaceCellComplex` accepts a full square parameter domain on a bounded integer grid, strictly convex CCW triangles/quadrilaterals, one or two incident faces per split edge, oppositely directed internal incidences, a single boundary loop lying on the square perimeter, exact total area equal to the square, Euler characteristic 1, and connected face adjacency. Axis-aligned hanging vertices split coarse edges, so quadtree T-junctions have shared edge atoms. NVB input remains triangular and is never converted to rectangular cells.

The former `2,048`-edge pairwise-crossing threshold is no longer a correctness boundary. The exact pairwise test remains a small-fixture diagnostic. For larger accepted inputs, coverage follows from the checked chain invariants: internal oriented edges cancel; the remaining boundary is one simple loop on the square perimeter with each side length exactly the side length of the square; and the sum of positive face areas equals the square area. The face-chain boundary therefore has positive CCW orientation and winding number one inside the square. Since every strictly convex face contributes an indicator of zero or one, additivity of winding number forces exactly one face interior at every non-boundary interior point. An open overlap or hole would contradict that equality. This certifies the **parameter-domain tiling under these hypotheses**, not the mapped surface's global injectivity, self-intersection, or embedding.

The 32×32 triangular-grid test contains 2,048 faces and 6,273 complex edges. It asserts that the bounded pairwise diagnostic is not run, that the mathematical coverage certificate is present, and that a deliberately simple independent O(E²) test oracle finds no nonincident crossings. The oracle is a test of the fixture/consequence, not the production proof. Invalid incidence, boundary, area, convexity, or connectivity fails construction; inputs outside the accepted square/triangle/quad/dyadic model are rejected. Arbitrary polygonal domains, holes, curved eligibility boundaries, singular-set decomposition, and non-axis-aligned hanging-edge repair remain unsupported.

## Phase B — evidence premise checking

The verifier now reports the premise-check level separately from admission:

1. Provider/revision/method authorization is checked against the assessment owner's allowlist.
2. Supported formula arithmetic and claimed numeric bounds are checked.
3. For one deliberately narrow case, the verifier parses an exact rational `MathSemantics.Expr` AST for a quadratic height graph and independently derives its constant Hessian. It supports constants, the declared two symbols, unary sign, addition, subtraction, multiplication, and integer powers 0–2. Node/depth caps, unsupported nodes, foreign symbols, exact-integer overflow, and out-of-range inputs fail closed. The Frobenius norm is an upper bound on the Hessian bilinear operator norm; outward Binary64 steps enclose that norm, and the triangle interpolation formula is checked against the claim.
4. This is not a directed-rounding proof of the complete arithmetic pipeline. The assumption set still states that the actual parameterization uses the supplied expression and that the theorem's triangle/domain hypotheses apply. The verifier does not bind the expression to a sampler closure or validate the evaluator/mesh implementation.
5. `.endToEndValidated` remains rejected. No end-to-end Binary64 certificate is claimed.

Tests cover `u²+v²`, a mixed `uv` term, an affine/flat graph, an exact rational coefficient, an underclaimed bound, a trigonometric expression, and a foreign symbol. Unreviewed assumptions remain ineligible for strict quality success. A valid lower-bound counterexample can produce `doesNotMeet`; insufficient or contradictory evidence remains `unknown`, independent of insertion order.

## Phase C — cost profile and optimization

### Profile evidence

An Instruments Time Profiler capture on macOS 27.2 arm64 (Instruments 27.1) for the 65,025-atom Release assessment retained 921 target-test stack samples over approximately 0.9 seconds. Frequent sampled frames included `ContractAssessment.assess` (31), dictionary storage lookup (21 + 18), `Hasher.combine` (16), raw hash work (14), `evaluateNumeric` (13), verification-cache hashing/equality (8), evidence-key hashing (4), bucket iteration (6), and summary work (5). These are overlapping frame occurrences, not exclusive CPU time or percentages. They identify dictionary/hash and repeated assessment traversal as useful targets, but do not support precise attribution. The system-wide trace is locally retained at `/private/tmp/sampling-contract-all-processes.trace`; it is not committed because it includes unrelated process activity. An Allocations trace was attempted, but no reliable allocation counts could be extracted; actual peak memory is therefore not claimed.

### Same-input A/B

The baseline is commit `850a0c5a` (same trusted 65,025-atom fixture, same two conditional records per atom, same provider allowlist, reviewed assumptions, two quality goals, and `meets` result). The candidate groups reviewed records by dense atom index in a contiguous bucket table instead of a hash table keyed by `(atom, metric)`. Each bucket stores two common records inline and allocates overflow storage only for additional records. Per-metric filtering and all evidence checks remain in place. The same fixture builds, summarizes, and assesses in five fresh Release test processes per revision; raw rows are in `Results/Iteration001-contract-ledger-ab.csv`. P95 table entries are the median of the five per-process P95 values.

| Stage | Baseline median of process medians | Candidate median of process medians | Change |
|---|---:|---:|---:|
| Ledger population median | 2.866 ms | 4.279 ms | 49.3% slower |
| Ledger population P95 | 3.098 ms | 4.414 ms | 42.5% slower |
| Coverage summary median | 0.123 ms | 0.122 ms | 0.6% faster |
| Quality assessment median | 38.354 ms | 14.881 ms | 61.2% faster |
| Quality assessment P95 | 41.317 ms | 15.472 ms | 62.6% faster |
| Population + summary + assessment medians | 41.342 ms | 19.282 ms | 53.4% faster |

Every run accounted for all 65,025 atoms and returned `ledgerComplete=true` and `meets`; structural buffer estimates were 16,845,184 bytes in both versions. The estimate counts ledger backing buffers and axes only. It excludes the assessment's temporary bucket table, verification cache, allocator metadata, source geometry, and process/runtime memory. It is not a peak-memory measurement. The candidate's assessment index uses a contiguous array, removing atom hashing; the improvement is measured for this fixture and evidence density, not generalized to every number of metrics or records per atom. Ledger population is slower in this measurement and should remain visible in the Pareto tradeoff.

The historical pre-verifier assessment value (28.035 ms median / 30.964 ms P95) is not a like-for-like baseline: it did not use the current trusted-evidence checks. It is retained only as historical context and is not used for the A/B claim above.

## Phase D — architecture readiness

1. **Shared semantics:** sufficiently stable to draft a restricted public contract for dense 1D curve partitions and full-square 2D surface complexes, provided the contract represents evidence level, assumption review, scope, conflicts, and unknown/unexecuted states explicitly.
2. **Limited math:** a public design need not wait for a universal theorem prover. It can admit named, conditional evidence forms and reject unsupported forms. The exact-rational quadratic AST path is research-only until expression/source correspondence and arithmetic scope are specified.
3. **Authority and bridges:** one internal contract owner is used. The Plane and Space adapters translate existing result types; they do not duplicate contract policy. No bridge cleanup is required in this prototype.
4. **Plane migration:** current Plane results do not carry a complete interval disposition ledger or local proof provenance. A future adapter must preserve gaps as unknown and finite midpoint deviations as observations. A lossless public migration requires richer producer output or a deliberately partial result contract.
5. **Space integration:** require explicit parameter-domain coverage, conforming topology, local geometric-error evidence tied to the actual evaluator, shared-boundary consistency, cancellation/budget disposition, and separately represented normal/screen-space goals. Global embedding/self-intersection remains a separate Geometry concern and must default to unknown absent a validator.
6. **Budgets:** evaluator calls, refinement units, depth, and output element counts can be strictly reserved at boundaries owned by the sampler. Cooperative checkpoints can overshoot by their current indivisible unit. Wall time and memory are only enforceable when measured/observed by an owning runtime; this prototype does not establish strict wall-clock or memory enforcement.

**Review conclusion:** no substantive architecture block remains to begin a narrowly scoped public API design. There are still explicit limits that must be part of that design. This conclusion does not authorize or start migration, formal Plane changes, or SpaceFeature work.

## Verified

- Debug and Release package suites pass 20/20 tests after the final code change.
- Large accepted triangular coverage bypasses pairwise crossing diagnostics and passes the independent test oracle under the restricted coverage proof.
- Exact quadratic Hessian derivation and fail-closed AST restrictions are exercised by tests.
- A/B quality outcomes and coverage totals match; assessment P50/P95 improve on the stated fixture and five-process method.
- D06/D07 status values remain unchanged.

## Unverified or blocked validation

- No reliable peak-memory or allocation-count profile is available.
- No end-to-end Binary64 error proof, general expression-family verifier, arbitrary parameter-domain proof, or 3D embedding/self-intersection proof exists.
- This package result does not establish production sampler behavior, public API compatibility, UI/runtime behavior, or device validation.

## Reproduction

From the repository root:

```sh
swift test --package-path 02-Packages/Sampling/Experiments/SamplingContractPrototype -c debug
swift test --package-path 02-Packages/Sampling/Experiments/SamplingContractPrototype -c release
```

The cost test is `largeSurfaceLedgerReportsConstructionAndValidationCost`; the topology test is `surfaceComplexCostScalesAcrossRectangularAndTriangularPartitions`. This review is committed on `nightcreek/sampling-autonomous-optimization`, the independent experiment branch. It has not been merged or pushed.
