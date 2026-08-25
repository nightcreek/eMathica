# CAS Foundation — Structured Assumptions and Conditional Transformations

## 1. Workspace Baseline

两个仓库均保留既有 dirty worktree。本轮没有 reset、stash、restore、checkout、commit、push，也没有修改 FormulaKeyboard、SamplingExperiments 或 plot sampling。

| Repository | Branch | HEAD | Upstream status | Worktree |
|---|---|---|---|---|
| SharedLibraries | `main` | `16b2af582b8e3cc51d1dc8a3dc230eb50850c881` | ahead 17 | dirty；已有 CAS/Algebra/WorkspaceKit/FormulaKeyboard 修改 |
| eMathica | `main` | `288677d182062523d061b4bd586a3c5d042e90b2` | ahead 5 | dirty；已有 Plane 修改和 CAS audit 文档 |

## 2. Existing Conditional Semantics

当前已有两类条件设施：

- `DomainCondition` / `DomainConditionSet` / `DomainConditionFormula`：表达关系节点上的实数域条件，主要服务分式、方程和不等式结果。
- `DerivationStep.conditions: [String]`：面向文案的条件说明，不能被证明器或测试直接组合。

本轮没有替换既有关系条件；新增更小的 `MathematicalAssumption` 模型，负责“某个语义表达式满足非零、正数、负数、实数”等证明入口。

## 3. powerZero Risk

风险源位于：

`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/ExpressionSimplifier.swift`

旧路径在指数为整数 0 时直接记录 `powerZero` 并返回整数 1。该路径会影响：

- `simplify` / `simplifyWithSteps` 的语义结果。
- 所有调用简化器的 canonicalization、方程预处理和 CAS operation 结果。
- DerivationStep 展示步骤。

它不直接改变 `ExprEvaluator` 的数值定义域判断，但会在求值前改变表达式结构；因此可能掩盖 `0^0` 或未知底数的未定义性。

本轮验证了 `0^0`、`x^0`、`(x-x)^0`、`2^0`、`(-3)^0`、`exp(x)^0` 等路径。

## 4. Assumption AST

新增：

`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/MathematicalAssumptions.swift`

类型包括：

- `MathematicalPredicate`
- `MathematicalAssumption`
- `AssumptionTruthValue`
- `AssumptionSet`
- `SymbolicTransformationIssue`
- `SymbolicTransformationResult`

条件直接引用 `Expr` 和 `Symbol`，支持 `Codable`、`Hashable`、`Equatable`、`Sendable`，不依赖 UI、FormulaDisplay、LaTeX 或字符串解析。

## 5. AssumptionSet

`AssumptionSet` 是确定顺序、去重的语义事实集合，当前支持：

- 显式 `nonzero`、`positive`、`negative`、`nonnegative`、`integer`、`real`、`differentiable`。
- `contains` 精确查询。
- `proving(MathematicalPredicate)` 三值判断。
- Codable 往返。

本轮没有实现一般一阶逻辑、析取证明、复数分支、参数消元或全局定理证明。

## 6. Truth Model

`AssumptionTruthValue` 为：

- `proven`
- `disproven`
- `unknown`

可靠规则包括：

- 非零整数/有理数/有限 decimal/有限 real 可证明 nonzero 或 zero。
- 正数和负数可证明 nonzero。
- `exp(expr)` 在当前实数语义下可证明 positive 和 nonzero。
- 未知 Symbol 不猜测为正、负或非零。
- 精确零明确 disproves nonzero。

## 7. Symbol Identity

本轮将 `Expr`、`MatrixExpr`、`PiecewiseBranch` 补充为 `Hashable`，使条件可以基于完整语义结构去重和比较。

Symbol 比较保留：

- name
- role
- namespace

测试确认同名但不同 namespace 的 Symbol 不会互相证明 nonzero。仍有其他历史算法按名称白名单处理 Symbol，这不在本轮大规模迁移范围内。

## 8. Conditional Transformation Result

新增：

```swift
public enum SymbolicTransformationResult {
    case unchanged(Expr)
    case transformed(expression: Expr, assumptions: AssumptionSet, steps: [DerivationStep])
    case unsupported(SymbolicTransformationIssue)
    case invalid(SymbolicTransformationIssue)
}
```

该结果明确区分：

- 未发生变换。
- 在条件下完成变换。
- 算法不存在或暂不支持。
- 输入在当前语义域内非法。

## 9. Derivation Integration

`DerivationStep` 新增：

```swift
public var requiredAssumptions: AssumptionSet
```

`conditions: [String]` 保留为 legacy presentation projection。旧 Codable 文档若缺少该字段，会按空集合解码，保持兼容。

`powerZero` 在显式非零假设下产生结构化条件：

```text
before: x^0
after: 1
requiredAssumptions: nonzero(x)
```

## 10. Unsupported vs Invalid

当前 `SymbolicTransformationIssue` 至少区分：

- `zeroPowerBase(Expr)`：例如 `0^0`。
- `assumptionsUnknown(required:)`：为后续条件化接口预留。
- `unsupported(reason:)`：算法尚未实现。
- `invalid(reason:)`：语义域内非法。

