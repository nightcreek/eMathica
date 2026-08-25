# eMathica CAS P0.5-B2.5 — Plane Integration Contract and Legacy Failure Containment

## Workspace Baseline

Audit date: 2026-07-17. The two repositories were inspected without cleaning or staging existing changes.

| Repository | Branch | HEAD | Upstream | Ahead/behind | Worktree |
|---|---|---|---|---:|---|
| SharedLibraries | `main` | `1ec58a0d54ddb5f502633a5705d8fb71e28984a0` | `origin/main` | `4/0` | dirty |
| eMathica | `main` | `5810d2753d2f2bd5831e754504f8acb7b97e033e` | `origin/main` | `3/0` | dirty |

The dirty state includes prior CAS B1/B2 files, FormulaKeyboard work, SamplingExperiments work, and pre-existing documentation directories. These were preserved. No commit, stage, reset, cleanup, or push was performed.

## Scope

This slice establishes the Plane semantic-equivalence and failure-containment contract. It does not delegate Plane to `ExprEvaluator`, change `AlgebraEvaluator`, change a sampling algorithm, or migrate all Plane rendering paths.

## Production Call-Site Inventory

| Path | Symbol / call | Current role | B2.5 status |
|---|---|---|---|
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraExpression.swift` | `AlgebraExpression` | legacy recursive algebra model | unchanged in this slice |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraSemanticAdapter.swift` | `toSemanticExprResult()` / `toSemanticExpr()` | one-way Algebra → `Expr` compatibility boundary | diagnostic API is the required new entry point; legacy API remains a compatibility fallback |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraEvaluator.swift` | `AlgebraEvaluator.evaluate` | existing `Double?` evaluator | unchanged; still used by legacy Plane sampling and preview |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/EvaluationCore/ExprEvaluator.swift` | `ExprEvaluator.evaluate` | semantic AST numeric evaluator | unchanged |
| `eMathica/eMathica/CalculatorModules/Plane/Commands/PlaneCommandHandler.swift:601` | `handleCreateDerivative` | Plane command using symbolic differentiator | now rejects adapter failure before differentiation |
| `eMathica/eMathica/CalculatorModules/Plane/Commands/PlaneCommandHandler.swift:701` | `handleFindRoots` | Plane command using `EquationSolver` | now rejects adapter failure before solving |
| `eMathica/eMathica/CalculatorModules/Plane/Services/PlaneLegacyExplicitSampling.swift:80` | `AlgebraEvaluator.evaluate` | legacy explicitY/explicitX sampling | unchanged and still legacy |
| `eMathica/eMathica/CoreHome/Preview/ProjectPreviewRenderer.swift:871` | `evaluateImplicit` | stored Algebra relation preview | unchanged and still legacy |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/GraphCore/GraphClassifier.swift:18` | `GraphClassifier.classify` | semantic `Expr` → `GraphIntent` | unchanged |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SamplingCore/Sampling2D/GraphIntentSampler2D.swift:48` | `GraphIntentSampler2D.sample` | GraphIntent execution | unchanged |

Global search found no other production call site of `toSemanticExpr()` beyond the two Plane command sites. The remaining references are adapter/compatibility tests. `GraphIntent` and all package samplers consume `Expr`; the legacy Plane sampler and preview do not.

## Legacy Conversion API Assessment

`AlgebraSemanticAdapter.swift` provides a structured result:

```swift
case expression(Expr)
case unsupported(AlgebraSemanticConversionIssue)
case invalid(AlgebraSemanticConversionIssue)
```

The old `toSemanticExpr() -> Expr` cannot express failure and therefore returns `.unknown("algebra-conversion:<kind>:<path>")`. That behavior is explicit and deterministic, but it is not a valid success contract. B2.5 therefore migrates the two Plane command consumers to `toSemanticExprResult()` and maps either failure case to the existing Plane error effect.

## `.unknown` Semantic Risk

The containment behavior is now verified at the MathCore boundaries:

