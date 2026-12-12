# Data 后续开发目标与状态

状态：**三个目标阶段性完成，均为 Conditional 退出 / 2026-10-30**。旧开发计划的活动状态已终止；原设计、实现、缺陷与验证证据均保留。新序列已按现代 AI 教学 → 训练与设备资源 → 大数据表处理与性能顺序完成 A/B/C。目标一未发现已确认的数学、主要流程或严重交互阻断；新保存诊断断言及学生、辅助技术和设备体验缺口仍为 Unknown。源表/分析流水线 Store 回归为 **3/3 Verified**。目标二 CPU Float64/Plane 当前 Release App 配对观察、checkpoint 闭环与设备限制见验证报告。目标三已复核当前 HEAD 的大表 App 生命周期、文档往返和定向性能；峰值内存、交互延迟分布及低资源设备仍为 Unknown。Data 继续定位为面向学生的数据处理、概率统计、机器学习和现代 AI 基础学习环境。

**Data v1 正式集成：Conditional / 2026-10-30。** `main` 已包含集成源码提交 `ce1f9255`，以及最终验收报告与本索引更新；主线包含 DataAnalysis、DataFeature、Persistence v2、App 宿主资源协调和必要 Plane 活动接线。产品级最终状态以[Data v1 正式集成与产品体验验收报告](../DATA-V1-INTEGRATION-ACCEPTANCE.md)为准；本文件及[阶段验证报告](../03-Validation/Data-First-Slice-Report.md)保留设计与各阶段证据历史，不再作为集成结论的并列摘要。

