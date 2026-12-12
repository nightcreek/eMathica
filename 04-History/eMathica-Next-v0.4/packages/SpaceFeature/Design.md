# SpaceFeature 设计

状态：DRAFT，后续产品能力；不作为首个实现批次。服从 [共同约束](../../00-共同设计约束.md)。

## 目标与语义

组合三维对象、相机交互、曲线/曲面呈现与产品工具。MathSemantics拥有Expr及函数语义；Geometry以这些语义值或受控引用构成曲线/曲面的领域定义，不另保存一份可独立修改的等价Expr。网格归派生表示，相机归展示上下文；网格不能成为数学对象的唯一持久定义。

## 依赖

允许MathSemantics、FormulaInterpretation、Geometry、NumericalComputation、Sampling、DocumentModel、DocumentRuntime、Presentation、Projection、Rendering、Command、MathInputUI、ProductUI。禁止PlaneFeature、NotebookFeature、训练包及直接文件存储。多Feature共用逻辑应先查明真实owner，不通过一个Feature反向复用另一个。

独立Feature有利于平台资源与交互隔离，但不能另建一套文档/对象权威。首期不照搬旧V3调度树；在已验证的状态与目标接纳契约上接入必要能力。

## 对外接口

| 接口 | 输入 | 输出/失败 | 消费方式 |
|---|---|---|---|
| makeSpaceSession | 文档、展示上下文、采样与渲染能力 | Space会话 | App控制组合与资源释放 |
| createSurface | 经过解释的定义、数学域、目标视图 | 提交回执或语义/能力诊断 | 用例提交定义，不能只存网格 |
| updateCamera | 相机意图与展示实例 | 展示状态变化 | 判断哪些投影需更新，不改数学定义 |
| requestPresentation | 对象依据、视图、质量预算 | 投影任务与目标状态 | 预览/最终/导出需求分别判断 |
| presentationEndpoint | 展示实例和宿主环境 | 可嵌入三维视图入口 | 宿主不取得私有GPU或文档状态 |

## 场景流程

公式输入 → FormulaInterpretation → Geometry曲面定义 → 文档提交 → SpaceFeature/App适配器实现Sampling的评估端口并调用NumericalComputation → Sampling按数学域和预算生成候选 → Projection准备表示 → 目标检查 → Rendering。Sampling不直接接收具体NumericalComputation服务类型。相机改变是否需要重新采样由算法依赖决定，不能一概宣称相机从不影响采样，也不能无差别使数学求值失效。

## 失败、异步与保存

不支持隐式曲面、局部未求值、资源超预算、取消与旧结果必须分别表达。允许保留明确过期的旧图像；不能用平滑画面掩盖无效数学结果。对象定义和展示配置可保存，GPU资源/网格可重建。同一对象在不同视图拥有不同投影目标，某视图失败不删除对象。

## 旧材料与限制

旧SpaceCanvasView确有V3 coordinator接线，任务generation、预览/settled策略和采样证据可研究；孤立的SpaceExplicitSurfacePipeline无调用者，不当成熟能力。旧实现未证明完整三维Entity/公式/持久化闭环；其benchmark与trace需保留来源revision和环境才能比较。

## 分期与验收

先在Plane验证共享文档、目标接纳和保存，再接一个显式曲面；之后才扩展参数/隐式表示。验收同对象双视图、旋转不改定义、预算状态可见、迟到网格不覆盖新定义、设备资源释放、无网格保存重开及真实公式求值。Sampling算法选择继续等待证据。

未决：三维首批数学对象、D05/D06、平台渲染后端和质量政策。后续模型不能以旧Space画面可运行推定Next契约完整，也不能将交互预算写入数学定义。

## 消费示例、首个委托任务与拒绝边界

示例：用户提交显式曲面定义，Feature从文档快照提取Expr与数学域，通过自己的adapter实现Sampling评估端口并调用NumericalComputation。投影候选携带依据与质量，目标接纳后交Rendering。旋转相机仅更新相关展示依据；改变数学定义才使相应数学输入过期。

首个任务：选一个有独立已知答案的显式曲面，完成定义保存、求值适配和一个视图呈现。前置为Plane已验证的文档契约、D06首个采样范围及平台后端；交付真实求值与质量证据，未完成Sampling时可以做假候选接纳实验但不能声称曲面正确。

拒绝边界：预算耗尽返回部分网格时不能报告满足正式导出要求；失去一个视图的GPU资源不能删除共享对象。来自旧定义的精细网格不能因更好看而覆盖当前粗预览。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[MathSemantics](../MathSemantics/Design.md)、[FormulaInterpretation](../FormulaInterpretation/Design.md)、[Geometry](../Geometry/Design.md)、[NumericalComputation](../NumericalComputation/Design.md)、[Sampling](../Sampling/Design.md)、[DocumentModel](../DocumentModel/Design.md)、[DocumentRuntime](../DocumentRuntime/Design.md)、[Presentation](../Presentation/Design.md)、[Projection](../Projection/Design.md)、[Rendering](../Rendering/Design.md)、[Command](../Command/Design.md)、[MathInputUI](../MathInputUI/Design.md)、[ProductUI](../ProductUI/Design.md)。

清单中的直接源码消费者：由 App、工具入口或外部制品消费端接入；详见本包接口表。消费者名单不是反向依赖。
