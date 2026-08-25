# CAS P0.5 — Operation Intent Bridge

## Scope

This increment establishes the first stable bridge from an operation selected by an input surface to the existing unified CAS dispatcher. It does not change `WorkspaceCommand`, `FormulaKeyboard`, `FormulaDisplay`, `MathInput` editing nodes, or Plane integration.

## Code facts

| Path | Symbol | Role |
|---|---|---|
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CASOperation.swift` | `CASOperationKind`, `CASOperationRequest`, `CASOperationDispatcher` | Execution-facing operation contract and dispatcher |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CASOperationIntentBridge.swift` | `CASOperationIntent` | Input-facing operation vocabulary |
| same | `CASOperationIntentRequest` | Codable semantic payload: intent + `Expr` + optional variable |
| same | `CASOperationIntentBridge` | Validates and maps the semantic payload to `CASOperationRequest` |
| `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/CASOperationIntentBridgeTests.swift` | `CASOperationIntentBridgeTests` | Mapping, diagnostics, Codable and execution golden tests |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/ExprDiagnostic.swift` | `ExprDiagnosticCode.incompleteOperationExpression` | Explicit diagnostic for incomplete/unknown semantic input |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Commands/WorkspaceCommand.swift` | `WorkspaceCommand` | Existing app/workspace command enum; unchanged in this increment |
| `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Serialization/MathEditorSerialization.swift` | `SourceSerializer`, `ComputeSerializer` | Existing editor projections; not used by the CAS bridge |

## Boundary decision

The bridge belongs in `EMathicaMathCore`, because both its input and output are semantic/CAS values. It has no dependency on SwiftUI, WorkspaceKit, FormulaKeyboard, FormulaDisplay, LaTeX, or source strings.

The intended call chain is now:

```text
MathInput editor state
  -> existing semantic lowering (future integration point)
  -> Expr
  -> CASOperationIntentRequest
  -> CASOperationIntentBridge
  -> CASOperationRequest
  -> CASOperationDispatcher
  -> typed CASOperationResult
```

`WorkspaceCommand` remains an application command surface. A future Workspace handler may construct `CASOperationIntentRequest`, but this increment deliberately does not add a new command case or mutate Workspace state.

## Validation semantics

- The bridge accepts only `Expr`; it never parses LaTeX or `ComputeSerializer` output.
- Any nested `Expr.unknown` is rejected with `incompleteOperationExpression`.
- `solve` requires an explicit `Symbol`, preserving the existing operation contract.
- Other operations preserve the optional variable without inventing a new binding model.
- Intent requests are Codable and round-trip without a string representation.

## Non-goals and remaining gap

At the time of this document, this was not yet a MathInput adapter. The follow-up [CAS_P0.5_MathInputCASAdapter.md](CAS_P0.5_MathInputCASAdapter.md) now provides that WorkspaceKit adapter using the existing semantic lowering result and carrying diagnostics/sourceMap without reparsing serialized strings.

## Completion gate

The Core gate is satisfied when intent mapping, incomplete-expression rejection, explicit solve-variable validation, Codable round-trip, and dispatcher execution pass. Workspace/keyboard delegation is a separate gate and remains not ready until a production command path is added with app-level compatibility containment and golden validation.
