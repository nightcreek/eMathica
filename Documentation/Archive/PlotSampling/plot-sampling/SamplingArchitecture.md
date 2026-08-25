# Sampling Architecture

## Scope

本文是 Plot Sampling 的长期架构说明，不记录某一 Phase 的实验结果，也不定义某一种默认采样算法。

## Production flow

```text
Plane / GraphIntent
        ↓
SamplingCore
        ↓
Sampling Strategy
        ↓
Budget / Cancellation
        ↓
Evaluator / Domain analysis
        ↓
Renderer-neutral samples
        ↓
Renderer
```

Plane 表达绘图意图；SamplingCore 负责共享的采样基础协议、坐标投影、预算和结果边界；Sampling Strategy 决定具体的点生成、细分和连接规则；Evaluator 提供数值结果、定义域状态和诊断；Renderer 只消费 renderer-neutral 几何结果。

## Production and experiment boundary

实验 Harness 复用 evaluator、viewport、budget、cancellation 和结果模型所需的可观察协议，但不改变生产 SamplingCore 的默认行为。实验策略、oracle、reference sampling 和实验指标属于测试侧基础设施，不由 Plane、App 或 Renderer 依赖。

## Shared foundations

长期应共享：

- Sampling Strategy selection；
- Budget scheduling；
- Cancellation；
- Domain and discontinuity classification；
- Logical Point、Physical Pixel 与 world coordinate 的明确转换；
- Deterministic Hash、诊断和可复现输出。

数学采样、结构探索和艺术表现可以共享这些基础设施，但它们的目标函数、评价标准、连接方式和输出 primitive 必须保持独立。

## Phase 6.8 — Adaptive Surface Sampling design

### Status and compatibility boundary

本节只冻结架构与测试契约，不替换当前生产 `AdaptiveSurfaceSampler`。Phase 6.8 不改变：

- `SurfaceSampleableGeometrySource`；
- `SurfaceSamplingRequest`；
- `SurfaceSampleResult` / `SurfaceSampleTopology` / `TriangleMesh`；
- GeometryCore、RenderingCore、RenderPrimitive 和 Metal vertex layout；
- 现有 validation status、unresolved region、analysis evidence 与 failed sampling 语义。

生产切换必须作为后续独立 Phase，通过 Production Readiness gate 后才能进行。

### Target flow

```text
SurfaceSamplingRequest
        ↓
Surface strategy selection (future integration point)
        ↓
Adaptive session
  ├─ evaluator cache
  ├─ patch classifier
  ├─ refinement estimator
  ├─ deterministic priority queue
  └─ budget ledger
        ↓
2:1 balanced quadtree
        ↓
conforming triangulation
        ↓
existing SurfaceSampleResult
```

Adaptive session 只操作参数域 patch 和 renderer-neutral sample。它不生成 GPU 数据，也不感知 Camera/MVP。

### Patch lifecycle

每个 patch 具有稳定的 dyadic bounds、depth、Morton/path key、probe provenance 和 classification：

- `defined`：所有必需 probe 可求值，可参与误差估计；
- `mixedBoundary`：包含 defined/undefined 混合结果，必须继续隔离或报告 unresolved；
- `undefined`：不生成 triangle，记录 excluded/invalid region；
- `failedEvaluation`：evaluation budget、取消或 evaluator failure，不能伪装为低误差 patch。

初始参数域为一个或多个 root patch。调度器采用全局 best-first refinement，不使用递归 depth-first 顺序分配预算。相同 priority 使用稳定 path key 决胜，保证输出可复现。

### Refinement estimator

Refinement score 是可扩展策略，不绑定单一 curvature 公式。第一候选组合包括：

1. position interpolation error：实际 probe 与双线性预测的距离；
2. normal variation：相邻局部法向的夹角变化；
3. curvature proxy：二阶差分或等价局部变化指标；
4. domain-boundary risk：defined/undefined 混合或 analysis evidence；
5. optional screen-space term：只能由明确 viewport policy 注入，不能进入基础数学真值判断。

Refinement condition 使用归一化最大值：

```text
score = max(
  positionError / positionTolerance,
  normalVariation / normalTolerance,
  curvatureProxy / curvatureTolerance,
  boundaryRisk
)
```

`score <= 1` 可接受；`score > 1` 进入 priority queue。平面所有 probe 与双线性模型一致，应在 root patch 停止并输出最小 2 triangles。

### Quality resolution

Phase 6.8 不给 `SurfaceSamplingRequest` 增加字段。策略内部的 normalized `quality ∈ [0,1]` 由现有 `SurfaceSamplingProfile(identifier, version)` 与 `SamplingPrecisionProfile` 解析：

- quality 越高，position/normal/curvature tolerance 单调收紧；
- maximum refinement 和 evaluation allowance 只能单调增加或保持；
- quality 不能覆盖显式的 computation/output hard limit；
- profile-to-policy 映射必须带 version，进入 cache identity 和实验记录。

测试侧可以直接设置 normalized quality；生产侧在后续 Phase 才实现 profile resolver。

### Triangle budget

Adaptive 策略使用独立 budget ledger，同时跟踪：

- evaluation count；
- unique cached probes；
- output vertices；
- committed triangles；
- pending balance/transition triangles；
- maximum depth；
- cancellation/time limit。

`maximumTriangles` 是 authoritative hard limit。一次 quadtree split 提交前必须预计算：

```text
selected split
 + required 2:1 balancing
 + conforming transition triangulation
 = exact triangle delta
```

只有完整 transaction 不超过 triangle budget 时才提交；不能先细分再截断 index buffer。预算不足时保留最后一个合法 mesh，并将未完成 patch 写入 unresolved regions，validation 至少为 `conditional`。

### Crack-free topology

叶节点必须满足相邻 depth difference `<= 1`。Mesh assembler 使用共享 dyadic vertex cache，并为 coarse/fine 边界生成 conforming transition triangles；禁止产生 T-junction、重复缝边或由 RenderingCore 推断连接关系。

最终仍输出现有 counter-clockwise triangle indices。Renderer 只消费 `TriangleMesh`，不需要知道 quadtree、quality 或 refinement reason。

### Discontinuity and failure semantics

- `mixedBoundary` 在预算允许时优先于普通 curvature refinement；
- 无法隔离的 boundary 进入 `unresolvedBoundaryRegions`，不跨越连接；
- analysis evidence 继续进入 excluded regions 和 evidence references；
- 有合法 mesh 但存在 excluded/unresolved/budget termination 时为 `conditional`；
- 没有任何合法 sample/triangle 时为 `failed`；
- cancellation 或 evaluator exhaustion 返回最后一个合法部分结果及明确 termination reason。

Adaptive refinement 只能提高局部离散质量，不能把未知定义域结论升级为数学上已验证。

### Production migration seam

后续生产实现应新增 strategy selection seam，并让 legacy 与 adaptive strategy 同时实现相同的 Surface input/output boundary。Phase 6.8 不改变默认 strategy。切换时需要：

1. shadow comparison；
2. 固定 fixture 与 deterministic hash；
3. triangle/evaluation budget 证明；
4. crack、discontinuity 和 topology gate；
5. App 端显式 rollout decision。
