# Polynomial Domain Phase 1 Report

日期：2026-07-25

## 1. 阶段结论

本阶段在 `EMathicaMathCore` 增加了一个独立、可选用的精确多项式域。现有 `Expr`、`RewriteEngine`、`Simplifier` 和 CAS dispatcher 保持不变；多项式能力通过显式的 recognition/conversion/algorithm 边界进入系统。

```text
Expr
  -> PolynomialConverter
  -> Polynomial (sparse, ExactRational)
  -> domain operations
  -> Expr lowering
  -> existing rewrite normalization when requested
```

## 2. 已完成内容

### Polynomial domain

`PolynomialDomain.swift` 提供：

- `PolynomialMonomial`：`[Symbol: Int]` 稀疏非负指数；
- `PolynomialTerm`：精确系数与单项式值对象；
- `Polynomial`：`[PolynomialMonomial: ExactRational]` 稀疏项表；
- 多项式加法、乘法、取负、标量除法和非负整数幂；
- 同类项合并、零项移除、稳定输出排序；
- `PolynomialBudget`：次数和项数上限；
- checked exact arithmetic，溢出和预算失败返回结构化 `PolynomialError`。

没有使用字符串或 LaTeX 作为内部表示。

### Expr conversion

`PolynomialConverter.swift` 支持：

- 整数、有理数、可解析为 exact rational 的有限小数；
- `Symbol` 变量；
- 加法、乘法、取负；
- 非负整数幂；
- 非零标量除法。

`PolynomialRecognitionResult` 区分：

- `.polynomial`；
- `.nonPolynomial`：函数、符号幂、负幂、分数幂、变量分母和近似实数等；
- `.unsupported`：关系、矩阵、assignment 等不属于该转换边界的 AST。

### Generic expansion

`PolynomialExpansionEngine.swift` 对顶层 `power(base, exponent)` 执行通用多项式幂算法。实现使用多项式域的 exponentiation by squaring，不包含 `exponent == 2` 或 `exponent == 3` 分支。因此：

- `(x+y)^2`、`(x+y)^3`、`(x+y)^5`、`(x+y)^10` 使用同一算法；
- `(x+y+z)^3` 走同一多变量路径；
- 符号、负数和分数指数保持原表达式，不被错误展开；
- 超过预算或 exact arithmetic 失败时返回结构化 reason，并保留输入。

本阶段没有把该引擎自动接入 dispatcher，避免改变现有用户可见命令和旧 `PolynomialExpander` 路径。

## 3. 测试结果

新增 `PolynomialDomainPhase1Tests.swift`，覆盖：

- 多变量稀疏表示 `3x²+2xy+y²`；
- 同类项合并：`2x²+3x + x²+5x`；
- 乘法与消项：`(x+y)^2`、`(x+y)(x-y)`；
- 二项式次数 `2/3/5/10`；
- 多项式 `(x+y+z)^3`；
- 函数、符号幂、负幂、分数幂的安全拒绝。

验证结果：

```text
swift test --filter PolynomialDomainPhase1Tests  -> 7 tests passed
swift test                                      -> 439 tests passed
```

## 4. 尚未完成和明确边界

- 未替换现有 `Simplifier`；
- 未修改 CAS dispatcher 的 routing；
- 未实现因式分解、通用高次方程求解、rational-function domain 或符号系数域；
- 未将 `sin²(x)+cos²(x)`、`ln(ab)` 等函数恒等式放入 polynomial domain；
- 未把 approximate `Double` 自动转换为 exact rational；
- 当前 expansion facade 处理的是显式幂节点，调用方仍需决定何时请求展开。

这些限制是有意的：它们保持数学域边界清晰，避免通过固定公式或大量 special case 扩展功能。

## 5. 后续路线

### Phase 2

1. 将 `PolynomialBudget` 与统一 CAS operation context 组合；
2. 为 converter 增加更细的诊断类型，区分 invalid、unsupported 和 budget exceeded；
3. 以 opt-in operation 接入 dispatcher，不改变默认 simplify 语义；
4. 增加显式变量排序策略和可配置 coefficient domain 协议。

### Phase 3

1. 基于同一 `Polynomial` 实现因式分解；
2. 迁移适合的线性/二次 solver 消费者；
3. 引入 rational-function domain，承载负幂和变量分母；
4. 在 assumptions/domain conditions 明确时增加安全的幂和函数规则。

## 6. 相关设计文档

- [PolynomialArchitecture.md](./PolynomialArchitecture.md)
- [PolynomialRewriteIntegration.md](./PolynomialRewriteIntegration.md)
