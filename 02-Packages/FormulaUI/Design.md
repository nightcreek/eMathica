# FormulaUI 详细设计

状态：**DRAFT。非视觉 authoring、fixed/real metrics、macOS CoreText/CoreGraphics offscreen renderer、Formula canonical consumer alignment、二维模板布局，以及 XITS Math 的 OpenType MATH vertical/horizontal variants/assembly 已通过本机 Package 级验证。布局覆盖 Matrix/Cases、组合上下标、根式模板、对数底、二项式、分段函数、上下限、积分、求和/乘积、导数和极限。产品 View 内复杂模板输入、其他 MATH 字体、设备交互、platform IME、accessibility、bidi、跨平台和最终公共 API 仍未验证或冻结。**

## 1. 所有权与物理包边界

FormulaUI 是独立公式前端包，拥有公式排版、字体度量、绘制、屏幕命中、可访问性呈现和平台输入适配。它只依赖 Formula 的公开产品，不依赖 Document、Canvas、Recognition、数学计算或产品 Feature。

Formula 后端提供记法结构、纯编辑与语义解释；FormulaUI 不复制语法树、不解释数学含义、不执行 CAS、不创建数学对象身份。前端可调用 Formula.inspect 等只读能力，但作者内容修改必须经宿主接受的结构编辑意图，不能私藏独立可写公式真相。

样式由宿主提供值配置，不为统一主题引入 ProductUI 反向依赖。前端完成候选排版不等于文档提交或数学求值成功。

## 2. 内部组织

| 模块/候选 target | 职责 | 依赖 |
|---|---|---|
| FormulaLayout | 从只读记法和度量生成布局计划、结构位置映射 | Formula 的公开只读记法/位置契约 |
| FormulaPresentation | 绘制描述、选区覆盖、可访问性结构 | Layout |
| FormulaInput | 将平台无关输入意图转换为结构操作提议，管理组合输入 | Formula 的公开位置/编辑契约、Layout |
| 平台适配 targets | 字体/字形资源、窗口输入、实际绘制与辅助技术接入 | 上述前端模块及对应平台 SDK |

不强制立刻建立四个 targets；必须保证只读排版消费者无需初始化输入会话或链接所有平台实现。不存在后端算法 target 导入本包的反向路径。

## 3. 五类公开入口

| 操作 | 输入 | 输出 | 失败及消费责任 |
|---|---|---|---|
| `layout` | Formula 值与依据、宽度/方向/字号等布局约束、固定字体度量提供者 | 不可变 LayoutPlan、尺寸/基线、结构到布局映射及诊断 | 不支持节点明确占位或拒绝，不能删除内容后报完整成功 |
| `present` | 计划、样式/选区、宿主目标依据、平台显示上下文 | 接收回执及实际呈现回执 | 区分计划准备好与帧已经显示，旧回调不得覆盖新会话 |
| `hitTest` / `navigate` | 当前计划依据、点/区域或视觉导航动作 | 带 Formula basis 的结构位置/选区候选 | 计划过期拒绝；像素位置不能直接进入 Formula.applyEdit |
| `openInput` / `handleInput` / `closeInput` | 宿主确认的公式和选区、平台输入事件、本次会话 | 组合预览、结构编辑提议、提交/取消/历史动作意图 | 前端不写文档；必须等待宿主接受或拒绝回执 |
| `accessibilityRepresentation` | 当前计划、记法、语言/宿主补充描述 | 阅读顺序、角色、位置及结构动作 | 不从外观猜定理、函数身份或计算结果；宿主语义说明需有依据 |

接口数量指能力组，不把不同操作塞进万能 event Any 字典。平台具体类型仅出现在平台产品，基础布局计划不包含活动窗口句柄。

## 4. 布局计划的依据与寿命

计划依赖精确 Formula 值、所有影响几何的字体/度量版本、字号、可用宽度、方向与排版政策。字体替换、缩放策略或宽度变化都可能使命中计划失效；只改不影响几何的颜色可以复用几何，但仍更新显示配置依据。

计划包含字形/图元的只读定位、基线、边界、可合法落点的结构位置和来源映射。一个结构节点可产生多个显示片段，多个字符也可形成一个字形，不承诺字符索引与字形索引一一对应。

字体度量提供者在请求内固定；不允许后台加载字体后原地改变已发布计划。缺字或不支持字体需报告采用的回退及度量，或拒绝；不能只替换字形却沿用旧命中框。字形资源具有明确持有寿命，关闭会话不破坏仍被合法只读标签持有的计划。

未知节点可在允许策略下显示占位，其结构身份和原载荷仍保留。占位显示成功只说明前端可呈现诊断，不表示能解释或编辑该节点内部。

## 5. 输入法与宿主确认协议

首期采用受控编辑：宿主持有已接受候选，FormulaUI 持有该候选的只读镜像、选区及尚未提交的组合覆盖状态。

1. 输入会话开始时固定公式依据和选区。平台事件被解释为结构操作提议，附本次会话、顺序和原值依据。
2. 宿主调用 Formula.applyEdit 校验，必要时通过 Document 会话发布预览，再把接受后的公式/选区映射或拒绝回执交还 FormulaUI。
3. 首期同会话只允许一个在途结构编辑提议。后续键入可排队，但发送前必须基于新确认内容重新定位；不能将多个提议都标在旧依据上。
4. 拒绝时保留宿主最后确认内容并呈现诊断；不得显示已提交成功。过期排队事件不能自动套用到另一个文档对象。

数字与小数点属于同一个数字输入 run。键入 `0.25` 时，FormulaUI 应在确认边界生成单个 `.number("0.25")`，不能把小数点当作普通符号拆成相邻 Formula 节点。宿主可能在每个虚拟键数字后分别请求显式提交；若前一个数字提议已被接纳且公式依据和 caret 未变化，FormulaUI 应延续同一词素，而非在 Formula 中留下相邻数字节点。用户移动 caret 或从一般编辑边界输入时，不应仅因附近已有数字而自动合并。FormulaUI 保留原始数字词素，不在输入层判定词素是否合法；数值解释由 Formula 的语义边界负责。

输入法 composition 只更新本地组合覆盖，不反复创建最终符号。确认组合时形成一次带替换范围的结构提议；取消组合恢复宿主确认的选区与内容。平台自动重复回调必须按组合事务归属去重，避免插入两次。

组合期间外部 Formula 发生变化，首期保守取消组合并报告 compositionInterrupted，采用新宿主状态；不做未经定义的跨版本重定位。失焦不自动等于提交，宿主指定确认或取消政策；关闭也必须完成显式结束流程。

undo/redo 输出宿主动作意图：组合未确认时仅取消/恢复组合状态；对已接受编辑由宿主局部历史或文档历史决定。FormulaUI 不再维护一份互相竞争的完整作者撤销栈。

## 6. 光标、选区与语义边界

逻辑移动基于 Formula 的结构规则；视觉上下移动、点击位置由布局映射提出候选。分数上下槽、嵌套根式和脚标的方向导航须有显式规则，不能拿字符串偏移冒充结构位置。

选区随宿主的编辑映射更新；映射失败必须重新选择合法位置或报告失效。显示文本与书写符号存在双向文字/组合字符时，平台文本范围与结构范围经适配器转换，禁止拆开一个结构原子或错误截断组合字符。

