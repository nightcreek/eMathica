# Polynomial Factorization Roadmap

日期：2026-07-25

## GCD 已提供的基础

当前 GCD 已支持：

- 单变量 `ExactRational` 多项式长除法；
- quotient/remainder；
- Euclidean GCD；
- monic normalization；
- Rational numerator/denominator 的通用公共因子约分。

这使 `P/Q` 的约分不再依赖固定公式，但还不是完整 factorization。

## Factorization 尚需补充

### 1. Content / primitive part

对 `2x²+4x`，先分离系数 content `2`，再对 primitive polynomial `x²+2x` 进行因式分解。需要 ExactRational numerator/denominator 的整数 content 策略和 unit normalization。

### 2. Square-free decomposition

需要形式导数、`gcd(P, P')` 和重根分解，区分重复因子与互异因子。

### 3. Root and factor algorithms

建议顺序：

```text
content / primitive part
  -> square-free decomposition
  -> rational root candidates
  -> exact linear factor extraction
  -> quadratic / higher-degree factor strategy
```

### 4. Multivariate path

单变量 GCD 不能直接推广为多变量 factorization。后续需要显式 variable ordering、multivariate division、coefficient tower 或 Gröbner-based infrastructure。

### 5. Rational integration

Polynomial GCD 可以继续支持：

- rational simplification；
- denominator factor analysis；
- partial fractions 的 denominator decomposition；
- equation solver 的 common-factor and multiplicity reasoning。

这些能力都应复用 domain objects，而不是向 Simplifier 增加公式分支。

