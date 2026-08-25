# Collection Semantic Architecture Audit

Phase 5K-6A, read-only audit

审计日期：2026-08-11

本报告只记录当前代码事实与后续设计建议。本阶段没有修改源码、测试、CAS、Renderer、Sampling 或 SetArtifact 实现。

## 1. 当前架构总览

```mermaid
flowchart TD
    A[User input] --> B[MathNode AST]
    B --> C[MathNode.syntax structural parser]
    C --> D[MathNodeSemanticLowering]
    D --> E{semantic result}
    E -->|ordinary expression| F[Expr]
    E -->|finite list literal| F1[Expr.collection / FiniteCollection]
    E -->|set builder or set operation| G[SemanticValue.set / SetDefinition]
    E -->|ellipsis preview| F2[Expr.unknown sequencePreview]
    F2 --> H[SequenceSuggestionProvider]
    H --> I[SequenceSemanticIR preview]
    I --> J[SequenceDefinition after user confirmation]
    G --> K[SetExpression]
    K --> L[SetEvaluator / SetExpressionEvaluator]
    L --> M[SetArtifact]
    M --> N[semantic / membership / spatial / sampling representations]
    N --> O[SampleSet2D / point adapter / Plane consumers]
```

核心事实：目前不存在一个统一的 `Collection` 顶层语义模型。有限列表直接停留在 `Expr.collection`；数列通过 suggestion 流程间接进入 `SequenceSemanticIR` / `SequenceDefinition`；集合进入 `SetDefinition` / `SetExpression`；采样结果属于运行时表示，不是数学集合真值。

## 2. 现有语义模型与职责

| 模型 | 当前拥有者 | 当前职责 | 语义性质 |
|---|---|---|---|
| `FiniteCollection` | `EMathicaMathCore/SemanticCore/Expr.swift` | 保存有序 `[Expr]`，允许重复，支持空集合、嵌套集合 | list/ordered collection |
| `Expr.collection` | `Expr` 与 CAS evaluator | 在普通表达式树中传递列表值；支持 length、sum、product、逐元素加乘、concat 等 | 表达式级值 |
| `CollectionGenerator` | Workspace suggestion | 对表达式按整数范围替换变量，生成 `FiniteCollection` | 构造工具，不是持久对象定义 |
| `MathObjectType.collection` | `MathObject` | 用通用 `MathExpression` 保存 collection 对象显示文本 | 没有专用 `CollectionDefinition` |
| `SequenceSemanticIR` | MathCore | 保存 preview(prefix, ellipsis) 或 formula(variable, expression)，带 candidate/confirmed 状态 | 输入语义 IR |
| `SequenceDefinition` | MathCore / Workspace | 保存命名数列的 name、indexSymbol、formula、domain | 用户对象定义；没有 evaluator |
| `SetDefinition` | MathCore | 保存 boundSymbols、SetSpace、SetExpression、sourceRepresentation | 用户集合对象定义 |
| `SetExpression` | SetCore | finite、interval、condition、region、union/intersection/difference 等集合代数 | 内部数学集合表达 |
| `SetArtifact` | WorkspaceKit | 按 set/revision/context 缓存运行结果及 representations | 运行时容器，不是数学语义 |
| `SampleSet2D` | SamplingCore | segments、regions、classification、sampling provenance | 采样输出；不是 collection truth |
| `PointSamplingRepresentation` | WorkspaceKit | 将二维有限点集复用为 one-point `SampleSegment2D` | 消费者适配器 |

### 2.1 `Expr.collection` 的具体语义

`FiniteCollection` 明确是“有序、允许重复”的列表语义。CAS 对其做值传播和逐元素运算；`FiniteSet` 则在 SetCore 内去重，并对相等性保留 `unknown`。因此二者不能共用“集合”含义：

```text
Expr.collection([1, 1, 2])  ≠  SetExpression.finite([1, 1, 2]) 的数学语义
```

后者会通过 `FiniteSet` 去除已证明的重复项，且不承诺符号等价证明。

### 2.2 Sequence 的实际边界

`SemanticValue` 已声明 `.sequence(SequenceSemanticIR)`，但当前 `MathNodeSemanticLowering.lowerSemanticValue` 并不产生该 case：

- `[1,2,3,...]` lowering 为 `Expr.unknown("sequencePreview")`；
- `SequenceSuggestionProvider` 再读取 raw input，解析 preview，生成 `SequenceSemanticIR`；
- 用户确认后，`WorkspaceState.insertSequenceDefinition` 才创建 `.sequence` `MathObject`；
- 展开数列后，结果又回到 `FiniteCollection` / `.collection` MathObject。

