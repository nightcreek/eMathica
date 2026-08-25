# Export Foundation Phase 2 — Implementation

> Phase: Export-Foundation-2 — 独立 `EMathicaExportKit` Package 基础实现落地
> 日期：2026-08-17
> 前置：Phase Export-Foundation-1（审计 + Package 骨架，见 `Documentation/Archive/General/ExportArchitectureAudit.md`、`Documentation/Archive/RootReports/ExportFoundationPhase1Report.md`）
> 状态：✅ Build 通过 · ✅ Test 27/27 通过

---

## 1. 新增 Package

`SharedLibraries/EMathicaExportKit`（独立 SwiftPM Package）

- **平台**：iOS 16 / macOS 13 · **语言模式**：Swift 6（strict concurrency）
- **依赖**：无（不依赖 `CalculatorModules` / `WorkspaceKit` / Plane 具体实现 / App target）
- **允许的平台框架**：仅 `Foundation`（本阶段实际未引入 CoreGraphics，渲染完全注入）

### 边界约束（已满足）

| 约束 | 实现 |
|------|------|
| 不出现 Plane / MathObject / CanvasState / Workspace | 模块内容一律经 `ExportContentSnapshot` opaque payload 传递 |
| 不修改现有导出逻辑 / 不删旧代码 | 旧代码零改动（`PlaneExportCoordinator` / `PlaneExportService` 等原样保留） |
| 不修改 Plane UI / Workspace | 未触碰 App target |
| 引入 App target dependency | 无 |

---

## 2. API 设计

### 2.1 `Exporter` 协议（格式无关）

```swift
public protocol Exporter: Sendable {
    associatedtype Configuration: Sendable
    func export(
        context: ExportContext,
        configuration: Configuration
    ) async throws -> ExportResult
}
```

未来同一协议可承载：PNG / SVG / MOV / PDF / DOCX / USDZ。每个格式一个具体 Exporter，各自定义自己的 `Configuration`。

### 2.2 统一上下文

```swift
public struct ExportContext: Hashable, Sendable {
    public let renderTarget: ExportRenderTarget   // 渲染目标（模块无关）
    public let metadata: ExportMetadata           // 标题/来源模块/文档/参数状态
}
```

### 2.3 渲染抽象（Renderer 独立）

```swift
public protocol ExportRenderBackend: Sendable {
    func render(context: ExportContext) throws -> ExportRenderedFrame
}
```

ExportKit **不知道**如何画函数、如何生成曲面、如何渲染 Notebook —— 它只接受 `render(request) → ExportRenderedFrame`。动画侧另有 `ExportAnimationFrameProvider`（本阶段仅定义契约，不调用）。

### 2.4 文件输出抽象（文件输出独立）

```swift
public protocol ExportFileWriting: Sendable {
    func write(_ data: Data, to url: URL) throws
    func fileSize(at url: URL) throws -> Int
    func removeItem(at url: URL) throws
}
```

实现：`FileManagerExportWriter`（默认，`.atomic` 写入 + 大小校验）、`InMemoryExportWriter`（测试/内存输出）。

### 2.5 产物模型

```swift
public struct ExportResult: Hashable, Sendable {
    public let format: ExportFormat
    public let data: Data
    public let byteCount: Int
    public let suggestedFileName: String
    public let pixelWidth: Int?
    public let pixelHeight: Int?
    public let writtenURL: URL?
    public var artifact: ExportArtifact?   // 落盘时非 nil
}

public struct ExportArtifact: Hashable, Sendable, Identifiable {
    public let url: URL
    public let format: ExportFormat
    public let byteCount: Int
    public let fileName: String
    public var id: URL { url }
}
```

### 2.6 动画模型（MOV，仅建模）

```swift
public struct AnimationExportConfiguration: Hashable, Sendable {
    public let timelineParameter: ParameterID      // 时间轴参数
    public let timelineRange: ClosedRange<Double>  // 时间轴范围
    public let constantParameters: [ParameterID: Double] // 固定参数
    public let duration: Double                    // 时长
    public let frameRate: Int                      // 帧率
    public let outputSize: ExportPixelSize?        // 输出尺寸（可选）
    public var frameCount: Int                     // 派生帧数
    public var isValid: Bool                       // 语义校验
    public func parameterState(at time: Double) -> [ParameterID: Double] // 帧参数解析
}
```

未实现（明确不在此阶段）：`AVAssetWriter`、`VideoEncoder` 迁移、帧渲染、UI Wizard。`MOVExporter.export` 校验 + 产出 `AnimationExportPlan` 后返回 `notImplemented`。

---

## 3. 文件结构

