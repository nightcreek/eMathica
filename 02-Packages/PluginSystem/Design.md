# PluginSystem 设计

状态 **DRAFT**。本文定义插件调用和宿主接入的候选契约。现有原型及已取得的证据见 [Status](Status.md) 和 [Development](Development.md)。

## 1. 目标与设计选择

PluginSystem 支撑面向任意 eMathica Package 的扩展。插件把一个或多个 Package 的公开操作组成新的用例。插件决定调用顺序、如何把上一步输出转成下一步请求，以及如何生成原先各 Package 未单独提供的结果。诊断、批量分析、成果生成和辅助编辑都属于这种组合。

设计采用 **宿主显式组合、插件主动调用、领域接口保持类型化**。任意 Package 都可以是能力提供者。接入时，宿主接通已存在的公开操作，或由相应 Package 为真实用例补齐窄公开接口。领域包定义输入、输出、正确性约束和结果接纳。插件自己拥有新增工作流及派生结果。这保留了 eMathica 的模块边界和现有 D02、D06、D07 约束。见 [能力注入与 Feature 边界](../../01-Architecture/Capability-Injection-and-Feature-Boundaries.md)、[架构决策状态](../../03-Validation/Architecture-Decision-Status.md)。

## 2. Package 职责与依赖

| 所有者 | 职责与公开边界 |
|---|---|
| PluginSystem | 定义插件与能力的进程内描述、类型化调用及回执、契约版本匹配、会话生命周期和通用失败状态。提供供宿主构造调用环境的机制。核心无 eMathica 领域依赖 |
| PluginSystemWire | 定义独立于传输和领域的版本化 Codable 消息、插件/操作声明、数据格式标识、关联 ID 与有界 JSON 编解码。载荷保持不透明 `Data`，调用方通过领域适配器编解码；不导入 XPC 或领域 Package |
| PluginSystemTransport | 将 `PluginSystemWire` 的 capability 请求解码为提供者定义的 Codable 类型，并经 `PluginCapability` 调用宿主已授权能力；为进程外插件提供构造类型化 wire 调用的客户端入口。负责能力版本绑定、会话撤销、取消和迟到结果拒收，不定义平台监听器或领域载荷，也不自行授予权限 |
| PluginSystemWorkflow | 表达并解释受限工作流：按顺序调用 manifest 已声明的版本化能力，以 JSON Pointer 引用先前结果；执行有步数、载荷和总输出上限，不执行脚本、表达式求值、任意循环或文件/网络操作 |
| PluginSystemPackage | 读取旧版目录包与新版单文件 `.emugin`（兼容早期单文件 `.emplugin`）的静态 metadata/manifest/workflow，校验格式、依赖声明、步骤图和资源上限；不执行载荷、不决定信任或安装位置 |
| PluginSystemGitHub | 仅访问固定 GitHub 公共 REST API，验证单文件插件对应 Release/asset，并把 API digest 与用户所选文件原始字节比较；返回仓库、账号、Release、asset 与摘要事实，不授予信任或 capability |
| PluginSystemPackageTrust | 管理 workflow package 的平台无关候选、信任身份比较、用户决定记录和本地持久化。支持 GitHub 来源事实、精确内容摘要及平台签名检查器提供的静态身份事实；不依赖 `Security`、不自行信任、不授予 capability |
| PluginSystemPackageStore | 平台无关地安装、枚举和替换已确认的 workflow package；通过 staging/backup 恢复中断事务。宿主必须注入安全作用域文件访问和签名检查器；iPad 显式使用无代码签名事实的摘要信任检查器。安装 GitHub 来源包时会重新核对 Release/asset 与当前文件字节；宿主可把同一 `PluginGitHubReleaseVerifier` 注入预览协调器和安装库，默认配置仍使用 GitHub 公共 API 校验器。 |
| PluginSystemPackageRuntime | 执行前重新解析已安装包、核对当前信任和本次内容摘要；只绑定宿主明确批准的操作与类型化能力；统一管理按包会话关闭、取消、信任变更和 App 退出收尾。不决定用户是否信任或批准能力，也不包含领域 adapter。 |
| PluginSystemMacOS | 使用 `Security` 静态检查旧版目录包签名，并把结果作为 package trust 证据；管理 Provider App/扩展身份信任与 ExtensionKit/XPC。workflow package 的信任决议/记录由 PluginSystemPackageTrust 管理 |
| 能力提供者 Package | 定义公开操作与输入输出，执行领域校验，返回其原生结果及语义依据。可提供有界查询、计算、派生结果或经过校验的变更提议 |
| eMathica App / Feature 宿主 | 组合插件与能力适配器，匹配版本和会话范围，调度与取消调用。把插件产物交给相应领域包的接纳流程，负责产品入口和用户授予的外部资源 |
| 能力适配器 | 通过提供者的公开 API 执行请求，保留条件、精度、失败分类和来源依据。放在同时认识插件契约和领域接口的宿主或集成 target；领域 DTO 与结果校验仍归提供者 Package，例如 Plane 采样诊断契约由 PlaneFeature 核心 target 提供 |
| 插件实现 | 声明所需及可选能力，主动发起请求，使用前一步返回的领域值组织下一步，产出自身的工作流结果、报告或变更提议 |

