# EditableMathRenderer Configuration Propagation Audit

## Conclusion

The current **standard Workspace input** source does not lose `renderingMode`. A Developer selection of `.editableMathRenderer` reaches `FormulaDisplayView` unchanged. The observed runtime line

```text
[FormulaRendererRoute] renderer=FormulaTypesettingRenderer mode=legacyTypesetting
```

therefore comes from either a caller using the default configuration or an app binary that does not contain the current source/override state. It is not caused by a `FormulaDisplayOptions()` reconstruction in the standard Workspace editor chain.

## Configuration source

`DocumentMenuButton → Developer → Formula Renderer → EditableMathRenderer (XITS Math)` invokes:

```text
WorkspaceView
→ WorkspaceState.setReadOnlyFormulaRenderingModeOverride(.editableMathRenderer)
→ readOnlyFormulaDisplayRuntimeOverride
```

The override is a DEBUG-only `WorkspaceState` property. It is workspace-session state: it is not persisted in the document or `UserDefaults`, and it is intentionally cleared when that `WorkspaceState` is recreated. Its effective configuration retains backend, font role, rendering mode, and renderer-debug-overlay state.

## Standard Workspace propagation chain

| Stage | Source | `renderingMode` |
| --- | --- | --- |
| Developer selection | `setReadOnlyFormulaRenderingModeOverride` | selected value |
| Effective state | `effectiveReadOnlyFormulaDisplayConfiguration` | runtime override when non-nil |
| Input surface | `WorkspaceView.editorBar` | explicitly passes effective configuration to `FormulaEditingDisplayView` |
| Preview | `FormulaEditingDisplayView` | explicitly passes configuration to `FormulaDisplayPreviewView` |
| Resolver | `FormulaReadOnlyDisplayResolver.preferredOptions` | copies `configuration.renderingMode` into `FormulaDisplayOptions` |
| View | `FormulaDisplayPreviewView.effectiveOptions` | preserves `options.renderingMode` |
| Branch | `FormulaDisplayView` | selects EditableMathRenderer when `.editableMathRenderer` |

No default `FormulaDisplayOptions()` call is reached on this chain.

## Static default entry identified

`FormulaRenderingConfiguration.default` is deliberately `.legacyTypesetting`. Four Notebook-specific calls to `FormulaEditingDisplayView` omit `configuration:` and therefore use that default:

- `eMathica/CalculatorModules/Notebook/NotebookCanvasView.swift`
- `eMathica/CalculatorModules/Notebook/NotebookCanvasInteractionView.swift` (three calls)

These callers are outside the Workspace Developer selection state: `WorkspaceCanvasContext` does not carry the runtime renderer configuration into the Notebook module. Thus a route log from one of those Notebook editor surfaces legitimately reports `legacyTypesetting`; it is not evidence that the selected Workspace editor lost its override.

## DEBUG runtime trace

New DEBUG-only trace points emit:

```text
[FormulaRendererConfig] source=Developer.FormulaRendererSelection renderingMode=editableMathRenderer
[FormulaRendererConfig] source=FormulaEditingDisplayView renderingMode=editableMathRenderer
[FormulaRendererConfig] source=FormulaDisplayPreviewView renderingMode=editableMathRenderer
[FormulaRendererConfig] source=FormulaReadOnlyDisplayResolver.document renderingMode=editableMathRenderer
[FormulaRendererConfig] source=FormulaDisplayView.document renderingMode=editableMathRenderer
[FormulaRendererRoute] renderer=EditableMathRenderer mode=editableMathRenderer
```

The legacy control case has the same sources with `legacyTypesetting` and ends with `FormulaTypesettingRenderer`.

The first `FormulaRendererConfig` line that differs from the Developer selection identifies the actual loss point. If the Developer line is absent, the running App binary does not include this audit instrumentation or the selected screen is not the Workspace Developer-controlled input surface. Confirm the `X9C2_3_RUNTIME_IDENTITY_20260820` marker before interpreting the trace.

## Changes

- Added DEBUG configuration traces in `WorkspaceState`, `FormulaEditingDisplayView`, `FormulaDisplayPreviewView`, `FormulaReadOnlyDisplayResolver`, and `FormulaDisplayView`.
- Added a WorkspaceKit regression test that verifies Developer selection propagates both editable and legacy modes to the editor `FormulaDisplayOptions`.
- No Box, layout engine, renderer drawing, SwiftMath metrics, font, parser, MathInput AST, or CAS code changed.

## Test results

| Command | Result |
| --- | --- |
| FormulaDisplayKit `swift build` | Passed |
| FormulaDisplayKit `swift test` | Passed: 305 tests, 0 failures |
| WorkspaceKit `swift build` | Passed |
| WorkspaceKit `swift test` | Passed: 258 tests, 0 failures |
| Focused Developer-selection propagation test | Passed; emitted editable then legacy configuration traces |
| Focused FormulaDisplay route test | Passed; emitted both EditableMathRenderer and FormulaTypesettingRenderer route traces |

## Runtime verification procedure

1. Run a freshly built Debug App and confirm **Developer → Runtime Build Identity** shows `X9C2_3_RUNTIME_IDENTITY_20260820`.
2. In a standard Workspace (not a Notebook editor), use **Document menu → Developer → Formula Renderer → EditableMathRenderer (XITS Math)**.
3. Enter `x+y` and inspect the ordered `FormulaRendererConfig` lines above, followed by the EditableMathRenderer route line.
4. Select `FormulaTypesettingRenderer` and confirm the corresponding legacy sequence.

The full iOS App rebuild/deployment remains separately blocked by the existing `EMathicaPlaneRenderCore → EMathicaMathCore` module-resolution failure, so this phase establishes source and package-test evidence but does not claim a fresh Simulator runtime observation.
