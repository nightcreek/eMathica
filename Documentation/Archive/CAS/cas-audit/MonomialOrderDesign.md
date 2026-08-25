# Multivariate monomial order foundation

This foundation adds an opt-in order over the existing sparse
`PolynomialMonomial` representation. It does not change polynomial storage,
expression formatting, arithmetic, or any existing dispatcher behavior.

## API

`MonomialOrder.lex` and `MonomialOrder.gradedLex` select the two supported
orders. Pass the variable list, greatest-to-least significant, through
`compare(_:_:variables:)` or the leading-term APIs' `variables:` parameter.
Comparison operates on exponent vectors; the new leading-term API does not
serialize or render symbols.

- `lex`: compare exponents in variable-list order.
- `gradedLex`: compare total degree first, then use the same lexicographic
  tie-break.

`Polynomial` has opt-in `leadingMonomial(using:)`,
`leadingCoefficient(using:)`, and `leadingTerm(using:)` methods. The same
operations are available through the `LeadingTerm` namespace. They return
`nil` for the zero polynomial.

The supplied variable list should contain every symbol used by compared
monomials. If omitted, the existing order implementation supplies its
deterministic fallback ordering. This API does not change that existing
behavior.

## Scope boundary

This is only a comparison and leading-term foundation. It does not add
division, reduction, Gröbner-basis operations, or change the existing
`PolynomialDomain.swift` APIs.