编译依赖由宿主和适配器指向 PluginSystem、PluginSystemWire、PluginSystemPackage、PluginSystemGitHub、PluginSystemPackageTrust、PluginSystemPackageStore、PluginSystemPackageRuntime、插件实现及提供者公开接口。PluginSystemGitHub 只依赖静态包模型；PluginSystemPackageTrust 依赖静态包模型与来源事实模型，不依赖平台签名 API；PluginSystemPackageStore 依赖这些平台无关模型，并由宿主注入可用的文件访问和签名检查实现；PluginSystemPackageRuntime 在这些契约上复核当前已安装字节与信任状态，只运行宿主传入的逐次授权能力，并提供共享会话收束边界。PluginSystemMacOS 的签名检查器把经验证的身份事实交给通用 trust 候选；ExtensionKit Provider trust 仍归 macOS target。iPad host 复用单文件 `.emugin` 解析、GitHub 查询、信任持久化、安装事务与跨平台 workflow runtime，不调用 macOS 目录签名或 Provider trust。当前新增的 `eMathicaPadPluginHost` 是插件导入原型，不是完整 eMathica iPad App；它已接入运行时会话门闩，并提供通用 workflow 执行界面。iPad Feature 通过宿主注入精确匹配的类型化 capability binding 与宿主编写的授权说明；界面每次运行前单独确认摘要和能力，授权不沿用到后续运行。当前 Release 原型的两个示范操作、结构化 wire DTO、预算与兼容边界见“iPad 宿主示范 Package 能力合约”。它们不扩展 PluginSystem 核心，也不提供 Plane workspace 或 Plane 采样诊断能力；其他未接入的必需能力仍使工作流不可运行。Debug UI 测试另可通过显式启动参数注入只返回固定文本的空操作 adapter。此导入原型不是完整 iPad eMathica App；真实 Feature 应由能力提供者拥有其正式契约，并在宿主组合时注入公开 Package 接口。插件同样可依赖领域值的公开类型。提供者继续沿原有方向依赖其上游 Package。共享 PluginSystem 不引入中央领域枚举、通用 `Any` 载荷或算法注册表，也无需为每个新 Package 改一遍源码。

### `.emugin` 单文件包与 `.emplugin` 目录包

`.emugin` 是 eMathica 注册的新版单文件 JSON 插件类型；旧版 `.emplugin` 目录包继续可读，早期以 `.emplugin` 保存的单文件也保留静态导入兼容。新发行版只生成 `.emugin`，从文件后缀和 Launch Services 类型层面区分 JSON 文件与目录包，避免两个内容类型争用 `.emplugin`。两种扩展都不是独立的 `.app`。单文件的 Finder、macOS/iPadOS 文件导入和 GitHub Release asset 都引用同一组原始字节；JSON 只含 manifest 和受限 workflow，不是压缩归档、脚本或可执行载荷。双击时 eMathica 只读取并展示名称、说明、版本、能力契约、来源核验事实和信任状态。查看、导入、信任、授予 Package capability、执行工作流是分开的状态；预览阶段不得执行 workflow。旧版 v1 布局为：

```text
SamplingDiagnostics.emplugin/
└── Contents/
    ├── Info.plist
    └── Resources/
        ├── manifest.json
        └── workflow.json
```

