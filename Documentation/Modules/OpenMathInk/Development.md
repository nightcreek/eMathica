# OpenMathInk — Development

本文件按 Phase 整理 OpenMathInk 模块的发展历程与计划。当前证据显示：MVP 采集闭环已完成并进入稳定化（Stabilizing），后续扩展与 Dataset 格式设计处于规划（Planned）。仅记录证据支持的阶段事实，证据未覆盖处标注 Unknown。

# Phase MVP 采集闭环

```yaml
roadmap:
  # Migration ambiguity: the document says MVP is in stabilization, but does
  # not define a separate current stabilization phase.
  id: open-math-ink.mvp-collection-loop
  name: MVP collection loop
  order: 10
  status: Completed
  current: false
  steps:
    - id: open-math-ink.mvp-collection-loop.capture
      name: Handwriting capture and annotation flow
      order: 10
      status: Completed
      current: false
    - id: open-math-ink.mvp-collection-loop.persistence
      name: Local persistence and dataset export
      order: 20
      status: Completed
      current: false
    - id: open-math-ink.mvp-collection-loop.consent
      name: Contributor consent and privacy flow
      order: 30
      status: Completed
      current: false
    - id: open-math-ink.mvp-collection-loop.undo-redo
      name: Undo and redo system
      order: 40
      status: Completed
      current: false
    - id: open-math-ink.mvp-collection-loop.tests
      name: Collector compatibility and UI tests
      order: 50
      status: Completed
      current: false
```

Status: Completed
Goal: 完成本地手写采集 → LaTeX 标注 → 数据集导出闭环（Collector 工具），为 OpenMathInk Dataset 提供数据源。
Implementation:
- 样本创建/编辑/确认流程。
- PencilKit 手写捕获集成。
- LaTeX 公式键盘输入。
- 预览渲染占位（LatexRenderService 协议预留）。
- 本地持久化（JSON + PNG + .drawing）。
- 文件夹格式导出（OpenMathInkDataset_YYYYMMDD_HHMMSS/，含 manifest.json、consent.json、license.txt、privacy_notice.txt、samples/）。
- 贡献者同意书与隐私声明流程。
- 撤销/重做系统（UndoRedoManager）。
- 测试：CollectorFormulaDisplayTests、CollectorFormulaKeyboardTests、CollectorStorageCompatibilityTests。
Validation:
- MVP 功能清单均已落地：手写画布、LaTeX 标注、本地持久化、数据集导出、同意书管理均完成。
- 正在进行稳定化（Stabilizing）。
Known Issues:
- 暂无已确认的缺陷记录（Unknown）。
Next Step: 在稳定化基础上启动扩展项（ZIP 导出、macOS 适配等）。

# Phase 扩展（ZIP 导出 / macOS 适配）

```yaml
roadmap:
  id: open-math-ink.platform-export-extension
  name: ZIP export and macOS extension
  order: 20
  status: Planned
  current: false
  next_action: 按 ROADMAP 优先级推进 ZIP 压缩导出与 macOS 适配。
  steps:
    - id: open-math-ink.platform-export-extension.zip
      name: ZIP export
      order: 10
      status: Planned
      current: false
    - id: open-math-ink.platform-export-extension.macos
      name: macOS adaptation
      order: 20
      status: Planned
      current: false
    - id: open-math-ink.platform-export-extension.quality
      name: Sample quality assessment and batch import
      order: 30
      status: Planned
      current: false
```

Status: Planned
Goal: 提升分享便利性与平台覆盖：ZIP 压缩导出、macOS 适配；以及样本质量评估、批量导入等增强。
Implementation:
- 尚未开始；ZIP 压缩导出已预留为导出扩展点。
- macOS 适配未开始（Unknown）。
Validation: 未开展（Unknown）。
Known Issues: 无（Unknown）。
Next Step: 按 ROADMAP 优先级推进 ZIP 压缩导出与 macOS 适配。

# Phase Dataset 格式设计

```yaml
roadmap:
  id: open-math-ink.dataset-format
  name: Dataset format design
  order: 30
  status: Planned
  current: false
  steps:
    - id: open-math-ink.dataset-format.schema
      name: Dataset structure and license design
      order: 10
      status: Planned
      current: false
    - id: open-math-ink.dataset-format.collector-integration
      name: Collector integration pipeline
      order: 20
      status: Planned
      current: false
```

Status: Planned
Goal: OpenMathInk Dataset 侧格式设计：确定数据集结构、许可证（License）与集成管道。
Implementation:
- 尚未开始；Dataset 目前仅完成仓库初始化（OpenMathInkDatasetCore 存在）。
- License TBD，格式设计未开始；与 Collector 的集成管道未开始。
Validation: 未开展（Unknown）。
Known Issues: 无（Unknown）。
Next Step:
- 基于 Collector 的导出格式（manifest/consent/license/privacy/samples）设计数据集统一格式。
- 打通与 Collector 的集成管道。
