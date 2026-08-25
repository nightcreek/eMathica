# Polynomial Factorization Architecture

日期：2026-07-25

## Phase 1 domain

本阶段采用单变量精确有理系数 Polynomial：

```text
Polynomial
  -> content / common monomial
  -> primitive polynomial
  -> gcd(f, f') square-free analysis
  -> rational-root factor extraction
  -> PolynomialFactor list
  -> Expr
```

不把因式分解实现为 RewriteRule，也不通过字符串或固定公式匹配。

## Data model

```swift
public struct PolynomialFactor {
    let factor: Polynomial
    let multiplicity: Int
}

public struct PolynomialFactorizationResult {
    let content: ExactRational
    let factors: [PolynomialFactor]
    let squareFreeAnalysis: SquareFreeAnalysisResult
}
```

系数 content 和公共 monomial 分开记录：

```text
6x²+12x -> content 6, monomial x, primitive x+2
(1/2)x²+x -> content 1/2, monomial x, primitive x+2
```

## Algorithm boundaries

### Content extraction

把有理系数提升到公共分母后计算整数系数 gcd，再恢复为 `ExactRational` content；随后提取所有项共有的 monomial。

### Square-free analysis

对 `f` 计算 Polynomial derivative `f'`，再调用已有 `PolynomialGCD.gcd(f, f')`。`gcd(f,f')` 为非常数时标记重复因子。

### Factor extraction

primitive polynomial 使用 rational-root theorem 生成候选有理根；每个候选根通过 Polynomial long division 验证，并重复提取直到余数非零。剩余不可提取部分保留为 Polynomial factor，供未来 quadratic/irreducible/multivariate algorithms 使用。

### Future extension points

- 完整 square-free decomposition；
- modular factorization；
- Berlekamp / distinct-degree algorithms；
- Kronecker factorization；
- algebraic number coefficients；
- multivariate factorization。

