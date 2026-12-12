# 架构边界与设计顺序

状态：现行候选为 26 个 Package，均有详细 DRAFT；15 包是本页前半部分保留的历史工作基线。2026-10-14 已增加受限的 MathSemantics、Sampling、PlaneFeature、SymbolicComputation 与 macOS App 源码纵切；其余能力和完整产品工作流仍按各自设计/验证状态推进。具体接口与 target 未普遍冻结。当前清单见[入口索引](../02-Packages/README.md)与[依赖图](Package-and-Target-Dependencies.md)；旧 v0.4 文档仅作能力参考。

## 1. 本轮固定内容

- 历史首轮不增加或继续拆细 Package；15 不是覆盖全部产品愿景的最终数量承诺。音频、建模、数据分析与函数定义当时的缺口见[产品能力覆盖图](Product-Capability-Coverage.md)，现均已有候选领域包及详细草案；具体算法和产品验收仍未完成。复杂包优先通过内部 target/module 与公开 product 隔离。
- Geometry维持统一geo入口，点/线/圆在包内部组织。
- Document不得反向依赖Notebook或任何Feature；只管理文档结构与状态一致性，不解释数学、绘制或存储。
- Canvas和Sampling的派生结果不取得数学定义权威；结果资格针对消费目标判断。
- Sampling通过它自己声明的窄能力端口取得符号、数值或定义域分析支持，不直接依赖全部计算包。
- 少量公开入口不等于一个万能execute；每种操作保持类型和语义明确的输入输出。

## 1.1 从设计稿进入实现验证的收敛规则

- **逻辑 Package 与物理 SwiftPM Package 分开。** 现有 26 项是领域/产品逻辑边界候选；没有证明独立依赖闭包、平台发布或编译收益前，优先用现有仓库内的 SwiftPM target 表达。`package-map.json` 记录允许源码依赖上限，不宣称已经建立 26 个物理 SwiftPM 包。
- **Integration 留在 Feature 产品边界内。** 跨包适配集中于 Feature 所属的静态 integration target，例如 `PlaneFeatureIntegration`，以明确字段的 `PlaneCapabilities` 组装本产品用例需要的提供者。它是同包内部 target 候选，不新增 Package；禁止 `resolve<T>()`、运行期服务定位器和全局动态注册。Feature 业务代码只编排意图、事务与结果，不成为算法/数学权威。
- **Document 内部先隔离职责，不按风险拆新 Package。** Model、Editing、Results、Capture 是需要分别审视与测试的 subsystem；首期仍以 Model 与 Runtime 两个 target 候选承载，是否把 subsystem 提成额外 target 由可编译依赖图和测试隔离证据决定。
- **Document 公共并发边界已收敛。** 每文档公开写入口 actor-isolated、作者写入串行；快照深度不可变且 `Sendable`；算法持值和资源租约，不持可写文档；结果带来源依据/目标；取消为合作式提示，迟到结果仍检查依据；观察建立无丢事件边界或要求 resync。actor 内耗时工作不得跨 `await` 后直接提交旧候选。actor 内部存储与复制方案仍需 benchmark。
- **只为稳定跨接口身份使用 typed ID。** DocumentID、EntityID、DisplayInstanceID、Notebook BlockID 等不可互换；数学 Symbol ID 归作用域模型。Session/candidate token 只在其寿命范围内稳定。临时数组 index 不包装成持久 UUID，也不把 Swift 类型名直接编码为存储 ID。
- **结果共用语义词汇，不共用万能 Result。** basis 是产生制品时实际读取的输入/配置依据；quality 描述用途条件/误差，不等于成功；partial 说明有效范围；cancelled 描述执行被停止请求影响，不等于数学失败；unsupported 和 unknown 保留差异。各 Package 保持领域专属 result 类型和质量定义。
- **现行契约和历史论证要能一眼区分。** 每包 `Design.md` 的当前契约摘要是规范性入口，带“第 N 轮”的段落仅为历史依据；出现冲突先更新当前摘要及其消费者，再保留历史记录。进入真实实现的 package 再评估独立 `Contract.md` 是否能减少误读；不立即给 26 包各复制一份 contract/acceptance/history，以免形成同步漂移。
- **AST 扩展采用证据门槛。** MathSemantics 当前保留 typed 核心；符号声明和函数调用语义分开。引入通用 user-defined call、binder、matrix、complex 或 extension payload 前，先列真实消费者、结构/序列化规则和未知版本处理。可采用“核心封闭节点 + 显式有界 extension”候选；未验证可往返及各消费者不静默忽略前，不开放任意插件 AST。

