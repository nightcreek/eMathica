# ExportFoundation Phase 1 Report

> Phase: Export-Foundation-1 — 独立 Export 架构建立
> 日期：2026-08-17
> 状态：✅ 完成 · Build ✅ · Test ✅（24/24）

---

## 1. 新增文件列表

### 文档
| 文件 | 说明 |
|------|------|
| `Documentation/Archive/General/ExportArchitectureAudit.md` | 现有导出系统只读审计（Pipeline / 依赖 / 耦合点 / 问题 / 迁移路径） |
| `ExportFoundationPhase1Report.md` | 本报告 |

### Package：`SharedLibraries/EMathicaExportKit`
| 文件 | 说明 |
|------|------|
| `Package.swift` | Swift 6.0，iOS 16 / macOS 13，零依赖 |
| `README.md` | 包职责、结构、边界说明 |
| `Sources/EMathicaExportKit/ExportCore/ExportRequest.swift` | 请求聚合（format + context + 命名/输出目标）+ `ExportNaming` |
| `Sources/EMathicaExportKit/ExportCore/ExportResult.swift` | 导出结果（内存 data + 可选 writtenURL） |
| `Sources/EMathicaExportKit/ExportCore/ExportError.swift` | 统一错误（模块无关） |
| `Sources/EMathicaExportKit/ExportCore/ExportFormat.swift` | png / svg / mov 枚举 |
| `Sources/EMathicaExportKit/ExportCore/ExportContext.swift` | `ExportContext` / `ExportRenderTarget` / `ExportViewport` / `ExportBackground` / `ExportColor` / `ExportPresentation` / `ExportPalette` / `ExportContent` / `ExportContentSnapshot` / `ExportMetadata` / `ParameterID` / `ExportPixelSize` |
| `Sources/EMathicaExportKit/ExportCore/Exporter.swift` | `Exporter` 协议 + `ExportRenderBackend` + `ExportAnimationFrameProvider` + `ExportFileWriting`（`FileManagerExportWriter` / `InMemoryExportWriter`） |
| `Sources/EMathicaExportKit/PNGExport/PNGExporter.swift` | `PNGExporter` + `PNGExportConfiguration` |
| `Sources/EMathicaExportKit/SVGExport/SVGExporter.swift` | `SVGExporter` + `SVGExportConfiguration` |
| `Sources/EMathicaExportKit/MOVExport/MOVExporter.swift` | `MOVExporter` + `AnimationExportConfiguration` + `AnimationExportPlan` |
| `Tests/EMathicaExportKitTests/ExportCoreTests.swift` | Format / Context / Naming 测试 |
| `Tests/EMathicaExportKitTests/TestSupport.swift` | `StubBackend` / `Sample` 测试辅助 |
| `Tests/EMathicaExportKitTests/StaticExporterTests.swift` | PNG / SVG exporter 测试 |
| `Tests/EMathicaExportKitTests/AnimationExportTests.swift` | AnimationExportConfiguration / MOVExporter 测试 |

### 文档一致性更新
- `SharedLibraries/README.md` — Package 表格新增 `EMathicaExportKit` 行。

---

## 2. 当前 Export 架构图

### 现状（迁移前）
```
PlaneCanvasView ── Notification ── WorkspaceView(工具栏)
        │
        ▼
PlaneExportSheet ──► PlaneExportCoordinator（App target，持有全部编排/格式/文件逻辑）
        │                        │ 直接依赖 MathObject / CanvasState / PlaneRenderScene / UIKit
        ├─ PNG ─► PlaneExportService ─► PlaneCoreGraphicsRenderer (UIKit-only)
        ├─ SVG ─► PlaneSVGRenderer
        └─ MOV ─► PlaneFrameSequenceExporter ─► PlaneAnimationFrameRenderer
                     └─► PlaneVideoExportService ─► VideoEncoder ─► AVFoundationVideoEncoder
                                                        │
                                                        └─ CoreHome/VideoEncoding.swift (AVFoundation)
```

### 目标（本阶段建立的新架构，尚未接入）
```
Calculator (host app, 后续阶段)
        │ 构造模块无关 ExportContext（含 opaque content snapshot）
        ▼
┌─────────────── EMathicaExportKit（零依赖）───────────────┐
│  ExportContext ──► Exporter 协议（按格式实现）            │
│      │              ├─ PNGExporter(backend:…, writer:…)  │
│      │              ├─ SVGExporter(backend:…, writer:…)  │
│      │              └─ MOVExporter(+ AnimationConfig)    │
│      ▼              ▼                                    │
│  ExportRequest    ExportRenderBackend / FrameProvider    │  ← host 注入
│  ExportResult     ExportFileWriting（FileManager/内存）    │  ← host 注入
└──────────────────────────────────────────────────────────┘
        ▼
   文件 / 内存数据
```

