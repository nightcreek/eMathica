# Phase 5K-5C — Semantic Lowering Structural AST Migration Audit

## Scope and finding

本次为只读审计。未修改源码、CAS、Renderer、Sampling 或 SetArtifact。

当前结论：`MathNode.syntax` 已经可以由 MathInput 产生，但 SemanticLowering 仍以旧的字符/运算符流为主。兼容入口 `flattenedForSemanticLowering` 将结构节点展开后，继续使用原有 lowering 逻辑。因此目前是：

```text
MathInput parser
    ↓
MathNode.syntax              (结构已保留)
    ↓
flattenedForSemanticLowering (兼容展开)
    ↓
MathNodeSemanticLowering     (旧字符扫描/运算符匹配)
    ↓
Expr / SemanticValue.set
    ↓
FormulaInputState.syncDerivedStrings
    ├─ SetDefinition 已生成：RegionSemanticAnalyzer
    └─ Expr.relation：GraphClassifier → RegionSemanticAnalyzer
```

这不是“syntax AST 已被语义层直接消费”的迁移完成状态，而是一个保持旧语义行为的过渡层。

## Files and responsibilities

### MathInput

- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorAST.swift`
  - 定义 `MathNode`、`MathNodeSyntax` 和 `flattenedForSemanticLowering`。
- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathNodeStructuralParser.swift`
  - 将字符序列构造成 bracket、binary operator、ellipsis、special symbol 节点。
- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Serialization/MathEditorSerialization.swift`
  - Parser 与 source/LaTeX/compute serializer。

### Semantic boundary

- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/MathNodeSemanticLowering.swift`
  - 当前主要语义入口。
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/FormulaInputState+Sync.swift`
  - 把 lowering 结果送入 Set/Graph/visualization 分支。
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/FormulaSemanticState.swift`
  - 保存 `SemanticValue`、`Expr` compatibility view、visualization intent 和 diagnostics。
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Suggestion/SequenceSuggestionProvider.swift`
  - 目前仍以 raw input 检测 ellipsis sequence preview。

### MathCore semantic types

- `SemanticValue.swift`: `expr`、`set`、`sequence` 三类顶层值。
- `SetDefinition.swift`: 用户集合定义，持有 `SetExpression` 与 source representation。
- `SetExpression.swift`: 集合代数表达。
- `PredicateExpression.swift`: relation/membership/and/or/not 的兼容逻辑层；当前 lowering 尚未直接构造它。
- `SetVisualizationIntent.swift`: `RegionSemanticAnalyzer` 将二维不等式或 SetDefinition 分类为 region/points/mixed。

## 1. Raw scanning and manual parsing still present

`MathNodeSemanticLowering.swift` 中仍有以下旧路径：

| 位置/组件 | 当前行为 | 结构 AST 是否直接消费 |
|---|---|---|
| `lowerNode` | `character`、`symbol`、`operatorSymbol` 分支 | 否；`.syntax` 只 fallback flatten |
| `lowerSequence` | trim、外层括号解包、调用 `tokenize` | 否 |
| `tokenize` | 字符级数字/标识符扫描、逗号识别、隐式乘法前置 token | 否 |
| `consumeCombinedOperator` | 手工拼接 `<=`、`>=`、`!=`、`==`、`~=` | 否 |
| `consumeLatexRelationOperator` | 手工匹配 `\\le`、`\\ge` 等文本 | 否 |
| `consumeCharacterParenthesizedGroup` | 通过字符深度扫描括号 | 否 |
| `consumeCharacterBracketCollection` | 通过字符深度扫描 `[`、`]` | 否 |
| `splitTopLevelCommas` | 按括号/方括号/花括号深度切分逗号 | 否 |
| `isEllipsisCollectionContent` | 拼接末项文本，判断 `...`/`…`/LaTeX dots | 否 |
| `setNodeText` | 将 character/operator/symbol 归一化为文本；`.syntax` 返回 nil | 否 |
| `topLevelSetOperator` | 通过文本和分隔符深度寻找 `∪`、`∩`、`∖`、`\\` | 否 |
| `topLevelBuilderSeparator` | 通过文本寻找 `|`、`:`、`\\mid` 等构造式分隔符 | 否 |

当前唯一的 structural compatibility 分支是：

```swift
let semanticRoot = root.flattenedForSemanticLowering
```

以及 `lowerNode`/`tokenize` 遇到 `.syntax` 时再次展开。也就是说，`setNodeText(.syntax(...)) == nil` 并不代表结构语义已经实现，只代表正常入口会先避开它。

## 2. Current behavior by input form

### `[1,2,3]`

```text
MathNode.syntax.bracketCollection
    ↓ compatibility flatten: [, 1, ,, 2, ,, 3, ]
tokenize / consumeCharacterBracketCollection
    ↓ lowerCollectionContent + splitTopLevelCommas
