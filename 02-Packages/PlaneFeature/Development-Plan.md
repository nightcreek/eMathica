# macOS 平面计算器开发方案与实施步骤

2026-11-23 · 评审稿<br>
核对基线：本地 `main@3797e27d066ef0abc219182b2ca1fe6b587fed8b`

## 1. 交付目标与开发顺序

建议先把当前 macOS 函数绘图工作区收敛到可验收状态。用户应能从首页进入 Plane，添加和编辑曲线，区分草稿与已提交结果，操作画布，保存并重新打开作品。首轮以影响编辑、绘图和作品内容的故障为优先。P01 晋升报告提出的 P02 工作随后收口，覆盖数学键盘与公式预览的焦点、材质和窗口适配。

完整 Plane 包括函数与计算、几何构造、集合与关系、文档保存与作品输出。几何按设计稿推进 A/B/C 双视图闭环。集合与关系需要补齐语义、计算和区域表示，首批范围在下文作为待评审方案。函数回归、精确几何接线和集合契约评审可以并行启动。只有整套工作区验收依赖共同的正式 App 与文档入口。

设计依据见 [PlaneFeature 设计稿](Design.md)、[实施顺序与决策门槛](../../01-Architecture/Implementation-Sequence-and-Decision-Gates.md)和 [P01 主线晋升报告](../../PLANE-P01-MAINLINE-PROMOTION-REPORT.md)。

## 2. 主线基线与缺口

| 领域 | 已实现或已有记录 | 当前缺口 |
| --- | --- | --- |
| P01 函数工作区 | `adcee4f1` 进入主线。正式 App 提供显式、参数、极坐标曲线、多个条目、公式草稿、等单位视口与会话退出。P01 有包回归与部分主线 Release 实窗记录 | 当时的专项 UI 重跑卡在 Runner 启动。后续 UI 和采样代码已变化，需要以当前 SHA 复核核心流程 |
| P02 编辑与界面 | 后续提交接入三区工具栏、玻璃控件和左右手布局 | 完整焦点切换、窄窗适配及实体滚轮与触控板体验缺少当前主线验收 |
| 公式、采样和绘制 | `1bc6d429` 集成多位指数输入修复、采样诊断、部分结果与极值绘制修复。集成记录含 PlaneFeature Debug/Release 各 112 项及 macOS 定向 App XCTest 21 项 | 集成轮次的 macOS Release 只构建。隔离窗口结果按原构建归属保留，当前主线端到端提交与绘图待复验 |
| 文件操作 | 当前源码接通 JSON 保存、打开、恢复。归档含曲线 ID、已提交公式、范围、显隐、选择与视口 | 当前主线的文件往返、取消、草稿处置及错误恢复缺少实窗证据。现有实现由 Feature View 直接驱动文件面板和读写，与设计的宿主持久化端口有差异 |
| 几何与双视图 | D05 已验证精确有理坐标的过点圆后端纵切 | Plane 产品入口还缺 A/B/C 与双视图协同。屏幕拖动引入近似坐标，退化与不确定性规则需按 D05 范围单独评审 |
| 集合与关系 | MathKeyboard/Formula 已有集合运算符与构造模板。MathSemantics 已有有限 `Condition`。CAS 有有限根、全体值、条件全体值、无值的专用求解结果 | 通用集合值、绑定作用域、集合运算、一般不等式求解、平面区域与隐式曲线需要独立契约。现有 Sampling 的单参数曲线请求没有这些任务形状 |

### 2.1 相关 Package 设计稿核对后的实现边界

本方案按 PlaneFeature 当前 `Package.swift` 的直接依赖，并结合 PlaneFeature 设计稿明确接线的 Geometry、SymbolicComputation、Persistence 与 ProductUI 复核。包设计稿是长期契约；下表“当前事实”只采用设计稿明确记录的实现/验证范围，不把候选 API、验收规格或结构可表示能力当作产品已实现。

| Package | 设计稿明确的现状 | 对 Plane 开发步骤的影响 |
| --- | --- | --- |
| PlaneFeature | 已有公式→FunctionDefinition→显式曲线 Sampling→Canvas presentation，以及 macOS 实时绘图 View、viewport 和正式工作区首片；完整几何工作区未完成 | 先修复正式工作区和草稿/保存行为，再按几何与集合各自的能力契约接入。候选交互不得冒充后端能力 |
| Geometry | 有精确有理自由点、过点圆、稳定引用、`regular / zero-radius / missing-reference` 状态、撤销/恢复和 GeometryPersistence reopen 的首片证据；近似坐标与通用 evaluator 未实现，API 仍 DRAFT | 点圆先复用已有后端与 D05，不重复实现。PlaneFeature 当前 manifest 未直接依赖 Geometry；阶段四须先补明确依赖/宿主 adapter 和 Document 事务接线。屏幕任意拖动须等近似坐标契约通过 |
| MathSemantics | 已实现受限 Expr、Symbol/扁平 scope、typed Condition、预算与遍历；Condition 不求真值。设计明确未提供集合/逻辑通用语言 | 不能把有限 Condition、关系比较或 Formula 集合模板称作“集合语义”。集合模型需先作独立语义/所有权决策，并逐消费者审查 |
| Formula / FormulaUI / MathKeyboard | Formula 有集合构造、幂集、逻辑/量词等结构模板；FormulaUI 与键盘可存储、编辑、排版这些模板。集合/逻辑运算尚未因此获得通用语义解释 | 输入阶段只交付结构化作者候选；无法解释的结构须保留并诊断，不生成假集合值或数值结果 |
| FunctionDefinitions | 当前实现只覆盖单实参数、标量 Expr 和可选 Condition；不拥有任意集合、关系或隐式函数 | 函数绘图与集合/关系对象分开建模；不将集合塞进函数定义，也不从函数参数自动推导集合域 |
| SymbolicComputation | 有受限求解与条件化结果；不等式、一般条件联立、集合推理和完备域分析不在支持范围 | CAS 返回的有限解/全集描述需通过有损失检查的显式桥接，不能视作 Plane 通用 Set backend。线性不等式半平面需另行实现/验证 |
| NumericalComputation | 受限表达式及 Condition 的数值观察，不是定义域证明或严格集合成员证明 | 近似值只能给单点/带证据观察；不能用 epsilon 判定集合相等、区域包含或精确边界 |
| Sampling | 当前有显式、参数、极坐标、分段曲线与 viewport-pixel 自适应采样；隐式等值线、区域填充和离散点集明确需要新的任务、覆盖与拓扑契约 | 不可用增加维数或把不等式塞进曲线请求来实现区域。隐式曲线/区域须独立定义预算、洞、边界、连接和 unknown 覆盖 |
| Canvas | 当前 Plane 首片接收分段曲线、坐标轴/网格及视口；前端只画宿主给出的几何，不裁定集合/区域含义 | 数轴、点集、半平面填充和隐式曲线需要明确的 scene/presentation 类型与命中策略；不得由 renderer 从采样点推数学拓扑 |
| Document / Persistence | Document 管身份、事务、固定读取与保存捕获，不拥有几何/集合语义；Persistence 领域 codec 能恢复已验证的 Geometry/符号身份切片，但正式完整保存管线和 schema 仍 DRAFT | 集合、关系、展示实例分别保存其权威内容与稳定身份；先实现领域 codec/admission 与宿主原子事务，再验收正式文件往返 |

