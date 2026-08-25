# Export Notebook Integration Audit

> Phase Export-Notebook-Integration-1 · 只读审计（零代码改动）
> 审计 Notebook 是否可以接入 EMathicaExportKit，回答文档导出是否需要专用抽象。

---

## 1. Notebook 当前架构图

```text
┌─ 数据层（EMathicaNotebookCore / BrushCanvasKit，全部 Codable+Hashable）─────────┐
│  NotebookDocument                    项目文档（EMathicaDocument / MathObject[]） │
│   ├─ orderedCellIDs + cellStorage[UUID: NotebookCell]                            │
│   │    └─ NotebookCellContent: .text / .formula / .object / .derivation         │
│  NotebookCanvasDocument（页面画布 sidecar）                                       │
│   └─ NotebookCanvasObjectContent: .text/.formula/.derivation/.calculatorView/   │
│        .mathObjectReference/.ink/.mathBrush/.media/.importedDocumentRegion/      │
│        .group                                                                    │
│  MathBrushDocument / MathBrushCanvasDocument（数学笔刷）                          │
└──────────────────────────────────────────────────────────────────────────────────┘
                                    │
┌─ 渲染层 ──────────────────────────▼────────────────────────────────────────────┐
│  实时（SwiftUI）：                                                               │
│    NotebookCanvasView → NotebookCanvasInteractivePageView（统一画布）            │
│      ├─ FormulaDisplayView（EMathicaFormulaDisplayKit，SwiftUI）                 │
│      ├─ ObjectProjectionRendererRegistry → Plane/Space 投影（live host）         │
│      ├─ CalculatorViewRendererRegistry → Plane/Space 计算器窗口                  │
│      └─ Ink / Media / 导入区域渲染                                               │
│  导出（已存在但休眠，未接线 UI / ExportKit）：                                     │
│    NotebookRenderPlanBuilder.makePlan(document:canvasExtension:layoutExtension:) │
│      → NotebookRenderPlan（renderer-neutral blocks）                             │
│        ├─ .text(RichTextDocument)                                                │
│        ├─ .formula(NotebookFormulaRenderBlock: latex 字符串)                     │
│        ├─ .objectProjection(NotebookObjectProjectionRenderBlock)                 │
│        ├─ .derivation(NotebookDerivationRenderBlock)                             │
│        ├─ inkBlocks[] / calculatorViewBlocks[] / layoutModel                     │
│      → NotebookMarkdownRenderer（✅ 已实现）                                      │
│      → NotebookPDFRenderer（✅ CoreGraphics 基础合成器）                          │
│      → NotebookObjectExportRenderer 协议（投影 → SVG/PNG/PDF artifact，待接线）   │
└──────────────────────────────────────────────────────────────────────────────────┘
```

关键事实：**Notebook 已经拥有一套独立于 ExportKit 的文档导出基础**（Render Plan → Markdown/PDF），但它只存在于 `EMathicaNotebookCore`，App 层没有任何调用（`NotebookMarkdownRenderer`/`NotebookPDFRenderer`/`NotebookRenderPlanBuilder` 在 App target 中零引用）。

## 2. 可导出内容分类

| 内容类型 | 数据来源 | 当前渲染/导出能力 | 导出难度 |
| --- | --- | --- | --- |
| 富文本（TextCell） | `RichTextDocument.blocks[].inlines`（text / formulaReference / objectReference / lineBreak） | 实时 SwiftUI；Markdown 渲染器已支持 inline 映射 | 低 |
| 公式（FormulaCell） | `FormulaCell.editorState` → LaTeX（`LatexMathRenderer`） | 实时 FormulaDisplayKit（SwiftUI）；SwiftMath vendor 可 CPU 光栅化图片 | 低~中（LaTeX 字符串已有；图片排版需接线） |
| 对象投影（ObjectCell） | `ObjectReference + ObjectProjection`（plane.graph / space.surface …） | 实时 Plane/Space host；`NotebookObjectExportRenderer` 协议已定义 SVG/PNG artifact | 中（**Phase Export-Image-2 / Surface-Integration-1 的 adapter 可直接复用**） |
| 计算器窗口（CalculatorView） | `CalculatorViewRenderBlock`（kind + 引用 + presentation + transform） | 实时 Plane/Space 窗口 | 中（同上，走现有 adapter） |
| 推导（DerivationCell） | `NotebookCommandResultArtifact`（rule / conditions / steps） | 实时展开视图；Markdown/PDF 渲染器已支持 | 低 |
| 手写（Ink / MathBrush） | `NotebookInkRenderBlock`（strokes + brush + transform） | PDF 合成器已支持 CoreGraphics 描边 | 低 |
| 图片/媒体（Media） | `NotebookCanvasExternalReference` → `NotebookAssetReference` → `Data` | 已存储原始字节，导出时直接嵌入 | 低 |
| 导入文档区域 | `ImportedDocumentRegion`（PDF/DOCX 导入） | 区域 + 源 asset 引用 | 中（需决定"原样嵌入" vs "转换后文本"） |

