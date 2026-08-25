# Operation Semantic Resolver Architecture Audit

Phase 5K-6D，只读架构审计

审计日期：2026-08-11

本报告不修改任何源码、CAS、SetEvaluator、Renderer、Sampling 或 Artifact。它只定义将来引入 `OperationSemanticResolver` 时应遵守的模块边界与迁移路径。

## 1. 当前职责归属

| 组件 | 模块 | 当前职责 | 不应承担的职责 |
|---|---|---|---|
| `MathNodeSemanticLowering` | `EMathicaWorkspaceKit/StructuredInput` | 将 MathInput AST 与模板降为 `Expr`、`SemanticValue.set`、`SemanticValue.sequence`；同时处理旧字符兼容路径 | Workspace reference resolution、CAS execution、渲染/采样 |
| `CollectionSemanticRouter` | `EMathicaWorkspaceKit/StructuredInput` | 对已经 lowered 的顶层值选定 list/sequence/set/expression 路径；将二维 relation 交给 `RegionSemanticAnalyzer` | 二元操作数类型矩阵、Set 求值 |
| `SetExpression` / `SetDefinition` | `EMathicaMathCore` | 保存集合代数和用户集合定义；保留 operation/reference 结构 | MathInput AST 解析、Workspace lookup |
| `CASEvaluation` | `EMathicaMathCore/CASCore` | 执行既有 `Expr` 数值、代数与 finite collection 计算；包括逐元素加法和 `custom("concat")` | 决定输入 `+` 应该是 Set/List/Expr 的哪一种语义 |
| `PredicateExpression` | `EMathicaMathCore/SemanticCore` | relation/membership/subset/and/or/not 的逻辑谓词模型与兼容投影 | AST operator scanning、Set artifact 或 renderer 逻辑 |

相关代码位置：

- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/MathNodeSemanticLowering.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/CollectionSemanticRouting.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/SetCore/SetExpression.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SetDefinition.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CASEvaluation.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/PredicateExpression.swift`

### 1.1 当前耦合点

当前 `MathNodeSemanticLowering` 直接把：

```text
+ - * / ^   → Expr
relation    → Expr.relation
∪ ∩ \      → SetDefinition / SetExpression
⊕          → Expr.function(custom("concat"))
```

因此同一个 lowering 类型同时承担 AST 读取、操作符识别、部分操作数解释与 semantic target 构造。`CollectionSemanticRouter` 只在顶层结果出来后分类，不能处理如 `A+B` 或 list-vs-set 的二元歧义。

## 2. 候选模块位置

### Option A — MathInputKit

不推荐。

`EMathicaMathInputCore` 的职责是保留编辑与 syntax 结构。它虽然依赖 MathCore，但若在此处决定 Set/List/Sequence 的操作语义，会让 syntax 层拥有数学类型规则，并破坏已确立的“MathInput 不分类集合”边界。

### Option B — MathCore

推荐作为 **resolver contract 与纯规则引擎** 的归属。

理由：

- `Expr`、`SemanticValue`、`SetDefinition`、`SetExpression`、`SequenceSemanticIR`、`PredicateExpression`、`LoweringContext` 和诊断类型已经在 MathCore；
- MathCore 不依赖 WorkspaceKit 或 MathInputKit，可以保证 resolver 不访问 `WorkspaceState`、renderer 或 artifact；
- resolver 可构造语义值，但不执行 CAS、SetEvaluator 或 Workspace reference lookup；
- 以 MathCore 单测可验证 operator × operand matrix，不需要编辑器 AST。

限制：MathCore 不能接受 `MathNode`，否则会反向依赖 MathInputKit。因此它必须接收已抽取的语义 operation，而不是 AST 节点。

### Option C — WorkspaceKit

推荐作为 **MathNode 到 resolver contract 的适配层**，不是 pure resolver 的唯一实现位置。

WorkspaceKit 已经拥有 `MathNodeSemanticLowering`，同时依赖 MathInputCore 和 MathCore；这里适合：

- 从 `MathNode.syntax.binaryOperator` 抽取 operator、左右子树、source map；
- 递归调用 existing lowering，形成 operation operands；
- 调用 MathCore 的 pure resolver；
- 保留旧字符 scanning fallback；
- 再把结果交给 `CollectionSemanticRouter`、`FormulaSemanticState` 与 `RegionSemanticAnalyzer`。

它不应把 resolver 做成依赖 `WorkspaceSetResolver` 的服务。集合名称在语义构造阶段只能形成 `SetReference`，实际对象解析仍留给既有 Set evaluator/resolver 注入路径。

## 3. 推荐落点

推荐采用双层设计：

```mermaid
flowchart LR
    A[MathNode.syntax.binaryOperator] --> B[WorkspaceKit AST operation adapter]
    B --> C[MathCore OperationSemanticResolver]
    C --> D[SemanticValue / Expr / SetDefinition]
    D --> E[WorkspaceKit CollectionSemanticRouter]
    E --> F[FormulaSemanticState]
    D --> G[Existing CAS / SetEvaluator]