现有隔离 Swift 原型分别见 [bytes-based 分区实验](../05-Prototypes/document-partition-prototype/README.md)、[身份实验](../05-Prototypes/document-identity-prototype/README.md)与 [value-based 基础契约实验](../05-Prototypes/document-foundation-prototype/README.md)。它们验证各自列出的局部类型和行为案例，不等同产品实现，也未选定正式运行时表示。真实实现按 Document→Plane、Document→Persistence→Reopen、Numerical→Sampling→结果发布三条纵切推进；阶段见[决策状态表](../03-Validation/Architecture-Decision-Status.md)。

当前 26 包文档还未统一成新的多文件结构。进入真实实现的 Package 前，先让其 `Design.md` 开头给出短的规范性 Contract 摘要，明确当前输入/输出/消费者/失败及未冻结签名；历史轮次清楚标注为 rationale/history。只在单包开始实现时决定是否把 Acceptance 或 Rationale 抽成独立文件，并确保只有一个规范性来源；本清单不声称已完成 26 包文档重组。

## 2. 两个必须准确的表述

### 设计顺序不是依赖链

先设计MathSemantics、再Formula、再Geometry；源码关系是Formula的解释模块和Geometry分别依赖MathSemantics。Geometry不能因为输入来自公式而依赖Formula；产品用例先取得Formula解释出的数学值，再交给Geometry。

### Canvas同时包含持久展示配置与可重建结果

相机、局部样式、标签位置、展示实例和视图关联表达用户意图，可进入文档快照持久化；它们不定义数学对象。采样点、投影几何、命中结构、布局缓存和GPU资源是可重建派生结果。

Canvas定义展示配置的含义；Document通过受控分区持有它们的已提交值。两边不能各保留一份独立可写权威。Canvas不直接写文档文件，Persistence不解释配置的数学含义。

## 3. 历史 15 包基线及首批进度

| Package | 主要输出 | 本轮 |
|---|---|---|
| MathSemantics | 表达式、符号、关系与结构诊断 | 详细接口草案 |
| Formula | 公式值、结构编辑候选及语义转换结果 | 详细接口草案 |
| Geometry | 几何定义、引用、求值与领域诊断 | 详细接口草案 |
| SymbolicComputation | 符号结果、条件与证据 | 五组接口、定义域和完整性契约已细化 |
| NumericalComputation | 数值结果、精度与失败信息 | 四组接口及未来消费者契约已细化 |
| Sampling | 派生样本及来源/质量证据 | 接口、覆盖与质量契约已细化；算法待验证 |
| Document | 不可变读取、候选事务、提交回执与变化 | 详细接口草案，未编译验证 |
| Canvas | 展示配置、投影/命中/绘制状态 | 独立前端显示包，宿主适配后端结果 |
| Persistence | 恢复内容、保存回执与兼容诊断 | 五组入口、codec与发布/恢复契约已细化 |
| Export | 输出制品、进度与失败 | 五组入口、格式损失与固定内容交付已细化 |
| Notebook | 内容结构、引用和文档用例候选 | 独立内容后端，NotebookUI另包待设计 |
| Recognition | 模型候选及依据/兼容信息 | 后端推理契约已细化，未选模型或验证设备 |
| PlaneFeature | 二维用例组合、编辑与跨功能交接 | 前端详细草案，18项验收未执行 |
| SpaceFeature | 三维交互、空间约束与跨功能交接 | DRAFT；已有显式曲面与共享参数空间曲线的 macOS SceneKit 实验性显示纵切，通用后端与交互能力仍待补齐 |
| ProductUI | 通用显示组件、受控意图与宿主回执 | 前端草案；无领域及后端依赖 |

