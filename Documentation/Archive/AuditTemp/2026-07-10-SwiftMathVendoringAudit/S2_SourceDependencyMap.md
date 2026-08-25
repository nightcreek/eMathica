# S2 Source Dependency Map

## 1. Upstream package structure

`SwiftMath` source layout:

- `Sources/SwiftMath/MathBundle`
  - font catalog
  - math table loading
  - `MathImage` offscreen helper
- `Sources/SwiftMath/MathRender`
  - parser
  - math atoms / math-list AST
  - typesetter
  - display tree
  - font metrics
  - UIKit/AppKit label abstraction
- `Sources/SwiftMath/MathRender/Tokenization`
  - multiline / width-constrained line fitting path
- `Sources/SwiftMath/mathFonts.bundle`
  - fonts
  - plist metrics
  - license texts
- `Tests/SwiftMathTests`
  - parser/typesetter/display/image/regression tests

## 2. Functional dependency map

Primary path used by upstream UI path:

`LaTeX String`
-> `MTMathListBuilder.build`
-> `MTMathList`
-> `MTTypesetter.createLineForMathList`
-> `MTMathListDisplay` and nested display nodes
-> `MTMathUILabel` or `MathImage`
-> `CGContext` drawing

Important evidence:

- parse entry from label:
  - `Sources/SwiftMath/MathRender/MTMathUILabel.swift:76-93`
- image/offscreen entry:
  - `Sources/SwiftMath/MathBundle/MathImage.swift:58-109`
- placeholder atom layer:
  - `Sources/SwiftMath/MathRender/MTMathList.swift:41-42`
  - `Sources/SwiftMath/MathRender/MTMathAtomFactory.swift:697-727`
- matrix environment table builder:
  - `Sources/SwiftMath/MathRender/MTMathAtomFactory.swift:955-1115`

## 3. Responsibility classification

| Category | Main files | eMathica v1 need | Notes |
| --- | --- | --- | --- |
| Parser | `MTMathListBuilder.swift` | Yes | required if vendoring SwiftMath parser path |
| Math-list AST / atoms | `MTMathList.swift`, `MTMathAtomFactory.swift`, `MTMathListIndex.swift` | Yes | internal render AST only |
| Typesetter | `MTTypesetter.swift`, `MTTypesetter+Tokenization.swift` | Yes | core layout engine |
| Display tree | `MTMathListDisplay.swift` | Yes | key for geometry and draw |
| Tokenization / line wrap | `Tokenization/*` | Yes | needed for constrained width and multiline |
| Font abstraction | `MTFont.swift`, `MTFontManager.swift`, `MTFontMathTable.swift`, `MathBundle/*` | Yes | cannot remove if using upstream typesetter |
| Offscreen image | `MathImage.swift` | Strongly recommended | easiest thumbnail/export entry |
| View wrapper | `MTMathUILabel.swift`, `MTLabel.swift` | Recommended | best path for interactive SwiftUI wrapper |
| Legacy duplicate image helper | `MTMathImage.swift` | Optional | appears redundant beside `MathImage` |
| Resources | `mathFonts.bundle/*` | Yes | fonts and plist metrics |
| Tests | `Tests/SwiftMathTests/*` | Yes for import/verification | valuable regression shield |
| Docs/examples/img | root docs, `img/*` | No runtime need | useful for audit only |

## 4. Platform coupling

Hard platform coupling exists in:

- `MTMathUILabel.swift`
  - uses `MTView`, AppKit/UIKit abstractions
- `MathImage.swift`
  - returns `UIImage` or `NSImage`
- `MTMathListDisplay.swift`
  - imports `QuartzCore`, `CoreText`, `SwiftUI`
- font loading
  - `CGFont`, `CTFont`, `CTFontManagerRegisterGraphicsFont`

Implication:

- SwiftMath is realistic for Apple-only eMathica v1.
- This vendor path is not reusable as-is for Android/Windows/Linux.

## 5. Public API leakage risk

SwiftMath publishes a broad surface:

- `MTMathUILabel`
- `MathImage`
- `MTMathList`
- `MTMathAtomFactory`
- `MTMathListDisplay`
- `MathFont`

Evidence:

- `MTMathUILabel.swift:51`
- `MathImage.swift:16`
- `MTMathListIndex.swift:26`
- `MathFont.swift:15`

Risk:

- If business modules import vendor target directly, `MT*` types will spread quickly.
- This violates the eMathica governance rule that third-party API should not leak into business module public API.

