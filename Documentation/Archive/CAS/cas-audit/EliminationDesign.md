# Polynomial System Elimination Design

## `EliminationEngine`

`EliminationEngine` receives a `ReducedGroebnerBasis` and a selected variable. It retains basis elements whose monomials contain no other variables and returns both the candidate list and the lowest-degree candidate when one exists.

This is a projection/extraction boundary, not a new algebra algorithm. The ideal computation remains owned by Buchberger and basis normalization remains owned by `GroebnerBasisReducer`.

## Root and back-substitution contract

For each variable, the solver specializes basis polynomials with assignments already found for later variables. A remaining univariate polynomial is passed to `PolynomialRootExtractor`:

- degree 1: exact linear root;
- degree 2: exact rational roots when provable by the rational-root procedure;
- all other cases: explicit unsupported.

Each root creates a branch. Earlier variables are then solved from specialized linear/quadratic relations. Every completed branch is verified against the original system, preventing an elimination candidate from being reported without an exact residual check.

## Future extensions

The extraction layer can later consume algebraic-number roots, triangular decompositions, multiple elimination ideals, and solution-set conditions. Those extensions should not broaden the Phase 1 root extractor implicitly.
