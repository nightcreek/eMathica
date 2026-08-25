# eMathica CAS P0.5-A — Semantic Entry and Numeric Evaluation Unification Plan

> Planning artifact only. This document freezes the next implementation boundary; it does not implement a CAS feature or change production code.

## 1. Executive Decision

The next implementation phase should make `Expr` the canonical semantic expression for the supported CAS and Graphing surface, and make `ExprEvaluator` the only formal numeric evaluation engine. This is a consolidation of existing capabilities, not a new symbolic feature phase.

The decision is qualified: `Expr` can represent the current Plane/Graphing semantic subset, but it is not a lossless representation of every MathInput template. Unsupported calculus templates, incomplete editor trees, and some subscript/root semantics must remain explicit diagnostics rather than being silently treated as executable expressions. `AlgebraExpression` and `AlgebraEvaluator` therefore remain temporarily as compatibility inputs, while `MathExpression` remains an application/persistence wrapper and is not promoted to semantic ownership.

Overall readiness: **Ready for P0.5-B1 contract tests; Not Ready for broad production migration**. The remaining blockers are the undefined incomplete-expression contract, direct production use of `AlgebraEvaluator`, and an existing eMathica app-test-target compilation failure unrelated to CAS.

## 2. Workspace Status and Baseline

Commands executed against both repositories:

```text
git status --short
git branch --show-current
git rev-parse HEAD
git rev-parse --abbrev-ref --symbolic-full-name @{u}
git rev-list --left-right --count @{u}...HEAD
git log -1 --oneline
git remote -v
```

| Repository | Branch | HEAD | Upstream | Ahead/behind | Working tree |
|---|---|---|---|---|---|
| `SharedLibraries` | `main` | `1c344c7ed588c2cf1592b15c7fc38856609ecc38` | `origin/main` | `0 1` | dirty: FormulaKeyboard definition/layout changes and new layout files; preserved |
| `eMathica` | `main` | `0cebc5456599ab0b5fcc342d32828a54e72a61d1` | `origin/main` | `0 1` | dirty: untracked `Documentation/cas-audit/` (including the prior audit and this plan) and untracked `Documentation/plot-sampling-audit/`; preserved |

The two HEADs were re-verified for this planning round. The reflog shows that these HEADs changed externally from the previous audit snapshot; this round did not create, commit, or push those changes. Working-tree changes listed above were preserved and not overwritten. The prior untracked audit document and the pre-existing plot-sampling audit directory were not modified by this round.

## 3. Relevant Files and Symbols

