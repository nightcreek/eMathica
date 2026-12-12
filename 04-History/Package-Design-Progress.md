# 逐包细化进度与前后端约束

状态：设计阶段；每轮只细化一个 Package。包级草案完成不等于整个目标完成，不等于可编译实现或已验证算法。

历史说明（2026-10-26）：本文记录的是旧逐包设计目标及其当时轮次状态，现不再作为 Data 后续开发的活动目标索引。Data 的当前目标顺序和状态由[Data 后续开发目标与状态](../01-Architecture/Data-Development-Goals.md)维护；本页其余记录保留作历史证据，不据此推断当前活动任务。

D01–D06 当前阶段以[架构决策状态表](../03-Validation/Architecture-Decision-Status.md)为唯一事实源；本页轮次记录保留当时进度，不独立维护决策状态。

## 持续目标

逐包补齐公开输入输出、错误、内部扩展、消费者和验证，并为音频、建模、数据分析等尚未落包的领域留下接入边界。后端算法包不含前端显示内容；依赖方向由前端/组合适配器指向后端公开能力，不能倒置。

## 当前进度

| 轮次 | 唯一细化包 | 交付 | 状态 |
|---|---|---|---|
| 1 | NumericalComputation | [详细设计](../02-Packages/NumericalComputation/Design.md)：四组入口、精度/失败/批次契约及未来领域接入 | 草案已细化，12项验收未执行 |
| 2 | SymbolicComputation | [详细设计](../02-Packages/SymbolicComputation/Design.md)：五组入口、定义域/条件/证据、解完整性及未来消费 | 草案已细化，14项验收未执行 |
| 3 | Sampling | [详细设计](../02-Packages/Sampling/Design.md)：四类入口、三种注入端口、覆盖/连接/质量及未来领域消费 | 草案已细化，14项验收未执行；D06仍待benchmark |

当前按用户指示回到 Document 详细设计：补齐消费者权限、会话转换、订阅交接及异步候选排序，修正 Canvas 旧依赖示意。新增 14 项行为规格，全部 NOT_RUN；本次复核已形成草案，后续需实现验证。

本轮完成 [Canvas 详细设计](../02-Packages/Canvas/Design.md)：第 4 轮，五组公开入口，14 项未执行验收。Canvas 改为前端显示包，移除四条直接后端/文档依赖。

第 5 轮只细化 [Formula](../02-Packages/Formula/Design.md)：五组后端入口，14 项验收未执行。FormulaUI 仅登记为依赖 Formula 的待设计前端，清单目前 16 项。

第 6 轮完成 [FormulaUI](../02-Packages/FormulaUI/Design.md)：独立前端布局/命中/输入，宿主确认协议及14项未执行验收。

第 7 轮完成 [Persistence](../02-Packages/Persistence/Design.md)：无界面存储包、五组入口、发布排序/冲突与恢复保护、未来领域codec，15项验收未执行。

第 8 轮完成 [Export](../02-Packages/Export/Design.md)：无界面编排、五组入口、格式损失与验证/交付、14项验收未执行。

第 9 轮完成 [Notebook](../02-Packages/Notebook/Design.md)：独立内容后端，移除计算及显示依赖，14项验收未执行。NotebookUI仅预留，当前清单17项。

第 10 轮完成 [NotebookUI](../02-Packages/NotebookUI/Design.md)：受控编辑、焦点、虚拟化和领域嵌入前端，14项验收未执行。

第 11 轮完成 [Recognition](../02-Packages/Recognition/Design.md)：规范笔迹/图像、固定模型、候选来源与批次失败，14项验收未执行。

## 尚未完成的总体工作

