# SymbolicComputation 详细设计

状态：**DRAFT / 2026-10-14 已实现并测试一个受限纯 Swift 首阶段；公共 API、算法完备性和证据格式均未冻结。** 第 2/33 轮原始验收规格的当前覆盖见 §17。

### 2026-10-14 接口契约实施状态

`SymbolicComputationEngine` 保持同步、typed 的纯 Swift 内核；每个操作可接收 `SymbolicComputationContext`，其中 `functionDomainCondition` 来自 `FunctionDefinition.condition`，`assumptions` 是调用方单独提供的 `MathSemantics.Condition` 列表，另含预算与协作取消信号。两类条件均保留来源标记，不写回 FunctionDefinition；表达式自身除零、根式和实幂条件也继续附于结果。Context、字段名和具体 overload 仍未冻结。

本文中更广的 capability discovery、等价证明、全域定义域分析、完备求解与证书验证仍是设计候选；它们不应被解读为当前 API 已实现。当前支持范围以本文后段“当前真实支持”表及源码/测试为准。

精确求值只以支持的精确规则判定条件。近似求值的 Binary64 值不是条件证明；存在定义域条件时返回 `.conditional` 并保留条件。方程结果只把已知满足条件的有限候选放入 `solutionSet`；每个候选另带 `.satisfied`、`.rejected`、`.undefined` 或 `.unknown` 状态，unknown 候选不被报告为已确认解。全集受条件限制时用 `.conditionalAllValues`。预算、取消、不支持、未定义、数值失败和内部失败使用不同状态。

CAS 内核不创建 Task、不管理 App 生命周期；Plane/App 负责调度、取消信号所有权、候选 freshness 与接纳。规则轨迹仍是算法来源信息，不是通用定理证明证书。

## 1. 职责与前后端隔离

本包对 MathSemantics 的不可变表达式及关系执行符号变换，输出表达式、条件、解的描述及结构化证据。它不拥有函数对象、文档身份或公式书写结构，也不把数值近似当符号证明。

显式底对数节点保留两个子式，微分按 `d(ln(u)/ln(b))` 链式法则生成候选，并收集底数、真数的实数定义域条件。单参数默认底的 `log(x)` 不在语义模型中。

唯一产品依赖：MathSemantics。禁止依赖 Formula、Geometry、NumericalComputation、Sampling、Document、Canvas、Notebook、ProductUI 或 Feature。宿主可以组合这些包；本包不能回调它们的业务。

后端不含公式排版、推导界面、LaTeX 展示字符串、图表、动画或交互文案。推导轨迹是结构化算法数据，供未来独立前端解释；轨迹存在不等于适合教学，更不自动等于机器可验证证明。

不提供几何约束产品工作流、音色设计、网格建模、数据实验或通用命令总线。符号算法中存在的中间图不成为文档关系权威。

## 2. 内部组织及能力范围

一个 Package，内部按 Contracts、Rewrite、Differentiation、EquationSolving、Evidence 分模块。先可使用一个纯后端 target；证据检查与后端依赖确有隔离需求时再分内部 target，不按算法建立独立 Package。

能力由显式构造的计算实例声明，执行时固定规则版本及配置。没有全局可变规则注册器，不使用字符串操作名和 Any 参数表。第三方 CAS 后端将来必须映射同样的条件、完整性及失败语义；不能因后端返回字符串就宣称符合接口。

| 能力 | 首阶段已实现范围 | 明确不承诺 |
|---|---|---|
| 化简/展开/因式分解 | 精确有理常量与受限实表达式；有界分配；单变量有理多项式的 Yun 平方自由分解、有理根提取、判别式二次分类及有界 Kronecker 因子搜索 | 不限预算/任意精度的高次分解；预算或 Int64 中断不得用于宣称不可约 |
| 有理式规范化 | 单变量精确有理系数；递归提取分子/分母，GCD 约分并首一分母规范化；保留原式除数与非正整数幂限制 | 多变量、根式/三角函数、任意精度；约分不会扩大原始定义域 |
| 微分 | 声明身份变量、和差积商、整数幂、`sqrt`、`sin`、`cos`、`ln`、`arctan`、`abs`（在参数非零处的条件导数） | `floor` / `ceiling` / `sgn` / `min` / `max` 普通导数、复变分支、广义导数、任意实幂和高阶混合操作 |
| 求解 | 一元有理系数线性与二次等式；非平方有理判别式返回 typed 根式 | 高次、多变量、联立和一般约束求解 |
| 等价检查 | 单变量有理式；公共定义域值相等或同实定义域且值相等；少量多项式等式假设可条件性建立恒等式 | 非有理输入、一般假设推理、通用定理证明；无法产生精确反例时不判 refuted |
| 定义域分析 | 保留除零、根号与支持实幂的必要条件；求解候选按可判定条件过滤 | 独立、完备的区间奇点分析服务 |

上表是首阶段实现边界，不是 MathSemantics 的结构上限。API 消费 `pi`、实数 `sqrt`、`sin`/`cos` 与有限 typed Condition；当前二次求解已支持一元有理系数 `x²=2` 形状，输出结构化根式，而不会转成显示字符串。各输入节点的规则仍受 §17 中的精确与预算限制。

## 3. 计算接口设计与实现边界

