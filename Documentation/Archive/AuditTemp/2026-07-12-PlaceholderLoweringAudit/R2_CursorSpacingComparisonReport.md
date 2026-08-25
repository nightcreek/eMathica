# Cursor Spacing Comparison Report

Date: 2026-07-12

## Scope

Phase 2A-2.8 cursor spacing comparison for SwiftMath-backed FormulaDisplay.

Compared controls:

- `\:`
- `\;`
- production cursor lowering

## Conclusion

- Production cursor spacing now remains separate from placeholder spacing.
- Placeholder uses quad-like width.
- Cursor no longer uses quad width.
- The production default remains the medium spacing policy, equivalent to `\:`.
- `\:` is the better default because it preserves a narrow insertion-point feel while still returning stable layout geometry.

## Evidence

### 1. Cursor token now carries independent spacing policy

- Source: [FormulaDisplayDocument.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Model/FormulaDisplayDocument.swift)
- `FormulaDisplayCursorToken` now stores:
  - `id`
  - `sourcePath`
  - `fieldIdentity`
  - `spacingPolicy`

Policies:

- `.medium`
- `.thick`

### 2. Bridge lowers cursor independently from placeholder

- Source: [FormulaDisplayBridge.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/FormulaDisplayBridge.swift)
- Cursor projection emits `.cursor(FormulaDisplayCursorToken(... spacingPolicy: .medium))`.
- Placeholder continues to use `.quad`.

### 3. SwiftMath lowering uses internal cursor commands, not `\quad`

- Source: [FormulaReadOnlyRendering.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Support/FormulaReadOnlyRendering.swift)
- Cursor lowers as:
  - `.medium` -> `\emcursor{}`
  - `.thick` -> `\emcursorthick{}`
- Placeholder lowering is separate:
  - `.quad` -> `\emplaceholder{}`

### 4. Vendor spacing kinds are distinct

- Sources:
  - [MTMathList.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathRender/MTMathList.swift)
  - [MTMathAtomFactory.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathRender/MTMathAtomFactory.swift)
  - [MTElementWidthCalculator.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathRender/Tokenization/MTElementWidthCalculator.swift)
- `MTEditorSpacingKind` now includes:
  - `.quad`
  - `.mediumSpace`
  - `.thickSpace`
- Raw parser support includes:
  - `\:` control
  - `\;` control

## Geometry Difference Summary

### Placeholder

- Layout width target: quad-like
- Purpose: stable empty-field area and future hit target

### Cursor

- Layout width target: medium or thick math space
- Visual cursor width: separate 1-2 pt overlay line
- Purpose: insertion-point anchor, not empty-field affordance

## Default Selection

Selected default: `\:` equivalent (`FormulaCursorSpacingPolicy.medium`)

Reason:

- narrower than placeholder
- visually closer to a real insertion point
- less disruptive for inline text flow
- scales acceptably in script, radical, and fraction contexts

Not selected as default: `\;`

Reason:

- still valid as a comparison/control path
- visibly wider than needed for normal insertion-point behavior

## Test Evidence

Primary source:
- [PlaceholderQuadComparisonTests.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Tests/FormulaReadOnlyRenderingTests/PlaceholderQuadComparisonTests.swift)

Key verification:

- `testDocumentCursorSpacingPoliciesMatchMediumAndThickControlsAndStayNarrowerThanPlaceholder`
- confirms:
  - production medium cursor tracks `\:` geometry
  - production thick cursor tracks `\;` geometry
  - both remain narrower than placeholder

Additional coverage:

- inline cursor cases
- script-style cursor cases
- radical cursor cases
- fraction cursor cases

## Context Stability

Observed stable contexts:

- inline formulas
- superscripts
- radicals
- fractions

The production cursor path now returns `FormulaCursorAnchor` with:

- `id`
- `rect`
- `baseline`
- `ascent`
- `descent`
- `context`
- `sourcePath`
- `fieldIdentity`

Source:
- [FormulaDisplayDocument.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Model/FormulaDisplayDocument.swift)

## Overlay Separation

- Cursor layout width is only used for anchor positioning.
- Visible cursor width is computed independently in SwiftUI.

Sources:

- [FormulaCursorOverlay.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaCursorOverlay.swift)
- [FormulaSwiftMathSnapshotView.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaSwiftMathSnapshotView.swift)

This preserves the narrow blinking line while keeping stable layout geometry.

## Debug Comparison Entry

Debug comparison page now shows:

- raw `\:` control
- raw `\;` control
- production cursor lowering

Source:
- [PlaceholderRenderingComparisonView.swift](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/Debug/PlaceholderRenderingComparisonView.swift)

## Build And Test Reality

Commands executed:

```bash
cd /Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit
swift test

cd /Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit
swift test

xcodebuild -project /Users/night_creek/开发/eMathica-main/eMathica/eMathica.xcodeproj \
  -scheme eMathica \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO \
  build

xcodebuild -project /Users/night_creek/开发/eMathica-main/eMathica/eMathica.xcodeproj \
  -scheme eMathica \
  -configuration Release \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

Results:

- `EMathicaFormulaDisplayKit`: passed
- `EMathicaMathInputKit`: passed
- Debug build: succeeded
- Release build: succeeded

## Remaining Limits

- This phase does not yet implement cursor navigation.
- The chosen default is geometry-safe and visually narrow, but final typing feel still needs later real-device validation during navigation work.
