# NotebookModel 设计

状态：DRAFT；候选 eMathica Package；尚未实现或验证。服从 [共同约束](../../00-共同设计约束.md)。

## 目标与所有权

表达 Notebook 的内容结构：Cell 身份、顺序、文本、公式内容、对象引用和推导来源。Notebook 不复制 Geometry 的定义、Expr 的计算权威或渲染网格。一个 Object Cell 通过 Entity ID 引用文档对象，通过展示实例引用其呈现配置。Notebook 的 Cell ID 与 Entity ID、展示实例 ID 分别代表不同事物。

公式 Cell 可以直接拥有 FormulaModel 的记法结构；若其公式定义了可被其他 Cell 引用的数学对象，必须通过明确的文档用例建立源公式与 Entity 的权威关系，不能另存两个独立可修改的公式副本。

## 依赖与边界

允许直接依赖 FormulaModel、DocumentModel、Presentation。禁止依赖 DocumentRuntime、CAS、Geometry、Rendering、Persistence、Feature/UI。本包提供内容值和操作验证，不持有全局文档、不启动求值、不写磁盘。

采用独立纯模型包，便于离线读取、导出及兼容验证；若首期很小可与 NotebookFeature 同一仓库发布，但不能因此令模型 target 导入 SwiftUI。全部塞进 Feature 会阻碍无界面消费；提前为每种 Cell 建包没有必要。

## 对外接口（行为签名）

| 操作 | 输入 | 输出与失败 | 消费者责任 |
|---|---|---|---|
| validateContent | Notebook 内容快照 | 结构/身份/引用角色诊断 | NotebookFeature 区分非法记录与暂时缺失对象 |
| proposeCellChange | 基础内容与插入/移动/删除/编辑意图 | 不可变候选变更，位置冲突或类型错误 | 交给 DocumentRuntime 同一事务提交，不直接覆盖当前内容 |
| enumerateObjectReferences | 内容快照 | Entity 引用及用途，如显示、推导来源 | 构建派生索引，不能反向以索引定义 Cell |
| readCell / orderedCells | 一致内容快照与 Cell ID | 结构值或 missingCell | UI/导出不得用显示字符串替代公式结构 |

编辑操作不内置 Undo 栈。不可变候选变更只对其基础状态适用；提交方负责检测基础状态冲突。

## 跨包流程

NotebookFeature 请求插入 C 的 Object Cell → NotebookModel 生成引用 C 的 Cell 与展示关联意图 → Feature 调用 DocumentRuntime，在一次提交中创建 Cell 和必要展示实例 → Projection 消费引用的对象与展示配置。若 C 缺失，Cell 身份和引用继续存在，呈现缺失诊断；不因无法显示而删除内容。

## 生命周期与持久化

文档载荷中保存内容和引用；布局、选中状态、命中结构及求值任务是派生/会话数据。删除 Cell 不等于删除被引用 Entity。删除 Entity 后是否保留 Cell 由用例政策明确，首期保留失效引用。未知 Cell 类型的保留政策受 D04 约束，不能谎称可编辑。

## 旧材料与迁移

旧 NotebookCore 的 ObjectReference、ObjectProjection 和派生 render plan 是参考。旧 Notebook sidecar 与 capability payload 并行保存不能直接作为 Next 的双写方案。提取 Cell/引用样例前需固定来源 revision，重新审查公式源与对象定义的对应关系。

## 首期、验收与开发约束

首期 Text/Formula/Object Cell 和排序足够；推导链、多媒体与协同编辑后续扩展。验收：两个 Cell 引用同一 Entity；删除一个 Cell 不删除 Entity；移动 Cell 保留身份；对象缺失可保存恢复；公式结构 round-trip；无渲染缓存仍能读取。

未决：Cell 内容是否作为独立文档分区或受控领域载荷（D03）、推导来源的精确语义。后续模型先实现这些值与契约样例，不添加计算引擎、通用 Cell 插件系统或 Notebook 专用数学对象副本。

## 消费示例、首个委托任务与拒绝边界

示例：文档已有C，用户在第二个位置插入Object Cell。宿主取得同一快照中的Notebook分区与对象记录，调用`proposeCellChange(insertReference(C))`；检查Cell位置和引用角色，再由Presentation适配器产生展示变更，两者合并交DocumentRuntime提交。返回提交回执后才能更新可持久内容；仅拿到候选Cell不表示已创建。

首个任务：设计并实现Text/Formula/Object三类内容值及引用枚举，使用受控分区桥完成一次插入和删除。前置为D03实验方案；交付包含类型化内容、消费者调用样例和一个联合提交失败案例。验收删除Cell保留C、移动Cell保留Cell身份、读取旧内容不混入新值；先不做分页和复杂推导。

拒绝边界：给Object Cell传入展示实例ID而非EntityID必须报角色错误；插入位置基于过期内容时不得默默追加到末尾。C后来缺失与原Cell记录损坏不同，前者可保持失效引用，不能自动删Cell。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[FormulaModel](../FormulaModel/Design.md)、[DocumentModel](../DocumentModel/Design.md)、[Presentation](../Presentation/Design.md)。

清单中的直接源码消费者：[NotebookFeature](../NotebookFeature/Design.md)。消费者名单不是反向依赖。
