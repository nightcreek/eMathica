# Polynomial / Rewrite Integration Phase 1

## 职责边界

Rewrite Engine 负责结构性规范化：

- 递归遍历 Expr；
- 加法、乘法扁平化和稳定排序；
- 单位元和已声明安全的局部规则；
- iteration/rewrite budget。

Polynomial Domain 负责数学对象计算：

- Expr recognition；
- 稀疏单项式和精确系数；
- 同类项合并；
- 多项式加法、乘法和非负整数幂；
- degree/term budget。

例如 `x+x -> 2*x` 是 Rewrite normalization 的结构化代数规则；`(x+y)^10` 是 Polynomial algorithm，而不是一条 RewriteRule。

## 推荐流程

```text
Expr
  ↓
RewriteEngine.rewrite
  ↓
PolynomialConverter / PolynomialExpansionEngine
  ↓
Polynomial operation
  ↓
Polynomial.expr()
  ↓
RewriteEngine.rewrite
  ↓
CASPolynomialExpansionResult
```

`(x+x)^2` 的具体路径是：

```text
(x+x)^2
  -> (2*x)^2              // Rewrite: add-identical-terms
  -> 4*x^2                // Polynomial: generic power algorithm
  -> canonical Expr       // Rewrite post-normalization
```

没有 `exponent == 2` 的展开分支；同一算法覆盖次数 3、10 和多变量幂。

## 安全保留

以下表达式不进入普通 Polynomial power domain：

| 输入 | 行为 |
|---|---|
| `(x+y)^n` | 保持符号幂 |
| `(x+y)^a` | 保持符号幂 |
| `(x+y)^(-1)` | 保持负幂，留给未来 rational-function domain |
| `(x+y)^(1/2)` | 保持分数幂 |
| `sin(x)` | 保持函数 Expr |

拒绝不是错误求值，也不是部分展开；recognition 和 reason 由 capability 结构化返回。

## 循环控制

Polynomial capability 只在一次 operation 中调用一次 Polynomial engine。Expr lowering 之后只做 post-normalization，不重新 dispatch 到 Polynomial capability。这样避免：

```text
x^2 -> x*x -> x^2 -> ...
```

Rewrite 的 maxIterations/maxRewrites 和 Polynomial 的 maxDegree/maxTermCount 分开控制，后续可以在统一 CAS operation context 中组合，但本阶段不合并两个预算类型。