前端不自行决定 f(x) 是函数调用或乘法，不建立自由符号声明，不把某种排版认定为数学语义。语义歧义显示宿主诊断，并输出用户选择意图给用例。

## 7. 异步显示、资源与平台

源更新、布局完成和显示完成是不同事件。旧布局可以明确作为过期画面保留，但不能用于新公式的命中或编辑。每个结果绑定本次会话和来源依据；同一视图重新打开后旧任务不再有效。

只读展示模式不开输入会话、不截获键盘；编辑模式仍只生成意图。按需加载输入和平台组件，后台导出标签无需创建可交互窗口。

六平台目标分别验证字体可用性、文本输入、组合事件、触摸/指针、可访问性和绘制支持。共享布局契约不保证跨平台像素一致。缺平台后端时可返回不支持，不能将“纯数据测试通过”当真实系统可用。

**macOS 交互呈现复用：** `FormulaUIApple.FormulaAuthoringSurface` 是由宿主组合的 AppKit/SwiftUI 交互表面，接收固定的 `CoreTextFormulaLayout`、对应 `FormulaBasis`、caret/selection 几何和宿主样式，将绘制交给 `CoreGraphicsFormulaRenderer`，并把指针位置与常见键盘动作通过回调交给宿主。Basis 不匹配时该表面不绘制、不接受输入。它不持有可写 Formula、解释语义、维护历史或提交编辑；宿主仍须以 FormulaUI 的结构位置和提议处理回调。该表面可与 `MathKeyboardApple.MathKeyboardView` 并列组合，但 FormulaUIApple 不依赖 MathKeyboard，避免反向/循环依赖。macOS 键盘事件映射属于 Apple adapter；其他平台仍需各自实现与验证。

## 8. 后续领域的消费边界

| 消费者 | 可使用的输出 | 不由 FormulaUI 决定 |
|---|---|---|
| Notebook | 只读公式展示或受控编辑会话 | 内容块、源引用、保存与撤销分组 |
| Plane/Space 或 Canvas 宿主 | 带尺寸/基线及来源的公式标签显示产物 | 数学位置、相机和标签所属对象；Canvas 不直接依赖 FormulaUI |
| 音频前端 | 波形表达式与参数的输入展示 | 频率单位、音色定义、实时播放、合成与声音保存 |
| 建模前端 | 参数化表达式编辑面板 | 约束、模型重建及网格修改 |
| 数据分析前端 | 分析表达式与结果公式展示 | 列绑定、统计含义和实验流程 |
| Recognition 确认前端 | 候选公式预览、诊断位置及更正意图 | 模型置信解释、确认提交和多页顺序 |
| Export 宿主 | 固定输入下的只读布局或显示产物 | DOCX/矢量等格式编码、可编辑保证和原语义保留 |

跨 Canvas 的实际适配在同时了解两包的宿主完成，可采用独立标签组件或已支持的只读显示资源。输出载体的矢量/位图/平台组件取舍待消费实验，不为方便让 Formula 后端或 Canvas 反向导入本包。

## 9. 接线示例

```text
source = host.acceptedFormulaAndSelection()
plan = formulaUI.layout(source.formula, fixedMetrics, constraints)
formulaUI.present(plan, source.selection, hostPresentationBasis)
proposal = input.handleInput(platformEvent, plan.basis)
if proposal.isCompositionPreview: displayLocalOverlayOnly()
else:
    editResult = formula.applyEdit(source.formula, proposal.position, proposal.operation)
    reply = host.validateAndPublishCandidate(editResult, proposal.sourceBasis)
    input.receiveHostReply(reply)
```

最后一个回执通道是输入会话协议的一部分，不可省略。宿主晚到的接受回执若属于已关闭会话，不能复活输入框；其文档效果由宿主原事务规则判断，前端不擅自逆向撤销。

## 10. 验收规格（原始验收项；首片状态见表后）

| ID | 场景 | 可观察断言 |
|---|---|---|
| U01 | 字体或宽度变化 | 计划依据更新，旧命中拒绝 |
| U02 | Formula 变化但布局未完成 | 可显示过期画面，不能按旧位置编辑新树 |
| U03 | 组合输入更新/取消/确认 | 覆盖不提交，确认仅一次提议，取消不改作者内容 |
| U04 | 组合时外部更新 | 中断并诊断，不默默重定位 |
| U05 | 宿主拒绝与排队键入 | 不显示提交成功，后续按新确认依据发送 |
| U06 | 分数/脚标结构导航 | 视觉命中对应合法结构位置 |
| U07 | 双向文字/组合字符 | 不以字节或字形索引直接当结构位置 |
| U08 | 缺字与字体回退 | 度量和呈现一致，不能沿用旧框 |
| U09 | 未知节点/不完整公式 | 显式占位与诊断，不伪造语义 |
| U10 | 关闭后布局或确认回执迟到 | 不复活旧输入会话 |
| U11 | 只读标签 | 不开启输入，不要求文档写能力 |
| U12 | 音频/建模/数据前端消费 | 不引入对应算法逻辑或单位推断 |
| U13 | 前后端依赖检查 | FormulaUI→Formula，后端不含平台显示类型 |
| U14 | 可访问性动作 | 与当前结构依据一致，不猜数学结论 |

先以假度量与假宿主验证布局/位置和输入回执，再逐平台验证真实输入法及字体；未执行测试不能承诺排版正确或平台体验可用。

2026-10-09 非视觉 Authoring Resolver 首片的**局部状态**：`PARTIAL_PASS` 为 FormulaUI Package 的 Swift Testing 与静态依赖检查结果，不表示整个 U 项通过。

| ID | 首片状态 | 已验证范围 / 保留范围 |
|---|---|---|
| U03 | PARTIAL_PASS | 抽象 composition update/cancel/commit 与单次 proposal；无平台 IME 或重复 commit 去重验证 |
| U05 | PARTIAL_PASS | host reject、单在途与显式 backpressure；未实现或验证内部键入队列 |
| U10 | PARTIAL_PASS | session invalidation 后迟到回执不写入当前状态；无异步布局任务验证 |
| U13 | PARTIAL_PASS | FormulaUI core target 仅依赖 Formula；FormulaUIApple target 仅依赖 FormulaUI；应用整体依赖拓扑未检查 |
| U20 | PARTIAL_PASS | composition preview/cancel 的非平台状态语义 |
| U21 | PARTIAL_PASS | 单次抽象 commit 产生一个 proposal；重复平台 commit 未验证 |
| U22 | PARTIAL_PASS | proposal 在途时输入返回 backpressure；宿主/Document 排序未验证 |
| U24 | PARTIAL_PASS | 外部 Formula 替换后旧 proposal 回执被忽略；无 Document revision 并发验证 |
| U32 | PARTIAL_PASS | FormulaUI core → Formula、FormulaUIApple → FormulaUI 的 target 方向与 core 平台框架隔离已检查；跨领域消费者未验证 |

本表是 2026-10-09 的验收历史快照。其余项当时为 `NOT_RUN`；之后完成的真实度量、Apple offscreen renderer 与本节末尾的二维模板布局状态见相应后续报告，不应用此历史表覆盖后续证据。

