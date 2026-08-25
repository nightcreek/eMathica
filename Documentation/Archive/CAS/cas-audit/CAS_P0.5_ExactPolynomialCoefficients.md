# eMathica CAS P0.5 — Exact Polynomial Coefficients

## 1. Iteration Goal

本轮解决上一轮确认的主要精度边界：`PolynomialExpander` 的有限二次型内部使用 `Double`，无法保证 `1/3`、`1/9` 等系数保持精确。

本轮在此基础上把 exact 内部表示从固定 `xx/xy/yy` 字段收口为按符号幂次索引的稀疏多项式，不改变 Plane、Graphing 或既有 `Double` 调用链。

## 2. New Exact Value

路径：

`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/ExactRational.swift`

新增：

```swift
public struct ExactRational: Codable, Hashable, Sendable
```

内部模型：

```text
ExactMonomial([Symbol: exponent])
ExactPolynomial([ExactMonomial: ExactRational])
```

契约：

- 分母始终为正且不为零；
- 构造时自动约分；
- 整数和有理数保持为精确值；
- 有限普通小数可转换为有理数；
- 运算使用 checked overflow；
- 溢出由上层转换为 `exactCoefficientOverflow` 诊断；
- 不把 `Double` 近似值伪装成 exact value。

## 3. Exact Expansion API

路径：

`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/PolynomialExpander.swift`

新增：

```swift
expandExactly(_:options:)
expandExactlyWithSteps(_:options:)
```

精确入口的支持范围：

- `integer`；
- `rational`；
- 普通有限 `decimal(String)`；
- `PolynomialExpansionOptions.allowedVariables` 中的任意允许变量；
- 次数不超过 `PolynomialExpansionOptions.maxDegree`；
- 项数不超过 `maxTermCount`；
- 非零数值分母。

以下输入会明确失败：

- `real(Double)`，诊断码为 `exactApproximateValue`；
- 非法小数或指数形式小数；
- 变量分母；
- 函数项、矩阵、方程和不支持的变量；
- 整数容量溢出。

## 4. Examples

```text
(x + 1/3)^2
  -> x^2 + (2/3)x + 1/9

0.125
  -> 1/8
```

结果仍然是 `Expr`，步骤仍然使用统一的 `DerivationStep`，因此显示层不需要重新解析 LaTeX。

## 5. Mathematical Boundary

当前 exact 模型已经支持任意允许变量和受预算限制的非负整数次数。它解决的是“系数不应过早浮点化”和“固定二维字段无法表示一般单项式”，仍不是完整一般多项式环。

仍未实现：

- 无预算的任意次数；
- 无预算的任意项数；
- 大整数/BigInt；
- 根式和代数数；
- 精确常量 `pi`、`e` 的系数运算；
- 通用因式分解；
- 分式通分和完整定义域推导。

## 6. Diagnostics

新增诊断码：

- `exactCoefficientOverflow`
- `exactApproximateValue`

这使 exact 入口可以区分“输入本身是近似值”和“精确运算超出当前 Int 容量”，不再退化为 `Double.nan` 或 `nil`。

## 7. Step Semantics

当输入包含重复单项式时，步骤规则为：

```text
polynomialCollectLikeTerms
```

例如：

```text
x + x → 2x
```

展开或不同单项式乘积则使用：

```text
polynomialExpand
```

## 8. Tests

测试文件：

`SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/PolynomialExpanderTests.swift`

新增覆盖：

- 有理数平方展开；
- 普通有限小数精确转分数；
- `Double` 近似值拒绝；
- exact 展开步骤的条件和验证状态；
- 额外允许变量；
- 同类项合并步骤；
- 旧 `Double` 展开路径继续通过。

## 9. Compatibility

- `expand(_:)` 行为不变；
- `expandWithSteps(_:)` 行为不变；
- Plane/Graphing 继续使用旧路径；
- exact API 为新消费者提供显式选择；
- 没有修改 UI、FormulaDisplay 或 Sampling。

## 10. Next Gate

下一阶段应继续验证 exact 系数模型是否足以支撑：

1. 一般多项式项的表示；
2. 同类项合并步骤；
3. 分式约分和分母条件；
4. 一元一次/二次方程的精确结果。

在这些边界稳定前，不应把 exact 二次型 API 宣称为完整 CAS 数值域。
