# eMathica CAS P0.5-B3-A — Structured Algebra Evaluation Facade

## 1. Workspace Baseline

本阶段基于当前 HEAD 和实际代码执行。两个仓库均存在此前或并行工作的 dirty 内容；本轮没有清理、覆盖、reset、stash、restore、checkout、commit 或 push。

| Repository | Branch | HEAD | Upstream | Ahead / behind | Working tree |
|---|---|---|---|---|---|
| SharedLibraries | `main` | `f8e4055cc550a3ea5609f0b999399c56dbd6f847` | `origin/main` | 7 / 0 | dirty |
| eMathica | `main` | `288677d182062523d061b4bd586a3c5d042e90b2` | `origin/main` | 5 / 0 | dirty |

SharedLibraries 中既有 `AlgebraExpression.swift`、`MathFunctionStringTests.swift` 修改，以及 CAS 前序 adapter/contract 测试和 FormulaKeyboard 并行文件；eMathica 中有 plot-sampling 文档归档/新增文件和既有 `PlaneCommandHandler.swift` 修改。本阶段没有触碰这些并发内容。

## 2. Scope

本阶段建立独立的结构化数值求值 facade：

```text
AlgebraExpression
  -> AlgebraExpression.toSemanticExprResult()
  -> Expr
  -> [String: Double] legacy environment adapter
  -> EvaluationEnvironment
  -> ExprEvaluator
  -> AlgebraEvaluationResult
```

本阶段明确不做：

- 不修改 `AlgebraEvaluator.evaluate(...)` 的实现或签名；
- 不让 `AlgebraEvaluator` 调用 facade；
- 不迁移 Plane、Graphing sampler 或 preview；
- 不修改 `ExprEvaluator`、FormulaDisplaySwiftUI、FormulaKeyboard、SamplingExperiments 或 package 配置；
- 不实现简化、方程求解、精确算术或新的函数能力。

## 3. Facade Architecture

新增 `AlgebraEvaluationFacade` 是一个无 UI、无 parser、无字符串往返、无全局状态的值类型。它只接受 `AlgebraExpression`，不接受 `AlgebraRelation`、equation 或显示文档。

facade 只调用正式诊断入口 `toSemanticExprResult()`。它不调用旧的 `toSemanticExpr()`，不创建 `.unknown`，也不回退到 `AlgebraEvaluator`。

`ExprEvaluator` 当前未声明 `Sendable`，因此 facade 只保存 `EvaluationOptions`，在求值调用中创建 evaluator；facade 本身仍为 `Sendable`，且不引入共享可变状态。

## 4. Public/Internal API Decision

真实 API：

```swift
public struct AlgebraEvaluationFacade: Sendable {
    public init(options: EvaluationOptions = .init())
    public func evaluate(
        _ expression: AlgebraExpression,
        variables: [String: Double] = [:]
    ) -> AlgebraEvaluationResult
}
```

结果和边界错误为 public，因为返回值跨越 MathCore 的 Algebra compatibility API；环境适配器和 Symbol 工厂保持 internal：

- `internal enum AlgebraEvaluationEnvironmentAdapter`
- `internal enum AlgebraSemanticSymbolFactory`

## 5. AlgebraEvaluationResult

```swift
public enum AlgebraEvaluationResult: Equatable, Sendable {
    case value(Double)
    case conversionFailure(AlgebraSemanticConversionIssue)
    case evaluationFailure(AlgebraEvaluationIssue)
}
```

`AlgebraEvaluationIssue` 不复制 `EvaluationIssue` 层级，只包装已有 evaluator issue，并补充 facade 边界独有的非有限变量错误：

```swift
public enum AlgebraEvaluationIssue: Equatable, Sendable {
    case nonFiniteVariable(name: String)
    case evaluator(EvaluationIssue)
}
```

这样可以区分转换阶段与求值阶段，并保留 `EvaluationIssue.kind`、`EvaluationIssue.message`。例如 `missingVariable`、`divisionByZero`、`squareRootOfNegative`、`ambiguousLogBase`、`unsupportedExpression` 和 `nonFiniteResult` 不会被压缩为字符串或 `nil`。

