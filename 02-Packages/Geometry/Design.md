# Geometry — 详细设计草案

状态：**DRAFT / 第 27 轮二维基线、第 52 轮三维基础对象复核；2026-10-11 完成精确圆退化与删除首片；2026-11-24 完成近似坐标接口原型及 Plane 领域纵切。** 已验证精确有理自由点、through-point 圆权威定义、稳定对象键解析、regular/zero-radius/missing-reference 分类、history undo/redo、GeometryPersistence durable reopen。近似平面点现可保存有限 Binary64 代表值、输入来源、坐标解释、误差证据与稳定局部槽；不同 Entity 的近似坐标不能据代表值相等判定零半径。Geometry 通过窄标量端口向 Plane 提供仅预览用圆估计，语义状态仍为 `classificationUnknown`；该原型已通过包级测试、正式 macOS Release 构建，并在隔离实窗完成创建/更新、撤销/重做、双视图预览及产品文件保存/重新打开核对。当前 Xcode 打开的版本另由用户确认验收通过，但没有构建身份元数据，故作为独立人工验收记录。近似能力仍是 DRAFT，不扩大 D05 已验证范围或冻结公共 API。三维空间与自由点已进入 `GeometryContent`，可经 `GeometryAdmissionSession` 使用 Document `EntityID`、history、增删与 undo/redo；SpaceFeatureApple 已接入其 Feature 生命周期内存会话。产品文件打开/保存尚未接线，不能宣称三维对象跨会话持久化。其余三维能力仍未实现。详见[Geometry Identity & Persistence Consumer 首片报告](../../03-Validation/Geometry-Identity-Persistence-Consumer-First-Slice.md)与[D05 Geometry Degeneracy 首片验证](../../03-Validation/D05-Geometry-Degeneracy-First-Slice.md)。

## 1. 职责与所有权

Geometry 拥有几何定义的含义、引用角色、基本构造、派生几何值与领域状态。包外使用统一的 `geo.*` 能力入口；点、线、圆、平面及空间几何在包内按领域组织。首期不为每种图元建一个 Package，也不建立万能 `GeometryObject`、中央类型注册表或可自由编辑的关系表。

Geometry 负责说明“圆心为 A、经过 B 的圆”如何解释。Document 持有已提交定义与稳定 Entity 身份，组织事务、编辑历史和一致读取；Canvas 持有展示行为，同一 C 的两个展示实例可有不同样式和相机。Geometry 不分配 Entity ID、展示实例 ID，不提交文档，不决定撤销或保存。半径由 A、B 导出，不保存为另一份可独立修改的权威事实。直接编辑半径必须由产品用例明确选择移动 B、增加约束或更换构造种类。

## 2. 源码依赖与内部扩展

唯一允许的产品源码依赖是 [MathSemantics](../MathSemantics/Design.md)。Geometry 不导入 NumericalComputation、SymbolicComputation、Document、Formula、Sampling、Canvas、Persistence、设备、GPU 或平台 UI。包内可按 Definitions、Euclidean2D、Euclidean3D、Evaluation、Diagnostics 等目录组织；只有依赖闭包或独立构建实验表明有收益时才拆内部 target。三维基础对象也先留在同一 `geo.*` 命名空间；曲面、网格和复杂求解是否需要其他后端能力由真实消费者需求决定，不因目录名默认归入 Geometry。

复杂标量求值通过 Geometry 声明的窄能力参数由组合层提供。[NumericalComputation](../NumericalComputation/Design.md) 可作为实现来源，但其类型不能泄漏进 Geometry 的公共签名。能力必须说明可处理的 Expr/Condition、绑定、证据等级、预算与失败；Geometry 不自行解析公式字符串或从全局服务定位求值器。基础结构推导和可验证的简单精确有理运算可以属于 Geometry，不能借此复制一套通用数值引擎。

## 3. 首片实现证据与边界

正式 `Geometry` target 使用宿主提供的泛型 `Hashable & Codable & Sendable` 键，并由 Document 集成特化为 `EntityID`。当前公开值为二维精确有理自由点、圆心/经过点引用及不可变 `GeometryContent`；按键解析，不按 label 查找。删除被引用点保留圆定义和原引用，解析时返回 `missingReference`。同文档子图复制由宿主分配新 ID，Geometry 显式重写被复制子图内部引用；只复制圆时未选依赖保持显式共享引用。

已验证范围包含精确有理 point/circle 的有限语义状态求值，详见 §6 和 D05 报告；不包含近似坐标、一般 Expr 坐标、三维对象或产品消费者。后续 [Geometry Cross-Document Copy Policy Slice](../../03-Validation/Geometry-Cross-Document-Copy-Policy-Slice.md) 为当前 point/circle schema 选择并验证跨文档复制只允许 self-contained selection；external references 拒绝。本政策不支持 live cross-document reference。当前 point/circle 图最大依赖深度为一层，未来新增可继续引用的 derived object 必须补递归 closure 验证。以上实现证据不冻结公共 API。

## 3.2 五组公开入口（设计候选）