因此 Sequence 当前是“输入 suggestion + 独立对象定义”，而不是与 List、Set 对称的 lowering 结果。

### 2.3 Set 的具体边界

`SetDefinition.valueExpression` 使用 `SetExpression`，但条件节点仍然保存 `Expr`：

```swift
SetExpression.condition(domain: SetDomain, predicate: Expr)
```

`PredicateExpression` 已存在并支持 relation、membership、subset、and、or、not，但它目前主要由 membership/evaluation 层消费；它不是 `SetDefinition` 的持久 predicate 字段。因此 predicate 语义存在两套表示：兼容的 `Expr.relation` 和独立的 `PredicateExpression`。

### 2.4 Sampled collection 的具体边界

没有独立的 `SampledCollection` 数学模型。当前运行时路径是：

- 连续区域：`SetArtifact` → `SetSamplingRepresentation` / `RegionAdaptiveSamplingRepresentation` → `SampleSet2D.regions`；
- 离散二维点：`SetPointSamplingAdapter` → `SampleSet2D.segments`，每个点使用一个单点 segment；
- `SampleSet2D` 保存 source/artifact/revision provenance，但不保存完整 `SetDefinition`。

这保持了“采样结果不是集合真值”的边界，但也意味着 sampled collection 不能直接作为当前 `SemanticValue` 的统一 case。

### 2.5 关键文件与测试

语义模型与 lowering：

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/Expr.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SemanticValue.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SequenceSemanticIR.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SequenceDefinition.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SetDefinition.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SetSpace.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/PredicateExpression.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/SetCore/SetExpression.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/MathNodeSemanticLowering.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/FormulaInputState+Sync.swift`
- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorAST.swift`
- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathNodeStructuralParser.swift`

对象、Artifact 与采样表示：

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/MathObject.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/MathObjectType.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetArtifact.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetArtifactRepresentation.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetPointSamplingRepresentation.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SamplingCore/Sampling2D/SampleSet2D.swift`

代表性测试：

- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/CollectionFoundationTests.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Tests/EMathicaWorkspaceKitTests/CollectionObjectTests.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Tests/EMathicaWorkspaceKitTests/CollectionSequenceSemanticBoundaryTests.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Tests/EMathicaWorkspaceKitTests/SequenceObjectTests.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Tests/EMathicaWorkspaceKitTests/SequenceSemanticIRTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SetEvaluationTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SetVisualizationIntentTests.swift`

## 3. 当前 MathNode.syntax lowering 路径

### `[1,2,3]`

```text
MathInput source
  ↓
MathNodeStructuralParser
  ↓
sequence([syntax(bracketCollection(...))])
  ↓
MathNodeSemanticLowering.lowerNode
  ↓
lowerStructuralBracketCollection
  ↓
Expr.collection(FiniteCollection([1,2,3]))
```

不会创建 `ListDefinition`，也不会产生 `SemanticValue` 的独立 list case。

### `[1,2,3,...]`

```text
syntax(bracketCollection(... syntax(ellipsis("..."))))
  ↓
lowerStructuralBracketCollection
  ↓
Expr.unknown("sequencePreview")
  ↓
SequenceSuggestionProvider.sequencePreview(rawInput)
  ↓
SequenceSemanticIR.preview(prefix: [1,2,3], hasEllipsis: true)
```

Ellipsis 的语义目前由 suggestion provider 重新读取文本，而不是由 lowering 直接返回 `SemanticValue.sequence`。

### `[f(x)]`

```text
syntax(bracketCollection([f(x)]))
  ↓
lowerStructuralBracketCollection
  ↓
lowerSequence(f(x))
  ↓
Expr.collection(FiniteCollection([Expr.function(...)]))
```

这是有限列表值；`f(x)` 保持为列表元素表达式，不会被解释为数列或集合 builder。

### `A∪B`

```text
syntax(binaryOperator("∪", lhs: A, rhs: B))
  ↓
lowerSemanticValue
  ↓
lowerSetDefinition
  ↓
parseSetExpression(structural operator path)
  ↓
SetExpression.union([
    .reference(A), .reference(B)
])
  ↓
SemanticValue.set(SetDefinition.operation(...))
```

普通 `lower()` 的 expression-only 路径不会把 `∪` 塞进 `Expr`；它报告“集合运算必须通过 SemanticValue lowering”。

### `x²+y²<1`

```text
syntax(binaryOperator("<", lhs: x²+y², rhs: 1))
  ↓
MathNodeSemanticLowering.lower
  ↓
Expr.relation(left: x²+y², relation: .less, right: 1)
  ↓
FormulaInputState.syncDerivedStrings
  ↓
RegionSemanticAnalyzer
  ↓
