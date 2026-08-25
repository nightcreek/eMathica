# CAS P0.5 — Symbolic Domain Conditions in Evaluation Results

## 1. Scope

本轮将“有效但尚未数值求值的符号函数表达式”的定义域条件纳入结构化 CAS 结果。

实现位置：

```text
SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CASEvaluation.swift
SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CASOperationPresentation.swift
```

这不是完整符号不等式求解；它只声明当前函数表达式成立所需的基础条件。

## 2. Result Contract

`CASEvaluationResult` 内部新增规范存储 `DomainConditionSet`，并继续暴露兼容数组属性：

```swift
public var domainConditions: [DomainCondition]
```

同时提供：

```swift
public var domainConditionSet: DomainConditionSet
```

默认值为空，旧初始化调用保持兼容。解码时缺失该字段会得到空数组，以兼容旧结果数据。

`CASOperationPresentationBuilder` 在 evaluation projection 中继续传递这些条件，因此展示层不需要重新解析表达式。

## 3. Conditions Generated

当结果为 `CASValue.unevaluated` 且函数参数包含未解析符号时：

```text
sqrt(x)      → x >= 0
ln(x)        → x > 0
lg(x)        → x > 0
tan(x)       → cos(x) != 0
logBase(b,x) → b > 0, b != 1, x > 0
```

嵌套表达式会递归收集条件，并通过 `DomainConditionSet` 去除重复条件；结果边界还会应用当前唯一的逻辑化简规则：严格不等式蕴含对应表达式非零，因此 `x > 0 ∧ x != 0` 保留为 `x > 0`。

纯数值参数不生成多余条件：

- `sqrt(4)` 直接返回 exact `2`；
- `sqrt(2)` 可以保持 unevaluated，但不会产生无意义的 `2 >= 0`；
- `sqrt(-1)` 返回 domain diagnostic，而不是 unevaluated。

## 4. Execution Flow

```text
Expr
  → CASEvaluator
  → exact / approximate / unevaluated
  → domainConditions(for unevaluated expression)
  → CASOperationPresentation
```

分式约分已有独立的 `DomainCondition` 传播路径；`FractionReductionResult` 现在也以内置 `DomainConditionSet` 作为规范存储。本轮使函数定义域条件与该既有结果模型汇合。

## 5. Steps and Verification

定义域条件不会伪造一个数值求值步骤。对 unevaluated 结果，已有 retain-unevaluated step 保留；条件独立出现在 `domainConditions` 中，条件化简过程出现在 `domainConditionSteps` 中。

例如：

```text
sqrt(x)
→ retain unevaluated sqrt(x)
条件：x >= 0
```

## 6. Tests

新增测试：

- `CASOperationDispatcherTests.testEvaluateOperationCarriesSymbolicDomainConditions`
- `CASOperationPresentationTests.testEvaluationPresentationCarriesSymbolicDomainConditions`

保留并验证：

- 分式约分的分母非零条件；
- fraction presentation 条件传播；
- Codable round-trip。

本轮定向验证：23 tests passed；完整 MathCore 与 WorkspaceKit 回归继续作为最终验证门。

## 7. Compatibility and Limits

保留：

- `CASEvaluationResult` 既有初始化方式；
- `domainConditions: [DomainCondition]` 兼容属性；
- `FractionReductionResult` 的兼容数组属性；
- 旧 Codable 结果缺少 `domainConditions` 时的解码行为；
- numeric domain errors 的既有 `ExprDiagnostic` 映射。

尚未实现：

- 一般条件的逻辑合取/析取规范化；
- 除严格不等式蕴含非零之外的条件化简；
- 分式、函数和方程条件的统一合并；
- 基于条件的分支求解和不等式求解。

下一阶段应在 `DomainConditionSet` 之上增加逻辑组合和条件化简，再将其接入简化、方程求解和不等式求解。
