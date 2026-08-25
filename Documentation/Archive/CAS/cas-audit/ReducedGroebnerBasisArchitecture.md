# Reduced Gröbner Basis Architecture

## Scope

Phase 1 adds a normalization layer on top of the existing Buchberger result. It does not replace or rerun `BuchbergerAlgorithm`, and it does not change `Polynomial`, `Expr`, input, or display layers.

```text
Polynomial generators
        |
        v
BuchbergerAlgorithm
        |
        v
GroebnerBasis
        |
        v
GroebnerBasisReducer
  - monic normalization
  - interreduction
  - zero/redundancy removal
  - deterministic ordering
        |
        v
ReducedGroebnerBasis
```

## Components

### `GroebnerBasisReducer`

`GroebnerBasisReducer` accepts either an existing `GroebnerBasis` or a polynomial array plus a `MonomialOrder`. It returns a `Result`, so coefficient overflow, division failure, and normalization budgets remain explicit rather than being silently converted into an incomplete basis.

The reducer performs repeated passes. During a pass, each polynomial is reduced by all other current polynomials. Zero remainders are removed, nonzero remainders are made monic, and leading-monomial redundancies are removed. The pass repeats until the polynomial array is unchanged.

### `ReducedGroebnerBasis`

`ReducedGroebnerBasis` is a value object containing the canonical polynomial array, the monomial order, and normalization statistics. It exposes the same basis-reduction operation needed by later equation-solving layers.

## Mathematical contracts

- Every nonzero basis polynomial has leading coefficient `1`.
- No polynomial is reducible by the other basis polynomials under the selected monomial order.
- A polynomial whose leading monomial is properly divisible by another basis leading monomial is removed after interreduction.
- Terms and basis elements are ordered using `MonomialOrder`; variable names are never compared as strings by the reducer.
- The input is assumed to already be a Gröbner basis. This layer normalizes that result; it does not prove ideal completeness.

## Stability and boundaries

The reducer is intentionally opt-in through `GroebnerBasis.reduced(...)`. Existing Buchberger and univariate algorithms remain available. Budget limits prevent an accidental non-terminating or excessively large normalization run. Equation solving, ideal membership policy, and advanced reduced-basis optimizations remain future layers.
