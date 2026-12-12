# CAS-S04 Iteration Report: Exact Rational Normalization and Equivalence

Date: 2026-11-06

## Delivered

- Added exact univariate rational-expression normalization to `SymbolicComputationEngine`. Supported inputs use exact rational constants, a single `Symbol` identity, addition, subtraction, multiplication, division, integer powers and unary signs. The implementation extracts numerator and denominator polynomials, computes polynomial GCD, reduces the fraction, and normalizes the denominator using the existing exact arithmetic and `WorkCounter` budgets.
- Preserved every source denominator restriction independently of the reduced candidate. For example, `x/x` normalizes to `1` while retaining `x ≠ 0`; `(x²−1)/(x−1)` normalizes to `x+1` while retaining `x−1 ≠ 0`.
- Added typed `checkEquivalence` results with the scopes `.equalOnCommonDomain` and `.sameDomainAndValues`, conclusions `.established`, `.refuted` and `.unknown`, separated operand conditions, assumptions, diagnostics, rule provenance and optional exact witnesses.
- Rational identity establishment uses exact polynomial cross multiplication after normalization. Same-real-domain analysis uses the radical of excluded polynomials and exact Sturm root counts, so denominator factors without real roots do not change the real domain.
- Explicit polynomial equality premises have limited conditional support: an identity can be established when it follows on premise roots that overlap the expressions' common domain. Unsupported or unresolved assumptions remain `unknown`.

## Evidence and validation

- `swift test --package-path 02-Packages/SymbolicComputation`: Debug passed 31 tests, including existing regression coverage and SageMath differential fixtures.
- `swift test --package-path 02-Packages/SymbolicComputation -c release`: Release passed 31 tests.
- Final consolidation reruns with explicit SageMath 10.9 also passed all 31 tests in Debug and Release; Sage fixture tests each took over one second and were executed, not skipped.
- The eMathica macOS Debug build, all 9 `eMathicaTests`, and the SymbolicComputation iOS Simulator package build passed during CAS-S05 consolidation.
- SageMath 10.9 `FractionField(QQ[x])` differential fixtures cover `x/x = 1`, cancellation identities, alternate rational forms, and a known unequal pair. Candidate results are compared algebraically; display strings are not the correctness oracle.
- Independent cases cover source-domain retention after cancellation, empty domains, unsupported multivariate/transcendental expressions, assumptions, budgets, cancellation and differing domains.
- `git diff --check` passed. Every code path returning `.refuted` includes a nonnil typed witness.

## Limits and residual risks

- The implementation is univariate and exact-number arithmetic is limited by the existing `ExactNumber` Int64 representation and computation budgets. Multivariate expressions, radicals, trigonometric terms and general symbolic functions are unsupported.
- A value mismatch witness is found by bounded exact integer search. For same-domain comparison, a differing domain is refuted only when a bounded search finds a rational excluded point. If roots are irrational, such as `±√2` for `x²−2`, the result is `unknown` with `rationalDomainWitnessUnavailable`; no false refutation is issued. Exact algebraic isolating-interval witnesses are a valuable next extension.
- Conditional proof supports only a narrow class of polynomial equality premises. It is not arbitrary assumption reasoning or a general theorem prover.
- Rule provenance is not a standalone proof certificate. The API remains DRAFT and is not a frozen ABI.

## Architecture, provenance and next work

The work changes only the Swift CAS package, its tests, and the required documentation. `MathSemantics.Expr` remains the single expression authority. SageMath is only a development/test reference; no Python or Sage runtime dependency was added to the application. Sage source was researched as algorithmic context; the Swift polynomial rationalization is an independent implementation and does not translate Sage code.

Next: add exact rational isolating intervals for irrational real domain mismatches using Sturm counts on bounded intervals. This would allow sound typed algebraic domain witnesses while preserving the current rule that unresolved cases return `unknown`.
