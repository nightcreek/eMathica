# MathSemantics — 详细设计草案

状态：**DRAFT / 2026-10-10：最小 Expr core、Symbol identity / flat scope、Condition/built-in Expr，以及 validation/resource budget/traversal 首片已在独立 SwiftPM Package 编译并通过 18 项 Swift Testing 用例。** 当前实现仅覆盖已知 Expr / Condition 节点；其他伪接口仍非可编译签名，全部 public API 保持 DRAFT。

D04 阶段与下一道门槛见[架构决策状态表](../../03-Validation/Architecture-Decision-Status.md)。

## 1. 职责与权威

MathSemantics 拥有跨数学领域共享的**数学语义值**：表达式、符号引用、关系和精确常量，以及这些值必须满足的结构不变量。它回答“表达式结构表示什么、符号绑定到哪个语义声明”，不回答“算出什么数”“几何对象怎样定义”“公式怎样输入或排版”。它是值模型与结构校验边界，不是 CAS、数值运行时、文档仓库或通用类型注册中心。

Formula 包内的书写结构 target 拥有记法值，语义解释 target 将记法明确转换为 MathSemantics 值并带回来源映射与诊断。Geometry 拥有点、线、圆等几何定义和构造引用。Formula 与 Geometry 都可以直接依赖本包，但彼此没有源码依赖：MathSemantics 不导入二者，也不因它们的用例给表达式核心加入 UI、文档 Entity 或几何专属类型。文档对象身份由统一 Document 包定义；本包的 Symbol 身份只表示数学作用域内的符号声明，不得替代 Entity ID、对象标签、公式位置或展示实例 ID。

对同一作用域声明，引用携带稳定的语义身份；名称是显示/输入线索，不是绑定键。两个作用域中都叫 `x` 的符号是两个声明；同一声明在表达式多处引用才指向同一符号。MathSemantics 不生成文档对象身份，也不要求 Symbol 标识跨文档永久不变。表达式树是不可变值；编辑器产生新候选值，由上层事务决定是否提交。

旧项目的 `MathCore` 可提供 Expr、精确有理数、条件/假设和 CAS 使用样例；同一实现域还容纳了坐标、二维采样等职责，适合作为防止核心继续膨胀的反例。迁移只提取经审查的语义案例和消费者需求，不复制旧 Package 的源码边界或兼容 facade；旧实现与测试不能证明新节点语义、平台可移植性或数值结论。

## 2. 依赖及包内 target

唯一允许的**内部 Package 源码依赖为空**。不依赖 Formula、Geometry、Document、SymbolicComputation、NumericalComputation、Sampling、Apple 专属平台 SDK、自建 Foundation/Shared 包或外部计算库。消费者在自己的依赖闭包中接入本包，不产生反向依赖。首期不得通过传递 import 让 Formula 与 Geometry 相互调用。

同一 Package 内可按实际隔离需要设 target，但这不增加 Package 数，也不自动形成公共 API：

| 内部 target 候选 | 责任 | 内部 target 依赖 |
|---|---|---|
| `MathSemanticsModel` | Expr、Symbol、Binder/引用、Relation、精确数字值及结构相等所需的不变量 | 无；尽量保持可跨平台的值类型 |
| `MathSemanticsValidation` | arity、绑定闭合、符号引用一致性与结构诊断 | Model |
| `MathSemanticsTraversal` | 有序子节点、符号/关系引用枚举与结构替换原语 | Model；必要时依赖 Validation，不依赖算法包 |

首批可以先用一个 target，只有构建隔离、独立测试或实际消费闭包证明有收益时再拆。不得预建 `Core/Protocols/Services/Registry` target 群，也不得把求值、化简、几何 dispatch 塞回 Model。跨 Package 依赖清单仍只有 MathSemantics 无内部依赖。

## 3. 初始接口实验范围（历史基线）

本节保留最早接口实验的范围；第10–14节补充当前设计候选，二者都未实现。最早实验只覆盖下面的**可表示结构**。结构可表示不意味着本包能证明恒等、求值或判断定义域；运算结果由各自计算消费者给出。

| 类别 | 首期可构造/校验 | 语义边界与拒绝条件 |
|---|---|---|
| 精确常量 | 有符号整数；分子/分母精确有理数 | 有理数按约分和正分母规范结构比较；零分母拒绝构造。浮点近似值、单位量、复数先不进入首期精确常量 |
| 算术表达式 | 加、减、乘、除；整数次幂 | 保留运算结构，不自动化简；负整数幂可表示，但零底数是否可定义交给求值器诊断；非整数/符号指数暂不支持 |
| 符号 | 自由符号引用、显式绑定声明及绑定变量引用 | 引用必须解析到作用域中的单一声明；重名不合并；自由变量仍引用合法声明；是否需要数值赋值取决于消费操作，结构校验不要求其数值已知 |
| 关系 | 等式结构 | 首期不等式/其他关系种类返回 unsupported；表示等式不等于其为真，也不提供证明 |
| 未知扩展 | 可在有界、可辨识的扩展边界留存不透明载荷的可能性 | D04/编码契约未定前不承诺可编辑、可解释或可重存；校验/运算不能跳过未知子树继续报成功 |

