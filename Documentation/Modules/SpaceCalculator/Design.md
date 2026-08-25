# SpaceCalculator — Design

## Purpose
Space 是 eMathica 的 3D 数学世界（MVP）。用户在此创建与探索空间几何对象；其持久输出是数学 3D 工件，而非可编辑的 mesh 资产。

## Product Goal
- 最终目标是 Solid Calculator：稳定的 3D 数学可视化与数学 3D 工件。
- 分阶段能力：显式曲面 z=f(x,y)、参数曲面 r(u,v)、隐式曲面 F(x,y,z)=0、3D 曲线、传统空间几何；体积与标量/矢量场为后续阶段。
- 当前为 3D 数学世界 MVP，处于开发中（进度约 25%，估算）。
- MVP 基线：wireframe 路径（WorldPoint3D/Vector3D、SpaceCameraState、GeometryDefinition、CPU 投影、选择/相机交互）已可用；SurfaceRuntime V3 为当前运行时。

## Core Concept
- 数学 3D 工件是持久输出：
  - 三角形/折线数据是派生的、可复现、可丢弃的渲染产物；
  - mesh 永远不是持久几何工件。
- 坐标约定必须显式转换：数学约定 Z-up 与现有 SpaceCamera 的 Y-up、-Z forward 存在轴约定差异，需要显式轴置换，不做隐式假设。

## Architecture Idea
- MVP 走 wireframe 路径：
  - 数值 WorldPoint3D / Vector3D；
  - SpaceCameraState（相机状态）；
  - GeometryDefinition（点、线段、线、面定义）；
  - CPU 投影的 SpaceWireframeRenderer；
  - 选择与相机交互。
- SurfaceRuntime V3 已接入：SpaceCanvasView 只走 V3；wireframe 保留为回归 oracle 与临时 fallback。
- 3DGeometryKernel 提案已被 GeometryKernel 统一架构取代：
  - Plane 与 Solid 共享契约而非实现；
  - 数学几何、采样、渲染分层（MathCore → GeometryCore → SamplingEngine → 渲染适配器）；
  - 数值 WorldPoint3D/Vector3D 与 SpaceCameraState 属渲染侧，不是符号几何类型。
- Metal 是 3D 渲染后端迁移方向（深度/相机矩阵、管线、拾取、双/三缓冲等）；SurfaceRuntime V3 是当前运行时。
- wireframe 路径保留策略：作为回归 oracle 与临时 fallback，不扩展为最终表面/渲染架构。

## Design Constraints
- 当前能力边界：无公式驱动 3D 曲线/曲面、无依赖服务、无 Metal 表面渲染器。
- 不把 wireframe 路径扩展为最终表面渲染架构。
- 数学语义与渲染实例变换必须分离；渲染不进行数学修正或自动重采样。
- 渲染器线程不执行 CAS、依赖求值、采样或大型缓冲上传。
- 曲面采样与运行时归属单一所有者：Space 运行时是曲面采样、运行时准入与 Metal 渲染的唯一所有者。
- GeometryDefinition 当前混合 2D 锚点与数值 3D 视值，属待迁移结构（GeometryKernel 迁移决策），不扩展到新核心。
