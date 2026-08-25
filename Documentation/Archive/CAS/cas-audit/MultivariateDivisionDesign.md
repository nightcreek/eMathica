# Multivariate Division Design

Phase 1 implements division by one divisor over exact rational coefficients.

## Algorithm

For dividend `f` and divisor `g`:

1. Select `LM(f)` and `LM(g)` under an explicit `MonomialOrder`.
2. If `LM(g)` divides `LM(f)`, add `LT(f)/LT(g)` to the quotient and subtract the product.
3. Otherwise move `LT(f)` to the remainder and subtract it from the pending polynomial.
4. Repeat until the pending polynomial is zero.

The result is `quotient` and `remainder`, with the usual single-divisor multivariate division invariant.

## Non-goals

- multiple-divisor ideal division;
- multivariate GCD;
- Buchberger algorithm;
- factorization;
- dispatcher replacement.

The implementation is deliberately separate from the existing univariate `PolynomialDivision`.

