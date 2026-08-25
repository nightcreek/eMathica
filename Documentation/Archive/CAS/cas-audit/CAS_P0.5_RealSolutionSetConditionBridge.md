# CAS P0.5 — RealSolutionSet 与 DomainConditionFormula 桥接

## 目标

把区间解集和逻辑条件统一为两个可互相验证的 Core 语义视图，避免线性求解器单独维护
区间到条件的转换逻辑。

## 代码边界

实现文件：

```text
SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/RealSolutionSetConditionBridge.swift
```

提供：

- `RealSolutionSet.conditionFormula(for:)`
- `DomainConditionFormula.realSolutionSet(for:)`
- `DomainConditionFormula.realSolutionSetWithSteps(for:)`
- `RealSolutionSetBridgeDiagnostic`
- `RealSolutionSetBridgeResult`

`LinearRelationSolver.conditionFormula(for:variable:)` 仍然保留，作为旧 API 转发入口。

## 支持的反向转换

反向转换只接受可证明的单变量实数条件：

- `x - a < 0`
- `x - a <= 0`
- `x - a > 0`
- `x - a >= 0`
- `x - a = 0`
- `x - a != 0`
- 这些条件的合取与析取
- exact integer / rational endpoint

合取执行区间交集，析取执行区间并集，并由 `RealSolutionSet` 统一规范化。

## 明确拒绝

以下情况返回结构化 `RealSolutionSetBridgeDiagnostic`：

- 多变量条件
- 无法识别的表达式结构
- 近似数或非 exact endpoint
- `approximatelyEqual`
- 无法证明端点顺序的符号区间

不会把变量名、LaTeX 或字符串排序当作数学顺序。

## 推导与验证

`realSolutionSetWithSteps` 保留 `DomainConditionFormula.simplifyWithSteps()` 的规范化步骤，
并返回规范化后的公式和结构化解集。`RealSolutionSetTests` 覆盖不连通解集往返、区间交集、
拒绝多变量条件以及步骤保留。

方程求解结果通过 `EquationSolutionSetRealProjection` 显式投影到点解集；numeric 根不会被
转换为 exact endpoint，详见 `CAS_P0.5_EquationSolutionSetRealProjection.md`。
