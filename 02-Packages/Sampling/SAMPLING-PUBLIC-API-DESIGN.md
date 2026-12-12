# Sampling 受限公共 API 设计案

**状态：** Curve/PiecewiseCurve 首片已在实验分支按受限范围实现；不是 API 冻结，也未接入产品。
**适用分支：** `nightcreek/sampling-autonomous-optimization`。
**依据：** D06/D07 当前决策状态、Sampling/PlaneFeature 源码、`Shared-Sampling-Contract-Design.md`、`SamplingContractPrototype` 和独立类型原型。
**边界：** 本文同时记录设计与首片实现。正式 Sampling 增加并行契约值类型及旧结果降级映射；未改 Plane 调用路径、算法策略、SpaceFeature 或 D06/D07。

实现清单与本版限制见 [`SAMPLING-CURVE-CONTRACT-IMPLEMENTATION.md`](SAMPLING-CURVE-CONTRACT-IMPLEMENTATION.md)。

## 1. 决策摘要

建议采用**一个公开执行权威，按数学对象使用名义类型分开的请求与结果**。Sampling 保留 `SamplingEngine.sample` 作为入口；算法注册、细分队列和策略选择继续隐藏在 Sampling 包内。共享语义限于不可变请求身份、评估器身份、预算/取消、覆盖分类、证据强度、执行结果和 provenance。曲线与曲面各自保留域、质量目标和几何输出，不以 `AnyGeometry` 或擦除类型合并。

这是**有条件通过进入正式 API 实施设计**，不是实施许可或 API 冻结。设计能准确表达已验证的有限语义子集；Plane 当前结果不能无损适配到完整覆盖账本，Space 仍是实验原型。因此正式实现应按本文的迁移门槛分步推进，并另行确认实现范围。

## 2. 现状和不可改变的架构事实

- 当前公开 facade 已是 `SamplingEngine.sample`，收单曲线与分段曲线请求；`AdaptiveCurveSampler` 及策略内部化。D07 要求少量统一入口，不要求每个维度共用擦除后的几何结果。
- 当前正式 runtime 仅有曲线请求/结果。Plane 已支持显式、参数、极坐标、分段曲线和 viewport-pixel 估计路径；调用方仍持有 freshness/current-request 仲裁权。
- 当前 `CurveSamplingResult` 的 midpoint deviation 是有限观测值，不是区间上确界。结果也没有逐区间覆盖账本和逐段证据，不能回推未输出区间的状态。
- Space 的 uniform、quadtree、NVB 在 `Experiments/SpaceSurfacePrototype`，不是正式 Sampling API 或 SpaceFeature。局部误差和局部网格有效性不证明曲面映射全局单射；Iteration 740 的折叠参数化反例确认全局嵌入必须单独验证。
- D06 仍为显式实曲线纵切验证状态；D07 冻结的是职责、入口和依赖方向原则，不是具体公共类型/ABI。本设计不更改决策表中的任何状态或范围。

## 3. API 组织选择

| 组织方案 | 决定 | 理由 |
|---|---|---|
| 单一维度擦除的 `SamplingRequest` / `SamplingResult`，以 `AnyGeometry` 装载曲线和网格 | 拒绝 | 会把参数区间与二维参数区域、连续曲线段与三角网格、屏幕弦误差与投影三角误差混在运行时分支；类型检查无法阻止维度错误。 |
| Plane 与 Space 各自维护采样门面、状态和 evidence 语义 | 拒绝 | 覆盖、终止、证据等级和 provenance 会漂移；消费者难以一致解释 `completed` 与质量。 |
| `SamplingEngine` 单一 authority，`Curve` / `PiecewiseCurve` / `Surface` 名义请求与结果，有限共享语义 | **采纳** | 符合 D07 单一入口和隐藏策略原则，同时保留数学对象差异与调用点的编译期约束。 |
| 泛型 `SamplingRequest<Domain, Geometry>` + associated-type trait 算法协议 | 暂不采用 | 对当前两个维度增加协议/泛型约束和包外扩展压力；没有测量或消费者需求证明优于少数重载。可在新维度真实出现时重新评审。 |

