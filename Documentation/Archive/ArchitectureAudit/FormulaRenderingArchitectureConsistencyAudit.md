# Formula Rendering Architecture Consistency Audit

> Phase X+8E — Formula Rendering Architecture Consistency Audit（只读，未修改任何代码）。
> 日期：2026-08-20
> 前置：Phase X+8 Formula Rendering Real Device Fix / Phase X+8C Editable Formula Pipeline Unification / `FormulaEditorViewPipelineAudit.md` / iPad 实机反馈（编辑区：非数学字体、像系统文本、字符疑似镜像、与键盘预览字体不一致）
> 审计方式：两个并行只读 Agent（Pipeline 映射 + 重复 Renderer 检测）+ 主 Agent 决策。所有结论基于源码调用链（文件+行号）。

---

## 1. 当前所有 Formula Rendering Pipeline

eMathica 存在 **3 条实质渲染链 + 1 个隐藏路径 + 3 处存活的历史渲染实现**。所有渲染共享**同一字体源**（SwiftMath `MathFont.bundle` 内唯一一份 XITSMath-Regular/Asana/Euler，`MathFont.swift:94-119`，无独立字体加载）。

### Pipeline 1 键盘预览（Formula Keyboard 键帽公式）——SwiftMath PNG
```
BuiltinCatalog 键盘定义
→ FormulaKeyboardPreparedKeyContentFactory.prepareFormula (FormulaKeyView.swift:44)
→ PreparedFormulaRenderContentResolver.prepare (PreparedFormulaRenderContent.swift:27-70, 旧 resolver)
→ FormulaDisplayContentResolver.resolveSwiftMath (FormulaDisplayContentResolver.swift:139-145,149-233)
→ EMathicaSwiftMathReadOnlyRenderer.renderPNG (…/EMathicaSwiftMathReadOnlyRenderer.swift:86-160)
→ MathImage.asImage (SwiftMath/MathBundle/MathImage.swift:153-208, MTTypesetter 排版 + flippedVertically)
→ FormulaSwiftMathSnapshotView (FormulaDisplayView.swift:65-79, 247-255 .raster case)
```
字体：XITS（SwiftMath 数学表，**数学斜体**观感）——实机"键盘预览字体基准"。

### Pipeline 2 公式展示（Notebook Formula Cell）——Typesetting + XITS
```
EditorState/MathFormula → FormulaDisplayDocument → FormulaDisplayParser.parse
→ FormulaTypesettingEngine.layout (FormulaTypesettingEngine.swift:86-227, metrics=FormulaCoreTextMetricsProvider)
→ FormulaTypesettingBox 盒树 (FormulaTypesettingBox.swift:29-78, y-down 单位化几何)
→ FormulaTypesettingView (FormulaTypesettingView.swift:62) → FormulaTypesettingBitmapFactory (…/FormulaTypesettingBitmapFactory.swift:52-97)
→ FormulaCoreGraphicsRenderer.render (FormulaTypesettingCursorGeometry.swift:96-148) → drawText CTLineDraw (163-184)
```
字体：XITS CTFont（`FormulaCoreTextMetricsProvider.swift:60-62`），度量=绘制同源 CTLine（upright 字形）。

### Pipeline 3 公式编辑——已统一到 Pipeline 2 同链（X+8C）
```
WorkspaceView.swift:954 / App 4 入口（X+8C 迁移）
→ FormulaEditingDisplayView (Input/FormulaEditingDisplayView.swift:30-63)
   ├ 可见面：FormulaDisplayPreviewView(.editorPreview) → FormulaReadOnlyDisplayResolver → FormulaDisplayView(document:) → **Typesetting 同链（XITS）**
   └ 交互层：FormulaEditorView(interactionOverlayOnly:true) → .hidden()（FormulaEditorView.swift:761-771）+ HardwareKeyboardCaptureView
```
`FormulaEditorView` 全仓**唯一实例化**（FormulaEditingDisplayView.swift:41），且为 `interactionOverlayOnly: true` + `.hidden()`——**当前没有任何公式编辑入口把它当可见面**（违规入口 0 个）。

### 隐藏路径：旧键盘变体
`WorkspaceView.swift:1168-1174 → MathInputKeyboardView → MathKeyboardFormulaLabelView.swift:26-39 FormulaDisplayView(rawValue: options: .swiftMath)`——未显式关闭 typesettingPipelineEnabled（默认 true），实际也走 Typesetting（fallback 为系统 rounded Text）。

