# MathInput Expression Structure Audit

审计日期：2026-08-10  
范围：MathInput、编辑器 AST、FormulaDisplay/SwiftMath、Workspace semantic lowering。  
方式：只读静态审计；本次未修改源代码、CAS、Renderer、Sampling 或持久化实现。

## 1. 结论摘要

当前输入系统已经具备可编辑的结构化公式骨架，但 AST 仍是“通用 token/sequence + 模板”模型，而不是带有集合、逻辑、列表等专用节点的数学 AST。

- 编辑权威：`MathNode` + `EditorState`。
- 显示快照：`MathFormula`，再投影为 `FormulaDisplayDocument/Markup`。
- 语义入口：WorkspaceKit 的 `MathNodeSemanticLowering`。
- 顶层语义分类：`SemanticValue.expr / set / sequence`。
- `x²+y²<1` 首先是 `Expr.relation`；随后 WorkspaceKit 的 `RegionSemanticAnalyzer` 可将二维不等式提升为 `SemanticValue.set` 和 `SetVisualizationIntent.continuousRegion`。
- `[1,2,3]` 可被 lowering 为 `Expr.collection`，但没有专用 `ListLiteral` AST 节点。
- `A∪B` 的集合语义已在 Workspace lowering 中存在；AST 和 FormulaDisplay 仍主要把它当作字符串/原始字符保留。
- `∧ ∨ ¬` 在 `PredicateExpression` 中有语义类型，但当前 MathInput parser/lowering 没有对应的输入语法路径。

## 2. 当前架构与文件

```mermaid
flowchart TD
    U[User input / keyboard / LaTeX] --> S[MathInputSession / WorkspaceState]
    S --> E[InputController + EditorState]
    E --> A[MathNode editor AST]
    A --> P[MathFormulaProjection]
    P --> B[FormulaDisplayBridge]
    B --> D[FormulaDisplayDocument / Markup]
    D --> R1[FormulaDisplayParser + LayoutPlan]
    D --> R2[FormulaDisplaySwiftMathLowerer + SwiftMath]
    A --> L[FormulaInputState.syncDerivedStrings]
    L --> SL[MathNodeSemanticLowering]
    SL --> V[SemanticValue: expr / set / sequence]
    V --> C[RegionSemanticAnalyzer / GraphClassifier]
    C --> O[MathObject creation in WorkspaceState]
```

### MathInput core

| 文件 | 作用 |
|---|---|
| `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorAST.swift` | 定义 `MathNode`、`TemplateNode`、`EditorTemplateKind`、`FieldID`。 |
| `.../AST/MathEditorState.swift` | 编辑树、光标、选区和路径。 |
| `.../Engine/MathEditorEngine.swift` | `InputController.handle`，执行插入、删除、模板和光标操作。 |
| `.../State/MathInputSession.swift` | `input(MathInputToken)`、`latexin`、AST 编辑、source/LaTeX/display 输出、undo/redo。 |
| `.../Serialization/MathEditorSerialization.swift` | `SimpleMathParser`、`SourceSerializer`、`LatexMathRenderer`、`ComputeSerializer`。 |
| `.../Projection/MathFormulaProjection.swift` | `MathNode → MathFormula` 的单向结构快照。 |
| `.../Projection/FormulaDisplayProjection.swift`、`FormulaDisplayBridge.swift` | `MathFormula → FormulaDisplayDocument/Markup`。 |

### Workspace semantic boundary

