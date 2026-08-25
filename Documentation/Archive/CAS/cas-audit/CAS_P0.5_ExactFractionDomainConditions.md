# eMathica CAS P0.5 — Exact Fraction Reduction and Domain Conditions

## 1. Iteration Goal

本轮在精确有理数和稀疏多项式模型之上，增加受限分式约分入口，重点解决“约分后丢失原分母定义域”的问题。

本轮不实现通用因式分解，也不修改 Plane、Graphing、Sampling 或旧 `AlgebraEvaluator` 路径。

## 2. API

路径：

`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/ExactFractionReducer.swift`

新增：

```swift
public struct DomainCondition: Codable, Equatable, Sendable
public struct FractionReductionResult: Codable, Equatable, Sendable
public struct ExactFractionReducer
```

入口：

```swift
reduce(_:) -> Result<Expr, ExprDiagnosticList>
reduceWithSteps(_:) -> Result<FractionReductionResult, ExprDiagnosticList>
```

## 3. Supported Semantics

### Scalar normalization

```text
2x / 4 → (1/2)x
```

非零常数分母不产生无意义的定义域条件。

### Common monomial cancellation

```text
x² / x → x
```

结果同时携带：

```text
x ≠ 0
```

因为约去的 `x` 不能在零点被取消。

### Non-monomial denominator

```text
1 / (x - 1)
```

当前保持未求值，但返回结构化条件：

```text
x - 1 ≠ 0
```

表达式和条件使用规范化后的 `Expr`，不使用字符串或 LaTeX。

## 4. Derivation Rules

当前新增：

- `fractionNormalizeScalar`
- `fractionCancelCommonMonomial`

每个实际变换都记录前后表达式、条件和验证方法。

只有条件被发现但没有发生安全变换时，结果保留空步骤列表，避免制造虚假的“变换步骤”。

## 5. Error Model

新增：

```text
ExprDiagnosticCode.divisionByZero
```

例如 `x / 0` 不返回 `nil`、`NaN` 或未定义字符串，而是返回结构化诊断。

## 6. Explicit Non-Goals

本轮不支持：

- `(x² - 1)/(x - 1)` 的因式分解后约分；
- 一般多项式因式分解；
- 自动判断复杂分母的全部实数定义域；
- 绝对值、根式、三角函数分母的符号分析；
- 分式通分；
- 方程求解器迁移。

这些能力需要独立的因式分解、符号条件和验证契约，不能由单项式约分规则冒充。

## 7. Tests

测试文件：

`SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/ExactFractionReducerTests.swift`

覆盖：

- 共同单项式约分；
- 约分后保留分母非零条件；
- 标量分式精确约分；
- 非单项式分母保持未求值并保留条件；
- 零分母诊断；
- 不相关变量分母条件；
- 结果 Codable round-trip。

## 8. Compatibility

- 旧 `ExpressionSimplifier` API 不变；
- 旧 `PolynomialExpander` API 不变；
- 新 reducer 不自动接管现有 App 链路；
- CAS Core 保持独立于 SwiftUI、FormulaDisplay 和 Workspace 状态。

## 9. Next Gate

下一阶段应建立“多项式因式分解/分式通分”边界，之后再考虑把 `EquationSolver` 的精确线性/二次结果统一接入 `FractionReductionResult` 和 `DerivationStep`。