下列为行为签名。`PointReference` 是调用方提供的稳定不透明键；[D01 Identity 原型](../../05-Prototypes/document-identity-prototype/README.md)与本轮正式 Geometry 首片验证了通用 `Hashable & Codable & Sendable` 键及宿主以 `EntityID` 特化。精确自由点/圆定义、按固定 GeometryContent 解析及引用角色在本轮已有最小实现；全面角色校验、数学求值及 Plane 纵切仍待验证。Geometry 不创造第二份文档身份。阶段见[架构决策状态表](../../03-Validation/Architecture-Decision-Status.md)。

| 入口 | 输入 | 输出 | 主要消费者责任 |
|---|---|---|---|
| `geo.point.free` | 二维数学空间标识、typed x/y 坐标输入 | 不可变 `FreePointDefinition` 或结构诊断 | Feature 决定对象身份、提交和输入坐标解释 |
| `geo.circle` | 同一数学空间中 center/through 两个 `PointReference` | 不可变 `CircleThroughPointDefinition` 或角色/结构诊断 | 不把派生半径再存成作者字段 |
| `geo.validate` | typed 定义、可选固定快照角色解析 | 分开的结构、角色、当前可解析性报告 | 创建用例可要求当前引用存在；恢复旧记录可保留缺失引用 |
| `geo.dependencies` | 一个几何定义 | 完整性标志、几何引用、外部语义符号与必要条件的摘要 | Document/Feature 建失效索引；未知部分不得视为无依赖 |
| `geo.evaluate` | 定义、固定快照解析器、明确数学空间、窄标量能力与质量/预算要求 | 派生几何值或分层诊断，附依据与证据 | 调用方按对象、用途、状态和质量接纳；不直接写文档或画布 |

`geo.evaluate` 的固定解析器只能读取一次一致数学状态；若调用者先取得旧读取视图再修改 B，继续用旧解析器仍应读到旧 B。Geometry 不提供全局 `isCurrent`。调用方不得把实时可变仓库对象直接伪装成固定解析器。

## 4. 作者坐标与数学空间

首期自由点位于同一个二维欧氏数学空间。两个视图可有不同相机、缩放和局部样式，但屏幕拖动必须由用例转换为 B 所属数学空间的坐标后再交给 `geo.point.free`。不同数学空间的引用不能靠相同数值坐标自动混用；跨平面、局部坐标系或三维投影将来需要显式映射契约。

坐标输入可为 MathSemantics 的精确实数 Expr，或 Geometry 拥有的 `ApproximatePlanarCoordinate`。当前实现的近似表示为有限 Binary64 代表值，并显式记录 `planeCartesian` 解释、`numericEditor`/`screenDrag`/`imported` 来源、已知绝对误差界或 `unknown`，及持久化 UUID 局部符号槽。槽只在其坐标定义内稳定，不是 Document Entity，也不作为外部几何依赖；GeometryContent 拒绝重复槽，复制点时重新分配槽，编辑现有近似点则保留原槽。组合层把局部槽映射到临时 MathSemantics Symbol，再将代表值作为 evaluator binding；临时 Symbol 不落盘，局部槽保持跨 history/reopen 稳定。绑定和 Binary64 观测不得提升为精确结论或认证误差。Plane 数值编辑器需要用户显式选择“精确/近似”；近似文本采用有限十进制 Binary64 解释，默认误差未知。精确十进制有理数只有在输入用例明确选择精确模式时才能按有理常量保存。

`geo.point.free` 检查字段、维数、数学空间及近似载荷结构。`1/0` 这样的 Expr 可结构合法而求值未定义；非法有理常量或不合法的坐标载荷应拒绝记录。若坐标 Expr 含自由语义符号，外部绑定由调用方明确提供；Geometry 通过依赖摘要报告它们，不按显示名猜值。

## 5. 记录、引用、数学状态与结果资格

| 层次 | 判定与归属 | 错误处理 |
|---|---|---|
| 记录结构 | Geometry 验证字段、类型、空间、角色槽位 | 结构错误拒绝候选；不生成半份定义 |
| 引用角色 | 固定快照可解析时核对 center/through 确实为点且空间相符 | 已解析为错误类型或不同空间时拒绝当前候选；不以名字重新绑定 |
| 当前可解析性 | 本次固定快照是否仍含被引用对象 | 删除 B 后 C 可保持结构合法，求值报告 `missingReference`，并保留 B 的键 |
| 数学状态 | 输入有定义、半径可判正/零/未定等 | 由 Geometry 解释；渲染成功与否不能替代领域结论 |
| 计算支持与证据 | 所选标量能力是否能求值并满足质量 | `unsupported`、`unknown`、预算/执行失败分开，不伪装数学不存在 |
| 消费目标资格 | 对象、操作、状态依据、展示依据和质量是否仍适用 | 由调用方/Document 协调；几何结果没有全局当前标志 |

新建 C 的用例应从当前有效读取视图证明 A、B 具有点角色，再提交候选。已提交 C 的 B 日后被删除，不会把原记录改写成损坏记录；恢复也不能按同名新对象自动修复。若同一稳定身份的 B 经明确恢复重新出现，新的读取视图可再次解析。引用循环或超过遍历预算须诊断，不能无限递归或借默认值中断。

## 6. 圆的定义、求值与退化 D05

