# PlaneFeature Development

本文件记录 Plane 工作区的实现与验证历史。当前阶段顺序和交付门槛见 [macOS 平面计算器开发方案与实施步骤](Development-Plan.md)，长期职责与行为契约见 [Design](Design.md)。完整 Plane 尚未完成产品验收。

## 2026-11-23 · 阶段一：macOS 正式基线

- **起点**：从本地 `main@3797e27d066ef0abc219182b2ca1fe6b587fed8b` 创建隔离工作树与分支 `nightcreek/plane-macos-baseline`。正式基线使用 `eMathica` Target/Scheme、Release、macOS 27.2 arm64。完整命令、产物身份、手动窗口步骤及问题清单见[基线报告](../../03-Validation/Plane-macOS-Baseline-2026-11-23.md)。
- **已验证**：正式 App Release 构建成功并在真实窗口启动。首页进入 Plane、默认 `x²` 曲线可见、公式草稿 `x` 预览与取消恢复、添加第二条显函数、保存面板取消、返回首页再进入默认工作区均完成手动操作。
- **当前缺口**：几何菜单中的点构建与圆构建入口禁用；保存会先隐式提交活动公式草稿；打开/恢复会替换带活动草稿的工作区；返回首页的离场清理会取消草稿。这些缺口分别记录在基线报告，后续按阶段二与阶段四推进。
- **边界**：本次只验证上述窗口路径；没有验收参数/极坐标曲线、复杂采样、文件写入/重新打开、窗口缩放、触控板或几何能力。基线本身没有修改产品代码。

## 2026-11-23 · 阶段二：草稿与文件操作保护（进行中）

- **实现候选**：保存读取已提交公式快照，不调用 `commitSelectedFormulaDraft()`；打开与恢复在活动公式草稿未明确提交或取消时被阻止，并保留可操作提示。增加 PlaneFeatureApple 包测试及 macOS UI 测试。
- **包级证据**：`swift test --quiet --package-path 02-Packages/PlaneFeature --filter PlaneFormalWorkspaceTests` 通过 10 项；全量 PlaneFeature 通过 67 项 Core 与 47 项 Apple 测试。本轮再次在 `/private/tmp` 独立 SwiftPM cache/scratch 路径重跑，全量 114 项通过。
- **App 构建证据**：`eMathica` Target/Scheme Release 构建通过；可执行文件 SHA-256 `e37e9564064db42e6537365918606e1103a8337c277c43615b8b9c8b0056c434`。初次 sandbox 内构建因 Xcode 默认 SwiftPM/Clang cache 路径只读失败；使用授权的标准 Xcode 构建后成功。新增 UI XCTest 的 Debug 编译成功。
- **UI 自动化阻塞**：定向运行 `testSavingDoesNotCommitOrCloseAnActiveFormulaDraft` 与 `testOpeningFileWhileEditingRequiresExplicitDraftResolution`，XCTest runner 在连接测试方法前挂起约 368 秒，退出码 65（`The test runner hung before establishing connection`）。两个方法均未运行。结果包及窗口归属说明见[基线报告](../../03-Validation/Plane-macOS-Baseline-2026-11-23.md)。
- **UI 自动化复跑**：重新构建成功后再定向运行同两项测试。`xcodebuild` 于 2026-11-23 14:31 退出；xcresult 显示 `testsCount=0`，runner 在 `Timed out while enabling automation mode` 时未初始化，两个方法仍未运行。第二次失败指向 XCTest macOS automation 启动阶段；不把它记成断言失败，也不再重复相同配置盲跑。结果包为 `/tmp/emathica-plane-stage2-ui.xcresult`。
- **实窗边界**：CUA 当前可见的 `eMathica` 实例进入带慢求值器/帧延迟/删除函数诊断按钮的实验入口，不能作为正式 `PlaneFormalWorkspaceView` 验收。按隔离 Release `.app` 路径绑定也超时；此前 Save 面板取消后无法读取窗口状态。因此保存取消、打开保护的真实 Release 实窗效果仍未验证。未据此判断 App 卡死。
- **待推进**：保存与打开候选通过包级和构建检查，但阶段二尚未完成、源码未提交。返回首页时如何处置活动草稿需遵守 Plane close 协议；已向用户询问产品选择，决策到达前不实现该导航行为。

## 2026-11-23 · 阶段二：归档失败保护与 Release 窗口复验

- **实现**：保存归档创建或 JSON 编码失败时改为展示文件错误；添加归档版本无效时保持当前工作区身份/对象不变的测试；添加 JSON encode/decode 与 restore 纵切，检查作者内容恢复且运行时 `FormulaBasis` 重新生成。
- **包级验证**：定向 `PlaneFormalWorkspaceTests` 15 项通过；PlaneFeature 全量 Core 67 项、Apple 52 项，共 119 项通过。首次新增 roundtrip 断言比较完整 `Formula` 值失败；按 Formula 设计（basis 是不持久化的运行时 freshness identity）改为比较作者内容并断言恢复后 basis 更新，复跑通过。
- **Release 构建与身份**：`xcodebuild -quiet build -project eMathica/eMathica.xcodeproj -scheme eMathica -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath /tmp/emathica-plane-stage2-release-derived -clonedSourcePackagesDirPath /tmp/emathica-plane-stage2-source-packages` 退出码 0。产物为 macOS arm64、Bundle ID `eMathica.eMathica`，可执行文件 SHA-256 `88f6ef1ce59dd15c8693b9772f1860dd439b2b7c79c2f7ff843a733358e7fdbc`。严格代码签名链检查返回 `CSSMERR_TP_NOT_TRUSTED`（Authority unavailable）；该结果未阻止此本地构建产物在当前环境启动，但不构成证书信任验证。
- **真实窗口已观察**：CUA 以该精确 Release `.app` 路径成功启动并读取正式 `Plane` 工作区；默认 `x²` 可见。编辑为 `x` 后，真实截图同时显示 `x` 草稿直线与较淡的已提交抛物线，确认公式草稿仍打开；文件菜单和 Save 面板也可打开。
- **窗口验证未完成**：在 Save 面板点 Cancel 后，CUA 返回 `-10005 timeoutReached`；随后多次重新绑定仍超时，应用清单仍将 eMathica 报告为运行中，但无法读取取消后的工作区状态。因此本轮不能宣称“取消保存后草稿保留”已实窗通过，也未实窗验证打开/恢复。两个 UI XCTest 仍是 `testsCount=0` 的 automation 初始化失败，见基线报告。
- **最新构建**：归档及参数范围完整性修正后，以相同 Release scheme/arm64 目标再次构建成功（退出码 0）；最终产物 SHA-256 `6dc8d39967069334275be6e656fdff2f3059595a9cd2bc543331ea9631f90cdf`。此前 CUA 实窗所运行的是前一候选二进制 SHA-256 `88f6ef1ce59dd15c8693b9772f1860dd439b2b7c79c2f7ff843a733358e7fdbc`，故本轮新增归档校验尚无更新后的真实窗口运行证据。
- **完整归档边界回归**：恢复归档原先允许缺少当前模式必需公式或单边参数范围后落入构造器默认值。现对 explicit/parametric/polar 模式精确校验公式 component 闭包，漏项返回 `missingFormula`，不匹配模式的额外项返回 `invalidArchive`；参数上下界必须同时存在或同时缺省。回归覆盖缺公式、单边参数范围、无效 mode/版本时 workspace 原对象和身份不变，以及含显函数与参数式双分量的 JSON roundtrip；作者内容恢复、Formula runtime basis 刷新。定向 15 项、全量 119 项通过。该完整代码已由最新 Release build 编译，但未在新二进制上重做窗口操作。
- **阶段状态**：代码、包测试和 Release 构建已继续前进；保存取消/打开/恢复的实窗验收未闭环，阶段二暂不提交。下一步恢复 Save 面板关闭后的 Release 窗口可观测性，再完成保存取消与打开/坏文件路径验收。

## 2026-11-23 · 开发方案设计稿复核

- 按 PlaneFeature 当前 SwiftPM 直接依赖及 Plane 设计明确涉及的领域，复核了 PlaneFeature、Geometry、MathSemantics、Formula、FormulaUI、MathKeyboard、FunctionDefinitions、SymbolicComputation、NumericalComputation、Sampling、Canvas、Document、Persistence 与 ProductUI 的 `Design.md`。
- 方案已补入各包已验证边界及其对阶段顺序的影响。特别记录：PlaneFeature 当前 manifest 尚未直接依赖 Geometry；Geometry 的精确点/圆和 D05 是后端首片，不代表 Plane 产品接线；MathSemantics 的有限 Condition 不是集合语义；Formula/MathKeyboard 的集合模板只是结构化记法；一般集合、集合推理、二维区域、隐式曲线与区域填充没有因此成为已实现功能。
- 集合与区域步骤现以语义所有权/ADR 评审为先决门槛，再定义精确集合/区间、输入与一维显示，最后单独设计二维关系、隐式任务及区域拓扑证据。未预先决定新建 Package 或扩展现有包。
- 本次只更新开发方案与本开发记录，没有修改长期设计契约或产品代码。集合/区域的 Package 所有权、类型模型和正式产品范围仍待评审；方案不把它们记为已实现能力。

## 2026-11-23 · 几何、集合实施步骤补全

- 按 PlaneFeature 及其直接实现/交接边界再次对照相关 `Design.md`：PlaneFeature、Geometry、MathSemantics、Formula、FormulaUI、MathKeyboard、FunctionDefinitions、SymbolicComputation、NumericalComputation、Sampling、Canvas、Document、Persistence、ProductUI、SpaceFeature；并记录 Plane 设计涉及的 Notebook/NotebookUI、Export、Recognition、PluginSystem、AudioCreation/AudioFeature、Modeling/ModelingFeature、DataAnalysis/DataFeature 属于交接消费者设计，不是几何/集合首片的已实现依赖。
- 开发方案步骤四现按可实现顺序拆解：Geometry/GeometryPersistence 显式接线、EntityID 与固定读取角色解析、A/B/C 原子事务、D05 精确半径/退化/失联、双 Canvas display instance、近似屏幕坐标 ADR、Document history 与正式 archive 往返。明确屏幕像素不得直接转成精确有理坐标；近似坐标/误差 codec 未实现前不启用拖动写回。
- 步骤五新增集合语义决策门与一维最小纵切的实现候选：明确集合和 Condition 分离；候选精确有限集合/区间、空集与退化区间规则、并交差和成员判断、CAS 解集状态桥接、Formula typed input/diagnostic、Canvas 数轴 scene、Document identity/history 与领域 codec。候选语义须 ADR 审议，尚未冻结。
- 二维关系/区域列为后续独立阶段：需明确两个符号到数学坐标空间的绑定、等式/不等式边界、空域与 unknown，另行设计隐式/区域任务的覆盖、洞、奇异点、预算、取消、拓扑证据和 Canvas 填充/命中；不把 Sampling 当前的一元曲线任务或单个可见填色当通用支持。
- 变更仅限开发步骤文稿与进度记录；未增 Set Package、未改长期 Design 契约、未改产品代码。`git diff --check` 通过。

## 2026-11-23 · Plane 相关 Package 设计稿逐包复核

- 按 PlaneFeature 设计中的允许依赖、当前 `package-map.json` / SwiftPM manifest，以及明确的跨功能交接对象，重新枚举并核对 26 份 Package `Design.md`。逐份检查状态、职责/依赖边界、Plane 或几何/集合相关章节及候选/未运行标记；完整清单和实现影响已放入 [开发方案 §2.2](Development-Plan.md)。
- 复核后把点圆后端已有证据与 Plane 产品仍未接线分开；把集合记法、集合值、CAS 解集、二维 Relation/Region 与 Canvas 表示分开。当前没有通用 Set/Region 契约，因此集合与区域仍需语义所有权评审，不能仅凭输入控件或 DRAFT 伪接口开始产品实现。
- 更新了方案的逐包实现边界和阶段四/五的实现门槛。长期设计仍由各 Package `Design.md` 及现有架构决策状态表维护；本次只更新开发方案与开发历史，不改产品源码或包契约。

## 2026-11-23 · 按 26 份 Package 设计稿细化实现映射

- 按用户反馈，原有按领域合并的摘要不足以指导几何、集合和区域实现；已再次逐项核对当前 26 个相关 Package 的 `Design.md` 职责、边界、实现状态及 Plane/交接关联章节，并将 §2.2 改成逐包矩阵，分别写明数学/内容权威、当前已验证范围、Plane 需要的接线与不应推导的能力。
- 几何执行路径进一步明确为 Geometry/GeometryPersistence → Document 固定读取与 A/B/C 原子事务 → Plane 几何适配 → Canvas 双 display instance → history/codec/archive/正式 App reopen。D05 精确圆能力与近似拖动、二维区域仍分开。
- 集合执行路径明确为语义决策与消费者矩阵 →（批准后）集合值/Relation/Region 领域契约 → Formula typed interpretation 与 CAS 解集无损适配 → 精确有限集合/区间运算 → Document/Persistence 身份和版本 codec → Canvas 数轴 scene；二维区域/隐式任务另过任务形状、覆盖/拓扑、预算/取消与数学 oracle 门槛。
- 增加方案 §2.3，将本工作树阶段一已完成、阶段二未完成、阶段三尚未开始、阶段四点圆未接线、阶段五集合仍待决策、阶段六未开始逐项对齐。几何/集合不是当前阶段二源码已实现能力。
- 本次仅更新 `Development-Plan.md` 与本开发记录；未更改产品源码、长期 Package `Design.md`、ADR 状态或主线。当前阶段二仍需最终 Release 二进制实窗验证，不能因本次文档补充而提前提交或记为验收完成。

## 2026-11-23 · 阶段二候选复验

- 按自动化迭代任务重新核对工作树：仍为 `nightcreek/plane-macos-baseline`，HEAD `3a1ad34db686849753fc1c9a7d9dd723c12cb7bd`，本地 `main@3797e27d066ef0abc219182b2ca1fe6b587fed8b` 为其祖先；保留既有 6 个修改文件，没有暂存/提交。
- 重新运行 PlaneFeature 全量 SwiftPM 测试，67 个 Core 与 52 个 Apple 用例全部通过（119 项）。这是 package 级回归，不覆盖 macOS 文件面板交互。
- 复核最终已构建 Release 可执行文件 SHA-256：`6dc8d39967069334275be6e656fdff2f3059595a9cd2bc543331ea9631f90cdf`。本轮 CUA 按其 `.app` 路径获取窗口时返回 `-10005 timeoutReached`；之后操作系统进程清单读取亦被拒绝（`sysmond service not found` / `ps: operation not permitted`），因此无法建立最终二进制与可操作窗口之间的运行时身份对应。
- 阶段二仍为 **未验收、未提交**：当时最终 Release 尚无实窗证据，UI XCTest 两个方法也均在 automation-mode 初始化前未运行。后续最终 Release 的窗口草稿预览与 Save panel 打开记录见下文；Save Cancel 后窗口连接失效的诊断仍未解决，不能把它记为产品断言通过。

## 2026-11-23 · 最新 Release 实窗草稿与保存面板复验

