# Formula 详细设计

状态：**DRAFT / 2026-10-10 第一阶段 Formula canonical node/position/edit/mapping/interpretation 与有限资源预算 contract 已收敛；Formula 59 项、FormulaUI core 37 项及 FormulaUIApple 8 项测试通过。NotebookUI Formula consumer integration tests 另有 14 项通过。** MathSemantics 本轮独立 Package 17 项也已重跑通过。FormulaUI 曾缺失的 canonical node layout cases 已由其 consumer-alignment 首片补齐。没有产品 View、设备或完整求值验证；Swift public API 名称与 wire schema 仍保持 DRAFT。

## 1. 责任与本轮修订

Formula 是公式书写结构及其编辑、解释算法的后端包。它拥有不可变记法树、结构位置、纯编辑变换，以及到 MathSemantics 的 Expr 或 Condition 的明确解释。唯一产品依赖为 MathSemantics。

此前将 FormulaLayout、FormulaPlatformUI 放在同包的方案已在第 5 轮被替代：字体度量、公式排版、屏幕命中、绘制、键盘/输入法事件和平台控件由独立 FormulaUI 前端包承接。不能只改内部 target 名称后仍把前端编进算法包。

本包不依赖 FormulaUI、Canvas、Document、Recognition、CAS 或 Feature，不包含平台 SDK、像素坐标、字号、颜色和绘制命令。编辑算法的输入是结构位置与明确操作，不是键盘事件；光标的结构选区可以作为数据存在，但其屏幕形状不在本包。

## 2. 源权威与可持久化内容

书写内容可以是用户作者内容，也可以是某领域定义的编辑投影。两种政策由宿主用例明确选择，不能令 Formula 与解释所得 Expr 同时成为独立可写真相。

书写优先用例中，Formula 是源，解释结果带来源映射及诊断；失败保留源，不制造零表达式。领域优先用例中，Formula 是临时编辑候选，宿主将解释结果交领域校验并提交领域定义，不能自行新增持续同步的双源。

Formula 值可表达合法但不完整的记法，例如空槽和未完成分组。文档是否接受这种内容由用例决定，不由“能否求值”一概限制。选区、本地历史和输入法组合状态不是持久公式的必需内容；尤其平台输入法状态归前端。

## 3. 内部模块

| 模块 | 职责 | 内部依赖 |
|---|---|---|
| FormulaNotation | 不可变记法值、节点分类、结构位置、合法性 | 无 |
| FormulaEditing | 结构编辑及位置重映射 | Notation |
| FormulaInterpretation | 记法到 Expr/Condition、来源映射、作用域诊断 | Notation、MathSemantics |

可先采用单 target，以实际链接隔离需要决定是否分三个 target。只用记法的消费者应能避免算法/平台传递依赖；不再有本包内的 Layout 或 PlatformUI target。

## 4. 五组公开操作

| 操作 | 输入 | 输出 | 拒绝/消费者责任 |
|---|---|---|---|
| `construct` / `validate` | typed 节点、受支持书写片段或完整 Formula | 不可变 Formula、结构诊断与完整性 | 非法结构拒绝；合法空槽标 incomplete，不自动填值 |
| `inspect` | Formula 与绑定该值依据的结构位置 | 节点角色、子结构、逻辑相邻位置、可编辑槽位 | 过期/越界位置拒绝；不返回屏幕框 |
| `applyEdit` | Formula、结构操作、选区与原值依据 | 新 Formula、选区映射、变化摘要或 noChange | 原子返回；不支持/过期不部分修改 |
| `interpret` | Formula、显式作用域、预期结果种类与解释政策 | 分型 Expr/Condition 候选，或 incomplete/ambiguous/unsupported；来源映射、声明提议及诊断 | 不能丢掉歧义后猜测数学含义；不把条件转数值 |
| `projectNotation` | 受支持 Expr 或 Condition、符号命名环境、记法政策 | 对应种类的记法候选及损失/不支持说明 | 不承诺恢复原始书写，也不自动成为作者内容 |

解析字符串只能作为 construct 的有限输入适配，需声明语法子集；首期不承诺完整 LaTeX。序列化字节和文档格式另由存储适配设计，不能把显示字符串当无损存储。

## 5. 编辑输入、位置及原子性

首期操作包括插入/替换片段、删除范围、填充槽位及结构选择调整。每个操作明确选择删除的是节点、槽位内容还是分组边界，不靠平台退格键语义猜测。

结构位置绑定源 Formula 值依据，节点局部键不是文档 EntityID。编辑返回旧到新位置的显式映射；无法映射的选区报告失效，由前端选择新的合法位置，不暗中复用旧路径。重放操作必须重新验证原值依据。

applyEdit 是纯变换，不持有文档仓库。宿主可保留局部候选历史，或通过 Document 会话发布候选；不能让 Formula 再拥有一份隐藏全局撤销栈。局部撤销恢复候选并重新发布预览，最终一次真实提交才进入文档历史。

输入法组合由 FormulaUI 管理，何时转换成结构操作由前端定义。不能把尚未完成的组合字节当作最终符号反复提交。多人编辑、自动位置合并、跨版本 patch 不是首期承诺。

## 6. 解释、声明与来源

`x+1` 可解释为含已声明自由符号引用的表达式；缺少数值赋值不是结构错误。当前首片只接受显式 `SymbolScope` 中唯一匹配的声明：未找到报告 unresolved，多项匹配报告 ambiguous，不按名称选择第一个。名称相同而绑定不同不能合并。允许提出自由声明是尚未实现的另一项解释政策。

MathSemantics 的最小 scope 为不可变扁平声明集合；ScopeIdentity 在追加声明时保持不变，ScopeBasis 随声明集合变化。声明身份与显示名分离，重复引用同一声明时产生相同 Symbol 身份；不同 scope 的同名声明不相等。当前 `interpret(as:in:)` 要求显式 `.expression` 或 `.condition`，只实现 strict policy。自由声明提议、宿主原子提交及跨重建身份策略仍待单独设计，本首片不创建或修改 scope。

对于函数调用、隐式乘法、上下标等，解释规则必须显式：下标可能是名称一部分而非索引；上标不一定是幂；`f(x)` 不由 UI 根据外观认定是函数调用。内建 `sin`/`cos` 必须由明确的结构 token 与语义政策识别，不能把任意 `f(x)` 当可调用函数。无足够上下文时返回 ambiguous，不试图替领域做选择。

来源映射允许一对多、多对一和生成节点；不能假定 Expr 每个节点都对应一个连续字符串区间。诊断定位到原 Formula 的结构位置，并携带源依据。作用域变化使解释结果需要重检，但不改源书写内容。

## 7. 支持矩阵及未知内容

| 内容 | 书写/编辑候选范围 | 语义解释 |
|---|---|---|
| 数字、标识符、分组、四则 | 首批 | 对应现有 MathSemantics；绑定明确 |
| 分数与整数次幂 | 首批结构编辑 | 分母/指数完整且支持时解释，除零结构与计算未定义分别处理 |
| 空槽、未完成分组 | 可保存为明确 incomplete 值 | 不伪装完整 Expr |
| π、平方根、sin/cos、有限条件 | 第 29 轮逐项补充 typed 书写候选 | 对应 MathSemantics 节点候选；歧义/不完整/下游不支持分别报告 |
| 矩阵、分段、一般函数调用 | 矩阵与分段结构候选见 §17；节点、行格身份与结构编辑契约仍属暂定；一般函数调用不在首期 | 不因 sin/cos 内建节点而获得通用调用语义；cases 的语义解释尚未验证 |
| 未知扩展 | 有界不透明片段或明确拒绝 | 不支持内部解释/编辑；整段保留或替换需显式操作 |

输入深度、节点数、片段大小与变换增长有预算。未知载荷能保留不等于能无损转换成文本、Expr 或可编辑 Word 公式。

projectNotation 对受支持的 Expr 或 Condition 分别生成一种书写形式，不恢复原空白、分组或作者选择。round-trip 验收区分字面相同、书写结构相同、声明绑定一致和语义等价。若符号计算结果附带定义域条件，宿主须同时投影并保留这些条件与原 Expr 的关联；单独投影 Expr 不代表条件已进入记法或定义。

## 8. 未来消费者接入

