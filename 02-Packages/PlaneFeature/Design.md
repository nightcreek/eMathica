# PlaneFeature 详细设计

状态：**DRAFT / 完整 Plane 功能仍未实现。2026-10-28 已完成 Plane Curve/PiecewiseCurve Sampling 公共契约的单路径迁移；公式来源、请求/evaluator/view basis freshness、最新任务接纳与 Canvas 只读投影仍归 Plane。此次 macOS 生产目标和定向回归通过；iPadOS 设备、保存重开与完整 App 实窗验收未执行。** 文中操作名为行为示意，不是冻结 API。

## 1. 定位与依赖方向

PlaneFeature 是二维数学创作的前端功能与用例组合包，不是新的数学后端。它组织工具、选择、公式输入、几何操作和显示目标，把用户意图转换成领域调用及文档事务。

允许依赖 Document、MathSemantics、Formula、FormulaUI、Geometry、FunctionDefinitions、SymbolicComputation、NumericalComputation、Sampling、Canvas、ProductUI。它可以同时看见前后端接口以实现适配；任何后端不得反向依赖本包。FormulaUI与FunctionDefinitions均为显式依赖，避免借传递导入使用其公开能力。

本包不实现几何求交/退化判断、CAS、数值求值、采样算法、公式排版或GPU绘制。只出现一次的领域算法也不能以“工具逻辑”为名放进Feature；应回到有权威的后端。不得复制文档定义、另存一个可写Workspace或建立万能计算服务。

## 2. 内部职责与状态

| 模块候选 | 职责 | 不拥有 |
|---|---|---|
| UseCases | 创建/编辑/删除、事务组合及失败政策 | 数学定义及领域算法 |
| Interaction | 工具状态、选择、手势意图与编辑会话协调 | 作者对象镜像 |
| Composition | 文档/几何引用、计算端口、采样/显示适配 | 后端内部数据访问或隐藏fallback |
| Presentation | Canvas、FormulaUI与产品控件接线 | 公式布局或绘制实现 |

这些是同一前端Package内部模块，后端已在独立物理包。数学对象和定义归Document/领域，展示配置语义归Canvas，未提交工具状态归当前Feature会话。选择对象身份与显示实例身份分别保存，不用数组索引或标签名定位对象。

## 3. 五组公开入口与输出

| 操作 | 输入 | 输出 | 调用者责任 |
|---|---|---|---|
| `openPlane` / `closePlane` | 文档访问能力、数学空间、视图配置、宿主端口 | 功能会话、所需能力诊断及关闭回执 | 区分关闭视图与关闭文档；不自动丢弃候选 |
| `handleIntent` | 选择、创建、拖动、属性或公式编辑意图及来源依据 | 受控预览/提交回执、失败或所需用户选择 | 不向UI承诺失败操作已写入 |
| `observePresentation` | 目标视图/当前会话 | 一致作者读取依据、选中显示结果、过期/计算中/失败状态 | 前端按依据呈现，不把计算中当空对象 |
| `describeSelection` | 对象/实例选择和一致读取 | 可执行工具、可编辑字段的领域语义及限制 | 属性面板不能自行决定改半径意味着什么 |
| `requestHandoff` | 选择范围、引用/副本/快照模式、目的 | 可交宿主的来源描述或拒绝 | 音频/模型/笔记等接收方自行建立其领域作品 |

保存、导出、打开其他功能由宿主端口承接；本包不直接依赖Persistence、Export或Notebook。宿主端口分别表达操作目的，不暴露全部应用状态。

## 4. 首个闭环：A、B与圆C的双视图

创建用例在一个Document作者会话预分配A/B/C身份。Geometry生成自由点和“中心A、经过B”的定义候选，宿主展示适配器生成两个显示实例；全部通过同一候选读取校验后原子提交。任一失败不创建半组对象。

两个视图共享数学空间，允许相机/缩放/标签与局部样式不同。拖动B时，Canvas的命中提供来源与显示依据，Feature重查当前B角色，再把屏幕位置经明确视图映射转成该数学空间坐标。

每次拖动替换本会话候选B定义，不累加基于旧帧的偏移。C的构造引用不变；Geometry重新求值，两个投影任务可先后完成。Document发布有效状态时旧结果同步失去当前资格，旧画面只能标为过期。

取消恢复已提交状态；提交实际改变产生一次撤销，拖回原处为noChange。第二作者编辑返回busy，不能为了同时编辑两个视图而建第二份B。

仅缩放V1先改变其目标局部配置，重新判断V1采样/投影需求；纯数学结果与V2不因此失效。相机需要持久化时按Document规则另行提交，不混入拖点的作者事务。

## 5. 数学失败与用户修改

结构/角色错误拒绝候选。自由点移动使下游退化、无法解析或算法不支持，不自动拒绝自由点修改，除非存在显式领域约束。Geometry 第 27 轮已给出 D05 候选：A、B 被证明重合时 C 为身份保留的零半径退化圆、点集为中心单点；该选择尚未经过实现与产品验收，UI 不能自行改成普通圆或对象不存在。

删除B默认保留C身份和构造，显示缺失引用；未知内容影响无法确定时遵守Document的impactUnknown拒绝。撤销恢复同一身份可重新解析，新建同名B不能修复。删除显示实例不删除C，级联删除须另有明确操作范围。

编辑C的“半径”不能直接写一个派生数值。工具必须列出明确的领域操作，例如移动经过点、更换构造或增加约束；未设计/未支持的操作不提供伪可编辑字段。圆上取点、吸附和精确测量必须调用支持的领域能力，不能从近似折线或屏幕像素制造数学事实。

## 6. 函数、公式与计算用例

FormulaUI输出结构编辑提议，宿主/Feature用Formula.applyEdit得到候选。语义解释使用冻结的作用域，不以坐标轴名字隐式绑定所有同名符号。未完整公式可按作者政策保留，但不能假装可绘图。

