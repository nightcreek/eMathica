# eMathica CAS P0.5-B2.75 — Delegation Readiness and Validation Gate

## 1. Workspace Baseline

依据当前 HEAD 审计；未清理、暂存、覆盖或恢复并行修改。

| Repository | Branch | HEAD | Upstream | Ahead / behind | Working tree |
|---|---|---|---|---:|---|
| SharedLibraries | main | 67f21915a69d9f129afcd8bf98952978525b37e1 | origin/main | 6 / 0 | dirty |
| eMathica | main | 9998c61672201b78911534f9635e43f9b1b66f2a | origin/main | 4 / 0 | dirty |

现有 dirty 内容包括 CAS 前序代码/测试、PlaneCommandHandler 以及 Documentation/cas-audit 下的既有文档/实验；本轮没有 reset、stash、checkout、restore、commit 或 push。

## 2. Scope

本轮只冻结 AlgebraEvaluator → ExprEvaluator 内部委托的行为协议与验证门禁。不实施 facade，不修改 AlgebraEvaluator、ExprEvaluator、Plane 采样算法、FormulaDisplaySwiftUI、SamplingExperiments、FormulaKeyboard 或 GraphIntentSampler2D。

已阅读前置文档：

- Documentation/cas-audit/CAS_CurrentArchitectureAudit.md
- Documentation/cas-audit/CAS_P0.5_SemanticAndNumericUnificationPlan.md
- Documentation/cas-audit/CAS_P0.5_EvaluatorContractBaseline.md
- Documentation/cas-audit/CAS_P0.5_DiagnosticSemanticAdapter.md
- Documentation/cas-audit/CAS_P0.5_PlaneIntegrationContract.md

## 3. Current Evaluator Call Sites

| Repository | File / symbol | Input | Evaluator | Environment | Failure | Classification |
|---|---|---|---|---|---|---|
| SharedLibraries | MathCore/AlgebraCore/AlgebraEvaluator.swift, evaluate | AlgebraExpression | AlgebraEvaluator | [String: Double] | Double?; non-finite may escape | facade owner |
| SharedLibraries | MathCore/AlgebraCore/AlgebraSemanticAdapter.swift | AlgebraExpression/Relation | none | none | structured conversion result | facade input |
| SharedLibraries | MathCore/EvaluationCore/ExprEvaluator.swift | Expr | ExprEvaluator | EvaluationEnvironment | EvaluationResult/EvaluationIssue | delegation target |
| SharedLibraries | MathCore/EvaluationCore/EvaluationEnvironment.swift | string helper | none | [Symbol: Double] | optional lookup plus name fallback | environment adapter reference |
| SharedLibraries | MathCore GraphCore/SamplingCore | Expr | ExprEvaluator | EvaluationEnvironment | graph/sampling issues | already semantic |
| eMathica | PlaneLegacyExplicitSampling.swift:80 | AlgebraExpression | AlgebraEvaluator | [String: Double] per point | segment break on nil/non-finite | should benefit after delegation |
| eMathica | ProjectPreviewRenderer.swift:871-881 | AlgebraRelation | AlgebraEvaluator on sides | ["x": x, "y": y] | nil; cell skipped | should benefit; relation route needed |
| eMathica | PlaneExpressionService.swift | source string → Algebra analysis | none | none | Result/WorkspaceModuleBuildError | parser boundary |
| eMathica | PlaneDraftPreviewService / PlaneObjectRendererView / PlaneHitTestService | Algebra or Expr | legacy or semantic sampler | both forms | empty samples/issues | verify in B3-E |
| eMathica | PlaneSemanticIntentResolver / PlaneFallbackSamplingService | editor AST → Expr → GraphIntent | ExprEvaluator | EvaluationEnvironment | semantic diagnostics/issues | already semantic |
| eMathica | PlaneCommandHandler.swift:626,723 | Algebra side → Expr | symbolic operations/solver | none | showError/solver diagnostics | uses diagnostic adapter |
| eMathica | PlaneCommandHandler.swift:761 | Expr | ExprEvaluator | empty environment | EvaluationResult pattern match | already semantic |

Global search found no remaining Plane production caller of toSemanticExpr(). Its remaining uses are the compatibility implementation and tests. No AlgebraEvaluator call was found in PlaneExpressionService or the semantic GraphIntent construction path.

## 4. AlgebraEvaluator Compatibility Contract

Current API is AlgebraEvaluator.evaluate(AlgebraExpression, variables: [String: Double]) -> Double?.