2026-10-09 LayoutPlan core 首片的**局部状态**：固定度量几何探针与 Authoring Resolver 联合纵切在 FormulaUI Package 中运行通过；它验证结构位置到单行假几何的契约，不代表视觉、字体或平台验收。

| ID | LayoutPlan 首片状态 | 已验证范围 / 保留范围 |
|---|---|---|
| U01 | PARTIAL_PASS | metrics revision、宽度、方向和 policy revision 改变后旧计划拒绝；真实字体/字号更新接线未验证 |
| U02 | PARTIAL_PASS | FormulaBasis 改变后旧计划拒绝命中、caret、selection 和导航请求 |
| U06 | PARTIAL_PASS | fraction numerator/denominator、root/slot、script/base 的 region-first hit；group branch region 已生成但未单独点测；无真实视觉/触摸验证 |
| U07 | NOT_RUN | 位置使用 Formula Unicode-scalar offset；字形 shaping、bidi、组合字符和 grapheme 视觉映射未验证 |
| U08 | NOT_RUN | 未接入真实字体 fallback；固定度量不证明缺字行为 |
| U09 | PARTIAL_PASS | empty slot 与 incomplete 节点位置/诊断；当前 Formula enum 没有 opaque/unknown、Matrix 或 Cases 节点 |
| U13 | PARTIAL_PASS | FormulaUI Package 仍只依赖 Formula；尚未检查应用整体依赖拓扑 |
| U15 | PARTIAL_PASS | 已生成 Plan 在 accepted Formula basis 更新后拒绝 hit-test；真实异步回调顺序未验证 |
| U16 | PARTIAL_PASS | metrics revision/width/policy 变化重建依据；无独立颜色/绘制配置模型 |
| U18 | PARTIAL_PASS | 单行结构 region 将 fraction/script 点击限制到对应 branch；双向文字和多片段 shaping 未验证 |
| U19 | PARTIAL_PASS | empty slot 与 incomplete 可同时保留；未知扩展节点尚不可由当前 Formula 表达 |
| U32 | PARTIAL_PASS | Package 源码不引入平台 SDK，依赖仍为 Formula；跨领域消费者未验证 |

其余项按前述首片表或真实平台清单执行；本轮未覆盖项仍为 `NOT_RUN` / `UNVERIFIED`。

## 11. 未决、迁移与交接

布局、host transaction 与 geometry source contract 的方向见 §17。FormulaUIApple 当前有使用 XITS Math（`XITSMath-Regular.otf`）的 CoreText/CoreGraphics offscreen renderer；本节末尾列出已覆盖的模板及几何限制。仍待实验证明：产品屏幕显示、平台输入范围映射、排队容量/背压、无障碍、其他字体与跨平台几何。Formula 结构可保存不等于任意结构都已获得排版支持。

旧 FormulaDisplay/MathInput 能力只作为案例，不迁入 Legacy 双源或旧平台对象。后端 Formula 的接口不因本轮而回流布局类型。第 6 轮当时指向 Persistence 的后续安排已由后续轮次处理；以下复核以当前消费者草案为输入。

## 12. 第 50 轮：三种依据与公开产物

同一公式的**作者记法内容**、**排版计划**和**实际显示帧**分属不同状态。FormulaUI 只持有前者的受控只读镜像，不因布局或帧完成而更新作者定义。下面的“依据”是请求需要证明的内容与配置，不预设一个覆盖整个 App 的全局版本类型。

| 产物 | 必须绑定的依据 | 接收方可依赖什么 | 不得推出什么 |
|---|---|---|---|
| 只读书写结构 | Formula 值、结构位置/选择、宿主接受来源 | 对同一结构值调用纯编辑/解释候选 | 记法完整、语义唯一或可求值 |
| `LayoutPlan` | 该结构值、度量/字体、尺寸、方向与布局政策 | 尺寸、基线、合法落点、结构到片段映射 | 计划已呈现在屏幕，或旧计划可命中新内容 |
| 实际呈现回执 | 计划、样式、目标/平台会话及帧归属 | 本次目标实际已呈现的状态 | 作者内容已提交、领域结果已接纳 |
| 输入提议 | 输入会话、已确认结构依据、结构范围及平台事件归属 | 宿主可调用 Formula 纯编辑并决定发布 | 提议本身已成为文档内容 |

`layout` 输出诊断应指向来源结构位置及采用的字体回退；不支持节点可保留身份作占位，但不能报告完整排版。`hitTest` 和辅助技术动作要把屏幕位置映射为**带原计划依据的结构候选**，由宿主/Formula 再检查；像素坐标、字形索引或 UTF 偏移不是持久编辑位置。纯颜色变化不必重排几何，宽度、字体度量或书写内容变化则必须重检命中计划。

## 13. 受控输入与宿主回执顺序

一个输入会话绑定宿主范围、公式来源、当前已确认 Formula 值与选区。平台输入、组合覆盖、在途结构提议和宿主确认分别记录。接收回执至少要能匹配本次会话、提议顺序、原结构依据、接受后的结构/位置映射或拒绝诊断；同名公式在别处重新打开不得接纳旧会话回执。

首期每会话至多一个在途结构提议。连续键入可暂存为输入事件，但不能预先针对旧结构计算多个最终编辑操作；宿主接受后才在新结构位置上解释下一事件。宿主拒绝时回到最后确认结构，尚未解释的输入只能在明确继续政策下重新处理。已发提议的迟到回执不能覆盖较新的宿主外部更新；若结构位置无法安全重定位，返回 conflict 并要求新选择，不向相邻公式插入。

输入法组合是本地覆盖：更新不产生作者修改，确认只形成一次结构提议，取消恢复原确认状态。组合期间外部结构变化、块被删除、编辑目标切换或平台失焦都需要宿主明确结束政策；首期保守中断组合。失焦不能默认为“保存公式”。FormulaUI 可展示合法但未完成的 Formula 候选；是否允许提交到 Notebook 作者内容由宿主文档用例决定。FunctionDefinitions 对应 Expr/Condition 是否可更新另由领域校验，不能因前端能显示空槽就自动改写函数定义。

Undo/redo 输入先处理尚未确认的本地组合；对已接受内容仅向宿主发意图。宿主可按公式局部编辑或 Document 历史政策执行，再回传权威结构。FormulaUI 不保留第二套跨会话作者历史。

## 14. Notebook、Plane 与其他消费者如何接收

| 消费者 | FormulaUI 输出 | 宿主接收和复核 | 结果不归 FormulaUI 所有 |
|---|---|---|---|
| NotebookUI 中的公式块 | 布局尺寸、结构选区、受控编辑提议、辅助技术结构 | 核对 Block ID、公式来源和子会话；Notebook/Document 决定提交及未完成内容政策 | 块顺序、持续引用、保存/导出范围 |
| PlaneFeature 的函数输入 | 结构编辑提议与来源映射 | Formula.applyEdit 得记法候选；解释在固定作用域中产生 Expr/Condition，再由 FunctionDefinitions/Document 决定定义变更 | 函数身份、定义域、绘图质量或采样 |
| Plane/Space 中的只读公式标签 | 固定公式及度量下的尺寸、基线或呈现资源 | 宿主与 Canvas 组合目标/相机依据；新帧前旧标签只能标过期 | 数学位置、命中对象身份、几何评价 |
| Audio/Modeling/DataFeature 参数编辑 | 同一通用公式编辑或只读展示产物 | 各 Feature 解析来源绑定、单位/条件、提交意图 | 音色合成、拓扑、统计含义 |
| Export 宿主 | 对固定公式内容的只读布局/图形描述及损失诊断 | Export 决定 PDF/Word/矢量格式能力；文档捕获提供完整作者源 | 可编辑 Word 公式、原生数学语义或无损恢复保证 |