| 消费者 | 从 Formula 接收 | 该消费者负责 |
|---|---|---|
| FormulaUI（独立前端草案） | 只读记法树、结构位置、编辑候选、诊断和来源映射 | 排版、度量、屏幕命中、绘制、输入法和平台事件 |
| Notebook | 作者记法值及解释结果 | 内容位置、引用、提交/保存政策；不直接改内部树 |
| Recognition 适配器 | construct/validate 的结果 | 候选确认及来源；模型迟到结果不得覆盖已提交 Formula |
| 音频/建模/数据领域输入适配 | 受支持 Expr、绑定与诊断 | 单位、定义域、数学角色及领域校验；不从排版猜含义 |
| Symbolic/Numerical 用例 | 经明确解释的数学输入 | 计算和结果条件；算法包不需要直接依赖 Formula |
| Export 组合适配器 | 可遍历记法或显式语义投影 | 输出格式及损失报告；不承诺 Formula 本身生成 DOCX |

FormulaUI 可以依赖 Formula，Formula 不能反向依赖它。Canvas 的公式标签经宿主取得 FormulaUI 的显示产物，不能要求 Canvas 或算法包解析公式。FormulaUI 已有独立草案；其真实排版、输入法与平台行为仍待验证。

## 9. 编辑到文档的接线

```text
read = document.read(committed)
source = notebookAdapter.readFormula(read, object)
position = formulaFrontend.resolvePointerUsingItsLayout(source.basis)
candidate = formula.applyEdit(source.value, position, structuralIntent)
if candidate.rejected: return diagnostic
session.preview(candidate.value) // 宿主适配进 Document，不是 Formula 方法
lowered = formula.interpret(candidate.value, frozenScope, expectedKind, explicitPolicy)
host.offer(lowered, candidate.basis + frozenScope.basis, interpretationTarget)
// 用户提交时，宿主按书写优先或领域优先政策提交；取消不复活旧解释
```

前端旧布局的 position 必须绑定旧 basis，由 applyEdit 拒绝。解析后到提交前作用域发生变化也需重新验证；无法证明合法时报告冲突，不能把旧符号解释用于新作用域。

## 10. 验收规格

状态只描述当前受限 Formula Package slice，不等于完整 Formula 产品能力验收。

| ID | 案例 | 可观察要求 | 首片状态 |
|---|---|---|---|
| F01 | 构造数字、分数及分组 | 结构可检查，不带字体和像素字段 | PARTIAL_PASS：typed structure 编译和嵌套结构用例通过；语义/格式构造未实现 |
| F02 | 旧位置用于新 Formula | stale 拒绝，无部分变更 | PASS：stale basis 用例通过 |
| F03 | 插入/删除后选区 | 映射明确，失效位置不偷偷沿用 | PARTIAL_PASS：单次结构/数字映射覆盖所列 fixtures；未验证组合与长公式 |
| F04 | 同名异声明 | 解释绑定不混淆 | PASS：同一 Formula 在两个显式 scope 中分别绑定同名不同 declaration；semantic Expr 不相等；同 declaration 重复引用身份一致 |
| F05 | 未赋值自由符号 | 合法解释，不要求数值先存在 | PASS：显式 scope 中声明的 `x` 可进入 Expr；不要求数值赋值。未声明名称仍严格 unresolved，不提出新 declaration |
| F06 | 允许新声明政策 | 提议不改全局表，提交时身份一致 | NOT_RUN：宿主/解释交接未实现 |
| F07 | incomplete/ambiguous/unsupported | 状态分开，不填零或猜语义 | PARTIAL_PASS：受限语法已区分 incomplete、ambiguous、unsupported、invalidSyntax 与 constructionFailure，并测试其 source range；完整语言未定义 |
| F08 | 受支持根式或未知节点 | 前者生成相应语义结构；后者明确不支持且不静默丢失 | PARTIAL_PASS：squareRoot lowered；typed pi/sin/cos/Condition 已加入；subscript 与 filled slot 明确 unsupported；opaque extension node 尚不存在 |
| F09 | Expr 到记法再解释 | 验证绑定/语义范围，不冒称文本无损 | NOT_RUN：解释与 codec 未实现 |
| F10 | 作用域改变及异步迟到 | 宿主拒绝不适用结果 | NOT_RUN：宿主事务未实现 |
| F11 | 局部撤销、取消及无变化 | 不自动制造文档历史 | NOT_RUN：Undo/session 未实现 |
| F12 | 识别候选与用户更正 | 输入经校验，迟到不覆盖确认内容 | NOT_RUN：Recognition 接线未实现 |
| F13 | 超深/超大输入 | 预算拒绝，保留原候选 | PASS：有限深度、节点、branch、lexeme、Condition-child 与 canonical-position limits；构造和超限编辑均拒绝，原 Formula/basis 不变；仅覆盖当前 first-stage 上限与 fixtures |
| F14 | 依赖与公共输出 | 无布局、UI、Canvas、Document 或平台类型 | PARTIAL_PASS：Formula → MathSemantics target 编译通过；Formula 不导入 UI/Document/platform；完整应用闭包未验证 |

受限 Formula 语义解释与来源映射首片已实现；当前解释使用显式、扁平的 SymbolScope，并严格要求名称唯一解析。嵌套作用域、自由声明提议及更广记法语义仍未实现。FormulaUI 的布局/输入与真实消费者接线仍需独立验证。

## 11. 未决、迁移及完成范围

§17 收敛了 Formula 的权威边界、位置表示方向、树序与编辑映射语义，以及 matrix/cases 的节点候选。2026-10-10 的编辑、受限解释与严格符号解析首片已落为可编译 Swift 类型；其余仍是 DRAFT 契约，不是已实现事实。尚待决定的内容包括准确 public API 是否适合产品消费者、符号身份的持久化/跨重建政策与嵌套作用域、组合上下标的完整规则、矩阵不完整形状与行列编辑、完整语法与 round-trip 范围。Formula 编辑数字 offset 使用 Unicode scalar；解释器目前只接受有界 ASCII 十进制整数/小数，该适配规则不构成完整数字词法政策。结构损坏、语义未完成、实现不支持必须保持区分。自由符号声明提议与文档原子提交尚未实现或验证。

旧 MathInput/FormulaDisplay 只作为能力参考，平台布局代码不搬入本包。此前同包 Layout/PlatformUI 方案保留在本次工作记录中作为被替代方案，现行设计以本文为准。

第 5 轮形成 Formula 后端基线；第 29 轮只补新节点与条件的解释、投影和来源契约。FormulaUI 的独立前端草案已形成，真实接口及平台效果仍未验证。

## 12. 第 29 轮：书写候选与预期结果种类

Formula 继续保存不可变的**书写结构**。本轮新增受控记法节点：精确常量 `π`、单根号 `√(…)`、内建 `sin(…)`/`cos(…)`、六种实数比较、有限合取，以及明确书写的 `isDefined(…)` 条件。它们是独立的结构节点或有明确语法子集的输入适配结果，不能靠任意字符串函数名绕过 MathSemantics 节点检查。根号槽为空、`sin(` 未闭合或比较右侧空缺，可作为合法但 incomplete 的 Formula；不得解释成零或空条件。

`interpret` 请求必须声明预期结果为 **Expr** 或 **Condition**，回执按种类分型。预期 Expr 时，比较或合取不能隐式转换为 0/1；预期 Condition 时，普通 Expr 不能凭“非零视作真”取得条件资格。一个完整 Formula 的书写结构合法，只证明它可以被编辑和保存，不保证解释成功、数学上有定义、数值后端支持或适合目标消费。

同一等号形状在不同用例里可能表示数学比较、函数定义头或编辑命令。Formula 在“条件槽”可将 `x=1` 解释为 eq Condition；在 FunctionDefinitions 的函数编辑用例中，宿主负责区分参数签名、分量 Expr 和条件槽，不要求 Formula 将 `f(x)=x²` 整体猜成函数对象。若未提供预期种类或上下文仍允许多个合法解释，应返回 ambiguous，并带各候选涉及的结构位置，不能选择第一个解析成功者。

## 13. 新节点的解释规则与来源