manifest 使用版本化格式，包含稳定 plugin ID、发布版本、显示信息、协议版本及必需/可选的 `PluginWireOperationDescriptor`。Info.plist 的 bundle identifier 与 manifest plugin ID 必须相符。workflow 由有限有序步骤构成；每步引用一个清单声明的能力，并可用 JSON Pointer 从此前步骤的 JSON 输出构造请求。只允许向前引用，所以工作流必然有限且无环。host 同时施加最大步骤数、单次 frame 大小和本次运行总输出上限。首版不支持脚本、原生代码、递归、自定义表达式、网络/文件访问或动态权限请求。

插件 JSON 还施加结构深度上限：manifest、workflow 和单文件包 envelope 等完整包文档最多嵌套 128 层；能力请求/响应值最多嵌套 64 层。包导入在 `JSONDecoder` 解码前扫描原始字节，workflow 在解码能力回执前扫描响应字节，并在请求组合及最终结果返回前检查已解码值。扫描只负责提前拒绝过深结构，不代替 `JSONDecoder` 的语法校验。超过上限按无效包或资源限制失败处理，不允许继续递归转换。

PluginSystemPackage 在导入前只解析固定资源路径，拒绝符号链接、非普通资源、未知格式版本、重复 ID、向前/不存在的结果引用、未声明或契约不一致的能力，以及超出边界的输入。PluginSystemWorkflow 通过 `PluginWireCapabilityHost` 激活本次会话，并逐步调用 host 显式绑定的类型化能力；插件可信任状态不会代替 capability 授权。每条成功步骤回执保留与步骤 ID、操作 ID 对应的已解码响应；失败时停止后续步骤并保留此前成功输出作为带来源的部分证据，失败步骤不发布解码响应，且整个工作流的 `result` 仍为空。取消结束本次 session 并拒绝迟到回执。领域适配器仍负责把 JSON DTO 解码为 Package 自己的类型并调用其公开 API。

v2 `.emugin` 单文件包的外层格式标识为 `org.emathica.plugin-package`，外层格式版本为 2，内含 bundle identifier、版本、v1 manifest 和受限 workflow。单文件总大小受固定上限约束，解析仍只解码声明数据并校验工作流，不执行插件代码。manifest 可选声明 GitHub Release 定位信息（仓库 owner/name、tag、asset name）；这些字段来自包自身，属于不可信查找提示，不可单独作为身份或信任依据。历史 v2 `.emplugin` 单文件继续由静态检查器和导入入口读取；新的文件类型注册只把 `.emplugin` 关联到旧目录包，把单文件 UTI 关联到 `.emugin`。旧 v1 目录包没有 GitHub 附件绑定，保持原来的静态签名/本地内容摘要信任路线。

v1 目录包只允许根目录包含 `Contents`，`Contents` 只允许 `Info.plist`、`Resources` 和可选的代码签名目录 `_CodeSignature`，`Resources` 只允许 `manifest.json` 与 `workflow.json`；签名目录只允许 `CodeResources`。其他文件或目录一律拒绝。v2 的本地内容摘要覆盖 `.emugin` 或兼容导入的旧单文件 `.emplugin` 的全部原始字节；GitHub Release 校验同样对用户选择的完整单文件计算 SHA-256。

插件库替换使用 staging 与 backup 目录，并在每次库访问或新安装前恢复中断事务：目标缺失时恢复有效备份；新目标已经校验有效时清理旧备份；未完成的 staging 不作为已安装插件。无法校验且没有可用目标的备份必须保留并报告，不能静默丢弃。

首版信任由用户决定；manifest 中的 publisher 文本与 GitHub 定位信息都只是自述。对于用户直接导入的 v2 `.emugin`（以及兼容的旧版 v2 单文件），eMathica 用固定的 GitHub 公共 REST API 查询仓库、Release 和附件，并要求 API 返回的 `sha256:` digest 与用户选择文件的原始字节摘要完全相同。核验成功后记录仓库数值 ID、仓库所有者账号 ID、Release 数值 ID/tag、Release 作者账号 ID、asset 数值 ID/name、asset uploader 账号 ID/login、摘要与核验时间。信任延续以数值仓库 ID、owner 账号 ID 和 asset uploader 账号 ID 的组合为来源身份；来源身份变化时再次询问，发布版本和 Release 更新信息随记录更新。来源核验失败（包括 Release/asset 不存在、网络不可用或 API 未提供摘要）时不得标记为已验证来源；静态包信息仍可查看，用户可以明确选择“仅信任当前文件”并按其完整原始字节 SHA-256 保存本地信任。该信任只绑定当前文件内容，任何字节变化都必须再次询问，不代表 GitHub 身份、发布者身份或安全结论；eMathica 必须清楚显示未验证来源及可得的具体失败事实。