三角函数、微积分运算、集合/逻辑、单位、矩阵/张量、极限、近似浮点字面量和领域对象不是首期支持项。它们可以在后续经节点提案加入，但不能以自由字符串节点绕过输入、绑定、域条件和消费者责任。

## 4. 少量公开入口草案

下表限定首期公开入口为五类。返回结构是**行为字段语义**，不是冻结的 `Result` 大联合类型；具体错误枚举保持局部、按入口定义，不创建万能 `MathResult`。本轮的 scope validation 已有真实实现，见其对应行；其余伪接口仍是设计候选。

| 入口（示意） | 输入 | 正常输出载荷语义 | 拒绝/边界输出 | 主要消费者 |
|---|---|---|---|---|
| `makeSymbol(name, scope, declarationKey)` | 显示名、作用域上下文、该声明的调用方键 | Symbol 引用：语义声明身份、作用域归属、可显示名称；名称可变但身份不因此合并 | 缺少作用域/声明键或同一作用域内键冲突时返回局部诊断；不接受 Document Entity ID 冒充符号键 | FormulaInterpretation、Symbolic/Numerical 消费者 |
| `makeExpr(node, children)` | 首期节点种类及有序子表达式 | 不可变 Expr 值；子节点顺序与精确常量结构保留 | arity 错误、零分母、无效已知节点拒绝并定位节点；未知节点只返回 unsupported/opaque 状态，不假定可计算 | FormulaInterpretation、Geometry、计算消费者 |
| `SymbolScope.validate(_ expression: Expr, using:)` / Condition overload | Expr 或 Condition、目标 immutable scope、`MathSemanticsResourceBudget` | 成功表示当前节点集中的 resolved references 属于目标 scope，且 scope/tree 在预算内 | `invalidReference` 区分 foreign scope / missing declaration；`resourceLimitExceeded` 给出 limit/maximum/observed lower bound；不求值、不重绑定、不修补 | FormulaInterpretation、Feature 提交适配器 |
| `compareStructure(lhs, rhs, policy)` | 两个 Expr 和明确的结构比较政策 | equal/notEqual/indeterminate；约分后的有理常量按结构规范规则比较，符号身份必须一致 | 含不可解释未知节点时返回 indeterminate；不输出“数学等价”结论 | 编辑缓存、结构变换验证、消费者测试 |
| `childrenAndSymbols(expr, traversalPolicy)` | Expr 与未知扩展遍历策略 | 保序子节点与可解析符号引用；附不完整/unsupported 诊断 | 策略不允许穿透未知节点时停止于该节点；不得跳过它后伪造完整符号清单 | 计算、诊断、适配器及工具 |

`compareStructure` 的 `equal` 表示在定义的结构规范下相同，不表示记法相同，也不表示所有数学语境中等价。比如 `1/2` 与 `2/4` 可因有理常量规范化而结构相同；`x+x` 与 `2*x` 结构不同，即使消费者在某定义域可证明数学等价，也必须由符号能力及其假设/证据返回。仅有名字相同的自由符号若身份不同则结构不相等。MathSemantics 不提供另一个等价入口，也不将等价性塞进结构比较参数。

错误按发生层次区分：已知节点结构非法、引用/作用域不合法、节点语义不支持、消费者计算未知或未定义。后三种不能被折叠成“表达式不存在”。校验不得静默归约、排序、补默认值或重写调用方值。

## 5. 消费者接收与端到端伪调用

消费者需自行持有请求的来源依据与用途，不给 Expr 贴全局 `isCurrent`。数学结构校验结果由具体消费目标读取；异步计算输出要由消费目标核对输入 Expr、符号绑定/假设和所需质量。新有效状态发布与旧派生结果失去对应目标资格应由 Document/Feature 协调层做成一致可观察动作。低质量晚到结果不能覆盖已满足高要求的结果。

**公式到符号计算**（伪协议，无可编译 API）：

