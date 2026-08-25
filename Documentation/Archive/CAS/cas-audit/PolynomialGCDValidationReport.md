# Polynomial GCD Deep Validation Report

日期：2026-07-25

## 验证范围

本次只使用现有 API：

- `PolynomialConverter`
- `PolynomialDivision`
- `PolynomialGCD`
- `CASRationalCapability`

没有修改生产代码、Polynomial API、Simplifier、MathInput 或 FormulaDisplay。验证采用直接 Polynomial 输入和 Expr → Polynomial 转换两条路径，并检查：

```text
A = GCD * QA + RA
B = GCD * QB + RB
```

所有成功的 division cases 均检查 `RA == 0`、`RB == 0`，并检查 quotient × GCD 的结构化 Polynomial 等于原输入。

## 1. High Degree Common Factor

### Input

```text
A = (x-1)^5 (x+2)^3
B = (x-1)^3 (x+2)^5
```

### Actual GCD

```text
GCD = x^6 + 3x^5 - 3x^4 - 11x^3 + 6x^2 + 12x - 8
```

这是 `(x-1)^3(x+2)^3` 的展开形式。

### Verification

```text
QA = x^2 - 2x + 1 = (x-1)^2
RA = 0

QB = x^2 + 4x + 4 = (x+2)^2
RB = 0
```

结果通过。算法没有依赖输入保持因式形式。

## 2. Expanded Polynomial Input

题面给出的展开式与后面的构造式并不一致，因此分别验证。

### 2A. Literal expanded input

```text
A = x^4 - 5x^3 + 7x^2 + x - 2
B = x^3 - 4x^2 + 3x - 2
```

### Actual result

```text
GCD = 1
QA = A
RA = 0
QB = B
RB = 0
```

该字面输入没有题面声称的公共因子。

### 2B. Constructed factor input, expanded before GCD

题面构造式实际展开为：

```text
A = (x-2)(x+1)(x^2-3x+1)
  = x^4 - 4x^3 + 2x^2 + 5x - 2

B = (x-2)(x^2+x+3)
  = x^3 - x^2 + x - 6
```

### Actual GCD

```text
GCD = x - 2
QA = x^3 - 2x^2 - 2x + 1
RA = 0
QB = x^2 + x + 3
RB = 0
```

结果符合构造式的期望 `x-2`，并证明 GCD 不依赖 factor-form 输入。

## 3. Large Degree Euclidean Algorithm

### Input

```text
A = x^10 - 1
B = x^6 - 1
```

### Actual result

```text
GCD = x^2 - 1
QA = x^8 + x^6 + x^4 + x^2 + 1
RA = 0
QB = x^4 + x^2 + 1
RB = 0
```

结果符合 `gcd(x^m-1,x^n-1)=x^gcd(m,n)-1`，且经过多轮 Euclidean division。

## 4. Non-monic Polynomial

### Literal input

```text
A = 6x^4 - 12x^3 - 6x^2 + 12x
B = 9x^3 - 9x
```

### Actual result

```text
GCD = x^3 - x
QA = 6x - 12
RA = 0
QB = 9
RB = 0
```

GCD 已首一化，leading coefficient 为 `1`。

题面期望 `x^2-x-2` 并不是这两个字面输入的公因式：`B = 9x(x-1)(x+1)`，不含 `x-2`。因此这里是测试公式不一致，而非 GCD normalization 失败。

## 5. Rational Coefficient

### Literal input

```text
A = (1/2)x^3 - (3/2)x^2 + (1/2)x - 3/2
B = (1/2)x^2 - (1/2)x - 1
```

### Actual result

```text
GCD = 1
QA = A
RA = 0
QB = B
RB = 0
```

ExactRational 系数参与了 Euclidean algorithm，没有被转换为 Double 或截断。

题面声称公共因子 `x-3`，但只有 `A` 含有 `x-3`：

```text
A = (1/2)(x-3)(x^2+1)
B = (1/2)(x-2)(x+1)
```

因此字面输入的 GCD 为 `1` 是正确结果。

## 6. Coprime Polynomial

### Input

```text
A = x^5 + x + 1
B = x^3 + x^2 + 1
```

### Actual result

```text
GCD = 1
QA = A
RA = 0
QB = B
RB = 0
```

无公共因子时算法正确结束。

## 7. Repeated Factor

### Input

```text
A = (x-1)^6
B = (x-1)^4(x+3)
```

### Actual result

```text
GCD = x^4 - 4x^3 + 6x^2 - 4x + 1
    = (x-1)^4

QA = x^2 - 2x + 1
RA = 0
QB = x + 3
RB = 0
```

结果正确处理了重复因子。

## 8. Rational Domain Integration

### Case 1

```text
Input: (x^5-1)/(x-1)
Output: x^4+x^3+x^2+x+1
Condition: x-1 != 0
```

`x-1 != 0` 与 `x != 1` 等价。GCD 为 `x-1`，约分成功。

### Case 2

```text
Input: (x^6-1)/(x^2-1)
Output: x^4+x^2+1
Condition: x^2-1 != 0
```

`x^2-1 != 0` 与 `x^2 != 1` 等价。GCD 为 `x^2-1`，约分成功。

### Case 3

```text
Input: (x^4-1)/(x^3-1)
Output: (x^3+x^2+x+1)/(x^2+x+1)
Condition: x^3-1 != 0
```

分子可等价写成 `(x+1)(x^2+1)`，但当前输出保持 Polynomial canonical form，没有强行生成 factor display。GCD 正确为 `x-1`。

## 9. Generality Assessment

### Euclidean algorithm evidence

验证覆盖：

- 最高次数 10 的多项式；
- 展开输入而非因式输入；
- 重复因子；
- 非首一整数系数；
- 精确有理系数；
- 互素多项式；
- Rational numerator/denominator 约分。

所有可除案例均满足两个 quotient/remainder 关系，且 GCD 输出首一化。结果与通用长除法 + Euclidean algorithm 一致。

### Special-case assessment

本次没有观察到固定公式匹配的迹象：

- `(x-1)^5(x+2)^3` 使用展开后的高次数输入仍正确；
- `x^10-1` 与 `x^6-1` 正确得到 `x^2-1`；
- 重复因子和有理系数均走相同 Polynomial API；
- Rational simplification 通过 GCD 约分，而不是按单个公式返回结果。

从当前 API 和源码路径看，GCD 使用 `PolynomialDivision` 的 remainder，并通过 Euclidean loop 结束；未发现针对本报告公式的 special case。

### Limitations

- 当前明确只支持单变量 Polynomial GCD；
- 多变量输入不进入该算法；
- 输出是 canonical expanded Polynomial，不是 factorized display；
- 第 2、4、5 组题面存在公式/期望不一致，已按字面输入和构造式分别报告。

## 10. Conclusion

当前实现表现为真正的单变量 Euclidean Polynomial GCD，而不是固定案例匹配：支持高次数、展开输入、重复因子、首一化和 ExactRational 系数，并已正确服务于 Rational Domain simplification。下一步自然扩展方向是多变量 GCD、content/primitive part、modular GCD 与 factorization。
