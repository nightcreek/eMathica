# CAS Polynomial Integration Phase 1 Report

日期：2026-07-25

## 结论

Polynomial Domain 已通过 opt-in capability 进入 CAS operation boundary。默认 CAS 行为保持不变，新流程为：

```text
Expr
  -> CASPolynomialExpansionCapability
  -> Rewrite normalization
  -> Polynomial recognition / operation
  -> Expr conversion
  -> Rewrite normalization
  -> CASPolynomialExpansionResult
```

## 已完成

### 1. CAS adapter

新增 `CASPolynomialExpansionCapability`，提供表达式入口和 `CASOperationRequest` 入口。仅接受 `.expand`，并保留原始输入、规范化输入、最终表达式、recognition、reason 和 Rewrite rule trace。

`CASOperationDispatcher` 新增 `executePolynomialExpansion` 两个 opt-in 方法。原有 `execute(_:)` 和旧 `.expand` 分支未替换。

### 2. Rewrite integration

capability 使用同一个有界 `RewriteEngine` 完成 pre-normalization 和 post-normalization。Polynomial engine 不作为 RewriteRule 注册，避免双向规则循环。

### 3. Generic expansion

复用 `PolynomialExpansionEngine`：

- `(x+y)^2`、`(x+y)^3`、`(x+y)^10`；
- `(x+y+z)^3`；
- `(x+x)^2` 先规范化为 `(2*x)^2`，再进入 Polynomial Domain；
- 符号、负数、分数指数保持不展开。

## 测试

新增 [CASPolynomialIntegrationPhase1Tests.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/CASPolynomialIntegrationPhase1Tests.swift)，覆盖 dispatcher opt-in、二项式/多变量展开、Expr/Polynomial/Expr 转换闭环、Rewrite interaction 和错误 operation 拒绝。

验证命令：

```text
swift test --filter CASPolynomialIntegrationPhase1Tests  -> 6 tests passed
swift test                                               -> 445 tests passed
```

## 未完成内容

- 未改变默认 `.expand` 结果类型；
- 未将 capability 自动设为默认路径；
- 未实现 rational-function domain、因式分解升级或方程求解升级；
- 未修改 Simplifier、MathInput、FormulaDisplay；
- 未引入字符串级数学处理。

## 下一阶段

1. 将 opt-in capability 的结构化结果纳入统一 CAS presentation contract；
2. 根据真实调用方反馈决定是否将新能力作为显式 operation profile；
3. 再考虑 rational-function domain 和 factorization 的 domain-level integration。
