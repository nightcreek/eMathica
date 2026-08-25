# R1 Input Pipeline Reality Map

审计日期：2026-07-11

结论先行：

- 当前 `Editor Preview` 主路径已经是 `EditorState -> MathFormula -> FormulaDisplayDocument -> FormulaDisplayView`，不是直接 `Text(displayLatex)`。
- 但同一链路仍保留字符串派生层：`FormulaInputState.displayLatex / source / computeExpression`，并且 preview fallback 仍使用 `latexOutputSnapshot`。
- 当前至少存在三条显示路径：
  - `Editor Preview`：`FormulaDisplayPreviewView` + `FormulaEditingDisplayView`
  - `ObjectPanel / Inspector`：`WorkspaceReadOnlyFormulaText`
  - `FormulaEditorView`：独立 AST 直绘交互层，仅用于点击命中、光标定位、硬件键盘捕获，不是最终可见公式层

## 总表

| 阶段 | 入口 | 输入类型 | 输出类型 | 关键文件 | 状态 |
|---|---|---|---|---|---|
| Keyboard | 软件数学键盘 | `MathKeyboardIntent` | `KeyboardAction` | `EMathicaMathInputKit/Sources/EMathicaMathInputCore/Keyboard/MathKeyboardKey.swift:31`, `.../MathKeyboardLayout.swift:31` | 已接入 |
| Hardware Keyboard | `HardwareKeyboardCaptureView` | `UIKey` | `KeyboardAction` | `EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/HardwareKeyboardCaptureView.swift:6`, `EMathicaMathInputKit/Sources/EMathicaMathInputCore/Keyboard/HardwareKeyboardSemanticMapper.swift:33` | 已接入 |
| Paste Input | `MathInputSession.latexin(_:)` | `String` LaTeX | `EditorState` | `EMathicaMathInputKit/Sources/EMathicaMathInputCore/State/MathInputSession.swift:84` | 仅 Core 层发现，Workspace 当前主路径未发现调用者 |
| MathEditorEngine | `InputController.handle` | `KeyboardAction` + `EditorState` | `EditorState` | `EMathicaMathInputKit/Sources/EMathicaMathInputCore/Engine/MathEditorEngine.swift:6` | 已接入 |
| AST | `EditorState.root` | `MathNode` | `MathNode` | `EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorAST.swift:3` | 已接入 |
| Snapshot Projection | `MathFormulaProjection.snapshot` | `MathNode` | `MathFormula` | `EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/MathFormulaProjection.swift:9` | 已接入，但只完整覆盖部分模板 |
| Bridge | `FormulaDisplayBridge.document` | `MathFormula` + `EditorCursor` | `FormulaDisplayDocument` | `EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/FormulaDisplayBridge.swift:4` | 已接入，但只完整覆盖部分模板 |
| Display | `FormulaDisplayPreviewView` / `WorkspaceReadOnlyFormulaText` | `FormulaDisplayDocument?` 或 `rawValue` | `FormulaDisplayView` / plain text fallback | `EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaDisplayPreviewView.swift:7`, `.../ObjectPanel/WorkspaceObjectRowView.swift:655` | 已接入 |
| SwiftUI Preview | `FormulaEditingDisplayView` | `FormulaInputState` | 可见公式层 + 透明命中层 | `EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaEditingDisplayView.swift:7` | 已接入 |

## 当前 Editor Preview 真实链路

1. 用户输入通过 `WorkspaceState.handleKeyboardAction(_:)` 进入现有编辑管线。  
   证据：`EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift:883`
2. `InputController.handle` 直接修改 `EditorState.root` 与 `EditorState.cursor`。  
   证据：`EMathicaMathInputKit/Sources/EMathicaMathInputCore/Engine/MathEditorEngine.swift:6`
3. `FormulaInputState.syncDerivedStrings()` 同步 `source / displayLatex / computeExpression / semanticState`。  
   证据：`EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/FormulaInputState+Sync.swift:9`
4. `FormulaEditingDisplayView` 把可见层交给 `FormulaDisplayPreviewView`，把交互层交给 `FormulaEditorView`。  
   证据：`EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaEditingDisplayView.swift:28`
5. `FormulaDisplayPreviewView(inputState:)` 读取 `inputState.displayDocumentSnapshot`，并把 `latexOutputSnapshot` 作为 fallbackText。  
   证据：`EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaDisplayPreviewView.swift:30-40`
6. `displayDocumentSnapshot` 通过 `MathInputProjectionAdapter.displayDocument(from:)` 走：
   `EditorState.root -> MathFormulaProjection.snapshot -> FormulaDisplayProjection.displayDocument -> FormulaDisplayBridge.document`
   证据：`EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/MathInputProjectionAdapter.swift:7-27`

## 当前 ObjectPanel 真实链路

1. `WorkspaceObjectFormulaSource.make(for:)` 优先从 `object.expression.editorASTData` 恢复 `EditorState`，再生成 `document` 与 `rawValue`。  
   证据：`EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/WorkspaceObjectFormulaSource.swift:35-74`
2. `WorkspaceReadOnlyFormulaText` 优先消费 `document`，只有没有 document 时才走 `rawValue`。  
   证据：`EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/WorkspaceObjectRowView.swift:655-714`
3. 最终可见层是 `FormulaDisplayView(document: ...)` 或 `FormulaDisplayView(rawValue: ...)`。  
   证据：`EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/WorkspaceObjectRowView.swift:716-734`

## 需要明确回答的问题

### 1. 当前 Editor Preview 使用什么数据？

- 主数据：`FormulaDisplayDocument`
- fallback 数据：`latexOutputSnapshot`
- 透明命中层数据：原始 `EditorState`

### 2. 是否经过 AST？

- 是。当前主路径一定经过 `EditorState.root: MathNode`。
- 但如果某些模板在 `MathFormulaProjection` 中降级为 `rawLatex`，后半段显示仍会回到字符串语义。

### 3. 是否存在 Latex String 中转？

- 存在，而且不止一处：
  - `FormulaInputState.syncDerivedStrings()` 每次都生成 `displayLatex`
  - `MathInputProjectionAdapter.latexOutput(from:)` 会把 `EditorState` 再渲染成 LaTeX
  - `FormulaDisplayBridge.markup(...)` 会把 `FormulaDisplayDocument` 再序列化成 `FormulaDisplayMarkup`
  - `FormulaDisplayContentResolver` 的 legacy 和 SwiftMath 都会消费序列化后的 markup / latex

### 4. 是否存在多个显示路径？

- 是。
- 真实存在的路径：
  - `Editor Preview` 可见层：`FormulaDisplayView`
  - `Editor Preview` 交互层：`FormulaEditorView`
  - `ObjectPanel / Inspector`：`WorkspaceReadOnlyFormulaText`
  - 数学键盘 key label：`MathInputKeyboardLabelView` 直接喂 `FormulaDisplayView(rawValue:)`
  - 历史遗留字符串格式器：`FormulaPreviewFormatter`，当前未发现调用者

## 审计判断

- 当前系统不是“完全字符串预览”，而是“AST 驱动 + 多重字符串派生共存”。
- 公式结构错乱最可疑的断点不是输入事件层，而是：
  - `MathFormulaProjection` 对模板支持不完整
  - `FormulaDisplayBridge` 对模板支持不完整
  - `FormulaDisplayDocument -> serialize -> parse/SwiftMath` 过程中重新字符串化