| Path | Symbol / Type | Role | Current status | CAS relevance |
|---|---|---|---|---|
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/Expr.swift` | `Expr` | Recursive semantic expression | Active | Recommended canonical semantic AST |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/Symbol.swift` | `Symbol`, `SymbolRole`, `SymbolNamespace` | Stable symbol identity and role | Active | Variable/binding identity |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/MathFunction.swift` | `MathFunction` | Built-in/custom function identity | Active | Function vocabulary; arity policy still incomplete |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CanonicalExpr.swift` | `CanonicalExpr`, `Canonicalizer` | Hashable canonical projection | Active but lossy | Useful cache/key candidate, not semantic owner |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraExpression.swift` | `AlgebraExpression`, `AlgebraEquation` | Older algebra/Plane model | Active compatibility path | Must be adapted, then demoted |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraEvaluator.swift` | `AlgebraEvaluator` | `Double?` evaluator | Active in production | Duplicate engine; migration target |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/MathExpression.swift` | `MathExpression` | Display/persistence/app analysis wrapper | Active | Keep as wrapper; do not make it semantic AST |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/EvaluationCore/ExprEvaluator.swift` | `ExprEvaluator`, `EvaluationResult` | Structured numeric evaluation | Active, used by Graphing | Recommended sole formal numeric engine |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/EvaluationCore/ConditionEvaluator.swift` | `ConditionEvaluator` | Boolean/relation evaluation | Active | Reuse as evaluator adjunct, not equation solver |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/EquationSolver.swift` | `EquationSolver` | Linear/quadratic/Newton solving | Active local capability | Expr-based, not a general solver |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SymbolicDifferentiator.swift` | `SymbolicDifferentiator` | Partial symbolic derivative | Active local capability | Expr-based, no derivative node |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/ExpressionSimplifier.swift` | `ExpressionSimplifier` | Local simplification | Active local capability | Not a formal rewrite engine |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/ExpressionNormalizer.swift` | `ExpressionNormalizer` | Expression normalization | Active local capability | Normalization support |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/PolynomialExpander.swift` | `PolynomialExpander` | Polynomial expansion | Active local capability | Expr/Algebra-related extension |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/GraphCore/GraphIntent.swift` | `GraphIntent` | Graph semantic classification | Active | Graphing boundary; uses `Expr` |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/GraphCore/GraphIntentSampler2D.swift` | `GraphIntentSampler2D` | Sampling dispatcher | Active | Uses ExprEvaluator through samplers |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/MathNodeSemanticLowering.swift` | `MathNodeSemanticLowering`, `LoweringResult` | MathInput AST to Expr bridge | Active | Semantic entry contract to freeze |
| `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorAST.swift` | `MathNode`, `EditorState` | Editable MathInput tree/state | Active | Editor model; not CAS model |
| `eMathica/eMathica/CalculatorModules/Plane/Services/PlaneExpressionService.swift` | `PlaneExpressionService` | String/LaTeX Plane entry | Active | Legacy semantic entry to migrate |
| `eMathica/eMathica/CalculatorModules/Plane/Services/PlaneSemanticIntentResolver.swift` | `PlaneSemanticIntentResolver` | Editor AST decode/lowering/classification | Active | Preferred semantic entry |
| `eMathica/eMathica/CalculatorModules/Plane/Services/PlaneLegacyExplicitSampling.swift` | legacy explicit sampling | AlgebraExpression point evaluation | Active in production | Direct duplicate evaluator path |
| `eMathica/eMathica/CoreHome/Preview/ProjectPreviewRenderer.swift` | `evaluateImplicit`, preview analysis | Stored/string preview and implicit evaluation | Active | Legacy preview path |
| `eMathica/eMathica/CalculatorModules/Plane/Services/PlaneDraftPreviewService.swift` | draft preview | Preview sampling | Active | Must preserve as compatibility boundary during migration |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Commands/WorkspaceCommand.swift` | `WorkspaceCommand` | Workspace command transport | Active | No CAS operation request yet; leave unchanged in P0.5 |
| `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/FormulaDisplayBridge.swift` | `FormulaDisplayBridge` | Semantic/display projection | Active | Display-only; CAS must not depend on it |

## 4. Current Expression Models

### 4.1 `Expr`

`Expr` is an indirect Codable/Equatable/Sendable enum. It contains integer, rational, decimal-string, real, symbol, constant, add/multiply/power/negate/divide, function, equation, relation, chained relation, piecewise, tuple, vector, matrix, assignment, function definition, and unknown nodes. It supports recursion, variables, constants, unary/binary operators, calls, relations, vectors, matrices, piecewise expressions, and extension preservation through `unknown(String)`. It does not mix cursor, selection, placeholder, or display layout.

It is not currently `Hashable`. `CanonicalExpr` supplies a separate Hashable projection, but that projection deliberately maps several nodes—including tuple/vector/matrix, assignment, function definition, and chained relation—to `unknown`. It must not be treated as a lossless semantic identity.

### 4.2 `MathNode` / `EditorState`

`MathNode` is a Hashable/Codable editor tree with `sequence`, `character`, `symbol`, `operatorSymbol`, `placeholder`, and `template`. `EditorState` adds root, cursor, and selection. Templates include fraction, roots, superscript/subscript, functions, calculus templates, matrices, cases, and graph-specific parameter templates. This model carries edit state and incomplete syntax; it is not a suitable evaluator input without lowering.

### 4.3 `AlgebraExpression`

`AlgebraExpression` is a Hashable/Codable recursive model containing `Double` numbers, string symbols, arithmetic, power, and string-named functions. Its `toSemanticExpr()` conversion is one-way and explicitly temporary. It can represent the current simple Plane algebra subset, but it collapses integer/decimal/rational distinctions into numeric values and maps unknown functions to custom function names. It is therefore an adapter input, not the canonical model.

### 4.4 `MathExpression`

`MathExpression` combines `displayText`, raw/normalized/simplified strings, LaTeX, algebra analysis, semantic graph metadata, editor AST data, and compute-expression fields. It is an application-facing persistence and analysis record. It carries neither the clean recursive semantic contract of `Expr` nor the sole display responsibility of `FormulaDisplayDocument`; it should remain a wrapper while new semantic paths derive or store `Expr` at an explicit boundary.

### 4.5 Suitability decision

