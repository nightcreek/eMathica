# Shared Sampling Contract — Architecture Proposal

**Status:** proposal for architecture review; not an approved public API.
**Scope:** Plane curves, a future Space surface path, and later mathematical visualization consumers.
**Evidence snapshot:** repository state, Phase III research through Iteration 741, and the internal-contract review (2026-10-28).

**Design follow-up (2026-10-28):** A restricted public API design, consumer migration plan, and architecture gate review now exist: [`SAMPLING-PUBLIC-API-DESIGN.md`](SAMPLING-PUBLIC-API-DESIGN.md), [`SAMPLING-COMPATIBILITY-MIGRATION.md`](SAMPLING-COMPATIBILITY-MIGRATION.md), and [`SAMPLING-ARCHITECTURE-REVIEW.md`](SAMPLING-ARCHITECTURE-REVIEW.md). Their Conditional Pass allows owner review and separate implementation planning only; it does not authorize migration, formal API changes, D06 scope change, or SpaceFeature integration. An isolated, MathSemantics-only Swift package type-checks the proposed value shapes; it is not the public Sampling module.

**Internal prototype update (2026-10-28):** `Experiments/SamplingContractPrototype` exercises typed Curve/Surface ledgers, mixed-dimensional dyadic quad/triangle complexes, scoped evidence review, three-state assessment, budget semantics and Plane/Space adapters. Debug and Release pass 20 focused tests. For accepted full-square convex triangle/quad complexes, exact incidence, boundary, area and connectivity invariants certify parameter-domain coverage beyond the former 2,048-edge diagnostic threshold. A restricted exact-rational quadratic-height AST path independently derives its Hessian while keeping source/evaluator correspondence as an explicit assumption. On the same trusted 65,025-atom fixture, a dense atom-indexed evidence table reduced quality-assessment median/P95 by 61.2%/62.6% in five-process paired measurements, while ledger population was 49.3% slower; the combined measured stages improved 53.4%. Peak memory remains unmeasured. These are implementation findings, not API approval or production integration; see the [consolidated prototype review](Experiments/SamplingContractPrototype/SAMPLING-CONTRACT-PROTOTYPE-REPORT.md).

## Decision summary

Use one Sampling package authority and a small set of typed execution entry points, while keeping dimension-specific requests, geometry, algorithms, and metrics distinct. Share the semantics of immutable request basis, coverage accounting, evidence strength, execution outcome, resource limits, and provenance. Do not make `completed` mean “accurate,” do not infer global mesh validity from local approximation evidence, and do not expose algorithm selection as a consumer responsibility.

The internal prototype validates a bounded set of coverage, evidence, assessment and budget semantics and maps representative existing results. It is ready to inform a **restricted public API design**, but not implementation or freeze. That design must preserve explicit scope, conditional premises, unknown outcomes, and unsupported cases. Arbitrary domains, general provider verification, end-to-end Binary64 certification and strict wall-time/memory enforcement remain outside the demonstrated capability.

## 1. Audited state

| Area | Verified current capability | Boundary |
|---|---|---|
| Sampling runtime | `SamplingEngine.sample` has single-curve and piecewise-curve entry points. Curve requests carry source identity/revision, finite parameter domain, optional condition, quality preset, evaluation/refinement/depth budgets, and optional 2D viewport metric. Results carry segments, diagnostics, execution status, provenance, counts, and a finite midpoint observation. | No public surface request/result, complete interval coverage ledger, per-interval error certificate, or general target assessment. `maximumObservedMidpointDeviation` is an observation, not a supremum bound. |
| Plane consumer | `PlaneCurveSamplingConsumer` adapts scalar/condition evaluation, constructs the request, and accepts results only against the current request/evaluator basis. Piecewise and live-function paths follow the same freshness ownership principle. Canvas projection maps results for display. | Plane freshness/current-display state is not a mathematical quality verdict. Current viewport evidence is 2D pixel chord deviation. |
| Space | `Experiments/SpaceSurfacePrototype` has rectangular parameter domains, vector evaluation, cell selection and Hessian-bound callbacks, uniform/quadtree/NVB samplers, per-cell included/excluded/unresolved/unexecuted records, position bounds, local mesh diagnostics and research-only normal/projection helpers. | Isolated SwiftPM experiment; not public Sampling runtime or SpaceFeature integration. Fixture-specific providers do not certify arbitrary evaluator floating-point error. Local topology checks do not prove global injectivity or absence of self-intersection. |
| Research | Phase III provides conditional curve and surface relations, workload-specific timings/frontiers, and explicit counterexamples. Iteration 740 demonstrates that conditional local position bounds and local mesh validity can accept a folded, non-injective parameterization with exact spatial overlaps. | No universal `T(N,W)` model, general selector, end-to-end floating-point certificate, or global embedding guarantee. |