## 4. 候选调用点与签名

以下为**设计级 Swift 形状**，不代表冻结的名称、访问级别或 ABI。使用现有 MathSemantics 的 `Expr`、`Symbol`、`Condition`，不引入第二套公式或条件 AST。

```swift
public enum SamplingEngine {
    public static func sample(
        _ request: CurveSamplingRequest,
        using evaluator: CurveEvaluationCapability,
        cancellation: SamplingCancellation = .none
    ) -> CurveSamplingResult

    public static func sample(
        _ request: PiecewiseCurveSamplingRequest,
        using evaluator: CurveEvaluationCapability,
        cancellation: SamplingCancellation = .none
    ) -> PiecewiseCurveSamplingResult

    public static func sample(
        _ request: SurfaceSamplingRequest,
        using evaluator: SurfaceEvaluationCapability,
        cancellation: SamplingCancellation = .none
    ) -> SurfaceSamplingResult
}
```

建议的请求结构（略去存储细节与校验错误）：

```swift
struct SamplingSourceBasis { let identity: UUID; let revision: UInt64 }
struct SamplingEvaluatorBasis { let identity: UUID; let revision: UInt64; let method: SamplingMethodID }
struct SamplingCoordinateFrameID: Hashable { let rawValue: UUID }
struct SamplingViewSnapshotID: Hashable { let rawValue: UUID }
struct SamplingDistanceTarget { let maximumError: Double; let frame: SamplingCoordinateFrameID }
struct SamplingParameterInterval { let lowerBound: Double; let upperBound: Double }
struct SamplingParameterRectangle { let u: SamplingParameterInterval; let v: SamplingParameterInterval }

enum CurveSamplingDefinition {
    case explicit(y: Expr)
    case parametric(x: Expr, y: Expr)
    case polar(radius: Expr) // 参数是以 radians 计的 θ
}

struct CurveSamplingRequest {
    let source: SamplingSourceBasis
    let definition: CurveSamplingDefinition
    let parameter: Symbol
    let domain: SamplingParameterInterval
    let condition: Condition? // nil 仍是明确的请求语义
    let goals: [CurveQualityGoal]
    let limits: SamplingLimits
}
struct PiecewiseCurveSamplingRequest {
    let source: SamplingSourceBasis
    let branches: [CurveBranchRequest] // 各 branch 有独立定义域/条件；一个总预算
    let goals: [CurveQualityGoal]
    let limits: SamplingLimits
}
struct SurfaceSamplingRequest {
    let source: SamplingSourceBasis
    let x: Expr; let y: Expr; let z: Expr
    let u: Symbol; let v: Symbol
    let domain: SamplingParameterRectangle
    let positionTarget: SamplingDistanceTarget
    let maximumNormalAngleRadians: Double?
    let limits: SamplingLimits
}
```

### 4.1 评估能力与请求身份

求值能力只定义数值调用边界，不授予证据可信度。概念上，曲线 evaluator 评估一个参数点及可选条件；曲面 evaluator 返回 `(x,y,z)`，并可选实现独立的局部分析提供者。Pointwise condition 只报告点观测；它不能证明整个区间/单元满足条件。result provenance 同时记录 source basis、evaluator basis、完整质量目标、策略标识/版本和所使用的分析方法。Plane 继续比较请求和 evaluator basis 来拒绝过期候选；Sampling 不提供 `isCurrent`。

### 4.2 质量目标