### 依赖方向
```
EMathicaExportKit（不 import UIKit/AVFoundation/CoreGraphics；不依赖任何 eMathica Package）
   ▲
eMathica App target（未来：通过 backend adapter 接入 PlaneRenderScene 等）
```

---

## 3. 新旧架构对比

| 维度 | 旧（App target） | 新（EMathicaExportKit） |
|------|-----------------|------------------------|
| 位置 | App target 内部，无法复用 | 独立 SwiftPM Package（shared） |
| 格式 | `PlaneExportFormat` 与 Plane 绑定 | `ExportFormat` 模块无关 |
| 渲染 | `PlaneCoreGraphicsRenderer` 硬编码，UIKit-only | `ExportRenderBackend` / `ExportAnimationFrameProvider` 注入 |
| 文件输出 | `FileManager` 逻辑内嵌 Coordinator | `ExportFileWriting` 协议（FileManager / 内存双实现） |
| 上下文 | 每次拼 `objects+canvasState+canvasSize+configuration` | 统一 `ExportContext`（renderTarget + metadata + 参数状态） |
| 动画参数 | 裸 `[String: Double]` 字典 | `AnimationExportConfiguration`（timelineParameter / timelineRange / constantParameters / duration / fps） |
| 错误 | 各层独立错误枚举 | 统一 `ExportError`（模块无关） |
| 用户行为 | — | 未改动（旧代码全部保留） |

---

## 4. 下一阶段建议

1. **Export-Image-2（PNG/SVG 迁移）**
   - 在 App target 实现 `PlaneRenderBackend`：解码 `ExportContentSnapshot` → 构建 `PlaneRenderScene` → 复用 `PlaneCoreGraphicsRenderer`/`PlaneSVGRenderer`。
   - `PlaneExportCoordinator.performStaticExport` 双轨运行：先并行产出同一结果比对，验证一致后切换，旧代码保留一个版本周期。
   - 将 `.build/` 临时文件逻辑迁移到 `ExportFileWriting`（输出到调用方目录）。
   - 将新包加入 `eMathica.xcodeproj`（XCLocalSwiftPackageReference + product dependency）。
2. **Export-Animation-3**
   - Slider → Timeline：用 `AnimationExportConfiguration.parameterState(at:)` 驱动 `ExportAnimationFrameProvider`。
   - 将 `CoreHome/VideoEncoding.swift` 的 AVFoundation 编码逻辑迁入/适配 `MOVExporter`（或保留 VideoEncoding 作为内部实现，MOVExporter 组合它）。
   - 基于 `AnimationExportPlan` 设计 Video Export Wizard 的帧数/时长/尺寸展示。
3. **Export-Document-4**
   - Notebook → PDF/DOCX/Markdown 复用 `ExportContext` + 新 Exporter；PDF 导出具名参考现有 PDFKit 导入侧。
4. **架构治理**
   - 新代码禁止在 App target 新增直接 `FileManager` 导出逻辑；统一走 `ExportFileWriting`。
   - `ExportContentSnapshot.encodingIdentifier` 建议按 `"com.emathica.<module>.v<N>"` 命名并登记。

---

## 5. Build / Test 状态

### Package 独立构建
- 命令：`swift build`（目录 `SharedLibraries/EMathicaExportKit`）
- 结果：✅ Build complete（Swift 6.3.3 / macOS）
- 备注：本环境 SwiftPM sandbox 受限，需 `--disable-sandbox` 才能执行 manifest 编译；这是环境问题，与代码无关。

### Package 测试
- 命令：`swift test`
- 结果：✅ 24 tests / 7 suites 全部通过
  - ExportFormatTests（2）
  - ExportContextTests（4）
  - ExportNamingTests（3）
  - PNGExporterTests（4）
  - SVGExporterTests（2）
  - AnimationExportConfigurationTests（5）
  - MOVExporterTests（4）

### 现有工程
- 未修改 `eMathica.xcodeproj`、`CalculatorModules`、`CoreHome`、`EMathicaWorkspaceKit`、`EMathicaPlaneRenderCore` 等现有代码，现有行为不受影响（本阶段为纯新增）。