```
SharedLibraries/EMathicaExportKit/
├── Package.swift
├── README.md
├── Sources/EMathicaExportKit/
│   ├── ExportCore/
│   │   ├── ExportFormat.swift              # png / svg / mov 枚举（isStatic/isAnimation/extension）
│   │   ├── ExportRequest.swift             # 请求聚合 + ExportNaming（文件名清洗/生成）
│   │   ├── ExportResult.swift              # 导出结果（内存 data + writtenURL + artifact）
│   │   ├── ExportArtifact.swift            # 落盘产物值类型（新增，Phase 2）
│   │   ├── ExportError.swift               # 统一错误（invalidConfiguration/renderingFailed/…）
│   │   ├── ExportContext.swift             # ExportContext / ExportMetadata / ParameterID / ExportPixelSize
│   │   ├── ExportRenderTarget.swift        # ExportRenderTarget / Viewport / Background / Color / Presentation / Content（拆分，Phase 2）
│   │   ├── ExportRenderBackend.swift       # ExportRenderBackend / ExportRenderedFrame / ExportAnimationFrameProvider（拆分，Phase 2）
│   │   └── Exporter.swift                  # Exporter 协议 + ExportFileWriting + 两个 writer
│   ├── PNGExport/
│   │   └── PNGExporter.swift               # PNGExporter + PNGExportConfiguration（骨架）
│   ├── SVGExport/
│   │   └── SVGExporter.swift               # SVGExporter + SVGExportConfiguration（骨架）
│   └── MOVExport/
│       ├── MOVExporter.swift               # MOVExporter（plan 校验；export → notImplemented）
│       └── AnimationExportConfiguration.swift  # AnimationExportConfiguration + AnimationExportPlan（拆分，Phase 2）
└── Tests/EMathicaExportKitTests/
    ├── TestSupport.swift                   # StubBackend / Sample context
    ├── ExportCoreTests.swift               # Format / Context / Naming
    ├── StaticExporterTests.swift           # PNG / SVG exporter
    ├── AnimationExportTests.swift          # AnimationExportConfiguration / MOVExporter
    └── ExportArtifactAndMockTests.swift    # ExportArtifact + Exporter 协议 mock（新增，Phase 2）
```

---

## 4. 测试结果

`swift test`（Swift 6.3.3）：✅ **27 tests / 9 suites 全部通过**

| Suite | 覆盖 |
|-------|------|
| ExportFormatTests | 静态/动画格式划分、扩展名 |
| ExportContextTests | 像素尺寸 clamp、viewport 合法性、颜色 clamp、opaque snapshot |
| ExportNamingTests | 文件名清洗、请求文件名推导 |
| PNGExporterTests | 内存输出、格式不符拒绝、落盘输出、outputScale |
| SVGExporterTests | 内存输出、空数据拒绝 |
| AnimationExportConfigurationTests | frameCount 派生、sanitize、合法性、时间轴插值、固定参数保留 |
| MOVExporterTests | plan 元数据、尺寸回退、非法配置拒绝、本阶段 notImplemented |
| ExporterProtocolMockTests | MockExporter 转发 context + configuration（协议边界） |
| ExportArtifactTests | artifact 从落盘结果派生、内存结果 artifact 为 nil |

> 说明：本环境 SwiftPM sandbox 受限，构建/测试需 `--disable-sandbox`（环境问题，与代码无关）。

---

## 5. 下一阶段迁移建议

### Export-Image-2（PNG/SVG 迁移）
1. **backend adapter**：在 App target 实现 `ExportRenderBackend`，解码 `ExportContentSnapshot` → 构建 `PlaneRenderScene` → 复用现有 `PlaneCoreGraphicsRenderer` / `PlaneSVGRenderer` 绘制。
2. **双轨验证**：`PlaneExportCoordinator.performStaticExport` 同时走旧路径与新 `PNGExporter`/`SVGExporter`，输出字节比对一致后切换；旧代码保留一个发布周期。
3. **工程接入**：将 `EMathicaExportKit` 加入 `eMathica.xcodeproj`（`XCLocalSwiftPackageReference` + product dependency + Frameworks）。
4. **文件输出收口**：把 `.build/` 临时文件生命周期迁移到 `ExportFileWriting`；`ShareLink` 直接消费 `ExportResult.artifact`.

### Export-Animation-3（Slider → Timeline / MOV）
1. 用 `AnimationExportConfiguration.parameterState(at:)` 驱动 `ExportAnimationFrameProvider` 逐帧渲染。
2. 将 `CoreHome/VideoEncoding.swift`（AVFoundation）作为 `MOVExporter` 的内部编码实现迁移/适配；`AnimationExportPlan` 驱动 Wizard 的帧数/时长/尺寸展示。
3. 时间轴 Slider 的 range 由参数对象的 min/max 映射到 `timelineRange`。

### Export-Document-4（Notebook → PDF/DOCX/Markdown）
1. 新增 Exporter（如 `PDFExporter`），复用 `ExportContext` + `ExportFileWriting`；PDFKit 导入侧知识可参考 `NotebookDocumentImportAdapters.swift`。
2. 若需资源嵌入（图片/公式），在 `ExportMetadata.userDescription` / snapshot 中扩展，不引入新依赖。

### 治理规则
- 新导出代码禁止在 App target 直接新增 `FileManager` 逻辑，统一走 `ExportFileWriting`。
- `ExportContentSnapshot.encodingIdentifier` 按 `"com.emathica.<module>.v<N>"` 登记。
- 任何新增格式先补 `ExportFormat` case + 独立 Exporter + 测试，再接入 UI。
