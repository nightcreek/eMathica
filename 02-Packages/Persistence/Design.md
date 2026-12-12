# Persistence 详细设计

状态：**DRAFT / 2026-10-10 已实现最小 SnapshotArchive / PersistenceCodec 首片，正式 target 仅依赖 DocumentModel；真实 Notebook、Plane Expr、Geometry 与 Symbol identity 已经独立进程 decode 验证，见 §18 和[crash-safe publication validation](../../03-Validation/Crash-Safe-Publication-First-Slice.md)。Apple 验证 adapter 另证明同目录 temp + file sync + atomic rename + directory sync 的本机发布路径和 old-or-new 进程中断结果，但它尚未进入正式 Persistence target。** 完整保存发布 API、文件容器、wire schema、格式兼容、资源闭包与跨平台 crash durability 未冻结或验证。

**Data 首片补充（2026-10-23，DRAFT 候选，不冻结格式）：** 新增独立 `.emathica` v1 单文件 archive 候选，采用版本化外壳和 `data.table` JSON 分区；它与实验性 EMD3 `SnapshotArchive` 分开，尚未替代后者或建立通用迁移/未知分区策略。Data App 宿主已接入 table codec 和 macOS 同目录暂存、同步、原子替换 publisher。archive 编解码单测、App 构建及 macOS 真实 Save/Open 跨实例往返均已通过，恢复的表格与统计一致；XCTest UI runner 因启动前 signal kill 未运行断言，跨平台发布保证、冲突恢复与完整文件协调仍未验证。候选实现详见 `EmathicaDocumentArchive.swift`，证据见 [Data 首切报告](../../03-Validation/Data-First-Slice-Report.md)。

**目标二 archive v2 方向（2026-10-27，已获用户选择，阶段 C 实现中）：** 保持 `.emathica` 单文件与 v1 读取兼容；普通小文件继续使用 v1，大分区由 v2 以 UInt64 长度分块流式写入/读取，并对每分区校验完整性。v2 不设 32 MiB 单分区/64 MiB 总文件的产品限制；格式仍校验溢出、平台可表示长度、分区数和损坏内容。宿主必须将完整 archive 写入同目录临时文件，全部成功后原子替换并同步目录。DataAnalysis 的 checkpoint 迁移为无损类型编码及同文档输入身份摘要，不使用 sidecar。详细实现与验证状态见[Data 首切报告目标二新序列第 1 轮](../../03-Validation/Data-First-Slice-Report.md)。wire schema 与失败原子性在实现验证前仍标为 DRAFT。

## 1. 所有权与包边界

Persistence 是无界面的文档存储包：消费固定的已提交内容及资源，编码、发布、读取和迁移，返回可恢复候选与对应保存回执。唯一产品依赖为 Document 的 Model 产品，不链接 DocumentRuntime 或各领域包。

不包含文件选择窗口、保存对话框、进度控件、文档业务编辑、图形/音频重算或导出格式。App 提供目标访问权限与存储端口，领域适配器提供 codec，DocumentRuntime 管理当前作者状态和保存标记。这里的“无界面”也包括不得因需要预览而导入 Canvas/FormulaUI。

保存数学作品与导出 PNG、音频或 Word 是不同用例。Persistence 保存作品及其必须保留的制品；如何生成这些制品归领域和 Export，不能通过截图重建数学定义。

## 2. 内部模块

FormatEnvelope 管理文档外壳与版本；PartitionCoding 组织固定 codec 集合；ResourceManifest 管理资源清单及完整性；Publication 管理目标顺序及发布回执；Restore 管理离线恢复候选和迁移。

先可用一个 target；只有独立链接/平台隔离需要才拆内部目标。存储端口可由平台实现，但不把平台文件协调或权限 UI 放进编码器。无静态全局 codec 注册中心；每次操作固定能力集合。

## 3. 五组公开入口

| 操作 | 输入 | 输出 | 失败责任 |
|---|---|---|---|
| `inspect` | 受限读取源、格式能力/预算 | 外壳版本、分区/资源概况、所需 codec 能力和兼容诊断 | 只检查元信息不表示全文可恢复或可编辑 |
| `prepareSave` | Document 已提交捕获、固定 codecs、保存政策、预算 | 全分区编码/不透明保留覆盖报告与固定保存制品计划，或诊断 | 缺条件、绑定、必要资源或编码能力时不触碰正式目标 |
| `publish` | 制品计划、目标会话、前置存储版本、取消条件 | 已发布回执、冲突或失败/结果待确认 | 准备成功不能当发布成功 |
| `readRestoreCandidate` | 读取源、codecs、支持版本及限制 | 不安装的 DocumentModel 恢复候选、资源持有和诊断 | 损坏不能伪装空文档 |
| `migrate` | 已固定原内容、明确迁移路径及目标版本 | 新候选和迁移报告 | 失败不覆盖原文件，不隐式降级未知内容 |

目标会话的建立/关闭、操作取消与进度是上述操作的生命周期辅接口。进度输出结构化阶段和已处理量，不包含界面文案或虚构百分比。

## 4. 保存捕获及字段语义

prepareSave 只接收可验证属于 committed 状态的捕获，不接受任意有效预览快照。捕获至少关联文档作用域、明确提交依据、不可变记录/分区，以及已固定内容身份和寿命的资源。

拟定的外壳语义包括：格式标识及版本、文档身份、对象记录、分区标识/schema 版本/必需能力、资源清单和内容完整性信息。提交标记用于本次保存回执和诊断，不要求恢复旧撤销栈。确切字段编码、容器和摘要算法未冻结。

记录与分区必须能恢复身份、定义、显式约束、展示关联和作者配置。函数的共同/分量条件、几何近似坐标的解释与误差、符号声明身份也在作者语义闭包内。依赖索引、求值缓存、GPU handle 和实时任务不作为恢复权威内容的必要来源。若用户将派生音频/结果表保存为固定作品制品，该字节属于必须保留内容，不再按缓存清除。

逻辑上合法的缺失对象引用允许保存并诊断；资源清单声明自包含却找不到相应字节是保存错误。两者不能统一成“缺失可忽略”。便携作品首期不依赖临时外部路径。

## 5. 领域 codec 与未知分区

宿主组合适配器同时了解领域值与 Persistence 端口；本包不 import 音频、模型、数据、Formula 或 Canvas。codec 明确支持的 schema、编码/解码范围、必要资源枚举、预算与结构诊断，不负责运行求值器。

每个已知分区编码必须保留其源状态含义；是否可编辑由 Document 与领域校验决定。解码后的不可变值不能借用已释放的输入缓冲。已知分区内出现未知语义节点时，不能先解出可理解部分再把未知子树省略；第 30 轮的节点/条件与不透明保留规则见第 13–16 节。

未知内容分三类处理：

