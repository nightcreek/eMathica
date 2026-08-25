# Collection Operation Semantic Dispatch Audit

Phase 5K-6C，只读审计

审计日期：2026-08-11

本报告只记录当前代码事实与后续建议。本阶段未修改 MathInput AST、CAS、SetEvaluator、Plane Renderer、Sampling 或 Artifact 系统。

## 1. 当前二元运算链路

```mermaid
flowchart TD
    A[User source / LaTeX] --> B[SimpleMathParser]
    B --> C[MathNode character/operator stream]
    C --> D[MathNodeStructuralParser]
    D --> E[MathNode.syntax.binaryOperator]
    E --> F[MathNodeSemanticLowering.lowerSemanticValue]
    F --> G{operator / operand path}
    G -->|arithmetic| H[Expr.add / multiply / divide / power]
    G -->|relation| I[Expr.relation]
    G -->|set operation| J[SetDefinition.operation]
    J --> K[SetExpression union/intersection/difference]
    G -->|⊕| L[Expr.function(custom("concat"))]
    H --> M[CAS / Expr evaluation]
    I --> N[ConditionEvaluator / GraphClassifier / RegionSemanticAnalyzer]
    K --> O[SetEvaluator / SetExpressionEvaluator]
    L --> P[CASEvaluation collection functions]
```

### 1.1 结构 AST 所有权

`MathNodeStructuralParser` 只负责结构，不决定数学类型：

- `MathNodeSyntax.binaryOperator(operatorSymbol:lhs:rhs:)`
- `MathNodeSyntax.specialSymbol`
- `MathNodeSyntax.bracketCollection`

实现位置：

- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorAST.swift`
- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathNodeStructuralParser.swift`
- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Serialization/MathEditorSerialization.swift`

### 1.2 语义分派所有权

当前主要分派发生在：

`SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/MathNodeSemanticLowering.swift`

有两条并存路径：

1. 新结构路径：`lowerSemanticValue` → `lowerSetDefinition` / `lowerStructuralSequence` / `lower`。
2. 兼容路径：结构节点被展开为旧字符与 `operatorSymbol` 流，再由 `lowerSequence`、`SequenceParser` 和文本扫描函数处理。

因此，当前“运算符归属”已经部分结构化，但还不是独立的 typed operation resolver。

## 2. 运算符所有权表

| 运算符 | 当前 AST | 当前语义输出 | 当前所有者 | CAS/执行层重叠 |
|---|---|---|---|---|
| `+` | `syntax.binaryOperator("+")`；兼容路径为 `operatorSymbol("+")` | `Expr.add([lhs,rhs])` | `lowerStructuralBinaryOperator` / `SequenceParser.parseAdditive` | `CASEvaluation.evaluateAdd`，支持数值和有限集合逐元素加法 |
| `-` | `syntax.binaryOperator("-")` 或旧 operator stream | `Expr.add([lhs, Expr.negate(rhs)])` | `MathNodeSemanticLowering` | `CASEvaluation.evaluateAdd` 的负项路径 |
| `*` | `syntax.binaryOperator("*")` | `Expr.multiply([lhs,rhs])` | `MathNodeSemanticLowering` | `CASEvaluation.evaluateMultiply`；`ExprEvaluator` 仅处理数值 |
| `/` | `syntax.binaryOperator("/")` | `Expr.divide(numerator:denominator:)` | `MathNodeSemanticLowering` | `CASEvaluation` / `ExprEvaluator` 数值除法 |
| `^` | 通常由 parser 生成 superscript template；手工结构节点可为 `binaryOperator("^")` | `Expr.power` | template lowering 或 `lowerStructuralBinaryOperator` | CAS 幂求值与规范化 |
| `=` | `syntax.binaryOperator("=")` | `Expr.relation(.equal)`；不是 `Expr.equation` | `relationOperator` + `lowerStructuralBinaryOperator` | `ConditionEvaluator`；等式仍可进入 Graph 的 implicit 路径 |
| `<` / `>` | `syntax.binaryOperator` | `Expr.relation(.less/.greater)` | `relationOperator` | `ConditionEvaluator`、`GraphClassifier` |
| `≤` / `≥` | normalized special/operator syntax | `Expr.relation(.lessOrEqual/.greaterOrEqual)` | `relationOperator` | `ConditionEvaluator`、区域 predicate 评估 |
| `∪` | `syntax.binaryOperator("∪")` | `SemanticValue.set(SetDefinition.operation(.union(...)))` | `lowerSetDefinition` → `parseSetExpression` | `SetExpressionEvaluator` / `SetNormalizer` |
| `∩` | `syntax.binaryOperator("∩")` | `SemanticValue.set(... .intersection(...))` | `lowerSetDefinition` → `parseSetExpression` | `SetExpressionEvaluator` / `SetNormalizer` |
| `\` / `∖` | source `operatorSymbol("\\")` 或 LaTeX special symbol `∖` | `SetExpression.difference(lhs,rhs)` | `setOperator` / `parseSetExpression` | `SetExpressionEvaluator.evaluateDifference`；normalizer 可改写为 intersection/complement |
| `⊕` | `syntax.binaryOperator("⊕")` 或旧 `operatorSymbol` | `Expr.function(.custom("concat"), arguments: [lhs,rhs])` | `lowerStructuralBinaryOperator` / `SequenceParser` | `CASEvaluation.evaluateConcat`，仅对两个有限 collection 精确执行 |

`MathNodeSemanticLowering.lowerStructuralBinaryOperator` 对 `∪`、`∩`、差集不会生成 `Expr`，而是报告“集合运算必须通过 SemanticValue lowering”。这避免了把集合代数伪装成普通表达式。

`Expr.relation`、`PredicateExpression.relation`、`RegionPredicate.relation` 是兼容的不同层表示；当前 lowering 仍首先产生 `Expr.relation`，之后才由区域/成员语义层适配。

## 3. 当前操作数类型信息

当前 lowering 能知道的只是“结果形状”，不是完整静态类型：

- `Expr.collection` 可以识别为 list-like expression；
- `SemanticValue.sequence` 与 `SemanticValue.set` 是独立顶层类型；
- 普通符号 `A`、`B` 仍先是 `Expr.symbol`，不会因为名字看起来像集合而自动变成 Set reference；
- `A∪B` 进入 Set parser 后，操作数才按集合名称/集合构造式解析为 `SetExpression.reference`；
- `A+B` 不进入 Set parser，仍是普通 `Expr.add`；
- `CollectionSemanticRouter` 负责顶层类别路由，不负责二元运算的 operand-type dispatch。

所以当前操作符解释主要依赖“语法符号优先级 + 特定入口”，而不是一个统一的 `(operator, lhs semantic type, rhs semantic type)` 决策表。

## 4. 歧义案例

### 4.1 `+`

#### `f(x)+g(x)`

结果是普通 `Expr.add`，之后由 CAS 按数值/符号表达式处理。这是当前最稳定的含义。

#### `[1,2,3] + [4,5]`

结果仍是 `Expr.add`，不是列表拼接。`CASEvaluation.evaluateAdd` 将有限集合按元素执行加法；长度不匹配会产生 collection length mismatch 诊断，而不是自动拼接。

#### `A + B`

结果是 `Expr.add([symbol(A), symbol(B)])`。不会自动解释为集合 union，也不会进入 `SetExpression`。这避免了污染普通变量 lookup，但也意味着集合对象使用 `+` 没有专门语义。

建议未来根据操作数语义类型分派：

```text
Expr scalar/vector/matrix + Expr → existing arithmetic
ordered collection + ordered collection → explicit existing element-wise policy
Set + Set → 不默认等同 union；需要明确运算符或显式策略
Sequence + ... → unsupported / future sequence policy
```

不能仅凭符号名或 `Expr.collection` 的存在推断 Set 语义。

### 4.2 `∪`、`∩`、差集

这三个运算已经由 `SetExpression` 拥有：

```text
MathNode.syntax.binaryOperator
    ↓
