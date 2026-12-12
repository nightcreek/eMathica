# Rendering

状态：DRAFT，讨论稿。

## 目标与权威

Rendering 消费 Projection 输出，将它绘制到具体平台表面或生成帧内容。其权威仅限绘制资源生命周期、后端状态与呈现质量，不拥有数学定义、几何求值、对象身份、采样或 Projection 依据。显示对象暂不可渲染时，应报告 unsupported/deferred/failed 等可观察状态；不能修正数学意义或偷偷重新采样。

本包应允许纯数据核心与平台 target 分离。平台 renderer 可以在 Apple target 使用 SwiftUI/AppKit/UIKit/Metal；这些依赖不得渗入 DocumentModel、数学领域包或 Projection 公共模型。Rendering 不负责保存用户文档、导出格式政策或命令分派。

## 操作草案

| 操作 | 输入 | 输出/失败 | 主要消费者 |
|---|---|---|---|
| `prepare(surface, projection, target)` | 展示实例、Projection 值、渲染目标 | 绘制计划/资源需求或 unsupported | App/Feature |
| `render(plan, surfaceState)` | 计划与视图状态 | frame/绘制完成状态或资源/平台失败 | UI host |
| `update(plan, changedBasis)` | 新投影/视图依据 | 更新或要求完整重建 | App/Feature |
| `release(surfaceID)` | surface 身份 | 释放 renderer-owned resources | App 生命周期 |
| `diagnostics(surfaceID)` | surface 身份 | 资源/绘制诊断 | 调试与测试 |

签名仅为行为示意。渲染完成不意味着源对象求值成功；旧 frame 的保留仅为视觉策略，不取得当前数学资格。

## 依赖与流程

唯一源码依赖：Projection。禁止导入 DocumentRuntime、Geometry、MathSemantics、Sampling、Persistence 或直接操作 Entity 定义。Presentation 状态通过 Projection 输出携带的展示投影输入消费，Rendering 不另行解释样式语义。平台 Framework 限定在实现 target，不进入跨平台数据契约。

流程：App 提供 V1 的投影候选 → 消费目标 owner 经一致性协调检查并选择结果后，Rendering 建立 draw plan → 提交到平台 surface → 若 V1 缩放改变，宿主重新请求受影响投影并更新绘制；数学定义不变时，Rendering 不触发几何修正。P2 有独立 surface，但观察同一数学有效状态。Projection 只提供适用性信息，不自行授予全局或目标当前资格。

## 生命周期、失效和平台边界

GPU/纹理/路径缓存属于渲染器，可按 surface 生命周期创建释放；不得序列化为恢复数学对象的必要载荷。新结果尚未到达时可以保留旧图，但必须由宿主区分 stale/preview/current 展示，精确测量与构造不得读取 renderer cache。取消/销毁 surface 后的回调不可重新发布资源。Apple 实现不能被误称为已通过非 Apple 构建验证。

## 旧项目证据、取舍与验收

旧 `SpaceCanvasView` 接入 SurfaceRuntime V3，Renderer 消费产物；Plane 导出 adapter 则把产品数据转换给 ExportKit 的 backend。它们说明产品渲染适配有价值，也展示平台和 runtime 的紧耦合风险。相比把 Sampling/Geometry 放进 Renderer，Projection→Rendering 保留数学与显示边界；代价是 Projection 数据契约要能支持多个输出端。

验收：同一 Projection 可由假 renderer 与平台 renderer 消费；不支持对象有明确诊断；绘制失败不删除或改写 Entity；过期 frame 不能作为当前测量结果；释放后迟到回调不重新占用 surface；包级纯数据 target 不导入 Apple UI/Metal 框架。未决：具体 backend 的 target 划分、资源回收线程模型、stale frame 视觉标识。开发不在 renderer 添加隐式重采样或数学 fallback。

## 接口消费示意与首期独立任务

Rendering 只接收 Projection 候选和平台 surface 状态。它不判断文档依据是否仍匹配，也不决定目标结果替换；消费方和 Runtime 协同完成接纳。Runtime 不依赖 Rendering，双方通过产品宿主传递不透明结果键与接纳状态。

```text
candidate = projectionPort.project(mathInput, presentation, target: V1)
draw = renderer.prepare(candidate, surface: surfaceV1) // plan / unsupported
outcome = renderer.render(draw, viewStateV1)           // frame + renderer diagnostics
consumerDecision = V1Owner.check(outcome, target, basis, quality)
runtime.accept(resultKey, target, policy: consumerDecision, basis)
if consumerDecision.accepted: host.display(outcome.frame)
else: host.keepAsStaleOrDiscard(outcome.frame)
```

绘制结果只有对该目标被接纳后才能作为当前显示，旧 frame 可按策略以 stale 表示。失败例：surface 已释放后异步完成，不得重新发布资源；Projection 明确 unsupported 时 Rendering 返回诊断，不通过隐式重采样补出图形。Render failure 不更改 Entity 或视图数学状态。

首个独立任务：先验证纯 renderer-neutral Projection 输入到 fake backend 的准备/绘制/释放行为；范围不含实际 Metal 渲染或平台 UI；未决前置是 Projection 输出最小字段及 surface 生命周期线程规则。交付为后端消费伪代码、两类失败状态和生命周期时序图。验收：无平台框架核心可构建（仅作为后续检查项）；输入 Projection 相同可由两个假后端消费；迟到回调不重占已释放 surface；最终接纳只由 consumer+Runtime协作完成。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[Projection](../Projection/Design.md)。

清单中的直接源码消费者：[PlaneFeature](../PlaneFeature/Design.md)、[NotebookFeature](../NotebookFeature/Design.md)、[SpaceFeature](../SpaceFeature/Design.md)。消费者名单不是反向依赖。
