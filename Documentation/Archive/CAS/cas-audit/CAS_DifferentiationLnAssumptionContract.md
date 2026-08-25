# CAS Differentiation — `ln` Assumption Contract

## 1. Workspace Status

`SharedLibraries` remains on `main` at
`16b2af582b8e3cc51d1dc8a3dc230eb50850c881`, ahead of `origin/main` by 17.
`eMathica` remains on `main` at
`288677d182062523d061b4bd586a3c5d042e90b2`, ahead by 5. Both worktrees were
already dirty and were preserved.

## 2. Existing `ln` Rule Audit

The existing formula was in
`SemanticCore/SymbolicDifferentiator.swift` and the step trace was in
`CASCore/SymbolicDifferentiatorSteps.swift`. The old rule produced `u'/u` but
stored `内层函数大于 0` only as a string condition. The old optional API could
therefore return an expression without proving the real-domain requirement.

## 3. Domain Contract

The migrated rule is limited to real-valued elementary expressions:

```text
d ln(u) / dx = u' / u
required: positive(u)
```

No rule was added for complex logarithms, branch cuts, or automatic polynomial
positivity. In particular, the implementation does not infer `x² > 0`,
`x*x != 0`, or `x != 0` unless the existing assumption model proves it.

## 4. Structured Condition Migration

The structured recursive entry point now recognizes `.function(.ln, ...)` and
adds `AssumptionSet([.positive(argument)])` through
`DifferentiationAssumptionContext`.

- `ln(x)` without assumptions → `successWithConditions`;
- `ln(x)` with `positive(x)` → `success`;
- `ln(exp(x))` without assumptions → `success`, because the existing truth
  model proves `exp(x) > 0`;
- zero or negative input assumptions → `invalid`.

Malformed arity is invalid and unsupported inner expressions are propagated as
unsupported.

## 5. Assumption Propagation

The inner derivative is computed through the existing recursive aggregation
path. Its required, unresolved, and conflict state is included before the ln
rule adds `positive(argument)`. This preserves conditions for expressions such
as `ln(x)/x` and `ln(exp(x))/x` without changing the division or logBase rules.

## 6. Conflict Handling

`zero(x)` and `negative(x)` disprove `positive(x)` and therefore produce
`invalid`. Contradictory input assumptions are never converted to success.

## 7. Derivation Integration

The ln derivation step contains:

```text
requiredAssumptions: positive(argument)
```

The display string remains available as `内层函数大于 0`, but it is not the
mathematical source of the condition.

## 8. Legacy Projection

The legacy `Expr?` APIs now project only proven ln derivatives. Thus
`differentiate(ln(x))` returns `nil` without assumptions, while the
assumptions-aware overload returns the derivative when `positive(x)` is
provided. `ln(exp(x))` can project successfully because positivity is proven by
the existing assumption model.

## 9. Tests

Added or updated tests cover:

- `ln(x)` and `ln(y)`;
- same-name Symbols in different namespaces;
- `ln(exp(x))` positivity proof;
- positive, zero, negative, and unknown argument conditions;
- `ln(x)/x` and `ln(exp(x))/x` condition aggregation;
- structured DerivationStep assumptions;
- `DifferentiationResult` Codable round-trip;
- conservative legacy projection.

## 10. Remaining Rules

Not migrated in this phase:

- power;
- sqrt;
- log and lg;
- trigonometric functions;
- solver and all non-differentiation modules.

Division, logBase, fraction reducer, and canonicalizer were not modified.

## 11. Ready / Not Ready

The ln migration is ready: its real-domain requirement is explicit, propagated,
and tested. The next rule may be migrated one at a time through the same
aggregation context. A broader differentiator migration is still not claimed.

## 12. Files Changed

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/DifferentiationContract.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/SymbolicDifferentiatorSteps.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SymbolicDifferentiator.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SymbolicDifferentiatorStepTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SymbolicDifferentiatorTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/CASMathematicalGeneralityAuditTests.swift`
- `eMathica/Documentation/cas-audit/CAS_DifferentiationLnAssumptionContract.md`

## 13. Validation

Passed:

- MathCore XCTest: 223 tests;
- MathCore Swift Testing: 425 tests;
- MathInputKit: 118 tests;
- WorkspaceKit: 119 tests;
- `git diff --check` for both repositories.

Only existing redundant-`public` warnings remain; no new ln-specific warning
was introduced.

## 14. Repository Changes

No commit or push was performed. Existing unrelated modifications were
preserved. Only the ln contract integration, affected regression expectations,
tests, and this document were changed for this phase.
