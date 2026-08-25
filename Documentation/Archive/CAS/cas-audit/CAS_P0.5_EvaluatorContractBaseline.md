# eMathica CAS P0.5-B1 — Evaluator Contract Baseline

本阶段只建立行为基线和适配器契约测试，不替换 Plane 生产求值链路，不修改 evaluator 行为，不新增 CAS 功能。

## 1. Workspace Baseline

本轮重新执行了 `git status --short`、`git branch --show-current`、`git rev-parse HEAD`、`git rev-parse --abbrev-ref --symbolic-full-name @{u}`、`git rev-list --left-right --count HEAD...@{u}` 和 `git log -1 --oneline`。

| Repository | Branch | HEAD | Upstream | HEAD...upstream | Working tree |
|---|---|---|---|---|---|
| `SharedLibraries` | `main` | `1c344c7ed588c2cf1592b15c7fc38856609ecc38` | `origin/main` | `1 0` | dirty；FormulaKeyboard 文档、源码、测试和布局文件修改/新增，全部保留 |
| `eMathica` | `main` | `0cebc5456599ab0b5fcc342d32828a54e72a61d1` | `origin/main` | `1 0` | dirty；未跟踪 `Documentation/cas-audit/` 与 `Documentation/plot-sampling-audit/`，全部保留 |

两个 HEAD 与上一阶段记录一致；工作树中的 FormulaKeyboard 和 plot-sampling 变化未由本阶段创建、暂存、覆盖或清理，也没有发现需要暂停本轮的目标测试文件并发修改。

## 2. Scope

本轮覆盖：

- `AlgebraEvaluator` 与 `ExprEvaluator` 的直接行为对照。
- 基本算术、变量、常量、根式、指数、对数、三角函数、绝对值及边界错误。
- `AlgebraExpression.toSemanticExpr()` 的递归、确定性和有损转换行为。
- Graphing 显式采样与直接 `ExprEvaluator` 的数值一致性。
- 当前差异的测试固定，而不是修复差异。

本轮明确未做：

- 未修改 Plane、Graphing、Workspace、MathInput、FormulaDisplay 或 FormulaKeyboard 生产路径。
- 未删除、弃用或委托任何 evaluator。
- 未扩展 incomplete/failed/unsupported lowering 状态模型。
- 未引入精确数值类型、重写系统或新的 CAS package。

## 3. Evaluators Under Test

### `AlgebraEvaluator`

路径：`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraEvaluator.swift`

- 输入：`AlgebraExpression`、`[String: Double]`。
- 输出：`Double?`。
- 支持：算术、`pi`、`e`、`sin`、`cos`、`tan`、`sqrt`、`abs`、`log`、`ln`、`exp`。
- 失败：统一返回 `nil`；部分非有限结果会直接返回 `NaN`/`Infinity`。
- 模型限制：函数节点只有一个参数；数字统一为 `Double`；变量按字符串查找。

### `ExprEvaluator`

路径：`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/EvaluationCore/ExprEvaluator.swift`

- 输入：`Expr`、`EvaluationEnvironment`。
- 输出：`EvaluationResult.value(Double)` 或 `.undefined(EvaluationIssue)`。
- 支持：整数、有理数、decimal string、real、`pi`、`e`、变量、算术、幂、piecewise、`sin`、`cos`、`tan`、`exp`、`ln`、`lg`、`log`、`logBase`、`sqrt`、`abs`、`floor`、`ceil`、`min`、`max`、双曲函数。
- 失败：区分缺少变量、除零、定义域、切线奇点、非法幂、日志底数、unsupported 和 non-finite。
- 角度：两套 evaluator 当前均按弧度计算。

### `AlgebraExpression.toSemanticExpr()`

路径：`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraExpression.swift`

这是递归、单向、确定性的转换。它不依赖 UI、Workspace 或 FormulaDisplay。当前转换覆盖 `AlgebraExpression` 的全部节点：number、symbol、add、multiply、divide、power、function。它没有 `AlgebraRelation`/equation 的统一转换入口。

## 4. Test Files Added

