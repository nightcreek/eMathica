# eMathica CAS P0.5 — Exact Quadratic Equation Solving

## 1. Iteration Goal

本轮将已有 `EquationSolver` 的二次分支从“只返回 `Double`”推进为：

- 优先尝试 exact rational polynomial path；
- 对有理判别式保留 exact rational 根；
- 对非完全平方的正判别式保留结构化 `sqrt(Δ)`；
- 对负判别式返回明确的实数域无解诊断；
- 通过结构化 derivation steps 记录移项和二次公式过程。

旧的 `EquationSolver.solve` API 保留，内部优先使用 exact quadratic path；无法证明为 exact univariate quadratic 时，继续回退到旧的 numeric/unsupported path。

## 2. API

实现位置：

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/EquationSolver.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/ExactQuadraticEquationSolver.swift`

新增：

```swift
EquationSolver.solveWithSteps(_:variable:) -> EquationSolveResult
```

结果包含：

```swift
solutionSet: EquationSolutionSet
normalizedExpression: Expr
steps: [DerivationStep]
verifications: [EquationSolutionVerification]
```

`EquationSolution`、`EquationSolutionSet` 和 `SolveDiagnostic` 增加 `Codable`，使求解结果可以作为结构化边界传递和持久化。

`ExactQuadraticModel` 位于 `CASCore`，统一持有：

```text
variable, a, b, c, discriminant
```

`ExactFactorizer` 和 `ExactQuadraticEquationSolver` 都从同一个模型读取系数和有理根，避免各自重复解析多项式。

## 3. Exact Semantics

支持输入：

```text
ax² + bx + c = 0
```

要求：

- 只有一个变量；
- 系数可以精确表示为整数或有理数；
- 二次系数非零；
- 使用实数解语义。

### 3.1 Rational roots

```text
x² - 5x + 6 = 0
→ x = 3, x = 2
```

解以 `.exact(value: .integer(...))` 或 `.exact(value: .rational(...))` 返回。

### 3.2 Irrational real roots

```text
x² - 2 = 0
→ x = sqrt(8)/2, x = -sqrt(8)/2
```

实际表达式保持为 `Expr.function(.sqrt, ...)` 及其结构化组合，不转换为 `Double`。

`ExactRadicalNormalizer` 会在有界整数范围内提取已证明的平方因子：

```text
sqrt(8) / 2 → sqrt(2)
sqrt(1/2) → sqrt(2) / 2
```

超过 `maxFactorizationInput = 1_000_000` 的整数、负数根式和无法证明的变换保持未求值。

### 3.3 Negative discriminant

```text
x² + 1 = 0
→ SolveDiagnostic.noRealSolution
```

本轮不引入复数求解结果；`MathConstant.imaginaryUnit` 的存在不等于复数方程求解已经完成。

## 4. Derivation Steps

可能产生：

- `equationNormalize`
- `quadraticFormula`

`quadraticFormula` 步骤包含：

- 规范化后的单边多项式；
- 判别式 `Δ = b² - 4ac`；
- exact rational 系数条件；
- 结果根表达式或空解集；
- 结构化验证说明。

`EquationSolutionVerification` 区分：

- `exactPolynomialSubstitution`：exact rational 根代入多项式后的余式为 `0`；
- `quadraticFormulaIdentity`：根式根由 exact 判别式和二次公式恒等式验证。

根式规范化另记录 `radicalNormalize` 步骤。

## 5. Compatibility

保留：

- `EquationSolver.solve` 的调用方式；
- 线性求解 API；
- Newton 数值求根 API；
- 非 exact 输入的旧 numeric fallback。

修正：

- exact 二次式不再在主 `solve` 路径中必然过早转换为 `Double`；
- `x² - 2 = 0` 不再丢失 `sqrt(2)` 语义。

仍未改变：

- Plane 的根点生成逻辑；
- Graphing sampling；
- MathInput 与 FormulaDisplay bridge；
- 非多项式方程求解。

## 6. Explicit Non-Goals

本轮不支持：

- 复数解；
- 高次方程；
- 三角、指数、对数方程；
- 参数方程和方程组；
- 不等式求解；
- 通用根式自动化简（本轮仅支持有界 exact rational 平方因子提取）；
- 无界整数因式分解；
- 通用方程变形规则搜索；
- Plane `findRoots` 迁移。

无法通过 exact polynomial contract 证明的输入，保持旧路径行为。

## 7. Tests

测试文件：

`SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/ExactQuadraticEquationSolverTests.swift`

共享模型测试：

`SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/ExactQuadraticModelTests.swift`

覆盖：

- `x² - 2 = 0` 保留结构化 `sqrt`；
- `sqrt(8)/2` 规范化为 `sqrt(2)`；
- `sqrt(1/2)` 保留为 `sqrt(2)/2`；
- `x² - 5x + 6 = 0` 返回 exact rational roots；
- `x² + 1 = 0` 返回实数域无解；
- derivation step 存在且验证通过；
- `EquationSolveResult` Codable round-trip；
- rational root exact substitution verification；
- shared coefficient/discriminant extraction；
- multi-variable quadratic rejection；
- 旧 `EquationSolverTests` 全部保持通过。

## 8. Next Gate

下一步应建立“根式值与代入验根”的 exact verification contract，随后再评估：

- 方程求解结果如何连接 Workspace command；
- 因式分解与方程求解是否共享 quadratic coefficient extraction；
- 复数值和根式规范化是否进入统一 `CASValue` 模型。
