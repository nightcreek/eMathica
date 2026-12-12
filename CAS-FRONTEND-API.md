# CAS Frontend API

This document describes the current typed backend surface that a future frontend or host module may call. It specifies data and result semantics; it does not prescribe UI, editing, layout, or formula formatting.

## Ownership and dependency boundary

The owning package is `02-Packages/SymbolicComputation`. It consumes and returns `MathSemantics.Expr`, `MathSemantics.Condition`, and declaration-identity `MathSemantics.Symbol` values. It does not depend on `Formula`, UI packages, or SageMath. SageMath is used only in developer research and differential validation.

## Implemented entry points

```swift
let engine = SymbolicComputationEngine(budget: .standard)

engine.simplify(expr, context: context)
engine.expand(expr, context: context)
engine.factor(expr, context: context)
engine.normalizeRationalExpression(expr, context: context)
engine.checkEquivalence(lhs, rhs, scope: .sameDomainAndValues, context: context)
engine.substitute(expr, replacing: [symbol: replacement], context: context)
engine.evaluateExactly(expr, substituting: [symbol: exactNumber], context: context)
engine.evaluateApproximately(expr, substituting: [symbol: double], context: context)
engine.differentiate(expr, withRespectTo: symbol, context: context)
engine.integrate(expr, withRespectTo: symbol, context: context)
engine.solve(equationCondition, for: symbol, context: context)
```

Transformation methods return `SymbolicTransformationResult`; evaluations return `SymbolicEvaluationResult`; equation solving returns `SymbolicEquationResult`. These remain distinct typed results rather than a generic result dictionary.

| Entry point | Input | Output | Implemented range |
|---|---|---|---|
| `simplify`, `expand`, `factor`, `normalizeRationalExpression`, `substitute` | `Expr`, optional `SymbolicComputationContext` | `SymbolicTransformationResult` | Exact rules and supported shapes described below; transformation candidate is optional and carries conditions/status/diagnostics/rules |
| `checkEquivalence` | Two `Expr`, equivalence scope, optional context | `SymbolicEquivalenceResult` | Exact univariate rational subset; conclusion `established`/`refuted`/`unknown`, per-side domains, assumptions, optional typed witness |
| `evaluateExactly` | `Expr`, `[Symbol: ExactNumber]`, optional context | `SymbolicEvaluationResult` | Exact supported real evaluation |
| `evaluateApproximately` | `Expr`, `[Symbol: Double]`, optional context | `SymbolicEvaluationResult` | Explicit Binary64 approximate path |
| `differentiate` | `Expr`, target `Symbol`, optional context | `SymbolicTransformationResult` | Supported first-order rules only |
| `integrate` | `Expr`, target free `Symbol`, optional context | `SymbolicIntegrationResult` | Typed primitive family for the bounded univariate real subset described below |
| `solve` | `Condition`, target `Symbol`, optional context | `SymbolicEquationResult` | Univariate linear and quadratic equalities |

`describeCapabilities` and a general purpose `transform` dispatcher remain design candidates; they are not public methods in the current source.

## Results and caller obligations

- A transformation result contains the original `input`, optional `candidate`, typed `conditions` with origins, execution `status`, `diagnostics`, and a `rules` trace. The trace records algorithm steps; it is not a proof certificate.
- Exact evaluation returns `SymbolicScalarValue.exact(ExactNumber)`. Approximate evaluation is an explicitly separate `Double` path.
- Equation results distinguish finite candidates, all values, conditional all values, and no values. Each finite candidate carries its condition status. Unknown candidates are not confirmed solutions.
- Conditions can originate from the input domain, a function definition, explicit caller assumptions, a transformation precondition, derivative domain, or solution domain.
- Callers must retain conditions and original-domain restrictions when presenting or offering a candidate for acceptance. Do not replace an authored expression from `candidate` alone.
- A candidate may be absent when an operation is unsupported, undefined, cancelled, over budget, or fails exact arithmetic. Inspect `status` and `diagnostics`; absence does not mean “no solution.”
- Transformation statuses distinguish `.completed`, `.conditional`, `.partial`, `.unsupported`, `.undefined`, `.budgetExceeded`, `.cancelled`, `.numericalFailure`, and `.failed`. A `.partial` factorization may carry a candidate, but it is not a complete factorization result.
- The synchronous core does not create tasks or own cancellation lifecycle. A caller that needs cooperative cancellation passes a `SymbolicCancellation` through the request context and retains/owns its lifetime. The current Plane App adapter uses the default budget and does not expose per-operation cancellation.

