# AudioFeature 详细设计

状态：**DRAFT / 逐包细化第 18 轮基线、第24轮预览接线、第44轮来源模式与比较回执、第61轮实际设备证据与跨功能输出复核；2026-11-06 已实现单音色 committed edit candidate、`DocumentHistory<AudioLibrarySnapshot>` committed-song capture/渲染/revision 检查、`DocumentAuthoringRuntime` accepted preview capture 到 AudioFeature fixed-song capture/render/permit recheck 的值路径、经主机提供AudioPlayback controller的WAVE准备/开始及来源/资产绑定播放session、有界精确键 PCM 缓存（精确键包含歌曲 DC 政策）、typed harmonic/song render service、有限区间函数采样到 FourierSeries 的受预算同步/可取消异步路径、owner-scoped preview permit→prepare/start 协调、App-scoped playback controller injection及带进度/取消/cache复用/permit复核的固定候选 preview render job（42项 AudioFeature 与 12项 Document 包测试）；多字段产品 author workflow、通用资源闭包/分区捕获、质量结果接纳、设备/route/audible运行验证仍未完成。** 本包只设计音频创作用例组合，不包含实际 UI。

当前实现状态见[Status.md](Status.md)，实施与验证证据见[Development.md](Development.md)。

依据：[AudioCreation](../AudioCreation/Design.md)、[AudioPlayback](../AudioPlayback/Design.md)、[Document](../Document/Design.md)与[ProductUI](../ProductUI/Design.md)。目标是塑形、试听、保存和比较；不在前端加入数学算法或设备实现。

## 1. 职责、依赖与组织

AudioFeature 将用户的来源选择、几何/参数编辑、C/S试听、比较及预设操作转换为后端调用和文档事务。音色含义归AudioCreation，几何定义归Geometry，函数归FunctionDefinitions，设备控制归AudioPlayback。

允许直接依赖 Document、AudioCreation、AudioPlayback、FunctionDefinitions、Geometry、NumericalComputation、Canvas、ProductUI。前端Composition适配器负责几何径向与函数评价端口，不在AudioCreation中导入这些提供者。仅需选择现有函数时不依赖Formula/FormulaUI；新增函数编辑可以经宿主打开对应编辑入口，未来确需内嵌时再评审显式依赖。

不依赖PlaneFeature、SpaceFeature、Notebook、Persistence或Export；跨功能入口及保存/导出由窄宿主端口承接。后端不反向依赖本包。选择一个音频Feature组合已有后端，不建立中央Workspace或音频私有可写对象仓库。

内部职责为UseCases、Editing、Audition、Comparison、Composition和Presentation。它们留在同一前端包；傅里叶分析、质心、径向求交、重采样、限幅和设备回调不能藏入这些目录。音色波形显示可在本包做显示抽稀，但不得用于声音合成、统计或精确谱分析。

## 2. 状态所有权

| 状态 | 所有者及约束 |
|---|---|
| 作品、来源定义、保存的预设 | 领域定义 + Document不可变提交 |
| 拖动和参数编辑候选 | Document作者会话；多个视图观察同一有效状态 |
| 分析与PCM候选 | 后端生成，按用途由Document目标接纳；无全局isCurrent |
| 当前试听版本 | 固定来源/完整制品及播放目标；不随编辑自动切换 |
| 设备准备/播放/停止 | AudioPlayback；本包只展示其回执 |
| A/B比较槽 | 首期会话内固定捕获及明确配置；保存时才成为预设作者内容 |
| 焦点、选择、面板状态 | Feature会话；不替代作者数据 |

界面可以同时显示最新编辑形状、上一版分析图和正在试听的旧制品，但必须标明各自依据及过期/未提交状态，不把“新形状出现”解释为“新声音已播出”。

## 3. 五组公开接口

| 入口 | 输入 | 输出 | 宿主责任 |
|---|---|---|---|
| `openAudio` / `closeAudio` | 文档能力、作品/来源选择、提供者、所有者范围播放端口 | 会话、缺失能力和关闭进度 | 不把关闭Feature等同关闭文档或全局播放器 |
| `handleEdit` | 具名来源/参数/几何/模式变更，源依据和提交/取消意图 | 预览/提交回执、noChange或诊断 | 不假装失败候选已保存 |
| `requestAudition` / `stopAudition` | 明确版本来源、C/S/混合选择、试听要求及命令归属 | 准备/启动/停止进度和失败 | 播放忙碌时由App仲裁，不抢占其他所有者 |
| `observePresentation` | 会话、关注范围 | 一致显示模型：编辑、分析、试听及设备状态分别表达 | UI不从按钮状态推断设备状态 |
| `requestPresetAction` | 保存预设、固定比较槽、切换A/B、导出或跨功能交接的具名请求 | 固定内容/提案、实际完成回执或失败 | 保存/导出/接收方提交分别确认，不共用成功标记 |

这些是入口组，组内采用具名类型。不同操作不共用任意options字典；持续操作回执始终绑定会话、意图和实际来源。

## 4. 宿主注入及缺失能力

宿主提供固定的后端实现集合，以及四类边界端口：文档领域分区适配、当前所有者的播放控制、保存/导出、导航/跨功能交接。不得把整个App服务容器注入编辑控件。