1. 外壳本身不认识且无法解释对象/资源边界：拒绝完整恢复，可只读返回原文件信息，不能猜格式。
2. 外壳可理解，未知分区可完整封存，且资源引用采用可识别完整清单：保留原字节/schema/资源，标为不可解释；若其关系不明，相关编辑仍受 Document 的 impactUnknown 限制。
3. 未知分区可能引用清单之外资源，或改写已知内容会破坏未知关系：不得声称安全无损重存；可保留整份原文件或拒绝该写入用例。

已知分区的未知字段也必须有明确保留政策，否则拒绝“无损往返”要求。不能解码到旧结构再悄悄丢字段。codec 缺失不是数据损坏，也不是该分区为空。

## 6. 发布顺序、冲突及回执

同一保存目标只允许一个发布队列。目标身份由存储端口归一化，不能仅凭路径字符串把同一文件的别名当两个目标。首期跨进程写入通过独占目标访问或可验证条件替换实现；后端无法提供其中之一时不承诺冲突安全写入。

目标会话在准备前登记保存请求顺序与捕获提交依据。较旧捕获若在较新发布之后才入队，返回 superseded，不覆盖目标；不同文档实例不能在同一会话混排。准备可并行，发布按已登记顺序进行；早期准备失败必须明确终结队列项以免永远挡住后续任务。

发布阶段先写入隔离暂存区，验证必要内容和资源，然后使用该存储端口声明的原子替换/事务机制发布完整版本。不能分别覆盖 manifest 和 sidecar 后就称原子保存。多文件容器若不能原子切换整个版本，需要版本目录与单一提交点等协议，具体选择待文件系统实验。

覆盖还必须检查目标的预期存储版本。外部进程修改后返回 conflict，不静默覆盖；读入恢复也必须固定同一存储版本，不能从旧 manifest 和新资源拼出混合文件。

成功回执绑定文档实例/捕获、提交依据、规范化目标、已发布存储版本、资源完整性和存储确认等级。宿主再调用 Document.acknowledgeSave。不能将编码完成、上传已排队或暂存完成当保存成功。

发布可见性与断电后的持久性是不同保证；适配器必须说明实际同步/提交保证，不能在未验证时宣称崩溃安全。发布结果不确定时返回 publicationUnknown，保留恢复所需信息；重试前查询实际目标版本。不能自动再写一次让旧数据覆盖新状态。

**首片验证状态（2026-10-10）：** 验证层 macOS publisher 对单文件 archive 使用同目录临时文件、archive size limit、完整写入、`fsync` + `F_FULLFSYNC`、同目录 `rename`，再 `fsync` 父目录；仅完成这几步后才生成 `.fileAndDirectorySynced` receipt。Document 对应 capture 收到匹配 receipt 后才 acknowledge。测试显示 replace 前失败保留完整旧 archive，replace 后 receipt/目录确认失败返回 `publicationUnknown`，正式路径可读出完整新 archive。子进程 SIGKILL probe 同样只观察到完整 D0 或 D1。Linux/Docker Desktop 的 Glibc adapter、core build/test 与同等高层发布阶段现已验证，详见[non-Apple 报告](../../03-Validation/D03-Non-Apple-Core-Validation.md)。这些证据不证明断电、设备缓存、内核崩溃或其他 Linux 文件系统配置下的耐久性；这些边界仍为 `PLATFORM_DURABILITY_UNVERIFIED`。原 macOS adapter 证据见[报告](../../03-Validation/Crash-Safe-Publication-First-Slice.md)。

## 7. 取消、失败与素材寿命

准备阶段取消可释放本次暂存与租约，不影响正式版本。已经跨过发布提交点后收到取消，应报告实际已发布结果，而非假称没有副作用；无法确定提交点则走待确认状态。

资源按不可变内容身份验证，不能只 pin 一个可变路径。读取途中内容变化或校验不符直接失败。活跃捕获持有必要资源直到发布/取消终结；保存制品成为持久版本后，其资源持有独立于运行时捕获。

清理只删除已证明属于本操作的暂存资源，不能清理原作品或未知分区引用。共享资源去重不等于允许原地修改；内容寻址与 Entity 身份是不同概念。垃圾回收算法与容器选择本轮未定。

输入格式须限制尺寸、解压总量、递归深度、分区数量和资源数量；拒绝重复身份/冲突条目及逃出容器的路径。文档解码只处理数据，不执行嵌入脚本或任意插件加载。这里是格式边界要求，不新增权限界面。

## 8. 恢复与迁移

读取固定外壳与资源 → 校验完整性和预算 → 用支持的 codec 解码/迁移 → 形成离线恢复候选 → 宿主交 Document.prepareRestore → 校验成功后显式 install。

Persistence 不关闭当前文档、不切换 UI。失败时原文档实例和原文件保持；未知能力按政策封存，不创建伪零坐标或空公式。新安装实例与旧后台任务隔离由 Document 保证。

迁移必须有明确 from/to 路径、转换范围、损失和资源映射。默认在新候选上操作，保留原输入直到新的发布成功。迁移跨多个分区时需要共同版本检查，不能某些分区升级成功就保存一个不兼容混合版本。格式版本未知不自动猜成最近的旧版。

初期不承诺任意旧 eMathica、`.ggb` 或 Blender 文件可直接恢复。外部格式导入应有专门转换适配器和损失报告，不能塞进 Persistence 的核心解码分派。

## 9. 未来领域的接入合同

| 领域 | codec 提供的作者内容与必要资源 | 本包不承担 |
|---|---|---|
| 音频创作 | 源函数引用、时间/音色映射、作者序列；已选固定音频制品 | 合成、播放器、试听缓存生成与波形展示 |
| 建模 | 参数化步骤、来源、编辑操作或独立网格及必要资源 | 重建模型、拓扑修复、Blender转换 |
| 数据分析 | 数据源版本、列语义、处理/实验配置、选定结果和模型制品 | 训练、统计重算、图表显示；不承诺只凭种子完全复现 |
| Formula/Notebook | 记法、内容结构与引用；原图等已选来源 | 公式排版、OCR、内容自动补全 |
| Canvas/FormulaUI 配置适配 | 可恢复实例、相机和显示配置的值 | GPU/窗口句柄、输入法组合、临时布局缓存 |

未来领域接入需要定义 codec、schema、完整资源列表和未知版本策略；无需修改中央 Entity 类型枚举。新能力不能通过保存时重新求值来弥补缺失作者定义。

## 10. 接线示例

```text
capture = document.captureCommitted(allAuthorContent)
request = destinationSession.reserve(capture.commitBasis)
prepared = persistence.prepareSave(capture, fixedCodecs, policy, limits)
if prepared.failed: destinationSession.finishFailed(request)
else:
    receipt = persistence.publish(prepared, request, expectedStorageVersion)
    if receipt.published: document.acknowledgeSave(capture, destination, receipt)
    else: host.handleConflictFailureOrUnknown(receipt)
```

