# Rewrite Engine Architecture

## 0. 审查结论

本文是 `SharedLibraries/EMathicaMathCore` 的只读架构审查和渐进式接入设计。它不修改 Swift 生产代码，也不改变 `MathInput`、`FormulaDisplay` 或既有 CAS 公共 API。

当前系统已经具备结构化表达式、递归变换、精确有理数、多项式和条件假设等基础，但这些能力分布在多个专用入口中：

```text
Expr
 ├─ ExpressionNormalizer          递归下降、嵌套 add/multiply 扁平化
 ├─ ExpressionSimplifier          局部恒等元、常量折叠、幂和有理数规则
 ├─ AssumptionExpressionCanonicalizer
 │                                  假设表达式的排序、单位元、符号/有理数规范化
 ├─ PolynomialExpander / ExactPolynomial
 │                                  有界多项式识别、乘法、幂、同类项收集
 ├─ ExactFactorizer / FractionReducer
 │                                  专用代数算法和条件化约分
 └─ SymbolicDifferentiator / CASEvaluator
                                    导数规则、精确/近似/未求值边界
```

因此，当前最合适的方向不是替换上述模块，而是在 `Expr` 与现有领域算法之间增加一层可观测、可限界、可条件化的 Rewrite Engine。第一阶段只统一低风险的结构规则和规则审计，不迁移所有简化逻辑。

## 1. 代码事实与边界

### 1.1 Expr 是规则系统的唯一合适输入

`Expr` 是 `Codable`、`Hashable`、`Equatable`、`Sendable` 的递归枚举，表达整数、有理数、近似实数、符号、加法、乘法、幂、负号、除法、函数、关系以及复合结构（见 `SemanticCore/Expr.swift:8-37`）。

Rewrite Engine 必须直接匹配这些枚举节点：

- 不匹配 LaTeX、显示文本或调试字符串；
- 不把 `AlgebraExpression` 当成新的 CAS 真相；
- 不通过字符串比较伪造符号等价；
- 对 `equation`、`relation`、`piecewise`、`functionDefinition` 等结构使用显式遍历策略，避免把关系节点误当作普通标量。

### 1.2 当前 Normalizer 不是完整 canonicalizer

`ExpressionNormalizer` 递归规范化子表达式，并将嵌套 `.add`、`.multiply` 扁平化；空节点分别回退为 `0` 和 `1`，单项节点去掉外层结构（`CASCore/ExpressionNormalizer.swift:4-71`）。

它目前不排序项/因子、不合并同类项、不合并重复幂，也不负责条件敏感规则。因此：

```text
normalize(x + y) != normalize(y + x)       // 当前不能保证
normalize(x * y) != normalize(y * x)       // 当前不能保证
normalize(x * x)  != x^2                   // 当前不能保证
```

这个行为应保持兼容。第一阶段的 Rewrite Engine 可以接收一个明确的 normalization policy，但不应悄悄改变所有既有调用者看到的 `ExpressionNormalizer.normalize` 结果。

### 1.3 ExpressionSimplifier 已经包含隐含 rewrite rules

`ExpressionSimplifier` 采用递归下降：先简化子节点，再按节点类型执行局部规则（`CASCore/ExpressionSimplifier.swift:45-168`）。已存在的规则包括：

| 现有规则 | 代码事实 | 是否适合迁移 |
|---|---|---|
| 嵌套加法/乘法扁平化 | `simplifyAdd`、`simplifyMultiply` | 适合，作为结构 normalization rule |
| `a + 0 → a` | `isZero` 只识别整数/有理数零 | 适合，需保留数值域定义 |
| `a * 1 → a` | `isOne` 只识别整数/有理数一 | 适合 |
| `a * 0 → 0` | 乘法吸收元 | 适合，但未来需明确 `0 * undefined` 的求值边界 |
| 常量整数求和/乘积 | `integerValues.reduce` | 适合，优先作为 constant-folding domain rule |
| `a^1 → a` | 无条件对指数整数一 | 适合 |
| `a^0 → 1` | 仅 assumptions 证明底数非零时执行 | 只能作为 conditional rule，不能简化成无条件 pattern |
| `--a → a` | 负号递归规则 | 适合，但需定义 `Int.min` 和有理数边界 |
| 整数/有理数约分 | `simplifyRational` | 暂留 numeric domain，不应复制到通用规则 |
| 有理数/分式消项 | 由 `ExactFractionReducer` 负责 | 暂留，依赖分母非零条件 |