此表只记录首批范围，不是现行清单。后续新增包及现行 26 份设计见[入口索引](../02-Packages/README.md)。OpenMathInk/WriterGlyph/ML 仍按独立项目族设计，不计入 eMathica 产品包。

## 4. 持续约束

Geometry引用采用调用方稳定键；[Identity 原型](../05-Prototypes/document-identity-prototype/README.md)验证了泛型引用与 Document identity target 可组合，[基础契约原型](../05-Prototypes/document-foundation-prototype/README.md)进一步验证了 fixture 领域载荷中的引用提取和复制改写，正式领域接线仍待真实纵切。Document 分区表示比较属 D03：bytes-based 候选 A 与 value-based 候选 B 均有局部原型，正式 runtime representation 未选择。公式记法与数学语义的源/派生政策属 D02；未知载荷保留属 D04；D05 含零半径退化圆候选；Sampling 具体结构及 canonical 算法属 D06。各决策阶段统一见[状态表](../03-Validation/Architecture-Decision-Status.md)。

Document新状态发布与旧结果失去不适用目标资格必须一致。两个视图共享数学状态，展示任务可以先后完成。至少区分数学依据与各视图依据。普通保存读取已提交快照，同目标串行发布，成功确认特定提交；不要求撤销历史跨重开持久化。

## 5. 设计评审与实施的区别

本轮交付可供逐项评审的接口草案及消费路径，不实施整个架构。每个包进入开发前，需要确认首批支持范围、仍影响实现的未决点、一个真实消费者调用以及错误处理。签名可以在编译实验后修订，但不得悄悄改变源状态权威或依赖方向。

现行逐包规则：后端算法包不含前端显示内容；Formula 的布局/平台输入由已形成草案的独立 FormulaUI 承接；Canvas 是独立前端包，不能以 target 隔离替代用户要求的包分离。见[逐包细化进度](../04-History/Package-Design-Progress.md)。

第5轮更新：清单新增 FormulaUI 前端预留项（未详细设计），共16项；Formula后端不再包含布局或平台输入。此修订取代早期固定15个物理包的假设。

第6轮更新：[FormulaUI](../02-Packages/FormulaUI/Design.md)已形成独立前端详细草案，承担排版、命中与平台输入；共16项中9份逐包设计已形成，7项仍待详细设计，均无产品验证结论。

第7轮更新：Persistence详细设计已形成，16项中10份详细草案，6项待设计；格式与文件系统保证未验证。

第8轮更新：Export详细设计已形成；16项中11份详细草案，5项待设计。格式兼容与实际交付均未验证。

第9轮更新：Notebook已细化为内容后端；新增NotebookUI预留项。当前17项，12份详细草案，5项待设计。

第10轮更新：NotebookUI独立前端设计已形成。当前17项，13份详细草案、4项待设计；平台交互均未验证。

第11轮更新：Recognition已形成后端详细设计；当前17项中14份草案、3项待设计。音频/建模/数据领域包仍未完整落位，不能据此宣布全目标完成。

第12轮更新：PlaneFeature详细设计形成，显式依赖FormulaUI；现有17项中15份详细草案、2项待设计。未来领域包缺口仍保留。

第13轮更新：SpaceFeature形成详细草案；当前17项中16份详细草案，ProductUI尚待细化。三维后端、函数与未来领域包的缺口仍需后续设计。

第14轮更新：ProductUI详细草案形成；原17项均有设计文件，但未来领域包与早期契约复核尚未完成。下一步先设计FunctionDefinitions候选，不预建万能MathObjects包。

