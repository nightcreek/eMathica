# Polynomial GCD Architecture

日期：2026-07-25

## 目标域

Phase 1 支持单变量多项式：

```text
Polynomial over ExactRational[x]
```

`Polynomial` 继续使用稀疏 `[PolynomialMonomial: ExactRational]` 表示。GCD 算法不经过 Expr，不依赖字符串，也不匹配固定公式。

## Division boundary

```swift
PolynomialDivision.divide(
    _ dividend: Polynomial,
    by divisor: Polynomial,
    variable: Symbol? = nil
) -> Result<PolynomialDivisionResult, PolynomialDivisionError>
```

`PolynomialDivisionResult` 包含 `quotient`、`remainder` 和实际使用的变量。长除法按单变量最高次数项工作，系数使用 `ExactRational.divided(by:)`。

多变量输入返回 `unsupportedMultivariate`，不伪装成单变量结果。未来可替换为变量序、multivariate division 或 Gröbner basis domain。

## GCD boundary

```swift
PolynomialGCD.gcd(
    _ lhs: Polynomial,
    _ rhs: Polynomial,
    variable: Symbol? = nil
) -> Result<PolynomialGCDResult, PolynomialGCDError>
```

实现为 Euclidean algorithm：

```text
gcd(a, b)
  if b == 0: monic(a)
  else: gcd(b, remainder(a, b))
```

`PolynomialGCDResult` 保留 monic `gcd`、变量和 division count。对 `gcd(x-1, 1-x)`，输出统一为 `x-1`；leading coefficient 始终归一化为 `1`。

## Rational integration

`RationalOperationEngine.normalized` 优先尝试单变量 Polynomial GCD：

```text
P/Q
  -> g = gcd(P,Q)
  -> (P/g)/(Q/g)
```

GCD 不适用时，才回退到已有的公共单项式约分。原始分母非零条件不因约分而删除。

例如：

```text
(x²-1)/(x-1) -> x+1, x != 1
(x²+2x+1)/(x+1) -> x+1, x != -1
```

## Future extension points

- multivariate polynomial division/GCD；
- coefficient content and primitive part；
- modular GCD；
- polynomial factorization；
- rational-function GCD and partial fractions。