```text
formulaSnapshot = formulaOwner.readCommitted(formulaID)
lowering = formulaInterpretation.lower(formulaSnapshot, explicitScope)
if lowering.hasFatalDiagnostic or lowering.unsupported:
    showSourceMappedDiagnostic(lowering.diagnostics)
    stop
expr = lowering.expr
if mathSemantics.validate(expr, explicitScope).isInvalid:
    rejectThisInterpretation()
    stop
requestBasis = (formulaSnapshot.identity, explicitScope.identity, expr)
candidate = symbolicComputation.simplify(expr, assumptions, budget)
if basisStillMatches(requestBasis) and target.accepts(candidate.status, candidate.evidence):
    offerCandidateToUserOrDocumentUseCase(candidate)
else:
    retainOldSelectionOrReportDiagnostic()
```

调用方不是把化简结果写回原 Formula 的 owner；如用户接受派生公式，应通过独立用例记录来源和编辑意图。取消、换公式或改作用域后到达的旧结果不得复活旧输入；同输入缓存是否可复用由目标检查依据决定。

**几何使用语义表达式**（无 Geometry 反向依赖）：

```text
definition = geometryOwner.readDefinition(pointKey, stableDocumentView)
expr = definition.xExpression   // 自由点的坐标表达式；不是圆的独立半径定义
check = mathSemantics.validate(expr, definition.symbolScope)
if check.isInvalid or check.hasUnsupportedNode:
    return geometryDiagnostic(check)
numeric = numericalComputation.evaluate(expr, definition.bindings, requestedPrecision, budget)
if target.matches(definitionBasis, numeric.basis) and target.qualityAccepts(numeric):
    useForThisMeasurement(numeric)
else:
    preserveExistingPresentationAsStaleOrReportFailure()
```

第二例中的 Geometry 与 NumericalComputation 都独立依赖 MathSemantics；MathSemantics 只提供值及结构规则，不导入任何消费者，也不把数值结果写回几何定义。`target` 的身份、视图和质量策略归调用方，非全局数学状态。

## 6. 增加一个语义节点时的全消费者责任

新增的显式底对数 `log(base, argument)` 是二元实数表达式，要求 `base > 0 && base != 1 && argument > 0`；子表达式遍历顺序为底数后真数。它不定义单参数 `log(x)` 的默认底数。新节点仍需审查每个消费者如何计算、保留或显式拒绝，不能只因能构造就声称全链支持。

Formula 包内的语义解释 target 要定义哪些公式记法映射到该节点、source map 和未支持诊断；书写结构 target 只按自身记法范围保存原始结构，不把语义节点变成记法节点。Geometry 若其定义允许使用表达式，要说明保留/拒绝该节点及缺少定义域信息的状态；不得依赖 Formula。SymbolicComputation 要声明变换/化简是否支持、条件与证据；NumericalComputation 要声明可计算域、精度、未定义/超预算结果；Sampling 若消费该函数，需通过评估端口逐点区分数值失败，不能把 unknown 当曲线空洞后报告合格。Canvas、PlaneFeature、Notebook、SpaceFeature 等消费者必须选择保留、展示不支持诊断或拒绝相关用例；不能由 MathSemantics 代替它们默默升级兼容性。添加节点的验收应有至少一个结构构造/拒绝样例及每个直接消费者的处理决定；“编译通过”不等于节点已被全链支持。

## 7. 生命周期、兼容与扩展规则

Expr 和 Symbol 是值模型，不负责文档持久化字节、对象版本、派生缓存或会话状态。若后续 Persistence 要编码它们，由 Document/领域 codec 约定版本、未知节点保留范围及损坏策略；本 Package 不依赖 Persistence。不可变输入保证读取期间自洽；创建新 Expr 不自动修改旧值。任何异步消费者结果由其目标与依据接纳，不对 Expr 设置全局当前位。

扩展首先在现有 Package 内增加节点/规则，并按 target 分隔验证、遍历等结构性实现。只有出现独立发布节奏、依赖闭包或平台隔离证据，才评审拆分物理 Package；不能因为节点数量增长就制造 `ArithmeticCore`、`LogicCore` 等互相依赖包。也不能把所有可扩展内容合成一个 string-keyed registry、`Any` payload map 或全局 evaluator。跨平台能力通过真实非 Apple 构建矩阵验证，单纯不导入 SwiftUI 不是证明。

## 8. 首批委托范围与验收

**首个可独立委托任务**：实现前先写契约实验，限定 Symbol 作用域身份、整数/有理常量、加减乘除、整数次幂、等式关系、结构校验和结构相等。前置输入是 FormulaInterpretation/Geometry/计算消费者提供的最小结构样例；需要明确同名异绑定、自由变量、绑定变量和未知节点处理。交付包括候选值模型、入口草签名、支持矩阵、正反例、包内 target 图和依赖审计，不实现 CAS、解析器、文档集成或存储格式。验证包括：有理约分结构比较；不同作用域同名符号不相等；结构不同不被称等价；零分母/非法 arity 被拒；未知节点不静默丢失；无 Apple UI import；Package 无内部源码依赖；每个当前消费者给出可处理/拒绝策略。

