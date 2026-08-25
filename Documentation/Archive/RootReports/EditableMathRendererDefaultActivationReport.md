# EditableMathRenderer Default Activation Report

Date: 2026-08-21

## 1. Default configuration change

`EditableMathRenderer` is now the production default.

```text
FormulaDisplayOptions.default
    renderingMode = editableMathRenderer

FormulaRenderingConfiguration.default
    renderingMode = editableMathRenderer

FormulaDisplayRuntimeState (DEBUG default)
    renderingMode = editableMathRenderer
```

`legacyTypesetting` remains available only as an explicit compatibility mode.
`FormulaTypesettingEngine`, `FormulaTypesettingBox`, and the legacy renderer
were not deleted or otherwise changed as a production dependency-removal step.

## 2. Default display path

```text
FormulaDisplayView / direct FormulaDisplayView call sites
    -> FormulaDisplayOptions.default
    -> EditableMathRenderer

Workspace / Plane calculator / object list / Inspector
    -> WorkspaceConfiguration.readOnlyFormulaDisplay (.default)
    -> FormulaRenderingConfiguration.default
    -> FormulaReadOnlyDisplayResolver
    -> FormulaDisplayOptions(renderingMode: editableMathRenderer)
    -> FormulaDisplayView
    -> EditableMathRenderer

FormulaEditingDisplayView / FormulaDisplayPreviewView
    -> FormulaRenderingConfiguration.default
    -> FormulaReadOnlyDisplayResolver
    -> EditableMathRenderer

Notebook and formula-keyboard previews
    -> direct FormulaDisplayView default options
    -> EditableMathRenderer
```

No production source default still declares
`renderingMode: FormulaDisplayRenderingMode = .legacyTypesetting`.

## 3. Developer entry

The Developer menu no longer exposes the `Formula Renderer` selector. It now
retains the current renderer/pipeline status and the `Formula Rendering Debug`
toggle. The toggle controls diagnostics only; it does not change routing.

The DEBUG-only programmatic rendering-mode override remains for compatibility
tests and controlled diagnostic work, but is no longer exposed as a normal
renderer-selection UI.

## 4. Tests

Added/updated coverage proves:

- `FormulaDisplayOptions.default` selects `editableMathRenderer`.
- FormulaDisplay representative-document probes use the default editable route.
- Plane `WorkspaceState` default configuration selects the editable route.
- Default editor preview resolution propagates `editableMathRenderer` to
  `FormulaDisplayOptions`.
- Explicit legacy configuration still reaches its parser/fallback diagnostics.

Results:

```text
EMathicaFormulaDisplayKit
  swift build: success
  swift test: 314 tests, 0 failures

EMathicaWorkspaceKit
  swift build: success
  swift test: 189 XCTest tests, 0 failures
  Swift Testing: 258 tests in 31 suites passed
```

The FormulaDisplayKit run emitted the DEBUG route evidence for the default
branch:

```text
[FormulaRendererRoute] renderer=EditableMathRenderer mode=editableMathRenderer
```

It also emitted the legacy trace only when an explicit legacy test selected it:

```text
[FormulaRendererRoute] renderer=FormulaTypesettingRenderer mode=legacyTypesetting
```

## 5. App runtime verification status

An application-level iOS Simulator build was attempted with:

```text
xcodebuild -project eMathica/eMathica.xcodeproj -scheme eMathica \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /private/tmp/eMathicaDefaultRendererDD \
  CODE_SIGNING_ALLOWED=NO build
```

It did not start compilation because Xcode currently has no eligible iOS
Simulator destination. The scheme requires iOS 26.5, while that platform is
not installed. Therefore this phase does **not** claim a fresh app deployment,
live UI screenshot, or device/simulator interaction verification.

After the required simulator runtime is installed, launch a clean Debug build
without changing Developer settings, open Plane Calculator, and enter `x+y`,
`x²`, `(x+1)/y`, and `√x`. The expected DEBUG trace is:

```text
[FormulaRendererRoute] renderer=EditableMathRenderer mode=editableMathRenderer
```

## 6. Files changed in this phase

- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Public/FormulaDisplayOptions.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/ObjectPanelFormulaDisplayConfiguration.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/ObjectPanelFormulaDebugRuntime.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceView.swift`
- FormulaDisplayKit default-route tests
- WorkspaceKit default-propagation and explicit-legacy compatibility tests

## 7. Legacy retained intentionally

The legacy Typesetting implementation is retained for migration safety. It is
not a default route and no longer appears in the Developer renderer-selection
menu. Its tests now opt in explicitly, preventing legacy fallback assumptions
from accidentally redefining the production default.
