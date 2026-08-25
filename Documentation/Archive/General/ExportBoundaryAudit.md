# Export Boundary Audit

> Phase: Export-Integration-Audit-1 · 只读审计 · 日期：2026-08-17
> 对象：`SharedLibraries/EMathicaExportKit`

---

## 1. 当前依赖图

```
EMathicaExportKit (SwiftPM Package)
├── Package.swift
│   └── dependencies: []          ← 零包依赖
│
├── Export Core (Sources/EMathicaExportKit/ExportCore/)
│   ├── ExportFormat.swift        import Foundation
│   ├── ExportRequest.swift       import Foundation
│   ├── ExportResult.swift        import Foundation
│   ├── ExportArtifact.swift      import Foundation
│   ├── ExportError.swift         import Foundation
│   ├── ExportContext.swift       import Foundation
│   ├── ExportRenderTarget.swift  import Foundation
│   ├── ExportRenderBackend.swift import Foundation
│   └── Exporter.swift            import Foundation
│
├── PNGExport/PNGExporter.swift   import Foundation
├── SVGExport/SVGExporter.swift   import Foundation
└── MOVExport/
    ├── MOVExporter.swift
    │   ├── import Foundation
    │   └── #if canImport(AVFoundation) && canImport(ImageIO)
    │       && canImport(CoreVideo) && canImport(CoreGraphics)
    │           import AVFoundation / CoreGraphics / CoreVideo / ImageIO
    │       #endif
    └── AnimationExportConfiguration.swift   import Foundation
```

### 结论

- **零 Package 依赖**（`Package.swift dependencies = []`）。
- **源码 import 白名单**：`Foundation`（全部）+ 平台框架 `AVFoundation/CoreGraphics/CoreVideo/ImageIO`（仅在 MOV 编码器内、受 `#if canImport` 门控）。
- 禁止依赖清单逐项核验（全 `Sources/` 源码 + `Package.swift`）：

| 禁止项 | 是否出现 | 说明 |
|--------|---------|------|
| CalculatorModules | 否 | — |
| WorkspaceKit | 否 | — |
| Plane | 否 | 无 `Plane` 前缀类型 |
| Surface | 否 | — |
| Notebook | 否 | — |
| MathObject | 否 | — |
| CanvasState | 否 | — |

---

## 2. 模块无关性实现方式

ExportKit 与具体计算器模块之间唯一的接缝是 **opaque 内容快照**：

```
ExportContentSnapshot { payload: Data, encodingIdentifier: String }
```

- ExportKit 从不解释 `payload`；只有宿主 App 侧 adapter（如 `PlaneExportAdapter`）通过 `encodingIdentifier` 反序列化。
- 所有 renderTarget 字段（尺寸/视口/背景/呈现）都是模块无关的数学/呈现描述。

## 3. Public API 暴露面（模块无关性核验）

| 类型 | 是否泄漏模块概念 |
|------|----------------|
| `ExportFormat` (png/svg/mov) | 否 |
| `Exporter` (associatedtype Configuration) | 否 |
| `ExportContext` / `ExportRenderTarget` / `ExportViewport` | 否 |
| `ExportBackground` / `ExportColor` / `ExportPalette` / `ExportPresentation` | 否 |
| `ExportContent` / `ExportContentSnapshot` | 否（opaque） |
| `ExportMetadata` / `ParameterID` / `ExportPixelSize` | 否 |
| `ExportRequest` / `ExportResult` / `ExportArtifact` / `ExportError` / `ExportNaming` | 否 |
| `ExportRenderBackend` / `ExportRenderedFrame` / `ExportAnimationFrameProvider` | 否 |
| `ExportFileWriting` / `FileManagerExportWriter` / `InMemoryExportWriter` | 否 |
| `PNGExporter` / `SVGExporter` / `MOVExporter` + 各自 Configuration | 否 |
| `AnimationExportConfiguration` / `AnimationExportPlan` | 否 |

## 4. 泄漏点分析

- **零模块类型泄漏**：全量搜索未发现 `Plane/MathObject/CanvasState/Workspace/Notebook/Surface` 出现在 ExportKit 源码或 public 签名中。
- **平台框架依赖（可接受）**：`AVFoundation` 等仅出现在 MOV 编码器内部，属于系统框架而非模块耦合；非视频平台（`canImport` 失败）返回 `unsupportedFormat`。

## 5. 结论

✅ **满足模块无关原则**。边界通过 `ExportContentSnapshot` opaque payload + 注入式 `ExportRenderBackend`/`ExportAnimationFrameProvider`/`ExportFileWriting` 三道接缝保持干净。
