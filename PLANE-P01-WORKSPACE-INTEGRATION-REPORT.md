# Plane-P01 工作区集成验收

2026-11-07（Asia/Shanghai）。基线为 `main@7bc79ca4`，集成位于 `nightcreek/plane-workspace-integration`。范围包括 macOS Plane 窗口、公式草稿、图层和资源会话，沿用现有数学和采样后端。

## 源工作区审计与迁移

| 范围 | 统一主线及旧工作区证据 | P01 接入 |
| --- | --- | --- |
| App 入口 | 主线首页接入 Data、Plane、Space，Debug 增加两个实验入口。旧 Plane 组合直接构造本地模型。 | 复用主线首页及 `PlaneCompositionView` 准入和离开逻辑，在已准入的会话中挂载正式工作区。 |
| 画布与工具栏 | 旧 `PlaneWorkspaceChrome.swift` 和正式 UI 报告记录了全窗口画布、浮层、表达式栏与模式控件。 | 定向复用结构与开合关系。等单位画布用主线 viewport intent 和现有重采样路径。 |
| 对象与键盘 | 旧表达式栏实际列的是单曲线的 Formula 槽位。主线已有结构化 FormulaUI、MathKeyboard 和参数范围。 | 新会话可保留多个有身份的曲线条目，每个条目复用原有模式、分量和函数宿主。统一颜色用于列表实心圆或空心环，以及 Canvas 曲线。共用键盘增加可选的宿主取消操作。 |
| 编辑与采样 | 主线独立验证视图在有效编辑后即时接受。旧工作区有两项 freshness 失败，并包含尚未归因的 viewport 与调度改动。 | 正式工作区使用显式草稿、独立采样身份和一次提交。保留验证视图原行为，并按原断言重跑两项历史用例。 |
| 视觉参考 | 旧报告的 AX 证据涵盖面板和菜单。效果图及空检查器仅提供布局参考。 | 使用 SwiftUI 原生玻璃材质及旧系统 material，保留主线键盘分组。工作区面板使用实际接通的操作。 |

## 编辑、绘图和资源契约

左栏用已提交 Formula 做结构化排版。草稿独立显示在键盘上方，收起键盘时可保留编辑器。原曲线在编辑时半透明，采样成功的草稿使用同色显示。Enter 和虚拟确认提交，Esc 和键盘取消还原开始编辑时的宿主值。切换对象或分量时先提交有效草稿，若最新候选仍在计算则排队，失败时保留输入。每次有效提交写入一个正式历史步骤，保留函数身份。草稿撤销与重做局限在当前事务。

每条曲线保留自己的正式定义、参数范围和请求身份。对象颜色及显隐只控制表示层，平移与缩放由共享视口提供。草稿使用独立 coordinator 和临时来源，结果要通过当前请求、viewport basis、草稿 generation 和编辑状态检查。正式采样沿用现有请求与视口 freshness。所有行和草稿汇总为同一个 App 会话的采样活动，离开时完成合作取消再释放会话。正式画布的渲染回调只核对帧身份，以避免 SwiftUI 重入发布。独立验证视图保留原有事务回调测试覆盖。

## 验证证据

**Verified**

| 验证层 | 结果 |
| --- | --- |
| PlaneFeature SwiftPM | 101 项通过，含 63 项 core、38 项 Apple。旧工作区失败的 `formulaUpdatesWhileSlowSamplingIsActiveAndLatestDefinitionWins` 和 `rapidViewportChangesRevokeOldCoverageAndLatestViewWins` 原断言通过。新增 3 项覆盖同色双层、提交一次、草稿撤销重做、拒绝无效切换、迟到预览、自动提交、等单位视口与显隐身份。 |
| 相关 SwiftPM | Formula 78、FormulaUI 72、MathKeyboard 14、Canvas 20、Sampling 16、MathSemantics 30 项通过。 |
| App 构建 | Xcode 27.2，`eMathica` Target / Scheme，macOS arm64，Debug 与 Release 构建通过。Debug 运行专用 UI 测试，Release 独立启动窗口。 |
| Debug 实窗自动化 | `testPlaneWorkspaceEditsSwitchesModesAndReopens` 通过。覆盖首页导航、对象显隐、键盘折叠而草稿保留、实体键 Enter/Esc、虚拟数字键及确认/取消、参数范围、极坐标、表达式切换、面板折叠和离开后再入。结果位于 `/tmp/plane-p01-ui4.xcresult`。 |
| Release 实窗 | 首页显示 Data、Plane、Space。进入 Plane 后观察等比例网格与蓝色初始抛物线。拖动时网格和曲线同步，点击曲线进入编辑。输入 `x` 时左栏仍为 `x²`，原抛物线淡显且同色直线突出显示。Esc 后退出草稿，通过 Add 新建第二条显式函数并返回首页。 |
| App 宿主回归 | 158 项通过，含 88 XCTest 与 70 Swift Testing。覆盖 typed CAS 候选、会话身份、Data/Plane 资源协调及现有存储回归。结果位于 `/tmp/plane-p01-host.xcresult`。 |
| 静态核对 | `git diff --check` 和 `validate_design_set.py` 通过。 |

**未验收**

主线的四项 Data UI 已知失败和系统打开面板缺口继续沿用整合报告的对照证据，本轮运行 Plane 专项 UI 与整个 App 宿主测试目标。实体触控板 pinch 和滚轮手感未做设备级验收。物理数字输入沿用 FormulaUI 的 typed run，边界结束后进入结构化预览。调试测试运行器记录一条 QoS 警告，未测其性能影响。

## 验收边界及下一项 UI 工作

作品与曲线条目为当前 Plane 会话内状态，返回首页后再次进入创建新会话。分段函数作者界面、对象属性 Inspector、跨会话持久化及触控板设备手感仍待相应设计和验收。首次窗口自动化在绘制回调发布状态后无法等到 App 空闲。修复后重新验证，详细结果见上方。

下一项建议集中完成 **数学键盘与公式预览的材质和焦点**，统一键帽密度、玻璃对比和高亮，并补做不同窗口宽度及真实输入设备的验收。

## Git 交付

代码和报告整理为本地提交，最终提交可用 `git log -1 --format=%H -- PLANE-P01-WORKSPACE-INTEGRATION-REPORT.md` 查到。源 Plane 工作区与 `ui-lab` 的分支、索引、未暂存差异与非忽略未跟踪文件内容均和治理快照一致。该分支作为待主线审查的实现。
