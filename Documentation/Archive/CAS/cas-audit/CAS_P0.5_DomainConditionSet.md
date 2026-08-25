# CAS P0.5 — DomainConditionSet Boundary

## 1. Decision

本轮在既有 `DomainConditionSet` 边界上增加精确条件状态分析，同时保留旧数组属性作为渐进迁移 API。

实现位置：

```text
SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/DomainConditionSet.swift
```

## 2. Semantics

集合表示条件的合取：

```text
{ x > 0, x != 0 }
```

构造器和 `formConjunction` 只做结构去重，以保留可审计的化简前状态；显式 `simplifyWithSteps()` 或 `conjunction(with:)` 才执行逻辑规范化。

当前逻辑层只做：

- 结构化 equality 去重；
- 插入顺序稳定；
- 两个集合的 conjunction 合并；
- `x > 0` / `x < 0` 蕴含 `x != 0` 时移除冗余非零条件；
- 精确整数、有理数和有限十进制条件的恒真/恒假判断；
- 同一表达式的互斥关系矛盾检测，例如 `x > 0 ∧ x <= 0`；
- Codable / Equatable / Sendable。

`DomainConditionSetStatus` 明确返回：

- `tautology`：条件集合为空或所有精确条件均被移除；
- `conditional`：仍有未判定的符号条件；
- `contradiction`：包含恒假条件或可判定的互斥关系。

当前不做：一般逻辑蕴含、复数域条件、函数等价性判断、析取或不等式求解。

`DomainConditionDerivationStep` 记录条件集合 before/after、规则
`strictInequalityImpliesNonZero` 和解释文本；它不伪装成单一 `Expr` 的
`DerivationStep`。

恒真移除和矛盾检测分别使用 `removeTautologicalCondition` 与
`detectContradiction` 规则；矛盾条件会保留原始证据，不被压缩为 `nil`。

## 3. Integrated Results

以下结果类型现在都以内置 `DomainConditionSet` 作为规范存储：

- `CASEvaluationResult`；
- `FractionReductionResult`。

两者以及 `CASOperationPresentation` 都在边界处暴露：

```swift
domainConditions: [DomainCondition]
```

以保持既有调用和 Codable schema 的兼容。新调用方可以使用：

```swift
domainConditionSet: DomainConditionSet
```

结果还保留：

```swift
domainConditionSteps: [DomainConditionDerivationStep]
```

`CASOperationPresentation` 提供 `domainConditionStatus`，并将条件步骤继续
投影给 Workspace；因此展示层不需要重新解释条件或重建推导过程。

## 4. Propagation

```text
CASEvaluator
  → DomainConditionSet
  → CASEvaluationResult
  → domainConditionSteps / status
  → CASOperationPresentation
```

```text
ExactFractionReducer
  → DomainConditionSet
  → FractionReductionResult
  → domainConditionSteps / status
  → CASOperationPresentation
```

Presentation 仍只消费结构化结果，不解析 LaTeX 或显示字符串。

## 5. Compatibility

旧结果和 presentation JSON 仍使用 `domainConditions` 字段。结果与 presentation 的自定义解码在缺失该字段时使用空集合，并在解码后应用当前条件规范化；自定义编码只输出兼容数组字段，不暴露内部存储细节。

这允许后续将条件集合扩展为逻辑树，而不立即破坏已有 Workspace 或 App 数据。

## 6. Tests

新增 `DomainConditionSetTests`，覆盖：

- 去重和稳定顺序；
- conjunction 合并；
- fraction/evaluation 结果暴露规范集合；
- 集合 Codable round-trip。

本轮新增/更新测试覆盖：

- 结构去重与稳定顺序；
- 严格不等式蕴含非零条件；
- 非严格不等式不误删非零条件；
- 条件化简步骤的 before/after；
- 恒真条件移除和矛盾状态；
- 严格边界与非严格边界的区分；
- 结果与 presentation 的规范条件数组；
- Evaluation/Fraction 到 Presentation 的条件步骤和状态投影；
- presentation 旧数组 Codable 解码后的规范化；
- 集合 Codable round-trip。

新增的定向测试 14 项通过；完整 MathCore、WorkspaceKit 和 App 构建作为最终门禁。

## 7. Next Gate

下一阶段仍需在此窄规则之上增加条件表达式的逻辑层：

- conjunction / disjunction；
- 简单蕴含；
- 条件合并和规范顺序。
