# Sampling 详细设计

状态：**DRAFT / D06 的验证状态仍限定为显式实函数首片；截至 2026-10-14，Sampling 源码与 Plane/App 接线已扩展到显式、参数、极坐标、分段及 viewport-pixel 自适应采样。** D07 确认统一公开入口和内部算法可替换原则；本次的 Swift 类型与方法签名仍未冻结，也不扩大 D06 的正式状态。

本文第 15 节以后有多轮未实现的长期设计候选；涉及 `prepare`、`assess`、批次/区域 Condition schema、曲面和多分量任务的文字不表示当前公开 API 或本轮实现。当前实现以第 3 节 facade 和第 4/6 节的单/分段 request、结果与条件行为说明为准。

Plane/Space 共用语义、现状审计、代表案例映射及进入实现前门槛，集中维护于[Shared Sampling Contract 架构提案](Shared-Sampling-Contract-Design.md)。该提案不是本文件中长期候选的批准，也不表示曲面已进入 Sampling 运行时或 SpaceFeature。2026-11-26 集成后，Plane 的生产采样已统一使用 Curve/PiecewiseCurve contract overload 和原生 producer result；Legacy overload 仍保留给兼容消费者、差分研究及历史基准，不再作为 Plane 生产入口。迁移与集成验证见 [`Plane Sampling Contract Migration Report`](../PlaneFeature/PLANE-SAMPLING-MIGRATION-REPORT.md)。

2026-11-26 集成实现记录：对初始规则采样的所有空间探针均精确重合、且表达式不属于已有显式正弦/余弦专用策略时，内部 sampler 可在每个 seed interval 增加至多一个三等分位置的 witness，并将其交给现有 adaptive queue。探针数量同时受剩余 initial-sample 与 evaluator-call 预算限制；不可表示的浮点位置不执行。它用于打破特定规则网格 alias，不是对任意窄峰、振荡或黑盒函数的发现保证，也不改变公开 coverage/evidence 的证明强度。算法版本升至 53。`Sampling` 本仓库当前没有 `Status.md` 或 `Development.md`，本次以本设计实现记录和集成验证报告保留事实，不另建模块文档骨架。

2026-11-27 数学压力测试与 scalar 自动恢复：默认 `SamplingEngine.sample` 与 curve-contract adapter 在 Adaptive 因预算或最大深度停止时，基于 continuation 尝试 2、4、8、16 倍预算；细分与求值各封顶 32,768，深度封顶 28。仍未完成时运行有界均匀回退，额外求值预留为 `max(8,192, 原始求值预算 × 8)`，并受 65,536 次总求值上限约束。回退只在 `recoverySegments` 暴露候选几何，不继承主算法质量证据，状态保持 `budgetExceeded`；`effectiveBudget` 报告恢复后的有效上限。回退按有限多相位进行参数探测，沿未定义/拒绝点、识别到的保护根和观测到的大坐标跳跃断开。取消不启动回退；`maximumSubdivisions == 0` 沿用旧行为。回退未覆盖 piecewise aggregate scheduler，也未对 Adaptive 已有部分几何执行局部 L1 补偿；360 案例结果和限制见 [`Sampling Math Stress Acceptance Report`](../../03-Validation/Sampling-Math-Stress/ACCEPTANCE-REPORT.md)。

2026-10-28：独立实验包 `Experiments/SamplingContractPrototype` 的内部契约可靠性与成本评审已更新：Debug/Release 20 项测试通过；受限完整正方形 dyadic 三角/四边形复形以链边界、面积与连通性不变量证明参数域覆盖；二次高度图的精确有理 AST 可独立推导 Hessian，但来源映射仍是显式假设；65,025 原子同语义测试的质量评估中位数下降约 61%，账本构建成本上升约 48%，实际峰值内存未测。该包仍是实验实现，不是冻结 API 或正式 Plane/Space 运行路径。该轮内部评审当时认为可进入受限公共 API 设计；后续完整设计及其准入结论见下方新文档链接。以上均不授权修改正式 API、迁移或恢复 SpaceFeature。细节、适用边界与原型结果见 [`SAMPLING-CONTRACT-PROTOTYPE-REPORT.md`](Experiments/SamplingContractPrototype/SAMPLING-CONTRACT-PROTOTYPE-REPORT.md)。

2026-10-28：已新增受限公共 API 设计、Plane/Space 兼容迁移方案和架构准入评审（[`SAMPLING-PUBLIC-API-DESIGN.md`](SAMPLING-PUBLIC-API-DESIGN.md)、[`SAMPLING-COMPATIBILITY-MIGRATION.md`](SAMPLING-COMPATIBILITY-MIGRATION.md)、[`SAMPLING-ARCHITECTURE-REVIEW.md`](SAMPLING-ARCHITECTURE-REVIEW.md)）。隔离 SwiftPM 类型原型位于 `Experiments/PublicSamplingAPIDesign`，仅依赖 MathSemantics，不接入产品。结论为 Conditional Pass：允许进入 owner 的正式实现评估，尚未批准实现；D06/D07 状态与边界保持不变。

D06 阶段与下一道门槛见[架构决策状态表](../../03-Validation/Architecture-Decision-Status.md)。

## 1. 职责及前后端边界

Sampling 将固定数学来源在指定域内转换为带覆盖、连接关系和质量说明的离散近似。它拥有采样策略与证据，不拥有数学定义。曲线更平滑或顶点更多不自动意味着结果更正确。

这是纯后端算法包。允许依赖 MathSemantics，以及几何输入适配所需的 Geometry；禁止导入 NumericalComputation、SymbolicComputation、Document、Canvas、Formula、UI、GPU 或播放器。计算通过本包声明的窄端口注入，宿主适配器负责调用计算包。

不包含绘制命令、颜色、线宽、标签、窗口、相机对象、命中交互或导出编码。与显示相关的质量需求由消费者转成不可变数学误差度量；本包只处理该度量及适用域，不操作屏幕或显示资源。度量改变意味着请求依据改变。

原始定义可随文档变化，单次任务中的来源不能变化。Geometry 引用由外部固定读取适配器解析为一致输入或绑定到固定快照的能力，不向本包暴露可写 Document。

## 2. 范围、内部组织与候选取舍

当前代码切片覆盖显式一元实函数、二维参数曲线、极坐标曲线及显式分段曲线。三维参数曲线沿用同类数学契约，但必须补维数测试；第 53 轮另提出**受限显式参数曲面/高度图**任务候选，详见第 17–21 节，尚无算法或运行证据。隐式等值线/面、区域填充和离散点集仍需各自的拓扑及质量契约，不能只把维度改大就宣称支持。

内部可按 Contracts、Strategies、Coverage、Quality 和 GeometryInput 组织。后者可单独作为算法适配 target，使只用表达式的消费者不必链接几何实现。都留在一个 Package 内，不按曲线种类拆物理包。

均匀采样便于对照，但不能保证捕捉局部特征；自适应采样需要可靠判据，不能把有限探针当全域证明。当前曲线 sampler 的 provenance algorithm version 为 53：在适用的光滑显式 Expr 上优先使用内部区间二阶自动微分，并以局部 `M h²/8` 上界细分；另有精确仿射极点/根检查、受限仿射三角函数曲率界、参数与极坐标坐标范围风险触发、平坦网格的离心见证探测，以及已识别仿射 cusp 的条件界；对分子和分母均不超过 2^53 且商为 normal 的直接仿射平方根根值，使用 FMA 残差收紧到相邻 Double 并隔离未决浮点单元，其他根值回退到一般外包围；值域风险分析优先采用不构造导数 Jet 的区间传播，并保留共享子表达式恒等式。上述分析能力有各自的表达式形状、定义域和 evaluator 一致性前提，不是统一的任意函数证明器。无可表示中点且没有可用条件界的终端区间会断开并返回 `partial`；细分预算耗尽时，输出也会断开剩余未解析单元，但这些仅供本次结果表达，续采 continuation 保留原始可恢复队列，并重排预算不足时尚未执行别名探针的平坦区间。Legacy 结果本身仍无可枚举 coverage ledger；2026-10-28 新增的 contract Producer overload 会对实际记录到的 Curve/PiecewiseCurve point/open-span 事件生成 ledger 与受限 evidence。有限观测不证明全域误差，条件界不构成端到端 Binary64 认证，unsupported/未验证区域仍为 unknown/unexecuted。该实现状态不代表 Benchmark 总排名胜者或全局最优；候选策略必须显式声明必要能力、输出保证和预算行为，不能隐藏全局 fallback。对于全部初始区间均有条件曲率界的分支，优先队列以较小的局部插值误差界先处理；有限细分预算下，这是一种局部误差合格区间覆盖策略，尚不保证全域覆盖率最大，也不改变接受条件。未解析单元仍须显式断开。该排序会改变预算耗尽时的部分输出拓扑，故算法 provenance 升至 35。迭代 308 的嵌套近极点与迭代 311 的嵌套高频 fixture 均显示，较低误差界优先可提升预算内覆盖，且不降低已输出边的条件误差界；该排序尚无任意单元分布下的覆盖最优性证明。证据与局限见仓库根目录 `SAMPLING-ITERATIONS.md` 和 `SAMPLING-MODEL.md`。Iteration 445 将 additive cusp prefix 的残差二阶导数分析收窄到候选实际覆盖区间；这可能改变预算受限时的部分输出，因此 provenance 由 40 升至 41。Iteration 454 为已完整隔离 cusp 根且残差 Jet 在整域成功的受限显式形式，增加基于均匀根单元网格的整域 residual-aware 候选：用半容限界住 cusp 基网格，再用 `M h²/8` 为光滑余项细分，并将完整整域误差界用于边界与内部弦。该候选受全根列表、整域残差 Jet、点数、求值数和细分预算限制；失败时继续使用既有路径，不增加公共 API，也不适用于未识别的表达式或局部余项奇点。Iteration 457 对已完整覆盖的显式 cusp 模板区间复用已有条件界初始化优先队列，避免重复执行通用区间二阶导分析；模板未覆盖的区间仍走原有曲率分析。此改变会移除由重复验证产生的中点输出点，采样 provenance 由 42 升至 43。Iteration 705 为顶层显式仿射平方根定义侧单元加入端点弦误差界 `(y_b−y_a)^2/[4(y_a+y_b)]`，并令该语法绕过可能提前接受单元的曲率队列捷径；仅在已识别 affine root/domain 与有限端点值时使用，不能覆盖 evaluator 浮点误差。非二进制根的相邻 Double 区间继续标记为未覆盖，质量测试的固定数值结果见 `Results/Iteration705/README.md`。采样 provenance 升至 52。Version 53 在等距种子后按剩余 maximumInitialSamples 与 maximumEvaluations 预算仅当初始曲线点完全重合时加入每个种子区间至多一个 1/3 非对称见证点，并让其进入现有自适应区间队列；有限见证只改善采样，不构成全域保证。

## 3. 当前公开入口与后续候选

公开执行入口是 `SamplingEngine.sample`。Legacy overload 仍接受原单曲线和分段曲线请求；contract overload 接受 `CurveSamplingContractRequest` 和 `PiecewiseCurveSamplingContractRequest`，两者复用同一 `AdaptiveCurveSampler`，但只有 contract overload 开启原生 producer trace。具体 `AdaptiveCurveSampler` 保持 Package 内部。PlaneFeature 通过公开 contract overload 提交正式请求，不选择算法实现；Sampling 拥有计算及输出契约，Plane 负责请求组织、generation/freshness、取消和结果接纳，Canvas 仅将接纳的 contract result 投影为呈现值。新入口的 coverage/evidence/assessment/provenance 不得在 Plane 或宿主中退化为旧结果权威。