1. Legacy conversion failure remains `.unknown`, not a fake variable or zero.
2. `ExprEvaluator` returns `.undefined(.unsupportedExpression, ...)` for `.unknown`.
3. `GraphClassifier` returns `GraphIntent.unknown` with `GraphDiagnosticCode.unsupportedExpression`.
4. `GraphIntentSampler2D` returns no segments and an `.unsupportedIntent` issue for that intent.

Thus `.unknown` is fail-closed in semantic evaluation and GraphIntent execution. It can still be produced by callers that deliberately use the compatibility API; that API is not suitable for new Plane code. The legacy explicit sampler and preview cannot receive this particular `.unknown` from their current direct `AlgebraEvaluator` paths, but they have a separate risk: they collapse unsupported/domain evaluation to `nil` and do not share the semantic evaluator contract.

## Plane Expression Input Matrix

The adapter test matrix covers the expression shapes that Plane commands can currently obtain from `AlgebraAnalysisResult.relation`:

| Input shape | Adapter | Existing Algebra eval vs converted Expr eval | Result |
|---|---|---|---|
| finite number | `.real` | equivalent for finite values | covered |
| variable arithmetic | `Symbol(role: .variable, namespace: .userDefined)` | equivalent with `EvaluationEnvironment.variables` | covered |
| power | recursive `.power` | equivalent for tested real domain | covered |
| `sqrt`, `exp`, `ln` | mapped `MathFunction` | equivalent for valid tested domains | covered |
| `sin` | mapped function | equivalent in radians for tested value | covered |
| `pi` and nested arithmetic | `.constant(.pi)` | equivalent | covered |
| `lg` | unsupported adapter function | no semantic success; legacy AlgebraEvaluator may also return `nil` | covered as failure |
| `logBase` from unary legacy function node | unsupported arity | cannot represent two arguments in `AlgebraExpression` | covered as failure |
| non-finite number / blank symbol | invalid | no execution | covered as failure |
| equation | `Expr.equation` through `AlgebraRelation` | conversion only; not directly numeric-evaluable | covered |

The matrix is a semantic contract, not evidence that Algebra and Expr have identical feature sets. In particular, Algebra stores all literals as `Double`, while `Expr` can represent integer/rational/decimal/exact constants.

## Preview Execution Path

Current stored-preview path:

`MathExpression.algebraAnalysis` → `ProjectPreviewRenderer.evaluateImplicit(AlgebraRelation, x, y)` → `AlgebraEvaluator.evaluate` → optional `Double` → preview geometry.

Evidence: `ProjectPreviewRenderer.swift:871-881`. This path was intentionally not changed. It remains a legacy path and is not yet covered by an end-to-end Plane semantic adapter test because the app target currently cannot link its FormulaDisplaySwiftUI dependency.

## Legacy Sampling Path

Current fallback path:

`PlaneLegacyExplicitSampling.sampleExplicitY/sampleExplicitX` → per-point variable dictionary → `AlgebraEvaluator.evaluate` → finite `Double` → `PlotSegment`.

Evidence: `PlaneLegacyExplicitSampling.swift:75-85`. It does not call `toSemanticExpr()` and therefore cannot silently introduce the adapter’s `.unknown`. It does, however, use a separate evaluator, a string-keyed variable environment, and `nil` as the failure result. This is a B3 boundary problem, not a B2.5 reason to alter the sampling algorithm.

## Graphing Execution Path

Current semantic Graphing path:

`Expr` → `GraphClassifier.classify` → `GraphIntent` → `GraphIntentSampler2D` → `ExplicitFunctionSampler2D` / other sampler → `ExprEvaluator` per sample.

`GraphIntent` variants include `explicitY`, `explicitX`, `parametric2D`, `polar`, `implicit`, `piecewise`, primitives, conics, and `unknown`. The package samplers use `EvaluationEnvironment` and structured `EvaluationResult`; the legacy Plane sampler and preview do not share that boundary. No expression compiler or cross-path cache was found.

## Integration Contract Tests

Added/extended package tests:

| Test file | Contract |
|---|---|
| `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/AlgebraExpressionSemanticAdapterTests.swift` | Plane expression matrix; recursive conversion; constant/variable mapping; equation and unsupported cases; Algebra-vs-Expr numeric equivalence where applicable |
| `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/EvaluatorContractTests.swift` | `.unknown` containment through `ExprEvaluator`, `GraphClassifier`, and `GraphIntentSampler2D`; existing explicit Graphing/direct-evaluation consistency |

App tests requested by the contract were attempted but did not execute because the app failed at link time before XCTest execution. This is recorded under Validation rather than hidden as a pass.

## Constant Semantics

The adapter maps exact reserved names `pi` and `e` to `Expr.constant`. Other finite Algebra numbers become `Expr.real(Double)`. There is no inference of integer/rational provenance. `AlgebraEvaluator` and `ExprEvaluator` both use radians for the tested trigonometric functions. Exact symbolic preservation for `1/3`, `sqrt(2)`, or exact `sin(pi)` is not established by this adapter; the adapter is a compatibility bridge, not an exact-value layer.

## Variable Binding Semantics

Legacy evaluation uses `[String: Double]`; semantic evaluation uses `EvaluationEnvironment` keyed by `Symbol`. The adapter creates user-defined variable symbols with stable names and `.variable` role. The B2.5 equivalence matrix passes the same name/value bindings into both evaluators where applicable. This is sufficient for the current Plane command slice, but not yet a unified production environment contract for all Plane paths.

## Relation Boundary

`AlgebraRelation` can contain an expression or an equation. `AlgebraRelation.toSemanticExprResult()` maps equations to `Expr.equation(left:right:)`. A relation/equation is semantic structure, not a direct `Double` expression. `GraphClassifier` owns the decision whether such an `Expr` becomes implicit/explicit/conic/unknown GraphIntent. `AlgebraEvaluator` remains the separate legacy relation-side numeric mechanism in preview.

## Failure Mapping

| Failure source | Current structured result | Plane B2.5 behavior |
|---|---|---|
| unsupported function / arity | `AlgebraSemanticConversionResult.unsupported` | command returns existing `.showError` effect |
| invalid number / variable / structure | `.invalid` | command returns existing `.showError` effect |
| symbolic differentiation unsupported | `SymbolicDifferentiator` returns `nil` | existing Plane error remains |
| equation solver diagnostics | structured `EquationSolver` diagnostics | existing Plane mapping remains |
| semantic `.unknown` reached by evaluator | `EvaluationIssueKind.unsupportedExpression` | no numeric value |
| semantic `.unknown` classified for graphing | `GraphDiagnosticCode.unsupportedExpression` | `GraphIntent.unknown`; sampler emits `.unsupportedIntent` |
| legacy Algebra sampling/preview failure | `nil` / non-finite guard | existing segment break / preview omission; unchanged |

The command mapping currently uses a stable user-facing generic message and does not expose `AlgebraSemanticConversionIssue.path` in the UI. The diagnostic path remains available to tests and future Plane diagnostic plumbing.

## Production Changes

Only the two existing `PlaneCommandHandler` conversion sites changed:

- `handleCreateDerivative`: `toSemanticExprResult()` must succeed before differentiation.
- `handleFindRoots`: `toSemanticExprResult()` must succeed before equation construction/solving.

No changes were made to `AlgebraEvaluator`, `ExprEvaluator`, `PlaneLegacyExplicitSampling`, `ProjectPreviewRenderer`, Graphing samplers, FormulaDisplay, MathInput, Workspace, keyboard, or sampling experiments.

## Behavior Compatibility Results

Supported finite Plane command expressions retain their existing converted `Expr` operation. Unsupported or invalid conversion now stops the command at the boundary instead of allowing an opaque `.unknown` to reach differentiator/solver logic. Legacy rendering and sampling behavior is unchanged by design.

## App Test Target Status

The requested targeted command was run:

```text
xcodebuild -project eMathica.xcodeproj -scheme eMathica \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=26.5' \
  -derivedDataPath /private/tmp/eMathicaP05B25ConcreteTestDD \
  CODE_SIGNING_ALLOWED=NO test \
  -only-testing:eMathicaTests/PlaneSemanticIntentResolverTests \
  -only-testing:eMathicaTests/PlaneFunctionCASGoldenFixtureTests \
  -only-testing:eMathicaTests/PlaneFunctionPreviewConsistencyTests \
  -only-testing:eMathicaTests/GraphCoreTests \
  -only-testing:eMathicaTests/SamplingCoreTests \
  -only-testing:eMathicaTests/EvaluationCoreTests
```

Result: failed before test execution at app linking. The reported blocker was undefined `FormulaDisplaySwiftUI.FormulaDisplayView` symbols/conformance. Dependency scan also reported existing missing package dependency declarations involving FormulaDisplayCore/Vendor. This failure is unrelated to the B2.5 Plane changes.

## Remaining Blockers

- **P0:** Plane still has two execution families: semantic `Expr` Graphing and legacy Algebra `Double?` sampling/preview. They are not yet a single end-to-end semantic contract.
- **P1:** Legacy sampling and preview use string-keyed variables and collapse failures to `nil`; exact/approximate values are not unified.
- **P1:** The old `toSemanticExpr()` compatibility API can still create `.unknown` for any future caller; new production call sites must use the result API.
- **P2:** App-level Plane preview/Graphing consistency tests cannot currently run because of the FormulaDisplaySwiftUI linker blocker.
- **P2:** Full MathCore tests cannot currently run because the dirty SamplingExperiments test set is internally out of sync (`screenInitialHybrid`, oracle APIs, and result/metric initializers).

## Ready/Not Ready for B3

**Not ready for broad B3 implementation.** The diagnostic semantic adapter and the two command-boundary migrations are ready as a narrow foundation. B3 should not begin algebra feature expansion until the legacy Plane sampling/preview boundary is explicitly specified and the app/package test blockers are resolved. A narrowly scoped follow-up to define the unified Plane numeric execution contract is appropriate.

## Files Changed

Files changed by this B2.5 slice:

- `eMathica/eMathica/CalculatorModules/Plane/Commands/PlaneCommandHandler.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/AlgebraExpressionSemanticAdapterTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/EvaluatorContractTests.swift`
- `eMathica/Documentation/cas-audit/CAS_P0.5_PlaneIntegrationContract.md`

The existing B2 adapter and earlier B1/B2 files are referenced, not recreated. Other dirty files listed in Workspace Baseline were not modified by this slice.

## Validation

Commands and results:

| Command | Result |
|---|---|
| `git status`, `git branch --show-current`, `git rev-parse HEAD`, `git remote -v` in both repositories | completed; dirty worktrees recorded above |
| `swift build` in `SharedLibraries/EMathicaMathCore` | passed |
| `swift test` in `SharedLibraries/EMathicaMathCore` | blocked at test compilation by existing dirty SamplingExperiments inconsistencies; B2.5 test files compiled before unrelated failures |
| `swift test` in `SharedLibraries/EMathicaMathInputKit` | passed in the preceding baseline run; not changed in B2.5 |
| `swift test` in `SharedLibraries/EMathicaWorkspaceKit` | passed in the preceding baseline run; not changed in B2.5 |
| targeted `xcodebuild ... test` | failed before tests at existing FormulaDisplaySwiftUI linker symbols |
| generic `xcodebuild ... build` with `/private/tmp/eMathicaP05B25DD` | passed: `** BUILD SUCCEEDED **` |

Observed existing warnings/notes include redundant access modifiers in MathCore/Workspace, FormulaDisplay dependency-scan warnings during app test, empty supported-platform destination note, and “No AppIntents.framework dependency found.” No new warning attributable to the B2.5 production change was identified.

## Repository Changes

- Production code modified: **yes, only the two Plane command call sites described above**.
- Audit document created: **yes**, this document.
- Tests added/extended: **yes**, MathCore contract coverage described above.
- Commit: **no**.
- Push: **no**.
- Existing unrelated worktree changes: **preserved**.
