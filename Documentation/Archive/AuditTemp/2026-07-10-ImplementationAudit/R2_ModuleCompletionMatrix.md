# Module Completion Matrix

等级定义：仅使用 `L0-L5`

| 模块 | 子模块 | 状态等级 | 核心逻辑 | 端到端链路 | 测试 | UI 可操作 | UI 视觉 | 主要证据 | 主要缺口 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| App 壳层 | App 启动与路由 | L3 | 中等。`EMathicaApp` + `AppRootView` + `AppNavigationState` 真实组装入口 | 较高。首页与 workspace 切换已连通 | 较低。未见针对 App 路由的专门行为测试 | 较高 | 中等 | `EMathicaApp.swift:5-26`, `AppRootView.swift:40-129` | 仍只有 home/workspace 两级路由，缺少更复杂导航状态验证 |
| CoreHome | 最近项目与项目卡片 | L3 | 中等。`CoreHomeState.reloadProjects/openProject` 真实依赖 `ProjectStore` | 较高。首页可打开项目并更新时间 | 较低。`EMathicaHomeFeature` 只有导入级测试 | 较高 | 中等 | `CoreHomeState.swift:34-178` | 项目管理行为测试不足，缩略图更新时机缺少专门验证 |
| CoreHome | 创建项目 | L3 | 中等。真实创建 `EMathicaDocument` 并落盘 | 较高 | 较低 | 较高 | 中等 | `CoreHomeState.swift:73-111`, `LocalProjectStore.swift` | 非 Plane 模块创建后大多落入占位模块 |
| Workspace | 壳层与命令总线 | L3 | 较高。`WorkspaceState.dispatch` 真正串联命令处理 | 较高。命令到 document mutation 再到 UI 刷新连通 | 中等。32 tests 覆盖部分命令/状态 | 较高 | 中等 | `WorkspaceState.swift:149-338, 668-735`, `WorkspaceView.swift` | Command path 已成型，但模块特化逻辑继续混在 state 中 |
| Workspace | 撤销/重做 | L3 | 中等。记录 mutation、revert、redo 真实存在 | 中等。需依赖各模块命令正确产出 `DocumentCommand` | 中等 | 较高 | 中等 | `WorkspaceState.swift:571-735` | 缺少更复杂跨对象/依赖传播撤销测试 |
| Workspace | Inspector / Object panel | L3 | 中等。真实读取对象与样式信息 | 较高 | 较低 | 较高 | 中等 | `ObjectInspectorPanel.swift`, `WorkspaceView.swift` | 高级对象属性编辑覆盖仍不完整 |
| Project/Document | `ProjectStore` 本地存储 | L3 | 中等。创建、列表、加载、保存、删除、重命名真实存在 | 较高。CoreHome 与 App 已真实调用 | 很低 | 中等 | 无 | `LocalProjectStore.swift:1-240` | 缺少并发安全、迁移、损坏数据恢复、autosave 策略 |
| Project/Document | `.emathica` 实际文件格式 | L2 | 较低。真实读写只有 `metadata.json/document.json/preview.png` | 中等 | 很低 | 无 | 无 | `EMathicaPackageLayout.swift`, `LocalProjectStore.swift` | `project.json/assets/notebook.json/graphs/plugins` 仍停留在类型层 |
| Project/Document | 正式 package manager | L1 | 很低。只有 placeholder | 无 | 无 | 无 | 无 | `ProjectFileManagerPlaceholder.swift:3-5` | 没有独立的 open/save/migration 正式实现 |
| Preview | 项目缩略图生成 | L3 | 中等。真实生成 PNG，支持 2D/3D 分支 | 中等。保存时写入 preview，可在首页显示 | 较低 | 中等 | 中等 | `ProjectPreviewRenderer.swift`, `LocalProjectStore.save` | Preview 内部路径重复，semantic 与 legacy 并存 |
| MathStructure | `Expr` 语义树 | L3 | 较高。表达式、关系、矩阵、piecewise 等真实存在 | 中等。被 evaluator/graph intent/lowering 共同使用 | 中等 | 无 | 无 | `Expr.swift` | 仍有无法直接 evaluator 的节点，职责跨包分散 |
| MathStructure | 输入 AST `MathNode` | L3 | 较高。结构化编辑真实依赖该 AST | 中等。已能 lowering 到 `Expr`，但不属于最终计算语义树 | 中等 | 较高 | 中等 | `MathEditorAST.swift`, `MathNodeSemanticLowering.swift` | MathInput 与语义 lowering 边界尚未完全独立 |
| Parser | 简单文本/LaTeX parser | L2 | 中等。`SimpleMathParser` 支持基础命令与运算 | 部分完整。可驱动常见输入，但覆盖面有限 | 中等 | 较高 | 中等 | `MathEditorSerialization.swift` | matrix/piecewise/calculus 的 LaTeX 解析不完整，恢复与容错有限 |
| Evaluator | 数值求值 | L3 | 较高。四则、幂、常量、ln/lg/log/sqrt/trig/piecewise 真实可算 | 中等。主要服务于采样与分析，不是所有 `Expr` 都可直接算 | 较高 | 无 | 无 | `ExprEvaluator.swift`, `EMathicaMathCoreTests` | 反三角函数未支持，关系/矩阵/赋值不可直接求值 |
| CAS | 规范化/符号能力 | L2 | 中等。存在 `CASCore` 与部分测试 | 较低。未见作为 App 主路径核心能力接入 | 中等 | 无 | 无 | package source/test inventory | 不能因为目录名叫 CAS 就视为完整 CAS；求解/积分/矩阵符号运算未见闭环 |
| MathInput | `MathInputSession` 与编辑状态 | L4 | 较高。会话、导入导出、undo/redo、projection 真实存在 | 较高。可被 App 与 Collector 调用 | 较高 | 较高 | 中等 | `MathInputSession.swift`, tests | 仍缺更丰富 IME/外接键盘/跨平台细节 |
| MathInput | 结构化模板编辑 | L3 | 较高。fraction/sqrt/power/subscript/matrix/piecewise 模板真实存在 | 较高。编辑状态与提交链路真实可用 | 较高 | 较高 | 中等 | `MathEditorEngine.swift`, `TemplateKind` | 高级 calculus 模板 lowering 仍部分 unknown |
| MathInput | 软件数学键盘 | L3 | 中等。布局、键动作、模式切换真实存在 | 中等。与 session/action dispatch 已接通 | 中等 | 较高 | 中等 | `MathKeyboardLayout.swift`, `MathKeyboardView.swift` | 未见用户自定义、长按、无障碍深入实现 |
| MathInput | 实体键盘 | L2 | 较低。基础方向键/删除/回车/字符映射存在 | 部分完整 | 较低 | 中等 | 无 | `HardwareKeyboardSemanticMapper.swift` | command shortcuts、IME、iPad/macOS 深层行为不足 |
| MathInput | 其他输入源: 手写 | L1 | 很低。主 App 未见手写接入 | 未接入 | 无 | 无 | 无 | workspace/app side no real handwriting bridge | 只有 Collector 侧真实采集，不是 eMathica 主输入源 |
| MathInput | 其他输入源: pasted LaTeX | L2 | 较低。session 有 `latexin` / parser 能解析一部分 | 部分完整 | 中等 | 中等 | 无 | `MathInputSession`, `MathEditorSerialization` | 主 UI 明确粘贴入口与错误恢复证据不足 |
| Formula Preview | 公式显示核心 | L4 | 较高。独立 package、render plan、SwiftUI 层、测试较强 | 中等。多处可复用，但 App 内仍非唯一公式显示路径 | 较高 | 较高 | 中等 | `EMathicaFormulaDisplayKit` tests 114 | 还没有证明所有面板/缩略图/export 完全统一到一套核心 |
| Plane | 模块注册与 provider | L3 | 较高。provider 提供 canvas/command/dependency/naming/semantic adapter | 较高 | 中等 | 较高 | 中等 | `PlaneWorkspaceModuleProvider.swift` | 部分能力仍依赖 legacy sampling |
| Plane | explicit Y function | L3 | 较高。输入、分析、对象保存、渲染、预览闭环已成 | 较高，但主渲染仍走 legacy explicit sampling | 中等 | 较高 | 中等 | `PlaneCommandHandler.swift`, `PlaneExpressionService.swift`, `PlaneObjectRendererView.swift` | 语义采样与 committed 渲染未统一 |
| Plane | explicit X function | L3 | 同上 | 同上 | 中等 | 较高 | 中等 | same as above | 同 explicit Y |
| Plane | parametric 2D | L2 | 中等。语义分类与 sampler 存在 | 部分完整。主路径证据弱于 explicit | 较低 | 中等 | 中等 | `MathNodeSemanticLowering`, `PlaneSemanticIntentResolver`, renderer parametric branch | persistence/preview/hit test 统一证据不足 |
| Plane | polar 2D | L2 | 中等。lowering 与 semantic/fallback 路径有证据 | 部分完整 | 较低 | 中等 | 中等 | semantic resolver/fallback | 主渲染与交互闭环证据不足 |
| Plane | implicit 2D | L2 | 中等。fallback sampler 支持、preview 限段 | 部分完整 | 较低 | 较低 | 中等 | `PlaneFallbackSamplingService.swift` | 输入到稳定对象编辑/交互的证据不足 |
| Plane | inequalities / regions | L1 | 很低。未见可靠主路径 | 无/部分 | 无 | 很低 | 中等 | no strong caller chain found | 仍未形成真正对象模型与渲染闭环 |
| Plane | 点/线段/直线/射线/圆/弧 | L3 | 较高。创建、提交、存储、渲染、删除真实存在 | 较高 | 中等 | 较高 | 中等 | `PlaneCommandHandler.swift`, renderer/hit-test files | 编辑传播与高级约束仍有限 |
| Plane | 交点/中点/平行/垂线 | L2 | 中等。命令入口与对象创建逻辑存在 | 部分完整 | 较低 | 中等 | 中等 | `PlaneCommandHandler` moduleSpecific ids | 依赖传播、编辑稳定性、测试覆盖不足 |
| Plane | 对象依赖系统 | L2 | 中等。dependency cleanup/recompute 已接入 state | 部分完整 | 较低 | 中等 | 无 | `WorkspaceState.applyGeometryDependencyRecompute/Cleanup` | 周期防护、无效依赖恢复、持久化证据有限 |
| Plane | Canvas 交互 | L3 | 中等。pan/zoom/hit testing/select/drag 真实存在 | 较高 | 中等 | 较高 | 中等 | `PlaneCanvasView`, `PlaneHitTestService` | 仍受 legacy sampling 影响；性能验证不足 |
| Plane | 填色/样式 | L2 | 较低。基本 style 有，区域填充闭环弱 | 部分完整 | 较低 | 中等 | 中等 | object style handling + limited region evidence | between-curves、多边界闭合等缺证据 |
| Plane | 动画 | L0 | 无 | 未接入 | 无 | 无 | 无 | 未发现真实代码主路径 | 尚未进入工程实现 |
| Space | provider 与 workspace integration | L2 | 中等。真实 provider 与 canvas 已接通 | 中等。能在 workspace 内操作 | 较低 | 中等 | 中等 | `SpaceWorkspaceModuleProvider.swift`, `SpaceCanvasView.swift` | 文本表达式/依赖服务/语义桥接仍是空缺 |
| Space | 3D 点/线段/直线/平面构造 | L3 | 中等。点击构造、对象保存、线框显示真实存在 | 中等到较高 | 较低 | 中等 | 中等 | `SpaceCommandHandler.swift`, `SpaceWireframeRenderer.swift` | 编辑、命名、依赖传播、测试覆盖不足 |
| Space | 曲线/显式曲面/参数曲面/隐式曲面 | L1 | 很低。未见真实 sampling/mesh 主路径 | 无 | 无 | 很低 | 中等 | `buildExpression` 仅包装 display text | 基本算法、UI 入口、渲染、持久化都未完成 |
| Space | 相机与 3D 画布 | L2 | 中等。orbit/zoom/work-plane 与 hit test 真实存在 | 部分完整 | 较低 | 中等 | 中等 | `SpaceCanvasView`, `SpaceGeometryResolver`, `SpaceHitTestService` | 仍是线框级，材质/光照/mesh 缺失 |
| Notebook | 整体模块 | L0 | 无 | 未接入 | 无 | 无 | 无 | 未发现真实 Notebook 模块代码 | 当前仅类型/文件格式规划痕迹 |
| OpenMathInk | Collector 采集与草稿保存 | L3 | 较高。PencilKit 采集、草稿保存、本地索引、样本状态真实存在 | 较高 | 较低 | 较高 | 中等 | `AppRootView.swift`, `CollectorWorkspaceState.swift`, `LocalSampleStore.swift` | 行为测试缺失；隐私/验证流程仍偏轻量 |
| OpenMathInk | Dataset export | L3 | 中等。manifest/consent/license/privacy/sample files 真实导出 | 较高 | 较低 | 较高 | 中等 | `DatasetPackageBuilder.swift` | 还没有质量审计、去重、批量校验 |
| OpenMathInk | Recognition pipeline | L0 | 无 | 未接入 | 无 | 无 | 无 | 未发现 preprocess/model/inference/training 主代码 | 仅数据采集侧有实现 |
| OpenMathInkDataset | 数据仓库 | L0 | 无 | 无 | 无 | 无 | 无 | 只发现 `README.md` | 未发现真实数据结构、split、脚本 |
| Plugin System | manifest/protocol/result | L1 | 很低。仅类型定义 | 无 | 无 | 无 | 无 | `PluginManifest.swift`, `PluginProtocol.swift`, `PluginPlaceholder.swift` | 无 discovery/load/unload/permission/sandbox |
| Data 模块 | 工作区占位 | L1 | 很低 | 无 | 无 | 很低 | 中等 | `DataPlaceholderView.swift` + default provider | 只有页面占位与 noop 命令处理 |
| Modeling 模块 | 工作区占位 | L1 | 很低 | 无 | 无 | 很低 | 中等 | `ModelingPlaceholderView.swift` | 同上 |
| Music 模块 | 工作区占位 | L1 | 很低 | 无 | 无 | 很低 | 中等 | `MusicPlaceholderView.swift` | 同上 |
| Notes 模块 | 工作区占位 | L1 | 很低 | 无 | 无 | 很低 | 中等 | `NotesPlaceholderView.swift` | 同上 |
| AI 辅助 / 协作 / 云同步 / 插件市场 | 总体 | L0 | 无 | 未接入 | 无 | 无 | 无 | 未发现真实主代码 | 尚未进入工程实现 |
| 视频导出 / 图片导出 | 总体 | L0 | 无 | 未接入 | 无 | 无 | 无 | 未发现导出主路径代码 | 尚无真实实现 |
| watchOS / visionOS / tvOS / Android / Windows / Linux | 平台扩展 | L0 | 无 | 未接入 | 无 | 无 | 无 | 未发现真实工程 | 仅规划层面 |

## 规划模块补充判定

| 项目 | 状态 |
| --- | --- |
| 数据分析 | 骨架 |
| 音乐 | 骨架 |
| 数学音乐创作 | 未发现 |
| 建模 | 骨架 |
| 视频导出 | 未发现 |
| 图片导出 | 未发现 |
| AI 辅助 | 未发现 |
| 协作 | 未发现 |
| 云同步 | 未发现 |
| 教学系统 | 未发现 |
| 插件市场 | 未发现 |
| watchOS | 未发现 |
| visionOS | 未发现 |
| tvOS | 未发现 |
| Android | 未发现 |
| Windows | 未发现 |
| Linux | 未发现 |

