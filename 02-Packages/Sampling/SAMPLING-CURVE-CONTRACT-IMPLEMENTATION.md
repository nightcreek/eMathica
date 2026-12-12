# Curve / PiecewiseCurve Producer 原生覆盖接入记录

**分支：** `nightcreek/sampling-autonomous-optimization`

**状态：** 正式 Sampling Producer 已接入受限 Curve/PiecewiseCurve contract。Plane 仍未迁移。

**范围：** 复用现有 sampler 的并行 contract 执行入口、Producer trace、coverage/evidence 组装与质量 assessment；不改变采样策略、旧 Plane 调用路径、Surface/SpaceFeature 或 D06/D07 状态。

## 已实现结构

- `CurveSamplingContractRequest` 包装现有 `CurveSamplingRequest`，附加稳定 evaluator identity/revision/method 和按目标身份区分的 world-distance 或 snapshot-bound screen-pixel 目标。
- `PiecewiseCurveSamplingContractRequest` 对请求中的每个现有 branch 增加稳定 ID，构造时校验数量、顺序和 branch 内容，禁止重复 branch/target ID 与重复 metric。
- `CurveParameterPartition` 将有限参数域切分为交替 singleton point / open-span atoms。`CurveCoverageLedger` 按 branch 持有逐 atom disposition，区分 covered、excluded、known-undefined、unknown 与 unexecuted。
- `CurveSamplingEvidence` 的外部构造仅接受有限非负 observation；Producer 内部可发出 `.conditionalMathematicalBound`。证据记录明确包含 evaluator-expression 对应假设、受限分析器前提及非端到端 Binary64 认证说明，consumer 不能自行构造高等级证据。
- `CurveSamplingQualityEvaluator` 只有在完整覆盖、metric/context 匹配、所需证据强度满足目标且所有 open atom 都有足够小的界时才返回 `meets`。任何已见超限诊断或冲突界均可阻止 meets；只含有限观测或条件界而目标要求端到端认证时返回 unknown。
- `CurveSamplingExecutionControl` 复用现有预算和 `SamplingCancellation`。其预算快照标明 evaluator calls/refinements/depth；output-element、内存、墙钟限制不声称已被旧执行器强制。
- `CurveSamplingLegacyAdapter` 和 piecewise 对应映射保留 legacy result，校验 source request、evaluator revision 与 method，标记 mapping `.lossy`。legacy schema 没有 evaluator UUID，所以适配器不能验证 UUID 与旧 closure 的对应关系；该 identity 仍是 caller attestation。只把可定位且坐标有限的采样点列作 covered point；open spans 仍 unknown。旧 `.completed` 只映射到执行结果，不转成 coverage 或 quality guarantee。

## 兼容和边界

契约 API 与旧模型并存。新增 `SamplingEngine.sample` overload 将 branch ID 传入同一 `AdaptiveCurveSampler`，仅该路径创建并沿 continuation 保存 Producer trace；旧 overload 不启用 trace，旧结果相等性和几何输出不包含 trace。Producer 在掌握事实的位置记录有效 span、可证明排除/未定义 span、点 disposition、实际 emitted parameter/break、有限中点观测、受限条件弦界及未执行队列。Adapter 根据 trace 端点构造点/open-span partition，不从最终 vertices 猜测覆盖；没有匹配事实的 atom 保留 unknown，取消/待处理工作映射为 unexecuted。重叠 span 事件 fail-closed 为 unknown。Piecewise 使用 branch ID 索引原始 branch result，去重执行仍保留零额外 evaluation 的真实计数。

受限条件界只在现有可识别分析路径产生，且证据强度不是 end-to-end validated。evaluator UUID/revision/method 与 closure 的对应仍是调用者提供的来源一致性假设，无法由 Sampling 独立认证。屏幕目标仍绑定消费者提供的 view snapshot；本接入不改变 Plane consumer 或 freshness 边界。Piecewise branch 的 ledger 始终分开，不推断 branch 之间连续性。

## 后续 producer / Plane 迁移建议

1. **已完成：** 原生 producer span/event trace、point/open-span ledger、受限 conditional evidence、unknown/unexecuted 保守处理及 branch identity 接入。
2. **下一步独立评审：** Plane 以 shadow mode 并行读取 contract result，核对 basis freshness、branch ID、segment 几何与 gap 不连线；新格式证据不能用于旧几何没有覆盖记录的区域。
3. Plane 单一 freshness/acceptance 边界、保存/重开与旧投影策略仍是独立迁移门槛；本提交不切换 consumer。

## 性能成本（本地 Debug，2026-10-28）

`SamplingProducerCostBenchmarkTests.swift` 对 `x²` 高质量请求交替测量 41 次；它测量同步采样和结果组装，不测完整产品交互或峰值 RSS。优化前最近基线：Legacy P50/P95 `0.0943/0.1047 ms`，原生 trace 采样 `0.0989/0.1056 ms`，ledger 组装 `0.0838/0.0949 ms`，assessment `0.0334/0.0415 ms`，完整 contract `0.2263/0.2459 ms`。优化后两次运行 ledger 组装 P50 为 `0.0627 ms` 与 `0.0593 ms`，P95 为 `0.0677 ms` 与 `0.0751 ms`；相对优化前 P50 下降约 25%–29%。完整 contract 最近 P50 `0.1928 ms`，相对优化前下降约 15%；重复运行的尾部有噪声，不能宣称 P95 改善。fixture 仅有 17 evaluator calls、33 coverage atoms、16 evidence records；浅层 record 值大小估计 2,832 bytes，不含容器/allocator 开销；峰值 RSS 未测。性能细节与可复现入口在根目录 `SAMPLING-CURVE-CONTRACT-VALIDATION.md`。

## 验证

本记录由契约语义测试、包外 `import Sampling` consumer 构建及 Sampling/PlaneFeature 原回归结果补全。测试细节与命令记录在根目录 `SAMPLING-CURVE-CONTRACT-VALIDATION.md`。