- 当前 worktree 全量 PlaneFeature SwiftPM 测试通过：67 Core + 52 Apple，共 119 项。
- 以 `eMathica` Scheme/Target、Release、macOS arm64 重新构建成功（`xcodebuild` 退出码 0，DerivedData `/tmp/emathica-plane-stage2-final-release-derived`）；可执行文件 SHA-256：`5732869de653791293a7d18c5d5f924a9774845e46f0cb2fc4178e76cf487145`。构建有一条 MathKeyboardApple switch 不可达 `default` 警告，不影响构建成功。
- CUA 按上述精确 `.app` 路径成功启动并读取正式 Plane 窗口。观察到默认 `x²`，进入显函数草稿输入 `x` 后，真实截图显示斜直线草稿与淡化的已提交抛物线同时存在，确认此候选窗口中的草稿预览仍在编辑态。
- 文件菜单和 NSSavePanel 正常打开，显示默认文件名 `Plane.eMathica.json`。点击 Cancel 后 CUA 返回 `-10005 timeoutReached`；对原 app binding、重新绑定同一精确路径的读取均超时。应用清单仍显示多个 eMathica 实例运行，但无法识别各自进程对应路径；不能据此判断 Cancel 后窗口仍可交互，也不能判定 App 卡死。
- 因此最终 SHA 的草稿预览已实窗验证；保存面板取消后的草稿保留、打开/恢复路径和实际文件往返仍未验证。包级测试通过和面板可打开不满足阶段二交付条件，尚未提交。

## 2026-11-23 · 三项离场选择与测试产物清理

- 用户确认返回首页遇到公式草稿时，显示“确认草稿并离开 / 丢弃草稿并离开 / 留在 Plane”。实现后，PlaneFeature 定向 18 项通过；全量 67 Core + 55 Apple 项通过。`git diff --check` 通过。
- `eMathica` Target/Scheme、Release、macOS arm64 构建成功；Bundle ID `eMathica.eMathica`，本轮可执行文件 SHA-256 `d1dbcf536f2fdd4c16105e4d4a139fa2d433245b993e04f8b3e457210d52b864`。CUA 在该精确 Release 应用中实测：三项选项均显示；“留在 Plane”保留编辑器；“确认草稿并离开”返回首页；另一次输入草稿后选择“丢弃草稿并离开”返回首页。
- 无草稿时通过 Save 面板写出 `/tmp/Plane.eMathica.json`；文件存在且 `jq empty` 解析成功。保存完成后 CUA 读取应用再次超时，未能继续 Open/Restore 实窗验证。不能据此宣称往返已通过。
- 按用户要求清理本轮测试生成物：已删除上述 JSON、自建 Release DerivedData 与 SourcePackages。精确路径对应的应用进程 PID 44602 已由 Activity Monitor 检查确认，但 sandbox 拒绝 `kill -TERM 44602`（operation not permitted）；Activity Monitor CUA 读取也超时。因此不声称该进程已退出。其他同 bundle 的 eMathica 实例未触碰。
- 阶段二仍未验收、未暂存/提交。主要未闭环项为保存后的打开/恢复及坏文件行为、保存面板交互断连、该测试进程的正常退出确认。工作树与剩余变更详见本轮验证报告。

## 2026-11-23 · 文件保存复验与窗口连接诊断

- 新建独立 Release DerivedData 后再次启动正式 `eMathica`；该可执行文件 SHA-256 为 `0420385d4a18ff60ea6347483eb4d7bd55d5a04cd59bda7e0d7220782e96a407`。进入 Plane 并操作 File → Save；保存面板成功关闭且 `/tmp/Plane-open-restore-test.json` 生成，大小 349 字节，`jq empty` 校验有效。文件中为 v1 单条显函数、已提交 `x²`、默认视口和匹配的选中曲线 ID。
- 保存面板关闭后，本轮应用的 CUA AX 连接再次返回 `-10005 timeoutReached`；按精确 `.app` 路径重连失败。通过显示名绑定到的是另一个包含诊断按钮的旧 eMathica 窗口，不能把它当作本轮 Release。Activity Monitor 的 CUA 绑定也超时。由此 Open/Restore 实窗路径仍未验证；无法据此断言是产品冻结还是自动化连接问题。
- 因此前面无隔离目录时 SwiftPM manifest 读取默认 Clang ModuleCache 被拒绝，本轮将 SwiftPM scratch、`CLANG_MODULE_CACHE_PATH` 与 `SWIFTPM_MODULECACHE_OVERRIDE` 指向 `/tmp` 并在获准环境执行。定向 `PlaneFormalWorkspaceTests` 18 项通过；PlaneFeature 全量 67 Core + 55 Apple 项通过。
- 当前正式 Release 重建成功并到达主页/Plane/Save 面板；新的文件面板关闭后连接问题可重复。此轮没有完成阶段二交付门槛，也没有暂存或提交。下一步应先以 UI XCTest automation 初始化诊断或具 PID 身份的方式恢复窗口可观测性，再做 Open/Restore、错误档案与退出检查。
- 同轮 `xcodebuild build-for-testing` 使用 Debug、`eMathica` scheme、macOS arm64、隔离 DerivedData/SwiftPM clones 成功，新增 `eMathicaUITests` 可编译。没有重跑此前连续两次在 XCTest automation-mode 初始化阶段失败的 UI 测试；因此本轮 UI XCTest 仍未执行。

## 2026-11-23 · Open 面板选中文档与测试进程收尾

- 使用独立正式 Release、无草稿 Plane 窗口执行 File → Open。NSSavePanel 替代的 NSOpenPanel 正常显示；Go To 路径后 AX 明确展示临时 v1 JSON 文件、内容预览、433 字节元信息和可用 Open 按钮。点击 Open 后 CUA 立刻返回 `-10005 timeoutReached`，精确路径重连再次超时。因此仅证明面板能定位/选择归档，不证明工作区恢复已完成，不能记 Open/Restore 通过。
- 对本轮测试 PID 2895 的两秒采样中，主线程栈显示在 SwiftUI `runApp`，没有出现 `restoreArchive` / 文件面板阻塞帧；这既不证明 UI 响应，也不解释 CUA 断连，不据此作冻结判断。
- 测试结束后以精确二进制路径正常发送 TERM 并确认退出了本轮相关进程：PID 44602、27692、90625、95112、2895；每个 PID 对应的都是 `/tmp/emathica-plane-stage2*` 下本任务 Release app。已删除临时 JSON、构建和采样产物；没有触碰其余 eMathica 实例。早先默认沙箱拒绝信号，经明确授权对精确 PID 提权后正常清理完成。

## 2026-11-23 · 重置 CUA 后 Open 复验

- 为分离会话状态与 App 状态，重建正式 Release（arm64，可执行文件 SHA-256 `dec80e626252768653a95ccc39c99c08ba7266ee19bfc430fba86e2c49010996`），再重置 CUA kernel。重置后从主页进入正式 Plane、打开 NSOpenPanel、输入临时 JSON 路径，文件预览与 Open 按钮均可访问。
- 点击 Open 后，该窗口及按精确 `.app` 路径重新绑定在重置后的 CUA session 中仍返回 `-10005 timeoutReached`。这一结果使“旧 CUA kernel 状态损坏”不能解释现象；底层 App 主线程采样曾位于 `SwiftUI.runApp`，但 Open 之后的画面和 workspace 数据仍不可观测。不得将此记录为恢复成功或 App 崩溃。
- 本轮临时 JSON、构建和包缓存已清理；本轮精确测试 PID 4906 正常 TERM 并确认退出。阶段二文件恢复仍缺少真实窗口的最终状态证据。

## 2026-11-23 · 用户要求的计算机模拟点击复试

- 用户要求使用 Computer Use 插件模拟点击。本轮重新构建 Release（arm64，可执行 SHA-256 `c899421868e26906e79b02831e790567b83261200417e7b4ea913d9903984209`），真实窗口进入 Plane 并打开 NSOpenPanel；测试 JSON 在面板中选中，内容预览和 Open 按钮可见。
- 按截图坐标 `[1642, 832]` 对 Open 按钮执行屏幕点击，CUA 返回 `-10005 noWindowsAvailable`；精确 Release 重连后仍看到 Open 面板和已选文件，说明该坐标动作未被确认执行。随后按可访问性元素触发 Open，面板动作返回后精确路径绑定超时，无法确认归档恢复后的工作区状态。重试屏幕坐标未消除问题。
- 测试实例 PID 46659 已正常 TERM 并确认退出，临时 JSON、Release DerivedData 与 SourcePackages 已清理。Open/Restore 实窗结果仍未验证，未提交阶段二改动。

## 2026-11-24 · 阶段二用户验收

- 用户确认已按阶段二验收清单测试且无问题，并授权进入阶段三。按用户报告将阶段二函数工作区闭环标记为人工验收通过。用户未提供实际手测构建的 Git SHA、Target/Scheme、系统版本或截图，故不推定其具体构建身份。
- 包级证据保持不变：PlaneFormalWorkspace 定向 18 项通过；PlaneFeature 全量 67 Core + 55 Apple 项通过。当前 Release 构建及 UI XCTest build-for-testing 均成功；UI XCTest 方法没有运行，早前 CUA 点击 Open 后连接超时也作为自动化限制留档。
- 允许的当前变更已准备按阶段二成果提交到 `nightcreek/plane-macos-baseline`；不合并到 main。随后进入阶段三 P02 键盘、焦点、窗口与指针交互实施。

## 2026-11-24 · 阶段三 P02 键盘宽度适配首片

- **工作树依据**：继续在 `nightcreek/plane-macos-baseline`，起点 HEAD `92335b7e26ac38770ae6d1cf3c216eec9cd7f231`，本地 `main@3797e27d066ef0abc219182b2ca1fe6b587fed8b` 仍为祖先。阶段二已作为 `92335b7` 提交；当前阶段三涉及 2 个 PlaneFeatureApple 源码文件与两份进度文稿，共四项未提交改动。
- **设计/所有权复核**：PlaneFeature 负责组合工作区与输入意图；MathKeyboardApple 负责键宽、布局、左右手键盘和按键区域；FormulaUIApple 负责公式编辑表面及 AppKit 输入适配。阶段三不改公式语义、Document 或公开包契约。仓库当前未找到 Skill 要求先读的 `Architecture-Philosophy.md` 与 `Architecture-Decision-Principles.md`，本片依据现有三份 Package `Design.md` 和阶段方案约束实施。
- **实现**：移除 Plane 覆盖层对 1120pt 键盘设计宽度的整体 `scaleEffect`，将实际可用宽度传给 `MathKeyboardView`；MathKeyboard 自有宽度计算及内部横向滚动继续负责键帽尺寸和可见范围。解决外层缩放将命中区域与标签一并压小、绕过键盘最小键宽策略的问题。
- **本轮键盘焦点实测发现**：使用独立 Bundle ID 的 Release App（`org.nightcreek.emathica.plane.stage3`）可避免绑定到其他正式 Bundle ID 窗口；CUA 可见系统 Window 菜单和可操作的缩放项。新窗口打开公式后，实体键输入生效；点击 MathKeyboard 虚拟 `x` 后紧接实体 `5` 未进入公式，切换左手布局后实体 `6` 也未进入公式，确认公式 NSView 丢失 first responder。切回新公式会话后实体 `1` 能输入。键盘宽度修正已在该 Release 的大窗口运行，但本轮没有取得可确认的窄窗尺寸：坐标拖动返回 `-10005 noWindowsAvailable`，半屏菜单操作的截图仍为全宽。
- **焦点修复候选**：在 PlaneFeatureApple 增加宿主焦点协调器，MathKeyboard 意图处理后由主线程异步把公式 `PlotNSView` 设为 first responder；检查草稿仍处于编辑态后才恢复，避免确认后聚焦已移除的视图。第一版使用 `Task.yield()`，独立 CUA 实测虚拟键后实体键仍未恢复；改为 `DispatchQueue.main.async` 并增加编辑态保护后编译通过。最新隔离 Bundle ID CUA 启动收到工具回复 `Computer Use was not approved to use eMathica`，未能对这一最终候选复测，因此不得宣称物理/虚拟焦点问题已解决。
- **最终源码验证**：最终串行运行 PlaneFeature 全量 SwiftPM 测试通过（67 Core + 55 Apple）。此前与 Xcode Release 构建并行的一次全量测试有单个 Apple 用例 `workspaceObservationPolicyReissuesTheCurrentSamplingGeneration` 失败；定向复跑该用例通过，停止并行后全量复跑也通过，按偶发时序失败记录，不改动该无关测试。`eMathica` Target/Scheme、Release、macOS arm64 最终构建退出码 0，Bundle ID `eMathica.eMathica`，可执行 SHA-256 `87a958d1fde35b940278001be894aee3ccd352c5b7b8452203c424bd58259496`。该正式 Bundle ID 产物未由 CUA 启动，用户界面验证使用了独立 Bundle ID 候选。
- **清理与状态**：本轮 CUA 启动的独立测试实例 PID 79011、83955 已按可执行路径核验后 TERM，之后精确 `pgrep` 未返回测试进程。已删除本轮所有 `/tmp/emathica-plane-stage3-*` DerivedData、SwiftPM SourcePackages 和缓存。其他 eMathica 实例未处理。`git diff --check` 通过；阶段三仍进行中，当前代码与文档改动未提交，`main` 未改。

## 2026-11-24 · 阶段三当前源码 Release 焦点复测

- 依据阶段二已验收状态继续 P02。使用当前工作树显式工程 `eMathica/eMathica.xcodeproj`、`eMathica` Scheme/Target、Release、macOS arm64 构建成功；macOS 27.2，Bundle ID `eMathica.eMathica`，可执行 SHA-256 `b1ad0637fb9cdce359097a9ecccebfa0ee701880d3afd7fe72e0a9ca41945136`。精确路径绑定 `/tmp/emathica-plane-stage3-next/Build/Products/Release/eMathica.app`，在真实 Plane 窗口执行输入。
- 观察到正式窗口进入 Plane 和公式编辑成功，初始 `x²` 草稿可见，MathKeyboard 全宽呈现。按实体 `5` 后显示稍有异步延迟；点击虚拟 `x` 后公式显示为 `x²5x`，随后实体 `6` 未进入公式。此实测确认当前 `DispatchQueue.main.async` first-responder 协调候选仍不能恢复实体键输入；焦点缺陷未关闭。该运行中未完成左右手切换、键盘收起、窄窗、缩放及触控板验证，不能据这次大窗口观察推断这些场景。
- 取消测试草稿后退出本轮 Release App；测试 DerivedData `/tmp/emathica-plane-stage3-next` 已移入系统废纸篓并确认原路径消失。没有清理其他 eMathica 实例或既有构建。
- **文档同步**：只更新阶段进度与本开发历史；PlaneFeature 没有 `Status.md`，长期 `Design.md` 没有因焦点复测形成新设计决策，故不创建状态文档或修改设计稿。仓库未找到 Skill 所列 `Architecture-Philosophy.md` 和 `Architecture-Decision-Principles.md`；本次仅按现有 PlaneFeature/FormulaUI/MathKeyboard 设计稿与架构边界记录。阶段三仍未验收、未提交；包测试先前通过不能覆盖本次实窗失败。

## 2026-11-24 · 阶段三焦点路由候选复核与回退