| File | Coverage |
|---|---|
| `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/EvaluatorContractTests.swift` | evaluator 对照、错误差异、变量/常量/函数、Graphing 显式采样一致性 |
| `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/AlgebraExpressionSemanticAdapterTests.swift` | `toSemanticExpr()` 递归转换、确定性、函数映射、数字和常量语义损失 |

新增测试数：17。

测试私有结构 `EvaluatorContractCase` 同时携带 Algebra AST、Expr AST、两套环境和预期值；测试没有复制任何 evaluator 实现，也没有将所有失败归一成布尔值。

## 5. Shared Behavior Matrix

| Case | AlgebraEvaluator | ExprEvaluator | Adapter result | Classification |
|---|---|---|---|---|
| `1 + 2` | `3` | `.value(3)` | add of integer nodes | Equivalent |
| `1 + 2 × 3` | `7` | `.value(7)` | recursive add/multiply | Equivalent |
| `(1 + 2) × 3` | `9` | `.value(9)` | recursive multiply/add | Equivalent |
| `2^3` | `8` | `.value(8)` | power of integer nodes | Equivalent |
| `2x + 1`, `x = 3` | `7` | `.value(7)` | symbol plus arithmetic | Equivalent within tolerance |
| `-5` | `-5` | `.value(-5)` | number becomes integer(-5) | Equivalent within tolerance |
| `sqrt(4)` | `2` | `.value(2)` | known sqrt function | Equivalent |
| `abs(-3)` | `3` | `.value(3)` | known abs function | Equivalent |
| `exp(1)` | finite `Double` | finite `Double` | known exp function | Equivalent within tolerance |
| `sin(0)`, `cos(0)`, `tan(0)` | `0`, `1`, `0` | `0`, `1`, `0` | known functions | Equivalent |

这些等价行为已通过直接构造 AST 的测试固定；没有通过字符串 parser 构造样本。

## 6. Current Difference Matrix

| Case | AlgebraEvaluator | ExprEvaluator | Adapter result | Classification |
|---|---|---|---|---|
| `log(100)` | natural-log-like finite value | `.undefined(.ambiguousLogBase)` | `.function(.log, ...)` | Function-support difference / Error-model difference |
| `lg(100)` | `nil` | `.value(2)` | `.function(.lg, ...)` | Function-support difference |
| `logBase(2, 8)` | cannot represent two arguments; unary construction returns `nil` | `.value(3)` | unary Algebra node becomes custom one-argument function | Unsupported / Conversion loss |
| undefined variable | `nil` | `.undefined(.missingVariable)` | symbol preserved | Error-model difference |
| `1 / 0` | `nil` | `.undefined(.divisionByZero)` | divide preserved | Error-model difference |
| `sqrt(-1)` | `nil` | `.undefined(.squareRootOfNegative)` | sqrt preserved | Error-model difference |
| `exp(1000)` | `Infinity` | `.undefined(.nonFiniteResult)` | exp preserved | Error-model difference |
| unknown function | `nil` | `.undefined(.unsupportedExpression)` | `.custom(name)` | Error-model difference |
| wrong unary function arity | cannot construct with Algebra model | `.undefined(.unsupportedExpression)` | no equivalent source node | Unsupported |
| Algebra symbol `pi` | reserved constant `Double.pi` | converted symbol needs environment | `.symbol(Symbol(name: "pi"))` | Conversion loss |
| Algebra symbol `e` | reserved constant `M_E` | converted symbol needs environment | `.symbol(Symbol(name: "e"))` | Conversion loss |
| parameter `x` with variable `x` binding | string binding cannot preserve role | Expr exact lookup plus name fallback | symbol identity retained only on Expr side | Variable-binding difference |

这些测试名称使用 `currentDifference_...`，表示迁移基线，不表示当前差异是最终规范。

## 7. Function Support Comparison