特别说明：当前没有独立 Set Package，也没有 Geometry 区域/集合值契约。是否新增领域包、由何处拥有集合语义、Geometry 与集合/关系的交界、Document 分区和持久化格式均属待评审设计问题；本方案只安排决策与实现门槛，不预先替项目作出架构决定。

证据见 [P01 工作区集成报告](../../PLANE-P01-WORKSPACE-INTEGRATION-REPORT.md)、[历史 UI 整合记录](../../PLANE-HISTORICAL-UI-INTEGRATION-REPORT.md)、[11 月 22 日集成记录](../PluginSystem/Development.md)、[文件操作源码](Sources/PlaneFeatureApple/PlaneFormalWorkspaceView.swift)和[架构决策状态](../../03-Validation/Architecture-Decision-Status.md)。

本次已逐项核对 PlaneFeature 的直接实现契约及其交接消费者设计稿：`PlaneFeature`、`Geometry`、`MathSemantics`、`Formula`、`FormulaUI`、`MathKeyboard`、`FunctionDefinitions`、`SymbolicComputation`、`NumericalComputation`、`Sampling`、`Canvas`、`Document`、`Persistence`、`ProductUI`、`SpaceFeature`。PlaneFeature 设计还引用 `Notebook`、`NotebookUI`、`Export`、`Recognition`、`PluginSystem`、`AudioCreation`、`AudioFeature`、`Modeling`、`ModelingFeature`、`DataAnalysis`、`DataFeature` 的交接契约；这些只影响跨功能交接，不是本轮几何或集合首片的前置实现。各包的 `Design.md` 均是 DRAFT 长期契约，当前阶段只实现 Plane 所需的窄纵切，不把未实现候选 API 当作可直接调用的现成功能。

### 2.2 全部相关 Package `Design.md` 的实现边界审阅

本轮按 PlaneFeature 设计稿的允许依赖、当前 `Package.swift` / `package-map.json` 与跨功能交接表，逐份审阅了以下 26 个 Package 的 `Design.md`：

- Plane 直接/领域实现链：`PlaneFeature`、`Geometry`、`MathSemantics`、`Formula`、`FormulaUI`、`MathKeyboard`、`FunctionDefinitions`、`SymbolicComputation`、`NumericalComputation`、`Sampling`、`Canvas`、`Document`、`Persistence`、`ProductUI`、`SpaceFeature`。
- Plane 设计明确涉及的接收方/交接链：`Notebook`、`NotebookUI`、`Export`、`Recognition`、`PluginSystem`、`AudioCreation`、`AudioFeature`、`Modeling`、`ModelingFeature`、`DataAnalysis`、`DataFeature`。

审阅结论用于限定 Plane 的实现顺序；接收方设计只在需要做交接时成为验收前置，不因此把音频、建模、数据、笔记或插件实现并入本轮 Plane 范围。下表逐包区分数学权威、已有能力、Plane 要交付的接线以及不能据此声称的能力。设计稿中的候选 API 和 NOT_RUN 规格均不是当前可调用能力。