`DerivationRule` 明确声明当前“还不是通用 pattern-matching rewrite system”（`CASCore/DerivationStep.swift:1-7`）。因此 Rewrite Engine 应复用 `DerivationStep` 的可审计输出，而不是引入第二套不可互转的 step model。

### 1.4 假设规范化器已实现一部分 canonical form

`AssumptionExpressionCanonicalizer` 明确是“small, deterministic identity normalizer”，并且刻意停止在 theorem proving 和 condition-sensitive rules 之前（`CASCore/AssumptionExpressionCanonicalizer.swift:3-5`）。它目前能：

- 递归处理 `Expr`；
- 扁平化加法/乘法；
- 去除加法零、乘法一；
- 识别乘法零；
- 对标量项和因子按稳定比较器排序；
- 规范化负号和有理数。

它与未来的 Rewrite Engine 有明显重叠，但不能直接删除或替换：该类型已经是 assumptions 的稳定内部语义边界。建议后续把排序比较器和安全的原子规则下沉为共享基础组件，再由 assumptions facade 和 Rewrite Engine 各自选择规则集。

### 1.5 Dispatcher 是路由层，不是规则层

`CASOperationDispatcher` 保存 `ExpressionSimplifier`、`PolynomialExpander`、`ExactFactorizer`、`ExactFractionReducer`、`ExpressionSubstituter`、`CASEvaluator`，按 `CASOperationKind` 路由请求（`CASCore/CASOperation.swift:78-150`）。

建议维持这个职责：

```text
CASOperationDispatcher
  ├─ simplify     -> RewriteEngine-backed Simplifier facade
  ├─ expand       -> PolynomialExpander / ExactPolynomial
  ├─ factor       -> ExactFactorizer
  ├─ reduce       -> ExactFractionReducer
  ├─ solve        -> EquationSolver family
  ├─ differentiate-> SymbolicDifferentiator
  └─ evaluate     -> CASEvaluator
```

Dispatcher 不应知道 pattern、replacement 或 rewrite 优先级，否则操作路由会与代数规则耦合，未来每增加一个规则都要改入口分支。

### 1.6 Polynomial 已经有正确的领域算法雏形

`ExactPolynomial` 使用 `ExactMonomial`（`[Symbol: Int]`）和 `ExactRational` 系数，支持加法、乘法、非负整数幂和稳定的 `Expr` 回写（`CASCore/ExactPolynomial.swift:3-153`）。它是未来多变量多项式域的较好基础。

但该类型当前为 internal，`PolynomialExpander` 还设置了显式 degree/term count/allowed variable 预算；这属于领域算法边界，不应在 Rewrite Engine 中复制一份“展开规则”。`(a+b)^n` 的一般展开应继续属于 polynomial domain，而不是把 binomial theorem 伪装成若干 pattern rules。

## 2. 建议的核心抽象

以下是 Phase 1 的 API 设计草案。它是接入契约，不要求本阶段立即实现所有类型。

### 2.1 RulePriority

```swift
public struct RulePriority: RawRepresentable, Hashable, Comparable, Sendable {
    public let rawValue: Int
}
```

建议使用语义层级而不是散落的整数：

```text
structural      1000  扁平化、节点重建、空/单项容器
canonical       800   稳定排序、单位元、符号和有理数规范化
algebraic       600   同类项、幂合并、分配律等结构算法
domain          400   多项式、分式、函数恒等式等域算法
evaluation      200   需要数值环境的求值/折叠
```

更高优先级先运行，但 engine 不应仅依靠数字保证正确性；规则还必须提供 `phase`/`domain` 元数据，防止 evaluation 规则在 symbolic-only 请求中运行。

### 2.2 RewriteContext

```swift
public struct RewriteContext: Sendable {
    public var assumptions: AssumptionSet
    public var environment: CASEvaluationEnvironment?
    public var mode: RewriteMode
    public var budget: RewriteBudget
    public var tracePolicy: RewriteTracePolicy
}
```

推荐语义：