**目标一/二前次持续执行记录（历史，2026-10-29）：** 当时目标一第一轮阶段 A/B/C 完成复核；阶段 A 未发现新的已确认 P0/P1，阶段 B 保留经验证的数值前向教学和现有职责/文档契约，阶段 C Store 文档往返定向回归 4/4 通过并复用同一源码的 App 交互证据。学生发现性、矩阵编辑成本、完整辅助技术/移动端及大配置资源当时仍属 P2/未知。目标二随后复核宿主、Data、Plane 所有权，沿用既有单一 App 协调器与精度/checkpoint 契约；阶段 C 定向资源协作回归 10/10 通过，并在隔离 App 观察 CPU Float64 与 Plane CPU Sampling 并行，以 Conditional 退出。详情见[目标一历史复核](../03-Validation/Data-First-Slice-Report.md#目标一当前持续目标续进阶段-b与-c2026-10-29)及[目标二当前持续目标阶段 A/B/C](../03-Validation/Data-First-Slice-Report.md#目标二当前持续目标阶段-a-现状审查2026-10-29)。这些历史状态不覆盖本页当前执行门。

**目标一共享运行时工作树前次复核（历史，2026-10-29）：** 复核 `nightcreek/shared-runtime-final-review` 上现代 AI 路线；DataAnalysis、DataFeature 与 App 接线源码相对 `9bea471e` 验收快照无差异，Store 变化仅涉及目标三分析变换结果缓存。当时三项 Attention/CrossAttention/EncoderDecoder Study 保存、打开及重算定向测试 3/3 通过；既有真实 App 证据覆盖相同 AI 控件源码的数值、草稿失效与文档往返。阶段 B 选择不添加新数学或控件，避免把 tokenizer、训练/生成或未由学生证据支持的界面重构当作缺陷。尝试复核缓存失效用例时 Xcode worker 未物化；CUA 未能连接本轮隔离 App 窗口，故这两项明确为 NOT_VERIFIED，不推翻同一 AI 源码已有的真实交互证据。没有产品实现修改；当时目标一阶段性退出。详见[目标一前次共享运行时工作树复核](../03-Validation/Data-First-Slice-Report.md#目标一当前共享运行时工作树复核2026-10-29)。

**目标一前次 HEAD 再审（历史，2026-10-29）：** 在 `nightcreek/data-paused-training-cancel` 工作树重新构建隔离 macOS arm64 App，并实际复核 Attention 查询编辑/重算及解码器手工候选投影编辑/重算；结果符合公式且输入变化后旧结果隐藏。没有新确认的 P0/P1。该轮决定保留现有学生向前向路径，不因“现代 AI”主题自动扩展训练、tokenizer 或生成。学习发现性、矩阵编辑入门负担及完整辅助技术/移动端/大输入资源行为仍是 P2 未验证项。审查未保存临时示例、未改产品代码；详见[前次复核记录](../03-Validation/Data-First-Slice-Report.md#目标一现代-ai-教学当前-head-阶段-a再审2026-10-29)。其当时的目标推进状态由本页现行目标表覆盖。

**目标一提交 `9bea471e` 的阶段 A 历史复核（2026-10-29）：** 复核多层 decoder 测试补强后的当时 HEAD。自现有真实 App 验收源码快照以来，Data 产品运行源码未变化；隔离 App 实际复核了 Attention 查询编辑后旧结果失效、显式重算值与手算一致，以及 decoder 教学中间量/候选 softmax 展示。多层 decoder 另有包级级联/因果测试 10/10。没有新增 P0/P1。学生发现性、CUA AX 与 XCTest 中文 label 差异的 VoiceOver 含义、窄屏/动态字体/移动端、学生学习成效及多层配置真实 App 交互继续作为 P2 未知，不因 App 构建或包测试而宣称通过。临时交互未保存，隔离 App 已退出，未改产品代码；详情见[历史阶段 A 源码复核](../03-Validation/Data-First-Slice-Report.md#目标一当前-head-阶段-a源码复核2026-10-29-9bea471e)及[历史交互补验](../03-Validation/Data-First-Slice-Report.md#目标一阶段-a隔离-app-当前快照交互补验2026-10-29)。

## 产品边界

Data 面向学生，提供数据处理、概率统计、机器学习和现代 AI 基础学习环境；不转向专业研究平台。真实数学计算、可检查的中间结果、清楚的输入/来源语义和入门友好的交互是共同约束。产品总览见 [Data 产品总体设计](Data-Product-Design.md)。

## 既往目标序列的状态与承接记录（历史）

**前次目标序列记录（历史，2026-10-29）：** 当时目标一阶段 A/B/C 退出，目标二进入阶段 C Conditional 验收。复核未发现已确认 P0/P1 数学或主要流程阻断；第二轮将候选输出投影限制在已选 decoder 隐藏表示和手工候选配置内，真实 App 已验证编辑、结果失效、重算及文件冷启动恢复。UI XCTest Runner 在自动化模式启动阶段超时，故自动化 UI 用例未获断言结果；真实界面验收由隔离 App 手工完成。辅助技术、窄视口、移动平台、学生学习效果及大配置性能仍为未知/P2，不据此声称通过。该序列结论保留作证据，不能覆盖下方当前执行表。详细设计见 [DataAnalysis 设计 §29](../02-Packages/DataAnalysis/Design.md) 与 [DataFeature 设计 §71](../02-Packages/DataFeature/Design.md)，验证见[目标一第二轮阶段 C 记录](../03-Validation/Data-First-Slice-Report.md#目标一第二轮阶段-cdecoder-候选输出投影实现与真实-app验收2026-10-29)。

**目标一新序列第一轮阶段 A/B/C 复核（2026-10-29）：** 核查当前 Data 产品/Package 设计、AI 路线源码与隔离 macOS App。既有实机检查确认分类与 Attention 路线分离，单查询和交叉注意力小样例与手算相符，查询变更使旧结果失效，Missing/Invalid 分析输入被逐格诊断且保留旧输入。DataAnalysis 执行数学，DataFeature 提供受控参数/结果视图，App Store 持有文档配置与异步任务；Study 保存/重开证据沿用既有 Store 与 App 记录，本轮未重复冷开。无已确认 P0/P1 数学、状态或集成缺陷。目标控件 XCTest 中文 `label` 通过；CUA AX 树有些只显示 identifier/value。临时 VoiceOver 核验确认设置可开启、字幕面板选项可用，但字幕文本未进入当前 CUA 可观测窗口，因此没有证明朗读通过或失败。阶段 B 决定保留现有控件、标识和中文 label，不添加重复修饰；这项差异保留为 **P2 验收缺口**。学生发现性、矩阵输入门槛、窄视口、Dynamic Type、完整 VoiceOver/键盘、移动端和任意形状数值正确性仍未知。Tokenizer、自然语言 embedding、训练型 Transformer 和生成模型属于尚未设计/实现的扩展范围，不把它们当当前缺陷。完整问题分类见[目标一阶段 A 复核记录](../03-Validation/Data-First-Slice-Report.md#目标一新序列第一轮阶段-a复核2026-10-29)及末尾补记。

**旧序列目标一阶段 B/C 记录（2026-10-29）：** 对照宿主源码后更正了 `package-map.json` 中“宿主未执行全栈计算”的过期状态；未改变实现或接口。默认单列捕获导致 LayerNorm 单维退化且界面已有提示，作为未有学生观察证据的 P2 体验风险保留。该旧序列退出判断仅作历史记录，不覆盖新序列当前阶段；详情见验证报告同日记录。

### 新序列承接边界

- 旧轮次状态及其“退出/完成”结论均为历史证据，不能覆盖下表的新序列状态。既有代码和产物仍是当前实现的一部分；只有本轮新序列重新审查/验证过的事实才记作新序列证据。
- **目标二旧序列证据：** CPU Float64/GPU Float32 身份、批次 checkpoint、取消/恢复、Data Store 与 App 宿主协调已在旧序列完成 Conditional 验收。真实隔离 App 曾验证 CPU Float64 checkpoint 冷启动恢复，以及 GPU Float32 在 Plane CPU 采样/视口交互期间暂停、空闲恢复、保持精度并安全取消；也有 GPU 前后台与文档 checkpoint 冷启动证据。共享 Runtime 阻塞已解除，相关接口和限制见[共享 Runtime 验收记录](App-Hosted-Resource-Cooperation.md)。Plane GPU/GPU 竞争、自然压力投递、其他平台、可靠吞吐分布、功耗与峰值内存仍未验证。以上是目标二新序列 A 阶段的审查材料，不替代新序列审查。
- **目标三旧序列证据：** 大表全生命周期已有阶段 A/B 设计与部分 Release 测量/缓存实现；当时记录的测试 worker 与变更后实机复测缺口继续保留在验证报告。新序列必须在目标二完成后重新审查，不把旧目标三阶段 C 状态保留为活动项。

| 顺序 | 目标 | 状态 | 当前边界 |
|---|---|---|---|
| 1 | 现代 AI 教学功能 | **第一轮阶段 A/B/C Conditional 退出** | 保存失败诊断已在 Store 源头中文化；改后 App/Store XCTest 目标构建并启动测试阶段，但新非收敛 SVM 文案断言未执行。此前 Attention/编码器—解码器 macOS 真实前向、结果失效与重算证据仍有效；DataAnalysis 212 项、DataFeature 28 项 SwiftPM 测试通过。源表/分析流水线 Store 回归 3/3 已运行通过。学生学习负担、完整辅助技术、窄视口/移动端、真实 App 冷启动页面及大输入/设备行为仍属 Unknown；详见[阶段 A](../03-Validation/Data-First-Slice-Report.md#新目标序列目标一第一轮阶段-a当前-head现状审查2026-10-30)、[阶段 B](../03-Validation/Data-First-Slice-Report.md#新目标序列目标一第一轮阶段-bml-保存诊断中文一致性2026-10-30)和[阶段 C](../03-Validation/Data-First-Slice-Report.md#新目标序列目标一第一轮阶段-c训练与回归保存诊断中文化2026-10-30)。 |
| 2 | 训练与设备资源管理 | **第一轮阶段 A/B/C Conditional 退出** | CPU Float64 与 Plane 前台交互取得 100/100 暂停态及 100/100 并行态有效观察；4 个训练吞吐窗口、1 个 Plane 可见空闲窗口，以及真实 App 检查点保存/恢复/取消闭环通过。现有 macOS 资源协作 XCTest 10/10 作为先前证据复用。本轮未修改产品代码。阶段 A/B 与阶段 C 证据见[目标二现状与方案](../03-Validation/Data-First-Slice-Report.md#新目标序列目标二第一轮阶段-a当前-head-训练与资源协作复核2026-10-30)、[阶段 C 配对观察](../03-Validation/Data-First-Slice-Report.md#新目标序列目标二第一轮阶段-c当前隔离-app-的-cpu-float64-plane-配对观察2026-10-30)。自然资源压力、GPU/GPU、跨平台、长时间热稳态、峰值内存及能耗仍为 Unknown。 |
| 3 | 大数据表处理与性能优化 | **第一轮阶段 A/B/C Conditional 退出** | 当前代码路径、150,000×4 真实 App 生命周期历史证据、Missing/Invalid/统计一致性、独立进程 v2 往返及过滤/排序定向测量均有证据。无已确认的大表数据正确性阻断；未因单机数据引入额外分页/流式架构。XCUITest runner 可运行并能操作隔离 App/系统 Open 面板，但等待 Data 页面标识失败，故本轮真实 App Open 结果为 Unknown / Blocked Validation；CUA 连接超时是另一自动化通道问题。没有直接读取 TCC 数据库，精确授权条目 Unknown。独立进程核对最终 UI 保存档成功；Release 包级过滤/排序定向测量复现。App 峰值内存、交互延迟分布、持续负载、宽表/长文本完整生命周期及低资源设备仍为 Unknown。详见[目标三阶段 A/B/C 当前 HEAD 收束复核](../03-Validation/Data-First-Slice-Report.md#新目标序列目标三第一轮阶段-abc大数据表当前-head-收束复核2026-10-30)及[阶段 C 阻塞恢复与收束复验](../03-Validation/Data-First-Slice-Report.md#阶段-c-阻塞恢复与收束复验2026-10-30覆盖目标三自动化冷启动状态补记)。 |

**旧序列目标三阶段 C 最新状态（2026-10-30）：** **Verified：** 真实 App 的保存→退出→冷启动→Open 页面断言；独立进程对 UI 最终保存档的表格身份、149,998 个有效值、1 个缺失、1 个无效、统计依据及归档摘要复核；150,000×4 生产过滤/排序的两组五次定向测量。**Blocked Validation：** XCUITest runner 能初始化并运行，但文件面板目录列表 selector 未命中文档，自动化 Open 断言未通过；未直接读取 macOS TCC 数据库。该失败不推翻真实 App 手工验收，也不是已证实的产品解码错误。**Unknown：** App 冷开峰值内存、交互延迟分布/P95、持续响应性、导入响应性、其他数据形状/设备及能耗。阶段结论 **Conditional**，不把单机单形状算法测量外推为 App 级性能保证。此复验收束旧序列遗留，不改变新序列目标顺序。详见[阶段 C 阻塞恢复与收束复验](../03-Validation/Data-First-Slice-Report.md#阶段-c-阻塞恢复与收束复验2026-10-30覆盖本节此前的-unknown-状态)。

**目标三旧序列阶段 C 首轮恢复记录（历史，后续复验覆盖，2026-10-30）：** 按用户本轮要求复核既有恢复记录及外接盘测试产物。XCUITest runner 能初始化并启动隔离 App；最小 Data UI 测试在既有 cell TextField selector 失败。目标大表 UI Open 两次都未能在文件面板列出/选中往返文件，因此当时真实 App 安装与重开断言仍为 **Unknown，UI 选择步骤 Blocked Validation**。独立进程 150,000×4 文件往返、身份/值/缺失状态/全样本统计及生产变换/排序定向测量保持 **Verified**，当时目标三旧序列阶段 C 以 **Conditional** 收束。后续复验状态见下方最新状态。

**目标三阶段 C 自动化与大表收束状态补记（2026-10-30）：** 已确认 XCUITest runner 能启动并驱动隔离 App 与 Open 面板；待 Data 页面分页标识断言失败，不能区分文件未完成安装与 UI/AX 标识未匹配，因此当前 App 冷开 Open 结果仍 Unknown，自动化验收为 Blocked Validation。另以独立进程检查器重新核对最终 UI 保存档：150,000×4、首值 124、149,998 个有效值、1 个 Missing、1 个 Invalid、统计依据及文档摘要均一致。Release 包级五次测量过滤中位约 0.05043 秒、稳定排序约 0.00682 秒；这不是 App 交互/导入性能。峰值内存、P95 响应、持续负载、低资源设备仍 Unknown。测试 runner 能合成 UI 操作，但没有读取 macOS TCC 数据库，故精确权限条目 Unknown。总体 **Conditional**，详细证据与 fixture 校验边界见[阶段 C 阻塞恢复与收束复验](../03-Validation/Data-First-Slice-Report.md#阶段-c-阻塞恢复与收束复验2026-10-30覆盖目标三自动化冷启动状态补记)。

**目标三旧序列阶段 C 直接 Open 复核（2026-10-30）：** 另以独立隔离 App 冷启动并进入 Data；此临时构建来自 `1c6867ed`（`e1e3b932` 后续提交）。系统 Open 面板经“前往文件夹”成功列出并选中外接盘 `150k-roundtrip.emathica`，已点击 Open。打开后的两次 AX 读取超时，故文档是否完成安装仍为 **Unknown / Blocked Validation**，没有判断为产品解码失败。隔离 App 确认退出，主 App PID `61656` 未动。数据层 150,000×4 独立进程保存/新进程重载与定向算法测量继续为 **Verified**，Stage C 状态仍 **Conditional**；App 级峰值内存、页面响应性、宽表/长文本及跨设备结果仍未验证。细节见[验证报告追加复核](../03-Validation/Data-First-Slice-Report.md)。这次复核不改变新序列目标一的顺序和状态。

**旧阶段 C 冷启动续记（2026-10-30，保留历史）：** 曾修正 decoder Open 面板测试的 Return 键与目录选择步骤，并以全新 DerivedData、匹配的隔离 Bundle ID 复核。XCTest 仍停在 `app.launch()` 的 PID 等待路径；隔离 App 实际运行，300 秒后停止且没有有效 `.xcresult`，未取得文档重开断言。这排除了旧 DerivedData 或 Bundle ID 不匹配作为单一原因，但不证明 App 解码失败。详见验证报告“全新 DerivedData 有界复核”。

**目标二阶段 C 最新增量（2026-10-29）：** 修复用户取消训练时先清内存检查点、异步清理文档的失败窗口。训练取消只有在旧 durable checkpoint 已从 Data 文档成功清除后才报告空闲；写入失败标记 `.failed` 并提示旧文档在恢复写权限且成功保存之前仍可能冷启动恢复。macOS 定向测试现覆盖取消资源槽释放、已持久化 host-yield checkpoint 的成功清除和冷启动、写入失败保留完整归档、权限恢复后保存及重开。证据见[取消时清除持久化训练检查点](../03-Validation/Data-First-Slice-Report.md#目标二阶段-c取消时清除持久化训练检查点2026-10-29)。这是已提交的数据持久化正确性修复，不改变训练数学、精度或共享仲裁契约。阶段 C 仍未完成 GPU/GPU、自然系统压力、跨平台及可靠性能/能耗验证。

**目标二阶段 C CPU Float64 / Plane 真实交互复核（2026-10-29）：** 在 Bundle ID 可确认的隔离 macOS Debug App 中，8 行 CPU Float64 训练与 Plane `x²` 视口拖动并存；训练运行、内存 checkpoint 暂停及同进程显式继续期间曲线均保持 `current`。运行态四次连续拖动的 frame/sampling 为 7.47–14.54/25.11–26.88 ms；暂停态五次观察为 6.36–25.68/14.11–30.71 ms，其中多次拖动期间有 viewport target 被 supersede。AX 指标不是端到端交互延迟，不能据此比较等价性、吞吐或 P95。练习文档未保存，App 退出后实例确认关闭。结果与证据限制见[当前工作树绑定的 CPU Float64 / Plane 交互复核](../03-Validation/Data-First-Slice-Report.md#目标二阶段-c当前工作树绑定的-cpu-float64--plane-交互复核2026-10-29)；目标二继续阶段 C，不据此调整训练或采样算法。

**GPU Float32 数值验证补充（2026-10-29）：** 当前 macOS arm64 Metal 环境下，DataAnalysis 既有定向用例 5/5 通过：MPSGraph 梯度与独立中心有限差分比较、同一 Metal 设备上的 checkpoint 续训、全批次及 mini-batch 收敛对 CPU Float64 参考，以及不同特征数/类别比例下的收敛与 holdout 误差边界。详细命令、用例与外接盘构建目录见[GPU Float32 数值验证](../03-Validation/Data-First-Slice-Report.md#目标二阶段-cgpu-float32-数值与参考路径验证2026-10-29)。这些测试不代表 Plane GPU/GPU、实际热/内存压力、跨平台或可靠性能/能耗验收。

**宿主失败诊断修正（2026-10-29）：** 阶段 C 审查发现 AppCoordinator 会将任意失败且不可自动恢复的 Data 训练任务误报为 checkpoint 写入失败。现改为保留 Data 诊断所有权，只向宿主状态栏显示查看 Data 详细诊断的通用提示；`AppComputeResourceCoordinatorTests` 3/3 通过，包含工作区估算溢出的真实 Store 失败状态。证据见[宿主协调器失败诊断修正](../03-Validation/Data-First-Slice-Report.md#目标二阶段-c宿主协调器保留训练失败诊断2026-10-29)。不改变暂停/恢复策略或精度契约。

**目标二阶段 C 前后台真实 App 补充（2026-10-29）：** 独立 macOS Debug Bundle 中实际运行 CPU Float64 神经网络训练；Cmd+H 进入后台后，当前 App `scenePhase` 路径请求暂停，训练在批次边界停止并把 checkpoint 写入已保存的 `.emathica`；重新激活后经宿主稳定窗口自动恢复，仍为 Float64，随后从 UI 取消并确认检查点清除、文档已保存，最后退出并确认隔离 Bundle 进程结束。该次真实生命周期证据见[真实 App 前后台训练生命周期](../03-Validation/Data-First-Slice-Report.md#目标二阶段-c真实-app-前后台训练生命周期2026-10-29)。它不提供吞吐/延迟分布、能耗、热压力或移动设备证据；阶段 C 继续。

**目标二阶段 C 配对测量输入诊断（2026-10-29）：** 外接盘原合成 CSV 已不存在，已重建固定 512 行、8 个数值特征的二分类 CSV，并在独立 Bundle ID 的当前隔离 App 中实际导入 512 行、9 列；CPU Float64 训练配置也已设为 32 个隐藏单元、1,000,000 轮、batch 32、learning rate 0.03、seed 20261029。Plane `x²` 页面可由 AX 观察到当前采样状态，但 CUA 的窗口坐标拖动和滚轮/坐标输入均返回 `noWindowsAvailable`，经 Raise 和按 Bundle ID 重新绑定仍无法投递；因此没有启动训练，也没有把任何 AX 旧计时或自动化调用耗时计入交互样本。隔离 App 已退出，未保存导入文档，主 App 进程未动。此次状态与输入通道诊断见[配对测量输入通道记录](../03-Validation/Data-First-Slice-Report.md#目标二阶段-c配对测量输入通道诊断与合成数据重建2026-10-29)。配对性能验收尚未开始，维持阶段 C；不据此修改 CPU 让渡策略。

**目标一现代 AI 教学复审补充（2026-10-29）：** 对当前产品源码复核确认了多层 decoder 级联路径存在直接数学验证覆盖缺口，但未发现已确认的生产公式错误；不因缺失训练/tokenizer/生成机制而误报当前受控前向教学有缺陷。阶段 B 保持数学、Study schema 和 UI/宿主契约不变，阶段 C 补充两层级联、跨层因果性和最终输出投影测试，`TransformerEncoderDecoderTests` 10/10 通过。没有重新启动 App；此前同一产品源码版本的单层 Attention/decoder 候选投影真实 App 验收继续有效，但不覆盖多层 App 运行。学生发现性、完整辅助技术、窄视口、移动端与大配置资源仍未知。详见[目标一复审：多层解码器计算覆盖](../03-Validation/Data-First-Slice-Report.md#目标一复审多层解码器计算覆盖2026-10-29)。目标一没有已确认 P0/P1；多层 decoder 的包级数学验证缺口已关闭，用户体验未知项不被假定通过。

## 旧序列状态摘要（历史记录）

以下状态摘要反映此前的活动计划，仅供追溯；当前唯一活动项以本页顶部“当前执行门”和状态表为准。

**目标一最新复核（2026-10-28）：** 按当前执行入口重新审查 Attention 到两层编码器栈的 macOS 实际流程、关键数学值、参数变化时的结果失效及 DataAnalysis 定向测试；未发现 P0/P1 或主要学习流程的已确认严重缺陷，因此维持目标一完成状态，不添加未经问题驱动的功能。窄窗口、Dynamic Type、完整辅助技术、移动端及学生学习效果仍未知。复核证据见[现代 AI 教学现状复核](../03-Validation/Data-First-Slice-Report.md#目标一第一轮阶段-ac现代-ai-教学现状复核2026-10-28)。

**目标二阶段 C 当前状态（2026-10-29）：** Data/Plane/App 宿主资源仲裁策略已正式接受，最小 App 宿主实现已提交于 `2b41843c`。App 宿主持有资源信号、前后台状态和恢复迟滞；Plane 路由进入前先让 GPU Float32 训练安全暂停；CPU Float64 训练保持低优先级单 worker `.utility`；Data Store 仅按既有 checkpoint 契约暂停/恢复。定向 Store 和 AppCoordinator XCTest 覆盖 CPU/GPU 训练身份保持、Plane 路由准入、自动恢复门槛、手动暂停保护、checkpoint 写入失败重试，以及注入热/低电量/内存/前后台事件后的安全暂停与稳定恢复。近期只重跑了三个宿主定向用例，未重复已通过的 checkpoint 失败/重试测试。另补齐大文档异步解码期间 Store 作者变更/保存互斥，并由 80,000 行文档回归通过；此项不解决 AppKit 冷开面板问题。当前 PlaneFeatureApple 采样没有 Metal GPU 负载；因此成功 Plane 采样并发、GPU 对 GPU 竞争、CPU 响应时延、自然系统压力/生命周期通知与跨平台设备行为均未验证。Plane 运行中负载租约、显式让渡/取消和结果接纳回执没有已评审的共享契约；由 App 集成/共享运行时任务负责评审，本目标不在 Data 或 Plane 中擅自新增公共 API。Data/App 已完成首期安全路由协调，但目标二整体验收需待该依赖解除后再关闭。详见[宿主资源仲裁实现与验证记录](../03-Validation/Data-First-Slice-Report.md#目标二阶段-c-app-宿主资源仲裁首片2026-10-28)与[checkpoint 写入失败验收](../03-Validation/Data-First-Slice-Report.md#目标二阶段-c-暂停检查点写入失败与重试验收2026-10-28)及[异步打开并发保护验收](../03-Validation/Data-First-Slice-Report.md#目标二阶段-c-补充异步文档打开期间-store-并发保护2026-10-29)。

**共享 Runtime 后续复核（2026-10-29）：** 补齐了 Plane 公式预览选区拖动活动信号和离开 Plane 前的采样取消/等待；App 使用工作区 UUID 隔离旧 handler 与退出回调。Plane 取消和选区事件专项测试 3/3、App Coordinator 状态测试 2/2 通过。既有 CPU Float64 / GPU Float32 同 App Plane 交互、CPU checkpoint 冷启动继续和取消证据仍有效；不重复其 checkpoint 验证。Plane 没有 GPU Sampling，因此 GPU/GPU 竞争仍无验证对象；系统自然压力、跨平台、可信延迟/吞吐分布、峰值内存及能耗测量仍由目标二阶段 C 后续验收。

**目标二运行期接口源码复核（2026-10-28）：** Data/App 宿主准入边界仍有效；PlaneFeatureApple 虽有模块内请求代次观察器，但仅报告 coordinator 返回 ticket 与候选丢弃，App 没有消费方，也没有已评审的运行期负载租约、协作取消或结果接纳回执。待评审方向为 PlaneFeatureApple 向 App/共享运行时报告负载与让渡结果、App/共享运行时向 Plane 发出让渡请求并复用现有 Data Store 暂停/恢复职责；Plane 保留采样/结果有效性判断，Data 与 Plane 不直接互调。该接口所有权依赖由 PlaneFeatureApple 与 App/共享运行时责任方评审；目标二不在 Data 内扩展跨模块公共 API。源码证据与影响见[Plane 运行期资源契约源码复核](../03-Validation/Data-First-Slice-Report.md#目标二补充阶段-a-plane-运行期资源契约源码复核2026-10-28)。

**目标二第 2 轮 App 本地生命周期修复（2026-10-28）：** 阶段 A/C 确认并修复一个独立于共享契约的竞态：Plane 入口等待 GPU 训练暂停期间页面退出，旧入口仍可能在等待后返回成功。AppCoordinator 现用入口身份及调用任务取消状态拒绝过期准入，Plane SwiftUI 宿主在创建模型前再次确认任务仍有效。1 项 GPU 实际暂停竞态用例先复现失败、修复后通过；GPU 成功准入、检查点失败重试、CPU Float64 并行三项回归也通过。未改变共享 API。Plane 运行时租约/让渡结果接口、真实 Plane GPU 负载竞争等依赖仍未解除，目标二继续。证据见[目标二第 2 轮 Plane 入口取消验收](../03-Validation/Data-First-Slice-Report.md#目标二第-2-轮-plane-入口取消与-gpu-让渡竞态2026-10-28)。

**目标二阶段 B 正式精度决策（2026-10-26，已解除阻塞）：** 用户确认 CPU Float64 保留为可验证参考，GPU Float32 是显式单精度模式；不要求 Float16/BFloat16；checkpoint 绑定完整 provider/精度/模型/优化器/实现/训练/RNG/行序状态，跨精度及未经验证的跨 provider 续训拒绝；容许经依据验证的浮点差异；资源调度不得改精度或数学配置。正式契约及兼容矩阵见 [DataAnalysis 设计 §21](../02-Packages/DataAnalysis/Design.md#21-神经网络-cpugpu-精度与恢复契约目标二第-6-轮阶段-b-2026-10-26)。阶段 C 已为当前小型单隐层网络补独立中心有限差分梯度及 checkpoint 身份/schema 负例；其余广泛数值范围、跨设备/平台和自然资源压力证据仍未完成。

**目标一重新审查结论（2026-10-27）：** 前序退出复核保留为历史记录。本轮确认 Attention 样本捕获失败不提交任何新输入；原有效 Study 与结果保持一致，诊断位于结果之前并说明旧输入保持不变，因此没有新的已确认教学阻断或严重缺陷。主要数学路径、学习路线和文档恢复已有前序真实 App/定向验证。窄视口、Dynamic Type、完整 VoiceOver、移动端和学习效果仍为未知。目标一满足当前阶段性退出条件，转入目标二。多头/编码器资源准入问题归入目标二处理。

**目标一第一轮阶段 A 复核与阶段 B 决定（2026-10-28）：** 当前 Attention 与简化编码器路径已有真实缩放点积、投影/多头、正弦位置编码、可见范围、残差/LayerNorm/前馈、多层全序列计算、可编辑作者参数、中间结果追踪、文档恢复重算，以及默认分类练习到 SVM/神经网络训练和实验恢复的实机证据；此次补充验证未发现阻断主要学习流程的 P0/P1 缺陷。AI 路线与关键说明使用中文，ReLU/GELU 等标准术语附近有作用说明；未确认必须修改的中文语义缺陷。阶段 B 选择不新增 Transformer 数学机制或 UI 交互：已有机制符合当前明确的学生前向学习目标，继续添加词表/embedding/下一符号预测会引入当前尚未定义的输入 token 表示及词表语义；它们是后续能力候选，不伪装成本轮缺陷。按用户约束保持可控 UI 和既有后端契约。阶段 C 无代码改动；以当前实现和复核证据满足目标一阶段性退出条件。窄视口、Dynamic Type、完整辅助技术、移动端及教学效果研究保留为未知，目标二继续负责训练任务与设备行为。

**目标一阶段 A 执行入口复核补充（2026-10-28）：** 依当前入口重新打开隔离 macOS App 检查路线、默认 Attention 数值和查询编辑后状态；样例分数/权重/输出与既有参考一致，改动查询后旧结果立即失效。没有新确认的 P0/P1；学习路径发现性、矩阵编辑入门体验无学生观察证据，继续列为 P2 未确认风险；窄屏、Dynamic Type、完整辅助技术、移动端和学习效果仍未知。现有目标一“不新增功能、维持阶段性退出并进入目标二”的判断不变。完整本轮复核见[验证报告：目标一阶段 A 执行入口复核](../03-Validation/Data-First-Slice-Report.md#目标一阶段-a-执行入口复核现代-ai-教学2026-10-28)。

**目标一交叉注意力迭代退出结论（2026-10-28）：** 在既有多查询注意力只接受独立 Q 与共享 K/V、投影式自注意力仍以同一 X 生成 Q/K/V 的基础上，新增单头投影式交叉注意力作为独立教学能力。投影、权重和输出由 DataAnalysis 真实计算；参数可编辑并保存于当前 `.emathica`，重开后由宿主重算。定向 Store XCTest 与 macOS App 跨进程保存/重开均通过。坏分区负例、窄屏、完整辅助技术、移动端和学生学习效果不在本轮实证范围，保留为未知/后续；未发现阻断主要学习流程的已确认严重问题。目标一退出，按顺序继续目标二阶段 C。

**目标一第 3 轮退出补充（2026-10-28）：** 当前交叉注意力结果区已用默认折叠详情展示后端已有的 Q/K/V 投影及所选查询点积、缩放分母和分数；DataFeature 22 项测试、隔离 Debug App 构建与真实 macOS 小样例查询切换验收通过。未变更后端、Store 或公共接口。大输入布局、窄视口、Dynamic Type、完整辅助技术、移动端和学习效果仍未知。详见 [DataFeature 设计 §65](../02-Packages/DataFeature/Design.md#65-交叉注意力投影与分数中间值受控展示目标一第-3-轮阶段-b-2026-10-28) 和 [本轮验收记录](../03-Validation/Data-First-Slice-Report.md#目标一第-3-轮阶段-ac交叉注意力中间结果可观察性2026-10-28)。

**目标二资源策略执行确认（2026-10-28）：** 用户确认按 [Data 产品设计 §7](Data-Product-Design.md#7-app-宿主的前台交互与后台训练仲裁已接受2026-10-28) 既定 Data/Plane/App 职责边界和安全优先级继续阶段 C。不得因执行便利新增未经评审的跨模块公共接口、改变训练精度或复做已通过 checkpoint 检查；优先完成现有宿主协调器验证，并在缺少 Plane 运行期任务契约时登记 App/共享运行时依赖。

**目标二阶段 C 宿主路由准入验收补充（2026-10-28）：** AppCoordinator 在进入 Plane 前请求 GPU Float32 安全批次暂停，并确认训练已结束；当前暂停检查点未能持久化时拒绝准入，提示返回 Data 保存，显式保存后可重试。新 App 宿主 XCTest 3/3 通过：CPU Float64 正在推进时可与 Plane 采样请求并行；GPU Float32 在 Plane 模型创建前暂停、Plane 活跃时保持暂停、离开后恢复且不变更精度；非持久化检查点会阻止准入，保存重试后通过同一 GPU Float32 profile 恢复。另有一项 AppCoordinator 状态转移测试通过，覆盖注入 serious/critical thermal、低电量开关、memory critical/normal 和后台/前台切换时暂停并稳定恢复 CPU Float64。测试不证明默认 Plane 曲线获得成功结果，也不是 GPU/GPU 负载对打；当前 PlaneFeatureApple 采样路径没有 Metal 调用。自然系统通知和压力、采样成功结果及 CPU 响应时延仍未验证。详见[宿主准入验收记录](../03-Validation/Data-First-Slice-Report.md#目标二阶段-c-宿主-plane-准入checkpoint门槛与-cpugpu-协作验收2026-10-28)。

**目标二第 1 轮退出边界（2026-10-28）：** 按用户接受的职责边界，Data/App 首期资源安全协调和当前 macOS 注入信号测试已完成；目标二整体尚待 App 集成/共享运行时评审 Plane 运行期任务租约、让渡/取消和结果接纳契约，并建立成功 Plane 负载竞争验收。没有在 Data/Plane 内擅自新增共享 API。本依赖未解除期间可继续独立的目标三工作，但目标二不能标记整体验收完成。

**目标三第 1 轮阶段 A/B/C（2026-10-28）：** 当前 `DataTable` 仍以全量行身份与逐列单元格数组驻留；100 行分页和 500 点图表抽稀只限制呈现，排序仍构造全表 RowID 映射。真实 App 既有一次 150,000 行导入观察为 2.7–3.4 秒、RSS 333–348 MB；同一优化构建 CLI 150,000×4 行 CSV 五次独立进程基线预览/导入中位数 37.913/73.962 ms、峰值 RSS 中位数 60.916 MB。最终 UTF8View 连续存储实现预览/导入中位数 39.372/75.625 ms、RSS 中位数 54.362 MB（约 -10.8%）；DataAnalysis 202 项与 DataFeature 22 项测试通过。此处只完成 CSV 输入缓冲首片，不是完整大表生命周期闭环。Stage A/B/C 方案和结果见 [DataAnalysis 设计 §27](../02-Packages/DataAnalysis/Design.md#27-大表首轮阶段-ab-csv-utf-8-输入缓冲复核与减副本2026-10-28) 与验证报告目标三第 1 轮记录。

**目标三第 2 轮阶段 C 当前状态（2026-10-28）：** Persistence 多分区流式读取、DataTable 二进制 v2 codec、Store 同时流式恢复 DataTable 与 checkpoint、旧 JSON v1 打开并在下次保存迁移至 v2 均已实现。DataTable codec、旧档迁移、常规表格保存/重开、普通 checkpoint 恢复、150,000 行 Store 打开/保存/重开、全量训练分割检查点与大表同档暂停保存/独立 Store 重开，以及 CRC 失败候选不安装等定向 XCTest 7/7 通过；Persistence package 15/15 通过。大表训练分割使用的一次性 RowID→行号映射避免了原先逐行 `firstIndex` 的平方级扫描。对既有同一 150,000×4 CSV 的三次独立 Release 进程复测已验证 v1/v2 解码后 `DataTable` 完整值相等，并记录保存/打开 RSS 和耗时大幅降低。联合生命周期测试直接调用 Store，并非用户 App UI/跨进程冷启动；也未做跨平台测试。当前 DataTable 在打开后仍完整驻留内存，文档 codec 不提供磁盘分页。证据见[目标三第 2 轮阶段 C](../03-Validation/Data-First-Slice-Report.md#目标三第-2-轮阶段-cdatatabledocument-v2-流式实现与基准对照2026-10-28)。

### 目标二前序实现记录（2026-10-26；保留为历史证据，等待新目标顺序复核）

**目标一退出审查：通过。** 已有 Attention→输入投影/多头→位置与可见范围→编码器块→多层编码器的主要前向教学路线；配置可调整并进入当前 Data 文档，结果和分步中间量可重算/查看。历史包测试和真实 macOS App 保存重开证据覆盖了关键数学与作者流程。未验证设备、长任务取消、视口与辅助技术如实保留，分别承接目标二/三；现有证据未发现阻断主要小样本学习流程的严重问题。

**目标二现状审查：完成。**

- **P1 训练不可恢复：** `NeuralBinaryNetworkTrainer.fit` 每次从配置 seed 重新初始化权重并重新生成 epoch 顺序，只返回完成模型；没有可编码训练检查点、暂停结果或从中间批次恢复的入口。保存的 `NeuralBinaryNetworkExperimentRecord` 是已完成实验，`retrain` 从头重训，不等同断点续训。
- **P1 任务所有权不符合目标边界：** 神经网络面板在 DataFeature 私有 `@State` 中创建与取消 `Task`、保存进度和运行结果。DataDocumentStore 只接收完成后的实验记录；它对 Transformer 栈持有的宿主异步任务不能代表神经网络任务已被共享协调。后续由受控组件向宿主发送配置/控制意图，宿主拥有任务身份、文档会话关联和结果接纳。
- **P1 取消路径不完整：** 当前训练只在 epoch 与 batch 开始处检查取消。一个配置 batch 可以覆盖全部训练行；训练集标准化、每轮完整损失扫描和 holdout 评价没有合作式检查。真实 App 已验证短任务运行和进度；本轮未做耗时任务。SVM 的真实取消证据不证明神经网络取消。
- **P1 设备能力缺口：** 当前神经网络是 DataAnalysis 内的 Swift 标量 CPU 实现。项目没有已接入神经网络的 GPU/张量 provider，也未发现共享 CPU/GPU、内存、电池或热状态协调服务；`NumericalComputation` 当前公开能力为实数标量求值，不是张量训练后端。
- **P2 资源证据边界：** `NeuralBinaryNetworkMemoryEstimate` 是训练工作区估算，文案已说明不含来源快照和运行时开销，也不代表可用设备内存或时长。没有实测内存压力或跨平台设备资源行为，不能把估算当调度保证。

阶段 B 先定义 DataAnalysis 可序列化、与固定训练输入/算法版本绑定的恢复状态；以不改变当前 SGD、行序和数值累加顺序的安全批次边界实施暂停及 checkpoint。宿主负责 checkpoint 持久化、任务取消/恢复、请求新旧隔离和设备资源观察；DataFeature 仅保留受控参数/状态呈现与意图回调。CPU/GPU provider 是否需要新的共享契约，要先核对现有数值模块能力并以实际消费者为界，不在本轮预先引入通用张量框架。

阶段 B 已具体化为 `NeuralBinaryNetworkTrainer.run`、版本化 `NeuralBinaryNetworkTrainingCheckpoint` 与 continue/pause outcome：状态绑定完整训练输入、配置与算法版本，含当前 epoch 排列及批次偏移、RNG 状态、预处理和参数；checkpoint callback 在 mini-batch 完成后执行。`fit` 保持既有兼容接口。App 宿主已将检查点接入独立 `.emathica` 分区，打开后验证当前训练输入再恢复；仍未验证跨平台 shuffle 可复现性和大检查点编码峰值。

**第 1 轮阶段 C 后端切片（2026-10-26）：** 首切片在不改训练顺序、逐项累加顺序、批次大小和公共 UI 控件/接口的前提下，为初始化、标准化、前向/反向批次计算、权重更新、损失扫描及 holdout 评价加入有界步长合作式取消；取消时不保留部分模型。第二切片新增可序列化 mini-batch checkpoint/resume 契约，并以无中断/暂停序列化/恢复后模型逐位相等验证训练一致性；未改变 SGD。第三切片把训练 Task/结果/检查点交由 App `DataDocumentStore` 所有，DataFeature 接收受控状态、启动/暂停/取消/失效回调；Store XCTest 已验证暂停保留检查点并恢复完成。第四切片将检查点写入独立 `.emathica` 分区，在重开时按当前分析输入验证后恢复；定向保存/重开 XCTest 与 macOS Debug App 构建通过。DataAnalysis 全包 189 项、DataFeature 全包 17 项及宿主生命周期测试通过。尚未验证真实 App 中断/重开训练、不同平台恢复、设备资源调度、CPU/GPU、电池/温度状态和大检查点容量边界。细节见[目标二第 1 轮阶段 C](../03-Validation/Data-First-Slice-Report.md#目标二第1轮阶段c神经网络后端合作式取消与检查点核心)和目标二第 2 轮记录。

**目标二第 2 轮阶段 C（2026-10-26）：** 检查点现在以 Data 文档独立分区形式保存；训练期间间隔保存，显式暂停先保存后响应，重开时校验输入并恢复。新增的 Store 文件往返测试通过；具体证据、测试宿主退出状态和未验证范围见[目标二第 2 轮](../03-Validation/Data-First-Slice-Report.md#目标二第2轮训练检查点进入-data-文档)。现已加入 32 MiB 检查点分区预检及 64 MiB 整档超限诊断。真实 App 重开继续、设备资源协调、CPU/GPU、内存/电池/温度管理和多平台运行仍未验证。

**目标二第 3 轮阶段 C（2026-10-26）：** macOS 宿主监听系统热状态变化；状态进入 critical 时，神经网络训练在下一个完整 mini-batch 检查点边界暂停，并复用现有 Data 文档 checkpoint 保存/恢复路径。未修改训练配置或 SGD 数学过程。定向 Store 测试覆盖 critical 状态触发与 checkpoint 保留。此为热保护切片，不代表统一资源协调已完成；GPU 训练 provider、实时内存预算、电池状态、严重热状态策略及 iOS/iPadOS 仍待审查和验证。

**目标二第 4 轮阶段 C（2026-10-26）：** macOS 宿主通过 Dispatch memory-pressure source 监听系统 warning/critical 事件；神经网络训练复用现有 checkpoint 边界暂停，不自动恢复或改写数学参数。warning 与 thermal critical 定向测试均通过。macOS SDK 明确将 `os_proc_available_memory()` 标记为 unavailable，因此尚未实现可靠的实时内存准入判断；系统内存事件的真实设备投递、压力缓解后的恢复策略及持久化峰值仍待验证。

**目标二第 5 轮阶段 C（2026-10-26）：** 六类概率抽样从 DataFeature 内部 Task 移交 `DataDocumentStore`，通过受控请求/状态接口执行、报告进度、取消，并将完成结果写入当前 Study；滚动离屏不再终止宿主任务。采样与 NN/Attention/Transformer/SVM 共用单计算槽。系统内存压力、低电量或 serious/critical 热状态下，可恢复 NN 在完整批次边界暂停；当前无 checkpoint 的采样、SVM 和 Attention/Transformer 计算则合作取消、丢弃未完成结果并显示原因。定向宿主测试与 macOS 构建通过。组件布局未改；真实设备压力/取消时延及底层采样器合作取消的上界仍待测量。目标二继续进行，GPU/tensor provider、实时可用内存准入和跨平台资源策略尚未设计完成。

**目标二第 6 轮阶段 C（2026-10-26）：** 在 CPU Float64 checkpoint 身份闭环与 MPSGraph Float32 训练循环之上，`DataDocumentStore` 增加显式训练 profile 请求、Metal 设备身份匹配、GPU Float32 实验结果持有和 `.emathica` checkpoint envelope 持久化。无 profile 的恢复请求从已保存 checkpoint 推断原 profile；显式 profile 与已保存精度不符时拒绝，不转换或降级。GPU 设备缺失/身份不符时给出中文失败诊断。新增 Store XCTest 在当前 Mac 完成 GPU Float32 暂停、文档写入、重开、按 GPU checkpoint 自动选择 Float32 并续训至完成。完整 DataAnalysis 包 192 项测试通过。当前仍无训练模式 UI 选择器；App 后端能力通过 `startNeuralNetworkTraining(..., profile:)` 提供。跨设备/平台恢复、广泛训练收敛、图复用性能、GPU 内存准入、真实系统压力/温控策略尚未验证，故目标二继续进行。

**目标二第 7 轮阶段 C（2026-10-26）：** DataFeature 神经网络面板新增受控中文精度选择与结果展示，提供“高精度 CPU（Float64）”和“单精度 GPU（Float32）”模式说明，显示 Float32 与 Float64 的合理数值差异及无 GPU 时不降级的语义。扩展采用新的可选三参数 profile 意图回调，保留旧 CPU 两参数回调兼容；旧宿主不会显示可启动 GPU 选项，恢复到 GPU checkpoint 但宿主未开放接口时禁止启动，不会错误落入 CPU。训练 profile 纳入配置变更身份，暂停后锁定选择；Float32 评价结果可保存到当前 Data 文档，重开后显示保存结果。`swift test --package-path 02-Packages/DataFeature` 17 项及 DataAnalysis 193 项通过，macOS `xcodebuild build` 通过。未操作当前桌面上已有的 eMathica 实例，故真实可视交互尚未验收；目标二仍因 GPU/内存/热/电池资源协调、真实压力行为和数值/收敛覆盖不足而继续。

**目标二第 8 轮阶段 C（2026-10-26）：** DataAnalysis 每个同步完成的 GPU mini-batch 后采样当前进程的 Metal allocation 与 `recommendedMaxWorkingSetSize`，发出只读 resource observation；DataDocumentStore 将其显示到受控状态，达到/超过非零建议值时请求该批次 checkpoint 持久化并安全暂停。DataFeature 中文显示当前分配量与设备建议工作集，明确不是剩余显存。DataAnalysis 194 项测试覆盖 CPU/GPU 精度、Float32 训练及观察阈值策略；DataFeature 17 项测试、`DataDocumentStoreTests` 49 项和 macOS Store GPU 持久化/重开续训测试通过，App/test target 构建成功。Store XCTest 注入超阈值观测，验证在批次 checkpoint 边界安全暂停与文档持久化；这验证的是策略接线，不代表真实设备压力或 OOM 已复现。未测 GPU 峰值内存、真实 OOM/系统压力/热电池事件、其他设备工作集；观测作为弱信号不能保证避免 OOM。策略不改变 precision/batch/model/math。目标二仍进行。

**目标二第 9 轮阶段 B/C（2026-10-26）：** 已按用户确认将 CPU Float64 参考、GPU Float32 显式模式、checkpoint 执行兼容与拒绝边界、非逐位数值验证及资源调度约束正式补充到 DataAnalysis 设计 §21；矩阵明确 CPU 标量与本机同设备 GPU 的有限验证级别，Accelerate/跨设备/跨平台仍未实现或未验证。阶段 C 新增 GPU Float32 各类权重/偏置的独立中心有限差分梯度对照（`epsilon=1e-3`；比较阈值 `2e-4 + 2e-3×|数值梯度|`），以及实现版本损坏、Metal 设备身份不匹配 checkpoint 拒绝用例。定向两项测试及 DataAnalysis 全包 195 项通过；DataDocumentStore GPU `.emathica` 持久化/重开续训及跨精度拒绝测试本轮重跑通过。该证据只覆盖当前小型单隐层网络/Mac Metal 设备，不构成跨设备或大规模收敛保证；目标二继续。

**目标二第 10 轮阶段 A/B/C（2026-10-26）：** 阶段 A 发现正式设计要求 checkpoint 记录 schema 版本，但 CPU Float64 新格式只有算法和 execution/provider 版本；原始无版本 CPU payload 也依靠缺失字段兼容，若不区分版本容易让不完整新文件被误认为历史格式。阶段 B 确定 CPU schema 1 为当前格式，未带 `schemaVersion` 且无外层类型 envelope 的旧 payload 仅视为历史 CPU Float64；schema 1 必须包含执行身份与 optimizer 状态，显式 schema 0、未知版本或必需身份缺失即拒绝。阶段 C 已实现该区分，并扩展测试覆盖新旧格式、tagged envelope 缺 schema、缺 execution/optimizer 与无效 schema 拒绝。DataAnalysis 全包 195 项、GPU `.emathica` 恢复及 CPU `.emathica` checkpoint 往返宿主用例均通过；目标二继续。

**目标二第 11 轮阶段 A/B/C（2026-10-26）：** 真实隔离 App 中 10,000 轮 GPU 运行未能在 30 秒观察窗口内返回 AX 状态，初次证据不能区分长训练时间与宿主状态更新压力。阶段 B 沿用已批准精度和 checkpoint 契约，规定宿主训练执行与 UI 状态投影分开；精确批次检查点/暂停语义保持不变。阶段 C 将 CPU/GPU 训练 worker 与父任务取消显式连接，并把高频进度及普通 GPU 资源状态向 UI 的发布间隔限制为 100 ms；最终进度和需触发暂停的观察立即发布。宿主 GPU/CPU `.emathica` checkpoint 定向测试通过，更新后真实 macOS App 完成 100 轮 GPU Float32 样例训练并呈现测试集评价及 Metal 资源观察。该手动运行未保存样例，也未验证真实 App 进程退出/重开恢复、长任务暂停尾延迟或系统压力；目标二继续。

**目标二第 12 轮阶段 B/C（2026-10-26）：** 阶段 B 按用户明确的 CPU Float64 参考、显式 GPU Float32、拒绝隐式降精度、完整 execution identity checkpoint 和逐项兼容校验正式解除精度阻塞；兼容矩阵与梯度/数值误差/训练收敛/同后端恢复验证方案已写入 [DataAnalysis 设计 §21](../02-Packages/DataAnalysis/Design.md#21-神经网络-cpugpu-精度与恢复契约目标二第-6-轮阶段-b-2026-10-26)。阶段 C 修复了文档重开时 checkpoint 恢复晚于面板初始化、导致训练参数仍显示默认值的问题：面板现监听宿主恢复配置并在不触发用户编辑失效回调的前提下同步字段。DataFeature 17 项测试及隔离 macOS Debug App 构建通过。真实 App 打开已保存 CPU Float64 暂停文档后显示 26,310/1,000,000 轮与恢复诊断；显式继续后进度增长至 27,158 轮，再于安全批次边界暂停至 46,768 轮。新一轮暂停诊断提示 checkpoint 暂在内存、需通过保存面板重新授权；本轮没有确认新进度再次写盘。精确隔离 App 已退出。当前验收证明同文档跨进程读取已保存 checkpoint 并真实启动续训/暂停，不证明暂停后的新 checkpoint 已再次跨进程持久化。跨设备 GPU、跨平台及广泛误差/收敛仍未验证。

**第 12 轮低电量补充实机观察（2026-10-27）：** 真实 Data 界面在用户显式选择 GPU Float32、设置 1,000,000 轮后接收到 macOS 低电量模式信号，安全进入 paused，仍显示 GPU Float32 训练身份并提示 checkpoint 仅在内存。该次训练停在 0 轮，因此只证明低电量暂停路径不呈现 CPU Float64 降级，不证明 GPU 批次计算或 checkpoint 恢复。低电量模式已恢复原设置，隔离 App 已关闭。细节与限制见[验证报告补充](../03-Validation/Data-First-Slice-Report.md#第-12-轮补充低电量暂停保持显式-gpu-float32-身份)；目标二仍进行。

**阶段 C 状态更正与补充（2026-10-29）：** 上述“Plane 运行中负载租约、显式让渡/取消和结果接纳回执没有已评审的共享契约”已由独立的共享 Runtime / App 集成任务解除：App 宿主持有唯一 `AppComputeResourceCoordinator`，Plane 经宿主活动信号报告交互/采样生命周期，Data 仍独立拥有训练与检查点语义；正式 macOS App 中 CPU Float64 训练与 Plane 前台交互的暂停/恢复/取消闭环已有真实验收。详细接口与范围见 `Data-First-Slice-Report.md` 的共享 Runtime 后续补记。阶段 C 新增暂停态直接取消：DataFeature 显示受控取消状态，Store 在清理期间拒绝旧恢复信号，仅在文档检查点清除成功后回到空闲；定向 Store 测试与 macOS App 构建通过。暂停态取消的按钮级真实 App 操作本轮未完成，目标二继续进行；GPU/GPU 竞争、自然系统压力、平台差异及可靠性能/能耗数据仍未验证。

### 旧计划承接状态

- 旧计划中已完成的 Attention、分类、文档生命周期和验证切片仍是当前代码/产品的历史证据；对应设计与验证章节保留，不删除、不把历史测试数量当作当前验收。
- 旧计划第 16 轮的简化编码器块方案保留于 [DataFeature 设计 §34](../02-Packages/DataFeature/Design.md#34-历史草案简化-transformer-编码器块教学切片)，作为历史草稿，不再单独构成当前学习路径或实现授权；现行采用的路线与验收边界见 §35。
- 旧计划阶段 C 遗留的编码器块草稿经过现行阶段 A/B 复核，已在第 1 轮阶段 C 完成 DataAnalysis 定向计算、Package 测试和宿主 Store 保存/重开/Undo/Redo 验证。完整 App 交互与宿主路线集成未作为本阶段交付；其余 UI 工作保持宿主可控。

### 旧计划历史记录（保留，不再作为活动顺序）

### 第 1 轮：Attention 中文体验与输入

- **A 现状审查：完成。** 真正 macOS App 已确认旧面板全英文；Q/K/V 及缩放维数、标签的教学含义说明不足；参数/结果不进入文档；UI 同步执行任意粘贴规模输入，响应性风险未经测量。详见 [Data 首片验证报告](../03-Validation/Data-First-Slice-Report.md)“首轮中文教学体验修订”。
- **B 方案设计：完成。** 仅修复中文教学文案、概念解释和全角逗号解析；不改数学算法、数据契约和保存语义。
- **C 实现验收：完成。** 中文教学文案与诊断、Q/K/V/`d` 解释、标签语义说明、全角逗号解析已实现；DataAnalysis 166 项和 DataFeature 13 项测试通过，Debug App 构建成功，macOS App 实测中文逗号计算结果正确。iOS/iPadOS、窄窗口、动态字体、自动 UI 测试及资源压力未验证。
- **目标一退出条件：未满足。** 尚未逐步扩展 Attention/Transformer 教学流程；超大手工输入的同步计算风险尚未评估。下一轮先处理 SVM/神经网络及相邻 Data 面板的中文文案与入门解释，再评估模型学习解释和真实视口体验；资源/任务治理在目标二按证据处理。

### 第 2 轮：多查询逐行查看

- **A 现状审查：完成。** 单查询切片虽显示分数、权重和输出，但不能比较多个查询对同一 Key/Value 集合的结果；Attention 没有接入现有文档保存字段和宿主回调；它位于 Data 分析纵向滚动区的 SVM/神经网络面板之后。尚无 Q/K/V 投影，因此不应将该输入视为完整 Transformer 状态。
- **B 方案设计：完成。** 复用既有单查询算法；新增 Q 矩阵输入和从 1 开始的行号，只计算/显示所选一行。此方案不创建 N×N 结果矩阵、不加任意规模上限、不改 DataAnalysis 公共契约，也不宣称已实现 self-attention 或 Transformer。
- **C 实现验收：完成。** DataFeature 13 项测试通过，隔离 Debug App 构建成功；真实 macOS App 验证第 1/2 查询行结果、切换后旧结果清除和无效行号中文诊断。数学结果与已知单查询向量一致。iOS/iPadOS、窄窗口、动态字体及自动 UI 测试未验证。
- **目标一退出条件：未满足。** 当前多个查询仍是手动提供的 Q/K/V 向量；没有 token 表示/投影或完整序列的自注意力学习流程。保存 schema 继续暂缓到配置结构更稳定时设计；下一轮阶段 A 需先审查输入—投影—Attention 的最小教学路径及标签/位置语义。

### 第 3 轮：输入表示到 Q/K/V 投影

- **A 现状审查：完成。** Attention 数学内核真实且有手动 App 验证；输入仍是人工填写的 Q/K/V，多查询只选择单行，没展示共同输入表示和投影。另确认配置不保存、分析区位置较深、矩阵编辑窄且同步计算；后两者仍需后续验证。问题与边界详见验证报告“输入投影式 Attention”。
- **B 方案设计：完成。** 用同一矩阵 X 的每一行表示一个词元数值向量，采用明确的行向量约定计算 Q=XWQ、K=XWK、V=XWV；Q/K 宽度一致、V 可不同。复用现有单查询算法，只计算用户选择行，不生成 N×N 矩阵。保留手动模式作为机制对照；首期不引入偏置、分词/嵌入、位置/因果掩码、多头、训练或通用张量框架。
- **C 实现验收：完成（macOS）。** DataAnalysis 179 项测试通过（含 9 项投影/组合用例），DataFeature 13 项通过；最终源码的隔离 macOS Debug App 构建通过。真实 macOS App 中已切换到投影模式、展开检查 Q/K/V、计算参考值、修改 WQ 并确认旧结果失效，再计算并确认结果变化；使用不齐整 WQ 行时显示中文形状诊断。验收用隔离 App 临时副本使用独立 Bundle ID，以避开同机其他 eMathica 实例；退出后确认仅其他工作树的实例仍在运行。
- **遗留问题：** 输入/投影配置和结果尚不进入 `.emathica`；同步处理无固定规模上限但无取消/进度支持，压力边界未测；窄窗口、动态字体、辅助技术完整阅读和 iOS/iPadOS 未验证。

### 第 4 轮：Attention 学习状态与文档生命周期

- **A 现状审查：完成。** 真实 macOS App 中投影模式工作正常，但其 X/WQ/WK/WV、当前行和计算结果仅存在于 `ScaledDotProductAttentionPanel` 的本地 `@State`；面板没有持久化回调，也在文案中说明结果不写入文档。`DataWorkbenchView` 仅嵌入该面板，没有提供保存状态。宿主 `.emathica` 当前已分别保存统计 study、回归配置、SVM/神经网络实验及数据变换，但 DataDocumentStore 的分区白名单与数量上限尚无 Attention 分区。矩阵输入目前独立于 DataTable 列与 RowID，不能假定它是当前表的派生分析。源码证据见验证报告“第 4 轮”；面板的会话态行为已由第 3 轮真实 App 操作确认。
- **问题分类与优先级：** 这是明确披露的能力缺口，不是未声明的数据丢失 Bug。对跨会话继续学习/复现的影响为 P2；保存对象与归属已由用户确定。
- **B 方案：已决定，待实现。** 将 Attention 学习配置保存到当前 Data 文档：保存 X/WQ/WK/WV、行标签、所选行，以及位置编码和键可见范围设置；保存后重开从作者配置重算结果，不持久化可派生的计算结果。尚需定义版本化分区、旧文档兼容及文档体积处理；不能把设备无关的模型上限伪装成存储策略。
- **C 实现验收：由第 8 轮完成。** 见下方第 8 轮。

### 第 5 轮：位置编码与输入顺序

- **A 现状审查：完成。** 当前投影模式明确不含位置编码，行标签只显示、不参与数学；所有 Q/K/V 由数值表示 X 线性投影。无位置编码时，Self-Attention 按集合内容交互而不能区分序列行位置。此边界已在第 3 轮真实 App 中观察并明确标注。
- **B 方案设计：完成。** 提供“无位置编码/经典正弦位置编码”对照，正弦编码按 X 行序计算，首行为 0，偶数维使用 sin、奇数维使用对应 cos；将 PE 加到 X 后再投影。显示 PE 与 X+PE，标签不参与位置。默认不编码以保持原示例结果；不加入可训练编码、嵌入缩放或 Transformer block；设置仍会话态，不依赖第 4 轮保存决策。
- **C 实现验收：完成（macOS）。** DataAnalysis 183 项通过（170 Swift Testing + 13 XCTest），DataFeature 13 项通过，最终 macOS Debug App 构建成功。真实 App 中先计算无 PE，再切换到正弦 PE；切换使旧结果失效，重新计算后分数从 `[0.70711, 0.35355, 1.06066]` 变为 `[2.12132, 2.52625, 2.64439]`，权重从 `[0.31987, 0.22461, 0.45553]` 变为 `[0.23887, 0.35811, 0.40302]`；展开区可见 PE、X+PE、Q/K/V。公式及首行 pos=0 的中文解释可见。临时验收 App 已退出。
- **遗留/未验证：** iOS/iPadOS、窄视口/动态字体、完整辅助技术和大输入响应性依旧未验证。第 4 轮的保存归属决策仍未解决，本轮继续保持 Attention 状态会话态。

### 第 6 轮：Attention 点积与缩放过程

- **A 现状审查：完成。** `DataAnalysis` 以 `Q·K/√d` 计算缩放分数，稳定 softmax 后求权重并汇总 V；结果只暴露缩放分数、权重和输出。界面虽然给出公式，却没有可核对的原始点积和 `√d` 数值。投影 Attention 仍一次计算所选行，不代表完整 Transformer 层；界面对未包含的掩码、多头、训练和完整 Transformer 有明确披露。
- **问题分类：** 原始点积与缩放分母缺少可观察结果是 P1 教学能力缺口；未发现当前算式与参考结果不一致的证据。保存、全序列 Attention、完整 Transformer、跨平台及视口问题仍分别作为未决能力/验证边界，不在本轮顺带解决。
- **B 方案：** 扩展 DataAnalysis 结果以保留原始 `Q·K` 与 `√d` 分母，保持 `scores` 继续表示缩放分数；DataFeature 用折叠追踪展示原始点积、分母和缩放分数，不复制数学计算。保持稳定 softmax、权重和输出流程不变，不生成 N×N 矩阵。
- **C 实现验收：完成（macOS）。** DataAnalysis 184 项（170 Swift Testing + 14 XCTest）、DataFeature 13 项通过；Debug App 构建成功。真实 App 默认投影示例可见 `[1, 0.5, 1.5] / 1.41421 = [0.70711, 0.35355, 1.06066]`，旧权重和输出不变，验收 App 已关闭。
- **遗留/未验证：** iOS/iPadOS、窄视口/动态字体、完整辅助技术、大输入响应性未验收；Attention 文档保存归属仍待讨论。

### 第 7 轮：因果键可见范围对照

- **A 现状审查：完成。** 投影式自注意力对所选查询行默认让全部输入行作为 Key；这是当前明确的全可见语义，不是计算错误。此前没有按序列位置排除未来行的因果可见选项。
- **B 方案：完成。** 仅在投影式自注意力中提供“全部输入行 / 因果：当前行及之前”选择。因果范围按输入行序确定，独立于正弦位置编码；仍只计算所选查询，不生成 N×N 矩阵。显示所有缩放分数以供比较，但屏蔽行不参与 softmax 且权重为零；手动 Q 和多查询模式不变。
- **C 实现验收：完成（macOS）。** DataAnalysis 186 项（170 Swift Testing + 16 XCTest）、DataFeature 13 项通过；Debug App 构建成功。真实 App 验证默认模式权重 `[0.31987, 0.22461, 0.45553]`，切到第 1 行因果模式后权重 `[1, 0, 0]`、输出 `[2, 0]`，且未来 Key 标记为不参与 softmax。
- **边界：** 这只是因果键可见范围教学，不包含 padding mask、多头、完整 Transformer 或训练。持久化按第 4 轮已确定方向，在后续切片写入当前 Data 文档；跨平台、窄视口/动态字体、完整辅助技术和大输入响应性未验收。

### 第 8 轮：Attention 配置保存与重新计算

- **A 现状审查：完成。** Data 文档 Store 已用版本化 JSON 分区保存多种 Data study，并将作者内容纳入统一撤销/重做历史；Attention 配置此前没有分区及宿主回调。
- **B 方案：完成。** 在当前 Data 文档保存可重算定义：X、WQ/WK/WV、标签、所选行、位置编码和键可见范围；不保存分数、权重或输出。旧文档缺少新分区时按无 Attention study 解码。扩展 Data Store 的分区白名单从 15 到 16；单分区仍遵循现有 32 MiB 文档载荷约束。
- **C 实现验收：代码/Store 测试通过。** DataAnalysis 187 项（170 Swift Testing + 17 XCTest）、DataFeature 13 项通过；macOS App Debug 构建通过。新增 Store XCTest 验证设置配置、撤销/重做及 `.emathica` 保存/重开后配置相同；重开计算由面板在恢复配置后自动执行。尚未手动验收真实 App 跨进程界面重开。
- **边界：** Store 对 16 个分区和单分区字节限制仍有上限；不设置设备无关的模型行数/维度上限。手动 Q/K/V 模式继续保持会话内；Attention 参数编辑中暂不完整的非法配置不会覆盖最后一份有效作者配置。平台、视口和辅助技术仍未验证。

### 第 9 轮：现代 AI 教学当前状态复审（阶段 A）

- **审查范围：** 当前 `DataAnalysis` scaled dot-product / 投影 / 正弦位置编码实现，`DataFeature` Attention 面板及状态回调，App Data Store 分区与撤销/导入生命周期，产品/Package 设计与验证记录，以及隔离 macOS App 的实际显示和计算。
- **已确认事实：** 核心链路执行真实 Binary64 数值计算：`Q=XWQ`、`K=XWK`、`V=XWV`，可选 `X+PE`，然后对所选查询行计算 `Q·K/√d`、可见键上的稳定 softmax 和加权 V 输出。默认投影样例真实 App 显示分数 `[0.70711, 0.35355, 1.06066]`、权重 `[0.31987, 0.22461, 0.45553]` 和输出 `[1.55079, 0.68013]`。面板当前已中文化，结果可视化为权重柱图；有效投影配置已进入 Data 文档分区并于重开时重新计算。
- **P1 生命周期正确性：** 真实 App 中撤销刚保存的 Attention 配置后，Store 撤销按钮恢复为不可用，说明文档状态已回退；但 Attention 面板仍显示投影模式输入和旧结果。`DataWorkbenchView` 只按 `documentSessionID` 重建面板，Store 的 undo/redo 不改变该 ID，面板没有监听 `projectedAttentionStudy` 并重置本地 `@State`。UI 与当前文档作者状态不一致。
- **P1 文档切换隔离：** `importTable` 传入 nil study 后仍通过通用 `commit` 合并 `current.projectedAttentionStudy`，随后更新 `documentSessionID`。因此从已有 Attention 文档导入一张新表会把旧 study 带入新表文档，属于可由当前代码路径直接确认的跨文档状态泄漏；本轮未在 App 中改变或导入用户文件。
- **P1 文稿准确性：** `DataAnalysis/Design.md` 的 Attention 投影说明仍称不含位置编码/因果掩码且“配置与结果暂为会话状态”；后续段落也称位置编码保持会话态。这与目前已经实现的 mask、位置编码和 `ProjectedAttentionStudy` 分区冲突。目标状态索引和验证报告已有新进度，但 Package 主体契约尚未统一。
- **P2 学习与交互：** Q/K/V 矩阵依赖手工多行文本编辑，位置/可见范围使用选择器，计算通过单独按钮触发；计算输出有数字与权重柱图及公式追踪，但没有与 token/矩阵单元格联动的反向选择。Attention 位于多组分析、SVM 与神经网络内容之后，真实 App 需滚动至较深处。没有屏幕阅读器、窄窗口或动态字体证据。
- **P2 运行风险（未证实缺陷）：** 矩阵输入没有设备无关的行数/维度上限，计算在当前界面同步完成且没有进度或取消。尚无证据证明具体输入规模导致冻结，因此记录为需在目标二/资源审查阶段测量的风险，不虚构阈值或性能失败。
- **边界 / 待确认：** 当前仅计算所选的一行注意力；没有 padding mask、多头、残差/归一化、前馈子层、完整 Transformer block、训练、自动微分、生成、GPU/通用张量执行或任务调度。真实 App 检查未执行大型输入压力测试，也未验证保存文件的跨进程 UI 重开。本阶段只完成现状审查；方案与实现待后续阶段。

### 第 9 轮：现代 AI 教学生命周期修复方案

- **本轮范围：** 只处理阶段 A 确认的 P1 文档历史/UI 状态分歧、导入文档隔离和当前契约漂移。暂不扩展 Transformer 数学机制；先证明已有学习切片在作者态、文档历史和新文档边界上保持一致。
- **方案 / 验收：** (1) Attention 面板观察 Store 中的 `ProjectedAttentionStudy`；当撤销/重做后的定义与当前有效编辑不同，恢复作者输入并从已保存定义重算；与本地有效输入相同的 Store 回显不得重写编辑器文本。study 变为 nil 时退出已撤销的投影模式并清除旧派生结果。(2) CSV 导入建立新文档历史，并安装不含旧 study 的内容，确保新会话无旧文档 Undo/Redo。(3) DataAnalysis/DataFeature 正文准确区分算法 Package 能力、手动 Q/K/V 会话输入与可保存的投影作者配置；修正位置编码和因果可见范围的过时陈述。(4) 定向验证 Store undo/redo/save-open、导入隔离；构建 App，并用真实 App 观察撤销、重做和导入后界面状态。未验证的平台/视口/辅助技术继续标为未知。
- **决策状态：** 已由现有契约与阶段 A 证据决定，不改变数学语义、共享接口、DataAnalysis 所有权或保存格式；无需新增 ADR。导入被 `documentSessionID` 明确标记为新会话，因此其历史从空状态开始，避免跨文档撤销恢复前一文档内容。
- **C 实现验收：完成。** 撤销/重做已与 Attention 面板作者态同步；CSV 导入开始新文档历史；DataAnalysis/DataFeature 设计说明准确区分算法、手动输入和投影作者配置。两项定向 Store 测试、真实 macOS App 撤销/重做和 CSV 导入交互及差异检查通过。真实 App 文件关闭后跨进程重开仍未验证。详细证据见验证报告第 9 轮。
- **目标一退出条件：未满足。** 紧邻的 SVM/神经网络 UI 仍为英文，训练和评价术语没有充分中文引导；长输入调度/资源风险留待目标二，不用它阻塞当前体验修正。

### 第 10 轮：SVM 与神经网络面板中文体验

- **A 现状审查：完成。** 当前 `LinearSVMPanel` 和 `NeuralBinaryNetworkPanel` 的面向用户标题、参数、等待/取消状态、错误、评价指标、混淆矩阵、保存/恢复与预测流程以英文显示。SVM 的 holdout、decision value、gradient tolerance 等没有就地中文解释；神经网络虽有学习指南，但 epoch、batch、learning rate、holdout、loss 等正文为英文。已确认根因位于 DataFeature 呈现层；DataAnalysis 数学和实验契约不需要改变。现行产品设计面向学生且强调操作可理解、数学语义可检查；包目录无独立 Status.md/Development.md，继续通过本状态索引、DataFeature Design 和既有验证报告维护状态。
- **A 问题分类：** P1 用户体验/教学可理解性缺口，不是数值或训练正确性缺陷；静态源码确认文案，待真实 macOS App 复核实际呈现和交互范围。
- **B 方案：** 将 SVM 与单隐层网络的所有主要用户可见字符串改为自然中文；保留 SVM、tanh、sigmoid、SGD、epoch 等标准名称，并首次出现时用中文解释。补足 C 参数、分层留出、训练损失、决策分数非概率以及保存实验与固定模型的差异说明。保留现有公式、模型配置、计算状态、Accessibility identifiers、算法和文档行为不变。验收包括文案源码检查、DataFeature/App 构建、真实 App 面板交互和 AX 可读文本检查。
- **C 实现验收：完成。** SVM/神经网络面板主要用户可见文案已中文化，补充参数常驻标签及术语/评价边界说明。DataFeature 包测试 13 项通过；macOS Debug App 构建成功。真实隔离 App 导入 8 行、3 列样例后，确认 SVM 收敛摘要/混淆矩阵/非概率判别分数提示，NN 六项参数标签/5 轮训练进度/测试评价/学习指南均在 AX 中显示中文；精确临时实例已退出。此为小样本交互验证，不代表模型泛化、教学效果或 UI 自动化；窄窗口/iOS/辅助技术未验证。
- **目标一退出条件：未满足。** Attention 持久化尚缺真实 App 跨进程保存重开；多面板中文仍未覆盖相邻统计、分布和变换等 UI；Transformer 教学流程、窄视口/动态字体/辅助技术和大输入响应性仍待处理。目标二/三尚未开始。

### 第 11 轮：Attention 编辑提交边界与无效草稿反馈

- **A 现状审查：完成。** 投影配置原先可能随每次有效文本变化进入文档历史；解析失败时静默保留本地草稿，没有明确说明它未写入当前 Data 文档。需区分键入过程、一次输入编辑结束、离散选项动作和显式计算。
- **B 方案：完成。** 文本编辑期间只更新本地草稿和清除过期结果；切换焦点离开输入框时，完整且有效的投影作者配置写入当前 Data 文档。位置编码、键可见范围等离散选项仍以一次动作提交；显式计算使用当前有效配置并提交。无效草稿不写入，失焦时中文提示其未保存且文档保留上次有效定义。不改变数学契约或 `.emathica` schema。
- **C 实现验收：macOS 手工交互通过。** 使用隔离 Debug App：修改 WQ 后切换到 X 输入框，再 Undo 恢复旧矩阵和重算结果、Redo 恢复新矩阵和对应结果；输入不齐整 WQ 并失焦后 AX 可见中文“输入尚未保存”诊断及“文档仍保留上次有效配置”；切回单查询模式后模式稳定，没有被 Store 回显切回投影模式。DataFeature 13 项测试及隔离 macOS Debug App 构建通过。未保存临时样例，验收实例已退出。
- **仍待验证：** `.emathica` 新进程打开的真实界面恢复、iOS/iPadOS、窄窗口/动态字体、屏幕阅读器完整体验和大输入响应性。
- **目标一退出条件：未满足。** 仍需审视 Attention 输入与 Data 表格的关系、连贯的简化 Transformer 学习路径及未覆盖的中文面板和视口体验。目标二/三尚未开始。

### 第 12 轮：Attention 与 Data 表格的学习路径（阶段 A）

- **A 现状审查：完成。** `DataWorkbenchView` 给 Attention 面板传入已保存的投影 study 与保存回调，但不传 `DataTable` 或 `analysisTable`。投影矩阵 X 和标签由 Attention 面板独立的本地输入创建；没有选择当前数据行/数值列、把分析样本载入 X 或保留表格行列身份的入口。相邻 SVM/神经网络及简单回归使用当前 `analysisTable`，处理后样本因而能进入这些分析，但 Attention 与它们不一致。
- **事实与风险分级：** DataTable 已区分 Number/Text/Category/Boolean 列和 Missing/Invalid 单元格，并具有稳定 RowID/ColumnID；分析表可由筛选/变换步骤改变。直接把任意表格内容视为 Attention 输入会跳过列选择、无效值处理、行序语义与来源说明。当前是 P2 学习整合/来源语义缺口，未发现 Attention 数学错误，也不能据此声称数据导入能力缺失。
- **B 设计：完成。** 按当前 `analysisTable` 显式捕获数值快照；分析样本行序映射为样本位置，所选数值列按 DataTable 列序成为特征维度；Missing/Invalid 拒绝整次载入并显示行列诊断。捕获是独立可编辑快照，不随源表自动更新；study 可保存行/列身份和列名来源元数据，手工修改 X 后去除来源标记。旧 study 解码兼容；DataAnalysis 定义捕获语义，DataFeature 管理选择，继续使用 App 现有 study 分区。
- **B 方案：完成。** Attention 显式从当前 `analysisTable` 捕获数值快照：用户选定一组数值列，按当前分析样本顺序每行形成一个数值位置/样本表示，列按原表列顺序成为特征维度；显示列名/样本数和快照来源。视图排序不改矩阵顺序。任一被选单元格为 Missing/Invalid 时整次捕获拒绝并给出单元格定位，不静默丢行或填值，用户可先用已有筛选/缺失值处理。捕获后 X 是可编辑的独立快照，不随表格变化自动更新；显式再次载入才刷新。保存的 study 增加可选行/列身份来源元数据，旧文档无该字段时按手工输入兼容；手工修改 X 后清除来源标记，避免错误声称仍与表快照一致。DataAnalysis 拥有捕获的数值/身份语义，DataFeature 负责列选择和呈现，App Store 沿用现有 study 分区保存，不新增通用任务或张量抽象。
- **B 验收条件：** 覆盖多列顺序、当前分析行序、Missing/Invalid 定位、手工/捕获配置编码往返及旧文档解码；真实 macOS App 载入样例、修改分析样本、观察快照不自动改变、重新载入更新，并确认仅选中的分析样本进入 X。评估退出与未保存样例边界。
- **C 实现与验收：完成（当前 macOS 小样本）。** DataAnalysis 捕获 API、DataFeature 选列/载入 UI 和可选来源元数据已实现；DataAnalysis/DataFeature 包测试、Debug App 构建及 `DataDocumentStoreTests.testProjectedAttentionStudySurvivesSaveOpenAndUndo` 定向测试通过。真实 App 已验证 Missing/Invalid 阻止载入、有效筛选后三行捕获、源表改值不自动改变快照、显式刷新生效、Undo/Redo 同步及手工编辑清除来源标记；验收样例未保存，临时 App 已关闭。大样本输入响应性与内存、跨进程真实界面重开、其他平台/视口和本轮新列选择控件的完整屏幕阅读器操作仍未验证。
- **阶段性退出条件：未满足。** Attention 与当前表格数据已有小样本快照桥接，但完整 Transformer 学习路径、简化模型参数探索、整个 Data 面板中文体验及小屏辅助技术/资源行为仍有缺口。后续按目标一继续下一轮，不提前进入目标二。

### 第 13 轮：现代 AI 教学现状审查

- **A 现状审查：完成。** 当前 AI 面板有可验证的 Attention、线性 SVM 和单隐层网络计算，但仍是并列基础实验，未形成 Transformer 学习路径；默认样例缺 Category 目标列，AI 以外相邻面板仍含英文。没有发现 Attention 数学错误或模块所有权冲突。完整问题与优先级见验证报告第 13 轮。
- **B/C：** 尚未开始；第 14 轮从多头 Attention 机制扩展继续。

### 第 14 轮：多头 Attention 机制（阶段 A/B/C）

- **A 现状审查：完成。** 当前投影模式有独立 WQ/WK/WV、可选 PE 和因果可见范围，但只计算一个查询行、一个头；手动参数不经训练。完整矩阵交互非本轮范围，且不能把数值样本行称为文字 token embedding。
- **B 方案：完成。** 每头独立 WQ/WK/WV，同一输入/位置编码/所选查询行/键可见范围；共享 head dimension 与 value width；对各头分别执行现有稳定缩放点积 attention，拼接 head outputs 后应用 W_O。计算和图表逐头可查，最终投影独立显示。头数可由用户调整，不设任意固定上限；仍只计算所选查询行，不建立 N×N 矩阵。可选配置写入现有 `ProjectedAttentionStudy`，旧文档缺字段时保持单头行为。DataAnalysis 拥有数学计算与验证，DataFeature 提供逐头参数/结果交互，宿主继续负责文档历史。
- **C 实现与验收：首版完成。** DataAnalysis 实现各头独立前向计算、共享可见范围、拼接与 W_O；DataFeature 提供可编辑头数、当前头矩阵、头选择器、逐头权重图和最终向量。多头配置作为可选字段写入现有 Data 文档，恢复后重算；切回单头时保存单头定义。DataAnalysis/DataFeature 包测试及 Store `.emathica` 保存/重开、Undo/Redo 定向测试通过；真实 macOS App 验证两头结果不同、头切换更新结果/图表、三头可配置并计算。验收 App 已关闭。证据和未验证边界见验证报告第 14 轮阶段 C。
- **剩余项：** 本轮 App 使用未保存的内置样例文档，未做真实文件 UI 跨进程重开；窄视口、动态字体、VoiceOver 完整操作、iOS/iPadOS、大输入响应性未验收。现代 AI 的完整学习路径及默认分类入口/相邻面板语言一致性仍属目标一待解决问题。

### 第 15 轮：分类学习入口与中文一致性（阶段 A）

- **A 现状审查：完成。** 真实 macOS App 的默认 `Sample data` 表只有 `study_hours`、`score` 两个数值列和 `student` 文本列，没有 Category 目标；其中数值列含 Missing/Invalid。SVM 与神经网络面板要求用户已有数值特征和二类别目标，当前只能显示准备数据提示，学生需自行添加/填写目标类别并处理所选特征无效行，才能开始训练。Attention 多头学习已能独立计算，但 AI 面板之间没有引导式学习顺序或共同的任务入口。分布面板仍出现英文标题和说明。源码检查确认宿主已有添加列/编辑单元格、类型化 CSV 导入、新建表和撤销能力；导入/新建表会建立新文档会话，替换未保存样例需要现有确认流程。
- **问题分级：** P1 分类教学入口无法从默认样例直接进入；P2 AI 面板仍是并列工具而非连续学习流程；P2 同一工作台中文体验不一致；既有 Missing/Invalid 示例与默认训练特征的交互尚未形成明确教学提示。未发现分类算法或 Attention 数学错误。
- **待确认边界：** 当前没有学生发现性研究；小窗口/动态字体/辅助技术仍未知。下一阶段 B 需设计一个可理解、可撤销且不静默覆盖作者数据的分类示例入口，并确定目标标签和默认特征选择语义。文稿现状和详细证据见验证报告第 15 轮。
- **B 方案：完成。** 在当前表没有恰好两个有效 Category 类别时，于 SVM/NN 之前显示共同入口。用户选择后通过宿主新建独立、未保存的二分类练习 Data 文档；若当前文档有未保存修改，复用替换确认并支持取消。使用 8 行、每类 4 行的干净合成数据，两个数量级相近的数值特征和一个类别目标；初始化现有模型面板的特征/目标及标签选择，不自动训练。SVM/NN 后端、数据切分和算法不变；目标和来源身份继续由 Data 文档承载。具体交互/验收见 DataFeature 设计 §32。
- **C：完成。** 2026-10-28 当前源码隔离 macOS App 实际载入 8 行练习（每类 4 行），分别完成 SVM 与 CPU Float64 神经网络训练；两次默认 6/2 分层留出均包含两类，样例各显示 100% 准确率（神经网络测试对数损失 0.40025；SVM 1,025 次迭代收敛、目标值 1）。已验证未保存替换可取消并保留原表、确认后建立练习会话；SVM/NN 实验及其特征/标签快照与评价已加入 Data 文档并写入外接盘独立 `.emathica`。关闭 App 后冷开该文件，界面显示“已保存”、8 行原表、两类计数各 4，以及“已保存的 SVM 实验”和“已保存的神经网络实验”与各自留出评价，完成此练习切片的保存/恢复验收。结果仅说明固定合成样例，不是泛化证据。窄视口、动态字体、完整辅助技术、学生发现性和教学效果仍未验证；当前无已确认阻断缺陷。

## 目标二第 15 轮：数据不匹配检查点的保留语义（阶段 C，2026-10-26）

- **发现与修复：** Store 在启动新训练时遇到配置/数据不匹配会保留旧检查点并拒绝启动；但从 `.emathica` 重开时，如果检查点与当前分析表不匹配，旧分支会清除检查点。现改为保留原检查点、将状态设为失败并以中文说明不会恢复训练，避免诊断前丢失进度。
- **定向验证：** `DataDocumentStoreTests.testMismatchedDocumentDataRejectsResumeAndPreservesCheckpoint` 构造仍可正常解码的混合归档（当前有效表 + 原检查点），确认重开后状态为失败、检查点逐值保留且不可续训。隔离 DerivedData 的 macOS 定向 `xcodebuild test` 通过；`git diff --check` 通过。
- **未覆盖：** 该用例不替代 App 跨进程交互验收，也不改变用户主动编辑分析数据后清除过期运行状态的既有规则。CPU App UI 恢复仍未知；跨设备 GPU 兼容仍需对应验证。

## 证据和承接

- Attention 算法、交互与旧验证证据保留在 [DataAnalysis Design](../02-Packages/DataAnalysis/Design.md)、[DataFeature Design](../02-Packages/DataFeature/Design.md) 和 [Data 首片验证报告](../03-Validation/Data-First-Slice-Report.md)。
- 旧逐包设计计划保留为历史记录：[逐包细化进度](../04-History/Package-Design-Progress.md) 和 [v0.4 逐包任务索引](../04-History/eMathica-Next-v0.4/07-逐包开发任务索引.md)。旧计划已不再作为 Data 的活动目标排序；其设计、实现和验证证据继续有效，按主题由当前目标承接。
- 修改 Data 算法/交互后，更新对应 Package `Design.md` 与验证报告；每轮仅在此页更新目标顺序和阶段状态，避免在历史计划中重复维护活动状态。


## 目标二第 25 轮：CPU Float64 多次保存/恢复闭环（阶段 C，2026-10-27）

- **阶段 B 状态：** DataAnalysis 设计 §21 已完整规定标量 CPU Float64 参考、可选 Accelerate 接入门槛、明确 GPU Float32 模式、checkpoint 执行身份/兼容矩阵、数值误差与训练验证方案及资源调度边界。本轮确认该正式设计可直接指导阶段 C，不新增设计分歧或并行文档。
- **阶段 C 修改：** 扩展 `testPausedNeuralTrainingCheckpointRoundTripsWithDataDocument`：先暂停并写入 CPU Float64 checkpoint，重开后恢复、再次暂停，再显式传入目录授权完成第二次文档保存；第三个 Store 再打开第二个 checkpoint 并恢复至完成。最终各层权重、偏置和训练损失与不中断 CPU Float64 训练逐值比较。
- **验证：** 隔离 DerivedData 中 `xcodebuild test -only-testing:eMathicaTests/DataDocumentStoreTests/testPausedNeuralTrainingCheckpointRoundTripsWithDataDocument` 通过。此项只证明当前 CPU 标量实现、固定练习样本和配置下的 Store/codec 多次往返；不证明 Swift/OS RNG 跨版本相容，也不是桌面 UI 或独立真实 App 进程第二次写回验收。
- **授权与剩余边界：** Store 在重开文档后仍要求保存面板重新授权目录；未授权期间新 checkpoint 明确只保留在内存。测试通过 `directoryURL` 模拟该既定授权结果，没有绕过或改写安全作用域策略。GPU Float32 的更广训练/误差范围、其他设备/平台以及实机资源压力仍未验证，目标二阶段 C 继续。


## 目标二第 26 轮：GPU Float32 输入表示边界（阶段 A/B/C，2026-10-27）

- **阶段 A 发现：** GPU Float32 训练先将 DataAnalysis 中的有限 Double 特征直接转成 Float，再做尺度归一化。极小非零值可以下溢为 0，造成训练输入差异被静默抹去；超过 Float32 表示范围的有限值会在后续引发泛化数值错误，未指出来源列。现有 Float32 测试集中于普通量级样例，尚无此边界的回归。
- **阶段 B 设计：** 依 DataAnalysis §21 的显式精度契约，新训练遇到 Float32 转换后非有限、或非零原值转换为 0 时，按稳定 ColumnID 拒绝并报告中文列名。保持用户请求的 GPU Float32，不改原始数据、不换精度/provider、不调整数学配置；不兼容输入失败时不创建模型或 checkpoint。该验证针对输入可表示性，不引入数据缩放器或通用张量框架。
- **阶段 C 实现：** DataAnalysis 在 Float32 新训练输入预处理及模型评价/预测边界执行上述检查并携带 ColumnID；DataDocumentStore 将训练错误映射为中文、列级诊断，明确训练停止且训练配置/既有 checkpoint 不变。增加 DataAnalysis 下溢拒绝与模型预测拒绝测试及 Store 诊断测试。未修改 UI 控件或已有 checkpoint schema/provider 身份。
- **验证：** `swift test --package-path 02-Packages/DataAnalysis --filter mpsGraphFloat32RejectsNonzeroFeatureValuesThatUnderflowToZero` 通过；隔离 DerivedData 下 `xcodebuild -quiet test -only-testing:eMathicaTests/DataDocumentStoreTests/testGPUFloat32UnrepresentableFeatureReportsChineseDiagnostic` 通过。`git diff --check` 和 `validate_design_set.py` 均通过。两项验证均使用当前 Mac 的 Metal 设备，规模只覆盖 8 行、1 个特征。
- **未验证 / 后续：** Float32 可表示但在特定 GPU 运算中可能损失精度的更广参数范围、超大特征上溢诊断分支、真实 Data UI 下的诊断呈现与用户响应、跨设备/平台行为及一般数据收敛仍未验证。目标二阶段 C 继续。

## 目标二新序列第 10 轮：暂停检查点保存状态与桌面冷打开（阶段 A/B/C，2026-10-27）

- **阶段 A 发现：** 对尚未保存的文档暂停训练时，Store 正确报告检查点仅在内存；成功手动保存后，旧诊断仍未更新，容易让用户误以为检查点没有写入。`.emathica` v2 实际包含 checkpoint v3 分区。实机 Open 面板原先使用扩展名过滤，目标文档不可选。
- **阶段 B 契约：** 仅当成功保存的当前修订包含的 checkpoint 仍等于实时 checkpoint，才把状态改为“已写入当前 Data 文档”；保存期间产生更新 checkpoint 时继续显示尚未持久化。保留自包含 v2 文档及权限重授权语义。
- **阶段 C 修改：** Store 保存成功后核对保存快照与当前 checkpoint，再清除过期持久化诊断；Open 面板改用已声明的 `org.emathica.document` 内容类型。
- **验证：** macOS arm64 定向 Store XCTest 通过，覆盖未保存暂停、手动保存后诊断更新、创建新 Store 重开 checkpoint 并恢复资格。Debug App build 通过，Open 面板实机已允许选中 `.emathica`。
- **阶段 C 实机补充：** 先前一次“unsupportedContent”结果来自绑定到同 Bundle ID 的旧 App 实例，不是 Round11 构建。随后用 Round11 App 完整路径绑定后，同一文件成功打开；界面恢复 CPU Float64、26,889/1,000,000 轮和可继续状态，点击继续后进度到 29,535 轮，批次边界暂停后为 44,106 轮。重开后尚未重新授权保存目录，因此新暂停检查点只在内存；该次恢复未回写文件。文件实际为小型 archive v1（含 table v1 与 checkpoint v3），属于读取兼容路径，不是大载荷 v2 流归档。
- **剩余：** 外接盘固定路径 XCTest 被 App Sandbox 拒绝读取（Cocoa 513），不作为 codec 失败证据；临时用例已移除。跨进程第二次写回、自然资源事件、恢复 RSS/耗时和取消/替换交错竞态仍未验收，目标二阶段 C 继续。

## 目标二新序列第 11 轮：文档分区拒绝诊断与数量边界（阶段 A/B/C，2026-10-27）

- **阶段 A：** 第 10 轮 `unsupportedContent` UI 结果复核确认是旧 App 实例造成的误报。另源码中 18 个受支持分区标识与 `payloads.count <= 17` 上限不一致；合法分区全集若达到 18 项会被拒绝。文档解码错误直接插值显示枚举 case 名，诊断无法区分未知分区、缺表或类型/版本错误。
- **阶段 B：** 以实际支持的分区标识集合长度作为数量上限；保持每种分区自己的类型、版本、重复及必需数据检查。关键容器/表/检查点元数据拒绝路径提供中文诊断，并由 UI 显示 `localizedDescription`，不改变格式或恢复兼容政策。
- **阶段 C 修改：** 将数量上限与已知分区集合统一；为缺失表、未知/重复分区、checkpoint 元数据和 DataTable 类型/版本错误补充中文说明；打开错误使用本地化描述。保留紧凑文件读取 v1、超出 legacy 限制时的自包含流式 v2 写入策略。
- **验证：** Round11 Debug App build 通过；实机同路径打开暂停 CPU Float64 文档、恢复进度、续训并暂停均通过。`testSavingUnsavedPausedTrainingDocumentUpdatesPersistenceDiagnosticAndReopensCheckpoint` 通过；`validate_design_set.py` 通过（26 个模块、1,051 个本地链接）。当前未单独构造包含全部 18 种分区的边界夹具，因此数量上限修复仍缺专门正例。

## 目标二新序列第 5 轮阶段 A：表分区与普通文档分区工作集（2026-10-27）

- **Verified — 保存：** `DataDocumentPartitionCodec.encodeStreamed` 先调用旧 `encode` 物化除 checkpoint 外的全部 `PartitionPayload`；DataTable 先完整 JSON 编成 `Data`，再复制/转换为 `[UInt8]`。所有普通 payload 都被映射成 `StreamedPartitionPayload` 闭包并在 archive 发布前继续驻留。Persistence writer 虽以 64 KiB 写文件，但输入字节已完整存在，故对 DataTable/Study 分区不构成有界编码。checkpoint v3 是唯一直接生成流块的分区。
- **Verified — 打开：** `decodeStreaming` 仅跳过完整保留所选 checkpoint 分区；所有其他分区以完整 `[UInt8]` 保存在 archive snapshot。Store 解码 DataTable 时再以 `Data(payload.bytes)` 输入 `JSONDecoder` 并构造 `DataTable`，归档 payload 与解析对象在解码重叠期都由本地引用持有。普通 JSON study 同样先保留完整 bytes 后解码。
- **工作集含义：** 大表会同时涉及作者态 DataTable、完整 DataTable JSON 表示、`[UInt8]` archive payload 和打开时新构造对象图；具体峰值取决于 Foundation/Swift copy-on-write 行为，尚未测量，不能据静态源码断言精确倍数或 RSS。训练 checkpoint 的训练数据另含最终特征矩阵/标签/RowID；本轮没有测训练驻留态与表驻留态的合并峰值。
- **阶段 B 设计约束：** 优先为 DataTable JSON 建立与 checkpoint 类似的有界 archive source/consumer，但不得改 JSON schema、DataTable 身份/顺序、unknown-field/旧版本解码行为、CRC 校验和 Store 原子发布。读取回调只能暂存新建表状态，archive 全部 framing/CRC 成功后才允许 Store 发布；错误必须保留旧文档会话。需先确定 Foundation JSONEncoder/Decoder 是否能提供真正增量接口；若不能，必须在设计中明确替代序列化格式/向后兼容成本，不能把分块 I/O 称为流式 JSON 编解码。
- **优先级与未验证：** P1 确认 Table JSON 编码/解码可用的流式或增量方案与旧文档兼容；P2 再决定普通小型 study 分区是否继续允许整块缓冲。峰值 RSS、耗时、错误注入、超大表+模型冷恢复及跨进程 App 证据均待阶段 C 验证。

## 目标二新序列第 6 轮阶段 C：大 checkpoint Store 冷重开与续训（2026-10-27）

- **实现：** 新增 `LargeCheckpointArchiveTests.cpuFloat64CheckpointAboveLegacyPartitionLimitSurvivesStoreReopenAndResume()`，以现有 CPU Float64 单隐层训练器运行 2 特征、1,500,000 隐藏单元的检查点切片。测试确认 checkpoint 参数负载为 48,000,056 字节，大于旧 32 MiB 分区限制；真实 DataDocumentStore 将其保存到 `.emathica` v2，分区保持 checkpoint v3 紧凑二进制类型。该规模只是归档边界测试输入，不是产品模型上限或推荐设置。
- **验证：** macOS arm64 定向 Swift Testing 用例通过（1/1，44.12 秒）。新 Store 从已写文件重开后保留 CPU Float64 profile、checkpoint 内容及暂停状态；恢复后批次游标推进，训练数据和配置不变；二次保存并由第三个 Store 再打开后 checkpoint 仍完整。测试文件、DerivedData 与 xcresult 已落在外接盘 `Codex Test Archives/eMathica-Next/本机测试产物/2026-10-27/Goal2-Round6-LargeCheckpoint/`。
- **证据边界：** 这是同一测试进程内三个 Store 实例的文件往返，不等于退出 App 后由全新进程打开。未测峰值 RSS、独立大模型保存耗时、写盘故障原子性或系统压力下的真实暂停/恢复，因此第 6 轮阶段 C 与目标二继续进行；目标三仍按顺序等待。

## 目标二新序列第 7 轮阶段 C：大 checkpoint 后台解码入口（2026-10-27）

- **实现：** DataDocumentStore 新增 `openAsynchronously`，在后台执行 `.emathica` archive 与 checkpoint 解码，只有解码成功后才回到主线程安装文档并校验恢复资格。失败不会先清除当前训练/文档状态。Data 工作台在打开期间显示中文读取状态并暂时禁用编辑；重复打开请求明确失败。保留同步 Store 打开入口供既有内部调用。
- **验证：** macOS arm64 `LargeCheckpointArchiveTests` 两项通过（约 46 秒）：48 MB CPU Float64 检查点经异步打开后恢复并续训、二次保存/重开；主 actor 在打开任务挂起解码时仍可执行；无效 archive 打开失败后当前表未变且读取状态复位。App Debug 构建通过。
- **真实 App 观察：** 本轮隔离 App 启动并打开 48 MB Repause 文档后，Computer Use 的 AX 状态/截图调用超时，未能确认界面显示最终恢复状态。进程 RSS 约 554 MiB；采集到的线程样本显示主线程当时在 AppKit 事件等待，而非 checkpoint 解码栈，因此不能据此断言 UI 主线程阻塞，也不能把该观察当成打开成功。App 已通过 UI 退出，随后确认隔离构建进程不存在。
- **剩余验证：** 本轮真实界面完成状态、兼容性校验是否需要移出主线程、完整冷恢复的 RSS 峰值和时长仍未知；后台解码目前不可中断，后续应单独设计大文件取消与关闭生命周期。该轮不改变 checkpoint 精度、身份、兼容矩阵或 v2 自包含归档语义；目标二阶段 C 继续。

## 目标二新序列第 8 轮阶段 C：保留内存压力事件状态（2026-10-27）

- **实现：** DataDocumentStore 现在缓存最后观察到的 memory pressure event，并订阅 `.all` 事件；`.normal` 会清除供未来训练启动检查的 warning/critical 状态，但不会自动恢复已经暂停的任务。训练启动阶段会在读取 thermal/Low Power Mode 后检查已缓存的内存压力；warning/critical 已知持续时请求首个完整 mini-batch 后暂停，不修改 CPU Float64/GPU Float32 profile、模型或训练配置。
- **验证：** macOS arm64 定向 Store 测试 2/2 通过：CPU Float64 warning 与可用 Metal GPU Float32 critical 在任务启动前注入，均于首批安全边界暂停并保留 profile/config/checkpoint；normal 在未来训练启动前清除 warning，且恢复到 normal 不自动恢复已暂停任务。Debug App 构建通过。测试产物归档在外接盘 `Codex Test Archives/eMathica-Next/本机测试产物/2026-10-27/Goal2-Round8-MemoryPressure/`。
- **证据边界：** 测试通过 Store 注入宿主事件验证状态机，没有真实制造系统内存压力；无风扇设备实际温控、自然 warning/critical/normal 通知顺序、CPU/GPU 资源峰值和取消在启动边界的表现仍待目标二后续轮次验证。

## 目标二新序列第 9 轮阶段 A/B/C：训练 worker 启动前取消清理（2026-10-27）

- **阶段 A 发现：** 训练启动先发布 `.running` 并占用 compute slot，再创建宿主 Task。Task 在等待旧 worker 退出后有一个早期 guard；若用户在 Task 进入主体前立即取消，guard 会直接返回，跳过主体 `catch` 和统一尾部清理，可能遗留 `.running` 状态、request/task 引用和 compute slot。worker 启动后的合作式取消及等待 worker 真实返回后释放槽位的契约已存在。
- **阶段 B 方案：** 启动前取消也走完整清理；状态发布、checkpoint 清理和槽位释放必须由 request ID 守护。过期 request 只释放自己拥有的资源，不能覆盖新 request。延续现有取消语义丢弃当前运行的未完成模型/checkpoint，不改变训练数学、精度、checkpoint schema 或安全暂停边界。
- **阶段 C 实现：** 在训练 Task 启动早期 guard 增加取消/过期 request 清理；新增立即取消及 worker 已报告进度后取消的回归测试，检查中文取消诊断、idle phase、checkpoint 清除和 compute slot 释放。未改 DataFeature UI。
- **验证：** macOS arm64 定向 `testImmediateTrainingCancellationReleasesComputeSlot` 与 `testCancellationAfterWorkerProgressReleasesComputeSlot` 均通过；后者按当前可用 profile 覆盖 CPU Float64 与 GPU Float32，确认 Store 观察到首轮进度后再取消，等待任务槽位释放。隔离 Debug App 的真实 Data 界面以 8 行分类练习运行 CPU Float64 100,000 轮，在超过 3,000 轮后取消并显示中文安全取消诊断；随后立即重新启动训练并观察到进度，再取消成功。真实界面另选择 GPU Float32，在第 40/100,000 轮后取消并显示相同诊断；重新启动后第 12/100,000 轮可见并再次取消成功。GPU 状态显示 Metal 当前进程分配量 5.5 MB、设备建议工作集 17.76 GB，同时注明这不表示剩余显存。样例未保存，App 已退出。两项 xcresult 与日志在外接盘 `Codex Test Archives/eMathica-Next/本机测试产物/2026-10-27/Goal2-Round9-Cancellation/`；`git diff --check` 通过。
- **未验证：** 未覆盖旧 worker 退休等待、新文档失效与新训练请求交错的全部竞态。自然系统 memory/thermal/low-power 事件、真实 UI 状态与长 GPU 批次取消尾延迟仍未知。

## 目标二新序列第 10 轮：Data 与 Plane 宿主资源仲裁（阶段 B/C，2026-10-28）

- **已接受策略：** App/Integration 宿主拥有跨模块 CPU/GPU、前后台、热/内存状态和运行优先级；Data 负责训练/精度/checkpoint/批次边界协作暂停与恢复，Plane 保持实时交互、采样生命周期和结果接纳。禁止 Data↔Plane 直接调度，也不擅自改跨模块公共 API。明确保留 CPU Float64 与 GPU Float32，不由调度器降精度；checkpoint 写入失败不得标为可恢复；资源稳定后 3 秒迟滞，只有宿主让渡且 checkpoint 已持久化/兼容才自动恢复。
- **阶段 C 首片：** App `AppComputeResourceCoordinator` 接管系统 thermal、Low Power Mode、memory pressure 和 scene phase 观察；后台/资源约束向 Store 请求安全暂停。Plane 模型会在初始化时立刻采样，因此路由先等待 GPU Float32 完整批次暂停，再创建 Plane 模型。CPU Float64 worker 使用 `.utility` 优先级并与 Plane 并存；当前标量 worker 单任务执行。检查点失败时 Store 状态设为 failed 且不可继续，保存重试成功后才恢复 paused/可恢复状态。Store 提供内部宿主控制入口，未改变跨模块公共 API。
- **定向验证：** macOS arm64 定向 Store XCTest 4/4 通过：CPU Float64 与 GPU Float32 宿主暂停、自动恢复后仍保留 profile；用户手动暂停不自动恢复；CPU/GPU checkpoint publication 失败后都不标为可恢复，重试保存后重新获得恢复资格。Debug App 由测试目标成功构建。Computer Use 检查 Plane 路由进入后首轮采样状态可见，之后 eMathica 已关闭。测试结果归档于外接盘 `eMathica-Test-Artifacts/Goal2-ResourceArbitration/`；此前 checkpoint 验证输出已从 `/private/tmp` 转移到同一外接盘目录。
- **明确未验收：** 本机没有完成真实 CPU 训练与 Plane 交互的同时负载/响应测量，也没有在 GPU 训练运行时以 UI 实测 Plane 路由安全让渡；未真实制造自然 thermal/memory/low-power 事件，未实测系统中断恢复、功耗、热迟滞或其它平台。已创建 Plane 后缺少 PlaneFeatureApple 对宿主暴露的活动采样/取消 hook，因而无法在运行中 Plane 任务期间做细粒度调度；需未来共享 Runtime/App 集成评审接口所有权后处理。本轮阶段 C 仅完成可控首片，目标二继续。
- **策略确认后的首片校正：** 前台 Plane 进入条件只受系统安全约束、应用生命周期和当前内存/热压力阻止；低电量模式单独暂停后台训练，但不压过可运行的前台交互。App 宿主保留已观察到的 warning/critical 内存状态，前台切回、热状态恢复或低电量关闭均不能绕过尚未清除的内存压力而恢复训练。训练恢复仍要求连续稳定 3 秒、宿主让渡标记和当前持久化兼容 checkpoint。
- **校正验证：** Swift 前端语法解析和 `git diff --check` 通过，设计集验证无环且本地链接有效。Debug App 构建在 Xcode Swift Package 解析阶段持续无输出并进入不可中断等待；已对该构建进程发送终止信号，但系统仍显示进程处于 I/O 等待，因此本轮没有声称构建通过，也未启动 App。未重复既有 checkpoint、自动恢复或热/内存/低电量 Store 测试。