圆 C 的权威定义只有 center=A、through=B 两个带角色引用。对已定义的二维坐标，派生半径的数学结构为 `sqrt((Bx-Ax)^2 + (By-Ay)^2)`。Geometry 可用 MathSemantics 构造此 Expr；它不能把距离平方冒充半径，也不能把根式强制写成 Double。精确有理坐标 (0,0)、(3,4) 可验证半径 5；(0,0)、(1,1) 的精确半径是 `sqrt(2)`，数值近似须另附方法和误差证据。符号半径 Expr 的存在本身不表示当前标量后端已求出数值。

**已实现并验证的 D05 首片**：A 与 B 的 exact-rational 坐标相等时，C 定义仍合法且身份不变；`evaluateCircle` 报告 `degenerateZeroRadius(radius: 0)`。任一坐标不等即可在精确欧氏有理坐标上证明半径严格为正，返回 `regularCircle(radius:)`；可约化为整数/有理平方根时返回 exact number（(0,0) 到 (3,4) 为 5），否则当前简单 fixture 返回 MathSemantics sqrt Expr（(0,0) 到 (1,1) 为 `sqrt(2)`）。删除引用点会返回 `missingReference`，C 及原引用仍在。求值结果只由当前 GeometryContent 派生，不缓存为作者权威。展示者可以用专门标记表达退化，圆周采样、切线、径向轮廓等消费者必须分别声明是否支持；不能把无可画圆周误报为对象不存在。移动 B 到 A 是普通 GeometryContent 编辑；通过 DocumentHistory 提交一次变化形成一条撤销记录。

如果证明半径严格为正，结果为 `regularCircle`。若输入近似、不确定范围跨零或现有算法无法证明正/零，结果保持 `classificationUnknown`。Geometry 可经 `GeometryScalarEvaluationCapability` 注入能力，以含稳定局部 Symbol 绑定的半径 Expr 得到 `ApproximateCirclePreview`；预览只含代表中心/半径，无证据足以证明正/零时不改变语义状态，失败或非正/非有限估值时不生成预览。Canvas 可选择显示该估计并标注未知误差界；不得用全局 epsilon 决定“重合”。同一引用 A/A 足以证明同点，两个不同引用即使代表坐标相等，也要区分坐标解释与误差证据。坐标数学上未定义返回 `undefinedCoordinate`；引用缺失、角色错误、计算不支持、执行故障及取消各自有诊断，不混入退化状态。

D05 的 regular/zero/missing 精确坐标纵切已经通过包测试与独立进程 reopen；这不等于产品验收或完整 Geometry evaluator。2026-11-24 的近似载荷/unknown 状态/代表值预览接口原型有定向与包级验证，但没有扩大 D05 原先标记为 `VERTICAL_SLICE_VALIDATED` 的 exact-rational 验收范围。近似坐标是否能获得区间证明、误差如何传播、独立进程完整产品文件重开及公共 API 最终形状仍待验证。若后续产品明确要排除点圆，应通过新的领域决策修订此处与消费者规格；实现者不得自行把 `degenerateZeroRadius` 改成删除、普通圆或渲染失败。容差不能改变精确圆定义，也不能用于当前精确坐标判定。

## 7. 标量能力端口与结果依据

**二维接口原型已进入源码：** `GeometryScalarEvaluationCapability` 接受 `Expr` 与 `[Symbol: Double]` 并返回有限值/undefined/unsupported/numericalFailure/budgetExceeded。Geometry 在每次求值中从持久化 UUID 局部槽建立临时 `SymbolScope` 和符号绑定；每个 binding 同时保留源坐标的误差、来源与空间解释供调用层追踪。Plane 用 `RealScalarEvaluator` 的私有 adapter 实现该端口。此处不把 NumericalComputation 类型加入 Geometry 依赖，也不把数值结果作为 Geometry 作者内容缓存。

`geo.evaluate` 的窄标量能力接受 MathSemantics Expr 或 Condition、显式绑定、质量要求及预算，返回值/条件判断、方法、误差和失败状态。组合层可以将其适配到 NumericalComputation 的 typed 任务。Geometry 只接受完成了类型检查的结果：条件 false、unknown、unsupported、数学 undefined 与数值执行失败不互相转换；`isDefined` 对实现不支持也不能变 false。标量能力缺失时，仍可输出已构造的符号半径及可证明的基础领域状态；依赖能力才能回答的问题必须保持 unknown/unsupported。

结果依据至少覆盖定义结构、引用解析所用固定输入、坐标绑定、数学空间、标量方法/配置及证据等级。调用方将此依据与 Document 数学状态和具体消费目标关联；视图一缩放只会影响视图一的投影资格，不应令 Geometry 的数学结果或视图二投影失效。旧结果迟到、撤销/取消后返回时，调用方重新检查依据；可复用的数学材料也不能恢复已结束的编辑候选或旧目标资格。

Geometry 不承诺任意精度，也不以一个 Double 的小数位数推断已验证误差。若端口只提供经验估计，要求保证界的测量/导出目标不得接纳；交互预览可按自身质量政策接收带明确警示的结果。预算至少覆盖引用遍历、表达式大小和标量运算；取消必须能产生可诊断终止，不将部分圆值报告为完整求值。

## 8. 创建、拖动、删除与保存时序

创建 A、B 时，Feature 获取候选坐标，调用 `geo.point.free`，再由 Document 分配身份并原子提交。创建 C 时，Feature 在一个有效读取视图上解析 A/B 角色，调用 `geo.circle` 与 `geo.validate`，提交 C 的定义及展示实例。两个展示实例引用同一 C；它们的配置不是两个圆的数学定义。

