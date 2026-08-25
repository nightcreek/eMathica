# Polynomial / Rewrite Integration

日期：2026-07-25  
范围：`SharedLibraries/EMathicaMathCore` 只读审查  
约束：本审查未修改 Swift、`CASOperationDispatcher`、`MathInput` 或 `FormulaDisplay`。

## 1. 结论摘要

Polynomial Domain 不应被实现为一组更大的 RewriteRule。两者职责不同：

```text
Expr
  -> Rewrite structural normalization
  -> Polynomial recognition
  -> Polynomial domain operation
  -> Expr lowering
  -> Rewrite canonical normalization
```

推荐的长期边界是：

- Rewrite Engine：递归遍历、扁平化、稳定排序、单位元、已证明安全的局部规则、预算和固定点控制；
- Polynomial Domain：变量/系数识别、稀疏单项式表示、加法、乘法、非负整数幂、同类项合并和多项式预算；
- Evaluation：只处理明确允许的数值节点，不把近似值隐式提升为 exact polynomial；
- Dispatcher：继续做操作路由，不感知具体 pattern、replacement 或 polynomial rule。

当前代码已经体现这条边界：`RewriteEngine` 使用结构化 `Expr` pattern，并由 `RewriteCanonicalNormalizer` 做稳定结构规范化；`ExactPolynomial` 使用 `[Symbol: Int]` 单项式幂和 `ExactRational` 系数；`PolynomialExpander` 仍同时保留固定二维二次的兼容路径。因此，本阶段适合增加 domain adapter / shadow probe，不适合把 polynomial expansion 逻辑塞入 RewriteEngine。

## 2. `(x+x)^2` 推荐流程

### 2.1 输入和预处理

输入应是结构化 AST，例如：

```text
power(
  add([x, x]),
  integer(2)
)
```

第一步调用 Rewrite Engine 的 canonical normalization：

1. 递归规范化两个子节点；
2. 对加法项进行稳定排序和扁平化；
3. 识别完全相同的加法项，得到 `2*x`；
4. 重新检查幂节点，但不由通用 RewriteRule 展开它。

结果是：

```text
power(multiply([2, x]), integer(2))
```

这里的 `x+x -> 2*x` 属于结构化代数规范化/同项规则；它不是针对该公式的特判。

### 2.2 Polynomial recognition

recognizer 检查：

- 指数是已知非负整数 `2`；
- 底数只含允许的 polynomial variables 和 exact coefficients；
- 没有函数、符号指数、变量分母或不受支持的近似系数；
- 当前 `PolynomialBudget` 允许转换。

然后将 `2*x` 转换为稀疏多项式：

```text
{ monomial { x: 1 } : coefficient 2 }
```

注意：转换是一次性的领域边界，不应让 Rewrite Engine 在 AST 和 Polynomial 之间来回重写。

### 2.3 Polynomial operation

多项式域执行通用幂算法：

```text
P^2 = P * P
```

对 `P = 2*x`，结果为：

```text
{ monomial { x: 2 } : coefficient 4 }
```

随后 lowering 为：

```text
4*x^2
```

`P^2` 只是通用 `P^n` 算法在 `n = 2` 的一次调用。不得引入 `if exponent == 2` 的展开分支；同一算法还应覆盖 `(x+y)^3`、`(x+y)^10` 和 `(a+b+c)^3`，只受预算约束。

### 2.4 回写和收尾

回写后的 Expr 只进行一次受限 normalization：

- 合并嵌套加法/乘法；
- 稳定排序；
- 清除安全单位元；
- 保持 `4*x^2` 的 canonical 结构。

不要再次把结果送回一个会把 `x^2` 展开为 `x*x` 的规则集。Rewrite profile 必须规定方向：AST -> domain -> canonical AST，而不是双向等价变换。

## 3. Rewrite 与 Polynomial algorithm 的分界

| 能力 | 所属层 | 原因 |
|---|---|---|
| 递归重建 Expr | Rewrite | 不改变数学域，只整理树结构 |
| 加法/乘法扁平化 | Rewrite normalization | 稳定输入形状 |
| `a + 0 -> a`、`a * 1 -> a` | Rewrite | 局部且可审计的单位元规则 |
| `a^1 -> a` | Rewrite | 局部幂规则 |
| `a^0 -> 1` | Conditional rewrite | 只能在 `nonzero(a)` 已证明时执行 |
| `x+x -> 2*x` | Algebraic normalization / domain adapter | 需要识别相同结构项并生成系数 |
| 多项式加法 | Polynomial Domain | 按单项式键聚合系数 |
| 多项式乘法 | Polynomial Domain | 笛卡尔组合单项式并相加指数 |
| `P^n`，`n >= 0` | Polynomial Domain | 需要精确指数、系数运算和中间预算 |
| 二项式/多项式展开 | Polynomial Domain | 不是有限 pattern 集合 |
| `x^a*x^b -> x^(a+b)` | Future conditional algebra rule | 需要明确底数域、指数域和分支条件 |
| `sin²(x)+cos²(x)` | Future function identity domain | 需要函数身份和恒等式语义 |

