# EditableMathRenderer iOS 27 Verification Report

## Verdict

**NO — not confirmed.** The booted iOS 27 Simulator did not run an app binary built from the current source during this verification. This is a deployment-verification gap, not evidence that the editable route is absent from source.

## Simulator

| Item | Value |
| --- | --- |
| Device | iPad Pro 11-inch (M5) |
| UDID | `673CDBD0-59DA-4A39-94EC-C718883D6C01` |
| State | Booted |
| Runtime | iOS 27.0 (24A5355p), arm64 |

## Build evidence

The installed Xcode exposes only iOS / iOS Simulator SDK 26.5. It does not recognize the installed iOS 27.0 runtime as an eligible build destination.

The primary command was:

```sh
xcodebuild -project eMathica/eMathica.xcodeproj -scheme eMathica \
  -destination 'platform=iOS Simulator,id=673CDBD0-59DA-4A39-94EC-C718883D6C01' \
  -derivedDataPath /private/tmp/eMathicaRouteVerifyDD \
  CODE_SIGNING_ALLOWED=NO build
```

Result: failed before compilation with `Unable to find a destination matching` the iOS 27 Simulator. The generic iOS Simulator destination failed for the same SDK/runtime mismatch.

As a compatibility-only fallback, a direct arm64 simulator target build was attempted, including `-jobs 1`. It entered current-source compilation but failed in local package module resolution:

```text
EMathicaPlaneRenderCore: unable to resolve module dependency: 'EMathicaMathCore'
EMathicaGeometryCore: unable to resolve module dependency: 'EMathicaMathCore'
```

No `.app` was produced.

## Deployment and runtime route evidence

Because no current-source `.app` existed, no install or launch of a fresh Debug build was possible. Consequently, there is no fresh-app Console trace for either:

```text
[FormulaRendererRoute] renderer=EditableMathRenderer mode=editableMathRenderer
[FormulaRendererRoute] renderer=FormulaTypesettingRenderer mode=legacyTypesetting
```

The Simulator did contain an existing eMathica installation, but its provenance could not be tied to this source revision; it was deliberately excluded as evidence.

The preceding source-level verification remains separate evidence: its focused test executed both routing branches and emitted both traces. It does not replace this required build/deploy/runtime proof.

## Visual verification

Not performed for a current-source binary. Therefore there is no valid screenshot or observation for the XITS Math overlay, raw LaTeX fallback, or mirrored glyphs in this phase.

## Files changed

Only this report was added. No product source, renderer, layout, metrics, parser, or test code was modified.

## Next step

Use an Xcode version whose iOS Simulator SDK recognizes iOS 27.0, or install a simulator runtime matching Xcode's iOS Simulator SDK 26.5. Then rebuild, install the produced `.app`, open **Developer → Formula Renderer → EditableMathRenderer (XITS Math)**, enter `x+y`, and capture the overlay plus the `FormulaRendererRoute` Console trace. If the direct target build is still needed, resolve the separate local-package `EMathicaMathCore` build integration failure first; it is outside Formula rendering.