- 为检查虚拟键点击使 AppKit responder 离开公式绘图区后的字符路径，临时在 `PlotNSView` 增加受窗口与编辑状态限定的 `NSEvent` 局部 keyDown monitor，并在视图离窗时撤销；不改 MathKeyboard 意图或公式语义。PlaneFeature 全量 SwiftPM 测试通过（67 Core + 55 Apple），正式 `eMathica` Release 构建成功，macOS 27.2 arm64，Bundle ID `eMathica.eMathica`，候选 SHA-256 `c64b1a7ee79a901e9e0f223c4309dfbad9e8ca316e9be92e606198a954bbfc77`。
- 在候选实窗中，进入公式编辑后点击虚拟 `x`，紧接实体 `6`，公式仍只显示 `x²x`；切换左手键盘后再次按实体 `6` 也未出现。局部监听候选未解决焦点，已从工作树撤销，不留此失败路径。
- 回到仅保留键盘宽度布局改动的源码后，重新运行 PlaneFeature 全量 SwiftPM 测试通过（67 Core + 55 Apple），正式 `eMathica` Release 重建成功，macOS 27.2 arm64，Bundle ID `eMathica.eMathica`，可执行 SHA-256 `f84f8c7e4de6ec0e76a7b8028d3f8a93f5f7faf5393606f16857da5cfaa77bae`。最终重建产物未再次启动；焦点失败证据来自刚才单独标识的局部监听候选构建。
- 退出实窗测试 App、取消草稿，随后已清理 `/tmp/emathica-plane-stage3-next2`。阶段三保留的代码改动仅为 `PlaneRealtimePlotInputOverlay` 的整体缩放移除；焦点、窄窗、键盘折叠和触控板体验没有验收。当前阶段三源码与两份进度文稿共三项未提交变更，`main` 未改。

## 2026-11-24 · 阶段三实体键路由确认

- 在当前工作树 `nightcreek/plane-macos-baseline`、HEAD `92335b7e26ac38770ae6d1cf3c216eec9cd7f231` 上继续。工作树以本地 `main@3797e27d066ef0abc219182b2ca1fe6b587fed8b` 为祖先；主线未改。
- **实现**：针对局部 keyDown monitor 再加入当前输入字符与实体键位 fallback 的读取路径，使虚拟键点击令公式绘图区不再持有 first responder 时，仍可从同一窗口的实体键事件路由到 Plane 公式 authoring session。监听仅在公式编辑会话、视图所在窗口内生效，并在编辑结束或视图离窗时移除。公式解析/提交仍交由 FormulaUI authoring resolver；Plane 不新增平行数学模型。
- **包级验证**：`swift test --package-path 02-Packages/PlaneFeature` 全量通过；新增 `workspaceFormulaPhysicalDigitsCommitWhenNextLetterArrives` 覆盖无字符实体数字键位再接字母的路径。数字 run 按 FormulaUI 现有语义暂存到字符边界再提交，因此不能把按下数字后暂未绘制为键丢失。
- **正式 App 构建**：`eMathica/eMathica.xcodeproj`，`eMathica` Scheme/Target，Release，macOS arm64，build succeeded；macOS 27.2，Bundle ID `eMathica.eMathica`，可执行 SHA-256 `4b410de3390870d3f5a55242a4ac2d6bce29407617b78cef8a16168ac34b28ae`。使用 `/tmp/emathica-plane-stage3-focus3/Build/Products/Release/eMathica.app` 精确路径启动真实窗口，进入 Plane 公式编辑；点虚拟 `x` 后输入实体 `6`、`x`，画面显示 `x² x 6x`，证明焦点离开后实体字符仍送达公式。此项关闭了“虚拟键后实体键完全失效”这一实窗缺陷，但未验收左右手布局、窄窗、窗口缩放、键盘折叠与触控板手势。
- **清理与剩余状态**：取消编辑草稿并退出本轮测试 App；未触碰其他 eMathica 实例。DerivedData `/tmp/emathica-plane-stage3-focus3` 尚保留以供复核。`git diff --check` 通过。当前阶段三相关改动共 3 个源码/测试文件与 2 份进度文稿，均未提交；阶段三整体尚未验收，未改 main。

## 2026-11-24 · 阶段三左手布局与键盘折叠复验

- 实施起点为 `nightcreek/plane-macos-baseline` 的阶段二 HEAD `92335b7e26ac38770ae6d1cf3c216eec9cd7f231`，本地 `main@3797e27d066ef0abc219182b2ca1fe6b587fed8b` 仍为祖先。PlaneFeature 全量 SwiftPM 测试已在本轮变更后通过。
- 重新构建当前源码：`eMathica/eMathica.xcodeproj`，`eMathica` Scheme/Target，Release，macOS arm64，`xcodebuild` 退出码 0；Bundle ID `eMathica.eMathica`，可执行 SHA-256 `4ccecb4e7a6360f9f754dffbf6954f821e7323b749df4583cca623aff0775c40`。CUA 精确路径启动 `/tmp/emathica-plane-stage3-focus5/Build/Products/Release/eMathica.app` 并进入真实 Plane 公式窗口。
- 左手布局按钮切换后，数字区移到键盘左侧、编辑控制移到右侧，结构/函数键留在中间；随后点击虚拟 `x` 并输入实体 `6`、`x`，屏幕显示 `x² x 6x`。收起键盘后公式仍显示，重新展开后草稿保持；最后取消草稿并退出测试 App。
- 窄窗仍未验证。系统窗口菜单操作没有使当前窗口呈现可确认的较窄宽度，实测画面继续铺满整个屏幕，因此本轮不据此给键盘窄窗布局通过结论。也没有使用真实触控板硬件；本轮不验收 pinch/精确滚动手势。
- 测试 App 已退出，构建路径 `/tmp/emathica-plane-stage3-focus5` 已清理；没有清理其他 eMathica 实例。P02 仍进行中：焦点路由、左手布局与折叠/展开有实窗证据；窄窗、窗口尺寸实际变化、预览/交互、鼠标/触控板手势仍有剩余。本次已验证的代码切片提交于 `acd59761f55185dd5bf2d2d7349b8ba8ae99ca2e`；随后以独立文档提交同步本次新增的左右手与键盘折叠验收证据。`main` 未改。

## 2026-11-24 · 阶段三 Plane 视口实窗输入复验

- 在 `nightcreek/plane-macos-baseline` 的阶段三交互源码上构建正式 App：`eMathica/eMathica.xcodeproj`、`eMathica` Scheme/Target、Release、macOS arm64，`xcodebuild` 退出码 0；Bundle ID `eMathica.eMathica`，可执行 SHA-256 `f0141b3ccfd0fee98976af081e4ef5b16490ef39c291beee60845d3b62abf225`。构建时源码提交为 `acd59761f55185dd5bf2d2d7349b8ba8ae99ca2e`，进度记录已在 `e40d619c`。
- 以精确路径 `/tmp/emathica-plane-stage3-panzoom/Build/Products/Release/eMathica.app` 进入真实 Plane 绘图窗口。CUA 模拟鼠标由画布中心向右拖动 90 px 后，y 轴和整条 `x²` 曲线向右移动，符合抓取画布、内容跟随指针的观察。之后在画布指针位置发送 CUA scroll up，坐标尺度明显放大；发送反向 down 后缩小回前一缩放级别。拖动与滚动均由当前正式 Release 窗口处理，视口 basis 持续更新且曲线仍与坐标轴对应。
- 该验证只证明 AppKit 接收的 CUA 合成鼠标拖动/滚动路径和可见视口响应；没有读取 NSEvent `hasPreciseScrollingDeltas`，因此不区分本次 scroll 最终走 mouse-wheel zoom 还是 precise-scroll pan；也未操作真实鼠标硬件或触控板，不能据此宣称 two-finger scroll / magnify pinch 已通过。此前窗口尺寸调整仍未得到真实窄窗画面。
- 测试 App 已退出；精确 Bundle 可执行路径无残留进程；本轮 DerivedData `/tmp/emathica-plane-stage3-panzoom` 已清理。没有修改公式或保存作品，不影响其他 eMathica 实例。P02 仍未完成，窄窗与实体设备手势、预览输入反馈等门槛保留。

## 2026-11-24 · 阶段三 FormulaUI 暂存输入反馈切片

- 起点：`nightcreek/plane-macos-baseline`，HEAD `584f2db1a2a0f844639256685244fd479b1c188c`，本地 `main@3797e27d066ef0abc219182b2ca1fe6b587fed8b` 仍为祖先，开始时工作树干净。
- **实现**：`PlaneFunctionDefinitionHost` 增加 `activeTypedRunText` 只读转发，保留 FormulaUI `AuthoringSession` 的 transient owner。Plane `send` 收到 `.preview` 或 `.compositionPreview` 时更新现有作者状态提示；不会构造新 Formula、触发采样或更改已接受的函数定义。字符边界、run 清理时状态恢复 Ready。
- **回归用例**：新增 `typedRunIsExposedAsTransientHostState`，确认多字符数字 run 在边界提交前可读且 `currentEditingFormula` 不变；另新增 `typedNumberRunUpdatesAuthoringStatusWithoutChangingFormula`，检查模型状态提示和公式不变。
- **验证**：`swift test --package-path 02-Packages/PlaneFeature` 通过，Core 68 项、Apple 57 项。正式 `eMathica/eMathica.xcodeproj` 的 `eMathica` Target/Scheme、Release、macOS arm64 构建成功；Bundle ID `eMathica.eMathica`，可执行 SHA-256 `8c560121c547a8c30ce66fdfd350e4d6c59ae7771df91349f2477ce42078e7c9`。使用精确产物路径启动真实 Plane 窗口，但本轮 CUA 输入没有形成足够清晰的数字暂存及状态提示画面；不得宣称即时预览实窗通过。
- **窗口验收**：系统 Window 菜单 Zoom/左半屏项及窗口边缘拖动后画面仍铺满屏幕，无法证明窗口尺寸改变，窄窗继续未验证。CUA 合成输入也不代表物理键盘、鼠标或触控板硬件行为。
- **清理与状态**：测试 App 已退出；本轮 DerivedData `/tmp/emathica-plane-stage3-resize` 已移入系统废纸篓。代码与文档切片已提交于 `86d892c7`；后续增加 Apple 模型状态回归用例并再次通过全量包测试，待同步提交。阶段三仍进行中，`main` 未改。

## 2026-11-24 · 阶段三数字暂存状态 Release 实窗确认

- 起点：`nightcreek/plane-macos-baseline`，HEAD `943d2feb1a97c9ba4796e58d00b912d18bd2494f`；工作树干净，本地 `main@3797e27d066ef0abc219182b2ca1fe6b587fed8b` 仍为祖先。
- **修正**：前一切片更新的 `authoringStatus` 在 workspace editing 公式预览头部未呈现。`PlaneRealtimePlotInputOverlay` 将状态文本加入工作区编辑头部，并维持 `plane-draft-status` accessibility identifier。
- **Release 实窗验证**：当前 `eMathica/eMathica.xcodeproj`、`eMathica` Target/Scheme、Release、macOS arm64 构建成功；Bundle ID `eMathica.eMathica`，可执行 SHA-256 `e039041f27fedeed1045ff8247b4a301dbab3091e45ec4d138623c555043dc9b`。以精确构建路径启动后进入 Plane 并编辑草稿，CUA 实体按键 `1`、`2` 后 AX 与窗口均显示 `Typing: 1`、`Typing: 12`，公式仍显示原来的 `x²`。随后输入 `x`，公式显示 `x² 12x`，作者状态为 `Formula cannot be plotted`。取消编辑后公式草稿退出，未提交作品。
- **验证范围**：这确认 transient 数字串有可见状态提示且在提交边界前没有进入公式 AST；不证明暂存数字已排版为公式字形。边界字符触发后的候选显示 `x² 12x`，其语义拒绝/诊断仍是现有行为，本轮未更改。CUA 注入的按键不是实体键盘硬件验收。
- **测试/构建**：修正后的 `swift test --package-path 02-Packages/PlaneFeature` 全量通过（Core 68、Apple 57）。正式 Release 构建与实窗也通过上述限定范围。Release DerivedData `/tmp/emathica-plane-stage3-livepreview` 待移入废纸篓。阶段三仍进行中，窄窗、实际窗口 resize、真实鼠标/触控板以及暂存数字的公式字形预览保留。

## 2026-11-24 · 阶段三窗口尺寸调节复验

- 当前源码 Release：`eMathica/eMathica.xcodeproj`、`eMathica` Target/Scheme、Release、macOS arm64 构建成功；Bundle ID `eMathica.eMathica`，可执行 SHA-256 `94f487bf068346aa21a7dfe13821c6bf15e9f5251dd17f09b3594812d8c39205`。精确路径启动并进入 Plane。
- 尝试 Window → Center、Window → Move & Resize → Left、Window → Zoom 及从截图右下边缘拖动。Zoom 操作切换了窗口 AX 可见按钮，但后续截图仍覆盖整块 3420×2038 显示区域；边缘拖动没有得到可确认的较小 window/frame，故不把任何操作记为成功调整尺寸。该实窗仍未验收窄窗或连续 resize 布局。
- CUA 截图与菜单操作属合成输入；真实鼠标滚轮、双指平移、pinch 仍未验证。测试 App 已退出，精确可执行文件路径无残留进程；`/tmp/emathica-plane-stage3-window` 待清理。源码无新改动；阶段三未完成，`main` 未改。

## 2026-11-24 · 阶段三 Enter / Esc 草稿处置确认

- 使用窗口尺寸复验的同一正式 Release 二进制（macOS arm64，Bundle ID `eMathica.eMathica`，SHA-256 `94f487bf068346aa21a7dfe13821c6bf15e9f5251dd17f09b3594812d8c39205`）再次进入 Plane。
- 在公式编辑中按 Enter 后，编辑面板关闭，曲线列表及图像保持 `x²`；重新打开编辑后输入数字 `1`，AX 状态出现 `Typing: 1`，随后按 Esc，编辑面板关闭且曲线仍为 `x²`。该实窗操作确认 Enter 明确接受当前公式草稿、Esc 放弃当前草稿；CUA 键盘事件不代表实体键盘硬件。
- 测试 App 已退出，测试草稿未保存为作品；构建 DerivedData 已再次移入废纸篓。阶段三仍未完成：实际窄窗尺寸与连续 resize 未证实，真实鼠标滚轮、触控板双指平移/pinch 未证实，暂存数字仍只显示状态提示、没有作为公式排版字形预览。

## 2026-11-24 · 阶段三用户验收与阶段四 Geometry admission 首片

- **阶段三验收记录**：用户确认当前 Xcode 打开的版本验收完成，功能正确、成功且可用。按用户直接验收意见将阶段三标记为通过。该确认未携带 Git SHA 或构建设置；本工作树阶段三提交仍在 `nightcreek/plane-macos-baseline`，没有合并到 `main`，因此不把用户验收绑定到未经核对的具体二进制。
- **起点与范围**：起点 `HEAD=14631a271effe6558565fe0f6f7858f055148261`，工作树干净；本地 `main=3797e27d066ef0abc219182b2ca1fe6b587fed8b` 为祖先。阶段四首片仅扩展现有 Geometry 与 GeometryPersistence 的平面点/过点圆作者事务；不改近似坐标、Canvas 绘制、Plane UI 或公共持久化格式。
- **设计与所有权**：复核 PlaneFeature、Geometry、Document、Persistence、Canvas 设计稿和实施门槛。Geometry 持有精确点/圆定义与退化语义，Document history/admission 持有稳定 EntityID 与提交历史，Persistence codec 负责已知几何分区。几何 Package 现有设计稿没有配套 `Status.md` / `Development.md`；仓库内未找到 Skill 指定的 `Architecture-Philosophy.md`、`Architecture-Decision-Principles.md` 和 `Mathematical-Model-Principles.md`。本轮依据当前包设计和架构决策状态表中 D01/D03/D04/D05 证据，没有据此补建新的状态文档。
- **实现**：`GeometryContent.adding(points:circles:)` 在不可变候选中合并 host-identified 平面点与圆，并要求新增圆中心/过点引用均可解析；新增 `removingCircle` 保留被引用点。`GeometryAdmissionSession.addObjects(points:circles:basedOn:)` 将批量创建合成一次 history revision，复用既有 freshness、关系影响准入、codec 重编码和 opaque partition 保留；新增 `removePoint` 保留依赖圆及失联引用，`removeCircle` 只删除圆定义。
- **测试**：新增两个 GeometryPersistence 回归：点圆原子创建 → 删除过点 → `missingReference` → undo 恢复原身份 → archive encode/decode reopen；以及 dangling reference 创建被拒且无部分提交。`swift test --package-path 02-Packages/Geometry` 通过（Geometry 27、GeometryPersistence 20）；`swift test --package-path 02-Packages/PlaneFeature` 通过（Core 68、Apple 57）。`git diff --check` 通过。
- **App 构建**：`eMathica/eMathica.xcodeproj`，`eMathica` Scheme/Target，Release，macOS arm64，`CODE_SIGNING_ALLOWED=NO`，DerivedData `/tmp/emathica-plane-stage4-geometry`；构建成功，Bundle ID `eMathica.eMathica`，可执行 SHA-256 `2579c675c50737cf45930c37c59e4a46166dedb1d065de979cf5eb1ff4f073e2`。本轮只做构建，未启动或操作该构建的 App。
- **未验证/剩余**：PlaneFeature 仍未显式依赖 `Geometry`/`GeometryPersistence`，尚无 A/B/C 产品用例、双视图展示适配或正式 app 事务接线；没有窄窗、真实输入设备或 App 几何交互证据；没有产品文件往返。Geometry admission API 与 Geometry design 仍为 DRAFT。下一纵切先建立 PlaneFeature 显式依赖及 A/B/C 几何作者端口，再接 Canvas typed presentation；近似屏幕坐标必须在单独 ADR/codec/evidence 契约完成前继续禁用。

