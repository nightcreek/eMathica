# Normalization and Canonical Form Proposal

## 1. Scope and conclusion

本文件是 CAS Rewrite Engine Foundation Phase 的 Agent 3 只读审查结果。审查对象为：

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/ExpressionNormalizer.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/ExpressionSimplifier.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/Canonicalizer.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/ExactPolynomial.swift`
- 相关 `CASCoreTests.swift` 与现有 CAS audit 文档。

本轮不修改 Swift 生产代码、测试、`MathInput` 或 `FormulaDisplay`，只新增本提案文档。结论是：**可以安全规划“递归规范化 + 标量加/乘稳定排序 + 结构相同因子分组”的最小增强，但不应在本 Agent 边界内直接修改现有 `ExpressionNormalizer` 或 `ExpressionSimplifier`。** 原因是排序会改变现有 AST 的顺序契约和 derivation step 的 `before/after` 轨迹，而重复因子折叠还需要明确标量/非交换对象的语义边界。

建议下一次迁移以一个独立、可注入的 canonical-order helper 开始，先让测试和调用方确认顺序，再接入 `ExpressionNormalizer`；不要把完整同类项合并、幂乘法规则或假设敏感规则一起塞入 normalizer。

## 2. Current code facts

### 2.1 `ExpressionNormalizer`

`normalize(_:)` 对所有 `Expr` 递归处理。对 `.add` 和 `.multiply`，当前行为是：

1. 递归 normalize 子节点；
2. 只展开同类嵌套节点；
3. 空加法/乘法分别防御性返回 `0`/`1`；
4. 单项/单因子去掉外层结构；
5. 保留原始操作数顺序。

因此当前已有 structural normalization，但没有：

- 交换律排序：`x+y` 与 `y+x` 不会得到相同 `Expr`；
- 结构化全序比较器；
- 重复乘法因子计数；
- `x*x*x -> x^3`；
- 同类项合并：`x+x -> 2*x`；
- 一般幂合并：`x^a*x^b -> x^(a+b)`。

### 2.2 `ExpressionSimplifier`

`ExpressionSimplifier` 自己再次递归进入 `.add`/`.multiply`，并在私有 `simplifyAdd` / `simplifyMultiply` 中执行：

- 嵌套加法/乘法扁平化；
- 加法零项删除、整数常量相加；
- 乘法零吸收、单位元删除、整数常量相乘；
- 空结构和单元素收缩；
- 幂指数 `1` 简化；
- 幂指数 `0` 的假设敏感处理；
- 其他局部规则，例如双重负号和整数有理数约分。

这些逻辑没有调用 `ExpressionNormalizer` 的排序能力，也没有共享一个正式 canonical form。`simplifyWithSteps` 还会把局部变换记录为 `DerivationStep`，所以把排序或因子分组直接塞入 simplifier 会影响步骤数量、顺序和现有回归断言。

### 2.3 `Canonicalizer` / `CanonicalExpr`

`Canonicalizer.canonicalize` 的流水线是 `ExpressionNormalizer -> ExpressionSimplifier -> toCanonical`。`toCanonical` 将 `Expr.add` / `Expr.multiply` 分别映射到 `CanonicalExpr.sum` / `CanonicalExpr.product`，但没有重新排序；若输入顺序不同，投影结果仍可能不同。

`CanonicalExpr` 是可 `Hashable` 的投影类型，但它不是完整的 `Expr` 语义规范器：tuple、vector、matrix、assignment、functionDefinition 和 chained relation 等节点会降为 `unknown`。因此不能把它直接当作无损 canonical key，也不能通过扩大 `Canonicalizer` 的降级规则来解决加/乘排序问题。

### 2.4 `ExactPolynomial`

`ExactPolynomial` 是内部的稀疏表示：`[ExactMonomial: ExactRational]`。`ExactMonomial` 使用 `[Symbol: Int]` 保存幂，构造时删除零指数；加法和乘法会按相同单项式合并系数，重复乘法通过幂相加进入 monomial。

`toExpr()` 已有局部输出排序：先按总次数降序，再按符号名及指数排列；`sortedPowers` 还考虑 symbol role 和 namespace。这个排序只服务于“精确有理系数多项式转回 Expr”，不能直接复用为任意 `Expr` 的比较器，因为任意 Expr 还包括函数、分式、关系、近似实数、unknown 等节点。

另一个边界是：`ExactPolynomial` 的变量/系数域是受限的，当前不接受任意符号系数或变量分母；它也不是通用 rewrite engine 的替代品。

## 3. Proposed canonical form contract

### 3.1 Normalize 的职责

建议把 `ExpressionNormalizer` 的目标限定为**结构规范化**，而不是完整数学化简：

```text
Expr
  -> recursively normalize children
  -> flatten nested add/multiply
  -> remove only structurally safe empty/single wrappers
  -> canonical-sort scalar add/multiply operands
  -> group only exactly equal scalar multiplication factors
