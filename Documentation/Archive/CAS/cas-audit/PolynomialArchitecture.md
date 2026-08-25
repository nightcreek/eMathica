# Polynomial Domain Architecture

## 结论

本阶段推荐采用：

```text
Expr
  ↓
PolynomialConverter
  ↓
PolynomialDomain<CoefficientDomain>
  ↓
Polynomial algorithms
  ↓
Expr renderer / Rewrite normalization
```

不引入 `PolynomialExpr extends Expr`，也不把多项式对象塞进 `Expr` 的枚举。`Expr` 继续承担解析、语义表达、未进入多项式域的表达式和用户可见结果；`Polynomial` 只在算法边界内表示已证明属于某个多项式域的数学对象。

这是架构提案，不代表本文件创建时已经修改或替换现有 Swift 实现。

## 1. 当前代码审查

审查范围：

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/Expr.swift`
- `.../SemanticCore/Symbol.swift`
- `.../CASCore/RewriteEngine.swift`
- `.../CASCore/RewriteCanonicalNormalizer.swift`
- `.../CASCore/ExactRational.swift`
- `.../CASCore/ExactPolynomial.swift`
- `.../CASCore/PolynomialExpander.swift`
- `.../CASCore/ExactFactorizer.swift`
- `.../SemanticCore/EquationSolver.swift`
- `.../SemanticCore/ExactQuadraticEquationSolver.swift`
- `.../SemanticCore/LinearRelationSolver.swift`
- `.../SemanticCore/PolynomialInequalitySolver.swift`
- `.../AlgebraCore/Simplification/AlgebraSimplifier.swift`

### 1.1 Expr 是合适的边界，不是内部多项式模型

`Expr` 的代数节点包括：

```swift
case integer(Int)
case rational(numerator: Int, denominator: Int)
case decimal(String)
case real(Double)
case symbol(Symbol)
case add([Expr])
case multiply([Expr])
case power(base: Expr, exponent: Expr)
case negate(Expr)
case divide(numerator: Expr, denominator: Expr)
case function(MathFunction, arguments: [Expr])
```

它还承载 equation、relation、piecewise、matrix、assignment 等非多项式结构。因此它适合做输入输出 AST，但不适合直接作为内部多项式表示：

- 加法和乘法的数组顺序不是单项式顺序；
- `power` 的指数可以是任意表达式，不一定是非负整数；
- `divide` 可能是标量除法，也可能引入变量分母；
- `.real(Double)` 与 exact arithmetic 具有不同语义；
- function、relation 和 matrix 不应被多项式算法误接收。

### 1.2 现有模型的可复用部分

`ExactPolynomial.swift` 已经提供了正确方向的内部原型：

```swift
ExactMonomial.powers: [Symbol: Int]
ExactPolynomial.terms: [ExactMonomial: ExactRational]
```

已有能力包括：

- 以完整 `Symbol` 身份区分变量，而不是只按名称；
- 稀疏存储，零指数和零系数被移除；
- 相同单项式相加时合并系数；
- 单项式指数相加、多项式加法和乘法；
- 非负整数幂；
- 稳定的 `toExpr()` 输出排序。

该模型应演进为正式 Polynomial Domain 的核心，而不是继续添加固定次数字段。

### 1.3 当前存在的实现边界

`PolynomialExpander.swift` 同时存在两条路径：

1. `QuadraticPolynomial2D`：固定 `x/y` 六个 `Double` 字段，面向次数不超过 2 的二维二次型。
2. `ExactPolynomialExpander`：稀疏、精确、有理系数、可处理多变量结构，但当前仍通过 `PolynomialExpansionOptions` 的 `maxDegree`、`maxTermCount` 和 `allowedVariables` 约束调用。

旧路径中的 `polynomialFromSymbol` 只接受 `x` 和 `y`，即使允许变量集合包含其他符号，也不能成为通用多项式实现。它应保留为 `QuadraticFormExtractor` 等既有消费者的兼容适配器，不再扩展字段或增加次数分支。

`ExactFactorizer`、`ExactQuadraticEquationSolver`、`LinearRelationSolver` 和 `PolynomialInequalitySolver` 已直接消费 `ExactPolynomialExpander`/`ExactPolynomial`。这说明未来 Domain API 必须支持 solver 逐步迁移，但本阶段不应强行改 dispatcher 或旧 solver。

`AlgebraSimplifier` 另有基于 `AlgebraExpression` 和 `Double` 的 private `SingleVariablePolynomial`，用于低阶代数显示和因式/分式局部处理。它不是 `Expr` CAS 的正式多项式域，应暂时保持边界，避免把近似 `Double` 结果混入 exact domain。

### 1.4 Rewrite 层的职责

`RewriteCanonicalNormalizer` 当前负责递归、加法/乘法扁平化、交换子排序和相同因子分组，例如将重复乘法因子投影为整数幂。`RewriteEngine` 负责结构化 `Expr` 规则、条件、优先级和预算。

它们不应负责维护多项式系数表。多项式加法、乘法、幂和同类项收集属于 Domain Algorithm；算法完成后再把结果渲染回 `Expr`，由 Rewrite normalization 做稳定投影。

## 2. 数学模型

第一版目标域为：

```text
Polynomial over ExactRational
with variables identified by Symbol
and non-negative integer exponents
```

例如：

```text
3x² + 2xy + y²
```

应表示为三个稀疏项：

```text
3 * { x: 2 }
2 * { x: 1, y: 1 }
1 * { y: 2 }
```

而不是保留字符串或依赖 LaTeX。

### 2.1 Coefficient

建议第一阶段把系数抽象为域协议，同时只实现 exact rational：

```swift
protocol PolynomialCoefficientDomain {
    associatedtype Value: Hashable & Sendable

