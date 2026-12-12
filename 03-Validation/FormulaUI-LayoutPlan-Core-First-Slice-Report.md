# FormulaUI LayoutPlan Core First Slice

## Problem

Validate a non-platform Formula-to-geometry core in the existing FormulaUI Package. This slice uses the real immutable Formula model and deterministic fixed metrics; it does not render or claim visual correctness.

## Change

- Added `LayoutPlan.swift` with `FormulaLayoutMetrics`, `FixedLayoutMetrics`, `LayoutRequest` / `LayoutBasis`, plan-local geometry values, immutable `LayoutPlan`, `FormulaLayoutEngine`, and transient `LayoutNavigationState`.
- Layout covers the current Formula node cases: sequence, symbol, operation, raw number, fraction, square root, group, superscript, subscript, slot, and incomplete. Matrix/Cases/opaque extensions cannot be represented by the current Formula enum and are not laid out.
- Formula positions are validated through `Formula.position(at:)`; stop order is consumed once through Formula's current `logicalPositions()` traversal; vertical candidates come from `Formula.verticalTarget`. FormulaUI does not reconstruct Formula tree order.
- Hit testing accepts plan-local points, chooses the deepest/smallest containing structure region and then the nearest descendant stop. Without a region it uses nearest visual line, horizontal stop distance, and edge clamping; ties follow the plan's Formula order.
- Selection fragments, hit regions, caret stops, and vertical targets all use geometry stored in the same plan. A stale Formula or changed metrics revision, font/size identity, width, direction, or policy revision rejects geometry queries.
- Added an accepted Formula → plan hit → AuthoringSession proposal → fake host `Formula.apply` / accept → stale old plan → re-layout → accepted caret integration test.

## Validation

- `swift test --package-path 02-Packages/FormulaUI` — passed: 26 Swift Testing tests across authoring resolver and LayoutPlan suites.
- Layout tests: 10. Authoring Resolver tests retained: 16.
- `python3 03-Validation/scripts/validate_design_set.py` — passed: 25 package designs, 66 allowed dependency edges, and 757 valid local links.
- Package boundary remains `FormulaUI → Formula`; LayoutPlan source imports only Formula and Foundation-free Swift types. No Document, MathSemantics, Canvas, ProductUI, CoreText, UIKit, AppKit, or drawing API was added.
- The test suite verifies `x+123`, nested fraction/root/group, empty root slot, superscript/subscript, incomplete notation, number interior hit positions, numerator/denominator regions, script/base region routing, horizontal edge and equal-distance logical-order fallback, preferred-x retention/reset, partial-number and cross-branch selection geometry, stale Formula/metrics/width/direction/policy, and the host-accept integration slice.

## Actual LayoutPlan surface

Public types are `LayoutWritingDirection`, `LayoutGlyphRole`, `FormulaLayoutMetrics`, `FixedLayoutMetrics`, `LayoutRequest`, `LayoutBasis`, `LayoutPoint`, `LayoutSize`, `LayoutRect`, `LayoutFragmentKind`, `LayoutFragment`, `LayoutCaretStop`, `LayoutStructureKind`, `LayoutStructureRegion`, `LayoutDiagnostic`, `LayoutPlanError`, `LayoutPlan`, `FormulaLayoutEngine`, and `LayoutNavigationState`.

The plan retains a FormulaBasis and geometry/source positions, not a Formula value or writable candidate. FormulaUI's accepted Formula continues to be the only Formula snapshot held by the authoring session.

## Results

- Canonical stops include root and nested sequence gaps, every raw-number Unicode-scalar interior offset, empty branch/slot gaps, and all supported structural branches. Number edge positions are the canonical sequence gaps emitted by Formula; no duplicate edge stop is introduced.
- Region-first hit testing stayed within numerator/denominator and base/script branches in fixed geometry fixtures. Number interiors returned distinct legal offsets.
- Partial-number selection, numerator-to-denominator selection, and outer-sequence-to-nested-structure selection returned fragments from the plan's source-tagged geometry.
- Vertical movement used only Formula-provided structural candidates. Preferred x persisted across repeated vertical moves and cleared on horizontal movement; tap, selection, and basis reset hooks are also exposed.
- Old plans rejected current-geometry queries after FormulaBasis, metrics revision, width, direction, or policy changes. Re-layout produced a plan resolving the host-accepted caret.
- The later confirmed O(n²) stop enumeration and no-region hit-test fallback have been fixed. Release after-measurements show wide 10k Plan total at 19.117 ms (before: 10,395.957 ms), stop enumeration at 0.739 ms (before: 10,377.709 ms), and 10k-stop fallback at 0.250 μs median / p95. See [Formula / Layout Performance Characterization](Formula-Layout-Performance-Characterization.md) for paired wide/deep/mixed data. Formula's current enum has no Matrix/Cases or opaque extension case, so those remain explicitly outside support.

## Remaining risks and UNVERIFIED

- **`LAYOUT_READY_FOR_REAL_METRICS_PROBE`: reached for a constrained, single-line probe.** The only executed metrics provider remains fixed and synthetic; this status does not claim visual correctness or platform readiness.
- This implementation is single-line and does not wrap. Available width participates in LayoutBasis and emits an overflow diagnostic; it does not perform line breaking.
- Right-to-left direction participates in LayoutBasis but currently emits a logical-flow diagnostic and keeps logical LTR placement. Bidi and visual order remain unverified.
- Real glyph shaping, font fallback, ligatures, Unicode grapheme-to-scalar geometry, ink/caret alignment, multi-line selection, touch tolerance, and viewport transforms remain unverified.
- Layout metrics implementations must increment their revision whenever returned geometry changes. This contract is documented but cannot be enforced by the protocol.
- Long-formula cost has been measured for synthetic fixed metrics; allocation profile remains unmeasured. No product caching or incremental layout was added. Recursive place/measure now accounts for the largest wide/deep stage (wide 10k: 10.508 ms place; deep100: 5.538 ms place, 34,353 recursive measure node visits). It remains `MEASURED_OPTIMIZATION`; no measured-tree production implementation was added.
- Stop traversal and no-region fallback no longer show O(n²) behavior in the measured fixtures. Multi-line nearest-line scaling and performance under real metrics remain unverified.
- The current Formula package lacks Matrix, Cases, and opaque nodes; this work does not invent placeholders or alter that package.

## Architecture impact

- Formula remains the sole owner of notation structure, valid FormulaPosition, tree order, and structural vertical candidates.
- FormulaUI owns immutable layout geometry and transient preferred x, and stores no second writable Formula.
- No Package boundary, Formula tree, DRAFT architecture contract, or platform dependency was changed. Formula and FormulaUI DRAFTs record the current traversal and performance evidence.

## Follow-up

Use a minimal real-metrics adapter on the same one-line fixtures first. Verify glyph advances, ascender/descender, fraction/root/script placement, and caret/hit agreement before adding line wrapping, bidi, rendering, caching, or platform UI.