- Curve v1：对象/世界坐标位置误差；以及当前 2D viewport 的像素弦偏差。像素目标必须引用不可变 viewport/projection snapshot identity。单位、度量空间和目标值同属目标身份。
- Surface v1：参数化对象空间位置误差和可选法线角误差，分开评价。Normal goal 的缺失或退化处应为 unknown；position bound 不推导 normal bound。
- Surface screen-space goal 暂不进入 v1 候选 API：必须先定义相机快照、投影、裁剪/近裁剪面与退化三角形行为；不能重用 Curve 的二维 viewport。
- 所有目标单独产出 `.meets`、`.doesNotMeet` 或 `.unknown`。不得以一个聚合误差数字掩盖目标之间差异。

世界坐标目标必须携带 source owner 提供的坐标系 identity；像素目标绑定不可变 view snapshot identity。不能把不同 frame 或 view revision 的误差值直接比较。曲线 `worldDistance(frame:)` 与 `screenPixels(view:)` 应是关联值不同的 metric case，避免通过 optional 字段组合出无效状态。上面的简化 `CurveQualityGoal` 只展示目标概念；正式签名需执行这一约束。

### 4.3 输出、覆盖和证据

```swift
enum SamplingExecutionOutcome { case completed, budgetLimited, cancelled, unsupported, failed }
enum SamplingCoverageDisposition {
    case covered(evidence: [SamplingEvidenceID])
    case excluded(evidence: [SamplingEvidenceID])
    case knownUndefined(evidence: [SamplingEvidenceID])
    case unknown(reason: SamplingCoverageReason)
    case unexecuted(reason: SamplingCoverageReason)
}
enum SamplingCoverageReason { case unsupported, noSourceCoverageRecord, conditionUnknown, singularity, depthLimit, floatingPointResolution, budget, cancelled }
enum SamplingEvidenceStrength { case finiteDiagnostic, conditionalMathematicalBound, endToEndValidated, unavailable }
enum SamplingGoalAssessment { case meets, doesNotMeet, unknown }

struct CurveSample { let parameter: Double; let x: Double; let y: Double }
struct CurveSegment { let samples: [CurveSample] } // segment 边界显式断开
struct SamplingPoint3 { let x: Double; let y: Double; let z: Double }
struct SurfaceSample { let u: Double; let v: Double; let position: SamplingPoint3 }
struct SurfaceTriangle { let a: Int; let b: Int; let c: Int }
enum SurfaceParameterCell { case rectangle(...); case triangle(...) }
```

公共结果须同时保留：geometry、coverage ledger、evidence/provenance、diagnostics、execution outcome、各目标 assessment 和工作计数。对曲线，coverage 原子区分参数 cut 上的 point strata 与其间 open spans；否则跳跃点或边界条件会被“端点都采到”掩盖。对曲面，coverage region 保留实际 rectangle/triangle 形状与 hanging-edge 分割；NVB 的三角单元不能矩形化。顶点保留参数对应，面索引引用 vertices。Topology coverage 与 mesh diagnostics 分开；local mesh validity 不能推出 global embedding。

`.completed` 只表示队列按实现终止条件处理完，不能代表覆盖完整或质量达标。预算停止/取消时保留已知几何，剩余域写作 `.unexecuted`；已发现但无法分类的区域为 `.unknown`。无状态证据时不得把 gap 变成相邻点连接线。

Evidence 必须明确空间范围、指标/单位、强度、方法和前提。finite scan 是诊断；conditional bound 列出正则性、导数/区间 enclosure、插值规则和算术前提；end-to-end 才要求 evaluator 与 Binary64 舍入链也经独立验证。对外 API 的初版可以不提供 `.endToEndValidated` 的构造权；只允许 Sampling 内被审阅的 provider 发出受限证据，consumer assessment owner 再以精确 provider revision/method allowlist 审核来源。禁止任意调用者把一个 `Double` 标成证明。

## 5. 限制、取消和错误行为