All currently supported Plane graph forms—scalar arithmetic, variables, functions, relations, piecewise, parametric tuples, polar expressions, points, and conics—can be represented by `Expr` or by a documented graph-specific interpretation of `Expr`. `Expr` does not losslessly represent every editor feature: integral/sum/product/limit lowering currently produces warnings and `unknown`, nth-root becomes custom `root` (not evaluated by `ExprEvaluator`), and some subscript semantics are flattened. Those are scope/diagnostic gaps, not reasons to couple CAS to the editor tree.

The P0.5 decision is therefore: **use `Expr` as canonical for the current supported semantic subset; explicitly reject or preserve unsupported/incomplete forms; do not add editor/display state to `Expr`.** Hashing should use a lossless canonicalization strategy in a later contract; the current lossy `CanonicalExpr` is not enough for semantic caching.

## 5. Evaluator Inventory and Comparison

### 5.1 `ExprEvaluator`

Path: `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/EvaluationCore/ExprEvaluator.swift`.

Input is `Expr` plus `EvaluationEnvironment`, whose bindings are `[Symbol: Double]` with exact-symbol lookup and a name fallback. Output is `EvaluationResult.value(Double)` or `.undefined(EvaluationIssue)`. It supports integer, rational, decimal, real, `pi`, `e`, symbols, arithmetic, power, piecewise conditions, and the functions `sin`, `cos`, `tan`, `exp`, `ln`, `lg`, `log`, `logBase`, `sqrt`, `abs`, `floor`, `ceil`, `min`, `max`, `sinh`, `cosh`, and `tanh`. It does not currently support imaginary unit, `asin`, `acos`, `atan`, or arbitrary custom functions.

It is a value-type evaluator with no UI or Workspace dependency and is effectively pure for a supplied environment. Errors distinguish missing variables, division by zero, square-root/logarithm domain errors, tangent singularities, invalid powers, ambiguous/invalid log bases, unsupported expressions, and non-finite results. Trigonometric functions use Foundation radians; there is no angle-unit model. It is numerically approximate (`Double`) and does not preserve exact or unevaluated symbolic results.

### 5.2 `AlgebraEvaluator`

Path: `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraEvaluator.swift`.

Input is `AlgebraExpression` plus `[String: Double]`; output is `Double?`. It supports arithmetic, `pi`, `e`, and a smaller function set (`sin`, `cos`, `tan`, `sqrt`, `abs`, `log`, `ln`, `exp`). Failure is compressed to `nil`; no structured distinction exists for missing variables, domain errors, arity, unsupported functions, non-finite values, or overflow. It has no rational/decimal semantic preservation, no exact values, no cancellation/budget, and no formal cache/compiler.

It remains a production dependency at `eMathica/eMathica/CalculatorModules/Plane/Services/PlaneLegacyExplicitSampling.swift:80` and `eMathica/eMathica/CoreHome/Preview/ProjectPreviewRenderer.swift:875-878`. Tests also call it directly in `eMathica/eMathicaTests/eMathicaTests.swift`.

### 5.3 Decision

`ExprEvaluator` is the unique formal numeric evaluator. P0.5-B should not introduce a second general-purpose evaluator facade merely to rename an existing engine. The public semantic engine remains `ExprEvaluator`; if API stabilization later proves necessary, a thin `NumericEvaluator` wrapper may be added around it, but it must not contain a second switch or second function table. `AlgebraEvaluator` becomes a compatibility implementation only, then is retired after production call sites reach the Expr path.

This unification is numeric only. Symbolic simplification, differentiation, equation solving, condition evaluation, and future exact arithmetic must return semantic results (`Expr` or operation-specific result types), not be forced through `Double`.

## 6. Real Current Data Flows

### Path A — MathInput semantic path

```text
FormulaKeyboard intent
  -> MathInput mutation
  -> EditorState / MathNode
  -> MathNodeSemanticLowering.lower(...)
  -> Expr
  -> GraphClassifier / ExprEvaluator / local CAS operations
```

This is the preferred path. The lowering boundary is in WorkspaceKit, while the semantic model and evaluator are in MathCore. Display projection remains through `FormulaDisplayBridge` and is not part of evaluation.

### Path B — Plane string/legacy path

```text
PlaneExpressionService or stored source string
  -> AlgebraCore.analyzePlaneLatex
  -> AlgebraExpression / AlgebraAnalysisResult
  -> AlgebraEvaluator
  -> Double? / sampled geometry
```