| 书写输入 | 语义候选 | 必须保留的区别 |
|---|---|---|
| 结构化 `π` 或受控 `\pi` 适配 | MathSemantics 的精确 `pi` 常量 | 不替换为小数字面量；普通字母 `pi` 可是符号名，按作用域/政策解释或报歧义 |
| `√e` | 实数主根 `sqrt(e)` | radicand 必须完整且为 Expr；高次根不因外形相似自动支持 |
| `sin(e)`、`cos(e)` | 内建实数弧度节点 | token 必须明确；同名用户符号冲突报歧义或要求显式区分；一般 `f(e)` 仍不支持 |
| `=`、`≠`、`<`、`≤`、`>`、`≥` | 预期 Condition 时的 typed 比较 | 两侧须是 Expr；式子结构成立不证明条件为真 |
| `a ∧ b` | 有序 `allOf` | 每项须为 Condition，保留顺序及全部来源位置；不在本包短路求值 |
| 显式 `isDefined(e)` token | typed `isDefined` | 不把“解释器能解析 e”误认为 e 在数学输入下有定义 |

若 UI 提供角度模式，Formula 不因该模式修改已保存 `sin`/`cos` 的弧度含义。带度数的输入需要用户可见的明确转换表达式及上游语义支持；当前无单位节点时返回 unsupported/ambiguous，不能悄悄把数字 30 当度数。公式 `√(-1)`、`1/0` 可解释成结构正确而可能数学未定义的 Expr；Formula 不在构造或解释时以数值失败拒绝它们。非法记法结构、语义类型错误、数学未定义和后端 unsupported 分别报告。

来源映射覆盖 Expr/Condition 的每个可归因节点、操作符和操作数，包括仅在条件里出现的符号。一个记法节点可生成多个语义节点，多个书写节点可对应同一个语义节点；生成节点须标明无直接连续字串来源并关联其父来源。解释回执固定 Formula 值、作用域声明身份、预期种类与政策依据。作用域改变后旧解释不自动适用，新结果须重新解释或由宿主按目标规则验证。

## 14. 编辑、投影与领域交接

`applyEdit` 对新增节点仍只做结构变换：填根号槽、补三角参数、替换比较操作符、增删合取项都要返回原子的新 Formula 和结构位置映射。合法但 incomplete 的编辑候选由 Formula 保留；是否允许它成为 Notebook 作者内容由宿主决定，不能据此改写已提交 FunctionDefinitions 的 Expr 或 Condition。输入法、布局、屏幕命中及可访问性继续归 [FormulaUI](../FormulaUI/Design.md)，后端诊断提供结构位置而不提供像素框或界面文案。

`projectNotation` 可分别投影受支持 Expr 与 Condition，并返回记法候选、符号命名依据及损失报告。空 `allOf` 应标为“无附加条件”，不得造一个 MathSemantics 尚未定义的布尔常量或把空白当完整函数证明。投影不是原作者源的逆运算：`sqrt(x*x)` 不自动显示为 `x`，`sin(pi)` 不自动变 `0`；同名符号需按稳定声明身份选用不冲突的书写方案，无法做到时明确拒绝无歧义投影。

对于 FunctionDefinitions，宿主分别取得参数声明槽、分量 Expr 槽、共同 Condition 槽与局部分量 Condition 槽的解释结果，再交给函数包校验，最后由 Document 一次提交。Formula 不自建函数 Entity、参数域或 CAS 证明。若只是编辑某分量而其他条件未改，宿主仍要带原条件形成完整候选定义；不能只提交新 Expr。符号计算给出“新 Expr + 必要条件”时，Formula 可分别投影两者，是否接受及如何关联由函数/领域用例决定。

Notebook 的作者公式可以保留完整记法和解释失败状态；同一函数的 Notebook 嵌入只引用函数身份及自身展示配置，不因投影生成第二套可写数学定义。Recognition 可提供不完整或有歧义的 Formula 候选，须由宿主确认后才变作者内容。音频、建模、数据界面可借前端包编辑表达式，但其时间映射、拓扑、列绑定与质量要求分别归对应领域，Formula 不从书写外观推断。

保存与导出时，领域 codec 对记法节点、符号绑定和来源映射提出稳定编码要求；旧 codec 不理解新节点时，按明确策略拒绝编辑/导出或不透明保留，不能降成显示字符串后声称无损。可编辑公式导出还须说明 Condition 是否作为可编辑语义保留；只输出排版图像不是等价的函数定义。

## 15. 新增行为规格

F15–F32 的完整规格仍未全部验收。本轮只更新已有实现和测试直接覆盖的行为；未覆盖的投影、设备输入、函数定义交接、存储/导出与实际消费者行为继续标为 `NOT_RUN`。即使标为 `PASS`，也不代表真实字体输入、数值求值或全格式兼容通过。

| ID | 输入/控制顺序 | 可观察断言 | 当前证据 |
|---|---|---|
| F15 | 结构化 π 与精确常量投影 | 解释为 MathSemantics pi；不转小数，投影不冒充原作者书写 | PARTIAL_PASS：typed π 解释为精确 `.pi`；未实现 projection |
| F16 | 作用域有名为 `pi` 的符号，输入普通字母 pi | 按明确政策绑定或报歧义；不因拼写自动覆盖符号身份 | PASS：普通 `.symbol("pi")` 只按 scope 解析；typed `.pi` 独立解释 |
| F17 | `√2`、`√□`、`√(-1)` | 分别为完整 Expr、incomplete、结构合法且可能数学未定义；不混成解析错误 | PASS：`sqrt(2)` 与 `sqrt(-1)` 保持 Expr 结构；empty radicand slot 返回 incomplete；不做求值 |
| F18 | `sin(x)`、`cos(π)`、一般 `f(x)` | 前二者使用受控内建节点；后者不被私建为通用调用 | PASS：显式 `.sine`/`.cosine` 成为 finite Expr cases；声明过 `f` 的 `f(x)` 保持 ambiguous |
| F19 | UI 角度模式切换后解释同一 `sin(30)` | 已保存语义仍为弧度；度数要求显式转换或明确拒绝 | NOT_RUN：无 UI 角度模式或数值解释 |
| F20 | `x=1` 分别送入 Expr 槽与 Condition 槽 | 按预期种类返回拒绝/比较条件，不把 eq 当数值 | PASS：显式 kind；Expr 请求对 typed Condition 返回 typeMismatch，Condition 请求接受 typed comparison |
| F21 | `f(x)=x²` 未声明用例，另在函数编辑用例拆槽 | 前者歧义或不支持；后者由宿主组合签名和 Expr，不由 Formula 创建函数 | PARTIAL_PASS：typed `.symbol("f")` + group 仍 ambiguous；函数编辑分槽未验证 |
| F22 | 六种比较、`a∧b` 及 `isDefined(e)` | 生成对应 typed Condition，顺序与全部操作数来源保留 | PASS：六种 operator、ordered allOf、isDefined 和 Formula source paths 均有测试；没有 truth evaluation |
| F23 | `x < □` 与空合取 | 前者 incomplete；后者只表示无附加限制，不声称主 Expr 全域有定义 | PASS：比较右侧空槽返回 incomplete；空 `.allOf([])` 原样保留 |
| F24 | 除法记法 `1/0` 与 typed 有理常量节点“分母=0” | 前者可为结构正确 Expr、求值另判 undefined；后者结构/语义拒绝 | PASS：Formula fraction 与 MathSemantics divide 结构可构造；`ExactNumber(1/0)` 仍拒绝 |
| F25 | 条件里才出现的符号 z，作用域随后改变 | 来源与依赖含 z；旧解释依据失效，不沿用名字重绑 | PASS：Condition.symbols 与 source map 含 z；scope basis 改变后结果/映射 stale |
| F26 | 根式/条件节点编辑后，旧结构位置用于新 Formula | 位置映射或 stale 拒绝，无部分编辑或错误光标继承 | PASS（typed branches）：sine/cosine、comparison、allOf、isDefined 覆盖 branch-local / cross-branch edit、wrapper preservation/deletion、surviving path rebase、deleted interior invalidation、caret collapse 与 stale basis rejection；不支持跨多次 mapping composition |
| F27 | 将带 `x≠0` 的变换投影并接受 | Expr 与条件分别可见，由函数用例原子提交；只提交 Expr 被拒 | NOT_RUN：无 projectNotation 或宿主提交 |
| F28 | 投影 `sqrt(x*x)` 与同名异身份符号 | 不自动化简；无法无歧义命名时报告损失/拒绝 | NOT_RUN：未实现投影 |
| F29 | Notebook 保存 incomplete Formula；函数编辑同样输入 | 前者按内容政策可保存，后者不替换已提交函数定义 | NOT_RUN：无 Document/Notebook 集成 |
| F30 | 识别候选迟到，用户已更正条件 | 旧候选不覆盖新作者内容；Formula 不自行提交文档 | NOT_RUN：无 Recognition/host session 集成 |
| F31 | 新节点经旧 codec/导出目标处理 | 不理解则明确拒绝或按已声明不透明策略保留，不宣称显示文本无损 | NOT_RUN：无 codec/export |
| F32 | 公共签名与依赖审计 | Formula 只依赖 MathSemantics，无布局、像素、Canvas、Document、设备或 UI 类型 | PASS：Formula target build/tests 通过且无 FormulaUI/Document/platform import；此前 FormulaUI exhaustive layout gap 已由 FormulaUI consumer-alignment 首片关闭 |