## Current factor capability

`factor` supports one declaration-identity variable and exact rational coefficients within the `Int64` exact-number limits. It normalizes the rational polynomial, extracts scalar content, performs characteristic-zero Yun square-free decomposition, and extracts rational roots using the rational root theorem. For higher-degree square-free components it uses bounded Kronecker enumeration: at each possible factor degree up to half the polynomial degree, it enumerates signed divisors at distinct nonzero integer evaluation points, interpolates candidate primitive integer factors, and confirms divisibility by exact polynomial division. It recursively splits confirmed factors. A completed exhaustive search with no proper factor proves that residual irreducible over `Q`. Quadratics use exact discriminant classification. All loops and exact operations use the request's degree, node, step, cancellation, and `Int64` arithmetic limits.

`.completed` means every component was split until it was linear or irreducibility was established by the quadratic discriminant test or by exhaustive Kronecker search. A factor candidate is returned only after exact divisibility is confirmed; the Sage differential test also checks the final product identity exactly in `QQ[x]`. If the exhaustive search cannot finish, the request returns a typed budget or arithmetic failure and does not claim irreducibility. Unsupported polynomial shapes remain `.unsupported`; zero polynomial factorization is undefined. Cancellation and overflow retain explicit typed outcomes.

The candidate remains `MathSemantics.Expr`; no alternate AST, formatted string, or CAS-specific persistence format is introduced.

## Exact rational expressions and equivalence

`normalizeRationalExpression(_:, context:)` accepts a single-symbol expression built from exact rational constants, `+`, `−`, `×`, `/`, integer powers, and unary signs. It returns a reduced typed `Expr` candidate while retaining the original denominator restrictions in `conditions`. Cancellation therefore never widens the source expression's domain. Unsupported nodes, empty domains, arithmetic overflow, cancellation, and work limits remain typed outcomes. It does not support multivariate rational functions, radicals, or transcendental terms.

`checkEquivalence(_:, _:, scope:, context:)` returns `established`, `refuted`, or `unknown`, keeping each operand's domain conditions and caller assumptions separate. `.equalOnCommonDomain` compares values wherever both operands are defined; `.sameDomainAndValues` also compares their real domains. A refutation includes an exact typed witness. Value differences use an exact rational input and exact values; rational domain mismatches use an exact rational excluded point. If a domain mismatch has no such witness within the current search, the result is `unknown` with `rationalDomainWitnessUnavailable`. In particular, irrational excluded roots currently remain unresolved. Algebraic isolating-interval witnesses and general assumption reasoning are not implemented. A rule trace describes the internal steps and is not an independently checkable proof certificate.

```swift
let normalized = engine.normalizeRationalExpression(expression)
let comparison = engine.checkEquivalence(lhs, rhs, scope: .sameDomainAndValues)
```

## Example: factor a typed expression

```swift
let result = engine.factor(expression)
guard result.status == .completed,
      let candidate = result.candidate else {
    // Handle the typed status and diagnostics.
    return
}

// Keep result.conditions with candidate. A host owns any acceptance flow.
```

For `(x−1)⁴`, the implementation returns `(x−1)⁴` with multiplicity four after square-free decomposition. For `x⁴+4`, it finds `(x²−2x+2)(x²+2x+2)` despite the absence of rational roots. A completed Kronecker search can also prove examples such as `x⁴+x+1` irreducible over `Q`. The rule trace records whether a Kronecker split occurred or the bounded search established irreducibility; the trace itself is not a standalone proof certificate.

## Indefinite integration

`integrate(_:withRespectTo:context:)` returns `SymbolicIntegrationResult`, not a bare `Expr`. Each `PrimitiveComponent` contains its real-domain `Condition`, representative `Expr`, independent opaque `IntegrationConstantIdentity`, permitted constant parameter dependencies, verification domain, and verification state. For `∫xy dx`, `y` remains a free parameter and is listed as a possible dependency of the arbitrary constant. Constants are result metadata; the operation does not declare a document symbol or persist identity.