第15轮更新：新增 [FunctionDefinitions](../02-Packages/FunctionDefinitions/Design.md) 后端，拥有函数签名、范围与绑定，唯一依赖MathSemantics；PlaneFeature/SpaceFeature允许显式消费。当前18项均有详细草案，未来领域包及实现验证仍未完成。

第16轮更新：新增 [AudioCreation](../02-Packages/AudioCreation/Design.md)，拥有音色定义、来源映射及离线合成；仅依赖FunctionDefinitions，不包含设备或显示。当前19项有详细草案；AudioPlayback、AudioFeature及其他未来领域仍待设计。

第17轮更新：新增 [AudioPlayback](../02-Packages/AudioPlayback/Design.md)，独立设备运行包，无产品源码依赖；以固定PCM接入，含22项未执行验收。当前20项均有详细草案，AudioFeature和其他未来领域仍待设计。

第18轮更新：新增 [AudioFeature](../02-Packages/AudioFeature/Design.md) 前端；音色定义、设备运行和界面物理分包。当前21项有草案；即时预览试听的有效状态资源捕获仍需Document复核，不能以固定提交试听替代完成证据。

第19轮更新：新增 [Modeling](../02-Packages/Modeling/Design.md) 后端，区分参数化生成和直接网格作者权威；仅依赖MathSemantics，生成/几何能力由宿主窄端口接入。当前22项有草案，建模前端及复杂操作尚未完成。

第20轮更新：新增 [ModelingFeature](../02-Packages/ModelingFeature/Design.md) 前端，负责选择、编辑事务和重建冲突修复。当前23项有草案；前后端独立，复杂操作和格式支持仍未完成。

第21轮更新：新增 [DataAnalysis](../02-Packages/DataAnalysis/Design.md) 后端，拥有表语义、处理、统计和基础实验契约；仅依赖MathSemantics，产品实验与研发ML隔离。当前24项有草案，DataFeature尚待设计。

第22轮更新：新增 [DataFeature](../02-Packages/DataFeature/Design.md) 前端，独立于DataAnalysis；显示筛选/抽稀不能改变统计训练输入。当前25项有草案，后续回到已有包逐项补齐记录中的契约缺口。

第23轮更新：[Document](../02-Packages/Document/Design.md)捕获入口组新增capturePreview候选，将固定数据租约与可撤销消费资格分离；保存仍仅接受已提交捕获，无新增依赖。当前25包计数不变。

第24轮更新：[AudioFeature](../02-Packages/AudioFeature/Design.md)已接入Document预览捕获候选契约，增加任务合并、许可撤销和设备停止联动；不新增包或依赖，实际预览体验未验证。

第25轮更新：[MathSemantics](../02-Packages/MathSemantics/Design.md)新增pi、实数根式、sin/cos及有限条件结构候选，保持无依赖与无求值职责。原初始支持矩阵保留为历史实验范围；消费者未自动升级。

第26轮更新：[NumericalComputation](../02-Packages/NumericalComputation/Design.md)补充上述节点的数值能力协商、条件判断与带条件求值、近似输入证据及14项新增行为规格。依赖仍仅指向MathSemantics；Geometry等领域消费者尚未因此自动支持。

第27轮更新：[Geometry](../02-Packages/Geometry/Design.md)在统一geo入口内补齐根式半径、近似坐标、固定快照求值及零半径退化圆候选，列出20项未执行行为规格。仍只依赖MathSemantics；标量算法通过窄能力适配，未引入前端显示职责。

第28轮更新：[FunctionDefinitions](../02-Packages/FunctionDefinitions/Design.md)把有限Condition写入函数定义，区分共同与分量必要条件，保持完整参数签名并向数值计划投影实际依赖。仍只依赖MathSemantics；新增16项未执行行为规格，未证明任意函数调用或全域定义性。

第29轮更新：[Formula](../02-Packages/Formula/Design.md)在纯后端记法与解释边界补充π、根式、sin/cos及有限Condition，interpret以预期Expr/Condition种类分型；新增18项未执行规格。FormulaUI继续独立承担排版与平台输入。

