# CAS Foundation — Assumption-Aware Operation Pipeline

## 1. Executive Summary

本轮将结构化假设接入统一 CAS 请求边界，并迁移了一项真实的条件敏感变换：分式约分。`AssumptionSet` 现在从 `CASOperationRequest` 进入 Intent bridge、Workspace adapter 和 dispatcher；`ExpressionSimplifier` 的 `powerZero` 已使用该请求上下文；分式约分新增保守的 `reduceWithAssumptions` 路径。

核心安全语义是：未知条件不等于已证明。`x / x` 在没有 `x ≠ 0` 证明时保持不变；在显式假设或安全局部推理证明非零时才变为 `1`，并在 `DerivationStep.requiredAssumptions` 和 presentation 域条件中保留条件。

## 2. Workspace Baseline

| Repository | Branch | HEAD | Working tree | Upstream |
|---|---|---|---|---|
| SharedLibraries | `main` | `16b2af582b8e3cc51d1dc8a3dc230eb50850c881` | dirty；保留既有修改和未跟踪 CAS 文件 | `origin/main`, ahead 17, behind 0 |
| eMathica | `main` | `288677d182062523d061b4bd586a3c5d042e90b2` | dirty；保留既有 Plane 修改和 audit 文档目录 | `origin/main`, ahead 5, behind 0 |

本轮没有清理、覆盖、提交或推送。

## 3. Audit Scope

审计与实现范围为结构化假设的 CAS operation pipeline：请求 Codable、Intent bridge、Workspace delegation、dispatcher、simplifier、fraction reducer、derivation 和 presentation。未修改 Plane、Graphing、Sampling、FormulaKeyboard 或绘图执行路径。

## 4. Existing CAS Request Pipeline

```text
FormulaSemanticState
  -> CASOperationInputAdapter.prepare(..., assumptions:)
  -> CASOperationIntentRequest
  -> CASOperationIntentBridge.makeRequest
  -> CASOperationRequest
  -> CASOperationDispatcher.execute
  -> ExpressionSimplifier / ExactFractionReducer / existing handlers
  -> CASOperationResult
  -> CASOperationPresentationBuilder
```

当前 operation handler 不复制请求；Workspace service 只在输入 adapter 处生成一次 Core request。旧调用方仍可省略 assumptions，默认空集合。UI 本轮没有新增假设输入控件。

## 5. Relevant Files

