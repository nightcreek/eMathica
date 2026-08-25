# Cursor Misalignment Root Cause Diagnosis

## Final answer

Primary root cause:

- `FormulaCursorOverlay` is reinterpreting the SwiftMath anchor instead of drawing it directly.
- It applies its own context profile, separate top/bottom scaling, a vertical offset, and a fixed stroke width.

Secondary contributor:

- SwiftMath itself intentionally uses a narrow cursor anchor width (`max(fontSize * 0.05, 1)`), so the raw anchor is quite slim before the SwiftUI overlay even draws the visible caret.

Low-probability contributors:

- snapshot frame sizing
- editor preview outer frame sizing
- `FormulaCursorAnchor.offset`

## Question-by-question diagnosis

1. `MathInput cursor`  
   `EditorCursor(path, offset)` is the structural source of truth. It is not the visible-caret bug source.

2. `FormulaDisplay cursor token`  
   Structured and preserved. The lowerer keeps `id`, `sourcePath`, `fieldIdentity`, `offset`, and spacing policy.

3. `SwiftMath cursor display`  
   The vendor path classifies cursor context correctly and provides baseline/ascent/descent. The existing tests already assert this for inline, fraction numerator/denominator, radical, superscript, and subscript.

4. `FormulaCursorAnchor`  
   Anchor identity is now complete enough for debugging. `offset` is present, but it is not what shifts the visible caret.

5. `Snapshot coordinate space`  
   The snapshot view uses `snapshot.size` directly and overlays the cursor inside the same canvas. No strong evidence of a coordinate-space mismatch here.

6. `FormulaCursorOverlay visual rect`  
   This is the highest-probability source of the visible misalignment and "too short" feeling. It is where the raw anchor is remapped.

7. `Editor Preview final frame`  
   Not the main suspect. The editor preview uses a snapshot-sized base view with an overlay interaction layer, and the legacy editor view is hidden when `interactionOverlayOnly` is enabled.

## Root cause ranking

1. `FormulaCursorOverlay` policy
2. narrow cursor stroke from SwiftMath tokenization
3. legacy hit layer / overlay complexity
4. frame or cropping issues

## What should be changed next, if we decide to fix it later

Only the minimum set:

- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaCursorOverlay.swift`
- possibly `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathRender/Tokenization/MTAtomTokenizer.swift` if we want a wider raw anchor
- possibly `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathBundle/MathImage.swift` if we need to change context detection or origin accumulation, but current code does not strongly suggest that as the first fix

## Bottom line

The cursor is not primarily wrong because SwiftMath forgot it, and not primarily wrong because the editor preview lost it. The visible caret is being reshaped too aggressively in the overlay layer.