## 2026-11-24 · 阶段四 Plane A/B/C 作者适配器

- **起点**：前一 Geometry admission slice 提交 `73ee6345da94b8ce26599e0227acfc92b99bd7d2`；本轮从该提交继续，位于 `nightcreek/plane-macos-baseline`，`main@3797e27d066ef0abc219182b2ca1fe6b587fed8b` 未变。
- **依赖与实现**：PlaneFeature manifest 现直接声明 Geometry package，并在核心 target 和测试 target 显式链接 `Geometry`、`GeometryPersistence`。新增 `PlaneCenterThroughCircleRequest` 与 `PlaneGeometryAuthoring.createCenterThroughCircle`：文档宿主提供三个 EntityID 与精确点坐标，Feature 生成标签 A/B/C、C 的 center/through typed 引用，并经一个 `GeometryAdmissionSession.addObjects` 修订提交；身份分配仍由 host 所有，屏幕坐标不进入该 API。
- **测试**：新增三项 PlaneFeature Core 测试：A/B/C 单 revision 创建并正确解析引用、精确 `sqrt(2)` 半径、A/B 重合保持 `degenerateZeroRadius`、重复 host identity 拒绝且无部分提交。定向 3 项通过。首次全量 `swift test --package-path 02-Packages/PlaneFeature` 的 Apple 时序用例 `workspaceObservationPolicyReissuesTheCurrentSamplingGeneration` 失败；同用例单独复跑通过，全量 `--no-parallel` 再次通过：Core 71 项、Apple 57 项。该观察/采样代码没有被本轮修改，错误在禁用观察策略时测试读取到不同代 ticket，记为既有异步回归风险，不据单项通过抹去首次失败。
- **App 构建**：`eMathica/eMathica.xcodeproj`，`eMathica` Target/Scheme，Release，macOS arm64，`CODE_SIGNING_ALLOWED=NO`，隔离 DerivedData `/tmp/emathica-plane-stage4-geometry`。依赖更新后的正式构建命令退出码 0；Bundle ID `eMathica.eMathica`，可执行 SHA-256 `4991e81689943052e33d93dd1d4b4d6883a3950beef989bd899c63a0a3833224`。未启动该构建 App。
- **已验证**：包层 A/B/C exact authoring、对象引用、一次 history revision、Geometry 派生状态和 admission 更新 API 可用；编译图已通过正式宿主构建。`git diff --check` 待提交前复核。
- **未验证/剩余**：A/B/C 尚未由 macOS Plane 产品入口调用；Canvas 无几何 typed presentation/圆绘制；两个 display instance 与数学对象尚不在同一原子 authoring 候选；没有交互、真实窗口、提交/取消/撤销产品流程或正式 app 文件保存/重开证据。近似坐标决策与 codec 仍未完成。下一轮接入 Canvas 点/圆 presentation 与双视图身份/配置协调，评估并实现共同事务边界，不把 Canvas 投影作为几何权威。

## 2026-11-24 · 阶段四 Geometry→Canvas 双视图显示纵切

- **起点**：继续自 `68a4f1be5a6ad35833acc1acc37a47592c75296b`，位于 `nightcreek/plane-macos-baseline`；本地 `main@3797e27d066ef0abc219182b2ca1fe6b587fed8b` 未变。工作范围为已有 Geometry 快照到只读 Canvas point/circle presentation 的组合 adapter 与两个独立 view 投影，不接产品菜单/鼠标编辑。
- **Canvas 实现**：新增平台无关 `CanvasGeometryPresentation`、point/circle source 与 display-instance 身份、`CanvasDisplayAccuracy`、viewport projection 和 projected shape。正圆投影保留 Binary64 数值估计和可选误差界；非等比例视口投影为 renderer 用椭圆半径。零半径只产生 point marker；不可显示对象以 diagnostic code 传递，不伪造坐标。CoreGraphics 新增只读点/圆 renderer。
- **Plane adapter**：新增 `PlaneGeometryCanvasProjection.makePresentation`。一次 Geometry content 可按不同 `CanvasViewConfigurationBasis`、viewport 与宿主提供的 display instance IDs 分别生成两份 presentation；相同 C 的源 Entity 保持相同，V1/V2 的 display instance 分别保留。点坐标只作精确源到 Binary64 的显示投影；圆半径经既有 `RealScalarEvaluator` 数值求值并标记 estimate、当前无认证误差界。missing-reference、unknown、undefined、unsupported、预算与数值失败分开编码为 presentation diagnostic。
- **验证**：Canvas 全量测试通过（Core 18、Apple/CoreGraphics 7）；PlaneFeature 全量 `swift test --no-parallel` 通过（Core 73、Apple 57）；单独 Geometry→Canvas adapter 2 项测试通过，覆盖正圆 sqrt(2)、双 view identity、零半径与失联差异。正式 `eMathica/eMathica.xcodeproj`、`eMathica` Scheme/Target、Release、macOS arm64、`CODE_SIGNING_ALLOWED=NO` 构建退出码 0；Bundle ID `eMathica.eMathica`，可执行 SHA-256 `0f62e9731b149fc5dad3f9dc513300e20a9c570a3002200ecfd23762c3150f71`。`git diff --check` 通过；本轮没有启动或操作该 App。
- **已验证**：CanvasCore/Apple 可承接 Plane 给出的点圆只读表示，保持源身份与 display instance 分离，按每视图的 viewport 独立投影。包测试不等于产品窗口或像素验收证据。
- **未验证/剩余**：没有将 presentation 挂入正式 Plane SwiftUI frame、没有菜单/toolbar 创建 A/B/C、没有双 Canvas 产品布局或共享提交事务，也没有真实窗口呈现/帧回执、命中、拖动、取消、撤销产品闭环、近似点坐标 ADR/codec 或文件保存重开。下一纵切接 A/B/C 与至少两个 display instance 的文档侧原子作者状态，再将两视图 presentation 接入正式 Plane 窗口；屏幕拖动仍不得把像素直接写成 `ExactNumber`。

## 2026-11-24 · 阶段一正式基线复核

- **源码身份**：本地正式 `main@3797e27d066ef0abc219182b2ca1fe6b587fed8b`；主线工作树只有既存未跟踪周报 `2026-W45.md`、`2026-W46.md`、`2026-W47.md`，本轮未修改。复核开始时，开发工作树 `nightcreek/plane-macos-baseline@cafc91912cdd326673a183b79ea63325added784` 干净，相对 `main` 仅前进三项阶段四提交。
- **正式 Release 构建**：主线 `eMathica/eMathica.xcodeproj` 的 `eMathica` Target/Scheme，Release，macOS 27.2 arm64，部署目标 14.0，`CODE_SIGNING_ALLOWED=NO`；构建成功。Bundle ID `eMathica.eMathica`；隔离产物 `/tmp/emathica-plane-stage1-main-3797e27/Build/Products/Release/eMathica.app` 的 arm64 可执行 SHA-256 为 `41d4fb9e881aa8a9f71fcb9dfe312966976fa9eaf4dbc6c22365114668393eb7`。
- **真实窗口复核**：以该隔离 Release 路径启动。CUA 观察到首页的 Data/Plane/Space/Plugins 入口，进入 Plane 后默认 `x²` 曲线和网格正常显示；打开公式编辑器可见当前公式、数学键盘、取消/确认按钮，取消后回到已提交 `x²`。文件菜单提供打开、保存、恢复入口。此轮未写入或打开作品文件。用户另确认当前 Xcode 打开的版本正确、成功、可用；Xcode 的项目路径是主线工作树，屏幕验收未声称绑定到本轮二进制 SHA。
- **自动化测试**：Release 定向 `testPlaneWorkspaceEditsAndReopens` 在测试方法启动前以 `Unable to resolve Swift module dependency to a compatible module: 'eMathica'` 失败，实际运行数为 0。改用 Debug 配置重试后，XCTest Runner 存活超过 4 分钟但目标 App 未启动、测试会话无进展；中断后退出码 75，未运行测试方法。不得将其记为 Plane 断言失败或通过。
- **基线缺口**：主线源码确认几何菜单中的“点构建/圆构建”仍 disabled，阶段四产品接线未完成；已有保存文件入口，但本次没有验证真实文件往返。此前 11 月 23 日窗口清单与本次用户验收合并作为阶段一与阶段三的窗口证据；没有新增函数缺陷复现。
- **清理**：隔离 Release App 已退出，精确构建/Runner 路径均无残留进程；本轮独立 DerivedData 随后清理。XCTest 启动失败与无进展证据保存在本开发记录中。主线未改。

## 2026-11-24 · 阶段四双视图投影原子入口

- **起点**：阶段一复核提交 `5e93d4eeaf7b2e53e6956a27937057c977d23323`；工作分支 `nightcreek/plane-macos-baseline`，本地 `main@3797e27d066ef0abc219182b2ca1fe6b587fed8b` 未前移。
- **实现**：`PlaneGeometryCanvasProjection.makeTwoViewPresentation` 现在从同一份 Geometry content 与修订构造一对 view-specific Canvas presentations。请求要求两个不同的 view identity、精确匹配来源对象的 display-instance 映射，并拒绝跨视图复用 display identity。任一请求无效或投影失败时整体抛错，不返回单视图半组结果。原单视图 API 保留给独立投影调用。
- **测试**：双视图投影用例检查同一 C 来源与 revision、不同 view basis 和 display identity、sqrt(2) 显示估值；新增用例检查共享 view identity 和重复 display identity 均拒绝。定向 `PlaneGeometryCanvasProjectionTests` 3 项通过；PlaneFeature 全量 `--no-parallel` 通过，Core 74 项、Apple 57 项。
- **App 构建**：`eMathica/eMathica.xcodeproj`，`eMathica` Target/Scheme，Release，macOS arm64，`CODE_SIGNING_ALLOWED=NO`，隔离 DerivedData `/tmp/emathica-plane-stage4-two-view`；构建成功。Bundle ID `eMathica.eMathica`，可执行 SHA-256 `d4b42b5052ee2cbd727eba6c3b0a78389ddb859b527223accc6e12515e88e7a5`。构建只确认链接与宿主编译；该投影仍未接入 SwiftUI，因此未将本二进制作为几何 UI 实窗验收。
- **剩余契约边界**：Canvas display identity/config 应和 A/B/C 在同一 Plane/Document revision 保存。当前 `GeometryAdmissionSession.addObjects` 只提交 Geometry 并保留 opaque partitions；D04 的 `knownAffected`/`impactUnknown` 规则也不允许 Geometry session 改写其 opaque 依赖项。不能将 view 状态伪称独立，也不能绕过 admission 分拆提交。下一步在 Plane/Document 宿主明确双 typed-partition candidate 与受影响分区共同写入的事务，再接正式工作区工具和文件往返。屏幕坐标到近似数学坐标仍未实现。
- **状态**：`git diff --check` 通过；隔离构建产物清理后提交本次源码、测试与开发记录。没有修改或合并 `main`。

## 2026-11-24 · 阶段四复合几何文档历史与 Xcode 版本验收

- **人工验收**：用户确认当前 Xcode 打开的版本“验收完成，都正确且成功/可用”。据此将当前 Xcode 版本的人工验收记为通过，并关闭之前提出的窄窗口、滚轮/触控板平移与缩放观察清单。该确认没有提供构建 SHA、Target/Scheme、配置、平台或工作树身份，因此不把它绑定到本轮包测试或此前 Release 产物。
- **实现**：新增 `PlaneGeometryDocumentContent`，将 `GeometryContent<EntityID>` 与两份各自独立的 `PlaneGeometryCanvasViewRequest` 组合为一个不可变、可验证内容值；要求两个视图身份不同、每个几何对象在两个视图均有且仅有显示身份，并防止视图内或跨视图重复 display identity。新增 `PlaneGeometryDocumentSession`，通过单个 `DocumentHistory` revision 原子提交中心/穿点圆 A/B/C 及两份 view bindings；撤销/重做恢复完整内容。Geometry 对象仍通过 `GeometryContent.adding` 的语义校验创建，坐标仍为精确数学输入，不接受像素坐标。
- **测试**：新增两个 Core 测试，验证 A/B/C 和双视图绑定同 revision 提交、整体撤销/重做，以及无效 display identity 不产生部分提交。定向测试 2 项通过；`swift test --package-path 02-Packages/PlaneFeature --no-parallel` 全量通过。
- **边界**：这是 PlaneFeature 内的复合作者值和内存历史，不是 Document 的正式多 typed-partition admission 或产品 archive codec。尚未接入正式 macOS Plane 菜单/工具栏、Canvas SwiftUI 两视图、产品撤销/保存/重开；不得把 Xcode 当前版本的人工验收误称为本次新实现的 UI 验收。正式 Document 跨分区事务契约仍需解决后再接正式作品保存。
- **工作树**：基于 `nightcreek/plane-macos-baseline` 继续；本地 `main@3797e27d066ef0abc219182b2ca1fe6b587fed8b` 未改。本次源码和开发记录待提交，不合并、不更新 `main`。

## 2026-11-24 · 阶段四几何与双视图分区编解码

