# EditableMathRenderer Runtime Route Verification Report

## Verdict

| Question | Answer | Evidence |
| --- | --- | --- |
| Does the current source's `FormulaDisplayView` execute `EditableMathRenderer` when mode is `.editableMathRenderer`? | **YES** | The DEBUG runtime verification test constructed the real `FormulaDisplayView` branch and emitted the route trace below. |
| Does the currently installed Simulator App provide proof that its `FormulaEditingDisplayView` entered `EditableMathRenderer`? | **NO — not verified** | The App binary could not be rebuilt/deployed from this source because the eMathica scheme requires the unavailable iOS 26.5 platform. The pre-existing installed App is not treated as evidence for current source. |

This is a runtime-routing verification only; no mathematical layout, glyph, font,
parser, MathInput AST, cursor, hit-test, or selection behavior was changed.

## 1. Actual runtime route

The current source's editor input route is:

```text
WorkspaceInlineInputDock
  -> FormulaEditingDisplayView
  -> FormulaDisplayPreviewView
  -> FormulaReadOnlyDisplayResolver.resolve
  -> FormulaDisplayOptions(renderingMode: configuration.renderingMode)
  -> FormulaDisplayView
  -> renderingMode decision
       editableMathRenderer -> EditableMathTreeMapper
                             -> EditableMathLayoutEngine
                             -> EditableMathRenderer
       legacyTypesetting   -> FormulaTypesettingEngine
                             -> FormulaTypesettingRenderer
```

`FormulaDisplayPreviewView` preserves the resolved `renderingMode`; the resolver
passes it into `FormulaDisplayOptions`; `FormulaDisplayView` makes the final
branch decision before building either display storage.

## 2. Runtime trace evidence

`FormulaDisplayView` now emits these DEBUG-only lines from the actual selected
branch. Release builds execute no logging code:

```text
[FormulaRendererRoute] renderer=EditableMathRenderer mode=editableMathRenderer
[FormulaRendererRoute] renderer=FormulaTypesettingRenderer mode=legacyTypesetting
```

Focused execution:

```text
swift test --filter FormulaDisplayViewTests/testRendererRouteTraceExecutesForEditableAndLegacyTypesettingBranches
```

produced both lines above and passed. The test constructs a representative
`x + y` `FormulaDisplayDocument` once with each rendering mode, so the emitted
messages come from the selected `FormulaDisplayView` initializer branches,
not from a source-string assertion.

## 3. Runtime debug overlay

With `showsRendererDebugInfo == true`:

```text
Editable mode
Renderer: EditableMathRenderer
Pipeline: EditableMathBox → LayoutResult → Renderer
Font: XITS Math

Legacy typesetting mode
Renderer: FormulaTypesettingRenderer
```

The overlay is visual-only, ignores hit testing, and is not formula content.
It does not perform glyph drawing or geometry calculation.

## 4. Plain-text fallback trace

`FormulaReadOnlyDisplayResolver` now emits DEBUG-only fallback evidence:

```text
[FormulaRendererRoute] renderer=PlainTextFallback mode=<mode> reason=<reason>
```

This does not change fallback behavior. It records only fallback decisions.

Observed in the existing full WorkspaceKit suite:

```text
[FormulaRendererRoute] renderer=PlainTextFallback mode=legacyTypesetting reason=emptyOutput
```

For the relevant non-empty structured editor input `x+y`, the added
WorkspaceKit verification resolves to `.formula` with
`renderingMode == .editableMathRenderer` and `fallbackReason == nil`; no
plain-text route is used.

Potential plain-text causes remain unchanged:

- empty document/output;
- render-probe failure or unsupported input when the configured fallback policy
  selects `.plainText`;
- a missing/overridden configuration selecting a different route.

The prior visual symptom of literal `\\`, `{}`, or an unexpected system font is
therefore diagnosable at runtime by either a `PlainTextFallback` trace or the
renderer overlay. This phase deliberately does not expand mapper/parser support.

## 5. Modified files

- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaDisplayView.swift`
  - branch-local DEBUG route trace and non-interactive legacy identity overlay.
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/EditableMathRendererPreview.swift`
  - editable renderer debug overlay adds the explicit pipeline line.
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/ObjectPanelFormulaDisplayResolver.swift`
  - DEBUG-only plain-text fallback trace.
- `SharedLibraries/EMathicaFormulaDisplayKit/Tests/EMathicaFormulaDisplaySwiftUITests/FormulaDisplayViewTests.swift`
  - executes and verifies both renderer branches.
- `SharedLibraries/EMathicaWorkspaceKit/Tests/EMathicaWorkspaceKitTests/ObjectPanelFormulaRuntimeToggleTests.swift`
  - proves structured `FormulaInputState` remains on the editable formula path,
    not `.plainText`.

## 6. Test results

```text
EMathicaFormulaDisplayKit
swift build  -> BUILD SUCCESS
swift test   -> 305 tests, 0 failures

EMathicaWorkspaceKit
swift build  -> BUILD SUCCESS
swift test   -> 258 tests, 0 failures
```

## 7. Real App UI verification status

The eMathica App was found installed on a booted iPad Pro 11-inch (M5)
Simulator. A source build was attempted with:

```text
xcodebuild -project eMathica/eMathica.xcodeproj -scheme eMathica \
  -destination 'platform=iOS Simulator,id=673CDBD0-59DA-4A39-94EC-C718883D6C01' \
  -derivedDataPath /private/tmp/eMathicaRouteVerifyDD \
  CODE_SIGNING_ALLOWED=NO build
```

It was blocked before compilation/deployment because the scheme's eligible
target requires iOS 26.5, which is not installed in the local Xcode platform
components. The available booted Simulator is iOS 27.0 and is not an eligible
destination for this scheme. No claim is made about the pre-existing installed
App binary.

Once the matching iOS 26.5 platform is installed, rebuild and run the Debug
App, select `Developer -> Formula Renderer -> EditableMathRenderer (XITS Math)`,
enter `x+y`, and capture both the overlay and the Console line. Then select
`FormulaTypesettingRenderer` and capture the legacy line. Those two captures
will provide the missing real-App evidence.