```

以下内容仍属于 simplifier 或 domain algorithm，不应由本阶段 normalizer 承担：

- `x+x -> 2*x`；
- `x^a*x^b -> x^(a+b)`；
- 分式约分；
- 三角恒等式、对数恒等式；
- 因式分解和多项式展开；
- 需要 assumptions 的 `u^0`、负幂或分式幂变换。

### 3.2 Canonical order 的最小设计

不要使用 LaTeX、显示字符串或输入文本匹配。建议新增内部纯函数或独立 value type（名称可由 Agent 2 的最终 API 决定）：

```text
compareForCanonicalOrder(lhs: Expr, rhs: Expr) -> Ordering
```

比较器必须是确定的、递归的、与展示层无关的 total order。建议顺序：

1. 节点 kind rank：numeric literal、constant、symbol、power、function、negate/divide、compound 等；
2. 同 kind 比较 payload；
3. 子表达式按同一 comparator 词典序比较；
4. list 长度作为最终 tie-breaker；
5. `Symbol` 比较必须包含 `name`、`role`、`namespace`，避免同名不同身份碰撞；
6. `real(Double)` 必须先定义 NaN、负零和有限值的排序契约，不能直接依赖不满足全序的浮点 `<`。

排序只应在确认加法/乘法为标量交换运算的节点上启用。当前 `Expr` 没有显式 non-commutative 标记；因此对 matrix、vector、tuple、unknown 或未来可能表示非交换量的节点，安全默认应是保留输入顺序，或由 domain/context 明确授权后才排序。

### 3.3 加法规范化

最小安全行为：

```text
normalize(add([y, x])) == add([x, y])
normalize(add([x, add([z, y])])) == add([x, y, z])
```

排序只改变 operand order，不合并相等项、不折叠符号系数。这样不会偷偷引入 `x+x -> 2*x`，也不会与 Agent 2 的 rewrite rule ownership 冲突。

常量折叠和零项删除当前属于 `ExpressionSimplifier`；如果未来将它们迁入规则引擎，应先保持 normalizer 输出排序稳定，再定义 rule priority 和 derivation ownership。

### 3.4 乘法规范化与重复因子

最小安全目标：对标量表达式，将**结构完全相等**的相邻因子计数并输出整数幂：

```text
normalize(multiply([x, x, x]))
  == power(base: x, exponent: integer(3))

normalize(multiply([y, x, x, y]))
  == multiply([power(base: x, exponent: integer(2)), power(base: y, exponent: integer(2))])
```

推荐算法：

1. 递归 normalize；
2. 展平嵌套乘法；
3. 在标量域内按 canonical order 排序；
4. 对相邻的 `Expr` 做结构等价 run-length encoding；
5. 计数为 `1` 时保留原因子，计数大于 `1` 时生成 `power(base: factor, exponent: .integer(count))`；
6. 对新生成的 power 不再递归应用重复因子折叠，避免循环。

本规则只处理“同一因子重复相乘”，不处理已有 power 的指数相加。例如暂不把：

```text
x^a * x^b
x^2 * x^3
```

统一为一个幂。前者需要一般指数代数和定义域条件，后者虽然在常见标量域成立，也应作为独立 rewrite rule 由 Agent 2/领域算法负责，并明确零、负数和复数语义。

### 3.5 与 `ExpressionSimplifier` 的边界

排序和重复因子折叠应先作为可选 normalization phase 或独立 helper 验证，不要直接复制到 `simplifyAdd` / `simplifyMultiply`。推荐迁移顺序：

```text
old Expr
  -> existing recursive normalize
  -> proposed canonical operand order
  -> optional repeated-factor normalization
  -> existing simplifier
  -> future rewrite engine
