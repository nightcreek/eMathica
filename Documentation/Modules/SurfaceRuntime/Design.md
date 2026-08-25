# SurfaceRuntime — Design

## Purpose
SurfaceRuntime 是 eMathica 的 Rendering 模块，对应
`EMathicaRenderingCore`、`EMathicaSurfaceRenderingBridge`、`EMathicaSurfaceRuntimeBenchmark` 三个包。
它负责把已验证的数学曲面定义在实时视口中呈现为 3D 画面，
以 V3 生产运行时为核心，替代已清理的 V1/V2 产品运行时链。

## Product Goal
提供实时、稳定、可观测的 3D 曲面渲染运行时：
- 视口始终渲染最新完整不可变快照，帧循环不等待 CAS/求值/采样；
- 交互 profile 与最终质量 profile 共享同一数学源；
- 为 Solid 计算器与后续导出提供统一渲染基础，并保持与 Geometry/Sampling 契约的消费方边界。

## Core Concept
- **V3 生产运行时**：coordinator 统筹渲染生命周期；
  progressive preview 渐进预览；cross-tick 采样复用；mesh fragment LRU 缓存；
  revision fence 防旧写新；stale 结果抑制。
- **渲染后端**：Metal 为主 3D 渲染后端（MathematicalMetalView、MetalRenderBackend、
  RendererFrameTimingV3、Mathematical3DView、MathematicalCamera 等）；
  SceneKit 不作为新基础；RealityKit 仅作可选适配器。
- **快照渲染模型**：实时视口渲染最新完整不可变快照，frame 循环不阻塞于 CAS/求值/采样。
- **兼容路径**：SpaceWireframeRenderer 保留为回归对照与 fallback（CPU 投影）。
- **观测性**：RendererFrameTimingV3 帧时序与 EMathicaSurfaceRuntimeBenchmark 场景基准/运行时观测。

## Architecture Idea
- **数学定义权威，mesh/GPU 是派生缓存**：采样与 mesh 是数学定义的派生数据，
  可随时按 revision 重建，不作为数学真相来源。
- **渲染器是消费者**：渲染包不执行 CAS/依赖求值，只消费已就绪的不可变快照，
  与 GeometryKernel"渲染器是消费者"一致。
- **同一数学源**：交互 profile 与最终质量 profile 共享同一数学定义与采样源，
  仅 profile 参数不同，避免双渲染路径语义漂移。
- **坐标约定显式转换**：数学 Z-up 与 SpaceCamera Y-up 之间存在显式坐标置换，
  不隐式假设，避免数学坐标与相机坐标混用。

## Design Constraints
- V1/V2 产品运行时链已于 2026-08-16 清理为 V3-only
  （见 Archive/SurfaceRuntimeV3/Phase8A25ALegacyCleanup.md），不得重建 V1/V2 compatibility 类型。
- 实时帧循环不得等待 CAS/求值/采样；stale 样本不得覆盖当前 revision（revision fence）。
- 渲染包不承载数学语义；渲染器是消费者。
- 坐标转换必须显式声明（Z-up ↔ Y-up 置换）。