- MathSemantics、Geometry、Formula 已按新增语义逐包复核；Document 仍需以真实消费者继续检验。已有设计文件或复核记录都不等于实现验证。
- Formula 已移出布局与平台输入；FormulaUI 已形成详细草案；真实布局与平台输入仍未验证。
- Canvas 已按前端包重新划界；其场景适配器和真实平台效果仍待验证，算法包不能导入其显示类型。
- 音频、建模、数据分析仍存在未落包的领域内容。先承接现有输出接口，再按单包节奏定义领域算法及其前端消费者；本轮不生成空 Package 或虚构完整接口。
- 15包是历史工作基线，不是优先于前后端分离的硬数量上限。物理包清单需要在相应包的审查轮次逐项更新。
- 当前25项均已有详细草案；未来领域包仍需自己的接口与消费文档。已形成的允许依赖图仅是草案上限。

## 每轮交付与检查

只修改一个包的实质设计，允许同步总索引/依赖清单/检查记录。包文档必须包含：范围、少量强类型入口、输入输出、失败/取消、资源寿命、后端/前端依赖、至少一个真实消费路径、未来消费者占位及未执行验收。

只有实际创建并检查的文档计入进度；占位接口不算对应消费者已设计。结构检查只证明链接及声明图，不能代替 API 编译、数学验证或平台测试。整个逐包目标仍处于进行中。

第 12 轮完成 [PlaneFeature](../02-Packages/PlaneFeature/Design.md)：五组公开入口、宿主注入、编辑关闭与交接事务、18 项未执行验收。下一轮只细化 SpaceFeature。

第 13 轮完成 [SpaceFeature](../02-Packages/SpaceFeature/Design.md)：五组入口、深度约束、视图与数学空间分离、建模/音频交接及18项未执行验收。下一轮只细化 ProductUI。三维后端缺口未由本次前端设计消除。

第 14 轮完成 [ProductUI](../02-Packages/ProductUI/Design.md)：四组能力、受控编辑、宿主回执和领域槽位，14项验收未执行。下一轮只设计函数定义后端FunctionDefinitions候选；不把函数、几何、音频和模型收编为万能对象包。

第 15 轮完成 [FunctionDefinitions](../02-Packages/FunctionDefinitions/Design.md)：函数领域权威、五组接口、分量参数适配、条件保留及18项未执行验收。下一轮只细化AudioCreation后端候选；音频前端和设备运行后续分别设计。

第 16 轮完成 [AudioCreation](../02-Packages/AudioCreation/Design.md)：五组入口、几何径向/函数/直接谐波三种源模式、独立C/S信号、离线制品及18项未执行验收。下一轮只细化AudioPlayback；前端AudioFeature后续单独设计。

第 17 轮完成 [AudioPlayback](../02-Packages/AudioPlayback/Design.md)：五组入口、准备/开始/停止证据、许可与宿主仲裁、路由中断和有界资源留存，22项验收未执行。下一轮只细化AudioFeature前端。

第 18 轮完成 [AudioFeature](../02-Packages/AudioFeature/Design.md)：五组入口、编辑/试听版本分离、C/S和A/B比较、保存及关闭政策，18项验收未执行。下一轮只细化Modeling后端。新增跨包待办：Document有效预览的资源捕获及取消联动，尚不支持即时候选试听闭环。

第 19 轮完成 [Modeling](../02-Packages/Modeling/Design.md)：五组能力、局部拓扑身份、重建冲突、直接网格保存、导入损失及18项未执行验收。下一轮只细化ModelingFeature；曲面生成、复杂建模操作、数据领域及既有契约缺口仍待后续处理。

第 20 轮完成 [ModelingFeature](../02-Packages/ModelingFeature/Design.md)：五组接口、拓扑选择依据、受控编辑、冲突修复与输出交接，18项验收未执行。下一轮只细化DataAnalysis后端；其前端后续设计。

第 21 轮完成 [DataAnalysis](../02-Packages/DataAnalysis/Design.md)：五组能力、行列身份、缺失政策、统计范围、SVM训练/预测与制品契约，18项验收未执行。下一轮只细化DataFeature前端，之后复核已记录的跨包与领域缺口。

