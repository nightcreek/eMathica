# Formula Authoring Resolution Probe

Status: **Probe complete; supporting validation evidence, not a frozen product policy or API.** The test-only state machine used the real `Formula` package. No Formula, FormulaUI, MathSemantics, or DRAFT files were changed.

## Scope and method

The isolated package in [`Formula-Authoring-Resolution-Probe`](Formula-Authoring-Resolution-Probe/README.md) models `AuthoringSession`, `ActiveRun`, `ShortcutResolver`, and a fake host. The session holds only the accepted Formula snapshot, canonical caret/selection, source `FormulaBasis`, raw graphemes and resolver state, composition preview, and pending proposal identity. It never stores a writable Formula candidate. The fake host alone applies `FormulaEdit` and temporarily retains its proposal result for acceptance/rejection.

The test-only model is in [AuthoringProbe.swift](Formula-Authoring-Resolution-Probe/Tests/FormulaAuthoringResolutionProbeTests/AuthoringProbe.swift), and the 12 scenario tests are in [AuthoringProbeTests.swift](Formula-Authoring-Resolution-Probe/Tests/FormulaAuthoringResolutionProbeTests/AuthoringProbeTests.swift).

The probe imports `Formula` only. It does not import or call `MathSemantics`, FormulaUI, Document, or platform input APIs. Formula nodes, positions, edits, mapping, and stale validation all come from the real package.

## Verified outcomes

### Delayed confirmation and immediate upgrade

| Sequence/model | Proposals | Accepted basis changes | Mappings | Undo transaction count | Result |
|---|---:|---:|---:|---:|---|
| Delayed: `s → si → sin → h` | 1 | 1 | 1 | 1 | One accepted `.operation("sinh")` |
| Delayed: `sin` + boundary | 1 | 1 | 1 | 1 | One accepted `.operation("sin")` |
| Immediate + upgrade: accept `sin`, then replace with `sinh` | 2 | 2 | 2 | 2 | Two independently accepted edits |

Before sealing, `sin` remains only as `ActiveRun.rawGraphemes` and resolver state. The accepted Formula stays empty, and no proposal exists. An incompatible `x` resolves shortcut-priority input as `sin` plus `x` in one proposal. Backspace while `sin` is pending leaves transient `si`; sealing then inserts ordinary `s` and `i` in one edit. `sinh` reaches one proposal; an explicit boundary after acceptance adds none.

The immediate-upgrade comparison is intentionally small. If its second proposal is rejected, accepted `sin` remains. Backspace deletes that accepted operator token; it does not reconstruct the original `si` spelling. Restoring source spelling would need a larger rollback/history contract, which this probe did not implement.

### Identifier and shortcut priority

The two simulated policies deliberately produce different results; this is a policy comparison, not a recommendation to freeze either behavior.

| Input at boundary | Shortcut-priority simulation | Identifier-priority / explicit-boundary simulation |
|---|---|---|
| `abc` | symbols `a`, `b`, `c` | one symbol `abc` |
| `sinx` | operator `sin` + symbol `x` | one symbol `sinx` |
| `sine` | operator `sin` + symbol `e` | one symbol `sine` |

These examples remain **`POLICY_GAP`**. The probe has no identifier grammar, declaration scope, or product decision about implicit multiplication, reserved words, separators, or whether shortcuts can occur inside identifiers.

### Symbols, structures, numbers, and relations

- `pi` resolves to the notation symbol `π`; explicit `π` inserts that typed symbol directly and creates no character run.
- `sqrt` resolves to a square-root node containing an explicit empty radicand slot. After acceptance, the probe places the caret at the validated slot position; typing `x` creates a new run and fills the root's slot. The first character is retained. Explicit root-key input takes a separate direct command path.
- `1 → 12 → 123` stays in one number run. Sealing produces one raw `.number("123")`, one proposal, and one accepted mapping.
- Typing `4` at an existing number's interior position changes `123` to `1423` through `Formula.apply`. Typing at its sequence edge yields adjacent `.number("123"), .number("4")`; moving the caret and typing again also starts a separate number node. Existing adjacent number nodes are not scanned or merged.
- `<` stays pending as a prefix of `<=`; `=` resolves one `.operation("≤")` proposal. Backspace on pending `<` cancels the run without Formula content. A subsequent `x` is a separate ordinary input run.

### Host, basis, and lifecycle

The lifecycle matrix covered ordinary letters, number, named operator, constant shortcut prefix, structural shortcut prefix, and relation prefix against caret movement, selection change, structural command, tap, explicit boundary, host accept, host reject, external Formula replacement, and session/object switch.

- Gesture and structural boundaries seal the current run before applying the next action. External Formula replacement clears the old run and binds the session to the new basis.
- A sealed edit creates one host proposal. The session stores its identity, not the resulting Formula. A second edit while the proposal is in flight is rejected as backpressure in this minimal model.
- Accept installs the host Formula, Formula-produced caret, and source basis. Reject leaves accepted content unchanged and clears the run; no partial shortcut remains.
- A sealed edit intent submitted after external replacement is rejected by Formula as stale. A reply from the prior object/session is ignored after switching.
- External replacement while a proposal is pending clears the session's pending identity; the fake host subsequently classifies the old result as stale, and the session ignores it without replacing the external Formula.
- Probe “Undo transaction count” is a measurement rule of one transaction per accepted, content-changing proposal. It does not model a real Document history or test product grouping policy.

