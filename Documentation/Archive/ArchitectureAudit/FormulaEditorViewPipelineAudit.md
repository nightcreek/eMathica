# FormulaEditorView Pipeline Audit

> Phase X+8B — FormulaEditorView Pipeline Audit（只读，未修改任何代码）。
> 日期：2026-08-20
> 前置：`ArchitectureConsolidationProgressReport_PhaseX8.md` / iPad 实机反馈（`x+y` 编辑区显示异常）
> 审计方式：源码调用链追踪（所有结论附文件+行号），无猜测。

---

## 1. 当前 Editable Formula Pipeline（真实调用链）

### 1.1 键盘 action → EditorState 的两条入口

**入口 A（Workspace 内联编辑器）**
```
WorkspaceView.swift:1131 WorkspaceFormulaKeyboardContainer
→ WorkspaceFormulaKeyboardDispatcher.dispatch (WorkspaceFormulaKeyboardDispatcher.swift:28)
→ dispatchEditorAction (:67) → performKeyboardAction (:211)
→ workspaceState.handleKeyboardAction (WorkspaceState.swift:968)
→ startFormulaEditing (:1757) + inputController.handle(action, &session.editorState) (:996)
   （此路径不经 MathInputSession，InputController 直连）
```
硬件键盘：`HardwareKeyboardCaptureView`（仅挂载于 `FormulaEditingDisplayView.swift:54`）→ `KeyboardHardwareMapper.map` → `HardwareKeyboardSemanticMapper.intent` → KeyboardAction。

**入口 B（App Notebook sheet，MathInputSession）**
```
CanvasFormulaCellEditor（独立 @StateObject inputSession: MathInputSession，NotebookCanvasInteractionView.swift:1229-1241）
→ FormulaEditorView 的 onKeyboardAction: inputSession.apply (:1251)
→ MathInputSession.apply (MathInputSession.swift:34-42)
→ InputController.handle (MathEditorEngine.swift:7) → 写入 editorState.root
```
`CalculatorMathObjectEditor`（:1106）、`ImportedRegionRecognitionReviewView`（:1287）、`NotebookSubstitutionEditor`（NotebookCanvasView.swift:572）同用 MathInputSession。

### 1.2 iPad Notebook 公式编辑实际显示组件

```
AppRootView → WorkspaceView → NotebookCanvasView → NotebookCanvasInteractivePageView
→ NotebookCanvasInteractionView.swift:798 NotebookCanvasMathObjectLayer
→ :1225 CanvasFormulaCellEditor → :1246 FormulaEditorView（可见渲染面！）
```
**关键事实**：App Notebook sheet 中 `FormulaEditorView` 是可见面（NotebookCanvasInteractionView.swift:1246-1252）；而 Workspace 内联编辑器用 `interactionOverlayOnly: true` 把它隐藏（`FormulaEditorView.swift:761-771` → `.hidden()`），可见面是 Typesetting 预览。

### 1.3 token 渲染方式：**结论 B —— SwiftUI `Text`，非 Typesetting 管线**

`FormulaEditorView.swift`：
- 布局：`contentBody` = `HStack(spacing: 2) { renderNode(editorState.root, path: []) }`（:87-94）；`.sequence` 递归嵌套 HStack（:188-215）；
- `.character/.operatorSymbol/.symbol`：`Text(value).font(.system(size: 22, weight: .medium, design: .serif))`（**:216-231**，逐 token 独立 Text）；
- `.syntax`：`Text(LatexMathRenderer().renderLatex(.syntax(syntax), editing: true))`（:250-265）——唯一"整串字符串→Text"路径；
- 模板符号（√/|/sin/□）：`Text(...).font(.system(...serif))`（:359-360, :467-495, :506-507）；
- 文件 import 仅 `EMathicaMathInputCore / EMathicaMathCore / EMathicaDocumentKit / SwiftUI`（:1-4），**未 import EMathicaFormulaDisplayKit**，无任何 `FormulaTypesettingEngine/Box/Metrics/Renderer/View` 引用 → **结论 A 排除**。

---

## 2. Display Pipeline 对比（编辑态 vs 预览态）

| 环节 | 编辑态（FormulaEditorView） | 预览态（FormulaDisplayView，生产默认） |
| - | - | - |
| 渲染方式 | SwiftUI `Text` 逐 token（:216-231） | `FormulaTypesettingEngine.layout` 盒树 → CoreGraphics 位图 → SwiftUI Image（FormulaDisplayView.swift:96-106, 274-290；FormulaTypesettingView.swift:118-162） |
| 字体 | `Font.system(design: .serif)`（:220 等 12 处） | XITS Math：`MathFont.xitsFont` = "XITSMath-Regular"（MathFont.swift:29；FormulaCoreTextMetricsProvider.swift:60-62），CTLine 度量+绘制 |
| 光标 | 固定 1.5pt×22pt Rectangle 插入 token 边界（:517-525） | 盒树 `cursorBox` → `cursorRect` 精确矩形 |
| 点击命中 | region 宽度二分（:636-643） | `FormulaTypesettingHitResolver`（FormulaTypesettingView.swift:173-180） |
| 书写方向 | 无任何设置（全仓 grep `layoutDirection`/`semanticContentAttribute` 零命中） | 显式 LTR（FormulaCoreTextMetricsProvider.swift:74-97） |
| 模板结构编辑 | 是（AST 直接渲染） | 否（显示文档） |