### 存活的非 Typesetting 渲染（3 处）
| # | 渲染实现 | 状态 | 触发条件 |
| - | - | - | - |
| 1 | **键盘键帽 SwiftMath PNG**（Pipeline 1） | **生产在用** | 键盘按键公式标签 |
| 2 | **plainText 兜底**（系统 serif/rounded Text 显示原始 LaTeX） | **生产在用** | `FormulaDisplayPreviewView.swift:73-74`、`WorkspaceObjectRowView.swift:777-778`（resolver 探测失败/空输出时） |
| 3 | FormulaEditorView 逐 token Text + 系统 serif / LayoutPlan 后端（FormulaLayoutElementView Text + rounded） | **dormant** | 仅 hidden 交互层（FormulaEditorView）；LayoutPlan 仅显式 `typesettingPipelineEnabled=false && backend==.renderPlan` |

### Mermaid（统一视图）
```mermaid
graph TD
  subgraph Unified["统一入口 FormulaDisplayView"]
    M[markup/document/prepared] --> T{typesettingPipelineEnabled<br/>默认 true}
    T -- yes --> TE[FormulaTypesettingEngine]
    TE --> B[FormulaTypesettingBox y-down]
    B --> BF[FormulaTypesettingBitmapFactory]
    BF --> CR[FormulaCoreGraphicsRenderer CTLineDraw]
    CR --> F1[XITS CTFont]
    T -- no --> R[旧多后端: SwiftMath PNG / renderPlan]
  end
  subgraph Legacy["存活历史渲染"]
    K[键盘键帽 .raster] --> R
    E[FormulaEditorView hidden 交互层<br/>系统 serif Text] -- 不可见 --> UI
    P[plainText 兜底<br/>系统字体 Text 原始LaTeX] -- 生产降级 --> UI
  end
```

---

## 2. SwiftMath 使用情况

| 能力 | 状态 |
| - | - |
| **字体资源** | ✅ 唯一源：`MathFont.bundle`（XITS/Asana/Euler），`CTFontManagerRegisterGraphicsFont`（MathFont.swift:112）；Typesetting 与 SwiftMath 共用 |
| **排版/度量** | SwiftMath `MTTypesetter` 仅键盘键帽 PNG 路径在用；Typesetting 用自研 Box+CTLine（度量同源 XITS） |
| **绘制** | SwiftMath `CTLineDraw`（MathImage 内部）仅键盘路径；生产主路径是 Typesetting `FormulaCoreGraphicsRenderer` |
| **probe 双渲染** | `FormulaReadOnlyRenderProbe.measure`（FormulaReadOnlyRenderProbe.swift:28-77）为"测量"对每个快照真实执行一次 SwiftMath PNG 渲染后丢弃——编辑区每次渲染实际跑两遍（性能+语义噪音） |

## 3. 字体来源分析

| 管线/表面 | 字体 | 观感 |
| - | - | - |
| P1 键盘键帽 | XITS（SwiftMath 数学表） | **数学斜体** |
| P2 展示 / P3 编辑可见面 | XITS（CoreText CTLine） | **upright**（同一字体两种观感） |
| P3 Release 兜底 | 系统 serif `Font.system` | 原始 LaTeX 文本 |
| P1 键帽纯文本 / LayoutPlan / FormulaEditorView | 系统字体 | 非数学 |

**字体不一致的结构性来源**：同一 XITS 下 SwiftMath（数学表斜体）vs Typesetting（upright）的观感分叉；叠加 Release 兜底系统字体。

## 4. 重复 Renderer 检测结果

- **无新出现的手写 glyph 绘制**：全仓仅 Typesetting 管线（CTLineDraw，允许）与 SwiftMath vendor 内部（旧 fallback）两处字形绘制；
- **无独立字体加载**（Font.custom/UIFont 非 SwiftMath 源 0 命中，仅死代码 `MathPlainTextField`）；
- **无内容级水平镜像代码**：`scaleEffect(x:-1)`/`.mirrored`/`.rightToLeft`/`semanticContentAttribute` 在公式渲染路径 **0 命中**；
- **结论：不是失控的平行渲染系统，而是"统一入口 + 开关控制的多后端"，其中 3 处非 Typesetting 渲染仍存活**（见 §1）。

## 5. 架构偏离点

