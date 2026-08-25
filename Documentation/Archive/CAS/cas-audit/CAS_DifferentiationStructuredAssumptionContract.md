# CAS Differentiation — Structured Assumption Contract

## 1. Workspace Baseline

This phase was audited against the existing dirty worktrees. No cleanup, reset,
commit, or push was performed.

| Repository | Branch | HEAD | Worktree | Upstream |
|---|---|---|---|---|
| `SharedLibraries` | `main` | `16b2af582b8e3cc51d1dc8a3dc230eb50850c881` | dirty; pre-existing changes plus this phase | `origin/main`, ahead 17 |
| `eMathica` | `main` | `288677d182062523d061b4bd586a3c5d042e90b2` | dirty; pre-existing changes | `origin/main`, ahead 5 |

The prior `AssumptionCanonicalizationAndFractionMigration` phase is treated as
an existing dependency and was not re-audited or modified here.

## 2. Current SymbolicDifferentiator Capability

`SemanticCore/SymbolicDifferentiator.swift` remains a recursive Expr-based
differentiator with an `Expr?` legacy result. It supports constants, full
`Symbol` equality, sums, products, quotients, powers, negation, and a finite
set of elementary functions. `CASCore/SymbolicDifferentiatorSteps.swift`
adds ordered `DerivationStep` traces.

The old implementation is not yet a general assumption-aware differentiator:
most domain conditions are presentation strings, and unsupported branches still
collapse to `nil`. This phase establishes the new boundary and migrates only
`logBase`.

## 3. Rule Audit

| Rule | Current behavior | Required assumptions | Risk |
|---|---|---|---|
| Constant | returns `0` | none | low |
| Symbol | compares complete `Symbol` value | none | low; not name-only |
| Addition | recursively differentiates every term | each term supported | failure still projects to `nil` in legacy path |
| Multiplication | recursive product rule | factors supported | conditions not yet structured |
| Division | quotient rule | denominator nonzero on domain | string-only condition; not migrated |
| Power | constant-exponent rule or `u^v -> exp(v ln u)` | exponent independence / real-domain assumptions | generalized power domain is not represented structurally |
| `exp` | chain rule | inner differentiable | string-only condition |
| `ln`, `log`, `lg` | standard local formulas | positive real argument | string-only condition |
| Trigonometric / hyperbolic | finite chain-rule formulas | function-specific domain where relevant | string-only condition |
| `logBase` | now uses `[base, argument]`, rejects variable base | base independent of variable; base > 0; base != 1; argument > 0 | structured only for this migrated rule |
| Unsupported nodes/functions | returns `nil` / structured unsupported | none | callers must not interpret `nil` as a mathematical result |

## 4. DifferentiationContext

`CASCore/DifferentiationContract.swift` adds:

```swift
DifferentiationContext(
    variable: Symbol,
    assumptions: AssumptionSet
)
```

It carries semantic identity, not a variable name string, and has no global
state. `CASOperationDispatcher` now constructs this context directly from
`CASOperationRequest.variable` and `.assumptions` for `.differentiate`.

## 5. DifferentiationResult

The structured result distinguishes:

- `success(DifferentiationSuccess)` — all conditions proven;
- `successWithConditions(DifferentiationSuccess)` — derivative produced and
  unresolved assumptions retained;
- `assumptionsInsufficient(AssumptionSet)` — reserved status for a future
  boundary that must stop before producing a result;
- `invalid(reason:)` — input or domain contradiction;
- `unsupported(reason:)` — no sound rule in the current contract.

`DifferentiationSuccess` contains `derivative`, ordered `steps`, and the full
`requiredAssumptions`. `DerivationStep.requiredAssumptions` is the semantic
carrier; its `conditions: [String]` remains only a legacy presentation field.

## 6. logBase Migration

The evaluator and function registry define `logBase` arguments as
`[base, argument]`. The previous step-producing branch read them in the
opposite order. The migrated rule now computes:

```text
d log_b(u) / dx = u' / (u * ln(b))
```

only for a constant base. The required assumption set is:

```text
positive(b)
nonzero(b - 1)
positive(u)
```

With no assumptions, `log_2(x)` is `successWithConditions`. With explicit
conditions it is `success`. Bases 0 and 1 are `invalid`. Malformed arity and
unsupported inner expressions are rejected without a derivative.

## 7. Variable-Base Safety

`log_x(x)` and `log_(x + 1)(x)` return `unsupported`; they never use the
constant-base formula. This is an intentional boundary, not a claim that the
variable-base formula is implemented. Nested `logBase` is also conservatively
unsupported in this first slice so the old recursive path cannot silently
apply the wrong rule.

## 8. Legacy API Projection

The old `differentiate(_:withRespectTo:) -> Expr?` and
`differentiateWithSteps` APIs remain available. For a migrated `logBase`, they
return an expression only when all required assumptions are proven. Otherwise
they return `nil`. The dispatcher uses the structured API and projects proven
and conditional successes to the existing typed operation result; invalid and
unsupported states become structured diagnostics.

## 9. Derivation Condition Propagation

The migrated `logBase` step contains both human-readable conditions and the
structured `AssumptionSet`. The result repeats the complete set, allowing a
consumer to distinguish “formula produced with unresolved conditions” from
“formula proven under the supplied context”. Other derivative rules still use
legacy condition strings and are therefore not ready for broad assumption
contract migration.

## 10. Tests

Added to `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SymbolicDifferentiatorStepTests.swift`:

- full Symbol identity, including same-name symbols in different namespaces;
- `log_2(x)` unresolved conditions and exact derivative shape;
- symbolic base with explicit positive/non-one and argument assumptions;
- variable bases `x` and `x + 1` rejected as unsupported;
- invalid bases 0 and 1;
- conservative legacy projection (`nil` when conditions are unresolved);
- structured result and required-assumption propagation.

## 11. Remaining Limitations

The existing differentiator still has string-only conditions for quotient,
power, logarithm, root, inverse trigonometric, and tangent rules. Its general
power rewrite is not a proof engine for all real/complex domains. Unsupported
nodes still use optional failure in the legacy implementation. These are
known migration boundaries and were not expanded in this phase.

## 12. Ready / Not Ready

Ready for this narrow `logBase` contract slice and its dispatcher path.

Not ready for broader differentiator migration. The remaining rules do not yet
carry structured domain conditions consistently, so extending them before a
shared rule-result protocol would recreate the condition-loss risk.

## 13. Files Changed

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/DifferentiationContract.swift`
  — context, structured result, and migrated log-base contract.
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/SymbolicDifferentiatorSteps.swift`
  — conservative legacy projection and corrected log-base argument order.
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CASOperation.swift`
  — dispatcher integration with `CASOperationRequest.assumptions`.
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SymbolicDifferentiatorStepTests.swift`
  — contract tests.
- `eMathica/Documentation/cas-audit/CAS_DifferentiationStructuredAssumptionContract.md`
  — this document.

No fraction reducer, canonicalizer, solver, Plane, Graphing, or UI files were
modified by this phase.

## 14. Validation

Executed:

```text
swift test --filter SymbolicDifferentiatorStepTests
swift test
```

The targeted suite passed 10 tests. The full `EMathicaMathCore` package suite
passed 425 tests in 17 suites. Existing warnings remain in unrelated math
types (`public` modifiers redundant in public extensions); no new warning was
introduced by the contract files.

## 15. Repository Changes

Production code was modified only within the explicitly scoped differentiator
contract and dispatcher path. This audit document and the contract tests were
created. No commit and no push were performed. Existing unrelated dirty files
were preserved.