The current exact rule slice supports rational-coefficient univariate polynomials and bounded rational functions of one `Symbol`, plus the S07 trigonometric and rational-power rules. Rational input is normalized with original denominator/negative-power restrictions retained; the algorithm divides improper fractions, factors the denominator with the existing exact polynomial factorizer, solves the partial-fraction coefficient system over bounded `ExactNumber` arithmetic, and verifies the recombined numerator coefficient by coefficient.

Integrable rational factors currently include all completely factored rational linear factors at arbitrary supported multiplicity, and simple real irreducible quadratic factors `x²+bx+c` with negative discriminant. For a quadratic numerator `Ax+B`, the rule separates a multiple of the denominator derivative from a constant remainder and forms the logarithm plus arctangent primitive. Exact rational square roots of the completed-square constant can be independently verified by current symbolic comparison; when an irrational square-root coefficient is needed, the Expr candidate may be returned as `trustedRuleCandidate` if exact verification cannot establish the derivative identity. Repeated irreducible quadratic factors are not integrated yet. A high-degree residual factor may be represented in an exact decomposition, but if no supported integration rule applies, execution is unresolved/unsupported; failure to factor never proves an integral complete.

For fully classified rational linear roots, the implementation sorts distinct exact rational cuts and emits one open interval component per neighboring cut pair, each with its own independent integration constant. The cuts include the reduced denominator and excluded roots from the original expression, so cancellation does not fill a source-domain hole. On each interval a linear logarithm uses the sign-correct positive argument (`x−r` or `r−x`), without requiring an `abs` Expr. Simple `x ≠ r` caller restrictions also add cuts, and direct rational inequalities can eliminate provably empty intersections. Arbitrary conditions are retained but do not upgrade coverage: caller-restricted domains remain conservatively `unknown` for total coverage/family claims.

The finite interval partition is proved only when all source-domain real roots are exactly classified as rational cuts or root-free irreducible quadratics. Positive-discriminant nonsquare quadratic factors (for example `x²−2`), higher-degree factors with unclassified real roots, parameterized poles, and complex condition intersections do not receive a false complete result; they return unresolved/unsupported with unknown coverage. `Int64` exact coefficient growth, node/step/degree/expansion budgets, and cooperative cancellation bound decomposition and Gaussian elimination. The internal partial-fraction helper is not a separate public endpoint; the public entry remains the typed `integrate` method.

Candidate verification differentiates each representative and compares exactly using the rational equivalence engine plus a bounded polynomial/monomial normalizer. The latter handles exact rational coefficients, declaration-identity parameter factors and exact rational exponents. No numerical sampling is used as proof. Rule traces are not proof certificates. `sqrt(x)` returns `(2/3)x^(3/2)` on `x≥0`, but derivative verification is restricted to `x>0`; endpoint `x=0` remains conditional and the complete primitive family is not claimed verified there.

`SymbolicIntegrationResult.status` describes execution. `PrimitiveVerificationState` independently says verified, conditional, trusted-rule candidate, or unknown; `IntegrationDomainCoverage` says complete, partial, or unknown; `PrimitiveFamilyCompleteness` separately reports complete, partial, or unknown. Unresolved means this algorithm did not establish a result, not that no elementary primitive exists. Unsupported shape, undefined input, budget exhaustion, cancellation, overflow, and failure remain separate statuses. Consumers must retain conditions and the source expression; they must not infer family completeness from a candidate or `.completed` alone.

There is no general assumption solver, arbitrary condition partitioner, Piecewise Expr, binder, definite integral, general substitution, algebraic-number factorization, Hermite-reduction engine, or general rational-function integrator. Context-restricted requests conservatively lower coverage/family claims. The API and names remain DRAFT. No App integration adapter is implemented for this operation.

## Validation and stability

The implemented API remains subject to the package's `DRAFT` design and is not frozen. Exact bounds and supported shapes are defined by the package implementation and its tests. The current App integration explicitly invokes differentiation from an accepted Plane definition, passes its function-domain condition, and ties the candidate to source identity/revision; it does not yet expose the other CAS operations through an App adapter. A SwiftPM package test does not establish App interaction, all-platform behavior, or general CAS completeness.