lowerSetDefinition / parseSetExpression
    ↓
SetExpression.reference / union / intersection / difference
    ↓
SetEvaluator
    ↓
SetExpressionEvaluator / SetNormalizer
```

CAS 中没有另一套“集合 union/intersection”普通 Expr 运算。已有空间布尔实现位于 Workspace representation 层，是运行时优化，不替代 SetCore 数学语义。

相关实现：

- `EMathicaWorkspaceKit/StructuredInput/MathNodeSemanticLowering.swift`
- `EMathicaMathCore/CASCore/SetCore/SetExpression.swift`
- `EMathicaMathCore/CASCore/SetCore/SetEvaluator.swift`
- `EMathicaMathCore/CASCore/SetCore/SetExpressionEvaluator.swift`
- `EMathicaMathCore/CASCore/SetCore/SetNormalizer.swift`

### 4.3 `⊕`

当前不是 Set operation，也不是独立 AST semantic type。它被解释为：

```text
⊕ → Expr.function(.custom("concat"), arguments: [lhs, rhs])
```

随后由 `CASEvaluation.evaluateConcat` 对两个 `Expr.collection` 做有限列表拼接。操作数不是有限 collection 时，结果保持未求值，而不是自动转为 union、direct sum 或其他线性代数运算。

因此当前 `A ⊕ B` 是 custom concat 的表达式候选，不是集合直和的实现。

### 4.4 逻辑符号

`MathNodeStructuralParser` 的 special-symbol 表包含 `∧`、`∨`、`¬`，但当前结构二元 lowering 没有把它们构造成 `PredicateExpression.and/or/not`。在普通 expression lowering 路径中，这类符号会落入 unsupported expression 分支。逻辑谓词类型已经存在，但 operation dispatch 尚未接通。

## 5. 现有测试覆盖

结构与 lowering 测试已覆盖：

- `MathInputStructuralASTTests.testSetOperatorPreservesBinaryStructureWithoutClassification`
- `StructuralASTLoweringTests.structuredSetOperationMatchesLegacySetLowering`
- `StructuralASTLoweringTests.structuredRelationMatchesLegacyRelationLowering`
- `SetAlgebraTests`
- `SetOperationVisualizationTests`

这些测试证明结构保留、SetExpression 构造和 SetCore 求值路径存在；但目前缺少一组统一的 operand-type dispatch 测试，尤其是：

- `[1,2] + [3,4]` 与 `[1,2] ⊕ [3,4]` 的明确差异；
- `A+B` 不应隐式变成 union；
- `A⊕B` 的 custom concat/unsupported 边界；
- `∧`、`∨`、`¬` 到 PredicateExpression 的未来入口；
- 同一 operator 在 Expr、list、sequence、set 四种 operand 类型下的诊断一致性。

## 6. 推荐的未来分派架构

推荐 **Option B：`OperationSemanticResolver`**，而不是继续扩大 `MathNodeSemanticLowering`，也不把所有操作塞进 `CollectionOperationRouter`。

建议边界：

```text
MathNode.syntax.binaryOperator
    ↓