    static var zero: Value { get }
    static var one: Value { get }
    static func adding(_ lhs: Value, _ rhs: Value)
        -> Result<Value, PolynomialDiagnostic>
    static func multiplying(_ lhs: Value, _ rhs: Value)
        -> Result<Value, PolynomialDiagnostic>
    static func negating(_ value: Value)
        -> Result<Value, PolynomialDiagnostic>
    static func dividing(_ value: Value, by scalar: Value)
        -> Result<Value, PolynomialDiagnostic>
    static func isZero(_ value: Value) -> Bool
    static func expr(_ value: Value) -> Expr
}
```

第一实现可以是 `ExactRationalCoefficientDomain`, 其 `Value == ExactRational`。`ExactRational` 已将分母规范为正数，并使用 checked `Int` 运算；溢出、除零或非法系数必须作为诊断返回，不能自动转为 `Double`。

允许的第一阶段系数来源：

- `.integer`；
- `.rational`，且分母非零；
- 可证明为有限 exact rational 的 `.decimal`。

`.real(Double)`、`MathConstant`、带变量的符号参数暂不属于该 exact coefficient domain。未来的符号系数域应是独立实现，不应把 `Expr` 直接混成无界系数类型。

### 2.2 Monomial

建议将当前 `ExactMonomial` 的概念公开成明确的单项式值对象：

```swift
public struct Monomial: Hashable, Sendable {
    public let powers: [Symbol: Int]

    public init(powers: [Symbol: Int] = [:])
    public var isOne: Bool { get }
    public var totalDegree: Int { get }
    public func multiplied(by rhs: Monomial)
        -> Result<Monomial, PolynomialDiagnostic>
}
```

不变量：

- `powers` 中不保存 0 指数；
- 当前域中指数必须是非负整数；
- 空字典是乘法单位单项式 `1`；
- 指数加法溢出必须失败；
- 变量身份使用完整 `Symbol`（`name`、`role`、`namespace`），不使用仅按名称的隐式合并。

将指数封装为 `NonNegativeExponent` 是可选的后续增强；本阶段可先用经过构造器验证的 `Int`，但不能允许负指数悄然进入普通 Polynomial Domain。

### 2.3 PolynomialTerm

```swift
public struct PolynomialTerm<Coefficient: PolynomialCoefficientDomain>: Hashable, Sendable {
    public let coefficient: Coefficient.Value
    public let monomial: Monomial
}
```

项的不变量：

- 系数不能是零；
- `monomial` 已规范化；
- `coefficient * monomial` 的乘法语义不依赖输出字符串。

`PolynomialTerm` 是算法和诊断的值对象；内部存储仍可采用按 `Monomial` 索引的稀疏字典，以保证同类项合并为 O(1) 平均查找。

### 2.4 VariableOrdering

变量排序必须是显式策略，而不是散落在字典迭代或字符串比较中：

```swift
public struct VariableOrdering: Sendable {
    public enum Kind: Sendable {
        case lexicographic
        case declared([Symbol])
    }

    public let kind: Kind
    public func compare(_ lhs: Symbol, _ rhs: Symbol) -> ComparisonResult
}
```

第一阶段可提供稳定的 lexicographic fallback，比较完整 `Symbol` 身份；调用者可传入 declared order。多项式项的最终排序还应明确是 lex、graded lex 或其他策略，不能把“展示排序”误当作代数等价判断。字典 key 的等价性只由 `Monomial` 决定，排序只影响输出和算法确定性。

### 2.5 Polynomial

建议的概念 API：

```swift
public struct Polynomial<Coefficient: PolynomialCoefficientDomain>: Equatable, Sendable {
    public let variables: Set<Symbol>
    public let variableOrdering: VariableOrdering
    public let terms: [Monomial: Coefficient.Value]

