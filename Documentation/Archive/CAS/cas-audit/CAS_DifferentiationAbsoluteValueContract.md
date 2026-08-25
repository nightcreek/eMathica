# CAS Differentiation — Absolute Value Contract

## 1. Workspace Status

`SharedLibraries` 当前为 `main`，HEAD `16b2af582b8e3cc51d1dc8a3dc230eb50850c881`，相对 `origin/main` ahead 17，工作树在本阶段开始前已 dirty。`eMathica` 当前为 `main`，HEAD `288677d182062523d061b4bd586a3c5d042e90b2`，相对 `origin/main` ahead 5，工作树同样已 dirty。所有既有修改均保留；本阶段未执行 commit 或 push。

## 2. Existing abs Audit

`abs` 已存在于 `MathFunction.abs`、表达式序列化和数值求值器中，但旧 `SymbolicDifferentiator.differentiateFunction(.abs)` 位于 unsupported 分支，直接返回 `nil`。因此旧系统没有 abs 符号求导公式，也没有字符串条件可作为可靠语义；它不会错误返回 `1`，但也无法区分“条件不足”和“不可导”。

## 3. Differentiability Contract

在实值初等函数域内，对 `f(x) = |u(x)|`：

- 当 `u != 0`，使用 `u' * u / |u|`；
- `u == 0` 时不能直接套用该公式；当前保守返回 `nondifferentiable`；
- 未知 `u` 是否为零时，返回带条件的结果，并要求结构化 `nonzero(u)`。

该契约不把“连续”当作“可导”，也不把零点处的不可导压缩为 `invalid`。

## 4. Structured Result Changes

`DifferentiationResult` 新增：

```swift
case nondifferentiable(DifferentiationIssue)
```

`DifferentiationIssue` 保存：

- `kind`；
- 原表达式；
- 求导变量；
- 结构化 issue 类型 `absoluteValueAtZero`；
- 展示说明。

现有 `success`、`successWithConditions`、`invalid`、`unsupported` 语义保持不变。

## 5. Assumption Propagation

abs 通过 `DifferentiationAssumptionContext` 请求：

```text
nonzero(argument)
```

递归内层条件先合并，abs 条件再加入；`AssumptionSet` 负责去重和 Symbol identity 保持。

验证：

- `abs(x)`：`successWithConditions`；
- `abs(exp(x))`：由 `exp(x) > 0` 证明 `nonzero(exp(x))`，返回 `success`；
- `abs(x)/x`：合并 abs 与 division 的非零条件；
- `abs(exp(x))/exp(x)`：返回 `success`；
- `x@local` 与 `x@global` 的条件不会混合。

## 6. Nondifferentiable Handling

以下输入返回结构化不可导结果：

- `abs(x)` + `zero(x)`；
- `abs(0)`。

该状态不是 `invalid`，因为表达式本身并非非法；问题是目标点处不存在可直接应用的导数。当前策略不尝试依据 `u' = 0` 推断高阶局部行为，也不自动证明特殊可导情形。

## 7. Derivation Integration

abs 的 `DerivationStep.requiredAssumptions` 保存：

```text
nonzero(argument)
```

展示字符串“绝对值参数非零”仅用于说明，不承担数学语义。不可导信息保存在 `DifferentiationIssue`，而不是只写入字符串 `"not differentiable"`。

## 8. Legacy Projection

旧 `differentiate(...) -> Expr?` 与 `differentiateWithSteps(...) -> ...?` 的行为：

- `success`：投影表达式；
- `successWithConditions`：返回 `nil`，避免丢弃 `nonzero(u)`；
- `nondifferentiable`、`invalid`、`unsupported`：返回 `nil`。

因此无假设的 `abs(x)` 不会被错误地暴露为无条件导数；显式提供 `positive(x)` 或 `negative(x)` 时可以投影。

## 9. Tests

新增测试位于：

`SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SymbolicDifferentiatorStepTests.swift`

覆盖：

- `abs(x)`、`abs(y)` 的结构化条件；
- `abs(exp(x))`；
- `x > 0`、`x < 0`、`x = 0`、未知条件；
- `abs(x)/x`、`abs(exp(x))/exp(x)`；
- 同名不同 namespace Symbol；
- legacy projection；
- `DifferentiationIssue` 与 `DifferentiationResult` Codable round-trip。

`CASOperationDispatcherTests` 还验证了：未知条件作为成功的结构化带条件结果返回，而零点作为 `.nondifferentiable` diagnostic 返回。

## 10. Remaining Rules

本阶段没有迁移 power、sqrt、ln、division、logBase，也没有修改 fraction reducer、canonicalizer、solver、integral、factorization、Plane、Graphing 或 UI。sqrt、ln、division、logBase 的既有 structured contract 保持不变。

## 11. Ready / Not Ready

对下一条单规则结构化迁移：**Ready**。本阶段具备条件、递归传播、不可导 issue、legacy projection 和 Codable 覆盖。

对无条件扩展全部 CAS 求导能力：**Not Ready**。仍有其他函数规则处于 legacy/unsupported 边界，且当前不可导判定采用保守局部契约，并非完整微分定理证明器。

## 12. Files Changed

本阶段修改或新增：

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/DifferentiationContract.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/SymbolicDifferentiatorSteps.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SymbolicDifferentiator.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/ExprDiagnostic.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CASOperation.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SymbolicDifferentiatorStepTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SymbolicDifferentiatorTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/CASOperationDispatcherTests.swift`
- `eMathica/Documentation/cas-audit/CAS_DifferentiationAbsoluteValueContract.md`

## 13. Validation

最终执行：

```text
cd SharedLibraries/EMathicaMathCore && swift test --quiet
```

结果：239 XCTest、425 Swift Testing，全部通过。已有源码中的冗余 `public`、deprecated 等 warning 仍存在；未发现由本阶段引入的测试失败。

MathInputKit、WorkspaceKit 和 `git diff --check` 在最终交付时一并记录。

## 14. Repository Changes

- 生产代码：仅增加 abs 结构化求导、结构化不可导 issue 和 CAS diagnostic 映射；
- 测试：增加 abs 条件、边界、递归、Symbol identity、legacy、Codable 覆盖；
- 文档：新增本阶段契约文档；
- 未修改 power、sqrt、ln、division、logBase、fraction reducer、canonicalizer、solver、Plane、Graphing、UI；
- 未提交；
- 未推送；
- 既有 dirty 工作树修改未清理、覆盖或提交。
