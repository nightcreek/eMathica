# Material Lab Implementation and Validation Report

## Problem

Add an in-project native material experiment and a small eMathica-owned component layer. Scope is the macOS App entry and its development surface; Plane composition, layout, mathematical input, and sampling behavior remain out of scope.

## Root Cause

The App is a macOS SwiftUI host with a synchronized source group, so it can own an isolated presentation experiment without creating a second application. `ProductUI` currently has a design document but no implementation, Status/Development foundation documents, or linked SwiftPM product. This experiment therefore remains App-owned and does not imply ProductUI package completion.

## Change

- Added a Material Lab route to the App navigation.
- Kept the route inside the existing Debug-only development surfaces.
- Added reusable `GlassSurface`, `GlassControl`, and `GlassGroup` presentation wrappers.
- Saved the Regular/Clear composition as the first eMathica-owned base component, `GlassBed`, with defaults matching the referenced experiment (Regular contribution 61%, Regular layer transparency 0%, eMathica outline opacity 60%).
- Defined the intended placement: bottom-most, high-transparency bases such as the math keyboard keybed, behind keys/controls/content. It is not intended for foreground keycaps, buttons, or information-bearing cards. `GlassBed` currently remains App-owned and is demonstrated in Material Lab; it is not wired into MathKeyboard or ProductUI.
- Used Apple's public SwiftUI Liquid Glass APIs where available and system `ultraThinMaterial` on older macOS releases.
- Added live Canvas coordinate axes/grid/curve, dense mathematical text, saturated shapes, and dark graph backgrounds, with selectable sample type and light/dark appearance.
- Exposed system-supported Regular/Clear variants only when Liquid Glass is available. System blur and base translucency remain system-controlled.
- Added an Apple `Glass.tint(_:)` color-alpha slider, plus a separate eMathica edge-stroke opacity slider.
- Changed the grouped sample to overlay native Regular and Clear glass at the same position and shape. One slider adjusts each layer's contribution; a second eMathica control applies SwiftUI opacity to the Regular material layer only, leaving foreground content fully opaque. This is a custom composition control, not a native Apple Glass opacity parameter.
- Disclosed the wrapper's subtle white edge stroke as eMathica styling separate from system glass.
- Added a right-side reference for the Apple APIs and the system-owned properties.
- Added visible accessibility environment readings for Reduce Transparency and increased contrast.

## Architecture Impact

- Mathematical semantics: none; the plot and formula text are background test stimuli only.
- Object identity and lifecycle: none.
- Module boundaries: `GlassBed` and the experiment remain App-owned; no package dependency, MathKeyboard integration, or Plane integration was added. ProductUI is still a design-only Package and does not become implemented through this prototype.
- Consumers and compatibility: macOS 26+ uses SwiftUI `glassEffect` and `Glass`; macOS 14–25 uses SwiftUI `Material` fallback. `GlassGroup` provides a `GlassEffectContainer` wrapper for coordinated groups, while the adjustable overlay sample renders the two layers separately so their layer opacity controls remain independent.
- Technical debt or temporary paths: Material Lab is a development experiment, not a committed ProductUI package API.

## Validation

- Tests: not run; this change is a local UI composition and the user requested build/verification rather than new tests.
- Build: an initial build exposed and fixed a component type visibility error and a shape-stroke API mismatch. Debug and Release App builds succeeded after extracting `GlassBed` as a separate App source file.
- Runtime or trace: the built App launched through the native macOS UI on macOS 27.2; the Material Lab route opened successfully.
- Interaction: background selector changed to Saturated color and Dark environment; sample selector changed to Button and Component group; appearance switched from Light to Dark; GlassControl tap counter advanced from 0 to 1. The tint slider changed to 50% and visibly tinted the sample. The Regular/Clear overlay ratio and Regular material-layer transparency controls were adjusted in the live App.
- Performance: not measured; no performance claim is made.
- Unverified: actual fallback rendering on macOS 14–25 and the effect of enabling Reduce Transparency or increased contrast in System Settings.