第 22 轮完成 [DataFeature](../02-Packages/DataFeature/Design.md)：五组入口、表格身份、图表范围、统计/实验接线及18项未执行验收。下一轮仅复核Document，补齐有效预览捕获与编辑取消联动；继续保持每轮一个包。

第 23 轮仅补充 [Document](../02-Packages/Document/Design.md) 第18–21节：有效预览捕获、候选/会话资格撤销、资源寿命及保存隔离，新增12项未执行规格。契约缺口已形成草案，AudioFeature接线及实现仍待验证；下一轮只复核AudioFeature。

第 24 轮仅复核 [AudioFeature](../02-Packages/AudioFeature/Design.md)：第13–16节补齐预览消费与取消/提交/保存政策，新增10项验收，累计28项全部未执行。下一轮只复核MathSemantics，处理函数、几何、音频和数据消费者对语义表达的需求。

第 25 轮仅复核 [MathSemantics](../02-Packages/MathSemantics/Design.md)：第10–14节补充跨领域语义与完整消费者义务，16项新增验收全部未执行。下一轮仅复核NumericalComputation；Formula、Geometry、FunctionDefinitions和codec需后续适配，不能假称全链支持。

第 26 轮仅复核 [NumericalComputation](../02-Packages/NumericalComputation/Design.md)：第13–16节补充pi、根式、三角函数与条件任务的数值输入、证据和失败行为，新增14项验收，累计26项全部未执行。下一轮仅复核Geometry；FunctionDefinitions、Formula与codec等仍须逐包适配。

第 27 轮仅复核 [Geometry](../02-Packages/Geometry/Design.md)：统一`geo.*`入口下明确近似坐标、根式半径、固定解析器、标量能力端口和零半径退化圆候选；20项行为规格全部未执行。下一轮仅复核FunctionDefinitions；Formula、存储codec及跨领域消费者仍需接线。

第 28 轮仅复核 [FunctionDefinitions](../02-Packages/FunctionDefinitions/Design.md)：共同/分量Condition成为函数定义字段，参数投影、准入证据和跨功能消费接线补齐；新增16项规格，累计34项全部未执行。下一轮仅复核Formula；存储codec及真实运行仍待验证。

第 29 轮仅复核 [Formula](../02-Packages/Formula/Design.md)：π、根式、内建三角与有限Condition分别解释到typed Expr/Condition，保留来源、歧义与未完成书写；新增18项规格，累计32项全部未执行。下一轮仅复核Persistence；FormulaUI前端保持独立。

第 30 轮仅复核 [Persistence](../02-Packages/Persistence/Design.md)：固定codec能力覆盖、Expr/Condition及函数/几何载荷往返、未知节点不透明保留与保存回执/重开证据；新增18项规格，累计33项全部未执行。下一轮仅复核Export；具体容器和平台原子发布仍待实验。

第 31 轮仅复核 [Export](../02-Packages/Export/Design.md)：输出保证分层、逐项损失、真实验证等级与跨领域制品接线；新增18项规格，累计32项全部未执行。后续由用户指定先回到Document。

第 32 轮仅复核 [Document](../02-Packages/Document/Design.md)：第22–26节明确最小公开行为形状、身份空间、分区能力与未知内容的安全编辑、六类跨领域消费者接线及保存排序；新增16项规格，累计54项全部未执行。下一轮复核SymbolicComputation。

第 33 轮仅复核 [SymbolicComputation](../02-Packages/SymbolicComputation/Design.md)：第12–16节补齐pi、根式、三角与有限Condition的按操作能力协商、原定义域保留、精确证据和跨功能消费；新增16项规格，累计30项全部未执行。下一轮只复核Sampling。

第 34 轮仅复核 [Sampling](../02-Packages/Sampling/Design.md)：第12–16节将函数准入、逐点状态、区间覆盖、连接和目标质量分开；新增16项规格，累计30项全部未执行。D06 的 request/result 形状与算法仍待 benchmark。下一轮只复核Canvas对结果状态的前端接收。

