# CAS P0.5-B3-A.5 — Plane Golden Validation and Delegation Policy

## 1. Workspace Baseline

本轮审计基于当前工作树，而不是附件中的历史 HEAD：

| Repository | Branch | HEAD | Upstream | Ahead/behind | Working tree |
|---|---|---|---|---|---|
| SharedLibraries | `main` | `16b2af582b8e3cc51d1dc8a3dc230eb50850c881` | `origin/main` (`git@github.com:nightcreek/SharedLibraries.git`) | `17/0` | dirty；存在既有 CAS、Graphing、WorkspaceKit 和 FormulaKeyboard 修改及未跟踪文件 |
| eMathica | `main` | `288677d182062523d061b4bd586a3c5d042e90b2` | `origin/main` (`git@github.com:nightcreek/eMathica-Core.git`) | `5/0` | dirty；存在既有 Plane 修改及未跟踪 `Documentation/cas-audit/` |

本轮没有执行 reset、stash、restore、checkout、commit 或 push，也没有清理工作树。当前 `AlgebraEvaluator.swift` 已在既有未提交差异中改为调用 facade；这与本阶段“不得切换旧 evaluator”的前置约束不一致，因此不能把本轮结论描述为“切换尚未发生”。本轮没有覆盖、回退或继续修改该差异。

## 2. Scope

本阶段只验证 Plane 真实可达的 Algebra 输入、legacy `Double?` 行为、新 facade 结果和兼容投影策略。没有修改 `AlgebraEvaluator`、Plane 生产代码、Graphing sampler、SamplingExperiments、FormulaDisplaySwiftUI 或 FormulaKeyboard；没有新增 CAS 运算能力。

## 3. Plane Expression Source Inventory

主要生产链路为：

```text
PlaneCommandHandler / PlaneExpressionService
  -> AlgebraCore.analyzePlaneLatex
  -> analysis.classification.renderExpression (AlgebraExpression)
  -> PlaneLegacyExplicitSampling.semanticExpression
  -> ExprEvaluator / graph sampler
```

`PlaneExpressionService.buildExpression` 位于 `eMathica/CalculatorModules/Plane/Services/PlaneExpressionService.swift`，负责把用户文本送入 `AlgebraCore.analyzePlaneLatex`。`PlaneLegacyExplicitSampling.semanticExpression(from:)` 位于 `eMathica/CalculatorModules/Plane/Services/PlaneLegacyExplicitSampling.swift`，在转换前调用 `AlgebraEvaluationCompatibilityPolicy.allowsLegacyProjection`，再通过 `toSemanticExprResult()` 生成 `Expr`。抽样循环对结果要求 `.value` 且 `isFinite`，否则结束当前 segment。

文档恢复和对象预览使用保存的表达式/语义 intent；本轮未发现它们向 AlgebraEvaluator 注入新的 Algebra 节点。App 中的 MathInput lowering 可以构造更丰富的语义函数，但这不等于 Plane 的 Algebra parser 已向用户暴露这些函数。

## 4. Plane Function Vocabulary

| Node / function | Plane parser/render expression | Legacy Algebra path | Facade / semantic path | Decision |
|---|---|---|---|---|
| number | yes | yes | yes | Preserve |
| symbol | yes | yes；`pi`、`e` 为保留常量 | yes；adapter 映射为 `.constant` | Preserve |
| add / multiply | yes | yes | yes | Preserve |
| divide / power | yes | yes | yes | Preserve；失败时收紧为 nil |
| nested expression / unary minus | yes；由分析结果表达 | yes | yes | Preserve |
| `sqrt` | yes，golden 使用 `\\sqrt{x}` | yes | yes | Preserve |
| `exp` | yes | yes | yes | Preserve |
| `ln` / `log` | yes | yes；两者按自然对数处理 | yes；`log` 映射为 semantic `.ln` | Preserve product semantics |
| `sin` / `cos` / `tan` | yes | yes | yes | Preserve；按弧度 |
| `abs` | yes | yes | yes | Preserve |
| `floor` / `ceil` | 当前 Plane Latex 分析不把它们作为可用 Algebra function vocabulary 暴露 | 旧 evaluator 不支持 | facade 支持 | Defer；不得因 facade 能力自动扩展 Plane |
| `lg` | 当前 Plane Algebra render path 不可确认可达；现有 parser golden 将其视为非支持词汇 | 不支持 | 语义 core 有 `.lg`，但 Algebra adapter 不映射 | Reject / Defer |
| `logBase` | AlgebraExpression 是单参数 function，无法表达二参数调用 | 不支持 | semantic core 支持二参数，但 adapter 返回 arity/conversion failure | Reject；不增加 Algebra 节点 |
| equation / relation | 不是 Plane explicit numeric Algebra sampling 输入 | 不属于 `AlgebraEvaluator` 数值入口 | semantic `Expr` 可表达 | Defer to semantic relation/CAS path |
| unknown / malformed | 分析诊断或无 render expression | `nil`/不可投影 | conversion failure / evaluation failure | Reject；保留诊断 |

