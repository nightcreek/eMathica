---
id: ADR-002
status: Adopted
modules:
  - MathEngine
  - GeometryKernel
  - SamplingEngine
  - SurfaceRuntime
  - PlaneCalculator
  - WorkspaceInfrastructure
---

# ADR-002 — Expr 与 UI/渲染分离（数学定义是权威）

**状态**：Adopted
**日期**：2026-07（Geometry 架构冻结）；原则贯穿全部内核契约
**来源证据**：`Documentation/GeometryKernel/Architecture.md`（§1.1、§5.8、§11 Reliability Invariants）、`ContractFreeze.md`、`3DGeometryKernel/Architecture.md` §1.1

## Context

eMathica 的数学实体必须以符号形式持久化为权威，数值、采样、网格、GPU 缓冲只是派生表示。
历史上 `MathObject` 把表达式、显示、几何、样式混在一起；`SamplePoint2D` 只存数值 x/y，无法承载参数/切线/法线/曲率/分支/误差/证据。

## Problem

如果让 Renderer、Canvas、UI 或导出格式成为数学意义来源，会出现：改显示导致重算、mesh 缓存变成对象真理、空渲染被当作数学空集、精度/性能混淆。

## Decision

1. 精确与符号 `Expr` 是数学值的唯一权威表示；数值求值是显式请求后的派生结果。
2. Renderer/UI 是消费者：曲线、区域、网格、图像、UI 都只是数学的表示。
3. 数学定义持久化权威；网格/GPU 缓冲/拓扑顺序/缓存可重建且不入文档真理。
4. 显式状态替代静默：`defined/conditional/unevaluated/undefined/missingDependency/unsupported`。
5. 数学变换（`T(S)` 产生新派生对象）与渲染实例变换（场景中的另一次出现）严格分离。
6. 内核包（MathCore/GeometryCore/SamplingEngine/Rendering）之间禁止反向依赖；Rendering 不得执行 CAS/依赖遍历/数学修正/自动重采样。

## Consequences

- 正面：改外观（颜色/透明度/线宽）无需重采样；LOD 变化不改变语义；导出可复现；精确性可测试。
- 代价：需要显式的表示转换层（PlaneRenderScene、geometry buffer builder、ExportRenderBackend），实现成本更高。
- 约束：`Float` 转换只发生在 GPU 缓冲边界；容差只存在于 Numeric Policy。
