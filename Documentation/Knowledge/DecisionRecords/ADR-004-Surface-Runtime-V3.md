---
id: ADR-004
status: Adopted
modules:
  - SurfaceRuntime
  - SpaceCalculator
---

# ADR-004 — Surface Runtime V3（3D 曲面运行时第三代）

**状态**：Adopted（V3-only 已完成 legacy 清理，生产化进行中）
**日期**：2026-08-16（Phase 8A-2.5A V1/V2 legacy cleanup）
**来源证据**：`Documentation/Archive/SurfaceRuntimeV3/Phase8A25ALegacyCleanup.md`、`SharedLibraries/EMathicaSurfaceRenderingBridge/Sources/`（SurfaceRenderArtifactRenderingBridgeV3 等）、`EMathicaRenderingCore/Sources/`（RendererFrameTimingV3、MetalRenderBackend、MathematicalMetalView）、`EMathicaSurfaceRuntimeBenchmark/`、`EMathicaSamplingEngine/Documentation/SurfaceMeshStitcherV2Legacy.md`

## Context

Space/Solid 的 3D 曲面渲染经历了多代运行时。V1/V2 路径（SurfaceRuntimeControllerV2、FacadeV2、DispatcherV2、legacy region sampling、SurfacePatchStreamingV2 等）与 V3 并存时，`SpaceCanvasView` 出现构建错误源头（引用已删除的 `SurfacePatchLifecycleEventV2`），且 legacy 路径不再被 V3 依赖。

## Problem

- V2 compatibility layer 没有生产价值（V3 coordinator 不依赖它），却带来构建错误与双轨维护成本。
- 采样/网格生成历史上依赖 `SurfaceMeshStitcherV2` 修复层；其生产方向已转向「balanced adaptive sampling + topology-safe mesh generation」。
- 需要稳定、可测量、可回归的实时 3D 运行时，且渲染线程永不等待 CAS/采样。

## Decision

1. **V3 是生产曲面运行时**：V3 coordinator 统一 surface sampling、progressive preview（粗→细）、cross-tick 采样复用（settled reuse）、mesh fragment LRU 缓存、revision fence 与 stale 结果抑制。
2. **删除 V1/V2 产品运行时链**（Controller/Facade/Dispatcher/Unified/Representation consumers/legacy 采样服务），`SpaceCanvasView` 只走 V3；保留被 V3 使用的少量文件（如 `SurfaceRuntimeExpressionSourceV2` 的 loweredExpression/fingerprint）。
3. `SurfaceMeshStitcherV2` 降级为 legacy 修复层：默认关闭（`EMATHICA_ENABLE_LEGACY_STITCH=1` 才启用），仅用于回归/调试/导入 mesh 修复；新代码不得依赖它。
4. 渲染后端以 **Metal 为主**（`MetalRenderBackend`、`MathematicalMetalView`、`RendererFrameTimingV3`）；Space wireframe 保留为回归 oracle 与临时 fallback，不是最终表面渲染器。
5. 实时视口渲染最新完整不可变快照；帧循环不等待 CAS/求值/采样/大缓冲上传/shader 编译。
6. 可观测性：`EMathicaSurfaceRuntimeBenchmark` 提供场景基准、artifact coverage 审计与运行时观测。

## Consequences

- 正面：单一 V3 生产路径，legacy 维护成本移除；渲染与采样边界清晰；可测量、可回归。
- 代价：V2 文件删除是一次性破坏性清理；任何依赖 V2 类型的并行分支需先迁移。
- 约束：V3 coordinator 与 lifecycle 代码列为禁止修改区（见 legacy cleanup 文档的约束遵守说明）。
