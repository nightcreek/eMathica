# eMathica CAS P0.5-B2 — Diagnostic Semantic Adapter

本阶段建立旧 `AlgebraExpression`/`AlgebraRelation` 到 `Expr` 的单向诊断适配层。没有切换 Plane 生产调用路径，没有修改任何 evaluator，也没有删除旧 Algebra API。

## 1. Workspace Baseline

本轮重新执行了 `git status --short`、`git branch --show-current`、`git rev-parse HEAD`、`git rev-parse --abbrev-ref --symbolic-full-name @{u}`、`git rev-list --left-right --count HEAD...@{u}` 和 `git log -1 --oneline`。

| Repository | Branch | HEAD | Upstream | HEAD...upstream | Working tree |
|---|---|---|---|---|---|
| `SharedLibraries` | `main` | `1dac632b57218e3f205399eb67a70e71b7c12e4a` | `origin/main` | `2 0` | dirty；FormulaKeyboard 修改/新增文件，以及未跟踪 `EMathicaMathCore/Tests/EMathicaMathCoreTests/SamplingExperiments/` |
| `eMathica` | `main` | `0cebc5456599ab0b5fcc342d32828a54e72a61d1` | `origin/main` | `1 0` | dirty；未跟踪 `Documentation/cas-audit/`、`Documentation/plot-sampling-audit/`、`Documentation/plot-sampling-experiments/` |

SharedLibraries 的 HEAD 相比 B1 记录前进到 Formula Keyboard explicit grid layouts 提交；该变化来自外部并发工作，本阶段未创建、清理或覆盖。新增的 SamplingExperiments 与 plot-sampling-experiments 也未触碰。

## 2. Scope

本阶段只处理：

- `AlgebraExpression → Expr` 诊断转换。
- `AlgebraEquation` 和当前 `AlgebraRelation` 的关系转换。
- 常量、变量、函数、数字、运算节点的转换规则。
- unsupported、invalid、路径和函数元数据。
- 旧 `toSemanticExpr()` 的兼容委托。

本阶段没有处理：

- Plane、`ProjectPreviewRenderer`、Graphing 或 `AlgebraEvaluator` 生产调用路径。
- `ExprEvaluator`、`EvaluationIssue` 或采样逻辑。
- MathInput lowering、FormulaDisplay、FormulaKeyboard、Workspace command 或持久化 schema。
- 多参数 Algebra 函数、精确有理数、矩阵、向量、积分或其他 CAS 功能。

## 3. Existing Adapter Assessment

原有适配器位于 `AlgebraExpression.swift` 的 `AlgebraExpression.toSemanticExpr() -> Expr` 扩展中。它是递归和单向的，但：

- 将整数外观的 `Double` 猜测为 `Expr.integer`。
- 将 `pi`、`e` 转换为普通 symbol。
- 通过 `MathFunction(name)` 直接映射，导致 Algebra 的 `log` 变成 Expr `.log`，而 ExprEvaluator 会将单参数 `.log` 判为 ambiguous。
- 未提供关系转换。
- 未提供失败结果或路径。
- 未知函数变成 `.custom(name)`，无法区分“未知函数”和合法自定义函数。

本阶段将递归逻辑移入 `AlgebraSemanticAdapter.swift`，旧扩展只作为兼容 API 委托正式诊断 API。

## 4. Chosen Conversion API

正式 API：

```swift
public enum AlgebraSemanticConversionResult: Equatable, Sendable {
    case expression(Expr)
    case unsupported(AlgebraSemanticConversionIssue)
    case invalid(AlgebraSemanticConversionIssue)
}

extension AlgebraExpression {
    public func toSemanticExprResult() -> AlgebraSemanticConversionResult
}

extension AlgebraEquation {
    public func toSemanticExprResult() -> AlgebraSemanticConversionResult
}

extension AlgebraRelation {
    public func toSemanticExprResult() -> AlgebraSemanticConversionResult
}
```

选择三态 enum 而不是 `Result<Expr, Error>`，原因是本阶段需要稳定地区分“当前旧模型或语义不支持”和“输入值/结构非法”，同时避免引入异常或通用 diagnostics framework。结果和 issue 均为 `Equatable`、`Sendable`；没有 UI、本地化文本、parser 或 evaluator 依赖。