拖动 B 时，Feature 将屏幕输入转换为数学空间坐标，经 `geo.point.free` 形成候选并发布编辑会话有效状态；两个视图观察同一候选。C 的定义和身份不变，其求值依据因 B 改变而失效。新有效状态对外可见时，旧结果必须已经失去当前资格；两个视图可以在不同时刻得到新投影，旧画面若暂留必须明确标为过期。取消同时恢复两视图所依据的有效数学状态；提交实际变更才形成撤销记录，无变化提交不制造历史。

删除 B 的本场景默认用例保留 C 与其 B 引用。Geometry 在新固定快照返回 `missingReference`，不级联、不猜同名替代。Document 保存一致已提交快照，保留定义、身份、引用及展示配置；派生几何值可重算，缓存不能成为恢复数学含义的必要来源。保存期间的预览不混入普通文档保存，也不要求撤销历史跨重开持久化。

## 9. 依赖摘要、复制与扩展治理

`geo.dependencies` 从定义提取几何引用，也遍历坐标 Expr 与必要 Condition 的外部语义符号；返回是否完整。局部近似坐标槽属于本定义内部绑定，不伪装外部来源。未知节点或无法遍历的扩展必须标不完整，调用方不得据此断言对象无依赖。依赖索引为派生数据；用户明确创建的几何约束若将来出现，须由其独立权威定义承接，不能与展示关联混成一张可编辑关系表。

独立复制几何子图时，调用方从一致快照取得引用闭包并分配新身份；同文档与跨文档闭合 point/circle 子图均有显式引用重写验证。跨文档时，未选中的现存依赖使复制原子拒绝；不自动扩大选择或保留外部 live link。Geometry 不分配身份，也不提供万能 rewrite 入口。来源记录、固定快照及展示实例各按[关系契约](../../01-Architecture/Cross-Feature-Object-Relations.md)处理。

新增线、圆锥曲线、三维对象或显式约束时，逐项写明定义权威、角色、空间、退化、可解析性、结果证据及至少一个真实消费者，再决定其包内目录和对外 `geo.*` 子入口。复杂求解器经特定窄端口注入；不能把所有几何算法、采样、投影、网格、声音与 UI 收进 Geometry。

## 10. 跨领域消费边界

| 消费者 | 从 Geometry 取得什么 | 必须由消费者决定什么 |
|---|---|---|
| PlaneFeature / Canvas | 点/圆定义候选、带状态的几何值与来源；Canvas 经前端适配接收可投影值 | 文档事务、手势、展示实例、过期画面与命中策略；Canvas 不改数学定义 |
| SpaceFeature | 第 52 轮提出的三维点、空间直线、空间平面定义与求值候选 | 相机、深度约束、三维交互与投影；二维圆不因视图三维化自动成为空间圆 |
| Sampling | 可定义的几何值、边界或显式失败 | 点位、覆盖、连接及质量；`classificationUnknown` 不等于空域 |
| Modeling | 生成参数可能引用几何值与证据 | 网格拓扑、重建映射、直接编辑和导入材料；Geometry 不拥有模型历史 |
| AudioCreation | 将来可请求明确封闭轮廓/边界的几何数据 | 重心径向映射、C/S 音色、频谱、采样率及听感；退化圆不能冒充可采样轮廓 |
| Persistence / Export | Geometry 的 typed 定义与稳定引用、必要状态说明 | codec/格式能力、未知内容保护和损失报告；派生半径不变成作者权威 |
| Notebook / DataFeature | 对同一对象引用或几何派生结果的只读消费 | 嵌入身份、表格语义、可视化和结果资格；不私存第二份数学真相 |

这些是边界与待验证接线。Geometry 尚未定义三维曲面、通用封闭轮廓、约束求解或导入文件格式；相关消费者必须协商能力或报告 unsupported，不能从三维基础点/线/平面的设计候选推断已有曲面支持。

## 11. 旧项目迁移与平台边界

旧 GeometryCore、GeometrySolver、Plane 可提供点/圆构造、引用解析、条件与交互案例线索。迁移以能力和验收为单位；旧 `MathObject`、混合锚点/展示状态、全局 epsilon 与 solver 未接线能力不直接继承。Next 文档与旧代码状态不同；旧包测试不能证明本设计的运行时调用链。

本包公开契约不含 Apple、Android、桌面 UI、GPU 或设备类型。跨平台可编译性及各平台实际交互仍需分别验证。几何求值正确性也必须用独立数学用例检查，不能用“画出来了”作证明。

## 12. 行为测试规格

下列全部 **NOT_RUN**；接口实验先使用可控固定解析器和假标量能力验证状态与完成顺序，再用独立参考检验真实几何值。规格通过只能证明覆盖到的协调和几何案例。