- v1 对 `evaluationCalls`、`refinementUnits`、`maximumDepth`、`outputElements` 做 sampler 边界上的保守 reserve；无法 reserve 时停止并留下未执行区域。
- 同步且不可中断的 evaluator 调用使取消为协作式；检查点间可完成当前不可分割操作。API 不承诺严格取消延迟。
- v1 不提供严格 wall-clock deadline 或 peak-memory 限制，因为 evaluator/runtime 当前不能强制执行。可以在 metrics 中报告实测耗时/进程峰值，但不伪装为采样器硬上限。
- 无效域、重复/冲突 metric、越界索引、非有限目标、无法表示的拓扑应返回明确 invalid request 或失败结果，不创建伪造 coverage。unsupported 必须保持可见并 fail closed。
- 不增加 public strategy selector、算法类型注册表、Bridge facade、`prepare/assess` 多入口。策略基于目标、域、预算和已验证能力在 Sampling 内选择，选择结果记入 provenance。

## 6. v1 支持边界

| 类型 | 可纳入提案 | 明确不承诺 |
|---|---|---|
| Plane explicit / parametric / polar | 独立参数与坐标映射、参数保留、分段连接、屏幕/世界目标分开 | 对任意点值 evaluator 的全域误差证明；有限点 condition 观测等价于 interval classification |
| Plane piecewise | branch-specific domains/conditions、总预算、branch 之间绝不隐式连接 | 仅凭端点相邻推断跨 branch 连续 |
| Space parameter surface | 初始参数域为完整矩形；输出 conforming triangle mesh；coverage ledger 可保留完整矩形/三角 cell | holes、任意曲边裁剪、隐式域、T-junction 凭采样点猜测修补、全局单射/无自交、已实现外的新空间曲线类型 |
| Surface normals / screen | 法线是独立可选目标；unknown 合法 | 屏幕投影误差尚无完整裁剪契约，首版不提供；仅位置误差不承诺法线 |
| 隐式曲线/曲面 | 仅若仓库已有正式实现再另行纳入评审 | 不因本方案自动新增隐式 API |

完整矩形 surface coverage 是受限拓扑子集：由已验证的边界/面积/连通性证明覆盖参数矩形；它不证明三维像的全局嵌入。带 excluded/undefined region 的表面 partition 需额外、经验证的 region classifier 和覆盖证明，不能把 prototype 的 full-square 证书延伸成任意 domain 证明。

## 7. 兼容策略与版本治理

建议采用**单向能力适配 + 暂时双读**，不做“看似 lossless”的旧结果升级。现有类型保留到消费者完成迁移，禁止让旧 adapter 伪造新保证。详细逐消费者表与序列见 [`SAMPLING-COMPATIBILITY-MIGRATION.md`](SAMPLING-COMPATIBILITY-MIGRATION.md)。

候选 result 从 v1 起应 immutable、带显式 request/evaluator basis 和 provenance。初期不承诺 ABI 稳定；若 Sampling 是跨包源码依赖，则以 additive source compatibility 为主：旧重载/初始化器保留过渡期，deprecated 后在下一次批准的 breaking window 删除。任何 result 改字段、状态语义、连接规则或 metric 单位均视为语义兼容审查事项，即使 Swift 源码仍能编译。

## 8. 进入正式实现前置条件

1. 批准调用者所需的 v1 数据布局、命名、错误类型及是否需要 `Sendable`/Codable；本案只固定语义方向。
2. Plane producer 明确每个输出 segment 的 parameter span、gap disposition、连接依据和对应 evidence；旧 point/midpoint result 只能降级映射。
3. evaluator/provider 与 expression 的对应关系、revision 稳定性及可信 provider allowlist 由 owner 确认；Sampling 本身不能认证闭包实现。
4. 定义可实现且可验证的曲线 coverage partition、surface cell complex 与 mesh 验证接口；对任意 surface domain 不支持时明确拒绝。
5. 对 `completed`、质量 assessment、budget reserve、取消后未执行区的每类状态建立生产实现测试，再由 Plane 调用者验证 stale candidate 拒绝。
6. Surface 实现需另设独立 work item/授权：审查 evaluator 入口、参数顶点和共享边一致性、法线定义、global embedding status、内存/取消和 SpaceFeature 接线范围。
7. 由正式架构责任人对 D06 是否扩展到 parametric/polar/piecewise 与 surface 单独作决定。D06 的当前验证边界不能由 API 提案悄然改写；D07 当前原则无需为本提案修改。