几何适配器从固定读取解析区域、请求Geometry的质心及径向能力，再转换为AudioCreation输入。当前Geometry尚未定义完整区域/径向接口；缺失时几何音色工具明确不可用，不能从Canvas像素取样替代。直接谐波模式仍可独立进入协调实验，但不代表几何塑形闭环已完成。

函数来源分析使用FunctionDefinitions的单实参数/Condition及NumericalComputation标量/条件评价，在用户指定的一周期参数区间进行有界均匀采样，再调用AudioCreation FourierAnalyzer。当前接口验证Condition仅覆盖采样点，不证明连续域有效，也不证明函数在区间外重复；参数的物理单位/基频映射仍由上层请求明确。域外、未知或不支持会携带样本依据失败，不填静音以掩盖问题。显示端只消费分析/波形数据，不能主动驱动合成。

## 5. 创建与编辑

创建声音作品时先明确源模式及关系：引用现有来源、建立独立副本或使用固定内容。新来源与作品可以同一Document事务创建；任一记录/角色校验失败不留下半组内容。

编辑源几何与编辑声音映射是两个不同用例。界面显示共享来源提示；修改源会影响其他引用者，若用户要只修改当前音色，应先创建明确的独立副本，不能隐式复制或反向改写所有引用。

旋转操作先明确是改变源几何，还是改变音色映射中的朝向。前者修改Geometry定义；后者修改AudioCreation映射。旋转Canvas相机只改变观察方式，不自动改变声音。

参数滑动发布替换候选，保持最新已接纳预览。松手时若最新候选仍未决，等待确认或允许取消，不提交上一个候选；回到起始值为noChange。作者会话冲突返回busy。取消恢复作者状态，并结束依赖该候选的显示/试听目标。

从几何/函数派生系数切换为直接编辑谐波时，需明确“固定为独立音色”用例并形成新作者内容；不同时保留两份可写权威。不支持物化精度或来源闭包时原子拒绝。

## 6. 试听来源、捕获与开始权限

已提交版本试听契约为：requestAudition先captureCommitted，再解析固定来源、分析、合成、接纳完整制品，随后prepare设备，最后复核播放许可后start。用户编辑期间仍可试听已提交版，但界面必须明确“已提交版”，不得静默提交草稿或假称所听即当前预览。

未提交候选试听只使用活动作者会话中已接纳的候选。`DocumentAuthoringRuntime` 捕获完整 `Sendable` 值；AudioFeature 为自包含 `AudioLibrarySnapshot` 提供选曲、固定 timbre map 与 PCM render。`AudioPreviewPlaybackCoordinator` 私有拥有该 runtime 和 playback controller，所有预览替换、commit/cancel、关闭及设备命令都必须经过同一 MainActor owner；它在等待新候选验证前停止当前资产，generation 会拒绝在途旧结果，最终 permit 校验与设备 prepare/start 之间无 suspension。它不实现分区/资源闭包捕获或目标质量接纳；此序列化只覆盖该 coordinator，不证明平台实际 stop 延迟或 audible output。准备资源本身仍不授权播放。

一次试听请求在创建时确定作品、来源版本、C/S模式、混合增益、采样率/帧数及质量要求。后续参数变化不会修改在途计划或正在播放的PCM。已提交固定试听可以继续；预览试听的旧资格被撤销并进入停止流程。新一次试听需新的目标及许可，旧异步任务不能启动新目标。

分析接纳、PCM接纳、设备prepared和平台playing分别记录。准备完成后，再核对目标开放、候选仍被选中以及设备格式结果可接受；任一不成立释放准备句柄并拒绝start。低质量后到候选不覆盖已有合格制品。

停止先撤销宿主许可，再发所有者范围stop屏障；界面保留stopping直到实际确认。已有硬件缓冲不能瞬间撤回，不承诺即时物理静音。其他所有者播放时返回busy并提供明确切换意图，经App仲裁后才能接替。

## 7. C/S与A/B比较

C、S和显式混合是不同试听选择，不等于立体声左/右声道。界面保留系数符号、映射朝向与实际增益，不自动对两个分量分别归一化。零交流分量显示“静音结果”，与失败/未计算分开。

A/B槽固定的是可解释的来源与渲染条件，首期从已提交捕获建立。默认采用匹配采样率、帧数、基频、路由和明确增益政策比较；这些参数可由用户改变，但差异必须显示。不能用不同设备归一化或自动音量补偿制造未经说明的听感差别。

切换A/B采用AudioPlayback已定义的停止确认后开始，不承诺无缝切换或盲测。B准备失败时A继续；A已停止而B启动失败时显示失败，不偷偷恢复A。固定A/B之间的比较不因当前文档继续编辑而改写槽内容。

系数变化、频谱变化和主观听感分别呈现。完整C+S的旋转可能仅改变相位，界面不能承诺每次旋转都产生不同音色。主观标注可作为用户笔记，不升格为DSP证据。

## 8. 保存、导出及跨功能交接

