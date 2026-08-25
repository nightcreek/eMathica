# Phase X+9C-2 — EditableMathRenderer Integration Preview Report

## Integration entry point

The selected real input surface is the existing WorkspaceKit route:

```text
FormulaEditingDisplayView
  -> FormulaDisplayPreviewView
  -> FormulaReadOnlyDisplayResolver
  -> FormulaDisplayView(document:options:)
  -> EditableMathTreeMapper
  -> EditableMathLayoutEngine
  -> EditableMathRenderer
```

`FormulaEditingDisplayView` continues to receive the existing
`FormulaInputState`; neither its AST, keyboard, Notebook data, nor editor
interaction model was changed. The renderer path deliberately does not render
cursor state, process insertion callbacks, or provide hit testing/selection.

## Explicit routing

`FormulaDisplayOptions` now exposes:

```swift
FormulaDisplayRenderingMode.legacyTypesetting       // default
FormulaDisplayRenderingMode.editableMathRenderer    // explicit preview opt-in
```

`.legacyTypesetting` retains the present behavior: the current
`FormulaTypesettingEngine` / `FormulaCoreGraphicsRenderer` route when enabled,
plus the existing LayoutPlan / SwiftMath fallback route when disabled. Nothing
implicitly migrates to EditableMathRenderer.

The real input bridge exposes the same choice through:

```swift
FormulaRenderingConfiguration(
    renderingMode: .editableMathRenderer,
    showsRendererDebugInfo: true
)
```

The configuration is propagated by `FormulaReadOnlyDisplayResolver` and
`FormulaDisplayPreviewView` to `FormulaDisplayView`. The latter builds an
`EditableMathLayoutResult` from the document and renders it in a SwiftUI
`Canvas`. `FormulaReadOnlyRenderProbe` also measures the editable layout when
this mode is selected, so preflight does not depend on the SwiftMath snapshot
path.

## Debug confirmation

With `showsRendererDebugInfo: true`, the editable FormulaDisplay view overlays
only these diagnostic labels:

```text
Renderer: EditableMathRenderer
Font: XITS Math
```

They are debug UI, not formula content. Formula glyphs still use CoreGraphics
and XITS Math; no SwiftUI text API is used to draw formulas.

## New versus retained path

| Concern | Existing default | Explicit preview |
|---|---|---|
| Route | FormulaTypesettingBox pipeline | EditableMathBox layout result |
| Renderer input | `FormulaTypesettingBox` | `EditableMathLayoutResult` |
| Math placement | Existing Typesetting engine | Editable layout engine MATH metrics |
| Cursor/hit test | Existing path behavior retained | Intentionally absent |
| Default | Yes | No |

`FormulaTypesettingBox`, `FormulaTypesettingEngine`, and
`FormulaCoreGraphicsRenderer` remain unchanged and available as fallback.

## Tests and verification

Representative editable documents cover `x+y`, `x²`, `(x+1)/y`, `√x`, and a
combined `∑(x²/√y)` composition expressed with the currently supported
Editable node subset. Tests assert finite layout measurements and route
selection; renderer tests continue to cover actual CoreGraphics glyph/line
drawing.

Commands run:

```text
SharedLibraries/EMathicaFormulaDisplayKit: swift build && swift test
SharedLibraries/EMathicaWorkspaceKit:      swift build && swift test
```

Results:

- FormulaDisplayKit: build success; 304 tests, 0 failures.
- WorkspaceKit: build success; 258 tests, 0 failures.
- The new Workspace test constructs real `FormulaInputState` for `x+y`, passes
  it through `FormulaEditingDisplayView` and the read-only resolver, and
  verifies the resulting FormulaDisplay options select EditableMathRenderer
  with debug information enabled.

The Workspace build continues to emit pre-existing warnings unrelated to this
change (deprecated keyboard APIs and redundant/conflicting access modifiers).

## Manual device/macOS verification

Use the existing input preview with the configuration above, type `x+y`, and
confirm the debug labels read `EditableMathRenderer` and `XITS Math`. Then
check `x²`, `(x+1)/y`, and `√x` for baseline, script, rule, and radical
geometry. No cursor should be expected in this preview mode.

The current Editable tree mapper intentionally has limited structural support:
it maps structural `parentheses` and `largeOperator` document nodes to
unsupported placeholders. The combined regression fixture uses supported raw
parenthesis and sum glyph tokens only to exercise the renderer geometry. A
future, separately scoped box/layout phase must add true stretchy delimiters
and large-operator structure before claiming full interactive rendering of
keyboard-generated `∑(x²/√y)` documents.

