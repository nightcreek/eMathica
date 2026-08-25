---
id: ADR-005
status: Adopted
modules:
  - SamplingEngine
  - MathEngine
  - GeometryKernel
  - SurfaceRuntime
  - PlaneCalculator
---

# ADR-005 — Sampling Architecture（策略 + 证据，无全局默认）

**状态**：Adopted（契约已冻结，2D 资产提取与 Phase 6.5 可靠性审计进行中）
**日期**：2026-07（采样架构冻结）；2026-08（Phase 6.5 可靠性审计）
**来源证据**：`Documentation/GeometryKernel/Architecture.md` §6、`Roadmap.md` Phase 2、`Documentation/Archive/PlotSampling/README.md`（冻结采样证据）、`EMathicaSamplingEngine/Documentation/Phase6_5SamplingReliability.md`

## Context

现有 2D 采样能力（`ExplicitFunctionSampler2D`、`ParametricCurveSampler2D`、`PolarCurveSampler2D`、`ImplicitCurveSampler2D`、`PiecewiseSampler2D`、`ConicSampler2D` 等）位于 MathCore 单一 target 内；`SamplePoint2D` 只存数值 x/y，不足以成为长期验证采样契约。Plane 存在多条采样路径（共享 `GraphIntentSampler2D` + app-local legacy samplers）。

## Problem

- 有限采样无法证明发现全部高频特征/小部件；单中点自适应会漏对称/高频结构。
- 「高精度」被当作营销词而非可测量契约；`tan(x)` 奇异性、`sin(100x)` 高频、`sqrt(x²-y²)` 无效区域需要显式处理而不是静默标记 validated。
- 证据不足支撑选择单一全局默认策略。

## Decision

1. 采样是独立数学可靠性模块（`EMathicaSamplingEngine`），依赖 GeometryCore 求值接口与 MathCore 的窄 `ExpressionAnalysisProvider` 契约；不调用 `CASOperationDispatcher`/应用命令。
2. **策略 + 证据**：支持策略选择与版本；输出 `ValidatedCurveSamples`/`ValidatedSurfaceSamples` + `SamplingCertificate`（误差、未解决区域、间断、分析状态、保留域证据、确定性哈希、策略版本）。
3. **无全局默认策略**：selector 可按几何类型/分析证据/视口/profile 选择；任何策略成为生产默认前需过 Production Gate（关键 fixture、显式能力声明、Plane 回归、确定性版本、回滚路径）。
4. 域保持：符号预处理保留源表达式、源域与条件；`(x²-1)/(x-1)` → `x+1` 需携带 `x≠1`。
5. `SamplingQualityGate`：未解决/无效区域/拓扑问题/超预算 → `failed`，绝不返回可展示的 pass。
6. 迁移：从 MathCore 提取可复用算法到 SamplingEngine（history-preserving 文件移动，不复制算法体）；Plane legacy samplers 在 parity 证据后移除；`SampleSet2D` 经兼容适配器后替换。
7. 当前 `CurveSampleResult` 是「有序样本列表」而非「分段曲线拓扑」，已在 Phase 6.5 记录为已知限制。

## Consequences

- 正面：采样可靠性可测量、可审计、可复现；不承诺无法证明的完备性；数学诚实成为默认。
- 代价：需要更重的契约与证书体系；无「一行代码换高精度」的捷径。
- 风险：Phase 2 生产门未过前，不得把实验策略标记为生产默认；Plot Sampling 冻结文档需在新证据出现后才做未来修订。