总体验收还需独立验证 alpha-renaming 规则是否被明确区分于符号身份比较、变量替换不捕获、关系构造不自动证明真值、旧输入在异步结果完成后仍按目标依据检查。首期通过只表示值模型和结构契约满足列出的行为，不代表数学定理、数值精度、几何正确性或跨平台产品闭环已验证。

## 9. 未决问题

- 符号身份由结构内声明键、作用域对象还是其他值表达；哪些编码可稳定往返，是否支持 alpha-equivalence 的独立比较仍待实验。
- 等式之后何时扩展其他关系种类；“未知扩展”最小载荷如何在 D04 未定时保守处理。
- 精确整数/有理数的位宽、资源上限与序列化边界；有理约分是构造规范还是编码规范。
- 负整数幂、零底数、除零等结构可以表示到什么程度，以及各求值器应如何报告未定义。
- 三个内部 target 是否真的改善依赖闭包和测试隔离；若无证据，保持单 target。
- 非 Apple 平台的编译矩阵、公共可见性和跨语言编码均未验证。

这些问题不得被开发模型默认值静默冻结。遇到依赖未决项的新增节点或 API，应记录可比方案、消费者影响和拒绝案例；不扩大对外入口数量，不引入万能 Result、全局等价判断、跨域注册中心或新的 Package。


## 10. 第25轮：最小实数表达与条件扩展

本轮仅补充MathSemantics，保持无内部Package依赖。新的表达能力为Geometry、FunctionDefinitions、音频和数据提供共同语义，不接管它们的作者对象或执行算法。第3节的初始范围不再是设计候选上限，但任何消费者仍可明确报告未支持新增节点。

### 10.1 新增结构及确定含义

| 结构候选 | 类型/参数 | 语义与失败边界 |
|---|---|---|
| pi | 零参数实数常量 | 精确数学常量；不是某个浮点小数，也不在本包展开小数 |
| sqrt(e) | 一个实数表达式 | 实数主平方根，e≥0时取非负根；不隐式进入复数域 |
| sin(e)、cos(e)、tan(e) | 一个实数表达式 | 实数三角函数，参数按无量纲弧度解释；不按界面角度模式改含义；tan 在奇数倍 π/2 处无定义 |
| eq/ne/lt/le/gt/ge | 两个实数表达式，返回条件结构 | 仅表示比较，不能作为数值参与加法；近似比较证据由计算消费者提供 |
| allOf | 有限有序条件组 | 合取；空组表示无附加限制，不代表所属表达式处处有定义 |
| isDefined(e) | 一个表达式，返回条件结构 | 表示e在当前数学输入下有定义；不是“该计算后端能算出来” |

这些为受控节点族，不是字符串函数注册表。只补有限合取，不顺带加入量词、任意逻辑程序或通用集合语言。结构验证区分实数表达式与条件；布尔/关系不能隐式转换成0/1。

构造sqrt(-1)、1/0等已知结构可以返回合法但可能无定义的表达式，而非在makeExpr中求值或自动化简；非法arity和错误类型则拒绝构造。表达式1/0与非法有理常量“分母为0”区分：后者仍禁止成为精确数值。

sqrt(2)可以精确表达一个数学值，不要求本包计算数值。sqrt(x*x)不在结构构造时改成x；sin(pi)也不在构造时自动变成0。结构相同、数学等价、可求值及近似合格是不同结论。

弧度到度的显示转换由用例明确形成表达式或输入映射。例如角度模式不是影响已保存Expr的全局开关。pi自身没有领域单位；物理单位系统未由本节点扩展实现。

### 10.2 部分定义与条件求值约束

MathSemantics只保存条件结构，不增加evaluateTruth入口。计算消费者区分已证明true/false、数学上未定义、证据不足unknown、实现unsupported及执行失败。它们不能把未定义或unsupported强行映射为false后绕过限制。

比较的两侧须有定义才具有普通实数比较含义。isDefined对数学上未定义的表达式可为false，但后端能力不足时必须unknown/unsupported，不能证明false。合取的条件含义是所有条件均有定义且为真；不以短路优化改变保存的条件，具体执行可提前拒绝不满足的输入，但必须保留未检查项。

例如x/x变换为1时，x≠0及原表达式有定义的限制必须继续附着于派生用例。MathSemantics提供条件表达能力，FunctionDefinitions/符号计算拥有如何保存和应用这些条件的契约；单独复制新Expr不自动复制这些限制。