D0 保存期间形成 D1：回执只确认 D0，不清除 D1 的未保存状态。文件选择、错误提示和是否再次发起保存由宿主处理，本包仅给准确状态。

## 11. 验收规格（全部 NOT_RUN）

| ID | 案例 | 要求 |
|---|---|---|
| V01 | 两视图圆保存重开并移除派生缓存 | 身份/定义/展示配置仍恢复 |
| V02 | 拖动期间保存 | 只读取已提交内容 |
| V03 | D1准备快于D0 | 发布不倒退，回执归属明确 |
| V04 | 已发布D1后才登记D0 | superseded，不覆盖 |
| V05 | 外部修改/路径别名并发写 | 冲突或同队列协调，不误认为两个独立目标 |
| V06 | 原素材路径内容变化 | 固定内容验证失败，不混版本 |
| V07 | 缺失对象引用/缺失必需字节 | 前者可诊断恢复，后者拒绝完整保存 |
| V08 | 未知分区与资源 | 完整封存才可重存，不丢字段或资源 |
| V09 | 暂存、提交点前后故障 | 原版本保护，确认等级真实；不确定状态可追查 |
| V10 | 提交后取消 | 返回实际发布结果，不能假称取消无副作用 |
| V11 | 迁移/恢复失败 | 不替换当前文档，不覆盖原文件 |
| V12 | 多分区版本不兼容 | 拒绝混合版本发布 |
| V13 | 超限/非法容器路径 | 受控拒绝，不越界读写 |
| V14 | 音频/模型/数据 codecs | 无需导入领域或前端包，不执行重算 |
| V15 | 旧保存回执迟到 | 不把新状态标保存，不回退最新成功记录 |

先以内存存储端口、两个假领域 codec 和故障注入验证协调，再验证真实文件系统的发布保证；模拟通过不代表平台原子性或断电持久性通过。

## 12. 未决与交接

容器格式、摘要选择、平台事务能力、资源去重/回收、未知schema完整性、迁移版本矩阵仍需实现实验。D04 已有受限 V1/V2 executable compatibility prototype；2026-10-10 起，正式 Persistence admission result 已由 Geometry integration target 消费，连接 typed Geometry、opaque partition、host edit gating 和 D03 durable publication/reopen 验证。API 与 wire schema 仍为 DRAFT，V1/V2 fixture 仍只属于 validation prototype。

第 7 轮只形成存储与发布基线；第 30 轮补语义编码与跨领域往返要求。Export 已有独立草案，本轮不把它的格式能力或平台验证算作 Persistence 已完成。

## 13. 第 30 轮：固定 codec 能力与语义闭包

每次 `prepareSave`、`readRestoreCandidate` 和 `migrate` 接收一套**固定的领域 codec 能力**。能力声明至少列出分区标识、可读/可写 schema 范围、已知节点标签、未知字段/节点保留政策、必要资源枚举方式、可执行迁移路径与预算。能力清单只用于本次操作，不形成全局运行时注册中心。Persistence 检查全捕获是否由这些能力完整覆盖，并记录每个分区是已理解编码、未解释但可不透明保留，还是必须拒绝；缺少 codec 不等于分区为空。

已知语义节点使用稳定、带版本的标签与字段，不能把 Swift/其他语言的 enum 序号、内存布局或显示字符串当磁盘协议。解码须检查节点类型、参数个数、子项顺序、声明引用、预算和结构边界。已知 schema 的往返目标是**语义与结构信息完整**，不要求重新编码后字节逐位相同；不透明保留的未知内容则必须按承诺保留原载荷字节及其资源关联。迁移前后若主动规范化有理数等已知内容，需列出规范规则与兼容版本，不能隐式改变作者含义。

Document 对象身份、展示实例身份、MathSemantics 符号声明身份和资源内容身份分别编码与校验。声明表/作用域及引用边必须使“同名异声明”重开后仍不同；无关新 Entity 不能因名称相同继承旧引用。重复身份、悬空的内部声明引用或非法跨作用域引用属于结构诊断；允许保留的外部对象缺失引用则按领域规则保留并诊断，不能统一按损坏处理。所有领域载荷的引用与资源摘要要覆盖新增 Condition 中的符号和外部槽，摘要不完整时不得声称可安全删改或独立复制。

## 14. 新增领域值的最低往返要求

下表规定 codec 必须证明的语义，不冻结具体 JSON、二进制或容器格式。领域 codec 定义值与版本，Persistence 只编排、校验覆盖、封存资源和发布。

| 来源领域 | 必须保留的已提交语义 | 不允许的替代 |
|---|---|---|
| MathSemantics | 精确整数/有理数、符号声明/作用域、`pi` 精确常量、`sqrt`/ `sin`/ `cos` 节点、typed 比较、`isDefined`、有限有序 `allOf`（含空组）及操作数顺序 | 把 `pi` 存成小数，把 Condition 存成 0/1，把 `sin` 的弧度语义交给设备角度模式决定 |
| FunctionDefinitions | 完整参数身份与顺序（含未使用参数）、输出分量顺序、区间边界、共同与逐分量 Condition、外部槽及必要来源 | 仅保存 Expr；把 `x/x→1` 的 `x≠0` 丢弃；将条件移到不可执行的显示注释 |
| Geometry | 自由点精确 Expr 或近似载荷的代表值、表示/误差/来源、稳定局部符号槽与数学空间；圆的 center/through 稳定引用和角色 | 近似坐标改存无误差裸 Double；把派生半径变作者字段；按同名点重绑 |
| Formula / Notebook | 作者记法的结构节点、空槽/未完成状态、符号关联及源/投影政策；内容块和嵌入引用 | 只保存排版文本/图像；把未完成书写默认为已接受 Expr；使函数投影变成第二份可写定义 |
| 固定声音/模型/数据制品 | 作者选择保留的实际字节、来源/配置/资源与可用性声明 | 只存算法名或种子却宣称可重开原制品；把必需素材当缓存清理 |

数学上未定义的表达式如 `1/0`、`sqrt(-1)` 可以是结构合法的作者内容，codec 不应调用数值求值来决定是否允许保存。非法有理常量“分母为零”、错误 arity、错误 Expr/Condition 类型则是结构错误。空 `allOf` 只表示无附加限制；重开后仍不得被解读为“函数处处有定义”。Formula 的解释结果若只是可重建派生值，不应在磁盘上与作者记法并列成为第二权威；若 FunctionDefinitions 是作者权威，记法附件要保留对应依据或标不同步。

