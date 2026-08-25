# Inspector Formula Display Audit

## 当前链路

### 1. 对象主显示式

当前真实链路：

`ObjectInspectorPanel.objectContent`
→ `WorkspaceObjectExpressionDisplayResolver.primaryText(for:)`
→ `InspectorLine(label:value:)`
→ `ScrollView(.horizontal)`
→ `Text(value)`

代码证据：

- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Inspector/ObjectInspectorPanel.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/WorkspaceObjectRowView.swift`

结论：

- Inspector 原先直接把对象表达式降成字符串后显示。
- 没有经过 `FormulaDisplayView`。
- 没有 backend A/B。

### 2. CAS 区块

当前真实链路（改造前）：

`ObjectInspectorPanel.algebraSection`
→ `analysis.rawInput / normalizedExpression / simplifiedExpression`
→ `InspectorLine`
→ `Text`

结论：

- 这些值虽然语义上属于公式，但显示层仍是单行纯文本。
- SwiftMath / legacy backend 都没有参与。

### 3. 参数化重写

当前真实链路（改造前）：

`ObjectInspectorPanel.rewriteSection`
→ `xEquation(_:) / yEquation(_:) / parameterRange(_:)`
→ `InspectorLine`
→ `Text`

结论：

- `x(t)`、`y(t)`、参数范围由 Inspector 自己拼字符串。
- 这套格式化逻辑没有复用 ObjectPanel 的公式 resolver。

### 4. 几何属性

当前真实链路：

`GeometryInspectorPropertyPresenter.rows`
或
`SpaceGeometryInspectorPropertyPresenter.rows`
→ `GeometryInspectorPropertyRow.value`
→ `InspectorLine`
→ `Text`

结论：

- 坐标、向量、平面方程等目前仍是字符串直出。
- 本轮优先接入真正的公式主路径，不强行把所有几何数值行公式化。

## 当前数据来源

- 对象显示式：优先 `displayText`，其次 `originalLatex` / `rawInput`，并可从 `editorASTData` 或 `sourceExpression` 反推 `EditorState`。
- CAS：来自 `MathObject.expression.algebraAnalysis`。
- 参数化重写：来自 `analysis.rewriteInfo.curve`。
- 几何属性：来自 `GeometryPresentationResolver` 和格式化器。

## 当前重复逻辑

- Inspector 自己把公式值拼成字符串后交给 `Text`。
- ObjectPanel 已经有 `WorkspaceObjectFormulaSource` + resolver + backend fallback。
- Inspector 与 ObjectPanel 之间存在只读公式显示逻辑分叉。

## 本轮改造目标

- 建立 `FormulaDisplaySurface`。
- 用统一只读 resolver 同时服务 `.objectPanel` 与 `.inspector`。
- Inspector 中真正的公式项改走统一公式链路：

`ObjectInspectorPanel`
→ `InspectorFormulaSourceBuilder`
→ `WorkspaceReadOnlyFormulaText`
→ `FormulaReadOnlyDisplayResolver`
→ `FormulaDisplayView`
→ `legacy / swiftMath / plain text fallback`

## 明确暂不处理

- `editorPreview`
- `notebook`
- `export`
- cursor / placeholder / selection / hit testing
- 几何数值行的全面公式化改造
