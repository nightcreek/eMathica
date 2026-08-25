# EditableMathRenderer Preview Cleanup Report

## Result

The Editable renderer now has an explicit presentation context. Read-only
preview displays mathematical content only; editing-only structures are no
longer rendered as formula glyphs.

## Modified files

- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/EditableMathRenderer.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Public/FormulaDisplayOptions.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/EditableMathRendererPreview.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaDisplayView.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaDisplayPreviewView.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceView.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Tests/EMathicaFormulaDisplayCoreTests/EditableMathRendererPreviewTests.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Tests/EMathicaWorkspaceKitTests/ObjectPanelFormulaRuntimeToggleTests.swift`

## Preview and edit behavior

| Node / UI | Preview | Focused edit display |
| --- | --- | --- |
| Empty placeholder | hidden | XITS `□` retained as the empty-field affordance |
| Cursor box | hidden; it has no formula glyph | zero-width layout anchor; the existing `FormulaEditorView` interaction overlay owns the visible cursor |
| Insertion marker | hidden | hidden; retained structurally for cursor/hit-test integration, not rendered as text |
| Unsupported node | XITS `?` | XITS `?` |
| Renderer diagnostics | off by default | explicitly enabled only through the DEBUG `Formula Rendering Debug` toggle |

The fallback never renders raw LaTex, an unsupported-kind string, or an
internal token. It is a temporary, neutral glyph at the recorded layout frame;
it does not invoke metrics or re-layout the node.

## Debug UI

Selecting `EditableMathRenderer` in Developer no longer sets
`showsRendererDebugInfo` to `true`. The renderer route and diagnostics are
independent. The DEBUG menu now provides an explicit `Formula Rendering Debug`
toggle; when enabled, the already-calibrated SwiftUI label remains outside the
formula Canvas.

## Tests

Added `EditableMathRendererPreviewTests`:

- preview hides empty placeholders;
- editing retains empty placeholders;
- preview hides cursor and insertion-marker artifacts;
- unsupported nodes use the neutral fallback rather than a placeholder quad;
- default options disable debug chrome and select preview context.

Updated Workspace runtime-toggle tests to require an explicit debug toggle.

```text
EMathicaFormulaDisplayKit
  swift build  PASS
  swift test   PASS — 314 tests, 0 failures

EMathicaWorkspaceKit
  swift build  PASS
  swift test   PASS
```

## Device verification

Deploy a binary built from this source, select EditableMathRenderer, leave
`Formula Rendering Debug` disabled, and inspect `x+y`, `x²`, `(x+1)/y`, `√x`,
and `x²+y²`. The preview must contain neither renderer text nor `□`. Focus an
empty input field separately to confirm that the editing affordance remains
available. Enable the DEBUG toggle only to inspect the external route label.