| 操作 | 输入范围 | 完成证据 |
|---|---|---|
| 保存文档 | 一致已提交内容 | Persistence发布对应提交成功；不能清除更晚修改的未保存标记 |
| 保存可编辑预设 | 声音定义、来源关系或自包含闭包 | 预设作者事务/持久化完成；只存PCM不算可编辑 |
| 固定音频快照 | 完整PCM和必要来源说明 | 实际资源保留及作品提交；不承诺恢复形状编辑 |
| 导出声音 | 指定固定内容、格式及质量要求 | Export制品验证与目标发布；render完成不算导出完成 |
| 嵌入Notebook | 稳定作品引用或明确快照 | 接收方完成块提交；不由AudioFeature创建私有笔记块 |
| 数据/模型交接 | 明确选定系数、函数或制品及证据 | 接收方确认领域解释；频谱不自动成为统计样本或几何模型 |

跨文档预设必须明确自包含程度；来源闭包缺失时拒绝独立预设承诺，不仅传原文档ID。保存发生于拖动期间仍使用已提交快照；不得把比较槽或播放进度自动写进文档。

导出已固定的历史制品可以有意继续，但目标必须标明固定版本；跟随“最新声音”的导出请求需另行捕获，不允许底层自动换成当前定义。

## 9. 关闭、删除与资源

删除声音作品关闭其试听目标并停止自身传输；删除源函数/几何保留作品与失联诊断，已经明确固定的已提交试听可以继续，界面标明来源失联。恢复同名新对象不重绑。

关闭整个AudioFeature首期停止其拥有的试听、撤销未开始许可、结束订阅，并由用户意图/宿主政策处置作者会话；不关闭共享Document或全局播放器。Notebook嵌入虚拟化只卸载显示，不等于关闭作品，需由其宿主另行管理播放目标。

停止无法确认时保留stopping/stateUnknown及资源持有，App可继续接管恢复；不能销毁Feature后遗失设备停止责任。prepare、分析和渲染任务均受会话预算限制，取消只减少工作，迟到回调还要检查生命周期。

## 10. 接线示例

```text
request = requestAudition(committedVersion, mode, requirements)
capture = document.captureCommitted(requiredClosure(sound))
source = composition.freezeAudioSource(capture)
analysis = audioCreation.analyzeSource(source, analysisRequirements)
plan = audioCreation.prepareRender(sound, analysis, requirements)
artifact = audioCreation.render(plan, budget)
selection = document.offer(auditionTarget, artifact, completeBasis)
if selectedAndComplete(selection):
    prepared = ownerPlayback.prepare(adaptPCM(selection), formatPolicy)
    if targetStillOpenAndSelected(selection, prepared):
        ownerPlayback.start(prepared, newPermit, commandIdentity)
// observePresentation合并有归属的状态，不把任一上游成功映射为playing
```

此为行为伪代码，不是可编译API。Composition只进行公开值转换和依据绑定，不实现缺失的数学运算。保存、停止及接纳均有独立失败路径。

## 11. 验收规格

全部 **NOT_RUN**。假算法及假设备只证明协调；真实塑形、DSP和听感单独验收。

| ID | 案例 | 断言 |
|---|---|---|
| AF01 | 新来源与作品同批创建失败 | 不产生半组作者内容 |
| AF02 | 共享源编辑与独立副本编辑 | 权威及影响范围明确，无隐式复制 |
| AF03 | 旋转相机/源几何/音色朝向 | 三种操作改变各自状态，不混用 |
| AF04 | 新预览未决、旧回执晚到、松手 | 不回退或提交旧候选 |
| AF05 | 拖动时试听已提交版 | 输入一致，标明版本，不偷偷提交 |
| AF06 | 未提交候选试听所需捕获能力缺失 | 明确不支持，不用私有镜像或已提交版冒充 |
| AF07 | 撤销许可后渲染/prepare完成 | 不启动设备，释放候选资源 |
| AF08 | 准备完成与目标关闭竞争 | start前复核；先启动后关闭则进入stop流程 |
| AF09 | 其他所有者正在播放 | busy，未经App仲裁不抢占 |
| AF10 | C/S和混合试听 | 分量、增益和声道路由明确；不自动归一化 |
| AF11 | 固定A/B后修改源 | 槽内容不漂移，条件差异可见 |
| AF12 | B准备失败或B启动失败 | 不错误停止A或静默恢复A |
| AF13 | 低质量迟到、域外或非完整音频 | 按目标拒绝，无补零或自动播放 |
| AF14 | 拖动中保存、随后提交新版本 | 保存对应旧提交，最新未保存标记正确 |
| AF15 | 跨文档预设来源不完整 | 拒绝独立可编辑预设承诺 |
| AF16 | 删除作品、删除源、同名重建 | 播放政策正确，引用不按名修复 |
| AF17 | Feature关闭、Notebook虚拟化、设备停止未知 | 生命周期分开，停止责任和资源不遗失 |
| AF18 | 检查依赖及真实消费调用链 | 无Feature内傅里叶/几何/设备实现，无后端导入UI |

## 12. 实施顺序与剩余工作

先以直接谐波模式接通Document、AudioCreation及假播放端；再连接真实设备和A/B比较；随后接真实函数/几何提供者。首个正常流程为提交音色→固定试听→停止→保存预设→重开恢复，不以这个流程替代即时预览试听的后续验收。

