# CAS P0.5 — EquationSolutionSet 到 RealSolutionSet 的兼容投影

## 背景

`EquationSolutionSet` 是旧方程求解 API 的结果模型，既包含 exact 根、numeric 根和
`SolveDiagnostic`。`RealSolutionSet` 表示实数轴上的结构化集合，两者不是同构类型，不能
直接替换。

## 实现

文件：

```text
SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/EquationSolutionSetRealProjection.swift
```

新增：

- `EquationSolutionSet.exactRealSolutionSet()`
- `EquationSolutionSet.exactRealConditionFormula(for:)`
- `EquationSolveResult.exactRealSolutionSet()`
- `EquationSolveResult.exactRealConditionFormula(for:)`
- `EquationSolutionSetProjectionDiagnostic`

## 投影规则

| 旧结果 | 投影结果 |
|---|---|
| exact 根 | singleton `RealInterval` |
| `noRealSolution` | 空集 |
| `infiniteSolutions` | 全体实数 |
| numeric 根 | 结构化失败，不伪装为 exact |
| 其他 solver diagnostic | 保留原 diagnostic 的结构化失败 |

多个 exact 根会形成不连通点集，并可以继续通过 `RealSolutionSetConditionBridge` 转换为
条件公式。

## 兼容性

`EquationSolver.solve`、`EquationSolutionSet` 和既有 `CASOperationPresentation.solutionSet`
均未修改。新能力通过显式 projection API 使用，允许调用方根据 exact/approximate 语义
选择后续路径。

## 验证

测试覆盖 exact 二次根投影、条件公式往返、numeric 根拒绝以及无解/恒等真解诊断映射。
