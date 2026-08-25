# Multivariate Polynomial Architecture

## Scope

Phase 1 adds algorithm infrastructure without changing `Expr`, `Symbol`, `PolynomialMonomial`, or the existing univariate APIs.

```text
Polynomial
  |
MonomialOrder
  |
LeadingTerm (LM / LC / LT)
  |
MultivariateMonomialOperations
  |
MultivariatePolynomialDivision
```

## Boundary decisions

- `Polynomial` remains the canonical sparse mathematical object:
  `[PolynomialMonomial: ExactRational]`.
- `PolynomialVariableOrdering` remains presentation/output ordering only.
- `MonomialOrder` is a separate algorithm contract with:
  - `kind`: lexicographic, graded lexicographic, or graded reverse lexicographic;
  - `variables`: explicit variable precedence, highest priority first.
- `LeadingTerm` exposes `leadingMonomial`, `leadingCoefficient`, and `leadingTerm` without converting through Expr.
- Multivariate division is a new opt-in API. Existing `PolynomialDivision` remains univariate and unchanged.

## Future boundary

This phase does not implement multivariate GCD, factorization, or Gröbner basis. Those algorithms must consume the same explicit `MonomialOrder` and leading-term contract.

