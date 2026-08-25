# Algebraic Number Arithmetic Design

## Addition and multiplication

When two values have the same minimal polynomial and root selection, coordinates are added or multiplied as polynomials in `t`. Products are reduced modulo the defining polynomial using the existing univariate `PolynomialDivision` implementation. A result with only a constant coordinate normalizes back to `ExactRational`.

Examples in the `t^2 - 2` extension:

- `t + t` → coordinates `[0, 2]`;
- `t * t` → coordinates `[2]`;
- `(1 + t)^2` → coordinates `[3, 2]`.

Rational scalars are injected into coordinate zero. Nonnegative integer powers use exponentiation by squaring and the same quotient reduction after every multiplication.

## Equality

Equality is structural over the canonical minimal-polynomial identity, root selection, and normalized power-basis coordinates. It never compares approximations. This establishes reliable equality for independently constructed copies of `sqrt(2)` and for exact reductions such as `sqrt(2)^2 = 2`.

## Explicit compatibility boundary

Two values from different defining extensions, such as `sqrt(2)` and `sqrt(3)`, are not combined in Phase 1. The operation returns `incompatibleExtensions`; it does not assume a common primitive element or silently approximate. General number-field composition is a future capability.