MathNodeSemanticLowering
    ↓ 仅生成结构化 SemanticOperation / typed operands
OperationSemanticResolver
    ├─ arithmetic → Expr operation
    ├─ relation → Expr.relation / Predicate adapter
    ├─ set boolean → SetExpression
    ├─ list concat/element-wise → existing Expr/CAS contract
    └─ sequence operation → explicit unsupported/future IR
    ↓
SemanticValue / Expr / SetDefinition
```

理由：

1. `CollectionSemanticRouter` 目前是“顶层类别路由”，不应同时承担每个二元运算的规则矩阵。
2. `SetEvaluator` 应继续只负责 SetDefinition/SetExpression 求值，不访问 MathInput AST。
3. CAS 仍拥有数值和有限列表执行；resolver 只决定语义目标，不复制求值逻辑。
4. 该层可以显式处理 `+` 的 operand-type ambiguity，并为未支持组合返回诊断，而不是静默降级。

推荐的内部输入至少包含：

```text
SemanticOperation {
    operator
    lhs: SemanticOperand
    rhs: SemanticOperand?
    source / sourceMap
}
```

`SemanticOperand` 可以是现有的 `Expr`、`SetDefinition`、`SequenceSemanticIR` 等视图，但不创建统一 Collection object。

## 7. 推荐迁移顺序

1. 保持 `MathNodeSyntax` 与旧 serialization 不变。
2. 把结构化 binary operator 先转换成内部 operation request，保留现有 `Expr` / `SetExpression` 输出。
3. 将 `∪`、`∩`、差集规则从 lowering 的专用分支迁移为 resolver policy；`SetEvaluator` 不动。
4. 为 `+` 增加显式 operand-type matrix，先锁定现有 list element-wise 行为与 `A+B` 普通 Expr 行为。
5. 将 `⊕` 明确命名为 collection concat policy，避免未来被误认为 Set direct sum。
6. 最后再接通 PredicateExpression 的逻辑操作；不要在本迁移中改 CAS 或 Renderer。

## 8. 迁移风险

- `=` 当前输出 `Expr.relation(.equal)`，改成 `Expr.equation` 会影响 Graph/Condition 兼容路径。
- `+` 的 list element-wise CAS 行为已经存在，新的 resolver 不能误改为 concat。
- `A+B` 若按 Workspace 名称自动解析为 Set，会污染普通 symbol lookup 并破坏 unresolved-symbol 诊断。
- 结构路径与旧字符 fallback 并存时，必须保证优先级、结合性和差集左结合行为一致。
- `SetNormalizer` 会把 difference 规范化为 intersection/complement；source representation 与用户可读 operation 结构必须继续保留。
- `⊕` 的 custom function 名称是现有兼容约定，替换为新枚举前需要持久化与 CAS 回归测试。

## 9. 审计结论

当前集合相关运算的核心事实是：

- `∪`、`∩`、差集已经属于 SetExpression/SetEvaluator 路径；
- `+` 仍属于普通 Expr/CAS 路径，列表加法由 CASEvaluation 解释，集合不会隐式 union；
- `⊕` 属于 custom concat 表达式，不是 Set 直和；
- relations 先产生 Expr.relation，再由 Condition/Graph/Region 语义层消费；
- 当前缺少一个集中、类型感知、只负责“语义目标选择”的 operation resolver。

因此后续应新增语义分派层，而不是继续把 operand-type 判断堆叠进 MathNodeSemanticLowering、SetEvaluator 或 CAS evaluator。