`PlaneDraftPreviewService` and `ProjectPreviewRenderer` also consume stored algebra analysis or source strings. This path loses exact literal distinctions and compresses evaluation errors to `nil`. It is the main P0.5 migration target.

### Path C — display path

```text
Expr or CAS result
  -> formatter / FormulaDisplayBridge
  -> FormulaDisplayDocument
  -> renderer
```

The bridge is display-only. No CAS operation should parse a display document or LaTeX generated for rendering.

### Path D — Graphing path

```text
Expr
  -> GraphClassifier
  -> GraphIntent
  -> GraphIntentSampler2D
  -> explicit/parametric/polar/implicit sampler
  -> ExprEvaluator per sample/grid point
  -> sampled geometry
```

Graphing already consumes `ExprEvaluator` in its main semantic path. It also coexists with Plane legacy samplers that consume `AlgebraExpression`; this is the semantic split that must be closed without changing `GraphIntent` or sampling behavior in the first migration commit.

## 7. MathInput → Expr Contract to Freeze

The current `LoweringResult` has `expr`, `diagnostics`, `sourceMap`, and `succeeded`, but does not distinguish an incomplete editor expression from a malformed/unsupported semantic expression. P0.5-B1 must freeze this contract before production migration.

Recommended compatible contract:

```text
LoweringStatus = complete | incomplete | failed
LoweringResult {
  status: LoweringStatus
  expr: Expr?                 // non-nil for complete; optionally partial only if explicitly documented
  diagnostics: [ExprDiagnostic]
  sourceMap: ...
}
```

The existing fields should remain during the transition. Placeholders, empty fields, missing operands, and unfinished function/template arguments are `incomplete`; invalid token structure, invalid numeric literals, and unsupported semantic constructs are `failed` or `complete-with-warning` only when `Expr.unknown` is intentionally preserved. No evaluator may receive `incomplete` input. `sourceMap` must remain available for UI diagnostics.

The bridge must preserve: unary minus versus subtraction, implicit multiplication, precedence, power associativity, function argument boundaries, relations, absolute value, named constants, vectors/matrices/tuples, and parameter ranges. Parentheses/brackets are syntax, not semantic nodes, and may disappear after precedence has been resolved.

## 8. Plane Migration Plan

### P0.5-B1 — contract tests first

Add tests before changing production call sites. Test equivalence between representative MathInput lowering and direct `Expr` evaluation; record the current Algebra/Expr differences rather than hiding them. Keep the test layer package-first because the app test target currently fails to compile for unrelated existing symbols.

### P0.5-B2 — numeric owner

Keep `ExprEvaluator` as the sole evaluator owner. Add no duplicate function switch. Add contract coverage for `EvaluationEnvironment`, function names/arity, domain errors, non-finite values, and deterministic results. Do not change FormulaDisplay, FormulaKeyboard, WorkspaceCommand, or GraphIntent APIs.

### P0.5-B3 — compatibility adapter

Introduce one directional adapter, preferably a new file under `EMathicaMathCore/CASCore/Compatibility`, named conceptually `AlgebraExpressionToExprAdapter`. It should convert `AlgebraExpression` and `AlgebraEquation` to `Expr` with structured conversion diagnostics. It must not convert through LaTeX or `MathExpression` strings. Existing `toSemanticExpr()` may remain as a compatibility surface until all callers are migrated, but the adapter must become the single implementation.

### P0.5-B4 — migrate Plane execution paths

Migrate `PlaneLegacyExplicitSampling`, `ProjectPreviewRenderer.evaluateImplicit`, `PlaneDraftPreviewService`, `PlaneHitTestService`, and `PlaneObjectRendererView` to pass `Expr` to `ExprEvaluator`/Graphing samplers. Preserve the old overloads temporarily as wrappers that adapt once and delegate. Keep `PlaneExpressionService`’s parser and `MathExpression` persistence fields stable in this phase; change the execution boundary, not the document schema.

Stored documents should prefer `editorASTData → EditorState → MathNodeSemanticLowering → Expr`. If unavailable, use the existing algebra-analysis/source-string fallback, adapt the result to `Expr`, and emit an observable compatibility diagnostic. This maintains old-document behavior while making the new semantic path canonical.

### P0.5-B5 — error propagation