本轮不更改0^0的通用数学政策。当前数值消费者的indeterminate约定仍须明确报告；条件扩展不能成为偷偷选定其值的途径。

## 11. 近似输入、函数和领域边界

不把屏幕坐标、测量值或数值计算误差混入精确常量。Geometry、DataAnalysis等作者定义可拥有受控的近似标量载荷，包含有限值、表示/误差说明及来源；将其传给表达式时，经稳定符号声明和固定绑定消费，而非将Double小数偷换为精确有理数。

精确输入小数如被用户明确解释为十进制有理值，可以转换为精确分数；近似测量显示同样的小数不因此变精确。这个选择必须由输入/领域契约保留。不同包的近似表示可由窄适配转换，转换须保留或降低证据并报告，不能为统一类型强造全产品Number包。

本包不加入点、圆、网格、声道、表行、Document版本或Entity节点。FunctionDefinitions继续拥有完整参数签名、定义域和外部来源；有Expr不能推断常函数的完整参数列表。

一般函数调用、递归、高阶函数、分段和复数仍需后续独立节点提案。sin/cos/tan 是有限的数学内建节点，不是任意f(x)调用框架。音频内部谐波振荡器不必通过Expr执行，但用户输入的三角表达式必须按本语义明确解释，不能借内部音频算法作为通用求值后门。

## 12. 公开入口与不可变结构约束

保持第4节五组能力，不新增计算或平台入口：

- 构造组makeExpr扩展受支持实数节点；同组提供typed条件构造，二者返回不同结构值，不靠任意kind+Any区分。
- validate同时检查类型、arity、声明绑定与条件引用，不证明值域、恒等或全域定义性。
- compareStructure遵守节点种类、子项顺序及符号身份；allOf条件顺序首期参与结构比较，交换顺序不自动视为相同结构，更不作逻辑等价证明。
- childrenAndSymbols遍历新增表达式和条件；条件里的来源也进入完整依赖摘要，不能只遍历主Expr。
- makeSymbol仍不使用显示名或文档Entity代替声明身份；新增节点不改变原绑定规则。

递归深度、子项数量和大整数大小受预算约束。未知节点必须返回不完整/unsupported，不能跳过未知条件后声称限制已满足。

结构替换仍属于遍历/变换辅助能力。复制或替换必须给出声明映射，在原作用域和目标作用域检查防捕获；不能只按文字替换x。具体函数签名由接口实验决定，不要求为新增几个节点建立新的通用重写引擎。

## 13. 消费者接入矩阵与兼容

本矩阵是新增节点的消费要求，不声称已修改这些包或通过兼容验证。后续仍按一个包一轮落实；未落实的消费者默认明确拒绝相应操作，不静默丢条件。

| 消费者 | 新需求 | 尚未支持时的行为 |
|---|---|---|
| Formula | pi、根式、三角记法及比较/条件的明确解释与source map | 保留合法记法，解释返回unsupported；禁止当自由字符串调用 |
| Geometry | 以sqrt表达距离；近似坐标用明确绑定；条件用于几何前提 | 结构可保存不等于几何求值成功；不得用距离平方冒充半径 |
| NumericalComputation | 新节点数值方法、精度/域诊断、条件检查 | prepare拒绝未支持节点/要求；不自动用平台Double保证精度 |
| SymbolicComputation | 新节点的变换规则与条件保留 | 无规则可原样返回或明确不支持，不删限制 |
| FunctionDefinitions | 参数范围之外的显式条件及依赖遍历 | 未升级前拒绝不能表达限制的定义变更，不能自动扩大域 |
| Sampling宿主 | 新评价能力及条件导致的域缺口 | 传播不确定/不支持，不把失败采样当数学空域 |
| Modeling/DataAnalysis | 生成参数和计算列的节点/条件消费 | 不绕过表达式检查，不修改作者数据兜底 |
| AudioCreation宿主 | 用户函数三角节点的能力协商 | 直接谐波模式与表达式模式分别声明，不相互冒充 |
| Persistence/Export领域codec | 稳定节点标识、pi/根式/条件及绑定无损往返 | 旧codec拒绝或按明确策略不透明保留；不能降为显示字符串 |
| Canvas/FormulaUI/各Feature | 显示诊断及明确不支持；保持作者结构 | 不加入数学求值，不因画面正常而报告全链支持 |

编码必须采用稳定节点标签与版本，不能保存语言枚举序号。新增节点schema尚未由Persistence确认，所以本轮不承诺磁盘兼容。旧文档无需自动转换；新结构在旧实现中可不可透明保留由codec说明，不能在核心值模型中声称所有未知字节天然无损。

无需任何反向依赖。名称空间和ABI具体形式仍未冻结，但语义错误不能用兼容fallback掩盖。