上述“Plane parser”结论由 `PlaneAlgebraGoldenValidationTests.planeParserProducesGoldenAlgebraExpressions` 与 `planeParserDoesNotExposeUnsupportedFunctionVocabulary` 实际验证；不能从 `MathFunction` enum 的 case 单独推断 Plane 已支持该函数。

## 5. Golden Corpus

可执行 corpus 位于 `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/PlaneAlgebraGoldenValidationTests.swift`。有限值样本包含：

```text
0, -0.0, 1, x, x+1, 2*x, x/2, x^2, (2*x+1)^2,
pi, e, pi*x, e^x, sqrt(x), exp(x), ln(x), log(x),
sin(x), cos(x), tan(x), abs(x)
```

共 22 个有限/合法表达式样本；另有 `-(x+1)` parser coverage，以及除零、负数开方、非正数对数、非有限变量和溢出样本。每个有限样本都同时比较 legacy 值、facade `.value` 和期望数值，容差为 `1e-10`。

## 6. Legacy Consumer Behavior

| Result | 当前 Plane 行为 |
|---|---|
| finite `Double` | 构造 `WorldPoint` 并加入当前 segment |
| `nil` / 非 `.value` | 跳过当前采样点并 flush 当前 segment |
| `NaN` / `Infinity` | `isFinite` 检查失败，跳过点；不进入几何点数组 |
| domain failure | 以非 `.value` 处理，断开 segment |
| missing variable | semantic evaluator 返回失败，断开 segment |
| unsupported/conversion failure | `semanticExpression` 返回 nil，整个采样调用返回空 segments |

证据是 `PlaneLegacyExplicitSampling.sample` 的 `.value` + `isFinite` guard，以及 `semanticExpression(from:)` 的 compatibility guard。该路径没有把 evaluator issue 直接交给 Plane UI issue collector；采样层主要表现为 segment 被截断或为空，因此仍存在 silent failure 的产品层限制。

## 7. Facade Behavior

`AlgebraEvaluationFacade.evaluate` 位于 `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraEvaluationFacade.swift`：

- 非有限变量返回 `.evaluationFailure(.nonFiniteVariable(name:))`；
- conversion 失败返回 `.conversionFailure(AlgebraSemanticConversionIssue)`；
- semantic domain failure 返回 `.evaluationFailure(.evaluator(EvaluationIssue))`；
- 非有限结果返回 `.evaluationFailure(.evaluator(.nonFiniteResult))`；
- 只有有限数值返回 `.value(Double)`。

这使 facade 的诊断比 legacy `Double?` 更丰富，但 Plane 当前 numeric consumer 仍需要 compatibility projection 才能保持旧 API 外观。

## 8. Compatibility Classification

| Difference | Classification | B3-B policy |
|---|---|---|
| finite common expression | Preserve | 返回同一有限 Double，允许 `1e-10` 数值容差 |
| domain failure / missing variable / unsupported | Preserve user-visible failure | legacy projection 为 nil，内部保留 facade issue |
| NaN/Infinity input or output | Tighten | 不把非有限值暴露给几何层，投影为 nil |
| `log` -> semantic `ln` | Preserve product semantics | golden 固定自然对数语义；不在本轮修改 UI 文案 |
| `pi` / `e` shadowed in variables | Preserve constants | adapter 先识别常量；变量字典中的同名键不得覆盖常量 |
| floor / ceil | Expand in facade, Defer in Plane | facade 可算，但 compatibility policy 明确禁止 legacy projection |
| lg / logBase | Reject / Defer | 不把不支持或错误 arity 改写为其他函数 |
| conversion failure -> unknown | Tighten | Plane 入口返回 nil；不生成 `.unknown` 参与几何计算 |