| Package / Design.md | 设计稿确定的权属与当前相关能力 | 对 Plane 的具体实现/验收含义 |
| --- | --- | --- |
| `PlaneFeature` | 前端用例组合与交互；已有受限公式→函数→采样→Canvas 曲线纵切；不拥有几何/CAS/采样算法或文档副本 | 几何实现须落在用例/适配层并调 Geometry、Document；集合输入只提交 typed 候选；不在 View 内增加数学分派或第二份 workspace 真相 |
| `Geometry` | 拥有几何定义、引用角色、派生值与退化；精确有理自由点、过点圆、稳定引用、regular/zero-radius/missing-reference、history/reopen 有首片证据；近似坐标、通用 evaluator、完整角色校验与 Plane 接线未完成 | 点圆复用 `GeometryContent<EntityID>`/GeometryPersistence；接 A/B/C、固定读取、双 display instance 和事务。精确几何首片之外的直线、交点、约束/吸附分别立契约。空间点/线/面不是二维区域实现 |
| `MathSemantics` | 拥有 Expr、Symbol 身份/扁平 scope、有限 Condition 和结构校验；无 lexical binder、通用集合/逻辑语言或 Condition 真值求解 | 集合决策须先定义 binder/作用域、元素空间、相等语义与版本迁移；不可把 `Condition`、`Expr` 关系节点当集合值或区域求值器 |
| `Formula` | 拥有可编辑的公式结构及解释/来源映射；集合构造、幂集、逻辑、量词是记法结构，未因此具备集合计算语义 | 新增集合解释前保持作者结构可保存、可编辑、可诊断；获批后给出 `expectedKind=set`、来源映射、拒绝/unsupported 路径及兼容迁移，不把 LaTeX/字符串当数据模型 |
| `FormulaUI` | 拥有结构编辑提议、布局、命中与作者会话，不拥有公式语义、history 或 Plane 状态；复杂模板 Package 级布局证据不等于产品输入验收 | Plane 集合输入消费 typed proposal；宿主确认/撤销。编辑与排版通过不能作为集合对象创建、求值或区域绘制证据 |
| `MathKeyboard` | 拥有 transient 键盘状态和 `MathKeyboardIntent`；集合/逻辑键发送 typed operator/template，不持有 Formula AST 或 history | 只复用现有意图路由；新增集合含义时不在键盘加字符串解析、自动 Symbol 声明或私有 AST |
| `FunctionDefinitions` | 拥有受限单实参数函数定义、表达式和可选条件；不拥有任意集合、关系或隐式函数 | 函数定义域不自动变 Plane 集合对象；函数曲线与 relation/region 分开建模。已有 FunctionDefinition 可作为 CAS/sampling source，但状态/条件需原样保留 |
| `SymbolicComputation` | 有界符号变换/求解；结果区分候选、条件、搜索范围、完整性与 unsupported；无一般不等式、集合推理或完备域分析 | 通过显式 solution-set adapter 桥接；逐候选保留条件/范围/complete-partial-unknown。有限根只在可无损表达时投影；不能用空候选数组冒充空集/无解 |
| `NumericalComputation` | 受限 Expr 与 Condition 的 Binary64 单点观察，带失败/预算状态；不是区间证明或严格成员判定 | 用于预览/数值观察时携带绑定与证据等级；集合相等、包含、边界开闭和区域覆盖必须走精确或另经批准的证明能力 |
| `Sampling` | 有显式/参数/极坐标/分段曲线请求与采样证据；隐式等值线、离散点集、二维区域任务与拓扑覆盖未实现 | 一维集合可在获批后自行定义数轴 scene 数据；二维 relation/region 必须新增任务类型、viewport/domain 分离、coverage、洞/断边、预算/取消/unknown 与数学 oracle，不伪装成曲线请求 |
| `Canvas` | 消费只读 typed presentation 并报告接纳/真实帧；不拥有采样拓扑、几何定义或数学成员关系 | 几何接线仅将上游状态投影为点/圆图元；集合数轴用端点开闭 glyph/孤立点/缺口/来源依据。区域由上游提供边界/填充拓扑，Canvas 不从散点补洞或裁定空域 |
| `Document` | 拥有 Entity 身份、固定读取、事务/history、结果资格和一致捕获；不解释几何或集合意义 | A/B/C 与展示实例按领域定义原子提交；获批集合对象需稳定 Entity、依赖摘要、预览/提交、undo/redo、失联/unknown 策略和旧对象兼容 |
| `Persistence` | 编排版本化保存格式、codec/admission、unknown preservation 与 committed capture；正式完整 schema/产品管线仍 DRAFT | 领域 package 提供 typed codec，宿主组合 Geometry/集合 codec 和 Document 捕获；验包级往返后再验正式 App 打开/保存、独立重开及旧归档兼容 |
| `ProductUI` | 通用控件输出意图并展示宿主回执；无业务对象、数学、文档或保存权属，平台交互仍待验证 | 工具栏/Inspector 只声明可执行操作并显示几何/集合领域状态；不能在控件中解释半径、空集、无解或区域语义 |
| `SpaceFeature` | 消费三维 Geometry 基础对象并拥有自身用例/映射；Space 三维候选不定义 Plane 2D 区域 | 仅供二维/三维边界参考；不把三维射线/平面/曲面记录复用为 Plane 2D 隐式关系与区域后端 |
| `Notebook` | 拥有块、内容顺序及引用/副本/快照语义 | 本轮不作集合/几何的语义 owner；仅在嵌入验收时验证稳定源引用或固定快照、删除源后的诊断与保存恢复 |
| `NotebookUI` | 消费 Notebook 块的只读呈现和宿主意图；不保存第二份函数/数学定义 | 可作为后续 presentation consumer；不得成为 Plane 场景或集合作者内容的真源，嵌入更新另作宿主验证 |
| `Export` | 拥有目标格式、固定捕获、损失报告和发布语义；Canvas 截帧仅为显示外观证据 | 几何/集合导出须从 committed typed source/capture 开始，分别报告无法保留的语义；截图不能替代可编辑文件或区域定义 |
| `Recognition` | 产出需用户/宿主确认的识别候选；不自动创建对象 | 若未来识别几何/集合记法，只输出候选和来源；须经 Formula/领域校验及 Document 事务后才成为作者内容 |
| `PluginSystem` | 管插件能力声明/安装与宿主注入，不授予领域语义或产品入口 | Plane 采样检查等扩展按宿主能力注入；插件不能绕过 Geometry/Set 校验、Document 事务或 Persistence admission |
| `AudioCreation` | 拥有从明确输入到音频作品的映射、采样与音色语义；不是几何源 | 几何轮廓交接前须由 Geometry 声明可用闭合边界/精度；圆退化、屏幕曲线或集合数轴不能直接当音频轮廓 |
| `AudioFeature` | 组织音频前端和播放/作品状态，接收带来源的结果 | 只在 Plane→Audio 被纳入时验 source reference/snapshot 和资格；不反向决定 Plane 几何/集合值 |
| `Modeling` | 拥有生成定义、网格拓扑、冲突/历史；不由 Geometry 或 Canvas 推导网格真相 | 点/线/面可作明确生成参数，但二维区域转网格需独立映射、拓扑和来源契约；Canvas path 不是网格 |
| `ModelingFeature` | 负责建模工具、交互和 Modeling host 接线 | 后续若展示几何/区域，需保留源 identity、映射和目标质量；Plane 不在本阶段实现建模转换 |
| `DataAnalysis` | 拥有数据/分析来源、版本与计算证据；不应把绘图抽稀当原始数据 | 若消费 Plane 结果，明确使用对象引用或固定样本快照及误差/来源；显示采样点不作为集合证明或数据真源 |
| `DataFeature` | 拥有数据工作区文档/运行资源协调及表格语义 | 不是集合或几何后端；仅在跨工作区交接范围纳入时验明细行/数值 provenance 与资源边界 |