SetDefinition(setBuilder, SetSpace.realProduct(2))
  ↓
SemanticValue.set + SetVisualizationIntent.continuousRegion
```

这里的二维区域 Set 转换发生在 lowering 之后的 `FormulaInputState+Sync` / `RegionSemanticAnalyzer` 桥接，而不是 relation lowering 本身直接生成 Set。

## 4. 重复与缺失抽象

### 已存在的重复边界

1. **有限有序值与数学有限集合有两套容器**：`FiniteCollection` 与 `SetExpression.finite` / `FiniteSet`。
2. **Sequence preview 有两套状态来源**：`Expr.unknown("sequencePreview")` 与 `SequenceSemanticIR.preview`。
3. **关系谓词有兼容表示与专用表示**：`Expr.relation`、`SetExpression.condition(predicate: Expr)`、`PredicateExpression.relation`。
4. **二维点有数学表达与采样表达两套生命周期**：`SetDefinition.finite` 与 `PointSamplingRepresentation` / `SampleSet2D`。
5. **用户对象载荷不对称**：`MathObject` 有 `sequenceDefinition`、`setDefinition`，但 collection 只有通用 `expression` 字段。

### 当前缺失

- 没有统一的 `ListDefinition` 或 list semantic IR；
- 没有统一描述元素顺序、唯一性、惰性、采样 provenance 的 collection contract；
- 没有把 List / Sequence / Set / Sampled view 统一放在一个显式的 semantic boundary；
- 没有由 `MathNode.syntax` 直接产生 SequenceSemanticIR 的正式路径；
- `PredicateExpression` 尚未成为 SetDefinition predicate 的唯一持久表示；
- 没有通用 collection operation dispatch，`⊕` 当前降级为 `Expr.function(.custom("concat"))`；
- 没有 sampled collection 的通用 point/region/sequence 输出协议。

## 5. 架构选项分析

### Option A — Collection 作为顶层语义类别

示意：

```swift
SemanticValue.collection(CollectionValue)
```

优点：统一入口、消费者容易声明“需要 collection”。

风险：如果 `CollectionValue` 只保留一个共同接口，容易把 list 的重复/顺序、sequence 的惰性、set 的无序唯一性、sampled view 的近似状态混在一起；还可能诱导把 `SampleSet2D` 当成数学真值。

结论：可作为外层路由，但不应成为单一内部语义模型。

### Option B — Collection 继续作为 `Expr` 子类

示意：

```swift
Expr.collection(...)
Expr.sequence(...)
Expr.set(...)
```

优点：对现有 CAS 改动小。

风险：Set 已明确不应塞入 `Expr`；SequenceDefinition 不是 Expr；Artifact/Sampling 也不是表达式。继续扩大 `Expr` 会重新耦合 CAS、Workspace object lifecycle 与 runtime representations。

结论：不推荐。

### Option C — List / Sequence / Set 独立模型，保留共享协议或元数据

示意：

```text
CollectionSemanticValue
├── list(FiniteCollection / future ListDefinition)
├── sequence(SequenceSemanticIR / SequenceDefinition)
└── set(SetDefinition)