第30轮更新：[Persistence](../02-Packages/Persistence/Design.md)补充固定codec能力、Expr/Condition与函数/几何载荷的往返、未知节点不透明保留和发布/重开证据边界；新增18项未执行规格。仍只依赖Document Model，无领域或前端源码反向导入。

第31轮更新：[Export](../02-Packages/Export/Design.md)区分视觉呈现、版面可编辑、数学语义可恢复与原生作品可恢复，补充逐项损失和验证等级，新增18项未执行规格。仍只依赖DocumentModel，不收编音频、建模、数据或前端算法。

第32轮更新：[Document](../02-Packages/Document/Design.md)复核六组公开入口的最小行为形状、身份空间、分区能力及六类消费者接线。Document仍无产品Package源码依赖；领域语义留在各自后端，显示由前端/宿主组合，新增16项未执行规格。

第33轮更新：[SymbolicComputation](../02-Packages/SymbolicComputation/Design.md)按操作声明新语义节点的规则覆盖，保持原定义域和typed Condition，区分规则轨迹、完整性与可验证证据。仍只依赖MathSemantics，不纳入Formula/Document/前端显示职责，新增16项未执行规格。

第34轮更新：[Sampling](../02-Packages/Sampling/Design.md)明确带条件函数的固定输入、逐点状态与区间级覆盖/连接证据的区别，以及预览与导出的不同质量门槛。保持纯后端及窄能力注入，不从Canvas或Document引入源码依赖，新增16项未执行规格。

第35轮更新：[Canvas](../02-Packages/Canvas/Design.md)接收宿主已选结果与完整显示状态，区分期望依据、已接纳场景和实际帧；缺口、过期、命中、截帧不得成为数学或质量权威。仍无产品Package源码依赖，新增16项未执行规格。

第36轮更新：[PlaneFeature](../02-Packages/PlaneFeature/Design.md)以 A/B/C 双视图和带 Condition 的函数曲线检验 Document→领域→目标接纳→Canvas 的组合路径。Feature 只组织用户意图、事务和窄能力适配，圆不默认进入 Sampling 的显式函数接口；新增18项未执行规格。

第37轮更新：[SpaceFeature](../02-Packages/SpaceFeature/Design.md)将三维定义保留、受约束编辑、空间曲线、曲面与模型观察分别声明能力。FunctionDefinitions 继续拥有函数定义，Geometry 当前仅有二维首期能力，Sampling 不因曲线接口拥有曲面拓扑；新增18项未执行规格。

第38轮更新：[Modeling](../02-Packages/Modeling/Design.md)保留 GeneratedModel 与 DirectMeshModel 两种作者权威，并细化来源闭包、重建冲突、身份映射、物化和用途质量。曲面提供者缺失时明确 unsupported；后端仍只依赖 MathSemantics，不含 Canvas 或工具 UI；新增18项未执行规格。

第39轮更新：按用户指定返回 [Document](../02-Packages/Document/Design.md) 详细设计，明确只读/写入/结果目标/捕获/保存端口的最小权限和消费者交接；跨分区编辑保持原子，持续引用与固定捕获不混用，结果资格与状态发布一致。新增12项未执行规格，不增加源码依赖或领域算法。

第40轮更新：[ModelingFeature](../02-Packages/ModelingFeature/Design.md)承接 Modeling 作者模式、来源闭包、拓扑映射与用途质量；曲面生成能力缺席时保留合法定义但不宣称可评价或固定网格。前端只组织选择、用户确认、Document事务及结果展示，不实现布尔、三角化或网格修复；新增18项未执行规格。

第41轮更新：[DataAnalysis](../02-Packages/DataAnalysis/Design.md)固定同一读取的数据、函数、处理链和实验来源，区分作者表、派生表及固定制品，逐项报告统计/训练质量，并分层说明可重复性。后端只依赖MathSemantics，不返回图表或表格UI；新增18项未执行规格。

