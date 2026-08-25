# Notebook — Development

按 Phase 整理的开发记录；仅记录有证据的阶段。未来计划单独列出并标 Planned。

# Phase MVP 设计

```yaml
roadmap:
  id: notebook.mvp-design
  name: Notebook Workspace MVP design
  order: 10
  status: Completed
  current: false
  steps:
    - id: notebook.mvp-design.workspace-contract
      name: Notebook Workspace MVP contract
      order: 10
      status: Completed
      current: false
    - id: notebook.mvp-design.formula-reference
      name: Formula Cell reference model
      order: 20
      status: Completed
      current: false
    - id: notebook.mvp-design.transaction-lifecycle
      name: Notebook transaction lifecycle
      order: 30
      status: Completed
      current: false
    - id: notebook.mvp-design.text-persistence
      name: Text Cell persistence
      order: 40
      status: Completed
      current: false
    - id: notebook.mvp-design.object-projection
      name: Typed ObjectProjection kinds
      order: 50
      status: Completed
      current: false
    - id: notebook.mvp-design.command-adapter
      name: Command adapter and CAS backend boundary
      order: 60
      status: Completed
      current: false
    - id: notebook.mvp-design.structured-substitution
      name: Structured substitution from lowered Expr
      order: 70
      status: Completed
      current: false
```

Status: Completed
Goal: 完成 Notebook Workspace MVP 设计。
Implementation:
- 产出 NotebookWorkspaceMVP 设计：组合层定位（非第二数学模型）；
- Formula Cell 引用模型（EditorState + ObjectReference，MathObject 由 Plane 语义降级路径创建）；
- notebook.json 为 document.json 可选兄弟；
- 事务生命周期（pending/committed/failed/cancelled）；
- Text Cell RichTextDocument（schema v2）；
- ObjectProjection 类型化投影种类；
- 命令适配器与 CASCommandBackend 唯一执行层；
- 结构化代换（从 lowered Expr 收集变量）。
Validation: 设计文档确立边界：仅 committed 事务进 undo、缺失引用出诊断、命令准备无副作用、MathObject schema 不变。
Known Issues: Unknown
Next Step: 进入 NotebookCore 包与 UnifiedCanvas 架构实现。

# Phase NotebookCore 包实现

```yaml
roadmap:
  # Migration ambiguity: current is inherited from the existing Developing
  # section; individual item activity is not separately evidenced.
  id: notebook.notebook-core
  name: NotebookCore package implementation
  order: 20
  status: Implementing
  current: true
  next: true
  next_action: 继续实现并接入应用层。
  steps:
    - id: notebook.notebook-core.document-model
      name: NotebookDocument, JSON codec, and Cell types
      order: 10
      status: Implementing
      current: true
    - id: notebook.notebook-core.render-plan
      name: NotebookRenderPlan and renderer interfaces
      order: 20
      status: Implementing
      current: true
    - id: notebook.notebook-core.layout-canvas
      name: Layout model, Canvas document, and ink foundation
      order: 30
      status: Implementing
      current: true
```

Status: Implementing
Goal: 实现 EMathicaNotebookCore 持久化与数据模型包。
Implementation:
- NotebookDocument / NotebookJSONCodec（schema 版本归一与迁移）；
- TextCell（RichTextDocument，v2 兼容 v1 blocks）；
- FormulaCell（EditorState + ObjectReference）；
- ObjectCell（ObjectProjection 类型化种类）；
- DerivationCell（NotebookCommandResultArtifact）；
- NotebookRenderPlan 与渲染器接口；
- NotebookLayoutModel 布局模型；
- NotebookCanvasDocument 与墨迹（Ink）基础。
Validation: 包无 SwiftUI/Workspace/Plane/Space 依赖；缺失引用产生诊断而非合成对象。
Known Issues: Unknown
Next Step: 继续实现并接入应用层。

# Phase UnifiedCanvas 架构

```yaml
roadmap:
  # Migration ambiguity: current is inherited from the existing Implementation
  # section; individual item activity is not separately evidenced.
  id: notebook.unified-canvas
  name: UnifiedCanvas architecture
  order: 30
  status: Implementing
  current: true
  next: true
  next_action: 完成核心实现后接入 Workspace 与导出管线。
  steps:
    - id: notebook.unified-canvas.sidecar
      name: NotebookCanvasDocument sidecar
      order: 10
      status: Implementing
      current: true
    - id: notebook.unified-canvas.object-model
      name: Unified Canvas object model
      order: 20
      status: Implementing
      current: true
    - id: notebook.unified-canvas.adapter-registry
      name: Runtime adapter registry
      order: 30
      status: Implementing
      current: true
    - id: notebook.unified-canvas.document-import
      name: PDF/DOCX two-stage import boundary
      order: 40
      status: Implementing
      current: true
```

Status: Implementing
Goal: 统一 Notebook Canvas 创作表面架构。
Implementation:
- NotebookCanvasDocument 作为可选 sidecar（notebook-canvas.json）；
- 统一对象模型（text/formula/derivation/calculator view/ink/math brush/media/imported region/group）；
- MathObject 保持数学真相；
- 应用持有运行时适配器 registry（Plane/Space 转发至既有显示管线）；
- PDF/DOCX 导入采用 DocumentImportPlan 两阶段边界。
Validation: 设计确立：canvas 不存采样/mesh/GPU 状态/截图；导入只物化成功转换，其余保留未解析区域与诊断。
Known Issues: Unknown
Next Step: 完成核心实现后接入 Workspace 与导出管线。

# 未来计划

```yaml
roadmap:
  id: notebook.workspace-export-integration
  name: Notebook Workspace and export integration
  order: 40
  status: Planned
  current: false
  steps:
    - id: notebook.workspace-export-integration.session
      name: Notebook and Workspace session integration
      order: 10
      status: Planned
      current: false
    - id: notebook.workspace-export-integration.export
      name: Notebook export pipeline integration
      order: 20
      status: Planned
      current: false
```

Status: Planned
Goal: Notebook 与 Workspace 会话、导出管线的完整集成。
Implementation: Unknown（待实现进展确认；预期涉及 NotebookWorkspaceSession 依赖图失效与导出编排）。
Validation: Unknown
Known Issues: Unknown
Next Step: 依据实现进展更新。