Evidence pointers: [`Sampling/Design.md`](Design.md), [`SAMPLING-FINAL-REPORT.md`](../../SAMPLING-FINAL-REPORT.md), [`SAMPLING-PHASE-III-REPORT.md`](../../SAMPLING-PHASE-III-REPORT.md), [`SAMPLING-MODEL.md`](../../SAMPLING-MODEL.md), and the [Space prototype](Experiments/SpaceSurfacePrototype/).

Architecture-decision boundary: the proposal does not change the recorded scope or state of any formal architecture decision. The canonical decision table remains the only status authority; see [`Architecture-Decision-Status.md`](../../03-Validation/Architecture-Decision-Status.md).

## 2. Contract shape

### 2.1 Requests and domains

Keep nominal task types. A curve request describes a one-dimensional parameter domain and a curve mapping; a surface request describes a two-dimensional parameter region and a surface mapping. A 3D curve, if supported, remains a curve task with a 3D target embedding; it is not a surface. Do not turn a surface into a family of curve requests or introduce a generic `AnyGeometry` request.

Both request kinds should share these semantic fields (exact Swift names and layout remain open):

- **Source basis:** stable source identity and revision plus the fixed evaluator/provider identity and revision needed to reproduce the result.
- **Parameter domain:** finite task domain, distinct from the mathematical definition domain and any display crop. Surface regions must eventually support classified subregions, not only rectangles, if clipped/implicit domains are required.
- **Quality goals:** a set of separately typed metric targets with units, coordinate frame and fixed metric snapshot. A changed camera/projection or metric changes the request basis.
- **Limits and cancellation:** requested hard limits with explicit enforcement semantics; cancellation is cooperative unless an evaluator can be interrupted.

Use separate curve and surface view metrics. Curve screen error can be a 2D projection of a chord. Surface screen error depends on a frozen camera/projection and projected triangles, clipping and near-plane behavior; it cannot be silently represented by the curve viewport type.

### 2.2 Quality dimensions and evidence

Do not collapse these dimensions into a single “quality” number:

| Dimension | Meaning | Evidence needed |
|---|---|---|
| Geometric position | Curve-to-chord or surface-to-mesh deviation in a named world/object metric. | Bound or estimate attached to each covered interval/cell (or equivalent region), including unit, method and assumptions. |
| Screen-space deviation | Projection-space error for a fixed view snapshot. | Projected metric and clipping domain recorded; no implication of world-space accuracy. |
| Normal angle | Difference between the intended normal field and represented mesh/face normals. | Independent normal evidence; undefined/unknown at rank loss or where a normal field is not established. Position bounds do not imply normal bounds. |
| Connectivity / local topology | Whether emitted pieces/faces join according to the representation's declared rules. | Explicit adjacency and local checks; do not infer mathematical continuity from a finite point sample. |
| Global embedding / self-intersection | Whether the output represents a globally valid embedding of the intended object. | Separate global validation evidence. Unknown unless the validator and assumptions actually establish it. |

Every evidence item must say whether it is a **finite diagnostic**, a **conditional mathematical bound**, or a **validated end-to-end guarantee**. A conditional bound names its theorem/provider assumptions (for example smoothness, a valid cell-wide Hessian enclosure, interpolation scheme, and exact-real arithmetic). A validated guarantee additionally requires the implementation's numerical evaluation and rounding path to be covered. Do not upgrade evidence labels because a dense scan found no violation.

### 2.3 Coverage and execution are independent

Represent execution termination separately from a partition of the requested domain. Each interval/cell/region is classified as one of:

- covered by emitted geometry, with its evidence;
- excluded with a reason and evidence that exclusion is valid for this request;
- known undefined / singular, with the scope supported by the evidence;
- unknown / unresolved, with a reason such as unsupported analysis, floating-point resolution, depth limit, or unresolved condition;
- unexecuted because cancellation or a resource limit stopped work.

