# DocumentRuntime

状态：DRAFT，讨论稿；行为边界优先于 API 定型。

## 目标与权威

DocumentRuntime 承载文档用例、编辑会话、快照读取、事务提交、撤销/重做、保存状态跟踪，以及派生工作协调。它负责“何时读取、何时提交、哪些计算结果还可被某个消费目标采用”，不拥有数学定义解释、圆/曲线算法、采样算法或渲染算法。文档状态权威在 DocumentModel；各领域/投影算法由产品端注入的窄端口提供。Runtime 不因知道任务顺序而成为数学 scheduler 或统一服务中心。

已提交快照与包含候选编辑的有效快照不同。一次读取必须在后续提交后仍自洽。对象定义结构合法不意味着引用可解析、数学状态正常、算法有支持或视图可投影。

## 操作草案

| 操作 | 输入 | 输出/失败 | 主要消费者 |
|---|---|---|---|
| `open(initialCommittedSnapshot, capabilities)` | App已加载/创建并校验的初始快照、窄提供者 | 活动文档会话或不兼容诊断 | App；Runtime不按documentID自行读磁盘 |
| `beginEdit(documentID, targetIDs)` | 文档、对象集合 | 编辑会话；目标冲突或文档不存在时失败 | 产品 Feature |
| `propose(session, mutation)` | 会话、候选变更 | 新有效快照或结构校验诊断 | Plane/其他 Feature |
| `commit(session)` | 有效会话 | 已提交版本及单条历史变更；无变化则 no-op | 产品 Feature |
| `cancel(session)` | 活动会话 | 恢复已提交观察状态；无效会话返回诊断 | 产品 Feature |
| `readSnapshot(documentID, mode)` | committed/effective 模式 | 不可变一致快照 | Domain/Projection adapter |
| `accept(result, target, policy)` | 结果、明确目标与选择规则 | accepted/rejected/retained-candidate | 消费该结果的 Feature |
| `markSaved(commitID, destination)` | 成功发布的提交版本 | 更新该目标保存基准 | Persistence adapter |

伪签名只表达行为。目标至少描述对象或展示实例、操作用途、依据和质量要求。同一依据下低要求结果晚完成，不自动替换已选高要求结果；取消只使不匹配候选失效，不永久禁止经验证的等价复用。

## 依赖与流程

唯一源码依赖：DocumentModel。禁止直接导入 MathSemantics、Geometry、Sampling、Projection、Rendering、Persistence 或平台 UI。领域算法、投影和存储以由消费方拥有的窄端口调用；实现 adapter 放在产品 Feature/App 组合处。依赖索引先包内维护，不建全局注册表、大型调度器或另一层 Services。readSnapshot只读取本Runtime已打开文档；创建/加载由App完成并提供初始快照。Presentation/Notebook分区的类型化提交与读取桥属于D03，未定型前不得用未验证字典或反向import替代。

拖动 B 的流程：Feature 开启会话并生成候选坐标 → Runtime 提供有效快照 → 注入的几何校验器判断定义与约束 → Runtime 原子发布有效状态并令不适用旧结果失去目标资格 → 投影 adapter 针对 P1/P2 分别生成候选 → 各目标执行依据和质量接纳 → 提交时记录一次撤销变更。两个视图共用同一数学状态，可不同步绘制；旧图可保留为过期表示，不能供要求当前几何的测量使用。

## 生命周期、取消和保存

初期一个文档同时只允许一个修改会话；普通保存可以读取已提交快照，不属于修改会话。状态切换与旧结果失格必须对观察者是一个一致性动作，结果依据检查与获授目标资格也必须一致。取消、撤销和重做均按同一接纳规则处理；取消任务仅作资源优化。相同文件目标保存发布串行；保存确认具体 commit ID，旧保存回调不能把较新版本标记为已保存。撤销历史暂不跨重开持久化。核心 Runtime 不依赖平台 UI。

## 旧项目证据、取舍与验收

旧项目 Notebook 有 `NotebookWorkspaceSession.performTransaction`，Plane 有交互 reducer 与对象依赖重算服务，可参考事务和产品用例；`EMathicaWorkspaceKit` 同时依赖文档、几何、输入、键盘、采样和 UI，多域聚合风险说明 Runtime 不应继承万能 WorkspaceKit 角色。旧代码/测试仅为线索。

相比 Runtime 直接依赖所有计算包，通过窄端口保持领域独立；代价是 Feature 组合承担 adapter 装配。验收：读取视图后改 B，原视图仍解析旧 C→B；旧结果晚到不能覆盖新结果；撤销/取消不复活候选；视口一变化不失效数学结果与视图二结果；保存 D0 完成后 D1 仍未保存；无变化提交不产生撤销记录。假求值器可验证协调顺序，不能验证真实几何。

未决：快照标识编码、目标选择策略表达、未来多会话冲突规则及保存崩溃恢复。开发不得以单一全局 revision 使无关结果一律失效，不新增与消费目标无关的全局结果 current 标志。

## 接口消费示意与首期独立任务

活动文档由 App 加载后交给 Runtime；Runtime 只管理已打开文档、会话和提交版本，不查询文件、不导入 Persistence。领域/Projection adapter 由消费 Feature 提供窄端口；结果类型不由 Runtime 重新定义。

```text
runtime.open(documentID, committedSnapshot: appLoadedSnapshot) // 候选宿主入口：App负责load
edit = runtime.beginEdit(documentID, entityIDs: [A, B])
view = runtime.readSnapshot(documentID, mode: effective(edit))
candidateView = documentAdapter.applyToCandidate(view, mutation)
check = geometryPort.checkCandidate(candidateView) // 结构/约束与求值状态分别表达
if check.rejectsRecordOrExplicitConstraint: return diagnosticWithoutMutation
publication = runtime.commitIfBaseStillApplicable(edit, view, candidateView, check) // 原子发布/失效
candidate = projectionPort.project(publication.snapshot, viewID: V1, purpose: preview)
decision = consumer.checkTarget(candidate, purpose, quality)
runtime.accept(candidateKey, target, policy: decision, basis)
```

`open` 是 App 注入已加载快照的候选入口，不含磁盘加载能力。`checkTarget` 区分依据适用性和目标的替换选择；Projection/Sampling只提供各自证据，消费目标选择是否替换，Runtime协调发布时序，不拥有领域结果语义。若 basis 已变化，Runtime 拒绝过期 accept。失败例：结果基于 M0 却在 M1 发布后完成，不能获当前资格；保存 D0 回调晚于 D1 提交，只确认 D0 已保存。编辑期间保存可读取已提交快照，不读取候选。

首个独立任务：实现前先写协调行为模型，范围限于单活动文档、单修改会话、已提交/有效快照、提交/取消、目标结果登记和保存版本标记；未决前置为结果 key/basis 的最小表达、保存目标 ID 表达，不要求复杂调度架构。交付为接口消费图、完成顺序测试规格和“Runtime 不读文件”边界说明。验收：App 注入快照可打开；取消不复活候选；相同目标高质量结果不被低质量迟到覆盖；V1 缩放不使数学/V2结果失效；无变化提交不增加撤销记录。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[DocumentModel](../DocumentModel/Design.md)。

清单中的直接源码消费者：[PlaneFeature](../PlaneFeature/Design.md)、[NotebookFeature](../NotebookFeature/Design.md)、[SpaceFeature](../SpaceFeature/Design.md)。消费者名单不是反向依赖。
