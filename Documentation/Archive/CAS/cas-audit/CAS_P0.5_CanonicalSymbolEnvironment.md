# CAS P0.5 — Canonical Symbol Environment

## Objective

This increment turns the previous operation-local solve binding into a reusable
semantic environment contract. It does not introduce numeric values, a global
declaration database, or UI dependencies.

## Contract

`SymbolEnvironment` owns a deduplicated set of semantic `Symbol` declarations.
Its resolution policy is deliberately conservative:

- an exact `Symbol` identity resolves as `.exact`;
- an `.unknown` symbol with exactly one same-named declaration resolves as
  `.canonical`;
- an `.unknown` symbol with multiple same-named declarations resolves as
  `.ambiguous`;
- a non-unknown symbol is never role-guessed;
- an undeclared symbol remains unchanged as `.missing`;
- function-definition bodies are not traversed because their parameters form a
  local scope.

`canonicalizeUnknownSymbols(in:)` returns either a rewritten `Expr` or a
structured `ExprDiagnosticList`. Ambiguity includes an `ExprPath`, so the
caller can associate the failure with the semantic tree rather than receiving
`nil` or a string error.

## Integration

`CASOperationIntentBridge` now constructs a one-declaration
`SymbolEnvironment` for explicit solve requests. The previous private
recursive rebinding implementation was removed. This keeps the solve behavior
but gives it the same reusable contract that future Workspace and GraphIntent
environment builders can consume.

Numeric values remain in `EvaluationEnvironment`. This separation is
intentional:

```text
semantic declarations / canonical identities
        ↓
Expr
        ↓
numeric Symbol → Double bindings
        ↓
ExprEvaluator
```

## Evidence

| Path | Symbol / test | Evidence |
|---|---|---|
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SymbolEnvironment.swift` | `SymbolEnvironment` | Reusable declaration and canonicalization contract |
| same | `SymbolEnvironmentResolution` | Exact, canonical, ambiguous, and missing states |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/ExprDiagnostic.swift` | `.ambiguousSymbolBinding` | Structured ambiguity diagnostic |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CASOperationIntentBridge.swift` | solve integration | Operation-local recursive binding removed |
| `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/EvaluatorContractTests.swift` | three `symbolEnvironment...` tests | Unknown binding, role preservation, location, and scope behavior |

## Compatibility

Existing callers of `EvaluationEnvironment` are unchanged. Existing single-name
numeric fallback remains compatible. Only ambiguous numeric bindings now
produce a structured evaluation issue, and only canonicalization callers opt
into rewriting semantic symbols.

## Remaining gate

The environment is not yet a full symbol table. Before migrating Plane legacy
evaluation, the next gate is to build canonical declarations from GraphIntent
and Workspace semantic inputs, then prove that explicit, parametric, polar,
and implicit sampling produce the same results under the canonical environment.
