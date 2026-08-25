# CAS P0.5-B3-B — Numeric Entry-Point Delegation

## 1. Iteration Goal

本轮把 B3-A 的结构化 numeric facade 从旁路能力提升为 legacy `AlgebraEvaluator` 的实际实现入口，同时保留 Plane/Preview 已有的 `Double?` 调用契约。

本轮不实现符号化简、推导、积分、方程求解、精确有理数或步骤推导。它只解决统一 CAS 的第一道边界：同一个 Algebra 输入不再由两套递归 evaluator 分别执行。

## 2. Current CAS Assessment

当前 Core 仍不是完整 CAS，但 numeric path 已发生结构性收口：

```text
AlgebraExpression
      |
      v
AlgebraEvaluationFacade.evaluate
      |
      v
AlgebraSemanticAdapter -> Expr -> ExprEvaluator
      |
      v
AlgebraEvaluationResult
      |
      v
AlgebraEvaluationCompatibilityPolicy.projectLegacyValue
      |
      v
legacy Double?
```

`AlgebraEvaluator.evaluate` 现在是上述 facade + compatibility projection 的 wrapper。Plane 生产代码无需改调用点即可获得统一 numeric execution。

## 3. Highest-Priority Problem Resolved

此前 `AlgebraEvaluator` 内含独立 recursive switch，而 `AlgebraEvaluationFacade` 另行调用 `ExprEvaluator`。这会导致：

- finite arithmetic 可能重复实现；
- non-finite result 在 legacy path 中可能逃逸为 Infinity；
- semantic evaluator 的结构化错误无法成为统一事实来源；
- facade 的新增函数能力可能意外改变 Plane legacy 行为。

本轮解决了前 3 项的入口问题，并用明确 policy 处理第 4 项：`floor`/`ceil` 仍被 facade 支持，但 legacy projection 暂不开放。

尚未解决的独立 P0 问题：`AlgebraCore.analyzePlaneLatex("exp(1000)")` 仍可能在现有分析/简化路径中把非有限 `Double` 转换为 `Int` 并 fatal。该问题发生在 evaluator 之前，不能由本轮 delegation 单独修复。

## 4. Architecture and API Changes

### `AlgebraEvaluationCompatibilityPolicy`

新增于：

`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraEvaluationFacade.swift`

提供两个明确边界：

```swift
static func projectLegacyValue(_ result: AlgebraEvaluationResult) -> Double?
static func allowsLegacyProjection(for expression: AlgebraExpression) -> Bool
```

规则：

- 只有 finite `.value(Double)` 映射为 `Double`；
- `.conversionFailure` 映射为 `nil`；
- `.evaluationFailure` 映射为 `nil`；
- NaN/Infinity 永不穿过 legacy API；
- `floor`、`ceil` 及其嵌套表达式暂不允许 legacy projection；
- 其他表达式递归检查所有子节点。

### `AlgebraEvaluationFacade.evaluateLegacyCompatible`

新增兼容执行方法。它先检查 projection policy，再调用结构化 `evaluate`，最后统一投影结果。

### `AlgebraEvaluator.evaluate`

旧公共签名不变：

```swift
evaluate(_:variables:) -> Double?
```

实现改为调用 `AlgebraEvaluationFacade().evaluateLegacyCompatible`。因此 Plane、Preview、既有调用者无需修改调用协议，即可共享 semantic evaluator 的执行逻辑。

## 5. Mathematical Semantics

本轮保留的语义：

- `pi`、`e` 仍优先作为保留常量，变量 dictionary 不能覆盖；
- `log(x)` 的 legacy 语义仍是自然对数，并由 adapter 映射为 semantic `ln`；
- 角度单位仍为弧度；
- 除零、负数开方、非正数对数、缺失变量返回失败；
- finite arithmetic/function result 才能成为 legacy numeric result；
- semantic evaluator 支持的 `floor`/`ceil` 不自动成为 Plane 用户能力。

本轮新增的语义修正：

```text
exp(1000): legacy Infinity -> legacy nil
```

这与 Plane 采样器已有的“非有限点不进入几何数据”行为一致，同时不把 Infinity 暴露给调用者。

## 6. Structured Diagnostics

结构化诊断只在 facade 入口保留：

- conversion failure 使用 `AlgebraSemanticConversionIssue`；
- evaluation failure 使用 `AlgebraEvaluationIssue` 和 `EvaluationIssue`；
- legacy `Double?` wrapper 只承担兼容投影，不伪造 error value。

因此旧 Plane consumer 的行为仍是 `nil`/断段，而未来 diagnostic-aware consumer 可以直接使用 facade，不需要从 NaN、Infinity 或 `.unknown` 反推原因。

