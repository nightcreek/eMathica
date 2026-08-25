# SurfaceRuntime — Development

# Phase 8A-2.5A — V1/V2 Legacy 清理

```yaml
roadmap:
  id: surface-runtime.v1-v2-legacy-cleanup
  name: V1/V2 legacy cleanup
  order: 10
  status: Completed
  current: false
  steps:
    - id: surface-runtime.v1-v2-legacy-cleanup.remove-legacy-chain
      name: Remove legacy V1/V2 runtime chain
      order: 10
      status: Completed
      current: false
    - id: surface-runtime.v1-v2-legacy-cleanup.migrate-call-sites
      name: Migrate call sites to V3
      order: 20
      status: Completed
      current: false
    - id: surface-runtime.v1-v2-legacy-cleanup.preserve-v3-contract
      name: Preserve V3 support contracts
      order: 30
      status: Completed
      current: false
```

Status: Completed（2026-08-16）
Goal: 将 Space 模块 app 层 V1/V2 产品运行时链清理为 V3-only 收尾，消除 V2 类型构建错误源头。
Implementation:
- 删除 V2 facade/controller/dispatcher/unified/representation consumers/viewport clipper/renderer consumers/bounded evaluator/diagnostics 与 legacy 采样服务（app 层 16 文件）；
- 调用点迁移为直接 V3；
- 保留 V3 依赖的 C 类文件（SurfaceRuntimeExpressionSourceV2 的 loweredExpression/fingerprint、SpaceGeometryExpressionClassifier）。
Validation: 删除后构建错误消除；未修改 SurfaceSampling V3 / Progressive Preview / V3 coordinator / V3 rendering lifecycle；未新增任何 V2 compatibility type。
Known Issues: Unknown。
Next Step: V3 运行时能力完善与观测。

# Phase 8A2 — 渐进式预览（Progressive Preview）

```yaml
roadmap:
  id: surface-runtime.progressive-preview
  name: Progressive preview
  order: 20
  status: Completed
  current: false
  steps:
    - id: surface-runtime.progressive-preview.v3-coordinator
      name: Integrate progressive preview into V3 coordinator
      order: 10
      status: Completed
      current: false
```

Status: Completed
Goal: 视口先显示粗粒度结果再渐进细化，保证实时交互不阻塞。
Implementation: progressive preview 纳入 V3 coordinator；与 revision fence 配合抑制 stale 结果。
Validation: 帧循环不等待 CAS/求值/采样；渲染最新完整不可变快照。
Known Issues: Unknown。
Next Step: 后续能力扩展（跨 tick 采样复用、mesh fragment LRU 等）。

# Phase 8B — 采样复用与缓存

```yaml
roadmap:
  id: surface-runtime.sampling-reuse-cache
  name: Sampling reuse and cache
  order: 30
  status: Completed
  current: false
  steps:
    - id: surface-runtime.sampling-reuse-cache.cross-tick-reuse
      name: Cross-tick sampling reuse
      order: 10
      status: Completed
      current: false
    - id: surface-runtime.sampling-reuse-cache.mesh-fragment-lru
      name: Mesh fragment LRU
      order: 20
      status: Completed
      current: false
    - id: surface-runtime.sampling-reuse-cache.coverage-audit
      name: Cross-tick coverage continuity audit
      order: 30
      status: Completed
      current: false
```

Status: Completed
Goal: 减少跨帧重复采样与 mesh 重建，提升运行时稳定与性能。
Implementation: cross-tick 采样复用（8B1/8B1-2/8B3-1A/8B3-2A 系列）；mesh fragment LRU（8B2）；cross-tick coverage continuity 审计（8B3-2）。
Validation: 复用连续性审计与 telemetry 覆盖（8B1-2、8B3-2A）。
Known Issues: Unknown。
Next Step: 结合 Benchmark 包观测持续调优。

# 当前阶段 — V3 运行时演进与观测

```yaml
roadmap:
  # Migration ambiguity: current is inherited from the current phase's
  # Implementation section; individual item activity is not separately evidenced.
  id: surface-runtime.v3-evolution-observability
  name: V3 runtime evolution and observability
  order: 40
  status: Implementing
  current: true
  next: true
  next_action: 待 Geometry/Sampling 契约（Phase 2/3）就绪后接入统一数学采样源与 Solid 集成。
  steps:
    - id: surface-runtime.v3-evolution-observability.rendering-core
      name: Rendering core backend and timing
      order: 10
      status: Implementing
      current: true
    - id: surface-runtime.v3-evolution-observability.rendering-bridge
      name: Surface rendering bridge V3
      order: 20
      status: Implementing
      current: true
    - id: surface-runtime.v3-evolution-observability.benchmark
      name: Runtime benchmark and observability
      order: 30
      status: Implementing
      current: true
  # Migration ambiguity: Geometry/Sampling prerequisites are cross-module and
  # have no pilot-local phase IDs, so depends_on is intentionally omitted.
```

Status: Implementing
Goal: 维持 V3 为生产曲面运行时，完善渲染后端与运行时观测。
Implementation:
- EMathicaRenderingCore：MathematicalMetalView、MetalRenderBackend、RendererFrameTimingV3、Mathematical3DView、MathematicalCamera；
- EMathicaSurfaceRenderingBridge：SurfaceRenderArtifactRenderingBridgeV3 等；
- EMathicaSurfaceRuntimeBenchmark：场景基准与运行时观测；
- SpaceWireframeRenderer 保留为回归/fallback（CPU 投影）。
Validation: 依据 Benchmark 包观测数据与回归测试；具体阈值 Unknown。
Known Issues: Unknown。
Next Step: 待 Geometry/Sampling 契约（Phase 2/3）就绪后接入统一数学采样源与 Solid 集成。
