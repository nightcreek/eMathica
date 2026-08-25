# CAS Capability Audit Report

审计日期：2026-07-25  
范围：`SharedLibraries/EMathicaMathCore` 当前工作树；同时核对 `eMathica` 的文档和调用边界。  
性质：只读审计与分析；本报告新增文档，不修改 CAS 生产实现。

## 结论摘要

当前系统已经是一个基于 `Expr` 的“局部 CAS 核心”，不是仅针对单个样例的计算器，也不是完整通用 CAS。

- 已有真实语义表达式树、规范化/简化、结构化 CAS dispatcher、精确有理数、稀疏多项式、部分方程求解、递归求导、函数注册和精确/近似/未求值边界。
- 求导是最接近通用递归规则系统的能力；当前整数幂、有理常指数、常量实指数路径具有明确域条件。
- 多项式展开是“有限域内的通用算法”：内部使用稀疏单项式/有理系数模型，但默认 dispatcher 仍采用二维、二次、项数受限配置。
- 因式分解是明确的有限切片：差平方模板 + 一元二次有理根路径，不应称为完整 factorization。
- 方程求解是线性/二次专用算法与旧数值路径的组合；`x^3-1=0`、一般符号系数方程尚无通用求解器。
- 三角/对数目前有数值求值和求导规则，但没有统一的符号恒等式重写系统；`sin(x)^2+cos(x)^2` 不会由当前简化器一般化为 `1`。

总体判定：**架构方向正确，但在进入更多 CAS 功能前，应先完成“通用规则/多项式域/条件语义/能力边界”收口。**

## 1. Current Capability Matrix

评级含义：

- **High**：算法对其声明域是递归/代数性的，不依赖固定变量名或单个案例。
- **Medium**：有数学抽象，但存在固定次数、变量集合、系数域或预算限制。
- **Low**：固定模板、局部识别或仅有数值路径。
- **N/A**：当前没有对应通用能力。