- **实现**：新增 `PlaneGeometryDocumentArchiveCodec`。Geometry 分区直接委托 `GeometryPartitionCodec`，Plane view 单独使用版本 1 的 `plane.geometry-views` 分区，保存两个 Canvas view identity/revision、各自 viewport 和按 Geometry Entity 键控的 point/circle display identity。解码组装 `PlaneGeometryDocumentContent` 前执行分区种类/数量、view payload 上限、viewport 有限范围、两 view identity、对象覆盖和 display identity 唯一性校验；缺分区、未知分区、重复分区或畸形候选会拒绝，不静默丢失。`PlaneGeometryDocumentSession(restoring:)` 将通过领域校验的快照安装为新的 history runtime。
- **测试**：6 项 Geometry document session 测试通过，覆盖一次提交与撤销/重做、无效身份无部分提交、精确 A/B/C 与两个 view identity/display identity 往返、缺分区、未知分区和已知分区中的未知字段拒绝。PlaneFeature 全量 `swift test --no-parallel` 通过；最终严格 schema 实现后再次运行的定向 6 项也通过。
- **正式宿主构建**：`eMathica/eMathica.xcodeproj`，`eMathica` Target/Scheme，Release，macOS universal (`arm64 x86_64`)，`CODE_SIGNING_ALLOWED=NO`，DerivedData `/tmp/emathica-plane-stage4-archive-codec`；最终源码构建成功。Bundle ID `eMathica.eMathica`，executable SHA-256 `aecc7d9d093798deb52f654c2202a6779815dca73b1c456a2605fec86d27d5f1`。仅为编译/链接证据，本次未启动或操作该构建窗口。
- **边界与下一步**：该 codec 只负责 Plane/Geometry 两种领域 payload 与重开候选，不是完整 `.emathica` 产品发布管线，也没有在 `GeometryArchiveAdmission` 中登记 `plane.geometry-views` 的 relationship/required-partition 证明。尚未接正式 Plane 工具入口、双 Canvas 展示/命中、App 级跨分区 admission、产品文件往返或近似坐标。下一纵切须把 view partition 与 Geometry 的引用关系纳入宿主 admission 原子更新，再实现正式 App 双视图场景，不能因本包 codec 往返就标记阶段四完成。
- **状态**：`main@3797e27d066ef0abc219182b2ca1fe6b587fed8b` 仍为祖先且未修改；实现、测试和进度记录待在当前隔离分支提交。

## 2026-11-24 · 阶段四：跨分区 admission 原子候选

- **用户验收记录**：用户确认当前 Xcode 打开的版本正确且可用。该人工验收只对应当时打开的版本；本节后续代码不包含在该确认中。用户已完成前一轮要求的窄窗口及滚轮/触控板观察，因此关闭该人工观察清单；不外推为本轮新源码的实窗验收。
- **实现**：新增 `PlaneGeometryDocumentArchiveAdmission` 与 `PlaneGeometryDocumentArchiveSession`，将 Geometry 定义、`plane.geometry-views` 双视图绑定和 Geometry admission manifest 组合为一个打开候选及一个 Document history。创建 A/B/C 圆时先在候选 session 中校验，再同时编码三分区；只有跨分区 admission 接受完整写集合后才发布。拒绝 unknown relationship、必需未知分区及会重绑既有 missing-reference Entity 身份的候选；保留可选未知分区字节。
- **Persistence 能力**：新增向后兼容的多目标 admission evaluator。`knownAffected` 仅在完整 required partition 集合均属于 typed 写目标、且修改分区都在目标集合时可编辑；`impactUnknown` 仍拒绝。原单目标 API 保持原有约束。
- **验证**：PlaneFeature 全量 57 项通过；Persistence 全量测试通过（含 17 项 Persistence core 与 7 项 DurableFilePublisher，archive tests 亦通过）。新增 3 项 Plane admission 测试覆盖原子更新、opaque preservation/required unsupported 及 unknown-impact 无副作用拒绝。`git diff --check` 通过。
- **正式宿主构建**：`eMathica` Target/Scheme，Release，generic macOS，构建成功，universal `arm64 x86_64`；Bundle ID `eMathica.eMathica`，executable SHA-256 `7c34d27eb194bfbf0556de8d78396b074db8f5356dcd0beada067cb8f643a9be`。该产物只验证编译/链接，没有启动真实窗口；Xcode 构建出现 MathKeyboard 中不可达 `default` 分支的既有 warning。
- **尚未完成**：本轮尚未接正式 Plane 产品入口、真实双 Canvas、鼠标命中/拖动、近似坐标作者契约或产品文件发布—独立进程重开链路；没有基于本轮新源码的真实窗口验收。

## 2026-11-24 · 阶段四：正式工作区精确点圆双视图入口

- **实现**：正式 Plane 几何工具菜单现在打开 `PlaneGeometryWorkspaceView`。该首片以精确整数坐标创建自由点 A、过点 B 与引用 A/B 的圆 C；用现有 Geometry document session 一次提交，并将各自独立的 display-instance 映射投影到两个 Canvas。提供几何事务撤销。Canvas 只绘制 Plane 提供的 `CanvasGeometryPresentation`，不计算圆定义或半径。
- **验证**：PlaneFeature 全量 57 项通过。正式 `eMathica` Target/Scheme，Release，generic macOS build 成功，universal `arm64 x86_64`，Bundle ID `eMathica.eMathica`，executable SHA-256 `a667bc900a265e191fd95434e5c072836220346f6002161ac4cb78dfd86de308`。CUA 实窗从该 DerivedData Release 路径启动（PID 74227）：进入 Plane → 几何菜单 → 面板；以默认 A=(0,0)、B=(3,4) 构建后，轴心与 B 点、对应圆同时显示于两视图；撤销后两视图均为空。真实窗口验收仅覆盖此精确构建与上述流程。
- **边界**：面板目前支持一个 A/B/C 首片和整数精确输入；点选/拖动命中、多个对象列表、视口平移缩放独立性、近似坐标输入及几何内容纳入 Plane 文件保存/打开/恢复尚未实现。该几何 session 当前由面板持有，关闭面板即丢弃；因此不得表述为已完成产品持久化。通用 admission 跨分区候选已在前一提交实现，但此 UI 尚未接入其 archive session。

## 2026-11-24 · 阶段四：Geometry 进入作品保存与磁盘重开

- **实现**：`PlaneWorkspaceArchive` v1 增加可选 `geometryDocumentID`、`geometryRevision` 和 Geometry/Plane-view/admission 三个 partition 的 wire fields。新文件保存 Geometry admission session 当前已验证的快照；Open/恢复先由 `PlaneGeometryDocumentArchiveAdmission` 解码并 admission，再替换当前曲线工作区及 Geometry session。旧版未包含几何字段的 v1 JSON 仍能解码，并创建空 Geometry 工作区。geometry session 重开后 history 是新基线，撤销按钮现在按真实 `canUndo` 栈状态控制，而不以 revision 数值猜测。
- **包级验证**：PlaneFeature 全量 **58 项**通过；定向 `PlaneFormalWorkspaceTests.archiveRoundTripPreservesGeometryAndOlderArchiveOpensEmptyGeometry` 复跑通过。用例检查三个分区 JSON roundtrip 后恢复 A/B/C 与双 view，重开没有 undo history，并移除几何字段模拟旧 v1 文件解码后得到空 Geometry。Plane admission 用例也验证 create→undo→redo 的 manifest 引用与 archived revision 一致。
- **正式宿主构建**：`eMathica` Target/Scheme，Release，generic macOS，universal `arm64 x86_64`，构建通过；Bundle ID `eMathica.eMathica`，最终可执行 SHA-256 `6e8526bfd30911f73ad9201c813dd5150f47727d1e553fb30faa1b350dd47de9`。
- **真实窗口证据**：DerivedData Release `f4d4c88c…d644ba` 实例 PID 80051 保存 `/tmp/eMathica-Plane-geometry-roundtrip.json`；JSON 有 `geometry`、`plane.geometry-views`、`compatibility.admission` 分区。随后在同一实例使用 Open 面板从磁盘加载，重新打开 Geometry 面板后 A/B/C 及双 view 圆均显示。该临时文件已删除，PID 80051 已退出。最终修正后的 Release SHA `6e8526bf…dd47de9` 另行启动（PID 83614），实窗确认创建后 Undo 可用，撤销后变为禁用且两个 view 同时清空；PID 已退出。自动化还确认 archive reopen 的新 history 基线不能撤销。
- **尚未完成**：Geometry 仍只支持一个 A/B/C 首片和整数精确输入；几何状态尚未进入 Plane 左侧对象清单/主绘图 Canvas，点选与拖动、多个构造、近似输入、独立双视图的平移缩放，以及崩溃安全文件发布/跨进程产品验收仍待推进。另，当前文件归档是现有 Plane JSON 的兼容扩展，不等于已完成通用 `.emathica` 产品容器。

## 2026-11-24 · 阶段四：双视图独立相机与文档历史

- **实现**：Geometry Workspace 为两个 view 分别提供缩小、放大、重置、拖动平移及捏合缩放。相机手势以 `PlaneViewportConfiguration` 生成新配置；拖动/捏合期间只显示预览，手势结束后作为一次 Document history 更新提交。几何数学定义和另一个 view 的状态保持不变。Undo/Redo 控件反映 archive session 的实际历史状态。相机设置进入 `plane.geometry-views` 分区，与 Geometry 和 admission manifest 在同一 archive candidate 中更新。
- **实现验证**：`PlaneGeometryDocumentSession.updateViews` 与 `PlaneGeometryDocumentArchiveSession.updateViews` 检查 view 身份、保留几何内容，并在变更时提交单一 history revision；无变化不会制造历史项。新增测试验证只改第一视图、第二视图不变、archive admission 一致，以及 undo/redo 可恢复相机设置。PlaneFeature 全量 58 项通过；`git diff --check` 通过。
- **正式宿主构建**：`eMathica/eMathica.xcodeproj`，`eMathica` Target/Scheme，Release，generic macOS，universal `arm64 x86_64`，构建成功；Bundle ID `eMathica.eMathica`，实窗观察所用可执行 SHA-256 `c3008bc65b82089e993409cf182409edeeddd7d88b01ed75a76c1e04720220dd`。修正缩放预览偏移变换后再次构建成功，最新可执行 SHA-256 `f43c02e8cc7086bacab529c46e39f8ea7e5a2eb383f8360763baee4dad218c3b`；该次重建仅有构建验证，没有启动实窗。
- **隔离 Release 实窗观察**：以该 Release 产物启动 Plane Geometry 面板，创建默认 A=(0,0)、B=(3,4)、C 圆。放大视图 1 后观察到左侧圆放大裁切，右侧圆保持原比例；拖动视图 1 后左侧对象相对网格移动，右侧不变。该操作由本轮隔离 Release 窗口观察，不等同于用户对 Xcode 当前版本的验收。用户已明确确认其当前 Xcode 打开的版本验收完成、正确、成功且可用；该人工验收按用户报告记录，但未提供可绑定本轮新 Release 的 SHA/配置身份。
- **范围限制**：本轮未声称用户已验收本次新 Release；当前 gesture 实窗证据覆盖视图 1 的独立缩放和平移，不覆盖双指触控板、窄窗口布局、捏合缩放或所有边界交互。几何仍只支持单个 A/B/C 与精确整数输入；像素拖动只改变相机，不会反写近似点坐标。独立视图完整验收和正式文件格式/崩溃安全发布验证仍未完成。
- **工作树**：分支 `nightcreek/plane-macos-baseline`，基于 `c7ed88ef26e9f409492bfc26bc2576b4cbdef500`；本轮源码、测试与文档改动尚未提交，`main` 未修改或集成。

## 2026-11-24 · 阶段四：精确点坐标编辑与 Canvas 刷新

- **实现**：`GeometryContent.updatingPoint` 以 exact `FreePointDefinition` 替换现存平面点坐标，保留点身份、标签、圆定义和引用。Plane document session 将点更新与几何内容、双视图共同形成一次 Document history revision；archive session 在同一候选中重编码 Geometry、views 和 admission manifest，并做完整重新准入。几何面板支持更新 A/B 坐标，输入整数或分数（`p/q`）；撤销/重做后把输入字段重载为当前文档值。Canvas surface 以文档 revision 为 view identity，确保坐标编辑、undo/redo 后两幅 Canvas 都重建并重投影。
- **自动验证**：Geometry 全量 28 个纯 Geometry 测试与 20 个 GeometryPersistence 测试通过；PlaneFeature 全量 58 个测试通过。新增用例覆盖点 identity/label 保留、C 引用保持、(0,0)→(3,4) 的半径 5 移至 (6,8) 半径 10，document archive 版本更新与 undo/redo 后重新求值。`git diff --check` 通过。
- **正式宿主构建**：`eMathica/eMathica.xcodeproj`，`eMathica` Target/Scheme，Release，generic macOS，universal `arm64 x86_64`，Bundle ID `eMathica.eMathica`；构建成功，可执行 SHA-256 `f96410dcbc27543ed1e3399f8730cb80246c82ef16c92a994cd6c6fa4180164e`。
- **隔离 Release 实窗验证**：进入 Plane 几何工作区并创建 A/B/C；把 B 改为 `(4,3)`，两个视图的点及圆同步更新；把 A 改为精确有理坐标 `(1/2,1/2)`，两视图再次更新并显示偏移后的圆心与圆周。对 A 执行撤销，输入字段恢复为 `(0,0)`；重做后恢复为 `(1/2,1/2)`，对应几何再次重绘。再将作品保存至 `/private/tmp/eMathica-Plane-point-edit-test.json`，用正式 Open 面板重新打开；几何编辑器恢复出 A=`(1/2,1/2)`、B=`(4,3)`，两视图的圆、中心与穿点均正确显示。复核 JSON 中 Geometry v2 的 exact numerator/denominator 与原 Entity 引用均保留；临时作品已删除，测试 App 已退出。实窗证据仅绑定上述隔离 Release SHA，不外推为用户验收的 Xcode 版本。
- **缺陷修复**：首次实窗验证发现 `Canvas` 对几何内容 revision 没有可靠刷新，导致旧点圆画面残留；为 surface 增加基于文档 revision 的 identity 后，复测看到两视图一致重绘。另修复 undo/redo 后坐标输入仍保留编辑前文本的问题。
- **未验证/剩余**：此纵切只支持精确整数/有理分数，不是近似坐标。未验证鼠标命中/拖点、触控板捏合、窄窗口布局、多构造对象及用户确认的 Xcode 构建身份。正式产品文件格式的独立进程重开与崩溃安全发布仍在后续范围。
- **工作树**：当前分支 `nightcreek/plane-macos-baseline`，从 `79fe8cf62a3aca7ee48ccd973d31483d462e9a36` 继续；本轮源码、测试和进度文档待提交，`main` 未修改或集成。

## 2026-11-24 · 阶段四：近似坐标、未知分类及估计预览

