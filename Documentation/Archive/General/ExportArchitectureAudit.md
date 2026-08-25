# Export Architecture Audit

> Phase: Export-Foundation-1 · 只读审计 · 不修改任何现有代码
> 日期：2026-08-17
> 目标：梳理 eMathica 当前导出能力的实现位置、调用链、模块耦合与问题，为独立 `EMathicaExportKit` Package 迁移提供依据。

---

## 1. 当前 Export Pipeline

当前导出能力分散在三处，全部位于 eMathica App target（非共享 Package）：

### 1.1 Plane 静态导出（PNG / SVG）

调用链（用户操作入口 → 产出文件）：

```
PlaneCanvasView (Plane 画布，overlay 工具栏「导出」按钮)
   │  .workspacePlaneExportRequested Notification（由 WorkspaceView 工具栏发出）
   ▼
PlaneExportSheet (SwiftUI Form：格式/坐标范围/边距选择)
   ▼
PlaneExportCoordinator.exportStatic(format:objects:canvasState:canvasSize:svgMode:boundsMode:)
   │  主线程编排 + Task.detached 后台执行
   ▼
PlaneExportCoordinator.performStaticExport(work:)
   │  PlaneRenderSceneConstructionService.makeScene(objects:canvasState:canvasSize:)
   │  configuration(for: canvasState) → PlaneRenderConfiguration
   ├─ PNG 分支: PlaneExportRequest → PlaneExportService.exportPNG(scene:request:)
   │      └─ PlaneExportBoundsResolver.scene(...)  (bounds 解析)
   │      └─ PlaneCoreGraphicsRenderer.renderPNGData(...)
   │            └─ UIGraphicsImageRenderer → CGContext 绘制 → pngData()
   └─ SVG 分支: PlaneSVGRenderer.renderData(scene:mode:artworkConfiguration:boundsMode:)
              └─ 纯文本序列化（不依赖 UIKit）
   ▼
writeArtifact(data:format:) → FileManager 写临时文件 → PlaneExportArtifact
   ▼
PlaneExportSheet statusSection → ShareLink 分享
```

关键文件：

| 文件 | 职责 |
|------|------|
| `CalculatorModules/Plane/Views/PlaneExportSheet.swift` | 导出 UI（格式、bounds、帧数/FPS） |
| `CalculatorModules/Plane/Services/PlaneExportCoordinator.swift` | 导出编排、进度状态机、临时文件管理 |
| `CoreHome/Preview/PlaneExportService.swift` | PNG 导出边界（`PlaneExportRequest` / `PlaneExportResult`） |
| `CoreHome/Preview/PlaneCoreGraphicsRenderer.swift` | CoreGraphics 光栅渲染（`#if canImport(UIKit)`） |
| `CoreHome/Preview/PlaneSVGRenderer.swift` | SVG 序列化（平台无关） |
| `CoreHome/Preview/PlaneSVGExportMode.swift` | SVG 导出模式（artwork / objectsOnly） |
| `CoreHome/Preview/PlaneExportBounds.swift` | 坐标范围解析（auto/custom/preset） |

### 1.2 Plane 动画导出（MP4 / MOV）

```
PlaneExportCoordinator.exportAnimation(format:objects:canvasState:canvasSize:frameCount:fps:)
   ▼
performAnimationExport(work:)
   ├─ PlaneRenderSceneConstructionService.makeScene(...)  固定视口
   ├─ PlaneAnimationFrameRequest(frameIndex:time:parameters:fixedViewport:configuration:)
   ├─ PlaneFrameSequenceExporter.export(objects:request:)
   │     └─ 逐帧 PlaneAnimationFrameRenderer.renderFrame(...)
   │           ├─ parameterSnapshot(objects:values:) 参数值快照
   │           ├─ PlaneRenderSceneConstructionService.makeScene(...)
   │           ├─ PlaneCoreGraphicsRenderer.renderPNGData(...)   → PNG 帧
   │           └─ PlaneSVGRenderer.renderData(...)               → SVG 帧（可选）
   ├─ PlaneVideoExportService.export(sequence:request:)
   │     └─ makeVideoFrameSequence → VideoFrameSequence（通用帧序列）
   │     └─ VideoEncoder.encode(request:) → AVFoundationVideoEncoder
   │           └─ AVAssetWriter / AVAssetWriterInputPixelBufferAdaptor → MP4/MOV
   ▼
PlaneExportArtifact → ShareLink
```

关键文件：