NotebookUI 的虚拟化卸载只关闭本次显示/输入子会话，不删除块。Plane 的标签只读，不得为了显示而开启可写 Document 端口。其他领域新增公式消费者时，宿主应传入固定 Formula 值、用途和显示配置，接收带依据的布局/编辑意图；FormulaUI 不引入领域分派或反向依赖。

## 15. 失败、平台与资源边界

对外区分四类失败：源结构或位置过期、排版/字体能力不足、平台输入或辅助技术不支持、宿主拒绝作者候选。前两类可能保留有诊断的只读占位；后两类不能改写已确认 Formula。反馈给用户的文案由宿主本地化，FormulaUI 保留来源位置和错误类别，不从消息文字解析处理策略。

字体/字形资源、布局计划和实际帧各有寿命。卸载输入组件不应销毁仍被只读标签或导出任务合法持有的不可变计划；计划的资源租约结束后旧画面可以作为平台像素存在，但不能用于命中或新编辑。平台适配层负责输入法、字形度量、实际绘制和辅助技术 API；共享结构映射不承诺六平台同像素或同输入事件顺序。真实平台验证须分别覆盖 iOS、iPadOS、Android、macOS、Windows 和 Linux 的计划支持范围。

## 16. 第 50 轮行为规格（原始待验项；首片局部状态见 §10）

U15–U32 补充 U01–U14。假宿主、假度量和可控完成顺序只能验证前端协调；真实字体、输入法、绘制和辅助技术另验。

| ID | 初始状态与控制顺序 | 必须观察到 |
|---|---|---|
| U15 | 取得计划 L0 后改 Formula，L0 命中迟到 | 命中标为旧依据，不能据此改新结构 |
| U16 | 只改标签颜色，再改字体度量 | 前者可复用几何计划；后者重排并更新命中 |
| U17 | 缺字字体回退，旧度量任务后完成 | 字形与落点基于同一实际度量，不安装旧任务 |
| U18 | 一个结构节点生成多个片段，双向文字重新排序 | 点击返回合法结构候选，不以字形/字节偏移直接编辑 |
| U19 | 未知节点与合法未完成槽同时出现 | 保留各自身份和诊断，不伪造完整语义 |
| U20 | 输入法组合多次更新、取消 | 无作者提议；确认值与选区恢复 |
| U21 | 输入法组合确认，平台重复发送确认事件 | 仅一次结构提议，仍待宿主接受 |
| U22 | 一个提议在途时连续键入，宿主先拒绝 | 后续事件不按旧结构批量应用；显示最后确认内容 |
| U23 | 组合期间 Notebook 块被删除，旧接受回执随后到 | 不复活块、不插入相邻块，输入会话结束 |
| U24 | 公式外部更新，旧提议才完成 | 旧回执不能覆盖新宿主结构；不能安全重定位则冲突 |
| U25 | 失焦时组合未完成 | 依宿主政策中断或显式确认，不自动保存 |
| U26 | 未完成公式候选在 Notebook 与函数定义两处消费 | Notebook 按作者政策决定；FunctionDefinitions 不因可排版而接受无效 Expr |
| U27 | Plane 函数公式输入通过排版但解释歧义 | 显示歧义/待选择，不声明已绘图或已提交定义 |
| U28 | Notebook 虚拟化卸载公式块后同块重挂 | 新子会话拒绝旧帧、旧命中和旧输入回执；块仍存在 |
| U29 | 只读 Plane 标签在 Canvas 新相机/来源发布后旧帧迟到 | 标签可暂显过期，但不能命中新目标或改作者内容 |
| U30 | Export 只取得标签位图，未得到结构作者源 | 不宣称可编辑公式或原生数学语义无损 |
| U31 | 平台缺输入法或辅助技术桥接 | 明确不支持/降级；不伪造平台可用结论 |
| U32 | 审查公共类型、依赖与跨领域消费者 | FormulaUI 只依赖 Formula；Formula/计算包无字体、像素、平台输入或前端类型 |

## 17. Host transaction 与布局映射契约（DRAFT）

本节依据[Formula Core 可行性报告](../../03-Validation/Formula-Editor-Core-Feasibility.md)、[host transaction probe](../../03-Validation/Formula-Editor-Core-Feasibility-Experiment/host_transaction_probe.swift)与[导航/命中 probe](../../03-Validation/Formula-Editor-Core-Feasibility-Experiment/navigation_hit_test_probe.swift)，收敛 FormulaUI 所需的最小后端契约。仅将所有权、身份和几何来源固定在此 DRAFT 的架构层；具体 Swift 类型、字段编码、平台 input API 和视觉行为仍未冻结。其余细节仍按[架构决策状态表](../../03-Validation/Architecture-Decision-Status.md)管理，不由本节变更全局决策状态。

### 17.1 唯一内容权威与 Formula 连接

FormulaUI 持有宿主最近一次确认的 Formula typed value 的只读镜像，以及 FormulaBasis 绑定的 selection、输入意图队列、preferred-x 和 IME composition overlay。UI 不自行构造、突变或长期维护另一份可写 Formula；pending composition 只是显示/输入瞬态，不是 author content。Formula 依据、合法结构位置与 edit-produced position mapping 均来自 Formula 的公开契约，FormulaUI 不依赖 Formula 内部 target 或自行推导公式语义。

Formula 只接收 FormulaBasis、合法 FormulaPosition/selection 和 typed edit intent，并返回纯编辑候选。session、host object identity、proposal、回执、产品 Undo/Redo 与提交状态不放进 Formula。`FormulaUI` 的 host adapter 负责将 proposal 交宿主；宿主是唯一接受/拒绝并保存已接受内容和内容历史的所有者。

### 17.2 Host proposal 的最小身份与状态

每个结构编辑提议须能关联以下上下文；这些是跨边界字段语义，不是 probe struct 或最终公共 API：

| 字段语义 | 所有者 / 用途 |
|---|---|
| proposal identity | 在一个编辑生命周期内唯一关联一次提议与回执 |
| session identity、host object identity | 由宿主/FormulaUI 会话提供，防止其他对象或重开会话的回执串入 |
| session sequence | 单调区分同会话提议次序，并识别迟到/重复回执 |
| source FormulaBasis | 提议作用的精确已确认 Formula 快照；position/selection 必须绑定同一依据 |
| typed Formula edit intent 与 selection | 结构操作输入；不包含原始屏幕坐标或平台键值 |
| input transaction/group identity（可选） | 提示连续输入/IME commit 的撤销分组；宿主仍决定实际历史政策 |

首期每会话最多一个在途 proposal。可排队的仅是兼容、尚未绑定结构位置的普通文本输入意图；接受后由 FormulaUI 在最新已确认 Formula/selection 上重新解释，再发下一个 proposal。分式/模板/删除等结构命令、selection 移动及 IME composition 不作为已计算 edit 排队。拒绝或来源变化时清空依赖旧上下文的队列；容量与用户可见背压策略未冻结。不得将队列里的输入预先写入 UI 的 Formula 副本。

