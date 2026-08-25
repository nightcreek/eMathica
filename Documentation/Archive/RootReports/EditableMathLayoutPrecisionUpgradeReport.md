# EditableMathLayoutPrecisionUpgradeReport

Date: 2026-08-21

## 1. Math metrics expansion

`FormulaMathLayoutParameters` remains the sole layout-facing metrics value.
The XITS-backed Vendor bridge (`EMathicaMathTableMetrics`) now exposes these
additional OpenType MATH constants without changing SwiftMath source:

- Fraction: display-style numerator/denominator shifts and minimum gaps.
- Script: `SuperscriptShiftUpCramped` and `SuperscriptBaselineDropMax`.
- Radical: `RadicalExtraAscender`.

`SwiftMathEditableMetricsProvider` maps every value into the existing
`FormulaMathMetricsProvider` contract.  Ratio fallbacks remain contained in the
Vendor bridge for absent or invalid font-table values; the layout engine adds no
font-size-derived mathematical constants.

## 2. ScriptBox precision

`EditableMathLayoutEngine.scriptPlacement` now determines a superscript's
vertical shift from the maximum of the relevant MATH shift values,
`SuperscriptBaselineDropMax`, and the child box's measured descent/baseline.
Subscript, pair-gap, and common-script-column rules continue to use each
child's recorded frame and baseline.  A fraction used as a script is therefore
placed as its complete measured math box, not inferred from a nominal script
font ratio.

## 3. FractionBox precision

Fraction placement now applies the stronger applicable normal/display-style
MATH shifts and gaps.  Numerator and denominator x positions are still centred
from their measured widths, and rule, baseline, and child frames are recorded
only in `EditableMathLayoutResult`.

## 4. RadicalBox precision

Radical placement includes `RadicalExtraAscender` in the recorded top
clearance.  The radical glyph baseline is aligned to the radicand baseline,
and the overline begins exactly at the glyph's recorded right edge while
covering the measured radicand frame.  No renderer correction or second
coordinate calculation was introduced.

## 5. Files changed

- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/EditableMathMetricsProviding.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/SwiftMathEditableMetricsProvider.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/EditableMathLayoutEngine.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/EMathicaMathTableMetrics.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Tests/EMathicaFormulaDisplayCoreTests/EditableMathLayoutPrecisionTests.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Tests/EMathicaFormulaDisplayCoreTests/EditableMathRendererVisualTests.swift`

No document, AST, keyboard, box-model, renderer-drawing, or legacy-renderer
source was changed.

## 6. Regression coverage

`EditableMathLayoutPrecisionTests` adds measured-geometry checks for:

- `x^(1/2)`, `x_(1/2)`, and `x_(1/2)^(3/4)`.
- `(a+b)/(c+d)` plus nested fractions.
- `√(x²)` and `√(x+y)`.

The tests assert baselines, frames, centring, script-column placement,
non-overlap, radical-overline connectivity, and containment rather than using a
second layout implementation.  Renderer visual snapshots were updated only for
the intentional fraction and radical geometry changes.

## 7. Verification results

```text
SharedLibraries/EMathicaFormulaDisplayKit
  swift build  -> PASS
  swift test   -> PASS (221 tests, 0 failures)

SharedLibraries/EMathicaWorkspaceKit
  swift build  -> PASS
  swift test   -> PASS (including 258 Swift Testing tests)
```

The FormulaDisplayKit test run registered `XITSMath-Regular` / `XITS Math` and
the editable renderer route traces.  Existing WorkspaceKit compiler warnings
are unrelated redundant-access/deprecation warnings; no build errors occurred.

## 8. Device visual verification

No screenshot is claimed.  The current environment's CoreSimulator service was
unavailable, so a fresh deployment and interactive UI check could not be
performed.  When a simulator/device is available, verify these exact samples:

```text
x²
x^(1/2)
(a+b)/(c+d)
√x
√(x²+y²)
x_(1/2)^(3/4)
```

Confirm no script stretching, centred fraction children, a continuous radical
overline, and no random coordinate offset.  Any remaining visual issue should
be diagnosed from the recorded `EditableMathLayoutResult` placements first.
