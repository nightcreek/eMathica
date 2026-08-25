# CAS Differentiation — Division Assumption Contract

## 1. Workspace Status

This phase preserves the existing dirty worktrees. No reset, cleanup, commit, or
push was performed. `SharedLibraries` remains on `main` at
`16b2af582b8e3cc51d1dc8a3dc230eb50850c881`, ahead of `origin/main` by 17;
`eMathica` remains on `main` at `288677d182062523d061b4bd586a3c5d042e90b2`,
ahead by 5. Both worktrees were dirty before this phase.

## 2. Existing Division Rule Audit

The legacy rule is in
`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SymbolicDifferentiator.swift`.
The step-producing copy is in
`CASCore/SymbolicDifferentiatorSteps.swift`. Both construct
`(u'v - uv') / v²`; the former previously returned it without checking the
domain, while the latter stored only the display string
`分母在考虑的定义域内非零`. That string was not machine-verifiable and the
legacy optional result could therefore lose `v != 0`.

## 3. Structured Condition Migration

`DifferentiationContract.swift` now handles a top-level `.divide` through the
existing `DifferentiationContext` and `AssumptionSet` APIs. It creates exactly
one required assumption:

```text
nonzero(denominator)
```

The rule returns `success` when the context proves it,
`successWithConditions` when it is unknown, and `invalid` when it is
disproven. The derivative is never returned as a proven result after a zero
denominator is established.

## 4. DifferentiationResult Behavior

Examples:

| Expression | Context | Result |
|---|---|---|
| `1 / x` | no assumptions | `successWithConditions` |
| `1 / x` | `nonzero(x)` | `success` |
| `1 / 0` | any consistent context | `invalid` |
| `x / 0` | any consistent context | `invalid` |
| nested unsupported division shape | any | `unsupported` |

## 5. DerivationStep Integration

The quotient step keeps the existing presentation condition but now also sets
`DerivationStep.requiredAssumptions` to `AssumptionSet([.nonzero(v)])`.
`DifferentiationSuccess.requiredAssumptions` carries the same semantic fact.

## 6. Legacy API Projection

`differentiateWithSteps` projects only a proven structured division result.
Thus `1/x` returns `nil` without assumptions. The old direct
`differentiate(_:withRespectTo:) -> Expr?` also now rejects symbolic or zero
denominators unless nonzero is provable from the denominator itself, while a
constant nonzero denominator remains compatible. The context API is the path
for caller-supplied assumptions.

## 7. Symbol Identity

The rule uses full `Symbol` equality through the existing differentiator.
Tests cover `a/x`, `a/y`, `d/dy(a/y)`, and same-name symbols from different
namespaces. A local `x` is not treated as the context's global `x`.

## 8. Tests

Added regression coverage for:

- `d(x/x)`;
- `d(1/x)`;
- `d((x+1)/(x-1))`;
- explicit `nonzero(x)` assumptions;
- `1/0` and `x/0`;
- full Symbol identity;
- structured `DerivationStep` conditions;
- legacy nil/proven projection.

## 9. Remaining Non-Migrated Rules

Division is migrated only at the new structured entry point. Other derivative
rules still use their existing recursive implementation and string conditions.
Nested division is conservatively rejected by the new entry point until the
recursive rule-result protocol can propagate assumptions through every child.
`logBase` is an earlier completed phase and was not changed here.

## 10. Ready / Not Ready for Next Rule Migration

Ready for review of this division slice. Not ready to migrate the next rule
until the project decides whether nested rule composition should use a shared
accumulator or nested `DifferentiationResult` values. The current boundary
prevents condition loss but intentionally does not claim full recursive
assumption propagation.

## 11. Files Changed

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/DifferentiationContract.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/SymbolicDifferentiatorSteps.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SymbolicDifferentiator.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SymbolicDifferentiatorTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SymbolicDifferentiatorStepTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/ExprSerializerTests.swift`
- `eMathica/Documentation/cas-audit/CAS_DifferentiationDivisionAssumptionContract.md`

No fraction reducer, canonicalizer, logBase, solver, Plane, Graphing, or UI
files were modified by this phase.

## 12. Validation

The targeted differentiator suite passed 14 tests. Full MathCore,
MathInputKit, and WorkspaceKit package tests are the required final validation
for this phase; their exact results are recorded in the task handoff.

## 13. Repository Changes

Only the scoped division migration, its tests, and this documentation were
added or changed by this phase. Existing unrelated dirty files remain
untouched. No commit or push was performed.