    public static var zero: Polynomial { get }
    public static var one: Polynomial { get }
    public var degree: Int { get }
    public var termCount: Int { get }
    public var isZero: Bool { get }
    public var isConstant: Bool { get }

    public func adding(_ rhs: Polynomial)
        -> Result<Polynomial, PolynomialDiagnostic>
    public func multiplied(by rhs: Polynomial)
        -> Result<Polynomial, PolynomialDiagnostic>
    public func raised(to exponent: Int)
        -> Result<Polynomial, PolynomialDiagnostic>
    public func negated()
        -> Result<Polynomial, PolynomialDiagnostic>
    public func divided(by scalar: Coefficient.Value)
        -> Result<Polynomial, PolynomialDiagnostic>
    public func toExpr() -> Expr
}
```

实际 Swift API 可以采用不带泛型的 `ExactPolynomialDomain` 作为第一步，以减少对现有 internal 使用点的破坏；长期目标仍应把系数域作为可替换策略，而不是把 `ExactRational` 写死在所有算法中。

建议同时引入统一预算对象：

```swift
public struct PolynomialBudget: Sendable {
    public var maxDegree: Int
    public var maxTermCount: Int
    public var maxOperationCount: Int
}
```

预算是安全边界，不是数学规则。算法超过预算应返回明确的 `budgetExceeded`，不能退化成部分错误结果。

## 3. Expr → PolynomialConverter

转换层负责“识别并证明输入属于当前域”，不负责猜测或强行化简：

```swift
public enum PolynomialRecognitionResult<Coefficient: PolynomialCoefficientDomain> {
    case polynomial(Polynomial<Coefficient>)
    case nonPolynomial(reason: PolynomialRecognitionReason)
    case unsupported(reason: PolynomialRecognitionReason)
}

public struct PolynomialConverter<Coefficient: PolynomialCoefficientDomain> {
    public var variableOrdering: VariableOrdering
    public var allowedVariables: Set<Symbol>?
    public var budget: PolynomialBudget

    public func convert(_ expression: Expr)
        -> Result<Polynomial<Coefficient>, PolynomialDiagnostic>
}
```

### 3.1 允许的递归结构

第一阶段 converter 可识别：

| Expr 节点 | 多项式语义 |
|---|---|
| integer/rational/exact decimal | 常数项 |
| symbol | 该变量的一次单项式，须通过变量策略 |
| add | 递归转换后相加 |
| multiply | 递归转换后相乘 |
| negate | 递归取负 |
| power(base, integer n), n ≥ 0 | 递归转换后做 n 次幂 |
| divide(numerator, scalar) | 仅允许非零常数分母 |

### 3.2 必须拒绝或保留的结构

以下不能进入第一版 `Polynomial<ExactRational>`：

- `sin(x)`、`ln(x)` 等 function；
- `x^y` 等符号指数；
- `x^(1/2)` 等分数指数；
- 负指数，如 `(x+y)^(-1)`；
- 含变量分母的 divide；
- 近似 `.real(Double)`；
- equation、relation、piecewise、matrix 等容器节点。

转换失败时必须区分：

- `nonPolynomial`：数学上不属于当前普通多项式域；
- `unsupported`：理论上可扩展但当前 coefficient/domain/budget 不支持；
- `diagnostic`：输入不合法或发生精确算术/预算错误。

因此 `(x+y)^n`、`(x+y)^a`、`(x+y)^(-1)` 和 `(x+y)^(1/2)` 都应保留为一般 `Expr`，而不是错误展开。

## 4. 与 Rewrite Engine 的集成

建议的渐进流程：

```text
input Expr
  ↓
RewriteCanonicalNormalizer / existing simplifier
  ↓
PolynomialConverter
  ↓ success
PolynomialDomain operation
  ↓
Polynomial.toExpr()
  ↓