- `assumptions`：传递 `nonzero`、`positive`、`real` 等证明条件；规则只能使用 `proven` 条件，不能把 `unknown` 当成 true；
- `environment`：只供明确允许的 evaluation/domain rule 使用，不让符号规则隐式读取 runtime 数值；
- `mode`：至少区分 `.symbolicSimplify`、`.canonicalize`、`.domainPreparation`、`.evaluationPreparation`；
- `budget`：限制最大迭代次数、节点访问次数、生成节点数和 trace 数量，避免循环规则或组合爆炸；
- `tracePolicy`：兼容当前 `DerivationStep`，支持关闭详细 trace 以减少热路径成本。

`RewriteContext` 不应持有 UI、LaTeX、`MathInput` 或 `FormulaDisplay` 对象。

### 2.3 RewriteRule

不要把 pattern/replacement 设计为字符串或自由格式文本。推荐使用类型安全的结构化规则接口：

```swift
public protocol RewriteRule: Sendable {
    var id: RewriteRuleID { get }
    var priority: RulePriority { get }
    var domain: RewriteDomain { get }

    func apply(_ expression: Expr, context: RewriteContext) -> RewriteMatch?
}

public struct RewriteMatch: Sendable {
    public var expression: Expr
    public var requiredAssumptions: AssumptionSet
    public var derivation: DerivationStep?
}
```

对于 Phase 1，推荐以 typed rule closure/enum 实现少量规则，而不是先做完整的高阶 unification：

```swift
enum CoreAlgebraRule: RewriteRule {
    case addZero
    case multiplyOne
    case powerOne
    case powerZero
    case doubleNegation
}
```

这里的 `case addZero` 仍然必须匹配 `.add([Expr])` 或规范化后的节点，并返回子表达式；它不是针对 `x`、`y` 或某个测试公式的硬编码。后续如果需要公开可组合的规则 DSL，再增加 `Pattern`、`Binding` 和 typed predicate 层。

`powerZero` 必须返回三态结果：

```text
proven nonzero(base) -> transformed to 1
proven zero(base)    -> invalid transformation
unknown(base)        -> unchanged / deferred
```

不能用单纯的 `replacement: Expr` 表示此类规则。

### 2.4 RewriteEngine

```swift
public struct RewriteEngine: Sendable {
    public init(rules: [any RewriteRule])

    public func rewrite(
        _ expression: Expr,
        context: RewriteContext = .default
    ) -> RewriteResult
}
```

推荐的执行模型：

```text
1. normalize structural shape
2. recursively rewrite children
3. apply rules in priority order at current node
4. if changed, re-normalize/revisit current node under budget
5. stop when fixed point or budget reached
6. return expression + trace + conditions + diagnostics
```

`RewriteResult` 应至少携带：

```swift
public struct RewriteResult: Sendable {
    public var expression: Expr
    public var steps: [DerivationStep]
    public var requiredAssumptions: AssumptionSet
    public var diagnostics: [ExprDiagnostic]
    public var termination: RewriteTermination
}
```

必须有固定点检测或单调 measure。规则注册表不能允许 `a → b` 和 `b → a` 在同一 profile 中无限互换。每次规则应用应尽量满足以下之一：节点数下降、canonical ordering 变小、规则 phase 向前推进，或由预算硬停止。

## 3. 规则分层与迁移计划

### 3.1 Phase 1 可迁移规则（低风险）

以下规则已存在于 `ExpressionSimplifier` 或 assumptions canonicalizer，适合作为第一个 engine profile：

1. 递归重建 `Expr` 子节点；
2. 嵌套 `.add` / `.multiply` 扁平化；
3. 加法单位元 `a + 0 → a`；
4. 乘法单位元 `a * 1 → a`；
5. 乘法吸收元 `a * 0 → 0`，仅在当前 scalar symbolic contract 允许时；
6. `a^1 → a`；
7. 双重负号；
8. 整数常量加法/乘法折叠；
9. 有理数字面量规范化作为 numeric-domain rule；
10. 单项/空容器收缩。

这些规则应首先以 shadow mode 接入：同时运行旧 `ExpressionSimplifier` 和新 engine，比较 `Expr`、steps 和条件；发现差异时保留旧结果并记录诊断。

### 3.2 Phase 1 暂留规则

以下能力不能在第一阶段粗暴迁移到通用 pattern engine：