函数对象的参数绑定、表达式、声明范围、共同/分量 Condition 与外部槽由 FunctionDefinitions 拥有。Feature 只消费其公开构造、校验和固定评价描述，不能自行在私有 struct 中冻结第二套全产品函数模型。该设计补上所有权，不代表函数绘图已经通过真实评价、采样和显示验收。

符号化简/求导输出作为候选结果，完整保留条件与证据；用户接受后通过新用例提交。数值结果不写回精确定义。Sampling通过本包Composition中的窄适配器获取数值/符号能力，不反向导入计算包。

## 6.1 Plane Sampling 契约接线（2026-10-28）

Plane 的显式、参数、极坐标和 PiecewiseCurve 消费使用 CurveSamplingContractRequest / PiecewiseCurveSamplingContractRequest 与原生 contract result。Sampling 返回几何段、执行状态、producer coverage、quality assessments、diagnostics 和 provenance；Plane 的 coordinator 仍在每个异步交界处检查最新 generation、FunctionDefinition basis、契约 request/evaluator basis 与 view configuration basis，并负责 cooperative cancellation 和最终接纳。unknown 或 conditional quality 与“允许展示当前有效几何”分开处理。

Canvas 只收到 Plane 投影的值：有序 segment（piecewise 保留 branch identity）、producer coverage atom、quality assessment、diagnostic 与 provenance。Canvas 不推导覆盖、连续性或质量保证。采样结果不写入 Document；本链路为内存派生状态，因此保存/重新打开持久化不适用，此结论没有扩展到其他持久化流程。

完整审计、迁移准入、测试和性能数字见 Plane Sampling migration report。Sampling 包中仍保留面向其他调用方的 Legacy overload 与仅供差分测试使用的 package-internal mapper；PlaneFeature 生产源码不引用 Legacy request/result/basis。历史长时间研究 benchmark 和 iPadOS 实窗没有纳入本轮常规门禁。

## 7. 异步目标与会话结束

数学求值、各视图采样/投影、属性测量分别有目的和质量要求。目标依据包括实际读取的定义/依赖、作用域、提供者配置及必要视图配置。不能仅检查C自身版本，也不能用全局文档变更让所有视图无条件失效。

任务完成时经Document.offer检查依据与替换规则；低质量晚到不覆盖已经合格的结果。关闭视图关闭其目标，关闭Feature终止相应订阅/意图，取消底层任务仅作资源管理，迟到回调仍必须检查。

已获得的固定导出捕获能否继续由宿主政策决定，不因Canvas卸载就释放其必要资源。重开同一持久视图键是新会话，旧回调不可进入。

## 8. 接线与消费者

```text
intent = canvas.query(pointer, presentedFrameBasis)
read = document.read(effective)
selection = plane.resolveSourceAndRole(intent, read)
edit = document.beginEdit(base: committedRead)
edit.preview(geometryAdapter.replaceFreePoint(selection, mappedCoordinate))
mathRead = document.read(effective)
value = geo.evaluate(circle, resolverBoundTo(mathRead))
mathChoice = document.offer(mathTarget, value, mathReadBasis)
for each activeView:
    // 此处仅为 C 的几何路径；是否可显示退化/未知状态由目标能力决定
    scene = planeAdapter.geometryScene(mathChoice, frozenViewRequirements)
    viewChoice = document.offer(viewTarget, scene, completeBasis)
    canvas.present(coherentUpdate(viewChoice))
```

代码仅示意数据来源；计算不运行在Document原子发布边界内。创建/提交操作需按真实API细化，不能把伪代码当可编译实现。

## 9. 未来计算器与嵌入的交接预留

| 接收方 | Plane交出的内容 | 接收方拥有 |
|---|---|---|
| Notebook | 同文档对象引用及展示实例请求，或明确快照/副本请求 | 块身份、内容顺序、嵌入提交 |
| 音频创作 | 函数源引用、数域/条件与捕获依据 | 时间/幅频映射、声道、音色；不能直接把屏幕曲线当PCM |
| 建模/Space | 源对象与明确空间/映射意图 | 2D到3D的映射、生成定义和拓扑；不存在默认隐式升维 |
| 数据分析 | 显式选择的数学源或固定样本及质量/来源 | 列含义、统计用途；显示样本不能冒充原始观测 |
| Export宿主 | 选择范围、固定内容捕获需求、显示/格式意图 | 格式、损失和交付；不读取临时绘图缓存代替源 |
| Recognition宿主 | 用户发起的输入意图及确认目标 | 推理及候选确认，不自动创建几何对象 |

交接不把Feature对象传给后端；描述由稳定来源与操作模式组成。独立副本需领域闭包复制，快照需实际内容，不能只传旧版本号。跨文档live关系暂不支持。

## 10. 能力及范围管理

首期产品验收为两个自由点、中心经过点圆、同空间双视图、拖动/取消/撤销/删除/恢复。真实任意拖动仍依赖Geometry近似坐标/根式结果及D05，不得用3-4-5样例通过宣称完整支持。

函数绘图、显式约束、吸附、导入`.ggb`与艺术效果列为能力扩展，不用静默fallback假装支持。新工具先给出领域操作、输入角色、源修改政策和失败，后加入工具菜单；不在中央开关堆所有数学算法。

## 11. 验收规格（全部 NOT_RUN）

| ID | 案例 | 断言 |
|---|---|---|
| L01 | A/B/C与两个显示实例创建 | 单次提交，失败无半组内容 |
| L02 | 拖B双视图异步完成 | 共享有效数学状态，结果各自依据正确 |
| L03 | 取消/拖回原处/撤销 | 不复活候选，无变化不制造历史 |
| L04 | V1缩放 | 数学与V2资格不无条件失效 |
| L05 | B与A重合 | 领域状态可见，不由渲染器裁定 |
| L06 | 删B、同名新B、撤销 | 失联保留、名称不重绑、身份恢复有效 |
| L07 | 编辑C半径 | 无隐式改数学构造策略 |
| L08 | 过期命中/像素测量 | 重新验证来源，不作精确事实 |
| L09 | Formula解释条件与作用域变化 | 不丢限制或误绑符号 |
| L10 | 高质量先到、旧任务晚到 | 目标检查后选择，不最后完成者获胜 |
| L11 | 关闭再打开视图 | 旧生命周期回调不越界 |
| L12 | 保存发生于拖动 | 宿主捕获已提交内容，不混预览 |
| L13 | 音频/模型/数据交接 | 来源模式明确，领域含义由接收方决定 |
| L14 | 后端依赖与实现审计 | Feature不复制算法，后端不依赖Feature/UI |