| Behavior | Current AlgebraEvaluator | ExprEvaluator after adapter | Decision |
|---|---|---|---|
| finite number | returns Double | adapter real → finite value | preserve |
| variable | exact string lookup | userDefined variable Symbol + environment | preserve successful lookup; freeze identity |
| add/multiply | recursive; empty add 0, empty multiply 1 | recursive Expr nodes | preserve valid result |
| divide | nil for denominator exactly 0 | divisionByZero / finite checks | preserve failure; reject leakage |
| power | raw pow | invalid domain/non-finite structured | preserve valid real domain |
| negative literal | signed Double; no unary Algebra node | signed Expr.real | preserve |
| nested expression | recursive | recursive semantic AST | preserve |
| sqrt | value >= 0 or nil | structured domain issue | preserve valid result; retain issue |
| exp | raw result; overflow may be Infinity | nonFiniteResult | reject non-finite leakage |
| ln | natural logarithm | Expr.ln | preserve |
| log | natural logarithm | adapter maps to Expr.ln | preserve exactly |
| sin/cos/tan | radians; raw tan may be non-finite | radians; structured issue | preserve valid values |
| abs | supported | supported | preserve |
| floor/ceil | unsupported, nil | semantic evaluator supports | do not expand Algebra behavior in B3 |
| unknown function | nil | conversion/evaluation failure | preserve failure with cause |
| missing variable/domain/zero | nil | structured issue | legacy projection nil; retain issue |
| NaN/Infinity input | raw value accepted | adapter invalid non-finite number | reject invalid input |
| overflow | Infinity possible | nonFiniteResult | reject as valid output |
| underflow/-0.0 | platform Double behavior | finite/signed Double if finite | preserve |

The facade preserves finite valid results and successful function domains. It does not preserve accidental non-finite leakage or silent internal error loss.

## 5. Function Compatibility Matrix

| Function | Algebra | Adapter | ExprEvaluator | B3 decision |
|---|---|---|---|---|
| sqrt, exp, ln | supported unary | matching semantic functions | supported | preserve |
| log | unary natural log | maps to Expr.ln | one-arg Expr.log is ambiguous | mandatory log → ln |
| sin, cos, tan | unary radians | matching enum | supported | preserve valid values |
| abs | supported | .abs | supported | preserve |
| floor, ceil | unsupported by Algebra | current adapter allow-list maps | supported | no public expansion |
| lg | unsupported by Algebra | unsupported conversion | base-10 semantic function | do not add |
| logBase | Algebra node is unary | unsupportedFunctionArity | two arguments | do not fake or add |
| inverse trig/hyperbolic/min/max | not Algebra-compatible | outside current adapter contract | some semantic support | outside B3 |

Code confirms Algebra log and ln call Foundation.log for positive input. No parser/UI evidence authorizes base-10 legacy log. Contract rule: Algebra log(x) → Expr.ln(x).

## 6. Constant Semantics

AlgebraExpression has no constant case. AlgebraEvaluator pattern-matches symbol("pi") and symbol("e") before the variables dictionary. Thus variables["pi"] and variables["e"] cannot override constants.

Frozen rule: Algebra symbol("pi") → Double.pi → Expr.constant(.pi); Algebra symbol("e") → M_E → Expr.constant(.e). The source model cannot distinguish a user variable from these reserved spellings. This is a legacy restriction, not a reason to guess from a future registry, and it does not block B3.

## 7. Variable Environment Protocol

EvaluationEnvironment stores [Symbol: Double], checks exact Symbol identity, then has a name fallback. B3 must use the same construction as the adapter:

legacy name → Symbol(name: name, role: .variable, namespace: .userDefined) → EvaluationEnvironment binding

The facade must build both expression symbols and environment bindings through this rule; it must not depend on fallback accidentally, a global registry, or role guessing.

Required tests: x, repeated x, x versus X, Unicode names, pi/e, blank names, NaN/Infinity values, and same-name different-role Symbols. Reserved pi/e win; blank/non-finite input fails structurally; names remain case-sensitive.

## 8. Error Mapping Protocol

Proposed B3 file: SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraEvaluationFacade.swift.

Proposed internal model:

    AlgebraEvaluationFailure
      conversion(AlgebraSemanticConversionIssue)
      evaluation(EvaluationIssue)
      nonFiniteVariable(name: String)

    AlgebraEvaluationResult
      value(Double)
      failure(AlgebraEvaluationFailure)

The facade accepts AlgebraExpression and [String: Double], calls only toSemanticExprResult(), creates the generated environment, and calls ExprEvaluator.

