# Algebraic Number Architecture

## Phase 1 model

```text
ExactRational
      |
      v
MinimalPolynomial + RootSelection + PowerBasisCoordinates
      |
      v
AlgebraicNumber
      |
      v
AlgebraicNumberArithmetic
      |
      v
ExactNumber (rational or algebraic)
```

`MinimalPolynomial` reuses the existing sparse `Polynomial` type and stores a monic, univariate defining polynomial. `AlgebraicNumber` stores a root identity and a coordinate vector in the quotient basis `1, t, ..., t^(d-1)`. No `Double` participates in construction, equality, normalization, or arithmetic.

The Phase 1 implementation operates inside one explicitly identified extension `Q[t]/(p(t))`. For `sqrt(2)`, `p(t) = t^2 - 2`, root selection is `positiveReal`, and coordinates are `[0, 1]`. This is enough to reduce `t^2` to `2` using the defining relation.

## Expr boundary

`Expr` is intentionally unchanged. Existing `Expr.function(.sqrt, ...)` remains the presentation/input representation. The new exact-number layer is an opt-in semantic domain and does not add a new AST case in this phase. A future adapter can map an exact algebraic value to a structured expression without making the algebraic core depend on display syntax.

## Future extensions

Root isolation, ordered real-root identity, compatible compositum fields, algebraic comparison, and general exact number-field construction are separate phases. Approximation belongs only in a downstream presentation/evaluation adapter.
