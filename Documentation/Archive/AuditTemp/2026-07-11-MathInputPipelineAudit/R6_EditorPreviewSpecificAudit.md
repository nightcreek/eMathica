# R6 EditorPreview Specific Audit

目标：

解释为什么“ObjectPanel 看起来正常，而 Editor Preview 异常”。

## 对比总表

| 步骤 | ObjectPanel | Editor Preview |
|---|---|---|
| 输入来源 | `MathObject.expression`，优先 `editorASTData` | 当前编辑中的 `FormulaInputState.editorState` |
| 数据结构 | `FormulaDisplayDocument?` + `rawValue` | `FormulaDisplayDocument` 主路径 + `latexOutputSnapshot` fallback |
| 是否经过 AST | 是，若有 `editorASTData` | 是，直接来自当前 `EditorState` |
| 是否经过 MathFormulaProjection | 是 | 是 |
| 是否经过 FormulaDisplayDocument | 是，优先 | 是，优先 |
| 是否存在交互叠层 | 否 | 是，透明 `FormulaEditorView` 覆盖在可见层上 |
| 是否存在 plain text fallback | 是 | 是 |
| 容器行为 | 行内滚动 / 最大高度裁剪 | 行内滚动 + 可见层/命中层双层 ZStack |

## ObjectPanel 真实链路

1. `WorkspaceObjectFormulaSource.make(for:)`
2. 若对象有 `editorASTData`，decode 成 `EditorState`
3. `MathInputProjectionAdapter.displayDocument(from:)`
4. `WorkspaceReadOnlyFormulaText`
5. `FormulaDisplayView(document: ...)`

证据：

- `WorkspaceObjectFormulaSource.swift:35-74`
- `WorkspaceObjectRowView.swift:655-734`

特点：

- 只显示，不叠交互层
- 更接近“纯只读 renderer”

## Editor Preview 真实链路

1. `WorkspaceView` 在编辑态下渲染 `FormulaEditingDisplayView`  
   证据：`EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceView.swift:820-859`
2. `FormulaEditingDisplayView` 用 `ZStack` 叠两层：
   - 下层：`FormulaDisplayPreviewView`
   - 上层：`FormulaEditorView.opacity(0.015)`  
   证据：`FormulaEditingDisplayView.swift:28-45`
3. `FormulaDisplayPreviewView` 用 `displayDocumentSnapshot` 做公式层，用 `latexOutputSnapshot` 做 fallbackText。  
   证据：`FormulaDisplayPreviewView.swift:30-110`
4. `FormulaEditorView` 继续用 AST 自己画一套交互命中区域和 placeholder。  
   证据：`FormulaEditorView.swift:28-118`

## 差异矩阵解释

### 差异 1：Editor Preview 有双渲染世界

- 可见层：FormulaDisplay / SwiftMath
- 交互层：FormulaEditorView 自己的 AST 直绘

这不是两个“都可见”的 renderer，但它们共享尺寸空间。
如果两者布局模型不一致，就会出现：

- 点击区域与可见公式不对齐
- 结构看似重叠或高度异常
- cursor 命中位置和视觉位置不一致

### 差异 2：ObjectPanel 大量使用持久化 AST 或稳定对象表达式

- 对象区读的是“已经提交后的表达式”
- Editor Preview 读的是“正在编辑中的瞬时 AST”

因此：

- 一旦 `MathFormulaProjection` 或 `FormulaDisplayBridge` 对某类“正在编辑中的不完整结构”处理不好
- 问题更容易先在 Editor Preview 暴露

### 差异 3：Editor Preview fallback 更容易碰到 cursor/LaTeX

- `FormulaDisplayPreviewView` 的 fallbackText 来自 `latexOutputSnapshot`
- 如果 document 渲染失败，而 fallback 走到字符串路径，用户看到的是序列化文本而不是对象区那种稳定已提交表达式

## 最值得怀疑的差异断点

1. `MathFormulaProjection` 对不完整或未覆盖模板的降级
2. `FormulaDisplayBridge` 对 cursor / placeholder 的插入策略
3. `FormulaDisplayPreviewView` 的 fallback 使用 `latexOutputSnapshot`
4. `FormulaEditingDisplayView` 的双层布局模型不一致

## 结论

- “ObjectPanel 正常而 Editor Preview 异常”不能说明 FormulaDisplay 绝对没问题。
- 它更说明：
  - ObjectPanel 是稳定只读路径
  - Editor Preview 处于“正在编辑 + cursor + placeholder + 双层布局 + fallback”最复杂的组合点

当前根因更可能出在：

- `Projection / Bridge` 对编辑中不完整结构的处理
- `Editor Preview` 的双层布局与 fallback 设计

而不是单纯 ObjectPanel/SwiftMath 本身。
