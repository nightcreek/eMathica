# CAS P0.5 — Structured Runtime Value Environment

## 1. Scope

本轮收口 CAS 求值环境，不迁移 `AlgebraEvaluator`，不修改 Graphing 采样器，也不把运行时绑定写入 CAS 请求的持久化结构。

目标是让 `CASEvaluator` 能在结构化环境中消费 exact、approximate 和 unevaluated 值，而不是只能通过 substitution 预先改写表达式。

## 2. New Contract

实现位置：

```text
SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CASEvaluationEnvironment.swift
```

核心类型：

```swift
CASEvaluationEnvironment.values: [Symbol: CASValue]
CASValueResolution
```

支持三类运行时绑定：

```text
x -> exact(2)
x -> approximate(1.5)
x -> unevaluated(sqrt(2))
```

环境只承担运行时值，不承担符号声明。`SymbolEnvironment` 仍负责声明、角色和未知符号规范化。

## 3. Resolution Rules

解析顺序与旧 `EvaluationEnvironment` 保持兼容：

1. 完整 `Symbol` identity 精确匹配；
2. 同名且唯一时允许 name fallback；
3. 同名多候选时返回 `ambiguous`；
4. 没有绑定时保留原符号为 `unevaluated`。

因此，未绑定变量不是错误；多个可能绑定则是结构化错误，避免静默选错变量。

## 4. Execution Boundary

`CASOperationRequest` 仍只包含可编码的表达式和操作参数。运行时环境通过 dispatcher 的执行重载注入：

```text
CASOperationRequest
  + CASEvaluationEnvironment
  -> CASOperationDispatcher.execute
  -> CASEvaluator.evaluate(expression, environment:)
```

Workspace 同样通过 `WorkspaceCASOperationService.execute(..., environment:)` 传入环境。这样运行时状态不会污染持久化请求，也不需要 FormulaDisplay 或 SwiftUI 类型。

## 5. Semantics

示例：

```text
x + 1/3, {x -> exact(2)}
→ 2 + 1/3
→ 7/3
```

```text
2x, {x -> approximate(1.5)}
→ 3.0
```

绑定值仍经过 `CASEvaluator` 的递归运算，因此外层运算继续遵守 exact/approximate/unevaluated 分类和 derivation step 规则。

## 6. Diagnostics

环境相关错误不会转换为 `nil`：

- 同名多绑定：`ambiguousSymbolBinding`；
- 非有限 approximate 绑定：`nonFiniteEvaluation`；
- 缺失绑定：保留为 unevaluated，不制造“未定义变量”错误。

这与 `ExprEvaluator` 的 numeric 环境语义保持区分：旧环境的缺失变量仍返回 `EvaluationIssue.missingVariable`，因为它面向必须得到 `Double` 的 Graphing/数值路径。

## 7. Tests

新增测试：

- `CASOperationDispatcherTests.testEvaluateOperationConsumesExactRuntimeEnvironmentWithoutSubstitution`
- `CASOperationDispatcherTests.testEvaluateOperationConsumesApproximateRuntimeEnvironment`
- `CASOperationDispatcherTests.testEvaluateOperationRejectsAmbiguousRuntimeEnvironmentBinding`
- `WorkspaceCASOperationServiceTests.testEvaluateRequestConsumesRuntimeEnvironmentAtExecutionBoundary`

验证结果：

```text
EMathicaMathCore: 425 tests passed, 0 failures
CASOperationDispatcherTests: 16 tests passed, 0 failures
EMathicaWorkspaceKit: WorkspaceCASOperationServiceTests 8 tests passed, 0 failures
```

## 8. Compatibility and Limits

保留：

- `EvaluationEnvironment` 和 `ExprEvaluator` 公共 API；
- 旧 Graphing 采样路径；
- `CASOperationRequest` 的 Codable 形状；
- substitution 作为显式表达式变换的能力。

本轮未实现：

- 函数定义或函数闭包绑定；
- 参数作用域执行；
- exact arbitrary-precision 数值；
- `AlgebraEvaluator` 迁移；
- Graphing 运行时环境全面切换。

## 9. Next Gate

下一阶段应统一函数注册、arity、域规则和环境模型，避免 `ExprEvaluator` 与 `CASEvaluator` 分别维护函数语义。之后再将 legacy `AlgebraEvaluator` 适配到同一 numeric contract。
