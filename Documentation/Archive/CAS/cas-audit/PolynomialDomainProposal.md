# Polynomial Domain Proposal

## 目的与审查范围

本文是 CAS Rewrite Engine Foundation Phase 的 Agent 4 只读审查结果。审查对象为：

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/Expr.swift`
- `.../SemanticCore/Symbol.swift`
- `.../CASCore/ExactRational.swift`
- `.../CASCore/ExactPolynomial.swift`
- `.../CASCore/PolynomialExpander.swift`
- `Tests/EMathicaMathCoreTests/PolynomialExpanderTests.swift`
- `Tests/EMathicaMathCoreTests/CASCoreTests.swift`
- `Tests/EMathicaMathCoreTests/CASMathematicalGeneralityAuditTests.swift`

本阶段不修改生产 Swift，也不把提案误当成已经实现的能力。

## 结论摘要

1. `Expr` 适合作为多项式算法的边界 AST：它有独立的整数、有理数、十进制、近似实数、符号、加法、乘法、幂、负号和除法节点，并且是 `Hashable`/`Equatable`。它不适合作为内部多项式表示，因为 AST 的加法/乘法顺序不是稳定的单项式键，且它同时承载非代数结构。
2. `ExactPolynomial`/`ExactMonomial` 已经是一个有价值的内部原型：稀疏映射、按 `Symbol` 保留变量身份、精确有理系数、同类项合并、乘法和非负整数幂都具备。
3. 当前 `PolynomialExpander` 有两条不同边界：旧的 `QuadraticPolynomial2D` 只支持 `x/y`、次数 0–2 和 `Double`；精确路径使用稀疏 `ExactPolynomial`，但仍受默认 `maxDegree = 2`、`maxTermCount = 16` 和 `allowedVariables` 限制。
4. 未来应将 `ExactPolynomial` 演进为域参数化的 `PolynomialDomain<CoefficientDomain>`，而不是继续扩展 `QuadraticPolynomial2D` 的字段或增加固定次数分支。
5. `(x+y)^n` 只有在 `n` 为已知非负整数、变量和系数均满足域约束、且预算允许时才进入多项式域。符号指数、负整数指数、分数指数应保持为一般 `Expr.power`，或转入未来的有理函数/代数扩域算法，不能静默当作多项式。

## 当前实现事实

### Expr 是否适合作为多项式表示

`Expr` 的代数节点为：

```swift
case add([Expr])
case multiply([Expr])
case power(base: Expr, exponent: Expr)
case negate(Expr)
case divide(numerator: Expr, denominator: Expr)
```

这使它适合作为：

- 解析和语义层的输入格式；
- 多项式算法的 `fromExpr` 输入；
- 多项式结果的 `toExpr` 输出；
- 保留尚未进入多项式域的表达式。

但它不应直接充当内部域表示，原因是：

- `.add` 和 `.multiply` 是数组，顺序可能来自输入而不是规范单项式序；
- 一个 `Expr` 可同时包含函数、方程、矩阵、分段函数和未知节点；
- `.power` 的指数可以是任意 `Expr`，而多项式单项式的指数必须是非负整数；
- `.divide` 既可能是标量除法，也可能引入变量分母；
- `.real(Double)` 与 exact arithmetic 的语义不同，不能在转换时自动提升为有理数。

因此推荐边界为：

```text
Expr --parse/classify--> PolynomialDomain<C> --algorithm--> PolynomialDomain<C>
PolynomialDomain<C> --lower/render--> Expr
```

### ExactRational 的适用性

`ExactRational` 是归一化的有限有理数，分母保持正值，且加、减、乘、除、取负均使用 checked `Int` arithmetic。溢出通过 `nil` 返回，不会静默变成 `Double`。这非常适合作为第一版系数域：

- `0`、`1`、符号相反和分数约分语义清晰；
- 可把 `.integer`、`.rational` 和有限 `.decimal` 映射到 exact 系数；
- 可把结果安全地转回 `Expr`。

边界是 `Int` 容量：高次幂或大系数可能溢出，算法必须返回结构化失败/预算诊断，而不是切换到近似值。`MathConstant`、参数符号和 `.real(Double)` 不能直接作为当前 `ExactRational` 系数。

### ExactPolynomial 的当前能力

当前内部模型为：

```swift
ExactMonomial.powers: [Symbol: Int]
ExactPolynomial.terms: [ExactMonomial: ExactRational]
```

已有抽象能力：

- 删除零指数和零系数；
- 以 `Symbol` 作为变量身份，而不是只用字符串；
- 单项式相乘时按变量合并指数；
- 多项式相加时按单项式键合并系数；
- 精确取负、乘法、非负整数幂和标量除法；
- 按总次数和符号排序生成稳定 `Expr`。

这是未来多项式域的正确方向。当前限制是该类型为 internal、系数类型写死为 `ExactRational`、没有公开转换协议、没有专门的预算对象，并且单项式指数仍由 `Int` 表达，适合当前有限整数指数阶段但不覆盖 Laurent/有理函数域。

### PolynomialExpander 的两条实现路径

#### `QuadraticPolynomial2D`

这是旧/近业务路径，固定字段为 `xx`、`xy`、`yy`、`x`、`y`、`constant`，使用 `Double`，并通过 `switch` 处理 `(xDegree, yDegree)`。`polynomialFromSymbol` 只接受名为 `x`、`y` 的变量；即使 `allowedVariables` 包含其他变量，也会被后续固定分支拒绝。

该路径适合现有平面二次型和 `QuadraticFormExtractor` 的兼容边界，不应作为通用多项式实现继续扩展。

#### `ExactPolynomialExpander`

该路径递归处理整数、有理数、有限十进制、允许的符号、加法、乘法、负号、标量分母，以及非负整数幂。它可以处理多变量稀疏项，并已有 `checked` 检查 `maxDegree` 和 `maxTermCount`。

因此 `(a+b+c)^3` 在放宽变量集合和预算后，算法结构上已有基础；但当前默认配置仍是二维二次边界，不能把已有实现描述为任意 `n` 的生产能力。

## 建议的抽象

以下是目标设计，不要求本阶段立即实现全部 API。

### CoefficientDomain

`CoefficientDomain` 应描述“多项式系数如何计算”，而不是把数值判断散落在 expander 中。建议的最小语义：

```swift
protocol CoefficientDomain {
    associatedtype Value: Hashable & Sendable

