# Sampling — Design

状态：DRAFT；行为与验证要求草案，未批准、未实现、未验证。具体 request/result 布局与 canonical 算法待 benchmark 和真实场景修正。

## 目标与权威

Sampling 将 Geometry 定义或 MathSemantics 函数在明确数学域、视图需求和质量/预算条件下转换成可检查的采样派生物，供渲染、交互查询或导出消费。样本、分段、拓扑、网格和缓存都不是数学对象定义；同一对象可有不同用途/视图/质量的结果。定义有效性、数学求值成功、采样质量通过、视图投影成功须分别表达。

本包拥有采样策略选择机制、样本输出的来源/质量证据、失败状态及必要的算法边界。它不拥有 Geometry 定义、符号语义、数值 evaluator 实现、Document Entity ID、视图/camera权威、渲染资源或存储格式。精确采样质量声明须有证据；未解析、未知拓扑、超预算和不支持不得伪装成功。

## 依赖与提供者端口

允许源码依赖：`[MathSemantics, Geometry]`。禁止直接依赖 NumericalComputation、SymbolicComputation、Rendering、Workspace、UI/GPU、Foundation/Shared identity hub。Sampling 暴露一个用途受限的数值评估端口；App组合层中的 adapter 接收端口请求并调用 NumericalComputation，再将逐点评估状态返回 Sampling。Sampling 不规定那个 adapter 的源码包依赖，也不直接 import NumericalComputation。几何引用/源键由调用方提供，不在此包创造竞争 Entity ID。

## 操作表（行为，不冻结字段）

| 操作 | 输入 | 输出 / 失败 | 消费者 |
|---|---|---|---|
| 请求采样 | Geometry/Expr来源、数学域、目标用途、质量要求、预算、取消 | 候选样本与来源/策略证据；或条件/不支持/失败 | Projection或Feature适配器；Renderer/导出经上层间接消费 |
| 提供点值 | 端口请求、绑定/评估上下文 | 精确/近似/条件/未定义/未知点值 | evaluator adapter |
| 检查质量 | 结果、目标门槛 | 合格/条件/不合格及原因；不合格不交付为目标可用 | App/consumer |
| 取消或预算终止 | request cancellation | cancelled/budgetExceeded状态和已有部分结果政策 | 调用方 |
| 提供质量比较依据 | 候选、已有结果及目标质量条件 | 满足程度/差异/不可比较诊断，不授予当前资格 | 消费目标owner结合状态依据决定选择，Runtime协调原子接纳 |

具体请求形状、结果层级、算法/策略枚举、缓存键及局部增量契约全部保留开放，须以 benchmark 和产品场景定型。

## 跨包流程与结果接纳

产品用例读取一个一致的 Geometry/Expr 状态和具体视图状态，为目标（如预览、精确命中或导出）发出请求；组合层通过端口注入 numerical evaluator。Sampling 返回候选及其依赖依据、质量/诊断。接纳不是结果全局 `isCurrent`：调用方明确目标对象/展示实例、用途、所需数学与视图依据及质量条件，先检查候选适用性，再按该目标规则决定替换。低质量后完成的结果不能覆盖已满足更高要求的结果。

发布新的有效数学状态时，不适用旧结果必须同时失去目标资格。视图缩放至少只影响相应视图展示结果，不得用单一全局文档revision误杀数学结果或其他视图。旧画面可以短暂保留，但必须作为过期表示；不能供要求当前精确性的测量/构造消费。任务取消不能使候选状态复活；结果若经新依据和目标规则证明等价，可复用，不设“任务诞生于已取消会话所以永不可用”的数学规则。

## 生命周期、持久化、平台

结果和缓存默认可重建，不作为 Geometry 的定义权威。若导出或审计需要保存采样证据，导出/文档契约应记录来源状态、策略版本与质量结论，不能只保存裸顶点。采样域与相机/viewport分开；屏幕像素不是数学定义域。核心不得依赖 SwiftUI、Metal 或渲染backend；取消与预算必须可从调用方观察。

## 旧项目线索与限制

旧 SamplingEngine 提供策略、quality report、证书、预算/取消、V3 generation与preview/settled对照等材料；可据此列验证问题。旧 MathCore 将2D采样与 MathCore 混放，旧 Plane仍走 app-local fallback，GeometrySolver无App接线，Space中另有无调用者pipeline。不可据目录或测试名宣称这些算法均为活跃、生产批准或正确；旧 V3 identity/cache规则也不能未经新场景验证而照搬。

## 首期范围与验收

首期先验证最小真实场景和假 evaluator：显式来源采样的端口行为、质量诊断、取消和旧结果接纳；暂不选 canonical算法、固定结构字段或精细缓存。验收案例包括：旧任务晚完成不能替新状态结果；低质量晚完成不替高要求结果；同输入的合格复用可被允许；数学状态改变使相关数学结果失格；视图一缩放不失效视图二/数学结果；未定义/未知/超预算不被标记为通过；两视图不同步完成但共享同一有效数学状态。

## 未决与拆分权衡

D06：request/result字段、分段拓扑、采样策略/benchmark、部分结果发布、缓存与质量门。将Sampling并入Geometry会让几何定义依赖消费策略与视图预算；按每种曲线/曲面拆包会共享大量质量/预算契约。当前建议一个窄 Sampling owner，算法内部分模块化，只有独立生命周期证据出现后再拆物理 Package。

## 后续模型开发约束

先提交场景和benchmark，再提出字段/策略；每条质量主张关联可重复证据。不要默认全局策略、静默降质量或把平滑曲线当正确性；不把算法实现选择写成已批准契约。adapter只提供数值评估，不让采样包反向依赖NumericalComputation。

## 消费示例、首个委托任务与拒绝边界

消费示例：Space/Plane 用例以 Geometry 定义、同一数学读取依据、视图/用途目标和质量预算请求采样；App composition adapter 实现 Sampling 的数值评估端口，并将点值及其 undefined/unknown/approximate 状态返回。Sampling 产出候选后，调用方先核验来源依据和所需质量，再针对特定展示实例/操作决定接纳或保留现结果。若某区间评估未知，不得把部分折线标成完整合格曲线；若任务取消后结果迟到，也不得让已取消候选状态重新成为当前状态。新依据若能证明等价，未来仍可按目标策略验证复用。

首个可委托任务：用可手动控制完成顺序的假 evaluator 验证 evaluator port、部分失败、预算、取消和目标接纳，不选 canonical 采样算法。前置问题是确定至少一个真实用途及其质量断言，request/result 字段维持开放。交付为任务时序案例、消费者接纳表和失败状态；验证旧任务晚到、低质量晚到、两个视图不同步、取消后返回及等价复用候选均符合共同约束。测试协调行为不构成曲线数学质量验证。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[MathSemantics](../MathSemantics/Design.md)、[Geometry](../Geometry/Design.md)。

清单中的直接源码消费者：[Projection](../Projection/Design.md)、[PlaneFeature](../PlaneFeature/Design.md)、[SpaceFeature](../SpaceFeature/Design.md)。消费者名单不是反向依赖。
