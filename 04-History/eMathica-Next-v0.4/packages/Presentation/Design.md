# Presentation

状态：DRAFT，讨论稿。

## 目标与权威

Presentation 拥有对象的展示实例、视图关联、相机/视口参数、局部样式、标签和交互呈现配置。它回答“对象在哪里被观察、以何种视图条件呈现”，不定义对象的数学身份、构造、坐标或关系。一个 C 可被 P1、P2 两个展示实例引用；两者具有独立实例身份、视图关联及局部样式，但指向同一 DocumentModel Entity ID。改变颜色、线宽、缩放或相机不修改数学定义；用户明确执行的数学变换必须作为另一个领域用例。

本包不进行数学求值、采样、几何构造、Projection 生成、绘制或文件 I/O。Presentation 状态是保存的用户意图；投影几何、命中结构和 GPU 资源均为可重建结果。

## 操作草案

| 操作 | 输入 | 输出/失败 | 主要消费者 |
|---|---|---|---|
| `createInstance(entityID, viewID)` | 文档对象引用、视图关联 | 新展示实例；不存在的 Entity 明确拒绝或诊断 | Feature/DocumentRuntime |
| `updateView(viewID, change)` | 视口/相机变化 | 新视图展示状态；参数越界返回诊断 | UI/App adapter |
| `updateLocalStyle(instanceID, stylePatch)` | 实例与样式变更 | 新 Presentation 状态；未知字段/非法值可诊断 | Inspector/Feature |
| `readPresentation(snapshot, target)` | 快照、对象/实例目标 | 一致的展示状态或 missing | Projection、Export provider |
| `removeInstance(instanceID)` | 实例身份 | 移除展示实例，不删除 Entity | Feature |

接口为伪签名。View ID 的具体持久表示待定，但同一文档重开必须能恢复实例关联；默认视图可由产品创建，不能把暂存 UI view object 当持久身份。

## 依赖与流程

唯一源码依赖：DocumentModel，用于验证 Entity 身份及保存展示关联。禁止依赖 DocumentRuntime、Projection、Sampling、Rendering、Persistence、平台 UI 和几何求值器。View 和 style 契约由 Presentation 拥有；具体 SwiftUI/UIKit/Metal 类型只能留在 adapter。

流程：Inspector 修改 P1 颜色 → Feature 向 Presentation 提交局部样式变化 → DocumentRuntime 保存展示状态事务 → P1 的 Projection 结果因展示依据变化而重算/重绘 → P2 与数学求值结果继续有效。缩放 V1 只影响 V1 的视图依据，不使 V2 或数学对象失效。

## 生命周期、失效和持久化

展示实例随文档快照提交和撤销；删除展示实例不隐式删除数学对象。Entity 被删除时，Presentation 需要显式得到 dangling reference 诊断或由文档操作协调清除展示引用；不得自行级联删除数学对象。样式 token 若依赖主题，应区分语义 token 与导出解析后的具体颜色；确定性导出需要显式 palette。展示状态可持久化，布局采样和渲染 cache 不属于本包。核心表示不依赖 Apple UI，非 Apple 构建仍需验证。

## 旧项目证据、取舍与验收

旧 Notebook 的 `ObjectProjection` 和 canvas object 保存展示引用/投影信息；Plane 文档描述 MathStyle、viewport token 与 live/export palette 区分。它们适合提炼目标模型，但当前旧式 `MathObject.position/style` 曾混合数学与展示语义，不能直接作为边界。相比把样式字段塞入 Entity，独立 Presentation 支持同对象多视图；代价是引用恢复和导出配色需明确。

验收：同一 Entity 可创建两个不同展示 ID；各视图样式可不同；缩放一个视图不改变另一个视图及数学状态；删除展示实例不删对象；保存重开恢复视图关联和样式；失去 Entity 的展示引用产生明确诊断。未决：默认视图身份、相机坐标约定、样式 token 的跨主题兼容策略。开发不得把 screen position 当数学坐标写回 Entity。

## 接口消费示意与首期独立任务

展示状态由 Presentation 拥有，编辑结果先是候选值，再由文档用例通过 Runtime 提交。Entity 身份从 DocumentModel 查询；视图和样式值不能反向改变 Entity 定义。

```text
entity = DocumentModel.lookup(entityID, in: committedSnapshot)
candidate = Presentation.createInstance(entity.reference, viewID: V1, localStyle: styleA) // value / missing
candidate2 = Presentation.createInstance(entity.reference, viewID: V2, localStyle: styleB)
runtime.propose(editSession, presentationMutation(candidate, candidate2))
runtime.commit(editSession) // 一次文档变化；保留同一 Entity ID
projectionPort.project(entity, presentation: candidate2, viewState: V2state)
```

消费方分别检查 Entity 引用存在、展示配置合法和投影依据适用。失败例：引用 ID 不存在时展示实例可诊断但不能悄悄绑定同名对象；V1 的缩放不得使 V2 或数学求值结果失效。Entity 删除后的 dangling presentation 由文档用例明确诊断/清理，Presentation 不级联删除数学对象。

首个独立任务：设计展示实例、view association、局部样式和视图状态的最小值语义；范围包括同一对象双视图、单视图变更、删除引用；未决前置是 view ID 持久范围、相机坐标约定及 D03 分区承载实验。交付为字段责任矩阵、状态变更流程和恢复案例，不实现 UI。验收：样式不同的 P1/P2 仍引用同一 Entity；只有对应 view basis 变化；保存/重开可恢复关联意图；数学世界坐标与屏幕坐标不混写。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[DocumentModel](../DocumentModel/Design.md)。

清单中的直接源码消费者：[Projection](../Projection/Design.md)、[Export](../Export/Design.md)、[NotebookModel](../NotebookModel/Design.md)、[PlaneFeature](../PlaneFeature/Design.md)、[NotebookFeature](../NotebookFeature/Design.md)、[SpaceFeature](../SpaceFeature/Design.md)。消费者名单不是反向依赖。