域内引用缺失可以作为作者状态继续恢复；缺失一份被承诺自包含的固定音频、网格或表格字节，则不能报告完整恢复。保存计划应先由 codec 枚举必要资源闭包并验证不可变内容身份；对无法枚举的未知载荷，不得用“文件大概还在”推断闭包完整。

## 15. 未知节点、旧 codec 与迁移边界

未知内容有不同粒度：未知外壳、未知整个分区、已知分区中的未知字段，以及已知 Expr/Condition 树中的新节点。只有能确定长度、边界、引用/资源闭包并能原样携带的粒度，才有资格报告 `opaquePreserved`。旧 codec 读取 `sin` 或新 Condition 但不理解其子结构时，不能返回一个删去该节点的“已理解函数”。如果原始载荷可完整封存，可作为不可编辑内容保留；若用户要编辑该分区或修改可能影响它的来源，首期应拒绝，除非有明确的局部保留与影响证明。

新创建的运行时值若当前写入 codec 不认识，且没有可继承的原始不透明字节，不能用 `opaquePreserved` 假装已经保存；`prepareSave` 必须失败。已知分区的未知字段若编码器不能保留，亦不得输出“无损重存”回执。完整原文件只读保留与可恢复成 Document 候选是两种能力，`inspect` 或外壳可读不证明后者。

迁移须按 from/to schema 与领域 codec 能力逐项规划。不能把未知节点换成其排版文本，也不能以旧数值近似替换精确 `pi`。若迁移只理解部分分区，且未知分区可能引用被改动的身份/资源，应停止发布混合新版本或保持旧文件只读。恢复候选安装前，Document 与领域校验器还须确认已解码值、可保留未知内容及关系/资源摘要的安全范围；Persistence 的解码成功不自动授权编辑、删除或导出。

## 16. 发布回执与重开证据

新增节点不改变已有保存时序：只捕获 committed 状态，预览会话不能成为普通保存输入；每个请求携带明确提交依据，同一规范化目标按请求登记顺序发布。新定义及其 Condition、来源、资源在 `prepareSave` 中作为整体编码检查；一个分区失败即不形成可发布的“部分作品”。D0 发布成功而作者已提交 D1 时，回执只确认 D0。多个任务准备并行可以，旧快照不能晚到覆盖已发布新快照。

`publish` 回执至少区分暂存完成、目标可见、资源/清单完整性已验证、适配器声称的同步等级以及发布结果未知。只有实际完整发布且与捕获、目标和版本相符的成功回执可交 Document.acknowledgeSave；不因内存中还能读到内容就称磁盘恢复已验证。若发布结果未知，先查询/读取同一存储版本再判定，不能盲目重试。具体断电持久性仍需真实存储端口实验。

重开验收必须实际经 `readRestoreCandidate` 与 Document 安装新实例，核对对象/展示身份、符号绑定、条件、近似证据、缺失引用及固定制品字节。几何求值/Formula 排版等缓存可以缺席并重建；恢复不应依赖它们。单次保存的完整性检查和独立重开测试分别提供证据，不能互相冒充。

## 17. 本轮新增行为规格与交接

以下 **V16–V33 全部 NOT_RUN**。先用固定假 codec、故障注入和内存目标验证覆盖及发布状态，再用真实文件端口验证跨进程冲突、原子可见性、资源同步和重开。静态文档检查不能证明字节协议或断电恢复。

| ID | 输入/控制顺序 | 可观察断言 |
|---|---|---|
| V16 | 精确 `pi` 保存重开，另有相同显示小数近似输入 | 两者语义与来源不同，不能互换 |
| V17 | `sqrt(2)`、`sin(pi)`、六种比较和 `isDefined` 往返 | 稳定节点种类、类型、操作数及弧度含义均保留 |
| V18 | 空/换序 `allOf` 保存重开 | 空组仍无附加限制，顺序不偷偷规范化成另一结构 |
| V19 | 两个作用域同名符号，条件只引用其中一个 | 声明身份和绑定边恢复；不按显示名重新绑定 |
| V20 | `x/x→1` 的函数含共同/分量条件，codec缺少条件能力 | prepareSave 整体失败；不能只存新 Expr 或报告成功 |
| V21 | 多分量函数含未使用参数、开闭区间与外部槽 | 参数/分量顺序、范围、来源和 Condition 完整往返 |
| V22 | 自由点近似坐标与局部符号槽；圆引用 A/B | 代表值、误差、来源、数学空间及角色保留；半径不成为作者字段 |
| V23 | 结构合法 `1/0`、`sqrt(-1)` 与非法分母零有理常量 | 前两者可保存为表达式，后者结构拒绝；不在存储期求值裁定 |
| V24 | 作者 Formula 有未完成根号，函数另有已提交定义 | 前者按内容政策恢复 incomplete，后者不被草稿覆盖 |
| V25 | 旧 codec 遇到已知分区中的未知 Condition 节点 | 可完整封存时仅不透明保留；不能删子树后称已理解/可编辑 |
| V26 | 新创建节点无写入 codec，也无原始不透明字节 | prepareSave 拒绝，不能伪造 opaquePreserved |
| V27 | 未知字段引用资源且清单不完整；随后请求编辑或重存 | 拒绝无损承诺或保持整文件只读，不静默丢资源 |
| V28 | 缺失 B 对象引用与缺失固定音频字节并存 | 前者按领域诊断可保存，后者使完整保存/恢复失败 |
| V29 | 迁移只认识部分分区，未知部分可能引用待改身份 | 不发布混合新版本，不改原文件 |
| V30 | D0 编码慢、D1先准备完成；同目标并行保存 | 登记顺序与版本检查阻止旧快照覆盖新快照；回执各归其提交 |
| V31 | 发布后结果未知或取消越过提交点 | 查询实际版本；报告已发布或待确认，不假称无副作用 |
| V32 | 发布成功后在全新实例重开，清空几何/排版缓存 | 定义、引用、条件与资源恢复，缓存可重建且不承载数学真相 |
| V33 | 公共签名/依赖与跨平台编码审计 | Persistence 只依赖 Document Model；无领域/前端源码反向导入或语言 enum 序号格式 |

下一步按单包节奏复核 Export 对新增 Expr/Condition、固定制品与格式损失的处理。Persistence 仍须通过领域 codec 原型和真实存储端口验证；本轮不选择容器、压缩或摘要算法，也不宣称旧 eMathica 文件直接兼容。

## 18. 第57轮：Document 捕获与存储目标之间的协议

本轮只细化 Persistence 已有五组入口及目标会话，不增加 Package，也不让 DocumentRuntime 依赖 Persistence。Document 第36–39节提供的 `captureCommitted` 是唯一普通保存输入；Persistence 接收的是固定作者内容、提交归属、用途闭包及资源租约，不自行调用 Document 的“当前状态”。`capturePreview` 即使内容与某次提交相同，也不能作为普通保存输入。创建保存任务时，宿主向目标会话登记捕获；`prepareSave` 可以在队列等待期间并行运行。

