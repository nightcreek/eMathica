# CAS Foundation — Assumption Canonicalization and Legacy Fraction Migration

## 1. Workspace Baseline

| Repository | Branch | HEAD | Working tree | Upstream |
|---|---|---|---|---|
| SharedLibraries | `main` | `16b2af582b8e3cc51d1dc8a3dc230eb50850c881` | dirty；既有 CAS、Algebra、WorkspaceKit 和未跟踪文件均保留 | `origin/main`, ahead 17 |
| eMathica | `main` | `288677d182062523d061b4bd586a3c5d042e90b2` | dirty；既有 Plane 修改和 audit 文档均保留 | `origin/main`, ahead 5 |

## 2. Legacy Fraction Call-Site Inventory

代码搜索覆盖 MathCore、MathInputKit、WorkspaceKit、eMathica App、Plane、Graphing、solver、simplifier、dispatcher、tests 和 previews。

实际 `ExactFractionReducer` 生产引用只有：

- `CASOperationDispatcher.fractionReducer`：统一 CAS 生产入口，已使用 `reduceWithAssumptions`。
- `ExactFractionReducer` 内部：旧算法已下沉为私有 `reduceLegacyWithSteps`，仅由 assumption-aware 路径在非零已证明时调用。

测试调用 `reduceWithSteps` 的位置均已改为验证保守兼容行为。没有在 MathInputKit、WorkspaceKit、Plane、Graphing 或 solver 中发现直接 fraction reducer 调用，也没有发现手写 `u/u -> 1` 的生产路径。

## 3. Unsafe Legacy Paths

上一轮的 public `reduce(_:)` 和 `reduceWithSteps(_:)` 曾可能直接暴露旧的条件约分结果。本轮已改为保守投影：

- 无假设且需要非零条件：返回 canonicalized 原表达式，并保留域条件；
- transformed：只返回已由 safe proof 允许的结果；
- invalid / unsupported：返回 structured diagnostic，不伪装成成功 unchanged；
- 私有 legacy 算法不再可被外部直接调用。

## 4. Migration Decisions

`CASOperationDispatcher` 保持使用 `reduceWithAssumptions`。public legacy API 保留以兼容已有客户端，但默认使用空 assumptions 并遵循保守语义。不能表达 structured conditional result 的 `Expr` 投影只在 transformed 已被证明时返回新表达式，否则返回原表达式或失败。

## 5. Assumption Identity Model

当前分三层：

1. Structural identity：AST 完全相同。
2. Canonical identity：通过 `AssumptionExpressionCanonicalizer` 后 AST 相同。
3. Mathematical equivalence：需要证明；本轮不实现。

`AssumptionSet` 在初始化和去重时存储 canonical assumption；predicate 查询也会 canonicalize 后再匹配。

## 6. Structural vs Canonical vs Mathematical Equivalence

`x + 1` 与 `1 + x` 属于 canonical identity；`x + 1` 与 `x + 2 - 1` 不因本轮规则自动视为数学等价。`nonzero(x*x)` 不推出 `nonzero(x)`，也不进行一般因式分解或零点证明。

## 7. Canonicalizer Architecture

文件：`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/AssumptionExpressionCanonicalizer.swift`

`AssumptionExpressionCanonicalizer` 是独立、纯语义、无 UI 的值类型。它只消费和返回 `Expr` / assumption predicate，不依赖 LaTeX、FormulaDisplay、SwiftUI 或完整 simplifier，也不生成 derivation steps。

规范化过程递归、确定且幂等。AssumptionSet 负责存储 invariant；canonicalizer 本身不承担 theorem proving。

## 8. Safe Canonicalization Rules

已实现的无条件规则：

- 递归 AST canonicalization；
- associative `add` / `multiply` flatten；
- 标量加法去除 `+ 0`；
- 标量乘法去除 `* 1`，发现 `* 0` 返回 `0`；
- 标量加法和乘法按结构比较排序；
- unary double-negation；
- integer / exact rational 约分和正分母规范化；
- 完整 Symbol identity 排序：name、role、namespace；
- function 参数顺序保持不变；
- divide、power、matrix、vector 等不执行条件敏感变换。

这些规则只使用恒等元、结合律、标量交换律和精确有理数表示，不改变定义域。

## 9. Explicitly Forbidden Canonicalization Rules

canonicalizer 明确不执行：

- `x / x -> 1`；
- `x^0 -> 1`；
- 根式展开、根式有理化；
- 对数/指数逆变换；
- 因式分解、约分、方程求解；
- `nonzero(x*x) -> nonzero(x)`；
- 一般数学等价证明；
- LaTeX 或 display string 往返。

包含 vector、tuple、matrix、relation、piecewise 等非标量节点的加法/乘法不排序，避免假设非交换结构可交换。

## 10. Symbol Identity

排序和去重不使用 name-only 或 display 文本。`Symbol` 的 name、role、namespace 均参与比较。

因此：