1. **配置语义分裂**：`FormulaRenderingConfiguration.backend`（`.renderPlan|.swiftMath`，默认 `.swiftMath`，`ObjectPanelFormulaDisplayConfiguration.swift:12-25`）**不再决定实际渲染引擎**——可见引擎由 `typesettingPipelineEnabled`（默认 true）决定；backend 只控制旧路径 probe 与 projection snapshot。
2. **`typesettingPipelineEnabled` 隐式传播**：`FormulaDisplayPreviewView.swift:173-180`、`ObjectPanelFormulaDisplayResolver.swift:289-299`、`FormulaKeyboardPreparedKeyContentEnvironment.swift:47-55` 均不显式携带该字段（依赖默认），`MathKeyboardFormulaLabelView.swift:31-36` 已因此"无意中"改走 Typesetting。
3. **Typesetting 位图垂直镜像缺陷（镜像症状首要根因，待实机确认）**：`FormulaTypesettingBitmapFactory.swift:64-90` 创建 Quartz 标准 **y-up（左下原点）** CGBitmapContext，未做 `translateBy(0,height)+scaleBy(1,-1)` CTM 翻转；而盒几何/渲染按 **y-down** 语义绘制（FormulaTypesettingBox.swift:207-208、fractionRuleFrame :263-265），`drawText` 另设 `textMatrix=scaleX:1,y:-1`（FormulaTypesettingCursorGeometry.swift:177-183）——**y-down 内容画入 y-up 画布 → 整幅位图上下颠倒**。对照 SwiftMath `flippedVertically`（MathImage.swift:493-499）是正确实现。现有测试仅断言"非空位图"（FormulaTypesettingPipelineTests.swift:59-106），**从未校验朝向**。
4. **编辑区每次渲染执行两次渲染**：probe（SwiftMath PNG） + Typesetting。
5. **字形观感分叉**：键盘斜体 vs 编辑/展示 upright（同字体两种排版语义）。
6. **Release/DEBUG 行为分叉**：probe 失败 DEBUG 仍 Typesetting、Release 降级 `.plainText` 系统 serif 显示 LaTeX 源文（ObjectPanelFormulaDisplayResolver.swift:171-184）——实机 Release 可能看到"系统文本"。
7. **`FormulaEditorView` 完全绕开公式渲染体系**（纯 SwiftUI Text + 系统 serif，不 import FormulaDisplayKit）；当前仅 hidden 交互层，属"看得见的架构隐患"。
8. **`FormulaDisplayView(prepared:)` 与 markup/document 分支是两套独立 Storage**（.raster vs .document）——键盘键帽不走 Typesetting。

## 6. 推荐修复方案（架构决策：方案 A 为主 + 方案 B 为辅）

**决策：统一到 Typesetting Pipeline（方案 A），编辑态所需特殊能力用 Overlay 扩展（方案 B）；不保留独立渲染器（方案 C 不适用）。**

| # | 修复项 | 方案 | 说明 |
| - | - | - | - |
| 1 | **修复位图垂直镜像** | A | BitmapFactory 补 CTM 翻转（或渲染器统一 y-up）；**新增朝向断言测试**（如顶部字符 y 坐标 vs 底部） |
| 2 | **键盘键帽统一 Typesetting** | A | `PreparedFormulaRenderContentResolver.prepare` 尊重 `typesettingPipelineEnabled` 或 `FormulaDisplayView(prepared:)` 增 typesetting payload，消除键盘对 SwiftMath PNG 依赖 |
| 3 | **plainText 兜底统一** | A | 解析失败走 Typesetting 引擎的 errorNode/textBox（XITS），删除系统 serif 直接 Text（或明确标注仅限极端降级） |
| 4 | **消除双渲染 probe** | A | `FormulaReadOnlyRenderProbe` 改为不执行真实渲染（用解析/度量级别判定），或异步化 |
| 5 | **字形观感统一** | B | Typesetting `drawText` 按 role 应用数学斜体语义（变量 role 用斜体字形），对齐 SwiftMath 观感；或全链统一 upright 并同步键盘 |
| 6 | **配置语义显式化** | A | `backend` 更名/降级为历史字段，新增显式 `typesettingPipelineEnabled` 传播（三处均显式传参） |
| 7 | **dormant 清理** | A | 删除 LayoutPlan 后端与 `FormulaLayoutElementView`；FormulaEditorView 固化为纯交互层（不承载可见渲染，删除可见 Text 分支或复用好 Typesetting 输出） |
| 8 | **镜像/方向终检** | A | 修复后跑真机：编辑区、Notebook 展示、键盘预览三方一致 |