本节列出的 `describeCapabilities` 与通用 `transform` 是设计候选，不是当前公开 API。当前真实 Swift 方法清单和每个结果类型见 `CAS-FRONTEND-API.md`；包内实际入口是独立 typed 方法，未设置字符串操作名 dispatcher。

| 候选入口 | 输入 | 输出 | 消费者责任 |
|---|---|---|---|
| `describeCapabilities`（候选） | 固定计算实例 | 运算/节点/数域范围、证据等级、额度及规则版本 | 当前未实现，不得作为预检 API 宣称 |
| `transform`（候选） | Expr、明确变换目的、假设、预算 | 变换候选、条件、状态 | 当前由 `simplify`、`expand`、`factor`、`normalizeRationalExpression` 等独立方法提供 |
| `differentiate`（已实现） | Expr、目标 Symbol 身份、context | 导数 Expr、适用条件、证据和诊断 | 检查目标变量及条件；当前 App 消费 Plane 一阶微分候选 |
| `solve`（已实现） | Condition 等式、目标 Symbol、context | 有限候选或全集/无值描述、状态与条件 | 仅在算法支持范围内声称完备 |
| `checkEquivalence`（已实现） | 两个 Expr、scope、context | established/refuted/unknown；条件与可选精确见证 | 不采样证明；无反例时保持 unknown |

取消信号随具体请求传入，不提供全局执行管理器。每种输出有局部类型，不设置一个包罗所有数学对象的 MathResult。

## 4. 请求与条件的最小契约

请求包含完整不可变输入、符号作用域、指定数域、假设、操作政策、资源限额及取消信号。身份绑定不得按名字猜测；自由参数不等于未解析声明。首批操作无法处理的参数或 binder 返回 unsupported，而不是任意赋值。

假设由 MathSemantics 的有限 typed Condition 表达，例如 `isDefined(e)`、`ne(e,0)`、比较和有限有序 `allOf`；不是交给字符串引擎重新解释。本包不私建第二套条件 AST 或通用逻辑语言。量词、任意析取/否定及集合推理超出当前上游范围时拒绝；不能用非公开字符串谓词补洞。

区分用户提供的假设、输入固有定义域、算法新增条件和已经证明的条件。用户假设不是系统证明。已发现矛盾的假设返回 inconsistentAssumptions；不能验证其一致性时保留“在这些假设下”的限定，不声称验证过一致性。

预算覆盖节点数、展开增长、中间精确数大小、规则步数、内存与输出轨迹大小。不能只限制输入长度而允许指数级展开。耗尽或取消时明确终止；已完成且有证据的局部变换可作为 partial 返回，不能标成整项完成。

## 5. 输出不能混淆的四个维度

每个操作分别报告执行状态、数学结论、适用条件和证据范围，不用单一 success 混合表达。

- 执行状态：completed、partial、unsupported、cancelled、budgetExceeded、executionFailure。
- 数学结论：依操作分别是候选变换、导数、解的描述或等价判定。executionFailure 不代表无解。
- 适用范围：原数域/定义域、显式假设和附加限制；不能因为表达式消掉分母就扩大函数定义域。
- 证据：采用规则及版本、规则前提、输入输出对应关系、可检查部分与未证明部分。后端声明、规则轨迹、独立可验证证书必须区分。

首期不承诺证书验证器。数学结论可以由已指定算法契约支持，但必须说明保证范围和依据来源，不能给不可验证后端输出贴通用 proven 标签。数值抽样只能作为启发信息，不能升级为恒等证明。

原式不变可合法返回 completed/noChange，前提是明确完成了请求策略范围；没有任何规则支持时返回 unsupported，预算终止则返回对应状态。noChange 不声称不存在更好的化简。

## 6. 定义域与解完整性

`x/x → 1` 必须保留 x≠0；它们作为未限定定义域的函数并不相同。请求“保留原定义域的化简”可以返回表达式 1 加原域限制，消费者不能只摘走 Expr。

`(x²−1)/(x−1) → x+1` 同样保留 x≠1。若目标持久类型无法表达限制，拒绝回写；不能让 UI 选择更好看的式子就丢掉约束。

等价请求需区分“在双方公共定义域上值相等”和“同域同值的函数等价”。对于 x/x 与 1，前一种可在非零实数域成立，后一种不能无条件成立。首期未覆盖的域推理返回 unknown。

求解描述同时给出：搜索域、候选是否已验证、是否完整，以及每个分支条件。首期线性例：`2x+1=0` 得 −1/2；`0x=0` 得整个指定域；`0x=1` 得空集。含未知参数 a 的 `ax=b` 首期可返回 unsupported，而不能未经分支讨论除以 a。候选为空而搜索未完成是 unknown/partial，不是 noSolution。

变换过程乘除含变量表达式时必须记录条件并检查候选在原式中的有效性。微分结果保留原函数适用范围；不能把导数的更大代数定义域直接当源函数可微域。

## 7. 来源、轨迹与结果寿命

结果绑定输入 Expr、声明身份、假设、策略和规则版本。来源映射引用输入结构位置，不引用屏幕坐标；规则步骤包括前后表达式、操作及所需条件。若轨迹截断，标明 traceTruncated；轨迹不完整不等同于计算未完成，但不能把它称完整证明。

