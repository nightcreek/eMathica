# Polynomial Factorization Phase 1 Report

日期：2026-07-25

## 阶段结论

eMathica CAS 已建立单变量 Polynomial Factorization 基础：

```text
Polynomial
  -> ContentExtractor
  -> SquareFreeDecomposer
  -> PolynomialGCD / derivative
  -> rational-root factor extraction
  -> PolynomialFactorizationResult
```

## 已完成

### Content and monomial extraction

新增 `PolynomialContentExtractor`：

- 计算 ExactRational content；
- 提取 common monomial；
- 输出 primitive polynomial；
- 支持 `6x²+12x`、`x³+x²`、`(1/2)x²+x`。

### Square-free analysis

新增 `SquareFreeDecomposer`：

- 直接构造 Polynomial derivative；
- 调用 `PolynomialGCD.gcd(f, f')`；
- 标记 repeated factors；
- 暴露 repeated part 和 derivative。

### Factorization

新增 `PolynomialFactorization`：

- `PolynomialFactor(factor:multiplicity:)`；
- rational-root theorem 候选根；
- PolynomialDivision 验证并提取因子；
- 保留不可提取剩余因子；
- 输出可重构的 factor list 和 Expr。

新增 `CASFactorizationCapability` 与 dispatcher opt-in `executePolynomialFactorization(...)`。

### Rational compatibility

现有 Rational Domain 的 GCD-backed cancellation 继续有效：

- `(x²-1)/(x-1) -> x+1`；
- `(x²+2x+1)/(x+1) -> x+1`；
- `(x⁴-1)/(x²-1) -> x²+1`；
- 原始分母非零条件继续保留。

## 明确未实现

- 完整多变量因式分解；
- Berlekamp、Kronecker、modular factorization；
- algebraic number extension；
- partial fractions；
- 完整 square-free factor decomposition。

## 测试

新增 [PolynomialFactorizationPhase1Tests.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/PolynomialFactorizationPhase1Tests.swift)，覆盖 content、common monomial、quadratic、重复因子、高次因子、Rational 联动和非多项式拒绝。

阶段测试：7 passed。

全量 `swift test`：464 tests passed。