## 14. 本轮验收与委托边界

**MS01–MS16 的完整规格仍未全部验收。** “本轮证据”只表示已运行的最小结构测试；角度 UI、计算消费者、持久化与 binder 仍分别需要独立验证。

| ID | 案例 | 断言 | 本轮证据 |
|---|---|---|---|
| MS01 | pi和其浮点显示 | 精确常量身份独立，不按小数文本判等 | PARTIAL_PASS：`.pi` 是无 payload 精确节点；无浮点展示/转换层 |
| MS02 | sqrt(2)、sqrt(-1)、非法arity | 精确结构/可能未定义/结构错误分开 | PARTIAL_PASS：`sqrt(-1)` 结构可构造；Formula empty radicand 是 incomplete；未验证数值域或一般 arity |
| MS03 | sqrt(x*x)与x | 不自动化简为相同结构 | NOT_RUN：无化简消费者 |
| MS04 | sin/cos/tan 参数及角度模式变化 | 已保存语义为弧度，不受UI全局模式偷偷改变 | PARTIAL_PASS：finite `.sine`/`.cosine`/`.tangent` Expr case 注释固定 radians；无角度 UI |
| MS05 | 实数表达式使用条件作操作数 | 类型校验拒绝，不转0/1 | PASS：Expr 与 Condition 独立 enum；Formula expected-kind mismatch 有测试 |
| MS06 | x/x→1伴随x≠0 | 条件可表达、依赖完整；复制Expr不冒充已保留条件 | NOT_RUN：无变换/必要条件消费者 |
| MS07 | isDefined数学失败与实现缺失 | false与unsupported/unknown不混淆 | PARTIAL_PASS：typed `.isDefined(Expr)` 只表示 Condition；无 truth evaluation |
| MS08 | 空/换序合取与未知条件 | 无附加限制不等于总函数，结构比较不冒充逻辑证明 | PARTIAL_PASS：有序 allOf 与空数组原样保留；无逻辑化简或未知扩展测试 |
| MS09 | 同名符号、嵌套绑定及替换 | 保持声明身份并防捕获 | NOT_RUN：flat scope identity 已有单独验证；binder/替换未实现 |
| MS10 | 同样显示小数的精确/近似输入 | 不暗转精度，转换证据可追溯 | NOT_RUN：没有 approximate number type |
| MS11 | 新节点被旧计算消费者接收 | 明确unsupported，无字符串或默认数值兜底 | NOT_RUN：无计算消费者 |
| MS12 | 遍历主Expr与条件引用 | 必要符号全部枚举，未知部分标不完整 | PASS（已知节点）：`Expr.symbols(using:)` 与 `Condition.symbols(using:)` 使用有界迭代遍历，保留结构顺序与重复引用；当前模型无 unknown extension |
| MS13 | 未支持函数调用、递归或复数 | 不因内建sin/cos/tan而默认支持 | PARTIAL_PASS：MathSemantics 无 generic call case；Formula generic `f(x)` 仍 ambiguous；递归与复数未验证 |
| MS14 | 新节点序列化与旧codec | 标签稳定，兼容边界明确，不以文本代替无损结构 | NOT_RUN：无 codec |
| MS15 | 深层条件/表达式超预算 | 有界失败，不进行隐式无限化简 | PASS（当前节点集）：表达式/条件深度、总节点数、scope 声明数、名称长度和数值词面长度均有 budget 检查；未知节点与任意深度仍不适用 |
| MS16 | 依赖与类型审计 | 无计算、平台或领域对象依赖，仍为不可变语义值包 | PARTIAL_PASS：Package 独立 `swift test` 通过，manifest 无 Package 依赖；无跨平台矩阵 |

这些状态不把最小 Expr/Condition slice 推广成完整 MathSemantics。嵌套作用域、binder、计算、语义定义域证明、codec 与跨平台矩阵仍未实现或验证。

本轮明确关闭本任务列出的三项底层 blocker：structural validation、resource budget 和 bounded traversal。`MATHSEMANTICS_FIRST_STAGE_ARCHITECTURE_READY` 的整体门槛仍保持 DRAFT：当前证据只有 macOS SwiftPM 构建；MS01–MS16 尚有与本轮无关的完整规格未验收，且跨平台构建矩阵未运行。未知扩展/codec、binder、evaluation 和 CAS 继续按后续阶段处理，不因本轮变成 gate blocker。

## 15. 最小 Expr、Symbol scope 与 Condition 首片（DRAFT，2026-10-10）

本首片只实现 Formula 解释所需的数学值结构，并不实现本设计中的完整 MathSemantics 能力。

