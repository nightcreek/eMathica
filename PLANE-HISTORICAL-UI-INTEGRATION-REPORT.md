# Plane 历史 UI 成果整合报告

## 结果

将 Plane 旧前端工作区与 `ui-lab` 中可适配主线的工作台 UI 集成到正式 `PlaneFormalWorkspaceView`。实现基于隔离分支，起点为 `main@c306dce50d7670c35f04ab65a7f695dde0e908f2`；未覆盖旧工作区，也未改动其脏文件。

已迁入/适配：

- Plane 顶部工具栏和可收起表达式面板的 GlassBed / Liquid Glass 外观与分层结构。
- 由主线 `PlaneWorkspaceModel` 驱动的函数模式、对象选择/显隐、添加表达式和键盘展开控制；既有可访问性标识与主线编辑状态保持兼容。
- MathKeyboard 紧凑根号图例的尺寸/垂直度量修正，以及 overline 组合字形显示；FormulaUI 新增可选的展示度量参数，默认正式公式排版不变，并修正缩放字体的绘图资源租约。

没有迁移旧工作区的独立计算宿主或单曲线状态。未加入其空 Inspector、不可用的撤销/重做控件；取消键外观、左右手控制与玻璃材质细节仍按主线现有行为，留待用户后续逐项决定。未引入新的对象/采样状态权威。

## 验证

- PlaneFeature：**101 tests passed**（63 core、38 Apple）。
- FormulaUI：**73 tests passed**（54 core、19 Apple）；MathKeyboard：**14 tests passed**。
- macOS `eMathica` Target/Scheme Debug 与 Release 均构建成功。
- App 宿主 XCTest：**158 passed，0 failed，0 skipped**，包含计算资源协调和 Plane Notebook 集成测试。
- Plane 专项 XCUITest 未通过启动阶段：Runner 在建立测试连接前收到 signal kill（exit 65）。因此不将其计作自动化交互通过。
- 使用明确路径的 Debug App 真实窗口手动验收：首页进入 Plane、对象面板收起/展开、显式/参数/极坐标模式切换、键盘展开/收起与输入、草稿实时预览、Escape 取消、Enter 与虚拟确认提交、曲线显隐、返回首页并再次进入均已操作。窗口展示新工具栏和玻璃面板；根号/上划线键帽可见。该操作不证明持久化或完整辅助功能验收。
- `git diff --check` 通过。

## 当前边界与后续事项

未开展新的视觉重设计。面板/Toolbar 的最终间距、透明度与样式，键盘取消键和左右手布局，需由用户后续逐项提出；旧工作区中更广泛的 FormulaUI 全局排版改动未复制，因为当前主线已有对应根号几何与绘制覆盖，迁移会扩大影响范围。

## Git

- 原 Plane 前端工作区和 `ui-lab` 工作区保持原状，其未提交成果未暂存、未清理。
- 候选代码在 `nightcreek/plane-ui-history-integration` 上验证，之后提交并快进至本地 `main`；最终 SHA 见交付记录。
- Plane UI 与报告初始整合提交：`1cb452371143de953d7aa103785bc29bc5c6c4be`。本报告随后在 `main` 增补该 SHA；报告文档提交及当前 `main` HEAD 见最终交付记录。Debug/Release 与包/App 测试均针对此代码提交的同一源码状态执行。

## 2026-11-07 Plane 工作台界面后续

本次在 `nightcreek/plane-ui-unified` 上从 `main@c67228e62006e9b1f9e231bea420bc7e43f3a9c4` 延续中文界面和顶部布局调整，并集中处理此前提出的坐标轴、视口和数学键盘细节：默认视口约 120 px/单位且 x/y 单位等长，轴标签改为 20 pt 并将主刻度目标间距设为 120 px，正向轴端增加箭头；触控板平移保留自然方向并乘 1.5 灵敏度；视口变更、等待重采样时将现有曲线重投影到当前坐标系；MathKeyboard 隐藏左右手切换控件，内部 handedness 状态/API 保留。正向箭头是 Canvas renderer 的可选样式，仅 Plane 开启。编辑公式按钮的无编辑态标签为“编辑公式”。

验证：PlaneFeature `swift test` 的 38 项测试通过；本分支 macOS `eMathica` Debug 构建成功；已启动此构建并在真实 Plane 窗口查看默认 `x²` 工作台，确认中文工具栏、曲线面板、轴刻度与箭头可见；`git diff --check` 通过。该窗口查看不等于完整视觉/辅助功能验收，触控板硬件手感也未作物理设备验收。文件管理、全局 Inspector 与文档撤销/重做仍没有现有宿主能力，因此没有新增对应假控件；设计文稿仍为 DRAFT，产品验收未完成。

变更仍未提交，尚未集成到 `main`。旧前端工作区的改动没有触碰。

## 2026-11-07 顶部三区布局

按用户提供的截图视觉参考，将顶部控件拆成三个互不连接的玻璃面板：左侧为作品标题与曲线入口，中间为绘图模式/平移提示，右侧为公式编辑与检查器入口。检查器当前展示所选曲线的模式、公式分量和已提交公式，只读；其公式编辑入口复用既有 Formula 编辑会话。当前宿主没有 Plane 文件/作品打开与保存端口，未放置会产生误导的文件操作按钮。

本分支 PlaneFeature SwiftPM build 与 macOS `eMathica` Debug 构建通过。使用独立 bundle id 的临时 Debug App 启动真实 Plane 窗口，检查了三区彼此分离、检查器展开及公式尺寸；窗口验收仅覆盖该构建与当前默认窗口，不代表 Release、完整辅助功能或文件持久化验收。