- **Geometry 领域接口**：新增 `GeometryPointDefinition.exact/approximate` 与 `ApproximatePlanarCoordinate`。近似坐标要求有限 Binary64 代表值，并记录来源、Cartesian 坐标解释、未知/有限非负误差界和稳定局部 UUID 槽。GeometryContent 拒绝非有限输入、负/非有限误差界及重复局部槽；几何 copy 为复制点重新分配槽；对近似点做坐标更新可保留既有槽。稳定槽不是 Document Entity，也不形成几何外部依赖。
- **求值与显示边界**：Geometry 继续只依赖 MathSemantics，新增 `GeometryScalarEvaluationCapability`，由 Plane 私有 adapter 调用 `RealScalarEvaluator`。Geometry 根据 A/B 表达式和稳定槽绑定取得 `ApproximateCirclePreview`；该数值只供预览，CircleSemanticState 仍为 `classificationUnknown`。相同代表值或估计得到零半径都不能提升为 exact zero/positive 结论；Canvas 几何点与预览圆均标记 `numericalEstimate(absoluteErrorBound: nil)`。没有正的有限 preview 值时不给圆周预览。
- **Plane 作者输入**：几何工作区增加“精确/近似”坐标模式。精确模式只收整数/有理数；近似模式只收有限十进制 Double，误差默认为 unknown。近似值可以创建/更新 A/B，复用 Geometry/Document 一次 history transaction 和 archive admission。已有近似点重开后自动选择近似模式；字段编辑保持原有局部槽。当前尚未启用指针拖点。
- **持久化**：GeometryPartitionCodec 写 v3 点坐标类型并读 legacy v1/v2 精确格式；v3 严格校验坐标对象字段、来源、解释、有限代表值及误差；保留 exact rational 编码不变。Plane archive integration test 覆盖近似坐标通过两分区 codec 往返。
- **自动验证**：Geometry 31 项 + GeometryPersistence 22 项通过（53）；PlaneFeature 58 项通过。新增断言覆盖 exact/approx equality policy、unknown error、非有限和错误界拒绝、数值圆预览不升级状态、v3 evidence/local slot 往返、旧 v1/v2 解码、Plane archive encode/decode，以及 approximate point update 的单次 revision、archive publish、undo/redo。
- **用户实窗验收**：用户明确确认当前 Xcode 打开的版本“验收完成，都正确且成功/可用”。用户同时确认前序要求的窄窗口、滚轮/触控板平移与缩放体验正确可用，因此关闭对应人工验收项。该确认是独立的用户验收证据；未提供 Git SHA、Worktree、Target/Scheme、配置或平台信息，不将其冒记为本轮隔离 Release 产物或本工作树近似坐标源码的特定构建证据。
- **正式 App 与实窗**：本轮近似坐标改动已通过 Geometry 31 项、GeometryPersistence 22 项及 PlaneFeature 58 项包测试。正式构建为 `eMathica/eMathica.xcodeproj` 的 `eMathica` Target/Scheme，Release，generic macOS，`CODE_SIGNING_ALLOWED=NO`，DerivedData `/tmp/emathica-plane-approximate-coordinates`；构建成功，universal arm64/x86_64，Bundle ID `eMathica.eMathica`，可执行 SHA-256 `38852db278d8a3a3d34c74e3ee18bd658a0d91f0d4af2df4401020500809ade2`。在 macOS 27.2 arm64 真实窗口中打开该隔离 Release，进入 Plane 几何面板，选择近似模式并创建 A/B/C；界面显示“误差未知”，状态说明圆仅按代表值预览且分类保持未知，双视图均显示圆和点。将 Aₓ 更新为 1.25 后，两视图同步移动；撤销恢复 Aₓ=0，重做恢复 1.25。随后通过正式保存面板写入 `/tmp/eMathica-Plane-approx-release-acceptance.eMathica.json`，Archive 含 Geometry v3、`plane.geometry-views` 与 admission record；经正式 Open 面板重新打开后，近似模式、Aₓ=1.25 和双视图预览恢复。测试文件已删除，PID 13526 的隔离 Release 已退出；用户 Xcode Debug 进程 PID 13566 未触碰。
- **未完成及风险**：误差输入目前只支持 unknown；known bound 可由 API/archive 承载但 UI 未提供误差界编辑。Binary64 半径估值误差不传播，预览因此报告 unknown error。鼠标命中与拖动、屏幕到 Plane 坐标映射、pointer cancel rollback、多个构造对象、崩溃安全发布仍未验证。用户已确认当前 Xcode 打开的版本以及窄窗口、滚轮/触控板平移缩放验收通过；此项人工验收不提供 SHA/配置，不替代上述隔离 Release 证据。D05 状态仍严格限定为 exact-rational 过点圆纵切，近似接口测试不扩大已验证范围或冻结公共 API。
- **工作树与集成**：实现提交 `b9f0d8c7350dd136f8fe77eb39e88df7d67bd18b`（`feat(plane): add approximate geometry coordinates`），位于 `nightcreek/plane-macos-baseline`。该分支从本轮起点 `2323cf0b5d73b035bfb6203a3713fdba2a737f5f` 继续；本轮结束时工作树干净，`main`=`3797e27d066ef0abc219182b2ca1fe6b587fed8b` 仍为祖先，尚未合并或推送。

## 2026-11-24 · 阶段一：当前主线 Release 基线复核

- **源码与构建身份**：从未修改的本地 `main@3797e27d066ef0abc219182b2ca1fe6b587fed8b` 构建；`eMathica/eMathica.xcodeproj`，`eMathica` Target/Scheme，Release，`CODE_SIGNING_ALLOWED=NO`，macOS 27.2 arm64（universal arm64/x86_64），Bundle ID `eMathica.eMathica`。DerivedData `/tmp/emathica-plane-phase1-main-derived`，可执行 SHA-256 `c7787f73b309a5481325047544e6f52910556f8c226cd2626c6ee7519a29f700`。最终增量 `xcodebuild ... build -quiet` 退出码 0；有通用 destination 元数据提示及既有 MathKeyboard unreachable-default warning。
- **实窗结果**：从首页进入 Plane，默认 `x²` 与网格显示；打开公式编辑并输入 `x`，观察到草稿直线与淡化的已提交抛物线并存，取消后恢复 `x²`。新增第二条显函数后分别打开第一/第二条编辑入口，确认条目切换；退出至首页再进入后恢复默认单曲线会话。符合阶段一核心路径预期，未发现新函数工作区缺陷。
- **边界**：此次没有测试文件写入/打开、参数/极坐标曲线、采样边界故障、窄窗或触控板。原基线报告中保存草稿处置、返回离场协议、几何入口禁用等问题及后续阶段归属仍然有效；本轮未改主线工作树里三份未跟踪周报。
- **清理与结果**：隔离 Release 实例已退出，未触碰用户 Xcode Debug 进程 PID 13566；独立 DerivedData 保留用于精确 SHA 复核。阶段一继续判定通过，详见[当前主线 Release 复核记录](../../03-Validation/Plane-macOS-Baseline-2026-11-23.md)。

## 2026-11-24 · 阶段四：屏幕拖动 B 点

- **用户验收结论**：用户确认当前 Xcode 打开的版本已完成验收，行为正确且可用。此为用户对其当前运行版本的直接验收报告；本轮未取得该版本的 Git SHA、Target/Scheme 和构建配置，因此不将这项确认绑定到下面隔离 Release 的二进制身份。用户先前要求复核的窄窗口与真实滚轮/触控板操作亦已由用户确认通过。
- **实现**：Plane 几何画布在当前帧投影命中 B 点（12 个视口逻辑点半径），并携带源文档 revision 与视图配置 basis。拖动预览只替换临时几何显示；屏幕位置经 viewport unproject 成 `.screenDrag` 近似坐标，误差界未知。松手前重新校验命中点、角色和视图 basis，之后仅提交一次 Document 更新。取消路径在 GestureState 结束而未提交时清掉预览；物理设备中断取消仍未实测。
- **包级验证**：PlaneFeature SwiftPM 全量 58 项测试通过，包含命中容差/视口与有限值拒绝、屏幕坐标映射及近似局部槽保留；`git diff --check` 通过。
- **正式 App 与实窗**：使用 `eMathica/eMathica.xcodeproj`、`eMathica` Target/Scheme、Release、macOS generic 构建，universal arm64/x86_64，Bundle ID `eMathica.eMathica`；可执行文件 SHA-256 `737970baab5c3974645c3ad7bab97af15cbfe0a31988a51e6e29a793d5625795`。真实窗口中创建精确 A=(0,0)、B=(3,4)、C 后拖动 B；字段更新为近似 (1.3888888888888884, 2.5)，两个 Canvas 同步显示同一新圆。Undo 恢复 (3,4)，Redo 恢复近似坐标。拖动画布空白区域只更新视图 1 相机，B 坐标保持不变。退出了本轮隔离 Release 实例；用户 Xcode 进程未触碰。
- **剩余范围**：本轮未以物理指针中断来触发取消；当前命中半径与高对比度/放大显示下的点选性还需可访问性复核。多构造对象、known uncertainty 编辑/传播、完整跨进程产品文件重开和崩溃安全发布仍未完成。实现及测试当前在 `nightcreek/plane-macos-baseline`，尚未提交、未集成 `main`。

## 2026-11-24 · 阶段四：删除被引用的 B 点

- **领域与文档事务**：复用 `GeometryContent.removingPoint` 保留 C 的原始 A/B EntityID 引用；Plane `PlaneGeometryDocumentSession.removePoint` 同一历史 revision 同步移除两个 Canvas 的 B display identity 并递增视图配置依据。Archive session 通过现有三分区编解码/admission 原子更新。Admission manifest 现在保留圆定义依赖的 EntityID，即使被引用点已删除；相同旧 ID 不能被后续构造重新绑定。
- **产品行为**：几何面板增加“删除 B”。删除后两个视图仍保留 A 和 C 的对象关系，状态提示“B 已删除 · C 引用失联”，B 的更新/删除控件隐藏；Undo 恢复 B、圆和显示实例。C 的圆周在缺少过点时不绘制，Canvas 保持 unavailable / `missingReference` 诊断，不生成替代点或圆。
- **自动验证**：PlaneFeature 全量 SwiftPM 回归通过：93 项 Core + 58 项 Apple；新增 admission 集成测试覆盖删除、失联状态、manifest 引用保存、拒绝相同 EntityID 重绑、undo/redo、archive publication 与重新打开后的诊断。`git diff --check` 通过。
- **正式 App 与实窗**：`eMathica/eMathica.xcodeproj`，`eMathica` Target/Scheme，Release，`CODE_SIGNING_ALLOWED=NO`，macOS 27.2 arm64，universal arm64/x86_64，Bundle ID `eMathica.eMathica`。可执行文件 SHA-256 `f5c7e2633c8d2721ab306ac211d7ba4e339a19142e370dd1920bf648a0cae40d`。真实窗口创建默认精确 A/B/C 并删除 B，AX 状态确认失联提示和两个视图仍挂载；Undo 后 B 坐标和更新/删除控件恢复。随后在删除状态经产品 Save panel 写出 `/tmp/Plane-delete-reference-roundtrip.json`，退出隔离 App，再从产品 Open panel 选择归档并重新进入几何工作区；真实窗口仍显示“B 已删除 · C 引用失联”，确认两个 Canvas view identity、C 及缺失 B 引用跨进程恢复。通过 JSON 检查还确认 geometry v3 payload 中只保留 A，而 C 的 `through` 和 admission manifest 继续保存原 B EntityID。临时 JSON 已删除，隔离 Release 进程已退出。
- **交付边界**：此轮完成了删除后保存、退出、打开的真实窗口往返；其他文件错误恢复路径不由此覆盖。多对象选择/删除、Circle 删除和物理 pointer cancel 仍未完成。实现与测试已提交到 `nightcreek/plane-macos-baseline`，未集成 `main`。

## 2026-11-24 · 阶段四：Escape 取消活动画布手势

- **实现**：几何面板收到 Escape 时，如果画布 DragGesture 活动，则标记该手势为取消、清掉 B 点/相机预览，并阻止手势结束回调提交；没有活动手势时仍按原有行为关闭面板。系统取消没有 `onEnded` 的情况继续由 GestureState 回到 nil 时清理候选。
- **验证**：PlaneFeature 全量 SwiftPM 回归通过（93 Core + 58 Apple）；`eMathica` Target/Scheme Release、generic macOS、`CODE_SIGNING_ALLOWED=NO` 构建成功，universal arm64/x86_64，Bundle ID `eMathica.eMathica`，SHA-256 `430f25c36dd4c3172aebd0d93aa082878ab671ebb3397d7ab10ec2e848978b57`。真实窗口确认普通 Escape 仍关闭几何面板。
- **取消验收边界**：尝试在 CUA 拖动命令期间并发发送 Escape；CUA 的拖动调用先完整结束并提交坐标，随后 Escape 才关闭面板。该操作没有证明事件是在活动 GestureState 内收到，因此不是取消通过。测试坐标已撤销，隔离 Release 已退出；物理鼠标/触控板中断仍需单独验收。
- **状态**：Escape 取消入口已提交到 `nightcreek/plane-macos-baseline`；未集成 `main`。下一步继续寻找能在指针按下期间注入取消的可靠真实输入路径，或推进独立未阻塞工作，同时保留此验收缺口。

## 2026-11-24 · 阶段四：删除点的坐标输入状态

- **实现**：B 点被删除且仍有未失效的几何工作区时，Bₓ/Bᵧ 输入框置为 disabled，保留其最后坐标作为只读上下文；“B 已删除 · C 引用失联”提示及圆的 missing-reference 状态继续显示。几何为空时坐标框仍可编辑，Undo 恢复 B 后更新/删除入口和字段编辑一并恢复。
- **自动验证**：PlaneFeature 全量测试重新构建并通过（93 Core + 58 Apple）；`git diff --check` 通过。
- **正式 App 与实窗**：`eMathica/eMathica.xcodeproj`、`eMathica` Target/Scheme、Release、`CODE_SIGNING_ALLOWED=NO`、macOS 27.2 arm64；universal arm64/x86_64，Bundle ID `eMathica.eMathica`。可执行 SHA-256 `b5688eaf5aeec49a3bb67b2d2575adde629cfcf590ba814e635c108fe7fd7340`。CUA 真实窗口确认初始坐标可编辑、删除 B 后 Bₓ/Bᵧ 为 disabled、Undo 后恢复 settable；测试 Release 已退出。
- **状态**：实现与本条记录待提交，未集成 `main`。拖动时真实 Escape 中断仍待验证。

## 2026-11-24 · 阶段四：精确圆退化状态诊断

- **用户验收基线**：用户确认当前 Xcode 打开的版本验收完成，所有检查项均正确、成功且可用。该结论按用户实际运行版本记录，不推定其 SHA 或构建配置，也不混同于下方隔离 Release 的代码证据。
- **实现**：更新点坐标后，几何工作区读取 Geometry 对圆 C 的领域求值状态，并在操作反馈中说明正半径已证明、A/B 重合导致零半径、引用失联、分类未知、坐标未定义或定义不支持。消息只展示 Geometry 状态，不以 Canvas 几何估算替代数学判定。
- **验证**：PlaneFeature 全量测试通过（93 Core + 58 Apple）。`eMathica` Target/Scheme，Release，macOS arm64 隔离构建成功；可执行文件 SHA-256 `93e2fd301321c295e6b5af9035d3f17f639a03683e1bda0ce36ffe9270ee2f11`。真实窗口在精确坐标下把 B 从 (3,4) 更新为 (0,0)，观察到“圆 C 因 A、B 重合退化为零半径点”；再恢复 B=(3,4)，观察到“圆 C 已证明为正半径圆”。该 Release 窗口已正常退出。
- **工作树**：实现与本条记录当前待提交，位于 `nightcreek/plane-macos-baseline`；`main` 未修改。用户 Xcode Debug 进程 PID 13566 仍在运行且未触碰。

## 2026-11-24 · 阶段四：视图级圆展示实例移除与恢复