| 能力 | 当前实现 | 明确限制 |
|---|---|---|
| 精确数值 | `ExactNumber` 以规范化 `Int64` 分子/正分母表示；十进制词面按十进制有理数精确转换 | 受 Int64 与 18 位小数范围限制；不含近似值、科学计数法、单位或任意精度整数 |
| 符号 | `Symbol` 是带 declaration identity、scope identity 与 display name 的 resolved reference；`SymbolScope` 是不可变扁平声明集合 | 不含 lexical nesting/binder；identity 不保证持久化或跨重建稳定；unresolved / ambiguous 由 lookup 状态明确表达 |
| 表达式 | `Expr.number`、`Expr.pi`、`Expr.symbol`、typed unary/binary、`Expr.sine`、`Expr.cosine`、`Expr.tangent`、hyperbolic sine/cosine/tangent、`Expr.arctangent`、`Expr.exponential`、`Expr.naturalLogarithm`、`Expr.logarithm(base:argument:)`、`Expr.absoluteValue`、`Expr.floor`、`Expr.ceiling`、`Expr.sign`、`Expr.minimum` 与 `Expr.maximum` | 不求值、不化简、不验证定义域；除零、对数无效底数/非正真数、非正自然对数参数、`sqrt(-1)` 与正切极点可作为结构表达式；新增节点保留为 typed 实数函数 |
| 内建函数节点 | finite typed sine/cosine/tangent/hyperbolic-sine/cosine/tangent/arctangent/exponential/natural-logarithm/explicit-base-logarithm/absolute-value/floor/ceiling/sign/minimum/maximum cases；三角函数与反正切的角度单位为弧度 | 无 generic function call、字符串 registry、角度模式、数值计算或自动化简；不定义单参数 `log(x)` 的默认底数 |
| Condition | 独立 immutable `Condition`：typed comparison、ordered `allOf([Condition])`、`isDefined(Expr)` | Condition 不可作为 Expr operand，不转 0/1、不求真值；空 allOf 表示无附加限制 |
| symbol traversal | `Expr.symbols(using:)`、`Condition.symbols(using:)` 以显式栈按结构顺序返回 resolved 引用并保留重复；每个已知节点只做常数量级遍历工作 | 受 depth/node/name budget 限制；不是通用 visitor 或 unknown-extension traversal |
| unary operations | 正号、负号、平方根 | 不含一般函数调用；根号语义不进入复数域 |
| binary operations | 加、减、乘、除、幂 | 幂只表示结构，不实现整数幂限制或运算 |
| 构造失败 | 零分母、词面无效/不完整、范围溢出、空符号名；超长 numeric lexeme 在 decimal parsing 前拒绝 | 不加入通用诊断框架；词面长度按 Unicode scalar 计，ExactNumber 仍限制 Int64 范围和最多 18 位小数 |
| structural validation | `SymbolScope.validate(_:using:)` 有 Expr / Condition overload；检查目标 scope identity、声明 identity 是否仍存在、scope/display-name/tree budget | 不求值、不判断定义域/真值、不按名字重新绑定、不修复引用；资源失败与 invalid reference 分开 |
| resource budget | `MathSemanticsResourceBudget.firstStage` 默认：Expr depth 128、Condition depth 128、总语义节点 100,000、scope declarations 10,000、display-name scalars 256、numeric-lexeme scalars 256；调用方可传更紧预算 | scope count 与节点数超过上限时按准确计数拒绝；字符串扫描在首个超限 scalar 停止，错误给出至少超限一位的下界；不表示任意规模支持 |
| equality | Swift `Equatable` / `Hashable` 表示结构身份；ExactNumber 先规范化，同一 declaration 的 Symbol 相等、同名异 declaration 不等，`allOf` 顺序敏感 | 不表示数学等价、逻辑等价、可化简或可证明 |

Package 为 `02-Packages/MathSemantics`，仅含一个 `MathSemantics` library target 与独立测试 target，Package 无内部依赖。M1 `MATH_SEMANTICS_MINIMAL_CORE_READY`、Symbol identity / flat scope、Condition/built-in Expr，以及 validation/resource budget/traversal slice 均在 Formula 测试前独立验证；当前独立 `swift test` 共 18 项通过。

**当前 scope slice：**`ScopeIdentity`、`DeclarationIdentity` 与 `ScopeBasis` 是轻量 opaque value tokens；scope 追加声明时身份保持、basis 改变。重复引用同一 declaration 得到相同 resolved `Symbol`；display name 不参与 Symbol equality；同 scope 或不同 scope 的同名异 declaration 均不相等。`SymbolScope.symbol(for:)` 可从该 scope 的精确 `SymbolDeclaration` handle 构造引用，不按名称查找；它只暴露当前 runtime scope 中的引用能力，不提供持久化身份或 restore 服务。runtime identity 仅在内存值生命周期内稳定，不提供跨重建或 Document identity 契约。scope 只支持扁平声明列表；Formula strict interpretation 对零/多项匹配分别返回 unresolved/ambiguous。`Condition.symbols(using:)` 会包含 comparison 两侧、allOf 子项和 isDefined 表达式中的符号。free declaration proposal、binder、nested scope 和替换/捕获规则仍未实现。