生产默认已开启新管线：`FormulaDisplayOptions.default.typesettingPipelineEnabled = true`。`CanvasFormulaCellEditor` 的预览 `FormulaDisplayView(markup: inputSession.displayout())`（:1254）走 XITS；非编辑态画布公式（:930）同样 XITS——**只有编辑 sheet 内是系统衬线**。

---

## 3. 字体渲染分析

- 编辑态全部 `.font` 调用均为 `Font.system(size: 22|24|20, weight: .medium/.regular, design: .serif)`（FormulaEditorView.swift:220, 254, 360, 432, 451, 468, 471, 486, 488, 495, 507, 736, 756）。无 `Font.custom`、无 XITS/Asana/Euler、无 `MathFont`、无 `FormulaTypesettingView`；
- 数学字体仅在预览管线被引用：`MathFont.xitsFont`（MathFont.swift:29）→ `FormulaCoreTextMetricsProvider.xitsFont(size:)`（FormulaCoreTextMetricsProvider.swift:60-62）；
- **结论：编辑态字体 = 系统衬线（SF/New York），不是数学字体**——"像普通文本、字体不像数学字体"的直接代码证据。

---

## 4. RTL/LTR 问题分析（x+y 异常根因）

1. **无代码级 RTL**：全仓 grep `layoutDirection | semanticContentAttribute | leftToRight | rightToLeft` 零命中。`x+y` 为纯 ASCII 单字符 token，无 bidi 重排可能；
2. **编辑态布局**：HStack 逐 token 拼装，token 顺序 = AST 顺序（:188-215），不存在字符串级 bidi；
3. **"方向异常/光标错位"实际来源**：
   - caret 是固定几何矩形（1.5×22 + 左右 1pt padding，:517-525），非按字形宽度定位；多字符 syntax token、斜体字距下光标与实际字形边界必然偏差；
   - 点击命中用 region 宽度对半（:636-643），与字形视觉边界无关；
   - `.syntax` 节点把多字符串整串 `Text` 渲染（:250-265），光标按 token 计而 glyph 按字符串计，误差放大；
