# Rewrite Engine Testing Plan

> Agent 5 — Rule Coverage and Testing
>
> 本文是 Rewrite Engine Foundation Phase 的测试设计文档。它只审查现有行为并定义未来测试，不引入未确定的 Swift API，也不修改 `SharedLibraries/EMathicaMathCore` 的测试或生产代码。

## 1. Scope and evidence baseline

审查范围：

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/Expr.swift`
- `.../CASCore/ExpressionNormalizer.swift`
- `.../CASCore/ExpressionSimplifier.swift`
- `.../CASCore/CASOperation.swift`
- `.../CASCore/PolynomialExpander.swift`
- `Tests/EMathicaMathCoreTests/CASCoreTests.swift`
- `Tests/EMathicaMathCoreTests/CASOperationDispatcherTests.swift`
- `Tests/EMathicaMathCoreTests/PolynomialExpanderTests.swift`
- `Tests/EMathicaMathCoreTests/CASMathematicalGeneralityAuditTests.swift`

当前可确认的事实：

1. `Expr` 是结构化、递归、`Hashable/Equatable` 的表达式树，包含 `add([Expr])`、`multiply([Expr])`、`power(base:exponent:)`、`function`、关系和方程等节点。测试应直接构造 `Expr`，不得通过字符串或 LaTeX 比较规则。
2. `ExpressionNormalizer` 递归处理子表达式、扁平化嵌套加法/乘法，并折叠单元素容器；它目前不负责交换律排序、同类项合并或幂合并。
3. `ExpressionSimplifier` 递归后执行加法/乘法的扁平化、整数常量折叠、加法零元、乘法一元/零元、整数幂的 `a^1`；`a^0` 受非零假设约束，未知底数不会直接变成 `1`。它目前没有通用的 `x+x -> 2x` 或 `x*x -> x^2` 规则。
4. `CASOperationDispatcher` 已提供结构化的 `.simplify` 与 `.expand` 操作边界，但尚未注入独立 Rewrite Engine。
5. `PolynomialExpander` 当前通过 `QuadraticPolynomial2D` 工作：默认 `maxDegree=2`、`maxTermCount=16`、变量集合为 `x/y`。它支持二维二次展开与有限同类项收集，明确拒绝三次幂、非允许变量、函数项和含变量分母。

## 2. Test architecture after the API is available

建议新增独立文件：

```text
SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/RewriteEngineTests.swift
```

测试只依赖最终公开的 Rewrite Engine API。由于本阶段 API 尚未确定，以下使用概念接口表示，不应照抄成当前 Swift 代码：

```swift
let result = engine.rewrite(expression, context: context)
```

测试分层：

| 层 | 目的 | 断言重点 |
| --- | --- | --- |
| Rule contract | 单条规则的匹配、替换、条件 | 结构等价、条件未满足时保持原式 |
| Engine convergence | 多条规则迭代 | 结果稳定、不会在规则间循环 |
| Canonical input | 规范化输入 | 同构排列得到相同结构或相同规范表示 |
| Domain boundary | 不安全变换不发生 | `x^0`、负幂、分式幂和符号指数保留或返回条件状态 |
| Dispatcher integration | 与 CASOperation 接入 | typed result、steps、diagnostics 不丢失 |

推荐使用 `Expr` 的 `Equatable` 做结构断言；如果最终规范化器允许多个数学等价表示，则额外断言 canonical representation 或结构化证明步骤，不使用字符串相等替代数学语义。

## 3. Required rule coverage

### 3.1 Basic algebra

每个案例应至少验证：输入、预期表达式、是否产生一步或多步规则记录、再次 rewrite 是否不变。

| Case | Input | Expected result | Current baseline | Future rule ID suggestion |
| --- | --- | --- | --- | --- |
| Additive identity | `x + 0`, `0 + x` | `x` | 已由 `ExpressionSimplifier` 支持 | `add-zero` |
| Multiplicative identity | `x * 1`, `1 * x` | `x` | 已支持 | `multiply-one` |
| Power one | `x^1` | `x` | 已支持 | `power-one` |
| Additive zero result | `0 + 0` | `0` | 已支持常量/空项折叠 | `add-constants` |
| Multiplicative zero | `x * 0` | `0` | 已支持 | `multiply-zero` |
| Repeated addition | `x + x` | `2*x` | 当前不支持通用同类项合并；PolynomialExpander 的 exact 路径已有受限收集 | `collect-like-terms` |
| Repeated multiplication | `x * x` | `x^2` | 当前 `ExpressionSimplifier` 不支持；PolynomialExpander 可在多项式展开路径产生等价二次项 | `combine-powers` |

`x+x` 与 `x*x` 必须分别验证：规则不能只识别字面上的两个 `x`；应在规范化后支持任意相同结构的项/因子，例如 `u+u`、`u*u`，并明确系数、零元和非整数幂的条件。

### 3.2 Power and domain boundaries

以下用例是防止 Rewrite Engine 过度求值的边界门：

| Case | Expected behavior |
| --- | --- |
| `(x+y)^2` | 若走通用 polynomial domain，得到 `x^2 + 2*x*y + y^2`；若当前引擎尚未迁移 polynomial expansion，应返回明确 unsupported/bounded result，而非部分错误展开 |
| `(x+y)^3` | 目标能力是 `x^3 + 3*x^2*y + 3*x*y^2 + y^3`；当前 `PolynomialExpander` 默认路径应记录次数超限，不应假装支持 |
| `(x+y)^n` | `n` 为符号时保持 `power(add(...), n)`；不得把符号指数当作固定整数，也不得生成不完整二项式 |
| `(x+y)^(-1)` / `^(-2)` | 保持为负幂或分式语义；不得按多项式分配为有限和 |
| `(x+y)^(1/2)` / `^(3/2)` | 保持幂/根表达式，除非有明确域条件和独立 radical rule；不得进入整数多项式展开 |
| `a^m * a^n` | 只有在最终 RewriteContext 能表达适用域/底数条件时才合并为 `a^(m+n)`；本阶段至少要有“未满足条件保持不变”的测试 |

特别要求：`x^0 -> 1` 不能用无条件断言覆盖现有语义。当前测试已经证明未知底数的 `x^0` 保持不变；未来规则应在 proven-nonzero context 下断言 `1`，在 unknown context 下断言 unchanged，在 proven-zero/invalid context 下断言 domain diagnostic 或 invalid result。

### 3.3 Generalization matrix

RewriteEngineTests 应采用参数化/表驱动方式，避免只添加固定公式的 special case：

| Dimension | Minimum matrix |
| --- | --- |
| Variable names | `x`, `u`, `theta`；不得把规则绑定到 `x/y` |
| Additive arity | 2 项、3 项、嵌套 `add` |
| Multiplicative arity | 2 因子、3 因子、嵌套 `multiply` |
| Coefficients | `1`, `2`, `-1`, exact rational |
| Power exponents | `0`, `1`, `2`, `3`, negative integer, rational, symbol |
| Operand order | `x+y`/`y+x`、`x*y`/`y*x` |
| Nested operands | `u+v`、`sin(u)` 或其他结构化 Expr（仅验证结构匹配，不要求函数恒等式） |

通过标准是“规则由 Expr 结构和上下文决定”，而不是“输入字符串命中某个案例”。

## 4. Existing behavior and migration assertions

在 Rewrite Engine 接入期间，新增测试不得把旧行为悄然改成更强的行为。建议保留以下兼容性断言：

1. `ExpressionSimplifier` 现有 `CASCoreTests` 全部保持通过，尤其是加法/乘法单位元、`x^1`、未知底数 `x^0`、有理数约分和 derivation step contract。
2. `PolynomialExpanderTests` 的二维二次 golden output 保持完全相同，包括项结构和 exact rational 系数；不得以“更规范”的输出顺序破坏现有 extractor/solver 预期。
3. 现有 `CASOperationDispatcherTests` 继续验证 `.simplify`/`.expand` 的 typed result、steps、diagnostics 和 Codable round trip。
4. 如果新引擎只作为 facade 或 opt-in path 接入，必须增加 parity 测试：对旧路径仍在范围内的输入，新路径结果与旧路径一致；超出旧范围的输入则验证显式 unsupported/bounded outcome。
5. 测试应区分 `unchanged`、`unsupported`、`invalid` 和成功变换，不能用“非 nil”掩盖规则未执行。

## 5. Graph and Formula regression gates

Rewrite Engine 位于 MathCore 内部，不能改变 Graph intent 或 Formula display 的边界。测试分为包内门和跨包门：

### 5.1 Graph gate

执行 `EMathicaMathCore` 全量测试，并保留现有 Graph/Sampling 覆盖。重点回归：

- `GraphIntent` 的 explicit/implicit/parametric/piecewise intent 仍能构造；
- `GraphIntentSampler2D` 对既有表达式/intent 仍产生非空、有限且满足既有断言的采样结果；
- 需要展开的圆/二次曲线 golden 测试仍通过，尤其是 `SamplingCoreTests` 中使用 expanded circle intent 的案例；
- Rewrite Engine 不直接修改 `GraphIntent`、采样策略或变量环境。若 graph consumer 需要规范式，应通过明确 adapter，而不是改变 `Expr` 的展示/语义节点。

推荐门：

```sh
cd /Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathCore
swift test
```

### 5.2 Formula gate

本次只读范围内未发现 FormulaDisplay/MathInput 测试属于 `EMathicaMathCore` target；因此不能用 MathCore 单元测试声称 Formula 回归已覆盖。接入完成后应运行现有 FormulaDisplayKit 与 MathInputKit 测试，并验证：

- 公式输入/AST lowering 不依赖 Rewrite Engine 的字符串输出；
- FormulaDisplay 仍消费 display bridge/prepared content，不直接消费内部 rewrite steps；
- 同一 `Expr` 的 rewrite 不改变排版节点语义、根号/分数/幂的显示结构边界；
- Formula parsing、serialization 和 display golden tests 全部通过。

建议至少执行项目现有的 FormulaDisplayKit、MathInputKit 测试 target；具体 scheme/destination 以当前工程可用配置为准。若环境不能运行 UI/Simulator 测试，应把它报告为环境阻塞，而不是把 MathCore `swift test` 当作 Formula 通过证明。

## 6. Proposed future test names

API 稳定后可落地为如下测试名；名称描述数学契约，不绑定实现类名：

```text
rewrite_addZero_isStructuralAndIdempotent
rewrite_multiplyOne_isStructuralAndIdempotent
rewrite_powerOne_preservesBaseStructure
rewrite_repeatedAddition_collectsLikeTerms
rewrite_repeatedMultiplication_combinesEqualFactors
rewrite_powerZero_requiresNonzeroAssumption
rewrite_integerBinomialSquare_usesPolynomialDomain
rewrite_integerBinomialCube_usesPolynomialDomain
rewrite_symbolicExponent_remainsUnevaluated
rewrite_negativeExponent_doesNotEnterPolynomialExpansion
rewrite_rationalExponent_doesNotEnterIntegerPolynomialExpansion
rewrite_ruleApplication_reachesStableFixpoint
rewrite_ruleSet_doesNotCycle
rewrite_operandPermutation_hasCanonicalResult
rewrite_unknownFunctionStructure_isNotStringMatched
dispatcher_rewrite_preservesTypedDiagnosticsAndSteps
graphIntentRegression_preservesExistingSamplingContracts
formulaBoundaryRegression_keepsDisplayAndInputAdaptersIndependent
```

其中 `rewrite_ruleSet_doesNotCycle` 应使用有限步数/visited-expression guard；测试失败时要报告循环证据，而不是无限等待。

## 7. Acceptance criteria for this phase

Foundation Phase 的 Rule Coverage 部分可接受的最低条件：

- 新增测试可以直接对 `Expr` 结构和 typed result 做断言；
- `x+0`、`x*1`、`x^1` 在统一入口通过；
- `x+x`、`x*x` 的目标契约已被测试表达，但若 API/规则尚未迁移，应明确标为 pending 或 unsupported，不通过硬编码使其“绿色”；
- `(x+y)^2` 与 `^3` 只有在通用 polynomial domain 准备好后才升级为 success tests；当前应保留 bounded/degree diagnostic 断言；
- `(x+y)^n`、负幂、分式幂、符号指数都有“保持/不错误展开”回归门；
- Graph 全量测试通过；Formula/MathInput 使用其自身 target 做独立回归；
- 不修改 `MathInput`、`FormulaDisplay`、现有 CAS 生产代码或测试代码来完成本测试计划。

## 8. Verification recommendation

本次文档变更本身不需要编译。实施 Rewrite Engine API 后，按以下顺序验证：

1. 在 `SharedLibraries/EMathicaMathCore` 运行 `swift test`，确认现有测试和新增 `RewriteEngineTests` 同时通过。
2. 单独运行新增测试 target/filter，确认 basic rules、domain boundaries、fixpoint/cycle guards 的失败定位清晰。
3. 运行 Graph/Sampling 相关测试，确认二次曲线和采样结果无回归。
4. 运行 FormulaDisplayKit 与 MathInputKit 既有测试；必要时执行 iOS Simulator build/test，确认跨包边界未被 Rewrite Engine 穿透。
5. 若结果只在 `x/y` 或二次默认选项上通过，报告中必须标记为当前有限域，不得称为通用多项式 Rewrite Engine。