## 9. 研究依据和来源

算法/语义不是从外部代码拷贝。设计采用仓库实验得到的覆盖账本、条件界与未知状态证据，并结合下列公开研究的有限概念背景。未复制书籍/论文中的代码或伪代码，因此没有引入第三方源代码或其许可条款。

- Luiz Henrique de Figueiredo, “Adaptive Sampling of Parametric Curves,” *Graphics Gems V* (1995), pp. 173–178, [DOI 10.1016/B978-0-12-543457-7.50032-2](https://doi.org/10.1016/B978-0-12-543457-7.50032-2)：按局部曲率调整参数采样密度；作为自适应采样动机，不足以证明任意嵌套函数或黑盒 evaluator 的误差。
- Luiz Velho & Luiz Henrique de Figueiredo, “Optimal Adaptive Polygonal Approximation of Parametric Surfaces,” SIBGRAPI 1996, pp. 127–134, [作者/会议摘要页](https://www.visgraf.impa.br/sibgrapi96/trabs/abst/a04.html)：以参数域 simplicial subdivision 处理曲面，并在细分前协调边采样以避免裂缝；本设计据此保留参数 cell 形状及共享边要求，不复制其算法。
- T. Hickey, Q. Ju & M. H. van Emden, “Interval arithmetic: From principles to implementation,” *Journal of the ACM* 48(5), 1038–1068 (2001), [DOI 10.1145/502102.502106](https://doi.org/10.1145/502102.502106)：IEEE 754 endpoint 操作的 sound enclosure 背景；本案因此把“导数界前提”与完整浮点路径验证分开，不声称 prototype 已实现 directed-rounding proof。
- Christoph Buchenau & Michael Guthe, “Real-Time Curvature-aware Re-Parametrization and Tessellation of Bézier Surfaces,” VMV 2021, [会议论文页](https://vmv2021.inf.tu-dresden.de/paper-real-time-curvature-aware-re-parametrization-and-tessellation-of-bezier-surfaces/)：展示曲率变化导致均匀细分过度采样的动机，属于特定 Bézier patch 与渲染目标的研究结果，不直接外推到 eMathica 的所有曲面。
- Jos Stam, “Exact Evaluation of Catmull-Clark Subdivision Surfaces at Arbitrary Parameter Values,” SIGGRAPH 1998, pp. 395–404, [DOI 10.1145/280814.280945](https://doi.org/10.1145/280814.280945)：仅作为 subdivision surface 可按参数评估的背景；不纳入当前支持类型。
- eMathica 内部证据与局限：`Shared-Sampling-Contract-Design.md`、`Experiments/SamplingContractPrototype/SAMPLING-CONTRACT-PROTOTYPE-REPORT.md`、`SAMPLING-FINAL-REPORT.md`、Iteration 740。内部研究数据比通用算法声称优先；没有把任何经验模型宣称为普适定理。

## 10. 审查结论

**Conditional Pass — 受限公共 API 设计与 Curve/PiecewiseCurve 并行契约首片。** 本实验分支已落实 curve-only 名义请求、按 branch 的点/开区间覆盖账本、诊断证据、保守质量评估、预算/协作取消语义和旧结果降级适配。此实现不是算法生产路径：它没有新的 `SamplingEngine.sample` 重载，旧 Plane 调用保持原样；目前也没有受审阅的 conditional-bound producer，因此 quality assessment 不会返回 `.meets`。Surface/Space、D06/D07、API/ABI 冻结和产品接线仍在范围外。详见 [`SAMPLING-ARCHITECTURE-REVIEW.md`](SAMPLING-ARCHITECTURE-REVIEW.md) 与实现记录。