| Path | Symbol / Type | Role | Current status | CAS relevance |
|---|---|---|---|---|
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/MathematicalAssumptions.swift` | `AssumptionSet`, `MathematicalPredicate`, `SymbolicTransformationResult` | 结构化条件、真值和变换结果 | 已接入 | Core semantic contract |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CASOperation.swift` | `CASOperationRequest`, `CASOperationDispatcher`, `CASOperationResult` | 统一请求和分发 | 已接入 assumptions | 主入口 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CASOperationIntentBridge.swift` | `CASOperationIntentRequest`, `CASOperationIntentBridge` | Intent 到 Core request | 已传递 assumptions | 输入边界 |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/CASOperationInputAdapter.swift` | `CASOperationInputAdapter` | MathInput semantic state 到 CAS | 已传递 assumptions | Workspace bridge |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/WorkspaceCASOperationService.swift` | `WorkspaceCASOperationRequest`, `WorkspaceCASOperationService` | Workspace 执行边界 | 已传递 assumptions | App-facing delegation |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/ExpressionSimplifier.swift` | `simplifyWithAssumptions` | 条件敏感化简 | `powerZero` 使用证明 | 语义变换 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/ExactFractionReducer.swift` | `reduceWithAssumptions` | 条件敏感分式约分 | 保守迁移 | 真实条件变换 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/DerivationStep.swift` | `requiredAssumptions` | 步骤条件载体 | 已贯通 presentation | 可审计推导 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CASOperationPresentation.swift` | `CASOperationPresentationBuilder` | display-neutral projection | 从步骤生成域条件 | 输出边界 |
| `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/StructuredAssumptionTests.swift` | assumption/fraction tests | 条件和反例测试 | 10 tests pass | 直接覆盖 |
| `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/CASOperationDispatcherTests.swift` | dispatcher tests | 请求分发和结果形态 | 通过 | pipeline regression |
| `SharedLibraries/EMathicaWorkspaceKit/Tests/EMathicaWorkspaceKitTests/WorkspaceCASOperationServiceTests.swift` | Workspace CAS tests | adapter/service boundary | 119 package tests pass | 跨包回归 |

## 6. Input, Required and Derived Assumptions

- Input assumptions：调用方随 `CASOperationRequest.assumptions` 提供。
- Required assumptions：具体变换步骤写入 `DerivationStep.requiredAssumptions`；分式约分的非零条件属于此类。
- Proven assumptions：`AssumptionSet.proving` 只接受显式事实、exact literal sign 和少数安全规则，例如 `positive(u)`/`negative(u)` 蕴含 `nonzero(u)`，`exp(u)` 为正。
- Unresolved assumptions：返回 `unknown`；变换保持不变或进入结构化失败，不会被提升为 proven。
- Contradicted assumptions：最小冲突模型支持 `zero(u)` 与 `nonzero/positive/negative(u)` 等冲突；请求 dispatcher 拒绝 contradictory set。

## 7. Assumption Merge and Conflict Semantics

`AssumptionSet` 构造时去重；`positive(x)` 和 `negative(x)` 的非零蕴含只影响证明，不会把新事实隐式持久化进输入数组。Symbol 使用完整 `Symbol` 身份比较，因此同名不同 namespace/role 不合并。`zero(u)` 与 `nonzero(u)`、`positive(u)`、`negative(u)` 冲突；`negative(u)` 与 `nonnegative(u)` 冲突。矛盾集合的 `proving` 返回 unknown，避免 classical explosion。

本轮没有引入通用逻辑求解器、等式替换或全局 assumptions 状态。

## 8. Simplifier Integration

保留旧 API `ExpressionSimplifier.simplify(_:)` 和 `simplifyWithSteps(_:)`。新增并正式接入 `simplifyWithAssumptions(_:assumptions:)`。`powerZero` 仅在 `assumptions.proving(.nonzero(base)) == .proven` 时生成 `1`；未知 `x^0` 保留，`0^0` 返回 structured invalid。变换步骤写入 `requiredAssumptions`，而不是只写中文条件字符串。

## 9. Migrated Conditional Transformation: Fraction Cancellation

`ExactFractionReducer.reduceWithAssumptions` 是新请求路径。它对归一化后的结果执行安全门控：

| Input | Result |
|---|---|
| `x/x`, no assumption | unchanged |
| `u/u`, explicit `nonzero(u)` | transformed to `1` |
| `(x+1)/(x+1)`, explicit nonzero condition | transformed to `1` |
| `exp(x)/exp(x)` | transformed to `1`, using `exp` positive proof |
| `2/2` | safe exact scalar normalization |
| `0/0` | invalid / division-by-zero diagnostic |

任意 `u` 使用结构化表达式相等性，不依赖变量名 `x`。旧 `reduceWithSteps` 保留作为带 `DomainCondition` 的 legacy API；统一 dispatcher 使用 assumption-aware API，不再把旧的“先变换、后附条件”路径作为新 CAS 请求默认行为。

## 10. Derivation and Presentation Integration

`DerivationStep.requiredAssumptions` 从 simplifier/fraction reducer 返回，经 `CASOperationResult.conditionalTransformation` 进入 `CASOperationPresentationBuilder`。presentation 对非零 required assumption 生成 `DomainCondition(.notEqual)`，因此结构化条件和展示条件来自同一来源。presentation 不解析 LaTeX，也不反向承担计算语义。

## 11. Dispatcher Result Contract

新增 `CASOperationResult.conditionalTransformation(SymbolicTransformationResult)`，以区别普通旧 typed result 和条件敏感结果：

- transformed：带输出表达式、输入 assumptions 和 steps；
- unchanged：明确保留输入表达式；
- unsupported/invalid：保留在 `SymbolicTransformationResult`，dispatcher 映射为带专用 `ExprDiagnosticCode` 的失败，不压缩为 nil；
- contradictory：请求级失败，使用 `contradictoryAssumptions`。

既有非迁移 operation 仍使用原有 typed result，未被强行改造成新泛型结果。

## 12. Codable Compatibility

`CASOperationRequest` 使用自定义 Codable；旧数据缺少 `assumptions` 时解码为空 `AssumptionSet`。`MathematicalAssumption`、`AssumptionSet`、`SymbolicTransformationResult`、`CASOperationResult` 和 `DerivationStep` 均可编码。`DerivationStep.requiredAssumptions` 对旧 derivation JSON 使用 `decodeIfPresent ?? empty`。测试覆盖旧 request JSON、new result round-trip、unicode symbol 和 namespace identity。

## 13. Tests and Counterexamples

新增/更新测试覆盖：

- `x^0` unknown、explicit nonzero、`0^0` invalid；
- `x/x` conservative、generic `u/u`、composite expression、`exp(x)/exp(x)`；
- `0/0`、namespace mismatch、contradictory assumptions；
- dispatcher assumptions propagation and conditional result；
- presentation required assumption to domain condition；
- old request JSON compatibility；
- existing MathCore and Workspace CAS regression tests。

这些测试验证结构与结果形态，不把几个固定样例当作完整数学能力证明。

## 14. Root Rule Audit

`ExactRadicalNormalizer` 只对可解析为非负 exact rational、且因式分解输入不超过 `maxFactorizationInput = 1_000_000` 的 `sqrt` 做平方因子提取；负数和超预算输入保持不变。当前未发现本轮必须禁用的无条件 `sqrt(u^2) -> u`、`sqrt(a*b) -> sqrt(a)*sqrt(b)` 规则。该实现仍是明确域受限的 exact radical normalizer，不是一般实数/复数根式引擎。

## 15. Remaining Unsafe or Limited Rules

- 旧 `ExactFractionReducer.reduceWithSteps` 仍是 legacy 条件结果 API；调用方若忽略 `domainConditions` 可能误用，后续应逐步收口调用方。
- `AssumptionSet` 不是 theorem prover；不会证明一般复合表达式的符号非零、等式或定义域条件。
- fraction assumption matching 对表达式结构采用 raw/normalized 双检查，但尚无统一 assumption-expression canonicalization contract。
- differentiation、factorization、solver 仍使用各自既有边界，本轮只确保不被错误地宣称为 assumption-aware。

## 16. Compatibility Impact

默认初始化和旧 Codable 数据保持兼容。新增 `CASOperationResult` case 要求 switch 消费者显式处理；Core presentation builder 已处理。未修改 Plane/Graphing sampling，因此绘图高频求值没有新增 assumptions 开销或语义变化。

## 17. Recommended Boundary

当前边界仍应保持：

```text
MathInput semantic lowering -> CASOperationIntentRequest
CASOperationRequest + AssumptionSet -> EMathicaMathCore CAS handlers
DerivationStep / Expr -> CASOperationPresentation
CASOperationPresentation -> FormulaDisplay adapter
```

Assumptions 属于语义请求和推导上下文，不属于编辑器 cursor/placeholder，也不属于 FormulaDisplayDocument。

## 18. Priority Fixes

- P1：逐步迁移所有仍直接使用 legacy fraction reducer 的 CAS 调用方，避免忽略 `DomainCondition`。
- P1：建立统一 expression canonicalization for assumptions，避免 raw/normalized 双查找扩散到更多 handler。
- P2：为 conditional result 增加更完整的 UI-facing status projection（当前 invalid/unsupported 仍由 diagnostics 表达）。
- P2：将 derivation required assumptions 统一扩展到未来 differentiator/solver 的条件步骤。

## 19. Ready / Not Ready for Further CAS Expansion

本轮目标内的 assumptions pipeline 和一项条件变换已可继续作为基础使用，且不再把未知分母直接约分。但整体 CAS 仍不应被视为 assumptions-complete：legacy fraction callers、根式/对数域条件以及 solver 条件传播仍未统一。因此建议只进行基础 contract 收口和迁移，不开始大规模新符号功能扩展。

## 20. Files Changed

本轮生产代码与测试变更仅在 `SharedLibraries`：

- `EMathicaMathCore/.../CASCore/MathematicalAssumptions.swift`
- `EMathicaMathCore/.../CASCore/CASOperation.swift`
- `EMathicaMathCore/.../CASCore/CASOperationIntentBridge.swift`
- `EMathicaMathCore/.../CASCore/ExactFractionReducer.swift`
- `EMathicaMathCore/.../CASCore/CASOperationPresentation.swift`
- `EMathicaMathCore/.../SemanticCore/ExprDiagnostic.swift`
- `EMathicaMathCoreTests/CASOperationDispatcherTests.swift`
- `EMathicaMathCoreTests/CASOperationPresentationTests.swift`
- `EMathicaMathCoreTests/StructuredAssumptionTests.swift`
- `EMathicaWorkspaceKit/.../CASOperationInputAdapter.swift`
- `EMathicaWorkspaceKit/.../WorkspaceCASOperationService.swift`

本审计文档位于 `eMathica/Documentation/cas-audit/CAS_AssumptionAwareOperationPipeline.md`。

## 21. Validation

已执行：

- `swift test` in `SharedLibraries/EMathicaMathCore`：425/425 passed。
- `swift test` in `SharedLibraries/EMathicaMathInputKit`：118/118 passed。
- `swift test` in `SharedLibraries/EMathicaWorkspaceKit`：119/119 passed。
- `swift build` in `SharedLibraries/EMathicaWorkspaceKit`：Debug build succeeded; sandbox-only first attempt failed before compilation because the user Clang module cache was not writable, then the approved rerun succeeded.
- focused MathCore tests：dispatcher, structured assumptions, fraction reducer, presentation 全部通过。
- `git status --short`、`git branch --show-current`、`git rev-parse HEAD`、`git remote -v`：已记录 workspace baseline。

已有 warning 未新增为本轮错误，主要是既有 redundant `public` modifier、旧 Formula/Workspace 辅助代码 warning。未修改代码以隐藏 warning。

## 22. Repository Changes

- 生产代码：已修改 SharedLibraries 中的 CAS/Workspace pipeline；未修改 eMathica App 生产代码。
- 审计文档：已创建本文件。
- commit：未创建。
- push：未执行。
- 既有 dirty worktree：未清理、未覆盖、未提交。
