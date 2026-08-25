# CAS P0.5 — Structured Symbolic Substitution

## 1. Scope

This increment adds the first unified semantic `Expr -> Expr` substitution
operation. It is intentionally separate from numeric environment evaluation:
substitution preserves exact structures such as rational literals and does not
convert the result to `Double`.

The increment does not add parsing, simplification, function evaluation,
variable solving, or UI commands.

## 2. Contract

```text
Expr + [SymbolSubstitution]
→ ExpressionSubstituter
→ ExpressionSubstitutionResult(Expr, [DerivationStep])
```

Each binding has a structured `Symbol` source and structured `Expr`
replacement. Bindings are applied simultaneously. A replacement is inserted
as a whole expression and is not recursively substituted in the same pass.

For example:

```text
x + y, { x → y, y → 1/3 }
→ y + 1/3
```

This avoids order-dependent behavior and preserves exact `1/3`.

## 3. AST coverage

The substituter traverses:

- arithmetic nodes: add, multiply, power, negate, divide;
- functions and their arguments;
- equations, relations, and chained relations;
- piecewise conditions and values;
- tuples, vectors, and matrices;
- assignment values;
- function-definition bodies.

Function-definition parameters are lexical binders. A binding for a parameter
does not enter that function body. Assignment targets that are a single symbol
are preserved as targets rather than rewritten into invalid assignment syntax.

Unknown nodes remain unknown; input preparation continues to reject them at the
operation intent boundary.

## 4. Diagnostics

The operation returns structured diagnostics for:

- no bindings: `missingSubstitutionBinding`;
- duplicate exact symbol identities: `duplicateSubstitutionBinding`;
- unknown nodes in replacement expressions: `incompleteOperationExpression` at
  the intent bridge.

No failure is represented as `nil`, `NaN`, `Infinity`, or a display string.

## 5. Operation and Workspace integration

Core:

- `CASOperationKind.substitute`;
- `CASOperationRequest.substitutions`;
- `CASOperationResult.substitution`;
- `CASOperationPresentation` projection;
- `CASOperationIntent.substitute` and structured bindings.

WorkspaceKit:

- `CASOperationInputAdapter` forwards bindings from semantic input;
- `WorkspaceCASOperationRequest` carries bindings;
- `WorkspaceCASOperationService` returns the same structured result and
  derivation steps without mutating `FormulaSemanticState`.

No FormulaDisplay or SwiftUI type is imported by the Core operation.

## 6. Derivation steps

Every replaced occurrence emits a `DerivationStep` with:

- rule: `substitution`;
- structured `before` and `after` expressions;
- condition stating simultaneous, non-recursive replacement;
- structural verification marked passed.

The resulting presentation can be consumed by a future display adapter without
parsing LaTeX or reconstructing expressions from strings.

## 7. Tests

Core tests cover:

- exact rational replacement;
- simultaneous rather than sequential semantics;
- function-parameter shadowing;
- missing and duplicate binding diagnostics;
- intent bridge dispatch;
- Codable request/result compatibility.

WorkspaceKit tests cover:

- semantic-state execution;
- structured presentation steps;
- no document mutation.

Validation commands:

```text
swift test   # SharedLibraries/EMathicaMathCore: 425 tests passed
swift test   # SharedLibraries/EMathicaWorkspaceKit: 116 tests passed
git diff --check                               # both repositories passed
```

## 8. Compatibility and non-goals

Existing CAS request initializers remain source-compatible through default
empty bindings. Existing operations are unchanged. The new operation does not
claim to simplify after substitution; callers may explicitly chain
`substitute` and `simplify` when that behavior is desired.

Still deferred:

- substitution through a full function/environment definition registry;
- capture-avoiding substitution for richer binder nodes not yet modeled;
- exact transcendental evaluation;
- parser and App command integration;
- Graphing and Plane migration, which are outside this slice.

## 9. Next gate

The next high-value CAS gate is to define and test the composition contract for
`substitute → simplify → evaluate`, including domain conditions and exact vs
approximate result policy. That should precede adding more ad-hoc symbolic
rules.