先用假领域提供者验证协调，再以真实几何和视图验证数学/交互；假测试不证明精度、退化规则或设备性能。

## 12. 未决与交接

FunctionDefinitions 已提出函数权威契约，Geometry 已提出 D05 退化候选；两者仍待真实产品验证。第 12 轮当时记录的 D01 泛型引用组合与 D03 bytes-based 分区原型状态是历史快照；截至 2026-10-10，D01 的受限 Geometry identity/reference/persistence 与 semantic declaration restore 纵切状态见[架构决策状态表](../../03-Validation/Architecture-Decision-Status.md)。屏幕到数学空间映射精度、工具范围和近似数值政策仍需验证；本状态不代表完整 Plane Geometry 消费。UI 承诺必须与实际能力一致，不把候选设计写成已通过的产品行为。

第 12 轮未实施产品、未新增后端包；当时下一轮细化 SpaceFeature。本轮的函数与几何贯通复核见第 17–21 节。


## 13. 宿主注入与关闭协议

`openPlane` 的宿主输入按目的隔离：文档访问能力、固定的领域提供者集合、视图挂载能力、保存/交接请求端口。没有平台 UI 的后端提供者不接收窗口、控件或 Feature 会话。宿主组装端口时报告缺失能力；缺少函数提供者可以保留几何工具，但函数相关操作必须明确 unavailable，不能退回字符串绘图。

| 宿主端口 | Feature 输入 | 宿主输出 | 失败政策 |
|---|---|---|---|
| 保存请求 | 文档归属及用户保存意图 | 发布成功、失败或进行中 | 以 Persistence 实际发布回执为准；Feature 不维护第二份 dirty 标记 |
| 内容交接 | 固定读取、选定身份、模式及目的 | 接收方能力/准备结果、已完成或拒绝 | 接收方提交成功前不显示“已添加” |
| 导航/嵌入 | 指定功能与内容范围 | 新宿主位置或不可用 | 不由 Plane 创建 Notebook/音频私有对象 |
| 关闭处置 | 本 Feature 拥有的活动编辑及运行目标 | 明确提交、取消或暂不关闭 | 不取消其他 Feature 发起的文档会话 |

Feature 关闭与 Canvas 视图关闭分开：关一个视图只结束其显示目标；关整个 Feature 结束其订阅、工具状态和所属目标。文档可能仍被 Notebook 或其他 Feature 使用，因此不能自行关闭 Document。拥有未决 preview 时，提交策略遵守 Document 的 pendingCandidate；关闭不能静默提交上一候选。宿主允许继续的固定导出独立持有资源。

## 14. 意图处理与可扩展工具

`handleIntent` 不是任意字符串加字典。首期仅接受明确的选择、开始/更新/结束拖动、创建、删除及书写编辑请求；每种请求具有自己的角色、依据和返回状态。工具可按内部能力模块扩展，但外部不得注入代码绕过 Document 校验。

新增工具的内部描述须明确：支持角色、所需后端能力、输入如何映射、产生何种候选、何时提交、取消如何恢复，以及需要哪些失败诊断。Geometry 新增对象不要求 Document 新增中央类型分支，但需要工具或通用展示适配明确支持它；未知对象可保留并显示不支持，不能假装天然可编辑。

屏幕拖动坐标是近似输入，必须使用后端接受的数值表达与精度政策；不隐式把屏幕像素转换成“精确实数”。过期命中不得自动重新解释为鼠标下另一个新对象：重新验证原身份及角色，无法保持用户意图时拒绝并要求重新选择。

同一会话多次拖动可能异步校验。工具只消费最新已接纳候选的回执；早请求晚到不得把手柄位置退回旧候选。松手时如果最新候选未决，保持明确的提交中状态，等待其完成或允许取消，不假装已提交。失败保留上一个有效预览并显示诊断，最终提交对象必须与用户确认的候选一致。

## 15. 跨功能交接的事务边界

同文档引用交接固定源身份与用途，不要求复制定义。接收方实际提交前从一致状态复核身份及角色；期间源被删除时返回 missingSource，不把陈旧来源按名称修复。引用通常跟随当前定义；固定快照则绑定捕获内容，二者不因交接异步而相互转换。

独立副本交接携带固定读取及明确复制范围，接收方通过领域复制端口建立身份映射并原子提交。来源说明不会创建持续依赖。自包含快照在资源准备成功前处于 preparing；不能只凭旧提交编号宣称已完成。

用户取消交接后，未提交准备结果不再获准安装。若接收方已经提交，取消回执必须说明已完成；撤销需发起接收方明确用例，不能由 Plane 偷偷跨功能回滚。首期同一交接请求不自动重试提交；宿主用请求归属避免重复完成回调导致重复对象。

## 16. 补充验收与实施顺序

下列验收与 L01–L14 一并保持 NOT_RUN。

| ID | 控制条件 | 可观察断言 |
|---|---|---|
| L15 | 拖动 p1 校验晚于 p2；松手时 p2 未决 | 不回退到 p1，不提前显示提交成功；取消后迟到校验不生效 |
| L16 | Notebook 仍持有文档时关闭 Plane | 仅清理 Plane 所属状态，文档和 Notebook 继续有效 |
| L17 | 引用交接准备后删除来源；重复交接完成回调 | 明确 missingSource 或实际已提交结果，不重绑、不重复创建 |
| L18 | 宿主缺少函数能力但存在几何能力 | 几何工具可用，函数操作明确不可用；没有私有后端 fallback |

