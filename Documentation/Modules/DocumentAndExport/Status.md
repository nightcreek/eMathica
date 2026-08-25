---
module: DocumentAndExport
category: Infrastructure
status: Stabilizing
progress: 60
priority: Medium
dependencies:
  - MathEngine
---

## Current Stage:

DocumentAndExport 正处于 Stabilizing 阶段。

progress 为估算值 60：工程文件包结构（`.emathica`）与导出基础能力（PNG/SVG/MOV）已完成，PNG/SVG 渲染器解耦迁移仍在进行中，文档型导出尚未启动，故未进入 Completed。

稳定化的重点是完成 PNG/SVG 双轨收敛，并保持导出边界的三重解耦（格式/渲染器/文件输出）不被破坏。

## Completed:

- 文档模型与工程包：`EMathicaDocument`、`ProjectMetadata`、`RecentProject`、`ProjectStore`、`DocumentCommand`、`DocumentObjectPatch`。
- `.emathica` 包结构 = `project.json` + `preview.png` + `assets/`（`EMathicaPackageCodec`、`EMathicaPackageLayout`、`ProjectPackageStructure`、`ProjectPreviewAsset`、`ProjectPreviewResolver`）。
- Export Core 与 PNG/SVG/MOV：`EMathicaExportKit` Export Core 值类型与协议、PNG/SVG Exporter 编排、MOV 动画导出（Phase Export-Foundation-1/2 + Export-Animation-3）。
- 边界约束：ExportKit 零依赖、模块无关（不感知 Plane/Surface/Notebook/Workspace）；ExportCore 不 import UIKit/AppKit/CoreGraphics；MOV 非视频平台返回 `unsupportedFormat`；文件输出经协议注入。
- DocumentKit 边界：`LocalProjectStore` / `ProjectPreviewRenderer` 保持 app-private，不在 DocumentKit 内。

## Developing:

- PNG/SVG 渲染器解耦迁移：当前为双轨，App 侧 `PlaneExportAdapter` 桥接，目标为渲染完全经 ExportKit 注入路径。
- 中性工件信封（DocumentArtifactEnvelope）的应用：使 Notebook 等消费者不导入 GeometryCore 即可交换工件。
- `.emathica` 包的 schema 版本化演进与兼容性核对。

## Blocked:

- 无硬性阻塞。
- PNG/SVG 双轨迁移进度与 Export-Document-4 的启动顺序为计划性安排。
- 导出边界三重解耦（格式/渲染器/文件输出）的约束需在迁移中持续保持。

## Next:

- 完成 PNG/SVG 渲染器解耦，清理双轨。
- 规划并启动 Phase Export-Document-4（Notebook → PDF/DOCX/Markdown，Planned）。
- 持续落实 schema 版本化与中性工件信封边界。