Replace critical legacy `Double?`/silent skip boundaries with an explicit sampling/evaluation issue mapping. Preserve the renderer’s ability to skip invalid sample points, but retain the issue category for diagnostics and tests. Do not turn errors into `Double.nan` as a substitute for a contract.

### P0.5-B6 — demote and retire legacy evaluator

After production references to `AlgebraEvaluator` are zero, mark `AlgebraExpression`/`AlgebraEvaluator` as compatibility/deprecated surfaces. Retain them only for old document decoding or migration tests until a separately approved removal phase. Do not remove them in the first migration commit.

## 9. Compatibility Strategy

| Existing asset | P0.5 treatment | Rationale |
|---|---|---|
| `Expr` | retain and promote | Most complete semantic model; already used by Graphing and local CAS operations |
| `ExprEvaluator` | retain and make sole owner | Structured errors and current Graphing adoption |
| `AlgebraExpression` | adapt, then compatibility-only | Existing Plane/parser/document surface; loses numeric distinctions |
| `AlgebraEvaluator` | retain temporarily, then retire | Two production call sites must migrate first |
| `MathExpression` | retain as wrapper/persistence | Contains UI/display/analysis metadata; not semantic AST |
| `CanonicalExpr` | retain for review/cache experiments only | Current canonicalization is lossy for several node classes |
| `MathNode` / `EditorState` | retain as editor model | Must lower; do not expose cursor/placeholder state to CAS |
| `GraphIntent` and samplers | preserve API and semantics | Existing semantic Graphing path already uses ExprEvaluator |
| `FormulaDisplayBridge` | preserve, display-only | Prevent reverse display-to-compute coupling |
| `WorkspaceCommand` | preserve in P0.5 | CAS operation commands are a later product/API decision |

## 10. Result-Type Decision

Do not make one `Double`-oriented result type carry symbolic operations. The P0.5 boundary is:

- Numeric evaluation returns approximate numeric values plus structured `EvaluationIssue` failures. The existing `EvaluationResult` is adequate for the first unification, subject to contract tests.
- Symbolic operations return `Expr` or an operation-specific result containing an expression and diagnostics.
- Exact, approximate, and unevaluated semantics are a future exact-arithmetic/symbolic contract. They must be designed before adding rational simplification, but are not a reason to retain `AlgebraEvaluator`.
- Graphing consumes approximate numeric results only and must not become responsible for exact symbolic semantics.

This means P0.5 does not claim that `1/3`, `sqrt(2)`, or `sin(pi)` are exact today. `Expr` preserves some source forms (`rational`, `constant`), but `ExprEvaluator` converts them to `Double` during numeric evaluation.

## 11. Dependency Graph and Boundary

Current relevant dependency direction:

```text
eMathica App
├── EMathicaWorkspaceKit
│   ├── EMathicaMathCore
│   ├── EMathicaMathInputKit
│   └── Document / display-related packages
├── EMathicaMathInputKit
└── EMathicaMathCore
    ├── SemanticCore / CASCore / EvaluationCore
    └── GraphCore / Sampling
```

`MathInputSemanticLowering` is in WorkspaceKit because it consumes the editor AST and produces MathCore `Expr`. This direction is acceptable for the current product boundary. `FormulaDisplayBridge` remains downstream of semantic input. No Core target should depend on SwiftUI, UIKit, FormulaDisplayDocument, or Workspace state. No independent `EMathicaCASKit` package is required for P0.5; splitting the already co-located MathCore subdomains would add package churn before the semantic contract is stable.

## 12. Contract Test Matrix

| Contract | Required assertions | Proposed test location |
|---|---|---|
| Numeric arithmetic | precedence, unary minus, power associativity, nested calls | `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/EvaluationCoreTests.swift` or new `NumericEvaluationContractTests.swift` |
| Environment | exact `Symbol` binding, name fallback, missing variable issue | same MathCore test target |
| Functions | `sqrt`, `ln`, `lg`, `logBase`, arity, unsupported functions | same MathCore test target |
| Domains | division by zero, negative root, non-positive log, tangent singularity, invalid power | same MathCore test target |
| Lowering | implicit multiplication, unary minus, precedence, relations, piecewise, vectors/matrices, source map | new WorkspaceKit `MathNodeSemanticLoweringContractTests.swift` |
| Incomplete input | placeholder, missing operand, unfinished template has explicit status and never reaches evaluator | same WorkspaceKit test target |
| Adapter | AlgebraExpression and AlgebraEquation map to equivalent Expr without string round-trip | new MathCore adapter test |
| Graph consistency | Graphing sampler and direct ExprEvaluator agree on sample points | existing `GraphCoreTests.swift` / `SamplingCoreTests.swift`, plus new contract cases |
| Plane migration | editor-AST and legacy Algebra input produce equivalent supported graph intent/sample output | `eMathica/eMathicaTests/PlaneSemanticEntryEquivalenceTests.swift` |
| Compatibility | old stored docs use fallback and remain renderable | `PlaneFunctionCASGoldenFixtureTests.swift`, preview consistency tests |
| Determinism | same Expr/environment produces same result and same classification | MathCore and Graphing tests |