```swift
sample(_ request: CurveSamplingRequest, using: SamplingEvaluationCapability,
       cancellation: SamplingCancellation) -> CurveSamplingResult
sample(_ request: PiecewiseCurveSamplingRequest, using: SamplingEvaluationCapability,
       cancellation: SamplingCancellation) -> PiecewiseCurveSamplingResult
sample(_ request: CurveSamplingContractRequest, using: SamplingEvaluationCapability,
       cancellation: SamplingCancellation) throws -> CurveSamplingContractResult
sample(_ request: PiecewiseCurveSamplingContractRequest, using: SamplingEvaluationCapability,
       cancellation: SamplingCancellation) throws -> PiecewiseCurveSamplingContractResult
```

以下能力表保留为长期设计候选：`describeCapabilities`、独立 `prepare` 和 `assess` 当前不是已发布实现，也不应作为调用方依赖。增加它们须有新的设计与验证依据，不是 D07 的隐含批准。

| 行为入口 | 输入 | 输出 | 失败及消费者责任 |
|---|---|---|---|
| `describeCapabilities`（候选） | 固定策略实现集合 | 支持范围与必需端口 | 当前未实现 |
| `prepare`（候选） | 固定源、域、质量要求、预算和提供者 | 不可变计划或输入诊断 | 当前未实现；request 构造负责现有结构与预算校验 |
| `sample`（当前） | Legacy 单曲线/分段请求，或新增 Curve/PiecewiseCurve contract request、固定 evaluator capability、可选取消信号 | Legacy 输出保持兼容；contract 输出附原生 producer coverage/evidence 和原 Legacy 结果 | contract evidence 只覆盖记录到的区间；未知/未执行区域保守保留；条件性界不构成端到端 Binary64 保证 |
| `assess`（候选） | 候选、质量门槛和适用依据 | meets / doesNotMeet / unknown | 当前未实现；Plane 只做 request basis 与当前 identity/revision 的接纳校验 |

需要渐进结果时，首期使用独立完整候选快照，每个都携带自己的覆盖与依据；不先设计可变共享顶点缓冲或增量补丁协议。新旧候选如何替换由消费目标决定，本包不给全局质量总分。

## 4. 输入必须表达的含义

源包含可评价的表达式/几何表示、符号身份绑定、坐标空间与维数、条件及固定来源依据。参数域区分开放/封闭端点、排除点和已知分段；无限域必须先由调用方给有限任务域或使用明确支持的无限域策略。

数学定义域、此次采样域和展示范围是三件事。裁剪请求不能改变函数的原定义域，局部采样也不能声称全域覆盖。视图消费者负责将其范围变成请求，不把相机对象塞进后端。

当前 request 的 `domainCondition: Condition?` 表示 FunctionDefinition 的输入域限制，且为 request basis 的一部分；调用方必须显式传入非空条件或 `nil`。Sampling 不创建自己的条件 AST。点值 capability 必须同时提供条件 capability；缺失条件能力时 fail closed。条件只在每个参数点作 Binary64 数值观测，观测不是严格证明；拒绝、undefined、unknown 或 unsupported 的点不会作为连接锚点，unknown/undefined 会留下诊断与 partial 状态。有限点观测不证明区间连续。

点值提供者可返回 `indeterminate`，表示它在该点无法可靠决定有限实值，而不是证明函数在那里数学未定义，也不是整次请求的执行错误。采样器记录逐点求值诊断、将结果标为 `partial(unresolvedPointEvaluation)`，并在该位置断开连接；相邻已有值区间仍可作为带缺口的候选。提供者若能证明源函数未定义，应使用 `undefined`；若能力或请求不可支持、或发生全局执行错误，则继续使用对应终止状态。该状态只授权消费者展示部分采样候选，不构成完整性或质量达标声明。

质量要求分别包含允许的几何近似误差、覆盖要求、连接/拓扑要求和证据强度。有限个点的数值误差、插值误差与拓扑保证不得混为一项。若用外部度量评估误差，该度量须固定、无副作用、记录单位和坐标映射，并报告其未定义范围；不能偷偷读实时视口。

预算区分最大评价次数、细分深度、输出规模、内存及取消/截止条件。数值提供者内部工作同样需有上限，不能每个采样点重新获得无限预算。资源额度与质量条件分别报告。

## 5. 三个注入端口

| 端口 | 输入 → 输出 | 能力要求 |
|---|---|---|
| 点值/批次求值 | 明确参数点及固定源 → 按请求索引对应的值、条件、误差证据与逐点状态 | 必需；不能把 NumericalComputation 未执行行填零 |
| 定义域/局部分析 | 指定数学子域及问题 → 已知限制、奇点/连续性或界的信息、适用条件、覆盖及未知项 | 仅在策略声明可无此能力运行时可缺失；返回空候选不证明没有奇点 |
| 符号辅助 | 源及明确变换目的 → 变换值、保留定义域及条件/证据 | 可选；约分等不得消除原域中的洞 |

提供者实例与配置随方案固定。准备之后更换数值精度、方法、绑定或符号规则需新方案。回调不能修改文档或依赖不受控随机状态；若算法需要随机性，显式记录种子与策略。

NumericalComputation 可承接点值端口；其参数 schema、逐索引状态和未执行区间必须原样保留。SymbolicComputation 可以承接有限符号变换，**目前并没有承诺完备定义域分析**。缺少分析器时不能假造该端口，只能选声明支持降级证据的策略，或返回不支持所需质量。

## 6. 输出与质量证据

结果至少说明：固定来源与请求依据、参数到样本的对应、明确连接段/断开位置、已处理和未处理的域、每块状态、误差证据、策略/提供者配置和终止原因。本节的一般批次/覆盖模型及其编码仍为 DRAFT；有限域显式、参数、极坐标与分段曲线已有具体 request/result 类型，viewport 几何误差参与 request basis；这些均未冻结最终 API。

| 维度 | 状态区分 |
|---|---|
| 执行 | completed、cancelled、budgetExceeded、unsupported、executionFailure |
| 子域覆盖 | 已采样、已证明无需输出、已知未定义、未分析/未执行 |
| 连接性 | 已满足声明规则、明确断开、未知；不跨未知空隙自动连线 |
| 误差证据 | 带适用条件的保证界、估计、unknown |
| 目标质量 | meets、doesNotMeet、unknown，不能由 completed 推导 meets |

当前 `SamplingProvenance` 用 `algorithmIdentifier` / `algorithmVersion`、evaluator revision/method、quality、typed `SamplingConnectionEvidence` 和逐种条件观测证据记录来源。`parameterValue` 是一般参数曲线诊断位置，避免把参数值误称为笛卡尔 x 坐标。现有 midpoint deviation 只表示数值估计，不声明连续性或拓扑证明。

### 6.1 当前结果的精度/覆盖表达缺口（候选，待架构审查）

当前公开 `CurveSamplingResult` 将 `status == .completed` 定义为配置估计器与工作队列已处理完；`maximumObservedMidpointDeviation` 是有限探针的观测最大值。两者均不表示目标精度已满足。`SamplingProvenance.connectionEvidence` 目前只标识参数中点或视口像素中点偏差估计，不能说明每条已连接弦是否另有内部曲率上界，也不能说明该保证覆盖了请求域的哪些子区间。消费方因此无法仅凭公开结果计算“全目标域误差已保证”的结论。

Release 反例 `finitePointSamplingCannotCertifyAnOpaqueEvaluatorBetweenItsQueries` 构造了两个在 18 个查询上完全同轨迹、同网格的点求值器；其中一个在最大查询空隙内藏有光滑凸起，使真实点误差为 `2.0`，而报告的中点估计为 `0`、目标为 `.025`，结果仍为 `.completed`。这是有限点查询对不受约束黑盒函数的不可辨识性，不应通过再加固定探针数来“修复”。另一个 conditioned-domain 用例的已输出弦误差为 0，但只覆盖已知可容许域的 75%；当前结果类型没有可枚举的请求域覆盖账本。

Iteration 300 补充了一个忠实于显式 Expr 的反例：小振幅平方根曲线在某区间未定义，但基线因几何包络低于容差而返回 `.completed` 并跨缺口连接。v34 内部防护在无法证明区间定义域完整时返回 partial 并省略该连接。公开状态 `.partial(maximumSubdivisionDepth)` 仍不能说明未解决工作来自潜在定义域边界还是几何误差界；待审查的单元账本/质量证据应同时保留未解析参数子域及原因。此内部修复未获得也未实施任何公共 API 变更。

当前的传播链进一步确认了这是跨包的契约缺口：Sampling 将执行 `status` 与 `maximumObservedMidpointDeviation` 分开提供，但没有质量 assessment 或 coverage ledger；Plane 投影只转发 status、`connectionEvidence.rawValue` 和 observed deviation；Canvas 再把证据类型降成 `String`，保留的是显示候选/当前尝试角色而不是可计算的质量 verdict。因此 UI 状态 freshness 不应兼任数学质量结论，Canvas 也不能从 `.current` 或 `.completed` 推导目标精度通过。

**最小演进提案（不代表接口已获准）：** 将执行终态与目标精度判定分开；为连接误差证据提供带单位/度量、参数子域、上界或估计值、方法及前提的 typed 记录，至少区分 `guaranteed / estimated / unknown`；同时保留对请求域完整分块的账本，分类为已输出且连接、已证明排除、已知未定义、未知、未执行等。只有在要求域全部被分类且每个必需连接都拥有目标可接受的证据时，面向该目标的 assessment 才能返回 `meets`；否则返回 `doesNotMeet` 或 `unknown`。对任意黑盒 evaluator，有限探针只能产生 estimate/unknown；严格 guarantee 必须来自受约束 Expr 的可靠区间分析，或提供者声明且可审计的区间/导数误差能力。真实类型形状、旧调用方迁移、Condition 区间语义及逐点与逐单元证据的一致性需先经架构审查，本轮不修改公开 API。

成功空结果只用于有依据说明目标域内无输出的情况；没有采到点、全部点求值失败或提前取消不能伪装成功空集。已知不连续处断开；连续性未知时不能把连线当数学证明。若策略只能提供经验连接，必须标明其证据等级，让不接受该等级的消费目标拒绝。

例如 `(x²−1)/(x−1)` 经符号变换为 x+1 后仍排除 x=1；采样不得因变换后可评价就把缺口填成源函数值。单点 undefined 也不能直接推广为整个邻域未定义。

部分结果可用于允许缺口的预览，不可冒充完整导出或精确测量。提高样本数后仍可能未覆盖某奇异区域；新结果与旧结果在不同区域各有优势时可能不可比较，不强制“后完成”或“更多点”获胜。

### 6.2 完全相同分段请求的共享工作归属

Phase II Iteration 263 起，piecewise scheduler 对 `PiecewiseCurveBranch` 完全相等的重复项只运行一个采样 session，并把同一几何/状态复用到每个输入位置。相等判断包含定义式及符号身份、独立变量、域与条件；仅仅相同名称或相似表达式不合并。确定性 evaluator 是前提，与同一采样请求内复用相同表达式/变量/参数点的既有假设一致。

共享执行的 `evaluationCount` / `refinementCount` 只归入该等价组第一个输入项，其余重复结果为 0；分段聚合计数仍等于实际总工作，结果条目数量与顺序保持输入顺序，几何和诊断可共享。该归属不声称某一重复项单独消耗了全部资源；如果消费方未来需要按稳定分支身份核算共享工作，需另行设计 typed attribution，不应把重复项当成独立执行。

