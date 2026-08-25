# CAS P0.5 — Shared Function Registry Contract

## 1. Scope

本轮统一函数的名称、别名、参数数量和有限实数定义域契约，不重写已有数值实现，也不新增函数能力。

实现位置：

```text
SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/MathFunctionRegistry.swift
```

## 2. Contract

核心类型：

- `MathFunctionDescriptor`
- `MathFunctionArity`
- `MathFunctionArityValidation`
- `MathFunctionDomainRule`
- `MathFunctionDomainValidation`
- `MathFunctionRegistry`

Registry 目前集中维护：

- canonical function name；
- accepted aliases；
- exact / at-least / one-or-two arity；
- finite real-domain rule；
- `MathFunction` identity。

当前记录的函数包括三角函数、双曲函数、指数、对数、根式、绝对值、取整和 min/max。

## 3. Consumers

```text
MathFunction(String)
  -> MathFunctionRegistry.function(named:)

ExprEvaluator
  -> MathFunctionRegistry.descriptor(for:)
  -> arity validation
  -> shared domain validation
  -> existing numeric implementation

CASEvaluator
  -> MathFunctionRegistry.descriptor(for:)
  -> structured arity diagnostic
  -> ExprEvaluator fallback for numeric domain diagnostics
  -> exact handling or ExprEvaluator fallback
```

Registry 不拥有 `sin`、`sqrt` 或 `log` 的数值实现，避免形成第三套 evaluator。

## 4. Semantics

内建规则：

- 普通单参数函数：exactly one argument；
- `min` / `max`：at least one argument；
- `log`：one argument 被视为 base ambiguous，two arguments 才允许进入 explicit-base path；
- `logBase`：exactly two arguments；
- 未注册的 `.custom`：保持 unsupported。

`ln`、`log`、`lg` 和 `logBase` 的含义不再通过多个 `switch` 的隐式约定决定：

- `ln`：自然对数；
- `lg`：以 10 为底；
- `log`：需要显式 base 语义，单参数报歧义；
- `logBase`：显式二参数函数。

## 5. Diagnostics

- `ExprEvaluator` 保持旧的 `EvaluationResult` API；arity 错误仍表现为 `EvaluationIssue`，兼容已有调用者。
- `CASEvaluator` 将错误映射为结构化 `ExprDiagnostic.invalidFunctionArity` 或 `unsupportedEvaluation`。
- 旧 `AlgebraEvaluator -> Double?` 仍由 facade 投影，错误仍可能在 legacy API 边界变成 `nil`。

共享 domain policy 覆盖：

- `sqrt`：非负；
- `ln` / `lg`：正数；
- `tan`：`cos(x)` 不接近零；
- `logBase`：底数正且不等于 1，真数为正。

`CASEvaluator` 对负有理数 `sqrt` 不再静默保留 unevaluated，而是进入 numeric fallback，得到 `evaluationDomainError`。

## 6. Tests

新增覆盖：

- string lookup 使用 registry alias；
- `LOGBASE` 映射 `.logBase`；
- 单参数函数 arity；
- `log` 单参数歧义；
- `min` / `max` 最小参数数量；
- CAS evaluate 对错误 arity 返回 `invalidFunctionArity`。

验证：

```text
MathFunctionStringTests: 24 tests passed
CASOperationDispatcherTests: 17 tests passed
MathCore full suite: 425 tests passed
```

## 7. Compatibility and Limits

保留：

- `MathFunction` enum cases；
- `ExprEvaluator` 公共入口和 `EvaluationIssue`；
- 旧 Algebra facade 和 Graphing sampling。

本轮未实现：

- 函数定义、闭包和参数作用域；
- 函数 domain metadata；
- exact trig/log identities；
- 用户自定义函数注册；
- legacy AlgebraExpression 直接删除。

下一阶段应在同一 registry 基础上增加 domain policy 和 evaluator implementation descriptor，再迁移 legacy Algebra 的行为黄金测试。
