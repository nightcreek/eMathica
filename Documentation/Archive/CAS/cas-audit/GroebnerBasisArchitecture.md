# Groebner Basis Architecture

```text
Polynomial
  |
MonomialOrder / LeadingTerm
  |
MonomialLCM
  |
SPolynomial
  |
MultivariatePolynomialReduction
  |
BuchbergerAlgorithm
  |
GroebnerBasis
```

## Phase 1 boundaries

- `MonomialLCM` operates directly on sparse monomial powers.
- `SPolynomial` cancels leading terms using exact rational coefficients.
- `MultivariatePolynomialReduction` performs ordered reduction by multiple divisors.
- `BuchbergerAlgorithm` processes every critical pair exactly once, with a stable pair key and explicit budgets.
- `GroebnerBasis` represents a basis that has completed all queued critical pairs. It is not promised to be reduced/minimal.

Existing `Polynomial`, univariate algorithms, Expr, MathInput, FormulaDisplay, and default dispatcher behavior remain unchanged.

