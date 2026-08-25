# R5 Input Normalization Audit

结论：

- 软件数学键盘和外接键盘最后都会汇入 `KeyboardAction -> InputController.handle`，主编辑引擎是一致的。
- 但它们在“输入意图层”并不完全一致：
  - 软件数学键盘可直接发 template/function intent
  - 外接键盘大多只能发 char/op，只有少量硬编码快捷映射
- Workspace 当前未发现 LaTeX 粘贴真正接入主编辑界面；Core 层有 `MathInputSession.latexin(_:)`，但本轮未发现 Workspace 调用。

## 1. 内置键盘

### 入口

- `MathKeyboardLayouts.standard`
- `MathKeyboardIntent.keyboardAction`
- `WorkspaceMathKeyboardAdapter`

证据：

- `EMathicaMathInputKit/Sources/EMathicaMathInputCore/Keyboard/MathKeyboardLayout.swift:31-240`
- `EMathicaMathInputKit/Sources/EMathicaMathInputCore/Keyboard/MathKeyboardKey.swift:31-72`
- `EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Keyboard/WorkspaceMathKeyboardAdapter.swift:3-43`

### 特点

- 可直接发模板：
  - fraction
  - sqrt
  - superscript
  - subscript
  - parentheses
  - absoluteValue
- 还存在 legacyFormulaTemplate：
  - `parametricEquation2D`
  - `piecewise(rows: 2)`

### 结论

- 内置数学键盘不是把所有内容都当字符敲入。
- 它能直接把结构意图送到编辑引擎。

## 2. 外接键盘

### 入口

- `HardwareKeyboardCaptureView`
- `KeyboardHardwareMapper`
- `HardwareKeyboardSemanticMapper`

证据：

- `EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/HardwareKeyboardCaptureView.swift:6-90`
- `EMathicaMathInputKit/Sources/EMathicaMathInputCore/Keyboard/HardwareKeyboardSemanticMapper.swift:33-90`

### 特点

- `Shift + keyCode 35` 或字符 `^` 映射成 superscript template
- Enter / Delete / Tab / Arrows / Escape 有显式映射
- 普通字符多数只会变成：
  - `.input(.op(...))`
  - `.input(.number(...))`
  - `.input(.char(...))`

### 结论

- 外接键盘对上标有结构化映射
- 但对 fraction / sqrt / absoluteValue / parentheses template 没有对等结构快捷路径
- `(` 从外接键盘进入时更像字符输入，而不是模板输入

## 3. 两者是否经过同一个 command

答案：`是，最终都会落到 KeyboardAction。`

证据：

- 软件数学键盘：`MathKeyboardIntent.keyboardAction`  
  `MathKeyboardKey.swift:31-72`
- 外接键盘：`HardwareKeyboardSemanticMapper.intent(...).keyboardAction`  
  `HardwareKeyboardCaptureView.swift:83-89`
- 最终编辑：`InputController.handle(action, state: &state)`  
  `MathEditorEngine.swift:6`

## 4. LaTeX 粘贴

### Core 层能力

- 存在 `MathInputSession.latexin(_:)`
- 行为是 `String -> parseLatex -> EditorState`

证据：`EMathicaMathInputKit/Sources/EMathicaMathInputCore/State/MathInputSession.swift:84-103`

### Workspace 主链路现实

- 本轮未发现 Workspace UI 调用 `latexin(_:)`
- 也未发现 `UIPasteboard` / `onPaste` 被接到公式编辑器

### 结论

- “LaTeX 粘贴”在 Core 具备能力
- 但在当前 eMathica 工作区主 UI 中未证实已接入

## 5. OCR 输入

- 本轮在 `SharedLibraries` 中未发现 OCR 输入接入 MathInput 的入口。
- 只能确认对象区支持 copy 到 pasteboard，不等于 OCR 回灌输入。

## 6. 统一性判断

| 输入来源 | 是否进入同一编辑引擎 | 是否保持同等结构能力 | 审计结论 |
|---|---|---|---|
| 内置数学键盘 | 是 | 较高 | 直接支持模板输入 |
| 外接键盘 | 是 | 较低 | 多数只发 char/op，模板覆盖有限 |
| LaTeX 粘贴 | Core 层是 | 未证实接入 Workspace | 局部实现 |
| OCR | 未发现 | 未发现 | 未接入 |

## 结论

- “外接键盘输入与内置数学键盘行为不一致”是代码现实，不是错觉。
- 不一致的核心不是后端编辑引擎不同，而是“前置意图归一化层”能力不同。