Authoring Resolver 首片的实际行为是不保存内部事件队列：会封存当前 run 的边界事件可随 proposal 返回 `retryAfterAcceptance`，在途期间其余输入返回 backpressure。该调用方重放约定只服务当前非视觉纵切；兼容输入队列与产品背压体验仍未冻结。

### 17.3 接受、拒绝、过期与会话生命周期

| 输入/回执状态 | FormulaUI 处理 | 内容 / Undo 结果 |
|---|---|---|
| matching accept，session/object/sequence/source basis 均与当前 pending 相符 | 安装宿主接受的 Formula snapshot 与 edit mapping；清 pending；再处理兼容队列 | 只有宿主接受的内容进入宿主历史 |
| reject | 保持/安装该活动对象的最新宿主确认 snapshot，呈现诊断；清除依赖该 proposal 的队列 | 不记录被拒绝候选 |
| stale source basis 或外部 Formula 更新 | 按宿主新 snapshot 重置镜像、selection 依据和 LayoutPlan；清 pending/队列/composition | 旧提议不得覆盖外部更新；不安全的跨版本位置返回冲突并要求新位置 |
| closed session、object switched、sequence 不匹配或已被新状态取代的 late/duplicate reply | 忽略对当前 UI 会话状态的写入，不能复活旧编辑器或替换新对象 | 若宿主已经在其事务中接受旧提议，其文档后果由宿主规则处理；UI 不做反向撤销 |

host object 切换或关闭会话时先结束本地 composition 并使旧回执上下文失效。并发通知跨通道的总排序、宿主 revision 与 UI session sequence 的具体适配仍需真实集成验证。

### 17.4 Undo/Redo 与 IME transaction

Formula 不实现 history；FormulaUI 对 Undo/Redo 仅发宿主意图。只有宿主已接受的内容能进入唯一内容历史；纯 caret/selection/tap 导航不新增、清除或重置内容历史。连续普通输入是否合并为一个 undo group、组间隔与结构命令边界由宿主产品政策决定；事务 identity 仅为分组依据。

IME composition update 只更新 UI transient composition overlay，不提交 Formula，也不进历史；commit 仅生成一个基于当前 source basis 与替换 selection 的结构 proposal，并建议作为单一历史事务；cancel 清除 overlay 且无内容影响。composition 期间 host 外部更新、对象切换或关闭会话会中断 composition。如何处理平台重复 commit、文本范围映射和异步取消仍为平台验证项；探针的去重只验证人工单线程状态机。

### 17.5 FormulaPosition 与不可变 LayoutPlan

FormulaPosition 由 Formula 定义并绑定 FormulaBasis；LayoutPlan 只引用 Formula 认可的合法位置。screen point、viewport rect、UTF offset 和 glyph index 不构成公式位置。`LayoutBasis` 是布局几何依据，至少覆盖 FormulaBasis 与所有影响布局的配置版本：解析字体/字形度量及其 revision、有效字号/样式、可用宽度、书写方向、换行/间距和布局 policy。精确字段表按真实 layout implementation 再收敛；任何几何影响因子变化都须创建新 LayoutBasis。纯颜色样式若不改几何可单独更新。

LayoutPlan 是不可变几何快照，绑定一个 FormulaBasis 与 LayoutBasis；最小几何事实为：

| 计划内容 | 必须支持的映射 |
|---|---|
| glyph/layout fragment bounds 与 Formula source path/range | 由同一已解析字体、字形、基线和坐标供绘制；不得从 frame 反猜字体 |
| legal caret stops | 每个 stop 关联 FormulaPosition、plan-local caret rect、visual line 与垂直/基线锚点 |
| structure hit regions | 结构 branch path、plan-local bounds、嵌套优先级；包括空槽、matrix cell 与 cases branch |
| selection fragments | Formula selection 对应的一组 plan-local 可绘制片段；不在 overlay 另算范围几何 |
| vertical target geometry | Formula 给出的结构候选位置在本 Plan 中对应的 stop、视觉行和 x/y 几何 |
| exact basis + diagnostics | 关联 FormulaBasis/LayoutBasis、字体 fallback 及 unsupported/incomplete 节点的位置诊断 |

同一个 LayoutPlan 是 glyph drawing、caret、selection、hit-test 与垂直导航的 geometry authority。FormulaUI 的 overlay 只能绘制计划给出的 caret/selection；不得另建结构 anchor 解释规则（对应历史 F08）。计划已生成不代表实际帧已显示。

### 17.6 点击、垂直导航与首选 x

point → position 统一先通过一个可逆 viewport transform 把 screen point 转为 plan-local point，再由当前 LayoutPlan 命中。建议首期策略：若点落在多个结构 region，选最深/最小的包含 region；只在该 region 的后代合法 caret stops 内选最近 stop；同距按 Formula tree order 稳定决胜。没有结构 region 时，先选 point.y 最近的 visual line，再在该行按横向距离取 stop；公式边缘空白可夹取到该行端点。输出是带 FormulaBasis 与 LayoutBasis 依据的 position candidate，宿主/Formula 在用于编辑前复核。命中区域和回退需真实布局验证。

垂直移动由 Formula 提供可达 branch/row/cell targets，LayoutPlan 在这些目标内按 visual x/y 选合法 stop。FormulaUI transient cursor state 保存 plan-local preferred-x：首次上下移动捕获当前 caret x，连续上下移动保留；水平移动、tap/hit、selection 变化、会话/FormulaBasis 改变或 LayoutBasis 改变后清除。preferred-x 不进入 FormulaPosition、持久 Formula 或宿主 proposal identity。没有 Formula 结构候选时是否允许全局相邻视觉行 fallback，作为明确 UI navigation policy 决定，不能隐式跨入相邻结构 branch。

### 17.7 LayoutPlan 失效与 viewport transform

FormulaBasis、字体/度量 revision、字号/布局 policy、宽度、方向或其他几何输入改变后，旧 LayoutPlan 不得提供 caret geometry、selection geometry、点击候选或垂直目标；可以作为标记 stale 的旧帧短暂显示，但不参与新输入。viewport transform 是屏幕与 plan-local coordinates 的唯一转换入口；绘制与命中使用同一来源及版本。纯 scroll/容器偏移/不触发 reflow 的 zoom 只改变 transform，位置不变；改变度量或换行的 zoom 令 LayoutBasis 失效并需重排。复合 view transform 的数值精度、平台 pixel snapping 与 viewport update race 尚未验证。

### 17.8 首片范围与 UNVERIFIED（2026-10-09 历史快照）

已完成的非视觉 Authoring Resolver 首片位于 `02-Packages/FormulaUI`：一个 target 依赖 Formula，实现 transient run / exact-prefix resolver、受控 proposal/host reply、canonical selection、composition preview 和 host 接受后的根式槽位定位；16 个 resolver 测试通过。验证摘要见[Authoring Resolver 首片报告](../../03-Validation/FormulaUI-Authoring-Resolver-First-Slice-Report.md)。