实现时先接通 Document 与假 Geometry 的创建/拖动协调，再接 Canvas 的命中与显示回执，之后引入真实 Geometry/Sampling。FormulaUI 输入与函数定义消费分开验收；函数归属缺口未解决前，仅书写编辑通过不能称函数绘图通过。未来音频等功能通过宿主交接，不作为 Plane 的内部子工具实现。

后续接线同步（第15轮）：函数定义的候选所有者现为 [FunctionDefinitions](../FunctionDefinitions/Design.md)，本包允许显式依赖其公开定义接口。此前“归属待定”由该草案补充；函数调用、三角节点和真实采样能力仍未验证，不据此宣称函数产品闭环通过。

### Formula semantic consumer slice implementation status (2026-10-10)

`PlaneFeature` now has one SwiftPM target and a tested symbolic expression-input host. The committed value is the existing `MathSemantics.Expr` stored by `DocumentHistory<Expr>`; this is not a Plane-specific expression DTO or a complete function definition. FormulaUI's single accepted Formula snapshot is an editing projection. The host requires an initial Formula projection to interpret to the committed Expr under an explicit `SymbolScope`, and it requires an explicit matching Formula projection for external semantic replacement. No Expr-to-Formula conversion is inferred.

Each proposal captures FormulaBasis, ScopeBasis, object/session identity, and DocumentRevision at the Plane host. FormulaUI remains unaware of domain revision. Structurally valid incomplete or semantically unsupported notation may advance the host-confirmed editing projection while the semantic commit is rejected and the prior Expr remains committed; this keeps the author candidate editable without making it a second semantic authority. Successful interpretation plus MathSemantics scope validation commits the Expr.

The earlier Formula semantic consumer slice did not implement FunctionDefinitions or a Condition field; that statement is a historical snapshot. The first single-parameter FunctionDefinition acceptance slice is now recorded below. Formula Condition input to its Expr slot remains a type mismatch. Do not infer real-valued domain acceptance or function ranges from structural Expr acceptance. The separate D06 consumer imports NumericalComputation and Sampling for a bounded explicit scalar curve path; it still does not establish full product plotting. See [Plane Formula semantic consumer first slice](../../03-Validation/Plane-Formula-Semantic-Consumer-First-Slice.md), [D06 explicit curve sampling first slice](../../03-Validation/D06-Explicit-Curve-Sampling-First-Slice.md), and [Formula to accepted FunctionDefinition first slice](../../03-Validation/Formula-Function-Definition-Acceptance-First-Slice.md).

## 17. 第36轮：意图、领域执行与作者事务

本轮只细化 PlaneFeature。作为前端 Feature，它的外部入口仍是第 3 节五组；不再增加一个覆盖全部算法的 `executeMathCommand`。一次用户动作被分为三个可观察阶段：

| 阶段 | PlaneFeature 拥有什么 | 必须委托什么 | 输出给下一阶段 |
|---|---|---|---|
| 用户意图 | 工具、目标实例、手势/公式编辑内容、发起帧及操作目的 | Canvas/FormulaUI 提供命中或书写结构，不裁定数学含义 | 带来源依据和明确操作种类的用例请求 |
| 文档用例 | 当前一致读取、对象/角色复核、候选集合、会话及失败政策 | Geometry/FunctionDefinitions/Formula 等领域校验，Document 原子预览/提交 | accepted/rejected/noChange 回执及新读取依据 |
| 派生执行 | 目标用途、质量要求、候选任务与取消范围 | Geometry/Numerical/Symbolic/Sampling 计算，Document 按目标接纳 | 目标所选结果、过期/失败诊断和 Canvas 只读场景 |

命中成功只产生意图线索；领域候选校验通过也不表示作者状态已提交；异步计算完成也不自动成为当前展示或作者定义。用户接受符号变换时，必须另发显式定义编辑用例，把 Expr、条件、范围与来源作为同一 FunctionDefinitions 候选交给 Document。不能将这三阶段合成一个返回 `success` 的总线，也不能让属性面板直接写半径或定义域字段。

`openPlane` 按工具能力报告可用性。几何与函数绘图可以分别启用；缺函数条件评价能力时不影响自由点编辑，但函数曲线工具明确不可用/受限。一个工具是否可见取决于该用例所需的完整能力，不能借几何或屏幕绘制 fallback 假装函数已支持。后端只接数学值、明确能力与预算，不接收视图、手势或 Platform UI 类型。

## 18. 几何与函数的两条派生路径

**A/B/C 几何路径**：Plane 从同一 effective 读取解析 C→A/B，调用 `geo.evaluate` 取得结构合法性、当前解析性、领域状态、符号/数值几何与证据。零半径、`classificationUnknown`、`missingReference` 与计算 `unsupported` 分别形成目标诊断。宿主只在已有几何值和相应显示能力允许时把它适配为 Canvas 图元；不能为了画圆强迫几何对象进入 Sampling 的“一元显式函数”接口。未来圆周参数采样若成为真实需求，须先提供明确参数化和质量契约，不能把当前圆结果暗当可采样函数。

**函数 F 曲线路径**：Plane 从固定读取取得 FunctionDefinitions 作者定义及相关外部来源。公式输入若用于编辑 F，Formula 是可编辑书写投影与语义候选，F 的权威仍是函数定义；若是 Notebook 独立公式，则另由 Notebook 拥有内容，不能自动形成 F。函数编辑经 `construct/validate` 明确参数签名、范围、共同/分量 Condition 与声明绑定，再由 Document 一次提交。绘图时 Plane 选择“单分量 y=f(x)”或明确的二维参数曲线映射，不能仅以显示的 x/y 名称推断绑定，也不能把三分量自动当三维对象。

Plane 把 F 的固定评价描述、完整声明范围、请求分量、条件、外部绑定、数学采样域和本视图所需质量交给窄适配器。该适配器向 NumericalComputation 提供带条件的点值任务，并把符号辅助能力按需注入 Sampling；Sampling 不回读 Document 或导入 Canvas。单分量曲线的点值与条件判定绑定同一参数行；参数只在 Condition 中出现仍进入实际评价依据。只请求第二分量不误用第一分量的局部 Condition；请求完整二维参数曲线则检查两个被请求分量。