| Feature | Current Support | Implementation | Generality | Evidence / Boundary |
|---|---|---|---|---|
| Expr 表达系统 | 支持 | `Expr` 覆盖数值、符号、加乘幂、函数、关系、piecewise、向量/矩阵、定义和 unknown | High | `SemanticCore/Expr.swift:8-38`；语义节点与编辑/显示树分离 |
| Expression normalization | 支持局部规范化 | 递归规范化、加法/乘法扁平化、单元素收缩 | Medium | `CASCore/ExpressionNormalizer.swift:4-72`；不做交换律排序、同类项合并或固定点重写 |
| Addition simplification | 支持有限规则 | 去零、整数常量相加、空和/单项收缩 | Medium | `ExpressionSimplifier.swift:171-240`；`x+x` 不会一般合并为 `2*x` |
| Multiplication normalization | 支持有限规则 | 去一、零吸收、整数常量相乘、扁平化 | Medium | `ExpressionSimplifier.swift:242-318`；`x^a*x^b` 不会一般合并为 `x^(a+b)` |
| Power simplification | 支持 `u^1`；`u^0` 需已证明 `u != 0` | 条件化简规则，未实现一般幂代数 | Medium | `ExpressionSimplifier.swift:61-86`；负幂、分式幂、幂乘法仍保留结构 |
| Rational reduction | 支持 | `ExactRational`/fraction reducer，保持 exact 语义 | High（声明域内） | 整数/有理数可约分；近似 `Double` 不自动转 exact |
| Polynomial expansion | 支持受限通用展开 | `ExactPolynomial` 稀疏单项式模型；递归加法、乘法、非负整数幂 | Medium | `PolynomialExpander.swift:310-465`、`ExactPolynomial.swift:41-139`；默认 `maxDegree=2`、变量为 x/y、项数受限 |
| General distributive expansion | 支持有限多项式域 | 多因子逐个乘法并合并单项式 | Medium | `(a+b)(c+d)` 只有在符号进入 `allowedVariables` 且系数域满足时成立；不是字符串 case matching |
| Like-term collection | 支持 exact polynomial 路径 | 单项式键为 `[Symbol:Int]`，系数为 `ExactRational` | Medium | 任意变量理论上可由 options 允许；默认 CAS 入口仍限制 x/y/二次 |
| Factorization | 支持有限切片 | 差平方模板；一元二次且有理根的 exact factorization | Low/Medium | `ExactFactorizer.swift:13-106`；`x^4-1`、一般参数系数、多变量高次不支持 |
| Derivative | 支持递归求导与结构化条件 | `SymbolicDifferentiator` + `DifferentiationContract`；加法、乘法、链式法则、函数规则、幂规则 | High（受域限制） | `DifferentiationContract.swift:772-1033`；不是只针对指数 2 |
| Integer power derivative | 支持任意可表示整数常指数 | `n*u^(n-1)*u'`；零/负整数幂要求底数非零 | High | `DifferentiationContract.swift:779-834` |
| Rational power derivative | 支持规范有理常指数 | 奇偶分母域分析，区分 invalid 与 nondifferentiable | High（实数域声明内） | `DifferentiationContract.swift:837-953`；`x^(1/2)` 与 `x^0.5` 不应合并 |
| Constant real power derivative | 支持部分常量实指数 | exact symbolic / approximate real 分流，要求底数 > 0 | Medium/High | `DifferentiationContract.swift:956-1033`；变量指数 `x^n` 不属于当前常量指数契约 |
| Function handling | 数值函数较广，符号变换有限 | `MathFunctionRegistry` 统一名称/别名/arity/domain；`ExprEvaluator` 数值求值；求导 switch | Medium | `MathFunctionRegistry.swift`、`ExprEvaluator.swift`；无统一 function rewrite table |
| Trig identity simplification | 未实现 | 仅有数值求值与部分求导规则 | Low | `sin(x)^2+cos(x)^2` 当前没有恒等式规范化路径 |
| Log transformation | 部分支持 | `ln`/`log`/`logBase` 的数值域和求导规则 | Low/Medium | 没有一般 `ln(ab)=ln(a)+ln(b)` 或 `log(a^b)=b log(a)` 的条件重写 |
| Linear equation solving | 支持 | exact linear relation solver + legacy linear path | High（线性域内） | `EquationSolver.swift:137-161`、`LinearRelationSolver.swift` |
| Quadratic equation solving | 支持 | exact discriminant/quadratic formula；部分旧 Double 路径 | Medium/High（单变量二次） | `ExactQuadraticEquationSolver.swift:8-117` |
| Polynomial equation solving | 未形成通用能力 | solver dispatcher 只自动尝试线性/二次；部分 exact root helper | Low | `EquationSolver.swift:94-132`；三次及一般高次没有统一根算法 |
| Symbolic-coefficient quadratic | 受限/通常不支持 | exact quadratic 模型要求 exact rational coefficient | Low/Medium | `a*x^2+b*x+c=0` 的 `a,b,c` 不是当前 exact polynomial coefficient domain |
| Numeric evaluation | 支持 | `ExprEvaluator` 为 Double 实值求值，含结构化 issue | High（数值域内） | 支持 arithmetic、sqrt、log、trig 等；非数值表达式不能直接求值 |
| Exact/approximate boundary | 支持 | `CASValue.exact/approximate/unevaluated` 与 `CASEvaluationResult` | High | `CASCore/CASEvaluation.swift:3-8,79-106`；不会把 decimal 自动当 rational |
| Environment / variable handling | 支持并在加强 | `CASEvaluationEnvironment` 支持 Symbol identity、name fallback、ambiguity；请求显式传入环境 | Medium/High | `CASOperation.swift:109-115`；legacy `EvaluationEnvironment` 仍是 Double/name 路径 |
| CAS dispatcher | 支持统一边界 | `CASOperationKind` + typed `CASOperationResult`，分派到现有专用算法 | Medium | `CASOperation.swift:3-14,62-75,78-115`；统一入口不等于内部算法已通用 |

## 2. Generality Tests and Expected Outcomes

以下判断基于当前实现的声明域、源码分支和现有测试；不是把显示字符串当作数学结果。

### 2.1 `(x+y)^n`

| Input | Current result classification | Reason |
|---|---|---|
| `(x+y)^2` | 支持，默认 exact expansion 域内 | 默认 `maxDegree=2`，且 x/y 是默认变量 |
| `(x+y)^3` | 默认入口拒绝；自定义 `maxDegree>=3` 时可进入 exact polynomial 路径 | 算法不是固定 `2` case，但公开默认 contract 是二维二次预算 |
| `(x+y)^10` | 需要自定义更高预算；默认拒绝 | 有限稀疏多项式可以重复乘法，但有 degree/term budget，不是无界任意次数 |
| `(x+y)^n`，n 为符号 | 不支持展开 | polynomial parser 只接受非负整数 exponent；不能生成符号二项式系数 |
| `(x+y)^(-1/-2)` | 保持幂/拒绝展开 | polynomial expansion 明确要求非负整数幂；不会错误地把有理函数展开为多项式 |
| `(x+y)^(1/2)`、`^(3/2)` | 不支持 polynomial expansion | 非整数幂不属于多项式域；应保留为 power 或由单独根式算法处理 |
| `(x+y)^a` | 保持/拒绝展开 | 符号指数不是多项式指数，不应被错误求值 |