输入输出保持不可变；取消不释放仍被返回值持有的必要数据。纯后端可缓存固定输入的结果，但缓存依据包含假设及策略，不能只按字符串公式缓存。跨平台输出排列或形式一致性需独立验证，不默认逐字节相同。

文档保存算法结果时由消费者决定是来源记录、独立副本还是持续派生。执行请求不持有文档写权限；晚到结果只能经目标资格检查使用，不能直接覆盖作者内容。

## 8. 尚未设计领域的消费接口

| 消费者 | 取得的后端数据 | 消费者必须承担/本包不包含 |
|---|---|---|
| Notebook/未来推导前端 | Expr、结构来源、条件、规则轨迹 | 书写投影、步骤讲解、布局、可访问性及用户接受流程 |
| Sampling 符号能力适配器 | 受支持的化简及条件 | 保持原域；化简不是完备定义域分析，不以没有诊断证明无奇点 |
| 未来音频算法领域 | 经条件约束的波形表达式变换 | 时频映射、抗混叠、声道及音色；未支持三角节点必须返回不支持 |
| 未来建模算法领域 | 受支持的导数/代数关系 | 梯度组合、几何角色、法向归一化、奇异点与拓扑；导数不直接是法向 |
| 未来数据分析领域 | 代数模型变换或受支持导数 | 数据集、统计假设、拟合/训练和图表；符号恒等不证明模型适合数据 |
| 几何用例组合层 | 条件解或代数检查 | 几何可行性、退化、构造选择；不能自动创建几何对象 |
| NumericalComputation 上层适配 | 可计算 Expr 与所有条件 | 显式处理数值域/条件，未满足的限制不能丢弃；两个算法包互不依赖 |

这些是未来接入约束，不是已完成的消费者 API。未来需求需要新算法时，扩展 typed 操作或本包内部模块，不能让前端插件替符号后端偷偷改数学语义。

## 9. 调用示例与接纳

```text
read = document.read(effective)                       // 宿主操作
source = formulaAdapter.lowerFrom(read, formulaRef)
if source.incompleteOrUnsupported: return source.diagnostics
result = symbolic.transform(source.expr, preserveDomainSimplify,
                            explicitAssumptions, budget, cancel)
candidate = adapter.retainExpressionConditionsAndEvidence(result)
host.offer(candidate, source.readBasis, targetRequirements)
// 用户选择接受后，另起文档用例；不得仅把result.expr覆盖原定义
```

数值消费需要适配器把结果条件转换成可检查限制。若条件不能由当前数值请求表示或检查，则不发起声称等价的替换求值；可以继续使用原输入。固定捕获的导出可消费其捕获版本的结果，与当前文档的最新资格分开。

## 10. 基线验收规格（当前覆盖见 §17）

| ID | 案例 | 要证明的行为 |
|---|---|---|
| S01 | 1/2+1/3 | 精确5/6，无显示字符串或文档变更 |
| S02 | x/x 化简 | 保留 x≠0；不能无条件等同常数函数1 |
| S03 | (x²−1)/(x−1) | x≠1 不因约分丢失 |
| S04 | x² 对 x 求导；同名不同身份 y | 正确变量绑定，不能按显示名误判 |
| S05 | 2x+1=0、0x=0、0x=1 | 分别返回单解、整个指定域和证据支持的空集 |
| S06 | ax=b、三次及以上方程 | 超出首批支持时明确拒绝，不漏分支或私造根式节点 |
| S07 | 相同表达式不同假设 | 不混用缓存或抹除条件 |
| S08 | 展开中预算耗尽/取消 | 不把部分候选标为完整化简或无解 |
| S09 | 输入原样返回 | noChange、unsupported、终止状态区分 |
| S10 | 等价性两种域政策 | 公共域值相等不冒充同域函数等价 |
| S11 | 轨迹截断、后端无证书 | 明确证据范围，不伪称完整机器证明 |
| S12 | 模拟后端错误与矛盾假设 | executionFailure / inconsistentAssumptions 不映射为noSolution |
| S13 | 输出适配丢条件的反例 | 目标拒绝回写或替换，保留原数学定义 |
| S14 | 依赖及公共类型检查 | 仅 MathSemantics，无 UI、布局、Geometry、Document 类型 |

正确性验证采用独立代数案例、反例和输入域边界；数值抽样只作补充，不能独自证明规则。原始设计阶段所列验收项没有全部完成；本轮实现和已验证子集见 §17。

## 11. 未决与迁移

待后续实验证明：条件载荷如何与上游语义长期兼容、规则可靠性与轨迹格式、证书可检查范围、资源上限、结构位置稳定性。首期限定范围避免抢先建立全能条件引擎；所需能力不足时明确不支持，不扩大数学结论。

旧 MathCore/CAS 文档只作迁移参考，不复制其目录和兼容层；旧求解结果不得被当作已接入本版消费者。下一包 Sampling 可消费本包的条件化变换，但其独立定义域分析需求仍需另设计，不自动计为已有能力。

设计交付包含上述输入输出、错误、前后端边界及未来消费契约；现有算法验证范围见 §17。未引入全局注册机制，也没有改动 MathSemantics 的权威表达式树。

