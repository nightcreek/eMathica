# Placeholder Quad Lowering Report

Date: 2026-07-12

## Scope

Phase 2A-2.8 production-path verification for SwiftMath placeholder lowering in the FormulaDisplay pipeline.

## Conclusion

- `\placeholder{}` no longer enters the production SwiftMath document path directly.
- Production placeholder lowering now uses a quad-like internal command path:
  `FormulaDisplayNode.placeholder`
  -> `FormulaDisplaySwiftMathLowerer`
  -> `\emplaceholder{}`
  -> `MTPlaceholderAtom(kind: .quad)`
  -> SwiftMath layout
  -> `FormulaPlaceholderAnchor`
- Unsupported-command failures still exist only in the raw control-group path, which is intentional for comparison and regression coverage.
- Placeholder identity is preserved end to end and returned with geometry.

## Evidence

### 1. Structured placeholder identity is preserved before lowering

- Source: [FormulaDisplayDocument.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Model/FormulaDisplayDocument.swift)
- Added `FormulaDisplayPlaceholderToken` with:
  - `id`
  - `sourcePath`
  - `fieldIdentity`
  - `kind`
  - `widthPolicy`
- Added `FormulaPlaceholderAnchor` with:
  - `id`
  - `rect`
  - `baseline`
  - `ascent`
  - `descent`
  - `context`
  - `sourcePath`
  - `fieldIdentity`
  - `kind`
  - `widthPolicy`

### 2. Bridge keeps placeholder structural identity instead of flattening to raw string

- Source: [FormulaDisplayBridge.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/FormulaDisplayBridge.swift)
- `projectPlaceholder(path:)` now emits `.placeholder(FormulaDisplayPlaceholderToken(... widthPolicy: .quad))`.
- The bridge records field and AST path metadata via:
  - `sourcePath(_:)`
  - `fieldIdentity(_:)`
  - `placeholderKind(_:)`

### 3. Production SwiftMath lowering is quad-like and internal

- Source: [FormulaReadOnlyRendering.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Support/FormulaReadOnlyRendering.swift)
- `FormulaDisplaySwiftMathLowerer` lowers:
  - `.placeholder(token)` -> `\emplaceholder{}`
- This avoids exposing raw `\placeholder{}` to the vendor parser in the production document path.

### 4. SwiftMath vendor now supports placeholder layout without visible drawing

- Sources:
  - [MTMathListBuilder.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathRender/MTMathListBuilder.swift)
  - [MTMathList.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathRender/MTMathList.swift)
  - [MTElementWidthCalculator.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathRender/Tokenization/MTElementWidthCalculator.swift)
  - [MTAtomTokenizer.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathRender/Tokenization/MTAtomTokenizer.swift)
  - [MTMathListDisplay.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathRender/MTMathListDisplay.swift)
- `\emplaceholder{}` maps to `MTPlaceholderAtom`.
- Width policy is quad-like.
- Placeholder display is invisible but still participates in layout and anchor extraction.

### 5. Placeholder geometry is returned to FormulaDisplay and SwiftUI

- Sources:
  - [MathImage.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathBundle/MathImage.swift)
  - [EMathicaSwiftMathReadOnlyRenderer.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/EMathicaSwiftMathReadOnlyRenderer.swift)
  - [FormulaSwiftMathSnapshotView.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaSwiftMathSnapshotView.swift)
  - [FormulaPlaceholderOverlay.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaPlaceholderOverlay.swift)
- SwiftMath returns placeholder bounds as sidecar data.
- FormulaDisplay maps those bounds back onto placeholder IDs and source metadata.
- SwiftUI now renders the dashed placeholder overlay from `FormulaPlaceholderAnchor`, not from vendor drawing.

## Unsupported Command Regression Result

### Raw control path

- Source: [PlaceholderQuadComparisonTests.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Tests/FormulaReadOnlyRenderingTests/PlaceholderQuadComparisonTests.swift)
- Raw `\placeholder{}` still fails with `unsupportedCommand`.
- This remains intentional as the control group for regression comparison.

### Production document path

- Source: [PlaceholderQuadComparisonTests.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Tests/FormulaReadOnlyRenderingTests/PlaceholderQuadComparisonTests.swift)
- `testDocumentPlaceholderLoweringSucceedsWithoutUnsupportedCommandAndPreservesIdentity`
- Result:
  - no `unsupportedCommand`
  - placeholder anchor count is correct
  - placeholder IDs and context survive lowering

## Covered Structures

Verified through the new and existing FormulaDisplay tests:

- empty superscript
- empty subscript
- empty radical content
- empty numerator
- empty denominator
- bracketed empty content
- nested structures

Primary verification source:
- [PlaceholderQuadComparisonTests.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Tests/FormulaReadOnlyRenderingTests/PlaceholderQuadComparisonTests.swift)

## Fallback Status

- Complete formulas continue to render without fallback regression.
- Incomplete formulas in the production document path no longer need to fail over because of raw `\placeholder{}` being unsupported.
- Raw debug comparison entries may still show failure for direct `\placeholder{}` controls, by design.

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

- `EMathicaFormulaDisplayKit`: passed, 147 tests
- `EMathicaMathInputKit`: passed, 90 tests
- Debug build: succeeded
- Release build: succeeded

## Remaining Limits

- Placeholder overlay height still uses eMathica-side visual policy rather than a structure-specific visual style table.
- This phase does not implement navigation or hit-testing commands yet; it only preserves the identity and geometry needed for those later steps.