Sampling 输出逐点状态、区间覆盖、连接与误差证据。Plane 先按目标用途调用 `assess`，再由 Document `offer` 检查来源、视图度量、目标生命周期、质量和替换规则；选中结果才映射到 Canvas 的明确分段场景。范围外、条件拒绝、数学未定义、未知、未执行不能映射成同一种“无曲线”；未知连接不自动补线。预览允许有限缺口时要显示局部质量，测量或导出要求更高时必须另按其目标门槛检查，不能复用预览的 accepted 回执冒充保证。

## 19. 双视图拖动和异步完成时序

同一文档、同一数学空间的 V1/V2 共享一个有效作者状态，分别拥有持久视图键、短期 Canvas 会话、相机/样式和显示目标。拖 B 时先用 Canvas 命中回执的帧与来源，在新的 Document 读取中复核 B 仍为可移动自由点；屏幕到数学坐标的转换必须记录视图映射与近似精度，不将像素小数伪装成精确有理值。

编辑会话每次用新 B 坐标**替换**候选，不对上一拖动偏移累加。Document 一次发布新有效 B 与旧结果资格撤销；C 的构造仍引用 A/B，不写派生半径。Geometry 结果可先到，V2 场景可先画完，V1 旧帧可暂留并立即标过期。两视图的数学 B 不因此分叉。拖动中取消同时恢复已提交数学状态与结果资格，旧任务迟到不复活候选；内容等价时可在新目标、依据及质量检查后复用材料。

仅 V1 缩放改变 V1 的投影/命中依据以及可能的采样误差度量；纯数学求值和 V2 不无条件失效。只改 V1 颜色主要更新 Canvas 绘制，不重做数学求值。高质量结果先被目标选中后，晚到低质量结果不可因完成时间覆盖。Plane 的 `observePresentation` 应分别说明期望数学依据、目标所选场景及最后实际帧；`Canvas.present` 的接纳回执不等于像素已显示。

松手时若最新预览候选仍在异步校验，返回 pendingCandidate，等待/取消，不静默提交旧候选。实际提交变化才形成一次撤销；拖回原处 noChange。删除 B 可保留失效 C 并诊断，重开后也不按同名点修复。普通保存读已提交捕获，不混入拖动预览；当前 D1 若在 D0 保存期间提交，D0 成功也不能清除 D1 的未保存状态。

## 20. 交接、权限与闭环证据

`requestHandoff` 必须区分持续引用、独立副本与固定快照。给 Notebook 的同文档嵌入保留源对象身份并另建 Block/展示实例；给 AudioCreation 的函数来源保留 F 身份、范围和 Condition，但声音作品的时间映射、C/S 声道、带宽与合成由音频领域承担；给 Modeling 的几何/函数来源需要明确二维到三维映射；给 DataAnalysis 的采样点不能冒充原始观测。固定试听、导出或实验需从已提交捕获取得实际资源闭包；屏幕曲线和 Canvas 截帧只代表展示制品。

Feature 可持有 Document 的受限写入口与各领域公开能力；Canvas/FormulaUI 接受只读场景/书写结构及意图回执；后端算法仅接受固定数学输入和窄能力参数。关闭 Plane 只结束自己的视图、订阅和目标，不关闭仍被 Notebook 使用的文档；已有固定捕获按宿主政策继续。删除/关闭/取消后的迟到回调按原目标生命周期拒绝，而非按相同 Entity ID 进入新会话。

首个贯通验收至少分两层：用可手动控制完成顺序的假 Document/Geometry/FunctionDefinitions/Sampling/Canvas 端口证明身份、原子发布、双视图与状态选择；再以真实几何退化、函数条件、投影、保存/重开和平台交互分别验证数学与产品行为。前一层通过不代表后一层通过，也不证明 Sampling 的全域覆盖或六平台一致。

## 21. 第36轮行为规格（全部 NOT_RUN）

以下新增 L19–L36；原 L01–L18 保留。夹具需能延迟候选校验、几何求值、采样、两个 Canvas 帧及保存发布，并记录每个目标的实际依据。

| ID | 初始状态与受控顺序 | 必须观察到 |
|---|---|---|
| L19 | Canvas 命中旧帧中的 B，当前 B 已删 | 重新读取后拒绝拖动，不按同名或屏幕位置替代 |
| L20 | 拖动 B 的两个 preview 校验逆序完成 | 只发布最新被确认候选；松手待决不提交旧预览 |
| L21 | A/B 被证明重合，C 求值完成 | 显示 D05 零半径退化诊断；不把 C 当删除或正半径圆 |
| L22 | C 引用 B 后删除 B，重开又建同名点 | C 身份/定义/旧引用保留且缺失，不自动重绑 |
| L23 | V2 新几何帧先到、V1 旧帧仍在 | 同一有效 B；V1 旧帧立即过期，不能当当前命中 |
| L24 | V1 缩放，V2 与数学源不变 | 仅 V1 投影/目标度量重检；V2 与纯数学值可保留 |
| L25 | 只改 V1 颜色 | 仅绘制相关更新，不改 F/C 定义或重做数学求值 |
| L26 | Formula 编辑 F，Expr 可解释但局部 Condition 无法保存 | 整个 F 定义变更拒绝；不单独提交新 Expr |
| L27 | F 常量分量伴随条件 `x≠0`，曲线跨零 | 条件仍参与评价，x=0 保留缺口及原因，不跨接 |
| L28 | F 二分量，只有第一分量有局部条件 | 只取第二分量不误拒绝；二维参数曲线两分量都检查 |
| L29 | 采样预览质量合格，测量/导出要求保证界 | 预览回执不升级；后两目标单独评估或拒绝 |
| L30 | V1 高质量场景先选、低质量结果后到 | 目标保留高质量选择；Canvas 不自动替换 |
| L31 | 已提交 D0 的保存进行中，拖动预览后提交 D1 | 保存 D0，不混预览；D1 仍未保存 |
| L32 | Canvas.present 已接受但实际帧失败 | observePresentation 区分已选场景与旧帧/失败，不能报画完 |
| L33 | Plane 关闭，Notebook 仍引用 F 与 C | 只关闭 Plane 目标；Document/Notebook 作者内容仍有效 |
| L34 | 把 F 交给音频，用户仅选择视觉曲线 | 必须明确引用/快照模式和时间映射责任；不把屏幕线段当 PCM |
| L35 | 把几何/函数交给模型或数据实验 | 需空间/列含义及消费要求；样本不冒充网格或原始观测 |
| L36 | 依赖与权限检查 | 后端包不导入 PlaneFeature/Canvas/FormulaUI；Plane 不复制算法或第二份可写定义 |