## 12. 第33轮：新增节点的能力协商与操作边界

本轮仅细化 SymbolicComputation。MathSemantics 可**表示**新节点，不代表每项符号操作已实现规则；`describeCapabilities` 必须按操作、输入节点族、数域、假设形状、目标完整性与证据等级报告能力，不能给出一个笼统“支持 sqrt/trig”的布尔值。实际请求仍需完整遍历和预算检查。未知节点或未知条件不能在遍历中被跳过；不支持的子树即使不在显示的主 Expr 中，只要位于必要 Condition 里仍影响本次请求。

| 上游结构 | 首期可作为何种输入 | 变换与失败边界 |
|---|---|---|
| `pi` | 精确实数常量节点 | 可原样保留或参与明确列出的精确代数规则；不可把浮点近似代入后标为精确证明 |
| `sqrt(e)` | 实数主根，定义前提 `e≥0` | 只处理已声明且可检查的局部规则；`sqrt(x*x)` 不无条件改为 `x`；无规则时返回原样局部完成或 unsupported，取决于请求目的 |
| `sin(e)`/`cos(e)`/`tan(e)`/`sinh(e)`/`cosh(e)`/`tanh(e)`/`ln(e)` | 内建节点；三角参数为弧度，双曲函数定义域为全体实数 | 可按原结构透传；tan 要求 `cos(e)≠0`，ln 要求 `e>0`；精确特殊值/求导规则须单独声明与验证；一般 `f(e)` 不因此受支持 |
| `eq/ne/lt/le/gt/ge` | typed Condition；`solve` 只接明确的等式形状 | 条件不是数值 Expr；不等式求解、任意条件联立不随节点可表示而自动支持 |
| `allOf`、`isDefined` | 有限条件组与定义性前提 | 保留每项及声明身份，空 `allOf` 只表示无附加假设；无法判定定义性时返回 unknown/unsupported，不把它当 true |

能力表须再区分 `transform`、`differentiate`、`solve`、`checkEquivalence`。例如 `pi` 作为与目标变量无关的常量可在受支持微分规则下得到零，但这不能推出 `sin(pi)` 已能精确化简。首批 `solve` 仍只保证一元有理系数线性等式；`x²=2` 的根式表示能力不构成求解算法或完整性证明。对不依赖目标变量的复杂子表达式，只有完整依赖遍历与定义域证据都成立时才能把它当系数；仅因其外观是函数节点不能假设为常数。

输出对“不变”至少区分：请求策略已完整检查且合法保留原式、该节点在当前操作下没有规则所以 unsupported、以及预算/取消造成未完成。不能用 `completed/noChange` 掩盖某必要 Condition 尚未遍历。首期可选择保守拒绝新规则，只要不删除输入结构、条件或伪报完整数学结论。

## 13. 条件化变换结果的最小输出语义

`transform` 与 `differentiate` 输出至少分别保留四项：固定输入及其作用域依据、候选 Expr、**原输入定义范围**、本次规则额外要求或导数可用范围。条件采用 MathSemantics Condition，并在回执中标明来源是用户假设、原式固有要求、规则前提还是已证明条件；来源标记不是另一份可编辑数学定义。无法以当前有限 Condition 表达的必要限制，不能通过返回新 Expr 后附一段自然语言来冒充可供机器消费的等价结果；应返回 unsupported/unknown 或只提供不可自动回写的探索信息。

默认的“保留原定义域”政策要求候选在原式有定义的每个输入上保持所请求的关系，且不能暗自扩展原定义域。若只是**在额外前提下**成立，结果必须显式标注为条件结论；不能让 FunctionDefinitions 直接替换原 Expr 并把作者函数缩域。例子：

- `x/x → 1`：新 Expr 为 `1`，保留 `x≠0` 或等价、可检查的原式定义条件；单独取 `1` 会扩大定义域。
- `sqrt(x)^2 → x`：原式要求 `x≥0`；即使新 Expr 在所有实数可求，也必须保留原范围。
- `sqrt(x*x) → x`：在全体实数上不成立；若只证明 `x≥0` 分支，必须标成受限条件结论，不能作为原函数的无损化简。
- `sin(pi) → 0`：只有后端声明了精确恒等规则并在指定证据等级下完成时才能声称成立；浮点三角求值接近零不是证据。

带条件的结果传给 FunctionDefinitions 时，宿主必须把主 Expr、共同或相应分量 Condition、原范围、声明身份及必要来源组成**一个**候选定义，再由领域校验和 Document 原子提交；条件无法表达、证明范围不够或目标不接受缩域时拒绝回写。Formula 只负责分别投影 Expr/Condition 的书写；Document 只负责原子作者状态和目标资格，本包不导入它们。

## 14. 证据、反例与完成状态

保留已有四维输出：执行状态、数学结论、适用条件、证据范围。新增节点不能让 `established` 退化为“后端算出了一个值”。当前无独立证书验证器，规则轨迹只说明所用规则；如要给某规则结果更强的保证，须先列出可机械核查的前提、精确运算和独立反例测试。规则尚未实现或未经验证时，设计中的数学例子只是验收目标，不是实际已证明结果。