| Function | AlgebraExpression | AlgebraEvaluator | Expr / MathFunction | ExprEvaluator | Migration action |
|---|---|---|---|---|---|
| `sqrt` | unary string function | yes, nonnegative domain | `.sqrt` | yes, structured domain issue | preserve behavior; later unify error surface |
| `ln` | unary string function | yes, natural log | `.ln` | yes | define shared naming contract later |
| `log` | unary string function | natural-log-like | `.log` | one argument rejected as ambiguous; two args delegates base | P1 decision before Plane migration |
| `lg` | unary string function | no | `.lg` | yes, base 10 | P1 migration difference |
| `logBase` | unary Algebra node only | no | `.logBase` with two args | yes | requires semantic multi-argument representation |
| `exp` | unary string function | yes | `.exp` | yes | equivalent numeric baseline |
| `sin`/`cos`/`tan` | unary string function | yes, radians | enum cases | yes, radians and tan singularity issue | equivalent valid-domain baseline |
| `asin`/`acos`/`atan` | unary string function | no | enum cases | currently unsupported in ExprEvaluator | supported in model only |
| `abs` | unary string function | yes | `.abs` | yes | equivalent valid-domain baseline |
| `floor`/`ceil` | unary string function | no | enum cases | yes | function-support difference |

## 8. Variable Binding Comparison

`AlgebraEvaluator` uses `[String: Double]`; all identity is the spelling of the name. `ExprEvaluator` uses `[Symbol: Double]`, first attempts exact `Symbol` identity, then falls back to the first binding with the same name.

The tests fix three facts:

1. Normal variable input works equivalently.
2. Algebra cannot distinguish a variable, parameter, object name, or namespaced symbol with the same spelling.
3. Expr can distinguish exact bindings when both symbols are present, but its name fallback can still make a role-mismatched symbol resolve. The fallback is existing behavior and was not changed.

Non-finite variable values are not normalized by `AlgebraEvaluator`; `ExprEvaluator` routes them through `finiteResult`. This remains a migration difference.

## 9. Error Semantics Comparison

| Situation | Algebra result | Expr result | Baseline conclusion |
|---|---|---|---|
| missing variable | `nil` | `EvaluationIssueKind.missingVariable` | Expr has actionable semantics |
| division by zero | `nil` | `.divisionByZero` | same failure condition, different contract |
| negative square root | `nil` | `.squareRootOfNegative` | same failure condition, different contract |
| invalid log input | `nil` | `.logarithmOfNonPositive` | same failure condition, different contract |
| ambiguous log base | no ambiguity model | `.ambiguousLogBase` | function contract differs |
| unsupported function/node | `nil` | `.unsupportedExpression` | same broad result, different observability |
| overflow/non-finite | may return `Infinity` | `.nonFiniteResult` | behavior differs materially |
| function arity | model cannot express multi-argument Algebra function | structured unsupported issue | Algebra model is insufficient for this case |

## 10. Adapter Coverage

### Confirmed coverage

- Recursive arithmetic, variables, powers, and unary functions convert deterministically.
- Known names recognized by `MathFunction` map to enum cases.
- Unknown names map to `.custom(name)` rather than being rejected.
- Integer-looking `Double` values map to `Expr.integer`.

### Confirmed losses

- All Algebra numbers originate as `Double`; original integer/decimal text and rational intent are unavailable.
- `AlgebraExpression.symbol("pi")` and `symbol("e")` are treated as reserved constants by `AlgebraEvaluator`, but `toSemanticExpr()` produces ordinary symbols. This is a real semantic loss.
- `AlgebraExpression.function` accepts one argument only, so it cannot encode `logBase(2, 8)` or general multi-argument functions.
- There is no direct `AlgebraRelation`/equation-to-Expr adapter result; current Plane command paths convert expression sides separately where needed.
- Unknown functions are representable as `.custom`, but no adapter failure/diagnostic channel exists.

Assessment: `toSemanticExpr()` is suitable as the current temporary compatibility entry for the simple recursive `AlgebraExpression` subset, but not yet as the final formal adapter contract. P0.5-B2 should add an explicit adapter/diagnostic boundary and handle reserved constants and multi-argument semantic functions before migrating Plane execution.

## 11. Graphing Consistency

The new tests confirm:

- An explicit `x² + 1` sampled through `ExplicitFunctionSampler2D` matches direct `ExprEvaluator` values at every produced sample point within `1e-10`.
- `sqrt(x)` over a range containing negative values produces an `ExprEvaluator` square-root domain issue directly and an `evaluationUndefined` sampling issue in Graphing.