第 35 轮仅复核 [Canvas](../02-Packages/Canvas/Design.md)：第13–17节明确已选采样候选的只读场景映射、期望状态与实际帧分离、缺口/过期提示、命中及截帧边界；新增16项规格，累计30项全部未执行。下一轮只复核PlaneFeature的贯通接线。

第 36 轮仅复核 [PlaneFeature](../02-Packages/PlaneFeature/Design.md)：第17–21节拆清意图、文档事务与派生执行，区分圆的 Geometry 路径和函数的条件化 Sampling 路径，贯通双视图、保存和跨功能交接；新增18项规格，累计36项全部未执行。下一轮只复核SpaceFeature。

第 37 轮仅复核 [SpaceFeature](../02-Packages/SpaceFeature/Design.md)：第12–16节按三维点、参数曲线、曲面、隐式关系与已有模型分级能力，明确深度约束、条件化显示质量及跨功能交接；新增18项规格，累计36项全部未执行。真实三维 Geometry 与曲面拓扑仍为后端缺口。下一轮只复核Modeling。

第 38 轮仅复核 [Modeling](../02-Packages/Modeling/Design.md)：第13–17节明确生成来源闭包、曲面能力缺失、局部拓扑映射、直接网格物化和分用途质量门槛；新增18项规格，累计36项全部未执行。ModelingFeature的前端接收顺延。

第 39 轮按用户指定仅复核 [Document](../02-Packages/Document/Design.md)：第27–31节将既有入口收束为按权限交付的端口，明确异质分区原子事务、持续引用与固定捕获、结果资格及正式保存回执；新增12项规格，累计66项全部未执行。ModelingFeature对第38轮后端契约的接收顺延到后续单包轮次，不把Document本轮当作产品实现验证。

第 40 轮仅复核 [ModelingFeature](../02-Packages/ModelingFeature/Design.md)：第14–18节承接 Modeling 的双作者模式与来源闭包，明确旧帧命中、拓扑选择、重建冲突、固定转换、用途质量和保存/导出交接；新增18项规格，累计36项全部未执行。曲面拓扑提供者与真实交互仍待实现验证。

第 41 轮仅复核 [DataAnalysis](../02-Packages/DataAnalysis/Design.md)：第13–17节细化同一读取的来源闭包、表/派生结果权威、统计与线性SVM质量回执，以及固定可读、同方法可重跑和逐字节再现的不同承诺；新增18项规格，累计36项全部未执行。DataFeature和其他消费者只能接收带依据的后端结果，真实算法仍待验证。

第 42 轮仅复核 [DataFeature](../02-Packages/DataFeature/Design.md)：第13–17节明确完整表、选中行、具名处理结果及聚合来源的样本选择；表窗口/图表命中按身份和依据复核，实验回执分层呈现，保存与跨功能交接不把显示抽样当作者数据；新增18项规格，累计36项全部未执行。统计、SVM和平台交互仍待真实验证。

第 43 轮仅复核 [AudioCreation](../02-Packages/AudioCreation/Design.md)：第13–17节明确函数/几何/直接谐波的固定来源与模式转换、C/S独立分析和声道政策、离线制品的用途质量，以及AudioFeature、AudioPlayback和未来消费者的接收边界；新增18项规格，累计36项全部未执行。几何径向、DSP和听感仍待真实验证。

第 44 轮仅复核 [AudioFeature](../02-Packages/AudioFeature/Design.md)：第17–21节承接三种作者模式与 C/S 独立制品，明确来源可分析/可试听/可导出的不同状态、A/B 同条件比较、预览许可和预设/快照/导出各自的完成回执；新增18项规格，累计46项全部未执行。前端无傅里叶、设备或几何算法。

第 45 轮仅复核 [Recognition](../02-Packages/Recognition/Design.md)：第12–16节明确单公式/整页/在线笔迹的模型能力与固定输入、区域和候选身份、批次乱序完成、Formula候选到用户确认事务，以及多图导出和研发ML的数据边界；新增18项规格，累计32项全部未执行。推理质量与设备表现仍待真实验证。