| ID | 初始条件/操作 | 必须观察到的行为 |
|---|---|---|
| G01 | A=(0,0)、B=(3,4)，创建 C | **VERIFIED**：C 只存 A/B 引用；派生 exact 半径 5；Geometry 不分配 Entity 身份 |
| G02 | A=(0,0)、B=(1,1)，创建 C | **VERIFIED**：半径 Expr 为 `sqrt(2)`；平方距离 2 未冒充半径，也未转浮点 |
| G03 | C 在两个视图各有展示实例 | 两实例共享 C 定义/身份，各自样式与相机独立 |
| G04 | 取得旧读取视图后移动 B，再解析旧 C→B | 旧解析器返回旧 B；新解析器返回新 B，C 定义不变 |
| G05 | 发布拖动预览、取消、提交及撤销，控制结果乱序完成 | 不适用结果失去当前资格；旧结果不得恢复候选状态；两视图有效数学状态一致 |
| G06 | B 移到 A 且 exact 坐标相等 | **VERIFIED**：C 定义/身份保留，结果为 `degenerateZeroRadius`、半径零；Document 产生一次内容历史 |
| G07 | 不同点的近似坐标代表值相等但误差未知 | 不用 epsilon 判零半径；分类保持未确定并附证据范围 |
| G08 | 删除 B，后创建同名新点 | **VERIFIED**：C 保留原引用并报告 `missingReference`；同名点不自动修复 |
| G09 | 显式恢复同一稳定身份的 B | **VERIFIED**：新值重新解析 C；旧 missing snapshot 仍保持 missing |
| G10 | 创建时 center 指向线、through 指向不同空间点 | 当前候选角色/空间检查拒绝；不写入半份定义 |
| G11 | 自由点坐标 Expr 为 `1/0`，另测非法近似载荷 | 前者记录可结构合法但求值未定义；后者拒绝记录 |
| G12 | x/y 有外部语义符号和条件、另有未知节点 | 依赖摘要包括可见引用，未知部分标不完整；不能声称无依赖 |
| G13 | 只给出 `sqrt(2)` 结构而标量能力缺失 | 可保留符号半径，数值测量返回 unsupported/unknown；不伪造近似值 |
| G14 | 标量能力仅给估计，目标要求保证界 | Geometry 保留证据，目标不得接纳为合格测量或导出 |
| G15 | 视图一缩放/改色，视图二不变 | 几何数学依据继续有效；仅相应视图的展示派生结果检查失效 |
| G16 | 复制 C 而不复制 A/B；再复制闭包并重映射 | 前者标共享依赖；后者需新身份和完整映射，不能残留旧内部引用 |
| G17 | 引用循环、遍历超预算或求值取消 | 分别报告失败/终止，不无限递归、不交付完整假结果 |
| G18 | 退化圆交给采样、音频轮廓及显示消费者 | 各消费者明确接受或拒绝；Geometry 不用渲染有无决定数学状态 |
| G19 | 保存过程中有未提交拖动预览 | 保存一致已提交定义与引用，重开后可重算；预览不混入保存 |
| G20 | 依赖与公开签名审计 | Geometry 只依赖 MathSemantics；无 Document、Numerical、Canvas 或 UI 类型进入后端签名 |

## 13. 未决项与设计退出条件

- **D01 真实引用解析**：截至 2026-10-10，正式 point/circle 类型已通过 Geometry/Document/Persistence 纵切验证 owner-local `EntityID`、固定快照引用解析、删除后 missing-reference、同/跨文档 copy rewrite/reject 及独立 reopen；MathSemantics declaration persistence 另有受控 restore 证据。当前 D01 范围及未冻结项见[架构决策状态表](../../03-Validation/Architecture-Decision-Status.md)。这不证明其他 Geometry 节点、递归多层依赖或完整 Plane Geometry 接线。
- **近似坐标编码**：GeometryPersistence v3 已编码有限 Binary64 代表值、误差、来源、坐标解释和局部槽，并保留 v1/v2 exact payload 读取。外部 Product 保存/打开、跨进程重开、损坏值拒绝仍需独立核对。
- **标量能力适配**：窄协议和 Plane `RealScalarEvaluator` adapter 已有编译与测试证据；其结果目前仅支持代表值预览，区间误差传播、正/零证明和预算/取消的完整 consumer 行为仍未实现。缺少证明时保持 `classificationUnknown`。
- **范围扩展**：本轮已提出三维基础点/线/平面候选；它们仍需实现证据。三维约束、曲面、轮廓提取、复杂建模与格式兼容需要另外的定义和消费者证据，不能从基础对象推断这些能力可用。

第 27 轮完成的是一个包的设计修订；2026-10-11 D05 首片另外验证了精确圆状态、history 与 Persistence reopen。其余 G03–G05、G07、G10–G20 仍是后续规格；下一轮可复核 FunctionDefinitions 对 MathSemantics 条件与数值能力的接线，近似坐标也需单独建立 evidence contract。任何实现仍须独立编译、数学验证、真实消费者与平台测试。

## 14. 第 52 轮：统一 `geo.*` 下的三维基础能力

第 27 轮的二维点与圆继续有效；本轮在**同一个 Geometry Package** 内提出三维欧氏基础对象，不创建 `SpaceGeometry` 并行真相，也不把线、平面各拆为物理包。新增的是候选操作族，不把 `geo.evaluate` 变成知道所有未来对象的中央类型分派。具体语言重载、泛型或分目标组织，待可编译接口实验比较。