RewriteCanonicalNormalizer
```

边界职责如下：

- Rewrite Engine：局部结构规则、条件、优先级、固定点和 rewrite budget；
- Polynomial Domain：单项式键、系数运算、同类项合并、分配律乘法、整数幂；
- Evaluation：只处理环境中已知数值，不替代符号域识别；
- Dispatcher：继续路由 operation，不内嵌模式匹配算法。

多项式算法一次调用应被视为一个可审计的 domain step，例如 `polynomialCollectLikeTerms` 或 `polynomialExpand`，而不是把每次系数相乘都伪装成 RewriteRule。转换和渲染不能自动重新调用同一 domain 算法，避免 `Expr → Polynomial → Expr` 循环；调用方应以结构相等、规则名或 domain token 判断是否继续。

## 5. 现有消费者的迁移边界

### 5.1 PolynomialExpander

保持现有公开 `PolynomialExpander` API。第一阶段可让新 converter/domain 作为 exact 通用路径的内部实现，保留：

- `QuadraticPolynomial2D` 供现有二维二次型消费者；
- `PolynomialExpansionOptions` 作为兼容入口，逐步映射到 `PolynomialBudget`；
- 旧的 approximate `Double` 路径，不与 exact domain 混合。

通用 `(a+b)^n` 应通过 `Polynomial.raised(to:)` 的通用算法实现（可用 exponentiation by squaring），而不是添加 `n == 2`/`n == 3` 分支。多变量项数量仍由 budget 控制。

### 5.2 Factorizer

`ExactFactorizer` 当前包含差平方模式识别，并通过 exact quadratic model 尝试二次因式分解。短期保留这些入口和 `DerivationStep` 语义；下一阶段将其改为消费 `Polynomial<ExactRational>`：

1. 先做 primitive/content normalization；
2. 根据变量排序和域选择单变量/多变量 factor algorithm；
3. 用 polynomial round-trip 验证因式分解结果；
4. 仅在验证成功后渲染为 `Expr`。

差平方仍可作为高层优化规则，但不能成为通用 factorizer 的唯一数据模型。

### 5.3 EquationSolver 与不等式 solver

当前 `EquationSolver` 先尝试 `ExactQuadraticEquationSolver`，再回退到 legacy linear/quadratic/numeric 路径；`LinearRelationSolver` 和 `PolynomialInequalitySolver` 也直接从 `ExactPolynomial` 提取特定系数。

迁移时应让 solver 接收 domain polynomial，然后使用显式投影：

```text
Polynomial
  ├─ univariate projection → linear/quadratic/root algorithms
  ├─ sign/interval projection → inequality algorithms
  └─ multivariate object → unsupported until a suitable solver exists
```

solver 不应把任意多变量 polynomial 假装成一元式，也不应因为 converter 成功就声称方程可解。变量集合、主变量、系数域和实数域/复数域必须是 solver 自身的契约。

### 5.4 AlgebraSimplifier

`AlgebraSimplifier` 的 `SingleVariablePolynomial` 使用 `Double`，且依附于 `AlgebraExpression`。它可以继续作为 UI/代数兼容层使用，但不应直接成为新的 `Expr` Polynomial Domain。若未来统一，应先建立 exact/approximate domain 分离和明确的 lowering adapter。

## 6. 未来扩展路线

### P0：本阶段基础

- 将 `ExactMonomial`/`ExactPolynomial` 的不变量明确为 Domain API；
- 增加 `PolynomialConverter` 和 recognition result；
- 使用 `ExactRational` 作为首个系数域；
- 支持稀疏加法、乘法、非负整数幂和稳定渲染；
- 用 `PolynomialBudget` 替代散落的 degree/term limit；
- 保留 `Expr`、Rewrite Engine、dispatcher 和现有旧入口兼容。

### P1：代数算法层

- 单变量投影、系数读取和余式/多项式除法；
- primitive part、content、monic normalization；
- 基于统一 polynomial 的因式分解和 round-trip verification；
- 一般整数/有理系数二次与更高次 solver 边界；
- 可选的符号系数域，用于 `a*x^2+b*x+c`。

### P2：扩域与高级 CAS

- rational-function domain（允许变量分母，但不再称为普通 polynomial）；
- radical/algebraic-number coefficient domain；
- Laurent polynomial domain（允许负指数，独立于普通 polynomial）；
- multivariate factorization、Groebner basis 或其他明确算法；
- 与函数恒等式、domain assumptions 的受控 rewrite 集成。

## 7. 不应采取的方案

- 不新增 `PolynomialExpr` 枚举分支来混入所有表达式；
- 不把 `.real(Double)` 自动转换成 `ExactRational`；
- 不继续扩展 `QuadraticPolynomial2D` 的字段以覆盖三次或更多变量；
- 不按变量名称而忽略 `Symbol.role`/`namespace`；
- 不用字符串或 LaTeX 作为单项式 key；
- 不把符号指数、负幂、分数幂错误纳入普通多项式；
- 不让 factorizer/solver 直接依赖内部字典布局；
- 不在 Rewrite Engine 中复制多项式乘法和系数合并逻辑。

## 最终建议

`Expr → PolynomialConverter → PolynomialDomain` 是当前代码结构下风险最低、可扩展性最高的演进路径。它复用 `ExactPolynomial` 已验证的稀疏数学模型，同时把识别、系数域、变量排序、预算和 solver/factorizer 消费边界正式化。

本阶段最重要的架构决策不是立即公开所有类型，而是稳定以下契约：只有被 converter 证明为普通多项式的 `Expr` 才能进入 Domain；Domain 内部只做数学对象运算；所有不属于该域的表达式保持原始 `Expr` 语义并由上层决定后续处理。