第42轮更新：[DataFeature](../02-Packages/DataFeature/Design.md)让用户明确确认分析样本范围，表窗口与图表命中按稳定身份复核，展示统计/训练的实际状态及可重复性等级，并按关系模式交接给图形、音频、建模和Notebook。前端不实现统计、训练或数据清洗算法；新增18项未执行规格。

第43轮更新：[AudioCreation](../02-Packages/AudioCreation/Design.md)以固定函数、几何径向或直接谐波作者输入产生独立C/S分析、离线渲染计划与带质量证据的不可变制品。试听、导出与可编辑预设分别接纳；后端不含Canvas、设备或文件发布逻辑，新增18项未执行规格。

第44轮更新：[AudioFeature](../02-Packages/AudioFeature/Design.md)将作品可保存、来源可分析、制品可试听与可导出分开显示；C/S是数学分量而非默认左右声道，A/B比较固定来源及实际渲染条件。前端协调Document预览许可和AudioPlayback停止回执，不实现DSP或设备算法；新增18项未执行规格。

第45轮更新：[Recognition](../02-Packages/Recognition/Design.md)固定图片/笔迹、模型、预处理和解码依据；候选只具有请求/区域内身份，不能自动成为Document数学对象。Formula候选经用户更正和宿主基准检查后才提交；批次与多图导出不由单公式模型自动获得，后端无UI或训练依赖；新增18项未执行规格。

第46轮更新：[Notebook](../02-Packages/Notebook/Design.md)将作者文本/Formula、持续对象引用、固定语义/媒体快照及导航来源分开；块编辑与展示实例创建原子提交，独立复制由领域重写闭包，整本导出读取完整内容与资源。后端不依赖NotebookUI、Canvas或计算包；新增18项未执行规格。

第47轮更新：[NotebookUI](../02-Packages/NotebookUI/Design.md)接收Notebook只读内容，分开当前作者状态、布局/嵌入请求与实际呈现；子会话、焦点和旧回执按块身份核对，虚拟化不删除作者块或擅停声音。保存导出由宿主读取完整内容，前端不导入领域算法；新增18项未执行规格。

第48轮更新：[Document](../02-Packages/Document/Design.md)收束首个实现切片的最小端口与回执字段，以双视图圆和跨功能函数验证同一协调协议；读、写和目标资格按权限交付，领域语义与前端显示仍由各自包拥有。新增10项未执行规格。

第49轮更新：[ProductUI](../02-Packages/ProductUI/Design.md)以通用控件模型、受控编辑、挂载生命周期和宿主回执支持 Plane、Notebook、音频、建模、数据前端；领域映射、作者提交、文件发布和设备实际状态留在拥有者。新增18项未执行规格，无新增包依赖。

第50轮更新：[FormulaUI](../02-Packages/FormulaUI/Design.md)明确 Formula 作者结构、前端布局计划和实际呈现帧的依据边界；输入法组合与宿主确认分离，Notebook/Plane/其他领域只通过固定结构与意图接线。新增18项未执行规格，无后端反向导入。

第51轮更新：[AudioPlayback](../02-Packages/AudioPlayback/Design.md)把 PCM 准备、命令接纳、平台实际启动与停止证据分开，预览撤销经宿主许可及 stop 屏障接线；路由/转换和未知设备状态不得假装完成。新增14项未执行规格，不引入音色算法或 UI 依赖。

第52轮更新：[Geometry](../02-Packages/Geometry/Design.md)在既有统一 `geo.*` Package 内提出三维点、空间直线和平面，分别声明引用、数学空间、退化与证据；SpaceFeature 仍须有明确深度约束，Modeling 的曲面/网格拓扑不因此获得实现。新增16项未执行规格，后端依赖仍仅为 MathSemantics。

