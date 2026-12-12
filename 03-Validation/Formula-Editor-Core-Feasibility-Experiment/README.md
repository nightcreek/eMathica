# Formula Editor Core Feasibility Experiment

This directory contains five standalone Swift source probes. They are local feasibility experiments, not a SwiftPM package, product source, public API, formal codecs, or a complete math editor.

Run it from the repository root with the installed Swift toolchain:

```sh
swiftc -module-cache-path /tmp/formula-editor-swift-module-cache -O \
  03-Validation/Formula-Editor-Core-Feasibility-Experiment/main.swift \
  -o /tmp/formula-editor-core-probe
/tmp/formula-editor-core-probe
```

Run the three-format exchange comparison separately:

```sh
swiftc -module-cache-path /tmp/formula-editor-swift-module-cache -O \
  03-Validation/Formula-Editor-Core-Feasibility-Experiment/exchange_probe.swift \
  -o /tmp/formula-exchange-probe
/tmp/formula-exchange-probe
```

Run the structural editing comparison separately:

```sh
swiftc -module-cache-path /tmp/formula-editor-swift-module-cache -O \
  03-Validation/Formula-Editor-Core-Feasibility-Experiment/structural_edit_probe.swift \
  -o /tmp/formula-structural-edit-probe
/tmp/formula-structural-edit-probe
```

Run the host transaction state probe separately:

```sh
swiftc -module-cache-path /tmp/formula-editor-swift-module-cache -O \
  03-Validation/Formula-Editor-Core-Feasibility-Experiment/host_transaction_probe.swift \
  -o /tmp/formula-host-transaction-probe
/tmp/formula-host-transaction-probe
```

Run the cursor navigation and hit-test geometry probe separately:

```sh
swiftc -module-cache-path /tmp/formula-editor-swift-module-cache -O \
  03-Validation/Formula-Editor-Core-Feasibility-Experiment/navigation_hit_test_probe.swift \
  -o /tmp/formula-navigation-hit-test-probe
/tmp/formula-navigation-hit-test-probe
```

`main.swift` checks a small nested Formula tree, numeric-leaf insertion and position mapping, nested slot filling, same-sequence selection replacement, stale-position rejection, content snapshot undo, a versioned tagged JSON round trip with an opaque extension, and a tiny LaTeX-like parser/serializer. `exchange_probe.swift` compares three complete parsers for its declared fixture grammar: standard LaTeX syntax plus eMathica extensions, explicit eMathica LaTeX-like commands, and tagged JSON; it checks five shared Formula fixtures, one narrow v0 migration, unknown-version rejection, structural/semantic-sidecar round trips, byte counts, and encode/decode timing. `structural_edit_probe.swift` compares the earlier path/Point/zipper lookup candidates and now also probes deterministic tree-order selection, recursive cross-branch deletion/replacement, slot and parent contraction rules, numeric-leaf ranges, and edit-produced path/gap/offset mapping. It checks every caret stop on representative fixtures, plus stale/invalid rejection and warmed lookup timings. `host_transaction_probe.swift` isolates a fake host and FormulaUI session, with proposal identity/basis checks, one in-flight proposal, coalesced queued text and backpressure, accept/reject/stale/late/closed/object-switched replies, external replacement, accepted-only undo grouping, selection-only movement, and IME update/commit/cancel. Its Formula is a plain `String` stand-in and its events are single-threaded; it does not validate the real Formula API, Document history, or platform IME behavior. `navigation_hit_test_probe.swift` compares structural, nearest-geometry, preferred-x and hybrid vertical movement, walks a typed-path fixture left/right, hit-tests hand-authored plan geometry, verifies deterministic ties and transform inversion, and rejects stale Formula/layout bases. Geometry is synthetic, not measured from a font or device. These bounded probes do not imply full TeX support, arbitrary node-schema correctness, product performance, or platform rendering/input correctness.

See [Formula-Editor-Core-Feasibility.md](../Formula-Editor-Core-Feasibility.md) for results, limitations, and the decision analysis.
