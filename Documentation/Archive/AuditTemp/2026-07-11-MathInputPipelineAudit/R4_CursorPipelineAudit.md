# R4 Cursor Pipeline Audit

结论：

- 当前 cursor 的真实源头是 `MathEditorState.cursor`，不是用户数据层里的 `\cursor`。
- 但 `FormulaDisplayBridge` 会把外部 cursor 状态投影成 `FormulaDisplayNode.cursor`，而 `FormulaDisplayDocumentSerializer` 又会把它序列化成 `\cursor{}`。
- 因此用户 AST 本身不含 cursor，显示文档和 display markup 会含 cursor token。

## 1. Cursor 创建位置

### 编辑态 cursor

- 类型：`EditorCursor`
- 存放位置：`EditorState.cursor`
- 结构：`path + offset`

证据：`EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorState.swift:3-24`

这说明当前 cursor 不是字符串 index，也不是写进 AST 的隐藏节点。

### Cursor 进入显示层

`FormulaDisplayBridge.buildSequence` 在 path/offset 命中时插入 `.cursor`：

- 起始位置：`offset == 0`
- 每个 item 后：`offset == index + 1`

证据：`EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/FormulaDisplayBridge.swift:63-95`

## 2. Cursor 何时生成

路径：

1. `FormulaDisplayPreviewView(inputState:)`
2. `inputState.displayDocumentSnapshot`
3. `MathInputProjectionAdapter.displayDocument(from:)`
4. `FormulaDisplayProjection.displayDocument(source:cursor:)`
5. `FormulaDisplayBridge.document(source:cursor:)`

证据：

- `FormulaDisplayPreviewView.swift:30-40`
- `MathInputProjectionAdapter.swift:23-27`
- `FormulaDisplayBridge.swift:5-20`

## 3. Cursor 是否污染 AST

### AST

- 未污染。
- `MathNode` 没有 cursor case。  
  证据：`MathEditorAST.swift:3-10`

### 持久化 editorASTData

- 未污染。
- `WorkspaceState` 持久化的是 `formulaInputState.editorState` JSON。  
  证据：`WorkspaceState.swift:1389-1393`, `1428-1432`, `1769-1774`

### 用户 source / computeExpression

- 未发现 `\cursor` 被写入 `source` 或 `computeExpression`。
- `source` 来自 `SourceSerializer.project(editorState)`；该投影维护 cursorIndex/cursorStops，但不把 cursor 字符串拼进 source。  
  证据：`MathEditorSerialization.swift:119-132`

### display document

- 会污染。
- `FormulaDisplayDocument` 中会显式插入 `.cursor`。  
  证据：`FormulaDisplayBridge.swift:68-94`

### display markup / latex

- 会污染。
- `FormulaDisplayDocumentSerializer` 明确把 `.cursor` 序列化成 `\cursor{}`。  
  证据：`EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Support/FormulaDisplayDocumentSerializer.swift:51-52`

## 4. 用户是否会看到 `\cursor`

理论上：

- 正常 FormulaDisplay / SwiftMath 路径不应把它原样显示出来，因为 parser/adapter 应识别 `\cursor`.

风险点：

- 任意 fallback 到 `Text(raw latex)` 的地方，都可能把 `\cursor{}` 暴露给用户。
- 这也是用户报告“Editor Preview 中出现 \cursor 文本泄漏”的最合理根因之一。

当前最需要警惕的暴露点：

- `FormulaDisplayPreviewView` 的 plain-text fallback 分支。  
  证据：`FormulaDisplayPreviewView.swift:45-55`

## 5. 正确目标与当前现实对照

| 项目 | 正确目标 | 当前现实 | 结论 |
|---|---|---|---|
| 编辑态 cursor | `MathEditorState.cursor` | 是 | 正确 |
| AST 是否包含 cursor | 不应包含 | 不包含 | 正确 |
| DisplayDocument 是否允许 cursor placeholder | 可以 | 是 | 正确 |
| 用户导出 / source / compute 是否包含 cursor | 不应包含 | 当前未发现 | 基本正确 |
| 用户可见 fallback 是否可能泄漏 `\cursor` | 不应 | 存在风险 | 有缺口 |

## 结论

- 根因不在“cursor 被写进 AST”。
- 根因更可能在“display 层使用了带 `\cursor{}` 的字符串 fallback”或“某条显示路径直接拿序列化后的 markup 做 plain text 展示”。
