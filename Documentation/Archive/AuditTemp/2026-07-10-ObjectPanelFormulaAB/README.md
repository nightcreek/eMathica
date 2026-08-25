# Object Panel Formula A/B Runtime Notes

- `ObjectPanel_Legacy_Light.png`
  - Debug workspace document menu open.
  - Object panel formula backend shows `Legacy`.
  - Source shows `Project Default`.
  - Diagnostics show `Fallbacks: 0` and `Last Fallback: none`.

- `ObjectPanel_SwiftMath_Light.png`
  - Same runtime session.
  - Backend switched through the Debug-only `Object Panel Formula Backend` submenu.
  - Object panel formula backend shows `SwiftMath`.
  - Source shows `Override (SwiftMath)`.
  - Diagnostics show `Fallbacks: 0` and `Last Fallback: none`.

- Verification gap for this capture set
  - The runtime toggle entry and backend state were verified in the real app.
  - During this run, scripted creation of a stable saved object-row formula sample was not reliable enough to capture final row-level legacy-vs-swiftMath rendering screenshots in the same session.
  - This is a manual validation gap in this audit artifact, not a code-level build or test failure.