runtime-only:
└── sampled(SampledCollectionRepresentation)
```

优点：各自保留数学不变量，能明确区分用户对象、内部表达和运行时表示；与当前 Set 架构最兼容。

风险：需要增加类型路由与适配器，旧的 `Expr.collection` 调用点需要渐进迁移；消费者必须声明自己需要 semantic value 还是 sampled view。

### 推荐

推荐 **Option C + 薄的顶层路由**：

1. List、Sequence、Set 保持独立模型；
2. 未来可在 `SemanticValue` 增加一个统一的 collection envelope，但 envelope 只做分类与路由，不承载共同数学语义；
3. `SampledCollectionRepresentation` 只属于 Artifact/consumer layer，不进入用户文档语义，也不替代 SetExpression；
4. 共享的只是最小 metadata/protocol，例如 element space、cardinality knowledge、ordering policy、uniqueness policy、evaluation status、provenance，不共享具体 storage；
5. `Expr.collection` 继续作为兼容的 list value，待 `ListDefinition` 出现后再逐步区分“匿名表达式列表”和“命名列表对象”。

## 6. Operator ownership

| 运算符 | 当前解释 | 推荐所有者 | 备注 |
|---|---|---|---|
| `+` | `Expr.add`；CAS 对 collection 支持逐元素加法/广播 | Expr/CAS arithmetic layer | 不应由 Collection facade 重新定义；若未来有 list concatenate，应使用显式 collection operation |
| `∪` | Structural AST → SetExpression.union | SetCore / SetEvaluator | 只对 SetExpression 解释；不要解释成 `Expr.collection` 合并 |
| `∩` | Structural AST → SetExpression.intersection | SetCore / SetEvaluator | 需要 domain-compatible evaluation；保持 conditional/unsupported |
| `\` / `∖` | Structural AST → SetExpression.difference | SetCore / SetEvaluator | 不应由 renderer 或 sampler 解释 |
| `⊕` | Structural AST 支持；当前 lowering → `Expr.function(.custom("concat"))`，CAS 有 concat 处理 | 未来 Collection/List operation layer；当前保留 CAS compatibility | 需要明确是 list concatenation、direct sum 还是其他代数运算，不能仅凭符号统一 |
| `∧` / `∨` / `¬` | MathNode structural parser 保留；PredicateExpression / RegionPredicate / SetEvaluator 已有逻辑模型，但当前 MathNode lowering 未形成完整 PredicateExpression path | PredicateExpression / condition layer | 不应进入 Expr.collection 或 SetExpression union/intersection；需区分逻辑与集合运算 |

## 7. 推荐迁移顺序

### Phase 1 — 记录当前语义边界

- 固化 `Expr.collection` 的 list contract：有序、允许重复、表达式值；
- 固化 Set contract：无序、唯一、SetExpression authoritative；
- 固化 Sequence contract：preview/formula IR 与已确认 SequenceDefinition 分离；
- 明确 SampleSet2D 只表示采样输出。

### Phase 2 — 建立统一路由，不改变现有语义

- 引入轻量 `CollectionSemanticValue` / capability protocol；
- 让现有 `SemanticValue.expr(.collection)`、`.sequence`、`.set` 能被统一查询，但不把它们合并成一个存储；
- 为 `sampled` 建立 runtime-only capability，不进入 document Codable model。

### Phase 3 — 直接结构化 lowering

- 让 `[... ]` 的 structural AST 直接产出 list semantic value；
- 让 ellipsis structural AST 直接产出 `SemanticValue.sequence(.preview)`，保留 `Expr.unknown` 兼容视图；
- 保持 `A∪B` 继续走 SetDefinition；
- 保持 `x²+y²<1` 的 relation compatibility，再由 RegionSemanticAnalyzer 生成二维 Set。

### Phase 4 — 抽离 predicate contract

- 评估把 `SetDefinition` 的 predicate 从裸 `Expr` 逐步桥接到 `PredicateExpression`；
- 保留 `Expr.relation` 兼容投影；
- 不让 boolean logic、membership、set operation 继续依赖字符串或 custom function。

### Phase 5 — 消费者适配

- CAS 只消费 semantic representation；
- Geometry/Sampling/Plane 只消费 SetArtifact representations；
- Collection/List consumers 不直接读取 SampleSet2D；
- 所有 sampled output 保留 source artifact/revision/provenance。

## 8. 迁移风险

1. **`Expr.collection` 调用点很多**：CASEvaluator、normalizer、differentiator、serializer、symbol environment 等均有显式 switch；直接替换会产生大范围 CAS 回归。
2. **Sequence 当前依赖 raw input**：直接改为 semantic IR 可能改变 suggestion 时序、placeholder 行为和旧文档兼容。
3. **Set 与 collection 命名混淆**：`FiniteCollection` 与 `FiniteSet` 的重复/顺序不变量不能互换。
4. **SampleSet2D 不是真值**：把 sampled representation 放进统一 semantic model 会导致 renderer/sampler 结果被误当作数学集合。
5. **Predicate 双轨**：从 `Expr.relation` 迁移到 `PredicateExpression` 需要兼容 serialization、GraphClassifier 与 SetEvaluator，不能一次性替换。
6. **运算符重载冲突**：`+`、`⊕`、`∪` 可能在 list、set、logic、代数语义中重名，必须先进行 operand-category dispatch。
7. **MathObject payload 不对称**：新增 ListDefinition 会影响 Codable、旧文档读取、Inspector 与 commit path。

## 9. 结论

当前系统已经有四个可复用层次，但还没有统一 Collection 语义架构：

```text
List value       = Expr.collection / FiniteCollection
Sequence object  = SequenceSemanticIR → SequenceDefinition
Set object       = SetDefinition → SetExpression → SetArtifact
Sampled view     = SetArtifact representation → SampleSet2D
```

推荐保持三种数学对象独立，并只增加一个薄的 collection semantic routing layer。最重要的边界是：

- 不把 SetExpression 塞入 Expr；
- 不把 Sequence 当成有限 collection；
- 不把 SampleSet2D 当成集合真值；
- 不让 Renderer/Sampling/CAS 共同拥有 Collection 语义解释权；
- 先完成 structural AST → typed semantic routing，再考虑统一对象编辑与持久化。