第 46 轮仅复核 [Notebook](../02-Packages/Notebook/Design.md)：第12–16节明确块作者内容、持续引用、固定快照与导航关系的输出，细化原子编辑/独立复制、Formula和Recognition接收、资源保存与整本导出；新增18项规格，累计32项全部未执行。前端布局、嵌入和真实格式仍待验证。

第 47 轮仅复核 [NotebookUI](../02-Packages/NotebookUI/Design.md)：第12–16节区分期望内容、布局/嵌入请求与实际帧，细化编辑焦点和宿主回执、虚拟化/子会话、复制与导航、完整保存/导出意图；新增18项规格，累计32项全部未执行。真实平台输入、可访问性和嵌入性能仍待验证。

第 48 轮按用户指定仅复核 [Document](../02-Packages/Document/Design.md)：第32–35节将首个实现切片收束为按权限交付的只读、编辑、结果、捕获和保存回执端口；用双视图圆与 F→图形/Notebook/声音说明消费者接收。新增10项规格，累计76项全部未执行；未改变依赖、包数量或领域算法所有权。

第 49 轮仅复核 [ProductUI](../02-Packages/ProductUI/Design.md)：第12–16节收束通用控件输入/意图/回执，区分控件生命周期、本地草稿与宿主确认，明确保存、试听、模型、数据等状态由对应消费者回传。新增18项规格，累计32项全部未执行；ProductUI仍无其他Package源码依赖，也不接管领域算法、文档事务或设备。

第 50 轮仅复核 [FormulaUI](../02-Packages/FormulaUI/Design.md)：第12–16节分开书写结构、布局计划和实际帧的依据，细化组合输入与宿主回执顺序，以及 Notebook、Plane、领域参数和 Export 的接收方式。新增18项规格，累计32项全部未执行；FormulaUI 仍只依赖 Formula，后端不含平台输入/排版。

第 51 轮仅复核 [AudioPlayback](../02-Packages/AudioPlayback/Design.md)：第16–19节明确固定 PCM 设备端口、实际回执证据、预览许可撤销与 stop 屏障、路由/转换质量及未知停止状态的资源责任。新增14项规格，累计36项全部未执行；本包无其他Package源码依赖，音色算法与前端显示仍在各自包。

第 52 轮仅复核 [Geometry](../02-Packages/Geometry/Design.md)：第14–18节在统一 `geo.*` 入口下提出三维自由点、过两点空间直线和过三点空间平面的定义/退化/求值候选，明确 SpaceFeature 深度约束、Modeling 网格拓扑及包内防膨胀边界。新增16项规格，累计36项全部未执行；三维真实算法、交互求解和曲面后端仍未实现或验证。

第 53 轮仅复核 [Sampling](../02-Packages/Sampling/Design.md)：第17–21节提出受限显式参数曲面/高度图任务，固定二维参数身份、映射、条件和目标空间，输出面片、参数域覆盖、洞/缝合、误差与拓扑证据。新增18项规格，累计48项全部未执行；无曲面算法、隐式曲面或建模质量验证，后端不依赖前端显示。

第 54 轮仅复核 [Modeling](../02-Packages/Modeling/Design.md)：第18–22节定义曲面候选的固定来源、覆盖与拓扑证据接收，明确 Sampling 候选索引不成为持久模型身份、重建映射失败不得猜测，以及预览与直接网格物化/导出门槛。新增18项规格，累计54项全部未执行；无真实曲面生成、拓扑质量或平台实现证据。

第 55 轮仅复核 [SpaceFeature](../02-Packages/SpaceFeature/Design.md)：第17–21节按实际提供者协商三维点/线/平面、空间曲线、受限显式曲面及模型观察；双视图分别接纳采样/帧，面片局部索引不作为模型身份，跨功能交接明确关系模式。新增18项规格，累计54项全部未执行；前端不实现求交、曲面生成或建模拓扑。