The required base tests include precedence, unary minus, power associativity, division by zero, undefined variable, function arity, nested functions, exact/approximate boundary documentation, simplification idempotence, rewrite termination (when a formal rewrite engine exists), and Graphing/direct-evaluation agreement. Current package tests cover substantial happy paths, but do not establish all these unification contracts.

## 13. File-by-File P0.5-B Tasks

### B1 — tests and contract freeze

1. Add or extend MathCore evaluator contract tests around `ExprEvaluator`, `EvaluationEnvironment`, `EvaluationResult`, and `EvaluationIssue`.
2. Add WorkspaceKit lowering contract tests around `MathNodeSemanticLowering.lower`, `LoweringResult`, diagnostics, and source maps.
3. Add adapter equivalence tests for `AlgebraExpression` and `AlgebraEquation`.
4. Add app-level Plane semantic-entry equivalence tests only after the existing app test target compiles.
5. Add Graphing/direct evaluator consistency tests without changing sampler APIs.

### B2 — evaluator ownership

1. Keep the implementation in `EvaluationCore/ExprEvaluator.swift`.
2. Centralize function semantics and error mapping there; do not add a second evaluator.
3. If a stable API name is required after B1, add only a thin `NumericEvaluator` forwarding wrapper and test that it cannot diverge from `ExprEvaluator`.

### B3 — adapter

1. Add `AlgebraExpressionToExprAdapter` under MathCore CAS compatibility code.
2. Route the existing `AlgebraExpression.toSemanticExpr()` through that adapter or mark it as a forwarding compatibility API.
3. Define conversion diagnostics for unsupported custom/ambiguous forms.

### B4 — Plane execution migration

1. Update `PlaneLegacyExplicitSampling.swift` to accept semantic `Expr` at its primary execution boundary.
2. Update `ProjectPreviewRenderer.swift` implicit evaluation and preview analysis to use the adapter/Expr evaluator.
3. Update `PlaneDraftPreviewService.swift`, `PlaneHitTestService.swift`, and `PlaneObjectRendererView.swift` to use the migrated sampling boundary.
4. Preserve legacy overloads until golden fixtures pass.
5. Leave FormulaKeyboard, FormulaDisplay, WorkspaceCommand, and GraphIntent public contracts unchanged.

### B5 — error and document compatibility

1. Add explicit mapping from `EvaluationIssue` to sampling/preview diagnostics.
2. Establish the editor lowering status contract and ensure incomplete input is not evaluated.
3. Prefer `editorASTData` for stored documents; retain algebra/source fallback with diagnostics.

### B6 — retirement gate

1. Verify zero production call sites for `AlgebraEvaluator`.
2. Mark legacy APIs as compatibility/deprecated.
3. Keep old decoding and regression fixtures until a separately approved removal phase.

## 14. Commit Boundaries and Rollback

Recommended independently reversible commits:

1. `P0.5-B1: add semantic and numeric contract tests` — tests only.
2. `P0.5-B2/B3: centralize numeric ownership and add Algebra-to-Expr adapter` — no behavior change outside adapter contracts.
3. `P0.5-B4: migrate one Plane execution path` — start with explicit sampling, then preview/implicit paths.
4. `P0.5-B5: preserve structured evaluation and sampling diagnostics`.
5. `P0.5-B6: deprecate legacy evaluator after production references reach zero`.

Rollback is by reverting the latest migration commit while retaining the adapter and old overloads. Stored documents require no schema migration in P0.5. A migration must not delete `AlgebraExpression` or rewrite existing `MathExpression` records until compatibility fixtures pass.

## 15. Problems and Risks

### P0 — architecture blockers