Expr.collection(FiniteCollection(...))
```

当前语义是有序、允许重复的 `Expr.collection`，不是 `SetDefinition`。集合元素的实际切分仍由手工逗号扫描负责。

### `[1,2,3,...]`

```text
MathNode.syntax.bracketCollection(... syntax.ellipsis)
    ↓ flatten
consumeCharacterBracketCollection
    ↓ isEllipsisCollectionContent
Expr.unknown("sequencePreview")
    ↓ SequenceSuggestionProvider.sequencePreview(rawInput)
SequenceSemanticIR.preview
```

`MathNodeSemanticLowering` 本身不会把它变成 `SemanticValue.sequence`。`SequenceSuggestionProvider` 仍重新解析 raw input 的外层括号、逗号和 ellipsis，并对前缀逐项调用 parser/lowerer。

### `A∪B`

```text
MathNode.syntax.binaryOperator("∪", A, B)
    ↓ flatten
lowerSemanticValue → lowerSetDefinition
    ↓ topLevelSetOperator / parseSetExpression
SetDefinition.operation(
    SetExpression.union([
        .reference(A), .reference(B)
    ])
)
```

这条路径不会回退到 `Expr`。`SetExpression` 仍保留 operation/reference 结构；解析前提是调用 `lowerSemanticValue`，而不是单独调用 expression-only `lower` 并期待它理解集合运算。

当前已支持的 Set operation parser：`union`、`intersection`、`difference`。`complement` 没有对应的 MathNodeSemanticLowering 分支。

### `x²+y²<1`

```text
MathNode.syntax.binaryOperator("<", lhs, rhs)
    ↓ flatten; superscript templates remain templates
MathNodeSemanticLowering.lowerSequence
    ↓ SequenceParser.parseRelation
Expr.relation(left: x²+y², relation: .less, right: 1)
    ↓ FormulaInputState.syncDerivedStrings
GraphClassifier / canonicalization
    ↓ RegionSemanticAnalyzer.analyze(Expr)
SetDefinition.setBuilder(
    boundSymbols: [x, y],
    space: .realProduct(2),
    predicate: Expr.relation(...)
)
    ↓ SetVisualizationIntent.continuousRegion
```

重要边界：不带花括号的二维不等式不是由 `MathNodeSemanticLowering.lowerSemanticValue` 直接识别为 Set；它先是 `SemanticValue.expr`，随后由 `FormulaInputState+Sync` 中的 `RegionSemanticAnalyzer` 转换为二维 region Set。等式和普通关系仍留在既有 `Expr`/Graph 路径。

## 3. Collection, sequence, Set operation, relation and predicate audit

### Collection lowering

当前主入口是 `lowerTemplate(.brackets)` 或字符兼容路径 `consumeCharacterBracketCollection`。两条路径最终都调用 `lowerCollectionContent`，使用 `splitTopLevelCommas` 生成 `Expr.collection(FiniteCollection)`。

结构迁移的主要缺口是：当前 `MathNodeSyntax.bracketCollection` 的 payload 仍是包含逗号节点的平面 `[MathNode]`，并不是明确的 element list。若直接迁移语义层，必须先定义逗号/元素边界的结构契约，避免把逗号再次当作文本扫描。

### Sequence detection

当前由两条独立路径负责：

1. `MathNodeSemanticLowering` 将带 ellipsis 的 bracket 内容降级为 `.unknown("sequencePreview")`。
2. `SequenceSuggestionProvider` 直接扫描 raw input，并创建 `SequenceSemanticIR.preview`。

因此 sequence recognition 目前是建议/预览层能力，不是完整的 lowering 结果。未来应从 syntax AST 读取 bracket content 与 ellipsis marker，但仍保留“用户确认后才创建正式序列”的产品边界。

### Set operation parsing

`lowerSetDefinition` 先判断外层 set braces 或顶层 set operator；`parseSetExpression` 通过文本深度扫描和递归解析，创建 `SetExpression.reference/union/intersection/difference`。它保留引用，不展开 SetDefinition。

迁移时应将 `MathNodeSyntax.binaryOperator` 直接映射到 operation parser，并把普通算术 binary operators 与 Set operators 分流。不要让 `SequenceParser` 解释 `∪`、`∩` 等集合代数。

### Relation handling

`tokenize` 先合并文本关系操作符，`SequenceParser.parseRelation` 再创建 `Expr.relation` 或 `Expr.chainedRelation`。支持 `=`, `!=`, `<`, `<=`, `>`, `>=`, `≈` 及其部分 LaTeX 文本形式。

`MathNode.syntax.binaryOperator` 迁移后仍应先落到兼容的 `Expr.relation`，因为 `PredicateExpression.init(compatibleExpression:)` 已明确提供 relation 兼容层，而且架构约束要求不要立即替换 `Expr.relation`。

### Predicate construction

集合构造式 `{x | predicate}` 当前由 `parseBracedSetDefinition` 完成：

1. 文本扫描 `topLevelBuilderSeparator` 找到 `|`/`:`/LaTeX separator。
2. 左侧逐段 lowering 为 `Symbol`，绑定为 variable。
3. 右侧以 `.condition` lowering 为 `Expr`。
4. `SymbolEnvironment.canonicalizeUnknownSymbols` 绑定变量。
5. 创建 `SetDefinition.setBuilder`，其 `valueExpression` 为 `SetExpression.condition`。

`PredicateExpression` 当前只是兼容逻辑层/后续 membership foundation；本路径没有直接产生 `PredicateExpression.relation`，也没有把 relation 自动改写为 membership/and/or/not。

## 4. Recommended migration order

### Step 1 — Structural semantic adapter

在 `MathNodeSemanticLowering` 内增加私有 syntax visitor/adapter，先将：

- `.syntax(.binaryOperator)`
- `.syntax(.specialSymbol)`
- `.syntax(.ellipsis)`
- `.syntax(.bracketCollection)`

转换为有类型的 lowering input，而不是调用 `flattenedForSemanticLowering`。旧字符路径保留为 legacy fallback。

### Step 2 — Collection item boundary

先明确 bracket collection 的元素边界。推荐让 structural layer 提供 element segments 或等价的 comma-separated child structure；SemanticLowering 只遍历 segments，不再调用 `consumeCharacterBracketCollection` 与 `splitTopLevelCommas` 作为主路径。

### Step 3 — Ellipsis / sequence preview

让 `SequenceSuggestionProvider` 接受结构 AST 或共享的 syntax analysis 结果。保留现有 `SequenceSemanticIR.preview` 和用户确认边界；移除对 raw input 的重复括号/逗号扫描只应在新路径验证稳定后进行。

### Step 4 — Binary operator dispatcher

建立语法运算符分类：

```text
syntax.binaryOperator
    ├─ set algebra: ∪ ∩ ∖ \
    ├─ relation: = != < <= > >= ≈
    ├─ logical/membership: reserved for PredicateExpression
    └─ arithmetic: existing Expr lowering