几何与集合开发的直接纵切包是 `Geometry`、`MathSemantics`（仅获批语义扩展时）、`Formula`/`FormulaUI`/`MathKeyboard`、`Document`、`Persistence`、`Sampling`、`Canvas` 与 `PlaneFeature`。其余 11 个包是接收方或宿主边界；只有相应交接进入验收范围时才阻塞该交付。当前没有独立 Set Package，也没有 Geometry 区域/集合值契约，因此不得在决策门前创建通用 AST、公共 API 或产品菜单。

因此，方案将“二维几何”与“集合/关系/区域”列为不同开发线：点圆是可依据现有 Geometry 实现证据开始的窄纵切；通用集合与二维区域仍处于 `NEEDS_DECISION`，当前可交付的是决策文稿、语义样例与消费矩阵，不能声称已有确定实现归属。第 5 步中的有限精确集合、数轴场景、线性 Relation/Region 与解析/采样策略均为候选方案，须先通过对应设计评审/ADR 门槛再实现。

### 2.3 与当前工作树进度对齐（2026-11-24）

本方案工作副本为 `nightcreek/plane-macos-baseline`，起点为本地 `main@3797e27d066ef0abc219182b2ca1fe6b587fed8b`。阶段二提交于 `92335b7e26ac38770ae6d1cf3c216eec9cd7f231`；阶段三已将键盘宽度、实体键路由和对应回归用例组成的首个交互切片提交于 `acd59761f55185dd5bf2d2d7349b8ba8ae99ca2e`。用户已验收当前 Xcode 打开的版本，并确认窗口与滚轮/触控板操作正确可用；该人工验收未提供可绑定的构建身份。阶段三代码仍隔离于主线。

| 步骤 | 当前进度 | 证据和剩余门槛 |
| --- | --- | --- |
| 一：正式 macOS 基线 | 已完成并于 2026-11-24 复核 | 当前本地 `main@3797e27` 的正式 Release 实窗 SHA `c7787f73…a29f700` 已复验：首页→Plane、默认 `x²`、编辑草稿 `x`/取消恢复、新增及切换两条曲线、返回首页再进入恢复默认会话。无新函数故障；文件往返、几何和触控板属于后续阶段。完整身份与问题清单见[基线报告](../../03-Validation/Plane-macOS-Baseline-2026-11-23.md) |
| 二：函数工作区核心操作 | 用户人工验收通过 | 用户于 2026-11-24 表示按阶段二验收清单测试无问题并授权进入下一阶段。此前包级测试、Release build、保存 JSON 与草稿离场实窗证据见开发记录；用户手测所用二进制 SHA/设备细节未提供，按用户验收报告记录，不推定具体构建身份 |
| 三：P02 键盘/预览/窗口适配 | 用户验收通过（2026-11-24） | 用户确认当前 Xcode 打开的版本“验收完成，都正确且成功/可用”。按用户验收记录阶段三通过；本次对话未提供可与该验收绑定的 Git SHA、Target/Scheme 配置记录或设备截图，因此不补写具体二进制身份。阶段三分支改动仍留在本隔离分支，尚未集成到 `main` |
| 四：点圆与双视图 | 实施中：正式 Plane 支持多组 A/B/C 在同一 Geometry、两 Canvas 和归档会话中创建；按 EntityID 选择构造后可单独编辑/撤销；独立点对象清单支持按身份选择、直接改坐标和非级联删除；可分别删除圆并保留点，或删除圆及仅被该圆引用的点；共享点不随构造组删除。精确/近似坐标及每坐标 unknown/绝对误差上界、Geometry unknown 分类与估计圆预览均保留；失联点的角色字段和更新控件禁用。任意 Canvas 点点击选择/拖动已完成映射与全包测试，并在隔离 Release 实窗验证两视图选择、近似点拖动同步、Undo/Redo 以及空白处 view-local 平移。保存现在在用户确认目标路径后才捕获已提交工作区快照，避免面板等待期间写出较早状态。 | 多构造、圆/构造删除与点对象编辑/删除用例通过 archive/history/reopen 测试；PlaneFeature 全量测试及正式 Release 构建通过。圆删除行为与撤销已在 Release SHA `b54bf069…7401bd24` 实窗验证；最终文案版 Release SHA `05f91a4a…5872c154` 实窗确认菜单显示“删除所选圆（保留点）”。点对象切片提交 `fa57b53f29907ca473749a4ff2c9199df8a15b3b`、失联角色编辑防护提交 `e872ad48cdb828537c9a05fa77a41ab4fea0fb43`，最终点编辑 Release SHA `4fa53453…cf5181a` 实窗验证两视图同步、删点失联与撤销恢复。构造组删除提交 `c17c22ff4921cc0c26dc624b73474acc88014d23`；Release SHA `d635830e…1982e3c` 实窗验证删除圆及未被其他圆引用的 A/B 点后清单为空、Undo 恢复。Canvas 点选择/拖动提交 `07efee14`，Release SHA `bb324480…0825acf` 实窗验证点击选择、双视图近似拖动同步、撤销/重做和空白处 view-local 平移。此前一次多构造独立进程 Open 尝试未能观察恢复；本轮以保存快照修复后的 Release SHA `8f0949a8…149636fa` 另建唯一 Bundle ID 隔离副本，产品 UI 保存含两圆、四点、双视图分区的文件，退出后启动全新进程经产品 Open 打开；构造 Picker 恢复两项，分别核对到 A/B `(1,1)/(4,5)` 与 `(0,0)/(3,4)`，两视图均显示两个圆和点，原显函数条目仍在。独立进程产品文件往返现已验证。当前取消标记生命周期已改为跨 GestureState 复位保留至结束回调消费，并有 3 项状态单测；活动指针中断取消尚无实窗验收。近似误差传播和圆分类提升未实现，分类仍为 unknown。用户于 2026-11-24 再次确认当前 Xcode 打开的版本验收完成，全部正确、成功且可用；该人工验收未提供 SHA/配置，不绑定到隔离 Release |
| 五：集合/关系/区域 | 决策未通过，产品实现未开始 | 无独立 Set Package 或通用集合/区域契约；有限集合/区间只能作为候选。不得将 Formula/Keyboard 模板、有限 Condition、CAS 特定解结果记作集合产品能力 |
| 六：计算与作品交付 | 未开始 | 函数完整回归、Export/Notebook 交接和最终跨层产品验收未完成 |