- 同名同 role 同 namespace：可 canonical match；
- 同名不同 namespace：不 match；
- 同名不同 role：不 match；
- Unicode symbol：保留完整 name；
- builtin constant 与 user symbol：仍由 Expr case 区分，不能互换；
- `constant(.pi)` 与 `symbol(Symbol(name: "π"))` 不相同。

## 11. Conflict Semantics

canonicalization 后，`zero(x + 1)` 与 `nonzero(1 + x)` 针对同一 canonical expression 产生冲突/反证关系。`positive`、`negative` 仍蕴含 `nonzero`；zero 与 nonzero/positive/negative 冲突。

矛盾集合继续使用 paraconsistent safety：`isContradictory == true`，`proving` 返回 unknown，不从矛盾推出任意事实。

## 12. Assumption Storage Invariant

canonicalization 发生在 `AssumptionSet.init`；`contains` 和 `proving` 对查询 predicate canonicalize；Codable decode 经过 init invariant。AssumptionSet 不保留原始 display/source expression，因为当前 presentation 以 derivation 的 structured expression 为真相来源。

## 13. Dispatcher and Presentation Impact

链路仍为：

```text
CASOperationRequest
 -> Intent bridge
 -> Workspace adapter
 -> dispatcher
 -> assumption-aware reducer
 -> DerivationStep.requiredAssumptions
 -> presentation domain conditions
```

Fraction presentation 从 required assumptions 生成域条件，并由 `DomainConditionSet` 去重。Canonical match 不会产生重复条件。

## 14. Tests and Counterexamples

新增覆盖：

- `x + 1`, `1 + x`, `(x + 0) + 1`, `1 + (0 + x)` canonical 相同；
- `2*x`, `x*2`, `1*(x*2)` canonical 相同；
- subtraction、division、function argument 顺序保持不同；
- canonical-equivalent zero/nonzero assumptions；
- namespace/role identity；
- canonical-equivalent fraction numerator/denominator；
- 无假设 `x/x` 保持不变；
- 显式非零假设后约分；
- `exp(x)/exp(x)`；`0/0`；`2/2`；
- Codable round-trip 和旧 JSON 兼容。

## 15. Compatibility

保留 `reduce(_:)`、`reduceWithSteps(_:)`、`CASOperationRequest` 以及旧 Codable 字段。变化仅在于 legacy fraction API 不再返回丢失条件的无条件约分结果；这是安全兼容投影的必要行为。

## 16. Remaining Legacy APIs

`reduce(_:)` 与 `reduceWithSteps(_:)` 仍然存在，但已经是保守 projection，不再直接暴露私有 legacy reducer。后续可在无调用方依赖后进一步标记 deprecated，但本轮不删除 API。

## 17. Remaining Assumption Limitations

- canonical identity 不是 mathematical equivalence；
- 没有一般零点、正性或定义域证明；
- 未处理 `nonzero(x*y)`、`nonzero(x^2)` 等推理；
- assumptions 尚无独立 schema version；
- 非标量类型的完整 algebraic type system 仍未建立，因此 canonicalizer 对复杂结构采取保守策略。

## 18. Ready / Not Ready for Differentiator and Solver Migration

Not Ready for broad differentiator/solver assumption migration。canonical identity 和 legacy fraction 边界已经稳定，但 differentiator 与 solver 仍需要各自的条件 contract、域条件和 structured result 设计；本轮不在未定义 contract 上继续叠加功能。

## 19. Recommended Next Iteration

先定义 differentiator 的 assumption contract：区分输入假设、函数定义域、步骤所需条件和 unresolved condition；再迁移一个已有导数规则，保持 structured unsupported/invalid，不新增导数数学规则。

## 20. Files Changed

本轮新增/修改的主要文件：

- `EMathicaMathCore/CASCore/AssumptionExpressionCanonicalizer.swift`
- `EMathicaMathCore/CASCore/MathematicalAssumptions.swift`
- `EMathicaMathCore/CASCore/ExactFractionReducer.swift`
- `EMathicaMathCoreTests/ExactFractionReducerTests.swift`
- `EMathicaMathCoreTests/StructuredAssumptionTests.swift`
- `eMathica/Documentation/cas-audit/CAS_AssumptionCanonicalizationAndFractionMigration.md`

其他已有 dirty 文件未清理、未覆盖。

## 21. Validation

已执行：

- MathCore 全量：425/425 tests passed；
- MathInputKit 全量：118/118 tests passed；
- WorkspaceKit 全量：119/119 tests passed；
- focused canonicalizer / fraction tests：22 tests passed；
- WorkspaceKit Debug build：成功；
- 编译过程仅出现既有 redundant `public` / deprecated declaration warnings；
- `git diff --check`：通过；
- 未修改 Plane、Graphing、FormulaKeyboard、SamplingExperiments 或 plot sampling。

未发现本轮新增 warning 类别或失败。

## 22. Repository Changes

- SharedLibraries CAS 生产代码：已修改；
- eMathica App 生产代码：未修改；
- 审计文档：已创建；
- commit：未创建；
- push：未执行；
- reset/stash/restore/checkout：未执行。