```

Set algebra应进入 `SetExpression`；relation 继续进入 `Expr.relation`；算术继续进入既有 `SequenceParser`/Expr lowering。

### Step 5 — Set builder structural boundary

在保持 braces template/source compatibility 的前提下，抽取 builder separator 与 bound-symbol binding 的结构接口。先迁移 `{x | ...}`，再迁移多变量、membership 和逻辑谓词。不要在这一步扩展 CAS solver。

### Step 6 — Predicate bridge

仅在 relation lowering 稳定后，将 `Expr.relation` 通过 `PredicateExpression.init(compatibleExpression:)` 暴露给 Set condition / membership consumers。保持 `Expr.relation` 作为兼容表示，不让 Geometry、Sampling 或 Renderer 复制 predicate 解释。

### Step 7 — Remove compatibility fallback last

只有当 collection、ellipsis、Set operation、relation 和 builder 的结构路径均有回归覆盖后，才逐步缩小 `flattenedForSemanticLowering` 的使用范围。它应长期保留为旧文档/旧手工构造 AST 的兼容入口，而不是立即删除。

## 5. Components that should not change

- `Expr` relation/collection semantics：当前兼容边界仍依赖它们。
- `PredicateExpression` 的兼容设计：应作为桥接层，不替换 `Expr.relation`。
- `SetExpression`、`SetDefinition` 的数学/用户对象职责：迁移只改变输入读取方式。
- `SetEvaluator`、membership evaluator、CAS solver：不应承担 AST 语法迁移。
- `FormulaInputState+Sync` 的高层分流职责：它仍负责将 Expr relation 交给 `RegionSemanticAnalyzer`，将 SetDefinition 写入 `FormulaSemanticState`。
- `RegionSemanticAnalyzer` 的“不等式 → 二维 region”策略：不要把所有 relation 在 AST lowering 阶段强制改成 Set。
- `GraphClassifier`、Plane Renderer、Sampling、SetArtifact：本审计范围之外，不能因 AST 迁移而接收语义解析职责。
- source representation / Codable：旧 MathNode cases 和旧文档必须继续读取；新结构节点只做增量兼容。

## Audit conclusion

当前系统具备可用的结构 AST 和安全的兼容展开，但 SemanticLowering 仍是 raw-text-driven。最安全的迁移路线是“结构 visitor 先行、旧文本路径保留、逐类替换”，顺序应为 collection boundaries → ellipsis preview → binary dispatch → Set builder → predicate bridge。这样可以保持 Collection 与 Set 分离，并避免把语法结构迁移误认为集合求值或渲染能力已经完成。