阶段二的具体证据与限制以 [Plane macOS 基线及阶段二验证记录](../../03-Validation/Plane-macOS-Baseline-2026-11-23.md)及[开发历史](Development.md)为准。阶段四/五依赖并行基础包设计稿所记的局部 package 证据；那些证据不能替代 PlaneFeature 接线、正式 App 验收或主线集成。

阶段四进度补充（2026-11-24）：现已在每个 Geometry Canvas view 独立移除/恢复圆 C 的 display instance；Geometry Entity、另一个 view 和 view-local history/archive 状态均有包级与正式 Release 实窗证据。当前 Release SHA `599b2a6e…aceacf` 已验证移除视图 1 显示、视图 2 保留圆、重新显示以及 undo/redo。CUA 无法在指针仍按下时发送 Escape，故活动手势取消回滚仍未验收；阶段四整体保持实施中。用户确认当前 Xcode 打开的版本已验收完成且可用，此人工验收按用户报告记录，不与该隔离构建 SHA 混同。

### 设计稿参照与职责

| 包设计 | 本方案采用的边界 |
| --- | --- |
| [PlaneFeature](Design.md)、[ProductUI](../ProductUI/Design.md) | Plane 编排工具、选择、编辑回执及目标。通用控件发意图并显示结果，派生半径等属性保持只读，具体修改由几何用例解释 |
| [MathSemantics](../MathSemantics/Design.md)、[Formula](../Formula/Design.md)、[FormulaUI](../FormulaUI/Design.md)、[MathKeyboard](../MathKeyboard/Design.md) | 结构化按键、记法、布局及解释各有边界。将表达式、条件与待设计的集合语义分型。新增语义需覆盖作用域、来源映射、验证、编解码与消费者的支持矩阵 |
| [Geometry](../Geometry/Design.md)、[Document](../Document/Design.md)、[Persistence](../Persistence/Design.md) | 几何定义、引用角色和派生状态归 Geometry。Document 持久身份、固定读取、预览与历史协调。宿主组合 GeometryPersistence、文档准入及文件发布回执 |
| [FunctionDefinitions](../FunctionDefinitions/Design.md)、[SymbolicComputation](../SymbolicComputation/Design.md)、[NumericalComputation](../NumericalComputation/Design.md) | 函数定义保存参数及域限制。CAS 负责其已声明的符号任务并保留条件与解完整性。数值条件是带证据的观测，unknown、未定义及不支持分别传递 |
| [Sampling](../Sampling/Design.md)、[Canvas](../Canvas/Design.md) | 采样返回范围、分段、连接证据和终止状态，Plane 按目标接纳。Canvas 消费给定拓扑和只读场景，回报帧及命中。区域填充、隐式曲线、离散点集分别确定展示与质量契约 |
| [Export](../Export/Design.md)、[Notebook](../Notebook/Design.md)、[NotebookUI](../NotebookUI/Design.md)、[Recognition](../Recognition/Design.md)、[PluginSystem](../PluginSystem/Design.md) | 导出固定捕获并声明损失。Notebook 接收宿主提供的源引用或快照，NotebookUI 消费只读展示与意图端口。识别候选经确认才回到输入。采样检查通过 App 注入能力并核对来源 |
| [SpaceFeature](../SpaceFeature/Design.md)、[AudioCreation](../AudioCreation/Design.md)、[AudioFeature](../AudioFeature/Design.md)、[Modeling](../Modeling/Design.md)、[ModelingFeature](../ModelingFeature/Design.md)、[DataAnalysis](../DataAnalysis/Design.md)、[DataFeature](../DataFeature/Design.md) | 共享输入与计算包须关注实际消费者。跨工作区交接保留稳定身份、关系模式与必要证据。接收方拥有升维、合成、建模或列语义。Data 与 Plane 的运行资源由 App 宿主协调 |