Iteration 333 的同优先级压力样例确认一个剩余预算边界：三个符号身份互异、调度结构键相同且每次已观测几何完全相同的分支，在总评价上限 55 时一致消耗 54 次；六种输入排列的逐分支输出完全相同，尚有一个活动分支预算调用未用。当前续采分配会保留小于完全对称并列组大小的余量，避免按输入位置挑出单一分支。若既要消耗该单次余量又要保持分支排列不变性，必须先有稳定且全序的分支身份作为决胜键；显示名会碰撞，Swift Hashable 的进程随机哈希也不构成可复现身份。**待架构审查提案：**评估是否由请求携带稳定分支 ID，或由拥有作用域/声明身份的语义层提供可比较的仅本次任务排序键。未批准前不通过输入下标或随机哈希破坏排列不变性；该微小整数余量可保持未用。该候选只解决同优先级余量选择，不能证明任意分支成本下的最大预算利用率。

**对称余量不可能性（整数工作单位）。** 若一个确定调度器对分支排列必须等变，且三条语义身份不同但在调度键、当前观测覆盖/误差/几何上完全对称的分支没有任何稳定外部排序身份，则其新增工作向量必须在三条分支上相等：对称群 `S₃` 的任意换位不改变输入观测，等变性要求输出也不变。以每次分支续采为一个不可拆评价单位时，新增总量只能是 `3k`。因此剩余 1 或 2 次预算无法既全部用完又保持该对称性；同一论证推广到 n 个完全对称分支时，可对称分配的整数总量必须是 n 的倍数。Iteration 349 当前 Release 回归再次观察到 cap 55 / used 54 和六种排列相同。该结论不适用于可合法共享的完全相等请求（当前系统会 coalesce），也不排除未来提供稳定分支 ID 后用身份打破对称性。

## 7. 生命周期与消费资格

sample 只返回候选。宿主把数学读取依据、目标实例和必要的视图度量依据与结果一起送到 Document 的接纳边界。Sampling 不导入 Document，也不持有全局 isCurrent。

数学内容改变使相关任务输入不适用；仅视图一度量变化只影响使用该度量的候选，不改变纯数学值或视图二资格。取消任务不恢复候选编辑，未来证明依据等价时可再评估复用。

结果只读且不借用即将释放的临时工作区；任务取消不损坏已经交付的候选。提供者错误停止受影响任务并保留明确已完成部分，不跨重试混用不同配置的证据。首期不承诺后台增量修补、实时上限或跨平台位级一致。

结果通常可重建；若用户保存为固定制品，素材寿命由持久化用例管理，不能按缓存政策删除。裸样本不能代替定义或来源记录。

## 8. 前端及未来领域的接口预留

| 消费者 | 本包交付 | 消费者拥有的内容 |
|---|---|---|
| 未来独立投影/显示包 | 数学坐标中的样本、连接关系、覆盖和质量证据 | 投影、裁剪显示、样式、GPU、命中交互；不得把经验折线当精确构造 |
| 建模算法领域 | 明确用途和精度的离散曲线；第 53 轮仅提出受限曲面面片与证据候选 | 生成模型、拓扑编辑、封闭/流形等验收，不能用视觉采样通过替代模型可制造性 |
| 音频算法领域 | 可选的函数形状探索数据 | 固定时间采样、抗混叠、声道和合成归音频；视觉自适应点列不能直接当 PCM |
| 数据分析领域 | 经明确函数模型生成的近似样本 | 原始观测不因采样而被替换；统计权重、缺失值和推断归数据领域 |
| Notebook/Export 组合层 | 固定输入下的采样候选与适用限制 | 嵌入展示或编码；输出门槛不足时拒绝或明确报告降级，不擅自改变原要求 |

没有强迫所有离散化都经过本包：音频均匀时间取值可以直接通过其算法领域使用数值批次端口。Sampling 的复用应由数学任务吻合决定，而不是因为都叫“采样”。

## 9. 端到端调用示意

```text
view = document.read(effective)
source = domainAdapter.freezeSourceAndReferences(view, object)
metric = presentationAdapter.freezeErrorMetric(targetConfiguration)
ports = composition.bindFixedProviders(source)
plan = sampling.prepare(source, requestedDomain, requirements(metric), limits, ports)
if plan.failed: return explicitDiagnostic
candidate = sampling.sample(plan, cancel, executionLimits)
assessment = sampling.assess(candidate, unchangedRequirements, candidate.basis)
host.offer(candidate + assessment, originalReadBasis, target)
```

host.offer 必须再次检查当前目标依据，不能只信先前 assessment。前端需求改变时重建相应请求；共享数学源不要求两视图在同一时刻完成。

## 10. 验收与 benchmark 规格

原始规格除以下明确标记的 D06 首片用例外，仍为 NOT_RUN。

### D06 explicit curve first-slice evidence (2026-10-11)

已验证 `x²` endpoints/order/value、`x² + 1` 新来源修订、表达式/对象/evaluator revision 变化后的旧结果拒绝、`sin(x)`、观测到 x=0 undefined 的 `1/x` 双分段、平缓区只输出初始节点、质量档位点数变化、预算/深度限制、取消、unsupported 与非有限 provider 结果、同一固定请求的确定性。有限中点探测不是连续性证明，也不能发现所有 off-grid singularities；result provenance 明确将连接依据限定为有限观测与 midpoint estimate。

Release measurements and scope limits for the original explicit slice are recorded in [D06 explicit curve sampling report](../../03-Validation/D06-Explicit-Curve-Sampling-First-Slice.md). `1/x` reaches the maximum subdivision depth and therefore remains `partial`, while its two observed branches stay separate; this must not be described as satisfying a complete high-quality target.

2026-10-14 implementation update: `CurveSamplingDefinition` now carries explicit `(x,y)`, parametric `(x(t),y(t))`, or polar `r(θ)` structure. A fixed `SamplingViewport` supplies the pixel-space midpoint-deviation metric and participates in freshness. `PiecewiseCurveSamplingRequest` evaluates each closed branch separately under one aggregate budget. When a finite interval still exceeds tolerance at the depth cap, the sampler records a diagnostic and leaves a gap instead of drawing an unresolved connection. Undefined observations, evaluation/subdivision limits, cancellation, partial results, and diagnostics remain typed. The original D06 status above still covers only `y=f(x)`; expanded package and App-path evidence is in [Sampling & CAS integration report](../../03-Validation/Sampling-and-CAS-Integration-2026-10-14.md).

2026-10-23 implementation note: interval second-derivative analysis now has a direct local formula for explicit `sin(g)` / `cos(g)` when `g` is affine in the sampled variable, including exact `π` constants. It bounds `|f''|` as `|g'|²` times the outward interval range of `|sin(g)|` or `|cos(g)|`; unsupported angle trees fall back to the general interval Jet. This is an internal analysis optimization, not a new public quality certificate or a broader completion guarantee. The Phase II Iteration 206 fixture and limitations are recorded in `SAMPLING-ITERATIONS.md`.

2026-10-25 Iteration 324 implementation note: constant-scaled nested sine/cosine Expr roots are eligible for the same pair of conditional curvature-plan candidates; the interval derivative enclosure includes the scale. Construction of the optional recursive candidate is gated by at least 50% flat seed-cell endpoint differences at the requested metric tolerance. This gate changes only candidate-comparison cost: a selected output still must satisfy its existing outward-rounded interval curvature bound. The threshold is a measured routing heuristic and does not certify alias absence or general candidate optimality; a 75% trial was rejected after p=16 efficiency regressions. See Iteration 324 for matched timing and alias holds.

2026-10-23 Iteration 238 correction: the explicit value-range chord envelope is a sufficient refinement signal only when no applicable tighter conditional chord bound already meets the requested tolerance. A recognized `sqrt(1+sin(g))` cusp interpolation bound may therefore accept a cell even when the looser whole-image envelope exceeds tolerance. This preserves range-trigger protection for cases without that bound and avoids exhausting the work queue on already-bounded cusp cells. The bound remains conditional on its recognized Expr structure, phase/root enclosures, outward interval arithmetic, and evaluator agreement; the public midpoint provenance and result contract are unchanged. Exact phase and full-suite evidence is recorded in `SAMPLING-ITERATIONS.md`.

2026-10-21 isolated experiment note: the sampling optimization branch gives unconditioned, syntactically recognized identity/constant piecewise branches earlier execution, reserves initial coverage for every remaining branch, and redistributes evaluation/subdivision slack from actual prior work. Results remain in source branch order; no request/result API changed. On the measured `x⁴` plus two identity branches this moved the quartic from budget-exceeded at error `.363398` to completed at `.0241772` under the same 480-call aggregate cap. The candidate costs about 10% more sampler time on this fixture. This is experiment evidence, not a frozen global scheduling policy or general quality guarantee; see the branch's `SAMPLING-ITERATIONS.md` Iteration 26 and `SAMPLING-MODEL.md` for scope and limits.

2026-10-21 follow-up experiment note: when a specialized piecewise work estimate does not match an unconditioned explicit expression, the sampler now tries its internal interval second-derivative analyzer to rank estimated work. On three nested Plane expressions and six permutations, mapped branch work and empirical errors became invariant, and two baseline permutations' 27 unused evaluations were consumed. The 180-call requests still returned `budgetExceeded`, with oscillatory branch errors well above the high-quality target; ranking is not an accuracy certificate or a general branch scheduler. This candidate is confined to the isolated experiment branch; see Phase II Iteration 7 and the benchmark/model records.

2026-10-22 isolated experiment note: a domain-conditioned explicit branch is eligible for that ranking only when its condition is proven throughout the finite requested interval by a small syntactic proof fragment (bound symbol compared with exact zero, including operand reversal, or a conjunction of proven terms). The condition is still evaluated at every sample and charged in the estimated work. For three nested expressions with redundant `t≥0` on `[0,1]`, the six measured permutations became result-invariant and used 210 calls; their oscillatory errors still exceeded tolerance and status remained budget-exceeded. Other conditions remain unknown-cost. This is not a general condition analyzer, certification mode, or accepted global scheduler policy.

2026-10-22 high-frequency scheduling experiment: for explicit affine-angle sine/cosine only, when the current recognizer provides the finite analytic bound `|f''|≤k²`, a breadth-first interval queue distributes a constrained subdivision budget across the domain. At `k=128` and `256` it reduced exact maximum chord errors from `1.0` to `.070378` and `.210514` at 2,018 calls; both stayed `budgetExceeded(maximumSubdivisions)` and remained above the requested `.025`. Other functions retain depth-first order. This isolated candidate is not yet a general scheduler policy and still needs phase-shift and viewport validation.

2026-10-22 phase/viewport follow-up: for `sin(64x+φ)`, `φ∈{0,1/7,1/3}`, all world-space and 12px viewport high-quality candidates completed under their exact residual limits; the 32px viewport candidates all exceeded `.2px` and returned `budgetExceeded(maximumSubdivisions)` despite full parameter-span coverage. This is a three-phase, one-frequency holdout, not a general screen-space guarantee. No public API changed.