`checkEquivalence` 的 `refuted` 需要一个在声明比较域内、满足假设且两侧均按该比较政策可判定的反例，并报告其精确性。仅有近似采样差异而误差区间重叠时不得给出决定性反驳；采样相同更不能给出 `established`。比较“公共定义域上值相等”与“同域同值”仍是两种独立任务，前者不能为后者代言。`solve` 的“无解/全集/有限完整解”必须同时有覆盖指定搜索域的完整性证据；超预算、缺根式求解规则、部分候选验证或条件未判定，都返回 partial/unknown/unsupported，不能空列表表示无解。

条件判断至少区别 provedTrue、provedFalse、mathematicallyUndefined、unknown、unsupported、executionFailure。对 `isDefined(e)`，后端不能处理 `e` 时是 unknown/unsupported，不是已证明 false；`allOf` 的执行可提前发现失败，但结果仍需保留尚未检查的其他条件。矛盾的用户假设若被可靠发现，返回 inconsistentAssumptions；若未能证明一致或矛盾，结论保持“在该假设下”的条件性，不能自动消除前提。

## 15. 消费者接收与包内扩展

| 消费方 | 从本包接收 | 接收前必须核对 |
|---|---|---|
| Plane / Notebook 推导用例 | Expr、typed Condition、来源位置、操作范围与证据 | 目标对象仍适用，用户是否接受；结果不是自动作者修改 |
| FunctionDefinitions 适配器 | 条件化 Expr 或导数候选 | 原函数签名、共同/分量条件、域与绑定能否无损承接；不能只复制 Expr |
| Sampling 的宿主能力注入 | 可选择的预处理候选及其条件 | 原函数域、未知条件与采样质量；本包不提供完备奇点分析 |
| Geometry / Modeling 组合层 | 符号半径、导数或代数候选 | 退化/拓扑/几何角色由领域判断；符号表达式不是数值长度或法向 |
| AudioCreation / DataAnalysis 组合层 | 表达式变换或导数的固定结果 | 音频带宽、数据缺失与统计含义分别由领域负责；不以符号等价证明产品适用 |
| Persistence / Export 宿主 | 被作者明确接受的定义或固定推导制品 | 未接受的临时结果不写作者定义；导出声明条件、证据与格式损失 |

包内新增规则时，先登记其操作、节点形状、前提 Condition、精确结论与失败路径，再用独立数学例子检验；新增规则不要求增加 Package 或前端类型。纯后端继续只依赖 MathSemantics。任务取消用于资源控制，异步结果是否仍适用由外部目标按固定输入与质量重新检查；不能给结果设置全局 `isCurrent`。

## 16. 第33轮历史行为规格（当前覆盖见 §17）

以下新增 S15–S30；旧 S01–S14 继续保留。每项需固定输入结构、假设、能力宣称和预算，并检查完整回执而非只看显示后的式子。

| ID | 案例 | 必须观察到 |
|---|---|---|
| S15 | 精确 `pi` 与近似 3.14159 同时作为输入 | 不混同精确性；近似相等不能成为符号证明 |
| S16 | `sqrt(4)`、`sqrt(-1)` | 若声明精确平方根规则，前者为 2 且有规则依据；后者在实数域未定义，不返回复数 |
| S17 | `sqrt(x*x)` 请求无损化简为 `x` | 全实数拒绝该改写；有 `x≥0` 时也标为条件性而非原域无损 |
| S18 | `sqrt(x)^2 → x` | 原式 `x≥0` 限制随结果保留 |
| S19 | `sin(pi)` 和 `cos(0)` | 只有精确规则已宣称并验证时给结论；否则原样/unsupported，不用浮点近似冒充 |
| S20 | 对 `sin(x)` 求导但后端未声明该规则 | 返回 unsupported；不能凭上游节点存在推断已支持 |
| S21 | `pi` 对 x 求导，另有同名不同身份 x | 仅基于声明身份判定依赖；不按名字或数值近似 |
| S22 | `eq(x,1)` 送 solve，`lt(x,1)` 送 solve | 前者按线性能力处理；后者明确不支持而非当布尔数值 |
| S23 | `x²=2` 可表达根式但请求首批 solve | 当前一元有理系数二次求解返回 typed 精确根式候选（与 `±sqrt(2)` 等价）；完整性仅在支持条件内声明，见 §17 |
| S24 | 条件只引用 z，主 Expr 不引用 z | 假设与依据仍含 z；不能按主 Expr 的自由符号列表删条件 |
| S25 | `isDefined` 内含不支持节点、`allOf` 有未检查项 | unsupported/unknown 与未检查项保留，不映射成 false/true |
| S26 | `x/x → 1` 交给 FunctionDefinitions | 条件与原域一起进入候选；丢条件的提交被拒绝 |
| S27 | 公共定义域和值等价 vs 同域同值 | `x/x` 与 1 可得不同结论；不能共用一个“equivalent”标记 |
| S28 | 近似采样出现差异但误差交叠 | 不给精确 refuted；相同采样也不给 established |
| S29 | 未支持子树藏在 `allOf`，另有预算耗尽 | 分别返回 unsupported/partial/budgetExceeded 的适当状态，不报 completed |
| S30 | 异步旧结果在 Document 取消/新建目标后到达 | 本包不写作者状态；目标重新检查依据、条件、质量后方可复用内容 |