## 16. 接口实验与未决项

§17 已给出位置、编辑回执和 container 结构的暂定契约；仍需实验确定节点编码、内建 token 与同名符号的消歧形式、typed 解释结果的可编译签名、Condition 与函数定义分槽的存储往返，以及受控字符串子语法。未知节点保留、完整编辑、语义解释和可编辑导出须分别声明能力，不能由一项成功推断其余成功。

第 29 轮只完成 Formula 包的行为草案修订。下一轮可逐包复核 Persistence 的新 Expr/Condition codec 与保存边界；前端 FormulaUI 的实际排版和输入行为仍需独立验证，不进入本后端包。

## 17. Formula 结构编辑架构收敛（DRAFT）

本节依据[Formula 输入算法源码研究](../../03-Validation/Formula-Input-Algorithms-Research.md)、历史失败与旧格式审计结论，以及[Formula Core 可行性报告和隔离探针](../../03-Validation/Formula-Editor-Core-Feasibility.md)收敛为包级契约。这里的“已收敛”仅表示作为本 DRAFT 的稳定设计约束；不改变[架构决策状态表](../../03-Validation/Architecture-Decision-Status.md)中的 D02 状态，也不宣称已实现、编译或通过真实 Package 纵切。Formula 保持纯结构后端，不承担输入会话、平台事件、Document 状态或字体几何。

### 17.1 已收敛的架构原则

1. Formula 是作者记法及纯结构编辑的唯一后端权威；`Formula` 是不可变 typed value。编辑入口接收结构化 intent 并返回候选，不在 Formula 内修改共享树。
2. Formula 不依赖 FormulaUI、Document、Persistence、Canvas、平台 SDK 或像素/字体类型。FormulaUI 通过 Formula 的公开值与少量操作接入；MathSemantics 只接收显式解释请求并返回语义结果。
3. 空槽、明确分组、incomplete 状态和未知 opaque 扩展不能因投影、编辑或“当前没有叶内容”而隐式消失。unsupported 不等于空，不等于语义错误。
4. 位置必须绑定 FormulaBasis 并通过 Formula 校验；不能把屏幕坐标、LaTeX 字符偏移、字形索引或永久节点 ID 当作公式位置权威。
5. 每次内容编辑是原子纯变换，必须返回结果选择/插入位置及可证明的旧到新位置映射；不能证明的映射明确失效，不猜相邻节点。
6. Undo/Redo、输入 session、编辑 proposal 和产品对象 identity 归宿主。Formula 不持有隐藏历史或宿主事务状态。

### 17.2 不可变节点与 branch schema（首片实现状态）

根值在 Swift 实现中直接存为有序 `Formula.content: [FormulaNode]`，不额外包一层公开 sequence node。`FormulaNode` 是不可变递归值：symbol、operation、raw number；fraction 的 numerator/denominator；squareRoot 的 radicand；group 的内容；单一 superscript/subscript 的 base 与 script；slot 内容；以及显式 incomplete marker。空 fraction/root/script/group/slot branch 均可保存，编辑不会自动移除外层结构。

首片实际类型与边界：

| 结构角色 | 当前实现 | 已验证边界 / 未实现 |
|---|---|---|
| root sequence 与词法叶 | `content` 有序数组；symbol/operator/raw number 为 typed enum case | symbol、operator、number lexeme 拒绝空字符串；不解析数学词法或语义 |
| fraction / root | 两个 fraction branch 与一个 squareRoot branch 均为 `[FormulaNode]` | required branch 永远存在；允许空 branch；未实现高次根 |
| scripts | 分开的 superscript / subscript enum case，各有 base 与 script 数组 | 单个节点只表达一种脚标；组合上下标 canonicalization 未实现 |
| explicit group | delimiter enum（括号、方括号、大括号）与内容数组 | 内部编辑保留 wrapper；父层完整节点范围可移除 wrapper；delimiter 扩展和外部 grammar 未冻结 |
| slot | typed role enum 与内容数组；空数组表示 empty slot | fillSlot 只填空 slot，填充后 wrapper/role 保留；不支持在已填 slot 上用 fillSlot 覆写 |
| incomplete | 无附加原因字段的显式 marker | 可保存、可由父 sequence 选中替换；reason vocabulary 与编辑语义未实现 |
| typed semantic notation | `.pi`、`.sine(argument:)`、`.cosine(argument:)`、`.condition(FormulaConditionNode)`；comparison operator 为 finite enum，`allOf` 子项必须是 typed condition node | 只由明确 case 解释；不从 `symbol("pi")`、`symbol("sin")` 或 `operation("sin")` 推断；empty built-in argument/condition operand 可表示 incomplete |
| opaque extension | **未实现** | 首片没有 opaque node 或其内部位置/保留契约 |

这些 Swift 名称和 delimiter/role cases 是首片的暂定 public surface，不构成 wire schema 冻结。Formula 首片位于既有 `02-Packages/Formula` 目录，没有新增逻辑 Package；该 Package 当前只有 `Formula` library target 和测试 target，且没有 UI、Document 或平台 SDK 依赖。语义解释首片现由该 `Formula` target 直接依赖 MathSemantics；MathSemantics 不反向依赖 Formula。

### 17.3 FormulaBasis、位置、tree order 与 selection

**FormulaBasis** 是不透明、非持久化的值依据，用于判定位置和编辑是否针对同一个不可变 Formula 快照；它不是 Document revision、formula object ID 或时间戳。当前实现用隐藏 UUID token 比较 basis：每个新构造 Formula 获得新 token；内容变化生成新 token；无内容变化沿用旧 token。该机制已通过编译与 stale 用例，但 token 生成策略仍可调整，不代表持久标识。

**FormulaPosition** 当前为 `FormulaBasis + FormulaAddress`；地址由 typed path component 和 terminal location 构成。root sequence path 为空；branch path 使用 item index 与 fraction/root/group/script/slot 及 typed semantic notation branch 名交替。末端为 sequence gap 或 raw-number 内部 leaf offset。Formula 通过 `position(at:)` 按真实树验证并规范化地址，不能靠手工构造 basis 直接生成 position。Matrix/Cases 尚未实现。没有把 probe 的 node ID、Point、zipper 或内部 mapping table 直接升为 API；公开 `FormulaPositionMapping` 是按 DRAFT 契约重新设计的类型。

Formula 定义的树序已在首片实现：root/branch sequence 按 child 顺序；fraction 为 numerator 后 denominator；root 为 radicand；脚标为 base 后 script；group/slot 顺其内容。所有 sequence gap、空 slot gap 与 raw number 的内部 Unicode scalar boundary 是可验证的编辑位置；数字叶首尾统一由其所在 sequence 的前后 gap 表示。`position(at:)` 接受传入的数字叶 offset 0/末尾并将其规范化到对应 sequence gap，因此 FormulaPosition 不会保留第二个数字边缘身份。父 sequence gap 与 branch 内首末 gap仍是不同结构位置。一个 canonical tree order 同时供左右导航、selection normalization、vertical target 候选与 edit mapping 使用。新增的 `logicalPositions()` 由 Formula 按该顺序一次返回当前 basis 绑定的 canonical positions；它与逐次 `logicalNeighbor(.right)` walk 在空式、数字、分数、根式/slot、group、上下标和嵌套结构 fixtures 中逐项一致，每个返回项也通过当前 Formula 的位置验证。此 public 名称和数组容器是当前实现、仍属 DRAFT，不冻结最终 API 形状。该 offset 单位已作为首片实现事实，但数字语法、组合字符与本地化数字策略仍未冻结。

