# CAS P0.5 — MathInput Semantic CAS Adapter

## Scope

This increment connects the semantic state already produced by WorkspaceKit's `MathNodeSemanticLowering` to the Core operation-intent bridge. It does not add a `WorkspaceCommand`, modify FormulaKeyboard, change Plane, or parse any serialized source string.

## Current production chain

```text
EditorState.root
  -> MathNodeSemanticLowering.lower(...)
  -> LoweringResult(expr, diagnostics, sourceMap)
  -> FormulaInputState.semanticState
  -> FormulaSemanticState.prepareCASOperation(...)
  -> CASOperationInputAdapter
  -> CASOperationIntentBridge
  -> CASOperationRequest
```

`FormulaInputState+Sync` continues to update the legacy `source`, `displayLatex`, and `computeExpression` projections for compatibility, but the CAS adapter does not consume any of them.

## Relevant files

| Path | Symbol | Role |
|---|---|---|
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/MathNodeSemanticLowering.swift` | `MathNodeSemanticLowering`, `LoweringResult` | Existing editor AST to semantic `Expr` lowering |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/FormulaInputState+Sync.swift` | `syncDerivedStrings` | Existing synchronization; now retains `LoweringResult.sourceMap` |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/FormulaSemanticState.swift` | `FormulaSemanticState.sourceMap` | Semantic diagnostics and source locations retained with expression |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/CASOperationInputAdapter.swift` | `CASOperationInputAdapter` | Semantic-state to CAS operation preparation |
| same | `CASOperationPreparation` | Structured request, diagnostics and source map result |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CASOperationIntentBridge.swift` | `CASOperationIntentBridge` | Core operation intent to dispatcher request mapping |
| `SharedLibraries/EMathicaWorkspaceKit/Tests/EMathicaWorkspaceKitTests/CASOperationInputAdapterTests.swift` | `CASOperationInputAdapterTests` | Input lowering, diagnostics, source map and Codable golden tests |

## Contract

`CASOperationInputAdapter` accepts only `FormulaSemanticState`. It follows these rules:

1. If there is no semantic expression, it returns no request and preserves all lowering diagnostics.
2. If the lowering result contains an error diagnostic, it returns no request rather than executing a partial expression.
3. If the lowering result is valid, it creates `CASOperationIntentRequest` from `Expr`, then uses the Core bridge.
4. Bridge diagnostics, such as a missing solve variable, are appended to existing lowering diagnostics.
5. `sourceMap` is copied into `CASOperationPreparation` in all success and failure cases.
6. The adapter does not use `source`, `displayLatex`, `computeExpression`, LaTeX, or `ComputeSerializer` output.

## Compatibility

The existing `FormulaSemanticState` initializers remain source-compatible because `sourceMap` has a default empty value. Existing Graphing and Plane consumers continue to read `expression`, `diagnostics`, and `graphClassification` unchanged.

## Not yet delegated

There is intentionally no production `WorkspaceCommand` case or command handler in this increment. The adapter is a callable semantic boundary; Workspace delegation still needs an explicit command/result lifecycle, display result adapter, and app-level golden validation before it should mutate documents.

## Completion evidence

`CASOperationInputAdapterTests` validates:

- a real lowered `MathNode` produces a structured simplify request;
- source-map entries survive the adapter;
- placeholders cannot become a successful string or nil evaluation;
- existing warnings are retained when the bridge adds a missing-variable diagnostic;
- preparation round-trips through Codable.