旧 `Expr?` 求导 API 仍保留兼容行为；本轮只将新的 power simplification 路径接入结构化结果，不强行迁移全部 CAS API。

## 11. Existing Unsafe Rewrite Inventory

本轮只审计和处理最高风险项，其他风险记录如下：

- `u^0 → 1`：本轮已修复为保守/条件化行为。
- `u/u → 1`：当前没有发现对一般 Symbol 的无条件通用约分；已有分式路径附带 DomainCondition。
- `sqrt(u²) → u`：未发现一般规则；应保持未求值或使用 abs/条件结果。
- `sqrt(u)^2 → u`：未发现一般规则；定义域仍需未来建模。
- `log(a^b)`、`exp(log(u))`、`log(exp(u))`、`(u^a)^b`：未发现统一重写系统；未来不得直接添加无条件模板。
- 方程两边乘除、平方开方、对数方程变形：当前由受限 solver 处理，仍需条件和增根验证。

## 12. Implemented Fix

`ExpressionSimplifier.simplify` 现在使用空 `AssumptionSet` 执行保守简化：

- `2^0 → 1`
- `(-3)^0 → 1`
- `exp(x)^0 → 1`
- `0^0` 保持未化简；结构化 API 返回 `invalid(.zeroPowerBase(.integer(0)))`
- `x^0`、`y^0`、`abs(x)^0`、`(x-x)^0` 在未知非零性时保持未化简
- `x^0` 在显式 `nonzero(x)` 下变为 1，并保留 required assumption

## 13. Tests

新增：

- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/StructuredAssumptionTests.swift`

覆盖：

- exact literal truth。
- positive/negative imply nonzero。
- zero disproves nonzero。
- exp positivity。
- unknown Symbol。
- Symbol role/namespace identity。
- all power-zero boundary cases。
- explicit assumption transformation。
- DerivationStep structured condition。
- AssumptionSet 和 SymbolicTransformationResult Codable round-trip。

同时更新 `CASCoreTests`，不再把未知 `x^0` 视为无条件等于 1。

## 14. Compatibility

- `Expr` 增加 `Hashable` 不改变 Codable schema。
- `DerivationStep.requiredAssumptions` 使用 `decodeIfPresent`，旧文档缺失字段时默认为空集合。
- `ExpressionSimplifier.simplify` API 保持不变，但对未知底数采取更保守的数学语义。
- 没有修改 MathInputKit、FormulaDisplay、Workspace、Plane、FormulaKeyboard 或采样器生产逻辑。

## 15. Remaining Risks

- Assumption reasoning 仍是有限规则，不是完整证明器。
- `DerivationStep.conditions` 仍存在，部分旧算法尚未迁移到结构化条件。
- `CASOperationRequest` 尚未携带 AssumptionSet；本轮接入点是 MathCore simplifier API，避免扩大 dispatcher Codable contract。
- 因式分解仍是 Pattern-Only/二次有限算法。
- Symbol 名称白名单仍存在于部分多项式和图形路径。
- 其他根式、对数、幂复合变换仍缺少统一域和分支模型。

## 16. Ready / Not Ready for Further CAS Expansion

本轮基础目标已完成，但整体结论仍为 **Not Ready for Further CAS Expansion**。原因是条件模型刚建立，尚未覆盖全部已有变换；在此之前继续添加因式分解、积分或方程模板会重新引入无条件变换风险。

## 17. Recommended Next Iteration

下一轮建议：

1. 为 `CASOperationRequest` 设计向后兼容的可选 assumption context。
2. 将 `simplify` 的结构化结果接入 dispatcher，并区分 invalid/unsupported。
3. 把分式约分、根式规范化的已有 `DomainCondition` 迁移为共享 predicate/assumption 表达。
4. 继续保持未知条件不变换，暂不扩展新的数学能力。

## 18. Files Changed

本轮新增/修改：

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/Expr.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/MatrixExpr.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/PiecewiseExpr.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/MathematicalAssumptions.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/DerivationStep.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/ExpressionSimplifier.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/CASCoreTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/StructuredAssumptionTests.swift`
- `eMathica/Documentation/cas-audit/CAS_StructuredAssumptionsAndConditionalTransformations.md`

## 19. Validation

已执行：

- `StructuredAssumptionTests`：6/6 通过。
- `CASCoreTests`：16/16 通过。
- MathCore 全量测试：425/425 通过。
- MathInputKit 全量测试：118/118 通过。
- WorkspaceKit 全量测试：119/119 通过。
- eMathica generic iOS Simulator Debug build：成功；仅有既有 Plane/Preview/MathCore warning。
- `git diff --check`：SharedLibraries 与 eMathica 均通过。

## 20. Repository Changes

生产代码有结构化假设、Hashable 语义表达式、DerivationStep 条件字段和 powerZero 保守语义变更。没有修改 UI、FormulaDisplay、Plane、FormulaKeyboard、SamplingExperiments 或 plot sampling。没有提交、没有推送、没有清理既有修改。