**Selection** 保留原始 anchor/focus 方向；`normalize(_:)` 根据同一 canonical tree order 返回 lower/upper 与方向。跨父节点编辑会递归裁剪相交 branch：局部 branch 内容被部分选中时保留 fraction/root/script/group/slot 壳；父 sequence 的前后 gap 完整包住结构节点时移除该节点；slot 内容清空仍保留 slot。当前没有 Matrix/Cases 类型。数字边缘只能通过 sequence gap 参与 selection；传入的 edge leaf offset 会在位置创建时归并到该 gap。

### 17.4 Edit intent、结果、映射与失败

公开能力保持少量入口：首片实际有 `Formula(content:)` typed value 构造/基本验证、`position(at:)`、`normalize(_:)`、`logicalPositions()`、`logicalNeighbor(of:direction:)`、`verticalTarget(from:direction:)` 和 `apply(_:)`。`FormulaEdit` 只承载 insert/replace/delete/fillSlot；`FormulaEditResult` 返回 Formula、caret 与单次 `FormulaPositionMapping`。键盘键值、触控点、IMEs、session/proposal ID 不进入 Formula API。`inspect` 的通用结构查询、`interpret` 与 `projectNotation` 尚未实现。

`apply(_:)` 的 intent 范围是插入/替换 Formula fragment、删除 Formula selection、填充空 slot；没有 container row/cell 类型或 intent。内容改变产生新 Formula basis；无内容变化保留原 Formula/basis。编辑过程在递归重建时生成存活位置映射。selection 的两个端点映到结果 caret；被删除内容内部的其他位置返回 unmapped；未选中且存活的 sequence gap / number boundary 按新 path、gap、offset 映射。`FormulaPositionMapping.map` 对源 basis 不符、删除或无法证明的地址返回 nil，不合成映射链。Swift 名称仍为 DRAFT API。

映射规则：位置 path 仅在本次递归重建中按存活结构重写；前置 sibling 删除可重基祖先/后代 path；数字局部编辑可映射未删除字符边界。所有映射目标在结果 Formula 中规范化，数字内部边界若因编辑落到词面首尾则映射到所属 sequence gap。selection endpoints 收缩到结果 caret，已删除子树内部的其他位置 unmapped。当前 mapping 是本次 edit 的稀疏地址表；不支持 composition。局部编辑/映射用有限 fixtures 验证，未做长公式性能与全树性质验证。

失败分类当前由 `FormulaError` 表示：basis 不匹配为 `staleBasis`；构造词面错误或路径/边界非法为 `invalidNotation` / `invalidPosition`；有效位置上的不受支持操作为 `unsupported`；超限为独立 `resourceLimitExceeded(limit, maximum, observedAtLeast)`。任何抛错都不返回部分结果，Formula 本身不可变。Formula 不负责 stale 后重定位；宿主/FormulaUI 必须获取新位置。第一阶段默认预算、构造不变量、超限编辑原子性及其证据见 §18.8。

### 17.5 逻辑左右与结构垂直目标

左右由 Formula 的 canonical tree order 移动，不读 LayoutPlan、不查看 x 坐标；数字只暴露内部 scalar boundary，首尾使用相邻 sequence gap。视觉重合的外层 gap 与 branch gap仍是不同逻辑 stop。垂直查询当前覆盖 fraction numerator ↕ denominator、superscript base ↕ script、subscript base ↕ script，并只返回 canonical Formula positions；不选择视觉最近 stop。Matrix/Cases 纵向候选尚未实现。FormulaUI 仍需根据 LayoutPlan 与 transient preferred-x 从候选 positions 中作视觉选择。

以上分支关系在有限人工 fixtures 上有算法探针证据；组合脚标、部分结构、混合 direction、cases otherwise 和所有节点 tree order 的完整覆盖仍为 **UNVERIFIED**。

### 17.6 matrix、cases 与局部身份

Formula 使用独立结构节点，不把 LaTeX 环境字符串或扁平 delimiter 当可编辑权威。

| 节点候选 | 结构内容 | identity / 编辑约束 |
|---|---|---|
| Matrix | 有序 Matrix rows；每行有 row key；每个 cell 有 cell key 与 Formula sequence | row/cell key 仅在所属 Formula 容器内标识结构槽，不是 Document EntityID；改 cell 内容保留 key。普通跨 cell selection 保留 matrix shape/key；行列插入/删除使用显式结构 intent |
| Cases | 有序 rows；每行有 row key、value sequence、condition sequence 或明确 otherwise marker | value 与 condition 独立保留；内容编辑保留 row key。普通跨行 selection 不展开为字符串；增删 row 使用显式结构 intent |

这些节点在隔离 probe 中分别验证过 cell/row 内容命中、row-major 遍历、跨 cell/cases 范围编辑时保留已建模 identity 与 shape；probe 没验证矩阵 row identity、矩形/不完整 shape 约束、行列插删/reorder、identity 在复制/导入后的重建政策、otherwise 的语义 lowering，也未证明上述候选 schema 与现有 MathSemantics/持久化兼容。上述未验证项目不得写成已完成支持。

### 17.7 原始数字与 incomplete number

number leaf 保留 exact author lexeme，不在编辑、显示、保存或解释入口静默重写为规范数字。FormulaPosition 的 leaf offset 仅表示词法叶内部边界，单位是 Unicode scalar；它不是 UTF-8 byte、glyph index 或 LaTeX offset。首尾 caret 属于相邻 sequence gap。数字内部输入数字会更新原始词面；数字边缘输入通过 sequence gap 插入 Formula sibling，因此输入数字会产生相邻 number nodes，不会自动合并词面。删除数字字符后即使暂时留下不完整词面，也保留词面和结构状态；本轮测试覆盖了部分数字删除，尚不定义完整 number grammar。

**UNVERIFIED：**本地化小数分隔符、前导符号、指数、分组分隔符和精确数值分类；哪些词面前缀被标为 incomplete 还是 invalid；相邻 number nodes 的数学含义及是否需要后续合并/拆分；Unicode scalar 边界如何与组合字符、用户可见字素及平台输入行为协作。实现前由词法契约定义合法边界和状态，不能通过 NumberFormatter 推导作者原文。

### 17.8 Host、语义与交换边界

Formula 只接收 FormulaBasis、合法结构位置/selection 和 typed edit intent，返回纯候选与映射。proposal identity、session/object identity、递增序号、accept/reject、外部更新、关闭、内容历史和 IME 生命周期由宿主/FormulaUI 协议承担，具体契约见 [FormulaUI §17](../FormulaUI/Design.md)。Formula 不依赖或保存这些会话字段。

Package 间运行时交换 Formula typed value。持久化/外部文本交换的首选候选为**显式 eMathica LaTeX-like**，但本轮不冻结 grammar/version tags；标准 LaTeX 仅作为声明支持/损失范围的 import/export profile；tagged JSON 作为结构对照或有明确需求的消费者方案。codec 是交换边界，不是编辑树；Formula 不通过 stringify/parse 循环维护运行状态。具体 codec owner、unknown-version 重存与跨语言兼容仍为 **UNVERIFIED**，不新增 Package，也不以旧多字符串字段并列作权威。

### 17.9 首个受限实现与 UNVERIFIED 清单

首个 Formula 后端纵切已在既有 `02-Packages/Formula` Package 中实现：不可变 root sequence；symbol/operator/raw number；fraction、square root、explicit group、单一上标/下标、slot/incomplete；opaque basis + typed path/gap/leaf offset；canonical tree order 与 selection normalization；insert/replace/delete/fill empty slot；单次 edit-produced position mapping；stale/invalid/unsupported 原子拒绝；logical left/right 与结构垂直 branch target。其后新增显式 pi、sine、cosine 与独立 Condition notation 分支；typed branch 可寻址、可局部编辑且保留条件子项约束。数字叶首尾 offset 在 `position(at:)` 规范化为 sequence gap；左右导航、垂直候选、selection、mapping 与新增只读 `logicalPositions()` traversal 均只处理 canonical positions。当前 Formula Package 59 项测试通过，并加入有界资源与超限拒绝验证。

Formula 后端首片不包含键盘/IME、Matrix/Cases、opaque extension、codec、Document/history/host transaction 或跨多次 mapping composition。Formula Package 当前唯一产品依赖为 MathSemantics。此前 FormulaUI exhaustive layout 缺失已由 FormulaUI 自身补齐，并在 NotebookUI consumer slice 中验证 proposal、host accept/reject、mapping 和 relayout；这不扩展 Formula canonical contract。其他逻辑 Package 的依赖仍未全部验证。

