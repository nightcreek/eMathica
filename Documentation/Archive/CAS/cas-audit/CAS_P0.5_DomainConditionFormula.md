# CAS P0.5 — DomainConditionFormula Boundary

## 1. Purpose

`DomainConditionSet` 继续表示旧结果 API 中的条件合取。本轮新增独立的
`DomainConditionFormula`，为后续不等式解集和分支条件提供可表达析取的语义层，
不改变既有 `domainConditions: [DomainCondition]` schema。

实现位置：

```text
SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/DomainConditionFormula.swift
```

## 2. Model

公式节点包括：

```swift
condition(DomainCondition)
conjunction([DomainConditionFormula])
disjunction([DomainConditionFormula])
tautology
contradiction
```

公式是 `Codable`、`Equatable` 和 `Sendable`，不依赖 UI、LaTeX 或
FormulaDisplay 类型。

## 3. Implemented Semantics

本轮只实现可证明的实数关系：

```text
x > 0 ∨ x = 0  → x >= 0
x < 0 ∨ x = 0  → x <= 0
x > 0 ∨ x <= 0 → tautology
x < 0 ∨ x >= 0 → tautology
x = 0 ∨ x != 0 → tautology
```

同时支持：

- 合取/析取嵌套展开；
- 合取中的恒真条件移除；
- 析取中的矛盾条件移除；
- 合取遇到矛盾、析取遇到恒真时的短路；
- 精确整数/有理数/有限十进制条件分类。

## 4. Derivation Contract

`DomainConditionFormulaStep` 记录：

- `rule`；
- `before` 公式；
- `after` 公式；
- 解释文本。

代表性规则包括：

- `mergeDisjunctiveRelations`；
- `conjunctionWithContradiction`；
- `disjunctionWithTautology`；
- `classifyExactCondition`。

公式化简不伪造普通 `Expr` 推导步骤，避免把条件逻辑误表示为代数表达式变换。

## 5. Compatibility Boundary

当前 `CASEvaluationResult`、`FractionReductionResult` 和
`CASOperationPresentation` 仍使用 `DomainConditionSet` 及兼容数组。
`DomainConditionFormula` 暂作为独立 Core 能力，尚未强行替换旧结果模型。

这样可以先验证析取语义和规则终止性，再决定如何将不等式解集接入
`CASOperationResult` 与 Workspace。

## 6. Tests

`DomainConditionFormulaTests` 覆盖：

- 严格不等式与等式合并为非严格不等式；
- 互补关系归约为恒真；
- 合取/析取恒真与矛盾身份元；
- 精确条件分类；
- Codable round-trip；
- 推导规则及 before/after。

## 7. Explicit Non-Goals

本轮不实现：

- 一般条件蕴含；
- 变量区间求交/并；
- 多变量不等式求解；
- 函数定义域的完整逻辑证明；
- 直接改变现有 Evaluation/Fraction Codable schema。

下一阶段应将公式模型与有限的一元不等式解集模型连接，并继续保留旧数组 API。