| 保存边界 | 输入必须证明 | Persistence 输出与宿主下一步 |
|---|---|---|
| 登记目标 | 规范化目标身份、打开实例、已提交捕获及同实例提交发生顺序 | 目标内的请求归属和位置，或 `superseded`/实例冲突；宿主不能只按路径字符串建队列 |
| 准备制品 | 登记请求、固定 codecs、闭包/资源清单及预算 | 全覆盖的不可变计划或逐分区诊断；计划绑定原捕获和本次能力集合 |
| 正式发布 | 计划、同一请求、预期外部存储版本、所需确认等级 | `published`、`conflict`、`failed`、`publicationUnknown` 之一；不能用暂存完成代替 `published` |
| 保存确认 | `published` 且达到本次政策要求的发布证据 | 宿主将原捕获与回执交 Document `acknowledgeSave`；只确认该目标的该次提交 |
| 恢复读取 | 固定目标版本、同一次 manifest 与资源集合、固定 codecs | 离线候选及证据或明确失败；宿主再请求 Document 安装 |

`captureCommitted` 的提交顺序仅用于**同一文档实例的保存发布先后**，不要求 Persistence 解释数学依赖或把内容哈希当提交身份。候选接口可由 DocumentModel 提供同实例两个捕获的受检先后关系；具体标识形式留给接口原型。撤销后得到的内容即使与旧内容相同，也是一项较后的发布，不能因字节相同被归为旧请求。不同实例、不同目标的捕获不作全局排序。

## 19. 每个目标的发布状态机与顺序

目标会话的状态最少区分 `open`、`publishing`、`reconcilingUnknown`、`closed`；单个请求区分 `registered`、`prepared`、`publishing`、`published`、`failed`、`superseded`、`unknown`。这些是行为状态，不冻结公开枚举。准备可并行，**同一规范化目标的正式提交点串行**。`published` 后回执与实际目标版本必须相互对应；队列继续推进不能修改旧回执的归属。

登记后来的较旧捕获时，若该目标已经登记或发布更晚的同实例提交，直接返回 `superseded`；不能因为它刚请求保存，就让它覆盖更晚作者状态。较早请求准备慢时，可以选择等待或在尚未跨发布点前明确标为 `superseded`，再推进较新请求；不能让较新版本先发布、然后由较早请求晚覆盖。准备失败使本请求终结并允许后项继续；旧失败不能使新成功记录倒退。

保存到另一目标是独立会话。`Save As` 不继承原目标的预期存储版本或已保存回执；同一真实目标的路径别名、文件标识别名或平台 URL 别名必须由存储端口归一化到同一队列。无法可靠判断是否同一目标时，首期拒绝冲突安全承诺并报告 `targetIdentityUnknown`，不能悄悄并行写入。

跨进程修改通过存储端口的条件发布能力检查。`conflict` 保留外部版本与未发布制品供宿主决策；不会自动覆盖外部编辑、也不会向 Document 发送成功确认。后续若用户决定改目标或重新保存，须重新固定预期存储版本与本次作者捕获，不复用旧回执冒充新的发布。

## 20. 不确定发布结果的核验与回执资格

越过提交点但未收到可靠确认时返回 `publicationUnknown`，携带可用于核验的目标、请求、计划及预期/候选存储版本信息。此时**同目标进入 `reconcilingUnknown`**：暂停后续正式发布和本请求盲目重试，直到存储端口按其能力读取目标版本并核验 manifest、资源完整性及请求归属。若能证明目标就是该请求的完整新版本，才转成具有相应确认等级的 `published`；若证明原版本仍在且提交未发生，可标 `failed` 并安全推进；若既不能证明成功也不能证明未发生，维持 unknown 并报告需要外部恢复/用户处理。

`published` 回执至少绑定：目标会话和规范化目标、文档实例与原 committed 捕获、正式发布后的存储版本、实际完整性检查、存储端口所声称的可见/同步等级。它必须来自可信的存储发布端口，并可被 Document 的保存确认入口核对归属；单个调用方提供的 `success=true`、准备计划或导出回执不具备此资格。Document 不需要导入 Persistence 类型；可通过 DocumentModel 中窄的发布证据契约及宿主适配完成核对，具体类型构造方式待接口原型验证。

“已对新打开者可见”与“已达到要求的持久确认”分别报告。宿主为一次保存选择最低确认政策；低于该政策的回执不能清除未保存状态。真实平台无法证明断电后的同步等级时，应报告已验证的较低等级，而不是沿用内存假存储的测试结论。保存回执即使已确认 D0，也不能在当前 Document 已到 D1 时清除 D1 的未保存状态。

## 21. 恢复、未知内容与跨领域接收

`readRestoreCandidate` 固定一个目标版本，先验证外壳、全部必需资源和本次 codec 覆盖，再生成离线候选。若 manifest 对应 D1 而某资源仍来自 D0，整次恢复失败或报告目标损坏，不把两者混合安装。可合法保留的失联对象引用与缺失必需资源仍按不同诊断处理。Document 的安装验证还要核对身份、分区能力和可编辑范围；Persistence 解码成功不能承诺几何求值、公式排版、播放或模型重建成功。

新领域接入只需提供固定 codec 能力及其资源/未知节点契约：AudioCreation 的作者音色定义与选定固定制品、Modeling 的步骤或独立网格、DataAnalysis 的表格和实验配置、Notebook 的块与嵌入引用、Canvas/FormulaUI 的已提交展示配置分别由领域 codec 负责。Persistence 只检查往返闭包并保留未知内容，既不导入这些包，也不把前端显示缓存写成作者数据。没有对应 codec 时，可证明完整封存的内容保持不透明；无法证明完整性的内容不能报告无损保存或完整恢复。

## 22. 第57轮发布协议行为规格（全部 NOT_RUN）

以下 V34–V49 在固定假 codec、可手控准备顺序和可注入提交故障的存储端口上验证协议，再以真实目标验证可见性、跨进程冲突和同步等级。模拟测试通过不证明文件系统原子性。

