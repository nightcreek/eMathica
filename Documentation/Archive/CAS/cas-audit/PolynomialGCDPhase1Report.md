# Polynomial GCD Phase 1 Report

日期：2026-07-25

## 阶段结论

eMathica CAS 已建立单变量精确 Polynomial Algebra Core：

```text
Polynomial
  -> PolynomialDivision
  -> PolynomialGCD
  -> Rational simplification
  -> Future Factorization
```

## 已完成

### PolynomialDivision

新增 `PolynomialDivision` 和 `PolynomialDivisionResult`：

- 直接操作 Polynomial；
- ExactRational 长除法；
- quotient/remainder；
- 支持二次、三次和有理系数多项式；
- 多变量输入结构化拒绝；
- 预算和除零错误可观察。

### PolynomialGCD

新增 `PolynomialGCD` 和 `PolynomialGCDResult`：

- Euclidean algorithm；
- 单变量 scope；
- monic leading coefficient normalization；
- `gcd(x²-1,x-1)`、`gcd(x³-1,x-1)` 等通用计算；
- 不使用 Expr pattern matching 或字符串比较。

### Rational integration

`RationalOperationEngine` 现在优先使用 Polynomial GCD 约分，失败时保留原有公共单项式 fallback：

```text
(x²-1)/(x-1)       -> x+1, x != 1
(x²+2x+1)/(x+1)    -> x+1, x != -1
(2x²+4x)/(2x)      -> x+2, denominator condition preserved
```

新增 `CASPolynomialGCDCapability` 及 dispatcher opt-in `executePolynomialGCD(...)`。

## 明确未实现

- 多变量 GCD；
- Gröbner basis；
- modular GCD；
- 完整 factorization；
- partial fractions。

## 测试

新增 [PolynomialGCDPhase1Tests.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/PolynomialGCDPhase1Tests.swift)，覆盖长除法、Euclidean GCD、monic normalization、Rational 约分、条件保留和非多项式拒绝。

阶段测试：12 passed。

全量 `swift test`：457 tests passed。
