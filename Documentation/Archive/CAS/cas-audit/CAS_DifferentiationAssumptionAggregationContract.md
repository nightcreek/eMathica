# CAS Differentiation — Assumption Aggregation Contract

## 1. Workspace Status

Both repositories were already dirty. This phase preserved all unrelated
changes and performed no commit, push, reset, cleanup, or stash operation.

## 2. Current Assumption Flow

The recursive path now distinguishes:

- `inputAssumptions`: facts supplied by the caller;
- `requiredAssumptions`: facts requested by derivative rules;
- `unresolvedConditions`: required facts not proven by input or safe local
  implication;
- `conflicts`: contradictory input or rule requirements.

`DerivationStep.requiredAssumptions` remains the per-rule trace, while
`DifferentiationSuccess` carries the aggregate result.

## 3. Aggregation Design

`CASCore/DifferentiationContract.swift` adds
`DifferentiationAssumptionContext` with:

```swift
inputAssumptions
requiredAssumptions
unresolvedConditions
conflicts
proving(_:)
addingRequired(_:)
merging(_:)
including(_:)
```

It is a value type with no global state and no theorem prover. It uses the
existing `AssumptionSet` truth model and canonicalization behavior.

## 4. Merge Semantics

Required assumptions are merged structurally, canonicalized, and deduplicated.
Existing required conditions may provide safe local implications for later
conditions. For example, `positive(x)` proves `nonzero(x)`. Symbol identity
remains part of the expression, so `x@A` and `x@B` do not merge.

## 5. Conflict Handling

Contradictory input such as `positive(x)` and `zero(x)` is retained in
`conflicts`. A required fact disproven by input is also recorded as a conflict.
The finalization boundary returns `invalid`; it never returns `success` with a
non-empty conflict set.

## 6. Recursive Propagation

The existing `logBase` and division formulas are unchanged. Their recursive
children now use the structured differentiation path and return their
`DifferentiationSuccess` payloads. The parent includes each child result before
adding its own requirements, then deduplicates and classifies the aggregate.

For `d(log_2(x) / x)`, the resulting requirements include the inner log-base
conditions and the outer denominator condition, including `positive(x)` and
`nonzero(x)`. No new differentiation formula was introduced.

## 7. Derivation Integration

Every migrated rule still writes its local condition to
`DerivationStep.requiredAssumptions`. The final result also contains:

```text
requiredAssumptions
unresolvedConditions
conflicts
```

Display strings remain presentation-only.

## 8. Legacy Projection

The assumptions-aware legacy-shaped overload returns `Expr` only for a
structured `success`. `successWithConditions`, `invalid`, and `unsupported`
all project to `nil`. The no-assumption legacy API therefore cannot silently
discard unresolved recursive conditions.

## 9. Tests

Added coverage for:

- duplicate `nonzero(x)` requirements;
- `positive(x)` implying `nonzero(x)`;
- contradictory assumptions;
- namespace-preserving assumptions;
- nested `d(log_2(x) / x)` propagation;
- per-step structured assumptions;
- legacy conservative projection.

## 10. Remaining Risks

Only `logBase` and division participate in the new recursive aggregation path.
Other derivative rules still use the legacy step-producing recursion and
string conditions. This phase intentionally does not migrate `ln`, `sqrt`, or
power, and does not add formulas.

## 11. Ready / Not Ready for Next Rule Migration

The aggregation infrastructure is ready for review and provides the required
base for the next rule migration. The next rule should still be migrated one
at a time, with tests proving that its conditions enter this context rather
than bypassing it.

## 12. Files Changed

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/DifferentiationContract.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SymbolicDifferentiatorStepTests.swift`
- `eMathica/Documentation/cas-audit/CAS_DifferentiationAssumptionAggregationContract.md`

No fraction reducer, canonicalizer, solver, Plane, Graphing, UI, division
formula, or logBase formula was changed in this phase.

## 13. Validation

Passed:

- MathCore XCTest: 217 tests;
- MathCore Swift Testing: 425 tests;
- MathInputKit: 118 tests;
- WorkspaceKit: 119 tests;
- `git diff --check` for both repositories.

Existing redundant-`public` warnings remain; no new warning was introduced by
the aggregation contract.

## 14. Repository Changes

Only the assumption aggregation infrastructure, its tests, and this document
were added or changed for this phase. No commit or push was performed.