4. **y"类似 λ"**：代码中**不存在**任何 y→λ 映射（`MathSymbolNormalizer` 仅处理 `\` 前缀命令，`MathSymbolNormalizer.swift:26-33`；`FormulaMathSymbolTable` 仅 `"lambda":"λ"`，`FormulaMathSymbolTable.swift:33`；硬件/内置/legacy 键盘 y 均插入 `"y"`）。λ 形观感来自：**编辑态系统衬线 'y' 与预览态 XITS 数学斜体 'y' 两种字形差异**（编辑 sheet 正下方 40pt 处即 XITS 预览，:1254）——数学斜体 y 尾部与 λ 相近；
5. **输入通道与状态隔离（重要补充）**：`CanvasFormulaCellEditor` 的 `MathInputSession` 与 `WorkspaceState.formulaInputState` 是**两个独立 EditorState**（NotebookCanvasInteractionView.swift:1240 vs WorkspaceState.swift:1001），且 sheet 内**无任何输入宿主**（无 TextField / HardwareKeyboardCaptureView / MathInputKeyboardView）。若实机通过 Workspace 数学键盘或外部键盘输入，字符实际进入 `workspaceState.formulaInputState`，而 sheet 内 `FormulaEditorView` 绑定独立 `inputSession`——**状态不同步，光标/显示错位风险由此产生**。

---

## 5. 根因判断

### 5.1 为什么实机显示不是数学字体？
iPad Notebook 公式编辑 sheet（`CanvasFormulaCellEditor`）把 `FormulaEditorView` 直接当作可见渲染面，而 `FormulaEditorView.swift:216-231` 对所有 token 用 `Font.system(design: .serif)`（系统衬线），完全绕开 `EMathicaFormulaDisplayKit` 的 XITS Math 管线。Workspace 内联编辑器因使用 `FormulaEditingDisplayView`（预览层 = Typesetting + XITS、交互层 = 隐藏的 FormulaEditorView）而显示正常。

### 5.2 为什么 x+y 会出现方向/字符异常？
编辑面是"独立 Text 拼 HStack + 固定几何 caret"的手工拼装：无字体引擎语义（无数学斜体/运算符间距/kerning），caret 与命中按 token 计数与 region 二分而非字形宽度；serif 'y' 与预览 XITS 斜体 'y' 的观感差异被描述为"y 像 λ"。**无代码级 RTL，不存在方向反转**。

### 5.3 FormulaEditorView 是否绕过 SwiftMath / Typesetting Engine？
**是。** `FormulaEditorView.swift` 不 import `EMathicaFormulaDisplayKit`，全部用 SwiftUI `Text` + 系统字体；从未接入 `FormulaTypesettingEngine` / `FormulaCoreTextMetricsProvider` / `FormulaCoreGraphicsRenderer` / `MathFont`。

### 5.4 下一步是否应该建立 EditableFormulaRenderer？
**应。** Typesetting 管线已具备编辑态所需全部基础设施：LTR 属性（FormulaCoreTextMetricsProvider.swift:74-97）、cursor 几何（`FormulaTypesettingCursorGeometry`）、命中解析（`FormulaTypesettingHitResolver`）、insertion/cursor token 投影（`FormulaDisplayBridge.swift:440-519`）；且 `FormulaEditingDisplayView`（预览+隐藏交互层）已是生产可用的"双面"模式，证明可行。

---

## 6. 推荐修复方案

### 方案 A（推荐，改动最小、与现有架构一致）
App Notebook 编辑 sheet 复用 `FormulaEditingDisplayView` 模式：可见面换成 `FormulaDisplayPreviewView`（Typesetting/XITS + cursor + tap→insertionID 回调），`FormulaEditorView` 降级为 `interactionOverlayOnly: true` 交互层，并挂 `HardwareKeyboardCaptureView`。输入状态从 `MathInputSession` 桥接到 `FormulaInputState`（`FormulaDisplayPreviewView.swift:42-64` 已支持 `inputState` init）。
- 修改点：`CanvasFormulaCellEditor`、`CalculatorMathObjectEditor`、`ImportedRegionRecognitionReviewView`、`NotebookSubstitutionEditor`。

### 方案 B（缓解，保留 AST 逐节点渲染）
`FormulaEditorView` token 字体改 `Font.custom("XITSMath-Regular", size: 22)`（XITS 已由 SwiftMath 注册），caret 按 `FormulaCoreTextMetricsProvider` 度量对齐。注意 SwiftUI Text 排版（基线/字距）与 CTLine 度量仍非完全一致，只能缓解不能根治。

### 方案 C（根治，EditableFormulaRenderer）
编辑态渲染层整体替换为盒树（`FormulaTypesettingEngine.layout(displayDocument)` + `FormulaTypesettingView`），光标/命中全复用 Typesetting 管线；需补 `EditorState → displayDocument` 的 selection 投影（现有 bridge 已覆盖 insertion/cursor/placeholder token）。工作量最大，建议作为后续迭代。

---

## 7. 预计修改文件范围

| 文件 | 改动 |
| - | - |
| `eMathica/eMathica/CalculatorModules/Notebook/NotebookCanvasInteractionView.swift` | CanvasFormulaCellEditor（:1225-1269）、CalculatorMathObjectEditor（:1106-1182）、ImportedRegionRecognitionReviewView（:1287-1384）接入预览面 |
| `eMathica/eMathica/CalculatorModules/Notebook/NotebookCanvasView.swift` | NotebookSubstitutionEditor（:566-603） |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaEditingDisplayView.swift` | 如需支持 MathInputSession 输入源，增加 init 重载 |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaDisplayPreviewView.swift` | 如需 MathInputSession→FormulaInputState 桥接 |
| 方案 B 另需：`EMathicaWorkspaceKit/.../FormulaEditorView.swift` | 字体 + caret 对齐 |

---

## 8. 风险评估

| 方案 | 风险 | 说明 |
| - | - | - |
| A | **低** | `FormulaEditingDisplayView` 已是 Workspace 生产路径；主要风险：sheet 内 `HardwareKeyboardCaptureView` first responder 与 NavigationStack 工具栏交互；提交回调从 `inputSession` 改为 `FormulaInputState.editorState`（现有 `onSave(inputSession.editorState, inputSession.sourceText)` 需同步调整） |
| B | 中 | SwiftUI Text 排版语义（数学斜体/运算符间距/基线）与 Typesetting 不一致；caret/命中仍需手工对齐；"方向/光标"类问题只解决一半 |
| C | 中高 | 需补全 `EditorState→displayDocument` 双向 cursor/selection 投影与 placeholder 槽位交互，涉及 editor/display 两层契约，建议独立迭代验证 |

---

## 附：审计穷尽性说明

- 全仓无 `layoutDirection` / `semanticContentAttribute` 设置；
- 无任何 y→λ 字符映射表（`FormulaMathSymbolTable` 仅含 `"lambda":"λ"` 一条相关条目）；
- 编辑态 `.symbol/.character/.operatorSymbol` 均直接取自 AST token 渲染，**不存在 AST→LaTeX→Text 的中间字符串层**（仅 `.syntax` 节点用 `LatexMathRenderer` 整串渲染，属结构语法 token，非公式正文）；
- 全部结论基于实际代码调用链（文件+行号），无推测。

---

*本审计为只读产物，未修改任何代码。修复（方案 A/B/C）需独立立项评审后执行；若采用方案 A/C，应同时处理 §4.5 的"输入状态隔离"问题。*
