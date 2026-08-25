---
id: ADR-006
status: Adopted
modules:
  - MathEngine
  - GeometryKernel
  - SamplingEngine
  - CommandSystem
---

# ADR-006 — CAS 语义边界（Geometry 构建、MathCore 执行）

**状态**：Adopted
**日期**：2026-07（Geometry 架构冻结）
**来源证据**：`Documentation/GeometryKernel/Architecture.md` §5.2、§6.2、§9（CAS integration）、`3DGeometryKernel/Architecture.md` §9、`ModuleResponsibilities.md`

## Context

几何内核需要代数能力（求值、化简、微分、求解、域分析），而代数权威属于 MathCore CAS。
历史上存在「几何包自带第二套符号引擎」与「采样直接调用 `CASOperationDispatcher`」两类越界风险。

## Problem

- 若 GeometryCore 实现竞争性 simplifier/parser/多项式引擎/求解器，语义会分裂且转换有损。
- 若 SamplingEngine 直接构造应用 CAS 命令/解释 UI 意图，会把采样算法与 CAS 实现细节耦合，且无法保证证据契约。
- 需求边界必须明确：几何知道几何意义，CAS 知道代数。

## Decision

1. **几何包直接使用 MathCore `Expr`**：不引入第二 `GeometryExpression` 语言；坐标/方程/变换一律构造 `Expr` 树。
2. GeometryCore 直接构建代数上精确的表达式（位移、点积、叉积、范数、隐式方程），把化简/微分/求解委托 MathCore。
3. `ExpressionAnalysisProvider` 是 MathCore 拥有的**几何无关**窄契约：请求（表达式/变量/假设/能力/预算）→ 结果（等价证据、源域证据、导数/奇异性/正则性证据、provenance），能力状态 `proven/conditional/partial/unchanged/unsupported/invalid`。不得提及 GeometryCore/SamplingEngine/渲染/计算器/Workspace。
4. SamplingEngine 只经注入的 provider 消费分析证据；**不构造 `CASOperationDispatcher`、不导入应用命令**。分析证据可指导策略，但绝不选择采样点数/细分阈值。
5. 求值/分析/采样预算与取消相互独立；provider 身份、版本与条件参与 cache identity。
6. 交集（intersection）能力按对声明证据类型：精确 / 条件 / 数值；不支持的对保持结构化 `unsupported`，空网格绝不等于空交集。

## Consequences

- 正面：单一代数权威；采样证据可审计；包依赖无环（SamplingEngine → MathCore 仅经 provider 契约）。
- 代价：需要显式 provider 契约与适配器，MathCore 需新增窄分析门面（Phase 1.5）。
- 约束：禁止边 `MathCore → GeometryCore/SamplingEngine`；禁止 `SamplingEngine → CASOperationDispatcher/Workspace`。
