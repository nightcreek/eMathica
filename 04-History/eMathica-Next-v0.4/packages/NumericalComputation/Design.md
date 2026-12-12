# NumericalComputation — Design

状态：DRAFT；候选逻辑 Package，未批准、未实现或验证。签名为行为示意。

## 目标与权威

NumericalComputation 将 MathSemantics 表达式在明确绑定、数值域、精度、预算及取消条件下数值求值。它拥有数值执行结果、误差/条件信息与不支持诊断，不改变 Expr 的权威数学含义。结果需区分精确可计算值、近似值、未定义、条件、未知、不支持、超预算和失败。有限精度近似不得写回成新的精确常量。

不负责数学语义类型、符号化简/证明、几何定义、采样策略/三角网格、视图状态、文档对象、持久存储或产品 UI。视口和采样预算不是 Expr 语义的一部分。

## 依赖与消费者

唯一源码依赖：`[MathSemantics]`。禁止依赖 SymbolicComputation、Geometry、Sampling、Formula、Workspace、Apple UI/GPU 和第三方绘制层。消费者可以是 Geometry/应用适配层、Sampling 的 evaluator port adapter、CAS/预览用例。特别地，Sampling 不直接依赖 NumericalComputation；在组合点由适配器实现 Sampling 的评估端口并调用 NumericalComputation。

## 操作表

| 操作 | 输入 | 输出 / 失败 | 消费者 |
|---|---|---|---|
| 求值 Expr | Expr、Symbol绑定、精度要求、预算 | NumericEvaluationResult + provenance；缺少绑定/未定义显式诊断 | 几何适配、采样桥、预览 |
| 求值关系/条件 | Relation、绑定、容差政策 | true/false/conditional/unknown，不作符号证明 | 几何约束、测量 |
| 估算误差/收敛 | 计算结果、算法信息 | 可报告估计或 unknown；不能编造误差界 | 高精度消费目标 |
| 取消/耗尽预算 | 任务、预算/取消令牌 | cancelled/budgetExceeded 状态 | App/采样适配器 |

求值环境中的变量绑定须使用 MathSemantics.Symbol 身份而非字符串名猜测。数字输出明确单位/表示类型；当前范围仅无量纲实数候选，复数、区间和单位待后续决策。

## 跨包流程与接纳

Sampling 的组合适配器接收 Sampling 请求，按请求中的数学状态依据调用 NumericalComputation，收集每点状态和误差，再返回 Sampling 所需 evaluator response。采样包决定策略和质量门；NumericalComputation 不决定采多少点。若数学状态变化，调用方拒绝依据不匹配的旧计算结果；相同输入下结果替换仍由明确消费目标的精度条件决定。该过程不修改 Geometry/Document 定义。

## 生命周期、取消、平台与持久化

一次数值结果绑定具体 Expr、bindings、数值方法/精度和假设。更改任一必要依据可使结果对目标失去资格；视图缩放除非进入数值请求，否则不应使纯数学求值自动失效。取消不等于失败或无解；缓存由运行时调用方管理。结果默认不持久化为数学权威；若保存诊断或数值记录，须声明精度与算法。核心不使用 UI/GPU类型。

## 旧项目线索与风险

旧 MathCore 有精确有理运算与 evaluator，可借用 exact/approx 区分及条件结果案例。旧实现把 Double、精确 Expr、CAS和采样混在同一工程中；不能把已有 Number/WorldPoint Double当作无误差数学真相，也不能继承无容差来源的布尔判断。旧源码与测试不是数值稳定性或误差界证据。

## 首期范围与验收

首期只支持有限的实数 Expr 节点、显式 bindings、预算和取消；不实现通用任意精度、单位系统、自动微分或区间保证。验收：缺变量和除零显式返回状态；近似精度可观察；条件关系不伪装 true；取消及时传播且无文档写入；同一请求受控重复可解释差异；Apple UI/GPU不进入 target。

## 未决与方案比较

未决：Double/Decimal/任意精度后端取舍、误差保证、复数、区间、单位、浮点 NaN/无限状态映射。把数值执行并入 SymbolicComputation可减少接口但混淆精确变换和近似求值；按每种数值类型分包则过早拆分。建议作为独立能力 owner，但首期接口仅暴露已验证数值域。

## 后续模型开发约束

每种运算给出定义域、精度、舍入、溢出/未定义/预算状态、取消响应和误差证据；不允许默认降精度通过质量门。测试包含边界、奇异和大/小尺度值，并将数值结论与符号证明区分。

## 消费示例、首个委托任务与拒绝边界

消费示例：调用方将 `x + 1/2`、绑定 `x → 1`、精度/预算要求交 evaluator，取得值、误差/方法依据和状态。消费目标先核对 Expr 与 bindings 依据仍匹配，再判断结果是否满足预览或测量的质量门；Sampling adapter 可以把逐点评估状态转成 Sampling 所需响应，但不改变采样策略。若缺少 x 绑定，必须返回 missingBinding；若除数为零，返回 undefined/诊断而非 NaN 作为有效数学答案。低精度结果不得因较晚完成就替代已满足更高精度目标的结果。

首个可委托任务：对有限实数 Expr 子集定义精确常量与近似求值案例，不选定最终浮点后端。前置问题是提供明确 Expr、变量绑定、舍入和预算输入；误差界暂不作未经验证承诺。交付为输入/输出状态矩阵及边界案例；验证缺变量、除零、溢出/预算、取消和近似来源均可区分，结果不写回 Expr 或 Document。真实精度质量仍需数值基准支持。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[MathSemantics](../MathSemantics/Design.md)。

清单中的直接源码消费者：[PlaneFeature](../PlaneFeature/Design.md)、[NotebookFeature](../NotebookFeature/Design.md)、[SpaceFeature](../SpaceFeature/Design.md)。消费者名单不是反向依赖。