Execution outcome (completed, budget-limited, cancelled, unsupported, failed) says what happened to the work queue. Coverage says which domain parts were accounted for. Goal assessment says whether a named quality target is met. A completed execution can have incomplete coverage; complete coverage can still have unknown quality; neither implies the other. `meets` is allowed only when all required domain parts and metric goals have sufficient evidence. Otherwise report `doesNotMeet` when contradicted, or `unknown` when evidence is insufficient.

For Space, local mesh checks (degenerate faces, edge incidence, local consistency) are a separate diagnostic dimension. A mesh may pass them and still fold or self-overlap globally, as Iteration 740 demonstrates.

### 2.4 Budgets, cancellation and partial results

Keep budget dimensions explicit: evaluator calls, refinement/work units, depth, output elements, memory, and wall deadline. A limit may be reported as **enforced**, **cooperative**, or **not measurable**; do not expose a hard memory/time guarantee unless the sampler and evaluator can enforce it. Curve scalar evaluations and surface vector/bound-provider calls are not interchangeable work units.

Cancellation is cooperative and must preserve a well-formed immutable partial result plus unexecuted coverage when practical. It must never bridge unresolved regions. If the current evaluator call is synchronous and non-preemptible, cancellation latency includes that call; the contract must not promise a strict response deadline.

### 2.5 Result ownership and trust

Sampling owns sampled geometry, parameter correspondence, connectivity/mesh data produced by its algorithm, per-region coverage, evidence, diagnostics, execution outcome, and provenance. It does not own the source mathematical definition or document freshness. The consumer validates source/request basis before accepting a candidate.

Geometry remains the authority for reusable geometric primitives and applicable topology predicates/validation; Sampling can invoke those capabilities and report their results without claiming a stronger theorem. CAS/symbolic systems own symbolic transformations and their conditions. NumericalComputation/evaluator adapters own numeric evaluation. Sampling owns when/how to sample and the evidence justified by its declared analysis providers. A pointwise `Condition` observation is not interval-domain proof; interval/cell classification must be a distinct capability if offered.

PlaneFeature and SpaceFeature own product interactions, scheduling policy at the scene level, display fallback, camera lifecycle, and user-facing status. They may reject stale candidates or quality evidence insufficient for their use case; they must not rewrite mathematical evidence or turn display freshness into a proof claim.

## 3. Shape comparison and selected direction

| Option | Assessment |
|---|---|
| One dimension-erased request/result and shared algorithm | Reject. It weakens parameter-domain, metric and geometry invariants and pressures Space into a 2D curve abstraction. |
| Separate Plane and Space sampler authorities with unrelated status/evidence vocabularies | Reject. Coverage, evidence strength, termination, cancellation and provenance would diverge, and consumers could not interpret results consistently. |
| Typed curve and surface task APIs with a small shared semantic vocabulary and region-specific payloads | **Select for proposal.** Keeps algorithms independent while sharing only stable contract semantics. Use a small number of facade overloads; no public strategy registry or Bridge chain. |

The public boundary should eventually be one `SamplingEngine` authority with typed curve/piecewise and surface entry points. Internal strategies stay package-private. A shared result envelope may be considered only if it preserves compile-time curve/surface payload types; do not force a generic erased mesh/polyline container.

## 4. Representative case mapping

This table applies the proposed semantics to existing evidence; it does not claim the proposal is already implemented.

| Case | Contract interpretation |
|---|---|
| Plane smooth explicit curve with supported interval curvature analysis | Covered intervals may carry a conditional chord bound under the analysis/evaluator assumptions; execution completion and target assessment remain separate. |
| Plane nested narrow feature near floating-point resolution (Iterations 733–735) | Preserve measured geometry and conditional covered-chord bounds; unresolved/gap region remains unknown or unexecuted, so full-domain quality is not `meets`. At floating-point resolution, terminate partial without false bridge. |
| Plane black-box finite-point evaluator counterexample (Design §6.1) | Midpoint/finite probes are diagnostics. They cannot establish a global error bound for an unconstrained evaluator. |
| Space planar / quadratic / Gaussian prototype cases | Per-cell conditional position bounds and mesh diagnostics are distinct evidence. Hessian/provider assumptions and numerical certification limits accompany any bound. |
| Space normal-bound cases (Iterations 483, 574, 739) | Normal angle is its own target/evidence channel; a finite barycentric scan is diagnostic, and a conditional normal theorem remains conditional. |
| Space folded map / exact overlap (Iteration 740) | Cellwise position evidence and local mesh validity can pass while global embedding is false. Report global validity as unknown unless a separate global check proves it. |
| Budget exhaustion or cancellation | Execution is stopped; remaining region cells are unexecuted, resolved output may be retained, and unresolved boundaries remain disconnected. |

