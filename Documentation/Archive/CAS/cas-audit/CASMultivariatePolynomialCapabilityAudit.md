# CAS Multivariate Polynomial Capability Audit

审计日期：2026-07-25  
范围：EMathicaMathCore 当前 Expr、Polynomial、Expansion、GCD、Factorization 与 Rational opt-in capability。  
审计方式：源码审查 + 临时 Swift harness 直接调用现有公开 API。未修改生产代码，未新增测试文件。

## 1. Current Architecture

当前 Polynomial 表示已经是多变量友好的稀疏结构，而不是一元专用结构：

```text
Expr.symbol(Symbol)
        |
PolynomialConverter
        v
Polynomial
  terms: [PolynomialMonomial: ExactRational]
        |
PolynomialMonomial
  powers: [Symbol: Int]
```

- `Symbol` 以完整语义对象保存变量名、角色和可选 namespace；Polynomial 不使用字符串匹配变量。
- `PolynomialMonomial.powers` 保存每个变量的指数，例如 `a²bc³` 可表示为 `{a: 2, b: 1, c: 3}`。
- `PolynomialTerm` 保存 `ExactRational` 系数和 `PolynomialMonomial`；当前 `Polynomial` 的规范存储直接使用 monomial 到系数的稀疏字典。
- 同一 monomial 在加法和乘法中合并，零系数项被删除。
- `PolynomialVariableOrdering.less` 按 `Symbol.name`、`role`、`namespace` 排序；`Polynomial.expr()` 使用该排序生成稳定 Expr 输出。
- 因此，表示层已经支持多变量；主要限制位于除法、GCD 和因式分解算法，而不是 Expr 或 monomial 数据结构。

源码依据：[`PolynomialDomain.swift`](../../../SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/PolynomialDomain.swift)、[`PolynomialConverter.swift`](../../../SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/PolynomialConverter.swift)。

## 2. Variable Support

| Feature | Status | Evidence / Boundary |
|---|---|---|
| arbitrary variable name | Supported | `Symbol.name` 为 String；`x`、`a`、`theta`、`velocity` 均被同一 converter 识别 |
| multiple variables | Supported in representation and basic arithmetic | `powers: [Symbol: Int]`；`a²+2ab+b²`、`abc+d²` 转换成功 |
| Unicode symbol variable | Supported by current path | 临时 harness 中 `θ²+2θ+1` 转换成功并保留 `θ` |
| variable ordering | Supported, deterministic | 按 name → role → namespace 排序；不是数学意义上可配置的 lex/graded-lex monomial order |
| hard-coded `x` variable | Not observed in recognition/arithmetic | 变量由 `Symbol` 传递；未发现默认变量名 `x` 的分支 |
| ASCII-only restriction | Not observed | `theta`、`velocity` 和 `θ` 均通过 |

### Variable-name validation results

以下五组表达均识别为 `polynomial`，每组 3 项，系数分别为 `1, 2, 1`：

```text
x² + 2x + 1               -> x² + 2x + 1
a² + 2a + 1               -> a² + 2a + 1
theta² + 2theta + 1       -> theta² + 2theta + 1
velocity² + 2velocity + 1 -> velocity² + 2velocity + 1
θ² + 2θ + 1               -> θ² + 2θ + 1
```

这证明当前转换路径没有把 `x` 作为特殊变量，也没有把变量限制为单个 ASCII 字符。不同名字仍然是不同的 `Symbol`，不会被错误地合并。

## 3. Multivariate Representation Results

### Test A: `a² + 2ab + b²`

识别成功，内部项为：

```text
1 * {a:2}
2 * {a:1, b:1}
1 * {b:2}
```

### Test B: `x²y + 3xy² + y³`

识别成功，内部项为：

```text
1 * {x:2, y:1}
3 * {x:1, y:2}
1 * {y:3}
```

### Test C: `abc + d²`

识别成功，内部项为：

```text
1 * {a:1, b:1, c:1}
1 * {d:2}
```

结论：多变量、不同变量集合和稀疏 monomial 均能正确表示。当前不需要 Polynomial representation refactor 才能容纳多变量。

## 4. Operation Support

| Operation | Univariate | Multivariate | Audit result |
|---|---|---|---|
| add | Supported | Supported | `(a+b)+(a-b)` → `2a` |
| multiply | Supported | Supported | `(a+b)(a-b)` → `a²-b²` |
| expand | Supported | Supported | `(a+b+c)^3` → 10 项，`6abc` 等多项式系数正确 |
| polynomial conversion | Supported | Supported | A/B/C 三组转换成功 |
| polynomial division | Supported | Explicitly unsupported | `PolynomialDivision` 对联合变量数大于 1 返回 `.unsupportedMultivariate` |
| gcd | Supported | Explicitly unsupported | `PolynomialGCD` 对联合变量数大于 1 返回 `.unsupportedMultivariate` |
| factorization | Phase 1 univariate | Explicitly unsupported | `PolynomialFactorization` 返回 `.unsupportedMultivariate` |
| rational cancellation | Supported through univariate GCD | Partial: monomial fallback only | 多变量差平方分式可识别，但不会执行一般多变量 GCD 约消 |

### Basic arithmetic

临时 harness 的实际结果：

```text
(a+b)+(a-b) -> 2a
(a+b)(a-b) -> a^2 - b^2
```

两者都经过 Polynomial conversion 和 domain operation，不是表达式级固定公式匹配。

### Expansion

`(a+b+c)^3` 展开成功，得到 10 个项：

```text
a³ + 3a²b + 3a²c + 3ab² + 6abc
  + 3ac² + b³ + 3b²c + 3bc² + c³
```