仍须保持 **UNVERIFIED**：public signatures 是否适合产品消费者；FormulaBasis 生成策略是否需跨快照传递；组合上下标与其 tree order；opaque extension 的存储/编辑/映射；Matrix/Cases 类型与身份；number grammar、空词面、相邻 number nodes 的语义及后续合并/拆分政策，以及 Unicode/localized-number 语义（offset 单位当前为 Unicode scalar）；mapping composition 与全位置地址表在真实产品数据上的成本；Formula→FormulaUI LayoutPlan 实接；持久 codec 迁移；真实宿主事务与 Document Undo grouping；六平台键盘、触摸、读屏与字体行为。当前默认预算是否适配真实产品公式分布、其他平台/优化构建上的栈余量及大规模性能仍未验证。编辑首片与 interpretation 首片测试仅证明有限结构、来源映射和失败分类，不替代真实消费者纵切或设备验证。

### 17.10 Formula → MathSemantics interpretation first slice（DRAFT，2026-10-10）

**`MATH_SEMANTICS_CONDITION_FIRST_SLICE_READY` 已达到。** `Formula` target 继续直接依赖 `MathSemantics`，未拆独立 interpretation target；依赖方向仍为 `Formula → MathSemantics`。MathSemantics 不反向依赖 Formula，也不导入 FormulaUI/Document/platform。

解释入口为 `Formula.interpret(as:in:)`，调用方必须指定 `.expression` 或 `.condition`。Expr 语法仍采用受限优先级：`+/-` 低于 `*/`、同级左结合，operand 位置的 `+/-` 为 unary，explicit group 控制优先级；fraction、squareRoot、superscript 分别形成 divide、sqrt、power 结构。`.pi` 是精确常量；sine/cosine 记法节点及明确的 tangent/exponential/natural-log/absolute-value application template 解释为 typed MathSemantics 节点，三角参数语义为弧度，指数模板表示 `e^x`。普通函数名 symbol 不自动变成内建节点，operation 记法不形成调用。一般 `f(x)` 仍 ambiguous/unsupported。

MathSemantics 的 `Condition` 与 `Expr` 是独立 enum。Condition 支持六种 typed comparison、保序 `allOf([Condition])` 和 `isDefined(Expr)`；空 allOf 原样保留，表示无附加限制。没有 truth evaluation、0/1 coercion、求值或简化。Formula condition 节点本身是显式 typed notation，allOf 的 Formula 子项必须各为 condition case。期望 Expr 时 typed Condition、期望 Condition 时普通 Expr 均返回 `typeMismatch`。

Formula interpretation target 持有 `FormulaSemanticSource`、`FormulaSourceRange` 与 `FormulaSourceMap`。mapping path 覆盖 Expr operands、π/三角 wrapper/argument、comparison operator/lhs/rhs、allOf 子项、isDefined wrapper/expr；每个 range 都使用 canonical FormulaPosition 与 FormulaBasis。comparison operator 当前没有独立文字 offset，source entry 映射到包含 typed operator 的 Formula comparison node range。SourceMap 与结果均绑定 `FormulaBasis + ScopeBasis`；查询或 `isCurrent` 检查任一变化即 stale，不做跨版本重映射。diagnostic 继续带 Formula structural range 与 ScopeBasis。

符号绑定仍是 strict unique lookup；`Expr.symbols` 与 `Condition.symbols` 按结构顺序收集引用并保留重复项，条件中仅出现的符号不会遗漏。失败类别包括 incomplete、ambiguous、unresolved、unsupported、invalidSyntax、constructionFailure 与 typeMismatch；不把数学可能未定义当构造失败。`1/0`、`sqrt(-1)` 保留结构，`ExactNumber(1/0)` 仍拒绝。

**当前限制：**scope 身份只在内存值生命周期内稳定，scope 是 flat list，不含 binder/function parameter/free declaration proposal。任意函数调用、FunctionDefinitions、truth evaluation、单位/角度转换、projectNotation、codec 与持久化未实现。FormulaUI 没有修改；本轮构建检查发现其 `LayoutPlan.measureNode` switch 未覆盖新增 `.pi`、`.sine`、`.cosine`、`.condition`，因此 FormulaUI Package 尚不能与新 Formula enum 一起编译。首个 Formula Package slice 达到 `FORMULA_TYPED_EXPR_CONDITION_INTERPRETATION_FIRST_SLICE_READY`；该状态只覆盖 Formula Package 本身，不代表 FormulaUI 集成就绪。

历史首片验证：MathSemantics 独立 Package `swift test` 通过 17 项；Formula Package 通过 59 项；FormulaUI core/Apple suites 分别通过 37/8 项；NotebookUI consumer suite 通过 14 项。覆盖 exact pi、typed sin/cos、六种比较、ordered/empty allOf、isDefined、condition-only symbols、source mapping、Expr/Condition type mismatch、undefined mathematical structure、Formula/Scope stale、Formula resource budget 与跨 Package 的编辑确认路径。M1 不验证完整 MathSemantics DRAFT；本 slice 不实现求值、通用调用、FunctionDefinitions 或完整语法。

## 18. 第一阶段 canonical contract freeze（DRAFT，2026-10-10）

本节收敛第一阶段 Formula **节点集合及其结构行为**。`FIRST_STAGE_CANONICAL` 表示下表所列节点具备明确的 Formula Package 契约；不是持久化 schema、ABI 或所有产品消费者已集成的冻结。类型和方法拼写仍为 DRAFT。

### 18.1 Canonical / deferred 集合

`FIRST_STAGE_CANONICAL`：symbol、legacy operation、typedOperation、number、pi、fraction、squareRoot、group、superscript、subscript、slot、incomplete、sine、cosine、typed FormulaTemplate families, and typed Condition comparison/allOf/isDefined. The 2026-10-14 MathKeyboard structural-input slice adds the finite editable template families described in §18.9; earlier “Matrix/Cases deferred” statements describe the pre-slice snapshot and are superseded for these fixed-shape templates.

`DEFERRED`：combined superscript + subscript canonical node、opaque/future-extension node、arbitrary user-defined function/registry semantics, mutable matrix dimensions, and insert/remove row/case topology commands. Fixed-shape matrix/cases and named function templates are represented and editable by branch content; they do not imply general evaluation or a frozen public API. Future topology changes must preserve construction, position/edit mapping, serialization, consumer handling, and explicit semantic-unsupported behavior.

### 18.2 Node capability matrix

表中每个能力栏只使用四种状态：`SUPPORTED`、`EXPLICIT_UNSUPPORTED`、`INCOMPLETE_ALLOWED`、`NOT_APPLICABLE`。`validate` 指 `Formula.init(content:)` 和 edit fragment 使用的结构合法性检查，不是数学语义校验；interpretation 按显式 `.expression` / `.condition` request 分类。

| FIRST_STAGE_CANONICAL node | construct | validate | position | traversal | selection | edit mapping | interpretation |
|---|---|---|---|---|---|---|---|
| `.symbol` | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED |
| `.operation` | INCOMPLETE_ALLOWED | INCOMPLETE_ALLOWED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED |
| `.number` | INCOMPLETE_ALLOWED | INCOMPLETE_ALLOWED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | INCOMPLETE_ALLOWED |
| `.pi` | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED |
| `.fraction` | INCOMPLETE_ALLOWED | INCOMPLETE_ALLOWED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | INCOMPLETE_ALLOWED |
| `.squareRoot` | INCOMPLETE_ALLOWED | INCOMPLETE_ALLOWED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | INCOMPLETE_ALLOWED |
| `.group` | INCOMPLETE_ALLOWED | INCOMPLETE_ALLOWED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | INCOMPLETE_ALLOWED |
| `.superscript` | INCOMPLETE_ALLOWED | INCOMPLETE_ALLOWED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | INCOMPLETE_ALLOWED |
| `.subscripted` | INCOMPLETE_ALLOWED | INCOMPLETE_ALLOWED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | EXPLICIT_UNSUPPORTED |
| `.slot` | INCOMPLETE_ALLOWED | INCOMPLETE_ALLOWED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | EXPLICIT_UNSUPPORTED |
| `.incomplete` | INCOMPLETE_ALLOWED | INCOMPLETE_ALLOWED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | INCOMPLETE_ALLOWED |
| `.sine` | INCOMPLETE_ALLOWED | INCOMPLETE_ALLOWED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | INCOMPLETE_ALLOWED |
| `.cosine` | INCOMPLETE_ALLOWED | INCOMPLETE_ALLOWED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | INCOMPLETE_ALLOWED |
| `.condition(.comparison)` | INCOMPLETE_ALLOWED | INCOMPLETE_ALLOWED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED |
| `.condition(.allOf)` | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED |
| `.condition(.isDefined)` | INCOMPLETE_ALLOWED | INCOMPLETE_ALLOWED | SUPPORTED | SUPPORTED | SUPPORTED | SUPPORTED | INCOMPLETE_ALLOWED |