| ID | 初始状态与控制顺序 | 必须观察到 | 禁止出现 |
|---|---|---|---|
| V34 | 活动预览 B1，同时保存已提交 B0 | 只接收 committed 捕获 B0 | 预览值混入制品或预览捕获获普通保存资格 |
| V35 | 同目标先登记 D1，后登记更旧 D0 | D0 `superseded`，无正式写入 | 按请求到达时间让 D0 覆盖 D1 |
| V36 | D0 准备慢，D1 准备快 | 发布顺序不倒退，或 D0 在提交点前明确 superseded | D1 成功后 D0 晚覆盖 |
| V37 | D0 准备失败，D1 已就绪 | D0 终结，D1 可继续 | 队列永远卡住或旧失败清除新成功 |
| V38 | D0 内容提交、撤销后形成字节相同的 D2 | D2 仍是后发生的保存请求 | 按内容哈希把 D2 误判成 D0 |
| V39 | 两个路径别名指向同一真实目标 | 归同队列或明确 targetIdentityUnknown | 两队列无协调并发覆盖 |
| V40 | 同文档 Save As 到另一目标 | 新目标独立前置版本与回执 | 把原目标成功标到新目标 |
| V41 | 外部进程改写预期目标版本 | conflict，原外部版本不被静默覆盖 | 假成功回执进入 Document |
| V42 | 暂存完成、正式提交尚未发生 | 仅 prepared/publishing 状态 | 编码完成被确认为已保存 |
| V43 | 跨提交点时连接/进程中断，结果不明 | 同目标暂停后项，进入核验 | 盲目重试旧请求或直接推进 D1 |
| V44 | 核验发现完整新版本且资源匹配原请求 | 可转为相应等级的 published | 只凭文件名存在就确认成功 |
| V45 | 核验发现原版本仍在；另一次无法判定 | 前者安全失败并推进；后者维持 unknown | 把两种情况都当成功或都覆盖重写 |
| V46 | 发布端仅保证可见，保存政策要求更高同步等级 | 回执表明等级不足，Document 不清除未保存 | 声称断电持久已验证 |
| V47 | D0 保存成功时 Document 已提交 D1 | 回执只确认 D0，当前仍未保存 | D1 被错误标已保存 |
| V48 | 旧 manifest 与新资源被混读 | 恢复拒绝混合版本 | 安装看似完整但来源不一致的候选 |
| V49 | 无 AudioCreation/Modeling codec 的文件含其分区 | 可完整封存才不透明保留；否则拒绝无损承诺 | 缺 codec 时丢分区或启动领域算法补造 |

这组规格只检验 Persistence 与 Document 保存确认边界、目标发布顺序及恢复输入完整性。下一步需要用 Document 第56轮最小端口原型证明捕获归属/先后关系可编译交付，并用真实存储端口核对 `publicationUnknown` 的恢复能力。容器格式、摘要和平台持久性等级仍应由实验决定。


## 18. 低层 archive 与真实 reopen 首片（2026-10-10）

本节是实现证据；决策状态以[架构决策状态表](../../03-Validation/Architecture-Decision-Status.md)为准。

`02-Packages/Persistence` 现有一个正式 `Persistence` target，只依赖 `DocumentModel`；不导入 DocumentRuntime、Notebook、Formula、MathSemantics 或 UI。DRAFT surface 为不可变 `PartitionPayload`、宿主注入的 typed `PersistenceCodec<Value>`、`SnapshotArchive.encode/decode` 及窄错误类型。它消费 `DocumentSnapshot<[PartitionPayload]>`，不建立数学 DTO、全局 codec catalog 或平台文件管理器。

当前 envelope 是实验性长度分帧版本 0，包含 document raw UUID、保存 revision、partition identifier/contentType/version 和 bytes；archive 上限 64 MiB、单 payload 32 MiB、partition 数 1,024、identifier/type UTF-8 长度 512。截断、尾随内容、重复 partition ID、超限与未知 envelope version 明确拒绝；未知 partition/type/version 可作为原 payload 保留，typed codec 必须严格匹配 descriptor 才能解码。这不等于已证明未知资源、引用、已知分区未知字段或完整 D04 兼容。

### 18.1 D04 compatibility admission behavior slice (2026-10-10)

正式 `Persistence` target 增加了窄的 operation-local admission contract：partition 结果分别表示 `typedKnown`、`opaquePreserved`、`unsupportedRequired` 或 `incompatible`；decode、preserve、edit 与 full-resave eligibility 是不同结果。Admission 绑定精确 `DocumentSnapshot<[PartitionPayload]>` 与 integration 提供的关系/资源证据；payload、descriptor、资源集合或 evidence 改变后必须重新评估。

2026-11-24 Plane 几何接线增加了兼容的多目标评估入口：跨分区 `knownAffected` 写入仅在 evidence 声明的全部 required partitions 都属于同一个 typed 写目标集合、且所有修改分区都在该集合时获准；`impactUnknown` 仍拒绝。原单目标 API 继续采用原先的单分区约束。该入口服务于 Plane Geometry 与 view bindings 的 operation-local 候选，并不扩展 Persistence 的领域语义，也未冻结公共 API。

Persistence 只按调用方给定的固定 codec capability 比对 descriptor、汇总 admission 结果、保留 opaque payload 并处理 archive；它不解释 Geometry reference、删除影响或资源语义。未知 optional partition 可 opaque 保留，但不会获得 typed/edit capability；required 且 unsupported、或已知 payload 被 domain codec 标为 incompatible，会阻止 editable install。未知字段若 Geometry codec 无法证明结构化保留，整个 Geometry partition 转为 opaque。

`GeometryPersistence` 是 Geometry Package 内独立 integration target。它实现真实 `GeometryContent<EntityID>` codec，并从 integration admission record 提供 required partition、relationship summary、resource closure 与未知字段策略。host 仅在影响证据完整独立、opaque 字节可保留且资源闭包完整时接受本纵切的 Geometry point edit 和 full-resave；`knownAffected`/`impactUnknown` 阻止可能破坏外部内容的 edit，缺资源仍允许已知 Geometry 读取但拒绝 full-resave。此 integration record 和 Geometry JSON payload 是受限 slice schema，不冻结最终 `.emathica` manifest 或公共 API。

这次验证使用真实 Document capture/acknowledgement、正式 `SnapshotArchive`/`PartitionPayload`、Geometry typed target 与 D03 validation filesystem publisher。发布成功只在对应 capture/destination/revision 的 durable receipt 后确认；filesystem publisher 仍位于 validation layer，不表示通用生产平台发布 API 已完成。

该 API 是低层编码边界，不是 §3 的 prepareSave/publish/readRestoreCandidate 完整实现：调用方负责传入 committed 快照，当前类型本身不能证明 committed provenance；没有保存成功回执、发布顺序、资源 manifest、checksum、冲突协调或 fsync 保证。文件读写位于隔离宿主，不能将临时文件 reopen 证据表述为崩溃安全发布。

真实领域 codec 暂放在[隔离 reopen slice](../../03-Validation/Document-Runtime-Reopen-Slice/README.md)，用 tagged JSON 作为 A/B/C 同载荷测量控制，不是正式 Formula codec、不替代显式 LaTeX-like 的后续候选，也不冻结语法。已知 Formula 值恢复后产生新 FormulaBasis；MathSemantics Symbol identity 由后续受控 persisted-reference/restore-context 实验完成受限恢复，Geometry owner-qualified reference 也有独立进程首片证据。这两类 codec 均留在验证/领域集成层，不是 Persistence 内置语义，也不构成最终 schema。Plane Formula editing projection 不进入当前 archive。

