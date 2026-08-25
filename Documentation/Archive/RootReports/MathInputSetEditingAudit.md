# MathInput Set Editing Architecture Audit

状态：只读审计，未修改 Swift 代码、CAS、Plane Renderer 或采样器。

## 结论摘要

当前系统已经具备“新建 Set”的完整语义链路，但还没有“编辑已有 Set”的闭环。

- 新建：`MathNode` → `SemanticValue.set` → `SetDefinition` → `.set MathObject`，已存在。
- 读取：Set object 保存了 `editorASTData`、源文本和 `SetDefinition`，因此具备恢复编辑状态的基础。
- 编辑入口：Plane 模块将 `.set` 声明为不可编辑；已有提交逻辑对已有对象只更新 `MathExpression`，不会更新 `MathObject.setDefinition`。
- 文档补丁：`DocumentObjectPatch` 当前没有 `setDefinition` 字段，`EMathicaDocument.apply(.updateObject)` 也不会改变集合定义。
- Artifact：Set artifact/evaluation/representation 已存在，但当前 Plane 场景构建中使用局部运行时 cache；Workspace 的 Set 编辑事务尚未接入 artifact invalidation。

因此，对已有 `S` 执行 `S = {(x,y)|x²+y²<4}`，当前最早的硬阻断点是：

```text
PlaneWorkspaceModuleProvider.canEditExpression(.set) == false
```

即使绕过该入口，现有 `submitEditingObject` 也只生成 `DocumentObjectPatch(expression:)`，不能提交新的 `SetDefinition`。

## 1. MathInput pipeline

### 1.1 生产路径

```mermaid
flowchart TD
    A[键盘 / 文本 / LaTeX 输入]
    B[WorkspaceState.dispatch 或 handleKeyboardAction]
    C[InputController + EditorState]
    D[FormulaInputState.syncDerivedStrings]
    E[MathNodeSemanticLowering.lowerSemanticValue]
    F[FormulaSemanticState]
    G[SemanticValue.expr / set / sequence]
    H[WorkspaceState.commitFormulaEditing]
    I[MathObject]

    A --> B --> C --> D --> E --> F --> G --> H --> I
```

公共 `MathInputSession` 使用同一编辑核心：

```text
MathInputSession.input / latexin
    → InputController / SimpleMathParser
    → EditorState.root: MathNode
    → sourceText / displayLatex / computeExpression
```

Workspace 生产路径不直接编辑 LaTeX 字符串。`WorkspaceState.handleKeyboardAction` 将 `KeyboardAction` 交给 `InputController`，再把结果同步回 `FormulaInputState.editorState`。

### 1.2 AST representation

- [MathEditorAST.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorAST.swift)
  - `MathNode.sequence`, `character`, `symbol`, `operatorSymbol`, `template`, `placeholder`
  - `TemplateNode` / `TemplateField`
- [MathEditorState.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorState.swift)
  - `EditorState.root`
  - `EditorCursor`、`EditorSelection`
- [MathEditorEngine.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Engine/MathEditorEngine.swift)
  - `InputController.handle`
  - 插入、删除、模板和光标操作
- [MathEditorSerialization.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Serialization/MathEditorSerialization.swift)
  - `SourceSerializer` 生成 source 文本和 cursor stops
  - `LatexMathRenderer` 生成显示 LaTeX

编辑 AST 是权威状态；`source`、`displayLatex` 和 `computeExpression` 都是派生值。

### 1.3 Semantic lowering