**Public evidence API proposal — needs architecture review before implementation:** `SamplingProvenance.connectionEvidence` currently reports only midpoint-deviation estimate, while the implementation may conditionally stop using a finite interval curvature bound. Consumers therefore cannot identify the bound assumptions, covered intervals, units, or uncovered work from the public result. A future typed error-evidence value should distinguish certified/conditional interval bounds, finite-probe estimates, and unknown evidence, carry the applicable coordinate metric and interval coverage, and never imply a global guarantee when any interval or evaluator assumption is unresolved. Do not add an enum case or result field until the public compatibility and ownership review is complete. See Phase II Iteration 30 and `SAMPLING-MODEL.md`.

| ID | 案例 | 观察要求 |
|---|---|---|
| P01 | 线性函数在有限域 | 输入域、点值、端点政策及误差单位明确 |
| P02 | 1/x 的跨零域 | 已知奇点不能跨接；未定义与未执行分开 |
| P03 | 约分后可去间断 | 保留原函数排除点，不补写数学值 |
| P04 | 局部狭窄特征/高变化率 | 有限探针未发现不能证明不存在；不虚报保证界 |
| P05 | 求值批次部分取消 | 每点映射保留；未执行区间不成为空域 |
| P06 | 缺少域分析提供者 | 按策略必要条件拒绝或明确降低证据，不伪装完整分析 |
| P07 | 不同视图度量 | 一视图改变不使另一视图或纯数学结果失效 |
| P08 | 旧任务晚到、低质量晚到 | 由消费目标检查，不自动取代当前高要求结果 |
| P09 | 整体输出为空 | 必须有域/覆盖依据，不能来自全失败或零预算 |
| P10 | 参数曲线闭合/自交 | 连接与拓扑保证明确；端点接近不是无条件闭合证明 |
| P11 | 保证界要求但仅有估计 | assess 不能返回 meets；保留可诊断候选 |
| P12 | 提供者变更/错误 | 不混源、方法或精度；错误不变数学结论 |
| P13 | 音频/建模消费 | 不把视觉质量当抗混叠或流形保证 |
| P14 | 依赖及输出签名 | 无 UI/Canvas/Document/GPU；无播放器或绘制内容 |

benchmark 必须分别报告评价次数、输出规模、时间/内存、覆盖缺口与错误连接，不能只比较速度或平滑截图。对每个策略使用相同源域、能力与质量请求；预算耗尽者单列。高变化率函数若依赖当前未支持节点，标为未来案例，不伪称可运行。

先用假提供者验证状态/取消/质量接线，再用独立可检查的数学例检验策略。只有这些证据才能帮助选择具体算法和请求结果形状；本轮不作性能结论。

## 11. 未决、迁移与交接

D06 更广范围仍保留：通用策略选择、误差度量的 typed 形状、批次分段与覆盖容器、拓扑证明能力、曲面算法、局部增量及缓存。有限域显式曲线首片的请求、结果、quality、预算及取消形状有正式首片证据；本轮参数/极坐标/viewport 扩展有代码和包测试证据，但不冻结最终 ABI。定义域分析提供者仍有实际能力缺口，不能由适配器制造数学证据。

旧 SamplingEngine 与 `EMathicaMathCore/SamplingCore/Sampling2D` 仅用于算法/行为参考：复用其显式、参数、极坐标、分段入口及自适应细分思路，没有把旧模块或 app-local fallback 搬入新包。4B.1 Benchmark 用于选择回归场景和识别失败模式，不产生整体胜者；R1 身份调度不完整的结果不用于排名。当前实现与剩余缺口见[本轮集成报告](../../03-Validation/Sampling-and-CAS-Integration-2026-10-14.md)。

2026-10-25 Phase II Iteration 352：对不能在预算内枚举完整根集的已识别 `sqrt(1+sin(a*x+b))` 显式曲线，内部采样器可尝试预算受限的完整 cusp-to-cusp 前缀片段；它只在片段顶点均为有限值且条件插值界满足请求容限时启用模板，并先调度此局部范围。域的其余部分仍可保持未完成，整体状态不提升为 completed。续采保留片段模板及范围。公开质量/覆盖契约未改变，算法 provenance 版本为 38；该路径的前提和有限证据见 `SAMPLING-ITERATIONS.md` Iteration 352。

2026-10-25 Phase III Iteration 421：对受 caller condition 限制的显式加法曲线，内部 sampler 将完整隔离 cusp 根用于逐弦界，并将已证明落在条件可行侧的根另作求值计费的细分种子。若一个弦上的条件可由区间关系证明，且所有非 cusp 加法项在该闭区间上具有有限二阶导数界，可将 root-aligned cusp 界与各光滑余项的 `M h²/8` 相加。该路径不会改变公开质量语义；在已测部分定义域 fixture 上，所有输出弦满足条件界，但局部深度限制仍留下极小边界缺口并返回 `partial`。算法 provenance 版本为 39。此结果不是完整覆盖或任意加法结构的保证，且仍依赖根隔离、区间 Jet 和 evaluator 对应条件；实验数据见根目录 Iteration 421 记录。

第 3 轮之后 Canvas 已形成独立前端草案；本包继续保持纯后端边界。新增条件与质量接线见第 12–16 节。整个逐包规划尚未完成。

## 12. 第34轮：带条件函数的固定输入

本轮只细化 Sampling，沿用第 3 节四类入口及第 5 节窄注入端口，不增加 FunctionDefinitions、NumericalComputation、SymbolicComputation、Document 或 Canvas 的源码依赖。宿主从一个一致读取中固定函数定义、请求分量、完整参数签名、声明范围、共同 Condition、所请求分量的局部 Condition、外部绑定及其证据，再把不可变评价能力和数学任务域交给 Sampling。函数定义值归 FunctionDefinitions；Sampling 不能因绘图需要改写参数范围或把 Condition 保存为自己的第二份作者定义。

`prepare` 需要验证宿主交付的评价能力与请求用途相配：参数点能映射到稳定声明身份，条件独有的参数/外部槽不会遗漏，返回结果带索引、准入与数值状态，精度/方法/预算/取消政策固定。若宿主只能提供主 Expr 的求值而无法检查必要 Condition，本次严格曲线任务返回 `unsupportedCapability`；不能先画曲线再把缺失条件留给 Canvas 猜测。允许探索性候选时也必须在输出保留所有未检查限制，并且质量等级不得宣称完整。

请求完整向量或参数曲线时，共同条件及每个被请求分量的局部条件都适用；只请求第二分量时，第一分量专属条件不能误用于它。即使某分量 Expr 为常量，其条件仍可能依赖参数 x。函数层可先核对完整签名与范围；数值端口可只接实际被 Expr/相关 Condition 使用的参数投影，但映射及证据必须随固定方案保留。坐标轴名称、屏幕横坐标和数组位置均不能代替数学声明身份。

MathSemantics 中 `pi`、`sqrt`、`sin`、`cos` 可存在于固定输入，但是否可采样由注入提供者对具体节点、数值方法和质量要求声明。若需要符号预处理，必须连同原定义域及新增条件固定在方案中；例如 `x/x` 变换为 `1` 后仍保留 x=0 的洞。本包不导入符号算法，也不宣称自己有完备的定义域分析。

## 13. 逐点结果与区间证据不得混淆

点值端口的回执须与请求索引逐一对应，并将**准入**与**表达式求值**分别报告。建议的行为状态至少覆盖：

| 状态来源 | 含义 | Sampling 处理 |
|---|---|---|
| 声明范围外 | 函数作者不接受此参数 | 标记范围外；不请求/不接受该点的函数值，不称表达式数学未定义 |
| 必要 Condition 被证明 false | 此用例在该点不准入 | 标记条件拒绝，保留条件身份及证据；不是提供者运行故障 |
| 范围或 Condition 的比较不确定 | 近似输入/误差区间不足以判断 | 保留 indeterminate/unknown；不能按 epsilon 强行归入内外 |
| Condition 数学未定义 | 比较所需表达式在该点无定义 | 与 provedFalse 分开，保留原条件的诊断 |
| Expr 数学未定义 | 准入后主表达式在该点无定义 | 保留 undefined；不补零、不连线跨越 |
| 评价能力不支持或执行失败 | 后端尚不能算或本次故障 | 分别记 unsupported/executionFailure；不能推断函数无值 |
| 已取消/预算终止后未执行 | 该索引没有被评价 | 记 notEvaluated；不能成为“已证明空域” |
| 成功数值与误差证据 | 在注明条件、方法和质量下取得值 | 只证明该参数点的结果，不自动证明相邻区间连续 |

本节 Condition 批次模型的容器与枚举名称仍为 DRAFT，不冻结语言级类型；这与已验证的显式标量曲线 request/result 是不同任务形状。批次回执允许部分完成，但原始索引、参数值、声明身份映射、未检查 Condition 和失败原因必须可追溯。假设先检查出一个 false 而提前停止，仍须标明其他 Condition 未检查；不能报告整个合取的所有子项均已判定。条件 `isDefined(e)` 若提供者没有判断能力，返回 unknown/unsupported，不能映射为 false。

逐点状态只说明该点；区间级结论必须有覆盖该子区间的分析证据。例如 x=0 处的 `1/x` undefined，不自动证明周围一段均无定义；有限点全部成功，也不能证明中间没有极点或狭窄振荡。区间若尚未证明安全连通，就标为连接未知或明确断开，不能让 Canvas 根据相邻顶点默认连线后反向宣称数学连续。

## 14. 方案、候选与目标质量的交接

`prepare` 固定四类依据：数学来源/定义与必要资源、函数准入和绑定、提供者方法与证据能力、请求域和质量度量。视图相机不进本包；宿主可将视图需求转换为固定的数学空间误差度量，并以目标自身展示依据记录该转换。只改变 V1 的度量时，数学来源与 V2 的候选不应被全局展示版本误判为过期。

`sample` 输出不只是点列，还要对请求域给出逐块覆盖账本：已处理有值、已证实范围外/条件不准入、已证实数学无定义、局部未知、未执行。每种块还附连接性、误差证据的适用条件及提供者配置。经验估计、可验证保证界、未获证据分别标记；任务 completed 只说明所承诺工作完成，不自动等于质量 meets。空点列只有在范围或条件对整段的拒绝/无输出获得足够证据时才能满足“数学空结果”，否则是 unknown 或失败。

`assess` 针对**指定消费要求**逐项判断覆盖、插值/几何误差、连接与拓扑、证据等级和预算停止影响，返回 meets/doesNotMeet/unknown 及理由。交互预览可以允许带缺口估计；精确测量或高保证导出可能要求无未知连接、完整覆盖和保证界。同一候选可适用于前者而不适用于后者；本包不给它全局 `isCurrent`。较晚完成但质量较低的候选也不因时间顺序自动替换已选结果，宿主仍须按目标政策与 Document 当前依据检查。

曲线采样与数学计算、展示投影分别判断过期：B/F 的定义或外部绑定变化会使依赖该来源的候选不适用；仅 V1 缩放只影响使用 V1 度量/投影的目标；局部颜色变化通常只更新前端绘制，不重算纯数学样本，除非颜色确实进入明确的采样要求。旧候选可作为被标记过期的画面暂显，但不能被称为新状态的当前数学结果。

## 15. 消费路径与 benchmark 决策边界

| 消费者 | 本包输出 | 消费者必须做的事 |
|---|---|---|
| PlaneFeature / Canvas | 数学空间点、连接/缺口、逐块质量证据 | Plane 固定来源与视图度量并仲裁目标；Canvas 只投影和显示，不改作者函数或推断断点 |
| SpaceFeature / ModelingFeature | 明确维数、曲线覆盖；第 53 轮提出曲面面片、覆盖与有限拓扑证据候选 | 样本曲线不能冒充曲面；曲面预览也不能自动冒充作者网格、可制造或流形模型 |
| Notebook / Export 宿主 | 固定捕获下的候选和逐项质量 | 嵌入/导出声明版本、缺口与保证；完整导出不能偷用仅适合预览的候选 |
| AudioCreation | 可选的形状探索证据 | PCM 的均匀时间取样、带宽/抗混叠、C/S 声道归音频算法；视觉自适应点列不是波形制品 |
| DataAnalysis | 有来源和误差说明的模型取样 | 原始观测、缺失值和统计推断仍归数据领域；近似模型点不替代观测 |