- **Duplicate production semantic/evaluation path.** Evidence: `PlaneLegacyExplicitSampling.swift:80` and `ProjectPreviewRenderer.swift:875-878` call `AlgebraEvaluator`, while Graphing samplers use `ExprEvaluator`. Impact: the same user expression can have different function support and error behavior. Trigger: Plane preview, hit-test, implicit preview, or legacy stored documents. Handle in B3/B4.
- **Incomplete editor input is not a first-class state.** Evidence: `LoweringResult` exposes `expr`/`succeeded`, and placeholder/missing-field paths commonly return no executable expression. Impact: UI and execution cannot reliably distinguish “not finished” from “invalid/unsupported.” Trigger: placeholder or partially typed function/template. Freeze in B1; implement in B5.

### P1 — first-stage requirements

- **Failure compression in legacy evaluation.** Evidence: `AlgebraEvaluator` returns `Double?`; callers skip or branch on nil. Impact: domain, missing-variable, unsupported-function, and non-finite cases become indistinguishable. Handle in B2/B5.
- **No unified exact/approximate/unevaluated contract.** Evidence: `Expr` preserves rational/constant nodes but `ExprEvaluator` returns `Double`; `AlgebraExpression` stores `Double`. Impact: future symbolic work cannot safely infer exactness from numeric output. Freeze before exact symbolic expansion; do not broaden P0.5 scope.
- **Function vocabulary mismatch.** Evidence: `ExprEvaluator` has `lg`/`logBase` and rejects one-argument `.log` as ambiguous; `AlgebraEvaluator` treats `log`/`ln` as natural-log-like functions and lacks `lg`/`logBase`. Impact: migrated Plane behavior could change without golden tests. Handle in B1/B2/B4.

### P2 — extension risks

- `CanonicalExpr` is lossy for several semantic node classes; using it as a cache key can collide unsupported distinctions. Defer cache adoption until a lossless canonical key is specified.
- There is no formal RewriteRule/pattern matcher, fixed-point budget, complexity measure, or termination policy. Existing simplification/normalization is distributed across CASCore types. Address in the later symbolic phase.
- AST persistence/versioning and unknown-node forward compatibility need a dedicated contract; do not mix this with evaluator migration.
- Sampling repeatedly interprets expressions at points; no compiled evaluator or memoization contract was found. Measure before optimizing.

### P3 — maintenance

- `AlgebraExpression.toSemanticExpr()` and the new adapter concept overlap and should have one implementation after B3.
- `MathExpression` naming combines display, source, algebra analysis, and compute metadata; retain for compatibility but document ownership to prevent new semantic fields from being added casually.

## 16. Validation Performed

Package tests and build run at the current HEAD:

| Command | Result |
|---|---|
| `swift test` in `SharedLibraries/EMathicaMathCore` | passed, 335 tests / 8 suites |
| `swift test` in `SharedLibraries/EMathicaMathInputKit` | passed, 118 tests |
| `swift test` in `SharedLibraries/EMathicaWorkspaceKit` | passed, 92 tests |
| `xcodebuild -project eMathica.xcodeproj -scheme eMathica -destination 'generic/platform=iOS Simulator' -derivedDataPath /private/tmp/eMathicaP05DD CODE_SIGNING_ALLOWED=NO build` | passed: `BUILD SUCCEEDED` |
| app test attempt on generic simulator destination | not runnable: destination is not a concrete test device |
| app test attempt on `iPhone 17, OS=26.5` with targeted CAS/Graphing tests | failed before test execution due existing unrelated test-target compile errors (`MathKeyboardVisualMetrics`, `PlatformThumbnailImage`, `ProjectThumbnailImageLoader` missing); no CAS test result was produced |

The concrete test build also emitted existing dependency-scan warnings involving `EMathicaFormulaDisplayCore`, `EMathicaFormulaDisplayVendor`, and `EMathicaMathInputCore`. No production source was modified to address these failures or warnings. There is no evidence from this round that the app test failure is caused by the proposed CAS boundary.

## 17. Recommended Target Architecture

```text
MathInputKit EditorState / MathNode
          |
          v
WorkspaceKit MathNodeSemanticLowering
          |
          v
MathCore Expr  <---------------- AlgebraExpression compatibility adapter
   |       |       |
   |       |       +--> Symbolic operations (future, Expr results)
   |       +----------> GraphIntent -> samplers -> ExprEvaluator
   +------------------> ExprEvaluator -> approximate numeric result/issues

FormulaDisplayBridge consumes semantic results for display only.
MathExpression remains a persistence/application wrapper.
```