## 9. `log` Validation

`AlgebraSemanticAdapter.mappedFunction` 将 `log` 与 `ln` 都映射到 semantic `.ln`。当前 golden 已验证 `log(10)` 与 `Foundation.log(10)` 一致；`ln(e)` 与 `ln(0)` / `ln(-1)` 分别覆盖合法和定义域失败。`AlgebraEvaluationShadowComparisonTests` 还固定了旧 Algebra `log` 的自然对数行为。

因此 B3-B 应保持当前自然对数产品语义。`lg` 不应通过字符串别名偷偷映射为 `log`；如果产品以后需要常用对数，应新增明确输入/语义协议并单独 golden。

## 10. `pi` / `e` Validation

golden 覆盖 `pi`、`e`、`pi*x` 和 `e^x`，并故意传入 `variables["pi"]`、`variables["e"]`。结果仍为数学常量值，说明 Algebra adapter 的常量识别优先于用户变量环境。当前 AlgebraExpression 无法表达“同名普通变量”与保留常量的区分；这是既有模型限制，不在 B3-B 通过变量字典规则放大。

## 11. floor / ceil Decision

选择 **Defer**。当前 Plane 的 Algebra parser golden 不暴露 `floor` / `ceil`，而 semantic evaluator 已能直接计算二者。`AlgebraEvaluationCompatibilityPolicy.allowsLegacyProjection` 明确返回 false，测试同时确认 facade 得到 `2` / `3` 而 legacy compatibility 结果为 nil。

这不是对 facade 能力的否定，也不是现有 Plane 行为的兼容扩展。只有 Plane parser/UI/schema 明确暴露该函数、历史文档语义冻结并有 Plane golden 后，才可另立 Expand 变更。

## 12. `lg` / `logBase` Boundary

`AlgebraExpression.function` 只有一个参数，因此不能无损表示 `logBase(base, value)`。adapter 对 `logBase` 返回 `unsupportedFunctionArity`，不能把它误映射成 `.ln`。`lg` 在当前 Algebra adapter 与旧 evaluator 均不支持；semantic core 中存在相关能力不改变 Plane Algebra 输入边界。

## 13. Non-Finite Input Policy

非有限变量由 facade 在环境适配前拒绝；golden 覆盖 `NaN` 和 `+Infinity`，现有 evaluator contract 还覆盖负 Infinity。Plane consumer 对结果使用 `isFinite`，因此 B3-B 应保持：变量或采样结果非有限时返回 nil/跳点，不允许进入 `WorldPoint`。

## 14. Non-Finite Output Policy

`exp(1000)`、除零和定义域错误已经覆盖。对 `exp(1000)`，legacy raw contract 不应把非有限值作为可用几何值暴露；facade 返回结构化 `.nonFiniteResult`。对 Plane 而言 projection 是 nil + internal diagnostic，而不是 `Double.nan`、`infinity` 或继续构造非法几何。

## 15. Preview Consistency

MathCore golden 已执行 parser/render-expression -> legacy/facade 数值对比，覆盖 `x+1`、`x^2`、`sqrt(x)`、`ln(x)`、`log(x)`、三角函数、`pi*x`、`e^x` 等共同支持样本。它证明了共同表达式在 evaluator 层一致。

App preview 的完整 XCTest target 当前未进入执行阶段：本次 targeted `xcodebuild test` 在链接时因 `EMathicaFormulaDisplaySwiftUI.FormulaDisplayView` / `FormulaDisplayStyle` 未定义而失败，同时报告 FormulaDisplay dependency-scan warning。因此不能把 renderer/thumbnail 的一致性写成已执行事实。静态上，`PlaneDraftPreviewService` 和 `PlaneLegacyExplicitSampling` 都通过 ExprEvaluator/semantic sampling 分支过滤非有限值；App 级 preview golden 需在该既有链接/依赖问题修复后重新执行。

## 16. Sampling Consistency

`EvaluatorContractTests.graphingExplicitSamplingMatchesDirectExprEvaluation` 已执行，验证 Expr-based graph sampling 与直接 ExprEvaluator 结果一致；`PlaneLegacyExplicitSampling` 的抽样循环也明确要求有限 `.value`。本轮没有修改 sampling 算法，也没有声称 App 级所有 preview/sampling 路径已运行通过。

## 17. Validation Gate

已执行并通过的 MathCore 定向 gate：