即时塑形试听所需有效状态捕获与取消联动已由Document第18–21节补充；本轮形成消费接线，实际实现、延迟和听感仍待验证。几何质心/径向、三角函数支持、音频质量和平台设备也各有未决；不能用单个直接谐波样例宣称整个音频计算器已完成。

迁移旧交互时仅提取工具与显示行为，旧DSP移入AudioCreation能力审查，设备逻辑移入AudioPlayback，旧全局Workspace不进入本包。

第18轮后的Modeling与数据包已分别形成草案；本次第24轮只补充AudioFeature预览接线，不修改它们的实质设计。下一轮复核MathSemantics的后续领域表达需求。


## 13. 预览试听模式与有界任务合并

requestAudition的来源选择明确区分committed和preview；运行模式区分单次试听与用户显式开启的自动预览。两种选择不能由失败fallback自动改变。用户停止、取消编辑、关闭Feature或设备中断时结束自动预览意图，之后的候选更新不自动重新启声。

单次预览试听绑定所选已接纳候选；下一次候选发布后即失去资格。自动预览只授权当前作者会话中后续已接纳候选的有限试听，不授权后台重开、保存、抢占其他播放所有者或无期限运行。

Feature每个会话仅保留一个最新待处理预览依据，并限制分析/渲染在途数量。初始策略为单个在途任务及一个可替换待处理槽；新候选覆盖尚未启动的旧槽。旧任务取消可以异步完成，未结束前不能因每次拖动继续生成无限任务。停止/取消/关闭不是可丢弃的合并事件。

捕获发生在任务真正开始前，并复核该依据仍为目标候选；若已过期跳过它，处理最新待处理槽，不扫描历史逐个试听。合并窗口和启动频率由实际交互测试决定，不在设计文档编造毫秒延迟保证。

默认只启动完整且达到试听要求的制品。候选过快导致没有结果及时合格时，界面显示“预览准备中”，不能连续播放旧预览来假装跟随最新输入。已开始的旧预览按撤销规则停止，首期允许声音间断；无缝跟随是独立未完成能力，不能靠弱化资格检查实现。

## 14. 预览消费时序

| 阶段 | 必须检查 | 失败或撤销后的动作 |
|---|---|---|
| 候选被Document接纳 | 会话、候选依据、自动预览或单次意图仍有效 | 未接纳输入不进入捕获 |
| capturePreview返回 | 资源完整，捕获消费资格仍开放 | revoked不排队分析；安全释放不再需要资源 |
| 分析/渲染完成 | 来源、完整性、质量、捕获资格及最新目标选择 | 拒绝或缓存可复用数据，不自动播放 |
| AudioPlayback.prepare完成 | 制品仍选中，资格仍开放，格式/路由结果符合要求 | 释放准备持有，不发start |
| 发start前 | 在宿主许可协调边界再次读取目标状态 | 已撤销则拒绝；已发start后撤销则发stop屏障 |
| 收到平台playing | 对应传输归属及停止流程是否已经开始 | 迟到确认不将stopping回退为正常playing |
| 收到stopped/故障 | 对应旧传输与资源持有 | 不结束新传输；未知设备状态阻止下一次start |

候选P2发布时，Document已原子撤销P1资格。Feature处理通知后撤销P1宿主许可，取消准备任务并停止P1传输。准备P2可在预算允许时进行，但其开始播放要等待P1终止确认，不能由新PCM直接覆盖设备缓冲。

若结果数据确与新候选输入等价，可按新捕获依据、质量与条件重新offer；复用的是制品，不是旧target、旧许可或旧播放命令。缓存也受容量限制，不能无限保留所有滑动候选。

2026-11-06 implemented slice: `AudioRenderCache` is an in-memory LRU for complete mono PCM, keyed by immutable render inputs (including song DC policy) and bounded by entry count and total frames; `AudioRenderService` supplies typed harmonic-series/song calls. `AudioCommittedSongCapture` binds a render to one committed `AudioLibrarySnapshot`/Document runtime basis, and `validateCurrentness(in:)` rejects results after revision or runtime replacement. `AudioPreviewSongCapture` binds a selected song/timbre map to `DocumentAuthoringRuntime`'s accepted whole-value preview capture. `AudioPreviewPlaybackCoordinator.startPreviewSongRender` returns a bounded progress/cancellation job, revalidates the revocable permit before admitting complete PCM to the cache, and cancels the active job when its preview is replaced or the authoring lifecycle ends; `validateCurrentness(of:)` provides a consumption-boundary recheck through the coordinator's private runtime. `AudioPCMQualityTarget` checks caller-declared sample rate/frame count and finite-window sample-peak/absolute-mean/adjacent-sample-step criteria, preserving `.unknown` for missing sample evidence and `.notChecked` for omitted criteria. A zero maximum sample magnitude is valid and means exact digital silence. An adjacent-step threshold applies only within the observed PCM buffer; it does not establish continuous-time smoothness or continuity across buffers. This is limited PCM evidence, not comprehensive target-quality acceptance. General resource-closure capture and app-wide/device-route coordination are absent. `FunctionSourceFourierAnalyzer` and `FunctionSourceFourierAnalysisJob` add bounded sampling of a caller-designated function period through existing scalar and condition evaluators, then feed samples to AudioCreation Fourier analysis with progress and cooperative cancellation. Concurrent identical render misses are not coalesced. Generic render-service calls return PCM without progress; use `AudioRenderJob` directly for standalone AudioCreation job progress. The cache stores no quality acceptance, target selection, or playback permission. Full product author sessions, complete target acceptance and host playback orchestration remain unimplemented.