以上保留第 33 轮编写时的验收目标；当前代码实现及已执行用例不能自动视为所有 30 项均完成，具体覆盖与未实现规则见 §17。

## 17. 首阶段实现与验证记录（2026-10-14）

### 实现路线决策

选择自主实现的纯 Swift typed backend，直接消费并返回 `MathSemantics.Expr`、`Condition` 与 `Symbol`。该路线复用现有语义权威，不建立平行 AST，也不需要 LaTeX/字符串往返。离线运行、macOS App 内同步可调用、有限精确算术、统一的状态/条件/诊断和 SwiftPM 跨平台潜力满足当前首阶段需求；`Int64` 有理数边界、算法覆盖有限和 Swift 后端需自行维护是明确成本。

审查过 SymPy（成熟 Python 符号系统）和 SymEngine（C++ 符号系统）。SymPy 会为原生 Swift App 增加 Python runtime/进程或桥接与分发负担；SymEngine 则需要维护 C++/Swift 边界、构建配置和 typed Condition 映射。两者的成熟能力并不自动解决 eMathica `MathSemantics` 对接、域条件与结果接纳。当前选择控制了首阶段集成成本和许可面，并不排除未来在本 Package 内增加可替换后端适配层。[SymPy 项目](https://github.com/sympy/sympy)、[SymEngine 项目](https://github.com/symengine/symengine)。

### 当前真实 API 与能力

`SymbolicComputationEngine` 对外提供 `simplify`、`expand`、`factor`、`normalizeRationalExpression`、`checkEquivalence`、`substitute`、`evaluateExactly`、`evaluateApproximately`、`differentiate` 和 `solve`。结果返回结构化候选、输入/解关系、MathSemantics 条件、来源类别、规则轨迹、执行状态与诊断。符号操作只用 checked exact arithmetic，不会溢出后静默转成 `Double`；近似求值是单独命名的 Binary64 路径。

| 能力 | 当前已支持 | 边界 |
|---|---|---|
| 精确数与化简 | `Int64` 有理数四则运算、整数幂、可精确求出的有理次幂、精确平方根；常量折叠、单位元/零、双重负号、`x/x` | 数值越界返回 diagnostic；`pi`/一般三角表达式保留为 typed 节点，不强行数值化 |
| 展开 | 有界的乘法分配及非负整数幂展开 | `maximumSteps`、展开项数和次数预算耗尽时返回 budget 状态 |
| 因式分解 | 单变量有理系数多项式；Yun 重数分解；有理根提取；二次判别式分类；对次数不超过预算且中间精确运算可表示的高次本原整数多项式，使用 Kronecker 搜索分裂因子并在完整穷尽时证明其有理不可约 | 多变量、超出预算或 Int64 的输入；当前算法不使用模素数分解与 Hensel 重组，也不处理需要代数数域的因子 |
| 代入 | 按 `Symbol` 声明身份递归代入，并检查代入后的实数定义条件 | 没有自由字符串名称替换；无法判定条件时保留 typed 条件 |
| 精确/近似求值 | 有理数/可精确根式精确求值；另提供 Binary64 `sqrt/sin/cos/power` 近似 | 正切与指数目前可被变换与求导，但本包的近似求值显式 unsupported；三维绘图使用 NumericalComputation |
| 符号微分 | 常数/变量、和差积商、整数幂、平方根链式法则、正弦/余弦/正切/指数链式法则 | 非整数符号幂不支持；返回输入定义域和保守的导数域条件，正切的导数域包含 `cos(argument)≠0` |
| 方程求解 | 单变量实系数线性/二次等式；线性单解、全集/空集及二次有限根 | 不等式、多变量、高次及一般参数分支不支持；未决条件返回条件性结果并逐候选保留状态 |
| 定义域与错误 | 除数非零、非正/负幂底数、偶次有理幂、实平方根条件；非法实幂/除零/溢出/预算诊断 | 条件分析仅针对支持的节点和变换，不是完整定义域或奇点证明 |

### Formula / App 调用关系

```text
Formula authoring
  → PlaneFunctionDefinitionHost accepts typed Expr + Symbol
  → PlaneFunctionDownstreamInput(output, parameter, FunctionDefinition identity/revision)
  → App PlaneCASAction.differentiate
  → SymbolicComputationEngine → typed derivative + conditions + diagnostics
  → app-owned candidate display; original Formula/FunctionDefinition remain unchanged
```

eMathica App target directly links `PlaneFeature`, `MathSemantics` and `SymbolicComputation` in addition to its existing Plane UI products. The visible “Differentiate accepted function” action uses the same helper as the App integration test and retains a `FunctionDefinitionBasis`; a candidate only displays for that accepted identity/revision. The display formatter is presentation-only; CAS exchange remains typed `Expr`/`Condition`.

### 自动验证覆盖

2026-10-14 `swift test --package-path 02-Packages/SymbolicComputation` covers exact rational arithmetic, `x/x` domain retention, declaration identity, expansion/factoring, differentiation, sqrt/trig derivative conditions, linear/quadratic solving, exact versus approximate output, invalid real powers, substitution, evaluation budgets and overflow handling. The App test exercises a live `PlaneRealtimePlotModel` accepted Formula source and confirms that its original expression remains intact after constructing a derivative candidate. See [Sampling & CAS integration report](../../03-Validation/Sampling-and-CAS-Integration-2026-10-14.md) for exact counts and build/runtime boundary.

### 明确未实现

精确一元有理式规范化和受限等价判断现已实现，支持范围与限制见 `CAS-FRONTEND-API.md`。这不是通用定理证明：任意用户假设推理、超出有理式子集的表达式，以及 irrational excluded roots 的定义域反例仍未支持。`checkEquivalence` 仅在带精确见证时返回 `refuted`；整数有理点搜索未找到见证时返回 `unknown`。规则轨迹不是外部可验证证明证书。积分、极限、联立/不等式/高次方程求解、完整符号化简仍未实现。因式分解 Kronecker 规则仅在内部完整穷举且精确运算成功时支持不可约结论；模素数因式分解与 Hensel 提升尚未实现。没有后台任务/并行 CAS service。当前 App UI 只展示显式用户触发的一阶导数候选；不自动修改或持久化 Formula。纯 SwiftPM 包测试不是全平台验证，macOS App build/test 也不等于所有产品工作流验收。

## 18. CAS-S07：typed 原函数族与验证（DRAFT）

本节 supersede 了 §17 中“积分尚未实现”的当前状态描述；该表述保留为历史基线。当前新增操作由 `SymbolicComputationEngine.integrate(_:withRespectTo:context:)` 提供。输入变量是已有 MathSemantics `Symbol`，仍是输入 Expr 中的自由声明；本实现不引入 bound integral Expr、不创建作者 Symbol，也不改写输入。

### 18.1 结果契约

`SymbolicIntegrationResult` 保留原 integrand、指定变量、带来源的输入定义域/函数域/调用假设、非积分自由符号参数、执行状态、分支域覆盖、原函数族完整性、诊断及规则轨迹。`PrimitiveComponent` 含分支 `Condition`、原函数代表 Expr、opaque `IntegrationConstantIdentity`、该常数可依赖的参数声明、验证域和 `PrimitiveVerificationState`。每个组件的常数身份独立于显示名，重复调用也产生新身份；身份不持久化。参数 `y` 在 `∫xy dx` 中保留为自由参数，并列入 `C(y)` 的允许依赖范围。

四个结论相互独立：

- `SymbolicComputationStatus` 表达执行完成/partial/unresolved/unsupported/undefined/budget/cancel/failure。
- `PrimitiveVerificationState` 表达逐候选 verified/conditional/trustedRuleCandidate/unknown。
- `IntegrationDomainCoverage` 表达完整/部分/未知的域覆盖。
- `PrimitiveFamilyCompleteness` 表达完整/部分/未知的全体原函数族。

算法未得结果用 unresolved；不支持的幂形状用 unsupported；超预算、取消和精确算术错误保留各自执行状态。算法没有证明“非初等”判定，不能以空候选宣称无原函数。

### 18.2 当前积分规则切片

已实现规则：精确有理多项式（含常数、和差、线性项、单项式及其有限多项式组合）、与积分变量无关因子的乘法、独立常数、`sin(x)`、`cos(x)`、`1/(x-a)`（`a` 为精确有理常数）、`1/(1+x²)`、`sqrt(x)` 以及正指数、偶分母的 `x^(p/q)`。多项式积分使用既有精确有理系数表示；对带一个独立参数的乘积（例 `x*y`）以按声明身份进行的依赖分析提取常系数。当前不实现任意有理函数部分分式、通用换元、非线性三角复合或参数依赖奇点分解。

对于 `1/(x-a)`，仅当线性根 `a` 可精确识别时才返回 `x<a` 与 `x>a` 两个分支，分别使用 `ln(a-x)` 与 `ln(x-a)`，并产生独立常数。该识别规则精确覆盖原有除数非零域。两种组件域来自受限的线性分支构造，不是通用区间/连通性引擎。复合积分中两个独立分支集合做笛卡尔组合时，当前覆盖结果降为 unknown/partial，不伪称组件互斥或完整。

`sqrt(x)` 返回 `(2/3)x^(3/2)`，候选的输入定义域为 `x≥0`；精确导数比较限于 `x>0`，因端点 `x=0` 的单侧导数/连续延拓尚未纳入证明器，组件标 conditional、域覆盖 complete、解族完整性 partial。对其他受支持偶分母正有理幂采用相同边界策略。

### 18.3 正确性证据与限制

每个返回候选均在请求预算和取消机制下作符号求导；候选与 integrand 先走已有精确有理等价器，再走受限的精确多项式/单项式规范表示。平方根仅在验证投影中转换为等价的 `x^(1/2)` 结构。没有调用采样数据作证明。`rules` 是算法轨迹，不是独立证明证书。对于无法用现有代数形式比较的候选，验证不会标 verified；调用域或假设受限时即使代数恒等也只作 conditional。

域约束保留来源：输入表达式自身的 `isDefined` 要求、除数非零、根式/有理幂域、FunctionDefinition 的域条件及显式 assumptions 不与结果常数或候选混淆。调用假设尚未有一般一致性与蕴含检查；只要传入外部域限制，覆盖/完整性不会无条件升级。Condition 无析取或通用区间，组件数组只覆盖可精确建立的有限线性分支。

### 18.4 接入与未实现能力

独立测试 target 以 `import SymbolicComputation` 调用公开接口；Package 产品仍只依赖 MathSemantics。SageMath 只由开发测试经显式 `SAGE_EXECUTABLE` 运行，缺失时差分测试失败，不再静默跳过。Formula 的 `ln`/`arctan` 应用记法可降低到同一 MathSemantics Expr；NumericalComputation 提供 Binary64 观测，不进入积分验证证据。App 尚无积分 adapter/UI；FunctionDefinitions、Document 和 Sampling 作者状态/请求契约未改变。

定积分、一般 log、绝对值、指数与其他反三角节点、Piecewise Expr、积分 binder、一般参数化分支、通用有理函数积分、符号证明证书和积分结果持久化均未实现。本设计保持 DRAFT，不代表通用初等积分器。

## 19. 有界有理函数积分（CAS-S08）

CAS-S08 在 §18 的 typed 原函数契约上增加一元精确有理函数分解与多有理极点分支。MathSemantics 仍是表达式/条件/符号的唯一权威；新增分解器是 SymbolicComputation 内部算法，不公开另一套多项式或有理式 AST。

### 19.1 分解与系数求解

对可解析的一元有理输入，复用 `rationalFunctionForm` 生成约分后的精确分子/分母，同时保留原始分母及负幂生成的排除多项式。精确多项式长除分离多项式部分与真分式部分。既有多项式因式分解给出有理一次因子和有理不可约因子；有界有理线性系统求解各因子幂对应的真分式系数。每个基向量以 `D / q^k × x^j` 构成，使用 checked `ExactNumber` 高斯消元。实现重新组装通分后的分子系数并要求与真分式分子逐系数相同；不满足时是内部失败，不返回分解结论。

受支持的积分因子为：

- 所有能完整提取的有理一次因子及其重复幂。一次幂产生带分支的自然对数；更高幂使用精确幂积分。
- 一次幂实不可约二次因子 `x²+bx+c`（首一，判别式负），分子次数小于二时分解为 `α q′ + β`，组合 `α ln(q)` 与反正切项。
- 当 `sqrt(c−b²/4)` 是有理数时，现有验证器通常可独立精确确认结果；若其为无理平方根，Expr 仍能表达候选，但若求导恒等式不能被内部精确规范器证明，结果保留 `.trustedRuleCandidate` / 未知完整性，不冒充 `.verified`。
- 假分式先精确长除，再积分多项式部分和真分式部分。

多个一次极点的系数共同由一次分解求得，而非按输入 AST 逐项拼接。结果的各分支代表都通过对原始输入求导的精确验证；SageMath 差分只作独立测试证据，不用于 Swift 运行时结论。

### 19.2 实定义域分支与常数

定义域切点来自约分后分母及输入原始排除多项式。完整因式分解可知的有理一次根，连同显式 `x ≠ r` 的有理上下文条件，经精确有理数比较排序并去重；每相邻切点生成一个开区间 Condition。组件按区间从左至右输出，每个组件新建独立的 `IntegrationConstantIdentity`。对数因子在每个区间按 `x−r` 的符号选择正参数 `x−r` 或 `r−x`，不引入未实现的 `abs` 节点。

约分不能丢失输入域洞，例如 `(x²−1)/(x−1)` 仍在 `x=1` 排除并拆成两个连通组件。简单的直接有理上下文不等式用于移除可证明为空的分支；其余假设仍保留在组件域中，且上下文受限调用将覆盖/原函数族结论保守降级。当前没有通用区间或集合引擎。

若排除多项式含实无理代数根、参数化根，或剩余不可约因子次数超过可积分规则，算法返回 unresolved/unsupported、unknown 覆盖，不报告全域完成。重复不可约二次因子的递推积分暂不支持。整数有理系数与矩阵消元受既有 `Int64`、次数、步骤和展开预算约束；精确溢出、预算及取消均保持原执行错误语义。

### 19.3 核心能力边界

支持的代表输入包括 `1/(x²−1)`（三个实分支）、`1/[x(x−1)]`、`1/(x−1)²`、`(x²+1)/(x−1)`、`(2x+1)/(x²+1)` 与 `1/(x²+4)`。精确部分分式分解是内部可测试步骤，不增加公共 API；前端仍只调用 `integrate(_:withRespectTo:context:)` 并消费 `SymbolicIntegrationResult`。

本轮没有实现代数数域因式分解、Hermite reduction 全算法、部分分式一般复根、重复二次因子积分、定积分、通用条件集合或 App 积分交互。SageMath 10.9 的有理函数 API 与符号积分输出用于研究和差分对照，但不进入产品依赖。S08 的详细支持矩阵、命令与证据见 `CAS-S08-RATIONAL-INTEGRATION-REPORT.md`。

## 20. 主线消费者整合（2026-11-07）

S01–S08 接受既有 `Expr.naturalLogarithm` 和 `Expr.arctangent` 节点；CAS 不新增同义 Expr case。完整 Debug 与 Release SwiftPM 各通过 54 项（各含实际运行的 3 项 SageMath 10.9 差分）。保持条件、分支和证明边界；无通用积分、积分模板自动提交、或新 App CAS 页面。