解释表中的 `INCOMPLETE_ALLOWED` 具体表示：空/未完成 branch 会被保留，解释时返回 `.incomplete` 及 Formula source range；不是将其视为完整 Expr/Condition。`.allOf([])` 是合法且保序的空合取，解释为无附加条件。`.slot` 的空内容返回 incomplete，已填 slot 当前明确 unsupported。`.number` 只要求非空 raw lexeme 可存；例如 `1.` 保留为 incomplete，非法词面与超范围数字另报 invalid/construction failure。`.operation` 仅解释有限 `+ - * /` 和首部 unary `+/-`；不能解释的 operation token 明确 unsupported，`sin`/`cos` 的裸 operation spelling 保持 ambiguous。

### 18.3 Position、tree order 与 stale contract

所有 `FormulaPosition` 由 Formula 绑定当前 `FormulaBasis`，只能通过 `position(at:)` 校验地址或从 `logicalPositions()` / 导航 / 编辑结果取得；FormulaPosition 构造器不公开。`position(at:)` 先验证真实 branch，再规范数字叶 offset 0 / 末尾为所属 sequence gap。中间 `leafOffset` 使用 Unicode scalar 边界。`logicalPositions()`、左右导航、selection normalization、垂直候选和 edit mapping 使用同一 canonical tree order。

路径在结构内交替使用 `.item(index)` 与 branch component：现有 fraction/root/group/scripts/slot/sine/cosine/Condition branches，以及 `.templateBranch(FormulaTemplateBranch)`。Template branch order 是 typed kind 的 canonical order；matrix cell 与 case 行保留行列索引。每个 sequence 的位置是 `sequenceGap(0...count)`；raw number 另有内部 `leafOffset`。symbol、operation、typedOperation、pi、incomplete 没有节点内部子位置，只有包含它们的 sequence stops。

树序先访问 sequence gap，再按 child 顺序进入结构 branch；fraction numerator 在 denominator 前；script base 在 script 前；comparison lhs 在 rhs 前；allOf children 按原顺序；isDefined 进入 expression branch。空 branch 仍有合法 gap 0。父 sequence 的 wrapper 前后 gap 与 branch 内部 gap 是不同结构位置，不合并成一个 stop。旧 basis 的 position 用于 `apply` 时返回 stale；mapping 只接受其 source basis，并只返回有证据存活的目标位置。

### 18.4 Selection / edit / mapping contract

`normalize(_:)` 按 canonical tree order 归一化同层、跨 branch、跨祖先位置，同时保留 anchor/focus 方向。局部编辑递归到目标 branch，不因 branch 变空而移除 fraction、root、group、script、slot、sine/cosine 或 Condition wrapper。只有 selection 覆盖 wrapper 所属父 sequence 中节点前后的完整边界时，才删除整个 wrapper。allOf 的 child sequence 只接受 `.condition`，其 edit fragment 若引入非 Condition node 则原子拒绝。

每次 edit 返回新 Formula（无内容变化时保留原 basis）、caret 和单次 `FormulaPositionMapping`。selection endpoints 收缩到结果 caret；仍存活的 sibling/branch position 随祖先及前置 sibling 重建路径；被删除内容内部、非 endpoint 的位置返回 nil，不猜邻居。源 basis 不符也返回 nil；mapping 不组合多次编辑。`FormulaEdit.wrap(selection, using:)` 是单次原子编辑：只接受同一 Formula 序列中非空的连续 range；将选中节点整体移入目标 wrapper branch，保留嵌套节点身份与顺序；数字叶内部选择按 Unicode scalar 边界拆分未选前后缀；空选择、跨 branch / sequence 选择均拒绝且不产生部分修改。宿主通过接受这一个 FormulaEdit 记录一次 undo history entry。Formula fixtures 覆盖分式、根式、group、函数、幂/下标、generic template branch、嵌套内容、部分数字及拒绝路径；Plane host 用键盘分式 intent 验证一次包裹可由一次 undo/redo 撤销与重做。以上不等于所有模板均已完成真实窗口交互验收。

### 18.5 Interpretation policy

Expr request 支持 number、symbol、pi、基础 operation sequence、fraction、squareRoot、group、superscript、sine、cosine，以及明确的内建 tangent/exponential application template。symbol 必须在给定 scope 唯一解析；fraction 是 divide 结构，squareRoot 是 sqrt 结构，typed superscript 在 base 与 exponent 均完整时映射为 power。这个有限记法节点的 superscript 政策**不表示所有数学/排版上标都等于幂**。subscript 是可存、可定位、可编辑和可排版的 canonical notation，但 Expr interpretation 当前返回 `EXPLICIT_UNSUPPORTED`，不猜成索引、名称后缀、tensor component 或变量声明。filled slot 当前 unsupported；empty slot 与 incomplete marker 返回 incomplete。Expr 请求遇到 Condition 返回 type mismatch。

Condition request 支持 typed comparison、ordered allOf 与 isDefined；operand 为空时返回 incomplete。Condition 之外的 Expr-only notation 请求 Condition 会返回 `.typeMismatch / .expectedCondition`；comparison / Condition 请求 Expr 会返回 `.typeMismatch / .expectedExpression`。不使用普通 symbol 或 operation 字符串推断 pi、sin/cos application 或 generic function call，不静默丢弃节点。Expr/Condition 结果与 diagnostics 均带 FormulaBasis、ScopeBasis 及 Formula structural source range；任一 basis 改变后旧结果 stale。

### 18.6 Consumer surface 与内部实现

`CONSUMER_CONTRACT`：不可变 `Formula.content` 与 FIRST_STAGE_CANONICAL `FormulaNode` / `FormulaConditionNode` 值；`FormulaBasis`；typed `FormulaPathComponent`、`FormulaAddress`、`FormulaPosition` 和 `FormulaSelection`；`position(at:)`、`logicalPositions()`、`logicalNeighbor`、`normalize`、`verticalTarget`；`FormulaEdit`、`apply`、`FormulaEditResult` 与 `FormulaPositionMapping.map`；显式 kind 的 `interpret`、result/diagnostic/source-map ranges。FormulaUI/Notebook/Recognition 消费者不得把这些结构路径当持久节点 ID，也不得从像素或语义树构造 FormulaPosition。

`FormulaNode` / `FormulaConditionNode` 是公开 exhaustive enums，因此新增 canonical case 会要求 Swift 消费者显式处理或拒绝该 case；FormulaUI 当前 build gap 是这一兼容成本的实证。保留 typed public cases 是当前消费者读取结构 branch 的最小能力；现阶段没有证据支持通过 visitor/projection 或降低可见性隐藏这些节点。

`IMPLEMENTATION_DETAIL`：递归 branch lookup、ordered-address 构建 helper、rewrite context / 地址映射字典、Expr/Condition parser 的内部状态和临时 parsed values 均为 private/fileprivate，不是上层 API。当前没有名为 `inspect` 的 public method；只读 inspection 通过公开 `Formula.content` 与 typed canonical values 完成，本轮不增加 visitor/projection abstraction。`FormulaError` 的 case 可用于分类；其 String payload 为当前诊断文字，不是稳定机器码。

### 18.7 FormulaUI 后续输入与 Gate

FormulaUI 后续可依赖本节的 canonical node set、branch path、合法 position、tree order、不可变内容、selection normalize、单次 edit/mapping，以及 incomplete / explicit unsupported 分类。FormulaUI 必须逐 case 处理其 renderer/layout 能力，不支持的 node 应诊断或保留，不可删掉内容后声称 layout 成功。历史只读 `swift build` 曾发现 `LayoutPlan.measureNode` 未覆盖 `.pi`、`.sine(argument:)`、`.cosine(argument:)`、`.condition(_)`；该 downstream compatibility gap 已在 2026-10-10 由 FormulaUI consumer alignment 首片关闭。NotebookUI 公式块的后续宿主闭环证据见[NotebookUI Formula consumer slice](../../03-Validation/Notebook-Formula-Consumer-First-Slice.md)。

