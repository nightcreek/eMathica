# Geometry — Design

状态：DRAFT；候选统一对外 Package，未批准、未实现、未验证。接口示意不等于冻结 API。

## 目标与所有权

Geometry 拥有几何领域的数学对象定义、空间/坐标语义、几何关系、构造定义、约束定义、基本几何操作及其明确状态。对外维持一个能力入口，可呈现 `geo.point`、`geo.circle`、`geo.evaluate` 风格；点、线、圆、平面和算法在包内细分，不拆成互相导入的几何小包。

对象的文档 Entity ID 由 DocumentModel 所有。Geometry 定义内的构造引用来自调用方提供的稳定键/引用参数；本包不得生成竞争的全局身份。创建构造仅返回候选几何定义/结果，不隐式写入当前文档。定义结构合法、引用可解析、数学状态正常、计算受到支持和可被显示是不同状态。

不拥有 Document 快照/事务/撤销、视图/相机/局部样式、派生依赖索引、CAS 调度、数值运行时、采样/网格/渲染、Storage schema 或 Workspace。

## 依赖与消费者

唯一源码依赖：`[MathSemantics]`。禁止依赖 SymbolicComputation、NumericalComputation、Sampling、Rendering、DocumentModel/Workspace、Foundation identity hub 或平台 UI/GPU。消费者包括 Geometry适配器、eMathica文档用例、采样以及导出；消费者名单不引入反向依赖。Geometry 不依赖计算包；需要复杂求解时由应用组合层把结构化条件交给求解能力，再将已检查结果转换为几何候选。

## 操作表

| 操作 | 输入 | 输出 / 失败 | 主要消费者 |
|---|---|---|---|
| 构造领域定义 | 几何种类、参数、调用方稳定引用 | typed geometry definition；结构/角色非法时诊断 | Document 用例、Geometry工具 |
| 求值几何定义 | 定义、一致读取的引用解析结果 | defined/conditional/degenerate/missing/unsupported诊断与几何值 | 显示、测量、采样桥 |
| 执行基本构造 | 点/向量/对象参数 | 新定义候选与证据；空间不兼容/退化显式返回 | 工具用例 |
| 验证显式约束 | 约束定义、候选几何状态 | 满足/不满足/未知/不支持及条件 | 拖动/约束用例 |
| 枚举依赖引用 | 定义 | 从引用提取的派生键集；不保存第二可编辑图 | Document 索引/失效层 |

公开输入输出需保留精确/条件/未知/不支持状态。圆心 A、经过点 B 的圆以 A/B 定义及引用为权威，半径是派生量；零半径规则尚未决定。

## 跨包流程

调用方从一致 Document 快照读取 A/B，向 Geometry 构造“圆心引用 A、经过引用 B”的候选 C 定义。Geometry 检查记录类型/角色与输入结构，返回候选与状态；Document 用例决定分配 Entity ID、作为一次事务提交并建立展示实例。拖动 B 后，Document 发布新数学有效状态并同时使不适用旧结果失去目标资格。重算消费者解析调用方引用，再请求 Geometry 求值；结果按对象/操作/视图目标验证依据后接纳。Notebook/第二视图只引用同一 C，可拥有各自 View/placement/presentation；Geometry 不把这些写回定义。

## 生命周期、失效、存储与平台

定义是领域载荷，可被文档快照保存；具体持久字节/迁移由 Storage owner 定义。派生几何值与视图结果可重建。删除被引用源可产生 missingDependency 诊断但不要求删除 C；修复/级联策略属于文档用例。数学状态至少与各视图展示状态分离，缩放不使另一视图无故失效。平台中立，不使用 UI/GPU 类型。D01 的引用泛型/Swift 形状未冻结，必要行为固定：引用由调用方提供且可从一致快照解析。

## 旧项目线索与不可继承假设

旧 GeometryCore 有精确 Expr 表示、R2/R3、稳定对象 key、依赖声明和多态求值状态；旧 Plane 又有更完整活跃圆构造行为。可提取语义区分、条件诊断和不让渲染成为真相。GeometrySolver 尚未接入旧 App；Plane 当前 MathObject 混合定义/anchors/points/表达式/display/状态并使用 Double epsilon。不能把这些当成 Next 已统一实体系统，也不复制其身份、精度或退化定义。

## 首期范围与验收

首期为点、线、圆、基本构造定义、引用解析和状态结果；同包内部组织实现，不先加所有几何类型。验收：构造不写文档；同一 Entity 可多视图引用；改 B 更新圆求值但不改变 C 定义；缺失引用保留定义并诊断；无效/unsupported 不被当作对象不存在；缩放只影响本视图派生物；核心无平台 import。

## 未决与拆分权衡

D01：稳定引用 API；D05：零半径、容差和退化语义；不同维数的坐标是否共享表示；约束持久化形式。点/线/圆拆包可缩小局部源码，但会产生跨几何概念的包依赖和版本协调；一个无边界 Geometry mega-package 容易膨胀。当前建议一个对外能力 package、内部 target/目录按领域分区并设变更owner。

## 后续模型开发约束

任何定义声明其权威参数、引用角色、派生量、失效及退化状态。不能只保存采样点/渲染树；不能在 Geometry 产生文档 Entity ID；复杂代数/数值求解必须经过应用组合层明确接入，不能静默引入禁止依赖。

## 消费示例、首个委托任务与拒绝边界

消费示例：文档用例从同一读取快照解析调用方提供的 `AKey`、`BKey`，请求构造“圆心 A、经过 B”的 typed definition。Geometry 返回候选定义及结构诊断；调用方检查引用角色正确后才交 DocumentRuntime 分配 Entity ID 并提交。之后求值操作再次用一致快照解析引用，返回正常/退化/缺失/不支持状态；Projection 或测量消费者按自己的目标要求接收结果。A、B 坐标重合时不能由渲染器静默省略圆并宣称对象不存在；B 被删除时不得把缺失引用伪造为原点坐标，也不得由 Geometry 自行级联删除 C。

首个可委托任务：只验证自由点、圆心点、经过点引用和圆定义/求值行为，不实现文档存储或几何 UI。前置问题是由调用方提供稳定键样例，零半径规则以可观察的未决状态记录而非擅自定案。交付为定义输入、引用解析结果、诊断矩阵和重求值流程；验证改 B 不改 C 定义、缺失引用保留可诊断、视图样式不进入几何定义、无 DocumentModel 依赖。此任务不扩展为几何全量 API。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[MathSemantics](../MathSemantics/Design.md)。

清单中的直接源码消费者：[Sampling](../Sampling/Design.md)、[Projection](../Projection/Design.md)、[PlaneFeature](../PlaneFeature/Design.md)、[SpaceFeature](../SpaceFeature/Design.md)。消费者名单不是反向依赖。
