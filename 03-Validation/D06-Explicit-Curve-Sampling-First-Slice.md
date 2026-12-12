# D06 Explicit Curve Sampling First Slice

Date: 2026-10-11  
Historical snapshot: when this first-slice report was written, D06 status had not yet changed and the report recommended an independent status review. The current canonical status is maintained in [Architecture Decision Status](Architecture-Decision-Status.md).

## Scope

This is a bounded 2D explicit real-curve slice for `y = f(x)`. It uses the existing typed `MathSemantics.Expr` model and does not parse Formula/LaTeX strings. The executable path is:

```text
MathSemantics.Expr + declaration-identity binding
→ injected NumericalComputation scalar evaluator
→ Sampling request/result
→ PlaneFeature current-request acceptance
```

It does not add Canvas, FormulaUI, product UI, general FunctionDefinitions semantics, symbolic domain analysis, or a final Sampling ABI.

## Implemented contracts

### Request and capability

`CurveSamplingRequest` binds a typed expression, independent-variable `Symbol`, finite x-domain, caller-selected quality, bounded work budget, and `SamplingSourceBasis` (owner identity plus revision). Its complete result basis also records the evaluator revision. A cancellable task accepts a separate `SamplingCancellation` signal. The `SamplingEvaluationCapability` is a narrow injected point-evaluation closure; Sampling has no dependency on NumericalComputation or a document runtime.

The new `RealScalarEvaluator` supports the first slice's binary64 subset: exact-number conversion, pi, identity-bound symbols, unary sign, `+ - * /`, power, square root, sine, and cosine. It reports value, undefined, unsupported, numerical failure, or its own bounded-evaluation failure. `0^0` is explicitly unsupported while its semantic policy is unresolved. It does not evaluate Conditions, perform CAS, or infer missing bindings by display name.

### Adaptive segments and result state

The sampler uses deterministic initial coverage and midpoint-deviation refinement. It separates evaluated midpoint probes from emitted curve nodes: unrefined probe points help estimate error but are not all emitted. Output segments contain finite values only. An observed undefined value becomes a gap between segments; no magnitude threshold is used to invent an asymptote or discontinuity. The result records the request/evaluator basis, quality, provider revision/method, evaluations, subdivisions, estimated deviation, diagnostics, segments, and terminal state.

The midpoint criterion is an empirical estimate, not a guaranteed geometric-error bound. Finite probes cannot prove continuity or find all off-grid singularities. `completed` means this strategy completed its bounded work, not that a universal quality guarantee was proven.

### Plane acceptance

`PlaneCurveSamplingConsumer` owns the current Expr, variable identity, domain, quality, budget, source identity/revision, and evaluator revision. It composes the evaluator and sampler, but Sampling cannot mutate Plane state. `accept` compares the entire current basis. An expression revision, object/source identity, variable binding, domain, quality, budget, or evaluator revision change makes an older result stale. This is freshness acceptance only; consumers still inspect result status and provenance before treating a partial candidate as suitable for a particular purpose.

## Evidence

Verified in Swift Testing:

- Ordered finite `x²` samples with exact requested endpoints and values checked against `x*x`.
- Flat `y=x` samples: 17 evaluations (initial points plus midpoint probes), but only 9 emitted curve nodes.
- `x² + 1` becomes a new request at a new source revision; the result matches the new expression and the old result is rejected.
- `sin(x)` values match the binary64 evaluator at emitted sample positions.
- `1/x` on `[-1, 1]` observes undefined at zero and yields two ordered segments, strictly on either side of zero. It does not join them or replace the singularity with a large finite value.
- Higher requested quality emits more points for the tested curved functions; same fixed request and capability produce equal results.
- Evaluation/subdivision/depth limits, cancellation, unsupported capability, nonfinite provider output, evaluator budget, and stale evaluator/source identity are exercised.
- All three independent SwiftPM packages build and their tests pass. The full PlaneFeature test target also passes.

### Release benchmark

Five runs per fixture/tier; median elapsed time from a Release build on Apple Swift 6.4, macOS 27.2, arm64. Domain: `[-5,5]` for `x²`/`sin(x)`, `[-1,1]` for `1/x`. Default subdivision/evaluation/depth budget. Time is local characterization, not a cross-platform guarantee.

| Expr | Quality | Evaluations | Emitted points | Refinements | Segments | Result | Median ms |
|---|---:|---:|---:|---:|---:|---|---:|
| `x²` | preview | 17 | 9 | 0 | 1 | completed | 0.006917 |
| `x²` | high | 65 | 33 | 16 | 1 | completed | 0.021417 |
| `sin(x)` | preview | 17 | 9 | 0 | 1 | completed | 0.007000 |
| `sin(x)` | high | 53 | 27 | 10 | 1 | completed | 0.015625 |
| `1/x` | preview | 317 | 158 | 150 | 2 | partial: maximum depth | 0.104208 |
| `1/x` | high | 1,025 | 512 | 496 | 2 | partial: maximum depth | 0.327708 |

`1/x` is explicitly partial at the configured maximum depth in both tiers. This makes the near-singularity cost visible instead of claiming the requested quality was met. Its two observed branches remain separated. Point count can differ from evaluation count because rejected midpoint probes remain evidence but are not emitted as curve vertices.

## Package boundaries

- `NumericalComputation → MathSemantics` only.
- `Sampling → MathSemantics` only; evaluator is injected.
- `PlaneFeature → NumericalComputation + Sampling` composes the typed Expr and current-request boundary.
- No Sampling or NumericalComputation dependency on Formula, FormulaUI, Document, Canvas, or platform UI.

## Limits and next work

- The evaluator is approximate binary64 and has a deliberately narrow real-valued domain policy; it is not a general numerical backend.
- Midpoint deviation is scale-sensitive and does not certify error or topology. There is no interval analysis, singularity analysis, or guarantee for discontinuities not observed by probes.
- Only the finite-domain explicit scalar curve case was implemented. No implicit, parametric, polar, 3D, or circle sampling.
- No Formula-to-Expr production path is part of this chain; only an already accepted typed Expr is sampled.
- There is no Canvas rendering, live UI scheduling, background worker policy, or cross-platform performance evidence.
- `classificationUnknown` Geometry integration, degenerate-circle sampling, and missing-reference behavior remain future consumer work.

## D06 recommendation

The first-slice recommendation was `VERTICAL_SLICE_READY` for this explicitly bounded scope: a real PlaneFeature consumer exercises typed request → injected evaluation capability → bounded sampling result → basis-checked acceptance, including updates, undefined-point segmentation, quality, cancellation, and budgets. The general Sampling design and product plotting remain incomplete. This paragraph records the report's historical recommendation; see the canonical status table for the current decision state.