判断：当前展开器具有**有限域内的通用多项式算法**，不是仅有 `(x+y)^2` 特判；但它还不是任意次数、任意变量、任意系数和符号指数的通用展开器。

### 2.2 多变量和乘积

- `(a+b+c)^3`：默认入口会因变量白名单/次数预算拒绝；若通过 options 允许变量并提高 degree/term budget，exact sparse model 的方向可以表示多变量单项式。
- `(x+y+z)^n`：当前没有符号 `n` 的二项式/多项式系数生成器。
- `(a+b)(c+d)`：抽象上是逐因子分配，而不是单个 case matching；当前公开默认配置通常不接受 a/b/c/d。
- `x+x`、`2*x+3*x`：一般 simplifier 不做同类项合并；进入 exact polynomial expander 且变量/系数符合时才由稀疏多项式模型合并。
- `x*x*x`：simplifier 不把重复因子压成 `x^3`；polynomial path 可以识别乘积的总幂次，但输出属于 expansion 结果而非通用乘法规范规则。
- `x^a*x^b`：没有一般幂指数相加规则，因为这需要适用域/底数非零等条件模型。

## 3. Hard-coded and Pattern-only Findings

### 明确属于固定模板的实现

1. `ExactFactorizer` 的第一条路径只识别差平方 `a²-b²`。
2. `ExactQuadraticModel`/`ExactQuadraticEquationSolver` 只覆盖单变量二次结构。
3. `PolynomialExpansionOptions.default2D` 固定 x/y、二次和 16 项预算；这属于产品默认配置，不是数学上任意多项式域。
4. 旧 `AlgebraExpression`/`AlgebraEvaluator` 仍是另一套字符串/Double 代数路径，函数和精度边界与 `Expr` 路径不完全一致。

### 不应误判为硬编码的实现

1. `Expr` 的递归求导不依赖变量名 x；测试已覆盖不同变量名和多组整数指数。
2. `ExactMonomial` 使用 `Symbol` 到整数幂的映射，表达上不是只写死 x/y；限制主要来自 options 和调用边界。
3. `CASOperationDispatcher` 是真实的 typed dispatcher；它只是把多个有限算法统一到一个请求/结果边界，不会自动提升算法的数学覆盖范围。

## 4. Architecture Review

当前实际形态更接近：

```text
Expr semantic tree
        |
ExpressionNormalizer
        |
ExpressionSimplifier + AssumptionSet
        |
CASOperationDispatcher
   /       |        \
polynomial  derivative  solver/factor/evaluator
 algorithms  contract   specialized algorithms
        |
typed result + steps + diagnostics + conditions
```

因此不能再描述为纯粹的 `Input Pattern -> Special Case Handler`。但内部仍存在两类结构性问题：

- `ExpressionSimplifier` 是递归 `switch` 和局部规则集合，没有可组合的 `RewriteRule`、模式变量、条件规则、优先级、固定点和复杂度预算。
- 专用算法没有共享一个正式的 coefficient domain / polynomial capability contract；默认配置把产品二维图形需求和通用 CAS 多项式能力混在一起。
- `Expr` 与旧 `AlgebraExpression` 并存。前者是 CAS 语义主模型，后者仍服务 Plane 的部分输入/分析链路，造成函数、精度、错误和变量身份语义分裂。
- `CASEvaluationEnvironment` 已建立 exact/approximate/unevaluated 语义边界，但 legacy `EvaluationEnvironment` 仍以 `Symbol -> Double` 为中心。
- 求导已有结构化 `AssumptionSet`、domain/differentiability 分离；其他简化/因式分解/求解路径仍需要同等级的条件和验证模型。

### 应保留

- `Expr` 作为语义树；
- `ExactRational`、`ExactPolynomial`、`ExactMonomial`；
- `CASOperationRequest/Result` 的 typed boundary；
- `AssumptionSet`、`DomainConditionSet` 和 derivation steps；
- 旧数值 evaluator 作为明确的 approximate backend，而不是 CAS 真值模型。

