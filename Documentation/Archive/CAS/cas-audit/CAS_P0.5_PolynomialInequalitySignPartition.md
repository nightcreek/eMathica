# CAS P0.5 — Polynomial Inequality Sign Partition

## 1. Iteration Goal

本轮在既有 `RealInterval`/`RealSolutionSet` 边界上增加一元多项式
符号分区，不引入新的 UI 或字符串计算路径。

实现位置：

```text
SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/PolynomialInequalitySolver.swift
```

## 2. Supported Exact Contract

当前支持：

- 一个显式变量；
- exact rational 系数；
- 次数 1、2 或 3；
- 关系 `=`, `!=`, `<`, `<=`, `>`, `>=`；
- 二次式的所有实根都能表示为 exact rational。

一次式委托给 `LinearRelationSolver`，二次式复用
`ExactQuadraticModel` 和 `ExactRational`。

二次或三次式根式不能被精确排序时返回
`LinearRelationSolveDiagnostic.nonRationalRealRoots`，不会把根转换成
`Double` 再决定区间顺序。

三次多项式使用独立的 `ExactRationalPolynomialRoots`，基于有理根定理生成
候选根，并设置候选数量与除数搜索上限。候选超限不会无限搜索。

## 3. Sign Partition Semantics

例如：

```text
x² - 1 < 0  →  (-1, 1)
x² - 1 <= 0 → [-1, 1]
x² - 1 > 0  → (-∞, -1) ∪ (1, +∞)
x² - 1 = 0  → {-1} ∪ {1}
x² + 1 >= 0 → (-∞, +∞)
```

算法流程：

1. 关系两侧移项为 `p(x) relation 0`；
2. 通过 exact sparse polynomial 提取次数和系数；
3. 提取可证明的 exact rational 实根；二次式复用 `ExactQuadraticModel`，
   三次式使用有理根定理和 synthetic division；
4. 对根排序并构造开区间；
5. 使用 exact rational sample point 判断每个区间的符号；
6. 根据关系运算符加入根端点；
7. 合并相邻且在端点相连的区间；
8. 将区间集合投影为 `DomainConditionFormula` 的合取/析取。

## 4. Derivation Contract

新增 `DerivationRule.polynomialSignPartition`。

步骤包含：

- 规范化前后的关系表达式；
- 多项式次数和 exact 系数条件；
- 根可排序条件；
- 区间 sample point 符号判定；
- 端点开闭规则；
- 区间合并和验证说明。

结果仍通过既有 `LinearRelationSolveResult` 结构返回，因此保留：

- `solutionSet`；

结果集合的 canonical 类型为 `RealSolutionSet`；`LinearRelationSolutionSet` 仅作为兼容别名保留。
- `conditionFormula`；
- `normalizedRelation`；
- `steps`；
- `diagnostics`。

## 5. Unified CAS Boundary

`CASOperationKind.solveInequality` 现在按 exact polynomial degree 选择：

```text
degree <= 1 → LinearRelationSolver
degree == 2 → PolynomialInequalitySolver
other       → structured diagnostic
```

`CASOperationPresentation` 和 Workspace delegation boundary 不变。

## 6. Compatibility

保留：

- 旧 `.solve` 方程操作；
- `EquationSolutionSet`；
- 线性关系结果类型；
- 旧 Presentation Codable 文档；
- 既有 Workspace CAS service。

新增的二次不等式能力只扩展 `.solveInequality`，不改变 Plane、Graphing
采样和 FormulaDisplay 行为。

## 7. Tests

测试文件：

```text
SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/PolynomialInequalitySolverTests.swift
```

覆盖 7 项：

- 二次式小于零的开区间；
- 小于等于的闭区间合并；
- 大于零的双射线；
- exact rational 根等式；
- 无实根时的全域符号；
- 根式根的 exact ordering 拒绝；
- 结果、Dispatcher 和 Codable round-trip。

## 8. Explicit Non-Goals

本轮不实现：

- 四次及以上多项式；
- 非有理实根的区间排序；
- 多变量多项式；
- 有理式不等式和定义域排除；
- 通用区间交并代数；
- 不等式组和参数不等式；
- 复数域符号分析。
