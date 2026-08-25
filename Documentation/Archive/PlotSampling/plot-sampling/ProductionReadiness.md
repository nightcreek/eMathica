# Production Readiness

## Formal conclusion

当前实验结果不足以支持单一 Sampling Strategy 作为生产默认实现。

继续设计生产 SamplingCore 时，应支持：

- Strategy Selection；
- Budget Scheduling；
- Discontinuity Classification；
- Evaluator 与 Domain analysis 的明确边界；
- Deterministic output 与 cancellation。

## Checklist

进入 production prototype design 前，至少需要：

- Feature Recall 在固定 Oracle 和关键曲线类别上稳定；
- Budget、point、segment、depth 和 cancellation 可控；
- Branch-aware Error 与 Discontinuity Safety 分离；
- `1/x`、`tan(x)` 等间断函数不会危险连接；
- Circle、Lissajous、cusp 等参数曲线有适当指标；
- Implicit 曲线拥有独立 backend 与拓扑验证；
- evaluator 计数和失败状态可观察；
- zoom 与 topology 稳定性有证据；
- Deterministic Hash、JSONL 和版本控制稳定；
- 全量测试通过；
- 生产默认采样行为保持兼容。

## Current decision

当前不进入生产采样重构。Phase 1.5 的结果支持继续实验扩展，但没有证明统一策略、Multi-Probe 或任一 Screen Initial 组合可以安全覆盖所有曲线类别。

下一候选阶段为 `Phase 1.75 — Special Functions, Discontinuity Classification, and Budget Scheduling`。它属于后续实验内容，不改变本 Documentation Freeze v1 的结构。

## Phase 6.8 adaptive surface gate

Phase 6.8 只批准架构设计和 test-only reference scheduler，不批准 production replacement。进入 surface adaptive shadow implementation 前还必须证明：

- `z=x+y` 等平面稳定输出最小 mesh；
- `z=x²+y²` 与局部高曲率 fixture 在 quality 梯度下误差单调；
- exact committed triangles 永不超过 triangle budget；
- 2:1 balance 与 transition triangulation 不产生 T-junction；
- restricted/undefined patch 不被 triangle 跨越；
- budget、cancellation 和 evaluator exhaustion 保留 conditional/failed 语义；
- legacy 与 candidate 均输出相同 `SurfaceSampleResult` / `TriangleMesh` contract；
- GeometryCore、RenderingCore、RenderPrimitive 和 Metal 不需要迁移。

在上述证据完成前，当前生产 surface strategy 与选择入口保持不变。
