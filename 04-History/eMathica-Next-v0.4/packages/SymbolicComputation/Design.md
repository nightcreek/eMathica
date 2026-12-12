# SymbolicComputation — Design

状态：DRAFT；候选逻辑 Package，未批准、未实现或验证。示意接口不构成产品 API。

## 目标与权威

SymbolicComputation 消费 MathSemantics 的 Expr/关系，提供符号化简、变换、求解与证明强度受限的代数结果。它拥有算法、策略、计算预算和结果证据，不拥有表达式语言本身，也不决定文档对象定义、公式记法、UI 生命周期或通用命令系统。符号化简、等价判断、恒等式验证和数值相等须明确区分；不能把启发式结果包装成证明。

结果状态需表达 proven/conditional/unknown/noSolution/unsupported/failed 等需要的区别，并带条件、假设、诊断、来源依据和算法范围。条件结果不是无条件结论。未完成的计算不能以输入表达式原样返回并伪装成功。

## 依赖与消费者

唯一源码依赖：`[MathSemantics]`。不依赖 Geometry、NumericalComputation、FormulaModel/Interpretation、Sampling、Workspace、UI 或持久化。Geometry工具、Notebook命令和公式用例可由应用层直接构造 Expr 请求并消费其结果，但不因此形成反向包依赖。

## 操作表

| 操作 | 输入 | 输出 / 失败 | 消费者 |
|---|---|---|---|
| 化简/规范化 | Expr、允许规则、预算 | 变换后 Expr + 依据/诊断；规则外结构返回 unsupported | Notebook、解释器用例 |
| 求导 | Expr、Symbol身份、策略/预算 | Expr、条件或不支持结果 | 计算面板、导出 |
| 求解 | 方程/关系、变量及假设 | 解集/条件/unknown/noSolution；不得将“未找到”写成无解 | Geometry适配、CAS UI |
| 检查恒等/关系 | 两个 Expr、假设、证明等级 | proven/conditional/unknown/failed + 检查证据 | 几何约束用例 |
| 取消/预算终止 | request handle、取消条件 | cancelled/budgetExceeded 诊断 | 调用方 |

请求应为值输入；结果携带计算所依赖的表达式/作用域或可验证依据。公开接口不接受 view/Entity 存储操作。

## 跨包流程与接纳

Notebook 用例从一致快照读取源对象，FormulaInterpretation 得到 Expr，构造符号操作请求。SymbolicComputation 返回 Expr + status + conditions + evidence；用例检查状态、结果目标质量与输入快照依据，成功后在 Document 事务创建派生对象并记录 provenance。异步任务晚完成时，不得覆盖已切换输入状态；候选是否替换既有结果由消费目标选择，最后完成者没有优先权。几何约束的条件可由调用方转换为几何诊断，求解包不创建/更新 Geometry 对象。

## 生命周期、取消、兼容与平台

算法任务可以取消并预算受限；取消不证明数学问题失败，也不永久禁止相同输入的等价结果复用。结果缓存归调用方或单独 runtime owner；其资格按消费目标验证。新的算法版本可能改变形式结果，若结果持久化，须记录算法/版本证据及重算语义。MathSemantics Expr schema 变化必须有消费者迁移测试。核心不依赖 Apple SDK。

## 旧项目线索与限制

旧 MathCore 有 Expr、精确有理数、条件假设、CAS backend、导数步骤等大量算法与测试；CommandKit Notebook adapter 体现请求与文档 mutation 分开。旧 GeometrySolver 明确许多约束只返回 conditional，但它未接入旧 App。不可继承 MathCore 单包塞入全部CAS、默认后端就是数学权威、测试规模等于正确性证明或返回 `unknown` 被 UI 当通过的假设。

## 首期范围与验收

首期选择有限代数化简、精确有理运算、微分和受限方程求解；逐能力声明覆盖域。不做通用证明器、全量 CAS 或几何专用solver。验收：所有操作有可区分成功/条件/未知/不支持/预算失败；假设保留；求解“不确定”不变成 noSolution；取消不能留下文档副作用；异步旧结果不能取代新状态结果；纯表达式测试无需 UI。

## 未决与方案比较

未决：规则体系扩展、算法预算可观察性、符号 canonicalization、证明证据可机器校验范围。把CAS并入 MathSemantics 可减少包，但会让语义类型承担大量算法和发布节奏；每种算法独立 Package 则产生碎片。建议计算能力整体设 owner，内部按算法target拆分，证据成熟再决定发布边界。

## 后续模型开发约束

每个算法写出定义域/条件、精度与预算、结果状态、反例/黄金样例、取消行为和不支持策略。不得通过默认规则静默扩大定义域；不得把字符串重写作为结构变换；不得把局部测试 PASS 表述为一般定理证明。

## 消费示例、首个委托任务与拒绝边界

消费示例：FormulaInterpretation 返回方程 `x² = 2` 的 Expr/Relation 与作用域依据后，Notebook 用例构造带预算的 solve 请求。结果若为 conditional，调用方保留条件并可展示候选；只有目标接受该证明/条件等级且输入 Formula 与绑定仍匹配，才可把派生步骤交文档事务保存。`unknown` 不等于 `noSolution`；预算耗尽不能包装成“无解”。若请求含本包不支持的 Geometry 专属节点，应拒绝或给出 unsupported，不可偷偷调用 Geometry 或 NumericalComputation 绕开依赖边界。

首个可委托任务：选一小组精确有理化简与一元受限方程样例，先定义结果状态、条件和预算终止语义，不承诺通用 CAS。前置问题是明确每个样例的定义域/假设与预期证据等级。交付为请求/结果行为案例、成功与非成功对照；验证精确结构结果、条件不丢、取消无文档副作用、异步旧结果不能覆盖新输入。局部样例通过不声称一般定理证明。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[MathSemantics](../MathSemantics/Design.md)。

清单中的直接源码消费者：[PlaneFeature](../PlaneFeature/Design.md)、[NotebookFeature](../NotebookFeature/Design.md)。消费者名单不是反向依赖。
