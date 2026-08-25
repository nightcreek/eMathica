# CAS P0.5 — Exact / Approximate / Unevaluated Evaluation Boundary

## 1. Scope

This increment adds the first explicit semantic result classification after
symbolic substitution:

```text
Expr
→ CASEvaluator
→ CASValue.exact | CASValue.approximate | CASValue.unevaluated
```

Evaluation failures remain structured diagnostics. No result is represented by
`nil`, `NaN`, or `Infinity`.

The existing `ExprEvaluator -> EvaluationResult.value(Double)` contract is
unchanged for Graphing and legacy numeric consumers. `CASEvaluator` is a new
CAS-facing facade rather than a replacement of that high-frequency path.

## 2. Result contract

### Exact

`CASValue.exact(Expr)` is used for:

- integers;
- normalized finite rationals;
- exact rational arithmetic;
- integer powers of exact rationals;
- perfect-square rational roots;
- selected exact identities such as `sin(0)`, `cos(0)`, `sin(pi)`,
  `cos(pi)`, and `ln(e)`.

### Approximate

`CASValue.approximate(Double)` is used only for finite floating-point results,
including decimal/real literals and numeric functions whose exact form is not
implemented in this slice.

### Unevaluated

`CASValue.unevaluated(Expr)` is a successful symbolic outcome when the
expression is valid but the facade intentionally does not claim a result. For
example:

```text
sqrt(2) → unevaluated(sqrt(2))
x + 1  → unevaluated(x + 1)
pi + 1 → unevaluated(pi + 1)
```

This is distinct from an invalid expression or a domain error.

## 3. Composition with substitution

`CASOperationKind.evaluate` accepts the same structured substitutions as the
substitution operation. The dispatcher applies them first and prepends their
derivation steps:

```text
x + 2, {x → 1/3}
→ substitute: 1/3 + 2
→ exact evaluation: 7/3
```

The replacement remains structured throughout. No LaTeX or source-string
round-trip is involved.

## 4. Approximate fallback and error ownership

When an operation is numeric but not exact, `CASEvaluator` builds a structured
numeric `Expr` and delegates function/domain behavior to `ExprEvaluator`. This
keeps existing checks for logarithm domains, invalid powers, tangent poles,
division by zero, and non-finite results in one numeric implementation.

Those errors are mapped to CAS diagnostics:

- `divisionByZero`;
- `evaluationDomainError`;
- `nonFiniteEvaluation`;
- `unsupportedEvaluation`.

The dispatcher converts evaluation diagnostics into a failed structured CAS
operation; valid unevaluated expressions remain successful results.

## 5. Derivation steps

Numeric transformations emit:

- `exactEvaluation` when the result remains exact;
- `approximateEvaluation` when a finite Double is produced;
- `retainUnevaluated` when a valid symbolic form is retained.

Each step contains the structured before/after expressions, a classification
condition, and a structural verification record.

## 6. Workspace and presentation

`WorkspaceCASOperationRequest` can now carry an `.evaluate` intent and
substitution bindings. `CASOperationPresentation` exposes:

- `outputExpression` for exact or unevaluated results;
- `approximateValue` for finite approximate results;
- the same derivation steps for all successful classifications.

Core remains independent of SwiftUI, FormulaDisplay, and Workspace view types.

## 7. Tests

MathCore tests cover:

- exact `1/3`;
- approximate decimal plus rational arithmetic;
- unevaluated `sqrt(2)`;
- substitution followed by exact evaluation;
- exact `sin(pi)`/special-value behavior through the facade;
- division-by-zero diagnostics;
- intent and Codable boundaries.

WorkspaceKit tests cover approximate projection and preservation of the typed
operation result.

Validated commands:

```text
swift test   # EMathicaMathCore: 425 tests passed
swift test   # EMathicaWorkspaceKit: 117 tests passed
```

## 8. Compatibility and remaining limits

Preserved:

- `ExprEvaluator` and `EvaluationResult` public API;
- Graphing numeric sampling behavior;
- legacy `AlgebraEvaluator -> Double?` projection;
- existing CAS operation request initializers.

Not implemented in this slice:

- exact arbitrary-precision integers/rationals beyond checked `Int`;
- general exact trigonometric/logarithmic identities;
- complex values;
- exact function or environment definitions;
- automatic simplification of unevaluated output;
- compiled Graphing execution.

The next gate is to define composition with `ExpressionSimplifier`, including
when an unevaluated result may be simplified and how domain conditions survive
the composition.
