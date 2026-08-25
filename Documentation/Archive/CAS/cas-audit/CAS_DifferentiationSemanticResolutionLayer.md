# CAS Differentiation Semantic Resolution Layer

## 1. Current Result Model

`DifferentiationResult` 当前区分：

- `success`：导数成立且条件已证明；
- `successWithConditions`：导数结构成立，但仍有 unresolved conditions；
- `invalid`：输入或外层定义域条件已冲突；
- `unsupported`：当前契约没有覆盖该表达式；
- `nondifferentiable`：目标点不可导，并携带结构化 `DifferentiationIssue`。

legacy `Expr?` projection 只允许 `success`。

## 2. State Resolution Design

新增 `DifferentiationStateResolver`，负责：

- 将 child result 解析为 success 或保留原 failure state；
- 在 outer rule 检查定义域时决定外层 invalid 是否覆盖 child state；
- 不对所有状态建立简单 total ordering。

当前策略：

- `ln` 先检查自身正定义域，再解析 child；因此 `ln(abs(x))` 在 `x=0` 返回 `invalid`；
- `sqrt` 保留 inner abs 的不可导语义，因此 `sqrt(abs(x))` 在 `x=0` 返回 `nondifferentiable`；
- `unsupported`、`invalid` 和 `nondifferentiable` 不互相压缩。

## 3. Assumption Reducer

新增 `AssumptionReducer`，仅执行保守谓词级归约：

- `positive(x)` 删除同一表达式上的 `nonnegative(x)`；
- `positive(x)` 删除同一表达式上的 `nonzero(x)`；
- `negative(x)` 删除同一表达式上的 `nonzero(x)`；
- 依靠 `AssumptionSet` 删除重复项；
- 不证明 `x² > 0`；
- 不执行复杂代数恒等式推理。

一个重要实现约束是：判断 unresolved 条件时排除该条件自身，不能把“required 中存在该条件”误认为“该条件已被证明”。

## 4. Domain Separation

`DifferentiationSuccess` 新增：

- `domainAssumptions`
- `differentiabilityAssumptions`

例如 sqrt：

```text
domainAssumptions:
nonnegative(x)

differentiabilityAssumptions:
positive(x)

requiredAssumptions:
positive(x)   // 最小 combined set
```

domain 分区保持无损，即使强 differentiability 条件覆盖了 combined set 中的弱 domain 条件。

## 5. Combination Tests

已覆盖：

- `ln(abs(x))`：`x=0` → `invalid`；`x!=0` → `success`；
- `sqrt(abs(x))`：无假设 → `successWithConditions`；`x=0` → `nondifferentiable`；
- `ln(sqrt(x))`：条件递归合并并区分 domain/differentiability；
- `sqrt(x)/x`：条件合并且 combined assumptions 最小化；
- legacy projection：任何 unresolved/conflict/non-differentiable 结果都不投影为 Expr。

另外，`AssumptionReducer` 覆盖 positive/nonnegative/nonzero 归约和 `exp(x)` 正性证明。

## 6. Remaining Risks

- `positive(sqrt(x)) -> positive(x)` 尚未加入 reducer；当前保留该条件，避免未经明确规则的复杂函数推理；
- condition implication 仍是有限安全规则集，不是 theorem prover；
- 其他未迁移求导规则仍可能使用 legacy fallback；
- outer domain policy 目前已在 ln/sqrt 组合中验证，但后续规则需要显式选择 precedence。

## 7. Ready / Not Ready for Power

对 power migration：**Ready for the next narrowly-scoped rule migration**。

本阶段已解决此前阻塞的两项基础问题：

- 外层 domain error 与 inner nondifferentiable 的状态解析；
- required assumptions 的保守最小化与 domain 分区。

仍不代表整个 CAS 已完成；power 迁移仍必须单独定义其 exact/real domain 和 differentiability conditions。

## 8. Files Changed

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/DifferentiationResolution.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/DifferentiationContract.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/MathematicalAssumptions.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SymbolicDifferentiatorStepTests.swift`
- `eMathica/Documentation/cas-audit/CAS_DifferentiationSemanticResolutionLayer.md`

未新增求导公式，未迁移 power，未修改 solver、integral、factorization、Plane、Graphing、UI。

## 9. Validation

已执行 focused differentiation tests：

```text
swift test --quiet --filter SymbolicDifferentiatorStepTests
```

结果：44 tests，0 failures。

最终交付前执行 MathCore 全量测试和 `git diff --check`；warning 仅记录既有仓库 warning。

## 10. Repository Changes

- 生产代码：增加状态解析、保守条件归约和 domain/differentiability 结果字段；
- 测试：增加状态优先级、条件归约和分区测试；
- 文档：新增本语义解析层文档；
- 未提交；
- 未推送；
- 既有 dirty 修改未清理、覆盖或提交。
