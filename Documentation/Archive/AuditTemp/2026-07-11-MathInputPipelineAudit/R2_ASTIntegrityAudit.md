# R2 AST Integrity Audit

结论：

- `EditorState.root` 里的 `MathNode` 确实是真正的编辑态 AST，不是 LaTeX 字符串壳。
- 但 AST 投影到 `MathFormula` 时只完整支持一部分模板；不支持的模板会被降级成 `rawLatex(String)`。
- 因此系统不是“AST -> DisplayDocument”的纯结构链路，而是“AST -> 结构快照 + 局部字符串逃生口”的混合链路。

## 1. AST 是否真正表示数学结构

证据文件：`EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorAST.swift:3-84`

### 幂

- 不是 `"x^2"` 字符串。
- 编辑态表示为：
  - `MathNode.template(TemplateNode(kind: .superscript, fields: ...))`
  - `base` / `exponent` 分别是独立 field。

### 根号

- 不是 `"\sqrt{x}"` 字符串。
- 编辑态表示为：
  - `TemplateKind.sqrt`
  - `FieldID.radicand`

### 分数

- 不是 `"\frac{x}{y}"` 字符串。
- 编辑态表示为：
  - `TemplateKind.fraction`
  - `FieldID.numerator` / `FieldID.denominator`

### 括号

- 不是 `"(x)"` 字符串。
- 编辑态表示为：
  - `TemplateKind.parentheses`
  - `FieldID.content`

## 2. AST -> MathFormula 是否仍保持结构

证据文件：`EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/MathFormulaProjection.swift:115-232`

### 结构保持良好的节点

- `.fraction`
- `.sqrt`
- `.superscript`
- `.subscriptTemplate -> MathTemplateKind.subscript`
- `.parentheses`
- `.absoluteValue`
- `.piecewise(rows: 2) -> .piecewise2`
- `.parametricEquation2D`
- `.sin/.cos/.tan/.ln/.exp`
- `.log`

### 会退化成字符串的节点

以下模板在 `MathFormulaProjection.projectTemplate` 中直接走 `fallbackRawLatex(for:)`：

- `nthRoot`
- `subscriptSuperscript`
- `brackets`
- `braces`
- `vector`
- `overline`
- `hat`
- `limit`
- `sum`
- `product`
- `integral`
- `matrix`
- `cases`
- `parametricEquation3D`
- `piecewise(rows != 2)`

这意味着：

- AST 本身能表达这些结构
- 但公共结构快照 `MathFormula` 并没有完整承接
- 后续 `FormulaDisplayBridge` 只能收到 `rawLatex(String)`，丢失结构信息

## 3. 是否存在 AST -> LaTeX -> AST 循环

### 明确存在的循环

#### 场景 A：对象编辑回读

1. 提交表达式时，`WorkspaceState` 会把：
   - `editorASTData`
   - `displayLatex`
   - `sourceExpression`
   存进对象。  
   证据：`EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift:1369-1434, 1749-1776`
2. 重新编辑对象时，优先读 `editorASTData`；若没有，则退回 `editableExpression(for:)` 再 `parseSource(...)`。  
   证据：`EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift:1481-1488`

结论：

- 有 AST 持久化时，可以避免回解析。
- 没有 `editorASTData` 时，会出现：
  `字符串 source/originalLatex -> parseSource -> AST`

#### 场景 B：结构快照降级

1. `MathNode` 中的某些模板先被 `MathFormulaProjection` 降级成 `rawLatex(String)`。  
2. `FormulaDisplayBridge` 再把该字符串包装成 `.raw(value)`。  
3. `FormulaDisplayDocumentSerializer` 最终又把它拼回字符串供 renderer 消费。  

结论：

- 这里没有“再转回 AST”，但已经发生 AST 结构逃逸。

### 未发现的循环

- 未发现 `MathFormula -> EditorState` 的正式入口，且源码明确将其标记为 unavailable。  
  证据：`MathFormulaProjection.swift:16-19`

## 4. AST 完整性判断

### 强项

- 编辑态 AST 本身是结构化的。
- cursor / selection 独立存放在 `EditorState`，不混入 `MathNode`。

### 弱项

- `MathFormula` 不是 AST 的完整结构镜像。
- 一旦进入 `rawLatex`，后续 display 层就失去字段级结构。

## 结论

- “AST 是否真正承担数学结构”答案是：`是，但只在编辑层完整成立`。
- “结构异常是否可能由 AST 本身产生”当前证据较弱。
- “结构异常是否可能由 AST 投影层导致”当前证据较强，尤其是 `MathFormulaProjection` 对多类模板的 `fallbackRawLatex`。
