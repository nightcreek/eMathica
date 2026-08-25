# CAS P0.5 — Source Analysis Non-Finite Containment

## Scope

This increment closes the source-analysis crash identified by the Plane golden
validation audit. It does not change the evaluator contract, parser vocabulary,
Plane sampling behavior, or display formatting policy.

## Defect

`AlgebraSimplifier.formatNumber(_:)` rounded a `Double` and then unconditionally
constructed `Int(rounded)` when the rounded value was integral. For a constant
expression such as `exp(1000)`, the simplifier detected a non-finite result but
then formatted the diagnostic's root/value text through that conversion path.
The conversion could trap before `AlgebraCore.analyzePlaneLatex(_:)` returned its
structured diagnostics.

## Change

The formatter now applies the following containment order:

```text
non-finite input       -> textual Double representation
finite but out of Int  -> textual rounded Double representation
finite Int-range value -> existing integer/decimal formatting
```

No `AlgebraExpression` node is replaced, no error is converted to `nil`, and no
`NaN` or `Infinity` value is introduced into a successful numeric result.

## Mathematical semantics

The analysis result remains an algebra expression plus diagnostics. For
non-finite constant evaluation, the existing error diagnostic is preserved:

```text
constant function result is not finite
```

The expression remains available for classification/render inspection, while
numeric execution continues to reject non-finite results through the existing
`ExprEvaluator` / facade error model.

## Validation

`PlaneAlgebraGoldenValidationTests` now executes the source-analysis path for:

- `exp(1000)`;
- `ln(0)`;
- `\\sqrt{-1}`;
- `1/0`.

The six-test golden suite passes, including the no-crash assertion and the
legacy/facade finite-value comparison cases.

## Compatibility

Preserved:

- `AlgebraCore.analyzePlaneLatex` return shape;
- existing diagnostics and severity;
- legacy `AlgebraExpression` representation;
- Plane's finite-point filtering behavior.

Added:

- source-analysis no longer terminates for the covered non-finite constants;
- the failure remains observable as structured diagnostics.

Deferred:

- general calculation budgets and cancellation;
- exact overflow-safe numeric literals;
- migration of `PlaneHitTestService` and implicit preview.

## Readiness

This removes the source-analysis P0 gate for B3-B numeric delegation. It does
not by itself make App-level Plane golden tests executable. The latest targeted
test attempt is blocked earlier by existing `eMathicaTests` compile failures
outside this change, including missing `MathKeyboardVisualMetrics` members and
missing `PlatformThumbnailImage` / `ProjectThumbnailImageLoader` symbols. A
previous attempt also reached the known `FormulaDisplaySwiftUI` linker
failure; neither failure is in the CAS files changed here.
