# Formula Structured Selection Wrapping Report

Date: 2026-10-14

## Result

Implemented an atomic, typed Formula selection-wrap edit and routed the supported FormulaUI template commands through it. MathKeyboard continues to send typed intents; it does not inspect or construct Formula nodes. No Formula node cases, package boundaries, keyboard layout, or CAS behavior were added.

## Wrapping policy

- A non-empty selection whose endpoints belong to the same Formula sequence can be wrapped.
- The selected nodes are moved, in order, into the wrapper's designated branch. Nested nodes retain their structure and identity as value nodes.
- A partial selection inside a numeric leaf uses Unicode scalar offsets; untouched prefix and suffix remain in the surrounding sequence.
- Cross-branch or cross-sequence selections return no FormulaUI proposal. Empty ranges are rejected by Formula's wrap operation. No partial mutation is produced.
- Fraction, square root, group, sine, cosine, superscript, subscript, and supported generic templates have typed wrappers. The square shortcut places the selection in the power base and fixes exponent `2`.
- For generic templates, the selected expression goes into the designated branch; the caret enters the next branch in canonical order when one exists, otherwise remains in that branch. For `min` / `max`, the expression becomes component 0 and the caret enters component 1.
- Formula returns one result Formula, one mapping, and one caret. The host accepts one proposal and records one history entry; Undo/Redo restores that whole wrap.

## Code and tests

- `02-Packages/Formula/Sources/Formula/Formula.swift`: `FormulaSelectionWrapper`, `.wrap`, same-sequence validation, fragment extraction, and atomic edit mapping.
- `02-Packages/FormulaUI/Sources/FormulaUI/AuthoringResolver.swift`: maps supported selected-range template commands to one wrap proposal and places the post-accept caret in the next editing branch.
- `02-Packages/MathKeyboard/Sources/MathKeyboard/MathKeyboardIntent.swift`: wrapper intents remain typed UI actions and are routed to FormulaUI; keyboard does not create AST nodes.
- Formula tests cover group/fraction nested structure retention, partial number selection, generic branches, empty selection, and cross-branch rejection.
- FormulaUI tests cover fraction, root, group, sine, generic function, min, subscript, square, nested selection, cross-branch refusal, and collapsed-caret legacy policy.
- Plane host test covers selected-range fraction wrapping as a single host Undo/Redo transaction.

## Verification

- `swift test --package-path 02-Packages/Formula`: 70 tests passed.
- `swift test --package-path 02-Packages/FormulaUI`: 47 core tests and 14 Apple rendering tests passed.
- `swift test --package-path 02-Packages/MathKeyboard`: 14 tests passed.
- `swift test --package-path 02-Packages/PlaneFeature --filter selectedFormulaWrappingIsOneHostUndoRedoTransaction`: passed.
- Debug macOS app `xcodebuild`: succeeded.
- The first full PlaneFeature run recorded below failed on stale selection-replacement assumptions and on the `1/x` validation helper's old fraction-key behavior. Follow-up attribution, fixture corrections, and the passing rerun are documented in [PlaneFeature Test Failure Attribution](PlaneFeature-Test-Failure-Attribution.md).

## Product window check

Launched the Debug macOS app and confirmed the Plane window displayed the existing `x²` Formula preview and MathKeyboard. The Formula preview is not exposed as an accessibility text/edit element. Coordinate drag selection returned `noWindowsAvailable`; `Shift+Left` did not create a visible selection. Therefore, actual mouse selection followed by a wrapper-key interaction is **NOT VERIFIED** in the product window. This report does not claim full real-window acceptance. The test app launched from `/private/tmp/emathica-wrap-derived/Build/Products/Debug/eMathica.app` was quit after inspection; a separate pre-existing eMathica process was left running.

## Remaining verification

