# Export Integration Audit

> Phase: Export-Integration-Audit-1 · 只读审计（不修改代码）· 日期：2026-08-17
> 范围：ExportKit 边界 / 旧导出清理 / API 能力 / 动画系统 / UI 就绪度

---

## 1. 当前架构图

```
┌──────────────────────────── SharedLibraries ───────────────────────────┐
│  EMathicaExportKit（零依赖，Foundation + 门控 AVFoundation）             │
│                                                                        │
│  ExportCore                                                            │
│   ├─ Exporter 协议 (associatedtype Configuration)                       │
│   ├─ ExportContext ── ExportRenderTarget / ExportMetadata               │
│   ├─ ExportRequest / ExportResult / ExportArtifact / ExportError        │
│   ├─ ExportRenderBackend / ExportAnimationFrameProvider                 │
│   └─ ExportFileWriting (FileManagerExportWriter / InMemoryExportWriter) │
│                                                                        │
│  PNGExporter / SVGExporter / MOVExporter(+AnimationExportConfiguration) │
└───────────────▲────────────────────▲───────────────────────────────────┘
                │ opaque              │ opaque
                │ ExportContentSnapshot│ 帧参数 (ParameterID: Double)
┌───────────────┴────────────────────┴───────────────────────────────────┐
│  eMathica App target                                                    │
│  PlaneExportCoordinator（UI 编排）                                        │
│   ├─ 静态双轨: 旧 performStaticExport（对照）+ PNG/SVGExporter（新路径）    │
│   └─ 动画:    PlaneAnimationExportPlanner → AnimationExportConfiguration │
│              → MOVExporter → PlaneAnimationFrameProvider → PlaneExportAdapter
│                                                                        │
│  PlaneExportAdapter（合法桥接）: MathObject/CanvasState → 场景 →           │
│    PlaneExportService / PlaneSVGRenderer（旧渲染服务保留）                │
│  PlaneExportSheet（Plane 专属 UI）                                       │
└─────────────────────────────────────────────────────────────────────────┘
```

**依赖方向**：App → ExportKit（单向）。ExportKit 对 App 一无所知。

---

## 2. 已完成能力

### ExportKit
- 统一 `Exporter` 协议（格式无关，PNG/SVG/MOV 已落地，PDF/DOCX/USDZ/CSV 可扩展）。
- 模块无关：`ExportContentSnapshot` opaque payload 唯一数据接缝；零包依赖（详见 `ExportBoundaryAudit.md`）。
- Renderer 独立：`ExportRenderBackend` / `ExportAnimationFrameProvider` 注入。
- 文件输出独立：`ExportFileWriting`（真实写 + 内存写）。
- MOV 完整导出：`AnimationExportConfiguration` → `AnimationExportPlan` → 逐帧渲染 → AVFoundation 编码 → `ExportResult.artifact`，带进度回调。
- 28 项单元测试通过（含真实 MOV 编码）。

### App 侧
- Plane PNG/SVG 迁移走 ExportKit（双轨对照：字节/像素一致性）。
- 参数动画：无 Slider 拒绝、时间轴选择、其余 Slider 冻结、帧数=时长×帧率、固定相机、值快照不污染 Workspace。
- 旧视频链路（PlaneFrameSequenceExporter / PlaneAnimationFrameRenderer / PlaneVideoExportService / VideoEncoding）已删除，无孤儿测试/代码。

---

## 3. 风险点

### R1 文件输出未完全统一到 ExportFileWriting
`PlaneExportCoordinator` 仍有 4 处直接 `FileManager.default`：
- `temporaryURL(for:)` — 临时文件命名（静态新旧路径 + MOV 输出都用）
- `validatedOutputByteCount(at:)` — 旧静态路径校验
- `removeOutputFile(s)` — 取消/失败清理 + 双轨对照清理

新路径的**字节写入**已走 `ExportFileWriting`（exporter 内部），但**临时文件生命周期**（命名/校验/清理）仍在 coordinator。目标"所有 Export 文件写入统一 ExportFileWriting"约完成 80%，剩余为生命周期治理问题。

### R2 旧渲染服务仍是 App 内实现（设计内，但需追踪）
`PlaneExportService / PlaneSVGRenderer / PlaneCoreGraphicsRenderer` 保留并被 `PlaneExportAdapter` 桥接。这是 Phase-2 的既定决策，但"渲染器彻底迁出 App target"仍未完成——后续若要跨产品复用渲染，需推进。

### R3 文档漂移
历史文档仍描述旧链路与旧状态：
- `Documentation/ExportFoundation2Implementation.md` 称 MOV `export` 返回 `notImplemented`（已过时，MOV 已实现）。
- `ExportArchitectureAudit.md` / `ExportFoundationPhase1Report.md` 描述旧视频链路（历史快照，可保留但需标注）。
- `PlaneExportFrontendIntegrationAudit.md` / `PlaneRenderingPipelineFinalAudit.md` 引用的文件已删除。

