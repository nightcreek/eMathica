# FormulaUI Authoring Resolver First Slice

Status: **Completed for the non-visual authoring core; no layout or platform integration claim.**

## Problem

Formula had its first production consumer boundary, but FormulaUI had no SwiftPM package or authoring implementation. The slice needed to keep host-accepted Formula as the only content authority while resolving typed runs and structural shortcuts.

## Change

- Added a one-target `FormulaUI` SwiftPM package with a single product dependency on local `Formula`.
- Added `AuthoringSession`, typed input-source events, active-run resolution, typed edit proposals, host accept/reject/stale handling, lifecycle invalidation, and post-accept square-root slot placement.
- Added 16 FormulaUI package tests and marked the relevant FormulaUI DRAFT validation items `PARTIAL_PASS`.

## Architecture Impact

- **Mathematical semantics:** none; shortcuts produce Formula notation nodes only.
- **Object identity and lifecycle:** proposal identity binds session, object, sequence, and source `FormulaBasis`; host remains the only editor of candidate Formula.
- **Module boundaries:** `FormulaUI → Formula`; Formula does not import FormulaUI. No Document, MathSemantics, Canvas, ProductUI, or platform UI dependency was added.
- **Consumers and compatibility:** public API is the first implementation surface under the existing DRAFT and is not a frozen platform API.
- **Technical debt or temporary paths:** whitespace-delimited literal-symbol paste is an explicit first-slice policy. In-flight events are backpressured; boundary-triggered replay is returned to the caller rather than retained in a queue.

## Validation

- **Tests:** `swift test --package-path 02-Packages/FormulaUI` — 16 tests passed.
- **Build:** Package test build passed; `swift package describe` shows Formula as the only product dependency of the FormulaUI target.
- **Runtime or trace:** not applicable; this package has no runtime UI integration.
- **Interaction:** typed, explicit-command, boundary, selection, paste, and abstract composition events were exercised in Swift Testing. No real platform interaction was exercised.
- **Performance:** not measured; the fixed vocabulary uses direct exact/prefix scans and is intentionally small.

## Validation Evidence

### Evidence Level

- Highest level: package build and unit tests on Swift 6.4 / macOS arm64e. This does not establish device or product integration behavior.

### Verified

- Delayed `sin` resolution holds the ambiguous run; `sin → sinh` creates one proposal, and `sin` plus boundary creates one proposal.
- Both identifier policies are selectable; `abc`, `sinx`, and `sine` produce the expected divergent notation outcomes.
- `pi`, `sqrt`, `arcsin`, `<=`, number runs, explicit root/symbol keys, and shortcut Backspace are covered.
- Root placement occurs only after host acceptance and only at a Formula-validated `position(at:)`; unprovable placement falls back to Formula's edit caret.
- Rejection, stale replies, external replacement, object switch, and session invalidation do not install an unaccepted or old Formula.
- Composition update/cancel/one commit and independent paste behavior are covered.
- FormulaUI stores one accepted Formula snapshot; the pending proposal contains a `FormulaEdit`, not a candidate Formula.

### Blocked Validation

- LayoutPlan, hit testing, drawing, platform input, accessibility, and device validation were outside this task.

### Blocking Reason

- Those layers are not implemented in this first slice and were explicitly excluded.

## Remaining Risks

- `abc` / `sinx` / `sine`, timeout, accepted-token undo, full number grammar, and product paste parsing remain policy gaps.
- Mixed-script IME composition and duplicate platform commit delivery are not verified.
- No internal event queue is present; callers must honor backpressure and recompute position-bound selection against the newly accepted Formula basis.
- The no-second-writable-Formula invariant is validated by source shape and API flow, not by a formal ownership checker.

## Knowledge to Preserve

- Keep shortcut precedence supplied by the caller; do not infer a product default from this test slice.
- Keep Formula edits host-applied and install only accepted Formula snapshots.
- Keep post-accept placement transient and Formula-validated; never encode it in Formula history or notation.
