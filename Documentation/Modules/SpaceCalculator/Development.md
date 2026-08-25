# SpaceCalculator — Development

按 Phase 整理的开发记录；仅记录有证据的阶段。未来计划单独列出并标 Planned。

# Phase MVP wireframe 路径

```yaml
roadmap:
  id: space-calculator.mvp-wireframe
  name: MVP wireframe path
  order: 10
  status: Completed
  current: false
  steps:
    - id: space-calculator.mvp-wireframe.geometry-values
      name: Numeric spatial values and geometry definitions
      order: 10
      status: Completed
      current: false
    - id: space-calculator.mvp-wireframe.cpu-renderer
      name: CPU wireframe renderer
      order: 20
      status: Completed
      current: false
    - id: space-calculator.mvp-wireframe.interaction
      name: Selection and camera interaction
      order: 30
      status: Completed
      current: false
```

Status: Completed
Goal: 建立 3D 数学世界 MVP 的最小可视路径。
Implementation:
- 提供数值 WorldPoint3D / Vector3D；
- SpaceCameraState（相机状态）；
- GeometryDefinition（点、线段、线、面定义）；
- CPU 投影 wireframe 渲染（SpaceWireframeRenderer，输出面向 SwiftUI 的 wireframe 点/线段/多边形）；
- 选择与相机交互。
Validation:
- wireframe 作为回归 oracle 与临时 fallback 保留；
- 不扩展为最终表面/渲染架构。
Known Issues:
- 当前无公式驱动 3D 曲线/曲面；
- 无依赖服务；
- 无 Metal 表面渲染器。
Next Step: 接入 SurfaceRuntime V3。

# Phase SurfaceRuntime V3 接入

```yaml
roadmap:
  id: space-calculator.surface-runtime-v3
  name: SurfaceRuntime V3 integration
  order: 20
  status: Completed
  current: false
  next: true
  steps:
    - id: space-calculator.surface-runtime-v3.canvas-path
      name: SpaceCanvasView V3 path
      order: 10
      status: Completed
      current: false
```

Status: Completed
Goal: 将曲面运行时切换至 SurfaceRuntime V3。
Implementation: SpaceCanvasView 只走 V3；wireframe 保留为回归/fallback。
Validation: Unknown（2026-08-16 文档确认 Space 为 V3-only）。
Known Issues: Unknown
Next Step: 遗留清理。

# Phase 8A-2.5A 遗留清理

```yaml
roadmap:
  id: space-calculator.v3-legacy-cleanup
  name: V3 legacy cleanup
  order: 30
  status: Completed
  current: false
  steps:
    - id: space-calculator.v3-legacy-cleanup.space
      name: Space V3-only cleanup
      order: 10
      status: Completed
      current: false
```

Status: Completed
Goal: 清理 SurfaceRuntime V3 之前的遗留（2026-08-16）。
Implementation: 完成 Phase8A25ALegacyCleanup 定义的清理工作，Space 进入 V3-only 状态。
Validation: Unknown
Known Issues: Unknown
Next Step: 推进 Solid Calculator 目标。

# Solid Calculator（未来计划）

```yaml
roadmap:
  id: space-calculator.solid-calculator
  name: Solid Calculator
  order: 40
  status: Planned
  current: false
  next: true
  next_action: 待 GeometryKernel 统一架构与采样/渲染层成熟后启动。
  steps:
    - id: space-calculator.solid-calculator.geometry-contract
      name: GeometryKernel-aligned Solid contract
      order: 10
      status: Planned
      current: false
    - id: space-calculator.solid-calculator.rendering
      name: Metal rendering direction
      order: 20
      status: Planned
      current: false
    - id: space-calculator.solid-calculator.formula-geometry
      name: Formula-driven 3D geometry and dependency service
      order: 30
      status: Planned
      current: false
```

Status: Planned
Goal: 达成 3D 数学工件（Solid Calculator）目标。
Implementation:
- 按 GeometryKernel 统一架构推进（几何/采样/渲染分层）；
- Metal 迁移方向；
- 数学 Z-up 与现有 Y-up / -Z forward 的显式轴置换；
- 公式驱动 3D 曲线/曲面与依赖服务。
Validation: Unknown
Known Issues: Unknown
Next Step: 待 GeometryKernel 统一架构与采样/渲染层成熟后启动。