新来源或新候选捕获失败时，保留作者编辑与诊断。不能自动改用已提交版试听；用户可另行明确选择该模式。

## 15. 提交、取消和保存联动

提交、noChange或取消都结束预览作者会话及其自动预览意图，旧预览许可失效。提交成功不自动让声音继续播放；用户下一次试听从captureCommitted创建新目标，必要时经重新检查复用PCM。这样不会把“同一数学值”误当成“同一运行许可”。

取消后必须停止预览试听，但已提交版的固定试听不受此预览会话撤销影响。界面明确当前听的是哪种模式，不用单个playing布尔掩盖来源。设备停止仍在进行时可以显示已取消编辑与“声音停止中”，不能谎称已经物理静音。

预览捕获不能写入A/B固定槽、持久预设或Export。用户选择保留候选需先完成明确作者提交，再重新捕获；不得在保存按钮里静默提交。普通文档保存可以在预览期间执行，仍仅保存已提交版，不改变预览许可。

关闭时，Feature把所有尚未确认停止的传输及资源持有移交App生命周期管理，或等待受控关闭完成。显示组件卸载不能销毁唯一停止回调。中断/路由变化不会自动恢复自动预览；恢复试听需要新用户意图。

## 16. 新增验收规格

全部 **NOT_RUN**。需同时使用可控制完成顺序的Document、渲染和设备夹具；真实声音间断、响应时间及听感另测。

| ID | 控制顺序 | 断言 |
|---|---|---|
| AF19 | P1捕获准备中，P2发布后P1完成 | P1不分析/启动；P2仅使用自身固定输入 |
| AF20 | 高频候选与慢渲染 | 在途任务及待处理槽有界，不重放过时候选 |
| AF21 | prepare完成前cancel，随后prepared返回 | 无start，资源安全回收，自动预览关闭 |
| AF22 | start先发出，随后P2/cancel撤销 | 发stop屏障；迟到playing不恢复许可 |
| AF23 | P1停止未确认而P2已经准备好 | 不同时播放；stateUnknown时不继续start |
| AF24 | commit/noChange/取消结束会话 | 均结束预览许可，不自动升级成已提交播放 |
| AF25 | 用户stop后又有编辑候选发布 | 不重新发声，直到新试听意图 |
| AF26 | 同数据新捕获复用PCM | 新target及许可重新检查，旧资格不复活 |
| AF27 | 正在预览时保存或固定A/B请求 | 保存仅已提交版；预览槽持久化不隐式提交 |
| AF28 | 设备中断/界面关闭及迟到任务 | 不自动续播，停止责任和资源持有不遗失 |

（历史记录：该段写于 AudioPreviewPlaybackCoordinator 与 cancellable preview render job 接线之前；2026-11-06 后续实现与验证见本文件当前状态摘要、`Status.md` 及 `Development.md`。几何提供者、音频质量目标和设备验证仍未实现。）

## 17. 第44轮：作者模式与来源可用性的界面契约

`openAudio` 从同一 Document 读取取得作品身份、作者模式、来源关系、当前可解析性与已提交/有效候选归属，再向 AudioCreation 查询本次实际能力。界面分别表达“作品定义可以保存”“当前来源可分析”“当前制品可试听”“当前制品可导出”，不能合成一个绿色的 `ready`。作品引用失联但记录合法时保留作者内容与修复入口；只有几何径向能力缺席时，直接谐波模式仍可使用，不因产品某方向不可用而禁用整包。

| 作者模式 | 用户操作的对象 | Feature 交给后端的输入 | 不可代替的决定 |
|---|---|---|---|
| 函数映射 | 源函数选择、参数/周期/时间及输出分量映射 | 固定函数签名、Expr/Condition、完整绑定及音频映射 | 变量名、公式外观或图形平滑不决定周期与音频可用性 |
| 几何径向 | 源形状或声音映射中的中心、角度、尺度 | 固定几何定义、中心/径向政策、坐标与误差 | Canvas 绘制轮廓不能替代质心、唯一边界或区域适用性 |
| 直接谐波 | 作者 C/S 系数、DC、频率/相位与混合 | 固定谐波作者值与渲染要求 | 不把系数改动反写函数/形状，也不从 PCM 逆推源 |

旋转形状、旋转音色映射、旋转相机继续是三种不同意图。前两者可能改变分析输入，第三种只改变显示；界面要显示实际被改动的权威对象及共享引用影响。用户想在不影响其他作品的情况下改共享函数或几何来源时，先明确选择独立副本/固定音色；复制闭包或系数转换失败则无部分提交。派生系数“固定为可编辑音色”必须展示失去持续来源关系及近似/截断信息，确认后由 Document 一次提交新的作者候选。

## 18. C/S、声道与质量的消费规则