尤其不要把 `(a+b)^n` 设计为 RewriteRule：当 `n` 是符号、负整数或有理数时，普通多项式域不适用，规则会被迫承载 domain classification、条件和失败语义，最终形成不可维护的 special-case dispatcher。

## 4. 安全拒绝和保留语义

Polynomial recognizer 的失败不是 Rewrite Engine 的错误。它应返回结构化分类，并保留原始 Expr：

| 输入 | Polynomial action | 结果 |
|---|---|---|
| `(x+y)^3` | accept | 进入多项式幂算法 |
| `(x+y)^10` | accept if budget permits | 进入同一幂算法 |
| `(x+y)^n` | reject as ordinary polynomial | 保持符号幂 |
| `(x+y)^a` | reject | 保持符号幂 |
| `(x+y)^(-1)` | reject from ordinary polynomial domain | 保持负幂/未来 rational-function domain |
| `(x+y)^(1/2)` | reject | 保持 radical/general power |
| `sin(x)` | reject | 保持函数 Expr |
| `x/(x+y)` | reject | 变量分母不能伪装成 polynomial coefficient |

拒绝必须是 non-transforming outcome，而不是把输入错误改写为 `0`、`1` 或部分展开结果。`unknown` 与 `unsupported` 也应和 mathematically invalid 分开；这与现有 exact/approximate 边界和 assumptions-aware `a^0` 语义一致。

## 5. Budget 设计

### 5.1 两种预算必须分开

Rewrite budget 和 polynomial budget 约束不同：

```text
RewriteBudget
  - maxIterations
  - maxRewrites
  - maxVisitedNodes

PolynomialBudget
  - maxDegree
  - maxTermCount
  - maxIntermediateTermCount
  - maxCoefficientBit/Int overflow policy
  - maxEstimatedProducts
```

当前 `RewriteContext` 已有 `maxIterations` 和 `maxRewrites`；当前 exact polynomial path 已有 `maxDegree`、`maxTermCount` 和 checked arithmetic。后续应把这些语义统一到可组合的 context 中，但不应让 Rewrite Engine 复制 polynomial 的 degree/term accounting。

### 5.2 预算检查时机

预算应在以下节点检查，而不是只在最终 `toExpr()` 时检查：

1. recognizer 进入幂节点时，先检查理论次数和指数范围；
2. 每次 polynomial addition/multiplication 后检查实际 term count；
3. 每个中间乘积组合前检查估计乘积数；
4. 系数加乘使用 checked exact arithmetic；
5. lowering 前再次检查结果大小和 Expr node count。

对 `k` 个变量的总次数为 `n` 的齐次多项式，不同单项式的组合上界可用：

```text
binomial(n + k - 1, k - 1)
```

该值只用于预警/拒绝估计；最终仍以合并同类项后的实际项数和中间峰值为准。预算触达时应返回 `budgetExceeded`/对应 diagnostic，并保留原 Expr，不降级为不完整展开。

## 6. Termination 与循环避免

### 6.1 当前 Phase 1 的安全点

当前 `RewriteEngine` 已有：

- 叶到根遍历；
- 每轮后的 canonical normalization；
- `maxIterations`；
- `maxRewrites`；
- replacement 与当前节点相同则跳过。

这些机制能限制错误规则，但不能单独保证一组未来的双向数学变换是良态的。因此 polynomial integration 需要额外的 phase ownership。

### 6.2 单向 pipeline

建议把一次 domain operation 标记为不可重入的阶段：

```text
rewrite-preparation
  -> polynomial-conversion
  -> polynomial-operation
  -> expr-lowering
  -> rewrite-post-normalization
  -> done
```

`polynomial-operation` 不能在同一 run 中再次触发自身。特别要避免以下循环：

```text
x^2 -> x*x          // expansion rule
x*x -> x^2          // canonical factor grouping
```

正确做法是只允许 polynomial domain 在内部表示上完成乘法，并且回写后将幂形式视为 canonical output；不要注册 `x^2 -> x*x` 这类一般 RewriteRule，除非调用者明确请求 display-level expansion profile。

### 6.3 规则方向和 fixed point

每条可迁移规则都应满足至少一个单调性条件：

- AST canonical order 变小；
- 结构节点数下降；
- 规则 phase 向前推进；
- domain conversion 完成后不回到同一 domain adapter。

`P^n -> expanded Expr` 是 domain operation，不应与 `expanded Expr -> P^n` 作为两个 RewriteRule 互相竞争。引擎仍需保留 expression equality/fingerprint 检查和硬 budget，作为最后防线，而不是把 budget 当作正常控制流。

## 7. Shadow mode 接入方案

### 7.1 目标

在不修改 `CASOperationDispatcher` 的情况下验证新 polynomial pipeline 与旧 simplify/expand 路径的差异。shadow mode 不改变主结果，不向 UI 暴露新结果，不改变 `MathInput` 或 `FormulaDisplay`。

### 7.2 推荐入口

新增的内部/诊断 facade（未来实现时）可接受：

```text
PolynomialShadowProbe.probe(
  expression: Expr,
  rewriteContext: RewriteContext,
  polynomialContext: PolynomialContext
) -> PolynomialShadowObservation
```