This boundary avoids a new package until the contracts stabilize. A future package split can follow stable ownership: semantic core, numeric execution, symbolic operations, polynomial/solver, and display/Plane adapters. P0.5 should not create empty package shells.

## 18. Recommended First Development Phase

The first real development slice is **candidate 1, “先统一现有 Numeric Evaluator,” implemented as contract-first consolidation around the existing `ExprEvaluator`**, with the MathInput lowering status contract frozen alongside it. It is not “implement simplification” or “start a polynomial solver.”

Reason: Graphing already exercises `ExprEvaluator`, `Expr` already feeds EquationSolver/Differentiator/GraphIntent, and only a small number of production Plane paths still call `AlgebraEvaluator`. Unifying those paths creates one executable semantic base and makes future symbolic work testable. Creating a new AST before defining incomplete/error behavior would add another boundary without fixing current divergence; implementing symbolic features first would multiply the existing evaluator split.

The first code change in P0.5-B should therefore be **B1 contract tests**, beginning in MathCore and WorkspaceKit, followed by the adapter and one Plane path. No FormulaDisplay, FormulaKeyboard, Workspace command, or GraphIntent redesign is required for this first slice.

## 19. Proposed Later Phase Plan

| Phase | Goal | Inputs/outputs | Dependencies | Main risks | Completion criterion | Explicit non-goals |
|---|---|---|---|---|---|---|
| Phase 0 | Freeze semantic boundary, result/error semantics, and bridges | MathNode/strings → documented lowering outcomes | Current audit and contract tests | Ambiguous incomplete/unsupported states | Contracts reviewed and executable tests defined | No new CAS operation |
| P0.5 | Unify numeric execution and Plane entry | Expr → approximate numeric result/issues; legacy inputs adapt to Expr | Phase 0; B1–B6 | behavior drift and old-document compatibility | no production AlgebraEvaluator calls; Plane/Graphing equivalence tests pass | exact arithmetic, general rewrite system |
| Phase 1 | Numeric core hardening | stable environments, function registry, sampling adapter | P0.5 | function/arity drift, performance | error/function/determinism matrix passes | symbolic simplification |
| Phase 2 | Symbolic expression normalization | Expr → Expr plus diagnostics | exactness decision, rewrite policy | loops and expression explosion | idempotence, termination, semantic-equivalence tests | general solver/integrator |
| Phase 3 | Polynomial capability | polynomial Expr → normalized/expanded/factored Expr; linear/quadratic solutions | Phase 2 | coefficient domain and exactness | representative polynomial matrix passes | calculus and matrices |
| Phase 4 | Calculus and advanced structures | derivative/integral/limit/series/matrix results | stable symbolic core | scope and complexity | separately defined operation contracts | unbounded “full CAS” promise |

## 20. Open Questions

1. Should `Expr` become `Hashable`, or should a new lossless canonical key remain separate from semantic equality?
2. Should `MathExpression` eventually store a serialized semantic `Expr`, or should it continue deriving semantic input from `editorASTData` and legacy analysis?
3. What exact function naming/arity contract should `log`, `lg`, and `logBase` expose to users and old documents?
4. Should `LoweringResult` use a new status enum or preserve the existing `succeeded` field indefinitely for source compatibility?
5. What exact numeric type will support future exact values without forcing Graphing to depend on symbolic storage?
6. Can the existing app test-target compilation failures be repaired in a separate maintenance change before app-level P0.5 equivalence tests are added?

## 21. Final Verdict

eMathica has a real but partial CAS prototype: a semantic `Expr` model, structured approximate evaluator, local simplification/normalization, a limited equation solver and differentiator, and an Expr-based Graphing pipeline. It is not yet a unified CAS execution architecture because Plane still has a production `AlgebraExpression`/`AlgebraEvaluator` path, MathInput lowering lacks a complete/incomplete/failed contract, and exact/symbolic result semantics are not unified.

The correct next move is to consolidate the existing numeric path around `ExprEvaluator`, using `Expr` as the canonical semantic entry and a temporary one-way Algebra compatibility adapter. Begin with contract tests, migrate Plane incrementally, preserve old document fallbacks, and postpone exact arithmetic, formal rewriting, and broader CAS operations until this boundary is stable.

**P0.5-B readiness:** Ready to start B1 package-level contract tests. Not ready to start broad production migration until the lowering status contract is approved and the app test target can execute the relevant Plane/Graphing tests.
