# NotebookUI Formula Consumer First Slice

Date: 2026-10-10  
Result: **`NOTEBOOK_FORMULA_CONSUMER_FIRST_SLICE_READY`** for the formula-block consumer contract. This is package/test-harness evidence, not a product View or device-input claim.

## Target path and ownership

```text
NotebookUI production target ──> Notebook ──> DocumentModel
             │                    │
             └──> FormulaUI ──> Formula ──> MathSemantics

NotebookUITests host harness ──> DocumentRuntime.DocumentHistory
```

The production `NotebookUI` target depends only on `Notebook` and `FormulaUI`. `Notebook` depends on `DocumentModel` and `Formula`. The test-only host imports `DocumentRuntime` to exercise the actual committed-history owner; neither the `Notebook` target nor the `NotebookUI` production target imports `DocumentRuntime`.

`FormulaBlock` owns its `NotebookBlockID` and accepted Formula notation value. `NotebookContent` returns an immutable candidate when replacing a Formula and checks block identity, source `FormulaBasis`, target basis, mapping, and caret validity. The host commits the complete new `NotebookContent` through `DocumentHistory`; only after commit does it send the confirmed `FormulaEditResult` to FormulaUI. FormulaUI keeps its accepted snapshot and transient authoring state for the active session, but does not write Notebook/Document or own content history. LayoutPlan is rebuilt on demand and is never stored in Notebook content. MathSemantics Expr/Condition results are derived values only.

The test-only host is deliberate: this slice supplies a concrete host acceptance path without introducing a DocumentRuntime dependency into NotebookUI or pretending to implement the full app transaction coordinator. `DocumentHistory` is real production code, but is a small in-memory immutable-value history, not the final Document transaction/history architecture.

## Verified flows

| Area | Evidence |
|---|---|
| Proposal and acceptance | Ordinary symbol, number interior, and typed π/fraction/sine/cosine/comparison/allOf/isDefined actions go through FormulaUI proposal, `Formula.apply`, Notebook candidate validation, Document commit, then FormulaUI accepted snapshot. Typed placement occurs only after acceptance. |
| Mapping and relayout | The accepted edit result carries source/target FormulaBasis and position mapping. A tracked surviving position maps to the new basis. The prior LayoutPlan rejects hit-test after the Formula changes; a new plan resolves only positions accepted by the new Formula. |
| Reject and stale | Explicit host rejection leaves Notebook Formula, Document revision/history, and confirmed FormulaUI snapshot unchanged. A late accept after rejection is ignored. Stale Formula basis installs the latest confirmed Formula without committing the proposal. |
| Session/object lifecycle | Switching blocks, deleting a block, closing/reopening the same block, and delivering an old reply cannot edit the active object or resurrect the old editor. An old LayoutPlan also fails against a replacement Formula basis. |
| Incomplete author content | Empty fraction branch, empty sine argument, raw incomplete number `1.`, and empty comparison side remain in Notebook content, reopen as Formula values, and produce incomplete interpretation diagnostics rather than false semantic success. |
| Undo ownership | `DocumentHistory` owns the `F0 → F1 → F2 → undo F1 → redo F2` content history. Caret/selection changes, tap boundary, hit-test, and navigation do not advance the Document revision or create history. |
| Diagnostic source mapping | An unresolved-symbol Formula interpretation diagnostic retains a Formula structural selection; that range resolves through LayoutPlan selection geometry. No Expr traversal, string offset, or pixel coordinate is written into Notebook. |
| Read-only | The same block can build a LayoutPlan in read-only mode. It has no FormulaUI authoring session and explicit authoring input produces no proposal. |

## Implementation evidence

- [Notebook formula block and immutable content](../02-Packages/Notebook/Sources/Notebook/NotebookContent.swift)
- [NotebookUI block-scoped Formula session](../02-Packages/NotebookUI/Sources/NotebookUI/NotebookFormulaSession.swift)
- [Document snapshot model](../02-Packages/Document/Sources/DocumentModel/DocumentSnapshot.swift)
- [Document committed history](../02-Packages/Document/Sources/DocumentRuntime/DocumentHistory.swift)
- [End-to-end consumer tests and test-only host](../02-Packages/NotebookUI/Tests/NotebookUITests/NotebookFormulaConsumerSliceTests.swift)
- [Actual target dependency notes](../01-Architecture/Package-and-Target-Dependencies.md)

Latest package test results:

| Package / target suites | Result |
|---|---:|
| MathSemantics | 17 passed |
| Formula | 59 passed |
| FormulaUI core | 37 passed |
| FormulaUIApple | 8 passed |
| Notebook | 3 passed |
| NotebookUI | 14 passed |
| Document | 3 passed |

All commands ran locally on macOS with `swift test --package-path` against the listed package. The FormulaUI package command ran both core and Apple test suites.

## Limits and architecture status

No Formula, MathSemantics, or FormulaUI canonical model was expanded. The only FormulaUI authoring addition is an explicit fraction-template key command using the already-supported Formula fraction node and numerator placement.

The following remain unverified: persistence codec and process-restart reopen; complete Document transactions and multi-partition atomicity; full Notebook text/embed/move/copy behavior; product View; device keyboard, touch, platform IME and accessibility; Plane/Canvas consumers; FunctionDefinitions and numerical evaluation. The implementation therefore supports one real Formula consumer slice and is evidence for the formula-source/derived-semantics ownership decision, but does not freeze that decision or its public API.
