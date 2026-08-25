---
# Active Tasks — 结构化单一事实来源（Phase 5A-3）
# 人工只维护本 front matter；正文表格已移除。
# Generator（generate_ai_context.py）据此生成 Current Development Focus。
# 字段：module(可选，缺省=全局任务) / task / priority / status / note(可选)
tasks:
  - module: PlaneCalculator
    task: "Plane 稳定化与回归覆盖（Phase 2）"
    priority: P0
    status: Active
    note: "主开发模块；收敛多条采样路径、回归覆盖"
  - module: WorkspaceInfrastructure
    task: "修复 WorkspaceKit PlaneGeometryStubs 导致的 11 个测试失败"
    priority: P1
    status: Active
    note: "IMPLEMENTATION_REGRESSION 类；改用真实 PlaneGeometryResolver"
  - task: "文档治理与提交切分计划"
    priority: P1
    status: Planned
    note: "清理长生命周期文档，只保留当前真相"
  - module: PlaneCalculator
    task: "函数命名双路径统一（Path 1 / Path 2）"
    priority: P1
    status: Planned
    note: "需统一到共享 nextFunctionName 顺序逻辑"
  - module: PlaneCalculator
    task: "删除源对象依赖策略冻结（unlink vs deleteAffected）"
    priority: P1
    status: Planned
    note: "Plane v1.0 前冻结"
  - module: PlaneCalculator
    task: "输入栏创建/编辑模式区分、提交错误可见性"
    priority: P1
    status: Planned
    note: "P1 UI 缺口"
  - module: MathInput
    task: "macOS 键盘捕获层"
    priority: P1
    status: Planned
    note: "HardwareKeyboardCaptureView 目前 UIKit-only"
  - module: GeometryKernel
    task: "GeometryKernel Phase 1C 常见语义对象"
    priority: P1
    status: Planned
    note: "点/线/圆/圆锥/曲面等，分有界批次"
  - module: GeometryKernel
    task: "GeometryKernel Phase 1D 工件与依赖 DAG"
    priority: P1
    status: Planned
    note: "GeometryArtifact、依赖图、事务/修订模型"
  - module: GeometryKernel
    task: "GeometryKernel Phase 1E 文档/命令边界 spike"
    priority: P1
    status: Planned
    note: "中性工件信封 + 适配器原型"
  - module: MathEngine
    task: "Math Analysis 契约实现（Phase 1.5）"
    priority: P1
    status: Planned
    note: "ExpressionAnalysisProvider 适配现有 MathCore 能力"
  - module: SamplingEngine
    task: "2D 采样资产从 MathCore 提取（Phase 2A）"
    priority: P1
    status: Planned
    note: "history-preserving 文件移动，不复制算法体"
  - module: PlaneCalculator
    task: "PlaneRenderScene 迁移 Phase 1 起"
    priority: P1
    status: Planned
    note: "适配器双轨 → Canvas → PNG/SVG → 动画帧"
  - module: DocumentAndExport
    task: "PNG/SVG 导出渲染器与 App 侧服务解耦"
    priority: P1
    status: Active
    note: "当前由 app 侧 PlaneExportAdapter 桥接"
  - module: MathInput
    task: "真实 SwiftUI 数学键盘 surface"
    priority: P1
    status: Planned
    note: "MathInputUI 目前是占位 target"
  - module: SpaceCalculator
    task: "Solid（3D）计算器深化"
    priority: P2
    status: Planned
    note: "依赖 Geometry/Sampling/Rendering 契约就绪"
  - module: ArtisticModeling
    task: "Artistic Sampling（Phase 4）"
    priority: P2
    status: Planned
    note: "前置：Phase 2 生产门 + Phase 3 标准渲染通过"
  - module: Notebook
    task: "Notebook 集成（Phase 5）"
    priority: P2
    status: Active
    note: "NotebookCore 包与 UnifiedCanvas 架构实现中"
  - module: DocumentAndExport
    task: "Notebook → PDF/DOCX/Markdown 导出（Export-Document-4）"
    priority: P2
    status: Planned
  - module: OpenMathInk
    task: "OpenMathInk Collector：ZIP 导出 / macOS 适配 / 质量评估"
    priority: P2
    status: Planned
  - module: OpenMathInk
    task: "OpenMathInk Dataset 格式设计与采集启动"
    priority: P2
    status: Planned
    note: "当前仅仓库初始化"
blocked:
  - module: SpaceCalculator
    reason: "Solid 深化与 SurfaceRuntime 统一采样依赖 SamplingEngine Phase 2 生产门与 GeometryCore 契约"
  - module: ArtisticModeling
    reason: "Artistic Sampling 依赖采样生产门与标准渲染（数学门之后另立）"
  - module: PlaneCalculator
    reason: "legacy sampler 移除依赖 parity 证据与统一采样路径收敛"
---

# Active Tasks — eMathica

> 活跃任务清单（结构化单一事实来源，2026-08-24）。
> 数据全部位于本文件顶部 front matter：`tasks`（module / task / priority / status / note）与 `blocked`（module / reason）。
> 正文不再维护重复表格。生成视图（High Priority / Blocked）见 `AI/GeneratedContext.md` 的 Current Development Focus。
> 状态标记：Active（进行中）/ Planned（已规划未开始）。
