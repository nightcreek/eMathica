# DocumentModel

状态：DRAFT，讨论稿；候选 Package，不代表已建包或已冻结 API。

## 目标与权威

DocumentModel 定义具稳定身份的对象记录、不可变文档快照、定义载荷和内容分区的结构契约。Entity ID 由本包定义；Presentation 拥有展示实例身份、样式及视图关联的具体契约，其内容通过受控分区纳入文档快照，而非在本包重复定义。运行中的已提交状态、候选会话和发布行为归 DocumentRuntime。领域定义和显式约束保存数学事实；由定义引用提取的依赖索引可重建，不是第二份可编辑关系表。对象载荷的内存形状属 D03 未决：允许领域拥有的类型化载荷边界，但不得以 `Any` 字典代替验证，也不得把所有领域对象塞进中央枚举。存储字节不是编辑内存表示的强制形式。

本包不解释或求值数学定义，不生成采样、布局、渲染资源，不负责文件格式、磁盘 I/O、用户命令或平台 UI。FormulaModel 表达公式记法；MathSemantics 表达解释后的数学意义；FormulaInterpretation 负责显式转换与诊断，DocumentModel 不把它们混为一种字段权威。

## 操作草案

| 操作（伪签名） | 输入 | 输出与失败 | 主要消费者 |
|---|---|---|---|
| `makeSnapshot(records, sections, basis)` | 已校验记录、受控内容分区与依据 | 不可变快照值；非法记录则诊断 | Runtime、Persistence adapter |
| `readSection(snapshot, sectionKey)` | 已取得的快照与分区键 | 不可变分区值或明确缺失 | Presentation/Notebook adapter |
| `lookup(entityID, in snapshot)` | 稳定 ID 与快照 | 对象记录或明确 missing；引用类型不符时给出诊断 | Geometry adapter、Projection |
| `apply(mutation, to snapshot)` | 类型化变更与基准快照 | 新候选快照或结构拒绝；领域约束由注入校验器另验 | Runtime |
| `validateStructure(snapshot)` | 快照 | 结构问题列表；不声称数学正常或可计算 | Runtime、Persistence |

以上仅描述操作语义，不冻结 Swift 类型。引用缺失、定义退化、计算不支持和无法显示必须是不同结果状态。读视图在之后的提交发生后仍返回原有自洽状态。

## 依赖与流程

唯一源码依赖：无。不得导入 Runtime、Geometry、MathSemantics、Presentation、Projection、Persistence、UI 或平台框架。消费者依赖 DocumentModel，不构成 DocumentModel 对消费者的反向依赖。

流程：产品向 DocumentRuntime 请求已提交或有效快照 → 得到 DocumentModel 定义的不可变值 → 领域 adapter 在同一快照内解析引用并校验 → Runtime 使用模型纯操作构造候选并发布。DocumentModel 不维护按 documentID 查询的全局仓库，也不发布事件。B 与 A 重合可以是结构合法但几何退化；除非存在显式约束，不因下游 C 求值异常而拒绝 B。删除 B 后保留引用 C 时，快照仍可合法表达“引用缺失”，不可伪造空对象来满足引用。

## 生命周期、保存与兼容

提交快照与编辑候选快照分离。新状态对消费者可见时，旧派生结果必须同步失去对应目标资格；DocumentModel 不维护全局 `isCurrent`，也不决定低质量结果是否替换高质量结果。普通保存读取已提交快照；撤销栈不要求跨重开保存。删除对象不复用其 ID；撤销删除恢复原身份。未知领域载荷能否保留由 D04 决定，缺失扩展不自动可编辑或可求值。

核心模型不依赖 Apple UI/图形框架；Foundation 的存在也不等于已经通过非 Apple 平台构建验证。

## 旧项目证据、取舍与验收

旧项目 `SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/EMathicaDocument.swift` 中 `EMathicaDocument` 与对象 UUID、patch API 可作身份和局部变更线索；当前工作树未跟踪的 `PersistenceFoundation.swift` 展示了 Entity envelope/relationship 的实验方向，但不是稳定基线或通过证据。旧 `MathObject` 同时承载公式、表达式与位置，不能直接复制为总 Entity。

相比把模型和 Runtime 合并，拆分能让文件恢复、Notebook 和计算共享稳定文档契约；代价是快照/变更端口需定义清楚。相比按每种对象建立独立 Package，先以领域载荷边界组织，避免过度拆包。验收：固定快照读后继续解析 C→B 不混入新值；同对象双展示保持同一 Entity ID；删除 B 后可诊断缺失引用且不重建 C；公式结构与数学语义有显式来源，不因显示文本变化而改写。

未决：D03 载荷形状、对象关系表达、删除依赖语义（D05 之外的通用规则）、视图记录边界。开发必须为不合法记录、缺失引用与领域退化分别提供可观察结果，不引入中央对象类型枚举或隐式修复。

## 接口消费示意与首期独立任务

以下伪代码只展示调用方向，不定义可编译 API。D03 的候选接线是“受控不可变分区 + owner 提供校验/编解码 adapter”：

```text
frozen = presentationOwner.freeze(presentationValue)   // 不可变分区候选
snapshot = DocumentModel.makeSnapshot(records, partitions: [frozen])
record = DocumentModel.lookup(circleID, in: snapshot)   // found / missing / malformed
candidate = DocumentModel.applying(mutation, to: snapshot) // 候选值，不发布
if ownerAdapters.validateAgainst(candidate).rejectsRecordOrConstraint:
    return diagnosticWithoutMutation
runtime.commitIfBaseStillApplicable(snapshot, candidate) // 发布属于Runtime
```

`frozen` 的具体类型、校验结果承载方式和是否含编码字节仍属 D03 实验；不可使用未经验证的 Any 字典。DocumentModel 只检查自己声明的记录/分区结构，不导入 Presentation，也不调用其 adapter。由 App/owner adapter 先校验与冻结分区，再由 Persistence 侧注入的 owner codec 负责编解码。失败例：重复 Entity ID 或结构错误时拒绝快照；引用 B 缺失时保留合法记录并返回 missing，而不是合成占位实体。presentation 分区无法由 owner 解码时报告 unsupported，不让 DocumentModel 猜载荷语义。

首个独立任务：梳理不可变快照的最小记录/分区行为，范围限于 ID 唯一性、快照读取稳定性、结构变更产生候选值；前置是 D03 只需为分区冻结/校验/编码确定实验问题，不需先定最终 Swift 类型。交付为候选表示对照、失败语义表、快照行为案例和 D03 决策建议，不写产品实现。验收：已取得快照在后续变更后保持旧值；未知分区不会被误解；Geometry 类型和 Presentation 类型均不形成 DocumentModel 源码依赖；文档发布责任明确留给 Runtime。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：无内部包依赖。

清单中的直接源码消费者：[DocumentRuntime](../DocumentRuntime/Design.md)、[Presentation](../Presentation/Design.md)、[Persistence](../Persistence/Design.md)、[Export](../Export/Design.md)、[NotebookModel](../NotebookModel/Design.md)、[PlaneFeature](../PlaneFeature/Design.md)、[NotebookFeature](../NotebookFeature/Design.md)、[SpaceFeature](../SpaceFeature/Design.md)。消费者名单不是反向依赖。