| 候选入口 | 作者定义的输入 | 派生结果与角色 | 不在此入口完成 |
|---|---|---|---|
| `geo.point.spatialFree` | 明确三维数学空间与 typed x/y/z 坐标 | 不可变自由点定义；求值为带依据的三维点或分层诊断 | 屏幕射线的深度选择、Document 身份分配 |
| `geo.line.spatialThrough` | 同空间的 from/through 点引用 | 不可变过两点直线定义；求值为直线或无唯一直线的退化状态 | 线段长度、路径采样、渲染线宽 |
| `geo.plane.spatialThrough` | 同空间的 first/second/third 点引用 | 不可变过三点平面定义；求值为平面或无唯一平面的退化状态 | 三角形网格、无限平面绘制、曲面拓扑 |
| `geo.validate/dependencies/evaluate` | 上述任一定义及一次固定读取的角色解析 | 结构/角色/可解析性、完整引用摘要、依据与质量证据 | 全局仓库读取、UI 命中、文件发布 |

三维数学空间至少声明维数、坐标框架、轴/尺度与单位解释。不同空间或框架的三元数值不自动相等；映射须由调用方提供显式变换及证据。屏幕点击只给射线，不能由 `geo.point.spatialFree` 猜一个 z。SpaceFeature 必须先选择数学平面、轴或其他明确约束，再取得坐标候选；需要射线与约束求交时使用另行声明的后端窄能力，缺失则返回 unsupported，而不是在 Feature/Canvas 中补求交算法。

三个坐标采用第 4 节同样的精确 Expr 或有证据的近似载荷政策。新增 z 不允许把屏幕小数默认为精确实数；单位不同的坐标运算须拒绝或经明确映射。`geo.dependencies` 遍历每个坐标的外部符号，点/线/平面引用与符号依赖分别报告完整性。三维点与二维点有不同角色，不能只按字段名 x/y 把二维点自动补 z=0，也不能将二维圆视为嵌入某个三维平面。

**首个内容/持久化切片（部分 G21/G22/G35 证据）：** `GeometrySpatialPoint` / `SpatialFreePointDefinition` 与二维 `GeometryPoint` / `FreePointDefinition` 使用不同类型；三维定义必须携带调用方提供的空间引用及精确 x/y/z。`SpatialSpace` 声明调用方身份、左右手约定和单位符号；当前坐标框架明确采用三个轴相同、坐标到声明单位一比一的刻度，尚不支持各向异性尺度或空间变换。Geometry 不分配身份。三维点和空间已进入 `GeometryContent` 固定快照、共享跨对象身份冲突检查、typed 身份解析、删除与复制；按二维角色解析时不会返回三维点。删除空间保留点及原空间引用并给出缺失空间诊断。GeometryPersistence v2 保存空间与三维精确点坐标，仍读取 v1 二维 payload；Document admission/session 可用宿主分配的身份在一个 history revision 中创建/删除空间点并支持 undo/redo。SpaceFeatureApple 已将共享点 store 接到此 admission session，但 session 仍只存在于 Space Feature 生命周期内，没有产品文件打开/保存 UI。定向测试验证编解码往返、v1 兼容、session history 往返以及 SnapshotArchive 编码/重开后重新 admission；这不等于实际文件存储闭环。

## 15. 三维求值、退化与结果资格

直线通过 P、Q 时，方向可由 Q−P 派生；**定义记录**只保留 P/Q 引用。P 与 Q 被证明为同一点，记录和身份仍存在，但没有唯一的过两点直线，返回 `degenerateNoUniqueLine`。平面通过 P、Q、R 时，法向可由两个差向量的叉积派生；三点被证明共线或有重合时，没有唯一平面，返回 `degenerateNoUniquePlane`。这两类退化不同于第 6 节有明确单点点集的零半径圆，不能一律作为“空几何”处理。

点位置或直线方向、平面法向若含符号/近似坐标，领域只给能够证明的结论。不能证明非零方向或非零法向时保持 `classificationUnknown`；近似代表值看似不共线不足以证明。数学表达式有定义但当前标量能力不支持、引用缺失、角色错误、预算耗尽和取消分别报告，不把它们变成退化状态。若只可构造方向/法向的符号 Expr，可返回符号几何材料及证据；要求测量或建模质量的目标是否接纳由消费者判断。

普通直线与平面在本轮是**无方向/无正面约定的几何集合**。P→Q 和 P,Q,R 的顺序可用于计算临时方向或法向，但不授予音频相位、网格朝向或法线正面的作者语义；这些若成为作品事实，需要另外的显式定义。Canvas 的相机/遮挡和显示线宽不属于 Geometry。基础点/线/平面不产生曲面参数域、采样覆盖、闭合轮廓、三角网格或可编辑模型拓扑。

固定读取 R0 下求得的 P/Q/R 值及标量证据随结果附带。移动 Q 不修改直线定义，却使依赖 Q 的求值结果失去跟随目标资格；两个空间视图分别重投影。只改视图 V1 相机，不使纯三维数学求值或 V2 结果自动过期。过期和目标质量由 Document/消费宿主判断，Geometry 不给结果全局 `isCurrent`。

## 16. 与 SpaceFeature、Modeling 和持久化的交接

**SpaceFeature 创建与拖动：** Feature 从 Document 固定读取确认空间和引用角色，向 `geo.point.spatialFree` 或构造入口取得定义候选，在同一事务中提交作者定义与展示实例。点拖动要先取得明确深度约束的求解结果，再替换该点候选。真实交互求解能力尚未设计完成时，不能凭三维点已可表示就启用自由拖动按钮。两个视图共用有效数学状态，旧帧只可标过期。