历史快照（第36轮）：当时只给出协议与案例，FunctionDefinitions、Geometry、Sampling、Canvas 与 Document 的真实接口尚未编译组合。此后单参数 FunctionDefinition 接受首片已验证 Formula→FunctionDefinition host 链；D05 产品决定、屏幕近似精度、条件数值判断、渲染表现及完整保存发布仍需各自验证。

## 单参数 FunctionDefinition 接受首片（2026-10-11）

当前 PlaneFeature 新增受限 host 纵切：FormulaUI 提案由 host 应用到当前 Formula；每个 host-confirmed Formula revision 同步生成新的 LayoutPlan，并独立尝试 Expr interpretation。只有 interpretation basis 与当前 Formula/Scope 一致、且 `FunctionDefinition` 对单个参数及输出 Expr 的引用校验通过，才提交新的 FunctionDefinition snapshot。

Formula 是当前编辑 projection；FunctionDefinition 是 Plane 显函数的 committed mathematical authority。incomplete、unsupported、unresolved、ambiguous、type mismatch 与 definition validation failure 保留编辑 Formula 和上一份 accepted definition。FormulaBasis、SemanticAcceptanceBasis、FunctionDefinitionBasis 分别负责 source freshness、解释尝试 freshness、图定义 revision。显式 `deleteFunction` 单独移除图定义；删除全部 Formula notation 本身不会删除函数对象。

当前 scope 仅覆盖一个身份绑定的实参数与一个标量 Expr 输出。host source metadata 保存成功接受时的 Formula source map，数学定义值不持有 selection、caret 或 LayoutPlan。host 可产生后续 Sampling 适配所需的 output Expr、parameter Symbol 和 FunctionDefinition revision；本 slice 不启动 Sampling、Canvas 或调度，也不证明最终 FunctionDefinitions API/ABI。

## FunctionDefinition 驱动 Plane live Sampling 首片（2026-10-11）

PlaneFeature 的组合层新增受限 live sampling coordinator 与 host-resolution integration。Formula 编辑仍同步应用 host proposal、解释并刷新 LayoutPlan；只有 `definitionAccepted` resolution 能提交到 Sampling。incomplete、unresolved、ambiguous、unsupported 或 type mismatch 仍可更新 Formula/LayoutPlan，但不会创建 generation，上一份 accepted FunctionDefinition 与其 Plane 曲线继续保持当前。

采样输入复用 D06：FunctionDefinition output Expr、参数 Symbol、function identity 和定义 revision 分别映射为表达式、独立变量、source identity 和 source revision；Plane 提供 domain、quality、budget，注入的 Numerical capability revision 进入完整 SamplingBasis。域、质量、预算或 evaluator revision 更新会为同一 FunctionDefinition 创建新 request。Sampling 在 detached task 中运行；新的 accepted definition 会取消并 supersede 旧 generation，任何迟到结果仍须通过 ticket 与完整 basis 校验。

2026-11-19 quality adjustment: Plane retains `SamplingQuality.interactivePreview` and its 9 equally spaced initial samples, 512 subdivision cap, and 1,024 evaluation cap so the live view stays within its interactive sampling profile. Sampling tightens that profile's viewport midpoint-deviation target from 1.5 px to 1.4 px and increases Plane's maximum subdivision depth from 10 to 12. This keeps the total evaluation and subdivision budgets fixed while giving high-curvature intervals more room to meet the tighter pixel target. The candidate remains derived evidence and keeps typed partial/budget outcomes. It does not change the function definition or promote a preview curve into mathematical authority. Visual smoothness still requires fixed-viewport runtime comparison.

Plane 状态区分无定义、当前定义采样中、当前 completed 结果、当前 partial 结果及当前定义采样失败。采样新定义期间可保留旧曲线作为 presentation fallback，并明确附带它实际代表的旧 FunctionDefinitionBasis；它不是新 definition 的数学结果。Formula 不完整但 FunctionDefinition 未变时，现有曲线仍是当前数学结果。显式 host 删除会取消 generation、移除 Plane graph authority 并拒绝迟到结果。

历史快照：当时这条 live Sampling 首片只把结果交付给 Plane Feature，不含 Canvas。随后增加的 Plane→Canvas presentation 纵切见下节；OS background scheduler、持久化 FunctionDefinition 和最终公共 ABI 仍未完成。详细 Sampling 证据与本机 characterization 见[FunctionDefinition→Live Plane Sampling 首片报告](../../03-Validation/FunctionDefinition-Live-Plane-Sampling-First-Slice.md)。

## FunctionDefinition → Canvas presentation 首片（2026-10-11）

PlaneFeature 现在可将已通过 Plane ticket/basis 验收的 `PlaneFunctionSamplingState` 转为 CanvasCore 不可变曲线 presentation。Canvas 不读取 Formula、FunctionDefinition、Sampling request/task，也不裁定数学结果 freshness；Plane 在 adapter 调用前已完成选择。presentation 保留显示几何的 source/request basis、target 与 fallback basis、terminal status、diagnostics 和 sampling provenance。