这说明当前 expansion 是基于稀疏 Polynomial 幂运算的通用多变量路径，multinomial coefficient（例如 `6abc`）也正确生成，而不是只实现二项式或固定次数案例。

## 5. GCD Capability Audit

| Input | Expected | Actual |
|---|---|---|
| `gcd(x²-y², x-y)` | `x-y` | FAILURE `unsupportedMultivariate` |
| `gcd(a²-b², a+b)` | `a+b` | FAILURE `unsupportedMultivariate` |
| `gcd(xy, x)` | `x` | FAILURE `unsupportedMultivariate` |

这不是把表达式错误地当作一元多项式，也不是返回错误的数值结果。源码中 `PolynomialGCD.gcd` 首先统计两侧 monomial 中出现的 `Symbol` 数量，超过一个就明确返回 `.unsupportedMultivariate`；`PolynomialDivision` 具有相同的边界。

因此当前 GCD 的真实范围是：

```text
ExactRational coefficients + one selected variable
```

而不是一般多变量 Euclidean GCD。现有一元 GCD 的“首一化”规则也不能直接推广到多变量，除非先定义 monomial order、leading monomial 和多变量除法语义。

## 6. Factorization Capability Audit

| Input | Expected | Actual |
|---|---|---|
| `a²-b²` | `(a-b)(a+b)` | `unsupportedMultivariate` |
| `a²+2ab+b²` | `(a+b)²` | `unsupportedMultivariate` |
| `x²+y²` | keep / unsupported over current field | `unsupportedMultivariate` |

当前 factorization Phase 1 的边界是单变量有理系数多项式：content extraction、monomial extraction、导数/GCD square-free 分析和有理根提取均建立在该边界上。没有多变量因式分解能力，因此不能把 `a²-b²` 的结果误记为已支持。

## 7. Rational Domain Multivariate Audit

### Case 1: `(x²-y²)/(x-y)`

```text
expression: ((x² - y²)/(x - y))
recognized as Rational: yes
domain condition: x - y != 0
cancellation: no
```

### Case 2: `(a²-b²)/(a+b)`

```text
expression: ((a² - b²)/(a + b))
recognized as Rational: yes
domain condition: a + b != 0
cancellation: no
```

Rational domain 能将 numerator 和 denominator 识别为 Polynomial，并保留 denominator 非零条件；但 `RationalOperationEngine` 调用多变量 GCD 失败后，只能使用有限的公共 monomial fallback。上述两个分式没有公共 monomial，因此保持原分式。

这意味着当前行为是保守且语义正确的：不会在没有多变量 GCD 支持时错误地把分式约为 `x+y` 或 `a-b`，也没有丢失定义域条件。

## 8. Current Limitations

1. **Polynomial representation 已支持多变量，但 polynomial division 仍是一元。** 当前 division 以单变量次数和 leading coefficient 做长除法；没有多变量 leading monomial、可除性或余项定义。
2. **GCD 仅支持一元。** 多变量输入由显式 capability boundary 拒绝；没有 multivariate Euclidean/subresultant/GCD 算法。
3. **Factorization 仅支持一元 Phase 1。** 当前没有多变量内容/primitive 之外的完整分解算法，也没有 Gröbner basis、有限域或代数扩张支持。
4. **Rational cancellation 仅部分支持多变量。** 表示和定义域条件可用，但一般多变量公共因子不会被消去。
5. **变量排序是确定性的输出排序，不是完整的可配置 monomial order。** 目前按变量名、角色和 namespace 排序；未来多变量 division/GCD/factorization 需要明确 lex、graded lex 或 graded reverse lex 等数学顺序，并把它作为 domain contract。
6. **没有 Gröbner basis / ideal operation。** 因此无法支持多变量方程组消元、理想成员关系或基于理想的公共因子分析。

## 9. Recommended Next Phase

推荐选择 **A：Multivariate Polynomial Foundation**。不建议先做 Polynomial representation refactor 或 Symbol System Upgrade，因为当前 `Symbol` 和 `[Symbol: Int]` 已经通过本次审计证明能够表达目标数据。

建议顺序：

1. 定义可配置且可测试的 multivariate monomial order（至少 lex 或 graded lex），区别于当前仅用于输出的 `PolynomialVariableOrdering`。
2. 增加多变量 leading monomial、term divisibility 和 multivariate division API，同时保留现有一元 division 路径。
3. 在明确系数域和 monomial order 后实现多变量 GCD；先覆盖公共 monomial/content，再扩展到一般公共因子。
4. 将多变量 GCD 接入 Rational opt-in cancellation，并始终保留 denominator 非零条件。
5. 在 GCD 稳定后再建设多变量 factorization；后续再评估 Gröbner basis、resultant 和方程组 solver。

推荐的目标边界：

```text
Expr
  ↓
PolynomialConverter
  ↓
Multivariate Polynomial + explicit MonomialOrder
  ↓
Multivariate Division / GCD
  ↓
Factorization / Rational Cancellation
  ↓
Expr
```

## 10. Conclusion

当前 eMathica CAS **不是一元表示系统**：Polynomial representation、变量名处理、基础加法/乘法和整数幂展开已经具备真实的多变量能力。审计没有发现 `x` 特判、ASCII 单字符限制或字符串级变量判断。

但它仍然是一个**多变量表示 + 部分多变量运算的一元算法系统**：division、GCD、factorization 明确限制为一元，Rational 只能识别和保留条件，不能执行一般多变量约消。

因此当前准确能力级别为：

```text
多变量 Polynomial representation       已支持
多变量 add / multiply / expansion      已支持
多变量 division / GCD                  未支持
多变量 factorization                   未支持
多变量 rational cancellation           部分支持
```

