# CAS Rational Function Domain Phase 1 Report

日期：2026-07-25

## 阶段结论

eMathica CAS 已增加 opt-in Rational Function Domain 基础：

```text
Expr
  -> Rewrite Engine
  -> Rational Recognition
  -> Polynomial numerator / denominator
  -> Rational Operations
  -> Expr Conversion
  -> Rewrite Engine
```

## 已完成

### RationalExpression

新增 `RationalExpression`：

- numerator/denominator 均为现有 `Polynomial`；
- denominator 不能为零；
- 常数分母吸收到 exact rational coefficient；
- 复用 `DomainConditionSet` 保留定义域；
- 支持稳定 Expr lowering 和 Codable。

### Conversion

新增 `RationalConverter`：

- 支持 `x/y`、`(x+1)/(x-1)` 和嵌套 add/multiply/divide；
- 支持 Polynomial / Polynomial Expr round-trip；
- 拒绝 functions、negative/symbolic powers、非 exact polynomial；
- `1/0` 返回 invalid recognition。

### Operations

新增 `RationalOperationEngine`：

- 加法：`x/2 + x/3 -> (5/6)x`；
- 乘法：`(x/y)(y/z) -> x/z`；
- 除法：保留 divisor 非零条件；
- 公共单项式约分：`x²/x -> x`，同时保留 `x != 0`；
- 0/variable 保留原分母条件。

一般 Polynomial GCD、差平方约分、partial fractions、complex simplification 暂未实现。

### CAS opt-in capability

新增 `CASRationalCapability` 和 dispatcher 入口：

```swift
CASOperationDispatcher.executeRational(...)
```

默认 `execute(.reduceFraction)`、Simplifier、旧 algebra path 均未替换。

## 测试

新增 [CASRationalDomainPhase1Tests.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/CASRationalDomainPhase1Tests.swift)，覆盖 recognition、常数分母、加法、乘法、约分、条件、安全拒绝和 dispatcher opt-in 边界。

验证结果：Rational Phase 1 tests 6 passed；`swift test` 全量 MathCore 测试 451 passed。

## 后续路线

1. 将 rational result 接入统一 CAS presentation/derivation contract；
2. 增加多项式 GCD 和可证明的 polynomial factor cancellation；
3. 再考虑 negative powers、rational functions 的更广泛规范化；
4. 将 Rational Domain 逐步提供给 factorization、solver、limit 和 integration algorithms。
