# Cursor Overlay Calculation Audit

This report isolates the math used after SwiftMath has already produced a cursor anchor.

## 1. Raw anchor inputs

`FormulaCursorOverlay` receives a `FormulaCursorState`, then reads:

- `anchor.rect`
- `anchor.x`
- `anchor.baseline`
- `anchor.ascent`
- `anchor.descent`
- `anchor.context`

Source: [`FormulaCursorOverlay.swift`](file:///Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaCursorOverlay.swift) lines 25-57.

## 2. Visual rect formula

The current visible caret is not the same as `anchor.rect`.

```swift
let topExtent = max(anchor.descent, 0)
let bottomExtent = max(anchor.ascent, 0)
let baseHeight = max(topExtent + bottomExtent, 1)
let profile = profile(for: anchor.context)

var visualTop = topExtent * profile.topScale
var visualBottom = bottomExtent * profile.bottomScale
let scaledHeight = max(visualTop + visualBottom, 1)
let minimumHeight = max(profile.minimumHeight, baseHeight * profile.minimumHeightRatio)

if scaledHeight < minimumHeight {
    let extra = minimumHeight - scaledHeight
    visualTop += extra * profile.topGrowthBias
    visualBottom += extra * (1 - profile.topGrowthBias)
}

let preferredWidth = round(profile.strokeWidth * 2) / 2
let x = anchor.x + max((anchor.rect.size.width - preferredWidth) / 2, 0)
let y = anchor.baseline - visualTop + profile.verticalOffset
```

Source: [`FormulaCursorOverlay.swift`](file:///Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaCursorOverlay.swift) lines 30-57.

## 3. Context profiles

The overlay applies different transforms by context:

- `inline`: width 2, min height 14, topScale 1.10, bottomScale 1.05, verticalOffset -0.2
- `superscript`: width 1.5, min height 12, topScale 1.35, bottomScale 0.90, verticalOffset -1.2
- `subscriptField`: width 1.5, min height 12, topScale 0.90, bottomScale 1.35, verticalOffset 1.0
- `numerator`: width 1.5, min height 12, topScale 1.25, bottomScale 0.82, verticalOffset -1.0
- `denominator`: width 1.5, min height 12, topScale 0.82, bottomScale 1.25, verticalOffset 1.0
- `radicalDegree`: width 1.5, min height 11, topScale 1.20, bottomScale 0.95, verticalOffset -0.8
- `radicalRadicand`: width 1.5, min height 12, topScale 0.92, bottomScale 1.20, verticalOffset 0.5

Source: [`FormulaCursorOverlay.swift`](file:///Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaCursorOverlay.swift) lines 60-133.

## 4. Why the caret can look too short

The visible caret height is not only a function of the SwiftMath anchor. It is also reduced or expanded by the profile:

- top and bottom are scaled separately
- there is a per-context vertical offset
- the final height is clamped by `minimumHeight`

That means the symptom "too short" can happen even when the raw anchor is valid.

The cursor is also visually narrow by design:

- inline uses 2 pt stroke width
- script-like contexts use 1.5 pt stroke width

That makes the caret easy to miss at small sizes.

## 5. What is *not* strongly implicated

The following are weak candidates for the visible caret problem:

- `FormulaSwiftMathSnapshotView` frame sizing, because it uses `snapshot.size` directly
- `FormulaEditingDisplayView` outer frame sizing, because it overlays the editor layer on top of the snapshot rather than letting the editor layer drive layout
- `FormulaCursorAnchor.offset`, because it is identity metadata, not a geometry transform

## 6. Legacy hit layer note

`FormulaEditorView` is still present for tap and keyboard capture, but in the editor preview path it is hidden via `interactionOverlayOnly`.

Source: [`FormulaEditorView.swift`](file:///Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Keyboard/FormulaEditorView.swift) lines 749-758 and [`FormulaEditingDisplayView.swift`](file:///Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaEditingDisplayView.swift) lines 39-49.

So the visible caret is not coming from the legacy editor layer. The likely visual issue is the overlay policy itself.