## 7. 预计修改文件范围

- `EMathicaFormulaDisplayKit/.../Typesetting/FormulaTypesettingBitmapFactory.swift`（镜像修复 + 朝向测试）
- `EMathicaFormulaDisplayKit/.../Typesetting/FormulaTypesettingCursorGeometry.swift`（如需字形斜体语义）
- `EMathicaFormulaDisplayKit/.../SwiftUI/FormulaDisplayView.swift`（prepared 支持 typesetting payload）
- `EMathicaFormulaDisplayKit/.../Public/PreparedFormulaRenderContent.swift` + `FormulaKeyboardPreparedKeyContentEnvironment.swift`（键盘键帽管线）
- `EMathicaWorkspaceKit/.../Input/FormulaDisplayPreviewView.swift` + `ObjectPanel/ObjectPanelFormulaDisplayResolver.swift` + `FormulaReadOnlyRenderProbe.swift`（兜底统一/双渲染消除/配置显式化）
- `EMathicaWorkspaceKit/.../ObjectPanel/WorkspaceObjectRowView.swift`（plainText 兜底统一）
- `EMathicaWorkspaceKit/.../Keyboard/FormulaEditorView.swift`（固化为纯交互层）
- 删除：`EMathicaFormulaDisplayKit/.../SwiftUI/FormulaLayoutElementView.swift`、`FormulaDisplayEngine`（renderPlan 后端，独立立项）

## 8. 风险评估

| 项 | 风险 | 说明 |
| - | - | - |
| 镜像修复 | 低 | 单一坐标翻转 + 朝向测试；改动收敛于 BitmapFactory/渲染器 |
| 键盘键帽统一 | 低-中 | 涉及键盘 UI 观感变化（斜体→upright 或反向统一）；按键视觉需真机回归 |
| plainText 兜底统一 | 低 | 极端降级路径，XITS errorNode 渲染更优 |
| probe 消除 | 低 | 纯性能/语义清理 |
| 字形斜体语义 | 中 | 影响全部 Typesetting 文本观感；需与 SwiftMath 斜体对齐，真机验证 |
| dormant 删除 | 低 | 无生产调用；需先确认无引用 |
| App 编译验证 | 环境限制 | 本环境 xcodebuild 沙箱不可解析包依赖，App 改动需正常 Xcode 环境验证 |

---

## 完成标准（四个问题明确回答）

1. **为什么编辑态没有显示数学字体？** X+8C 后编辑可见面**已是 XITS Typesetting**；实机"非数学字体"来自：① Release 下 probe 失败走 `.plainText`（系统 serif 显示 LaTeX 源文）；② Typesetting 用 CTLine upright（与键盘 SwiftMath 数学斜体观感不同，被感知为"不像数学字体"）；③ 位图镜像使显示异常加剧观感偏差。代码层面不存在"编辑区用系统字体"的现行路径（FormulaEditorView 已 hidden）。

2. **为什么实机出现镜像字符？** 首要根因：`FormulaTypesettingBitmapFactory` 用 **y-up CGBitmapContext** 绘制 **y-down** 盒几何 + `textMatrix scaleY(-1)`，未做 CTM 翻转 → **整幅位图垂直颠倒**（对照 SwiftMath `flippedVertically` 正确实现）；无任何水平镜像代码。现有测试只断言"非空位图"未校验朝向，需修复后加朝向断言并在真机确认。

3. **是否存在第二套 Formula Rendering System？** **部分存在（受控多后端）**：统一入口 `FormulaDisplayView` + 单一字体源；但 3 处非 Typesetting 渲染仍存活（键盘键帽 SwiftMath PNG、plainText 系统字体兜底、dormant FormulaEditorView/LayoutPlan）。不是失控平行系统。

4. **下一步统一还是保留？** **统一**：方案 A（复用 Typesetting 管线：键盘键帽、兜底、probe、配置、dormant 清理）+ 方案 B（编辑态特殊能力用 Overlay，字形斜体语义以对齐键盘观感）。不保留独立渲染器。

---

*本审计为只读产物，未修改任何代码。修复需按 §6 清单独立立项（先修镜像 + 朝向测试，再统一键盘键帽与兜底，最后清理 dormant）。目标：eMathica 只有一个数学公式渲染架构。*