**Modeling 接收：** Modeling 可引用固定的点、线或平面作为生成参数/约束来源，但必须声明具体用途、空间映射、所需质量和来源闭包。Geometry 的平面值不能冒充曲面三角网格；模型中的作者网格、生成步骤和拓扑身份仍由 Modeling 拥有。退化平面不得交给要求唯一工作平面的模型操作；缺曲面拓扑提供者时继续明确 unsupported。

**持久化与跨功能：** Document 持有对象身份、分区作者值和历史，Persistence 保存 typed 定义及原引用。三维方向/法向若可重算，不作为另一份可编辑权威保存；固定制品若需要它们作为再现材料，应由相应用途明确捕获。Notebook 可引用同一空间对象；音频径向映射不从“有三维直线/平面”自动成立，须声明可接收的二维轮廓或其他专门映射。删除 P 后保留引用它的线/平面原键与失联诊断，不按名称或同坐标对象自动重绑。

本轮不改变 `Geometry → MathSemantics` 唯一源码依赖，也不为三维算法导入 Canvas、SpaceFeature、Document 或 Modeling。复杂标量与约束求解仍经有名字的窄能力适配，具体协议需要消费者原型证明；缺失时保持定义可保存、运行明确不支持。

## 17. 第 52 轮三维行为规格（G21 类型切片已验证；其余 NOT_RUN）

G21–G36 补充二维 G01–G20。用固定假解析器和可控标量能力先验证状态/依据，再以独立数学参考检验三维值；静态规格不等于实现支持。

| ID | 初始状态与操作 | 必须观察到 |
|---|---|---|
| G21 | 在明确三维空间创建 P=(1,2,3) | 产生三维自由点定义，Geometry 不分配 Document 身份；**GeometryContent/type 身份与坐标测试已通过，Document/Persistence 尚未接入** |
| G22 | 二维点输入三维构造，或不同空间两点构线 | 角色/空间拒绝，不隐式补 z 或跨空间混用 |
| G23 | 三维指针只有屏幕射线，未选深度约束 | 不调用自由点定义构造假坐标；返回需要约束/能力 |
| G24 | P、Q 不同且坐标精确，构造空间直线 | 仅存引用；方向从同一固定读取派生 |
| G25 | P、Q 被证明同点，Q 后来移动 | 先报无唯一直线；新读取可转正常，定义/身份不变 |
| G26 | 三点被证明共线，构造空间平面 | 定义可保留，求值报无唯一平面，不交合格工作平面 |
| G27 | 近似三点代表值不共线但误差跨退化界 | 分类保持 unknown，不凭全局 epsilon 宣称正常 |
| G28 | 坐标含精确符号而标量后端缺能力 | 保留符号方向/法向及依赖；数值测量明确 unsupported/unknown |
| G29 | 读取 R0 后移动 Q，以 R0 求直线并新读取重求 | R0 仍读旧 Q；新结果依据含新 Q，定义引用不变 |
| G30 | 仅 V1 相机变化，V2 和数学状态不变 | 数学求值/V2 不自动过期，V1 投影重检 |
| G31 | 删除 P，再新建同名同坐标点 | 线/平面保留旧 P 键并诊断缺失，不自动重绑 |
| G32 | P/Q/R 外部符号及一个未知语义节点 | 依赖摘要列已知项并标不完整，不声称无依赖 |
| G33 | 将平面求值交给 Modeling 的网格生成请求 | 不把无限平面值当曲面拓扑或作者网格 |
| G34 | 将三维线/平面直接交音频径向映射 | 无明确轮廓/映射能力时拒绝，不制造默认声音 |
| G35 | 保存、重开并同时有未提交三维点拖动 | 恢复定义、身份和原引用；不混入预览或依赖缓存 |
| G36 | 包依赖与公开类型审查 | Geometry 仍只依赖 MathSemantics，无 Canvas、Document、SpaceFeature 或平台 UI 类型 |

通过这些断言只能证明三维基础对象的记录、状态和协调案例；三维射线求解、交点、曲面采样、拓扑和平台呈现仍各有独立证据门槛。

## 18. 防止统一 Package 演变为 God Geometry

统一 `geo.*` 是**对外领域边界**，不是要求所有对象共享一个可变基类或 `evaluate(any)` 中央 switch。包内至少将空间/引用契约、二维构造、三维构造与求值实现隔离；若曲面或约束算法引入新的依赖闭包、构建成本或独立质量门槛，先评估内部 target 或独立算法能力，而不是把它塞进基础定义模块。对外仍由具名 `geo.*` 能力和 typed 输入输出保持一致，不以任意字符串注册求值器。

新增几何对象必须同时给出：作者定义及引用角色、所属空间与单位、缺失引用/退化/不支持状态、固定读取依赖、结果质量、一个实际消费者和保存恢复行为。只提供可画图元而无这些契约，不能进入公共 Geometry 定义层。参数曲线的函数权威仍在 FunctionDefinitions，曲线/曲面离散覆盖属于 Sampling 或经单独设计的后端，生成网格与直接网格作者状态属于 Modeling；Geometry 可提供它们明确需要的基础几何值，但不接管各自的来源和输出保证。