不完整 Formula 不改变 accepted definition 或 Plane state，因此 Canvas 仍收到 `.current`。若接受了新定义但 sampling 尚未完成，旧曲线仅以 `.samplingWithFallback` 携带旧 source basis；新结果被 Plane 接受后才映射为 `.current`。failure/no fallback、failure/fallback、current partial 与 noGraph 都保持不同状态。CanvasCore 对各 sampling segment 分别生成 polyline；screen transform 不改变 samples，CoreGraphics clipping 只裁剪绘制像素。

当时的 Canvas consumer 首片不接 Plane product View；这项限制现由后续首个 Apple View 纵切收窄。坐标轴/网格、命中、相机、手势、动画和完整 Canvas scene/session 仍未实现；PlaneFeature 与 CanvasCore 的 API 均为 DRAFT。详见 [Canvas 详细设计](../Canvas/Design.md)、[Plane→Canvas 首片验证报告](../../03-Validation/Plane-Canvas-Consumer-First-Slice.md)和[产品实时绘图 View 首片报告](../../03-Validation/Product-Realtime-Plot-View-First-Slice.md)。

## 产品实时绘图 View 首片（2026-10-11）

新增 `PlaneFeatureApple` 组合 target 和最小真实 macOS AppKit/SwiftUI host。View 显示由 FormulaUIApple `CoreTextFormulaLayout` / `CoreGraphicsFormulaRenderer` 绘制的 Formula，以及由 Plane presentation projection 转为 CanvasCore path、再由 CanvasApple `CoreGraphicsCurveRenderer` 绘制的曲线。View 只转发 FormulaUI 结构化 intent、安装不可变 frame 并触发 redraw；FunctionDefinition、Sampling generation 和 freshness 仍由 PlaneFeature/既有 host 与 live sampling coordinator 管理。

2026-10-12 macOS App composition 接入后，`PlaneRealtimePlotView(model:)` 可接收由最外层 App 持有生命周期的 `PlaneRealtimePlotModel`；无参初始化保留给当前 bounded consumer/validation host。这样 App 只装配并拥有一个 Feature model 实例，View 不另建第二份 Plane state。正式 Xcode App 只直接依赖 `PlaneFeatureApple`，其余 Apple renderer/input 及后端产品通过此 package dependency closure 进入。

Formula edit 经 host proposal/apply 确认后，立即分叉为两条独立路径：FormulaBasis → LayoutPlan / Formula frame，以及 FormulaBasis → interpretation / FunctionDefinition acceptance → Sampling。语义接受不等待 Formula draw、AppKit transaction completion、Canvas frame 或物理 scanout；Formula layout/input 路径也不等待 Sampling。

显示顺序由 presentation-only `FormulaGraphPresentationBarrier` 保证。Plane sampling result 即使先于 Formula frame 完成，也可先进入 Plane 的 accepted result state，再作为 pending presentation 暂存；只有其来源 Formula frame 达到当前要求的 milestone 后，graph 才获得当前 View 的发布资格。首片选择“最新 Formula render input 已接受，且对应 AppKit Core Animation transaction completion callback 已到达”作为 milestone：它比 frame install 更能证明相应绘制 transaction 已完成，又不要求物理显示器 scanout。该 callback 只释放匹配的显示候选，不参与数学有效性判断，也不取消有效 Sampling。

FormulaBasis、FormulaFrameIdentity、FunctionDefinitionBasis、SamplingBasis 与 `PlanePlotFrameIdentity` 保持不同身份。迟到的 Formula frame、sampling ticket 或 graph frame 均不能倒退当前状态；显式删除会清除 barrier 中的 pending graph 与当前 ticket。当前 harness 通过可控延迟覆盖 frame callback；窗口真实 hidden/occluded 后恢复尚未作为独立运行场景验证。若 View 暂时不可用而 milestone callback 未到，数学状态继续推进、候选保持 pending；恢复时只有最新 identity 对应的 coherent frame/result 可发布。

已在真实窗口观察到：初始 `x²`；`+1` 后先显示新 Formula 再完成新曲线；尾随 `/` 显示 incomplete notation，同时仍保持同一 accepted definition 与 `.current` 曲线；在显式接受新定义后旧图转为携带旧来源 basis 的 fallback，结果接受后再替换；`sin(x)` 正常显示；`1/x` 绘成两条独立 path，保留 `currentPartial`。slow evaluator 活动期间继续输入 `x`，Formula 立即成为 `x`，慢任务最终完成后曲线才变为直线。显式删除清空 Canvas presentation，慢任务删除测试确认迟到结果不能恢复曲线。当前视图的输入控件是测试用的结构化 authoring actions，不是最终数学键盘。

同步职责限定为 UI：Formula 编辑/布局、不可变 frame install 和 render submission。Sampling 留在已有异步 coordinator；慢 evaluator fixture 不阻塞主线程。presentation redraw 可以合并 frame，但 basis 与 delete/ticket freshness 决定资格，不以最后完成绘制的顺序决定 current/fallback。

此首片证明一个单函数、单图层的实时显示接线，不构成完整产品 UI 验收。随后增加平台无关 `PlaneViewportConfiguration` 与按 view identity 隔离的 `ViewConfigurationBasis`，由 Plane host 持有 visible ranges 和 render size；CanvasCore 提供 math↔screen 正逆变换。AppKit surface 转发 drag、scroll 与 magnify 意图，Plane 更新 view 配置并立即重投影。已有 sampling coverage 时不创建新 request；超出 coverage 时，Plane 使用显式 20% 有界 x overscan policy 重采样，并用新 view basis/ticket 拒绝迟到结果。camera-only 更新不经过 Formula frame barrier；Formula、FunctionDefinition、Sampling 和 Plane frame 仍使用各自 basis。

Pan/zoom 不改 FunctionDefinition 或 FormulaBasis。重投影下的曲线仍是当前数学定义的结果；coverage 不足时旧采样只作为携带旧来源 basis 的 fallback。各 Canvas segment 独立保留，partial diagnostics/provenance 不因变换或裁剪改变。AppKit 输入已接线并构建；最初该自动化环境的指针注入返回 `noWindowsAvailable`，未能完成真实手势验收。2026-10-29 后续通过真实隔离 App 拖动补验了视口重采样及 freshness（见文末 App 宿主实时活动信号）；滚轮/放大手势、axes/grid、完整最终 gesture UX、命中/选择、自动 y-range、视口持久化或 screen-space error guarantee 仍未验收。