```

若最终决定把重复因子折叠定义为 rewrite rule，则 normalizer 只负责排序，Rewrite Engine 负责 `f*f -> f^2`；两者仍需共享同一个 canonical comparator，确保规则输入稳定。

## 4. Why implementation is deferred in this agent

本 Agent 被限定为只新增文档，且 Agent 2 正在建设 Rewrite Engine。直接改 `ExpressionNormalizer` 会产生以下冲突：

1. 现有 `CASCoreTests.normalizerAddFlatten` 与 `normalizerMultiplyFlatten` 断言输入顺序；排序会改变这些测试的 expected AST，需要由主 agent 统一决定迁移策略。
2. `ExpressionSimplifier` 的 derivation steps 目前按局部输入顺序记录；在 normalizer 排序后，`before` 可能与用户输入不再相同，审计轨迹契约需要先定稿。
3. `Expr` 虽然是 `Hashable`，但没有 `Comparable` 或现成无歧义的递归 total order；直接按 `String(describing:)`、序列化或 LaTeX 排序会把实现细节/展示层当成语义。
4. `Expr` 没有显式区分标量、矩阵和非交换对象；无条件应用交换律存在数学语义风险。
5. `ExactPolynomial` 的有序输出只覆盖其受限 exact polynomial domain，不能无条件扩展为所有 Expr 的排序规则。

因此本轮最小安全交付是设计和迁移边界，而非生产实现。主 agent 应在 Agent 2 API 定稿后，将 comparator、domain/context 以及 derivation ownership 一起落地，并补充回归测试。

## 5. Recommended test matrix for the implementation phase

测试应断言结构，不断言渲染文本：

| Category | Input | Expected contract |
|---|---|---|
| Addition order | `add([y, x])` | 与 `add([x, y])` 相同 |
| Nested addition | `add([x, add([z, y])])` | 扁平且按同一顺序排序 |
| Multiplication order | `multiply([y, x])` | 与 `multiply([x, y])` 相同 |
| Repeated factor | `multiply([x, x, x])` | `power(x, 3)` |
| Repeated composite factor | `multiply([add([y, x]), add([x, y])])` | 只有在先 canonicalize 子加法后才允许识别相等 |
| Existing power | `multiply([power(x, 2), x])` | 本阶段可保留为乘积，不要求指数合并 |
| Symbol identity | same name, different role/namespace | 不得错误合并或排序为同一身份 |
| Non-scalar/opaque | matrix/vector/unknown factors | 默认不启用交换排序或因子折叠 |
| Numeric edge | `real(-0)`, `real(NaN)` | 由明确 comparator contract 覆盖，不得依赖浮点偶然顺序 |
| Idempotence | `normalize(normalize(expr))` | 与一次 normalize 结果相等 |
| Regression | existing flatten/empty/single tests | 由主 agent 更新为新 canonical contract 后全量通过 |

特别需要验证：

```text
normalize(normalize(expr)) == normalize(expr)
compare(a, b) == reverse(compare(b, a))
compare(a, a) == equal
```

这些是 Rewrite Engine 终止性和稳定输入的基础，比单个 `x*x*x` 例子更重要。

## 6. Migration plan

### Phase 1: comparator only

- 新增内部 canonical comparator，不改变 public `Expr` API；
- 为 symbol、literal、power、function 和 compound 节点补充结构测试；
- 不接入 simplifier，不产生 derivation step；
- 明确 scalar/domain authorization 和 floating-point edge policy。

### Phase 2: opt-in normalized ordering

- 给 `ExpressionNormalizer` 增加可选 normalization mode，或由最终架构提供新的 `CanonicalOperandNormalizer`；
- 只接入 add/multiply flatten + stable order；
- 更新直接依赖 operand order 的测试和调用方；
- 验证 Graph intent、formula parsing 和 display projection 不受影响。

### Phase 3: repeated scalar factors

- 在排序稳定后接入 run-length grouping；
- 仅生成非负整数 exponent power；
- 为 opaque/non-scalar domain 保留顺序；
- 明确该变换由 normalizer 还是 Rewrite Engine 记录 derivation step。

### Phase 4: domain algorithms

- 由 polynomial domain 负责单项式幂合并、系数聚合和多项式输出；
- 由 Rewrite Engine 负责可组合的 `x^m*x^n`、三角恒等式、对数规则等规则；
- 由 assumptions/context 负责定义域条件；
- 不把这些规则回填成大量 `ExpressionSimplifier` 特例。

## 7. Final recommendation

当前最安全的决策是：**本阶段只接受文档设计，不直接修改规范化实现。** 可迁移的最小数学抽象是“共享递归 canonical comparator + 标量域授权 + 加/乘稳定排序 + 结构相同因子的 run-length grouping”。

`ExactPolynomial` 应继续作为 exact polynomial domain 保留；它已经提供单项式幂聚合和确定性输出的有价值先例，但不应承担通用 Expr canonicalization。`Canonicalizer` 应继续作为投影边界，待完整 canonical form 契约成立后再决定是否复用同一 comparator。`ExpressionSimplifier` 则保持现有 API 和 derivation 语义，逐步把可泛化规则迁移至 Agent 2 的 Rewrite Engine。

## 8. Evidence index

- `ExpressionNormalizer.swift:4-19,21-34`：递归、扁平化、空/单元素收缩，保留输入顺序。
- `ExpressionSimplifier.swift:171-240`：加法局部规则、整数常量折叠和收缩。
- `ExpressionSimplifier.swift:242-319`：乘法局部规则、零/一、整数常量折叠和收缩。
- `Canonicalizer.swift:13-17,33-38`：先 normalize/simplify，再投影 add/multiply/power。
- `ExactPolynomial.swift:5-33,41-67`：单项式幂映射、稀疏项合并和精确有理系数。
- `ExactPolynomial.swift:79-103,114-153`：多项式乘法/幂和有序 Expr 输出。
- `SemanticCore/Expr.swift`：`Expr` 是可递归、可 `Hashable` 的表达树，但没有比较顺序或 scalar/non-commutative 类型标记。
- `Tests/EMathicaMathCoreTests/CASCoreTests.swift`：当前规范化测试明确断言扁平化后的 operand 顺序。

