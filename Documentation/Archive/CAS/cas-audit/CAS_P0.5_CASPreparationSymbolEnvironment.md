# CAS P0.5 — CAS Preparation Consumes Workspace Symbol Environment

## Objective

This increment closes the remaining gap between the declaration environment
stored in `FormulaSemanticState` and the CAS operation request sent to Core.

## Previous gap

`FormulaSemanticState.symbolEnvironment` was populated during semantic
synchronization, but `CASOperationInputAdapter` previously forwarded only the
stored `Expr` to `CASOperationIntentBridge`. A manually retained or restored
state could therefore still reach CAS with `.unknown` symbols even though its
declarations were available.

## Contract

Before creating `CASOperationIntentRequest`, the adapter now calls:

```text
semanticState.symbolEnvironment
  → canonicalizeUnknownSymbols(expression)
  → CASOperationIntentBridge
  → CASOperationRequest
```

Rules:

- successful canonicalization sends the canonical expression to Core;
- ambiguous declarations block preparation with
  `.ambiguousSymbolBinding`;
- diagnostic paths are enriched from `FormulaSemanticState.sourceMap` when
  available;
- missing declarations leave symbols unchanged for compatibility;
- explicit solve-variable binding remains in the Core bridge for legacy or
  manually constructed states.

## Evidence

| Path | Symbol / test | Evidence |
|---|---|---|
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/CASOperationInputAdapter.swift` | `prepare` | Stored SymbolEnvironment is consumed before CAS bridge |
| same | `enrichedDiagnostics` | Canonicalization paths retain editor source identity |
| `SharedLibraries/EMathicaWorkspaceKit/Tests/EMathicaWorkspaceKitTests/CASOperationInputAdapterTests.swift` | stored environment test | Unknown symbol is canonicalized before simplify request |
| same | ambiguous environment test | Conflicting declarations block request with source path |

## Compatibility

Existing states that use the default empty environment retain their previous
behavior. Existing solve requests still receive explicit-variable handling in
`CASOperationIntentBridge`. No display string, LaTeX string, or UI type enters
the Core request.

## Remaining gate

The next migration boundary is Plane legacy execution: its
`AlgebraExpression` inputs must be lowered with an equivalent declaration
environment before `AlgebraEvaluator` can be retired or delegated.
