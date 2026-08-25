# Phase X+9C-1 — EditableMathBox Renderer Adapter Report

## Renderer architecture

```text
FormulaDisplayDocument
  -> EditableMathTreeMapper
  -> EditableMathBox
  -> EditableMathLayoutEngine
  -> EditableMathLayoutResult
  -> EditableMathRenderer
  -> CoreGraphics / SwiftUI Canvas
```

`EditableMathRenderer` is a stateless `EditableMathRendering` implementation in
`EMathicaFormulaDisplayCore`. It accepts only an `EditableMathLayoutResult` and
a caller-owned y-down `CGContext`. It has no layout, editing, cursor, hit-test,
selection, or view state.

`EditableMathRendererPreview` and `EditableMathRendererDebugPreview` are
SwiftUI `Canvas` debug views in `EMathicaFormulaDisplaySwiftUI`; they are not
wired into `FormulaDisplayView` or the production FormulaTypesetting path.
The debug set renders `x+y`, `x²`, `x/y`, `√x`, and `∑` through the full
document-to-editable pipeline.

## LayoutResult consumption

The renderer consumes only result data:

- each glyph node's recorded `glyph.renderText`, `fontSize`, absolute frame,
  and absolute baseline;
- each direct child's `EditableMathChildPlacement.absoluteFrame` and
  `absoluteBaselineY` during recursive drawing;
- fraction-rule and radical-overline decoration frames;
- radical-glyph decoration glyph data and recorded decoration baseline.

It does not receive a metrics provider, `EditableLayoutStyle`, or
`EditableMathBox` as an input. It therefore cannot recompute width, baseline,
operator spacing, fraction placement, radical placement, or script offsets.

To make placeholder and radical rendering equally result-driven, the layout
result now retains a drawable `□` glyph for non-insertion placeholders, the
actual per-node font size, and the radical glyph's resolved baseline.

## SwiftMath glyph use

The renderer creates `CTLine` instances with the same pinned SwiftMath
`MathFont.xitsFont` used by `SwiftMathEditableMetricsProvider`. Layout has
already converted variables such as `x`, `y`, and `λ` into the appropriate
mathematical-italic `renderText`; numbers and operators retain upright text.
The CoreText attributes contain an explicit LTR writing direction. CoreText's
y-up glyph coordinates are converted with a text matrix while the renderer's
external coordinates stay y-down.

No `Text`, `TextField`, `Font.system`, `AttributedString`, formula bitmap, or
second box model is used for editable formula rendering.

## Supported nodes

- `SymbolBox`: XITS glyph rendering for variables, numbers, and operators.
- `RowBox`: children are drawn in the result's recorded LTR placements.
- `FractionBox`: recursively draws numerator/denominator; draws the stored
  fraction-rule decoration.
- `RadicalBox`: recursively draws radicand/degree; draws stored radical glyph
  and overline decorations, including `√□`.
- `ScriptBox`: recursively draws base, subscript, and superscript from their
  stored placements.
- `PlaceholderBox`: draws its stored XITS `□` glyph; insertion-marker remains
  intentionally invisible.
- `CursorBox`: intentionally not rendered in this phase because cursor
  interaction is explicitly out of scope.

## Files changed

- `Sources/EMathicaFormulaDisplayCore/Editable/EditableMathRenderer.swift`
- `Sources/EMathicaFormulaDisplayCore/Editable/EditableMathLayoutResult.swift`
- `Sources/EMathicaFormulaDisplayCore/Editable/EditableMathLayoutEngine.swift`
- `Sources/EMathicaFormulaDisplaySwiftUI/EditableMathRendererPreview.swift`
- `Tests/EMathicaFormulaDisplayCoreTests/EditableMathRendererTests.swift`

## Test results

Commands run from `SharedLibraries/EMathicaFormulaDisplayKit`:

```text
swift build
swift test
```

Final result:

- `swift build`: success (0.78 s).
- `swift test`: success — 300 tests, 0 failures (0 unexpected).
- `EditableMathRendererTests`: 5 tests, 0 failures. They cover symbol
  math-italic glyph output, LTR row placements, fraction rule drawing, radical
  glyph/overline plus placeholder drawing, and combined sub/superscript frames.

The automated checks prove the renderer uses the pinned XITS glyph data and
the layout-result geometry in a y-down CoreGraphics context. The Canvas debug
preview is supplied for a human, on-device or macOS visual comparison against
the existing SwiftMath/keyboard previews; that interactive comparison was not
performed in this package-only verification run.

## Difference from FormulaTypesettingRenderer

`FormulaCoreGraphicsRenderer` is an existing production renderer whose input
is `FormulaTypesettingBox`; it owns a separate renderer traversal and contains
legacy box-specific drawing behavior. `EditableMathRenderer` neither accepts
nor changes that type or its routing. It draws only the completed editable
layout result and uses no per-node mathematical placement formulas.

## Next phase

1. Perform a focused device/macOS visual review with
   `EditableMathRendererDebugPreview` beside the existing SwiftMath and
   keyboard previews; record screenshots and any glyph-baseline discrepancies.
2. Add hit-test and selection adapters that consume the existing box paths and
   placements, without re-layout.
3. Make an explicit, separately scoped decision before migrating a production
   FormulaDisplay entry point to this renderer.

