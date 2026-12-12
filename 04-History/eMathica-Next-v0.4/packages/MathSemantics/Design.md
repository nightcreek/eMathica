# MathSemantics — Design

状态：DRAFT；候选逻辑 Package，未批准、未实现、未验证。本文中的操作形状仅表达行为，不是冻结的 Swift API。

## 目标、所有权与边界

MathSemantics 拥有跨数学能力共享的表达式、符号与关系语义，以及这些值的结构不变量。它回答“这个结构表示什么”，不负责如何编辑、如何显示或如何计算。表达式结构（暂称 `Expr`）、符号（暂称 `Symbol`）、显式条件/关系及精确常量属于此包。符号绑定身份仅用于表达式语义和作用域；它不是 Document Entity ID、对象名称或公式位置。数学对象的实体身份由未来 DocumentModel 契约拥有。

不拥有公式记法和光标状态、几何对象定义、CAS/数值算法、采样、布局、渲染、持久化文件格式、Workspace 事务或平台类型。精确、有条件、未定义、未知及不支持等数学状态必须可区分；近似数不能冒充精确常量。Foundation 不自动证明跨平台，首期核心 API 不使用 Apple UI/GPU 类型。

## 依赖与消费者

允许的源码依赖：`[]`。禁止依赖 Formula、Geometry、计算、Workspace、Rendering、Storage 或通用 Shared 包。消费者可以包括 FormulaInterpretation、Geometry、SymbolicComputation、NumericalComputation、Sampling 和 eMathica；消费者清单不产生反向依赖。

## 公开操作（行为示意）

| 操作 | 输入 | 输出 / 失败 | 主要消费者 |
|---|---|---|---|
| 构造表达式 | typed node、子表达式 | 有效 Expr；节点 arity/绑定结构非法时返回诊断 | Interpretation、计算包 |
| 建立/比较符号 | 名称、调用方提供的作用域绑定 | Symbol 与语义相等关系；同名但不同绑定保持不同 | Interpretation、编辑到语义桥 |
| 结构遍历 | Expr、访问策略 | 有序子结构/符号集合；未知节点按明确策略返回 unsupported | 计算、调试 |
| 构造关系与条件 | 左右 Expr、关系种类 | 结构化关系/条件；不做真值证明 | Geometry、SymbolicComputation |
| 检查结构 | Expr | 合法、诊断或不支持原因 | 所有消费者、序列化边界 |

表达式运算符仅编码语义结构，不暗示化简、求值或等价证明。结构相等、记法相等和数学等价是不同问题。

## 状态流与消费者接收

FormulaInterpretation 可把公式记法显式降低为 Expr 并附带来源映射和诊断。计算消费者读取不可变 Expr 输入，返回其各自拥有的结果类型；MathSemantics 不保存结果、revision、缓存或“当前”标记。Document 用例只在检查返回值与当前目标依据后，决定是否把结果提交为文档对象或派生展示。新的有效文档状态与不适用结果失去消费目标资格必须对外表现为同一一致性切换。

## 生命周期、兼容与持久化

Expr 是值，不自行拥有文档生命周期。跨进程格式和版本迁移由后续持久化 owner 定义；若编码结构被持久化，必须版本化、拒绝损坏的已知节点，并明确未知节点能否保留。未知语义不能被静默转为普通文本。旧项目 Expr 仅作为参考，须经逐节点迁移和独立语义验证。

## 旧项目线索与禁止继承

旧 MathCore 中 Expr/CAS、Set、Sequence、GraphIntent 和精确算术显示了共享表达式语言的价值；同时 MathCore 还混有 2D sampling、坐标/Canvas 与产品模型。可提取稳定表达式语义和状态区分，不继承单包承载所有数学能力、GraphIntent 即通用对象模型、浮点即事实或把符号身份当文档对象身份的假设。旧源码与既有测试不是 Next 通过证据。

## 首期范围与验收

首期定义最小 Expr/Symbol/关系结构，验证绑定作用域、精确常量、非法结构诊断及序列化边界；暂不实现 CAS。验收包括：同名异绑定符号不混同；变量替换不捕获绑定变量；条件结构不会被解释为已证明；未支持节点显式失败；核心 target 无平台 UI/GPU import；Formula、Geometry、计算消费者均不需要反向依赖。

## 未决与替代方案

未决：表达式节点闭包范围、绑定变量表示、未知扩展保留策略、数值近似值是否属语义值、跨语言编码。一个超大 MathCore 更少包管理成本但易形成语义/计算 God package；按每个数学分支再拆多个互依小包会放大协调成本。当前建议先维持一个窄语义 owner，后续以独立消费和变化原因决定拆 target/package。

## 后续模型开发约束

不得加入 Geometry/Formula/UI 专用节点来逃避适配；不得静默简化、排序或重写表达式；每个新增节点列出语义、绑定规则、错误状态、编码兼容与所有消费者处理；任何实体身份需求由 DocumentModel 提出，不在此包另造 ID。

## 消费示例、首个委托任务与拒绝边界

协议无关示例：调用方构造 `Expr.add(Symbol(x), Rational(1,2))`，并以绑定表 `x → 3/2` 请求数值消费前的结构校验。MathSemantics 返回结构诊断与符号引用；调用方先确认无非法节点、所有 Symbol 身份都在预期作用域，再将 Expr 交 NumericalComputation。若出现未支持扩展节点，调用方保留原值并把结果标为 unsupported，不得删节点后继续计算。若两个变量只同名但身份不同，绑定不得按字符串合并；若树存在未闭合绑定，也不能作为合法 Expr 提交。

首个可独立委托任务：限定 Expr/Symbol/Binding/Relation 的最小样例，不实现完整解析器或 CAS。前置问题是绑定身份、作用域与非法结构的诊断样例可由调用方提供，编码形态仍开放。交付为行为表、少量构造样例和拒绝样例；验证检查同名不同身份不混淆、替换不捕获、条件不升级为证明、未知节点不静默丢失。该任务不决定全量节点闭包或跨语言 schema。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：无内部包依赖。

清单中的直接源码消费者：[FormulaInterpretation](../FormulaInterpretation/Design.md)、[Geometry](../Geometry/Design.md)、[SymbolicComputation](../SymbolicComputation/Design.md)、[NumericalComputation](../NumericalComputation/Design.md)、[Sampling](../Sampling/Design.md)、[Projection](../Projection/Design.md)、[PlaneFeature](../PlaneFeature/Design.md)、[NotebookFeature](../NotebookFeature/Design.md)、[SpaceFeature](../SpaceFeature/Design.md)。消费者名单不是反向依赖。