| Suite | Result |
|---|---:|
| `PlaneAlgebraGoldenValidationTests` | 6/6 |
| `AlgebraEvaluationCompatibilityPolicyTests` | 2/2 |
| `AlgebraEvaluationShadowComparisonTests` | 2/2 |
| `EvaluatorContractTests` | 17/17 |
| `AlgebraExpressionSemanticAdapterTests` | 11/11 |

这些测试验证了有限值、定义域错误、非有限输入/输出、log、pi/e、floor/ceil 策略和 graphing semantic sampling；它们没有证明 App XCTest target 已恢复。

## 18. Proposed Compatibility Projection

B3-B 的边界应保持为：

```text
AlgebraEvaluator.evaluate(expression, variables)
  -> AlgebraEvaluationFacade.evaluate(...)
  -> AlgebraEvaluationCompatibilityPolicy.projectLegacyValue(...)
  -> Double?
```

规则：`.value(finite)` -> `Double`；conversion failure、domain failure、missing variable、unsupported function、non-finite variable/result -> `nil`；floor/ceil 在 Plane compatibility projection 中继续拒绝。未来 Plane 主动迁移时，应另外传递 `AlgebraEvaluationResult` 或内部 issue，而不是把所有失败永久压缩成 nil。

当前生产代码已在既有 dirty diff 中采用 facade-backed `AlgebraEvaluator`。因此上面的结构是当前事实与 B3-B 目标的重合点，不是本轮新增的 production change。

## 19. B3-B File-Level Plan

1. 以 `AlgebraEvaluator.swift` 为唯一旧 API 入口，保留 `Double?` 签名。
2. 将旧递归实现保留为可回滚的 private legacy helper，或在 facade golden 完成后通过独立提交改为显式 legacy implementation；不能在本轮再改动。
3. 由 `AlgebraEvaluationCompatibilityPolicy` 集中负责 finite-only projection 与 deferred function gate。
4. Plane 生产调用方暂不需要同步修改；`PlaneLegacyExplicitSampling` 继续消费 `Expr`/finite result。
5. B3-B 必须保留当前 golden/shadow tests，执行前后比较相同 corpus、相同 tolerance 和相同 nil 行为。

## 20. Rollback Plan

优先采用“保留 private legacy implementation”的独立提交策略：facade-backed path 与 legacy helper 可由单一入口切换，golden tests 继续直接调用两者进行 shadow comparison。删除 legacy helper 的前提是：Plane golden、package-level consumer tests、App preview/sampling gate 均通过，且至少一个发布周期没有未解释差异。当前不执行回滚，因为工作树含有用户既有修改，任何 reset/restore 都越过本轮授权范围。

## 21. Risks

### P0 — 阶段前置约束偏差

- **证据**：`AlgebraEvaluator.swift` 当前 dirty diff 已从递归实现改为调用 `AlgebraEvaluationFacade().evaluateLegacyCompatible`。
- **影响**：无法把本轮作为“仅建立 golden、尚未切换 evaluator”的干净基线；回滚边界需要单独提交控制。
- **触发场景**：在未保存 legacy helper 的情况下继续 B3-B 或遇到 facade 与历史行为差异。
- **建议阶段**：B3-B 开始前先冻结并验证 legacy helper 与 facade 双路径。

### P1 — Plane 错误诊断仍被 legacy API 压缩

- **证据**：`PlaneLegacyExplicitSampling` 对 conversion/evaluation failure 返回空 segment；`AlgebraEvaluator` 对外是 `Double?`。
- **影响**：用户可见行为可保持，但 issue 原因不能稳定到达 Plane UI。
- **触发场景**：未绑定变量、定义域错误、unsupported function、文档恢复损坏。
- **建议阶段**：B3-B 保留内部 issue；Plane 主动迁移阶段再定义诊断投影。

### P1 — App 级 preview golden 仍不可执行

- **证据**：本次 targeted `xcodebuild test` 未进入 XCTest，链接阶段报告 `EMathicaFormulaDisplaySwiftUI.FormulaDisplayView`、`FormulaDisplayStyle` 等 undefined symbols，并报告 FormulaDisplay dependency-scan warning。
- **影响**：只能证明 MathCore evaluator/semantic sampling 一致，不能证明完整 preview/thumbnail UI 一致。
- **触发场景**：B3-B 需要依赖 App XCTest 作为唯一门禁时。
- **建议阶段**：修复现有链接/依赖基础设施后补跑；不应在本轮修复无关 target。