- [MathNodeSemanticLowering.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/MathNodeSemanticLowering.swift)
  - `lowerSemanticValue` 首先尝试 `lowerSetDefinition`。
  - 外层 `{...}` 或顶层 `∪ / ∩ / \` 进入 Set 解析。
  - `{x | condition}` / `{x,y | condition}` 生成 `SetDefinition.setBuilder`。
  - `{elements}` 生成 `SetDefinition.elements`。
  - `A ∩ B` 等操作生成 `SetDefinition.operation`，保留 `SetExpression` 结构。
  - 非 Set 输入才回退到 `lower`，产生 `Expr`。
- [FormulaInputState+Sync.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/FormulaInputState+Sync.swift)
  - 从 AST 重新生成 source、LaTeX、compute expression。
  - 若 lowering 产生 Set，写入 `.set`，并调用 `RegionSemanticAnalyzer`。
  - 普通二维不等式先得到 `Expr.relation`，再由 `RegionSemanticAnalyzer` 投影为连续区域 Set。

### 1.4 FormulaSemanticState / SemanticValue

- [FormulaSemanticState.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/FormulaSemanticState.swift)
  - 保存 `semanticValue`、`visualizationIntent`、diagnostics、sourceMap、graph classification。
  - `expression` 只是兼容视图；对 `.set` 和 `.sequence` 不投影回 `Expr`。
- [SemanticValue.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SemanticValue.swift)
  - `case expr(Expr)`
  - `case set(SetDefinition)`
  - `case sequence(SequenceSemanticIR)`

对集合来说，正确的语义载体是 `semanticValue.setDefinition`，不是 `semanticState.expression`。

## 2. MathObject creation and update

### 2.1 新建对象

[WorkspaceState.commitFormulaEditing.swift path](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift) 的 `createNew` 分支先检查：

```text
formulaInputState.semanticState.semanticValue?.setDefinition
```

命中后调用 `committedSetObject(definition:)`：

1. 用 `WorkspaceSetResolver` 绑定可解析的 Set reference object ID。
2. 生成唯一名称 `S`, `S2`, ...。
3. 保存源文本、raw input、LaTeX、compute expression。
4. 将 `EditorState` 编码到 `MathExpression.editorASTData`。
5. 创建 `MathObject(type: .set, setDefinition: persistedDefinition, ...)`。
6. 通过 `performRecordedDocumentMutation` 添加对象并支持 Workspace undo。

### 2.2 现有对象编辑机制

- [ObjectInspectorPanel.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Inspector/ObjectInspectorPanel.swift)
  - 主要是只读对象/几何/CAS/诊断展示。
  - 样式通过 `WorkspaceCommand.updateObjectStyle` 更新。
  - 当前没有 Set 定义编辑控件。
- [AlgebraObjectPanelView.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/AlgebraObjectPanelView.swift)
  - 对象行提供“编辑表达式”入口。
- [WorkspaceState.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift)
  - `beginEditingObjectExpression` 建立 `FormulaEditMode.editExisting(objectID:)`。
  - 优先从 `MathExpression.editorASTData` 恢复 `EditorState`，否则从 source/raw/LaTeX 重建 AST。
  - `submitEditingObject` 重新构造 `MathExpression`，然后只提交 `DocumentObjectPatch(expression:)`。
- [DocumentObjectPatch.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/DocumentObjectPatch.swift)
  - 支持 expression、position、geometry、style、parameter 等字段。
  - 不包含 `setDefinition`。
- [EMathicaDocument.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/EMathicaDocument.swift)
  - `apply(.updateObject)` 不会修改 `MathObject.type` 或 `MathObject.setDefinition`。

现有可编辑对象由 [PlaneWorkspaceModuleProvider.swift](/Users/night_creek/开发/eMathica-main/eMathica/CalculatorModules/Plane/PlaneWorkspaceModuleProvider.swift) 决定：

```text
可编辑：function, point, circle, parameter
不可编辑：segment, line, ray, arc, collection, sequence, set
```

因此 Object Panel 虽然有统一编辑入口，但 Set 在模块准入层被拒绝。

### 2.3 Workspace transaction

文档更新经过：

```text
WorkspaceState.dispatch
    → module command handler / direct Workspace handling
    → performRecordedDocumentMutation
    → EMathicaDocument.apply(DocumentCommand)
    → WorkspaceUndoStep(before, after)
