# FormulaUI Development

## 2026-10-23 — Add shared macOS Formula authoring surface

### Goal

Move reusable Formula drawing and direct manipulation out of feature-local AppKit views while retaining Formula and edit authority in each host.

### Implementation

- Added `FormulaUIApple.FormulaAuthoringSurface` and its AppKit view implementation for host-styled layout drawing, pointer hit forwarding, text/operator input, caret movement, range extension, Select All, and forward delete.
- The component receives only immutable layout/basis/selection presentation facts and callbacks. It refuses drawing and input when its supplied FormulaBasis no longer matches its layout.
- `FormulaUIApple` now directly declares its Formula dependency for the public Formula-facing adapter types. It remains independent of MathKeyboard and product Feature packages.

### Verification

- `swift test --package-path 02-Packages/FormulaUI --scratch-path /private/tmp/space-formula-authoring-surface-tests`: **66 tests passed** (50 core, 16 Apple).
- The Apple tests cover typed input forwarding, layout-based surface sizing, and stale-basis input rejection. The Space-integrated Debug App build also compiled the shared component.

### Remaining risks

- CUA could not activate the Space route row in the rebuilt app (`noWindowsAvailable` for coordinate clicks, no route change from AX row clicks), so product-window interaction was not verified in this run.
- The surface has macOS AppKit input only. IME, accessibility, other platforms, and Plane product-window adoption remain open validation work.

## 2026-10-24 — Keep decimal input in one number run

### Goal

Ensure a MathKeyboard decimal-point intent stays within the pending digit run so consumers receive one interpretable Formula number node.

### Finding and implementation

- A real Space Implicit Surface window exposed that typing `+ 0.25` through the shared keyboard displayed `0.25` in the formula preview but produced adjacent numeric/symbol nodes. Formula interpretation rejected the expression as incomplete, and Plot retained the previous layer.
- FormulaUI's typed-run classifier now treats `.` as part of the digit run. The host still confirms the run at the normal input boundary; numeric grammar and value interpretation remain owned by Formula semantics.
- Added resolver coverage for `0.25` and leading-decimal `.5`; added a Space host integration test that routes MathKeyboard intents through `SpaceFormulaEditorModel` and evaluates the resulting implicit formula.

### Verification

- Full FormulaUI package suite passed: **51 core tests and 16 Apple-target tests**. The SpaceFeature suite passed **58 tests**, including the new host integration regression.
- The rebuilt isolated eMathica Debug App accepted keyboard input `+0.25`, plotted the implicit surface, and evaluated `F(1,0,0)=0.25`.

### Remaining risks

- FormulaUI retains raw numeric lexemes. Inputs containing malformed numeric spelling still depend on Formula interpretation to produce the diagnostic; this change only preserves the typed lexeme as one node.

## 2026-11-07 — Consolidate layout fixes

Ported the lab layout fixes (c27f61dd through 34f0219d) into the shared core and CoreText/CoreGraphics backend. The radical rule follows the glyph ink while the radicand keeps its independent layout origin. Retained the current authoring-surface and stale-basis tests. SwiftPM verification passed 54 core and 18 Apple tests; it does not establish IME or device acceptance.

## 2026-11-07 — Preserve compact radical keycap metrics

### Implementation

- Added opt-in display-only radical font-size and vertical-metric scaling to the CoreText layout metrics. Defaults remain unchanged for normal FormulaUI rendering.
- MathKeyboard applies the compact tuning only to the radical key legend; overline preview remains an `x` with a combining overline.
- Added a regression test confirming the scaled radical font is retained by the drawing resource lease and used by the renderer.

### Verification

- FormulaUI package: **73 tests passed** (54 core, 19 Apple).
- macOS Debug/Release App builds and App-host tests were run on the same source tree; see `PLANE-HISTORICAL-UI-INTEGRATION-REPORT.md` for the exact validation boundary and XCUITest runner failure.

## 2026-11-18 — Continue a multi-digit keypad number across explicit commits

### Finding and implementation

- Plane sends an explicit FormulaUI commit after each MathKeyboard `.insertNumber` intent. On the exponent keyboard path, this sealed `2` and `0` as adjacent Formula number nodes. Formula interpretation correctly rejected the resulting script as adjacent expressions, so the candidate function was not accepted and no new sampling request existed; the previously accepted curve remained visible.
- Updated `AuthoringSession` to keep a numeric continuation caret only after an accepted explicit keyboard digit commit. A following digit at the same Formula basis and caret replaces the prior number node with the extended raw lexeme. Other input events, caret movement, rejection, and session replacement clear that continuation. Manually positioned adjacent numbers are not merged.
- Added a FormulaUI resolver regression for separately committed exponent digits and a Plane host regression that routes `2`, `0`, and confirmation through the real keyboard-intent handler, then checks a single exponent node and accepted `Expr.power` definition.

### Verification

- `swift test --package-path 02-Packages/FormulaUI`: **74 tests passed** (55 core and 19 Apple).
- `swift test --package-path 02-Packages/PlaneFeature`: **106 tests passed** (66 core and 40 Apple).
- The isolated `nightcreek/plugin-system-first-slice` worktree's macOS Debug `eMathica` scheme build passed after this change. A subsequent Plane window showed an `x^20` draft after two keypad taps, but confirming left the old `x²` curve and the editor visible; the sampling panel still showed its earlier report. Multiple running `eMathica` entries shared one bundle ID, so this window could not be attributed to the rebuilt DerivedData product with confidence. This is not a product-window pass; real `x^20`/`x^x` acceptance remains unverified.