GitHub Release 核验提供来源可追溯性和文件字节绑定，不是独立的密码学签名、不判断仓库或工作流安全，也不证明 GitHub 账号背后的自然人身份。它不检查仓库 commit/tag 的 `Verified` 签名状态；GitHub 的 commit/tag 密码学核验另需 GPG、SSH 或 S/MIME 签名密钥，参见 [About commit signature verification](https://docs.github.com/en/authentication/managing-commit-signature-verification/about-commit-signature-verification)。用户信任不等于安全背书；信任记录不能自动授予 capability。传统已签名 v1 目录包仍可按 Team ID、signing identifier 与 bundle ID 延续版本信任；无稳定发布者身份时，信任绑定其固定受校验文件的 SHA-256 摘要，无效签名拒绝信任。撤销信任移除对应本地记录；实际执行时还必须重新检查包并分别取得本次会话所需的 capability 授权。信任存储不可读时仍允许静态预览，但禁止信任变更与工作流执行。直接导入与受限 workflow 是跨平台的核心路径；ExtensionKit 外部进程只作为单独的 macOS 26+ 可选后端，不是 `.emplugin` 导入或运行所必需的安装机制。

首版 GitHub 核验只支持公开仓库的 Release，不要求保存 GitHub 登录凭据；私有仓库需要单独设计认证与凭据权限，因此不在当前实现范围。GitHub 接口依据：[Release asset API](https://docs.github.com/en/rest/releases/assets) 提供附件 digest、上传者与 asset ID；[Release API](https://docs.github.com/en/rest/releases/releases) 提供 Release 作者及关联仓库信息。iPad host 必须保留 `.emugin` 直接导入、静态预览、用户信任与安装路径，并复用平台无关的包信任模型。原型 target 已接入系统文件选择器和共享导入协调器；用户选中文件后，宿主在安全作用域有效期间核对普通文件类型和包大小上限，再将其协调复制到 App 私有暂存区，预览、摘要信任和安装都基于该字节快照。Release 模拟器构建、首次启动及 iPad A16 Debug UI tests（2/2）已验证；样例从“我的iPad → eMathicaPadPluginHost”经 Files 选择器进入静态预览，未知包静态预览后自动显示信任确认，验收选择“暂不信任”后安装保持禁用，未写信任或安装。该结果只覆盖原型自己的共享 Documents 文件，不覆盖其他 App/iCloud security-scoped URL 或真机。实际插件 workflow 执行仍需 iPad Package capability 适配器，App Store 分发规则也待专项核对。

**iPad App Store 分发门槛（待审核，不代表已获准）**：`.emugin` 当前只包含版本化 JSON manifest 和有限的顺序 capability 调用；包解析器拒绝额外文件，workflow executor 不加载 Swift、JavaScript、WASM、动态库或任意脚本。这降低了下载可执行代码的风险，但该文件仍是 App 安装后提供的 plugin software，不能仅因其是声明式数据就排除插件规则。按 2026-11-22 可查的 Apple《App Review Guidelines》，4.7 标题和正文明确涵盖非内置 plugins；应把它作为 iPad App Store 路线的默认审查范围，直到 Apple 对 eMathica 的离线、用户自带工作流给出更具体结论。2.5.2 对下载、安装或执行会新增/改变 App 功能的代码另有约束；4.7.1 涉及隐私、内容过滤/举报/屏蔽与数字服务交易规则，4.7.2 限制未经 Apple 事先许可向插件扩展或暴露原生平台 API/技术，4.7.3 要求每次向某项软件共享数据或隐私权限时取得明确同意，4.7.4 要求提供含 universal links 的软件索引，4.7.5 要求识别超出宿主年龄评级的软件并实施年龄限制。eMathica 的 typed Package capability 会把宿主 Feature API 暴露给 workflow；每次运行前的用户授权与 4.7.3 逐次同意要求方向相符，但是否满足具体场景仍需 Apple 解释，且不能替代 4.7.2 所述的 Apple 事先许可。上述“4.7 应作为默认审查范围”是基于条文明确列出 plugins 所作的产品规划推断，不是 Apple 对 eMathica 个案的裁定。GitHub 来源追溯与用户按 SHA-256 手动信任只决定本地来源记录/执行同意，不构成 App Review 许可。继续保留直接导入能力的跨平台架构；当前 iPad target 仍是原型，不得宣称已具备 App Store 发布资格。提交前需针对实际分发渠道、插件目录与链接、隐私/内容治理、年龄边界及原生能力暴露取得可接受的审核路径；在产品范围和 Apple 解释明确前，不臆造内容市场或合规 UI。来源：[App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)，[Apple 2026-10-16 修订说明](https://developer.apple.com/news/?id=92th7e5i)。

## 3. 双向调用与结果接纳

宿主启动插件和插件调用能力是两个独立边界：

```text
用户动作 → 宿主 → 启动插件用例
                      │
                  能力请求 A → 宿主适配器 → Package A 的公开接口
                  能力请求 B → 宿主适配器 → Package B 的公开接口
                      │
                  组合结果 → 宿主 → 领域接纳或产品展示
```

1. **声明与绑定**。插件描述包含稳定插件 ID、发布版本、提供的入口及所需能力。每项能力有具名操作、契约版本、请求和响应类型，以及所需作用域。发布版本与能力契约版本分开。宿主以显式适配器构造一次会话的能力集合。必需能力缺失或不兼容时返回原因。可选能力缺失时，由插件明确报告受限功能。扩展接入所需的领域类型归能力提供者。
2. **发起请求**。宿主把已授权能力作为类型化端口交给插件。插件自己决定调用哪项能力以及调用次序。每次请求携带会话、调用标识及操作要求的源依据。进程外插件通过 `PluginSystemTransport` 的 wire 客户端把类型化调用编码为版本化消息；宿主检查会话、能力范围及请求有效性，再经对应公开接口执行。异步回执须返回到发起请求的传输回复上下文，并继续保留 wire 调用关联；单独发送一条同内容消息不能代替原请求的回复。一个端口可映射到同步或异步公开接口，领域包保留自己的调度约定。
3. **组合输出**。插件从回执中读取结构化值和状态，将符合下一接口要求的结果传给下一个能力。条件、精度、过期、部分结果和不支持状态在传递中保留。多步执行发生失败时，插件可返回带来源的部分产物，不把未执行步骤记为成功。需要编辑领域对象时，插件提交类型化提议，领域包验证当前依据并走原有事务。插件系统本身不提供跨 Package 原子提交。
4. **生命周期**。启用时固定端点及其能力版本。禁用、结束工作区或更换版本时撤销该会话的调用资格，协作取消在途任务，并拒收迟到回执。App 在创建 workflow session 前先登记启动预留；按包结束会话或 App 退出时停止接收该范围的新预留，关闭已有 session，并等待预留启动完成或自行关闭被拒绝的迟到 session 后再返回。信任变更或包替换须在同一个按包门闩内完成会话关闭和后续存储变更，期间不允许旧身份重新启动；App 退出还要等待已开始的这些变更收尾。同进程执行中的取消无法强制终止端点；调度限流和产品侧授权由集成宿主负责。

## 4. 用例一：Plane 采样检查

本例验证插件主动请求领域能力与运行观测。Plane 的诊断用例负责查看当前作者状态、调度带观测的采样及核对报告依据。Sampling 提供计算和观测事实，NumericalComputation 继续经 Plane 的既有求值适配器执行。Canvas 消费 Plane 投影后的标记。App 对检查端口和日志能力授予当前会话范围。

1. **启动**。用户在已启用插件的 Plane 工作区发起一次检查。插件调用宿主授予的 Plane 检查端口，为当前选中曲线请求作者状态和一次带观测的采样。若输入未提交或提交被拒，Plane 返回作者状态和失败阶段，记录为未发起采样。若图上仍显示上一个结果，报告单独记录其来源。
2. **采集**。正常的 Plane 调度用现有请求和 evaluator 调用 Sampling。采样开始、逐点评价、区间细分或连接省略、策略终止均由 Sampling 报告事实，记录策略及版本、参数或区间、成功值或失败分类。求值范围、取消、异常和部分结果沿既有契约返回。第一版先支持当前选中的二维显式曲线。
3. **回执**。Plane 先按现有规则接纳采样候选，再经检查端口将这次运行的诊断快照返回插件。快照包含曲线及函数定义依据、generation、采样请求与求值依据、视口依据、运行 ID、最终状态、实际显示来源及观测序列。未启动采样时相应字段缺省，有界记录溢出时标明截断和遗漏数量。日志和报告都以同一运行 ID 关联。观测直接来自这次绘图求值，诊断插件无需重跑采样。
4. **展示与日志**。插件整合作者状态、采样事件和显示依据，向 App 返回引用本次运行及事件身份的报告。仅当前会话、曲线和依据仍匹配时，Plane 才将报告标记叠加到当前视图。对 `y=f(x)` 的无值点可在横轴标出对应参数，对区间问题可显示参数区间。App 在明确启用的检查会话中以后台写入器保存结构化逐行 `.log`，记录请求摘要、事件、采样和显示回执。插件调用失败时，宿主仍可写入已采集的证据与失败回执。文件写入受容量和保留期限约束。发生截断或写入失败时，由宿主单独显示日志状态。用户可通过宿主的保存面板导出当前保留的日志副本；插件本身不因此获得任意文件访问权。表达式正文等可选内容默认不写，日志可用于历史排查。

采样检查插件根据运行事实生成诊断报告。观测到的采样结果及插件报告都属于派生证据，不参与 Document 存档或数学对象提交。当前 Sampling 先按 `SamplingQuality.initialSampleCount` 在整个参数域取等间距初始点，再进行自适应细分；这组点与预算内已完成的细分共同组成可保留的 partial 候选，不是失败后再启动的第二种算法。预算耗尽或局部求值失败时，Sampling 返回已完成候选并明确标记 partial/失败状态；没有可评价的点时插件不能伪造曲线。Plane 按正式规则接纳候选。插件日志须记录算法与版本、求值器依据、质量档位、等距初始点数量、参数域和预算，并逐项保存成功/失败采样、区间决策及遗漏数量；这些参数和样点不证明全区间连续。

## 5. 用例二：导数数值核查

插件取得结构化表达式、变量和核查点，通过 SymbolicComputation 的公开求导能力取得候选导数及条件。然后主动调用 NumericalComputation 的公开实数求值能力，在同一批绑定下评价候选导数和原表达式，用原表达式的有限差分与候选导数作数值对照。最终产物是附有点位、近似误差和异常原因的核查报告。条件未知、未定义点或数值失败单独记录。有限差分的对照只提供经验性数值证据。这个候选用例检验跨两个独立领域 Package 的主动调用和输出衔接，采用与采样检查相同的调用机制。

### iPad 宿主示范 Package 能力合约

当前 `eMathicaPadPluginHost` 原型提供两项可在 Release 调用的类型化操作，用于验证单文件 workflow 的多 Package 数据衔接。它们属于宿主示范能力，不把领域 API 加入 PluginSystem 核心，也不声称完整 iPad Feature 或 Plane workspace 已接入：

| operation ID（契约版本） | 请求 | 响应与语义 |
|---|---|---|
| `org.emathica.symbolic.differentiate` (`1`) | `{ expression, variable }` | `{ candidate?, conditions, status, diagnostics }`；条件及其来源仍为结构化数据，`candidate` 是 `SymbolicComputation` 的候选结果，不是等价性证明 |
| `org.emathica.numerical.evaluate-real` (`1`) | `{ expression, bindings }` | `{ result }`，result 明确标记有限 `value`、`undefined`、`unsupported`、`numericalFailure` 或 `budgetExceeded`；有限值为近似 binary64 结果 |

两个操作共用一个带 kind 标记的 `MathSemantics.Expr` wire AST：整数分子/分母的精确有理数、`pi`、命名符号、unary/binary 运算、单参数实函数、显式底与真数的对数、minimum 和 maximum。AST 不接受显示公式字符串或任意表达式脚本。宿主最多接受 512 个表达式节点、64 层和 64 个符号；求导预算为 5,000 节点访问/步骤、256 展开项和 32 次多项式次数上限，数值求值预算为 5,000 次节点访问和 64 层。超界或结构无效的请求失败并停止 workflow；求值无法完成时保留 Package 的具体状态分类。

操作 ID 和 JSON DTO 当前由原型宿主维护。后续 Feature 若采用这些操作，应由能力提供者正式拥有并维持对应请求/响应契约；不兼容语义须升级契约版本或使用新操作标识。`.emugin` workflow 只通过 JSON Pointer 连接前一步响应，不自行改写符号结果，也不将近似数值结果回填为精确表达式。

## 6. 演进与验收

先用采样检查验证宿主启停、插件主动调用和报告接纳，再用导数数值核查验证不同 Package 的能力可独立绑定并由插件组合。首版外部工作流包采用 `.emugin` 单文件格式（兼容旧版 `.emplugin` 单文件及目录包），在 App macOS 14+ 宿主内运行；ExtensionKit/XPC 保留为独立的 macOS 26+ 后端。工作流仅能按声明调用当前 session 明确绑定的类型化 Package capability。文件查看、导入、用户信任、安装、运行和 capability 授权彼此独立；预览与安装不运行 workflow，工作区或文件载荷不能自动激活插件。受限工作流包不通过 XPC 执行；包外 ExtensionKit Provider 的发现、批准和启动由 macOS 管理。Plugins 页面通过系统提供的扩展浏览器展示 enable/disable/approval UI，并在页面可见期间观察 ExtensionKit monitor 的状态变化，浏览器关闭后再刷新一次快照；只有 monitor 报告 identity 可用且 eMathica 信任匹配后，宿主才尝试建立 XPC session。

### Provider 来源与信任（用户已确认，2026-11-19）

首次 publisher trust 由用户选择 Provider App；eMathica 验签后记录发布者身份、扩展身份与 Provider 来源。宿主不得把扩展 manifest 自报的 Team ID 当作信任根。Provider 的系统发现/批准、eMathica publisher trust、工作区 session 启用与 Package capability 授权是不同状态；选中 Provider 或信任发布者不会自动启用会话或授予领域能力。ExtensionKit monitor 决定系统当前是否提供扩展；运行时 peer requirement 根据已验证身份约束进程对端。参见 Apple [ExtensionKit monitor](https://developer.apple.com/documentation/extensionfoundation/appextensionpoint/monitor)、[AppExtensionIdentity](https://developer.apple.com/documentation/extensionfoundation/appextensionidentity) 与 [XPC peer requirement](https://developer.apple.com/documentation/xpc/xpcpeerrequirement)。

信任决定由用户作出，eMathica 不生成安全评分或替用户决定信任。没有匹配记录时显示身份事实并询问用户；用户取消不写入信任。Team ID、扩展 signing identifier 与扩展 bundle ID 相同的签名版本更新延续信任；Provider 来源、extension point 或其他已记录身份字段变化时重新询问，版本号本身不是身份变化。撤销 eMathica 信任会结束对应 session 并删除本地记录，不会修改 macOS 的扩展安装或批准状态。两类本地 trust store 都先持久化候选记录，磁盘写入成功后才更新内存状态；写入失败不会在当前进程中授予新信任或撤销旧记录。信任只允许 eMathica 尝试建立插件 session；每次 session 仍须按需显式授予类型化 Package capability。

### 外部分发签名与系统发现

包外 Provider 若以 Developer ID 方式分发，应为 Provider App 与 appex 使用 Developer ID 分发签名、启用 Hardened Runtime、使用安全时间戳并完成 Apple 公证；签名不得带有值为 true 的 com.apple.security.get-task-allow。开发签名可用于受控开发验证，但不能作为 Gatekeeper 分发验收。eMathica 的发布者信任、Gatekeeper 对下载软件的评估、macOS 对 ExtensionKit 扩展的发现/批准，以及本次会话的 Package capability 授权是彼此独立的检查，任何一项通过都不能代替其余检查。诊断时分别记录证书类型、entitlements、签名验证、Gatekeeper 评估、monitor identity 和用户信任状态；不得以关闭验证代替发行配置修复。参见 Apple [macOS 软件公证要求](https://developer.apple.com/documentation/Security/notarizing-macos-software-before-distribution?language=objc) 与 [ExtensionKit 扩展发现](https://developer.apple.com/documentation/extensionfoundation/discovering-app-extensions-from-your-app)。

### 独立安装的扩展边界（DRAFT）

PluginSystem 的能力契约、插件包发现/导入方式和执行传输是三个可独立演进的边界。进程间运行必须使用有版本、有界的 wire DTO 与关联标识；不能直接把进程内泛型 Swift 值当 IPC 格式。领域适配器负责在 wire DTO 与 Package 原生类型之间转换，并只调用宿主显式授权的公开 API。首版 `.emplugin` 受限工作流在宿主进程解释执行，不依赖 ExtensionKit；包外 Provider 的发现、安装/启用与系统批准由 macOS 管理。

运行中的 XPCSession 遇到终止性传输错误、对端取消、非 Data 消息或无效 wire frame 时，宿主立即停止接受该 session 的 capability 请求，结束并撤销对应 capability session，让全部在途调用失败，清理 runtime registry，并失效扩展进程。能取得的原始 XPC 或 wire codec 错误应保留给调用方和诊断日志；本地主动关闭仍可映射为通用取消。不得在未知远端执行结果时自动重放操作；恢复必须重新通过当前信任、peer requirement、wire handshake 和显式 activation。隔离探针已验证对端主动取消、无效 wire frame，以及内嵌扩展进程被 `SIGKILL` 后的会话撤销和新进程重连；获批跨团队 Provider 的断连/崩溃行为仍需单独验收。

### 平台路线（用户已确认，2026-11-19）

App 与随 App 内置插件保持 macOS 14+；独立安装的第三方插件作为 macOS 26+ 可选能力。macOS 26+ 使用 ExtensionKit 发现和管理外部 Provider；macOS 提供的 `EXAppExtensionBrowserViewController` 负责向用户列出相关扩展并提供系统启用/批准控件；eMathica 不自行更改批准状态。内嵌 XPC Service 仅适用于包含它的主 App，不能作为第三方扩展发现机制。App Sandbox 与 Hardened Runtime 保持启用；不通过关闭 Library Validation 来加载任意第三方动态库。外部扩展依赖 macOS 26 的扩展点 scope 与系统管理能力，参见 Apple [ExtensionKit 集成指南](https://developer.apple.com/documentation/extensionfoundation/adding-support-for-app-extensions-to-your-app)、[扩展发现 API](https://developer.apple.com/documentation/extensionfoundation/discovering-app-extensions-from-your-app) 与[系统扩展浏览器](https://developer.apple.com/documentation/extensionkit/exappextensionbrowserviewcontroller)。该平台选择已确认；完整生产生命周期的现状和验收依据见 [Status](Status.md) 与 [Development](Development.md)。

ExtensionKit 的 `AppExtensionPoint.Identifier(host:name:)` 参数为编译期 `StaticString`，所以 Provider 必须在构建时绑定宿主的 bundle identifier 与扩展点名称；不能从 Provider plist 在运行时动态选择宿主。正式发行 Provider 使用固定的正式宿主标识，隔离验收宿主需使用单独编译配置和产物。若正式宿主 bundle identifier 或扩展点名称变更，需同步重建 Provider 并重新验证发现与签名身份连续性。参见 Apple [`AppExtensionPoint.Identifier`](https://developer.apple.com/documentation/extensionfoundation/appextensionpoint/identifier/init%28host%3Aname%3A%29)。

首片需取得以下证据：

- 依赖方向可从 SwiftPM、Xcode target 和公开签名核对。接入第二个用例时，PluginSystem 通用接口保持稳定。验证插件能将一个 Package 的类型化结果用于另一个 Package 的请求，并保留两步的状态与来源。
- 同一输入与预算下，对照启用和禁用时的采样请求、几何、终止状态与接纳结果。覆盖未提交公式、`x^20`、`x^x`、已观测断点、预算耗尽与记录截断。
- 验证插件缺失、版本不兼容、抛错、取消和迟到回执。切换曲线或视口、关闭工作区或禁用插件后，历史报告不能标到新的当前图形。
- 在 macOS 正式 `eMathica` Target/Scheme 的真实窗口触发检查，核对报告、位置和 `.log` 来自同一次运行。单独记录配置、平台、SHA 及启用前后的交互影响。
