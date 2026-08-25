# CAS P0.5 — Exact Linear Relation Solution Sets

## 1. Iteration Goal

本轮把 `DomainConditionFormula` 从独立条件模型接入一个真实求解入口：
精确一元线性关系/不等式求解。

实现位置：

```text
SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/LinearRelationSolver.swift
```

## 2. Supported Contract

输入必须是结构化的：

```text
a·x + b relation 0
```

其中：

- `relation` 支持 `=`, `!=`, `<`, `<=`, `>`, `>=`；
- `a`、`b` 必须是整数、有理数或有限十进制的 exact rational；
- 只允许一个显式变量；
- 仅支持一次多项式；
- `Double` 系数、近似相等、高次项和其他变量会被拒绝。

未满足契约时返回结构化诊断，不自动转换为 `Double`。

## 3. Solution Model

新增：

- `RealIntervalEndpoint`
- `RealInterval`
- `RealSolutionSet`（旧名 `LinearRelationSolutionSet` 为兼容别名）
- `LinearRelationSolveResult`
- `LinearRelationSolveDiagnostic`

有限端点保留 `Expr`，并携带开闭信息；无穷端点使用显式枚举值。

因此：

```text
2x + 1 > 0 → (-1/2, +∞)
-2x + 1 >= 0 → (-∞, 1/2]
x != 3 → (-∞, 3) ∪ (3, +∞)
```

不再用 `Double`、字符串或单个 Boolean 表示解集。

## 4. DomainConditionFormula Integration

`LinearRelationSolveResult.conditionFormula` 是区间解集的语义投影：

- 单区间使用合取；
- 多区间使用析取；
- 空解集使用 `contradiction`；
- 全实数使用 `tautology`。

旧的 `EquationSolutionSet` 没有被修改，因此离散方程根与连续区间解集仍保持
不同的语义类型。

## 5. Unified CAS Boundary

新增：

```swift
CASOperationKind.solveInequality
CASOperationIntent.solveInequality
CASOperationResult.inequalitySolve(LinearRelationSolveResult)
```

`CASOperationPresentation` 增加可选的：

- `inequalitySolutionSet`
- `conditionFormula`

这些字段采用 optional Codable 兼容策略，旧文档缺失字段时仍可解码。

Workspace 可以通过既有 `CASOperationInputAdapter` 和
`WorkspaceCASOperationService` 使用该 intent；本轮没有新增 UI 或显示层依赖。

## 6. Derivation Steps

求解过程至少保留：

- `equationNormalize`：两侧移项并规范化为单边关系；
- `relationClassify`：变量系数为零时分类为恒真或恒假；
- `equationNormalize`：隔离变量、记录精确根、记录负系数导致的不等号反转。

每一步包含 before/after、条件和验证说明。

## 7. Compatibility

保留：

- `EquationSolver` 与 `EquationSolutionSet`；
- 现有 `.solve` 操作；
- 现有 Workspace CAS 请求结构；
- 旧 `CASOperationPresentation` 文档的 Codable 解码能力。

新增能力只通过明确的 `solveInequality` operation 暴露，不改变旧 `.solve`
对方程的语义。

## 8. Tests

测试文件：

```text
SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/LinearRelationSolverTests.swift
```

覆盖：

- 正系数不等式；
- 负系数不等号反转；
- `!=` 的析取区间；
- 常量恒真/恒假；
- 近似系数拒绝；
- Dispatcher 与 Presentation 结构化传播；
- Presentation Codable round-trip。

## 9. Explicit Non-Goals

本轮不实现：

- 二次或高次不等式；
- 多变量不等式；
- 有理式符号不等式；
- 区间交并的通用规范化；
- 参数不等式；
- 复数域不等式；
- UI 展示和 LaTeX 解析。

后续一元多项式不等式符号分区已在
`CAS_P0.5_PolynomialInequalitySignPartition.md` 中完成；该阶段继续复用本轮
区间、条件公式和 Presentation 边界。