为决定本设计中尚未验证任务形状的请求/结果与策略，后续 benchmark 至少比较 `(x²−1)/(x−1)` 可去间断、`sqrt(x)` 边界、带 `x≠0` 条件的常量函数、窄区间/高频 `sin(kx)`、二维参数曲线自交，以及假提供者的 unknown/取消/预算分支。有限域显式曲线首片已记录 `x²`、`sin(x)`、`1/x` 的局部 Release characterization，但不替代这些更广案例。每个案例固定来源、域、绑定、条件、质量要求和额度，记录评价次数、时间/内存、误连、未知覆盖及目标接纳结果。有限探针可能漏特征；基准只能比较已观测表现与已证明保证，不能从平滑截图推断全域正确。

## 16. 第34轮行为规格（全部 NOT_RUN）

以下新增 P15–P30；原 P01–P14 保留。先用可控制完成顺序与逐索引状态的假提供者验证协议，再用独立数学案例和 benchmark 决定具体数据形状及算法。

| ID | 输入与控制顺序 | 必须观察到 |
|---|---|---|
| P15 | `f(x)=1`，共同条件 `x≠0`，采样域跨 0 | x=0 条件拒绝；常量主 Expr 不使条件丢失或跨零连线 |
| P16 | 二分量 F，只有第一分量附 `x≠0` | 只请求第二分量不误用第一分量条件；请求完整向量则检查两者 |
| P17 | 条件只引用外部 z，主 Expr 不引用 z | z 的绑定与来源依据进入方案；缺 z 返回明确失败，不默认零 |
| P18 | `sqrt(x)` 在负数、零、正数附近 | 负输入的定义/准入状态、边界及未知区间分开；不把负侧值截成零 |
| P19 | `1/x` 在 x=0 未定义，邻近未分析 | 零点与邻域证据分开；未知连接不自动跨零 |
| P20 | `(x²−1)/(x−1)` 经约分为 x+1 | x=1 仍是源函数排除点，不填洞 |
| P21 | `isDefined` 中含提供者不支持的节点 | unknown/unsupported，不判 false 或把点当已证明空域 |
| P22 | 近似参数误差跨条件边界 | 条件 indeterminate；不得暗加 epsilon 判真/假 |
| P23 | 批次取消，已完成前缀与未执行后缀 | 索引及状态均保留，后缀不补零、不算空域 |
| P24 | 全部采样点失败、输出点列为空 | assess 不凭空点列返回 meets 或“已证明无输出” |
| P25 | 点值均成功，但中间有未探测的窄极点/高频振荡 | 不声称连续或保证界；benchmark 揭示经验策略局限 |
| P26 | 仅有经验误差估计，目标要求保证界 | 返回 unknown/doesNotMeet，不降低目标要求 |
| P27 | 同候选交互预览允许缺口，导出要求完整覆盖 | 预览可获对应资格；导出拒绝或降级声明，非全局 isCurrent |
| P28 | V1 改度量，V2 及纯数学候选不变 | 只重新检查 V1 相应目标，不全部失效 |
| P29 | 高质量候选先完成、低质量候选后完成 | Sampling 不自行替换；目标规则可保留高质量候选 |
| P30 | 视觉曲线输出交给音频/模型/数据消费者 | 不冒充 PCM、流形网格或原始观测；各领域明确拒绝或适配 |

通过协议夹具只证明状态、条件和资格交接；真实数值准确性、误差保证、拓扑、性能、前端效果、音频质量及模型可制造性各有独立证据门槛。D06 的有限域二维显式实曲线 `y=f(x)` 首片已完成纵切验证，但本节 P15–P30 等更广能力仍未验证；首片不冻结最终 request/result API 或统一采样算法。当前阶段见架构决策状态表。

## 17. 第 53 轮：受限曲面任务而非通用网格承诺

本轮仍只细化 Sampling 包，不新增前端显示或建模作者状态。第 3 节的 `describeCapabilities/prepare/sample/assess` 四组入口保持不变，但每组必须针对**具名任务形状**给出支持程度；曲线计划不能通过多一个参数悄悄变成曲面计划。第一曲面切片的候选输入是有限二维参数域 `D ⊆ [u0,u1]×[v0,v1]`、显式三分量映射 `S(u,v)=(x,y,z)`、固定来源与条件、目标数学空间及质量/预算要求。域内排除和条件可能产生洞；未能分析的部分保留 unknown，不把矩形外框当实际完整定义域。

高度图是另一个**明确选择的映射用例**：宿主给出坐标框架和 `H(u,v)=(u,v,f(u,v))` 或其他具名轴映射。不能从标量函数的两个参数自动推断它就是 z，也不能将同名参数当数学空间坐标。隐式等式 `F(x,y,z)=0` 不在此任务内；它需要单独的等值面提取、单元分析和质量契约，返回 unsupportedCapability 而非把零附近采样点随意连面。

FunctionDefinitions 拥有函数作者定义及完整参数身份、声明范围、共同和各分量 Condition。宿主在一次固定读取中选择三个输出分量、保留全部适用条件和外部绑定，再向 Sampling 提供不可变评价端口。Sampling 不导入 FunctionDefinitions，也不改变作者范围；只用两维参数点的批次求值回执及可选子域分析/符号辅助。输出三分量数值成功只证明该点可评价，不证明周围参数单元可连成曲面。

## 18. 面片候选、覆盖账本与拓扑证据

曲面候选输出至少包括固定来源/方法依据、参数域分块、已评价顶点的参数坐标与三维值、**明确允许的面片连接**、已知边界/洞、未知或未执行单元、误差与拓扑证据。顶点和面片索引只在这一次不可变候选中有效；它们不是 Document Entity ID，也不是 Modeling 可跨重建依赖的稳定顶点/面身份。不同候选的顶点数或顺序可变化。

| 证据层 | 必须分别报告 | 不得由此推出 |
|---|---|---|
| 点值与准入 | 每个参数点的条件、值、误差、失败或未执行 | 相邻区域连续且全部有定义 |
| 参数域覆盖 | 已分析/已离散单元、已证实排除、未知、未执行、边界闭开政策 | 局部可见范围覆盖整个函数定义域 |
| 面片连接 | 哪些顶点/边可连接、参数邻接、洞/断裂/缝合状态与证据等级 | 三角形看似连续即无漏洞或拓扑正确 |
| 几何误差 | 在明确数学度量下的近似界、经验估计或 unknown | 屏幕平滑就是严格误差界 |
| 拓扑/几何性质 | 非退化、方向一致、缝合、自交、流形性分别 pass/fail/unknown/notChecked | 有面片即可制造或成为作者网格 |

对于开放边界、周期参数或多个参数图，首个切片只接受明确支持的政策。周期端点数值接近不足以证明可缝合；同一三维位置可能来自不同参数点，不能用坐标相等自动合并。若 Jacobian 秩退化、条件边界或原函数洞的分析不足，相关单元不得报告完整保证连接。可保留带洞的预览面片，但必须明确缺口；取消或预算耗尽后的未处理单元不是已证明空区域。全部面片为空只在整个请求域被证明无可输出时可作为有效空结果。

Sampling 可以提供一次候选内的离散面片连接及其证据，但不拥有 Modeling 的作者网格、局部拓扑身份、布尔/拉伸步骤或重建映射。Canvas 接收选中候选后投影/绘制，不可自行跨 unknown 单元补面，也不能通过着色法线反向“证明”几何法向或流形性。

## 19. 面向不同目标的接纳

`assess` 对**同一候选 × 指定目标要求**分别检查：覆盖范围、边界/洞政策、连接与缝合证据、几何误差、所需拓扑性质、预算终止状态。交互预览可以接受有明确标记的局部面片和经验误差；可编辑模型物化、完整导出、精确面积/体积或制造目标通常需要更强保证，且分别由 Modeling/Export/测量领域定义门槛。Sampling 只给出证据及逐项 meets/doesNotMeet/unknown，不把一张“可画”面自动升级成全部用途合格。

SpaceFeature 从固定源准备曲面请求，按目标接纳后将面片和缺口交 Canvas；相机变化可改变本视图的数学误差度量并触发重采样，但不改函数定义或另一视图依据。Modeling 可从合格曲面候选接收几何材料，却仍须自行建立生成步骤、局部身份与拓扑/作者权威；若质量缺口不满足建模用途就拒绝，不能以显示候选偷偷物化直接网格。Notebook/Export 读取固定源及结果要求，不能用当前屏幕裁剪的面片冒充完整作品。AudioCreation 不把曲面面片当 PCM 或二维封闭轮廓。

`prepare` 可在策略或提供者缺少曲面能力时返回 unsupportedCapability；存在合法函数定义并不强迫 Sampling 给出网格。具体四边形细分、三角剖分、自适应策略和误差证明算法仍待 benchmark 与独立数学实验。首个实现实验应从已知连续平面/高度图和带洞条件域开始，控制完成顺序检查接口，再评估算法保证；本轮不宣布任一曲面生成路径可投入产品。

## 20. 曲面扩展的包内治理

统一 Sampling Package 对外提供具名曲线/曲面任务能力，内部可按 CurveStrategies、SurfaceStrategies、Coverage 和 Quality 分离；不建立一个接收任意维数和 `Any` 输出的中央采样函数。新策略只注册在宿主显式选择的固定能力集合，报告自己需要哪些数值/子域端口和能承诺哪些证据；不能在缺能力时静默切到经验点云并沿用高质量标签。

若将来引入隐式曲面、体数据或制造级网格，需要各自说明数学源、单元分析、连接/拓扑、质量证明及至少一个真实消费者。若依赖闭包或独立构建需要物理拆包，再按领域所有权评估；不能因都输出三角形就把 Modeling、Geometry、Canvas 的职责吸入 Sampling。后端公共值仍只含数学坐标、参数域、证据及资源预算，不含相机、材质、GPU 缓冲或交互控件。

### 20.1 有界光滑参数曲面的候选细分算法（待独立审查与实验）

首个可执行候选限定为连续显式参数映射 `S:D→R³`，其中 `D` 是有限矩形，且目标质量度量定义在三维欧氏空间或一个固定投影映射上。先把矩形分成两个参数三角形；三角网格候选采用**兼容初始标记的 newest-vertex bisection (NVB)** 和邻边闭包，避免把任意最长边规则误当成已有形状正则保证。矩形树候选采用 dyadic quadtree、2:1 平衡和明确 transition templates；两方案的 closure/transition 工作都必须计入预算。共享边中点用规范化参数键缓存。每个叶单元保留参数顶点、已求值的三维点、邻接关系、条件/定义域分类和一项局部误差证据。优先细分“误差上界 / 目标误差”最大的未达标单元；估值未知的单元不能因已采样顶点有限或相邻单元平坦而被标成合格。预算或取消停止时，保留叶单元覆盖账本及状态，未分析区域不得补面。

