# CAS P0.5 — Structured Symbol Environment Resolution

## Scope

This increment closes the next variable-environment boundary without changing
the existing `EvaluationEnvironment.values` API or the Graphing sampling API.
It makes symbol lookup observable and deterministic at the semantic evaluator
boundary.

## Problem

`EvaluationEnvironment.value(for:)` previously performed exact lookup and then
returned the first same-named binding from a dictionary. When an environment
contained both `Symbol(name: "x", role: .variable)` and
`Symbol(name: "x", role: .parameter)`, the result depended on dictionary
iteration rather than semantic identity.

That behavior could silently evaluate the wrong mathematical object.

## Contract

`EvaluationEnvironment.resolve(_:)` now returns `SymbolResolution`:

- `.exact(Double)` when the complete `Symbol` identity matches;
- `.nameFallback(symbol:value:)` when exactly one same-named binding exists;
- `.ambiguous([Symbol])` when multiple same-named identities exist;
- `.missing` when no binding exists.

`ExprEvaluator` consumes this structured result:

- exact and single-binding fallback preserve existing behavior;
- missing bindings produce `.missingVariable`;
- multiple same-named bindings produce `.ambiguousSymbolBinding`;
- candidate ordering and diagnostic text are deterministic.

The compatibility method `value(for:)` remains available. It returns `nil` for
ambiguous or missing resolution, so callers that have not migrated to the
structured API cannot accidentally receive an arbitrary binding.

## Evidence

| Path | Symbol / test | Evidence |
|---|---|---|
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/EvaluationCore/EvaluationEnvironment.swift` | `SymbolResolution`, `EvaluationEnvironment.resolve` | Structured, deterministic lookup contract |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/EvaluationCore/ExprEvaluator.swift` | `.symbol` evaluation branch | Ambiguity becomes a typed evaluation issue |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/EvaluationCore/EvaluationResult.swift` | `EvaluationIssueKind.ambiguousSymbolBinding` | Observable error category |
| `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/EvaluatorContractTests.swift` | `symbolResolutionReportsAmbiguousSameNamedBindings` | Ambiguous role identities are rejected deterministically |
| same | `symbolResolutionKeepsSingleNameFallbackCompatible` | Existing one-binding compatibility is preserved |

## Compatibility and migration

This is not yet a complete `SymbolTable`. It does not introduce declarations,
scope frames, function bodies, or variable inference. It is the first stable
resolution contract that a future symbol environment can own.

Existing Graphing environments normally contain one binding per name and retain
their numeric behavior. Callers that need to distinguish parameter and
variable identities should migrate from `value(for:)` to `resolve(_:)`.

## Next gate

Before migrating Plane legacy evaluation, add an explicit environment builder
from GraphIntent/Workspace semantic inputs. That builder should create
canonical symbols rather than relying on name fallback. The current evaluator
should remain the numeric owner until that builder has equivalence tests.
