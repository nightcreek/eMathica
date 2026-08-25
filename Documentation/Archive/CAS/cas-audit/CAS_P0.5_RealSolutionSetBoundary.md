# CAS P0.5 — RealSolutionSet 语义边界收口

## 目的

当前一元一次、二次与三次多项式关系求解都返回实数轴上的区间集合，但原类型名
`LinearRelationSolutionSet` 已经不能准确描述二次、三次不等式的结果。本轮将语义边界
提升为 `RealSolutionSet`，不改变既有结果结构或求解行为。

## 代码事实

- canonical 类型：`RealSolutionSet`
- 文件：`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/RealSolutionSet.swift`
- 组成：`[RealInterval]`，端点为 `negativeInfinity`、`finite(value: Expr, inclusive: Bool)` 或 `positiveInfinity`
- 能力：区分空集、全体实数以及不相交区间；保留结构化 `Expr` 端点；实现 `Codable`、`Equatable`、`Sendable`
- 规范化：构造和 Codable 解码时对可比较的 exact rational 端点排序、合并相邻/重叠区间并删除可证明的空区间
- 兼容：`typealias LinearRelationSolutionSet = RealSolutionSet`

`LinearRelationSolveResult.solutionSet`、`CASOperationPresentation.inequalitySolutionSet` 和
`PolynomialInequalitySolver` 的内部合并逻辑均使用 canonical 类型。旧名称仍可作为源代码
兼容别名使用，不形成第二套数据模型。

## 边界与非目标

`RealSolutionSet` 是显示无关的语义结果，不负责求值、排序根、选择解法或渲染 LaTeX。
对于无法证明顺序的符号端点，规范化保持输入顺序，不把字符串或变量名当作数学大小关系。

`RealSolutionSetConditionBridge` 现在提供与 `DomainConditionFormula` 的双向结构化转换；
反向转换仅接受 exact rational、单变量且可证明的实数区间条件。
本轮不引入一般集合代数、复数解、区间算术或新的不等式能力；这些属于后续 CAS 阶段。

## 验证

`RealSolutionSetTests` 覆盖不相交区间、全体实数/空集判定、旧类型别名兼容性以及 JSON
往返、exact rational 区间排序/合并、空区间删除以及符号端点不猜测排序。既有多项式不等式
测试继续验证一元一次、二次和三次结果的实际区间内容。