### 应抽象或重构

- 通用 rewrite engine 与 canonical ordering；
- 可配置 polynomial coefficient domain、变量身份和预算；
- 统一 `Expr`/`AlgebraExpression` 适配边界，逐步减少重复语义 AST；
- solver/factorizer 的 capability registry 和 structured verification；
- 从字符串 conditions 迁移到可计算条件表达式。

## 5. Missing Mathematical Foundations

### P0 — 先收口基础语义

1. 通用、条件感知的 rewrite engine：规则、模式、适用条件、优先级、固定点/预算。
2. 正式 polynomial domain：变量 identity、系数域（整数/有理/符号系数/代数数）、次数与项数 budget。
3. 统一 exact / approximate / unevaluated / unsupported 结果契约，并让所有变换保留条件。
4. 保证 `u^0`、约分、跨分母和乘零等规则不丢失定义域条件。

### P1 — 扩展代数闭包

1. 通用多变量任意非负整数幂展开，包括预算可控的二项式/多项式系数生成。
2. 同类项、幂乘法、分式约分与通分的条件化规则。
3. 从差平方/二次模板升级为按系数域声明的多项式因式分解。
4. 统一一元多项式求解链：系数抽取、平方自由分解、根隔离/精确根表达、代回和增根检查。

### P2 — 高级函数与微积分

1. 条件化三角/对数恒等式 rewrite。
2. 分支和定义域感知的复合函数变换。
3. 积分、极限、级数、Taylor/局部展开等独立能力层。
4. 复数和代数数执行模型，不把 `Double` 强行作为唯一真值域。

## 6. Recommended CAS Roadmap

### Current：稳定边界

- 冻结当前能力声明：局部 CAS、有限 polynomial、线性/二次 solver、结构化求导和数值执行。
- 对外区分 `DifferenceOfSquaresRewriter`、`QuadraticFactorizer` 等具体能力，避免泛称 `factor` 造成完整性误解。
- 将 default2D 看作 Plane/图形预算，不把它当作 CAS 数学上限。

### Symbolic Core：统一语义

- 以 `Expr` 为唯一 CAS 语义树；保留 `AlgebraExpression` 作为输入兼容适配器。
- 建立 canonical ordering、结构哈希/比较、rewrite rule contract、condition propagation 和复杂度预算。
- 统一 Symbol identity、namespace、role 和环境解析，禁止仅按 name 的隐式混淆。

### Algebra System：多项式与有理式

- 把稀疏多项式模型提升为可配置公开内核，支持任意有限变量、系数域和预算。
- 实现通用展开/收集/幂规则，再实现分式归一化、因式分解和 round-trip verification。
- solver 通过 polynomial normal form 消费同一个代数内核，而不是维护线性/二次独立抽取器的长期分叉。

### Advanced CAS：条件微积分和高等结构

- 在已稳定的条件语义上扩展函数恒等式、积分、极限、级数和复数域。
- 每项新能力必须同时提供：适用数学域、失败/未决定状态、精确性边界、结构化推导步骤和独立 property tests。

## 7. Validation Evidence

- 当前源码检查覆盖：`Expr`、normalizer、simplifier、canonicalizer、polynomial expander、exact factorizer、differentiation contract、equation solver、function registry、evaluator、CAS dispatcher 和 environment。
- `swift test` 在 `SharedLibraries/EMathicaMathCore` 完成构建并通过；输出显示 Swift Testing 共 425 个测试通过。
- 重点审计测试：`CASMathematicalGeneralityAuditTests` 3/3、`CASOperationDispatcherTests` 21/21、`CASOperationIntentBridgeTests` 12/12、`CASOperationPresentationTests` 7/7；均通过。
- 现有测试通过只证明声明域内的回归，不证明系统对任意 AST、任意函数恒等式或任意方程完备。

## 8. Final Assessment

当前系统的正确描述是：

> **以 `Expr` 为核心、具有结构化条件和精确数值边界的局部 CAS；求导和有限多项式算法已有真实泛化能力，但因式分解、方程求解、函数恒等式和统一重写仍处于受限或模板阶段。**

下一阶段优先级不应是继续堆叠更多固定案例，而应先完成 P0 的 rewrite、coefficient domain、condition propagation 和能力边界，然后再以共享多项式内核扩展展开、因式分解和求解。