产品交互政策将设备类型保留到 viewport intent：鼠标拖动与精确 trackpad scroll 平移，传统非精确 wheel 在指针锚点缩放，trackpad magnify 在事件位置缩放，无有效 pointer 时使用 viewport 中心。滚轮/Pinch 灵敏度独立配置，单事件倍率限于 `[0.85, 1.18]`；可视 span 限于 `[1e-6, 1e6]`。连续 AppKit scroll/magnify phase 保持 gesture session identity；触控板滚动按 viewport pixel density换算。coverage 外的 sampling target 可取消/被最新 target supersede。2026-10-29 App 验收实际覆盖一次拖动，未覆盖滚轮/trackpad magnify，因此 overscan 手感、tick 临界抖动与重复手势重采样率仍未验证；详见[Plane Pan/Zoom 产品交互首片](../../03-Validation/Plane-Pan-Zoom-Product-UX-First-Slice.md)与文末 App 宿主实时活动信号记录。

## App 宿主实时活动信号（2026-10-29）

Plane 仅向 App 宿主报告短期实时活动，不拥有跨模块调度权。视口手势、公式预览选区拖动和采样任务起止经可选 `PlaneHostResourceActivity` observer 上报；接受的公式作者输入通过同一 observer 作为活动脉冲报告。App 组合根按工作区 identity 聚合这些信号并协调 Data 训练。Plane 页可见或 `PlaneRealtimePlotModel` 存活不等同于持续交互压力。页面离开时 App 先要求模型取消当前与排队的采样代次，等待采样器的合作取消完成，再撤销对应工作区活动；迟到的旧 entry 回调不影响新工作区。该回调不进入 FunctionDefinition、Sampling request、ticket/basis 或 freshness 资格，因此不改变曲线数学结果、请求身份、质量/预算或过期结果拒收语义。Plane 不依赖 Data，也不直接控制训练任务。

2026-10-29 同 App macOS 验收实际拖动视口，观察到 Plane 曲线仍为 current 且生成新的 viewport sampling target；CPU Float64 后台训练同时继续。GPU Sampling 当前不存在，因此本交互不证明 GPU/GPU 竞争处理。跨平台输入、自然热/内存事件和可重复手势性能仍需分别验证。

## Sampling/CAS 条件契约接线（2026-10-14）

Plane downstream input 携带已接受 `FunctionDefinition.condition`，Sampling request 必须显式携带此条件或 `nil`，且条件进入 request basis。Plane 数值 adapter 将 Condition 转为 `RealConditionEvaluator` 的单点 Binary64 observation，再映射回 Sampling 的结构化条件状态；Sampling 不接受缺少非空条件 capability 的请求，也不把未判定点用作连线依据。函数条件变更经 host 更新 definition revision；live sampling 必须以新 definition basis 创建 generation，迟到结果仍按 ticket/request/evaluator basis 拒绝。

Plane 发起 CAS 时把同一 `domainCondition` 放入 `SymbolicComputationContext.functionDomainCondition`，不与显式 assumptions 混写。导数候选仍绑定源 FunctionDefinition identity/revision，由 App/Plane 接纳与呈现；生成候选不会覆盖原 Formula。CAS 同步计算本身不调度异步任务，调用层掌握调度和取消生命周期。

## Plane Sampling Inspection 领域契约（2026-11-22）

采样诊断能力的快照、未启动原因、标记、wire request/response DTO 与回执校验属于 Plane 领域契约，放在跨平台 `PlaneFeature` 核心 target。契约仅携带有限采样观测、来源 revision、视口 basis 和候选标记；不携带 Formula 正文，也不执行插件代码、传输或授权。wire response 必须匹配提交时的 generation、FunctionDefinition 和 viewport basis，且每个诊断位置须落在原采样域内。

`PlaneFeatureApple` 的 macOS/AppKit workspace 仍负责生成当前工作区快照、维护活动标记并按当前 basis 接纳标记。App 宿主负责把 PluginSystem wire/workflow 类型映射到 Plane DTO，并按次提供 capability；PlaneFeature 不依赖 PluginSystem。iOS target 可导入同一套 DTO 和校验规则，但这项契约可移植性不代表 iPad 已有 Plane workspace、采样快照来源或 capability adapter；真实 iPad Feature 接入后仍须由宿主传入其公开接口。


## Plane-P01 macOS 正式工作区

App 通过既有资源准入创建一个 `PlaneWorkspaceModel`。每个曲线条目复用一个 Plane plot model 的 FunctionDefinition 宿主、分量、参数区间和采样协调器。显式、参数、极坐标条目共享同一画布配置。条目的颜色、显隐、选择和顺序属于会话显示状态。曲线命中基于当前画布的投影路径。等单位视口随窗口缩放，保持横纵坐标比例一致。

公式编辑在当前分量内开启。左侧只显示已提交的 Formula，草稿窗口显示 FormulaUI 当前投影。临时采样沿用现有 Sampling 接口，使用独立请求身份和当前 viewport basis。编辑时正式曲线降低不透明度，可绘制草稿使用原条目颜色。成功确认把最新候选一次写入现有历史。取消回到开始编辑的宿主值。切换条目或分量先尝试提交，若采样尚未结束则等待该草稿的结果，无效或绘制失败时保留当前草稿与已提交定义。多个临时编辑步骤可在草稿内撤销与重做。

工作区汇总各条目和草稿的采样活动，App 继续按原会话身份协调前后台资源。返回首页时等待正式及草稿采样取消后释放 App 会话。独立验证视图仍使用即时接受和公式渲染事务检查，以覆盖先前的 freshness 契约。P01 实窗、回归和边界见 [集成报告](../../PLANE-P01-WORKSPACE-INTEGRATION-REPORT.md)。
