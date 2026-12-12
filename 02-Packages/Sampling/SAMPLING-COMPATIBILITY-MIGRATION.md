# Sampling 公共 API 兼容与迁移设计

**状态：** Curve/PiecewiseCurve Producer 原生 coverage/evidence 已实现。2026-10-28 PlaneFeature 已按独立迁移报告完成全量消费链路替换；SpaceFeature 本轮未修改或接入。Sampling 保留给其他潜在消费者的 Legacy overload，PlaneFeature 生产源码已无 Legacy request/result/basis 依赖。

## 原则

1. 按“源数学对象 → evaluator → immutable Sampling 候选 → consumer basis acceptance → 展示/持久化”迁移，保持每个权威边界。
2. 新格式可以容纳更丰富事实；旧格式不能反向补造 coverage、条件证明或逐单元界。不能无损映射时明确返回 unknown/partial。
3. 一个数学候选只保留一份消费结果。内部可由唯一 producer 生成兼容执行记录，但产品 consumer 只接收 contract-native result；不并行判断 freshness，也不把两种结果拼成一个候选。
4. 不引入桥接包或第二套状态真相。Adapter 只转换结构并报告 fidelity，不拥有策略、evidence 审核、freshness 或 UI 状态。

## 逐消费者迁移

| 消费者/数据 | 现状 | 候选映射 | 必须保留的限制 / 不可逆损失 |
|---|---|---|---|
| Plane explicit、parametric、polar | **已迁移。** Plane 构造 `CurveSamplingContractRequest`，通过原生 contract result 接纳、投影 | 保留数学定义、独立变量、condition（含 nil）、参数域、viewport snapshot、质量和预算 | 仅匹配的 Producer evidence 可以满足目标；点观测不代表未采样跨度已覆盖；projection 由 Plane/Canvas 完成 |
| Plane piecewise | **已迁移。** Plane 构造 `PiecewiseCurveSamplingContractRequest`；分支 coverage、状态和身份均为原生结果 | 每 branch 保留 ID、定义、参数域及 condition；共享 aggregate budget；Canvas 逐 branch 投影且不跨 branch 连线 | branch 几何相邻不证明连续；aggregate 完成不代表每个质量 target 都 meets |
| Space uniform grid | 实验记录为规则矩形 cells + mesh | 仅在 cell domain 与结果结构可 bijection 时转成矩形 `SurfaceParameterCell`; 输出顶点必须保留 `(u,v)` | 现有状态/误差 provider 语义未经统一审核时只能标 conditionally evidenced/unknown；网格局部一致不代表无空间重叠 |
| Space adaptive quadtree | 参数矩形 leaf + 三角化 mesh | 由 dyadic leaf 直接映射矩形 coverage cell，显式拆分 T-junction edge incidence；三角 mesh face 独立保留 | 不将叶片合成一个均匀网格后声称来源 lossless；cell bound 前提随来源记录；预算/取消状态生成 unexecuted region |
| Space NVB | 三角参数 cell + triangle mesh | 保留原三角形参数坐标和面索引，coverage region 标为 triangle | 不矩形化三角区；参数坐标非精确映射或非流形拓扑 fail closed；局部质量不能认证 global embedding |
| Notebook | 数学对象/文档模型拥有源定义，采样是派生呈现 | 存档 `SourceBasis` 引用和可丢弃采样快照/provenance；reopen 时若 basis 不符则作 stale cache 丢弃或重采 | 不把采样 geometry 变成源数学定义；序列化版本需单独决定，本提案不引入 Codable/持久格式 |
| Export | 可视化/导出消费者可能只要点/面 | 新结果转换到明确选择的 segment/mesh 输出格式，附采样尺度、source revision 和 unresolved/gap 摘要 | 单纯 SVG/CSV/mesh 格式可能丢 evidence；导出不得把 gap 跨接或把 unknown 输出为精确/认证几何 |
| Data / 数值数组 | 当前不是几何采样契约消费者 | 只有新增明确的“将采样值作为数据表”需求时才做窄转换 | 不让 Data 依赖 Sampling geometry；不为表格绘图泛化 Geometry result API |
| Geometry | Geometry 是通用几何对象与拓扑/谓词权威 | Sampling 可提交值类型给 Geometry validator，接收局部或全局验证证据 | Geometry 不依赖 Sampling；采样网格不因此变成 Geometry 持久化对象或数学定义 |

## Plane 渐进路径

### P0：基准封存（完成）

记录旧请求和输出的构造路径、basis 与画布映射；保留 legacy fixtures。验证显式/参数/极坐标/分段现有入口和错误分段行为。这个基准不等于新 API 的数学 ground truth。