## 6. Conversion Failure Mapping

| Adapter result | Facade result | 是否继续求值 |
|---|---|---|
| `.expression(expr)` | 内部继续 | 是 |
| `.unsupported(issue)` | `.conversionFailure(issue)` | 否 |
| `.invalid(issue)` | `.conversionFailure(issue)` | 否 |

已覆盖：

- unsupported function：`lg`；
- unsupported arity：由已有 adapter contract 覆盖 `logBase`；
- non-finite number；
- invalid variable name；
- nested conversion path；
- `.unknown` 不由 facade 产生。

转换失败不会创建未知节点、不会调用 evaluator、不会返回零、NaN、Infinity，也不会重新解析字符串。

## 7. Evaluation Failure Mapping

facade 对 `ExprEvaluator` 的映射为：

| `EvaluationIssue.kind` | Facade result |
|---|---|
| `missingVariable` | `.evaluationFailure(.evaluator(issue))` |
| `divisionByZero` | `.evaluationFailure(.evaluator(issue))` |
| `squareRootOfNegative` | `.evaluationFailure(.evaluator(issue))` |
| `logarithmOfNonPositive` | `.evaluationFailure(.evaluator(issue))` |
| `tangentUndefined` | `.evaluationFailure(.evaluator(issue))` |
| `invalidPower` | `.evaluationFailure(.evaluator(issue))` |
| `ambiguousLogBase` | `.evaluationFailure(.evaluator(issue))` |
| `invalidLogBase` | `.evaluationFailure(.evaluator(issue))` |
| `unsupportedExpression` | `.evaluationFailure(.evaluator(issue))` |
| `nonFiniteResult` | `.evaluationFailure(.evaluator(issue))` |

当前 `ExprEvaluator` 将未知函数、错误 arity 和不可直接求值结构归入 `unsupportedExpression`，facade 保留该既有 issue，不伪造第二套函数错误枚举。

## 8. Variable Environment Adaptation

`AlgebraEvaluationEnvironmentAdapter` 把 `[String: Double]` 转换为 `[Symbol: Double]`，并与 semantic adapter 共同使用：

```swift
Symbol(
    name: legacyName,
    role: .variable,
    namespace: .userDefined
)
```

因此：

- 大小写敏感：`x` 与 `X` 是不同 Symbol；
- Unicode 名称保留；
- 重复变量名不可能在 Dictionary 中产生不确定覆盖；
- 不依赖 `EvaluationEnvironment.value(for:)` 的 name fallback；
- 不使用全局注册表或缓存。

非有限变量值在进入 `EvaluationEnvironment` 前被拒绝：`.nan`、`infinity` 和 `-infinity` 均返回 `.nonFiniteVariable(name:)`。

## 9. Constant Semantics

当前 `AlgebraExpression` 只有 `.symbol(String)`，没有独立 constant case。旧模型和 adapter 都将精确拼写的 `symbol("pi")`、`symbol("e")` 视为保留常量：

```text
Algebra symbol("pi") -> Expr.constant(.pi)
Algebra symbol("e")  -> Expr.constant(.e)
```

变量字典中的 `"pi"` 或 `"e"` 不会覆盖这两个常量。当前 legacy 模型无法表达“普通变量但名字正好是 pi/e”；这是既有模型限制，不通过环境字典强行改变。

## 10. Log Semantics

adapter 既有规则继续生效：

```text
Algebra function("log", x) -> Expr.function(.ln, [x])
Algebra function("ln", x)  -> Expr.function(.ln, [x])
```

因此 `log(1)` 为 0，`log(e)` 为 1，正定义域值与 `Foundation.log` 一致；`log(0)` 和 `log(-1)` 通过 `ExprEvaluator` 返回 `logarithmOfNonPositive`。facade 不生成单参数 ambiguous `.log`，也没有修改 `ExprEvaluator` 的 `.log` 规则。

## 11. Non-Finite Input Policy

