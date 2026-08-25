---
module: PlaneCalculator
category: Calculator
status: Stabilizing
progress: 70
priority: High
architecture_role: consumer
dependencies:
  - MathEngine
  - GeometryKernel
  - SamplingEngine
  - CommandSystem
  - WorkspaceInfrastructure
---

## Current Stage:
稳定化阶段（Stabilizing）。当前进度 70%（估算值，基于 2026-06 现状文档与 Phase 2 主开发状态）。MVP 主闭环已完成，当前进行稳定化与回归覆盖，并处理 P1 遗留问题。

## Completed:
- MVP 主闭环（2026-06 文档，Pass）：
  - 新建 Plane 项目 → 工作区打开；
  - 输入表达式 → 草稿预览渲染；
  - 提交函数 → 创建带名称的对象；
  - 创建几何对象：点、线段、线、射线、圆、弧；
  - 构造：交点、中点、平行、垂直；
  - 选择对象 → 拖动编辑 → 删除；
  - 保存项目 → 生成 preview.png；
  - 首页显示缩略图；
  - 重开项目 → 所有对象恢复。
- 自动化测试通过：PlaneFunctionPreviewConsistencyTests、PlaneObjectNamingServiceTests、ProjectPreviewRendererTests、PlaneToolingTests、eMathicaUITestsLaunchTests。
- Phase 0 仓库/能力审计（Completed）。
- Phase 1 HomeFeature 迁移（Completed）。
- vs GeoGebra 完成度基线（2026-06 文档）：
  - 整体约 50%；
  - 几何对象 ~55%、构造 ~45%、动态几何 ~60%、函数绘图 ~70%；
  - CAS ~30%、输入 ~65%、对象面板 ~35%、导出 ~25%。

## Developing:
- Phase 2 Plane 稳定化与回归覆盖（当前主开发模块，Implementing）：
  - 围绕 MVP 主闭环开展回归覆盖；
  - 处理 2026-06 审计发现的 P1 遗留问题。

## Blocked:
- 已知 P1 问题：函数命名双路径；删除源对象依赖策略未冻结；输入栏创建/编辑模式不可区分；提交错误不可见；macOS 键盘捕获缺失。
- WorkspaceKit 测试上下文使用 PlaneGeometryStubs 导致 11 个测试失败（详见 Workspace 模块文档）。

## Next:
- 修复 P1：统一函数命名逻辑、冻结删除源对象依赖策略、输入栏模式指示、提交错误可见性。
- 修复 WorkspaceKit 测试上下文（改用真实 PlaneGeometryResolver）。
- 推进 PlaneRenderScene：适配器双轨 → Canvas 消费 → 预览/PNG 对等 → SVG → 动画帧。
- 长期：椭圆/抛物线/双曲线/向量/多边形工具、区域填色、样式、动画、导出。
