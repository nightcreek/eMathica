# Plot Sampling Three-Track Model

## 1. 双轴而非单枚模式

建议将配置拆成两个维度：

```swift
enum SamplingQuality { case preview, balanced, precise }
enum SamplingIntent { case mathematical, exploratory, artistic }
```

质量控制预算、初始密度、最大求值、递归深度、时间上限和输出细节；意图决定目标函数、判据、诊断和 primitive。`preview` 是性能配置，不是算法类型；`precise` 是误差/资源配置，不是结构探索；`exploratory` 是发现目标；`artistic` 是表现目标。艺术也必须有 preview/balanced/precise 等质量配置。

## 2. 三条路线

| 项目 | 准确绘图 A | 结构探索 B | 艺术表现 C |
|---|---|---|---|
| 目标 | 在给定视口和预算下可靠还原数学对象 | 提高发现高频、奇异、极值、零点、窄峰和不确定区域的概率 | 把结构转化为有节奏、有层次、可复现的视觉输出 |
| 非目标 | 证明所有函数全球精确、无穷预算 | 只追求折线像素误差；把未发现当作不存在 | 作为 A 的低质量替代；用随机滤镜掩盖采样错误 |
| 输入 | 一维/参数表达式、定义域、视口、误差和预算 | 同左，加特征探测预算、风险区间和可选 CAS/区间提示 | 数学母线、艺术控制函数、seed、时间、层和 primitive 预算 |
| 输出 | `SampledCurve`/`SampledSegment`、断段、连续性状态、诊断 | 特征、候选奇异点、风险区间、不确定区间、可选骨架样本 | 点、折线、笔触、点簇、粒子、多层 primitive，附相位/权重/分组 |
| 评价 | 屏幕误差、断点正确性、稳定性、确定性、性能 | 已知结构召回率、误报率、不确定性表达、预算内发现概率 | seed 复现、参数/动画连续性、辨识度、风格一致性、primitive 表达力 |
| 独立能力 | 几何误差、连接规则、间断检测 | 多尺度扫描、特征搜索、区间/符号辅助 | 参数/几何/表现域变换、随机过程、连接和粒子化 |

## 3. 共享基础设施

三条路线可以共享：

- `Expr` 到数值 evaluator 的适配协议；
- 定义域结果、非有限分类和基础 evaluation diagnostics；
- 世界视口、屏幕投影和坐标尺度；
- 时间预算、最大求值次数、最大输出点/primitive 数；
- cancellation token 和可轮询的 cooperative cancellation；
- 稳定 cache key、表达式/参数/视口/质量/意图/seed 维度；
- 结果 provenance、确定性标记和统计计数器。

共享的是执行底座，不共享所有判据和输出模型。

## 4. 必须分离的位置

- `MathematicalSamplingStrategy`、`ExplorationStrategy`、`ArtisticSamplingStrategy` 分开注册和评测；
- 细分判据、特征搜索判据、艺术扰动/缺失/聚簇规则分开；
- A 的连续段和 B 的风险区间不得强制映射成同一个 `[CGPoint]`；
- C 的 primitive 不应被 A 的 renderer 误认为数学曲线；
- A/B 的 diagnostics 不应因艺术 seed/随机数量变化而改变数学是否定义；
- 渲染层只消费 renderer-neutral primitives，不反向决定采样算法。

## 5. 建议的状态模型

不是冻结名称，而是需求示意：

```swift
struct SamplingRequest {
    var intent: SamplingIntent
    var quality: SamplingQuality
    var viewport: SamplingViewport2D
    var budget: SamplingBudget
    var seed: UInt64?
    var time: Double?
}

enum ScalarEvaluationResult {
    case value(Double)
    case undefined(DomainIssue)
    case nonFinite(NonFiniteReason)
    case evaluationFailure(EvaluationFailure)
    case cancelled
}
```

当前代码没有这些完整类型；本节是建议方案，不是现状。