本轮 Formula Package 的第一阶段 canonical contract 与 bounded-core blockers 已关闭，DRAFT 标注 `FORMULA_FIRST_STAGE_ARCHITECTURE_READY`（限本节节点集合、有限资源预算和 Package 自身证据），未宣称 `FROZEN`。公式权威决策的真实消费者证据现由[NotebookUI Formula consumer slice](../../03-Validation/Notebook-Formula-Consumer-First-Slice.md)补充；整体状态和冻结门槛以[架构决策状态表](../../03-Validation/Architecture-Decision-Status.md)为准。一个消费者纵切不冻结跨消费者 API。Public API/ABI 冻结、持久化 wire schema、任意深度栈安全、mapping composition、可变矩阵/cases 拓扑与通用函数注册仍未关闭。

### 18.8 Resource budget、bounded core 与 stack evidence

`FormulaResourceBudget.firstStage` 是 Formula notation/edit 层的独立 immutable budget。默认上限为：结构深度 **32**；FormulaNode 总数 **16,384**；任一 sequence/branch 的直接 FormulaNode 子项 **256**；raw symbol/operation/number lexeme **4,096 Unicode scalars**；`allOf` Condition 子项 **256**；canonical FormulaPosition 总数 **65,536**。最后一项用于约束 `logicalPositions()` 等数组结果的大小；它不改变 Formula tree 的语义。构造错误返回独立 `resourceLimitExceeded`，包含 limit kind、configured maximum 与 `observedAtLeast`；空/非法词面及错误 typed Condition 仍是 `invalidNotation`。

Formula 的公开构造路径在保存值前，以显式 work stack 检查整个 typed tree；因此成功构造的 Formula snapshot 始终满足 `.firstStage` 预算。编辑先验证输入 fragment，再验证重建结果；若结果超限，`apply` 不返回 Formula、EditResult、position mapping 或新 basis，旧不可变 Formula 保持有效。没有为 `logicalPositions()`、normalize、navigation 或 mapping 增加重复全树 validation；它们依赖构造不变量及当前 FormulaBasis。canonical ordered-position enumeration 已改为迭代 work stack，`position(at:)` 也在过长 typed path 被遍历前拒绝。

边界证据：深度 10 与最大深度 32 的构造/遍历通过；深度 33、100 fixture 在构造阶段按深度预算稳定拒绝。最大深度结构上的 position enumeration、normalize、logical neighbor、insert/mapping，以及 Expr/Condition interpretation fixtures 通过。sequence/Condition-child 256、节点总数 16,384、raw lexeme 4,096 scalars 和 canonical positions 65,536 的 exact-limit 与 limit+1 均有测试。超限 insert、depth-crossing replace、slot fill、allOf growth 与 position-cap edit 均原子拒绝；stale basis 与旧 mapping 测试仍通过。

栈安全只对上述第一阶段上限和当前 macOS Swift Testing 构建范围成立。Formula validation 与 canonical position enumeration 使用迭代遍历，unary sign parsing 也不按符号数递归；编辑重建、position mapping、sequence interpretation 等仍包含递归实现，但已在结构深度 32 fixture 上执行。深度 100 曾在取消递归 position enumeration 后仍触发递归解析栈崩溃，因此初始深度上限收敛到 32；没有宣称任意深度或其他平台栈预算已验证。Formula 词面长度上限为 4,096，但 MathSemantics 的数值 lexeme 与 symbol display-name 上限更小；Formula interpretation 在 ExactNumber parsing / semantic validation 前按 MathSemantics 自身预算拒绝，并映射为明确 resource diagnostic。Formula 预算通过不代表 MathSemantics 预算通过；二者分别保护 notation/edit structure 与 semantic value structure。

### 18.9 MathKeyboard 完整结构化输入纵切（2026-10-14）

本次新增 `FormulaOperator`（有类型的可编辑运算符原子）与 `FormulaTemplateKind` / `FormulaTemplateBranch` / `FormulaTemplateBranchContent`。模板涵盖内建函数应用、带底对数、n 次根、立方根、二项式、固定形状方阵/圆括号矩阵/行列式、分段、二维/三维参数式、向量、上划线、集合构造、幂集、积分/求和/乘积、极限、微分、梯度、幂与量词。每种模板定义 canonical branch order；Formula 对其逐分支验证、预算计数、position traversal、vertical target、edit mapping 与 Codable round-trip。`FormulaTemplate` 解码也通过验证 initializer，拒绝不匹配的 branch list。

显式底对数模板 `.logarithmWithBase` 的语义解释读取 `.lower` 底数与 `.argument` 真数，分别映射到 `Expr.logarithm(base:argument:)` 的左/右来源路径。单参数 `log(x)` 不属于该模板解释，也不推断为自然对数。

共享 application templates `.floor` 与 `.ceiling` 分别解释为 `Expr.floor(argument)` 与 `Expr.ceiling(argument)`；它们保留单一 argument 来源路径。该解释仅表达结构，不推出 SymbolicComputation 的普通导数支持。

共享 application template `.sign` 解释为 `Expr.sign(argument)`，并保留该 argument 的来源路径；符号微分能力由 SymbolicComputation 单独声明。

共享 application templates `.minimum` / `.maximum` 的两个分支 `.component(0)` / `.component(1)` 分别解释为 `Expr.minimum(lhs,rhs)` / `Expr.maximum(lhs,rhs)`，source map 映射到 `.leftOperand` / `.rightOperand`。

共享 application template `.arctangent` 解释为 `Expr.arctangent(argument)` 并保留 argument source path；其结果单位与三角约定相同，为弧度。`.hyperbolicTangent` 解释为 `Expr.hyperbolicTangent(argument)` 并保留 argument source path。

FormulaUI 将新节点转换为保存 shaped-run 的 LayoutPlan，所有模板槽有可见 placeholder、canonical caret stops、结构 region 与嵌套 layout。固定形状矩阵/分段可编辑每个 cell/row slot；二维/三维参数式和积分/求和模板可逐分支编辑，但首轮没有改变行列/分支数的结构命令。矩阵上下导航定位相邻行同一列；普通模板按 canonical branch 顺序提供纵向候选。删除空模板可整体删除 scaffold，selection 覆盖完整结构可沿 Formula 标准 edit 删除；Undo/Redo 仍由宿主 history 处理。Formula 编辑本身不依赖 MathKeyboard、SwiftUI 或 macOS。

解释边界：`typedOperation` 的基础算术仍走既有有限 Expr parser；函数模板只在明确的内建 application template 中解释为其对应 typed Expr。其余模板和集合/逻辑运算可以作为 Formula 结构存储、排版、导航、编辑和序列化，但没有因此增加 CAS / Command / MathSemantics 的通用支持，解释器保留 `.unsupported` / type diagnostic，不静默擦除。Formula `Codable` round-trip 存储 author notation，不序列化 `FormulaBasis`；解码创建新的运行时 basis。该 Codable 能力不是持久化 wire schema 或兼容迁移承诺。

本轮 `swift test` 共 59 项通过。`F13` 在有限 first-stage 预算与边界 fixtures 上更新为 PASS；真实产品公式分布、默认上限充分性、其他构建配置的栈余量、大公式性能和完整 codec/消费者路径仍为 **UNVERIFIED**。该证据关闭 Formula 第一阶段自身 bounded-core blocker，不扩展到 FormulaUI。

## 19. CAS-S07：自然对数与反正切 interpretation

在既有 `.application(FormulaFunction)` 模板中，`.naturalLog` 与 `.arctangent` 现在可在显式 Expr interpretation 请求中降低为 `MathSemantics.Expr.naturalLogarithm` 与 `.arctangent`；source map 保留 unary operand 路径和 Formula/Scope basis。其他函数模板仍按各自解释能力返回 unsupported。该 lowering 只建立结构语义，不判断 `ln` 参数是否为正、不执行求值，也不意味着 integral template 已可解释为 CAS 请求。Formula 编辑/布局能力和节点外观没有因本次语义接线扩展。
