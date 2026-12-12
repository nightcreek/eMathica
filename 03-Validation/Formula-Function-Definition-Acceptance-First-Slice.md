# Formula → Accepted FunctionDefinition Acceptance First Slice

Date: 2026-10-11  
Result: `FORMULA_FUNCTION_DEFINITION_ACCEPTANCE_FIRST_SLICE_READY`

## Implemented chain

```text
FormulaUI proposal
→ host applies Formula edit
→ current Formula receives a new LayoutPlan
→ Formula interprets against the current SymbolScope
→ FunctionDefinition validates one parameter and its output references
→ DocumentHistory commits the accepted definition
```

Every host-confirmed Formula proposal is laid out even when semantic interpretation is incomplete or rejected. Editing Formula and committed function definition are separate values. No Formula serialization or LaTeX parsing participates in the semantic path.

## Authority and basis

- `FormulaBasis` identifies the current authoring structure and its source map.
- `SemanticAcceptanceBasis` binds a Formula basis, a `ScopeBasis`, and an interpretation-attempt revision.
- `FunctionDefinitionBasis` binds the host-supplied function identity to the `DocumentRevision` of the committed function history.

An incomplete, unsupported, unresolved, ambiguous, type-mismatched, or definition-rejected candidate advances the editing projection and semantic-attempt basis, refreshes layout, and leaves the prior `FunctionDefinition` and graph revision unchanged. A successful candidate commits a new immutable definition snapshot and retains the accepted Formula source map in host metadata. Caret movement does not commit a definition. Explicit `deleteFunction(basedOn:)` removes graph authority as a distinct host operation; deleting all Formula notation only produces an incomplete editing candidate.

## Bounded model

The new `FunctionDefinitions` target depends only on `MathSemantics`. `FunctionDefinition` holds a host-provided identity, exactly one ordered parameter `Symbol`, a scalar output `Expr`, and an optional structural `Condition` slot. It validates references in the given scope and rejects output/condition symbols outside the parameter identity. The Condition slot is not evaluated. Multi-parameter signatures, ranges, vector outputs, general external dependencies, persistence, and final API/ABI remain DRAFT.

The Plane host exposes a narrow downstream input containing the accepted output Expr, parameter Symbol, function identity, and function-definition revision. It does not execute Sampling.

## Verified scenarios

- Accepted expressions: `x`, `x²`, `x² + 1`, `sin(x)`, `1/x`.
- A trailing `/`, empty fraction template, and trailing `+` each remain editable and get a new layout while the previous accepted definition stays committed.
- Completing `x² + 1` or `x² / 2` advances the FunctionDefinition revision.
- Unresolved `z`, ambiguous `x`, typed Condition in an Expr slot, and unsupported subscript notation retain the previous definition and return distinct status categories.
- Backspace over a Formula selection emits a host-applied Formula deletion proposal. Removing all notation does not implicitly delete the function.
- Explicit function deletion rejects a stale FunctionDefinition basis; caret navigation leaves the definition revision unchanged.
- Accepted source map basis matches the Formula revision that produced the accepted Expr.

## Local characterization

Release test run on the current local Apple arm64 environment; small `x²` fixture:

| Stage | Observation |
|---|---:|
| Formula → LayoutPlan, mean of 100 | 11 μs |
| Formula interpretation, mean of 100 | 5 μs |
| 200 prepared valid proposal resolutions, including Formula apply, interpretation, FunctionDefinition construction/commit, and relayout | 6 ms total |

These are local characterization values, not a UI latency target or cross-platform guarantee. No synchronous blocker was observed in this small fixture.

## Validation

Passed:

- FunctionDefinitions: 2 tests
- Formula: 59 tests
- FormulaUI core: 38 tests
- FormulaUIApple: 8 tests
- MathSemantics: 18 tests
- PlaneFeature: 23 tests, including the new host and characterization suites

The first FunctionDefinitions run found a test fixture using an older scope revision; the fixture was corrected to use the scope returned by declaration insertion. The first host test run found no structural-selection deletion proposal in FormulaUI; FormulaUI now emits the existing typed `FormulaEdit.delete` proposal for backspace over a selected range, and the behavior has a regression test.

## Boundaries retained

- FunctionDefinition / Expr is the Plane graph mathematical authority; Formula remains its host-confirmed editing projection.
- An incomplete Formula never clears an accepted definition.
- No background bidirectional sync or Expr → Formula author reconstruction is introduced.
- Sampling, Canvas, product keyboard/IME behavior, scheduling, and FunctionDefinitions persistence are outside this slice.
- [D01–D06 architecture decision statuses](Architecture-Decision-Status.md) were not changed.
