# Algebraic Number Phase 1 Report

## Completed

- Added `MinimalPolynomial` over the existing `Polynomial` domain.
- Added `AlgebraicNumber` with root selection and exact power-basis coordinates.
- Added `ExactNumber` as the rational/algebraic result boundary.
- Added exact square-root construction without floating-point arithmetic.
- Added rational interaction, addition, multiplication, and nonnegative integer powers.
- Added quotient-ring normalization through existing univariate polynomial division.
- Added structural equality with no approximation fallback.
- Kept `Expr`, MathInput, FormulaDisplay, and existing integer/rational APIs unchanged.

## Validated behavior

- `sqrt(2)` → algebraic value defined by `t² - 2`, positive real root.
- `sqrt(4)` → exact rational `2`.
- `sqrt(2) + sqrt(2)` → coordinates representing `2sqrt(2)`.
- `sqrt(2) * sqrt(2)` → exact rational `2`.
- `(1 + sqrt(2))²` → coordinates representing `3 + 2sqrt(2)`.
- `sqrt(2)² == 2` without floating-point comparison.

## Phase 1 limits

This is not yet a complete real algebraic-number system. It does not provide root isolation, algebraic ordering/comparison, cubic or quartic radical construction, complex roots, general field composita, or polynomial-solver integration. Operations crossing distinct extensions return an explicit unsupported/incompatible result.