## 5. Verified design, hypotheses, and open decisions

### Confirmed design direction

- Shared semantics; dimension-specific requests, metrics, results and algorithms.
- `completed`, coverage, quality assessment, local mesh diagnostics and global validity are independent facts.
- Evidence is attached to spatial/parameter regions and retains its assumptions and strength.
- Consumers own freshness and product acceptance; Sampling owns its candidate and sampling evidence.
- Preserve fail-closed gaps and partial status when analysis or floating-point resolution is insufficient.

### Hypotheses requiring experiments or review

- A region partition ledger can be represented compactly enough for large adaptive meshes without losing coverage/accounting correctness.
- A stable evidence taxonomy can express existing Plane observations and conditional bounds without overclaiming or forcing Space into curve-specific terms.
- Surface projected-error assessment can be specified robustly across clipping, depth singularities and non-injective parameterizations.
- The selected budget dimensions can be enforced across synchronous evaluator callbacks and adaptive strategies with useful cancellation responsiveness.

### Constraints for a restricted public API design

1. **Evidence authority:** distinguish owner-authorized providers, verified formula arithmetic, independently checked premises, and end-to-end arithmetic evidence. The quadratic expression path still assumes that the provider's actual mapping matches the supplied `Expr`.
2. **Coverage schema:** specify the current full-square convex dyadic triangle/quad subset and fail-closed behavior. Keep arbitrary domains, holes, curved exclusions and singular sets explicitly unsupported unless a separate proof is provided.
3. **Quality assessment:** specify per-metric target comparison, coverage requirements, unavailable metrics and aggregation rules; preserve the rule that `meets` cannot be inferred from execution status.
4. **Budget semantics:** distinguish strict reservation, cooperative checkpoints, and unmeasured wall-time/memory dimensions; include non-preemptible evaluator latency.
5. **Space topology scope:** place local parameter-complex checks explicitly and keep global injectivity/self-intersection unknown without a separate Geometry validator.
6. **Consumer migration:** current Plane results lack complete interval dispositions and local proof provenance. Any future adapter must preserve gaps as unknown and observations as observations, or the producer must emit richer data. Space consumption remains a separate design and authorization.

## 6. Original implementation-planning sequence

The following sequence records the original proposal's next-stage plan. The restricted public API design and architecture gate are now drafted in the linked follow-up documents above; owner-level decisions and implementation authorization remain open.

1. Review this proposal against D06/D07 architecture decision status; approve terminology and ownership before freezing types.
2. Build an internal, non-public contract model and adapters over existing Plane results and Space prototype records. Do not change sampler algorithms.
3. Add focused semantic validation for completed-with-unknown-quality, partial coverage, undefined/gap, floating-point resolution, budget exhaustion, cancellation, normal evidence, and folded-map global-validity unknown. Validate region partition invariants independently of render output.
4. Audit the cost and memory of the coverage/evidence ledger on existing representative workloads; preserve raw data and compare same-host matched runs.
5. Only then propose public API migration and separately authorize SpaceFeature integration. Keep Plane and Space strategy implementations independently replaceable.

## 7. Readiness verdict

**The restricted API design is drafted; Conditional Pass for owner review and implementation planning, not approval to implement, freeze, or migrate.** The supported surface coverage subset includes conforming full-square dyadic triangle meshes as well as quad meshes, with a proof-backed coverage certificate under documented hypotheses. A narrow mathematical premise checker independently derives Hessians for exact rational quadratic height expressions. Remaining constraints are explicit: Plane's current producer does not emit complete local coverage/proof information; provider-to-expression correspondence is attested, not independently established; Binary64 execution and global Space embedding are not certified; and wall-time/memory budgets are not strictly enforced. The separate architecture review records owner decisions still needed. No product integration, API migration, SpaceFeature work, or runtime acceptance is authorized or claimed here. See the [reliability and cost review](Experiments/SamplingContractPrototype/SAMPLING-CONTRACT-PROTOTYPE-REPORT.md), [public API design](SAMPLING-PUBLIC-API-DESIGN.md), and [architecture review](SAMPLING-ARCHITECTURE-REVIEW.md).