- **设计边界**：开发方案步骤四明确要求移除单个 display instance 不删除 Geometry 对象。Geometry 继续持有圆 C 与稳定 EntityID；每个 Plane Canvas view 独立持有其展示映射。未改 Geometry 数学模型、archive schema 或圆的作者定义。
- **实现**：`PlaneGeometryDocumentContent` 与投影适配器现在允许每视图省略某些合法 Geometry 对象的 display-instance 映射，并拒绝映射到不存在的 Entity。缺少映射表示该对象在此视图不呈现；两个视图仍拒绝共享展示身份。正式几何工作区为每个 view 提供“移除本视图 C / 恢复本视图 C”；恢复时创建新的 display identity。已有 `updateViews` / Archive admission 事务负责 revision、history 与 view partition 发布。
- **自动验证**：PlaneFeature 全量 `swift test --no-parallel` 通过，Geometry/Plane Core 共 97 项、Apple 共 58 项。新增用例覆盖投影只在一个视图略去圆、Geometry 仍可求值、view history undo 恢复原展示身份、未知实体展示映射拒绝，以及视图级变更在 archive admission / reopen 后保留。`git diff --check` 通过。
- **正式 App 与实窗**：`eMathica/eMathica.xcodeproj`，`eMathica` Target/Scheme，Release，macOS arm64，`CODE_SIGNING_ALLOWED=NO`；构建成功，隔离产物可执行 SHA-256 `599b2a6ed0433cce03a16364a58230be610417969063d9de483dbc84adaceacf`。以最终构建的真实窗口在视图 1 隐藏 C 后显示 A/B、视图 2 仍显示圆；恢复 C 后进行了 undo/redo，确认显示状态与 Geometry 对象身份彼此独立。测试实例已退出；未触碰用户 Xcode Debug PID 13566。
- **取消验证边界**：同一 Release 的分步 CUA 操作仍无法在指针按下期间发送 Escape；拖动结束时坐标已提交，Escape 随后关闭面板。Undo 恢复 B=(3,4)。这不证明活动手势取消回滚，真实鼠标/触控板中断取消仍待验证。
- **状态**：代码、测试和本条记录待提交，位于 `nightcreek/plane-macos-baseline`；`main` 未修改。

## 2026-11-24 · 阶段四：近似坐标绝对误差上界作者输入

- **实现**：近似坐标作者输入支持为 Aₓ/Aᵧ/Bₓ/Bᵧ 分别填写绝对误差上界；空白保存为 `unknown`，有限非负数（包括显式零）保存为 `.absoluteBound`，负值、NaN/Infinity 和非有限代表值拒绝。加载几何后字段从 Geometry definition 恢复；修改点仍经既有文档事务更新，保留局部符号槽。圆的领域分类继续为 `classificationUnknown`，画布圆仅按代表值预览，不将坐标误差上界宣称为已传播的圆半径误差。
- **自动验证**：PlaneFeature 全量 SwiftPM 测试通过，99 项 Core + 58 项 Apple；新增输入校验及区分 unknown 与零上界的用例。产品 `PlaneWorkspaceArchive` 往返测试已覆盖混合已知/未知误差上界，定向测试通过。此前为本次产品 UI 源码构建的正式 `eMathica` Release：`eMathica/eMathica.xcodeproj`，`eMathica` Target/Scheme，Release，macOS arm64，`CODE_SIGNING_ALLOWED=NO`，可执行 SHA-256 `f1bb5eded32886f0c6f56d6758a1be05997d4406a7574f89dd2cc34289d517e3`；本轮后续改动仅涉及测试及文档，故该二进制与本轮 UI 源码一致。
- **实窗与用户验收**：隔离 Release 实窗中创建、修改 A/B 误差上界；字段在重绘后保留输入，撤销/重做分别恢复原/新值，状态明确上界输入完整而圆分类未知。用户另确认其当前 Xcode 打开的版本验收完成，全部正确、成功且可用，并确认先前所列窄窗口、真实滚轮、触控板平移/捏合观察无问题。该人工验收没有 Git SHA、Target/Scheme 或配置身份，按用户验收报告记录，不冒记为本轮隔离 Release 的身份。隔离测试应用已关闭，用户 Xcode 进程未触碰。
- **剩余范围与工作树**：尚无基于本轮新 Release SHA 的用户验收；不确定度向圆半径/分类传播、物理指针中断时 Escape rollback、多构造对象及崩溃安全产品文件发布仍待完成。代码和记录当前位于 `nightcreek/plane-macos-baseline`，尚未提交或集成 `main`。

## 2026-11-24 · 阶段四：多个点圆构造与按身份切换

- **契约与实现**：复用 `GeometryContent.adding`、`PlaneGeometryDocumentSession.createCenterThroughCircle` 与既有 admission/manifest 一次性更新，不再将产品工作区限制为单个圆。Plane 几何面板允许连续新增 A/B/C 构造；`selectedCircleID: EntityID?` 是 Feature 会话中的选择，不复制作者对象。坐标字段随所选圆重新加载；更新/删除 B 与圆状态检查都指向被选构造。两视图创建新对象时保留现有 display-instance 映射并追加新身份，视图 revision 使用溢出检查。Undo/redo 后若选择对象已不在当前快照，则恢复到有效圆身份。
- **自动验证**：新增 `multipleCircleConstructionsShareOneHistoryAndArchiveAdmission`，验证两组点/圆在两 view 映射和 manifest 引用中完整存在、Product archive admission publish/reopen 后保留、第二组撤销后第一组仍完整以及重做恢复。PlaneFeature 全量 SwiftPM 测试通过：100 Core + 58 Apple。`git diff --check` 通过。
- **正式 App 与实窗**：`eMathica/eMathica.xcodeproj`，`eMathica` Target/Scheme，Release，generic macOS，`CODE_SIGNING_ALLOWED=NO`，universal `arm64 x86_64`，Bundle ID `eMathica.eMathica`，可执行 SHA-256 `9ac68f65de23df31272d469320fd797d86040c34694465b5d8d2d5da7915d071`。隔离实窗先后创建两组不同坐标的 A/B/C；Picker 切换后字段分别恢复 `(0,0)/(3,4)` 与 `(1,1)/(4,5)`；编辑第二组 A 后 Undo 恢复其坐标。截图确认两圆及其点同时出现在两个 Canvas。随后通过产品 Save 写 `/tmp/Plane-multiconstruction-acceptance.json`，产品 Open 重新载入后再次验证两组选项及两组坐标可切换恢复。临时作品已移除，隔离 Release 进程已退出；用户 Xcode 进程未操作。该实窗往返在同一 App 进程执行；独立进程重开仍只由包级 archive 测试/既有单构造产品证据覆盖，本轮未声称多构造独立进程验收。
- **边界与工作树**：本轮未实现完整对象清单、按任意对象身份选择、构造组/级联删除、异步命中选择或物理指针中断 Escape rollback。多构造实现提交 `e0f4f884`（`feat(plane): support multiple circle constructions`），位于 `nightcreek/plane-macos-baseline`；从 `6c8f4ae388ef1bd021cd18523b5b6b6978c3629f` 起步，`main@3797e27d066ef0abc219182b2ca1fe6b587fed8b` 未修改。

## 2026-11-24 · 阶段四：删除所选圆并保留点对象

- **设计依据与事务**：复用 Geometry 已有 `GeometryContent.removingCircle` 契约，删除圆定义但保留其自由点及引用展示身份，不做隐式级联。Plane `PlaneGeometryDocumentSession.removeCircle` 将新 Geometry 与两视图移除的 circle display-instance 绑定写入同一历史 revision；`PlaneGeometryDocumentArchiveSession.removeCircle` 用既有 admission candidate 原子更新 Geometry、view payload 与 manifest。UI 菜单明确标为“删除所选圆（保留点）”；显示隐藏仍是单独的 view-local 操作。删除后若还有其它圆，选择与坐标字段切换到可用对象；若无圆，新增表单回到默认值。Undo 恢复原圆定义及两个 view 的展示身份。
- **自动验证**：新增 `circleDeletionPreservesPointsViewsAndArchiveHistory`，验证删除后原 A/B 点、两视图 point display identity 保留，circle geometry/display 映射移除，manifest 仅继续引用仍展示的点；archive reopen 一致，undo/redo 精确保留/恢复状态。PlaneFeature 全量 SwiftPM 测试通过：101 Core + 58 Apple。`git diff --check` 通过。
- **正式 App 与实窗**：`eMathica/eMathica.xcodeproj`，`eMathica` Target/Scheme，Release，generic macOS，`CODE_SIGNING_ALLOWED=NO`，universal `arm64 x86_64`，Bundle ID `eMathica.eMathica`。行为版可执行 SHA-256 `b54bf0692c96170039375769c3c5e112b9a251a2c725711899fd0ce17401bd24`；该实窗创建两组不同坐标的 A/B/C，删除当前选中的圆；两个 Canvas 均只剩另一圆，但四个独立 A/B 点标记仍在。AX 状态显示坐标切换到剩余圆，Undo 按钮启用；撤销后截图确认两个圆都恢复。最终 UI 文案版 Release SHA-256 `05f91a4a556ae46b9b55c15a1c0e991fc2d20e08544607f5df9f91bc5872c154`，基于同一实现只修正文案。其隔离真实窗口确认菜单显示“删除所选圆（保留点）”；未重新重复删除/撤销流程。用户确认当前 Xcode 打开版本验收完成、正确且可用，此为独立用户验收，未提供对应 SHA、Target/Scheme 或配置，不能将其身份归到上述隔离构建。测试作品没有保存为产品文件；隔离 Release 进程已清理，用户 Xcode 进程未操作。
- **未完成与工作树**：尚无独立 free point 对象清单/选择/直接编辑，也没有构造组级联删除；仍未验证物理指针中断 Escape rollback、数值误差传播和崩溃安全产品发布。代码和本记录待提交，位于 `nightcreek/plane-macos-baseline`，本轮起点为 `1680e05a09cd7f165e1ebc12c4bd326ab12dbc0e`，`main@3797e27d066ef0abc219182b2ca1fe6b587fed8b` 保持不变。

## 2026-11-24 · 阶段四：独立点对象选择、编辑与删除

- **设计依据与实现**：Plane 过去只能通过圆构造中的 A/B 字段间接改点；复用 Geometry 的稳定 `EntityID`、精确/近似坐标定义，以及删除点后保留依赖定义与失联引用的契约。在几何工作区增加点对象 Picker，当前列出 Geometry 中所有点并以坐标辅助辨认；按选中点身份提供直接坐标编辑及显式删除。删除同时移除两个 Canvas 的 point display binding，并通过 archive admission 更新 manifest 与 Geometry；undo/redo 仍由同一 Document history 管理。A/B 角色编辑与此点对象清单并存。
- **自动验证**：最终代码后的 `swift test --package-path 02-Packages/PlaneFeature --no-parallel` 通过；既有 `PlaneGeometryArchiveAdmissionTests` 覆盖点更新/删除、依赖圆引用保留、双视图映射、归档 admission、reopen、undo/redo。`git diff --check` 通过。该增量只改 Apple workspace UI 和选择协调，本轮未增写领域语义或持久化 schema。
- **正式 App 构建**：`eMathica/eMathica.xcodeproj`，`eMathica` Target/Scheme，Release，generic macOS，`CODE_SIGNING_ALLOWED=NO`，universal `arm64 x86_64`，Bundle ID `eMathica.eMathica`；最终可执行 SHA-256 `4fa534539cdb03041c1ad73488d316b304a0502304eb6a16a0039415ccf5181a`。构建成功；仅有既存 MathKeyboard exhaustiveness warning 和 Xcode generic destination metadata 提示。
- **真实窗口验证**：使用最终隔离 Release。创建 A=(0,0)、B=(3,4)、C；点清单显示两点。选点 1 并将坐标提交为 (1,2)，AX 清单更新为 `点 1 · (1, 2)`，截图确认两视图中的中心点同步移动。删除点 1 后点清单剩余 B，状态明确提示依赖圆保留原引用并失联；A 坐标字段和“更新 A”按钮为 disabled，避免误示可编辑；撤销后 A 恢复为同一列表项与 (1,2) 坐标。测试作品未保存；隔离 App 已退出，未触碰用户 Xcode 实例。
- **提交与边界**：点对象编辑提交 `fa57b53f29907ca473749a4ff2c9199df8a15b3b`，失联点控件修复提交 `e872ad48cdb828537c9a05fa77a41ab4fea0fb43`，文档记录提交 `bdf6c4caabf6c3be7aace72ace8412b7c636e53e`，均位于 `nightcreek/plane-macos-baseline`；本轮从 `a390d72f1b0b4e469fff5ca519b694769fe7796e` 开始，`main@3797e27d066ef0abc219182b2ca1fe6b587fed8b` 未改变。当前点对象清单为几何定义中的自由点，不表示任意几何对象浏览器、Canvas 点命中选择或构造组管理已完成。下一轮推进几何手势的活动指针取消回滚与删点/构造选择边界验收。

## 2026-11-24 · 阶段四：删除圆构造及未共享点

- **操作范围**：在“圆操作”中区分“删除所选圆（保留点）”与“删除构造及未共享点”。第二项一次删除所选圆，并移除其 A/B 中未被其他剩余圆引用的现存点；共享点继续保留，独立自由点不会被误删。两个 Canvas 的圆/点展示实例与 Geometry、manifest 同事务更新；撤销/重做恢复或重放完整变更。缺失的历史引用只随所选圆定义移除，不尝试删除不存在的点。
- **自动验证**：新增文档会话共享点测试，确认删除其中一个圆时共享 A 与另一圆保留、独占 B 被移除，undo/redo 恢复同一完整状态；新增 archive-admission 测试，确认删除单圆构造移除 A/B/C、发布并重开保持空几何、manifest 归一为 `completeIndependent`，且撤销/重做有效。定向 2 项测试通过；PlaneFeature 全量 `swift test --package-path 02-Packages/PlaneFeature --no-parallel` 通过；`git diff --check` 通过。
- **正式 App 构建与实窗**：`eMathica/eMathica.xcodeproj`，`eMathica` Target/Scheme，Release，generic macOS，`CODE_SIGNING_ALLOWED=NO`，universal `arm64 x86_64`，Bundle ID `eMathica.eMathica`。可执行 SHA-256 `d635830e53ddb0d81d71701afcf5474b45db9d074c1dd8dd7237eb7ce1982e3c`，构建成功；仅有既存 MathKeyboard exhaustiveness warning 和 Xcode generic destination metadata 提示。隔离实窗创建默认 A/B/C 后执行组删除，AX 状态确认构造 Picker 回到“新建构造”、点清单回到“无点对象”，并显示“已删除所选圆及未被其他圆引用的点；共享点保留”；Undo 后圆构造、A/B 两点及画布内容恢复。测试作品未保存，隔离 App 已退出，未触碰用户 Xcode。
- **提交与范围**：代码及测试提交 `c17c22ff4921cc0c26dc624b73474acc88014d23`，位于 `nightcreek/plane-macos-baseline`。操作为 Plane 用例层的显式事务，不新增 Geometry 语义或持久化 schema。共享身份的文档会话自动化测试已覆盖；实窗产品操作测试使用独立未共享的默认构造，未在产品 UI 创建共享点样例。下一轮处理真实画布活动指针中断取消并评估任意 Canvas 点命中选择；误差传播、圆分类证明与崩溃安全发布仍未实现。

## 2026-11-24 · 阶段四：Canvas 任意点选择与拖动接线（开发中）

