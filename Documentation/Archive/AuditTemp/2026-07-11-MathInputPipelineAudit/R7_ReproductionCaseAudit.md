# R7 Reproduction Case Audit

本报告不修改代码，只基于当前源码推演最小复现链路。

## Case 1: 上标 `x^2`

### 输入层

- 软件键盘可直接发 `.insertTemplate(.superscript)`  
  证据：`MathKeyboardLayout.swift:55-65`
- 硬件键盘 `^` 也会映射为 superscript template  
  证据：`HardwareKeyboardSemanticMapper.swift:76-78`

### AST

- `InputController.insertTemplate(.superscript)` 会把前一个节点提升为 `base`，cursor 进入 `exponent`。  
  证据：`MathEditorEngine.swift` 中 `insertTemplate` 的 superscript 特判逻辑

### 投影

- `MathFormulaProjection` 完整支持 `.superscript`。  
  证据：`MathFormulaProjection.swift:136-145`
- `FormulaDisplayBridge` 也完整支持 `.superscript`。  
  证据：`FormulaDisplayBridge.swift:112-116`

### 审计判断

- `x^2` 这类基础结构理论上不应在 AST/Projection 层丢结构。
- 如果渲染异常，更可疑的是：
  - `FormulaDisplay` 布局
  - SwiftMath adapter
  - Editor Preview 双层布局

## Case 2: cursor 上标 `x^\cursor`

更精确的现实表述应是：

- 用户不会直接输入 `\cursor`
- 实际状态是“cursor 落在 exponent field 中”

### AST

- cursor 只存在于 `EditorState.cursor`

### Display Document

- `FormulaDisplayBridge` 会在 exponent field 的 sequence 中插入 `.cursor`

### 风险点

1. `.cursor` 被序列化成 `\cursor{}`
2. 若某条 fallback 显示原始字符串，就会泄漏
3. 若 cursor placeholder 的布局高度被当成真实结构高度，可能把上标区域撑坏

## Case 3: 根号 `\sqrt{x}`

### AST

- `TemplateKind.sqrt`

### 投影

- `MathFormulaProjection` 完整支持
- `FormulaDisplayBridge` 完整支持

### 风险点

- 纯结构链路没问题
- 问题更可能在：
  - FormulaDisplay 布局盒模型
  - cursor placeholder 进入 radicand 后的高度计算
  - SwiftMath adapter 对 radical metrics 的处理

## Case 4: 分数 `\frac{x}{y}`

### AST

- `TemplateKind.fraction`

### 投影

- `MathFormulaProjection` 完整支持
- `FormulaDisplayBridge` 完整支持

### 风险点

- 若分数线/基线异常，不像 AST 问题
- 更像 FormulaDisplay / SwiftMath / Preview 叠层尺寸问题

## Case 5: 括号 `(x)`

### 输入差异

- 软件键盘既有模板括号，也有普通字符 `(` / `)`  
  证据：`MathKeyboardLayout.swift:164-171`
- 外接键盘的 `(` 只会作为普通字符输入，没有自动模板化逻辑  
  证据：`HardwareKeyboardSemanticMapper.swift:72-89`

### 结论

- 同样视觉上像“括号”，来源其实可能不同：
  - 模板括号：结构化
  - 字符括号：普通字符序列

这是输入行为不一致的一个明确案例。

## Case 6: 长公式 `abcdef`

### 当前代码现实

- `FormulaDisplayPreviewView` 的公式分支用 `ScrollView(.horizontal)` 包裹 `FormulaDisplayView`  
  证据：`FormulaDisplayPreviewView.swift:56-84`
- plain text fallback 分支也同样用横向 `ScrollView` 包裹 `Text`  
  证据：`FormulaDisplayPreviewView.swift:45-54`

### 审计判断

- 当前源码已经显式避免 `lineLimit + truncationMode` 直接把公式裁成 `abc...`
- 若仍出现省略号，说明问题更可能来自：
  - 旧截图对应更早路径
  - 其他未审计到的 `Text(...)` 显示路径
  - 外层容器而非 `FormulaDisplayPreviewView` 本身

## 结构支持矩阵

| Case | AST 是否结构化 | Projection 是否保结构 | Bridge 是否保结构 | 当前最可疑断点 |
|---|---|---|---|---|
| `x^2` | 是 | 是 | 是 | FormulaDisplay / SwiftMath / Preview layout |
| `x` with cursor in exponent | 是 | 是，但 cursor 外挂 | 是，但会序列化成 `\cursor{}` | cursor display boundary |
| `\sqrt{x}` | 是 | 是 | 是 | FormulaDisplay / SwiftMath |
| `\frac{x}{y}` | 是 | 是 | 是 | FormulaDisplay / SwiftMath |
| `(x)` | 可能是结构化模板，也可能只是字符 | 取决于输入来源 | 取决于输入来源 | 输入归一化 |
| `abcdef` | 是字符序列 | 会投影为 symbol/raw mix | 会转成 text/raw | 外层容器或旧路径 |

## 结论

- 基础上标、根号、分数的结构在 AST 和 Projection 中并未直接丢失。
- 真正高风险案例是：
  - cursor 介入后的结构
  - 未覆盖模板退化成 `rawLatex`
  - 字符输入与模板输入在括号等场景的分叉