在 `S` 于闭三角形 `K` 上为 `C²`、整个 `K` 都位于定义域内且可得到向外舍入的二阶导数界时，设
`M_K = sup_{p∈K} sup_{||a||=||b||=1} ||D²S(p)[a,b]||₂`，`h_K=diam(K)`。以三顶点值构成分片线性插值 `I_K S`。对 `p=Σ λ_i p_i` 作二阶 Taylor 展开；线性项因 `Σ λ_i(p_i−p)=0` 抵消，各余项范数不超过 `M_K ||p_i−p||²/2`。再由加权方差恒等式

```text
Σᵢ λᵢ ||pᵢ−p||² = (1/2) Σᵢⱼ λᵢ λⱼ ||pᵢ−pⱼ||² ≤ (h_K²/2)(1−Σᵢλᵢ²) ≤ h_K²/3,
```

得到更紧的条件界

```text
||S(p) − I_K S(p)||₂ ≤ (M_K/2) Σᵢ λᵢ ||pᵢ−p||² ≤ M_K h_K²/6.
```

常数 `1/6` 对这个 Hessian 范数假设是锐的。取边长为 `h`、质心在原点的正三角形 `K`，并令 `S_κ(u,v)=(u,v,κ(u²+v²)/2)`，其中 `κ≠0`。其 Hessian 双线性算子范数恒为 `|κ|`；三个顶点到质心的平方距离均为 `h²/3`。质心处 `S_κ(0,0)` 的高度为零，而顶点线性插值高度是 `κh²/6`，故该处误差恰为 `|κ|h²/6`，与上界相等。对于由 `N` 个边长均为 `h` 的正三角形铺成、参数面积为 `A=N√3h²/4` 的域，这一二次曲面在每个面片的质心达到误差 `E=2|κ|A/(3√3N)`。因此在这类可由正三角形网格铺设的域与该特定曲面族中，等尺寸正三角形方案的 `E(N)` 具有精确的 `N⁻¹` 标度；这既不是任意网格上的误差下界，也不是所有曲面采样器的复杂度下界。

真实曲面片与线性三角片均以相同 `p∈K` 参数化，所以该逐参数对应误差也给出两片**点集 Hausdorff 距离**不超过 `M_K h_K²/6`。它不证明曲面没有自交、映射在单元上单射、法线方向稳定或网格整体流形；这些须单独保留为 unknown 或另证。若固定投影 `Π` 在曲面片与插值片的包围区域上有经证明的 Lipschitz 常数 `L_Π`，像素/投影误差可取 `L_Π M_K h_K²/6`；透视投影若深度接近零或无法界定投影 Jacobian，则不得用该推论。

对于矩形 `[u₀,u₁]×[v₀,v₁]` 上边长为 `h_u,h_v` 的均匀网格，每格沿对角线分成两三角形，直径平方为 `h_u²+h_v²`，故全局界为 `E≤M(h_u²+h_v²)/6`，其中 `M=sup_D ||D²S||`。令 `n_u,n_v` 分别为两方向格数，则三角形数 `N=2n_un_v`，充分误差条件是 `M((u₁−u₀)²/n_u²+(v₁−v₀)²/n_v²)/6≤ε`。在两个参数方向等分为 `n` 格时 `N=2n²`、`E≤M((u₁−u₀)²+(v₁−v₀)²)/(3N)`，因此此受限族有充分规模关系 `N=O(ε⁻¹)`；它不是所需三角形的下界，也不适用于导数无界、定义域洞未分类或黑箱评价器。

**其他误差与拓扑：**位置误差和固定投影误差不替代法线误差。法线候选指标应为同一参数点处解析单位法线与线性面片单位法线的夹角（或其正弦）；要给出严格界，至少还需单元内微分秩不退化的下界、Hessian/切平面变化界及有界形状质量。缺少任一项、方向不可定或三角形退化时，法线证据为 unknown。共形细分必须只连接参数邻接且整个单元已证明在定义域内的叶片；共享边分裂要传播闭包，周期缝合仅按显式 seam 映射，未知/未执行/未定义单元不补面。流形、自交、方向和拓扑完整性仍各是独立检查。

**法线角上界候选（仅对正则、形状受控的参数三角形）：**令 `λ_i` 为三角形重心坐标、`g_K=h_K Σ_i ||∇λ_i||₂` 为无量纲形状因子。各向同性导数扰动界为 `δ_K=M_Kh_Kg_K/2`；实现使用分列界

```text
δ_{K,u} = (M_K/2) max_{p∈vertices(K)} Σ_i |∂u λ_i| ||p_i−p||²,
δ_{K,v} = (M_K/2) max_{p∈vertices(K)} Σ_i |∂v λ_i| ||p_i−p||².
```

逐顶点 Taylor 余项给出 `||∂u I_KS−∂u S(p)||≤δ_{K,u}` 与 `||∂v I_KS−∂v S(p)||≤δ_{K,v}`。各加权平方距离对 `p` 是凸函数，其在三角形上的最大值可由顶点取得。令 `L_K=sup_K ||DS||₂`、`σ_K=inf_K σ_min(DS)>0`，一致输入界应满足 `L_K≥σ_K`。对精确微分列 `a_u,a_v` 与插值微分列 `b_u,b_v`，有

```text
η_K = L_K(δ_{K,u}+δ_{K,v}) + δ_{K,u}δ_{K,v},
||(b_u×b_v)−(a_u×a_v)||₂ ≤ η_K,
||a_u×a_v||₂ ≥ A_K = σ_K².
```

当 `η_K<A_K` 时，近似面积向量位于精确面积向量半径 `η_K` 的圆盘中；从原点对该圆盘作切线，给出连续方向角界

```text
θ_K ≤ asin(η_K/A_K).
```

该圆盘不含原点，且最大偏角为 `asin(η_K/||a_u×a_v||)≤asin(η_K/A_K)`。分列界比用单一算子范数扰动构造的 `2L_Kδ_K+δ_K²` 不松，并能利用两个参数方向误差不同的情况。它取代旧的 `η_K<A_K/2` 两向量夹角恒等式界；不需另加 `δ_K<σ_K`，因为 `η_K<A_K` 已保证插值面积向量非零。所有 Hessian/Jacobian/奇异值输入仍须是可信全单元界。当前 `Double` 运算没有完整向外舍入证明，局部 `.nextUp` 不构成浮点认证；前提不成立或参数取向/接缝不一致时，法线质量为 unknown/failed。位置误差小不能代替法线证据。

**高度图特例与原型验证（Iteration 381；收紧于 Iteration 482）：** 对 `S(u,v)=(u,v,f(u,v))`，`σ_min(DS)≥1`，且单位图形法线 `n(q)=(-q₁,-q₂,1)/√(1+||q||²)` 关于 `q=∇f` 的微分算子范数不超过 1。沿连接近似梯度与真实梯度的直线，法线球面弧长因此不超过梯度差范数，端点测地角不超过该弧长。令 `w_i=||∇λ_i||₂`，则 `||∇I_K f−∇f(p)||₂≤(M_K/2)Σ_i w_i||p_i−p||²`。右侧是凸二次函数，其在三角形上的最大值可由顶点取得。记 `δ_K=(M_K/2) max_{p∈{p₀,p₁,p₂}}Σ_i w_i||p_i−p||²`，则连续法线角满足更紧的 `angle(n(p),n_K)≤min(π,δ_K)`，取代原先有效但更松的 `min(π,πδ_K/2)`。Iteration 482 增加单元解析推导回归及二次图网格诊断。界限依赖 Hessian 输入正确、参数取向一致和实数运算模型；当前 Double 实现没有 outward-rounding 证明。

**公式专用的梯度区间实验（Iteration 483，不是通用能力）：** 对一个已知偏移各向异性 Gaussian，高度图 benchmark 独立地在三角形包围盒上枚举两个偏导的一元极值点，再以区间乘法取得梯度矩形，和面片梯度比较后交给同一 `θ≤min(π,δ)` 界。它在 ε `.05` 的完整 quadtree 网格上把法线界从 π 降到 `2.014415 rad`，但其他完整 Gaussian 单元仍有 π 界；说明局部梯度范围可比 Hessian 乘直径更紧，却不能推导出通用 evaluator 或策略能力。实验使用普通 `Double`、`exp` 和 `sqrt`，没有端到端向外舍入证明，产品运行时不使用此路径。

**状态（2026-10-26）：**一般参数曲面的条件法线界与高度图特例均已实现于 `02-Packages/Sampling/Experiments/SpaceSurfacePrototype`，并非 Sampling 公共运行时能力。一般界仍要求输入 sound 的全单元 Hessian/Jacobian/最小奇异值界、正向参数取向、非退化三角形及实数运算模型。Iteration 436 的旧新充分门槛对比为 108/128 与 123/128；Iteration 438 加入分列导数扰动后，同一宽分布达到 128/128，Iteration 437 的四种参数重缩放由 381/384 提升为 384/384。被接受样例的 91 点有限扫描均未观察到越界；有限扫描不是证明或浮点认证。原型仍缺向外舍入的全链路误差包络、固定投影界、周期接缝、尖点/退化 Jacobian、带洞条件域及预算中断等覆盖，也没有产品曲面求值、网格构建、法线或拓扑验证能力；公开质量状态字段仍需设计审查。

**浮点下溢边界更新（Iteration 443）：** 在原型 `NormalAngleBound` 中，严格为正的曲率乘积可能下溢成 `0.0`，旧逻辑因此错误返回精确零法线误差。针对最小正 `Double` 曲率的回归已在修复前复现，并在修复后通过；完整 SpaceSurfacePrototype Release 为 28/28。实现对“正因子但运算结果为零”的已覆盖分支返回最小正 `Double`。这只堵住已证实的 false-zero 路径，不构成整个误差公式的向外舍入证明，文档中的实数条件界和 binary64 实现保证仍须区分。

**可执行实现顺序（设计提案，尚未获准实现公共契约）：**(1) 在 MathSemantics/FunctionDefinitions 已有所有权上冻结二维参数身份、三分量映射、有限闭参数域及共同/分量 Conditions；未确认的标量到高度图映射显式拒绝。(2) 定义内部二维 evaluator capability，返回三维点的成功/undefined/unknown/unsupported/cancelled 分类；值缓存键用请求身份与规范化参数坐标，绝不按 XYZ 合并拓扑顶点。(3) 定义网格候选和覆盖账本：参数域原子单元分类为 `included / excluded / undefined / unknown / unexecuted`；每个顶点含 `(u,v,S)`，三角形仅以候选局部索引连接已准入的参数邻接单元；保留外边界、洞边界、周期 seam 映射和候选版本。(4) 先实现均匀规则网格做解析基准，再实现 NVB closure 与 2:1 quadtree transition 两个内部策略，共用误差估计、缓存、预算、取消和输出验证。(5) 单元优先级以误差上界/目标误差比值；拓扑 closure 的全部新增单元与评价先预估并原子准入，否则保留合法部分网格和未执行账本，禁止悬挂边或跨洞补面。(6) `assess` 按目标分别检查位置/固定投影误差、法线、全域覆盖、边界/seam、三角形质量和拓扑；未知证据不能升级为 pass。任何公开 `SurfaceSamplingRequest/Result` 或精度状态枚举先提交架构审查，等待裁定后再实现接口。

**比较门槛：**同一解析曲面、误差定义和叶单元/求值预算下比较规则网格、NVB、quadtree；记录 closure 成本、三角形数、唯一参数节点数、E、边/面不一致数、最小角、法线误差和完整域账本。必要 fixtures 为平面（E=0）、双线性图（每三角分片误差可解析验证）、二次高度图（Hessian 上界）、局部高曲率脊线、周期 seam、孔洞/拒绝单元、退化 Jacobian 以及预算在 closure 中途耗尽。密集采样只作独立诊断。当前仓库仅有设计文件，没有 Space runtime source/test target；该计划不构成实现或性能证据。