## Validation Evidence

### Evidence Level

- Current highest validation level: App build + macOS 27.2 runtime and UI interaction.

### Verified

- Xcode project lists the existing `eMathica` macOS scheme and discovers the synchronized App source directory.
- `xcodebuild -project eMathica/eMathica.xcodeproj -scheme eMathica -destination 'platform=macOS,name=My Mac' CODE_SIGNING_ALLOWED=NO build` succeeded.
- Debug and Release configurations both built successfully on the installed macOS 27.2 SDK after the `GlassBed` extraction.
- macOS 27.2 runtime screenshot verified the live coordinate grid and curve under Regular glass, selectable saturated and dark backdrops, dark appearance, and the native component group. The Button sample responded and displayed its incremented tap count.
- Visual observation: the grid and curve remain identifiable through Regular glass; saturated colors visibly refract and tint the panel; on the dark graph the grouped adjacent glass surfaces blend strongly, and backdrop text behind group samples reduces label clarity.
- Dense-text Clear sample showed pronounced content distortion/refraction, with the panel labels competing with the dense background; this is an observed readability limit, not a defect hidden by custom blur/opacity tuning.
- Tint slider controls the alpha of the color passed to Apple's `Glass.tint(_:)`; edge slider controls only eMathica's white outline. Neither is presented as blur or base glass transparency.
- The Material Lab page rendered its system-supported accessibility state values; system preference toggling itself was not performed.
- Runtime screenshot of the extracted GlassBed verified both layers occupy one shared rounded rectangle, foreground content appears once above them, and the live grid and curve remain visible through the combined surface. The component's default controls read Regular 61% / Clear 39%, Regular transparency 0%, outline opacity 60%, matching the reference composition. The screen identifies the intended bottom-layer keybed use and keeps foreground content separate.
- Runtime accessibility state verified the GlassBed sample, intended-use description, and adjustable values in the Material Lab inspector. The rendered curve and coordinate grid remained visible through the base.
- Runtime slider interaction changed the mix to Regular 85% / Clear 15% and Regular transparency to 80%; accessibility values updated. The controls were returned to their recommended defaults afterward.
- Source-level review confirms the new route is separate from `PlaneCompositionView` and no Plane source file was modified.
- Apple's public SwiftUI references document `glassEffect(_:in:)`, `Glass` Regular/Clear variants, `GlassEffectContainer`, and the glass button style: [SwiftUI `glassEffect`](https://developer.apple.com/documentation/swiftui/view/glasseffect%28_%3Ain%3A%29), [SwiftUI `Glass`](https://developer.apple.com/documentation/swiftui/glass), [SwiftUI updates](https://developer.apple.com/documentation/updates/swiftui).

### Blocked Validation

- Runtime testing of the fallback material on macOS 14–25.

### Blocking Reason

- No remaining blocker for the primary macOS 27.2 Liquid Glass path. The older runtime fallback is unavailable in this session.

## Remaining Risks

- System Reduce Transparency and increased contrast were observed as Off. GlassBed's behavior when Reduce Transparency is enabled has not been visually verified; increased contrast behavior also remains to be checked.
- The fallback path is source-guarded but has not been run against macOS 14–25.
- Glass properties such as blur amount and base translucency remain system-defined and cannot be controlled by this experiment. eMathica's Regular layer opacity and outline opacity are separate SwiftUI composition controls; neither changes the native Glass configuration itself.

## Knowledge to Preserve

- Decision and reason: keep these wrappers local to the App until a real shared consumer and a ProductUI implementation boundary are established.
- Rejected alternatives: no third-party visual framework, rasterized glass samples, private API, or custom blur sliders.
- Follow-up evidence: run the fallback on macOS 14–25 and inspect Reduce Transparency / increased contrast enabled states.

## Follow-up: Panel-Type Material Comparison (2026-11-05)

### Change

