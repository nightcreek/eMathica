# DocumentAndExport — Development

按阶段整理的开发历程。阶段名以证据为准，未来计划单独列出并标记为 Planned。

## 阶段总览

- Phase Export-Foundation-1/2（Completed）
- Phase Export-Animation-3（Completed）
- Phase PNG/SVG 渲染器解耦迁移（Implementing）
- Phase Export-Document-4（Planned）

# Phase Export-Foundation-1/2

```yaml
roadmap:
  id: document-and-export.export-foundation
  name: Export foundation
  order: 10
  status: Completed
  current: false
  steps:
    - id: document-and-export.export-foundation.core
      name: Export Core values and protocols
      order: 10
      status: Completed
      current: false
    - id: document-and-export.export-foundation.png-svg
      name: PNG and SVG exporters
      order: 20
      status: Completed
      current: false
    - id: document-and-export.export-foundation.file-writing
      name: Export file-writing boundary
      order: 30
      status: Completed
      current: false
```

Status: Completed
Goal: 建立统一的导出边界，把「格式 / 渲染器 / 文件输出」三者解耦，且不修改任何现有 Calculator/Renderer/Workspace 行为。
Implementation:
- `EMathicaExportKit` Export Core 全部值类型与协议就位（ExportRequest / ExportResult / ExportArtifact / ExportError / ExportFormat / ExportContext / ExportRenderTarget / ExportRenderBackend / Exporter）。
- PNG / SVG Exporter 编排完成，渲染与文件输出均注入。
- 文件输出经 `ExportFileWriting` 协议（默认 `FileManagerExportWriter`，测试用 `InMemoryExportWriter`）。
Validation:
- 零依赖约束保持；ExportCore 不 import UIKit/AppKit/CoreGraphics。
- 相关审计文档归档于 Documentation/Archive/General/。
Known Issues:
- PNG/SVG 渲染器仍由 App 侧服务提供，尚未彻底解耦。
Next Step:
- 完成动画导出能力（Export-Animation-3）。

# Phase Export-Animation-3

```yaml
roadmap:
  id: document-and-export.export-animation
  name: Export Animation 3
  order: 20
  status: Completed
  current: false
  next: true
  steps:
    - id: document-and-export.export-animation.plan
      name: Animation export configuration and plan
      order: 10
      status: Completed
      current: false
    - id: document-and-export.export-animation.mov
      name: MOV export pipeline
      order: 20
      status: Completed
      current: false
```

Status: Completed
Goal: 支持 MOV 动画导出。
Implementation:
- `AnimationExportConfiguration`（timelineParameter / timelineRange / constantParameters / duration / frameRate）+ `AnimationExportPlan` 就位。
- MOV 完整导出链路：校验 → plan → 逐帧 `ExportAnimationFrameProvider` 渲染 → AVFoundation 编码（平台门控）→ `ExportResult.artifact`。
Validation:
- MOV 导出验证通过；非视频平台返回 `unsupportedFormat`，行为显式。
Known Issues:
- MOV 编码依赖平台门控，非视频平台能力受限（显式返回 unsupportedFormat）。
Next Step:
- 推进 PNG/SVG 渲染器解耦迁移。

# Phase PNG/SVG 渲染器解耦迁移

```yaml
roadmap:
  # Current step granularity is inherited from the documented dual-track
  # migration; no finer completion state is declared.
  id: document-and-export.png-svg-renderer-migration
  name: PNG/SVG renderer decoupling migration
  order: 30
  status: Implementing
  current: true
  next_action: 完成解耦后清理双轨，进入 Export-Document-4 规划。
  steps:
    - id: document-and-export.png-svg-renderer-migration.app-bridge
      name: App-side PlaneExportAdapter bridge
      order: 10
      status: Implementing
      current: true
    - id: document-and-export.png-svg-renderer-migration.export-backend
      name: ExportKit render backend abstraction
      order: 20
      status: Implementing
      current: true
```

Status: Implementing
Goal: 将 PNG/SVG 渲染器从 App 侧服务彻底解耦到 ExportKit 边界内。
Implementation:
- 当前处于双轨迁移中：App 侧 `PlaneExportAdapter` 桥接渲染，ExportKit 侧渲染抽象（`ExportRenderBackend`）已就位。
- 迁移目标是渲染完全经注入路径提供，ExportKit 从不自行绘制。
Validation:
- 现状以 App 侧适配器桥接验证为主，解耦完成后的验证标准尚待确立。
Known Issues:
- 尚未完全解耦，App 侧适配器仍是必经路径。
Next Step:
- 完成解耦后清理双轨，进入 Export-Document-4 规划。

# Phase Export-Document-4

```yaml
roadmap:
  id: document-and-export.export-document
  name: Export Document 4
  order: 40
  status: Planned
  current: false
  next: true
  steps:
    - id: document-and-export.export-document.notebook-export
      name: Notebook PDF DOCX Markdown export
      order: 10
      status: Planned
      current: false
```

Status: Planned
Goal: Notebook → PDF/DOCX/Markdown 导出。
Implementation:
- Unknown（尚未实施）。
Validation:
- Unknown。
Known Issues:
- 无（规划阶段）。
Next Step:
- 待 PNG/SVG 解耦迁移稳定后启动。
