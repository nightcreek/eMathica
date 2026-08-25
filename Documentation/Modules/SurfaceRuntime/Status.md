---
module: SurfaceRuntime
category: Rendering
status: Implementing
progress: 35
priority: High
architecture_role: foundation
dependencies:
  - GeometryKernel
  - SamplingEngine
  - MathEngine
current_version: V3
versions:
  - version: V1
    status: Deprecated
    progress: 100
  - version: V2
    status: Deprecated
    progress: 100
  - version: V3
    status: Implementing
    progress: 35
---

# SurfaceRuntime — Status

## Current Stage:
- **当前版本 V3** 为生产曲面运行时；V1/V2 产品运行时链已于 2026-08-16 清理为 V3-only。
- V1（交互模式）与 V2（Efficient）为历史代际，已 Deprecated（legacy 链已删除，见 ADR-004）。
- 进度为估算值：基于已完成的 legacy 清理与 V3 核心能力，以及尚未展开的
  Geometry/Sampling 契约对接与 Solid 集成的文档证据估算，约 35%，非精确度量。

## Completed:
- Phase 8A-2.5A：V1/V2 产品运行时链删除（2026-08-16），无 V2 compatibility 类型。
- V3 核心：coordinator、progressive preview（渐进预览）、cross-tick 采样复用、
  mesh fragment LRU、revision fence、stale 抑制。
- 后端：Metal 为主 3D 渲染后端（MathematicalMetalView、MetalRenderBackend、
  RendererFrameTimingV3、Mathematical3DView、MathematicalCamera 等）；
  SceneKit 不作为新基础；RealityKit 仅可选适配器。
- SpaceWireframeRenderer 保留为回归/fallback（CPU 投影）。
- Benchmark 包（EMathicaSurfaceRuntimeBenchmark）提供场景基准与运行时观测；
  EMathicaSurfaceRenderingBridge（SurfaceRenderArtifactRenderingBridgeV3）。

## Developing:
- V3 运行时持续演进与观测（帧时序、复用与缓存调优）。
- 实时视口渲染最新完整不可变快照；帧循环不等待 CAS/求值/采样
  （设计约束，持续遵守）。

## Blocked:
- 无已记录阻塞项（Unknown）。
- 架构性前提：统一数学采样源与 Solid 集成依赖 Geometry/Sampling 契约
  （Roadmap.md Phase 2/3）就绪。

## Next:
- 待 Geometry/Sampling 契约就绪后接入统一数学采样路径与 Solid Metal 集成
  （Roadmap Phase 3）。
- 保持坐标约定显式转换（数学 Z-up ↔ SpaceCamera Y-up）与渲染器即消费者的边界。
