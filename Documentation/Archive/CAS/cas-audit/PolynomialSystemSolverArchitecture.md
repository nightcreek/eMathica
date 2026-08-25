# Polynomial System Solver Architecture

## Phase 1 pipeline

```text
Expr equations or Polynomial generators
              |
              v
       PolynomialSystem
              |
              v
       BuchbergerAlgorithm
              |
              v
       GroebnerBasis.reduced()
              |
              v
       EliminationEngine
              |
              v
   PolynomialRootExtractor
              |
              v
        Exact back-substitution
```

`PolynomialSystem` owns the generators, declared variables, elimination order, and structured assumptions. Expression equations are converted structurally: `lhs = rhs` becomes `lhs - rhs`, and non-equation expressions are interpreted as a polynomial equal to zero.

The default order is lexicographic with the declared variable order. For `[x, y]`, the order is `x > y`; this makes the later variable a natural elimination candidate when a reduced basis contains a univariate polynomial.

## Solver boundary

`PolynomialEquationSolver` is opt-in and consumes the existing Buchberger and reduced-basis APIs. It does not modify the existing general `EquationSolver`. Phase 1 returns exact rational assignments only. Linear roots and quadratic roots whose roots are rational are supported; non-rational quadratic roots, higher degree, transcendental expressions, inequalities, and underdetermined systems return an explicit unsupported result.

An inconsistent ideal containing the constant polynomial `1` is reported as `noSolution`. Candidate assignments are verified by exact polynomial substitution against every original generator before being returned.
