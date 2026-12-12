# NotebookFeature 设计

状态：DRAFT，Plane最小贯通后实施；尚未实现。服从 [共同约束](../../00-共同设计约束.md)。

## 目标与所有权

组合Notebook内容编辑、公式输入、计算动作、对象嵌入和推导呈现。Cell结构归NotebookModel，数学对象归文档及相应领域定义；本包负责用户用例与产品交互。选择、焦点和编辑会话不是持久数学事实。

## 允许依赖

NotebookModel、FormulaModel、FormulaInterpretation、MathSemantics、SymbolicComputation、NumericalComputation、DocumentModel、DocumentRuntime、Presentation、Projection、Rendering、Command、MathInputUI、ProductUI。禁止PlaneFeature、SpaceFeature、Persistence具体实现、训练包。Plane/Space嵌入通过宿主注入的窄呈现入口，Notebook不取得对方Workspace私有状态。

与NotebookModel分包让读写/导出不依赖UI；代价是内容编辑需要显式用例适配。首期可共仓发布，但不合并职责。

## 公开接口

| 操作 | 输入 | 输出与失败 | 消费约定 |
|---|---|---|---|
| makeNotebookSession | 文档会话、内容位置、嵌入视图能力 | Notebook功能会话 | App控制绑定和关闭 |
| editCell | Cell身份、候选编辑动作 | 事务回执/冲突/非法结构 | 通过NotebookModel验证后提交，不直接覆盖内容 |
| insertObjectReference | EntityID与展示选择 | 新Cell/展示实例或缺失能力诊断 | 同一对象多处引用，内容不复制Geometry定义 |
| evaluateFormulaCell | 公式、符号上下文、操作要求 | 带来源的计算候选及条件 | 用户/显式用例决定临时显示或提交结果 |
| acceptDerivedContent | 已检查的候选与基础状态 | 新内容或来源过期拒绝 | 不能把过期CAS结果写成当前推导 |

## 跨包流程

编辑公式 → MathInputUI/FormulaEditing候选 → FormulaInterpretation诊断与Expr → SymbolicComputation → 对原公式和符号上下文检查结果 → NotebookModel构造新推导内容 → DocumentRuntime提交。显示公式不等于成功解释或计算。推导保存来源及条件，不自动将近似数值改成精确等式。

嵌入C时创建Cell引用和展示实例；修改C的定义由共享文档通知各消费目标。删除引用Cell默认不删除Entity。嵌入视图的相机修改不能使其他视图或数学结果无故失效。

## 保存、取消与缺失

普通保存由App从DocumentRuntime取得已提交快照交Persistence。禁止沿用Notebook sidecar与主文件双权威。计算与编辑取消不恢复旧候选；未知Cell/缺失扩展保留与呈现政策遵循D04，不能暗中转为普通文本。

## 首期、迁移与验收

首期Text/Formula/Object三类Cell和一次明确计算动作；后续再做复杂推导、多媒体与协作。旧Notebook引用、失效图和render plan可参考；旧双写文件布局不迁移。验收包括同Entity多Cell同步、删除Cell不删对象、公式条件/来源保留、旧计算不覆新公式、无缓存重开、嵌入销毁不销毁共享Entity。

未决：推导来源粒度、公式Cell与Entity定义关联（D02/D03）、嵌入平台入口签名。后续模型不自建第二个CAS/几何解释器，不依赖全局当前Cell。

## 消费示例、首个委托任务与拒绝边界

示例：公式Cell请求求导，Feature取得同一快照中的公式与符号上下文，经FormulaInterpretation产生Expr并检查诊断，再调用SymbolicComputation。结果包含条件与来源；当来源仍适用且用户选择插入推导时，NotebookModel候选内容通过Runtime提交。过期结果可另作历史候选展示，不得标当前推导。

首个任务：实现一个公式Cell的编辑、明确求值以及引用已有C的Object Cell。前置为D02/D03和NotebookModel内容操作，交付输入到计算的适配与嵌入视图端口样例；验收对象只引用一次权威、删除Cell不删除Entity、旧CAS返回不覆盖新公式。

拒绝边界：条件结果不能被格式化成无条件等式；嵌入视图不能取得另一个Feature的私有Workspace状态。缺失扩展不能通过转换普通文本伪装无损恢复。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[NotebookModel](../NotebookModel/Design.md)、[FormulaModel](../FormulaModel/Design.md)、[FormulaInterpretation](../FormulaInterpretation/Design.md)、[MathSemantics](../MathSemantics/Design.md)、[SymbolicComputation](../SymbolicComputation/Design.md)、[NumericalComputation](../NumericalComputation/Design.md)、[DocumentModel](../DocumentModel/Design.md)、[DocumentRuntime](../DocumentRuntime/Design.md)、[Presentation](../Presentation/Design.md)、[Projection](../Projection/Design.md)、[Rendering](../Rendering/Design.md)、[Command](../Command/Design.md)、[MathInputUI](../MathInputUI/Design.md)、[ProductUI](../ProductUI/Design.md)。

清单中的直接源码消费者：由 App、工具入口或外部制品消费端接入；详见本包接口表。消费者名单不是反向依赖。