This is a MathCore-level consistency baseline. It does not prove Plane legacy sampling equivalence, because Plane legacy sampling still calls `AlgebraEvaluator`.

## 12. Plane Production Call Paths

The current production legacy calls remain:

- `eMathica/eMathica/CalculatorModules/Plane/Services/PlaneLegacyExplicitSampling.swift:80` — explicit sampling calls `AlgebraEvaluator.evaluate`.
- `eMathica/eMathica/CoreHome/Preview/ProjectPreviewRenderer.swift:875-878` — implicit preview evaluation calls `AlgebraEvaluator.evaluate` on relation sides.

Additional legacy callers include Plane draft preview, hit testing, and object rendering through the legacy sampling service. The semantic path remains:

```text
editorASTData / EditorState
  -> MathNodeSemanticLowering
  -> Expr
  -> GraphClassifier / ExprEvaluator / Graphing samplers
```

Therefore B1 found no new evaluator implementation, but it confirms the existing two-path problem rather than resolving it.

## 13. Unresolved P0 / P1 Issues

- **P0:** Plane production still has two numeric evaluators with different function and error semantics.
- **P0:** `AlgebraExpression.symbol("pi")`/`"e"` cannot be safely migrated through the current bridge without preserving constant semantics.
- **P1:** The Algebra model cannot represent multi-argument functions, blocking direct equivalence for `logBase` and future function registry work.
- **P1:** Algebra failure remains `nil`, while Expr failure is structured.
- **P1:** Exact/approximate/unevaluated semantics remain unimplemented; this round intentionally did not change them.
- **P1:** App-level Plane integration tests could not be run as part of this round because the existing eMathica test target has unrelated compile failures in FormulaKeyboard and thumbnail types. MathCore Graphing baseline did run.

## 14. Decision for P0.5-B2

**Not Ready for broad P0.5-B2 production migration.**

The core numeric baseline is ready, and the next implementation direction is confirmed: introduce a single explicit `AlgebraExpression → Expr` compatibility adapter and eventually make legacy evaluation delegate to the Expr path. However, the minimum gates below remain:

1. Define adapter behavior for `pi`/`e` reserved constants.
2. Decide how multi-argument functions enter the semantic model; do not fake `logBase` as unary.
3. Add adapter diagnostics or an explicit documented failure policy for unsupported conversion.
4. Execute Plane integration equivalence tests after the unrelated app test-target compilation issue is isolated or repaired in a separate maintenance change.

P0.5-B2 may begin with adapter design and package-level tests, but should not yet switch Plane production execution or make `AlgebraEvaluator` delegate.

## 15. Validation

| Command / target | Result |
|---|---|
| `swift test` in `SharedLibraries/EMathicaMathCore` | passed; 352 tests / 10 suites, including 17 new B1 tests |
| `swift test` in `SharedLibraries/EMathicaMathInputKit` | passed; 118 tests |
| `swift test` in `SharedLibraries/EMathicaWorkspaceKit` | passed; 92 tests |
| `xcodebuild -project eMathica.xcodeproj -scheme eMathica -destination 'generic/platform=iOS Simulator' -derivedDataPath /private/tmp/eMathicaP05B1DD CODE_SIGNING_ALLOWED=NO build` | passed; `BUILD SUCCEEDED` |
| app targeted tests | not run in this round; existing test-target compilation issue remains documented in P0.5-A |

The first unprivileged `swift test` attempt was blocked by inaccessible SwiftPM/Clang cache directories. The same command was rerun with cache access and passed. The Debug build emitted an existing AppIntents metadata warning (`No AppIntents.framework dependency found`) and an existing destination note; neither is caused by the new test files. No new warning from the B1 tests was observed.

## 16. Repository Changes

- Added `EvaluatorContractTests.swift`.
- Added `AlgebraExpressionSemanticAdapterTests.swift`.
- Added this phase document.
- No production source changed.
- No Plane, Graphing, Workspace, MathInput, FormulaDisplay, or FormulaKeyboard production path changed.
- Existing FormulaKeyboard changes were not touched.
- Existing `Documentation/plot-sampling-audit/` was not touched.
- No files were staged.
- No commit and no push were performed.