[验证报告](../../03-Validation/Document-Runtime-Persistence-Reopen-Slice.md)记录独立进程磁盘 reopen、snapshot coexistence、Release 延迟/内存、unknown 压力与剩余 D01/Geometry/跨平台门槛。生产通用分区 API、无可信域 codec 的恶意输入安全及最终 wire schema 均未冻结。

2026-10-10 的 [Geometry identity/persistence consumer 首片](../../03-Validation/Geometry-Identity-Persistence-Consumer-First-Slice.md)使用 host 注入的 Geometry codec，将 Document-owned EntityID 与 owner-qualified object reference 编为 opaque `PartitionPayload`，并经独立进程实际 reopen。该验证不改变 Persistence 的无领域语义边界，不迁移 Geometry codec 进入 Persistence，也不冻结 payload schema。Geometry 引用一致性、删除保留失联引用与 copy rewrite 均由 Geometry/integration owner 负责。

## 23. `.emathica` 大分区流式版本 v2（目标二新序列第 1 轮阶段 B，2026-10-27）

### 决定与范围

用户选择 v2 自包含单文件方案。该方案服务于 Data 的可恢复训练 checkpoint，同时改善 archive 全体大分区的文件级读写；不建立 sidecar，不改变 `DocumentSnapshot` 的作者语义，不将 Persistence 变成模型或数据 codec。`SnapshotArchive` 的实验性 EMD3 版本 0 与其现有限额保持原样，v2 只属于 `.emathica` `EmathicaDocumentArchive`。

### 版本与记录布局

- Magic 继续为 `EMATHICA`。v1 二进制布局及其 32 MiB/64 MiB 输入限制保持只读兼容；旧 JSON checkpoint 由 DataAnalysis/App 固定 codec 继续解释。
- v2 包含明确版本、DocumentID、revision 和有界 partition 数。每个 partition 记录 UTF-8 identifier/contentType、schema version、UInt64 payload 长度、原始 payload bytes 与 CRC-32。整数使用明确 little-endian 编码；字符串长度及 UTF-8 合法性在分配前验证。CRC-32 用于发现意外损坏，不宣称抗篡改或来源认证。
- 正常小 archive 可继续按 v1 写出；任意 v1 单分区/总长规则无法容纳的 snapshot 写为 v2。v2 不继承这两个产品限额；仍拒绝整数/地址计算溢出、超过平台可表示长度、超出结构性分区数限制、重复身份、截断、额外尾随字节和校验失败。物理存储、操作系统与可用内存仍决定实际可处理规模。

### 流式边界和所有权

- Persistence 新增 FileHandle/URL 读写入口：v2 writer 直接输出 header、partition metadata、分块 payload 和 checksum，不先建立整档 `Data`；reader 先检查固定长度元数据，再按有界块读取并校验，保留一个逻辑分区供现有 `PartitionPayload`/领域 codec 解码。现有 `encode(Data)`/`decode(Data)` 保留为 v1 小档兼容入口；大档必须走文件流式接口。
- Persistence 负责版本、长度、分区唯一性和 checksum；不负责 committed capture provenance、文件权限、目标冲突或用户 UI。DataDocumentStore 继续持有安全作用域、保存身份和检查点状态；publisher 在同目录临时路径调用流式写入，完成后同步文件、原子 rename/replace、同步父目录，之后才确认保存。
- v1 reader 继续按既有限额拒绝超限文件。v2 writer/reader 的大文件不通过 `maximumArchiveBytes` 或 `maximumPayloadBytes` 限流；领域 codec 仍必须校验其自身结构及 checked shape/length，且不能将无界输入当作安全保证。

### 选定分区的增量读取（2026-10-27）

`EmathicaDocumentArchive.decodeStreaming(from:streamingPartitionIdentifier:onPartitionChunk:)` 在校验完整 archive framing 与选定分区 CRC 的同时，将目标 partition 以最多 64 KiB 的块交给调用方。返回的 `StreamedArchiveDocumentSnapshot` 保留其他普通分区并单独暴露目标分区描述，不收集该目标分区的完整 `[UInt8]`。调用方须在完成时确认消费长度和领域数据有效性；archive 层仍只负责格式和完整性。

DataDocumentStore 仅将 checkpoint v3 指定为流式分区，由 DataAnalysis 增量 decoder 接收；v1/v2 JSON checkpoint 继续使用兼容缓冲解码。DataTable 及其他普通分区仍整体保留/解码，因此本设计只消除 v3 checkpoint 的额外整分区副本，不承诺整个文档的端到端有界内存。

### 多分区增量读取（2026-10-28，DataTable v2）

Data 大表文档恢复需要同时增量处理 `data.table` 二进制 v2 与神经网络 checkpoint v3。Persistence 在现有单分区 API 之外增加 `decodeStreaming(from:streamingPartitionIdentifiers:onPartitionChunk:)` overload：调用方一次提供多个目标 partition identifier；每个匹配分区的 metadata/chunk 均通过同一回调交付，返回 snapshot 以集合列出 streamed descriptors。未选择的分区仍按现有兼容行为保留为 `PartitionPayload`。原有单分区签名和 `streamedPartition` 读取方式保持可用；写入侧已有 `[StreamedPartitionPayload]` 多分区 producer，不另造写 API。