| Source | Internal result | Legacy Double? projection | Plane mapping |
|---|---|---|---|
| unsupported/invalid conversion | conversion failure | nil | command error or sampling break |
| missing symbol | missingVariable | nil | sampling break/preview omission |
| division by zero | divisionByZero | nil | sampling break/preview omission |
| domain error | corresponding EvaluationIssue | nil | sampling break/preview omission |
| unsupported function/node | conversion or unsupportedExpression | nil | no point/cell |
| invalid function arity | unsupportedFunctionArity | nil | no command execution |
| non-finite result | nonFiniteResult | nil | filtered before geometry |
| non-finite variable | nonFiniteVariable | nil | no sample |
| Expr.unknown | unsupportedExpression | nil | fail closed; facade never creates it |

The internal result must not be a string or nil-only contract.

## 9. Non-Finite Result Policy

Choose policy C: structured internal result plus explicit legacy projection. Internal non-finite results become nonFiniteResult; the old Double? API returns finite values only and projects every failure/non-finite result to nil. Plane sampling already rejects non-finite values, and implicit preview already requires finite corners.

This intentionally changes direct AlgebraEvaluator(exp(1000)) from Infinity to nil when B3-D delegates. Current Plane consumers do not treat Infinity as valid geometry. The old Infinity assertion is a migration baseline and defect-containment decision, not behavior to preserve.

## 10. .unknown Remaining Call Sites

| Call site | Status | Risk |
|---|---|---|
| AlgebraSemanticAdapter.swift:58, toSemanticExpr | compatibility implementation | manufactures .unknown on conversion failure |
| MathFunctionStringTests.swift | compatibility test | verifies marker intentionally |
| EvaluatorContractTests.swift | containment test | verifies evaluator/Graphing fail closed |
| AlgebraExpressionSemanticAdapterTests.swift | adapter tests | no production propagation |

No remaining production caller was found. The B3 facade must use only toSemanticExprResult(). Deprecation/access restriction is not required now because the method remains public compatibility API.

## 11. CAS Test Gate Status

No new test target is necessary. SwiftPM filters isolate the CAS suites, and the complete MathCore target also passes in the current worktree.

| Command | Result |
|---|---|
| swift build in MathCore | passed |
| swift test --filter EvaluatorContractTests | passed, 12 tests |
| swift test --filter AlgebraExpressionSemanticAdapterTests | passed, 11 tests |
| swift test in MathInputKit | passed, 118 tests |
| swift test in WorkspaceKit | passed, 92 tests |
| full MathCore swift test | passed, 376 tests in 11 suites |

No new test target or package configuration was added.

## 12. Plane Test Gate Status

No independent SwiftPM Plane service target exists. Plane services are App-owned, so current package tests cannot execute PlaneLegacyExplicitSampling or ProjectPreviewRenderer. MathCore tests verify Plane-shaped conversion and finite Algebra-vs-Expr equivalence, but not App service implementations.

The targeted App test was rerun and failed before XCTest execution at link time with undefined FormulaDisplaySwiftUI.FormulaDisplayView symbols. Dependency scanning also reports missing FormulaDisplayCore/Vendor declarations. No FormulaDisplay code was changed.

Result: MathCore semantic/numeric contract is executable and passing; legacy Plane sampler/preview is statically audited; App Plane tests remain linker-blocked.

## 13. Validation Isolation Options

| Option | Decision |
|---|---|
| SwiftPM filtered tests | chosen; works |
| separate CAS product/scheme | not present |
| new CAS test target | unnecessary; filtered gate works |
| compile-only harness | unnecessary and weaker |
| Plane service target | not present; extraction is outside scope |
| App targeted tests | attempted; FormulaDisplay linker-blocked |

Repeatable CAS gate: swift test --filter EvaluatorContractTests and swift test --filter AlgebraExpressionSemanticAdapterTests.

## 14. Chosen B3 Facade Design

AlgebraExpression → AlgebraSemanticAdapter.toSemanticExprResult() → Expr → [String: Double] to userDefined Symbol bindings → EvaluationEnvironment → ExprEvaluator → AlgebraEvaluationResult → finite Double? projection.

Location: new AlgebraCore/AlgebraEvaluationFacade.swift in EMathicaMathCore. Responsibilities are diagnostic conversion, stable variable construction, reserved constants, structured issues, non-finite rejection, and finite-value legacy projection. It must not own parsing, simplification, GraphIntent classification, or sampling.