    static var zero: Value { get }
    static var one: Value { get }

    static func add(_ lhs: Value, _ rhs: Value) -> Result<Value, PolynomialDiagnostic>
    static func multiply(_ lhs: Value, _ rhs: Value) -> Result<Value, PolynomialDiagnostic>
    static func negate(_ value: Value) -> Result<Value, PolynomialDiagnostic>
    static func divideByScalar(_ value: Value, _ scalar: Value) -> Result<Value, PolynomialDiagnostic>
    static func isZero(_ value: Value) -> Bool
    static func toExpr(_ value: Value) -> Expr
}
```

第一实现可为 `ExactRationalCoefficientDomain`，内部复用 `ExactRational`。`Result` 允许表达整数溢出、非法除零和系数域不支持等情况。

后续候选系数域：

| 系数域 | 用途 | 当前阶段 |
|---|---|---|
| `ExactRational` | 整数/有理数多项式、精确展开、精确收集 | P0，建议首个实现 |
| Symbolic coefficient domain | `a*x^2 + b*x + c` 等参数系数 | P1，需独立符号系数递归或系数多项式 |
| Algebraic/radical domain | `sqrt(2)` 等代数常数 | P2，需明确等价与最小多项式 |
| Approximate real domain | 数值近似和数值线性代数 | 与 exact 路径分离 |

不建议第一阶段把 `Double` 和 `ExactRational` 放进同一个无标记域，以免再次出现近似值被误视为 exact 的问题。

### PolynomialTerm

建议把当前 `ExactMonomial` 的职责显式化：

```swift
struct PolynomialTerm<Variable: Hashable & Sendable>: Hashable, Sendable {
    var powers: [Variable: NonNegativeExponent]
}
```

其中：

- `Variable` 第一版可以是 `Symbol`；
- `NonNegativeExponent` 应约束为非负整数，避免构造出普通多项式不允许的负幂；
- 初始化时删除零指数并拒绝负指数/溢出；
- 乘法合并指数时使用 checked arithmetic；
- 总次数、变量数、排序键由 term 自身提供；
- 变量排序只用于输出规范化，不应改变 `Symbol` 的身份。

不建议把变量键降级为 `String`。`Symbol` 目前含有 `name`、`role`、`namespace`，并且已有 `Hashable`；这能区分同名但不同命名空间的符号。另一方面，输入选择变量时不应只比较 `.name`，因为当前 `ExactPolynomialExpander` 的 `allowedNames` 会把同名不同 role/namespace 合并。未来应改成 `Set<Symbol>` 身份匹配，并明确是否允许 alpha-equivalence。

### PolynomialDomain

建议的核心形态：

```swift
struct PolynomialDomain<C: CoefficientDomain, Variable: Hashable & Sendable>: Sendable
where C.Value: Sendable {
    var terms: [PolynomialTerm<Variable>: C.Value]
    var budget: PolynomialBudget
}
```

实际 Swift API 可根据 `associatedtype` 和访问控制调整，但语义应保持：

- 零系数永远不存储；
- 空映射唯一表示零多项式；
- 常数由空幂向量表示；
- 加法、取负、乘法、非负整数幂都在域内完成；
- 每次中间结果都经过预算检查；
- 所有失败均返回结构化诊断；
- `fromExpr` 负责分类和域边界，算法本身不再匹配 LaTeX 或字符串；
- `toExpr` 只负责稳定输出，不承担数学变换决策。

## 变量身份与系数分类

### 变量集合

`PolynomialBudget` 或转换上下文应显式携带变量策略：

```swift
struct PolynomialConversionContext {
    var variables: Set<Symbol>
    var budget: PolynomialBudget
    var coefficientPolicy: CoefficientPolicy
}
```

建议默认规则：

- 明确列入 `variables` 的 `Symbol` 才是多项式变量；
- 不在变量集合中的符号不能自动成为系数，除非启用 symbolic-coefficient 域；
- `role`/`namespace` 是身份的一部分；
- 同名不同身份不得被静默合并；
- 变量集合应在一次转换中固定，不能因遍历顺序改变。

### 系数

第一阶段 exact rational polynomial 的系数允许：

- `.integer`；
- 合法 `.rational`；
- 可精确解析的有限 `.decimal`。

默认拒绝：

- `.real(Double)`，避免近似值伪装成 exact；
- `.constant(.pi/.e/...)`；
- 参数符号；
- 含变量的系数分式。

若未来要支持 `a*x^2`，应引入“系数也是表达式/低阶多项式”的递归域设计，而不是把参数符号临时塞进 `ExactRational`。

## `(x+y)^n` 的推广边界

### 已知非负整数指数

目标行为是把指数先分类为 exact non-negative integer，然后把底数转换为多项式，再使用通用幂算法：

```text
P^0 = 1
P^1 = P
P^(2k) = (P^k)^2
P^(2k+1) = P * P^(2k)
```

实现可以使用 repeated squaring，避免当前 `raised(to:)` 的线性乘法次数。每次乘法都必须检查：

- 总次数；
- 非零项数；
- 估计/实际中间乘积规模；
- 系数运算溢出。

对二项式，数学上项数上界为 `n + 1`；对 `k` 个变量的总次数为 `n`，不同单项式数量上界为：

```text
binomial(n + k - 1, k - 1)
```

这只是组合上界，实际仍需以合并同类项后的 term count 和中间峰值预算为准。`(x+y)^2`、`(x+y)^3`、`(x+y)^10` 都应通过同一 `power` 算法处理；不能依赖 exponent 为 2/3 的分支。

### 符号指数 `(x+y)^n`

若 `n` 是 `Symbol`，它不是普通多项式幂。当前域应返回“非多项式幂/不支持转换”的结构化结果，并保留原始 `Expr.power`。不能生成未定义数量的项，也不能把符号 `n` 当作 `Int`。

未来可单独提供二项式规则，在明确条件下生成带符号组合数的表达式，但那属于 symbolic-function/power rewrite，不属于 `ExactRational` 多项式域。

### 负整数指数

`(x+y)^(-1)` 和 `(x+y)^(-2)` 不是普通多项式。它们属于有理函数/ Laurent polynomial 的潜在输入：

- 普通 `PolynomialDomain` 应拒绝进入；
- 一般 AST simplification 可以保持为 `power(base: ..., exponent: .integer(-1))` 或显示为倒数；
- 只有未来的 `RationalFunctionDomain`/Laurent domain 才能接管；
- 不能通过把负指数截断或展开成有限多项式来“近似处理”。

如果底数是非零标量，标量负幂可以在数值/系数域内单独计算；如果底数含变量，则必须保留定义域条件（分母不为零）。

### 分数指数

`(x+y)^(1/2)`、`(x+y)^(3/2)` 不是普通多项式。它们可能与 `sqrt(x+y)` 等价，但涉及实数域、复数域、主值和定义域，不应被 `PolynomialDomain` 强制转换。当前建议：

- 保留为一般 `power` 或函数形式；
- 由未来 radical/power normalizer 在条件充分时处理；
- 不将 `1/2` 当作可接受的单项式指数；
- 不把 `(x+y)^(3/2)` 错误地展开成普通有限多项式。

## 预算模型

当前 `maxDegree` 和 `maxTermCount` 是必要但不充分的保护。建议未来抽象成：

```swift
struct PolynomialBudget: Sendable, Equatable {
    var maxTotalDegree: Int
    var maxTermCount: Int
    var maxVariableCount: Int
    var maxIntermediateTermCount: Int
    var maxExponent: Int
    var maxCoefficientBitWidth: Int?
}
```

建议规则：

- `maxTotalDegree` 控制结果和中间结果的总次数；
- `maxTermCount` 控制最终稀疏项数；
- `maxIntermediateTermCount` 防止乘法合并前的笛卡尔积爆炸；
- `maxVariableCount` 防止输入维度无界增长；
- `maxExponent` 在解析/幂算法入口拒绝异常大指数；
- exact 系数溢出必须与预算超限区分；
- 诊断应说明是“可证明超限”还是“系数运算失败”。

预算属于计算上下文，不应硬编码为 `default2D` 的数学语义。业务调用可以继续提供兼容默认值，但通用 CAS 调用应显式选择预算。

## 从当前实现到目标实现的迁移建议

### 可以保留

- `Expr` 作为 public AST；
- `ExactRational` 的归一化和 checked arithmetic；
- `ExactMonomial` 的符号键与幂合并思想；
- `ExactPolynomial` 的稀疏映射、零项删除、加法/乘法/幂；
- `PolynomialExpansionOptions` 的用户可控预算意图；
- `expandExactly` 的 exact/approximate 边界；
- 现有 derivation steps 和结构化 diagnostics。

### 应逐步抽象

1. 把 `ExactMonomial` 重命名/演进为泛化的 `PolynomialTerm<Variable>`。
2. 把 `ExactPolynomial` 的 `ExactRational` 替换为 `CoefficientDomain` 参数。
3. 用 `PolynomialBudget` 替代分散的 `maxDegree`/`maxTermCount` 检查，同时保留兼容初始化器。
4. 把 `Expr -> Polynomial` 的分类逻辑拆为转换器，明确变量身份和系数策略。
5. 让 `PolynomialExpander` 通过域算法处理所有非负整数幂，删除 `QuadraticPolynomial2D` 中按次数的 `switch` 作为通用路径。
6. 保留 `QuadraticPolynomial2D` 作为兼容适配器，最终只负责 `PolynomialDomain<ExactRational>`/数值结果与 `QuadraticForm2D` 之间的转换。
7. 用属性测试或参数扫描验证交换律、结合后的同类项合并、变量置换一致性以及幂的通用性。

### 不应做的迁移

- 不把 `x`/`y` 特判复制到 `z`、`t` 等新分支；
- 不为 `n = 2`、`n = 3` 单独增加展开模板；
- 不以 `Symbol.name` 替代完整符号身份；
- 不把参数符号强行解释为 rational coefficient；
- 不将 `.real(Double)` 自动转成 `.rational`；
- 不把负幂、分数幂塞进普通多项式域；
- 不通过提高默认预算来掩盖组合爆炸。

## 现有测试对应的证据与缺口

当前测试已经证明：

- 规范器会展平嵌套加法/乘法；
- 简化器处理零元、单位元、整数折叠和部分幂规则；
- 二次二维展开支持平移圆、共轭乘积、`xy` 项；
- exact 路径支持有理数、有限十进制和同类项收集；
- `x^3` 在默认二次预算下明确失败；
- 未允许变量、函数项、变量分母、近似 real 会得到结构化失败；
- 泛化审计测试明确将负整数幂求导和非整数/符号指数保留在有限边界内。

仍缺少的直接证据包括：

- 通用三变量 `(a+b+c)^3`；
- 同一算法对 `(x+y)^2`、`(x+y)^3`、`(x+y)^10` 的参数化测试；
- 符号身份相同/不同 namespace 的区分测试；
- 中间项数峰值预算测试；
- repeated squaring 与线性幂算法的等价性测试；
- symbolic coefficient domain 的明确失败/未来接口测试。

这些是下一阶段测试任务，不应在本提案中通过修改生产代码补齐。

## 推荐优先级

### P0：域边界和抽象稳定

- 保持 `Expr` 只作为 AST；
- 引入 `PolynomialBudget` 语义；
- 明确 `Symbol` 全身份匹配；
- 将 `ExactPolynomial` 的算法职责记录为域原型；
- 为非负整数幂建立统一算法入口和预算诊断。

### P1：通用 exact rational polynomial

- 实现泛化 `PolynomialTerm`/`PolynomialDomain`；
- 支持任意变量集合和任意预算内的非负整数次数；
- 用 repeated squaring 支持 `(x+y)^n`；
- 统一 `Expr` 转换器和稳定输出；
- 将二维二次型改为适配器，而非核心表示。

### P2：更大 CAS 域

- symbolic coefficient polynomial；
- rational function/Laurent domain；
- radical/algebraic coefficient domain；
- 与 rewrite engine 的条件和域选择集成。

## 最终建议

当前系统不需要替换 `Expr`。最小而长期可行的方向是：保留 `Expr` 作为语法/语义树，把 `ExactPolynomial` 提升为参数化稀疏代数域，并以 `ExactRational` 作为第一个明确的系数实现。`QuadraticPolynomial2D` 应冻结为兼容层，不能继续承担泛化目标。

这样，未来的 `(x+y)^n` 可以由同一个“转换 → 预算检查 → 域内幂运算 → 稳定回写”的流程处理；而符号指数、负幂和分数幂则能在边界上被正确保留，等待各自的有理函数或幂/根号域，而不是被错误地归入普通多项式。