适配器只返回第一个确定性的嵌套失败，不累积多个 issue。这样保持实现轻量，并确保相同输入得到相同 issue 路径。

## 5. Conversion Result and Issue Model

`AlgebraSemanticConversionIssue` 包含：

- `kind: AlgebraSemanticConversionIssueKind`
- `path: String`
- `functionName: String?`
- `argumentCount: Int?`
- `detail: String`

当前 issue kind：

| Kind | 当前触发场景 |
|---|---|
| `unsupportedFunction` | `lg`、未知函数或适配器没有明确映射的函数 |
| `unsupportedFunctionArity` | 单参数 Algebra function 节点试图表示 `logBase` |
| `unsupportedRelation` | 为未来关系扩展保留；当前 `AlgebraRelation` 的 expression/equation 均可转换 |
| `invalidExpressionStructure` | 空函数名称等结构错误 |
| `unsupportedConstant` | 为未来常量节点保留；当前 Algebra 仅用 symbol 表示 `pi/e` |
| `unsupportedNode` | 为未来旧节点扩展保留 |
| `semanticInformationLoss` | 为无法安全表达的语义保留；本阶段通过明确 unsupported 避免静默丢失 |
| `internalInvariantViolation` | 为核心不变量破坏保留 |
| `nonFiniteNumber` | `NaN`、正负 `Infinity` |
| `invalidVariableName` | 空或全空白变量名 |

路径示例：

```text
root
root.terms[1]
root.right
root.right.arguments[0]
```

当前函数自身不支持时，issue 指向函数节点，例如 `root.right`；参数内部失败时，路径继续指向 `root.right.arguments[0]`。

## 6. Number Conversion Rules

适配器规则：

- 所有有限 `Double` 转换为 `Expr.real(Double)`。
- 不根据 `2.0` 的数值外观恢复 `Expr.integer`。
- 不推断 `Expr.rational`。
- `-0.0` 保留为 `Expr.real(-0.0)`，包括符号位。
- `NaN`、正 `Infinity`、负 `Infinity` 返回 `.invalid(.nonFiniteNumber)`。
- 不执行求值、舍入、规范化或有理化。

这反映 AlgebraExpression 的真实事实：它只有 `Double`，没有原始 token、整数/小数类别或 exact provenance。

## 7. Constant Conversion Rules

当前 `Expr` 有独立的 `.constant(MathConstant)` 节点，因此：

```text
AlgebraExpression.symbol("pi") → Expr.constant(.pi)
AlgebraExpression.symbol("e")  → Expr.constant(.e)
```

匹配是大小写敏感的，与现有 `AlgebraEvaluator` 保留名称一致。`Pi`、`E` 和其他名称仍然按普通变量处理。

限制：旧 Algebra 模型无法区分“用户变量名为 pi/e”和“内建常量 pi/e”。因此本适配器采用现有 Algebra 语义的保留名称规则，不声称恢复不存在的变量 identity。测试覆盖了内建 `pi/e`；同名用户变量的无损区分仍是旧源模型无法表达的限制。

## 8. Variable Conversion Rules

普通 Algebra symbol 转换为：

```swift
Symbol(name: name, role: .variable, namespace: .userDefined)
```

规则：

- 同名字符串在同一次或不同次转换中得到相等、稳定的 `Symbol`。
- 不使用全局可变 registry。
- 不尝试恢复 Algebra 不具备的 role、namespace 或源 identity。
- Unicode 名称保留。
- 大小写敏感，`x` 与 `X` 是不同 symbol。
- 空或全空白名称返回 `.invalid(.invalidVariableName)`。
- `pi`、`e` 先按内建常量处理，不作为变量。

测试覆盖重复变量、不同变量、Unicode、大小写、空名称和空白名称。

## 9. Function Mapping

适配器使用显式映射，不依赖 enum raw value：