## 19. Geometry persistence integration target (DRAFT)

2026-10-10 新增独立 SwiftPM target `GeometryPersistence`，作为 D04 compatibility admission 的第一个真实 consumer。它依赖 `Geometry`、`DocumentModel`、`DocumentRuntime` 与 `Persistence`；底层 `Geometry` target 仍只依赖 `MathSemantics`，不认识 Document、Persistence、archive、LayoutPlan 或 UI。

integration target 持有本 slice 的 Geometry codec 与 admission evidence adapter：它可将真实 `GeometryContent<EntityID>` 编解码为 `PartitionPayload`，报告 required partitions、Geometry 关系影响与 resource closure，并将未知 Geometry field 映射为 whole-partition opaque fallback。实体引用摘要按具体编辑的 `EntityID` 与受影响集合比较；命中引用时拒绝，无交集且摘要完整时才可标为已知独立。Persistence 只负责按 capability 和 evidence 产生准入/保存资格，不解释几何对象引用；Document/host integration 决定针对具体 edit 是否允许提交及整档是否可发布。

本 target 的 codec/version、compatibility admission record 与关系摘要只供受限首片使用，不冻结 Geometry 持久化 schema、任意 unknown-field passthrough 或通用资源事务。D03 的 durable publisher 目前仍由 validation layer 提供；新 target 依赖的是 Document capture/history/acknowledgement 和 Persistence archive 契约，而不是平台文件 API。

2026-10-23 更新：`GeometryAdmissionSession.recordRestoredSnapshot(from:)` 在 host 已从文件读取 archive、完成 Geometry admission 并安装可编辑 session 后，向内部 Document history 登记来源 revision。该状态只用于从该文件打开后的未保存判断，不代表 GeometryPersistence 自己读写文件，也不扩展 Geometry 核心 target 的依赖。

2026-10-24 更新：`GeometryContent.updatingSpatialPoint(_:x:y:z:)` 为已有三维自由点提供精确坐标替换，保留其 `EntityID`、label 与所属 `SpatialSpaceReference`。`GeometryAdmissionSession.updateSpatialPoint(_:x:y:z:basedOn:)` 在准入证据与文档 revision 仍有效时，将这类普通 Geometry 内容修改作为一次 Document history 提交；缺失对象、陈旧 revision 或不可编辑证据均拒绝。该能力不提供屏幕拖动反解或约束求解。

## 20. 显式约束下的射线求交能力（实验切片）

`SpatialInteractionSolver` 接受调用方提供的 `SpatialRay3D` 与 `SpatialPlane3D`，只计算前向射线交点。射线方向与平面法向在构造时以缩放方式归一化，避免对极大有限分量直接平方导致溢出；零方向/零法向拒绝构造。交点提供有限 binary64 坐标、沿射线距离与 `incidence = |direction · normal|`。平行且不相交、射线包含于平面（无唯一交点）、位于射线背后及非有限中间/结果分别返回明确失败。

2026-10-24 数值修复：若有限平面点与射线起点的直接坐标差或带符号投影和发生溢出，求解器将坐标按最大绝对分量缩放后再求偏移，并缩放回原单位；若缩放会抹掉非零法向贡献或恢复偏移溢出，则返回 `nonFiniteResult`。未溢出的普通坐标仍走原直接路径。此回退避免部分溢出中间值掩盖后续相消，但不是严格误差界，也不消除病态输入的舍入误差。

2026-10-24 算术界切片：普通有限直接路径可附带 `SpatialRayPlaneArithmeticErrorBound`，分别给出返回射线参数及交点 x/y/z 的绝对半径。实现以每步一 ULP 的舍入余量构造向外扩张区间，并将分子、分母、除法及坐标重建误差传播到结果。其参照对象是已经存储的 binary64 平面点、射线起点和已归一化方向/法向分量；它不包含这些值上游的测量、归一化来源或 SceneKit unprojection 误差，也不是几何定义误差或物理测量精度。若走缩放溢出回退、分母区间触及零、或不能得到有限区间，`arithmeticErrorBound` 为 `nil`；nil 表示未认证，不表示零误差。Space 将坐标界变换到数学坐标后用于约束拖动提交：任一自由坐标的界未知或超过半个十进制步长时拒绝提交；这不构成端到端屏幕输入精度保证。

求解器不选择约束、不设置全局近似阈值、不分配 Geometry 身份，也不改写 `GeometrySpatialPoint`。SpaceFeature 可用 incidence 制定其交互质量政策，但必须让用户明确选择约束，并在把近似坐标提交到精确点之前执行显式、有界的精确化步骤。该 API 不承诺测量误差界；极端相消或病态输入仍由调用方根据 incidence 和交互容差拒收。SpaceFeature 当前将其用于四个作者页的场景点拖动；屏幕射线输入另受 SceneKit unprojection 精度影响。


### 2026-10-26 neutral transfer boundary

`GeometryPersistence` public admission values now use `DocumentModel.DocumentPartitionPayload` and its snapshot form. The adapter converts to Persistence's archive payload only when invoking the existing low-level `CompatibilityAdmissionEvaluator`; Geometry decode/admission ownership is unchanged. Persistence remains a private implementation dependency of GeometryPersistence. Its archive payload does not leak into SpaceFeature's production target. Existing archive bytes and Geometry partition versions are unchanged.