同一 Package 的 LayoutPlan core 首片使用固定/假度量生成不可变几何计划、Formula canonical caret stops、region-first hit-test、selection fragments、Formula verticalTarget 候选的 preferred-x 几何排序与 basis stale 拒绝；10 个布局测试通过。范围覆盖目前 Formula enum 中的 root sequence、symbol、operation、number、fraction、square root、group、superscript、subscript、slot 和 incomplete。布局计划只保存 basis 与几何来源，不持有 Formula 树或可写候选；Formula 顺序和合法位置由 Formula.position(at:) / logicalPositions() / verticalTarget 提供。联合纵切覆盖 hit-test → AuthoringSession → proposal → fake host Formula.apply / accept → stale 旧 Plan → re-layout → 新 caret。

验证摘要见 [LayoutPlan Core 首片报告](../../03-Validation/FormulaUI-LayoutPlan-Core-First-Slice-Report.md)。

Release 表征已完成两个阻塞修复。Formula 新增 `logicalPositions()`，LayoutBuilder 现在一次消费 Formula 返回的 canonical 顺序；LayoutPlan finalization 从现有 caret stops 建立 visual-line → x-group index，no-region fallback 按最近行和有序 x stop 查询，等距由 logical rank 稳定决胜。wide 10k 的 Plan 从 10,395.957 ms 降至 19.117 ms，stop enumeration 从 10,377.709 ms 降至 0.739 ms；no-region fallback 10k 的 101 次样本中位数与 p95 均为 0.250 μs。单行 caret-stop 查询不再随 stop 数呈 O(n²)；现有 structure-region containment 预筛在含其他 regions 的 Plan 中仍为 O(R)，本轮未改。具体 before/after 表、deep/mixed fixture 和计时限制见[Formula / Layout 性能表征](../../03-Validation/Formula-Layout-Performance-Characterization.md)。多行和真实字体行为尚未测。

截至该历史快照，固定度量单行场景达到 `LAYOUT_READY_FOR_REAL_METRICS_PROBE`。当时 Formula 中没有 Matrix/Cases；此判断已被后续 Formula 模板结构与 FormulaUI 模板消费实现取代。性能数据仍是当时测量结果，不作为当前字体/模板性能保证。

#### 17.8.1 Resolved shaping 与真实 MATH 度量首片（2026-10-09）

FormulaUI core 新增平台无关 immutable `ResolvedShapedRun` / font run / glyph cluster / scalar caret-offset 事实；LayoutPlan fragments 保存它们以及 glyph origin/scale。Plan build 只构造一次 measured tree，measure 与 place 复用同一 shaping result。`glyphAdvance` 若调用，只能从 `shape(...).advance` 派生。真实度量最初在 `03-Validation/FormulaUI-Real-Metrics-Probe` 验证；正式 CoreText adapter 已进入同 Package 的独立 `FormulaUIApple` target，FormulaUI core 仍只依赖 Formula 且无 Apple framework import。

真实 STIX Two Math 单行 probe 已验证 fraction rule 围绕 math axis、numerator/denominator gaps 分开使用、superscript/subscript 各自消费 MATH shift；`123456` 与 `á` number caret 均消费 shaped scalar boundary offsets。Release 结果显示此前重复 shaping/recursive measure 的性能 blocker 已消除，shape calls 与需要成形的 Formula atom 数接近线性。详细值和 before/after 表见[Shaping 与 Math Metrics 首片报告](../../03-Validation/FormulaUI-Shaping-and-Math-Metrics-First-Slice-Report.md)。

当前状态为**受限首个 renderer contract 已验证**：Plan 能提供 glyphs、font/fallback identity、cluster/source range、ink/advance 和 MATH geometry 的同源输入。根式解析结果明确为 `singleGlyph` limited capability，并含 requested minimum height、maximum single-glyph height、glyph pieces 与 vinculum；STIX MathVariants 表虽存在，probe 未解码/组装 variants。首个 renderer 只能处理 provider 标记高度满足的 single-glyph 根式；超限根式必须 unsupported/降级，不能宣称 stretch 已实现。该状态不代表 renderer 或屏幕绘制已经交付。

#### 17.8.2 macOS offscreen first renderer probe（2026-10-09）

隔离 CoreGraphics/CoreText renderer probe 位于 `03-Validation/FormulaUI-Real-Metrics-Probe`，其详细证据保留在[First Renderer Probe 报告](../../03-Validation/FormulaUI-First-Renderer-Probe-Report.md)。正式 adapter 已按以下 §17.8.3 收敛到生产 target；probe 仍作为较深的历史验证依据。

CoreText probe 的资源 identity 含 PostScript/full name、version、size、units per em、traits、font URL、variation 与 feature attributes；`LayoutBasis` 还受 metrics revision 约束，provider 必须在 fallback resolver/catalog 变化时 bump revision。单靠 PostScript name 不足以恢复字体实例，所以 renderer 依赖与 Plan basis 绑定、持有实际 CTFont 的平台侧 lease；CTFont 未进入 FormulaUI core 或 LayoutPlan。这一结果达到受限的 **`FIRST_RENDERER_CONTRACT_VALIDATED`**，不表示 AppKit/SwiftUI、最终 UI、其他平台或超限 radical assembly 已完成。真实 font binary 更新、系统 fallback catalog 变更监听、其他平台与像素合成仍为 UNVERIFIED。

#### 17.8.3 正式 Apple rendering backend 首片（2026-10-09）

SwiftPM 边界为同一 `FormulaUI` Package 内的两个生产 targets/products：`FormulaUI` core target 只依赖 `Formula`；`FormulaUIApple` product/target 只依赖 `FormulaUI`。CoreText、CoreGraphics 与 Foundation 只在 `FormulaUIApple` 源码出现。`FormulaUIAppleTests` 为构造 Formula fixture 直接依赖 Formula；该测试边不改变生产 target 图。FormulaUI core 与 Formula 都没有平台 framework 依赖。

公开首片由 `CoreTextFormulaLayoutMetrics`（host 注入 CTFont 与 caller-controlled revision，并通过 `makeLayout(using:)` 在一次 Plan 构建内捕获资源）、`CoreTextFormulaLayout` / `CoreTextFontResourceLease`、`CoreGraphicsFormulaRenderer` 与 `FormulaRenderStyle` 构成。Lease 与完整 `LayoutBasis` 精确绑定，只强持有本次 Plan 的 primary/fallback CTFonts；font identity 区分 face、full name、version、resource URL、size、units per em、traits、variation 与 feature attributes，identity 编码不承诺稳定格式。fallback resolver/catalog 或 host 字体配置变化时，调用方/资源系统负责 bump provider revision。

shaping 一次产生 LayoutPlan 使用的 glyph IDs、positions/advances、cluster/source ranges、ink bounds 与 scalar caret offsets；Math constants 提供 axis、fraction 独立 gaps、script scale/shifts 与 radical 参数。CoreGraphics renderer 输入只有 Plan、匹配 lease、CGContext 和显示颜色/Plan-local caret/selection rect；绘制路径不持有 metrics/provider、不调用 CTLine/CTRun/text shaping API，直接消费 Plan glyph/rule/assembly 几何。绘制前完整验证 lease basis、字体资源、glyph ID 和 root 能力，unsupported radical 不产生部分绘制。root 只支持 `singleGlyph && minimumHeightSatisfied`。

