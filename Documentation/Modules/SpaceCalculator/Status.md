---
module: SpaceCalculator
category: Calculator
status: Implementing
progress: 25
priority: Medium
architecture_role: consumer
dependencies:
  - MathEngine
  - GeometryKernel
  - SamplingEngine
  - SurfaceRuntime
  - WorkspaceInfrastructure
---

## Current Stage:
实现中（Implementing）。当前进度 25%（估算值）。MVP wireframe 路径与 SurfaceRuntime V3 接入已完成，处于向 Solid Calculator（3D 数学工件）演进阶段。

## Completed:
- MVP wireframe 路径：
  - 数值 WorldPoint3D / Vector3D；
  - SpaceCameraState（相机状态）；
  - GeometryDefinition（点、线段、线、面定义）；
  - CPU 投影 wireframe 渲染（SpaceWireframeRenderer，输出面向 SwiftUI 的 wireframe 点/线段/多边形）；
  - 选择与相机交互。
- SurfaceRuntime V3 接入：SpaceCanvasView 只走 V3（V3 为当前运行时）。
- 遗留清理（Phase 8A-2.5A，2026-08-16）：Space 进入 V3-only 状态。
- GeometryKernel 统一架构将数值 WorldPoint3D/Vector3D 与 SpaceCameraState 归为渲染侧（迁移决策）。

## Developing:
- 向 Solid Calculator 演进：数学 3D 工件作为持久输出（显式/参数/隐式曲面等）。
- 与 GeometryKernel 统一架构集成（几何/采样/渲染分层、依赖服务）。
- Metal 渲染方向准备。

## Blocked:
- 现状能力边界：
  - 无公式驱动 3D 曲线/曲面；
  - 无依赖服务；
  - 无 Metal 表面渲染器。
- 坐标约定差异（数学 Z-up vs 现有 SpaceCamera Y-up、-Z forward）需显式轴置换，尚未统一。
- 3DGeometryKernel 提案已被 GeometryKernel 统一架构取代，需按统一架构推进而非旧提案。

## Next:
- 按 GeometryKernel 统一架构推进 3D 数学能力（显式/参数/隐式曲面等）。
- Metal 迁移。
- 保持 wireframe 作为回归 oracle / fallback。
- 曲面采样与运行时保持单一所有者（Space 运行时）。
