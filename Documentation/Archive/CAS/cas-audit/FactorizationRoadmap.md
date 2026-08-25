# Polynomial Factorization Roadmap

日期：2026-07-25

## Current Phase 1

当前已具备：

- ExactRational content extraction；
- common monomial extraction；
- derivative-based repeated-factor analysis；
- Euclidean GCD reuse；
- rational-root based linear factor extraction；
- multiplicity-preserving factor list；
- opt-in Expr/CAS capability。

这已经覆盖展开形式输入的基本线性、二次和重复因子分解，但未声称完整因式分解。

## Phase 2: square-free and content completion

1. 完整 square-free decomposition；
2. primitive/content canonical contracts；
3. factor ordering and unit normalization；
4. structured factorization derivation steps。

## Phase 3: factor algorithms

```text
integer/rational primitive part
  -> square-free decomposition
  -> modular factorization
  -> Hensel lifting
  -> rational reconstruction
```

随后再考虑 Berlekamp、Cantor-Zassenhaus、Kronecker 和 algebraic extensions。

## Multivariate route

多变量因式分解需要显式 variable ordering、multivariate GCD、coefficient towers 或 Gröbner-related infrastructure，不能把当前单变量实现简单推广。

## Rational Domain route

Rational simplification 当前继续使用 Polynomial GCD 作为安全公共因子约分；Factorization capability 可提供 factor list 和 canonical product，但不能删除原始 denominator domain condition。