实现接线于 `EmathicaDocumentArchive.decodeStreaming`；单分区入口委托给多分区实现，空选择返回明确错误，双分区结果仍可通过旧 `streamedPartition` 兼容属性读取为 `nil`。2026-10-28 Persistence 测试覆盖两个目标分区、未命中选择、空选择拒绝、保留未选 payload 及单分区兼容，package 15 项测试通过。Data 宿主现同时选择 `data.table` 与训练 checkpoint；表格 v2 decoder 与 checkpoint decoder 分别接收块，archive CRC/framing 成功后才完成候选解码和 Store 安装。完整接线和实测限制见 [Data 阶段报告](../../03-Validation/Data-First-Slice-Report.md#目标三第-2-轮阶段-cdatatabledocument-v2-流式实现与基准对照2026-10-28)。

Reader 按 archive 实际顺序逐个分区回调，并分别校验所选分区 CRC；所有 payload 完成、CRC 和全档 framing/尾随字节验证成功后才返回。调用方可在回调期间构造私有的候选 codec 状态，但不能提前发布或安装领域对象。未出现的选定 identifier 不视为 archive 层格式错误；调用方负责判定必需分区缺失。对已流式交付但 archive checksum 最终失败的候选，调用方必须丢弃，不可重试安装。

该 API 仍把 Data 格式当作 opaque bytes：DataTable v2 的版本/schema/CellTag 由 App/Integration codec 拥有，checkpoint schema 由 DataAnalysis codec 拥有；Persistence 只负责 descriptor、长度边界、chunk 交付、CRC 和 envelope framing。Data table JSON v1 分区不选择流式解码，继续完整保留并由宿主兼容 decoder 读取。此增量 API 不改变现有小档/大档 envelope 选择规则。

### DataTable 原生 payload version 2（2026-10-28，用户已选择）

新 Data 文档保存以 `data.table` / `org.emathica.data.table+binary` / payload version 2 编码：固定 magic、little-endian 固定宽度整数与 Binary64 位模式、UTF-8 长度前缀字符串，以及显式 ColumnKind/cell/CellIssue tag。按源行列次序保留稳定身份、值、缺失与无效状态。App/Integration 负责预扫计算长度并将二进制 codec 输出为有界 chunks；解码器只构造隔离候选，遇到未知 tag、非法 UTF-8、溢出、shape/尾随不一致或 DataTable 校验失败即拒绝。旧 `data.table` JSON payload version 1 持续可读，新保存使用 v2。详细领域 schema 与迁移证据归 Data 产品设计，Persistence 不复制该 schema。

### 失败、升级与兼容

写入中的 checksum、分区编码、临时文件空间、flush/sync 或 replace 失败时，不能将未完成临时文件当成 checkpoint，也不能先破坏目标旧版本。替换提交结果不确定时向宿主报告 publicationUnknown；重试前读取并校验目标。成功的新归档在单一原子替换点生效。恢复遇到 v2 的 checksum/结构错误时拒绝整份候选，不丢弃 checkpoint 或降级读取成空数据。

旧版本客户端继续读取 v1；遇到 v2 应以 unsupported version 失败，不尝试误读。新客户端读取 v1 与 v2。正常 v1 文件仍可保存为 v1；checkpoint 新编码或其他需升级内容只在完整新 v2 文件发布成功后迁移，旧文件保留至替换点。

### 验收与状态

需验证精确 v1 fixture 读取与小档继续 v1 envelope 写出；分区长度大于 32 MiB、整档大于 64 MiB 的 v2 archive 写入、流式文件重开及内容校验；同一 v2 的内存 decode 仅作为小型测试辅助，不替代流式路径证据。覆盖超大/溢出元数据、截断、尾随字节、CRC 失败、重复 partition、I/O 失败与 temp/rename 中断，并验证目标始终为旧完整版本或新完整版本。多分区 overload 覆盖两个 selected partition、未知/缺少 selected identifier、CRC 失败和 callback 错误；旧单分区 overload 保持既有行为。App 文档恢复须验证新 `data.table` v2 与 checkpoint 同档流式恢复，不改变 CPU Float64/GPU Float32 身份。

### Data checkpoint 分区版本映射（阶段 C 实现状态）

Persistence 只负责将 DataAnalysis 已编码的分区作为不透明 payload 以流式方式存取；checkpoint 自身语义与 codec 属于 DataAnalysis，不能在 Persistence 中复制模型/精度逻辑。当前 Store 的读取映射为：checkpoint partition v1 `+json`（CPU 完整 JSON snapshot）、v2 `+json`（当前表格绑定元数据与 SHA-256）及 v3 `+binary`（`EMNNCPV3` header 加 Float64/Float32 原始位数组）。新保存使用 v3；外层 `.emathica` v2 的每分区 CRC 覆盖 checkpoint payload。格式与字段校验详见 [DataAnalysis 设计 §21](../DataAnalysis/Design.md#21-神经网络-cpugpu-精度与恢复契约目标二第-6-轮阶段-b-2026-10-26)。

**实现状态：** Persistence 的 v2 文件 I/O 分块、CRC、跨旧 32 MiB 分区/64 MiB 总档阈值 archive 测试与多类 framing/corruption 拒绝已验证；宿主接入同目录临时文件与原子替换。DataAnalysis/App 已实现并测试 checkpoint v3 CPU/GPU codec、CPU Store 保存恢复及旧 v1/v2 checkpoint 解码路径。但该流式边界只覆盖 archive 对 `[PartitionPayload]` 的文件传输：调用者仍需先在内存构造所有分区；当前 checkpoint v3 还会先构造完整 `Data`，再复制为 `PartitionPayload.bytes: [UInt8]`。因此超大分区可通过格式/文件层，但 checkpoint 编码期间仍有与模型参数规模成比例的额外整分区副本，尚未达成有界持久化工作集。需要新增可声明精确长度、按块产出 checkpoint payload 的边界，并保留现有 `PartitionPayload`/v1/v2 入口兼容。大检查点跨阈值端到端冷启动恢复、峰值内存/耗时、磁盘耗尽和写入中断 old-or-new 故障注入、真实 App 跨进程续训仍未验证；不应外推超出证据的保证。

**阶段 C 实现补记（2026-10-27）：** 新增 `StreamedPartitionPayload` 与 `PartitionPayloadChunkSink`，通过 `EmathicaDocumentArchive.write(DocumentSnapshot<[StreamedPartitionPayload]>,to:)` 提供附加的向后兼容写入入口；旧 `[PartitionPayload]` API 保持不变。source 预声明 UInt64 payload 长度，并同步输出不超过 64 KiB 的 Data 块。writer 根据完整长度/元数据仍选择 v1 或 v2；v2 在消费块时计算 CRC。块超过上限、写入字节超出/不足声明长度或 source 抛错都会失败，宿主现有同目录临时文件发布负责不替换已保存文档。

DataDocumentStore 将 checkpoint v3 的 header/数值顺序通过 DataAnalysis codec 分块交给该 source，不再创建完整数值 payload `Data` 再复制成 `[UInt8]`。旧的内存 codec API 保留供兼容消费者与测试使用。**剩余边界：** v2 `decode(from:)` 仍将整个分区保留为 `[UInt8]`；checkpoint 的 JSON header 含 RowID/标签/训练顺序并一次编码为 Data；DataTable 与其他普通 JSON 分区也仍整体编码。因此该切片只削除了保存 checkpoint 数值 payload 的额外整分区副本，不宣称端到端有界内存或大文档容量闭环。

### 2026-10-26 Space transfer adapter evidence

Persistence continues to own `PartitionPayload`, the experimental archive envelope and durability mechanics. `SnapshotArchive` now offers explicit conversion overloads for `DocumentPartitionPayload`; `PersistenceFileSystem.DurableFilePublisher` accepts capture metadata plus neutral snapshots, maps them into the existing archive representation, and retains the existing destination/version/conflict checks, atomic replace and file/directory sync. The original `DocumentSaveCapture` publishing overload remains. This is a consumer integration, not a final archive schema or formal cross-platform publication adapter.
