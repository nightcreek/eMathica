# CAS P0.5 — Explicit Symbol Binding Normalization

## Problem found by golden validation

`MathNodeSemanticLowering` represents an unregistered input name such as `x` as `Symbol(name: "x", role: .unknown)`. `EquationSolver` matches variables by complete `Symbol` identity. A solve request carrying `Symbol(name: "x", role: .variable)` therefore could fail to recognize the same spelling in the lowered expression.

## Contract

At the `CASOperationIntentBridge` boundary, only `solve` requests perform this normalization:

- a same-named `.unknown` symbol is rebound to the explicit solve variable;
- same-named `.parameter`, `.objectName`, `.function`, or other non-unknown symbols are preserved;
- function-definition bodies are not rewritten across their local parameter scope;
- simplify, expand, factor, and fraction operations do not perform role guessing;
- the resulting `CASOperationRequest.expression` is the canonical expression actually sent to the dispatcher.

This is an explicit binding operation, not a global heuristic that changes all MathInput symbols to variables.

## Evidence

| Path | Symbol / test | Evidence |
|---|---|---|
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CASOperationIntentBridge.swift` | `bindUnknownSymbol` | Recursive solve-only rebinding |
| `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/CASOperationIntentBridgeTests.swift` | `testSolveBindsSameNamedUnknownSymbolsToExplicitVariable` | Exact quadratic solve succeeds after binding |
| same | `testSolveDoesNotRewriteSameNamedParameter` | Parameter identity is preserved |
| `SharedLibraries/EMathicaWorkspaceKit/Tests/EMathicaWorkspaceKitTests/WorkspaceCASOperationServiceTests.swift` | `testLoweredUnknownSymbolCanBeSolvedThroughExplicitWorkspaceVariable` | Real MathInput lowering reaches exact solve |

## Compatibility and remaining risk

Existing non-solve operations retain their previous symbol roles. This fixes the explicit solve boundary without changing Graphing classification or the default lowering behavior. A future `SymbolTable` contract should make registered variables resolve to canonical roles before lowering, reducing the need for operation-local normalization.