```

这是未来 Set 定义更新应复用的事务边界。当前事务只会记录 expression patch，未有 Set-specific invalidation hook。

## 3. Set integration status

### 已存在

- `SetDefinition`：用户对象定义，包含 bound symbols、space、SetExpression 和 source representation。
- `SemanticValue.set(SetDefinition)`：语义层一等 Set 值。
- `FormulaSemanticState.semanticValue`：可保存 Set，而不是强制转成 Expr。
- `RegionSemanticAnalyzer`：把二维 inequality、有限二维点集、集合运算分类为 visualization intent。
- `MathObject.setDefinition`：持久化字段，`MathObject.type == .set`。
- `MathExpression.editorASTData`：新建 Set 时已经保存，可用于未来编辑恢复。
- Set artifact/representation：`SetArtifactCache`、`SetEvaluationEngine`、membership/spatial/sampling representations 已存在。

### 当前未完成

1. Set 未通过 `WorkspaceModuleProviding.canEditExpression`。
2. `submitEditingObject` 没有从 `SemanticValue.set` 取回新的定义。
3. `DocumentObjectPatch` 无法携带 `SetDefinition`。
4. Set definition revision 变化没有由 Workspace 文档更新自动触发 artifact invalidation。
5. Plane draft preview 的通用语义采样路径依赖 `semanticState.expression`；Set 的该兼容字段按设计为 `nil`，因此 Set 专用 draft preview 需要单独消费 `semanticValue.setDefinition`。
6. Inspector 目前只展示 Set 语义，不提供编辑入口。

## 4. Future integration point for Set editing

以 `S = {(x,y)|x²+y²<1}` 编辑为 `S = {(x,y)|x²+y²<4}`，建议职责如下：

| 阶段 | 责任层 | 说明 |
|---|---|---|
| 文本编辑 | MathInput AST / `FormulaEditSession` | 继续编辑 `EditorState.root`，不直接改 SetDefinition 或 LaTeX 字符串 |
| AST regeneration | `MathNodeSemanticLowering` | 每次同步重新 lower；保持 source map 和诊断 |
| Semantic validation | `FormulaInputState+Sync` + `RegionSemanticAnalyzer` | 生成新的 `SemanticValue.set`，校验空间、绑定变量和 Set 可视化类别 |
| Document commit | `WorkspaceState` | 在 edit-existing 分支提交 expression + SetDefinition 的同一事务；保留 object UUID/name/style |
| Persistence | `DocumentObjectPatch` + `EMathicaDocument.apply` | 增加可兼容的 SetDefinition patch/update 语义 |
| Artifact invalidation | Workspace/runtime Set artifact service | 依据 object ID + definition fingerprint/revision 标记旧 artifact 失效，不把 artifact 保存进文档 |
| Artifact regeneration | `SetEvaluationEngine` / representation pipeline | 按新的 SetDefinition 和 consumer context 重新生成 |
| Render update | 现有 Plane scene construction | 文档变更后重新构建 Set render layers；不让 Renderer 解析 AST |

推荐数据流：

```mermaid
flowchart TD
    A[选中 Set S]
    B[恢复 editorASTData]
    C[编辑 MathNode AST]
    D[FormulaInputState.syncDerivedStrings]
    E[SemanticValue.set 新 SetDefinition]
    F[WorkspaceState Set-specific commit]
    G[DocumentObjectPatch: expression + setDefinition]
    H[Set artifact invalidation]
    I[SetEvaluationEngine / representations]
    J[Plane Set render layers]

    A --> B --> C --> D --> E --> F --> G --> H --> I --> J
```

## 5. Recommended future implementation path

1. **准入**：允许 Plane provider 对 `.set` 开启表达式编辑；为不支持的 Set 形式保留诊断。
2. **恢复**：继续优先读取 `editorASTData`，并对旧文档使用 source/raw/LaTeX fallback。
3. **提交模型**：新增 SetDefinition-aware document patch 或专用 document command，保证 expression 与 definition 原子更新。
4. **语义提交**：复用现有 `lowerSemanticValue` / `FormulaSemanticState`，禁止从显示文本反向猜 SetExpression。
5. **失效**：在同一 Workspace mutation 后比较旧/新 definition fingerprint，调用 Set artifact invalidation；依赖 Set 的 geometry/sampling artifact 只标记失效。
6. **预览**：单独增加 Set draft preview consumer，读取 `semanticValue.setDefinition`，不把 Set 强行投影成 `Expr` 或 `GraphIntent`。
7. **测试**：覆盖 AST 恢复、`x²+y²<1 → x²+y²<4`、失败语义不写文档、undo/redo、旧文档 fallback、artifact invalidation 和 Plane layer refresh。

## 6. Audit boundary

本审计未修改：

- `MathInput` AST 或编辑器实现
- `MathNodeSemanticLowering`
- `SetDefinition` / `SetExpression` 语义
- CAS
- Plane Renderer
- RegionSampler2D / Sampling pipeline