## 3. Markdown / PDF / DOCX 实现难度

### Markdown —— 低（已实现，只差接线）
- `NotebookMarkdownRenderer.render(plan:objectRenderer:)` 已完整实现：文本/公式（`$$latex$$`）/推导/投影占位。
- 缺口：无 App 接线、无 `ExportFileWriting` 文件生命周期、无 `ExportDescriptor` 描述。
- 成本集中在"把 Render Plan 变成 `ExportResult` + 文件写入"。

### PDF —— 中（已有基础合成器）
- `NotebookPDFRenderer`（CoreGraphics + CoreText）已能合成 A4 页面：文本、LaTeX 字符串、推导结构、Ink 描边。
- 缺口：
  1. 公式目前按 **LaTeX 纯文本** 绘制，不是排版后的数学符号 → 需把公式经 SwiftMath vendor 光栅化为 `CGImage` 嵌入；
  2. 对象投影/计算器窗口需经 `NotebookObjectExportRenderer`（或 Plane/Surface adapter）产出 PNG 后嵌入；
  3. 分页/边距策略停留在基础线性排版。

### DOCX —— 高（无任何基础，建议推迟）
- 现状只有 **导入** 方向（`DOCXDocumentImportPlanner`），没有任何导出。
- 需要：OOXML 打包（`document.xml` + `[Content_Types].xml` + `_rels` + media 部件）、公式 → OMML 或回退图片、样式/标题层级映射、手写/投影的媒体嵌入。
- 导入解析器可复用其结构认知，但导出是全新工程量。

## 4. ExportContext 是否支持文档导出？ —— 半支持

| ExportKit 能力 | 文档导出现状 |
| --- | --- |
| `ExportMetadata.documentID: UUID?` | ✅ 已有，可直接承载 notebook id |
| `ExportMetadata.sourceModuleID` | ✅ 已有（"notebook"） |
| `ExportCapability.document` | ✅ 已预留 case |
| `ExportFormat` | ❌ 只有 png / svg / mov，无 pdf / markdown / docx |
| `ExportRenderTarget` | ❌ 面向"单场景"（pixel + 2D viewport + 单 content snapshot），无"多 block 文档"概念 |
| `Exporter` 协议（associatedtype Configuration） | ⚠️ 每个 exporter 只产出一个 `ExportResult`（单文件）——文档也需要单文件输出，形状兼容，但缺文档渲染协议 |

**结论**：`ExportContext` 作为**传输容器**（metadata + opaque content）对文档够用——`NotebookRenderPlan` 本身就是 renderer-neutral、Codable，可以整体放进 `ExportContentSnapshot.payload`；缺的是**格式枚举**与**文档渲染接缝**。

## 5. 是否需要 Document Export 专用抽象？ —— 需要，且已有半成品

现状对比：

```text
现有平面导出：ExportContext ──ExportRenderBackend──► PNG/SVG（adapter 光栅化）
现有动画导出：ExportContext ──ExportAnimationFrameProvider──► MOV
文档导出：   NotebookRenderPlan ──NotebookMarkdownRenderer/PDFRenderer──► 文件（休眠）
```

Notebook 已经定义了与 ExportKit 同构的接缝：`NotebookRenderPlan`（内容模型）→ 渲染器（Markdown/PDF）→ artifact。它**不需要**一个新的"渲染后端协议"才能工作——但它需要：
1. 一个**格式枚举扩展**（`.markdown` / `.pdf` → `.document` capability）；
2. 一个**文件生命周期接入**（复用 `ExportFileWriting`）；
3. 一个 **`NotebookExportAdapter`/Provider** 把 Render Plan 描述给统一 UI（`ExportDescriptor`）。

