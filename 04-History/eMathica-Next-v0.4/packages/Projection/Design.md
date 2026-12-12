# Projection

状态：DRAFT，讨论稿；Sampling request/result 形状仍由 D06 和实际验证决定。

## 目标与权威

Projection 将数学定义及视图展示状态转换成特定消费目标可用、renderer-neutral 的派生结构，例如 Plane 几何图元、Space 投影数据、命中辅助结构或导出场景。它可以协调语义解释、几何能力和采样能力，但不改变源定义，也不把采样点、网格或投影坐标升级为数学对象权威。每项结果必须表明对象/展示目标、操作用途、其实际依赖的数学和视图依据、质量或支持状态；“当前资格”属于结果和消费目标的关系，不是结果全局属性。

本包不拥有 Entity 身份、Presentation 配置、基础 Geometry 算法、Sampling canonical 算法、平台绘图、磁盘格式或 UI 会话。具体 request/result 布局和算法不在本稿冻结。

## 操作草案

| 操作 | 输入 | 输出/失败 | 主要消费者 |
|---|---|---|---|
| `project(target, snapshot, presentation, purpose)` | 数学快照、展示状态、用途 | renderer-neutral 投影候选及依赖说明 | Rendering、Export provider、hit-test consumer |
| `evaluateSupport(target, purpose)` | 对象种类、用途 | supported/unsupported/conditional 说明 | Feature、Export |
| `cancel(projectionRequest)` | 请求句柄（概念） | 取消信号；迟到结果仍须接纳检查 | DocumentRuntime adapter |
| `validateFor(target, result, currentBasis, quality)` | 结果与消费目标 | applicable/rejected；不决定覆盖策略 | 消费目标 owner |

以上为语义草签，特别是请求句柄和依据表示仍可由行为实验修订。缺失依赖、定义退化、无法解释、采样失败和目标不支持应分别报告，不能静默画成默认对象。

## 依赖与流程

唯一源码依赖：MathSemantics、Geometry、Presentation、Sampling。禁止直接依赖 DocumentModel、DocumentRuntime、Persistence、Rendering、UI 或平台图形类型。接口中的“数学快照”指调用方从文档一致读取中提取的只读领域输入及其依据，不是要求本包导入 DocumentModel 的 Snapshot 类型。展示身份通过 Presentation 的公开契约传入；其他源引用采用调用方稳定键/适配端口，不另建全局 Identity 包。具体 Geometry 引用泛型和 Swift API 属 D01，Sampling 类型属 D06。

流程：Feature 取得一致数学快照与 P1 Presentation → 调用 Projection 对 C 执行预览用途请求 → Projection 通过 Geometry 获取语义计算，并向 Sampling 请求适用质量的采样 → 输出候选及依赖依据 → P1 消费目标检查依据与质量后选择；P2 必须用自己的展示状态生成投影。拖动 B 导致数学依据变化时，两个视图的相关结果都需要重新判断；缩放 P1 不应无故令几何结果与 P2 结果失效。

## 包内产品与平台隔离

候选拆分为ProjectionModel和ProjectionEngine两个target/product。ProjectionModel只暴露renderer-neutral表示和必要Presentation契约，不把Geometry/Sampling具体类型带入公开API；ProjectionEngine依赖数学/几何/采样实现生成这些值。Rendering只消费ProjectionModel，避免展示客户端仅为绘图就链接全部采样实现。该target设计仍需首期manifest验证，Package级allowlist描述的是两者合计上界。

## 结果生命周期

Projection 结果可取消、可替换、可丢弃；旧请求即使在取消后完成，也只能在其依据被证明适用且满足目标质量时复用。结果依据检查和获授当前目标资格需一致。优先采用保守适用检查，不以单一文档全局变更号拒绝所有结果；至少区分数学状态与每视图状态。Projection 只产出语言/renderer-neutral 数据；不将 Metal buffer、SwiftUI Path 或平台 Canvas 对象暴露为模型。

## 旧项目证据、取舍与验收

旧 Plane 有多个采样路径与 `PlaneRenderSceneConstructionService`/adapter 的尝试；Plane Draft Preview 当前关闭 semantic SamplingEngine 默认路径。旧 Space `SurfaceRuntimeV3ShadowCoordinator` 有按 generation 丢弃迟到工作的源码线索，但它是产品运行时，不代表可直接移入通用 Projection。相比每个渲染器独立采样，统一投影能让预览/测量/导出共享意图；代价是目标质量与依赖边界必须明确。

验收：可用手控假 Geometry/Sampling 让旧结果迟到；依据不匹配时拒绝；取消后候选不复活；同一低质量晚到结果不自动覆盖高质量；P1 缩放不破坏数学和 P2 结果；退化圆诊断不由 Renderer 伪造。未决：投影目标分类、质量选择策略、D01/D06 接口。开发不得把 Sampling 实验结构当冻结 API，不得加中央对象 switch 代替领域能力。

## 接口消费示意与首期独立任务

Projection 不接收 DocumentModel Snapshot 类型。产品 adapter 在一次一致快照上提取 Projection 所需的不可变数学输入、依赖键/依据，并另取 Presentation 值；具体聚合载荷只作为 D01/D06 的实验入口，不冻结请求/结果字段。

```text
read = runtime.readEffective(editSession)              // 同一自洽文档视图
mathInput = planeAdapter.extractGeometryInput(read, C) // Geometry-owned values + basis
viewInput = Presentation.readPresentation(read, P1)
candidate = Projection.project(mathInput, viewInput, purpose: preview, evaluatorPort)
applicability = Projection.validateFor(target, candidate, currentBasis, quality)
choice = targetOwner.choose(applicability, existingResult) // target-specific replacement
runtime.accept(resultKey, target, policy: choice, basis) // basis原子核对
```

Geometry adapter 将 A/B 引用解析成领域输入；Projection 调用 Geometry 与 Sampling 并返回诊断和依据，不分配 Entity ID、不提交文档、不最终决定当前结果。失败例：C→B 缺失时返回缺失依赖诊断，不生成默认圆；Sampling 超预算时不能把部分预览标为精确测量合格。取消后候选不得复活；若输入等价且新目标检查通过，可以另行复用。

首个独立任务：选一个点/圆的静态投影场景和一个可控迟到场景，范围限于 adapter 提取、领域调用、renderer-neutral 候选和目标适用性说明；未决前置 D01 引用输入、D06 Sampling request/result 均允许用实验形状，不得先定 canonical API。交付为契约原型说明、依据依赖矩阵和失败案例。不实现真实采样算法。验收：包不导入 DocumentModel/Runtime/Rendering；不同 view basis 可分辨；高低质量和迟到顺序由目标策略处理；平台数据类型不泄漏。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[MathSemantics](../MathSemantics/Design.md)、[Geometry](../Geometry/Design.md)、[Presentation](../Presentation/Design.md)、[Sampling](../Sampling/Design.md)。

清单中的直接源码消费者：[Rendering](../Rendering/Design.md)、[PlaneFeature](../PlaneFeature/Design.md)、[NotebookFeature](../NotebookFeature/Design.md)、[SpaceFeature](../SpaceFeature/Design.md)。消费者名单不是反向依赖。