| Algebra function name | Expr function | Result |
|---|---|---|
| `sqrt` | `.sqrt` | supported |
| `exp` | `.exp` | supported |
| `ln` | `.ln` | supported |
| `log` | `.ln` | supported with explicit semantic correction |
| `sin` | `.sin` | supported |
| `cos` | `.cos` | supported |
| `tan` | `.tan` | supported |
| `abs` | `.abs` | supported |
| `floor` | `.floor` | supported by semantic model; numeric Algebra evaluator did not support it |
| `ceil` | `.ceil` | supported by semantic model; numeric Algebra evaluator did not support it |
| `lg` | — | unsupported function; source evaluator/model baseline does not support it |
| `logBase` | — | unsupported arity; Algebra function node has one argument |
| unknown name | — | unsupported function |

`Algebra log(x)` 明确映射为 `Expr.ln(x)`，避免生成 ExprEvaluator 的 ambiguous `.log`。本阶段没有修改任何 evaluator 的 `log` 行为。

## 10. Operator Mapping

所有现有 Algebra 运算节点均递归映射：

| Algebra node | Expr node |
|---|---|
| `number(Double)` | `real(Double)` |
| `add([..])` | `add([..])` |
| `multiply([..])` | `multiply([..])` |
| `divide(lhs, rhs)` | `divide(numerator: lhs, denominator: rhs)` |
| `power(base, exponent)` | `power(base: base, exponent: exponent)` |
| `function(name, argument)` | explicit function mapping plus one argument |

适配器不简化、不规范化、不求值、不 canonicalize。`x + 0` 保持为对应的 add 结构；任何结构归一化仍属于 CASCore 的其他职责。

## 11. Relation Mapping

当前 `AlgebraRelation` 真实定义只有：

```swift
case expression(AlgebraExpression)
case equation(AlgebraEquation)
```

因此当前关系适配规则是：

```text
AlgebraRelation.expression(expr) → converted Expr
AlgebraRelation.equation(left, right) → Expr.equation(left: ..., right: ...)
```

当前 AlgebraRelation 没有不等式 operator，因此没有伪造 less/greater relation。左右侧转换失败时，保留失败分类并返回对应路径，例如 `root.right`。

## 12. Unsupported Semantics

本阶段明确返回 unsupported 或 invalid，而不是：

- 返回 nil 丢失原因。
- 替换为未知 symbol。
- 替换为零。
- 跳过失败子节点。
- 回退到 LaTeX/字符串解析。
- 调用 AlgebraEvaluator 猜测结果。

源模型本身不可表达的多参数函数（例如 `logBase(2, 8)`）不通过伪造 unary 节点解决。当前 AlgebraRelation 只支持 equation，因此不扩展完整不等式系统。

## 13. Failure Propagation

递归转换按稳定顺序处理：从左到右、从外层到内层。第一个失败直接向上传播，issue 不会被压缩为 nil。

例如：

```text
AlgebraRelation.equation(
  left: .symbol("x"),
  right: .function("lg", .number(100))
)
```

返回：

```text
unsupported
kind: unsupportedFunction
path: root.right
functionName: lg
argumentCount: 1
```

## 14. Compatibility Strategy for `toSemanticExpr()`

旧 API 仍保持签名：

```swift
func toSemanticExpr() -> Expr
```

本阶段选择“保留并委托”：

- 成功时直接返回 `toSemanticExprResult()` 的 `Expr`。
- 失败时返回 `.unknown("algebra-conversion:<kind>:<path>")`，保留稳定诊断标记。
- 不返回 nil，不替换为普通 symbol，不调用 evaluator。

这样避免长期存在两套递归转换实现。旧 API 的失败仍受非可选返回类型限制；Plane 迁移前应改用结构化 `toSemanticExprResult()`。P0.5-B3 不得把 `.unknown` 当成可执行表达式。

## 15. Tests Added