- `a^0 → 1`：依赖非零假设，保留在 assumptions-aware adapter，直到条件结果模型稳定；
- 分式约分和公因式消除：依赖分母非零、可去间断点及 `ExactFractionReducer` 契约；
- 多项式展开/同类项收集：交给 `ExactPolynomial`/`PolynomialExpander`，不要拆成大量局部规则；
- 差平方、二次因式分解：保留 `ExactFactorizer`，其结果和条件已有独立审计契约；
- 线性/二次/不等式求解：保留 solver domain，不应由 rewrite engine 直接“改写成答案”；
- 求导：保留 `SymbolicDifferentiator` 和 `DifferentiationContract`，其 `invalid`、`nondifferentiable`、`assumptionsInsufficient` 语义不能被普通 rewrite result 抹平；
- 三角恒等式、对数恒等式、指数对数转换：需要 domain-aware theorem rules，不能在 Phase 1 无条件加入；
- 近似 `real(Double)` 与 exact rational 的转换：禁止由规则自动把近似值提升为精确值。

### 3.3 不应迁移的内容

- `AlgebraLatexParser` 和 `AlgebraDisplayFormatter`：它们属于输入/显示边界；
- `AlgebraEvaluator` 的 `Double?` 兼容投影：它是 legacy facade，不是符号规则层；
- `PlaneAlgebraClassifier`、`ConicParametricRewriter`、`SuperellipseRecognizer`：它们是图形/形状识别算法，不能成为 CAS 通用规则；
- `SymbolEnvironment.canonicalizeUnknownSymbols`：它是声明绑定和作用域处理，未来可以作为 rewrite pipeline 的显式前置阶段，但不应伪装成 algebraic rewrite。

## 4. 渐进式接入方案（不破坏现有 API）

### Step A：新增并行核心，不改现有行为

新增 `RewriteEngine`、`RewriteContext`、`RewriteResult`、`RulePriority` 和 core rule profile。初期类型可 internal，避免把实验中的 pattern model 变成 persistence/API contract。

默认 profile 只包含结构/单位元/低风险 numeric rules。所有输入和输出仍是 `Expr`。

### Step B：给 ExpressionSimplifier 增加可选 engine 注入

保持现有初始化和方法签名：

```swift
ExpressionSimplifier()
ExpressionSimplifier().simplify(_ expr: Expr) -> Expr
ExpressionSimplifier().simplifyWithSteps(_ expr: Expr) -> ExpressionSimplificationResult
ExpressionSimplifier().simplifyWithAssumptions(_:assumptions:) -> SymbolicTransformationResult
```

只增加一个默认值为 `nil` 或 legacy profile 的私有/内部依赖；默认路径仍产生现有结果。启用 engine 时，由 facade 将 `RewriteContext.assumptions` 和旧 `DerivationStep` 对接起来。

### Step C：shadow comparison

为新 engine 添加独立测试与影子比较器：

```text
oldSimplifier(expr, assumptions)
newEngine(expr, context)
compare expression / required assumptions / diagnostics
```

差异必须按以下类别报告，而不是强制覆盖：

- equivalent but differently ordered；
- condition lost；
- exact/approximate boundary changed；
- unsupported structure changed；
- genuine semantic mismatch。

### Step D：让 Dispatcher 只依赖 facade

当 Step C 在现有 CAS 测试和回归样本中稳定后，`CASOperationDispatcher` 的 `.simplify` 分支可以改为调用 `ExpressionSimplifier` facade 的 engine-backed implementation。Dispatcher 的构造参数、`CASOperationRequest`、`CASOperationResult` 和其他 operation 分支不变。

### Step E：按 domain 迁移

后续按以下顺序接入 domain adapter，而非把所有算法平铺到 engine：

```text
CoreStructuralRules
  -> ExactNumericRules
  -> PolynomialDomainAdapter
  -> RationalFunctionAdapter
  -> FunctionIdentityAdapter (with domain conditions)
```

每个 adapter 都应能声明输入域、输出域、预算和必要假设；Rewrite Engine 只调度，不重新实现多项式或求解器。

## 5. 规则优先级与 profile 建议

| Profile | 可用规则 | 明确禁止 |
|---|---|---|
| `structural` | 递归重建、扁平化、空/单项容器 | 分式消项、数值求值 |
| `canonicalSymbolic` | stable ordering、单位元、双重负号、`a^1` | 无条件 `a^0`、函数恒等式 |
| `assumptionAware` | 上述规则 + proven nonzero/positive 条件规则 | 将 unknown 当 proven |
| `polynomialPreparation` | 识别/委托 ExactPolynomial | 以 pattern 代替多项式算法 |
| `evaluationPreparation` | 委托 CASEvaluator/ExprEvaluator | 将近似值转 exact |

