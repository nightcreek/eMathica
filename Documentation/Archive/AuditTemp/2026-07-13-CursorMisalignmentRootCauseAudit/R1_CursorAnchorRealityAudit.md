# Cursor Anchor Reality Audit

Scope: read-only audit of the active cursor path in Editor Preview. This report is based on source inspection and the existing unit tests in `SharedLibraries`.

## 1. End-to-end chain

```mermaid
flowchart LR
    A["MathInput AST / EditorCursor(path, offset)"]
    B["FormulaDisplay cursor token"]
    C["SwiftMath display tree / MTCursorDisplay"]
    D["FormulaCursorAnchor"]
    E["FormulaCursorOverlay"]
    F["FormulaSwiftMathSnapshotView"]
    G["FormulaEditingDisplayView"]
```

## 2. Layer-by-layer reality

| Layer | What the code does | Evidence | Audit verdict |
|---|---|---|---|
| MathInput cursor | `EditorCursor` still carries `path` + `offset` and the legacy editor uses those values for caret placement and hit testing. | [`FormulaEditorView.swift`](file:///Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Keyboard/FormulaEditorView.swift) lines 506-560, 603-677 | Correct identity source, still legacy for tap handling |
| FormulaDisplay cursor token | The SwiftMath lowerer preserves a structured cursor token and lowers it to `\emcursor{}` / `\emcursorthick{}`. The token now keeps `id`, `sourcePath`, `fieldIdentity`, `offset`, and spacing policy. | [`FormulaReadOnlyRendering.swift`](file:///Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Support/FormulaReadOnlyRendering.swift) lines 802-813, 344-365, 369-374 | Correct structured token; not the obvious source of positional drift |
| SwiftMath display | SwiftMath tokenization creates `MTCursorDisplay` with `anchorWidth = max(fontSize * 0.05, 1)`, `ascent = max(xHeight, fontSize * 0.45, 1)`, `descent = max(fontDescent * 0.5, fontSize * 0.12, 1)`. | [`MTAtomTokenizer.swift`](file:///Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathRender/Tokenization/MTAtomTokenizer.swift) lines 269-302 | Raw anchor metrics are style-aware and plausible, but the width is intentionally narrow |
| Anchor output | `MathImage.findCursorAnchor` propagates context through math-list, fraction, radical, limits, and line displays, then returns `rect`, `x`, `baseline`, `ascent`, `descent`, `context`. | [`MathImage.swift`](file:///Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathBundle/MathImage.swift) lines 181-300 | Anchor source looks structurally correct |
| FormulaCursorAnchor | The vendor anchor is mapped into `FormulaCursorAnchor` and now carries explicit `offset`. | [`FormulaReadOnlyRendering.swift`](file:///Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Support/FormulaReadOnlyRendering.swift) lines 224-239 | Identity is preserved end to end |
| Overlay visual | `FormulaCursorOverlay` does not draw the raw anchor. It derives a new visual rect from `anchor.baseline`, `anchor.ascent`, `anchor.descent`, and a context profile with independent scaling and offsets. | [`FormulaCursorOverlay.swift`](file:///Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaCursorOverlay.swift) lines 25-57 | Most likely source of the visual mismatch |
| Snapshot frame | `FormulaSwiftMathSnapshotView` frames the rendered PNG with `snapshot.size` and overlays the cursor on the same snapshot-local canvas. | [`FormulaSwiftMathSnapshotView.swift`](file:///Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaSwiftMathSnapshotView.swift) lines 25-63, 72-82 | Low evidence for a snapshot-frame bug |
| Editor Preview frame | `FormulaEditingDisplayView` uses `FormulaDisplayPreviewView(... showsCursor: isFocused)` inside an overlay. The overlay is for interaction only and is hidden. | [`FormulaEditingDisplayView.swift`](file:///Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaEditingDisplayView.swift) lines 30-52 and [`FormulaEditorView.swift`](file:///Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Keyboard/FormulaEditorView.swift) lines 749-758 | UI frame is unlikely to be the anchor source |

## 3. Fixed-structure coverage

The existing tests already cover the fixed cursor contexts:

| Formula | Expected context | Evidence |
|---|---|---|
| `x+\cursor{}+y` | inline | [`SwiftMathCursorGeometryTests.swift`](file:///Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Tests/FormulaReadOnlyRenderingTests/SwiftMathCursorGeometryTests.swift) lines 5-9 |
| `\frac{x+\cursor{}}{y}` | numerator | same file lines 11-14 |
| `\sqrt{x+\cursor{}}` | radicalRadicand | same file lines 16-19 |
| `x^{\cursor{}}` | superscript | same file lines 21-24 |
| `x_{\cursor{}}` | subscriptField | same file lines 26-29 |
| `\frac{x}{\cursor{}}` | denominator | same file lines 31-34 |

Those tests show that the vendor anchor context is already being classified correctly for the major vertical structures.

## 4. Reality check on the symptom

The code evidence points to a split:

- The raw SwiftMath anchor is likely correct in structure and context.
- The visible caret is not a direct projection of that anchor. It is re-authored by `FormulaCursorOverlay` using profile-specific scaling, offsets, and a fixed stroke width.

That makes the overlay policy the highest-probability source of both symptoms:

- `up/down` structures looking offset
- the caret still feeling too short or too subtle

