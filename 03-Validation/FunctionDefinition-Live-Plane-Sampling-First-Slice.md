# FunctionDefinition → Live Plane Sampling First Slice

日期：2026-10-11  
状态：**FIRST SLICE READY / bounded no-Canvas PlaneFeature consumer**  
范围：FormulaUI host resolution → accepted single-parameter FunctionDefinition → existing D06 request → injected scalar evaluator → AdaptiveCurveSampler → Plane basis acceptance。

本报告记录实现与测试证据，不改变 D01–D06 状态，也不冻结 Swift API/ABI。

本首片复用已验证的 [D06 Sampling contract](Architecture-Decision-Status.md#d06-sampling-请求质量与能力注入纵切验证范围)；该引用仅说明其 request/basis/sampler 输入契约，不更新 D06 状态。

## 实现边界

组合实现位于正式 `PlaneFeature` SwiftPM target：

- `PlaneFunctionDefinitionHost` 继续持有 Formula 编辑快照和当前 accepted FunctionDefinition；FormulaUI 的显式 superscript template 能把选中的顶层 `x` 保留为幂底数，经 proposal/host accept 生成 `x²`，普通文本 shortcut policy 不变。
- `PlaneFunctionSamplingIntegration` 只对匹配当前 host basis 的 `.definitionAccepted` resolution 创建 Sampling generation。incomplete、unresolved、unsupported、ambiguous、type mismatch 等 resolution 不调度。
- `PlaneLiveFunctionSamplingCoordinator` 将 FunctionDefinition downstream input 映射为现有 `PlaneCurveSamplingConsumer` / `CurveSamplingRequest`，在 detached task 中运行 D06 sampler，并通过 ticket 与完整 `CurveSamplingBasis` 接受结果。
- host 明确删除 FunctionDefinition 后，integration 清除 Plane sampling authority；旧 task 的结果因无当前定义而拒绝。

FormulaBasis、SemanticAcceptanceBasis、FunctionDefinitionBasis、SamplingBasis 与 Plane 接受结果 basis 保持不同层次。Sampling 不依赖 FormulaUI 或 FunctionDefinitions；FunctionDefinitions 不依赖 Sampling；两者只由 PlaneFeature 组合。没有 Formula string/LaTeX parse，也没有 Canvas。

## 定义到 request 的映射

| FunctionDefinition / Plane 输入 | D06 request / result basis |
|---|---|
| `output Expr` | `expression` |
| identity-bound parameter `Symbol` | `independentVariable` |
| function identity | `SamplingSourceBasis.sourceIdentity` |
| FunctionDefinition revision | `SamplingSourceBasis.revision` |
| Plane domain | `domain` |
| Plane-requested quality | `quality` |
| Plane work limit | `budget` |
| current scalar capability revision | `CurveSamplingBasis.evaluatorRevision` |

改变 domain、quality、budget 或 evaluator revision 会为同一 FunctionDefinition 建立新 request。旧 ticket 即使结果完整，也不能替换当前 basis。

## Plane 状态与替换行为

coordinator 明确区分：

- `.noDefinition`
- `.samplingCurrentDefinition(ticket, presentationFallback)`
- `.acceptedCurrentResult`
- `.acceptedCurrentPartialResult`
- `.currentDefinitionSamplingFailure`

FunctionDefinition N+1 采样时，N 的已接受结果可以作为 presentation fallback；对象仍附带 N 的 basis，不能被报告成 N+1 的当前数学结果。Formula 出现 incomplete candidate、但 FunctionDefinition 没变时，旧曲线仍对应当前 accepted 数学定义。partial result 保留 D06 terminal state、segments、diagnostic 与 provenance。

## 实测覆盖

PlaneFeature 新增 10 个 live-chain 测试，覆盖：

1. accepted `x²` → D06 request basis → 一个 segment，端点为 -5 与 5，样本 y 与 x² 一致。
2. `x² → x²/`：Formula revision / LayoutPlan 更新，FunctionDefinition basis 不变，integration 不发新 generation，现有 Plane 结果保持 current。
3. 完成 `x²/2`：FunctionDefinition revision 前进，生成新 ticket；旧 ticket 的迟到 result 返回 superseded；N 结果在新采样期间只作为旧 basis fallback。
4. 快速有效编辑 `x → x² → x²+1 → x²+2`：通过 FormulaUI explicit superscript template 将选区提升为幂底数；每个定义 revision 独立，旧结果全部拒绝，最新结果最终被接受。
5. `1/x`：对 x=0 的已观测 undefined 保留为两个 ordered segments 与 partial/diagnostic provenance，不跨零连接。
6. unresolved symbol：Formula 编辑和解析诊断继续存在，但 accepted definition、采样 state 与曲线不变。
7. 明确 `deleteFunction`：取消当前任务、删除 Plane graph authority，迟到结果返回 no-current-definition。
8. domain、quality 与 evaluator revision 变化：request basis 更新但 FunctionDefinition basis 不变；旧结果拒绝。
9. 慢 evaluator 运行期间继续处理 Formula proposal 并同步刷新 LayoutPlan，说明 Formula authoring 不等待 sampler 完成。
10. 无效 quality/budget 组合返回明确 sampling failure；旧曲线只作为带旧 FunctionDefinition basis 的 presentation fallback，旧 ticket 不再接受。

fixed request 的 D06 deterministic 行为仍由 Sampling 原有测试覆盖；本 slice 没有改变 sampler 算法。

## 本机 characterization

在当前 macOS arm64 Debug test harness、单个小型 `x²` preview request 中，新增测试记录：

| 指标 | 观测值 |
|---|---:|
| FunctionDefinition downstream input → request/ticket 创建 | 约 0.009–0.109 ms |
| `x²` preview 独立采样 | 约 0.067–0.223 ms |
| evaluator calls | 17 |
| 输出点数 | 9 |
| refinement count | 0 |
| rapid edit scheduling / supersede 测试 | 约 1.5 s（测试 evaluator 人为每点 sleep 10 ms；不是产品延迟） |

这只是本机小 fixture characterization，不是实时延迟或 FPS SLA，也不代表 Release、跨平台或更大表达式性能。

## 验证记录

- `swift test --package-path 02-Packages/PlaneFeature --filter PlaneLiveFunctionSamplingTests`：10 项通过。
- 完整 PlaneFeature debug suite：33 项通过。
- FormulaUI debug suites：40 core 与 8 Apple tests 通过；其中包含选区转幂以及 nested selection 不被静默丢弃的回归。
- Release XCTest build 已编译到 test bundle linking 后阶段，但受限环境在 `dsymutil` 生成 `PlaneFeatureTests.xctest.dSYM` 时返回 `Operation not permitted`；关闭 Swift debug info 后仍触发同一系统权限拒绝。因此没有声称 Release sampling benchmark 通过，表内数值是 Debug 本机 characterization。

## 当前限制

- 没有 Canvas、视觉替换动画或 OS background scheduler。
- 未建立 FunctionDefinition persistence。
- 只支持当前单参数标量 Expr FunctionDefinition。
- 1/x 的保证只覆盖采样实际观测到的 undefined 点，不证明能发现所有奇点。
- 本任务没有验证 FormulaUIApple 绘制路径；FormulaUI 的布局持续性由 PlaneFunctionDefinitionHost 与此处慢 evaluator 并行测试覆盖。
- 最终公共 API/ABI 与调度架构仍为 DRAFT。

## 结果

首条无 Canvas 的 FunctionDefinition → D06 request → Plane accepted result 链路已通过当前 bounded fixture。FormulaUI 提案与 layout 保持同步；不完整/解释失败输入不改图定义、不触发采样；新定义或采样政策变化会建立新 generation；迟到结果无法覆盖最新 Plane request。可以进入下一步 Canvas consumer 接线，但 Canvas 仍需消费 Plane 的 basis 与状态（current result / partial / sampling / fallback / failure），不得把旧 fallback 误标成新定义的当前曲线。
