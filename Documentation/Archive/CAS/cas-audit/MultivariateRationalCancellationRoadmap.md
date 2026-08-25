# Multivariate Rational Cancellation Roadmap

This document is a future integration plan. Phase 1 does not modify `RationalOperationEngine` or the default fraction path.

## Preconditions

- stable `Polynomial` and `ExactRational` domains;
- explicit `MonomialOrder`;
- verified multivariate GCD result;
- exact quotient verification for numerator and denominator;
- retained original denominator nonzero condition.

## Future flow

```text
P / Q
  |
MultivariatePolynomialGCD(P, Q)
  |
g, P/g, Q/g with zero remainders
  |
(P/g) / (Q/g)
  |
original Q != 0 condition retained
```

Target example:

```text
(x²-y²)/(x-y) -> x+y
condition: x-y != 0
```

## Non-goals

- no default dispatcher replacement in this phase;
- no cancellation of functions, radicals, symbolic powers, or approximate coefficients;
- no deletion of denominator domain conditions;
- no assumption that single-divisor division is a complete multivariate GCD;
- no Gröbner basis, partial fractions, or multivariate factorization.