AudioCreation 返回的 c₀、C、S、分析范围、缺口、符号/相位、截断和误差属于数学分析证据。AudioFeature 可把它们映射为波形/频谱显示，但不能以 Canvas 抽稀点重新合成，也不能把视觉平滑程度当分析精度。C 和 S 是两条独立数学信号；单独试听、显式混合、立体声路由是三个不同选择。选择“只听 C”时不默默加入 S；选择 L/R 之前界面不把 C 叫左声道、S 叫右声道。默认增益不单独归一化两分量，实际删减谐波或衰减必须进入可见回执。

`observePresentation` 至少区分：作品作者依据、最新分析依据与覆盖、当前被选试听制品及其用途质量、设备实际传输与来源版本。形状更新后旧分析/旧 PCM 可作为带版本的说明，但失去跟随新形状的当前资格；已经获准的已提交固定试听仍按旧捕获继续。预览试听在候选撤销后立即失去新启动资格并进入停止屏障；界面可同时显示“编辑已取消”“声音停止中”，不能用一个 playing 布尔把两件事混同。

音频质量按目标判断：有数字系数不等于完整来源覆盖；完整 PCM 不等于严格导出质量；数值峰值合格不等于设备已播放或听感良好。`requestAudition` 要把来源适用性、分析完整性、带宽/截断、有限样本和实际混合/通道政策交给试听目标检查。导出通过宿主另建目标并要求更高证据时，不能复用预览目标的合格标记。晚到低质量候选不自动取代已选高质量制品。

## 19. A/B 比较、预设与保存交接

A/B 槽固定的是可追溯的已提交捕获、音频制品与实际渲染条件：源版本、C/S选择或混合、Fs/N、基频/相位、增益、包络、通道路由、分析/渲染方法及质量状态。比较界面分别显示“条件相同可做受控比较”和“条件不同的两个声音”，不把不同音量、采样率或设备转换隐藏成音色差异。科学意义上的盲测或听觉等效判断未由本流程承诺；用户主观记录不会升级为 DSP 验证。

切换 A/B 先准备目标制品，后按 AudioPlayback 的所有者范围停止当前传输、确认终止，再核对目标/许可并启动下一段。B 准备失败时 A 继续；A 已停止后 B 启动失败则报告实际状态，不静默恢复 A。自动预览候选不能直接进入持久 A/B 槽；用户须先明确提交作品并重新捕获。保存可编辑预设与固定 PCM 快照是不同请求：前者保存作品模式及来源闭包/作者系数，后者保存实际声音及来源说明，不能互换成功回执。

普通文档保存读取已提交内容，拖动中的预览不会混入。预设作者事务成功、Persistence 正式发布、Export 文件交付和 Notebook 块提交均有不同完成边界。宿主端口返回具名回执及来源提交；AudioFeature 不因渲染完成就清除未保存标记，也不因导出成功就声称作品已保存。跨文档独立预设若缺函数/几何闭包必须拒绝，不能仅携带源 Entity ID；失联作品可以原样保留并诊断，不自动重绑同名来源。

## 20. 未来消费者与物理边界

Notebook 接收持续作品引用或固定音频/分析快照，由其自身内容分区保存嵌入；数据实验若接收波形或谱，必须声明采样间隔、分量角色、误差和用途，不能把帧天然当独立统计观测；图形/模型消费需新定义映射，不从频谱柱图生成几何。AudioFeature 只提出交接请求并观察接收方提交，准备成功或播放成功不代表对方内容已创建。

后端边界保持不变：AudioCreation 给出数学/离线音频值，AudioPlayback 只接完整固定 PCM 并报告设备状态，Geometry/FunctionDefinitions 保有源定义，Document 保有事务与目标资格，Canvas 只呈现经选择的场景。Feature 内部可组织工具、比较槽和显示抽稀，但不得实现傅里叶、径向求交、抗混叠、PCM 修补、设备回调或文件发布。几何径向端口和真实听感未就绪时，界面明确受限，不从显示图像造音频作为替代。

## 21. 第44轮行为规格（全部 NOT_RUN）

以下 AF29–AF46 补充 AF01–AF28。假 AudioCreation、Document、AudioPlayback 和宿主回执端可控完成顺序；真实 DSP、几何、设备和听感须分别验证。

