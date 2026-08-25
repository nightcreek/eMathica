# Multivariate Polynomial Foundation Phase 1 Report

## Completed

- Added a single mathematical `MonomialOrder` contract with explicit variable precedence.
- Added lexicographic, graded lexicographic, and graded reverse lexicographic comparison.
- Added direct monomial multiplication, divisibility, exact quotient, and exact term division.
- Added `LeadingTerm` utilities for LM, LC, and LT.
- Added single-divisor multivariate polynomial division over `ExactRational`.
- Added tests for ordering, leading terms, monomial operations, exact coefficients, zero divisors, non-divisible leading terms, difference-of-squares division, and monomial divisors.
- Preserved the existing univariate `PolynomialDivision`, GCD, factorization, Expr, MathInput, and FormulaDisplay boundaries.

## Verification

Targeted tests:

```text
swift test --filter 'MonomialOrderTests|MultivariateMonomialOperationsTests|MultivariatePolynomialDivisionTests'
14 tests passed
```

The additional division cases are included in the 13-test result above. Full `swift test` also passed: 477 tests in 26 suites.

## Not implemented

- multivariate GCD;
- Gröbner basis;
- multivariate factorization;
- multiple-divisor ideal division;
- CAS dispatcher replacement.

## Next phase

Use the stable order and leading-term contracts to implement and validate multivariate division broadly, then design multivariate GCD. Do not infer GCD or factorization capability merely from single-divisor division.