第 56 轮按用户指定仅复核 [Document](../02-Packages/Document/Design.md)：第36–40节把既有公开入口落实为最小输入/输出协议、按权限交付、一致读取与变更提案形状、结果目标接纳、各包消费义务及保存恢复协议。新增14项规格，累计90项全部未执行；无新增包、依赖或实际实现验证。

第 57 轮仅复核 [Persistence](../02-Packages/Persistence/Design.md)：第18–22节把 Document 已提交捕获接入同目标发布协议，明确较旧捕获晚登记、准备逆序完成、路径别名、外部冲突、结果未知时的暂停核验，以及按实际确认等级给 Document 回执。新增16项规格，累计49项全部未执行；没有选择容器/摘要算法或验证真实文件系统。

第 58 轮仅复核 [Export](../02-Packages/Export/Design.md)：第17–21节把固定捕获与选区闭包展开为逐项输出承诺，规定 Formula/曲线/曲面/声音/表格提供者的输入输出证据、分层验证与损失政策，并要求与 Persistence 共用目标访问端口但不互换回执。新增16项规格，累计48项全部未执行；没有实现或验证任何具体输出格式。

第 59 轮仅复核 [Canvas](../02-Packages/Canvas/Design.md)：第18–22节明确只读三维面片、洞/未知区域、显示法线、两视图帧状态、局部面片命中和固定截帧的接收/回执边界。新增18项规格，累计48项全部未执行；Canvas仍无后端源码依赖，真实曲面算法与平台效果未验证。

第 60 轮仅复核 [ModelingFeature](../02-Packages/ModelingFeature/Design.md)：第19–23节把 Canvas 场景面片线索分类为曲面预览、生成评价结果和直接网格显示，规定持续源/固定源/独立网格的创建选择、当前作者映射、双视图失效及跨功能交接。新增18项规格，累计54项全部未执行；前端不实现曲面采样或拓扑算法。

第 61 轮仅复核 [AudioFeature](../02-Packages/AudioFeature/Design.md)：第22–26节将试听意图、AudioCreation 制品、AudioPlayback 实际传输证据和 A/B 可比性分层，明确可编辑预设、固定 PCM、Export 文件及 Notebook/数据/模型交接的不同回执。新增14项规格，累计60项全部未执行；前端不实现 DSP、几何径向或设备回调。

第 62 轮仅复核 [DataAnalysis](../02-Packages/DataAnalysis/Design.md)：第18–22节区分原始作者表、音频连续帧、函数采样和曲面网格的样本角色、身份/缺口/加权证据及结果适用范围；向 DataFeature、Notebook、Export、音频和模型输出固定依据与关系模式。新增18项规格，累计54项全部未执行；后端不含图表或前端显示类型。

第 63 轮仅复核 [DataFeature](../02-Packages/DataFeature/Design.md)：第18–22节把后端派生样本来源、缺口和用途质量接入表格/图表/任务入口，明确虚拟窗口和抽稀点不是分析样本，图表命中只返回可证明的行集合、时间/参数范围或来源线索。新增14项规格，累计50项全部未执行；统计、训练和音频/几何算法仍不进入前端。

第 64 轮仅复核 [Notebook](../02-Packages/Notebook/Design.md)：第17–21节细化持续引用、固定语义结果、媒体快照和独立复制的领域交付描述、资源寿命、刷新/复制/删除及整本捕获边界。新增16项规格，累计48项全部未执行；Notebook 后端不导入 Canvas/UI、音频、模型或统计算法。

第 65 轮按用户指定仅复核 [Document](../02-Packages/Document/Design.md)：在文首增设当前实施基线，将既有 90 项未执行行为断言所约束的状态权威、窄权限端口、读/编/结果/保存四项一致性协议、分区适配与跨包接收、首个假消费者切片及未冻结项集中呈现。没有增加包、依赖或行为断言；旧第 1–40 节保留论证与演进记录，接口仍未编译、实现或运行验证。