## 7. Step-by-Step Derivation Support

本轮**没有**实现推导步骤模型，因为 numeric delegation 尚未提供可证明的代数变换规则。

当前 facade 输出仍是最终 numeric result；它不产生：

- rule identifier；
- before/after expression；
- side conditions；
- intermediate verification result。

这不是遗漏，而是本轮明确的非目标。下一阶段实现 symbolic normalization 时，必须先定义独立的 `DerivationStep`/rule contract，不能把 numeric evaluator 的调用日志冒充数学推导。

## 8. Compatibility and Migration Impact

| 行为 | 旧实现 | 本轮实现 | 兼容结论 |
|---|---|---|---|
| finite arithmetic | old switch | facade → ExprEvaluator | 数值保持 |
| `log(x)` | natural log | adapter → semantic ln | 数值保持 |
| missing variable | nil | structured failure → nil | 外部保持，内部更可诊断 |
| division by zero | nil | structured failure → nil | 外部保持 |
| `sqrt(-1)` | nil | structured failure → nil | 外部保持 |
| `exp(1000)` | Infinity | non-finite failure → nil | 修正非有限值泄漏 |
| direct `floor`/`ceil` node | nil | deferred policy → nil | 暂不扩大 legacy 能力 |
| `lg`/`logBase` unary legacy node | nil | conversion failure → nil | 保持不可用 |

可回滚边界是 `AlgebraEvaluator.swift` 的单一 wrapper diff。回退该文件可恢复旧 switch；facade、adapter、policy 和测试可以独立保留。

## 9. Tests and Golden Validation

本轮更新/验证：

- `AlgebraEvaluationCompatibilityPolicyTests`: finite projection、failure projection、floor/ceil deferred；2 tests passed。
- `AlgebraEvaluationShadowComparisonTests`: finite corpus 与 intentional differences；2 tests passed。
- `EvaluatorContractTests`: legacy projection 的 non-finite containment；12 tests passed。
- `AlgebraEvaluationFacadeTests`: 10 tests passed。
- `AlgebraExpressionSemanticAdapterTests`: 11 tests passed。
- `PlaneAlgebraGoldenValidationTests`: 5 tests passed。

既有 Plane golden 证明真实 parser 产生的有限 basic/function corpus 与 facade 一致；本轮新增的 policy tests 证明 legacy public entry point 已经经过 projection，而不是仍走旧 switch。

## 10. Validation Gate

本轮完成前需要满足：

- [x] `AlgebraEvaluator` 不再拥有第二套递归 evaluator；
- [x] finite Plane golden 保持数值一致；
- [x] structured errors 不穿过 legacy `Double?`；
- [x] Infinity/NaN 不穿过 legacy `Double?`；
- [x] floor/ceil semantic capability 不意外开放给 legacy Plane；
- [x] MathCore targeted tests 通过；
- [ ] source-analysis overflow crash 已修复；
- [ ] App-level Plane preview/sampling golden 可执行；
- [ ] Graphing 与 legacy Plane 的统一执行边界已完成验证。

因此本轮状态是：**numeric entry-point delegation ready at MathCore package level; not ready for full App/Plane migration sign-off.**

## 11. Files Changed

本轮实际 CAS 代码和测试变化：

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraEvaluationFacade.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraEvaluator.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/AlgebraEvaluationCompatibilityPolicyTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/AlgebraEvaluationShadowComparisonTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/EvaluatorContractTests.swift`
- `eMathica/Documentation/cas-audit/CAS_P0.5_B3B_NumericDelegation.md`

未修改 Plane production、Graphing sampler、SamplingExperiments、FormulaKeyboard、FormulaDisplaySwiftUI 或 App test target。

## 12. Recommended Next Iteration

下一轮最高价值切片不是新增函数，而是解除 source-analysis P0：

1. 为 `AlgebraCore.analyzePlaneLatex` 建立 non-finite analysis regression test；
2. 定位并修复 `Double` → `Int` 的非有限转换边界；
3. 让分析失败成为结构化 diagnostic，而不是 process fatal；
4. 再建立真实 `PlaneLegacyExplicitSampling`/`ProjectPreviewRenderer` 的 package/App golden seam；
5. 最后才评估是否允许 semantic `floor`/`ceil` 或新增函数进入 Plane vocabulary。

符号化简和推导步骤应排在这些边界稳定之后，并以新的 semantic expression + derivation-step contract 为入口。

## 13. Repository Changes

- 本轮生产代码修改：仅 MathCore numeric entry-point delegation；未修改 App/Plane/Graphing/UI 生产链路。
- 未执行 reset、stash、restore、checkout。
- 未 commit。
- 未 push。
