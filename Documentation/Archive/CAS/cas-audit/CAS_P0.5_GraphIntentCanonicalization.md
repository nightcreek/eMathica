# CAS P0.5 — GraphIntent Canonical Symbol Boundary

## Objective

This increment makes `GraphIntentSampler2D` consume canonical semantic symbols
before dispatching to the existing explicit, parametric, polar, implicit,
piecewise, primitive, and conic samplers.

## Contract

`SymbolEnvironment.forGraphIntent(_:)` declares the driver symbols owned by a
graph intent:

- explicit X/Y: the explicit variable;
- parametric: the parameter;
- polar: the angle parameter;
- implicit: canonical variables `x` and `y`;
- conic: canonical variables `x` and `y`;
- piecewise: the union of branch driver symbols.

`SymbolEnvironment.canonicalize(_:)` then rewrites only unambiguous unknown
symbols in the intent expressions. It also canonicalizes parameter bounds and
conic canonical-form expressions. Non-unknown symbols and local function
definition scopes retain their existing identity rules.

## Runtime boundary

The data flow is now:

```text
GraphIntent
  → SymbolEnvironment.forGraphIntent
  → canonical GraphIntent
  → existing sampler
  → EvaluationEnvironment
  → ExprEvaluator
```

The sampling algorithms, refinement policies, ranges, and render data models
are unchanged. If canonicalization finds an ambiguous declaration, the graph
sampler returns an `unsupportedIntent` issue with the structured diagnostic
message instead of silently sampling a potentially incorrect expression.

## Evidence

| Path | Symbol / test | Evidence |
|---|---|---|
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/GraphCore/GraphIntentSymbolEnvironment.swift` | `SymbolEnvironment.forGraphIntent` | Driver declaration construction |
| same | `SymbolEnvironment.canonicalize(GraphIntent)` | Intent-wide expression canonicalization |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SamplingCore/Sampling2D/GraphIntentSampler2D.swift` | `canonicalIntent` | Canonicalization at the shared sampler boundary |
| `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/GraphIntentSymbolEnvironmentTests.swift` | explicit/parametric/implicit tests | Golden validation for role identity and sampling |

## Compatibility

Existing GraphIntent cases and sampler APIs remain source-compatible. A single
unknown driver continues to produce the same numeric samples, but the sampled
expression now carries the explicit variable or parameter Symbol identity.
This prevents a later multi-binding environment from turning an otherwise
valid graph into an accidental name-based lookup.

## Remaining risk

The builder currently knows only GraphIntent driver roles. It does not yet
declare arbitrary Workspace parameters or user-defined constants. Plane legacy
paths still need a separate migration boundary from `AlgebraExpression` to
canonical `Expr` before they can share this contract.
