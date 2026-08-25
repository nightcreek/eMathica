# MathEngine — Design

## Purpose
MathEngine 是 eMathica 的 Core Computation 模块，对应 `SharedLibraries/EMathicaMathCore` 包。
它为 Plane（2D）、Solid（3D）、Notebook 等上层提供精确符号数学语义，
是几何定义、采样与渲染共享的数学事实来源。

本模块不直接面向用户界面：
- 通过 GraphIntent、CAS 求值与精确算术支撑计算器行为；
- 通过受控分析契约（ExpressionAnalysisProvider）向采样提供数学证据。

## Product Goal
提供稳定、精确、无外部依赖的数学计算核心：
- 精确符号表达式求值与 CAS 能力（求值/化简/求解/微分）；
- 在 GraphIntent 上支持 2D 数学对象分类（显式/隐式/参数/极坐标/点/圆/圆锥/分段）；
- 支撑 Plane 稳定化，并为 GeometryKernel 的规范表示与 SamplingEngine 的分析证据提供数学基础。

当前阶段目标：
- 完成 Plane 计算路径稳定化（Phase 2）；
- 随后冻结 Math Analysis 契约（Phase 1.5）。

## Core Concept
核心概念以"精确/符号优先"为共同前提：
- **Expr/Symbol 精确符号表达式**：所有数学对象以精确符号表达，不做二进制浮点近似；
  Expr 是系统唯一的数学语义语言。
- **精确算术**：整数/有理数/小数全程精确表示与计算，避免中间舍入污染符号结果。
- **数值求值器与环境**：在显式环境下对表达式求数值，区分精确与近似结果；
  数值层受符号层约束。
- **CAS 能力**：求值、化简、求解、微分；支持 assumptions 与条件结果，
  结果可带条件而非无条件断言。
- **GraphIntent**：对 2D 图形意图分类——显式/隐式/参数/极坐标/点/圆/圆锥/分段，
  是 Plane 消费侧与渲染侧的统一语义接口。
- **CoordinateTransform**：坐标变换基础设施，供几何与渲染边界使用。

## Architecture Idea
- **精确/符号优先**：先保证符号层正确，数值层是符号层的受限投影，
  避免"浮点即真相"。
- **单一语义语言**：全系统只维护一种表达式语义语言（Expr），
  不引入第二套表达式语言绕开核心，避免语义分裂与双真源。
- **CAS 是代数权威，但访问受控**：CAS 负责代数结论；
  SamplingEngine 等消费方不得直接调用 CAS 命令调度（CASOperationDispatcher / Workspace / Command Runtime），
  只能经 `ExpressionAnalysisProvider` 获得分析证据。
- **域保持原则**：符号预处理可优化求值，但必须保留源表达式、源定义域与必要条件，
  不得静默扩大定义域（依据 GeometryKernel/Architecture.md §3.1 与 §6.2）。

## Design Constraints
- **无外部依赖**：MathCore 不依赖任何第三方库，保持可独立构建、测试与嵌入。
- **架构方向约束**：2D SamplingCore 资产当前位于 MathCore 单一 target 内，
  规划提取至 SamplingEngine（Phase 2A）。
- **迁移约束**：MathObject 混合模型规划迁移，不以当前结构为终态。
- **DependencyGraph 为占位**：当前依赖图实现仅作占位，不承担生产语义。
- **边界约束**：MathCore 分析契约（request/result 类型）不得提及 GeometryCore、
  SamplingEngine、渲染、计算器或 Workspace/Command Runtime 类型。
- **求值诚实**：无法完成的分析（超时/取消/预算耗尽/不支持）以显式类型结果表达，
  不伪造成功。