正式 target 的 7 个 Debug 测试覆盖 `x + 123`、fraction、上下标、小/高根式、`123456`、combining cluster、`x漢` fallback、错误 basis lease、MATH rule/shift geometry 与传入 selection/caret；FormulaUI 全 Package Debug 共 37 tests 通过。Release Apple suite 8 tests 通过（含 100/1,000/5,000 atoms 的 draw probe）；本机 Release benchmark 为：

| Atoms / glyphs | Probe draw ms | 正式 adapter draw ms | Plan + lease ms |
|---:|---:|---:|---:|
| 100 / 199 | 0.116 | 0.104 | 0.844 |
| 1,000 / 1,999 | 0.785 | 0.829 | 8.998 |
| 5,000 / 9,998 | 3.541 | 4.063 | 44.816 |

样本相近规模下没有数量级回退；draw 差异分别约 -10%、+6%、+15%，计时包含当前机器的短样本/调度噪声。Release 产物完成编译并运行了 Apple suite；SwiftPM 在本 sandbox 环境的 dSYM 生成步骤返回 `Operation not permitted`，导致聚合 Release test 命令整体返回错误，既有 FormulaUI test bundle 未能由该 Release 调用加载。这不影响单独运行的 Release Apple suite 结果；全 Package Debug suite 正常通过。环境与可复现命令详见[Apple Platform Adapter 首片报告](../../03-Validation/FormulaUI-Apple-Platform-Adapter-First-Slice-Report.md)。

当前达到受限 **`APPLE_RENDERING_BACKEND_FIRST_SLICE_READY`**。这只确认 macOS offscreen CoreText/CoreGraphics 后端首片；产品 view、真实设备交互、其他 Apple 平台、跨平台字形一致性、fallback catalog 自动监听、通用 radical assembly、line wrapping/bidi 与最终视觉样式仍为 UNVERIFIED。公共 API 仍属 DRAFT。

**该段是 2026-10-09 的历史验证清单。** 当时的 Matrix/Cases 布局缺口已由 §17.9 的 FormulaUI 二维布局首片覆盖；opaque/future extension 仍未实现。其他持续未验证项包括不同 MATH 字体与字号、真实 fallback 多字体 run、ligature substitution、跨 atom run shaping、pixel snapping、通用复杂 root assembly/MathVariants、bidi/line breaking、多行 selection、超过深度 100 的栈安全、触摸容差、viewport transform race、平台输入与辅助技术。raw number lexeme 是否允许 combining 等非数字字符仍属独立 lexical policy。

#### 17.8.4 Formula first-stage consumer alignment（2026-10-10 历史快照）

FormulaUI core 当前显式消费 `FIRST_STAGE_CANONICAL`：symbol、operation、number、pi、fraction、squareRoot、group、superscript、subscript、slot、incomplete、sine、cosine，以及 Condition 的 comparison、allOf、isDefined。π、函数名/括号、六种比较符号、`∧`、`isDefined` label 和 empty-allOf 的 `□` 均通过 `ResolvedShapedRun` 进入同一 LayoutPlan；空 required branch 保留合法 gap 并产生诊断。空 allOf 显示空结构占位与诊断，不显示 Boolean `true`，也不修改 Formula。

所有 caret stops 仍由 `Formula.logicalPositions()` / `Formula.position(at:)` 提供和验证。typed branch region、命中、fragment 与 selection range 使用 Formula 已有路径；比较符和 allOf separator 是 presentation fragments，点击只返回附近合法 FormulaPosition。Condition 的垂直候选继续由 `Formula.verticalTarget` 决定；当前无候选时不由几何补造结构关系。LayoutPlan 不含第二份 Formula，Apple renderer 没有 FormulaNode dispatch，直接绘制 Plan shaped runs。

FormulaUI 显式 authoring actions 新增 typed `.pi`、sine/cosine/group 模板、comparison、allOf、isDefined、squareRoot、平方快捷模板与通用 superscript/subscript。平方键写入固定 exponent `2`；通用幂键插入空 exponent。模板键在折叠光标紧跟可绑定表达式时将其包裹并进入相应编辑槽；无前置表达式时插入空模板并进入初始槽。对非空 selection，fraction、root、group、sine/cosine、superscript/subscript 与有明确目标 branch 的 generic template 生成单一 `FormulaEdit.wrap` proposal，将完整选区移入该 branch；目标模板的其他 required branches 保持 incomplete。平方键把选区作为 base 并写入 exponent `2`。selection 必须位于同一个 Formula sequence；跨 branch 或跨 sequence 的复杂 range 返回 unhandled，selection 保留，不做部分替换。fraction 后续输入进入 denominator；square-root 进入 radicand；sine/cosine/group 进入各自内容；superscript/subscript 进入 script。operation、condition、slot 与 incomplete 节点不会被隐式当作单一底数。host accept 前 accepted Formula 与 basis 不变；accept 后从 Formula edit result caret 推导插入节点 branch，再通过新 Formula 的 `position(at:)` 验证；失败时回退到 edit caret。一个 wrap proposal 对应一个 host history entry；键盘不持有 AST 或 history。折叠 caret 下的 backspace 使用 Formula 结构邻位生成删除 proposal。普通键入 shortcut 维持旧行为：`sin` 仍是 named operator notation，`cos` 不会被猜成 cosine application，typed `pi` shortcut 仍与显式 `.pi` 区分。`sin`/`cos` spelling 与 typed function template 之间的自动升级仍标记 **`AUTHORING_POLICY_GAP`**。

平方快捷键在宿主确认后将 caret 放到完整 superscript 节点之后，确保后续运算符进入外层表达式；通用 superscript 则继续把 caret 放入 exponent branch。

FormulaUI 本 Package 的 40 个 core tests 与 8 个 Apple tests 通过；core 还验证了“显式 typed template → host accept → branch 输入/accept → Formula interpret 与 source mapping”的纵切。Apple 测试对 π、sin/cos、comparison、allOf、isDefined Plan 执行 offscreen draw，并以计数 provider 断言 draw 阶段 shape-call 数为零。Release fixed/real-metrics 性能回归和 Formula 资源上限造成的 fixture skip 记录在[Formula/Layout 性能表征](../../03-Validation/Formula-Layout-Performance-Characterization.md)末尾。`FORMULAUI_FIRST_STAGE_CONSUMER_ALIGNMENT_READY` 只表示当前 canonical contract 的 package-level consumer 首片，不表示产品 View 或设备交互完成。

2026-10-10 的 [NotebookUI Formula consumer slice](../../03-Validation/Notebook-Formula-Consumer-First-Slice.md) 使用 FormulaUI 的正式 AuthoringSession 完成真实 Notebook formula block accept/reject、host-confirmed snapshot、mapping 与 relayout 集成。Document/Notebook host 不进入 FormulaUI 依赖图；该证据只验证一个宿主 consumer 的事务边界，不表示设备交互或跨 consumer API 已冻结。

**历史快照（2026-10-10）：** 当时该阶段将 Matrix、Cases、combined scripts、opaque/future extension、generic function application、generic relation/function registry 列为 deferred。Matrix、Cases 与组合上下标已由 §17.9 的布局首片更新；opaque/future extension、generic function application、generic relation/function registry 仍为 **UNVERIFIED / POLICY_GAP**。

### 17.9 数学模板二维布局首片（2026-10-14）

