# FormulaInterpretation — Design

状态：DRAFT；候选逻辑 Package，未批准、未实现、未验证。文中 API 为行为签名示意。

## 目标、所有权与边界

FormulaInterpretation 是公式记法与数学含义之间的显式转换 owner。输入 FormulaModel，输出 MathSemantics 表达式/关系、来源映射和诊断；必要时也可把受限语义表示转回可表达的公式记法，并报告不可逆信息。转换本身不让两侧模型互相依赖。

权威取决于文档对象的定义模式：对用户编辑的公式对象，持久 FormulaModel 可为源，语义为可重建派生；对领域对象，类型化数学定义可以是源，公式只是其解释/展示。不能同时允许两份可独立编辑事实。该包不持久化 Entity、不拥有编辑状态、CAS 求值、排版、导入 UI、文档事务或通用注册中心。

## 依赖与消费者

允许源码依赖：`[FormulaModel, MathSemantics]`，仅用于结构转换。不得依赖 FormulaEditing、FormulaLayout、Geometry、SymbolicComputation、NumericalComputation、Sampling、Workspace 或平台 UI。消费者通过明确操作调用本包；依赖方向不反转。

## 操作表

| 操作 | 输入 | 输出 / 失败 | 消费者 |
|---|---|---|---|
| 降低记法 | Formula、作用域/语义上下文 | Expr + source map + warnings/errors；歧义、未知命令返回诊断或 unsupported | 文档用例、求值前端 |
| 解释关系 | Formula 子结构、上下文 | 结构化 Relation/Expr；不提供证明结论 | SymbolicComputation、Geometry适配器 |
| 投影为记法 | Expr/受限语义值、格式策略 | Formula + loss report；不可表达结构明确失败 | 文档/导出用例 |
| 查找来源 | Lowering result、Expr 子结构 | Formula 范围或 unmapped 诊断 | 检查器、诊断 UI |
| 诊断语义支持 | Formula/context | supported/conditional/unsupported 及原因 | 导入、编辑提交策略 |

降级返回值必须区分成功、带条件、部分解释和失败；不能用空表达式吞错。未支持语法可以保留原 Formula 但不得宣称已解释。

## 跨包流程与接纳

文档用例取得已提交 Formula 的一致读取视图，调用 lowering，收到 Expr、映射和诊断。用例根据自身目的决定：只供预览、要求可执行、还是拒绝提交。异步 lowering 结果仅对它的来源 Formula 和作用域上下文适用；到达时由消费目标核对依据后接纳。若 Formula 状态已切换，旧诊断/表达式不得标成当前。调用方再选择是否把 Expr 交给 SymbolicComputation、Geometry 或数值能力，解释器不调度这些模块。

反向投影可能丢失原始记法、括号样式或未支持扩展；若必须保留用户源格式，应将 provenance 与 authoritative source 规则交给对象/文档契约，不得凭“语义相等”覆盖用户公式。

## 生命周期、兼容与平台

转换结果是带来源依据的派生值，可重算；缓存 owner 属调用方。取消后完成的任务不自动复活编辑候选，也不永久禁止经验证等价的复用。导入/迁移的未知元素必须给出保留或拒绝策略。核心无 Apple UI/输入/排版依赖；文本编码边界不等于数学语义。

## 旧项目线索与限制

旧 MathInput AST→MathFormula 与 MathFormula→Expr 路径可提供结构案例；现有 MathFormula 设计明确记法 canonicalization 不作化简，FormulaDisplay 只读。不能复制多个 AST/递归 facade 作为平行跨模块契约，也不能把 LaTeX parser 假作完整 TeX、语义 lowering 的完整性或纯字符串替换等同结构解释。旧实现代码只提供迁移线索。

## 首期范围与验收

首期对算术、脚本、fraction/root、常用函数、关系、有限 matrix/cases 建立已支持清单；集合/逻辑/微积分超出范围时显式报告，不默默猜测。验收：source map 指向原 Formula；未知输入保留或拒绝可观察；lowering 不修改输入；语义结果不依赖 UI；异步旧结果无法覆盖新目标；反向投影报告信息损失。

## 未决与方案比较

D02 保持未决：双向保真程度、未完成公式解释时机、作用域绑定策略与符号生成。把解释器塞进 FormulaModel 会让持久记法依赖语义库；拆成 parser per consumer 会造成不一致诊断。建议独立转换 owner，但先冻结行为清单，不冻结完整 API。

## 后续模型开发约束

新增语法须说明输入形状、MathSemantics 映射、绑定/作用域、source map、诊断、往返损失和消费者。不得默认为 CAS 执行，不得以 UI 展示成功代表解释正确，不得静默改写权威来源。

## 消费示例、首个委托任务与拒绝边界

消费示例：Notebook 用例把已提交 Formula 和显式符号作用域交给 lowering，取得 Expr、source map 与诊断。调用方先确认目标要求（仅预览或要求可计算），检查诊断等级、结果所依据的 Formula/作用域仍匹配，再决定是否将 Expr 送 SymbolicComputation；转换包不自动求值或提交 Entity。未知命令可以保留源 Formula 并返回 unsupported；不得生成空 Expr 继续运行。若两个拼写相同的自由符号处于不同作用域，不能仅按名称折叠为一个 MathSemantics.Symbol。

首个可委托任务：围绕算术、分数、根式、上下标和等式建立有限 lowering 样例，不实现通用 TeX。前置问题是提供公式样例及预期语义/作用域说明，D02 双向保真仍开放。交付含输入 Formula、Expr 结构、source map、诊断和反向投影损失案例；验证不修改源值、失败可见、未完成公式不会被误报完整、相同结构按显式上下文解释。该交付不批准未覆盖语法。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[FormulaModel](../FormulaModel/Design.md)、[MathSemantics](../MathSemantics/Design.md)。

清单中的直接源码消费者：[PlaneFeature](../PlaneFeature/Design.md)、[NotebookFeature](../NotebookFeature/Design.md)、[SpaceFeature](../SpaceFeature/Design.md)。消费者名单不是反向依赖。