### P1：contract 语义与边界（完成）

迁移前的 legacy projection 仅作为 lossiness/差分依据；旧 schema 没有 evaluator UUID 和完整 span partition，不能为 open spans 补造 evidence，也不能把 `.completed` 映射成全域覆盖。Plane 生产路径已整体切换到带 evaluator basis 的 contract overload；旧请求/result 投影没有留在 Plane state 中。

### P2：producer 原生覆盖与局部证据（完成）

正式 Curve/PiecewiseCurve contract overload 已将 branch identity 接入现有 producer；采样时记录 points、emitted parameters、breaks、open-span dispositions、局部条件界和待执行 spans，再由唯一内部 adapter 构造 ledger/evidence。对缺少事件或冲突 span 保留 unknown；取消/未执行区域保持 unexecuted。可识别的数学分析只产生带假设的 conditional evidence；若 consumer 要求 end-to-end validated，不能因此得到 `.meets`。Legacy overload 保留给既有外部 consumers，Plane 明确调用 native contract overload。实现与成本见 [`SAMPLING-CURVE-CONTRACT-IMPLEMENTATION.md`](SAMPLING-CURVE-CONTRACT-IMPLEMENTATION.md) 和仓库根目录 [`SAMPLING-CURVE-CONTRACT-VALIDATION.md`](../../SAMPLING-CURVE-CONTRACT-VALIDATION.md)。

### P3：切换 Plane 的单一接纳边界（完成）

Plane 的异步协调器对 contract request/evaluator identity、FunctionDefinition revision、generation 与 view basis 执行 freshness gate；Sampling 不接管接纳权。显示资格独立于质量 verdict，unknown 的有效预览几何仍可显示。详情见 PlaneFeature 的 PLANE-SAMPLING-MIGRATION-REPORT.md。

### P4：移除 Plane Legacy read path（完成）

Plane 生产源码只消费 contract-native geometry/status/diagnostics/coverage/evidence/provenance；旧 Plane bridge 和旧 result projection 已清除。Sampling 包的 Legacy overload 保留给其他潜在消费者，contract 内部仍可复用唯一 AdaptiveCurveSampler 执行器；Plane 看不到也不保留 Legacy result。其他模块的迁移不属于本报告范围。

## Space 独立迁移门槛

1. 单独批准正式 Space/Sampling 接入范围；本设计不恢复 SpaceFeature。
2. 定义表面 evaluator 与参数 `(u,v)`、source revision 的固定对应；如无可信分析能力，coverage 可完成但 position quality 是 unknown。
3. 明确请求域当前只支持矩形，并证明每个返回 coverage complex 覆盖这一域；holes 与 arbitrary exclusions 拒绝/unknown。
4. 保留 quadtree 的 rectangle leaves、NVB 的 triangle leaves 和实际三角网格，不用“重采样到规则网格”掩盖来源拓扑。
5. 验证共享边相容、退化三角形、法线 orientation/rank loss、预算/取消剩余区域；网格 diagnostics 与连续 surface error evidence 分开。
6. Global injectivity/self-intersection 默认 unknown；若产品要求强保证，指定 Geometry owner/validator 与理论前提，再独立审批。
7. 在接入 SpaceFeature 之前单独验证场景调度、相机快照和 3D 呈现。本 API 提案不承担产品交互验收。

## 回退和兼容风险

- 若迁移后发现关键回归，先在 contract 路径修复并重跑差分；若授权范围内无法修复，则整体回退正式切换提交，不保留长期运行时双路径。
- 若 producer-side evidence 不足或度量不匹配，保留有效几何的展示资格并将 quality 记录为 unknown；不得静默标注 meets，也不因缺少强证据而自动丢弃全部有效几何。
- 旧消费者可以读取 geometry-only projection；新消费者不可把 projection 重新包装成完整 coverage contract。
- 大型 coverage ledger 的内存/耗时仍需 profiling；原型的 65,025 atom A/B 结果只适用于测试 fixture，不作为产品开销承诺。
- 具体源兼容/二进制 ABI 策略需依据正式 package 发布方式批准；当前仓库状态不足以承诺稳定 ABI。

## 本轮可验证范围

Plane 的生产消费替换、关键数学/质量语义、Canvas 投影、macOS Debug/Release 回归和一次 macOS 实窗输入/采样已按 [`PLANE-SAMPLING-MIGRATION-REPORT.md`](../PlaneFeature/PLANE-SAMPLING-MIGRATION-REPORT.md) 记录。iPadOS 设备验收、保存后重新打开和长时研究基准没有在本轮完成；报告据此将结果标为 Conditional。Space、持久化格式和稳定二进制 ABI 仍属于独立边界。