**状态注记：**本节后半对 delimiter 等比例缩放、根式 limited single-glyph 的描述是伸展能力实现前的历史快照；现行 MATH stretch 验证见 §17.9.1。

LayoutPlan 在既有测量树与放置阶段内新增私有模板组合布局：模板片段可以保持 Formula 分支身份，按水平位置与相对父基线放置，并从片段边界合成整体宽、高和基线。它没有新建 Package、公开布局树或 TeX 引擎；绘制、caret、selection、hit-test 与 branch region 仍共享同一 LayoutPlan 几何。

已接入二维放置：

- `.power`：底数与上标；`.superscript` 中直接嵌套 `.subscripted`（及反向）按同一右侧脚标列排版，原有 Formula 路径/分支位置不变。
- `.logarithmWithBase`：底数以下、参数主线；`.indexedRoot` / `.cubeRoot`：根指数/根号/被开方分支与根号横线。
- `.binomial`：上下分支堆叠并由括号包围。
- `.piecewise`：每个 value/condition 成对成行，值列和条件列保持对齐，左花括号按整体内容高度放大。
- bounded/unbounded `.summation` / `.product`、各形态 `.integral`：上下限与主表达式分层；无界求和/乘积的变量置于算子下方。
- `.derivative`：分子/分母结构、数学轴分隔线与右侧函数体；`.limit`：趋近记号在 lim 下方、主体位于主行。
- Matrix 与 parenthesized Matrix 的单元格继续按行/列放置；分隔符随内容高度等比例放大。

普通应用、向量、参数化、集合构造、量词、gradient 等仍沿用紧凑水平组合。矩阵/括号/花括号和根式伸展能力在当时尚未完成；具体历史边界由下一节的当前验证取代。

Formula AST、branch order、FormulaPosition、序列化结构没有修改；逐模板几何测试检查 branch stop 顺序、上下脚标/上下限/分段行相对位置和矩阵分隔符大小。真实字体测试使用本机 STIX Two Math，经 CoreText/CoreGraphics offscreen 绘制生成截图。证据见[FormulaUI 数学模板布局首片报告](../../03-Validation/FormulaUI-Mathematical-Layout-First-Slice-Report.md)及其截图目录。

FormulaUI Debug Package tests：二维布局首片当时的 43 个 core Swift Testing 用例和 9 个 Apple/CoreText 用例通过。该历史证据限于本机字体和 offscreen renderer，不代表产品 App、所有窗口尺寸、所有字体或跨平台视觉验收。伸展能力的更新结果见 §17.9.1 与本轮报告。

### 17.9.1 OpenType MATH vertical stretch（2026-10-14）

在同一 LayoutPlan 和现有字体 provider 内接入垂直 MathVariants / GlyphAssembly。provider 返回带字体身份、variant/assembly pieces 和最终 extent 的 `ResolvedVerticalGlyphStretch`；无 MATH 能力的 provider 使用协议默认 `nil`，布局保留未缩放的原始字形并给出 fallback diagnostic，不将普通字形拉伸伪装成数学伸展。

CoreText provider 读取字体 MATH 表的 vertical glyph coverage、MathGlyphConstruction、variant advances、GlyphAssemblyPartRecord 和 `MinConnectorOverlap`。请求高度优先选择满足高度的最小 variant；不存在足够 variant 时按 connector capacity/最小 overlap 重复 extender 并合成字形 pieces。STIX Two Math 真实字体测试覆盖矩阵分隔符、分段函数大括号、indexed/cube root 与嵌套分数；radical 横线仍由 LayoutPlan geometry 生成，renderer 绘制 Plan 中的同一份 pieces 和 rule。算法遵循 OpenType MATH 的 construction/connector 约束，并参考旧版 iOS/iPadOS FormulaDisplay 的“优先 variant、再 assembly”流程；没有复用其 UIKit/display 对象模型，也没有绑定单一字体参数。

分隔符和根式 pieces 都存入 LayoutPlan 的 fragment geometry，因此绘制、caret/selection/hit-test 的空间范围继续来自同一 Plan；Formula AST、branch identity、FormulaPosition 和序列化格式没有变化。首轮检查发现 OpenType 垂直 GlyphAssembly 按 bottom-to-top 排列，而 Plan 使用 y-down 坐标；原始 y 方向反用，现已按 y-down 改为首部件位于底部、后续部件向较小 y 放置。Connector overlap 仍限制在相邻 connector 上限与字体 MinConnectorOverlap 之间，没有人为增加。其他字体没有 MATH stretch data 时明确降级为未缩放 glyph；这保证字体笔画不被非均匀变形，但高内容无法保证视觉包围高度，属于已知能力边界。STIX 拼接接头仍有少量轮廓过渡，当前证据未指向 renderer clipping；不对字体轮廓或 connector 值作无依据补偿。

2026-10-15 状态同步：FormulaUI 50 个 core tests、14 个 Apple rendering tests、Formula 71 tests、MathKeyboard 14 tests 通过；Xcode Debug Playground 的 Cases host integration test 通过。10 月 14 日真实窗口复验已记录 MathKeyboard 插入并编辑两行 cases、分支导航和历史操作；较早“cases 未稳定显示”的观察是历史失败，不代表当前状态。长按三行 cases 变体仍未逐项窗口验收。以上不表示全部模板已做产品窗口验收。STIX 与无 MATH 字体截图、算法细节、其他实际 App 验收范围和限制见[FormulaUI 数学字体伸展与排版质量报告](../../03-Validation/FormulaUI-Math-Stretch-and-Typesetting-Report.md)。Offscreen 截图证明本机真实字体几何和 renderer 输出，不等同于全部产品交互验收。

### 17.10 后续真实设备验证清单

| 验证面 | 真实设备/平台检查项 |
|---|---|
| 字体与绘制 | fraction/root/script/group/empty slot 的字形、基线、字体 fallback、明暗模式与动态字体；逐个检查真实墨迹和 caret 对齐，不以非空 frame 代替可见性 |
| 触摸与几何 | 真实点击 numerator/denominator、脚标、空槽、matrix/cases cell、两 caret stop 中间、行边缘；滚动/缩放/容器偏移后确认点击仍映到同一 FormulaPosition；验证 touch tolerance 与 selection drag |
| 键盘与 IME | 软键盘、硬件键盘、中文/日文 composition update/commit/cancel、重复 commit、失焦、拒绝/迟到回执及对象切换；确认无双插入、旧提议不覆盖新 Formula，undo 仅撤销已接受内容 |
| 焦点与无障碍 | first-responder 路由、Tab/Shift+Tab/Escape 的产品动作、VoiceOver/TalkBack 等读屏器的公式阅读顺序、caret/selection 状态和结构动作；确认只读标签不会抢输入焦点 |
| 异步更新与性能 | 长公式编辑时布局与 host reply 的顺序、stale Plan 拒绝、队列背压、滚动时旧 frame 处理；在目标刷新率下量测布局延迟与帧稳定性 |
| 平台范围 | 对产品实际支持的 iOS、iPadOS、macOS、Android、Windows、Linux 逐一验证字体、触摸/指针、IME、键盘焦点、辅助技术和坐标变换；未声明支持的平台记为 unsupported，不从另一平台推断 |

该清单是待执行验收，不是本轮通过结果。