### R4 无 Slider 的动画导出校验分散
无 Slider 拒绝逻辑同时在 `PlaneAnimationExportPlanner`（纯校验）、`PlaneExportSheet`（UI 禁用）、coordinator（失败提示）三处表达——逻辑一致，但单点变更易漏。未来 `ExportDescriptor` 可收敛。

### R5 格式枚举封闭
`ExportFormat` 是封闭 String 枚举（png/svg/mov）。新增 USDZ/STL/PDF/DOCX/MD/CSV/JSON 需改枚举；若格式按数据驱动（描述符注册），扩展更平滑。

### R6（轻微）未使用 import
- `eMathicaTests/PlaneExportServiceTests.swift` 导入 `EMathicaDocumentKit` 未使用（既有）。
- `PlaneAnimationFrameProvider.swift` / `PlaneAnimationExportPlanner.swift` 内 `UIKit` 仅随 `#if canImport` 存在，无实际符号使用（一致性保留，可去）。

---

## 4. 缺失抽象

### M1 `ExportCapability`（建议新增，本阶段不实现）
按产品域评估格式覆盖：

| 域 | 目标格式 | 当前 | 差距 |
|----|---------|------|------|
| Plane | PNG / SVG / MOV | ✅ 全部 | — |
| Surface | PNG / MOV / USDZ / STL | PNG、MOV 可复用 | USDZ、STL 无格式/导出器 |
| Notebook | PDF / DOCX / Markdown | 无 | 全部缺失；且属 document 类 |
| Data | CSV / JSON | 无 | 全部缺失；属 data 类 |

需要能力枚举（rasterImage / vectorImage / animation / document / model / data）来：
1. 分类格式、驱动 UI 分组；
2. 表达"某对象/模块支持哪些导出"；
3. 选择 exporter 族（raster 后端 vs document 序列化 vs model 编码）。

### M2 `ExportRenderTarget` 面向 scene，document/data 类不适配
`ExportRenderTarget` 强制 pixelWidth/pixelHeight/viewport/background/presentation，对 PDF/DOCX/CSV/JSON 无意义。未来需：
- `ExportContext` 泛化为"内容载体"（scene 目标 vs document 目标），或
- 用 `ExportContent` 承载文档/数据 payload，让 document 类导出器忽略 renderTarget。

### M3 `ExportDescriptor`（UI 就绪度）
未来统一 UI 需要每个模块/对象产出描述符：

```swift
struct ExportDescriptor {
    var formats: [ExportFormat]
    var capabilities: [ExportCapability]
    var parameters: [ExportParameter]   // 如 bounds 预设、SVG mode、时间轴 Slider、时长/FPS/分辨率
}
```

当前 UI 是 `PlaneExportSheet` 硬编码（boundsPreset / svgMode / timelineParameterName / duration / fps / resolution 全部 Plane 专属）。缺失描述符意味着 Surface/Notebook 各需一份专属 sheet，违背统一目标。`ExportContext/ExportResult/ExportArtifact` 已是 UI 无关的，`coordinator.state`（idle/exporting/completed/failed）可复用 —— 描述符层是打通"Object → Export UI"的最后一块。

### M4 动画参数值类型（结构化参数）
`ParameterID: Double` 无法表达变换矩阵/向量参数（详见 `AnimationExportArchitectureReview.md`）。

---

## 5. 下一阶段建议

1. **Export-Integration-2（Capability + Descriptor 层）**
   - 在 ExportKit 新增 `ExportCapability` 枚举与 `ExportFormat.capabilities` 映射（仅新 API，不动现有行为）。
   - 新增 `ExportDescriptor`（formats/capabilities/parameters）与 `ExportParameter`（id/类型/默认值/选项），作为未来统一 UI 的数据源。
   - 可选：`ExportFormat` 迁移为可扩展描述（保持向后兼容）。
2. **文件输出收口**
   - 把 coordinator 的临时文件命名/校验/清理下沉到 `ExportFileWriting`（如 `ExportFileWriting.makeTemporaryURL(...)` / `validate(...)`），达成"导出侧零裸 FileManager"。
3. **文档同步**
   - 更新 `ExportFoundation2Implementation.md`（MOV 已实现）、标注历史审计文档为"快照"。
4. **Surface / Notebook 接入**
   - Surface：复用 PNG/MOV 管线（新增 USDZ/STL exporter + model capability）。
   - Notebook：先落地 `ExportFormat.pdf/docx/md` + document 类 exporter，复用 `ExportFileWriting`；PDF 参考导入侧 PDFKit 知识。
5. **治理**
   - 清理 R6 未使用 import；为 `ExportContentSnapshot.encodingIdentifier` 建立登记表（`com.emathica.<module>.v<N>`）。
