# Rational / Rewrite Integration

## 职责边界

Rewrite Engine 负责：

- Expr 递归规范化、扁平化和稳定排序；
- `a * 1 -> a`、`a / 1 -> a` 等局部结构规则；
- rewrite budget 和固定点控制。

Rational Domain 负责：

- Polynomial / Polynomial recognition；
- 分子分母的 Polynomial 运算；
- 公共单项式约分；
- 分母非零条件保留。

`(x²-1)/(x-1)` 是 Rational algorithm 的输入，不应编码成针对该公式的 RewriteRule。

## 推荐 pipeline

```text
Expr
  ↓
RewriteEngine
  ↓
RationalConverter
  ↓
RationalOperationEngine
  ↓
RationalExpression.expr()
  ↓
RewriteEngine
```

一次 capability operation 只执行一次 Rational conversion/operation。lowering 后只做 post-normalization，不再次 dispatch 到 Rational capability，避免：

```text
Expr -> Rational -> Expr -> Rational -> ...
```

Rewrite budget 与 Polynomial budget/Rational operation budget 分离；未来可在 CAS context 中组合，但不在本阶段合并。

## 条件语义

约分不删除条件：

```text
x/x -> 1                 [x != 0]
(x/y)(y/z) -> x/z        [y != 0, z != 0]
0/x -> 0                 [x != 0]
```

条件由 `DomainConditionSet` 去重和有限规范化。只有明确的原始分母非零条件进入集合；未知条件不会被假设为真。

## 安全边界

普通 Rational Domain 第一阶段拒绝：

- `(x+y)^(-1)`；
- `(x+y)^a`；
- `sqrt(x)/x`；
- `sin(x)/x`；
- `1/0`。

负幂与 radical 未来可由 separate rational-function/general-power domain 处理，当前保持原始 Expr 或返回 invalid recognition。