**参考（只借鉴算法性质，不复制实现代码）：**二维 NVB 的形状正则和符合细化结论依赖兼容初始标记及 closure；参见 [Holst, Licht & Lyu, *Newest Vertex Bisection over General Triangular Meshes*](https://martinlicht.github.io/pdf/preprint.nvb.pdf)。一般三角剖分 closure 的代价/初始网格要求见 [Gantner et al., *Adaptive Mesh Refinement for Arbitrary Initial Triangulations*](https://link.springer.com/article/10.1007/s10208-025-09698-7)。此处未复制源代码；尚未选定实现许可证或依赖。

## 21. 第 53 轮曲面行为规格（全部 NOT_RUN）

P31–P48 补充曲线 P01–P30。假二维参数评价/子域端口先检验状态和完成顺序；真实误差与拓扑结论还需独立参考和 benchmark。

| ID | 输入与控制顺序 | 必须观察到 |
|---|---|---|
| P31 | 显式 `S(u,v)=(u,v,0)`、有限矩形域 | 方案记录二维参数身份、三分量映射、空间与边界政策 |
| P32 | 标量 `f(u,v)` 未给高度图映射 | 不自动令 f=z；要求明确映射或拒绝 |
| P33 | typed 隐式关系 `F(x,y,z)=0` 请求曲面 | 返回 unsupportedCapability，不以近零点乱连面 |
| P34 | 某分量 Condition 排除域内一条曲线 | 条件来源和洞/边界保留，不跨拒绝单元补面 |
| P35 | 共同 Condition 引外部参数，主分量不引用它 | 外部绑定进入固定方案，缺失时不默认零 |
| P36 | 所有采样顶点成功，中间单元连续性未分析 | 单元连接证据 unknown，不称完整曲面 |
| P37 | Jacobian 可能退化，提供者无法证明非退化 | 拓扑/法向相关性质 unknown，不用经验阈值改写 |
| P38 | 周期端点数值接近但缝合证据缺失 | 不自动合并 seam 或称封闭流形 |
| P39 | 两参数点映到同一三维坐标 | 保留参数身份，不按位置去重成同一拓扑顶点 |
| P40 | 取消或预算耗尽留下部分面片 | 未执行单元与已证实空域分开，候选标不完整 |
| P41 | 所有面片为空，但点值失败或没有预算 | assess 不返回“全域已证明无曲面” |
| P42 | 仅 V1 相机/误差度量变化，V2 源不变 | V1 请求重检，数学定义和 V2 不全局失效 |
| P43 | 预览允许洞，模型物化要求完整覆盖和拓扑 | 同候选预览可用、模型目标拒绝/unknown |
| P44 | 显示候选被导出为全域数学对象 | 缺覆盖/误差证据时拒绝或声明损失，不冒充完整 |
| P45 | Modeling 试图把候选面索引用作跨重建身份 | 明确索引只限本候选；建模身份另建映射 |
| P46 | Canvas 接收含 unknown 单元的面片 | 只绘明确连接，未知区域标缺口，不补面 |
| P47 | 低质量面片晚于高质量面片完成 | Sampling 不自行替换；目标规则与依据决定选择 |
| P48 | 依赖和公共值审计 | Sampling 不导入 Document/FunctionDefinitions/Canvas/Modeling/UI/GPU，证据仍为后端值 |

本节曲面规格尚未执行。假端通过不证明任何曲面算法已实现、拓扑性质真实成立，或该面片适合制造；曲面 request/result 与策略选择仍开放。D06 当前已验证的范围仅为前述有限域二维显式实曲线首片，不将其结论外推到曲面或其他 Sampling 任务。

2026-10-24 Iteration 264: request construction now reserves initial evaluation budget once per exactly equal `PiecewiseCurveBranch`, matching the scheduler's shared-session behavior. Distinct branches still each require their own initial coverage budget. This changes only validation of an existing public request value; it adds no public fields or methods. Shared-result work attribution remains as described in §6.2.

2026-10-22 isolated alias safeguard: if a flat midpoint estimate has no finite interval curvature enclosure and the remaining evaluation budget cannot reserve the off-center alias witnesses, the sampler preserves initial interval checks but returns an evaluation-budget stop instead of `completed`. The witnesses now also run at the depth cap, allowing an observed hidden deviation to produce a partial result. This protects a specific square-rooted periodic alias counterexample; it is not a universal anti-alias guarantee. The public quality-evidence proposal above remains held for architecture review.


2026-10-22 isolated scheduler experiment: after a finite off-center probe detects a hidden deviation in an otherwise flat interval, the internal candidate may reprioritize all pending unconditioned explicit intervals by finite interval `M h²/8` bounds. It falls back to the existing traversal if any pending interval lacks a finite bound. On one dyadic nested high-frequency fixture this reduced dense empirical error 59–62% at the same 2,000 refinements, but the output remained explicitly budget-exceeded. Opposite-curvature cases preserved geometry/status but showed no performance gain. This remains an isolated experiment rather than a general policy or strict public error guarantee; `SamplingProvenance` still lacks per-interval evidence levels. See Phase II Iteration 33 and the raw benchmark variants for exact scope.

2026-10-22 isolated product-cusp experiment: the internal interval analyzer can conditionally bound a top-level `sqrt(1+sin(g))*v` chord when `v` is C², using its value/first/second derivative enclosures and the cusp's root-safe Lipschitz bound. On one dyadically aliased 2048π modulation fixture, this changes a v18 budget-exceeded partial candidate into full parameter coverage with a conditional maximum chord bound below `.025`, at 2.89× median sampler time. The recognized grammar is intentionally narrow; evaluator agreement and sound outward interval arithmetic remain assumptions. No public evidence field/API was added; see Phase II Iteration 139 and `SAMPLING-MODEL.md`.

2026-10-22 isolated algorithm-v11 candidate: simple one-variable threshold Conditions can prove whole intervals rejected or admitted. Rejected intervals are skipped; local interval curvature may guide refinement only on intervals proved admitted; piecewise work ranking may use a conservative active interval. A faithful `x≥.2` fixture excluding a pole raised active-span coverage `.9375→.999985` and reduced the pole branch dense residual `.380305→.018375`, but median time rose 75.1%, 46 aggregate evaluations remained unused, and the boundary was still partial. Aggregate stop status now uses deterministic precedence across branches. This bounded candidate is not a public coverage/error-evidence contract and does not solve general Conditions, resumable scheduling, or arbitrary quality attestation; see Phase II Iteration 49.

2026-10-22 algorithm-v12 correction: conditioned requests now retain analytically detected affine pole breaks, filtered by a conservative active interval when supported. A 34-evaluation counterexample previously joined samples across `x=.1` because the conditioned path skipped pole analysis and exhausted its budget before probing the gap. V12 omits that false connection and returns the existing budget-exceeded status; one-point coverage on the pole's left remains omitted. This internal correction does not provide a general condition/domain coverage certificate; details are in Phase II Iteration 51.

### 实验分支注记：七段波瓣候选构造器（Iteration 170，尚未接入）

包内 `AffineCuspRootIsolation.sevenEdgeRootCellCandidate` 已实现受限的节点与条件插值界构造：仅识别仿射 `sqrt(1+sin(a*x+b))`，使用完整根包络和已认证的七段归一化模板。它显式返回完整根间单元的覆盖范围，不覆盖任务域两端残片，不执行请求、求值或取消调度。点数与根数有上限，数值/顺序/范围失败返回 nil。插值界不包含 evaluator 舍入误差。九配置独立映射及既有根隔离定向回归通过，证据见 SAMPLING-ITERATIONS.md Iteration 170。

该构造器未由 SamplingEngine 选择，当前生产 version 21 行为不变；现有曲率接受判据仍会细分许多模板边。接入前仍需处理边界片、额外 seed 节点、误差判据、预算与取消、同预算性能/精度对照。此注记记录实现现实，不批准公共曲面/误差证据接口或新的默认策略。

Iteration 171 补充：包内混合候选已能用既有均匀规划处理任务边界，仅替换完整波瓣；模板支持对父边内子区间查询条件界，额外初始节点可据此继承误差证据。三个相位完整域与 seed 回归通过，计划点数约 1.615 万，顶点加中点约 3.229 万次求值。它尚未接入 SamplingEngine 的预算/取消/continuation/接受路径，不能当作实际请求完成或性能收益。详见实验记录。


Iteration 172 更新：该混合候选已在实验分支接入现有请求执行路径，算法 provenance 版本升至 22。仅对无 viewport/domain condition 的精确仿射 `sqrt(1+sin(a*x+b))`，并且候选完整可行、同时满足预算且严格少于 uniform 点数时采用。仍执行 midpoint 求值；通过现有预算、取消和 continuation 路径。候选边界误差来自条件性根包络/凹性界，不是对任意 evaluator 浮点舍入的严格端到端认证。五个 4608π 相位的实验在迭代记录中报告，不代表其他曲线类型或通用策略。公共 midpoint deviation 证据字段语义未更改。复杂嵌套压力测试未获得专用优化；近极点式以 maximumSubdivisionDepth 返回 partial。完整套件与数据见 Iteration 172。

Iteration 187 更新：实验分支的内部候选允许对该相同仿射 cusp family 的无 Condition viewport 请求，把 pixel tolerance 向下转换为 world tolerance。仅当完整七边模板满足条件界与预算，且严格少于均匀根单元点数时，才采用 hybrid；计划不可用或不省点时 viewport 请求仍走既有 adaptive fallback。非-viewport 继续原 uniform-root planner。Phase 187 两相位 holdout 在 y-scale 8 下由 budget-exceeded/partial 转为 full coverage/completed；条件界和 scan 均低于 `.2 px`。中位耗时却比 fallback 高，故该路由记录为精度/覆盖和调用次数取舍，不是速度优化。算法 provenance 版本升至 23。评估仍条件性依赖区间外舍入、Expr/evaluator 一致性，公共质量证据仍是 midpoint estimate；详见 `SAMPLING-ITERATIONS.md` 和 `SAMPLING-BENCHMARK.md`。


### 2026-10-23 coverage-scope counterexample (Iteration 212; proposal remains unapproved)

For `y=x`, requested domain `[-1,1]`, and condition `x≥1/2`, a condition capability that returns unknown on `[1/2,5/8)` yields status `partial(unresolvedCondition)`, an emitted connected span `.375`, and observed midpoint deviation `0`. The span is `.1875` of the requested interval and `.75` of the admissible interval `[1/2,1]`. The result correctly avoids `completed`, but public fields do not encode interval coverage or attach the observed-error estimate to its covered-output scope. This is a concrete case for the typed partition and scoped error-evidence proposal above. Do not change public API until architecture review; keep execution status separate from target-quality assessment.


2026-10-23 implementation note (Iteration 214): the internal sampler skips only a direct `x≥c` / `x≤c` cell when the exact rational threshold is exactly representable as binary64 at that cell endpoint (power-of-two denominator and at most 53 odd-significand bits), proving the open excluded side. Both boundary orientations and nonrepresentable-threshold fallback are tested. This removes false max-depth partial status on the simple `x≥0`, `y=x` fixture without changing public result fields. It does not replace the proposed interval coverage ledger or make pointwise condition evidence an interval certificate; typed condition/evaluator agreement remains assumed. See `SAMPLING-ITERATIONS.md` Iteration 214.


2026-10-23 Iteration 215 adds a deep exact-rational boundary regression for `(2^50+1)/2^52`, reached at subdivision depth 50. The typed comparison guard recognizes the exact binary64 rational without loosening generic outward interval proofs; non-dyadic `1/3` remains on the conservative path. The API coverage ledger proposal and its architecture-review gate are unchanged.


2026-10-23 Iteration 240 implementation note: affine cusp root isolation, root seeding, and per-chord cusp bounds now remain eligible when the existing prover establishes the optional domain condition across the complete request interval. Pointwise condition evaluation is still performed and charged. On `sqrt(1+sin(32πx))` with redundant `x≥0`, this avoids generic over-refinement and returns full coverage at a recomputed conditional bound `.0241000` under `.025`; the same-condition baseline exhausted 4,096 evaluations with partial coverage. This remains conditional on root-enclosure/template correctness and Expr/evaluator/condition agreement, does not alter public midpoint evidence or status semantics, and does not prove arbitrary conditioned domains. Reproduction and raw results are in `SAMPLING-ITERATIONS.md` Iteration 240.

2026-10-23 Iteration 241 polar alias safeguard: the internal range-envelope scan now considers `r(θ)` using the endpoint radii of the Cartesian samples as an alias-risk trigger. On `sqrt(1+sin(2π·32θ))` over `[0,1]`, this avoids the baseline's false `.completed` with approximately unit chord error and instead exhausts the configured 2,000 subdivision budget (2,017 output points, 2,957 evaluations). It is not a Cartesian chord bound and the candidate is expensive; do not infer general polar certification. Full evidence and limits are recorded in Iteration 241.

2026-10-24 Iteration 293: if an adaptive interval's endpoints are adjacent binary64 values, the sampler may close it without a representable midpoint only when a recognized affine `sqrt(1+sin(kx+φ))` expression has complete cusp-root enclosures and the existing root-aware chord theorem bounds the interval within the active world/pixel tolerance; optional domain conditions must be proven across the full request. Other cases retain `partial(floatingPointResolution)`. A 27-cell phase/frequency/quality matrix changed two standard-quality aligned-phase results from partial to completed with unchanged samples, evaluator counts and scan errors. This does not certify arbitrary evaluator agreement or add public quality evidence. See `SAMPLING-ITERATIONS.md` Iteration 293.

2026-10-23 Iteration 243 implementation update: the internal adaptive strategy recognizes polar `r(θ)=sqrt(1+sin(aθ+b))`, reuses samples already inside isolated cusp-root enclosures, and applies a conditional vector C² chord bound on root-free cores plus explicit root-tail allowances. If all initial chord bounds are available, the existing curvature-priority queue refines only over-tolerance cells. On the Iteration 241 adversarial fixture, this changed a 2,000-refinement budget stop into full-span completion at 449 points/449 evaluations, with independent test-side bound `.015641` under `.025`; a three-frequency/phase holdout and viewport-pixel case also passed. This bound assumes sound complete roots and Expr/evaluator agreement, omits explicit floating evaluator error, and is not exposed through public provenance. It does not extend to arbitrary polar expressions or change `.completed` semantics. Details and raw validation are recorded under Iteration 243.

2026-10-24 Iteration 290: the internal parametric alias-risk path now compares sound coordinate value ranges with each endpoint chord's coordinate range, combines axes in the request metric, and triggers subdivision when this conservative envelope exceeds tolerance. A missing coordinate range is treated as unresolved risk; partial axis evidence is not combined as if it bounded the full vector. This remains a refinement trigger, not a public error certificate, and does not prove coverage of partially defined cells. The interval Jet analyzer also recognizes `sqrt(g²)=±g` for globally signed forms `1−cos(phase)` / `cos(phase)−1` under exact nonzero rational scaling and negation; the global sign proof makes the identity valid at zeros and lets supported smooth cases use the corresponding interval curvature bound. The parametric false-completion regression and limitations are recorded in Phase II Iteration 290. Provenance algorithm version is 26. Public quality evidence remains midpoint-estimate-only and the coverage/evidence API proposal remains held for architecture review.

2026-10-24 Iteration 291: the polar alias-risk path now constructs `x(θ)=r(θ)cosθ` and `y(θ)=r(θ)sinθ` expressions and compares their interval images with endpoint chord ranges in the request metric. Missing coordinate range evidence preserves unresolved-risk scheduling. This closes a radial-hull alias case for `r=.12√((1+cos(8θ))²)`; the range trigger remains internal evidence and is not a certified public error or domain-coverage result. The interval Jet sign recognizer now also treats `1+cos(phase)` / `cos(phase)+1` as globally nonnegative, allowing the exact identity `√(g²)=g`. The regression and fixture-local performance/error tradeoff are documented under Phase II Iteration 291. Provenance algorithm version is 27; no public API changed.

2026-10-24 Iteration 292: when equal-cost piecewise branches also tie in covered span and observed midpoint error, the continuation remainder scheduler now compares lexicographic bit patterns of already emitted `(parameter,x,y)` samples before withholding a sub-group remainder. This preserves permutation-invariant allocation for four same-named, identity-distinct `sin(c*x)` branches at caps 69–72 and consumes 1–3 calls that the pre-change scheduler left idle. The tie-break uses cached geometry only, adds no evaluator work and does not certify branch difficulty; identical observed geometry can still leave an indivisible remainder unresolved. Provenance algorithm version is 28. No public type changed; a broader stable identity contract remains an architecture question.


2026-10-24 Iteration 300 implementation note: explicit curve interval analysis now treats possible undefined values from square roots, division by zero, and domain-sensitive powers as a subdivision risk separate from geometric error. An outward enclosure that cannot prove the operation real-defined throughout the cell cannot be bypassed by a small-amplitude chord envelope. Unresolved cells at the depth cap break the connection and return partial. This is conservative refinement evidence, conditional on Expr/evaluator agreement and sound interval arithmetic; interval dependency loss may produce false risk. Provenance version is 34 because result status/topology can change. The public result still has no enumerated coverage ledger or scoped global quality assessment; neither that contract nor Space surface APIs were changed.

2026-10-24 Iteration 316: the internal nested-trigonometric uniform planner saturates its budget-plus-seed loop limit when integer addition overflows instead of trapping on a valid very large request budget. An `Int.max` subdivision/evaluation regression and the full Sampling Release suite (143/143) passed. This is integer-safety evidence only; it does not change the public budget contract or add a quality/performance claim.

2026-10-24 Iteration 317: for eligible unconditioned, everywhere-defined top-level nested sine/cosine curves, the internal planner may use a separate interval second-derivative bound per initial seed cell and form a piecewise-uniform mesh. It chooses the local sufficient counts from `n_j=ceil(Δ_j sqrt(M_j/(8ε)))`, verifies the maximum outward-rounded chord bound, and selects this mesh only when it is smaller than the global-maximum-curvature plan and fits evaluation, subdivision and depth budgets. Otherwise the existing strategy remains. On `sin(512πx⁴)` the route used 4,076 evaluations and full coverage versus the previous 4,694-call adaptive fallback; dense scan was `.024814` and emitted-edge bound `.024941` under `.025`. The 21-sample median changed `5.739→.853 ms` in a non-process-isolated fixture comparison; do not generalize that timing. This remains conditional on sound interval bounds and Expr/evaluator agreement and does not alter the public evidence API.

### Curvature plan selection experiment (Iteration 319)

When an explicit curve has a sound interval second-derivative enclosure, the sampler can compare a per-seed-cell uniform mesh with a recursive midpoint curvature mesh and select the feasible plan with fewer new vertices. Both use the conditional linear interpolation bound `M h²/8`. The selector improves the constructed endpoint phase-alias case (`sin(8πx^256+π/2)`: 96 rather than 933 emitted points) while preserving the local-uniform advantage on `sin(512πx⁴)` (4,076 rather than 4,694). This remains conditional on symbolic/evaluator agreement and does not certify arbitrary opaque evaluators; see the Iteration 314 finite-query limitation and Iteration 319 raw validation logs.

2026-10-24 Iteration 323 broadens this internal planner's eligibility to an exact numeric constant multiplied on either side of a nested sine/cosine expression. The interval curvature bound is computed on the full scaled expression, so the constant's magnitude participates in `M_j`; the route still requires an unconditioned, finite, defined expression and non-affine trig argument. A fixed-shape amplitude sweep matched the independently computed per-seed sufficient mesh at five amplitudes and passed scan/interval checks. It changes no public API or quality/status meaning; see `SAMPLING-ITERATIONS.md` Iteration 323.

2026-10-27 Iteration 597 note: the open-interior rejection proof now recurses through conjunctions and may stop refining cells rejected by any conjunct; Iteration 596 showed equivalent threshold conjunction syntax otherwise reached the depth cap despite full coverage. This restores completion and reduces work on the tested fixture. Provenance advances 44 to 45. See the Iteration 597 experiment record.

2026-10-27 Iteration 596 note: for conditions whose one-variable threshold conjunction yields a conservative contiguous active interval, initial seed placement is restricted to that interval; pointwise evaluator checks remain authoritative and unsupported/disconnected conditions retain full-domain seeding. Because output point sets and eligible-domain coverage can change, provenance advances 43 to 44. This remains an internal adaptive-seeding strategy; no public request/result contract changed. Reproduction, evidence and limitations are in the Iteration 596 research record.


2026-10-27 Iteration 633：对显式 `sqrt(affine(x))`，仅当仿射根可精确表示、终止相邻浮点单元位于根号实数域、两端 evaluator 点均为有限非负值，且调用者条件可在该单元内证明成立时，使用精确实数插值界 `(y₁−y₀)²/[4(y₀+y₁)]` 判断无中点终端弦是否满足容限。该局部处理使 `sqrt(x−39/128)` 与 `sqrt(39/128−x)` 在选定 fixture 上恢复边界连接和完整参数覆盖；非二进制根 `3/10` 仍 fail closed。界依赖 Expr/evaluator 对应及 Binary64 端点值，不是舍入方向机器证书，也不改变公开质量证据或覆盖 API。候选影响输出拓扑，故 algorithm provenance 从 45 升至 46；证据与适用边界见根目录 `SAMPLING-ITERATIONS.md` Iteration 633。


2026-10-27 Iteration 647：识别 `c·sqrt((m x+b)^3)` 时允许 exact numeric coefficient 出现在 multiplication 任一侧；其余 exponent、affine base、exact root representation 与定义侧门控保持不变。右系数等价 AST 的三档质量 holdout 从 floating-point partial 恢复为完整覆盖，解析弦误差均低于目标；输出/状态会改变，因此 sampler provenance 从 46 升至 47。该证据仅覆盖此乘法次序变体，不进行一般表达式规范化，也不认证 evaluator 舍入。详见 `SAMPLING-ITERATIONS.md` Iteration 647。

### Shared curve/surface contract proposal (2026-10-28)

`Shared-Sampling-Contract-Design.md` records the current cross-dimensional proposal and its readiness verdict. Shared semantics are limited to immutable basis, coverage, evidence strength, execution/quality separation, resource/cancellation reporting and provenance. Curve and surface requests, view metrics, geometry payloads and algorithms remain dimension-specific. The internal review deems the work **ready to inform a restricted public API design**, but not implementation, migration, or freeze: the supported coverage subset, conditional evidence premises, Plane's incomplete local results, Space embedding boundary, and cooperative/unmeasured budgets must remain explicit. No runtime or SpaceFeature integration is implied.