## 3. 实施步骤

### 步骤一：建立正式 macOS 复现基线

1. 重查本地 `main`、工作树、索引和差异，从当时的 `main` 创建或选择干净的隔离工作树。记录精确 SHA、App 路径和构建身份，确认实际窗口属于该构建。
2. 使用正式 App 的 `eMathica` Target / Scheme，在 macOS arm64 启动 Release 实窗。验证首页进入、默认曲线、添加与切换条目、退出后再进入。需要诊断时以相同源码的 Debug 构建补充日志。
3. 按第四节逐项操作。故障记录写明输入、实际结果、预期行为、是否稳定复现和最早出错的环节。输入与提交、采样候选、Canvas 可见性分别取证。

**交付条件**：完成基线记录和可复现问题清单。Runner 或设备操作受阻时记录具体步骤，保留可以由人工实窗走通的检查。

### 步骤二：修复函数工作区的核心操作

1. **公式与曲线**。从 FormulaUI 意图、草稿宿主和 FunctionDefinition 接纳开始定位。核对草稿预览、单次提交、取消、等待采样和快速切换。观察当前草稿与已提交曲线是否具有匹配的来源和版本。
2. **文件与关闭**。优先复现保存面板取消、有效与无效草稿下的保存、打开坏文件、打开替换现有工作区及恢复。当前保存入口在出现面板前尝试提交草稿。先依据设计稿的已提交快照和宿主回执规则确定保存、打开、返回首页三种操作的草稿处置，再修改对应路径。评估将文件操作与回执移到 App 宿主的最小改动。已有 JSON 文件的可读性、格式迁移与错误行为需要明确记录。
3. **绘图故障按复现进入 Sampling 或 Canvas**。若新定义未接纳，先修输入或提交。若采样有合格分段但不可见，查投影、裁剪和帧接纳。若问题出在采样，使用相同视口和预算比较曲线误差、分段、求值次数与终止状态。
4. **评估现有采样改动**。对照 `plane-workspace-iteration` 与主线 `1bc6d429` 逐项查重。当前 `plane-sampling-witness` 的非对称探针仍是未提交、未验证候选。只有主线复现混叠且对照结果支持时，才定向取用。对比 `sin(8πx)`、普通光滑曲线和断点曲线，检查额外求值、取消、预算耗尽以及实窗帧表现。

**交付条件**：现有核心操作的已复现故障逐项关闭。每项修复有对应的复现与回归记录，相关包和正式 App 主流程通过复验。无法提交的候选保留可编辑输入，文件操作失败时能确认原工作区及其草稿状态。

### 步骤三：完成 P02 键盘、公式预览与窗口适配

1. 核对公式预览、虚拟键盘、表达式列表和画布间的焦点流转。确认实体键与虚拟键作用于当前条目和分量，核对键盘折叠、Enter、Esc、条目切换和左右手布局。
2. 使用正常窗口、最窄支持窗口和连续缩放过程，检查顶部工具栏、表达式区、检查器及底部输入区的遮挡、裁切和点击区域。沿用 MathKeyboard 与 FormulaUI 的共享输入。若涉及通用玻璃控件，先确认实际消费者与归属。
3. 用实体鼠标和触控板验证拖动、滚轮、双指平移与捏合。记录网格和曲线是否同步、旧图是否闪动、松手后是否收敛到最新视口。若出现迟滞，再测量事件、重投影和重采样链路。

**交付条件**：正式 Release 实窗可走通第四节的键盘、窄窗及设备用例，结果能追溯到具体构建。尚缺设备证据的用例单独列出。

### 步骤四：实现二维几何工具与双视图

