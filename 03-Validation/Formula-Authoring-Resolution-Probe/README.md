# Formula Authoring Resolution Probe

An isolated Swift Testing probe for transient authoring runs, shortcut resolution, and host proposal boundaries. The only package dependency is the real local `02-Packages/Formula` package. The probe model lives entirely in this test target; it does not add a production target or change Formula, FormulaUI, MathSemantics, or any DRAFT.

Run from this directory:

```sh
swift test
```

In the restricted Codex execution used for the recorded run, SwiftPM's default user cache was read-only. The successful command used a writable temporary module cache:

```sh
mkdir -p /private/tmp/emathica-authoring-probe-module-cache
SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/emathica-authoring-probe-module-cache swift test --disable-sandbox
```

See [the probe report](../Formula-Authoring-Resolution-Probe-Report.md) for scope, observed results, evidence limits, and policy gaps.
