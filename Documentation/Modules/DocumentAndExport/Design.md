# DocumentAndExport — Design

## Purpose

DocumentAndExport 由 DocumentKit 与 ExportKit 两部分组成，回答两个问题：eMathica 的工程文件如何组织与持久化；内容如何以中性、可解耦的方式导出为外部格式。核心意图是让"文档/工程"与"导出"都成为独立的、不依赖具体模块类型的消费者。

## Product Goal

- 工程文件以自包含的 `.emathica` 包存在：`project.json` + `preview.png` + `assets/`，schema 版本化以便长期演进。
- 文档层（DocumentKit）管理文档对象、元数据、最近工程、命令与对象补丁，但不越界接管 app-private 能力。
- 导出层（ExportKit）零依赖、模块无关：导出 PNG/SVG/MOV 时不感知 `Plane` / `Surface` / `Notebook` / `Workspace` 任何类型。
- 未来支持 Notebook → PDF/DOCX/Markdown（Phase Export-Document-4，Planned）。

## Core Concept

- 中性工件信封（DocumentArtifactEnvelope）：让 Notebook 等消费者在不导入 GeometryCore 的前提下交换工件，避免类型耦合。
- 导出是消费者：导出从不自行绘制，渲染经 `ExportRenderBackend` / `ExportAnimationFrameProvider` 注入；导出也不感知业务模块类型，场景内容以 opaque snapshot 传递。
- schema 版本化：工程文件与工件结构带版本语义，保证向前/向后兼容边界可管理。
- 文件输出经协议注入：持久化经 `ExportFileWriting` 协议注入（默认 `FileManagerExportWriter`，测试用 `InMemoryExportWriter`）。

## Architecture Idea

导出边界采用三重解耦：

- 格式独立：`Exporter` 协议按格式实现（PNG / SVG / MOV），互不依赖。
- 渲染器独立：ExportKit 从不自行绘制；渲染通过 `ExportRenderBackend` / `ExportAnimationFrameProvider` 注入。
- 文件输出独立：持久化通过 `ExportFileWriting` 协议注入。

文档侧：`EMathicaDocument`、`ProjectMetadata`、`RecentProject`、`ProjectStore`、`DocumentCommand`、`DocumentObjectPatch` 组成文档与命令模型；`EMathicaPackageCodec`、`EMathicaPackageLayout`、`ProjectPackageStructure`、`ProjectPreviewAsset`、`ProjectPreviewResolver` 组成包结构与预览资产解析。`LocalProjectStore` 与 `ProjectPreviewRenderer` 保持 app-private，不在 DocumentKit 内。

## Architecture Idea (continued)

当前 PNG/SVG 渲染器仍在双轨迁移中：App 侧以 `PlaneExportAdapter` 桥接，尚未完全解耦到 ExportKit 一侧；这是进行中的迁移方向，不是最终形态。

## Design Constraints

- ExportCore 不得 import UIKit / AppKit / CoreGraphics。
- MOV 编码使用 AVFoundation/ImageIO/CoreVideo/CoreGraphics，受 `#if canImport(...)` 平台门控；非视频平台返回 `unsupportedFormat`。
- ExportKit 不依赖其他 eMathica Package（当前零依赖），所有公开类型 `Sendable`，可在后台任务中调用。
- DocumentKit 不负责 `LocalProjectStore` / `ProjectPreviewRenderer`（app-private）。
- 导出是消费者，不得反向要求业务模块类型；文件输出必须经协议注入。
- 本设计不涉及具体 Bug、临时实现细节或单次修改记录。