第53轮更新：[Sampling](../02-Packages/Sampling/Design.md)在原四组后端入口中提出具名曲面任务候选，区分参数域覆盖、面片连接、缝合/洞、误差和拓扑性质；SpaceFeature 可请求预览质量，Modeling/Export 须另按目标审查。新增18项未执行规格，不导入 Canvas、Document 或建模前端。

第54轮更新：[Modeling](../02-Packages/Modeling/Design.md)明确受限曲面面片仅是生成提供者候选，须核对来源、覆盖、属性及目标拓扑质量；局部面索引不是跨重建身份，物化直接网格须显式保存完整作者内容。新增18项未执行规格，后端仅依赖 MathSemantics。

第55轮更新：[SpaceFeature](../02-Packages/SpaceFeature/Design.md)按实际能力区分三维基础定义、交互求解、显式曲面预览、隐式曲面缺口及模型观察；双视图各自检查投影依据，跨建模/音频/笔记等交接不继承显示质量。新增18项未执行规格，三维算法继续留在后端。

第56轮更新：[Document](../02-Packages/Document/Design.md)细化六组入口的输入、输出与权限交付，要求读取和观察无缝交接，异质分区原子发布，结果按目标质量/替换政策接纳，普通保存只确认指定已提交捕获。新增14项未执行规格；Document 不取得领域算法或前端显示权威。

第57轮更新：[Persistence](../02-Packages/Persistence/Design.md)将已提交捕获、规范化保存目标、准备计划、正式发布与 Document 保存确认分开；结果未知时先核验并暂停同目标后项，成功回执按实际可见/同步等级报告。新增16项未执行规格；存储包不导入领域算法或前端显示。

第58轮更新：[Export](../02-Packages/Export/Design.md)对固定选区逐项声明来源、表示、质量、损失与验证等级；领域和前端制品由宿主注入提供者，Export 不反向导入算法或 Canvas。导出与原生保存共用目标访问边界，但导出成功不确认 Document 已保存。新增16项未执行规格。

第59轮更新：[Canvas](../02-Packages/Canvas/Design.md)接收宿主已选三维面片和覆盖说明，仅负责显示投影、帧、命中线索与截帧；洞/未知区域不由前端补面，局部面片索引不成为模型身份。新增18项未执行规格，保持前端与后端算法包的物理依赖分离。

第60轮更新：[ModelingFeature](../02-Packages/ModelingFeature/Design.md)以 Canvas 局部命中为线索，重新解析当前作者模型与后端拓扑映射；曲面预览不含模型面身份，生成评价结果与直接作者网格各有不同编辑入口。新增18项未执行规格，前端不承担曲面生成或拓扑权威。

第61轮更新：[AudioFeature](../02-Packages/AudioFeature/Design.md)区分固定声音制品、设备命令接受与平台实际输出证据；A/B 比较还须核对实际路由与转换条件。预设、快照、导出和嵌入各有独立完成回执，新增14项未执行规格；后端 DSP 与设备逻辑不进入前端包。

第62轮更新：[DataAnalysis](../02-Packages/DataAnalysis/Design.md)以固定 typed 输入接收音频帧、函数采样和曲面/模型离散结果，保留样本生成、缺口、单位与来源映射；离散制品统计不自动升级为连续对象或独立总体结论。新增18项未执行规格，后端不导入 Canvas、DataFeature 或其他前端。

第63轮更新：[DataFeature](../02-Packages/DataFeature/Design.md)在前端显示派生样本的来源/范围/缺口与结果阶段，图表命中仅可返回后端可证明的行键集合或时间/参数等来源线索；显示抽稀不改变分析样本。新增14项未执行规格，前端不拥有统计或学习算法。

第64轮更新：[Notebook](../02-Packages/Notebook/Design.md)通过有限内容描述接收未来领域的持续引用、固定结果/媒体和独立复制；插入、刷新与复制依赖同一 Document 候选及完整资源闭包，整本保存/导出不受可视窗口影响。新增16项未执行规格，内容后端不导入前端显示或领域算法。
