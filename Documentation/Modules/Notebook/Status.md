---
module: Notebook
category: Calculator
status: Designed
progress: 15
priority: Medium
architecture_role: consumer
dependencies:
  - WorkspaceInfrastructure
  - MathEngine
  - DocumentAndExport
  - CommandSystem
---

## Current Stage:
设计完成（Designed）。当前进度 15%（估算值）。MVP 设计（NotebookWorkspaceMVP）已完成；NotebookCore 包与 UnifiedCanvas 架构实现推进中。

## Completed:
- MVP 设计（NotebookWorkspaceMVP）：
  - 组合层定位（非第二数学模型）；
  - Formula Cell 只存 EditorState + ObjectReference，MathObject 留在 document.json 由 Plane 语义降级路径创建；
  - notebook.json 为 document.json 可选兄弟，写入原子、从不重写 document.json；
  - NotebookWorkspaceTransaction（before/after 快照）与 Formula 事务生命周期（pending/committed/failed/cancelled，仅 committed 进 undo/redo）；
  - Text Cell 持久化 RichTextDocument（schema v2，兼容 v1 blocks）；
  - ObjectProjection 持久化类型化投影种类（planeGraph/planeGeometry/spaceSurface/spaceGeometry）；
  - Notebook 命令为 CommandRuntime 之上的适配器，CASCommandBackend 为唯一执行层；
  - NotebookCommandResultArtifact 挂在 DerivationCell（历史记录，非响应式重算）；
  - 结构化代换从 lowered Expr 收集变量（无原始字符串解析）。

## Developing:
- EMathicaNotebookCore 包实现（持久化与数据模型）：
  - NotebookDocument / NotebookJSONCodec；
  - 各 Cell 类型（Text/Formula/Object/Derivation）；
  - NotebookRenderPlan 与渲染器接口；
  - 布局模型与 Canvas 文档、墨迹基础。
- UnifiedCanvas 架构实现：
  - NotebookCanvasDocument 可选 sidecar；
  - 统一对象模型；
  - 运行时适配器 registry；
  - PDF/DOCX 两阶段导入边界。

## Blocked:
- Unknown（无已知阻塞证据）。

## Next:
- 继续 NotebookCore 包与 UnifiedCanvas 实现。
- 接入 Workspace 会话（NotebookWorkspaceSession 与依赖图失效）与导出管线。
