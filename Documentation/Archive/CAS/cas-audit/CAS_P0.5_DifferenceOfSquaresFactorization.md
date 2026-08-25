# eMathica CAS P0.5 — Exact Factorization Slice

## 1. Iteration Goal

本轮在 exact 多项式和分式条件模型之上，增加两个受限、可验证的因式分解规则，并将其接入 `ExactFractionReducer`。

本轮范围严格限定为差平方和“有理完全平方判别式”的一元二次式，不实现通用因式分解或规则搜索引擎。

## 2. API

路径：

`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/ExactFactorizer.swift`

新增：

```swift
public struct ExactFactorizationResult: Codable, Equatable, Sendable
public struct ExactFactorizer
```

入口：

```swift
factor(_:) -> Result<Expr, ExprDiagnosticList>
factorWithSteps(_:) -> Result<ExactFactorizationResult, ExprDiagnosticList>
```

## 3. Supported Rules

```text
a² - b² → (a - b)(a + b)
```

当前识别：

- 两项表达式；
- 正平方项；
- 负平方项或 `-1`；
- 指数为 2。

示例：

```text
x² - 1 → (x - 1)(x + 1)
```

结果仍然是结构化 `Expr`。

### 3.2 Rational-discriminant quadratic

对 `ExactPolynomialExpander` 能识别的一元二次式 `ax² + bx + c`，当

```text
Δ = b² - 4ac
```

是有理数完全平方时，按精确根构造因式分解，并通过 exact polynomial round-trip 验证：

```text
x² - 5x + 6 → (x - 2)(x - 3)
```

当前入口使用 `PolynomialExpansionOptions.default2D`，因此变量范围仍限定为 `x` / `y` 的二维多项式语义；二次因式分解本身要求最终只有一个变量。

## 4. Fraction Integration

`ExactFractionReducer` 现在会尝试：

1. 规范化分子和分母；
2. 对分子应用差平方或受限二次式因式分解；
3. 匹配分母中的相同因子；
4. 约去一个共同因子；
5. 保留原始分母非零条件。

示例：

```text
(x² - 1)/(x - 1)
  → (x - 1)(x + 1)/(x - 1)
  → x + 1
```

条件：

```text
x - 1 ≠ 0
```

## 5. Derivation Steps

新增规则：

- `differenceOfSquaresFactor`
- `fractionCancelCommonFactor`

完整结果包含两步：

1. 差平方因式分解；
2. 共同因子约分。

每一步都包含前后 `Expr`、成立条件和结构化验证说明。

## 6. Explicit Non-Goals

本轮不支持：

- 非有理完全平方判别式的一般二次式因式分解；
- 含不可约根式的精确因式分解；
- 完全平方配方；
- 高次多项式因式分解；
- `(x³ - 1)/(x - 1)`；
- 复杂函数或根式的因式分解；
- 分式通分；
- 符号条件的自动合并与消解。

不支持的表达式保持未求值并不生成虚假步骤。

## 7. Tests

测试文件：

- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/ExactFactorizerTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/ExactFractionReducerTests.swift`

覆盖：

- 差平方因式分解；
- 有理根二次式因式分解；
- 非完全平方判别式保持未求值；
- 不适用规则时无步骤返回；
- 因式分解结果 Codable round-trip；
- `(x² - 1)/(x - 1)` 两步约分；
- 原始分母定义域条件保留。

## 8. Compatibility

- 旧 `PolynomialExpander` API 不变；
- 旧 `ExpressionSimplifier` API 不变；
- Plane、Graphing 和 Sampling 未迁移；
- 新因式分解能力只存在于 CAS Core 显式入口。

## 9. Next Gate

下一步应评估“配方/根式保持未求值/精确方程根”之间的边界，并决定是否建立可配置的 rewrite rule contract。暂不直接扩展为无限规则搜索。
