# CAS Differentiation Result Semantics Audit

## 1. Workspace Status

`SharedLibraries` 当前分支为 `main`，HEAD 为 `16b2af582b8e3cc51d1dc8a3dc230eb50850c881`，相对 `origin/main` ahead 17，工作树在本阶段开始前已 dirty。`eMathica` 当前分支为 `main`，HEAD 为 `288677d182062523d061b4bd586a3c5d042e90b2`，相对 `origin/main` ahead 5，工作树同样已 dirty。既有修改未清理、覆盖、提交或推送。

## 2. Existing Differentiation Result Model

当前 `DifferentiationResult` 状态为：

| 状态 | 当前语义 |
|---|---|
| `success` | 导数和全部所需条件均已证明 |
| `successWithConditions` | 导数结构可构造，但存在 unresolved assumptions |
| `invalid` | 输入或变换条件已被证明冲突/非法 |
| `unsupported` | 当前求导契约不覆盖该表达式或规则 |
| `nondifferentiable` | 表达式在目标点不可导，带结构化 `DifferentiationIssue` |

`DifferentiationAssumptionContext` 分离 input、required、unresolved 和 conflicts；递归规则通过 `including` 与 `addingRequired` 汇总。legacy projection 只投影 `success`。

## 3. Combination Audit

### `sqrt(abs(x))`

无假设时返回 `successWithConditions`，保留 abs 的 `nonzero(x)` 以及 sqrt 外层关于 `abs(x)` 的条件；legacy API 返回 `nil`。输入 `zero(x)` 时，当前递归结果保留 inner abs 的 `nondifferentiable`。

### `ln(sqrt(x))`

无假设时返回 `successWithConditions`，但当前条件没有被最小化为单一的 `positive(x)`，而是同时保留：

```text
nonnegative(x)
positive(x)
positive(sqrt(x))
```

这是条件保留正确但规范化不足。

### `ln(abs(x))`

当前存在状态优先级问题：

- `x = 0` 时，内层 abs 的 `nondifferentiable` 会先返回，外层 ln 尚未将 `ln(0)` 分类为 `invalid`；
- `x != 0` 时，当前假设模型不能由 `nonzero(x)` 推出 `positive(abs(x))`，所以结果仍为 `successWithConditions`，而不是 `success`。

### `sqrt(x) / x`

返回 `successWithConditions`，并保留：

```text
nonnegative(x)
positive(x)
nonzero(x)
```

条件没有丢失，且 derivation steps 中仍有结构化 required assumptions。

## 4. Condition Normalization

当前 `AssumptionSet` 支持安全的局部蕴含，例如 `positive(x) -> nonzero(x)` 和 `positive(x) -> nonnegative(x)`，但 `DifferentiationAssumptionContext` 会保留已被更强条件覆盖的 required assumptions，不执行最小条件集归约。

因此当前存在：

- `positive(x)` 与 `nonnegative(x)` 同时保留；
- `positive(sqrt(x))` 不会归约为 `positive(x)`；
- `nonzero(x)` 不会归约为 `positive(abs(x)`；
- 不同规则产生的同义条件可能以不同表达式形态保留。

结论：条件聚合是无损的，但不是最小化的。

## 5. State Classification

已确认：

- 未知定义域条件不会误报 `success`；
- `nondifferentiable` 不会被压缩为 `invalid`；
- `unsupported` 仍表示规则缺失，而非数学不可导；
- 组合表达式可能出现外层 domain error 被 inner `nondifferentiable` 遮蔽的问题；
- `ln(abs(x))` 的 `x=0` 分类目前不符合理想的外层优先级契约。

## 6. Derivation Integration

复杂表达式不会退化为字符串条件。已验证 derivation steps 中仍保存：

- `requiredAssumptions`
- 聚合后的 `unresolvedConditions`
- `conflicts`

展示字符串仅作为说明，未承担条件判断语义。

## 7. Legacy Projection

组合表达式只有在：

- unresolved 为空；
- conflicts 为空；
- 结果不是 `nondifferentiable`；
- 结果是 `success`；

时才返回 `Expr`。`sqrt(abs(x))`、`ln(sqrt(x))`、`sqrt(x)/x` 在无假设时均返回 `nil`，没有丢弃条件。

## 8. Tests

新增审计测试位于：

`SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SymbolicDifferentiatorStepTests.swift`

覆盖：

- sqrt + abs；
- ln + sqrt；
- ln + abs；
- sqrt + division；
- nondifferentiable propagation；
- required assumption normalization；
- derivation structured fields；
- legacy projection。

测试将当前两个语义缺口明确固化为审计基线，而不是掩盖：外层 ln domain precedence、以及 `abs` 正性条件的归约。

## 9. Remaining Risks

P1：外层规则在 inner result 失败时过早返回，可能遮蔽更高优先级的外层 domain invalid。

P1：缺少基于 AST 的条件蕴含/归约层，导致 required assumptions 非最小。

P2：组合条件没有统一的 canonical predicate normal form，例如 `positive(abs(x))` 与 `nonzero(x)` 的等价关系没有表达。

P2：当前状态聚合没有公开的优先级策略文档，`invalid` 与 `nondifferentiable` 在深层组合中的优先级仍依赖规则实现顺序。

## 10. Ready / Not Ready for Power Migration

结论：**Not Ready for power migration**。

原因不是现有规则会静默返回错误导数，而是复杂组合下仍存在：

1. 外层 domain invalid 被 inner nondifferentiable 遮蔽；
2. required assumptions 无法最小化；
3. 同一数学条件的不同 AST 表达形式无法统一证明。

在迁移 power 前，应先建立结果状态优先级和条件规范化契约。

## 11. Files Changed

- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SymbolicDifferentiatorStepTests.swift`
- `eMathica/Documentation/cas-audit/CAS_DifferentiationResultSemanticsAudit.md`

本轮未修改生产代码，未迁移任何求导规则。

## 12. Validation

已执行 focused audit test：

```text
swift test --quiet --filter SymbolicDifferentiatorStepTests
```

结果：44 tests，0 failures。

需在交付前执行 MathCore 全量测试和 `git diff --check`；既有 warning 预计仍为冗余 `public`、deprecated 等仓库警告。

## 13. Repository Changes

- 生产代码：未修改；
- 新增：组合结果语义审计测试与审计文档；
- 未提交；
- 未推送；
- 既有 dirty 修改未清理、覆盖或提交。