| 文件 | 职责 |
|------|------|
| `CoreHome/Preview/PlaneAnimationFrameRenderer.swift` | 单帧渲染（PNG+SVG 双输出） |
| `CoreHome/Preview/PlaneFrameSequenceExporter.swift` | 帧序列导出 |
| `CoreHome/Preview/PlaneVideoExportService.swift` | Plane → 通用视频层适配 |
| `CoreHome/VideoEncoding.swift` | 通用视频模型 + `VideoEncoder` + `AVFoundationVideoEncoder` |

### 1.3 预览缩略图（非用户导出，但复用渲染管线）

```
LocalProjectStore(previewRenderer:) / AppNavigationState
   ▼
ProjectPreviewRenderer.renderPNGData(for:size:)
   ├─ Plane 文档 → PlaneExportService.exportPNG(request:)
   └─ Space 文档 → UIGraphicsImageRenderer + SpaceWireframeRenderer 直接绘制
   ▼
previewPNGData → saveProject(document:previewPNGData:) → LocalProjectStore 写 preview.png
```

> 这是「文件保存」与「渲染」耦合的一个实例：App target 通过闭包把 `ProjectPreviewRenderer` 注入 `LocalProjectStore`，再在 `EMathicaApp` / `AppNavigationState` 中组合。

---

## 2. 当前模块依赖关系

```
[SharedLibraries]
  EMathicaMathCore  (无依赖)
  EMathicaPlaneRenderCore  (→ EMathicaMathCore)   场景/配置/样式/视口值类型
  EMathicaDocumentKit (→ MathCore)                EMathicaDocument / ProjectStore
  EMathicaThemeKit  (无依赖)
  EMathicaWorkspaceKit (→ MathCore, DocumentKit, ThemeKit, MathInputKit)
  ...

[eMathica App target]
  CalculatorModules/Plane
     ├─ Services/PlaneExportCoordinator  ── 直接依赖：
     │      EMathicaMathCore (MathObject, CanvasState)
     │      EMathicaPlaneRenderCore (PlaneRenderScene, PlaneRenderConfiguration, …)
     │      EMathicaWorkspaceKit (CanvasState)
     │      UIKit / CoreGraphics / Foundation
     ├─ Views/PlaneExportSheet (SwiftUI + 上述类型)
     └─ Views/PlaneCanvasView (@StateObject PlaneExportCoordinator)

  CoreHome/Preview (渲染/导出服务)
     ├─ PlaneExportService / PlaneCoreGraphicsRenderer / PlaneSVGRenderer
     ├─ PlaneAnimationFrameRenderer / PlaneFrameSequenceExporter
     ├─ PlaneVideoExportService / VideoEncoding  ← AVFoundation / ImageIO / CoreVideo
     └─ ProjectPreviewRenderer (Plane + Space 双预览)

  CoreHome/VideoEncoding.swift   ← 唯一持有 AVFoundation 的位置（视频编码）
  CalculatorModules/Notebook/NotebookDocumentImportAdapters.swift  ← PDFKit（仅导入）
```

### 耦合点清单（Export 视角）

| # | 耦合 | 说明 |
|---|------|------|
| C1 | 导出 UI 与 `PlaneExportCoordinator` 强绑定 | `PlaneExportSheet` 直接持有 coordinator，格式枚举、状态机、错误消息全在 App target |
| C2 | Coordinator 直接依赖场景构造 | `PlaneRenderSceneConstructionService.makeScene` 被导出路径直接调用 |
| C3 | 文件输出内嵌在导出逻辑 | `FileManager` 临时文件、校验、清理逻辑写死在 `PlaneExportCoordinator` |
| C4 | 视频编码依赖 AVFoundation | `VideoEncoding.swift` 顶层导入 AVFoundation/ImageIO/CoreVideo（受 `canImport` 保护） |
| C5 | 渲染器为 UIKit-only | `PlaneCoreGraphicsRenderer` 整体 `#if canImport(UIKit)`，PNG 路径不可跨平台 |
| C6 | Workspace → Plane 导出用 Notification 桥接 | `.workspacePlaneExportRequested` 是唯一切入点，语义弱（无参数、无返回） |
| C7 | Notebook 无导出能力 | Notebook 模块只有 PDFKit **导入**（`NotebookDocumentImportAdapters.swift`），无 PDF/DOCX/Markdown 导出 |
| C8 | 预览渲染重复 | `ProjectPreviewRenderer` 存在与 `PlaneExportService` 平行的 Legacy 采样/绘制路径（`buildSceneDraft`/`legacyAlgebraSegments` 等） |

---

## 3. 直接调用清单（Audit 要求逐项核查）

