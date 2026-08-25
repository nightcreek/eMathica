# R3 FormulaDisplay Boundary Audit

目标问题：

> FormulaDisplay 是否保持独立，并且主要入口是否以 `FormulaDisplayDocument` 为边界？

结论：

- 边界设计目标是正确的：`FormulaDisplayBridge` 输出 `FormulaDisplayDocument`，`FormulaDisplayView` 已支持 `document` 入口。
- 但现实并不纯：
  - `FormulaDisplayView` 仍保留 `rawValue` / `markup` 入口
  - `FormulaDisplayDocument` 在进入 renderer 前仍会被序列化成字符串
  - SwiftMath backend 依旧消费 LaTeX 字符串

## 关键证据

### FormulaDisplayDocument 边界存在

- `FormulaDisplayBridge.document(source:cursor:) -> FormulaDisplayDocument`  
  证据：`EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/FormulaDisplayBridge.swift:5-20`
- `FormulaDisplayView(document:)` 已存在  
  证据：`EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaDisplayView.swift:26`

### 但字符串入口仍存在

- `FormulaDisplayView(rawValue:)`
- `FormulaDisplayView(markup:)`
- `FormulaDisplayContentResolver.resolve(markup:...)`
- `FormulaDisplayEngine.getPlan(from markup:)`

证据：

- `EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Public/FormulaDisplayEngine.swift:13-18`
- `EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Support/FormulaReadOnlyRendering.swift:77-95`
- `EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Support/FormulaDisplayDocumentSerializer.swift:4-54`

## 当前真实入口列表

| 入口 | 输入 | 是否正确 | 说明 |
|---|---|---|---|
| ObjectPanel | `FormulaDisplayDocument?` + `rawValue` fallback | 部分正确 | 有 document 时正确，无 document 时仍走字符串 |
| Inspector | `FormulaDisplayDocument?` + `rawValue` fallback | 部分正确 | 复用 ObjectPanel source；代数分析行多数仍是字符串 |
| EditorPreview | `FormulaDisplayDocument` 主路径 + `latexOutputSnapshot` fallback | 部分正确 | 主路径已正确，fallback 仍是 LaTeX 字符串 |
| Formula keyboard labels | `rawValue` | 可接受但不是理想边界 | 这是 key label 展示，不是用户公式主链路 |
| Legacy core renderer | `FormulaDisplayMarkup` | 不理想 | 结构 document 最终仍要序列化再 parse |
| SwiftMath adapter | `latex: String` | 不理想但现实如此 | 当前 vendor adapter 以字符串为边界 |
| Notebook | 未发现实际接入 | 待确认 | 本轮未发现 Notebook 真实入口 |

## Editor Preview 边界现实

证据：`EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaDisplayPreviewView.swift:30-110`

- 正常路径：
  - `inputState.displayDocumentSnapshot`
  - `FormulaReadOnlyDisplayResolver.resolve(document:...)`
  - `FormulaDisplayView(document:...)`
- fallback 路径：
  - `inputState.latexOutputSnapshot`
  - plain text `Text(...)`

这说明：

- Editor Preview 已不再“直接拿 displayLatex 渲染公式”
- 但仍把 `latexOutputSnapshot` 作为失败后的用户可见后备内容

## ObjectPanel / Inspector 边界现实

证据：

- `WorkspaceObjectFormulaSource.make(for:)`  
  `EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/WorkspaceObjectFormulaSource.swift:35-74`
- `WorkspaceReadOnlyFormulaText`  
  `EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/WorkspaceObjectRowView.swift:655-734`
- `InspectorFormulaSourceBuilder.primaryDisplaySource(for:)`  
  `EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Inspector/InspectorFormulaSourceBuilder.swift:43-52`

现状：

- 若对象携带 `editorASTData`，对象区与 Inspector 可以拿到 `document`
- 代数分析派生行、改写信息行，很多直接是字符串

## Boundary 审计判断

### 正面的事实

- `FormulaDisplay` 已经有独立 display model：`FormulaDisplayDocument`
- `MathInputProjectionAdapter` 明确提供了 `displayDocument(from:)`
- `Editor Preview / ObjectPanel / Inspector` 都已有 `document` 入口

### 仍然越界或未彻底独立的地方

1. `FormulaDisplayDocument -> FormulaDisplayDocumentSerializer -> String`
2. legacy renderer 先 parse `FormulaDisplayMarkup`
3. SwiftMath adapter 直接接收 `latex: String`
4. 某些上游模板在 `MathFormulaProjection` 已经降级成 `rawLatex`

## 结论

- “FormulaDisplay 接收的应该是 Document，不应该是 String latex 或 AST”  
  当前状态是：`设计上成立，现实上部分成立`。
- 造成公式显示错误的边界风险，不在 `FormulaDisplayView` 的公开 API 本身，而在：
  - 上游 projection 是否丢结构
  - document 进入 renderer 前又被重新字符串化
