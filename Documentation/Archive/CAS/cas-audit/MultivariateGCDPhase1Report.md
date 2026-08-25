# Multivariate Polynomial GCD Foundation Phase 1 Report

## Completed

- Added independent `MultivariatePolynomialGCD`; existing univariate `PolynomialGCD` is unchanged.
- Added `MultivariatePolynomialContentExtractor` for exact coefficient content, common multivariate monomial, and primitive part.
- Reused `MonomialOrder`, `LeadingTerm`, and `MultivariatePolynomialDivision`.
- Added opt-in `CASMultivariatePolynomialGCDCapability` for Expr conversion.
- Added monic normalization and structured unsupported errors.
- Added tests for common monomial, three-variable monomial, coefficient content, difference-of-squares divisors, coprime linear divisors, exact Expr capability, and unsupported general primitive GCD.
- Did not modify Expr, Symbol, MathInput, FormulaDisplay, RationalOperationEngine, or the existing univariate GCD path.

## Supported examples

| Input | Result |
|---|---|
| `gcd(x²y, xy²)` | `xy` |
| `gcd(a²bc, ab²c³)` | `abc` |
| `gcd(2x²+4xy, 2x)` | monic `x`; content metadata `2` |
| `gcd(x²-y², x-y)` | `x-y` under lex order |
| `gcd(a²-b², a+b)` | `a+b` |
| `gcd(x²+y², x+y)` | `1` |

## Explicit limitations

- This is not an arbitrary multivariate GCD algorithm.
- General primitive common factors return `.unsupported(.generalPrimitiveGCD)`.
- Multivariate Euclidean loops, Gröbner basis, Buchberger algorithm, ideal theory, algebraic extensions, and finite-field GCD are not implemented.
- Rational cancellation is not integrated; see `MultivariateRationalCancellationRoadmap.md`.

## Verification

Targeted GCD/content suites:

```text
14 tests passed
```

Full package regression: `492 tests passed in 29 suites`. Existing concurrent workspace changes are preserved and not included in this phase's scope.