1. **先完成真实接线盘点**。检查 Geometry、GeometryPersistence、Document、Canvas 的当前公开 target/API 及主线 consumer。Geometry 设计记载的精确有理点/圆、D05 与 reopen 是后端首片；当前 PlaneFeature `Package.swift` 尚无 Geometry 依赖，故先添加显式依赖和宿主 adapter，不得报告为已经接入 Plane。
2. **点与圆的领域纵切**。复用 Geometry 已实现的 `GeometryContent<EntityID>`、稳定引用、固定快照解析和 D05 分类；不得在 PlaneFeature 重写圆定义/退化算法。具体接线顺序为：Plane 显式依赖 Geometry 与 GeometryPersistence → 从 Document 同一读取解析点角色/空间 → 建立自由点与 `center/through` 圆候选 → A/B/C 及两个 display instance 在一个候选中原子校验/提交 → 读取 Geometry 派生状态并由 Plane 选择展示目标。先覆盖精确有理点 `(0,0)`、`(3,4)` 的半径 5、`(1,1)` 的 `sqrt(2)`、A/B 重合的零半径退化、删 B 后 `missingReference`、撤销恢复同一身份。半径只读；移动 B、更换构造是独立用例。
3. **Canvas 显示及双视图**。为 Geometry 点与圆建立 Plane→Canvas typed adapter；来源 Entity、display instance、view session、geometry result basis 分开保存。Canvas 只接收宿主选择的只读场景，不计算圆、不由折线确定退化或拓扑。先使两个视图显示同一 C、相机/样式独立；再验证 V1 缩放不使 V2 和纯数学结果失效、删除单个 display instance 不删除 C、过期帧不能作为当前修改依据。分别追踪 `acceptedForPresentation` 与真实 `framePresented`。
4. **屏幕拖动前置契约及近似坐标**。首个接口原型已落地：有限 Binary64 代表值、精确/近似定义区分、输入来源、坐标解释、误差已知/未知、持久化局部槽、槽到临时 Symbol binding、Geometry 注入式 scalar capability、仅预览结果及 GeometryPersistence v3（读取 v1/v2）。近似圆保留 `classificationUnknown`；代表值相等不证明重合；非有限值/误差拒绝；局部槽重复拒绝；Plane 数值作者入口可以显式选精确或近似。Geometry 31+22 与 PlaneFeature 58 测试通过，含归档、撤销重做。屏幕像素到数学坐标的映射、pointer capture/cancel、按命中 Entity 写回、触摸拖动实窗及跨进程产品文件重开尚未完成；应复用此契约，不得把屏幕像素写成精确有理值。几何数值预览的区间误差传播尚未实现，所以估计界标为未知。
5. **事务、撤销和文件往返**。Document 拥有 Entity 身份、固定读取、作者事务和 history；GeometryPersistence 提供领域 codec/admission，Persistence 不解释圆或点。先验证创建/拖动/删除在一次文档提交内原子发布；删除 B 后 C 原键保留并诊断，同名新点不重绑，undo 恢复相同 EntityID 后重新解析。之后由 App 宿主捕获 committed snapshot → Geometry codec/admission → archive 发布回执 → Document acknowledge；保存期间不包含未提交预览。独立进程重开需核对 A/B/C 身份、引用、视图配置与旧函数文件兼容，不能以 Swift Codable 测试代替产品文件往返。
6. **后续几何能力单独立项**。过两点直线、线段、交点、距离/角度、吸附、约束求解均不是点圆首片。每项先新增 Geometry 设计契约和真实 consumer：定义权威、Entity 引用角色/空间、退化与未知状态、精度/预算、依赖摘要、撤销/保存/恢复与显示适用性。平行/重合时的交集、点圆交点等不能由 Canvas 命中补算。三维 `SpatialSpace`、射线求交实验属于 SpaceFeature 参考，不代表 Plane 2D 算法可直接复用。

**交付条件**：点圆首片覆盖 Plane L01–L08、L19–L24 与 Geometry G03–G15 的适用断言。实窗验证同一 C 在两视图中的状态、取消与撤销、失联和恢复。保存验收覆盖 L11、L12、L31 与重开后的引用身份。

### 步骤五：先建立集合、关系与区域的领域契约，再实现最小纵切

1. **架构/语义决策门**。当前 MathSemantics 只拥有 Expr、Symbol 和有限 Condition；Condition 不是集合、没有真值求解。Formula 与 MathKeyboard 的 set-builder、power-set、关系/量词只提供可编辑记法结构，不能降低为通用集合模型。Geometry 拥有点/线/圆等几何定义，但当前设计没有区域集合；SymbolicComputation 不支持一般不等式/集合推理；Sampling 明确未实现隐式等值线、区域填充与离散点集。先决定有限集合、区间、点集、解集、二维区域和关系对象各自的语义所有者及关系；给出至少一个实际消费者、兼容迁移策略，并评审是否需要新领域 Package / ADR。此门未通过前不增加通用集合 AST、公共 API 或产品菜单。
2. **先定义集合语义的最小闭包**。决策文稿必须分别确定：集合值/关系/集合构造记法的所有者；有限精确数、实数区间、二维点集/区域的元素空间；集合引用与 Symbol 声明身份的关系；集合相等采用规范结构比较还是需要独立证明能力；空集与无解、全集与搜索域、条件未知与空集合如何区分。`MathSemantics.Condition` 只表达有限比较、合取、`isDefined`，不拥有集合值或真值求解；Formula/MathKeyboard 的 set-builder、power-set、量词模板只是作者结构；CAS 的解集是带搜索域/条件/完整性的专用结果。通过语义所有权与消费者审查后再决定扩展现有 Package 还是新增 Set Package，不先建通用 AST。
3. **可先实现的一维精确集合 slice（ADR 通过后）**。建议原型只覆盖 `ExactNumber` 的有限集合、空集、闭/开有限区间与单点区间；操作限定成员判断、并、交、差。原型需明确构造规范：精确有理数约分后去重；区间按有序端点表示开闭；退化区间只有两端闭合时才是单点，其他退化区间为空；区间合并仅在并集确实连续且端点被覆盖时发生，保留洞；运算采用精确端点比较，拒绝或保留为 unsupported 的近似输入不得由 epsilon 归一化。资源预算限制元素/区间个数、端点表达式和运算规模。以上是待 ADR 审议的候选，不是既定语义。
4. **CAS 解集与 Formula 作者输入适配**。建立专门 solution-set adapter，保留 CAS 的候选逐项状态、必要 Condition、搜索范围、解族完整性及 unresolved/unsupported/unknown 状态。只有可无损表达的 exact finite solution 或明确全集/空集，才可投影到首期集合值；条件解、参数解或部分解不能丢限制后塞进有限集合。Formula 层明确 `expectedKind = set` 的解释扩展提案及来源映射；未实现前，set-builder 与 power-set 只允许保存、编辑、排版，不生成可计算集合对象。MathKeyboard 只发送 typed template intent，确认/撤销仍由 host/Document 管理。
5. **数轴 scene 与领域持久化**。Canvas 新增只读 typed presentation：区间线段、端点开闭 glyph、孤立点、空集状态、明确缺口及对应来源 basis；未知/未计算区间要单独诊断，不能显示成“空集”。命中返回来源和帧依据，不作成员证明。集合定义由领域 codec 版本化编码；Document 对集合 Entity 分配稳定身份并管理 undo/redo；Persistence 只编排 codec/admission、unknown preservation 与 committed capture 发布。验收包括精确成员、并交差、开闭端点、洞、空集 vs unknown、独立进程重开及旧档案保留。
6. **二维关系与区域另设阶段**。线性等式轨迹、严格/非严格半平面、有限合取交集必须先建 typed Relation/Region 契约，声明两个不同的 Symbol identity 如何绑定到同一二维数学空间，关系的可定义域与边界包含规则、有限 viewport clip 只影响显示、空域/未知/未计算的不同状态。CAS 当前没有一般不等式求解，Sampling 当前只有一元/参数/极坐标/分段曲线任务；区域工作不能复用曲线 facade 冒充。先比较解析直线/半平面裁剪与有限网格/等值线策略，设计预算、取消、覆盖质量、断边、奇异点、拓扑与不确定性；Canvas 再按上游提供的区域边界/填充拓扑显示与命中。没有这些契约与独立数学 oracle 前，不进入通用隐式关系或区域产品菜单。
7. **接入与产品验收**。在正式工作区安排独立工具组与对象列表；同窗创建函数、几何对象、集合、等式关系和区域对象。逐项验证身份、引用、选择、撤销/重做、视口变化、文件往返和导出。圆周与圆盘、等式轨迹与不等式区域必须分别使用不同语义与展示合同。