推荐方向（下一阶段实施，本阶段只建议）：**不要把 Notebook 的文档导出"扁平化"进 ExportKit 的单场景渲染**。文档是多 block 的、强结构的，与 pixel 渲染不同构。更合适的是：

```text
NotebookDocument ─► NotebookRenderPlan（opaque content snapshot）
                        │
                        ├─► NotebookMarkdownRenderer ─► Data ─► ExportFileWriting ─► ExportResult(.markdown)
                        └─► NotebookPDFRenderer（增强：公式图 + 投影图）─► Data ─► ExportFileWriting ─► ExportResult(.pdf)
```

ExportKit 侧只需：`ExportFormat` 增加 `.markdown` / `.pdf`（→ `primaryCapability = .document`），并让文档渲染器以 `(context, 文档配置) → ExportResult` 的形状实现 `Exporter`（或一个更窄的 `DocumentExporter` 协议）。**无需**把 `ExportRenderTarget` 改造成文档模型——`NotebookRenderPlan` 就是文档模型，它活在 opaque payload 里。

## 6. 推荐 Export API 调整（下一阶段，本阶段不动代码）

1. **`ExportFormat`**：新增 `case markdown`、`case pdf`（`docx` 延后）；`ExportCapability` 映射 `primaryCapability = .document`；`fileExtension` 对应 "md"/"pdf"。
2. **文档渲染接缝**：新增 `DocumentExporter` 协议（或复用 `Exporter`）：
   ```swift
   public protocol DocumentExporter: Sendable {
       associatedtype Configuration: Sendable
       func export(context: ExportContext, configuration: Configuration) async throws -> ExportResult
   }
   ```
   输入侧的文档内容 = `ExportContentSnapshot(encodingIdentifier: "com.emathica.notebook.render-plan.v1", payload: 编码的 NotebookRenderPlan)`。
3. **`ExportContext`**：不需要结构性改动；文档用例填 `metadata.documentID` + `sourceModuleID = "notebook"`。
4. **App 侧**：
   - `NotebookExportDescriptorProvider`（formats `[.markdown, .pdf]` → capability `.document`）；
   - `NotebookExportAdapter`/Coordinator：Render Plan → Markdown/PDF 字节 → `ExportFileWriting`（复用 Phase Export-Integration-2 收口的 `makeTemporaryURL/validate/removeItem`）；
   - 文档内的投影/计算器窗口复用 **Plane/Surface 现有 adapter**（Phase Export-Image-2 / Surface-Integration-1 的产物）。

## 7. 下一阶段计划（建议）

1. **Export-Notebook-Integration-2**：新增 `ExportFormat.markdown/.pdf` + `.document` 映射（ExportKit 最小改动）；`NotebookExportDescriptorProvider`；`NotebookRenderPlan` → opaque snapshot 适配；Markdown/PDF 渲染器接入 `ExportFileWriting` 收口。
2. **Export-Notebook-Integration-3**：PDF 公式排版增强（SwiftMath 图片化）+ 投影/计算器窗口图嵌入（复用 Plane/Surface adapter）；分页策略。
3. **Export-Notebook-Integration-4**（可选，高成本）：DOCX 导出——先做 OOXML 骨架 + 公式回退图片，再评估 OMML。

## 8. 与既有阶段的关系（复用清单）

- 文件生命周期：`ExportFileWriting`（`makeTemporaryURL` / `validate` / `removeItem`）——Phase Export-Integration-2 收口产物。
- 文档内图像：`PlaneExportAdapter` / `SurfaceExportAdapter`（PNG backend）——Phase Export-Image-2 / Surface-Integration-1。
- 描述层：`ExportDescriptor` / `ExportCapability` / `ExportParameter`——Phase Export-Integration-2。
- 动画（Notebook 内计算器窗口若导出 MOV）：`MOVExporter` + `AnimationExportConfiguration`——Phase Export-Animation-3。

## 9. 成功标准对照

```text
Notebook 数据结构      ✅ 全部 Codable/Hashable，renderer-neutral Render Plan 已存在
Render Pipeline       ✅ 实时 SwiftUI + 休眠导出双轨
公式/对象/图片渲染能力  ✅ 公式(LaTeX/SwiftMath)、投影(Plane/Surface adapter)、媒体(Data)
ExportContext 文档支持  ⚠️ metadata 够，缺格式枚举 + 文档渲染接缝
Document 专用抽象      ✅ 需要；NotebookRenderPlan 即文档模型，仅需格式 + 接缝 + 文件生命周期
```
