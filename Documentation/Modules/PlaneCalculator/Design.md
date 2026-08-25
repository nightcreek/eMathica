# PlaneCalculator — Design

## Purpose
Plane 是 eMathica 的 2D 数学世界。用户在此输入表达式、构造几何对象并完成数学创作；其持久输出是 2D 数学工件（函数、曲线、几何对象与构造关系），而非截图或折线。

## Product Goal
- 对标 GeoGebra 的 2D 数学工作台，提供函数绘图、几何对象与构造、动态几何能力。
- 2026-06 文档各维度完成度约：几何对象 ~55%、构造 ~45%、动态几何 ~60%、函数绘图 ~70%、CAS ~30%、输入 ~65%、对象面板 ~35%、导出 ~25%，整体约 50%。
- 长期方向：椭圆/抛物线/双曲线/向量/多边形工具、区域填色、样式、动画、导出。

## Core Concept
- 对象与工具优先：以数学对象为第一公民，工具围绕对象组织。
- 统一空间交互语言：单击预览、双击进入、长按管理，跨模块保持一致。
- 作品为主角：用户创作的结果是数学作品，而非编辑会话的副产品。

## Architecture Idea
- 数学语义/采样/渲染分层（GeometryKernel 统一架构）：
  - MathCore 拥有表达式与语义；
  - 采样路径收敛为单一权威数学采样路径；
  - 渲染只做呈现，不进行数学修正或自动重采样。
- 现状（GeometryKernel/Architecture.md §3.1）：Plane 存在多条采样路径待收敛：
  - GraphIntentSampler2D 集成；
  - PlaneSampleSetAdapter；
  - PlaneFallbackSamplingService；
  - PlaneLegacyExplicitSampling；
  - app 内 ParametricCurveSampler；
  - 决策：不保留永久双引擎，先建立 parity fixtures，再保留一条权威数学采样路径供预览、提交渲染、命中测试与导出共用。
- PlaneRenderScene（PlaneRenderSceneDesign.md）：在数学对象/采样与任何输出后端之间引入不可变、渲染器无关的渲染场景，承载对象关联、GraphIntent、采样几何、区域拓扑、样式、z 序、视口与诊断的关联。
- 场景构建管道：MathObject 快照 → 语义意图解析（GraphIntent + 诊断）→ 既有采样器产出 SampleSet2D / 遗留几何 → 适配器归一化 → 场景构建器 → PlaneRenderScene → 目标适配器（live Canvas / Core Graphics PNG / SVG / 动画帧）。
- 边界划分：
  - SampleSet2D 保留在采样边界，经纯适配器归一化，不变成万能载荷；
  - MathObject.id 作为基础身份，持久 schema 不变；
  - MathStyle 作为持久化基础样式快照；
  - 区域拓扑保守映射，未证明的洞/组件不臆造，未知拓扑保留为诊断。
- 分阶段落地：Phase 0 契约冻结 → Phase 1 适配器双轨 → Phase 2 Canvas 消费 → Phase 3 预览/PNG 对等 → Phase 4 SVG → Phase 5 动画帧；任何阶段不引入新采样算法。

## Design Constraints
- 持久输出必须是数学工件：数学语义不被数值采样替代；三角形/折线数据是派生的、可复现、可丢弃的渲染产物。
- PlaneRenderScene 不拥有采样算法、不存储 SwiftUI/Core Graphics 路径或平台视图；场景几何始终是世界空间数值数据。
- 采样策略变更须先通过 parity 验证；不保留永久双引擎；陈旧场景不得发布（陈旧对象不得被当作当前对象复用）。
- 场景身份与缓存：GraphIntent 运行时载荷保留原值，描述层使用版本化 canonical 指纹；视口 token 记录世界矩形、像素尺寸、比例与 y 轴方向。
- 颜色 token 解析目标特定：live Canvas 用当前主题，PNG/SVG 导出需显式确定性调色板；选择状态是场景渲染状态，不改变 MathObject.style。
- 删除源对象依赖策略（unlink 保留派生 vs deleteAffected 递归删除下游）在设计层面尚未冻结，须在 Plane v1.0 前裁定。