| ID | 初始状态与控制顺序 | 必须观察到 |
|---|---|---|
| AF29 | 作品几何来源合法但质心/径向提供者缺席 | 定义可保留；分析/几何试听不可用，直接谐波能力不被一并禁用 |
| AF30 | 函数有数值输出但 Condition unknown | UI显示准入未知，不因图形平滑或数值存在发起合格试听 |
| AF31 | 形状旋转、音色映射旋转和相机旋转分别触发 | 修改对象与分析依据正确；相机旋转不改变声音 |
| AF32 | 派生系数被请求直接编辑 | 要求显式物化/独立模式；不反写源几何或函数 |
| AF33 | 物化谐波预设时缺完整系数/资源或精度说明 | 原子拒绝或清楚报告转换限制，不半提交 |
| AF34 | 单独 C、单独 S、混合与 L/R 输出逐项选择 | 分量与通道不混淆，混合/路由/增益实际值可见 |
| AF35 | 分析角度范围有缺口，但旧 PCM 完整 | 新分析显示缺口；不拿旧音频冒充当前完整音色 |
| AF36 | 低质量预览晚于高质量固定制品完成 | 同目标按用途规则选择，不以完成时间覆盖 |
| AF37 | 作品更新时已提交固定试听正在 playing | 旧制品标来源版本并可继续；不无提示换成新 PCM |
| AF38 | 预览取消后旧渲染和 prepare 迟到 | 不重开许可或设备；界面区分已取消编辑与 stopping |
| AF39 | A/B两槽音量、Fs 或设备转换不同 | 差异可见，不标“同条件受控比较” |
| AF40 | B准备失败；另测A停止后B启动失败 | 前者A继续，后者显示失败而不偷偷恢复A |
| AF41 | 活动预览被请求固定到持久A/B槽 | 需先提交并重新捕获，不借预览句柄持久化 |
| AF42 | 只保存 PCM 快照后重开 | 可恢复固定声音与来源说明，不显示可编辑形状/函数预设能力 |
| AF43 | 渲染完成但文档保存/音频导出尚未发布 | 各回执独立，不清除未保存状态或称文件已交付 |
| AF44 | 跨文档预设仅含旧源ID，源文档不可用 | 独立可编辑预设拒绝；不按名称或旧ID伪恢复 |
| AF45 | Notebook/数据消费者交接准备后源变化或取消 | 按引用/固定关系复核；迟到准备不重复创建接收方内容 |
| AF46 | 包依赖和实际调用链审计 | Feature 无傅里叶/几何/DSP/设备/文件发布算法；后端不导入Canvas/UI |

上述规格全部未执行。假端通过只能验证交接与状态时序，不证明用户实际听到声音、音色差别可感知或六平台设备行为。

## 22. 第61轮：试听意图到实际输出的可观察链

本轮只细化 AudioFeature 的前端/用例协调；AudioCreation 仍拥有数学分析与离线 PCM，AudioPlayback 仍拥有设备传输。`requestAudition` 必须固定作品、已提交或已接纳预览捕获、C/S/混合选择、声道映射、完整帧要求、质量门槛及本次意图归属。Feature 对外不返回一个笼统的 `playing=true`，而按下列证据表达“用户要求什么、准备了什么、设备实际报告什么”。

| 阶段 | 可观察回执 | AudioFeature 的呈现/下一步 |
|---|---|---|
| 源已固定 | 捕获归属、来源关系、完整性/缺失/条件状态 | 可以开始分析；不能声称已有声音 |
| 制品已选 | AudioCreation 制品依据、C/S 分量、PCM 完整性与试听用途质量 | 可申请设备准备；不能声称设备已开始 |
| 设备已准备 | AudioPlayback 实际准备格式、转换、路由及句柄 | 复核 Document 目标许可与路由是否仍适用，再发 start |
| start 已接受 | 服务会话、传输与命令归属 | 显示启动中；不能仅凭命令成功称用户已经听见 |
| 平台报告进展 | `platformStarted`、`dataConsumed`、`deviceBoundaryReached` 等实际可得证据 | 展示证据等级；不可得时标未知，不补造“可听”保证 |
| stop/自然结束 | stopping、terminal 或 stateUnknown、资源持有 | 终止前维持责任；状态未知时不发下一次 start |

只有本次传输的回执可以推进本次试听状态。迟到的旧 `playing` 或 `terminal` 不能改写新传输；在 Document 撤销、用户 stop 或 Feature 关闭后，旧回执不能重新开放启动许可。系统路由变化后准备句柄需重新核对，默认中断并要求新的试听意图；不能悄悄从耳机切到扬声器继续声称“同一次试听”。

## 23. A/B 比较的计划条件与实际条件

A/B 槽固定来源捕获、作者模式、C/S 选择或显式混合、Fs/帧数、基频/相位、增益/包络、离线方法、质量与预期路由。槽的固定保证用户后来编辑不改写比较材料；它不保证设备实际按计划输出。每次 A 或 B 试听另记录 AudioPlayback 报告的实际格式、重采样/声道重排/数值转换、路由设备和证据等级。

比较状态分为三类：**输入条件可比**（固定制品与计划参数符合所选比较政策）、**实际传输条件可比**（两次平台回执的转换和路由符合政策）、**听感结果**（用户主观记录或未来独立实验）。前两项也不自动证明第三项。若 B 准备时设备改变、平台进行了未知转换、A 尚未实际开始或一方中断，界面不能标“同条件 A/B 已完成”；可继续提供“条件不同的两段声音”并列浏览，并列出差异。音量不同不得在前端偷偷归一化后宣称原始音色相同。

切换先处理 A 的停止屏障和终止，再核对 B 的目标许可、已准备路由及资源。B 准备失败时不停止仍可继续的 A；A 已停止而 B 启动失败时准确显示失败，不暗中重播 A。`stateUnknown` 阻止新启动，不能为了比较连续性叠加设备实例。A/B 固定槽若要求保存为作品内容，必须经明确作者事务；会话内比较槽、设备播放位置和用户短暂选择不默认持久化。

## 24. “保存”和跨功能输出接口

`requestPresetAction` 的每个具名操作输出独立的完成回执，不能共享一个 `saved` 或 `success` 标志。

