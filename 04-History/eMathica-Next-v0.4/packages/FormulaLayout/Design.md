# FormulaLayout — Design

状态：DRAFT；候选逻辑 Package，尚未批准、实现或验证。示意操作不构成已冻结 API。

## 目标与权威

FormulaLayout 读取 FormulaModel 记法结构，派生只读布局计划，包括行列层级、基线、盒子/间距、符号摆放和可查询的结构位置映射。布局计划是可丢弃的表示，不是公式或数学含义。相同公式在不同字体、缩放或绘制后端下可以得到不同计划；同一 Formula 可有多个消费目标的布局结果。

不拥有 FormulaModel、编辑 session、MathSemantics Expr、解析/lowering、数学等价、语义对象身份、持久化、绘图像素、GPU资源或交互命令。命中/光标查询只返回对应 Formula 结构位置及映射可信度，不能修改编辑状态。

## 依赖与消费者

允许源码依赖只有 `[FormulaModel]`。禁止依赖 FormulaEditing（布局可用于只读展示）、MathSemantics、CAS、Workspace、Apple UI/GPU SDK及某一具体绘图库。消费者可以是 FormulaEditing 的光标查询桥、只读公式视图、Notebook、导出排版器；各消费者选择自己的 renderer。

## 操作表

| 操作 | 输入 | 输出 / 失败 | 主要消费者 |
|---|---|---|---|
| 生成布局计划 | Formula、排版参数、目标约束 | 不可变布局树/测量结果；未知结构给出诊断或明确 fallback | UI、编辑器、导出 |
| 查询结构位置几何 | 布局计划、Formula 结构位置 | 区域/基线/无映射；错误版本位置返回 stale-position | 光标适配器、无障碍桥 |
| 反查结构位置 | 布局计划、坐标 | 候选 Formula 位置与置信/歧义；计划外坐标返回无命中 | 编辑器 |
| 估算外框 | 计划/Formula、最大宽度 | 尺寸和换行诊断；预算不足可返回 incomplete | 容器、分页器 |
| 检查布局输入 | Formula、字体度量提供者 | 可布局/unsupported diagnostics | 各渲染目标 |

布局计划要携带其来源 Formula 依据或等价校验资料，使消费者能够拒绝拿旧计划查询新公式。具体缓存键不是本包的公共身份契约。

## 跨包流程

只读显示 consumer 取得某次一致读取中的 Formula，调用布局操作，收到布局计划及诊断；再按目标选择绘制后端。编辑器把结构位置传入同源计划查询坐标，点击坐标得到候选结构位置后交给 FormulaEditing；FormulaLayout 不直接持有或改变 session。视口/缩放变化只使相关展示计划重新选择或计算，不使 MathSemantics 或其它视图结果失效。过期计划可以被丢弃或仅作为明确的旧预览，不能冒充当前命中依据。

## 生命周期、兼容和平台

布局结果随 Formula、字体度量或目标约束变化而过期；可以按用途和目标选取/替换候选，不以最后完成者自动胜出。取消布局任务不会永久禁止经依据验证的结果重用。计划不进入公式持久 schema；若导出需要保留排版，导出格式 owner 负责输出。核心类型不能依赖 SwiftUI/UIKit/AppKit/Metal/PencilKit；字体测量由端口或传入度量值提供，跨平台支持需构建验证。

## 旧项目可提取与风险

旧 FormulaDisplay 的 read-only layout、layout plan 和结构 hit-test 可作为案例；线性 Formula 直接输入路径减少了递归旧文档双转换。不能照搬 SwiftMath 为排版权威、编辑器 AST 为 layout model、显示 markup 作为数学语义或在 Workspace 中保留多个 layout engine。旧字体/算法结果不代表 Next 精度承诺。

## 首期范围与验收

首期支持常见结构组、上下标、fraction/root、命令参数及有限矩阵/环境；不承诺完整 TeX、印刷级微排版、动画或跨平台字形一致。验收：布局不会改变 Formula；同一来源结构位置往返查询有确定行为；不支持节点诊断明确；字体度量差异只影响展示结果；新 Formula 到达时旧命中计划不能提交编辑；平台 renderer 可替换而语义不变。

## 未决与方案比较

未决：换行策略、字形/字体度量注入、命中歧义如何表达、复杂环境的 scope。把 Layout 合并到 FormulaModel 会把派生度量写进持久记法；拆成每种公式节点独立布局包会让全局排版失去一致性。当前建议一个窄逻辑 owner，平台绘制拆在 consumer targets；是否物理拆包依据独立消费者与依赖隔离。

## 后续模型开发约束

不从渲染图像重建语义；每个 layout 输出标明输入依据、未知节点行为与查询可用性。避免以裸坐标接口暗示语义位置；缓存/并发具体结构由测量和调用场景决定，不预建全局调度层。

## 消费示例、首个委托任务与拒绝边界

消费示例：只读公式视图将不可变 FormulaModel 值与字体度量交给布局操作，收到带来源结构位置的 layout plan。MathInputUI 的命中适配器先核对 plan 对应的 Formula 仍是当前编辑会话基础值，再把指针命中位置交 FormulaEditing；视图仅渲染几何和诊断，不写回结构。遇到未支持节点时布局可返回占位/不可命中区域，但不能因占位成功宣称语义已解释；若计划基于旧 Formula，即使坐标仍在页面内也必须拒绝作为编辑位置。

首个委托任务：针对分数、根式、上下标和普通 token 做平台无关的布局行为样例，不绑定字体引擎或绘图库。前置问题是明确测量值由调用方注入及位置查询的可观察规则，具体布局树保持开放。交付为输入结构、输出盒关系/命中案例和不支持状态；验证布局不改变 Formula、结构位置往返可判定、替换度量后仅重新布局、不把绘制像素作为语义位置持久化。排版质量 benchmark 后续进行。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[FormulaModel](../FormulaModel/Design.md)。

清单中的直接源码消费者：[MathInputUI](../MathInputUI/Design.md)、[OpenMathInkCollector](../../ecosystem/OpenMathInkCollector/Design.md)。消费者名单不是反向依赖。