**Validation / traversal 契约：**validation 针对调用方提供的 immutable `SymbolScope` revision 执行；foreign scope 与当前声明集缺少该 declaration identity 会返回不同的 `invalidReference` reason。budget 超限返回 `resourceLimitExceeded(limit, maximum, observedAtLeast)`，不与引用错误合并。深度从根节点计为 1；condition 与嵌入其中的 Expr 各自使用对应 depth limit，总节点数则共同计数。遍历采用显式工作栈和单一结果 accumulator，保留结构顺序与重复引用；不会递归拼接子树数组。当前 public surface 仅收集已知节点的 symbols，不提供通用 children/path visitor。

**Construction 与 validation 分工：**值自身不变量仍在构造时拒绝，包括零分母、malformed/incomplete numeric lexeme、Int64/18 位小数范围及空 symbol name。资源上下文与目标 scope 相关条件由显式 budget / `SymbolScope.validate` 检查；构造树节点不携带 scope 或整份 budget。数值词面长度先于 decimal split/parse 检查。

本轮未实现 Binder、嵌套作用域、求值、真值判断、化简、FunctionDefinitions、通用 visitor、持久化和 codec。当前 validation 仅检查已知节点的符号引用与资源边界；它不等于完整绑定系统、语义类型系统或数学正确性检查。扁平 scope、strict lookup 与 bounded symbol collection 也不构成未知节点 traversal。

## 18. CAS-S07：实对数、反正切与实有理幂语义（DRAFT）

本节记录为基础一元实积分增加的最小 Expr 语义，不代表 MathSemantics 承担求值或积分算法。Expr 仍是唯一表达式树；Formula 的书写结构、数值观察和 CAS 变换均为消费者。

### 18.1 新增函数节点

| 节点 | 数学意义 | 实数定义域及值域 |
|---|---|---|
| `.naturalLogarithm(u)` | 实自然对数 `ln(u)` | `u > 0`，值域全体实数 |
| `.arctangent(u)` | 实主值反正切 `atan(u)` | 定义于全体实数，值域 `(-π/2, π/2)` |

Expr 保持惰性结构，不在构造时检查参数是否满足定义域、不化简特殊值。计算消费者必须显式提取/检查 `ln` 的严格正值条件；`atan` 不增加参数定义域限制。MathSemantics 的 `Condition` 仍仅保存条件，不判断真值。三角参数继续以弧度解释。

未加入一般底对数、`abs`、`exp`、`asin`、`acos`、通用函数调用、Piecewise Expr 或积分节点。Formula 可有这些记法模板，不意味着 MathSemantics 或 CAS 支持对应语义。

### 18.2 实幂语义边界

`.power` 仍是现有二元 Expr 节点。精确指数按规范化有理数 `p/q`（`q>0`，互素）解释为实幂：`q` 为偶数且 `p>0` 时底数须 `≥0`；`q` 为偶数且 `p<0` 时须 `>0`；`q` 为奇数且 `p>0` 时底数可为任意实数；`q` 为奇数且 `p<0` 时底数须非零。指数为零时非零底数取值为 1；`0^0` 的数值执行政策仍由消费者明确报告为 unresolved/unsupported，不由该结构节点求值。

非精确/符号实指数仅在正底数的实定义范围内被数值 evaluator 接受；当前实现不宣称完整的符号指数域分析。`sqrt(u)` 仍是非负主平方根节点，域为 `u≥0`；它与 `u^(1/2)` 在受支持的实数子域数学等价，但 AST 结构不同。CAS 的有理幂求导规则只在精确有理指数及其导数域条件可表达时工作；奇分母负底数的近似求值按实奇次根语义处理，偶分母负底数为非实值。

### 18.3 模型演化责任

`Traversal`、scope validation、符号收集必须遍历 ln/atan 的唯一 operand。所有 Expr exhaustive consumer 必须选择计算支持或可观察地返回 unsupported/undefined；不得忽略节点、将其当恒等函数，或将字符串函数名当成语义。当前 CAS 与 Formula interpretation、NumericalComputation 的具体行为分别记录在其包文档及 CAS-S07 报告中。MathSemantics 仍无通用 evaluator、codec、稳定跨进程 Symbol identity 或数学定理证明能力。