| 操作 | 输出给宿主/接收方 | 谁确认完成 |
|---|---|---|
| 保存可编辑音色预设 | 作者模式、来源关系、固定定义/系数、必要资源、转换损失及 Document 提案 | Document 提交确认作者内容；Persistence 正式发布才确认文件已保存 |
| 固定声音快照 | 选中完整 PCM 字节、来源/方法/质量及独立资源寿命 | Document 提交资源与说明；重开后可播放不等于可编辑原形状 |
| 导出音频文件 | 已提交固定捕获、C/S 与通道政策、完整样本、编码/质量要求及允许损失 | Export 逐项验证与目标发布；不清除 Document 未保存状态 |
| Notebook 嵌入 | 持续作品引用或明确的固定音频/分析快照、展示配置 | Notebook 自身完成块事务；虚拟化显示不改变播放目标 |
| 数据实验接收 | 指定 C/S/混合信号或系数、采样间隔、来源、误差与缺失范围 | DataAnalysis 决定统计角色、实验定义与质量；频谱柱不是原始观测 |
| 图形/模型接收 | 明确数学函数/几何来源及映射意图，而非音频 UI 波形像素 | Plane/Space/Modeling 领域用例决定是否有可定义的几何输出 |

跨文档可编辑预设须有自包含来源或明确仍依赖原文档的引用政策；只有源键而无可访问闭包不得称独立预设。预览捕获不能直接进入持久 A/B 槽、可编辑预设、固定声音快照或正式导出；用户先明确提交候选，再从 committed 状态重新捕获。提交与保存发布之间仍可存在未保存作者状态，不能因声音已经响过或 PCM 已渲染就标已保存。

## 25. 前后端包边界与演进条件

前端只组织塑形意图、可用能力、目标许可、设备回执和内容交接。Geometry 的径向/质心适用性、FunctionDefinitions/数值求值、傅里叶/抗混叠、PCM 编码与设备实时回调分别保留在后端或设备包。Canvas 可显示波形/频谱的抽稀副本，但抽稀点不返回 AudioCreation 作为合成输入，也不作为 DataAnalysis 的默认数据集。

几何塑形还缺真实径向提供者时，界面只开放已证实可用的直接谐波或其他已接线模式，并明确缺口；不能用截图轮廓做静默替代。以后若新增作曲、空间声音或数据声化，需先定义作者权威、输入来源、输出制品与消费用途，再扩展 AudioCreation 或新的领域包；本包不能因有播放按钮就吞入这些后端算法。

## 26. 第61轮消费与回执行为规格（全部 NOT_RUN）

以下 AF47–AF60 用可控 Document、AudioCreation、AudioPlayback 与宿主接收端验证顺序；真实扬声器输出、听感和平台转换另验。

| ID | 初始状态与控制顺序 | 必须观察到 | 禁止出现 |
|---|---|---|---|
| AF47 | PCM 已选，设备 prepare 尚未完成 | 呈现制品准备/设备准备阶段 | 只因 PCM 存在就显示正在听 |
| AF48 | start accepted，平台迟迟不报实际进展 | 显示启动中或证据未知 | 用命令接受冒充已可听 |
| AF49 | P1 撤销后迟到 platformStarted，P2 已待播 | P1 保持停止/终止流程，P2 依许可另行启动 | P1 回执复活旧预览 |
| AF50 | 耳机路由在 prepare 后改变 | 旧准备重检/失效；默认等待新意图 | 静默切到扬声器并称同一次试听 |
| AF51 | A/B 固定输入相同政策，但 B 实际发生未知重采样 | 输入条件可比，实际传输条件标未知/不匹配 | 标同条件比较完成 |
| AF52 | A 已准备但未实际开始，随后切换 B | 如实记录 A 未完成传输 | 把准备成功计为已听 A |
| AF53 | B 准备失败；另测 A 停止后 B 启动失败 | 前者 A 可继续，后者报告失败且不暗播 A | 单一“切换成功”掩盖阶段 |
| AF54 | A 停止状态未知，B 已准备 | 保留旧资源并阻止 B start | 为无缝比较叠加传输 |
| AF55 | A/B 两槽增益不同、平台路由也不同 | 差异逐项显示，可作为非受控并列试听 | 偷偷归一化或宣称科学可比 |
| AF56 | 预览候选仍未提交时请求持久预设/快照/导出 | 要求明确提交及新 committed 捕获 | 预览许可被改造成保存许可 |
| AF57 | 作者预设提交成功但文件发布失败 | 作者状态已改且仍未保存，发布失败可见 | 预设编辑回执被标磁盘保存成功 |
| AF58 | 音频文件已导出，Document 后来又编辑 | 导出回执归固定来源，当前仍未保存 | 导出成功清除 dirty |
| AF59 | Notebook 虚拟化与数据实验接收固定音频并行 | 播放寿命按宿主政策，数据接收含分量/时间/误差 | 波形显示抽稀点自动变训练数据 |
| AF60 | 依赖、公共签名与调用链审计 | AudioFeature 只有前端/组合逻辑；后端不导入 Canvas/UI | Feature 内实现径向、傅里叶、设备或文件发布 |

这些规格通过只证明状态交接与权限时序，不证明真实平台发声、听感差异、几何径向正确或音频编码兼容。具体设备与数学算法要分别提供独立证据。