**交付条件**：先有经过评审的领域契约及消费矩阵，再有精确运算/成员关系、Formula 输入与数轴展示的包级及文件往返证据。关系/区域首片需单独证明边界开闭、视口裁剪、空域与未知的区别；一般隐式关系必须完成预算、取消、奇异边界、覆盖和拓扑验收。仅有 Formula 模板、一个解析样例或可见填色不满足交付条件。

### 步骤六：补齐计算能力与作品交付

1. 在现有显式、参数、极坐标曲线之上对齐函数范围与 Condition。分段作者体验使用 Formula 的 Cases 记法，先签定分支选择、重叠/空缺与端点政策，再接已存在的分段 Sampling 请求。符号求导或方程求解按 CAS 能力矩阵接成带条件候选，用户确认后才形成作者事务。
2. 以 Document 的已提交捕获向宿主交付保存与导出。先验一种静态制品的实际范围、可见曲线及损失回执。向 Notebook 提供稳定源引用或固定快照，独立验证同文档引用的刷新与源删除。其他跨功能交接按实际接收方能力逐项验收。
3. 记录函数、几何、集合、关系各自的实现与窗口证据，按本方案最后一节办理集成。

## 4. macOS 验收清单

| 用例 | 观察结果 |
| --- | --- |
| 默认 `x²`，编辑为 `x` 后取消，再编辑并确认 | 草稿与原图有清楚区别。取消恢复原公式与曲线，确认后列表与画布指向同一最新定义 |
| 分别使用实体键与数学键盘输入 `x^20`、`x^x` | 多位指数成为同一数值，确认后画布更新。自幂保留可绘的正实数分支，局部不支持可诊断 |
| `1/x`、已复现混叠用例与普通光滑曲线 | 已观测的断点不被桥接。混叠修复有同条件对照，采样预算、分段与状态可核对 |
| 切换显式、参数、极坐标条目并改变参数范围 | 分量、颜色、范围与曲线对应。无效草稿提示可继续操作，迟到结果不覆盖当前条目或视口 |
| A/B/C 两视图、`sqrt(2)` 半径、已证明重合、删 B 后同名新增及撤销 | 同一 C 身份贯穿状态变化，两视图共享数学状态。保留精确根式、明确退化、失联与恢复 |
| `[0,2] ∖ {1}`、`(0,1] ∩ [1,2)`、空集与未支持输入 | 数轴保留洞与端点，交集显示单点 1，空集与无法解释的输入反馈不同 |
| `x + y = 1`、`x + y < 1` 与 `x + y ≤ 1` | 等式显示轨迹，半平面明确边界是否包含，缩放和裁剪保持数学含义 |
| 保存成功与取消、打开与恢复、无效文件、退出后重开 | 归档往返可核对，取消和失败符合约定的草稿处置，原有文件及工作区状态可确认 |
| 正常和最窄窗口、键盘展开与折叠、焦点切换 | 主要操作可访问。输入与确认发往当前条目，材质和高亮在支持的系统外观下可辨认 |
| 拖动、滚轮、双指平移、捏合、快速退出与再入 | 视口与当前画面一致。操作结束后收敛到最新状态，旧会话结果不会进入新会话 |

验收记录至少包含 Git SHA、Worktree、分支、Target、Scheme、配置、macOS 版本与架构、实际 App 路径、是否使用真实窗口、输入设备及结果。包测试、App 构建、定向自动化和实窗分别记载。视觉验收以当前运行窗口为准。

## 5. 分支集成与进度记录

- 当前方案工作树的 HEAD 同为 `3797e27d`，且已有未暂存探针代码及未跟踪开发记录。实施时让基线和修复差异可以独立审查。核对旧 Plane UI 分支和 Plane/Sampling 工作树中的独有改动，再决定定向移植范围。
- 每步交付写明涉及模块、实现 SHA、验收记录、剩余问题和工作树状态。Plane 目前缺少正式 `Status.md` 与 `Development.md`，后续按仓库实际采用的文档格式同步模块现状与开发证据。架构语义继续由 `Design.md` 和架构决策表维护。
- 集成前重查 `main` 是否前移，核对共享组件消费者及真实冲突，执行相关模块与 App 回归。获授权后按差异选择快进、合并或定向移植，记录主线 SHA 及工作树是否可归档。
