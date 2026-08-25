# Runtime Build Identity Injection Report

## Result

A Debug-only runtime identity page now distinguishes a binary containing the current Formula renderer integration source from an older installation.

## Files modified

- `eMathica/eMathica/App/Debug/RuntimeBuildIdentity.swift` — new `#if DEBUG` identity model and sheet.
- `eMathica/eMathica/App/AppRootView.swift` — adds **Runtime Build Identity** to the existing home-screen **Developer** menu and presents the sheet.
- `eMathica/eMathicaTests/RuntimeBuildIdentityTests.swift` — locks the current marker and X+9C-2.2 pipeline label.

No FormulaDisplay, renderer, box, layout, metrics, parser, MathInput, or CAS code changed.

## Identity displayed

The sheet shows:

```text
eMathica Debug Runtime

Build: X9C2_3_RUNTIME_IDENTITY_20260820
Bundle Version: <CFBundleShortVersionString> (<CFBundleVersion>)

Formula Pipeline:
EditableMathRenderer Integration
X+9C-2.2 Runtime Route Verification
```

The entire implementation, menu item, and sheet are wrapped in `#if DEBUG`; Release builds do not contain the marker or UI.

## Verification method

1. Build and install a Debug app from this source tree.
2. From the home screen, open **Developer → Runtime Build Identity**.
3. Confirm the source marker `X9C2_3_RUNTIME_IDENTITY_20260820` and the X+9C-2.2 pipeline label.
4. Open **Developer → Formula Renderer → EditableMathRenderer (XITS Math)** and use the existing route overlay/trace for formula-path verification.

An older binary cannot show this new identity page and marker. The marker proves the running Debug binary includes this source revision's X+9C-2.2 integration verification code; the Bundle Version/Build Number provides the installed app metadata alongside it.

## Build result

- `xcrun swiftc -D DEBUG -typecheck eMathica/eMathica/App/Debug/RuntimeBuildIdentity.swift`: **passed**.
- `xcrun swiftc -typecheck eMathica/eMathica/App/Debug/RuntimeBuildIdentity.swift`: **passed** with the DEBUG-only implementation excluded.
- `xcrun swiftc -parse eMathica/eMathicaTests/RuntimeBuildIdentityTests.swift`: **passed**.
- Full Debug simulator target build was attempted with `xcodebuild -target eMathica -configuration Debug -sdk iphonesimulator -arch arm64 -jobs 1 CODE_SIGNING_ALLOWED=NO build`: **blocked** before compiling the app target by the existing package failure `EMathicaPlaneRenderCore: unable to resolve module dependency: 'EMathicaMathCore'`.

Therefore full **Build Success is not established in this environment**. The blocker is outside the Runtime Build Identity and Formula renderer scopes. Once the existing package integration issue is resolved, the above menu flow is the runtime acceptance check.