调用顺序：

```text
input Expr
  -> new RewriteEngine pre-normalization
  -> recognition
  -> polynomial operation if accepted
  -> lower + post-normalization
  -> compare with existing PolynomialExpander / Simplifier result
```

probe 应只在测试、诊断或显式 feature flag 下调用；默认返回旧路径结果。观察值至少记录：

- input fingerprint；
- old result / new candidate result；
- recognition classification；
- applied rewrite rule IDs；
- polynomial degree/term count；
- budget status；
- exact/approximate mode；
- mismatch category。

不得记录或比较 LaTeX 字符串作为数学身份；比较应基于 `Expr`，必要时基于明确的 canonical Expr fingerprint。

### 7.3 差异分类

shadow mismatch 应分类而不是直接覆盖旧结果：

1. `sameExpr`：候选结果与旧结果一致；
2. `sameMathDifferentForm`：需要未来等价证明/规范化策略；
3. `newAcceptedOldRejected`：候选域边界扩大；
4. `oldAcceptedNewRejected`：兼容性回归风险；
5. `budgetDifference`：预算不同导致的拒绝；
6. `semanticBoundaryDifference`：exact/approximate、assumption 或 domain 条件不同；
7. `diagnosticDifference`：结果未变但错误分类不同。

只有在 `sameExpr`、边界条件一致、预算可解释且回归门通过后，才可考虑将某个 profile 从 shadow promotion 到 opt-in。不能因为候选结果“看起来更展开”就覆盖旧路径。

### 7.4 不修改 dispatcher 的接入位置

当前 `CASOperationDispatcher` 持有 `ExpressionSimplifier` 和 `PolynomialExpander`，并按 `CASOperationKind` 路由。Phase 1 shadow mode 不应改变这些依赖或分支。可选的无侵入位置按优先级为：

1. `EMathicaMathCore` 测试中的直接 probe；
2. CAS audit/diagnostic harness；
3. 既有 operation facade 外的内部 instrumentation；
4. 未来 dispatcher 上层的 feature-gated observer。

dispatcher 只需在未来 promotion 阶段替换一个 facade 依赖，而不应新增 polynomial pattern 分支。这样可以保证旧 API、Graph/Sampling、FormulaDisplay 和 MathInput 的边界不被这次 domain 实验改变。

## 8. 推荐验证矩阵

最小验证集应覆盖流程而非固定公式：

| 类别 | 示例 | 预期 |
|---|---|---|
| 预规范化 | `(x+x)^2` | 先变为 `(2*x)^2`，再进入 domain |
| 二项式 | `(x+y)^2`, `(x+y)^3`, `(x+y)^10` | 同一非负整数幂算法，按预算成功/拒绝 |
| 多变量 | `(a+b+c)^3` | 变量集合允许时进入稀疏域 |
| 同类项 | `(x+x)^2`, `(2*x+3*x)` | domain 聚合，不依赖字符串 |
| 符号指数 | `(x+y)^n` | 保留一般 power |
| 负幂 | `(x+y)^(-1)` | 保留，未来交给 rational-function domain |
| 分式幂 | `(x+y)^(1/2)` | 保留，未来交给 radical/general-power domain |
| 非多项式 | `sin(x)`, `ln(x)` | recognition reject，Expr 不变 |
| 预算 | 高次/高变量数 | 结构化 budget failure，不返回部分展开 |
| 回归 | 旧 CAS、Graph/Sampling、MathInput、FormulaDisplay | 结果和边界不受 shadow probe 影响 |

## 9. 后续阶段建议

### Phase 2：domain adapter

- 将 `ExactPolynomial` 的转换结果、拒绝原因和预算诊断结构化；
- 统一 variable identity，避免只按 symbol name 判断；
- 引入独立 `PolynomialBudget`；
- 保持 `QuadraticPolynomial2D` 为兼容适配器，不扩展为通用核心。

### Phase 3：shadow validation

- 对 Rewrite pre/post normalization 与 exact polynomial candidate 做非侵入比较；
- 建立 mismatch corpus；
- 先覆盖 `(x+y)^n` 的整数指数矩阵，再覆盖多变量和系数边界；
- 保持旧 dispatcher 结果为 authoritative。

### Phase 4：opt-in promotion

- 仅将经验证的 polynomial operation 作为显式 domain path 接入；
- 仍不把展开、因式分解、函数恒等式合并为一套无条件 rewrite rules；
- 未来由 factorization、rational-function、function-identity 等独立 domain 复用同一 context/budget/termination contract。

## 10. 最终判断

`(x+x)^2` 的正确抽象不是“增加一个平方特例”，而是：Rewrite normalization 先识别同项，Polynomial Domain 再执行通用幂和系数运算。对符号指数、负幂和有理幂保留原 Expr，是多项式边界正确性的组成部分，而不是功能缺失。

因此，Phase 1 最安全的接入方式是 shadow mode：不改 dispatcher、不替换 Simplifier、不触碰输入或显示层，只观察 recognition、domain operation、canonical lowering 与旧路径之间的差异。待差异分类、预算和终止契约稳定后，才考虑 opt-in promotion。
