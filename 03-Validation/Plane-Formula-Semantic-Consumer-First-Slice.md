# Plane Formula Semantic Consumer First Slice

Date: 2026-10-10  
Result: **`PLANE_FORMULA_SEMANTIC_CONSUMER_FIRST_SLICE_READY` for the bounded symbolic Expr input slice.** This is a PlaneFeature SwiftPM consumer, not a FunctionDefinitions implementation, numeric evaluator, curve plotter, or product View.

## Audited package reality and selected value

At the start of this slice, `PlaneFeature`, `FunctionDefinitions`, `Geometry`, and `NumericalComputation` had design documents but no `Package.swift`, source, or tests. FunctionDefinitions remains the designed owner of full function signatures, parameter ranges, common/per-component Conditions, and fixed evaluation descriptions. There was no existing formal Plane/function-definition value or Condition field to consume.

The narrow existing formal semantic value was therefore `MathSemantics.Expr` itself. PlaneFeature stores that value directly through the existing `DocumentHistory<Expr>` runtime; it introduces no Plane-specific Expr DTO and does not claim that Expr alone is a complete function definition. The slice exercises one scoped symbolic expression input slot. It does not add parameter signatures, ranges, output shapes, external bindings, or numerical acceptance.

## Package path and authority

```text
PlaneFeature → FormulaUI → Formula → MathSemantics
      │            │
      └────────────┴→ DocumentModel / DocumentRuntime
```

- **Committed domain value:** the latest accepted `MathSemantics.Expr` in `DocumentHistory<Expr>`.
- **Formula role:** the one FormulaUI host-confirmed editing projection for the active session. The initial projection must interpret under the supplied scope to the committed Expr. There is no Expr-to-Formula reverse conversion.
- **Scope:** an explicit immutable `SymbolScope`; the host captures its `ScopeBasis` with each pending FormulaUI proposal.
- **Proposal identity and mapping:** the host records FormulaUI proposal/session/object identity, source `FormulaBasis`, captured `ScopeBasis`, and `DocumentRevision`. Each accepted editing proposal returns the original `FormulaPositionMapping`; the host does not compose mappings. FormulaUI itself remains unaware of Plane/domain revisions.
- **Editing incomplete notation:** a structurally valid Formula edit may be confirmed as the current editing projection while its semantic candidate is rejected. The committed Expr and domain revision remain unchanged, so a user can continue completing `x +` or an empty `sin( )`. This is a FormulaUI projection acceptance, not a semantic domain commit.
- **Successful semantic commit:** only a current Formula interpretation that passes `SymbolScope.validate` is committed to `DocumentHistory<Expr>`. The resulting projection basis and semantic value are then aligned.
- **External update:** the host must receive both the new Expr and an explicit matching Formula projection. It installs them together and invalidates an in-flight old proposal. It never guesses a Formula from Expr.

This separate projection acceptance is necessary for an incomplete candidate to remain editable without making Formula a second semantic authority. It is a host policy; Formula and FormulaUI APIs were not changed for Plane.

## Validation layers actually exercised

1. **Formula structure:** `Formula.init` and `Formula.apply` enforce Formula notation invariants and resource budget.
2. **Interpretation:** `Formula.interpret(as: .expression, in:)` lowers typed notation directly to MathSemantics; it does not serialize or parse LaTeX.
3. **MathSemantics structural validity:** the host calls `scope.validate(_:using:)`; symbols retain declaration identity.
4. **PlaneFeature acceptance in this slice:** only a current, well-formed, scope-valid Expr is committed. There is no additional real-domain or function-definition validator yet.
5. **Numerical use:** no evaluator or sampler is called. `1 / 0` and `sqrt(-1)` remain structurally representable; their real-domain/value status is unverified and is not treated as successful evaluation.

## Verified scenarios

