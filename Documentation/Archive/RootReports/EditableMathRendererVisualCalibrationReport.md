# EditableMathRenderer Visual Rendering Calibration Report

## 1. Debug overlay isolation

`EditableMathRendererFormulaDisplayView` no longer places the DEBUG renderer
label over `EditableMathRendererPreview`'s `Canvas`.  When enabled, the
non-mathematical SwiftUI label is a separate view above the formula canvas:

```text
VStack
├─ Renderer / Pipeline / Font DEBUG label
└─ EditableMathRendererPreview Canvas
```

The label is therefore neither a mathematical glyph nor a pixel overlaid on
`EditableMathLayoutResult` content.  It still remains DEBUG-gated through the
existing `showsDebugInfo` value.

## 2. Coordinate-system contract

The existing `EditableMathLayoutResult` contract is retained and is now the
explicit rendering contract:

| Value | Coordinate space |
| --- | --- |
| `localFrame`, `localBaselineY` | Parent-local, top-left origin, y-down |
| `absoluteFrame`, `absoluteBaselineY` | Root/Canvas-local, top-left origin, y-down |
| child placement / decoration | Recorded by the layout engine; consumed unchanged by the renderer |

`EditableMathRenderer` does not add a layout offset, derive a baseline, or
recalculate a child position.  For each glyph it translates to the supplied
absolute `(x, baselineY)` exactly once, then flips only the local CoreText glyph
space from y-up to y-down.  `textMatrix` is reset to identity and the CoreText
text position is zero, avoiding a second transform of the already-laid-out
baseline.

## 3. Glyph and transform calibration

`EditableMathRenderer` continues to create its `CTFont` through
`MathFont.xitsFont.ctFont(withSize:)`.  It uses the XITS Math font selected by
the existing SwiftMath bridge, with explicit LTR CoreText writing direction.
There is no SwiftUI `Text`, `Font.system`, or image formula path in the Canvas
renderer.

The renderer-only change is:

```text
layout absolute x/baseline
    → CGContext translate once
    → local y flip for CoreText glyph outlines
    → CTLineDraw at (0, 0)
```

This is deliberately separate from math layout.  No `EditableMathBox`, tree
mapper, document, metrics provider, or layout-engine placement algorithm was
changed.

## 4. Visual regression coverage

Added `EditableMathRendererVisualTests`, which rasterizes the actual renderer
with a single bitmap y-up → renderer y-down bridge, then asserts visible bounds
and an alpha-channel FNV snapshot fingerprint.  The five fixtures cover:

- `x` — XITS math-italic symbol and vertical orientation
- `x+y` — LTR row geometry
- `x/y` — numerator, rule, and denominator pixels
- `√x` — radical glyph and overline
- `x₁²` — recorded subscript/superscript positions

These fixtures fail on glyph fallback, y-axis inversion, coordinate drift, or
any rendered-pixel change in the calibrated cases.  They do not compute a
second mathematical layout.

## 5. Modified files

- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/EditableMathRenderer.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/EditableMathRendererPreview.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Tests/EMathicaFormulaDisplayCoreTests/EditableMathRendererVisualTests.swift`
- `EditableMathRendererVisualCalibrationReport.md`

## 6. Verification results

Executed on 2026-08-20:

```text
SharedLibraries/EMathicaFormulaDisplayKit
  swift build  → PASS
  swift test   → PASS (310 tests, 0 failures)

SharedLibraries/EMathicaWorkspaceKit
  swift build  → PASS
  swift test   → PASS (186 tests, 0 failures)
```

The FormulaDisplayKit run registered `XITSMath-Regular` / `XITS Math` and the
explicit editable renderer routing tests emitted the editable route trace.

## 7. Screenshot and manual verification

No device screenshot is manufactured by this phase: the new evidence is a
deterministic offscreen CoreGraphics snapshot, not a substitute for visual App
inspection.  After deploying a binary built from this source, enable the
editable renderer and check `x+y`, `x²`, `(x+1)/y`, `√x`, and `x²+y²`:

1. The debug label, if enabled, appears above rather than on the formula.
2. Formula glyphs remain upright and left-to-right.
3. The label reports `Font: XITS Math` and the console reports the editable
   renderer route.
4. Disabling debug information removes the label without changing the formula
   canvas pixels.

## 8. Next phase

Use one fresh iOS App deployment and attach the five visual screenshots to the
runtime verification record.  If a remaining discrepancy is visible after this
renderer calibration, capture its `EditableMathLayoutResult` frame/decorations
first; any issue in those recorded values belongs to a later layout phase, not
to this renderer-only calibration.