主要修改：

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraSemanticAdapter.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraExpression.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/AlgebraExpressionSemanticAdapterTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/MathFunctionStringTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/EvaluatorContractTests.swift`

新增/扩展测试覆盖：

- number、`-0.0`、有限/非有限数字。
- `pi/e` 常量。
- 变量 role/namespace、重复变量、Unicode、大小写、空名称。
- 递归运算和确定性。
- `sqrt`、`exp`、`ln`、`log`、三角、`abs`、`floor`、`ceil`。
- `log → ln` 的语义修正。
- unsupported function、unsupported arity。
- AlgebraEquation / AlgebraRelation。
- 嵌套失败路径。
- 旧 `toSemanticExpr()` 的兼容返回。

本阶段没有新增独立关系测试文件，因为关系用例数量仍适合放在现有 adapter test target 中。

## 16. Validation

| Command / target | Result |
|---|---|
| `swift test` in `SharedLibraries/EMathicaMathCore` | passed; 369 tests / 11 suites |
| B2 adapter tests | passed; 10 adapter tests total, including 4 new B2 cases plus updated B1 cases |
| `swift test` in `SharedLibraries/EMathicaMathInputKit` | passed; 118 tests |
| `swift test` in `SharedLibraries/EMathicaWorkspaceKit` | passed; 92 tests |
| `xcodebuild -project eMathica.xcodeproj -scheme eMathica -destination 'generic/platform=iOS Simulator' -derivedDataPath /private/tmp/eMathicaP05B2DD CODE_SIGNING_ALLOWED=NO build` | passed; `BUILD SUCCEEDED` |
| app targeted tests | not run; existing unrelated app test-target compilation issue remains outside B2 scope |

MathCore 编译输出包含既有的 `public` modifier/access-level warnings，WorkspaceKit 也包含既有访问修饰符 warnings；未发现由本适配器引入的新 warning。Debug build 仍报告既有 AppIntents metadata warning：`No AppIntents.framework dependency found`。

当前 MathCore 的 369 tests 包含外部并发加入的 13 个 SamplingExperiments 测试。B2 本阶段在既有 adapter test 文件中新增 4 个测试，并更新了既有 B1/兼容断言；这 13 个并发测试不计入 B2 新增数。

## 17. Remaining Migration Blockers

### P0

- Plane 尚未使用结构化适配结果；旧 `toSemanticExpr()` 失败时只能返回 `.unknown`。
- Plane 生产表达式的全量函数/关系范围尚未通过 app-level integration test 证明。

### P1

- `AlgebraExpression` 仍无法表达多参数函数。
- Algebra 变量仍无法表达同名不同 namespace/role 的源 identity。
- exact / approximate / unevaluated 仍未统一。
- `AlgebraEvaluator` 仍返回 `Double?`，尚未委托 `ExprEvaluator`。

## 18. Ready / Not Ready for P0.5-B3

结论：**Not Ready for P0.5-B3 production delegation**。

已满足：

- 适配器位于 MathCore 最低公共核心层。
- 转换是单向、递归、确定性的。
- `pi/e` 不再丢失内建常量语义。
- Algebra `log` 明确转为 Expr `ln`。
- unsupported 与 invalid 已结构化区分。
- 当前 AlgebraExpression / AlgebraRelation 节点均有明确结果或限制说明。
- MathCore、MathInputKit、WorkspaceKit 测试和 Debug build 通过。

仍不满足：

- Plane 当前生产表达式尚未通过端到端适配等价测试。
- 旧 API 的不可选返回仍会把失败包装为 `.unknown`，不能作为 B3 的最终执行入口。
- 多参数函数源模型缺口仍存在。
- app targeted tests 受无关现有测试编译问题影响，尚未验证 Plane 集成。

因此 B3 可以开始做 delegation 设计和隔离的 adapter-backed evaluator prototype，但不能直接切换所有 Plane 生产路径。

## 19. Files Changed

### Production files

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraSemanticAdapter.swift` — 新增诊断适配器与 issue/result 模型。
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraExpression.swift` — 移除重复旧转换实现，保留模型定义；兼容扩展由新适配器提供。

### Test files

- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/AlgebraExpressionSemanticAdapterTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/MathFunctionStringTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/EvaluatorContractTests.swift`

### Documentation

- `eMathica/Documentation/cas-audit/CAS_P0.5_DiagnosticSemanticAdapter.md`

## 20. Repository Changes

- 未修改 `AlgebraEvaluator`。
- 未修改 `ExprEvaluator`。
- 未修改 Plane 或 `ProjectPreviewRenderer`。
- 未修改 Graphing、Workspace、MathInput、FormulaDisplay 或 FormulaKeyboard。
- 未触碰 FormulaKeyboard 并发修改。
- 未触碰 plot sampling audit 或 plot sampling experiments。
- 未提交、未推送、未暂存无关文件。

建议未来独立提交边界：

```text
CAS P0.5-B2: add diagnostic Algebra-to-Expr semantic adapter
```
