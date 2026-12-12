# PlaneFeature 设计

状态：DRAFT；首个架构验收产品能力，未实现。服从 [共同约束](../../00-共同设计约束.md)。

## 目标与状态归属

实现新 Plane/几何画板：工具选择、指针交互、公式输入、构造用例、局部面板与二维视图组合。首期两个自由点和构造圆，两个视图观察同一数学空间。它拥有产品交互政策，不拥有新的数学定义副本、独立 Entity ID 体系或几何算法。

## 源码依赖

允许 MathSemantics、FormulaModel、FormulaInterpretation、Geometry、SymbolicComputation、NumericalComputation、Sampling、DocumentModel、DocumentRuntime、Presentation、Projection、Rendering、Command、MathInputUI、ProductUI。此清单是逐阶段允许边，不要求首期全部链接。不得依赖 Persistence 的具体文件实现、NotebookFeature、SpaceFeature、训练包。App 注入保存/导出动作及已组装的服务。

高扇出的 Feature 负责组合是有意的；不得把这套依赖反向带入 DocumentRuntime。内部先分工具、用例、适配、视图，避免把每个几何工具拆 Package。薄 App 仍负责最终后端与平台选择。

## 对外接口

| 接口 | 输入 | 输出/失败 | 消费者 |
|---|---|---|---|
| makePlaneSession | 文档会话、展示上下文、能力提供者 | Plane 功能会话 | App/嵌入宿主控制生命周期 |
| createFreePoint / createCircle | 数学坐标或稳定对象引用、目标视图 | 提交回执或记录/引用角色/约束诊断 | 工具解释诊断；Geometry构造定义不直接写文档 |
| beginDrag / updateDrag / finishDrag | 对象、视图坐标、提交或取消意图 | 会话变化与明确结果 | 转换到同一数学空间；DocumentRuntime负责有效状态 |
| presentationEndpoint | 展示实例与宿主环境 | 可嵌入二维展示入口、选择事件 | Notebook通过宿主提供的端口嵌入，不导入整个Plane内部状态 |
| targetRequirements | 当前预览/命中/测量操作 | 依据与质量需求、候选选择规则 | 投影完成后按目标接纳，不晚完成者获胜 |

## 核心调用流程

构造圆意图 → Geometry检查定义 → DocumentRuntime事务创建Entity及首个展示实例 → 从有效快照提取Geometry输入 → 求值 → Projection/Sampling → 消费目标接纳 → Rendering。Geometry引用用文档稳定键实例化/适配，不再生成竞争身份。

拖动只改变B的候选定义；C定义仍引用A/B。两个视图观察同一有效数学状态；其投影可以不同步完成。旧投影可按明确UI规则显示，但不能冒充当前测量依据。直接改半径暂不支持，未来必须选择移动经过点/约束/换构造的明确用例。

## 失败和生命周期

点重合采用Geometry明确领域状态（D05未决）；不能因下游退化自动拒绝自由点修改。删除B首期保留C与失效引用。取消/撤销后的迟到结果重新检查依据。销毁一个视图释放其图形资源，不能删除共享对象或另一个展示实例。

## 迁移与验收

旧Plane的构造、依赖删除、拖动及保存用例是行为素材；不照搬MathObject多份几何表示、同步patch、默认关闭的新采样入口或固定epsilon。首期先过14项协调案例，再验证真实几何、双视图交互、测量拒绝过期结果、保存恢复身份和删除依赖诊断。没有这些证据不能称新架构已验证。

未决：交互细节、D01/D03/D05/D06。后续模型不得添加全局当前Plane、直接写文件、把工具面板转换成数学权威，或为赶界面绕过文档事务。

## 消费示例、首个委托任务与拒绝边界

示例：工具选择A/B后调用geo构造候选C定义，Plane用例在同一事务创建C和P1；另一次展示用例创建P2引用同C。拖动B时只更新会话候选，通过固定读取视图重新求值。两个目标分别接纳投影，取消则共同恢复已提交状态；目标质量检查在调用Rendering之前完成。

首个任务：接自由点和经过点圆，完成无界面的创建/拖动/取消/提交用例，再接一个最小双视图。前置为D01/D03实验结果、D05显式政策及Runtime协调案例；交付两视图共享状态的调用链与几何边界例。首期不接完整CAS/所有工具栏。

拒绝边界：面板输入新半径不能自行决定移动B或替换构造；删除P1不能删除C或P2。重合点的领域状态必须来自Geometry，不能依靠Renderer画不出判定无对象。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[MathSemantics](../MathSemantics/Design.md)、[FormulaModel](../FormulaModel/Design.md)、[FormulaInterpretation](../FormulaInterpretation/Design.md)、[Geometry](../Geometry/Design.md)、[SymbolicComputation](../SymbolicComputation/Design.md)、[NumericalComputation](../NumericalComputation/Design.md)、[Sampling](../Sampling/Design.md)、[DocumentModel](../DocumentModel/Design.md)、[DocumentRuntime](../DocumentRuntime/Design.md)、[Presentation](../Presentation/Design.md)、[Projection](../Projection/Design.md)、[Rendering](../Rendering/Design.md)、[Command](../Command/Design.md)、[MathInputUI](../MathInputUI/Design.md)、[ProductUI](../ProductUI/Design.md)。

清单中的直接源码消费者：由 App、工具入口或外部制品消费端接入；详见本包接口表。消费者名单不是反向依赖。
