# Multivariate GCD Architecture

## Boundary

The existing `PolynomialGCD` remains the univariate Euclidean implementation. Phase 1 adds an independent `MultivariatePolynomialGCD` capability and does not alter that API.

```text
Polynomial
  |
MultivariatePolynomialContentExtractor
  |-- coefficient content
  |-- common monomial
  |-- primitive part
  v
MonomialOrder + LeadingTerm
  |
MultivariatePolynomialDivision
  |
MultivariatePolynomialGCD
```

## Phase 1 proof boundary

The new capability returns a GCD only when it can prove one of these cases:

1. the common coefficient/monomial content is the supported factor;
2. one primitive polynomial divides the other exactly by single-divisor multivariate division;
3. a remaining primitive divisor is linear and its exact division fails, proving the linear factor is not common.

General multivariate primitive GCD is returned as structured `unsupported`. The implementation does not run a multivariate Euclidean loop, because single-divisor multivariate remainders do not by themselves define a valid Euclidean GCD algorithm.

## Result

`MultivariatePolynomialGCDResult` contains:

- monic `gcd`;
- diagnostic `divisionCount`;
- extracted coefficient content metadata;
- extracted common monomial metadata.

The GCD is normalized over `ExactRational` so its leading coefficient under the selected `MonomialOrder` is positive one. The metadata preserves the content fact without returning a non-monic GCD such as `2x`.

## Future extension

A complete multivariate GCD requires a separately specified algorithm, such as recursive content/primitive reduction with pseudo-division/subresultants or a Gröbner/Buchberger-based route. It must preserve the same order and leading-term contracts.

