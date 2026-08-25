# Phase X+9B — EditableMathBox Layout Integration Report

## Scope and outcome

Phase X+9B makes `EditableMathBox` a mathematical layout engine with a single
metrics abstraction and a reusable geometry result. It does not change the
MathInput AST, keyboard, CAS, Notebook data model, or the existing production
`FormulaTypesettingBox` display route.

The implemented layout path is:

```text
FormulaDisplayDocument
  -> EditableMathTreeMapper
  -> EditableMathBox
  -> EditableMathLayoutEngine
  -> EditableMathLayoutResult
  -> future Renderer / Cursor / HitTest / Selection
```

## Modified files

- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/EditableMathMetricsProviding.swift`
  - Introduces `FormulaMathMetricsProvider`, glyph metrics, glyph bounds, and
    the complete MATH layout-parameter value type. The former editable metrics
    protocol name remains as a source-compatible type alias.
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/SwiftMathEditableMetricsProvider.swift`
  - Supplies XITS/CoreText glyph advance, ascent, descent, bounding bounds,
    variable math-italic rendering text, and MATH table parameters.
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Vendor/EMathicaMathTableMetrics.swift`
  - Extends the SwiftMath bridge for fraction gaps, radical parameters, script
    shifts/gaps/scale, operator space, and math leading.
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/EditableMathLayoutResult.swift`
  - Adds the layout output types.
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/EditableMathLayoutEngine.swift`
  - Produces layout geometry from `FormulaMathMetricsProvider` rather than
    style ratios.
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/EditableMathTreeMapper.swift`
  - Maps formula variables to the math-italic font role; numbers and operators
    remain upright.
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/EditableLayoutStyle.swift`
  - Documents pre-existing ratio fields as compatibility-only; the new engine
    does not consume them for mathematical placement.
- `SharedLibraries/EMathicaFormulaDisplayKit/Tests/EMathicaFormulaDisplayCoreTests/EditableMathBoxTests.swift`
  - Updates existing coverage to assert geometry results.
- `SharedLibraries/EMathicaFormulaDisplayKit/Tests/EMathicaFormulaDisplayCoreTests/EditableMathLayoutEngineTests.swift`
  - Adds symbol, row, power, fraction, and radical/placeholder layout tests.

## Current EditableMathBox capability

`SymbolBox`, `RowBox`, `FractionBox`, `RadicalBox`, `ScriptBox`,
`PlaceholderBox`, and `CursorBox` remain the sole editable box model.

- A symbol records glyph advance, ascent, descent, bounds, baseline, and font
  role. ASCII variables and `λ` use math-italic render glyphs; numbers and
  operators are upright. Binary operators receive MATH-table operator spacing.
- A row baseline-aligns children and records every child's ordered local and
  absolute frame.
- Fractions use axis height, rule thickness, numerator/denominator shifts, and
  minimum gaps from the MATH table. The rule is a layout decoration and both
  child placements are retained.
- Radicals use the radical glyph metric, rule thickness, vertical gap, and
  degree kern/raise values. Empty radicands retain measurable placeholder
  geometry (`√□`).
- Scripts use the MATH-table script scale, superscript/subscript shifts, and
  collision-gap constraints for superscript, subscript, and combined forms.

## Metrics integration

`FormulaMathMetricsProvider` is the single layout-facing abstraction.
`SwiftMathEditableMetricsProvider` is its production implementation:

```text
EditableMathLayoutEngine
  -> FormulaMathMetricsProvider
     -> SwiftMathEditableMetricsProvider
        -> XITS CoreText glyph measurements
        -> EMathicaMathTableMetrics
           -> SwiftMath MTFontMathTable (OpenType MATH)
```

The layout engine contains no fixed-ratio math placement. Defensive fallback
values, when a vendor table field is absent or non-positive, are confined to
the SwiftMath bridge rather than being distributed through layout algorithms.

## LayoutResult design

`EditableMathLayoutResult` owns the geometry future consumers need:

- root and recursive `EditableMathLayoutNode` values, each with a box path,
  local frame, absolute frame, baseline, optional glyph information, and child
  placements;
- ordered `EditableMathChildPlacement` records for direct traversal without
  repeating layout;
- fraction-rule, radical-overline, and radical-glyph decorations;
- cursor-anchor positions derived from final box geometry.

All coordinates are root-layout coordinates today; a later renderer can apply
one translation to the completed result. It must not recompute fraction,
radical, script, or row positions.

## Verification

Commands run from `SharedLibraries/EMathicaFormulaDisplayKit`:

```text
swift build
swift test
```

Result: `swift build` completed successfully in 0.68 s. `swift test` completed
successfully with 295 tests and 0 failures (0 unexpected); the five new
`EditableMathLayoutEngineTests` all passed.

## Next phase

1. Add an explicit renderer adapter that consumes only
   `EditableMathLayoutResult` frames, decorations, and `renderText` glyph data.
2. Implement hit testing and selection traversal against box paths and child
   placements.
3. Wire the editable path into a selected FormulaDisplay production entry point
   behind an explicit migration decision; do not replace `FormulaTypesettingBox`
   implicitly.
