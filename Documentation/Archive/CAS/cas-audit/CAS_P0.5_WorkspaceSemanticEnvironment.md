# CAS P0.5 — Workspace Semantic Environment Adapter

## Objective

This increment connects the existing Workspace `LoweringContext.symbolTable`
with the canonical `SymbolEnvironment` used by CAS and Graphing.

## Existing boundary confirmed

Workspace already carries parameter declarations through
`LoweringContext.symbolTable`. However, ordinary MathInput symbols can still
lower as `.unknown`, and `FormulaSemanticState` previously retained only the
expression, diagnostics, source map, and graph classification.

That left the semantic declaration context outside the state consumed by CAS
operations and Graphing.

## Contract

`WorkspaceSemanticEnvironmentAdapter` combines:

1. declarations from `LoweringContext.symbolTable`;
2. driver declarations from `GraphIntent`.

The merged set is a `SymbolEnvironment`. It canonicalizes only unambiguous
unknown symbols and returns `ExprDiagnosticList` for role conflicts.

`FormulaSemanticState.symbolEnvironment` now preserves the merged environment
alongside the canonical expression. Existing fields remain available and the
memberwise initializer remains source-compatible through a default value.

The synchronization flow is:

```text
MathInput EditorState
  → MathNodeSemanticLowering
  → provisional GraphClassification
  → WorkspaceSemanticEnvironmentAdapter
  → canonical Expr + canonical GraphClassification
  → FormulaSemanticState
```

If canonicalization is ambiguous, the original expression is retained for
diagnostic/display continuity, blocking diagnostics are attached, and graph
classification is withheld from execution.

## Evidence

| Path | Symbol / test | Evidence |
|---|---|---|
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/WorkspaceSemanticEnvironmentAdapter.swift` | `WorkspaceSemanticEnvironmentAdapter` | Workspace declaration merge and canonicalization |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/FormulaSemanticState.swift` | `symbolEnvironment` | Declaration context is retained with semantic state |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/FormulaInputState+Sync.swift` | `syncDerivedStrings` | Real synchronization path uses canonical expression |
| `SharedLibraries/EMathicaWorkspaceKit/Tests/EMathicaWorkspaceKitTests/WorkspaceSemanticEnvironmentAdapterTests.swift` | MathInput and conflict tests | Lowered `x + p` identity preservation and conflict diagnostic |

## Compatibility

Existing CAS operation preparation still receives `FormulaSemanticState` and
continues to use its `expression`, `diagnostics`, and `sourceMap` fields. The
new environment is additive. Existing single-role inputs keep the same numeric
results; only declaration conflicts become explicit errors.

## Remaining gate

The adapter currently consumes parameter declarations and GraphIntent drivers.
It does not yet persist user-defined constants/functions or build nested scope
frames. Plane legacy `AlgebraExpression` execution remains outside this
boundary and requires a separate compatibility migration.
