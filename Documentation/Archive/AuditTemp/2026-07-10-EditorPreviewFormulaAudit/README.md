# Editor Preview Formula Audit

## Current Chain

Editor input currently flows through the existing structured editor pipeline:

`Keyboard/Input`
→ `FormulaInputState.editorState`
→ `FormulaInputState.displayMarkupSnapshot`
→ `FormulaDisplayPreviewView`
→ `FormulaDisplayView`

Relevant code paths:

- Input state: `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Keyboard/FormulaInputState.swift`
- Derived preview strings: `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/FormulaInputState+Sync.swift`
- Projection adapter: `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/MathInputProjectionAdapter.swift`
- Preview view: `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaDisplayPreviewView.swift`
- Editing overlay: `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaEditingDisplayView.swift`
- Workspace entry: `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceView.swift`

## Data Reality

The current preview already has two real sources:

1. `displayMarkupSnapshot.rawValue`
   - Built from `MathInputProjectionAdapter.displayMarkup(from:)`
   - Derived from the structured `EditorState`
   - Includes editor-only markers such as `\cursor{}` and `\placeholder{}`

2. `displayLatex`
   - Built by `LatexMathRenderer().renderLatex(editorState.root, editing: true)`
   - Still maintained as a fallback string path

This means Editor Preview does **not** need any AST or input-engine changes for Phase 1.8. The missing piece is only the read-only backend resolver.

## Current Preview View Reality

`FormulaDisplayPreviewView` currently bypasses the shared read-only resolver and directly instantiates:

- `FormulaDisplayView(rawValue: rawValue)`
- `FormulaDisplayView(rawValue: fallbackText)`

As a result, Editor Preview currently does **not** participate in:

- `FormulaDisplaySurface`
- `FormulaReadOnlyDisplayResolver`
- runtime `legacy / swiftMath` backend override
- shared fallback policy

## Cursor Layer Reality

The preview and interaction layers are already separated:

`FormulaEditingDisplayView`
→ `ZStack`
  - preview layer: `FormulaDisplayPreviewView(...).allowsHitTesting(false)`
  - interaction layer: `FormulaEditorView(...).opacity(0.015)`

This is important for Phase 1.8 because it means we can replace only the read-only preview renderer without touching:

- cursor rendering
- hit testing
- selection
- keyboard input
- AST mutation

## Repeated Logic

Current duplication still present:

- Editor Preview owns its own direct `FormulaDisplayView` instantiation.
- ObjectPanel and Inspector already use `FormulaReadOnlyDisplayResolver`.
- Editor Preview still has a local fallback branch instead of the shared fallback chain:
  - `swiftMath success -> swiftMath`
  - `swiftMath failure -> legacy`
  - `legacy failure -> plain text`

## Phase 1.8 Integration Target

Target chain after this phase:

`FormulaInputState`
→ `displayMarkupSnapshot`
→ `FormulaDisplaySurface.editorPreview`
→ `FormulaReadOnlyDisplayResolver`
→ `legacy / swiftMath`
→ preview layer

Scope intentionally excludes:

- cursor
- placeholder interaction
- selection
- hit testing
- input engine changes
- AST changes