```

具体建议：

- `OperationSemanticResolver`、`SemanticOperation`、`SemanticOperand`、`SemanticOperator` 和 resolution result 放在 `EMathicaMathCore/SemanticCore`；
- `MathNodeSemanticLowering` 的 structural binary branch 在 WorkspaceKit 构造 `SemanticOperation` 并调用 resolver；
- legacy character/operator path 暂留 WorkspaceKit，逐步迁移；
- `CollectionSemanticRouter` 保持顶层 destination routing，不升级为操作规则仓库。

这个安排同时避免：

1. MathInputKit 引入数学对象分类；
2. MathCore 依赖编辑 AST；
3. WorkspaceKit 复制 Set/CAS 语义；
4. SetEvaluator 变成输入 parser。

## 4. 推荐输入边界

用户提出的概念可以细化为：

```swift
struct SemanticOperation {
    let `operator`: SemanticOperator
    let lhs: SemanticOperand
    let rhs: SemanticOperand?
    let source: SemanticOperationSource
}
```

### 4.1 `SemanticOperator`

不建议用最终 resolver 的 raw `String`。AST adapter 可以先保留原始符号，再转换为稳定枚举：

```text
arithmetic: add, subtract, multiply, divide, power
relation: RelationOperator
set: union, intersection, difference
collection: concatenate          // 当前 ⊕ 的兼容语义
logical: and, or, not            // 预留，不在首迁移实现
```

这能将 `\cup` / `∪`、`\cap` / `∩`、`\setminus` / `∖` 等 syntax spelling 的归一化留在 AST adapter，而不是散落在各个 semantic switch 内。

### 4.2 `SemanticOperand`

推荐为“带来源的包装”，重用已有值，而不复制 List/Set/Sequence 数据模型：

```swift
struct SemanticOperand {
    let value: SemanticValue
    let source: SemanticOperationSource
}
```

其中：

- 普通表达式与 finite list 都使用 `.expr(Expr)`；list 仍由 `Expr.collection(FiniteCollection)` 表示；
- 用户集合使用 `.set(SetDefinition)`；
- sequence preview/formula 使用 `.sequence(SequenceSemanticIR)`；
- 不新增统一 `Collection` object，也不新增 SetExpression 到 Expr 的投影。

相比直接传两个 `SemanticValue`，这个包装具有两个必要作用：

1. 记录 lhs/rhs 自己的 source location，便于 operand-level diagnostics；
2. 使“操作数”与“整个 operation 的结果”区分开，避免 future resolver 再次依赖 MathNode。

对于 `A ∪ B`，AST adapter 可以先将 `A`、`B` 降为 `.expr(.symbol(...))`。只有当 operator 已经确定为 set boolean 时，resolver 才可把 simple symbol 安全地提升为 `SetReference`；`A + B` 绝不做这一步。该规则不需要 Workspace lookup。

### 4.3 `SemanticOperationSource`

建议最小包含：

```text
sourceRepresentation: String
operatorLocation: ExprSourceLocation?
lhsLocation: ExprSourceLocation?
rhsLocation: ExprSourceLocation?
```

这些类型已在 MathCore，因此 contract 不需要 `MathNode`、Editor cursor 或 WorkspaceState。

### 4.4 输出

建议 resolver 返回独立结果而非抛出无定位错误：

```text
OperationSemanticResolution {
    value: SemanticValue?
    diagnostics: [ExprDiagnostic]
    succeeded: Bool
}
```

输出仅构造语义结构：

- arithmetic → `.expr(Expr...)`；
- relation → `.expr(Expr.relation...)`；
- Set boolean → `.set(SetDefinition.operation(...))`；
- `⊕` → `.expr(.function(.custom("concat"), ...))`，保持当前兼容语义；
- unsupported sequence/logical combination → `nil + diagnostic`，而不是静默转换。

它不调用 `CASEvaluation`、`SetEvaluator`、`SetReferenceResolving` 或任何 artifact/sampling 服务。

## 5. 未来链路

### 当前

```text
MathNode.syntax.binaryOperator
    ↓