所有 legacy variable bindings 必须有限。输入校验在 semantic conversion 和 evaluator 之前完成：

```text
NaN / +Infinity / -Infinity -> evaluationFailure(nonFiniteVariable)
```

结果不会是 `.value(NaN)`、`.value(Infinity)`，也不会静默返回 nil 或 crash。

## 12. Non-Finite Result Policy

`.value(Double)` 是边界不变量，只允许有限值。当前 `ExprEvaluator` 已将 overflow、无穷和 NaN 转成 `.nonFiniteResult`；facade 仍在返回边界再次验证有限性。

例如 `exp(1000)`：

```text
legacy AlgebraEvaluator -> +Infinity
structured facade       -> evaluationFailure(.evaluator(.nonFiniteResult))
```

本阶段不实现未来 B3-D 的 `Double?` legacy projection；旧 evaluator 仍保持原行为。

## 13. Shadow Comparison Corpus

新增 `AlgebraEvaluationShadowComparisonTests.swift`，包含 21 个合法 legacy 样本，覆盖：

- number、negative literal、variable、Unicode variable；
- add/multiply，包括空 add/multiply；
- divide、power、nested arithmetic；
- sqrt、exp、ln、log、sin、cos、tan、abs；
- pi、e；
- floor、ceil 作为已知差异。

新增 `AlgebraEvaluationFacadeTests.swift` 包含 10 个测试，覆盖递归求值、Symbol identity、常量优先级、log、转换错误、求值错误、非有限输入/输出、有限边界值和 relation boundary。

## 14. Equivalent Behaviors

下列样本均通过 legacy 与 facade 的数值比较，容差为 `1e-10`：

- 有限数值和负数值；
- 普通变量、Unicode 变量和大小写敏感变量；
- 加法、乘法、除法、幂和嵌套表达式；
- `sqrt`、`exp`、`ln`、`log`、三角函数、`abs`；
- `pi` 与 `e`。

这证明的是 B3-A compatibility corpus 的数值一致性，不是 Plane 生产路径迁移证明。

## 15. Intentional Differences

| Case | Legacy | Facade | 分类 |
|---|---|---|---|
| division by zero | `nil` | structured `divisionByZero` | 错误模型改进 |
| `sqrt(-1)` | `nil` | structured domain issue | 错误模型改进 |
| missing variable | `nil` | structured `missingVariable` | 错误模型改进 |
| `exp(1000)` | `Infinity` | structured `nonFiniteResult` | 非有限值 containment |
| `lg(100)` | `nil` | conversion `unsupportedFunction` | adapter vocabulary boundary |
| `floor/ceil` | `nil` | finite value | semantic capability difference |

`log(x)` 不是差异：legacy 和 facade 都按自然对数计算，但 facade 通过 `.ln` 明确表达该语义。

## 16. Relation Boundary

本 facade 的输入边界只有 `AlgebraExpression`。`AlgebraRelation`/equation 的 semantic conversion 仍由 adapter 提供，但关系求值属于 GraphIntent、preview 或 solver 边界，不在 B3-A 引入。

这样避免把 equation 当作一个 `Double` 表达式，也避免把 solver 逻辑下沉到数值 facade。

## 17. Files Changed

### Production

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraEvaluationFacade.swift`
  - 新增 `AlgebraEvaluationFacade`、`AlgebraEvaluationResult`、`AlgebraEvaluationIssue` 和 environment adapter。
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraSemanticAdapter.swift`
  - 仅新增共享 internal `AlgebraSemanticSymbolFactory`，并让既有转换使用它；未新增第二套 adapter。

### Tests

- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/AlgebraEvaluationFacadeTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/AlgebraEvaluationShadowComparisonTests.swift`

既有 dirty 的 `AlgebraExpression.swift`、`MathFunctionStringTests.swift`、adapter tests、contract tests 和并行 FormulaKeyboard 文件未被本阶段修改。

### Documentation

- `eMathica/Documentation/cas-audit/CAS_P0.5_StructuredAlgebraEvaluationFacade.md`

### Package configuration

无修改。未新增 target、product、依赖或 package 配置。

## 18. Validation

### SharedLibraries

| Command / target | Result |
|---|---|
| `swift build` in `SharedLibraries/EMathicaMathCore` | passed |
| `swift test --filter AlgebraEvaluationFacadeTests` | 10 passed |
| `swift test --filter AlgebraEvaluationShadowComparisonTests` | 2 passed |
| `swift test --filter EvaluatorContractTests` | 12 passed |
| `swift test --filter AlgebraExpressionSemanticAdapterTests` | 11 passed |
| full `swift test` in MathCore | 388 tests / 13 suites passed |
| full `swift test` in MathInputKit | 118 tests passed |
| full `swift test` in WorkspaceKit | 92 tests passed |

MathCore complete test count increased from the previous 376/11 baseline because current HEAD/worktree contains additional test suites; the complete current run is 388/13 and passed.

### eMathica

| Command / target | Result |
|---|---|
| generic iOS Simulator Debug `xcodebuild build` | `BUILD SUCCEEDED` |
| targeted Plane/Graph/Evaluation `xcodebuild test` | failed before XCTest execution during test-target compilation |
| `git diff --check` | passed in both repositories |

当前 App 定向测试的实际编译错误包括：

- `MathKeyboardVisualMetrics` 缺失多个 opacity 成员；
- `ProjectThumbnailImageLoader` 和 `PlatformThumbnailImage` 不存在；
- `MathKeyboardStyle` 相关类型推断错误。

同时仍出现既有 dependency-scan warnings：FormulaDisplayCore/Vendor、MathInputCore/Vendor/Core 依赖声明，以及 `No AppIntents.framework dependency found`。这些错误/警告发生在本阶段未修改的并发或既有 App/Test 表面；没有把它们归类为 facade 回归，也没有尝试修复。

## 19. Remaining Risks

- `AlgebraEvaluator` 仍是 Plane 生产路径使用的旧递归 evaluator；本阶段没有委托，因此 compatibility facade 尚未改变生产行为。
- legacy `AlgebraExpression` 的 `Double` 数值节点无法恢复整数/有理数来源。
- `pi/e` 同名普通变量无法由当前 Algebra 模型表达。
- floor/ceil 等函数存在 legacy 与 semantic vocabulary 差异，B3-D 前必须保留 golden corpus。
- App 定向测试 target 当前不能编译，Plane 生产等价性仍未得到 App gate 证明。
- facade 目前只接受数值 `AlgebraExpression`，不处理 relation/equation。

## 20. Ready / Not Ready for B3-B

**B3-A facade implementation: Ready.**

已满足：

- 使用 diagnostic adapter；
- 不调用 `toSemanticExpr()`；
- 不生成 `.unknown`；
- 环境 Symbol identity 明确且不依赖 name fallback；
- pi/e 和 log → ln 有测试；
- 非有限输入和输出结构化失败；
- 合法样本 shadow comparison 通过；
- facade result 不暴露 NaN/Infinity；
- MathCore、MathInputKit、WorkspaceKit 测试通过；
- generic Debug build 通过；
- 旧 AlgebraEvaluator、ExprEvaluator 和 Plane 未修改。

**B3-B internal delegation: Not Ready for production switch.**

阻塞项是 App/Test target 当前编译失败，以及 floor/ceil 等已知 vocabulary 差异尚未在 Plane 行为层验证。下一阶段可以在 MathCore 内继续准备 delegation projection 和差异清单，但不能在没有 Plane validation gate 的情况下切换生产调用路径。

## 21. Repository Changes

- 修改 `AlgebraEvaluator`：否。
- 修改 `ExprEvaluator`：否。
- 修改 Plane：否。
- 修改 SamplingExperiments：否。
- 修改 FormulaDisplaySwiftUI：否。
- 触碰 FormulaKeyboard：否；并行 dirty 文件保持原样。
- 新增 facade production code：是。
- 新增 facade/shadow tests：是。
- 新增 CAS 文档：是。
- 修改 package configuration：否。
- commit：否。
- push：否。