### IME and paste

Composition updates for `s → si → sin` do not create an active shortcut run or host proposal. Cancel leaves Formula unchanged. The abstract commit `sinh` resolves once and produces one host proposal. This verifies only the probe's single-threaded, homogeneous-text event model; it is not platform IME validation.

Paste uses a separate probe-only policy: whitespace-delimited text tokens become literal symbol nodes. Pasting `pi sqrt` therefore creates one proposal containing symbols `pi` and `sqrt`, without replaying keystrokes or running shortcut resolution. This policy is not a product paste contract.

## Verified, unverified, and classified findings

### Verified

- A delayed ambiguous prefix can remain transient without a second writable Formula or host proposal.
- `sin → sinh` requires one accepted Formula edit under delayed confirmation; the minimal immediate-upgrade comparison uses two.
- Sealed runs use current-basis `FormulaEdit` values; host acceptance is the point at which the session installs the new Formula.
- Reject, stale basis, external replacement, and object/session switch do not leave a partial shortcut in the current session.
- Formula's present public API can construct and edit the tested notation nodes, preserve a raw number lexeme, validate canonical positions, and return a single edit mapping.
- FormulaUI DRAFT's transient-input, accepted-snapshot, and host-proposal boundaries are compatible with this model; this probe does not require a DRAFT change.

### `FORMULA_API_FRICTION` / `UNVERIFIED`

For `sqrt`, `FormulaEditResult.caret` is the position after the inserted root node, not inside its radicand slot. The probe used the new Formula's public `position(at:)` with the known slot path to place the caret before the next character. This proves the destination is addressable; it does not prove that a future FormulaUI implementation can derive the right post-command caret for every selection replacement/template, nor that this insertion-caret policy is settled. No Formula API change is proposed here.

### `POLICY_GAP`

- Whether unknown alphabetic runs such as `abc`, `sinx`, and `sine` are identifiers, symbol sequences, or shortcut-plus-tail.
- The user-visible boundary policy for standalone ambiguous `sin` (explicit delimiter, command, or a possible later timeout); this probe uses explicit sealing and no timer.
- Shortcut vocabulary precedence and behavior when users want to suppress or undo a recognized token after acceptance.
- Paste profile, whitespace preservation, and whether a specific import format may recognize `pi`/`sqrt`.
- Number grammar, decimal/sign runs, and locale behavior remain outside this probe; adjacent historical number nodes remain unmerged as required.

### `UNSUPPORTED_AS_DESIGNED` / not validated here

No real UI, LayoutPlan, text shaping, keyboard adapter, timer, platform IME, paste parser, Document transaction/history, or semantic interpretation was exercised. Composition commit was tested only for `sinh`; mixed-script and replacement ranges are not covered. No latency or performance benchmark was run. The resolver uses a tiny in-memory finite vocabulary, so this probe does not establish production dictionary performance.

No `MODEL_BUG` or `LIFECYCLE_BUG` was observed in the covered scenarios. The structural post-insert caret routing item above remains API/contract friction rather than a Formula defect.

## Decision

1. **Recommended probe model:** one transient active run bound to its start position and source basis; exact/prefix candidate state; one sealed `FormulaEdit`; host-only candidate application; install only the host-accepted Formula and mapping. Clear or seal the run at every gesture, structure, basis, and lifecycle boundary.
2. **Delayed confirmation:** supported by the probe and simpler than immediate token upgrade for the `sin`/`sinh` collision. It yields one proposal, basis change, mapping, and modeled Undo transaction for `sinh`.
3. **Transient preview:** raw run text is presentation input only; it does not change accepted Formula, basis, or host history before sealing and acceptance.
4. **Number run:** fits the same run/seal/host path while retaining a number-specific resolver category and raw lexeme. It does not trigger a historical scan or merge.
5. **Formula API:** sufficient for this constrained resolver probe and a first implementation of typed notation proposals. FormulaUI must still choose the post-structure caret using a validated Formula position. No Formula API or FormulaUI DRAFT change is required by these results.
6. **Readiness:** sufficient to begin a narrow, policy-parameterized Authoring Resolver implementation inside the existing FormulaUI boundary. It is **not sufficient to freeze the product's default identifier/shortcut behavior** or to claim cross-platform input readiness. Keep the `abc` / `sinx` / `sine`, timeout, paste, and accepted-token undo policies open.

## Reproduction

From the probe directory, run `swift test`. The recorded execution used Swift 6.2 / Swift Testing on macOS arm64e and passed **12 tests**. The exact restricted-environment command and cache note are in the probe [README](Formula-Authoring-Resolution-Probe/README.md). Formula was compiled as a local package dependency; the separate Formula package test suite was not rerun as part of this probe.
