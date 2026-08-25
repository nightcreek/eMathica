---
module: SamplingEngine
category: Core Computation
status: Implementing
progress: 40
priority: High
architecture_role: foundation
dependencies:
  - MathEngine
  - GeometryKernel
---

# SamplingEngine — Status

## Current Stage:
- 可靠性审计（Phase 6.5）已完成并产出结论；架构层 Phase 2A（包提取与契约）为下一步主线。
- 进度为估算值：基于已完成的 6.5 审计与尚未完成的 Phase 2 各子阶段、
  2D 资产提取的文档证据估算，约 40%，非精确度量。
- 该估算来自 Phase 记录与契约文档，而非代码度量工具输出。

## Completed:
- 采样作为独立数学可靠性模块确立：策略 + 证据 + 证书模型。
- SamplingQualityGate：未解决/无效/拓扑/超预算 → failed。
- Phase 6.5 可靠性审计：
  - sin(100x) 在 8 样本预算 → Warning/conditional（不静默通过）；
  - tan(x) 奇异性 → 不静默 validated；
  - sqrt(x²-y²) 无效区域 → 不虚构样本。
- 分析证据可指导策略但不选采样数；无全局默认策略结论。
- SurfaceMeshStitcherV2 降级为 legacy（默认关闭）。

## Developing:
- 2D SamplingCore 资产仍待从 MathCore 提取（Phase 2A），当前仍在 MathCore 单一 target 内。
- CurveSampleResult 从有序样本列表演进为分段曲线拓扑（已知限制的解决方向）。

## Blocked:
- 无已记录阻塞项（Unknown）。
- 架构性前提：与真实对象的采样集成等待对应对象的求值契约与 Phase 1.5 分析契约
  （GeometryKernel/Roadmap.md）。

## Next:
- Phase 2A：包提取与契约（EMathicaSamplingEngine、PreparedSamplingProblem、SamplingRequest、
  策略版本、取消、SamplingCertificate、确定性哈希、SampleSet2D 兼容适配器）。
- Phase 2B–2F：曲线/曲面/隐式/传统几何采样与验证框架。
- Phase 2 退出门后进入 Phase 3 渲染集成（统一数学采样路径）。