| Scenario | Observed result |
|---|---|
| `x`, `x + 1`, `2*x`, `a*x` | Interpreted and committed; `a` and `x` retain their own declaration identities. |
| Structural fraction, square root, power | Interpreted and committed as MathSemantics division, unary square root, and power structures. |
| `π`, typed `sin(x)`, `cos(x)` | Typed nodes lower to `.pi`, `.sine`, and `.cosine`; explicit π/sine FormulaUI actions reach the host. |
| `1 / 0`, `sqrt(-1)` | Accepted as structural Expr values; no evaluation claim. |
| Intermediate `x +`, empty sine argument | FormulaUI receives a host-confirmed editing projection; committed Expr/revision do not change; diagnostic is incomplete. |
| Unresolved or ambiguous symbol | Semantic commit is rejected with the Formula interpretation diagnostic and source range; prior Expr remains committed. No declaration is created or selected by name. |
| Typed comparison candidate `x > 0` in Expr input | Formula remains a typed Condition and can interpret in Condition context; Expr interpretation reports type mismatch, so the Expr field is unchanged. Diagnostic source range resolves through LayoutPlan selection geometry. |
| Subscript notation | Formula interpretation returns explicit unsupported. Current FormulaUI has no explicit subscript-template action, so this was verified at the Formula interpretation gate rather than through a generated FormulaUI proposal. |
| Scope change with proposal in flight | The captured `ScopeBasis` mismatch returns stale; no Expr or Formula basis advances. A previously produced interpretation/source map also rejects a changed scope. |
| External semantic replacement with proposal in flight | The host installs the new Expr/projection and clears the old pending identity; a late old reply is ignored and cannot overwrite the new object/value. |
| Object switch / session close | Old proposals are ignored after switching expression objects or closing the session. |
| Formula change after interpretation | Old interpretation reports not current; source-map lookup throws `staleBasis`. |

The integration tests use `FixedLayoutMetrics` for the source-range-to-geometry assertion. No screen coordinates or Expr-tree paths are persisted.

## Condition and domain capability gap

`FunctionDefinitions` has no executable model or validation entry point, and PlaneFeature has no formal definition field for a common or per-component `Condition`. In accordance with the boundary, this slice creates no parallel Condition DTO and does not silently discard Formula conditions. Typed comparison is rejected from the Expr slot as a kind mismatch. `allOf` and `isDefined` are not committed to a domain object.

Record: **`CONSUMER_CAPABILITY_GAP`** — full function definition/Condition acceptance awaits the formal FunctionDefinitions model and its atomic validation contract. Plane-specific real-number policy, ranges, and sampling eligibility also remain unimplemented. This gap limits the supported slice; it did not require a Formula or FormulaUI consumer-specific API.

## Notebook comparison and D02

| Concern | Notebook | Plane expression slice |
|---|---|---|
| Authoritative value | Formula notation | MathSemantics Expr |
| Formula role | Persisted author source | Host-confirmed editing projection/candidate |
| Incomplete candidate | Accepted as author content by Notebook policy | Editing projection can advance; committed Expr does not change |
| Interpretation failure | Formula remains valid author content | Semantic commit rejected; Formula source/range retained for continued editing |
| History/revision owner | Document/Notebook host | DocumentHistory holding Expr in the PlaneFeature host slice |
| FormulaUI role | Controlled editor | Same controlled editor contract; no Plane-specific FormulaUI state |

There is no cross-consumer Formula/FormulaUI API friction in the covered Expr slice. Notebook and Plane use different authority policies without giving FormulaUI a second writable Formula. The explicit projection pairing is supplied by the host because reverse semantic-to-notation conversion is not implemented.

The Notebook and Plane evidence supports an independent freeze-candidate review for the covered source/derived-value boundary. This task did not change the D02 state; see the [canonical decision status table](Architecture-Decision-Status.md). Review must still bound the supported schema and projection attachment policy, and address persistence/reopen, Condition/function-definition integration, and compatibility/change rules.

## Implementation and tests

- [PlaneFeature expression host](../02-Packages/PlaneFeature/Sources/PlaneFeature/PlaneExpressionHost.swift)
- [PlaneFeature consumer tests](../02-Packages/PlaneFeature/Tests/PlaneFeatureTests/PlaneFormulaSemanticConsumerTests.swift)
- [PlaneFeature package manifest](../02-Packages/PlaneFeature/Package.swift)
- [Notebook consumer baseline](Notebook-Formula-Consumer-First-Slice.md)

Package regression results:

| Package | Result |
|---|---:|
| MathSemantics | 17 passed |
| Formula | 59 passed |
| FormulaUI core | 37 passed |
| FormulaUIApple | 8 passed |
| Document | 3 passed |
| Notebook | 3 passed |
| NotebookUI | 14 passed |
| PlaneFeature | 10 passed |

`FunctionDefinitions` and `Geometry` were not consumed by this bounded slice and currently have no `Package.swift`; no test result is claimed for them. NumericalComputation was not used.

## Not verified

- FunctionDefinitions model, Condition fields, ranges, parameter signatures, external bindings, and evaluation description.
- Plane real-number domain policy, numerical evaluation, sampling, and curve display.
- Persistence or process-restart recovery of the Formula projection attachment.
- Product View, device input, platform IME, accessibility, Canvas/camera integration.
- A FormulaUI proposal that constructs subscript notation; the existing Formula semantic gate alone was exercised for that unsupported node.