Profile 应是显式依赖，不应由全局 singleton 或隐式环境选择。这样可保证 solver、differentiator、graph intent 和 UI adapter 使用自己需要的语义强度。

## 6. 关键不变量

Rewrite Engine 接入后必须保持：

1. 结构化输入/输出：规则不接触 LaTeX 或显示字符串；
2. exact/approximate 边界：`decimal`/`real(Double)` 不自动变为 exact rational；
3. 假设安全：未知条件不等同于证明成立；
4. 可审计：每个非恒等变换可追溯到 rule id、before、after 和 required assumptions；
5. 有界执行：节点访问、迭代、结果大小和 trace 数量可控；
6. 幂等性：对同一 profile，重复 rewrite 应达到固定点；
7. 兼容性：旧 `ExpressionSimplifier`、`PolynomialExpander`、`CASOperationDispatcher` 公共入口和结果类型继续可用；
8. 作用域安全：函数定义参数、SymbolEnvironment 声明、runtime bindings 不被 algebraic rule 混淆；
9. 图形隔离：Graph intent、Plane classifier 和 FormulaDisplay 不接收未经其契约允许的 rewrite；
10. 失败诚实：unsupported、invalid、assumptions insufficient 与 unchanged 不被统一伪装为成功变换。

## 7. Phase 1 验收建议

本架构文档不添加测试，但实现阶段应至少验证：

```text
x + 0       -> x
x * 1       -> x
x^1         -> x
-( -x )     -> x
2 + 3       -> 5
2 * 3       -> 6

x^0         -> unchanged unless nonzero(x) is proven
(x+y)^n     -> delegated/unsupported by rewrite core, not mis-expanded
(x+y)^2     -> delegated to polynomial domain, not a special-case rule
```

回归门应覆盖：

- `EMathicaMathCore` 现有 CAS 测试；
- Graph intent/canonicalization；
- Algebra semantic adapter 和 legacy evaluator；
- formula parsing/serialization；
- exact/approximate evaluation；
- assumptions and domain-condition tests。

## 8. 后续阶段

### Phase 2：typed pattern 与 canonical arithmetic

- 把 `Expr` 子树绑定抽象为 typed `Pattern`/`Binding`；
- 将 stable ordering、整数/有理数系数合并提取为共享组件；
- 明确 `a^m * a^n → a^(m+n)` 的条件和 exponent domain；
- 保证 multiplication/addition canonical form 与 `ExactMonomial` 使用同一 symbol ordering。

### Phase 3：Polynomial Domain Adapter

- 公开或稳定化 `PolynomialDomain` facade，而不是直接公开当前 internal `ExactPolynomial`；
- 支持任意变量集合和非负整数幂；
- 保留 degree、term count、coefficient overflow 预算；
- 让 `(a+b)^n`、`(x+y+z)^n` 进入多项式域算法，而非 rewrite rule 列表。

### Phase 4：条件化函数规则

- 三角恒等式、对数乘法/幂规则、根式规则；
- 每条规则携带定义域和分支条件；
- 结果可以是 transformed / unchanged / conditional / invalid；
- 与现有 `DomainConditionSet`、`AssumptionSet` 合并，而不是重新设计第二套条件系统。

### Phase 5：统一 CAS pipeline

目标形态：

```text
Expr
  -> SymbolEnvironment binding (optional, explicit)
  -> structural normalization
  -> RewriteEngine(profile, context)
  -> domain algorithm (polynomial / fraction / solver / differentiator)
  -> condition propagation
  -> CASEvaluator or unevaluated Expr
  -> DerivationStep / diagnostics
```

## 9. 最终建议

第一阶段应实现“可插拔、可限界、可审计”的 Rewrite Engine 骨架，并只迁移低风险结构规则。不要在此阶段迁移多项式展开、因式分解、方程求解、求导或函数恒等式；这些模块已经有各自的数学契约和失败语义。

最重要的架构决策是：

> Rewrite Engine 是规则调度和结构变换层；它不取代 normalization、polynomial domain、solver、differentiator 或 evaluator，而是通过显式 context 和 domain adapter 连接它们。

这样可以在不破坏现有 API 的前提下，逐步把当前分散的 special-case simplification 收敛为结构化规则系统，同时保留精确性、定义域和图形/输入/显示边界。