- Replaced the generic sample selector with six panel categories: base, keys, input, tools, popup, and status.
- Kept the Regular/Clear mix, Regular-layer opacity, Apple Glass tint, and eMathica outline controls available while switching categories.
- Kept `GlassBed` limited to the bottom-layer base sample. Used a separate lab-only Regular/Clear comparison surface for input, popup, status, individual keycaps, and tool buttons, so this experiment does not redefine the saved component's intended role.
- Preserved the key interaction hierarchy: the Button supplies the full hit region, the symbol is foreground content, and the GlassBed surface is rendered behind it. No Plane source was changed.

### Verified

- Swift parser and `git diff --check` passed for the Material Lab source.
- The macOS Debug App build succeeded with Xcode 27.2 SDK.
- Native runtime accessibility inspection exposed all six panel choices and the shared material controls.
- Runtime interaction switched to the key panel, changed Regular contribution from 61% to 80%, and tapped a key; the displayed ratio and tap count updated to 80% and 1.

### Unverified

- The updated six-panel composition was not visually inspected by screenshot for spacing or appearance in every category.
- macOS 14–25 fallback rendering and enabled accessibility overrides remain unverified as described above.

## Follow-up: Compact Key and Tool Samples (2026-11-05)

- Removed width expansion from the key and tool samples. Keycaps now use a 42 × 36 point label area with 5 point spacing; tool controls use a 58 × 44 point label area with 6 point spacing.
- Kept each Button hit region aligned to its compact rounded material surface instead of filling the available panel width.
- Verification: Swift parser, whitespace check, and macOS Debug build passed. Runtime visual spacing after this sizing adjustment was not re-captured.

## Follow-up: Screenshot Presets and Dark Canvas (2026-11-06)

### Change

- Added App-local `GlassPanelConfiguration` presets for keyboard base, key, input, tool, popup, and status samples. Values match the user's six screenshots: Regular shares 19%, 85%, 63%, 85%, 85%, and 85%; Clear is the complement. Edge outline opacity is 60%, 0%, 29%, 20%, 60%, and 0%; Regular layer transparency is 0%, 0%, 62%, 0%, 0%, and 0%. Apple tint defaults to 0% for all six.
- Stored the editable configuration per panel in Material Lab, so tuning one panel does not overwrite another. `GlassBed(configuration: .keyboardBase)` is the App-local call shape for future eMathica consumers; the component remains in the App target rather than being presented as a completed shared Package API.
- Adapted coordinate-grid and dense-text canvas colors, axes, labels, and text colors to Light/Dark appearance. The saturated-color sample remains saturated as a deliberate stress background.
- Kept the saved `GlassBed` role limited to the keyboard-base layer; other panel types use the lab-only comparison surface.

### Verified

- Swift parser, whitespace check, and macOS Debug build passed.
- Relaunched the latest built App. Dark appearance visibly changed the coordinate canvas to a dark navy background with contrasting grid, axes, labels, and orange curve.
- Runtime accessibility values confirmed the keyboard-base preset at Regular 19% / Clear 81% and 60% outline; the input preset at Regular 63% / Clear 37%, 62% Regular-layer transparency, and 29% outline.

### Unverified

- Runtime visual review of every panel preset in both Light and Dark appearances was not performed. Older macOS fallback and enabled accessibility overrides remain unverified.

## Follow-up: Dark Outline Opacity Cap (2026-11-06)

### Change

- Added a separately retained dark-appearance edge-outline opacity for each Material Lab panel configuration. The dark maximum is 18%; both the slider range and configuration value enforce this cap. Light outline values and its 0–60% slider range remain unchanged.
- `GlassBed` resolves the saved light or dark outline value from the active color scheme. Material Lab displays and edits the value for the selected appearance.

### Verified

- Swift parser and `git diff --check` passed; the macOS Debug App build succeeded.
- Runtime accessibility state showed 18% for the keyboard-base panel in Dark appearance. Attempting to set 50% remained clamped at 18%.
- Switching to Light showed the original 60% value; switching back to Dark restored 18%.

### Unverified

- Other panel types use the same per-configuration clamp and binding, but their dark values were not individually exercised in the runtime UI.