## 6. Minimal maintainable closure options

### Option A: full upstream core vendor

Keep:

- all `Sources/SwiftMath/**`
- `mathFonts.bundle`
- upstream tests copied or mirrored into vendor compatibility tests

Exclude from actual repository vendor payload:

- root docs
- screenshots under `img/`
- external demo references

Approximate code payload:

- `28` Swift source files under `Sources/SwiftMath`
- `12` font binaries
- `12` font plist files
- `3` license text files
- `1` helper script `math_table_to_plist.py`

Pros:

- best upgradeability
- easiest diffing against upstream
- easiest reuse of upstream tests
- least risk of missing hidden dependencies

Cons:

- larger third-party footprint
- more license bookkeeping
- more public symbols unless isolated behind an internal target

### Option B: minimum functional closure

Keep at minimum:

- `Sources/SwiftMath/MathBundle/MTFontMathTableV2.swift`
- `Sources/SwiftMath/MathBundle/MTFontV2.swift`
- `Sources/SwiftMath/MathBundle/MathFont.swift`
- `Sources/SwiftMath/MathBundle/MathImage.swift`
- `Sources/SwiftMath/MathRender/MTBezierPath.swift`
- `Sources/SwiftMath/MathRender/MTColor.swift`
- `Sources/SwiftMath/MathRender/MTConfig.swift`
- `Sources/SwiftMath/MathRender/MTFont.swift`
- `Sources/SwiftMath/MathRender/MTFontManager.swift`
- `Sources/SwiftMath/MathRender/MTFontMathTable.swift`
- `Sources/SwiftMath/MathRender/MTLabel.swift`
- `Sources/SwiftMath/MathRender/MTMathAtomFactory.swift`
- `Sources/SwiftMath/MathRender/MTMathList.swift`
- `Sources/SwiftMath/MathRender/MTMathListBuilder.swift`
- `Sources/SwiftMath/MathRender/MTMathListDisplay.swift`
- `Sources/SwiftMath/MathRender/MTMathListIndex.swift`
- `Sources/SwiftMath/MathRender/MTMathUILabel.swift`
- `Sources/SwiftMath/MathRender/MTTypesetter.swift`
- `Sources/SwiftMath/MathRender/MTTypesetter+Tokenization.swift`
- `Sources/SwiftMath/MathRender/MTUnicode.swift`
- `Sources/SwiftMath/MathRender/RWLock.swift`
- `Sources/SwiftMath/MathRender/Tokenization/MTAtomTokenizer.swift`
- `Sources/SwiftMath/MathRender/Tokenization/MTBreakableElement.swift`
- `Sources/SwiftMath/MathRender/Tokenization/MTDisplayGenerator.swift`
- `Sources/SwiftMath/MathRender/Tokenization/MTDisplayPreRenderer.swift`
- `Sources/SwiftMath/MathRender/Tokenization/MTElementWidthCalculator.swift`
- `Sources/SwiftMath/MathRender/Tokenization/MTLineFitter.swift`
- `Sources/SwiftMath/mathFonts.bundle/*`

Potentially removable first:

- `Sources/SwiftMath/MathRender/MTMathImage.swift`

Why this is risky:

- very small file-count savings
- hidden coupling between `MathImage`, `MTMathUILabel`, `MTLabel`, and display tree
- future upstream merges become harder

## 7. Recommended closure

Recommendation: **Option A**

Reasoning:

- Option B barely reduces source count while sharply increasing merge risk.
- Mainline fixes are spread across parser, typesetter, display, and tokenization.
- eMathica will already need an adapter layer and license bookkeeping; shaving one or two files is not the right optimization.

## 8. eMathica local dependency insertion point

Current local package:

- `SharedLibraries/EMathicaFormulaDisplayKit/Package.swift:10-40`
- products:
  - `EMathicaFormulaDisplayCore`
  - `EMathicaFormulaDisplaySwiftUI`
- no third-party dependency yet

Current local render chain:

`FormulaDisplayMarkup`
-> `FormulaDisplayParser`
-> `FormulaLayoutEngine`
-> `FormulaRenderPlanBuilder`
-> `FormulaRenderPlan`
-> `FormulaDisplaySwiftUI`

Evidence:

- `FormulaDisplayEngine.swift:15-20`

Audit implication:

- SwiftMath should be inserted below `EMathicaFormulaDisplayCore`, not directly exposed to `EMathicaWorkspaceKit`.