| API | 位置 | 用途 |
|-----|------|------|
| `UIImage` / `UIGraphicsImageRenderer` | `PlaneCoreGraphicsRenderer.swift`、`ProjectPreviewRenderer.swift` | PNG 光栅渲染 |
| `NSImage` | （无） | — |
| `CGImage` / `CGContext` / `CGGradient` | `PlaneCoreGraphicsRenderer.swift`、`ProjectPreviewRenderer.swift`、`VideoEncoding.swift` | 绘制与像素缓冲 |
| `FileManager` | `PlaneExportCoordinator.swift`（临时文件写入/删除/校验）、`LocalProjectStore.swift`（项目保存） | 文件输出 |
| `AVFoundation` (`AVAssetWriter`…) | `CoreHome/VideoEncoding.swift`（`AVFoundationVideoEncoder`） | MP4/MOV 编码 |
| `PDFKit` | `CalculatorModules/Notebook/NotebookDocumentImportAdapters.swift` | **仅导入** PDF（无导出） |
| `ImageIO` | `PlaneVideoExportService.swift`、`VideoEncoding.swift` | PNG 解码为视频帧 |

---

## 4. 存在的问题

1. **导出逻辑在 App target，无法跨模块/跨产品复用。**
   所有导出类型（`PlaneExportCoordinator`、`PlaneExportService`、`VideoEncoding`）都是 internal 且位于 App target；OpenMathInk、未来独立产品无法复用。

2. **格式与具体计算器模块耦合。**
   `PlaneExportFormat` 只有 PNG/SVG/MP4/MOV 且与 `MathObject`/`CanvasState` 直接绑定；Surface、Notebook、未来的 3D 模块无法复用同一套导出协议。

3. **Renderer 与 Exporter 未分层。**
   `PlaneExportService` 内部直接调用 `PlaneCoreGraphicsRenderer`（UIKit-only）；换渲染后端（Metal、离屏渲染、跨平台）需要改导出代码。

4. **文件输出与导出逻辑耦合。**
   `FileManager` 临时文件生命周期、字节数校验、失败清理全部内嵌在 `PlaneExportCoordinator.performStaticExport`，不可测试、不可替换（如输出到内存/沙盒/自定义位置）。

5. **无统一导出上下文。**
   当前每个入口各自拼 `objects + canvasState + canvasSize + configuration`；缺少对「当前数学对象 / 渲染状态 / 视图尺寸 / 主题 / 参数状态」的统一抽象，动画参数（`parameters: [String: Double]`）以裸字典传递。

6. **MOV 动画导出没有时间轴概念。**
   现有 `PlaneAnimationFrameRequest.parameters` 是快照字典、`frameIndex/time` 由 `fps` 线性推导；没有显式的 `timelineParameter` / `timelineRange` / `constantParameters` 建模，无法表达「拖动 Slider 导出其时间范围」的用户意图。

7. **Notebook 无导出、预览渲染有重复路径。**
   见 C7 / C8。

---

## 5. 推荐迁移路径

### 阶段 0（本阶段，Export-Foundation-1）
- 建立独立 `EMathicaExportKit` Package（零依赖）。
- 定义统一 `Exporter` 协议、`ExportContext`、`ExportRequest/Result/Error/Format`。
- 定义渲染后端抽象与文件输出抽象（Renderer/文件输出独立）。
- 建立 `PNGExporter` / `SVGExporter` 骨架（backend 注入）。
- 建立 `MOVExporter` 骨架 + `AnimationExportConfiguration`（只做校验与 plan，不实现编码）。
- **不改现有代码、不改用户行为。**

### 阶段 1（Export-Image-2）
- App 内新增 adapter：把 `PlaneRenderScene`（经 `EMathicaPlaneRenderCore`）适配为 `ExportRenderBackend`。
- 将 `PlaneExportCoordinator` 的 PNG/SVG 分支改为调用 `EMathicaExportKit`（旧代码保留，双轨）。
- 清理 `ProjectPreviewRenderer` 与 `PlaneExportService` 的重复路径。

### 阶段 2（Export-Animation-3）
- Slider → Timeline：用 `AnimationExportConfiguration.timelineParameter/range` 生成帧请求。
- `MOVExporter` 接入 AVFoundation（现有 `VideoEncoding.swift` 逻辑迁入或适配）。
- Video Export Wizard 基于 `AnimationExportPlan`。

### 阶段 3（Export-Document-4）
- Notebook → PDF / DOCX / Markdown：复用 `ExportContext` + 新 Exporter，复用 PDFKit/DOCX 现有导入侧知识。

### 迁移纪律
- 任何迁移都保持「新 Export Kit 只接受模块无关的 `ExportContext`」，具体模块通过 `ExportRenderTarget.content` 的 opaque snapshot 传递。
- 旧导出代码在对应新路径可替代且验证通过前不删除。
