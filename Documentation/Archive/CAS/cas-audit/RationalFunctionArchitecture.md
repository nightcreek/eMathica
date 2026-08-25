# Rational Function Domain Architecture

日期：2026-07-25

## 结论

第一阶段采用独立值对象：

```text
RationalExpression
  numerator: Polynomial
  denominator: Polynomial
  domainConditionSet: DomainConditionSet
```

`Polynomial` 仍然是精确 `ExactRational` 系数的稀疏域。`RationalExpression` 只表示显式的 Polynomial / Polynomial 分式，不把函数、符号幂或 radical 强行转换为有理函数。

## 常数分母策略

`x / 2` 采用“Polynomial with rational coefficient”策略：分母 `2` 被吸收到 numerator 的 `ExactRational(1/2)` 系数中，内部变成：

```text
numerator = (1/2)x
denominator = 1
```

这样 `x/2 + x/3` 直接使用 Polynomial 系数运算得到 `(5/6)x`，避免同时维护数值分母和 Polynomial 分母两套规范化规则。非常数分母仍保留为 Polynomial。

## 定义域条件

原始分母不为零是表达式语义的一部分：

```text
x / x  ->  1, condition x != 0
x² / x ->  x, condition x != 0
```

实现复用现有 `DomainCondition` 和 `DomainConditionSet`，不创建第二套条件逻辑。`1/0` 被标记为 invalid，不构造零分母 `RationalExpression`。

## 第一阶段 API

```swift
public struct RationalExpression
public struct RationalConverter
public struct RationalOperationEngine
public struct CASRationalCapability
```

`RationalExpression` 提供 numerator/denominator、条件集合和稳定 `expr()` lowering。`RationalOperationEngine` 提供加法、乘法、除法及受限的公共单项式约分。

本阶段只实现 monomial cancellation，例如 `x²/x`。一般 polynomial GCD、`(x²-1)/(x-1) -> x+1`、partial fraction 和 advanced factorization 留待后续 domain algorithm。

## 与现有系统的关系

```text
Expr
  -> Rewrite normalization
  -> RationalConverter
  -> Polynomial numerator / denominator
  -> RationalOperationEngine
  -> Expr
  -> Rewrite normalization
```

默认 Simplifier、旧 `ExactFractionReducer`、CAS dispatcher 默认分式路径均保留。新能力通过 `CASOperationDispatcher.executeRational(...)` opt-in 使用。

