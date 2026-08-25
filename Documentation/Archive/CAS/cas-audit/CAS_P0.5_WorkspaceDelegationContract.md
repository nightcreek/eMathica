# CAS P0.5 — Workspace Delegation Contract

## Scope

This increment establishes the first Workspace-facing CAS request/result boundary. It intentionally does not add a `WorkspaceCommand` case, mutate `EMathicaDocument`, emit a UI effect, or alter Plane and FormulaKeyboard handlers.

## Code facts

| Path | Symbol | Role |
|---|---|---|
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Commands/WorkspaceCommand.swift` | `WorkspaceCommand` | Existing `Hashable` UI/workspace command enum; unchanged |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Commands/ModuleCommandHandling.swift` | `ModuleCommandHandler`, `ModuleCommandOutput` | Existing command-handler and document/effect output contract; unchanged |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/CASOperationInputAdapter.swift` | `CASOperationInputAdapter`, `CASOperationPreparation` | Semantic state to Core request preparation |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/WorkspaceCASOperationService.swift` | `WorkspaceCASOperationRequest` | Workspace-facing operation payload |
| same | `WorkspaceCASOperationResult` | Typed result plus preparation diagnostics/source map |
| same | `WorkspaceCASOperationService` | Non-mutating delegation to `CASOperationDispatcher` |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CASOperationPresentation.swift` | `CASOperationPresentation` | Display-neutral input/output/steps/conditions/solutions projection |
| `SharedLibraries/EMathicaWorkspaceKit/Tests/EMathicaWorkspaceKitTests/WorkspaceCASOperationServiceTests.swift` | `WorkspaceCASOperationServiceTests` | Execution, failure containment, Codable and semantic golden tests |

## Boundary decision

`WorkspaceCommand` is currently `Hashable`, while the semantic `Expr` graph and CAS request are not a frozen Hashable command value. Adding a CAS request directly to the existing enum would force an unrelated expansion of Hashable conformance across the semantic model and make command identity an accidental CAS serialization policy.

The current boundary is therefore:

```text
Workspace/UI intent
  -> WorkspaceCASOperationRequest
  -> WorkspaceCASOperationService
  -> FormulaSemanticState
  -> CASOperationInputAdapter
  -> CASOperationDispatcher
  -> WorkspaceCASOperationResult
```

The service is deliberately outside `EMathicaMathCore`, but depends only on Core semantic/CAS types. Core still has no dependency on WorkspaceKit, SwiftUI, FormulaDisplay, or DocumentKit.

Successful results now include `CASOperationPresentation`. It carries structured `Expr` values, `DerivationStep` values, fraction domain conditions, equation solution sets, and verification records. FormulaDisplay may later adapt this value to a `FormulaDisplayDocument`; no display string is part of the Core contract.

## Failure containment

- Lowering errors produce no CAS request and remain in the result.
- Missing semantic expressions produce no result rather than a string fallback.
- Dispatcher failures append structured diagnostics and clear the executable request.
- `sourceMap` survives success and failure paths.
- No `DocumentCommand` is emitted, so the service cannot mutate document state.

## Compatibility

Existing command handlers and `WorkspaceState.dispatch` are unchanged. Existing `ModuleCommandOutput` remains the only document mutation path. The service is an opt-in delegation API for the next command-handler phase.

## Next gate

Before adding a production `WorkspaceCommand` case, the next phase must define:

1. how an operation result is presented through a structured display adapter;
2. whether a CAS result updates input state, creates a new object, or remains a transient result;
3. undo/redo semantics for any document mutation;
4. an app-level golden test proving legacy commands remain unaffected.