| 文件 | 作用 |
|---|---|
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Keyboard/FormulaInputState.swift` | 同时保存 `editorState`、派生字符串和 `FormulaSemanticState`。 |
| `.../StructuredInput/FormulaInputState+Sync.swift` | 由 AST 更新 source/display/compute，并调用 semantic lowering、`RegionSemanticAnalyzer`、`GraphClassifier`。 |
| `.../StructuredInput/MathNodeSemanticLowering.swift` | AST 到 `Expr` 或 `SetDefinition` 的 lowering。 |
| `.../StructuredInput/FormulaSemanticState.swift` | 保存 `SemanticValue`、可视化意图、诊断、source map。 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SemanticValue.swift` | `.expr`、`.set`、`.sequence` 三类顶层语义值。 |
| `.../SemanticCore/PredicateExpression.swift` | relation、membership、subset、and/or/not 的语义谓词层；不是当前输入 AST。 |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift` | 输入更新、编辑会话、commit，以及 Set MathObject 创建。 |

## 3. AST 现状

`MathNode` 只有：

```swift
public indirect enum MathNode: Hashable, Codable {
    case sequence([MathNode])
    case character(String)
    case symbol(String)
    case operatorSymbol(String)
    case placeholder
    case template(TemplateNode)
}
```

模板集合包括 fraction、sqrt、scripts、parentheses、brackets、braces、functions、matrix、piecewise、parametric 等；没有独立的 list、tuple、set-builder、union、logical、ellipsis 或 named-reference 节点。

### 基础结构能力

| 结构 | 状态 | 事实依据 |
|---|---|---|
| 数字 | 支持 | parser 保留字符；lowering 的 `consumeNumber` 生成整数/小数；projection 将数字片段投影为 `.number`。 |
| 变量/符号 | 支持 | `character`/`symbol` 可降为 `Expr.symbol`；`MathFormula` 有 `.symbol`。 |
| `+ - * / ^` 等算术 | 支持（AST 通用、语义有限定） | AST 使用 `operatorSymbol(String)`；`SequenceParser` 有加减乘除幂和隐式乘法。 |
| 函数 | 支持 | parser/template 支持常见函数；lowering 有函数映射，`MathFormula` 有 `.function`。 |
| 关系 `= != < <= > >= ≈` | 支持 | `SequenceParser.matchRelationOperator` 生成 `Expr.relation`/链式关系。 |
| 括号 | 支持 | parser 可建 `.parentheses` template；字符括号也由 lowering 分组。 |

### 集合/序列相关能力

| 结构 | 状态 | 当前行为 |
|---|---|---|
| `[ ... ]` 列表/方括号 | 部分支持 | AST 没有 list 节点；字符方括号由 lowering 识别为 `Expr.collection(FiniteCollection)`，也存在 `.brackets` template。 |
| 逗号分隔表达式 | 支持 | lowering 的 `splitTopLevelCommas` 与 `SequenceParser` 生成 tuple/collection 元素。 |
| `...` / `…` | 部分支持 | AST 只保留字符；`[1,2,3,…]` 被特判为 `.unknown("sequencePreview")`，供 SequenceSuggestion 使用，不是完整无限序列 AST。 |
| named reference `A` | 部分支持 | AST 只是 symbol；仅在 Set lowering 的操作数位置转换为 `SetReference`，不是通用 reference 节点。 |
| 二元操作结构 | 部分支持 | AST 只有字符串操作符；算术由 lowering parser 解释，操作符优先级不在 AST 中。 |

### 特殊运算符

| 运算符 | AST 保存 | Semantic lowering | 结论 |
|---|---|---|---|
| `∪` | 可作为 `character`/`operatorSymbol` 字符保留 | Set path 识别 `∪` 和 `\\cup` | 支持集合语义，但不是 first-class AST operator；`SimpleMathParser.isOperator` 不把 `∪` 列为普通操作符。 |
| `∩` | 可保留 | Set path 识别 `∩` 和 `\\cap` | 同上；集合操作支持，输入 token/显示仍是字符串层。 |
| `\\` / `∖` | 可保留 | Set path 识别 `\\`、`∖`、`\\setminus`、`\\smallsetminus` | 支持部分集合语义；LaTeX command parser 本身并未把这些 command 建模为专用节点。 |
| `⊕` | 可保留 | `SequenceParser` 将其降为 `custom("concat")` 函数 | 部分支持；这是兼容性转换，不是 direct-sum 语义类型。 |
| `∧ ∨ ¬` | 可保留为字符 | 当前 `SequenceParser` 没有匹配规则；`PredicateExpression.and/or/not` 只能由程序构造 | 输入语义不支持。 |

## 4. 输入/显示示例追踪

### `[1,2,3]`

1. `SimpleMathParser.parseSource` 得到根 `sequence`；source 字符路径下 `[`、`]` 通常仍是 `character`，不是专用 list 节点。
2. `MathNodeSemanticLowering` 的字符方括号扫描和 `lowerCollectionContent` 生成 `Expr.collection(FiniteCollection([1,2,3]))`。
3. `FormulaSemanticState` 保存 `.expr`，不是 `.set`。
4. 显示路径是 `MathFormulaProjection → FormulaDisplayBridge`；若节点来自 `.brackets` template，则生成 `FormulaDisplayNode.brackets`，若来自 source 字符则以 raw/text 形式显示。
5. `FormulaDisplayDocumentSerializer` 生成 `[1,2,3]`，随后由 LayoutPlan 或 SwiftMath backend 绘制。

### `A∪B`

1. 编辑 AST 保留 `A`、`∪`、`B` 的顺序；没有 `UnionNode`。
2. `lowerSemanticValue` 先检查 top-level Set operator；`parseSetExpression` 把两侧降为 `SetExpression.reference`，再构造 `SemanticValue.set(SetDefinition.operation(...))`。
3. 因此集合语义已经存在，但不是 `Expr` fallback。
4. 显示投影只传递 `operatorSymbol` 或 raw 字符。FormulaDisplay 的 operator command 表包含 `times/div/pm/le/ge/neq/in/notin`，没有 `cup/cap/setminus`；ASCII operator 分类也没有 `∪/∩`。`SimpleMathParser.parseLatex` 的 command switch 也没有 `cup/cap/setminus`，因此 LaTeX command 形式不能视为稳定的 parser 输入契约。SwiftMath 是否接受原始 Unicode glyph 取决于 backend/font，不由 MathInput 语义层保证。

### `[1,2,3,...]`

1. AST 保留括号、逗号和 ellipsis 字符，没有 `EllipsisNode`。
2. lowering 明确返回 `.unknown("sequencePreview")`。
3. Workspace 的 SequenceSuggestion 读取这个 preview 并可创建 `SequenceSemanticIR` 候选；同步路径本身不会自动产生完整序列定义。
4. FormulaDisplay 仍可显示原始字符，但显示成功不等于序列语义已经建立。

## 5. 语义边界

| 层 | 应负责 | 当前事实 |
|---|---|---|
| MathInput / `MathEditorEngine` | token 输入、光标、模板编辑、AST 构造 | 不负责集合类型、CAS 求值或采样。 |
| AST / serializer / projection | 结构保留、source/LaTeX/compute 输出、显示快照 | 当前结构粒度仍偏通用 token。 |
| Workspace semantic lowering | 解析操作符、分组、类型/集合分类、绑定和诊断 | `MathNodeSemanticLowering` 是 Set/List/Sequence 的主要入口。 |
| `RegionSemanticAnalyzer` / `GraphClassifier` | 可视化意图和图形分类 | 二维不等式可提升为 continuous region；等式仍走 implicit curve。 |
| MathCore / CAS | `Expr`、`SetDefinition`、`SetExpression`、谓词和求值/变换 | 不应被输入语法实现细节污染。 |
| FormulaDisplay / SwiftMath | 从快照/markup 排版和渲染 | 不应猜测 Set/List/Sequence 语义。 |

## 6. 当前缺失能力

- first-class `ListLiteral`、`Tuple`、`Ellipsis`、`SetBuilder`、`SetOperation`、`LogicalExpression` AST 节点。
- 统一的操作符 token/枚举、优先级和结合性模型；目前这些信息主要存在于 lowering parser 的字符串匹配中。
- `∪ ∩ \\setminus ∧ ∨ ¬` 的完整 MathInput token 与 LaTeX command 词表。
- 通用 named-reference 节点；当前 reference 只在 Set operation lowering 中产生。
- `[1,2,3,…]` 到完整 `SequenceSemanticIR` 的直接语义通道。
- FormulaDisplay/SwiftMath 对集合操作的专用 operator mapping；当前可保留原始文本，但没有端到端的专用显示契约。
- 现有 `submitEditingObject` 只更新 `DocumentObjectPatch.expression`；编辑已有 Set 时，没有同等明确的 `setDefinition` 更新事务。

## 7. 推荐未来扩展点（不在本次实现）

1. **AST 层**：在 `MathEditorAST.swift`/`EditorTemplateKind` 设计可 Codable 迁移的结构节点或结构化 operator token；保持 `MathNode` 为编辑权威，不把 `MathFormula` 变成编辑面。
2. **解析/输入层**：扩展 `SimpleMathParser.Parser.isOperator`、`parseCommand`、`MathInputToken`/`InputController` 的 operator normalization，覆盖 set/logical commands；保留旧字符串 AST 的 decode 兼容。
3. **语义层**：扩展 `MathNodeSemanticLowering` 的 operator table、list/sequence 规则和 predicate 绑定；由 `FormulaInputState+Sync` 继续负责 orchestration，而不是把语义塞回 MathInputCore。
4. **显示层**：若产品需要稳定的集合排版，后续修改 `MathFormulaProjection`、`FormulaDisplayBridge`、`FormulaDisplayDocumentSerializer`、`FormulaDisplayParser` 和 SwiftMath lowering 的 operator map；先建立显示快照测试，再决定 glyph/LaTeX command 规范。
5. **Workspace 编辑事务**：未来 Set 编辑应由 Workspace 的编辑会话拥有文本/AST，lowering 负责验证，SetDefinition mutation/definition revision 负责对象更新，Artifact/cache 与 render layer 负责失效和刷新。
6. **测试**：新增 MathInputCore parser/projection 测试、Workspace lowering tests、FormulaDisplay parser/backend tests，以及 `[1,2,3]`、`A∪B`、`[1,2,3,…]` 的端到端结构快照测试。

## 8. 后续应保持不修改的边界

在仅扩展 MathInput 表达结构的阶段，不应直接修改：

- CAS 的 `Expr` 语义或 SetEvaluator 算法；
- Plane Renderer、Sampling、RegionSampler2D；
- SetArtifact 的数学真值模型；
- 现有 Workspace 持久化格式，除非先完成 AST Codable 迁移设计并增加兼容测试。

## 9. 审计证据与测试状态

本报告依据上述实际源文件和现有测试名称/断言完成；没有为了本审计新增测试，也没有运行构建或修改实现。现有覆盖可作为后续入口的测试包括：

- `EMathicaMathInputCoreTests/MathFormulaProjectionTests.swift`
- `EMathicaMathInputCoreTests/FormulaDisplayBridgeTests.swift`
- `EMathicaWorkspaceKitTests/CollectionSequenceSemanticBoundaryTests.swift`
- `EMathicaWorkspaceKitTests/SetVisualizationSemanticFlowTests.swift`
- `EMathicaWorkspaceKitTests/SetObjectTests.swift`

这些测试证明若干内部结构和 lowering 路径存在，但目前没有一个专门的统一测试同时验证“用户输入 → AST → SemanticValue → FormulaDisplay/SwiftMath”对全部集合/逻辑运算符的端到端一致性。