- Real window selection → fraction/root/group/function/power wrapping, followed by editing the next branch.
- Product-view caret and selection geometry after wrapping, including nested structures.
- Real-window Undo/Redo for a user-selected range.
- The PlaneFeature automated suite is now green; see the linked attribution report. Physical mouse selection followed by wrapper-key interaction remains **NOT VERIFIED** as described above.

## Product-level Formula selection interaction follow-up

Date: 2026-10-14

### Audit findings and changes

- The previous pointer hit-test used a fixed vertical offset (`78 - pointerY - 18`) and did not invert through the scale/vertical placement used by the actual Formula renderer. Clicks and drags could therefore resolve to a different structural position than the glyphs being displayed.
- Added one `FormulaPreviewCoordinateTransform` in the Plane Apple host and use it for both rendering origin/scale and inverse pointer hit-testing. Pointer events now pass the Formula preview NSView's current bounds size; the transform accounts for its actual layout plan dimensions, scale, margins, and CoreGraphics y conversion.
- The Formula preview NSView now accepts first responder on click and routes native left/right/up/down key codes. Shift+arrows extend from the host's current selection anchor to a FormulaUI logical neighbor or LayoutPlan vertical destination. The host's selection remains the sole anchor/focus state; the former shadow `formulaSelectionAnchor` was removed.
- Vertical extension asks `PlaneFunctionDefinitionHost.verticalDestination(from:direction:)` for a candidate without temporarily replacing the selection. Ordinary vertical navigation continues to use the existing host movement API.
- Selection rectangles continue to be generated from the active frame's current `LayoutPlan.selectionGeometry` and rendered by `CoreGraphicsFormulaRenderer`; there is no separate selection coordinate model.
- MathKeyboard wrapper intents continue to route through `MathKeyboardFormulaUIAdapter` using the host's live selection. FormulaUI still rejects unsupported cross-branch wraps atomically.

### Focused automated verification

- `PlaneFeatureAppleTests`: pointer transform round-trip and drag selection/highlight; Shift+Right selection followed by fraction wrapping; Shift+Up/Down across related script branches; selected-range delete and host Undo/Redo basis consistency; selected wrap Undo/Redo. All five focused tests passed.
- `Formula`: 70 tests passed.
- `FormulaUI`: core and Apple rendering test suites passed (47 core and 14 Apple rendering tests in the previous full package run; the current package run also passed).
- `MathKeyboard`: 14 tests passed.
- macOS Debug App `xcodebuild`: build succeeded after the implementation.

### Full PlaneFeature suite status

The initial run did reproduce five test-method failures. They were investigated and resolved without relaxing semantic assertions: four test scenarios were updated to the current selection-wrap/Condition construction contract, and the `1/x` validation helper now constructs and verifies the intended sampling expression. See the linked attribution report for per-test evidence. The follow-up full run passed 53 PlaneFeature core tests and 26 Apple tests.

### Product window evidence

- The Debug app built at `/private/tmp/emathica-selection-derived/Build/Products/Debug/eMathica.app` and its Plane window opened when the executable was run directly. LaunchServices `open -n` returned `kLSNoExecutableErr (-10827)` for this derived Debug bundle, despite the executable existing; direct executable launch reached the app window.
- The window exposed Plane controls and MathKeyboard through accessibility, but the Formula preview was not an accessibility text or edit node. The available CUA click interface accepted accessibility element indices, rejected coordinate input, and system screen capture returned `could not create image from display`. Therefore, actual mouse drag, hardware Shift+arrow, highlighted range, and keyboard-template wrapping in the product window remain **NOT VERIFIED**. No CUA workaround was added to product code.
- The test eMathica app was quit from its app menu and the final app inventory showed `isRunning: false`.

### Acceptance boundary

Automated host interaction and selection-geometry tests pass, and the Debug product builds. The real macOS window has been launched, but the requested physical pointer/key interaction acceptance remains unverified because the Formula preview is not exposed to the available accessibility/coordinate automation. Do not mark the product-level selection interaction slice fully accepted until that window interaction is performed with a coordinate-capable input path.