No feature flag is required initially. A debug-only comparison mode may be considered in B3-C; production double evaluation is not recommended.

## 15. File-Level B3 Plan

| Step | Files | Tests / completion | Risk / rollback |
|---|---|---|---|
| B3-A Structured result | new AlgebraEvaluationFacade.swift | conversion/evaluation failure distinction; no .unknown | standalone reversible commit |
| B3-B Environment adapter | facade-local adapter | exact x/X/Unicode/repeated/pi/e/non-finite corpus | separate reversible commit |
| B3-C Shadow comparison | MathCore tests only | classify every finite/difference corpus case | remove tests/instrumentation |
| B3-D Internal delegation | AlgebraEvaluator.swift | old API projects structured result to Double? | revert one evaluator diff |
| B3-E Plane verification | Plane tests after infrastructure available | finite sample/preview equivalence and filtering | do not migrate until green |
| B3-F Retirement marker | documentation/deprecation later | deletion conditions and rollback retained | separate final commit |

## 16. Commit Boundaries

Separate commits are recommended for facade contract, environment adapter, shadow corpus, evaluator delegation, Plane validation/migration, and retirement marker. B2.75 creates only this document.

## 17. Rollback Plan

Keep B3-D isolated to AlgebraEvaluator.swift and its facade call. Reverting that commit restores the old recursive evaluator while retaining the adapter, facade contract, and tests. Do not combine delegation with Plane migration, FormulaDisplay fixes, or SamplingExperiments repairs.

## 18. Risks

- P0: Plane still has semantic Expr Graphing and legacy Algebra Double? execution families.
- P1: EvaluationEnvironment name fallback must not be the accidental binding mechanism.
- P1: Algebra reserves pi/e by spelling and has no constant case.
- P1: Algebra functions are unary; logBase/general multi-argument functions are outside delegation.
- P1: old public behavior exposes Infinity/NaN; B3 must explicitly project non-finite results to nil.
- P2: SamplingExperiments files remain dirty from parallel work; the current full MathCore test run passed, so this is a repository-state risk rather than a current test failure.
- P2: FormulaDisplay linker issues prevent App Plane validation.

## 19. Remaining Blockers

The CAS gate is no longer blocked: filtered CAS tests execute and pass. Plane blockers remain:

1. no independent Plane service test target;
2. App targeted tests fail at FormulaDisplaySwiftUI linking before XCTest;
3. legal legacy Plane sampler/preview equivalence is not demonstrated.

## 20. Ready / Not Ready for P0.5-B3

**Verdict: Not Ready for B3-D internal evaluator delegation.**

Ready: Algebra behavior inventory; finite compatibility rules; log → ln; pi/e precedence; environment protocol; structured error mapping; .unknown inventory; executable filtered CAS gate; B3 boundaries and rollback.

Not ready: Plane legal behavior lacks an executable service/App gate and App tests are linker-blocked. The MathCore test gate is green.

Next safe implementation: B3-A/B3-B followed by B3-C shadow comparison. Do not perform B3-D until Plane validation infrastructure is available or the blocker is explicitly accepted.

## 21. Files Changed

Production: none in B2.75. Tests: none in B2.75. Package configuration: none. Documentation: eMathica/Documentation/cas-audit/CAS_P0.5_DelegationReadiness.md. Other dirty files are earlier or parallel work and were preserved.

## 22. Validation

Executed:

- git status/branch/HEAD/upstream/ahead-behind/log in both repositories;
- MathCore swift build: passed;
- filtered EvaluatorContractTests: 12 passed;
- filtered AlgebraExpressionSemanticAdapterTests: 11 passed;
- MathInputKit swift test: 118 passed;
- WorkspaceKit swift test: 92 passed;
- full MathCore swift test: 376 tests in 11 suites passed;
- targeted App Plane/Graph/Evaluation test: failed before XCTest at FormulaDisplaySwiftUI linker symbols;
- generic iOS Simulator Debug xcodebuild build: BUILD SUCCEEDED;
- git diff --check in both repositories: passed.

Observed existing warnings/notes: FormulaDisplayCore/Vendor dependency-scan warnings, empty supported-platform destination note, and No AppIntents.framework dependency found. No B2.75 production warning was introduced because no production code changed.

## 23. Repository Changes

- evaluator modified: no
- Plane production execution modified: no
- SamplingExperiments modified: no
- FormulaDisplaySwiftUI modified: no
- FormulaKeyboard touched: no
- CAS tests modified: no
- package configuration modified: no
- documentation created: yes
- commit: no
- push: no