- **用户验收记录**：用户确认当前 Xcode 打开的版本验收完成，全部正确、成功且可用。按已知信息将此作为用户对该运行版本的验收，不推定 Git SHA、Target/Scheme 或配置；它不替代本条新增 Canvas 点命中/拖动代码的本轮实窗验证。
- **实现**：Plane 几何 Canvas 现在对当前展示的所有自由点执行最近标记命中；点击点更新共享 `EntityID` 选择及独立坐标编辑器，拖动命中点按当前视图 viewport 映射为近似坐标，并同时校验 Geometry revision、view configuration basis 和 display-instance identity。空白拖动保留为平移；旧画面命中会取消，不会降级解释成空白平移。以 `DragGesture(minimumDistance: 0)` 和 4pt 位移阈值区分点击/拖动，避免 SwiftPM 默认部署目标不支持的 `SpatialTapGesture` API。
- **自动验证**：新增最近点命中及稳定 `EntityID` 并列排序测试；5 项 `PlaneGeometryPointDragMappingTests` 全通过。PlaneFeature 全量 SwiftPM 测试通过，`git diff --check` 通过。
- **正式 App 实窗**：基于上述 universal Release 产物复制至 `/tmp/PlaneCanvasPointSelection-Test.app`，仅为隔离操作将 Bundle ID 改为 `com.nightcreek.emathica.Planecanvaspointselection.test`；产品代码与可执行文件保持不变。窗口中分别点击视图 1 的 A 和视图 2 的 B，AX 状态显示匹配的点身份及坐标编辑值。将视图 1 的 B 从 `(3,4)` 拖到约 `(3.416666666666666,4.5)` 后，点 Picker、B 角色字段和两视图圆/点投影同步更新，状态显示误差未知；Undo 恢复原精确 `(3,4)`，Redo 恢复近似定义。拖动视图 2 空白处仅产生该视图相机历史更新；Undo 清理该测试变更。未保存产品文件。测试窗口关闭；本轮未触碰 Xcode 用户进程或既有 `/private/tmp/emathica-plane-coordinate-bounds-2587` 进程。
- **提交与剩余边界**：实现、测试和记录提交为 `07efee14ad5af088a7f4337242e814b7f4b6ca8f`，文档状态同步为 `28e21a56d474ab2fe9b5ff47769f3df00e225a46`，均位于 `nightcreek/plane-macos-baseline`；`main@3797e27d066ef0abc219182b2ca1fe6b587fed8b` 未变。该实现不提供任意几何类型的通用对象浏览器；几何手势活动期间系统/物理指针取消的 rollback、误差传播、崩溃安全产品文件发布仍待完成。仓库当前 PlaneFeature 文档结构没有 `Status.md`，本次未新建机器状态文件。

## 2026-11-24 · 阶段四：多构造作品独立进程重开验证尝试

- **实窗准备与保存**：使用 `eMathica` Target/Scheme、Release、generic macOS、`CODE_SIGNING_ALLOWED=NO`，可执行 SHA-256 `bb324480786f05f194d6368d507bb51cf589dd48a22c2a435df6e3e170825acf` 的副本；隔离 Bundle ID 为 `com.nightcreek.emathica.Planecanvaspointselection.test`。产品 UI 创建两组 A/B/C：`(0,0)/(3,4)` 与 `(1,1)/(4,5)`，保存到 `/tmp/Plane-two-circles-reopen.json`。保存操作写出 5,020 字节 JSON；文件记录 Geometry document ID 与 revision 4，含 Geometry v3、两视图映射和 compatibility admission 三个分区。解码 Geometry 分区可见四个精确点、两个 C 圆及稳定 EntityID；archive SHA-256 `1705fafbe81105e0000b31b6c6543bcd604df1434fbf14f1e31377956e6cde1d`。
- **独立进程打开**：结束保存进程后启动同一隔离 App 的新进程；Open 面板可定位并选中上述文件，AX 树呈现完整 JSON 文档并启用 Open。点击 Open 后 CUA 连续返回 `-10005 timeoutReached`，无法观察 Plane 恢复后的工作区。对 PID `95167` 的 3 秒采样显示主线程处于 AppKit 正常事件循环等待事件，不支持“进程卡死”结论；但也不能证明文件已安装到新工作区。独立进程产品重开验收因此保持未验证。
- **包级复验与清理**：`swift test --package-path 02-Packages/PlaneFeature --no-parallel --filter PlaneFormalWorkspaceTests` 通过 19 项，其中包含单元归档回环、Geometry 分区保留及旧归档空 Geometry 兼容。测试 App 副本、测试进程和临时归档均已清理；未触碰 Xcode 用户进程或既有 `/private/tmp/emathica-plane-coordinate-bounds-2587` 进程。
- **结论与后续**：真实窗口证明多构造作品能经产品 Save 生成结构完整的归档；同进程/包级测试证据不能替代独立进程 UI Open 验收。应在可观测的 Release 窗口完成独立 Open 后，核对圆 Picker、两组点坐标、双视图展示及曲线兼容，再关闭阶段四的保存交付门槛。

## 2026-11-24 · 阶段四：活动画布手势 Escape 验证尝试

- **隔离运行**：使用 Release 可执行 SHA-256 `bb324480786f05f194d6368d507bb51cf589dd48a22c2a435df6e3e170825acf` 的副本，Bundle ID `com.nightcreek.emathica.Planecanvasgesturecancel.test`。创建默认 A/B/C；尝试将 `app.drag` 与 Escape 并发发送后，几何面板已关闭，重新进入后看到 B 已改为近似 `(3.333333333333334,4.399999999999999)`，说明该拖动在 Escape 生效前已提交。Undo 恢复精确 `(3,4)`。
- **指针按住尝试**：以 CUA 3 秒长按 B，同时并发发送 Escape；工具仍在长按操作返回后才完成 Escape，几何面板随后关闭。没有观察到手势期间的 `GestureState`，因此不构成活动指针取消验收，也不能据此判定产品取消处理失败。
- **结论与清理**：当前 CUA API 将长拖/长按与键盘事件串行化，无法按本次路径在指针保持按下时注入 Escape。测试 App 副本和 PID `97809` 已清理；未触碰 Xcode 用户进程或既有 `/private/tmp/emathica-plane-coordinate-bounds-2587` 进程。阶段四活动手势 rollback 仍未验证；无需因此阻止已有独立功能继续推进。

## 2026-11-24 · 阶段四：确认保存目标后捕获作品快照

- **修复**：`saveWorkspace()` 不再在打开 `NSSavePanel` 前捕获归档。用户确认目标文件后，才从当前已提交工作区与 Geometry archive session 构建快照、编码并以同目录原子写入；只有写入成功后才更新 `openedArchive`。取消面板不捕获或改变打开状态，编码/写入失败仍通过原错误提示路径反馈。
- **验证**：`swift test --package-path 02-Packages/PlaneFeature --no-parallel` 全量通过；`git diff --check` 通过。正式构建成功：`eMathica/eMathica.xcodeproj`，`eMathica` Target/Scheme，Release，generic macOS，`CODE_SIGNING_ALLOWED=NO`，universal `arm64 x86_64`；可执行 SHA-256 `8f0949a80ffe4977f02afe9da5aa2e3cf3330452af10f4ee33a7459f149636fa`，产物位于 `/tmp/emathica-plane-save-capture-release/Build/Products/Release/eMathica.app`。
- **用户验收**：用户于本轮再次确认当前 Xcode 打开的版本验收完成，全部正确、成功且可用。该确认作为用户对当前运行版本的验收记录；没有提供可核对的 Git SHA、Target/Scheme 或配置，因此不把它归属到上述隔离 Release。本轮未操作用户的 Xcode 进程，也未做本修复的真实窗口交互验收。
- **状态与剩余**：代码及两份开发记录待提交，仍在 `nightcreek/plane-macos-baseline`；未更新 `main`。阶段四仍需解决/验收活动指针取消回滚和多构造独立进程产品文件重开；近似误差传播仍受 Geometry 设计契约约束，不能以代表值推导分类。

## 2026-11-24 · 阶段四：多构造独立进程产品文件往返

- **构建身份**：使用上一条记录的正式 Release，来自 `eMathica/eMathica.xcodeproj`、`eMathica` Target/Scheme、Release、generic macOS、`CODE_SIGNING_ALLOWED=NO`、universal `arm64 x86_64`；可执行 SHA-256 `8f0949a80ffe4977f02afe9da5aa2e3cf3330452af10f4ee33a7459f149636fa`。隔离副本路径 `/tmp/PlaneSaveCaptureAcceptance.app`，仅将 Bundle ID 改为 `com.nightcreek.emathica.planesavecapture.acceptance`；用户 Xcode 及其进程未触碰。
- **产品实窗保存**：在该 Release UI 进入 Plane 几何工作区，创建第一组 A=(0,0)、B=(3,4)、C，再创建第二组 A=(1,1)、B=(4,5)、C；两视图均同时显示两圆及各自点。使用正式 Save 面板写 `/tmp/Plane-multicircle-release-roundtrip.json`。产物为 5,020 字节 JSON，包含默认 `x²` 曲线、Geometry document ID/revision、Geometry v3、两个 view v1 与 compatibility admission v1 分区；归档 SHA-256 `beaef517e574b4958fb9aa6de9263b55699075f8c05d9e733afac517c2734c23`。
- **独立进程重开**：退出首次产品进程，再启动同一隔离 Release 的全新进程；经正式 Open 面板打开上述文件。几何 Picker 恢复两组构造，逐项选择后核对坐标为 `(1,1)/(4,5)` 与 `(0,0)/(3,4)`；两视图的显示按钮均为“隐藏所选圆”，截图确认两图各显示两圆和点。Plane 曲线列表仍显示原 `x²` 曲线项。该结果完成多构造独立进程产品 Open 验收，不只依赖 archive decoder 或单进程状态。
- **清理及提交状态**：隔离进程已退出，测试副本和临时 JSON 已删除；未触碰用户 Xcode 或其他既有 eMathica 进程。此前保存修复提交 `af7c53c3f790b6f852254a583fda39a0cacd1699`；本条真实窗口证据和计划状态更新待提交。阶段四当前主要剩余项为活动指针取消 rollback 的实窗验证、近似误差向几何结果的领域传播契约/实现，以及更完整的 crash-safe 产品发布回执边界。

## 2026-11-24 · 阶段四：保留取消手势标记直至手势完成

- **实现**：Canvas 几何手势被 Escape 或 SwiftUI 手势状态复位取消时，之前的逻辑会立刻清除 per-view canceled 标记；若 `@GestureState` 复位与 `onEnded` 顺序交错，旧拖动有可能被重新解释为空白画布平移。新增 `PlaneCanvasDragCancellationTracker`，只在对应 `onEnded` 消费取消标记，或下一次手势明确开始时清掉未消费的旧标记。系统复位时点拖动预览被丢弃，平移预览也归零并标记取消；两个 Canvas view 各自跟踪，不互相消耗取消状态。
- **自动验证**：新增 3 项状态测试，覆盖取消跨状态复位保留至 `finish` 消费、被中断后下一次新手势清理残留、两 view 状态独立。定向用例通过；PlaneFeature 全量 SwiftPM 测试通过（Apple 测试目标 61 项）；`git diff --check` 通过。
- **正式 App 构建**：`eMathica/eMathica.xcodeproj`，`eMathica` Target/Scheme，Release，generic macOS，`CODE_SIGNING_ALLOWED=NO`，universal `arm64 x86_64`；构建成功，可执行 SHA-256 `5c5d495e192ba7d31567d81e9369bb4c0341b88fcb40532dad0c5c62f78f9de8`，产物位于 `/tmp/emathica-plane-gesturecancel-release/Build/Products/Release/eMathica.app`。构建期间保留既有 MathKeyboard exhaustiveness 与 generic destination metadata 警告。
- **尚未验收**：没有在真实窗口中完成按住指针期间中断拖动的物理/系统取消操作；先前 CUA 顺序化输入也未能注入中断。这次只证明状态跟踪单测及 App 可构建，不声称 L03/G05 手势取消实窗通过。用户 Xcode 运行实例未操作。
- **状态**：实现和文档待提交，位于 `nightcreek/plane-macos-baseline`；`main` 未修改。下一步可用更强的系统输入方法/人工窗口验收手势取消，或继续不依赖该验收的阶段四持久化与其他实现项；近似误差传播仍须先有 Geometry 语义契约。

## 2026-11-24 · 阶段四：取消空白画布平移时反馈

- **实现**：系统取消正在进行的空白画布平移时，清除局部 pan preview、保留对应该视图的取消标记，并显示“画布平移已取消；视口与文档内容未改变”。正常结束的平移先消费预览，状态复位时不会显示取消提示。
- **验证**：`PlaneCanvasDragCancellationTrackerTests` 定向 3 项通过；正式 Release 构建成功（继承上一条记录的 `eMathica` Target/Scheme、Release、generic macOS、`CODE_SIGNING_ALLOWED=NO`、universal arm64/x86_64 设置），可执行 SHA-256 `51a672ec8344f4b55be642020b0f4e9549aa1a82ef9e0c62e0666ae821190a6d`；`git diff --check` 通过。
- **边界与提交状态**：未在真实窗口注入系统级指针取消，本项仅完成状态反馈实现、自动化 tracker 回归及 Release 构建。代码和此记录待提交；原用户 Xcode 进程未触碰。

## 2026-11-26 · 全仓集成：Sampling contract 与 Plane 调用链统一

- **契约与职责**：Plane 生产采样统一消费 `CurveSamplingContractRequest` / `PiecewiseCurveSamplingContractRequest` 及其原生 producer result。Sampling 持有计算与覆盖、连接、证据、assessment、诊断、预算和 provenance 输出；Plane 持有请求 basis、generation、取消、freshness 接纳和交互状态；Canvas 只投影已接纳结果为呈现内容。旧 `CurveSamplingResult` overload 仍留在 Sampling 供其他消费者、差分研究与历史基准使用，不再充当 Plane 生产结果权威。Plane 未复制 sampler，也未引入双结果存储适配层。
- **生命周期与状态**：实时预览和正式采样共用 contract producer，但通过各自目标、质量/预算与 Plane ticket/basis 处理。Plane 协作取消并以 generation/basis 拒绝迟到结果；已限定可接受的 budget-exceeded 部分结果仍保留 contract 的 native segments 与质量事实；无可呈现 segments 的零细化预算失败不会合成为均匀假曲线。`x^x` 的连续实域约束由 Plane request adapter 以 `x > 0` 显式传给 contract evaluator。
- **采样稳健性增量**：Sampling 算法版本 53 在限定的规则网格完全 alias 场景增加预算受限的 interval witness；不声称有限探针可证明一般函数全域形状。另将 `nightcreek/explore-sampling-midpoint` 唯一未等价集成的窄 viewport 浮点缩放回归迁入当前 request/budget 接口。
- **验证**：Sampling 完整包 297 项通过（包括 witness、budget 和 terminal state 回归）；补迁窄 viewport 用例 1 项通过；PlaneFeature Core 107 项及 Apple 61 项通过。全仓相关包、App XCTest 与 Release build 见 [`Full Branch Integration Report`](../../03-Validation/Full-Branch-Integration-Report-2026-11-26.md)。本轮没有运行真实 Plane 产品窗口或做新的 UI 交互验收。
- **文档边界**：Sampling 包现有目录没有 `Status.md` / `Development.md`；PlaneFeature 也没有 `Status.md`。本次只同步已有 Design/Development 文件，不创建缺失的机器状态文档结构。更完整的分支及脏工作树处置在集成报告中。

## 2026-11-27 · Plane 函数对象首次提交与唯一名称

- **实现**：新 Plane 工作区使用空公式宿主，不创建预设函数定义。未提交的输入草稿不进入曲线对象列表或归档，也不分配函数名称；首次成功确认公式后才登记为函数对象。对象列表按独立名称显示，名称在归档中保存。旧归档没有名称时自动补名；载入归档中的重名会被去重。空工作区可保存并重开。
- **验证**：`git diff --check` 通过；`eMathica` Target/Scheme、Debug、macOS、`CODE_SIGNING_ALLOWED=NO` 构建通过（exit 0）。未运行包测试或真实窗口交互；名称分配时序、旧归档兼容和空工作区往返尚未获得运行时证据。
- **状态与限制**：修改位于当前本地 `main` checkout 的未提交状态；同时保留开始前存在的 FormulaUI、MathKeyboard、ProductUI、Plane toolbar/layout 等改动。PlaneFeature 目录当前没有 `Status.md`，本条仅更新已有 `Development.md`；未创建新的状态文档结构。
