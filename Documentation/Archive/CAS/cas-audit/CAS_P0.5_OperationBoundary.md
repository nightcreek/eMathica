# eMathica CAS P0.5 — Unified Operation Boundary

## 1. Goal

本轮在 MathCore 内建立第一个统一 CAS operation boundary，将已有的结构化化简、精确展开、因式分解、分式约分和二次方程求解收口到同一个 request/result 入口。

本轮不接入 Workspace、MathInput UI 或 FormulaDisplay；这些模块仍通过原有链路工作。

## 2. API

实现位置：

`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CASOperation.swift`

请求：

```swift
CASOperationRequest(
    operation: .simplify,
    expression: Expr,
    variable: Symbol?
)
```

支持的 operation：

- `simplify`
- `expand`
- `factor`
- `reduceFraction`
- `solve`

结果是带类型的 `CASOperationResult`：

- `ExpressionSimplificationResult`
- `PolynomialExpansionResult`
- `ExactFactorizationResult`
- `FractionReductionResult`
- `EquationSolveResult`

失败仍然返回 `ExprDiagnosticList`，不压缩为 `nil`、`.unknown` 或 `Double.nan`。

## 3. Semantic Contract

- 输入必须是结构化 `Expr`；
- operation boundary 不接受 LaTeX 或 display string；
- `solve` 必须显式提供变量；
- `expand` 使用 exact polynomial path；
- 每个成功结果保留自身 derivation steps、conditions、domain conditions 或 verifications；
- 旧的具体 API 保留，dispatcher 是新增适配层，不是破坏性替换。

## 4. Current Dispatch

```text
CASOperationRequest
        │
        ├── simplify       → ExpressionSimplifier
        ├── expand         → PolynomialExpander.expandExactlyWithSteps
        ├── factor         → ExactFactorizer.factorWithSteps
        ├── reduceFraction → ExactFractionReducer.reduceWithSteps
        └── solve          → EquationSolver.solveWithSteps
```

## 5. Diagnostics

缺少方程变量时返回：

```text
ExprDiagnosticCode.missingOperationVariable
```

这使 operation boundary 能够向 UI 提供可展示的结构化错误，而不需要通过字符串判断失败原因。

## 6. Compatibility

保留：

- `ExpressionSimplifier`；
- `PolynomialExpander`；
- `ExactFactorizer`；
- `ExactFractionReducer`；
- `EquationSolver`；
- Plane、Graphing、Sampling 现有调用路径。

新增：

- 统一 request/result 类型；
- Codable operation 请求和结果；
- 类型化 operation dispatch；
- 显式变量缺失诊断。

## 7. Tests

测试文件：

`SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/CASOperationDispatcherTests.swift`

覆盖：

- 化简 dispatch；
- exact polynomial 展开 dispatch；
- 因式分解和分式约分 dispatch；
- 二次方程 dispatch 和 verification；
- 缺少变量诊断；
- request/result Codable round-trip。

## 8. Non-Goals

本轮不实现：

- Workspace command 接入；
- MathInput operation intent；
- FormulaDisplay adapter；
- numeric evaluator result 纳入统一 enum；
- 导数、积分、极限、复数和矩阵 operation。

## 9. Next Gate

下一阶段应设计 MathInput/Workspace 到 `CASOperationRequest` 的 bridge，明确：

- 编辑完成表达式如何降级为 semantic `Expr`；
- “化简、展开、因式分解、求解”如何表达为 operation intent；
- 不完整输入如何生成结构化诊断；
- operation result 如何交给 FormulaDisplay bridge 展示步骤。