MathNodeSemanticLowering.lowerStructuralBinaryOperator
    ├─ Expr operation
    ├─ Expr relation
    ├─ custom concat
    └─ set operation 由 lowerSetDefinition 旁路处理
```

### 目标

```text
MathNode.syntax.binaryOperator
    ↓
WorkspaceKit operation adapter
    ↓
recursive operand lowering
    ↓
MathCore OperationSemanticResolver
    ↓
SemanticValue / Expr / SetDefinition
    ↓
CollectionSemanticRouter / FormulaSemanticState
    ↓
existing CAS or SetEvaluator execution
```

关键分界：AST adapter 负责“从哪里读取结构”；resolver 负责“这个 operator 对这类 operands 的语义目标是什么”；CAS/SetEvaluator 负责“已确定语义值如何计算”。

## 6. 分阶段迁移建议

1. 在 MathCore 仅添加 pure contract 与 resolver，先覆盖既有 `+ - * / ^`、relation、`∪ ∩ \`、`⊕` 输出，不接执行器。
2. 在 WorkspaceKit 为 structural binary nodes 添加 adapter，使用 resolver 结果替换 `lowerStructuralBinaryOperator` 的直连 switch。
3. 保留 `lowerSetDefinition` 的 legacy text-scan fallback；只让已结构化的 set operation 走 resolver。
4. 增加 old/new parity tests：`Expr` 结果、SetExpression 树、诊断位置、source representation、差集结合性。
5. 在确认稳定后，再逐步从 legacy `SequenceParser` 迁移二元操作；不要同时改 sequence semantics。
6. 最后才把 `∧ ∨ ¬` 映射到 `PredicateExpression`，并以明确 policy 决定 relation 与 predicate 的兼容投影。

## 7. 风险与防护

| 风险 | 防护 |
|---|---|
| Core resolver 被迫认识 MathNode，导致依赖反转 | 只传 `SemanticOperation` / `SemanticOperand`，AST adapter 留在 WorkspaceKit |
| `+` 把 Set names 误解为 union | set-reference lifting 只由 `∪ ∩ \` policy 触发 |
| 破坏现有 `[a,b]+[c,d]` 逐元素加法 | 首迁移将 `+` 仍输出 `Expr.add`，CASEvaluation 不动 |
| 把 `⊕` 改成数学直和 | 保持现有 `custom("concat")` 输出，另行设计直和符号语义 |
| Set operation 提前求值或展开 reference | resolver 只构造 `SetDefinition.operation` / `SetExpression.reference` |
| Region relation 路由被吸入 resolver | 保持 `RegionSemanticAnalyzer` 作为 resolver 之后的已有分类步骤 |
| 旧文档或手工 AST 失效 | 保留 character/operator fallback 与 parity tests |

## 8. 审计结论

未来 `OperationSemanticResolver` 的纯规则实现应位于 **MathCore**，因为其输入/输出均为 MathCore 的语义类型，并且必须保持独立于 Workspace、AST、CAS 执行与渲染。

`WorkspaceKit` 应保留一个薄的 AST operation adapter，将 `MathNode.syntax.binaryOperator` 和 source map 翻译为 resolver contract；`MathInputKit` 不应取得数学分派所有权。

这种双层边界能将当前散落在 `MathNodeSemanticLowering` 的 operator switch 收拢为可测试的类型感知规则，同时保持：

- `Expr.collection` / `FiniteCollection`；
- `SequenceSemanticIR` / `SequenceDefinition`；
- `SetDefinition` / `SetExpression`；
- CASEvaluation、SetEvaluator、Renderer、Sampling、Artifact

各自独立。