### P2 — parser 与 semantic function vocabulary 不一致

- **证据**：semantic core 支持 `floor`/`ceil`/`lg`/`logBase` 的部分能力，而 Plane Algebra golden 不暴露同等输入；`AlgebraExpression` 不能表达多参数 `logBase`。
- **影响**：后续扩展容易误把 core capability 当作 Plane compatibility promise。
- **触发场景**：直接把 MathInput lowering 的函数名接入 legacy Algebra path。
- **建议阶段**：Phase 0 冻结输入协议，后续按 Expand 单独批准。

### P2 — 采样层静默丢点

- **证据**：采样循环对失败或非有限值 flush segment，但没有把 `EvaluationIssue` 作为 Plane 诊断结果返回。
- **影响**：几何安全性较好，但用户难以区分定义域断点、未绑定变量和不支持函数。
- **触发场景**：`1/x`、`sqrt(x)`、`ln(x)` 或损坏文档。
- **建议阶段**：Plane 主动迁移/诊断协议阶段。

## 22. Ready / Not Ready for B3-B

结论：**Not Ready for B3-B 的干净实施；Ready for a gated planning handoff**。

已满足的 gate：Plane 可达常见 Algebra 节点和函数已列出；golden finite samples 无未解释数值差异；log、pi/e、非有限策略和 floor/ceil Defer 已通过 package tests；compatibility projection 有集中 policy 和测试；不依赖 App XCTest 才能执行 MathCore gate。

仍然阻塞干净 B3-B 的事项：

1. 当前 HEAD/dirty diff 已包含 evaluator 委托 facade 的生产变化，与本阶段禁止切换的基线冲突。
2. legacy 递归实现未在当前文件中保留为可独立回滚的 helper；不能把回滚安全性描述为已实现。
3. App preview/thumbnail 完整 golden 仍受既有 FormulaDisplaySwiftUI 链接/依赖阻塞。

因此下一步应先冻结双路径和回滚边界，再进入 B3-B；不能直接以当前工作树宣称 delegation-ready。

## 23. Files Changed

### Production

本轮未修改 production files。当前审计引用的既有实现包括：

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraEvaluator.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraEvaluationFacade.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraSemanticAdapter.swift`
- `eMathica/CalculatorModules/Plane/Services/PlaneExpressionService.swift`
- `eMathica/CalculatorModules/Plane/Services/PlaneLegacyExplicitSampling.swift`

### Tests

本轮未新增测试文件；使用既有未提交的：

- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/PlaneAlgebraGoldenValidationTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/AlgebraEvaluationCompatibilityPolicyTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/AlgebraEvaluationShadowComparisonTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/EvaluatorContractTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/AlgebraExpressionSemanticAdapterTests.swift`

### Documentation

- `eMathica/Documentation/cas-audit/CAS_P0.5_PlaneGoldenValidation.md`（本轮新增）

### Package configuration

无修改。

## 24. Validation

执行命令：

```text
swift test --filter PlaneAlgebraGoldenValidationTests
swift test --filter AlgebraEvaluationCompatibilityPolicyTests
swift test --filter AlgebraEvaluationShadowComparisonTests
swift test --filter EvaluatorContractTests
swift test --filter AlgebraExpressionSemanticAdapterTests
```

结果：上述 5 个 suite 共 38 个测试，全部通过。另执行了 MathCore 全量 `swift test`（425/425）、MathInputKit 全量 `swift test`（118/118）、WorkspaceKit 全量 `swift test`（118/118）和 generic iOS Simulator Debug build（成功）。App targeted `xcodebuild test` 未进入测试，因 `EMathicaFormulaDisplaySwiftUI` 未定义符号链接失败；同时出现既有 FormulaDisplay dependency-scan warning。本轮没有修改代码来消除 warning 或失败。

## 25. Repository Changes

- 未修改 `AlgebraEvaluator`（但它在本轮开始前已有 dirty diff，且该 diff 已切到 facade）。
- 未修改 Plane production。
- 未修改 Graphing 或 Sampling 算法。
- 未修改 SamplingExperiments。
- 未修改 FormulaDisplaySwiftUI。
- 未触碰 FormulaKeyboard。
- 新增 1 个审计文档。
- 未 commit。
- 未 push。
