# eMathica Implementation Audit

Date: 2026-07-10
Mode: read-only audit
Workspace root: `/Users/night_creek/开发/eMathica-main`

## 1. Workspace Reality

实际存在的仓库：

| Repo | Type | Reality |
| --- | --- | --- |
| `eMathica` | iOS app repo | 主 App，包含 App 壳层、Plane、Space、PluginSystem、CoreHome、本地项目存储实现 |
| `SharedLibraries` | Swift package mono-repo | 共享核心库，含 `EMathicaMathCore`、`EMathicaMathInputKit`、`EMathicaWorkspaceKit`、`EMathicaDocumentKit`、`EMathicaFormulaDisplayKit`、`EMathicaThemeKit`、`EMathicaHomeFeature` |
| `OpenMathInkCollector` | iOS app repo | 手写样本采集 App，真实依赖 `EMathicaMathInputKit` |
| `OpenMathInkDataset` | docs-only repo | 当前只发现 `README.md`，未发现数据、schema、脚本或程序代码 |
| `eMathica-Hub` | docs/assets repo | 当前以文档、资源、ML project 文件为主，未发现可运行 App/Package 主体 |

补充现实：

- 工作区根目录不是单一 git repo，而是多个并列仓库组成的聚合工作区。
- `SharedLibraries` 当前工作树非洁净；其余 4 个仓库本次审计时为 clean。

## 2. Packages And Targets

### 2.1 SharedLibraries

| Package | Product / Target | Role | Key Dependencies | Build/Test Reality |
| --- | --- | --- | --- | --- |
| `EMathicaMathCore` | library `EMathicaMathCore`; test `EMathicaMathCoreTests` | 表达式语义、数值求值、采样、图形语义、部分 CAS、空间数学 | none | `swift test` 通过，335 tests |
| `EMathicaMathInputKit` | libraries `EMathicaMathInputCore`, `EMathicaMathInputUI`, umbrella `EMathicaMathInputKit`; tests | 结构化数学输入、编辑状态、键盘、公式投影 | none | `swift test` 通过，88 tests |
| `EMathicaWorkspaceKit` | library `EMathicaWorkspaceKit`; tests | Workspace shell、命令分发、检查器、输入 dock、模块 provider 协议 | MathCore, MathInput, DocumentKit, FormulaDisplay, Theme | `swift test` 通过，32 tests |
| `EMathicaDocumentKit` | library `EMathicaDocumentKit`; tests | `EMathicaDocument`、命令模型、package layout 协议层 | MathCore | `swift test` 通过，但仅 1 个导入级测试 |
| `EMathicaFormulaDisplayKit` | libraries `EMathicaFormulaDisplayCore`, `EMathicaFormulaDisplaySwiftUI`; tests | 公式排版与 SwiftUI 渲染 | none | `swift test` 通过，114 tests |
| `EMathicaThemeKit` | library `EMathicaThemeKit`; tests | 主题、配色、基础 UI style | none | `swift test` 通过，3 tests |
| `EMathicaHomeFeature` | library `EMathicaHomeFeature`; tests | CoreHome 状态、项目列表、首页交互 | DocumentKit, ThemeKit, WorkspaceKit | `swift test` 通过，但仅 1 个导入级测试 |

### 2.2 eMathica Xcode Project

`xcodebuild -project eMathica/eMathica.xcodeproj -list` 显示：

- Targets: `eMathica`, `eMathicaTests`, `eMathicaUITests`
- Schemes: `eMathica` 及本地 package schemes

### 2.3 OpenMathInkCollector Xcode Project

`xcodebuild -project OpenMathInkCollector/OpenMathInkCollector/OpenMathInkCollector.xcodeproj -list` 显示：

- Target: `OpenMathInkCollector`
- Scheme: `OpenMathInkCollector` 及本地 package schemes

## 3. App-Level Module Inventory

### 3.1 eMathica App

| Module | Main Entry | Primary Files | Actual Responsibility |
| --- | --- | --- | --- |
| App startup | `EMathicaApp` | `eMathica/eMathica/App/EMathicaApp.swift:5-26` | 组装 `LocalProjectStore`、`AppNavigationState`，注入 `AppRootView` |
| App root / navigation | `AppRootView` | `eMathica/eMathica/App/AppRootView.swift:10-129` | 首页与 workspace 路由切换，创建 `CoreHomeState`，桥接 module provider |
| Navigation state | `AppNavigationState` | `eMathica/eMathica/App/AppNavigationState.swift` | 打开/关闭 workspace，转发保存、重命名、返回首页 |
| CoreHome | `CoreHomeView` + `CoreHomeState` | `SharedLibraries/EMathicaHomeFeature/.../CoreHomeState.swift` | 最近项目、创建项目、打开项目、重命名、删除/移动 |
| Project storage | `LocalProjectStore` | `eMathica/eMathica/Services/LocalProjectStore.swift` | 真实本地 package 目录读写与 preview 存储 |
| Workspace shell | `WorkspaceView` + `WorkspaceState` | `SharedLibraries/EMathicaWorkspaceKit/...` | Workspace UI、命令分发、撤销重做、选择、输入、检查器 |
| Plane | `PlaneWorkspaceModuleProvider` | `eMathica/eMathica/CalculatorModules/Plane/...` | 2D 函数与基础几何主路径 |
| Space | `SpaceWorkspaceModuleProvider` | `eMathica/eMathica/CalculatorModules/Space/...` | 3D 基础几何交互与线框渲染 |
| Data / Modeling / Music / Notes | `DefaultWorkspaceModuleProvider` | `eMathica/eMathica/CalculatorModules/...PlaceholderView.swift` | 当前为占位页面，不具备真实功能闭环 |
| Preview / thumbnail | `ProjectPreviewRenderer` | `eMathica/eMathica/CoreHome/Preview/ProjectPreviewRenderer.swift` | 根据 document 生成 PNG 缩略图 |
| Plugin system | `PluginSystem` folder | `eMathica/eMathica/PluginSystem/*.swift` | 目前只有 manifest/protocol/result/error 类型定义，无真实加载系统 |

### 3.2 Shared Domain Modules

| Shared Module | Main Reality |
| --- | --- |
| `EMathicaMathCore` | 真正承载 `Expr`、`ExprEvaluator`、图形语义分类、2D/3D 数学对象与采样部分能力 |
| `EMathicaMathInputCore` | 真正承载 `MathInputSession`、编辑 AST、编辑引擎、简单 LaTeX/source parser、硬件键盘映射 |
| `EMathicaWorkspaceKit` | 真正承载 workspace 壳层与命令总线，但也混入了较多 Plane/structured-input 语义桥接逻辑 |
| `EMathicaDocumentKit` | 真正承载 `EMathicaDocument` 与 `DocumentCommand`；`.emathica` package 管理仍未完成 |
| `EMathicaFormulaDisplayKit` | 独立公式排版核心，测试较完整 |

## 4. Inter-Repo Dependency Reality

### 4.1 Main Runtime Dependencies

实际主路径依赖关系：

1. `eMathica App`
2. `EMathicaHomeFeature`
3. `EMathicaWorkspaceKit`
4. `EMathicaDocumentKit`
5. `EMathicaMathCore`
6. `EMathicaMathInputKit`
7. `EMathicaFormulaDisplayKit`
8. `EMathicaThemeKit`

### 4.2 Collector Dependencies

`OpenMathInkCollector` 当前真实依赖：

- `EMathicaMathInputCore`
- `EMathicaThemeKit`
- `EMathicaFormulaDisplayKit` resolved in package graph, 但主证据显示核心强依赖是 `MathInputCore`

证据：

- `CollectorMathInputState` 直接包装 `MathInputSession`
- 导出样本时保存 AST JSON、LaTeX、sourceText、computeExpression

### 4.3 Non-Runtime Repos

| Repo | Runtime Dependency Reality |
| --- | --- |
| `OpenMathInkDataset` | 当前未发现被 App 或 Collector 直接作为代码依赖使用 |
| `eMathica-Hub` | 当前未发现被 `eMathica` 或 `SharedLibraries` 编译依赖；更像文档/资源/实验资料库 |

## 5. Repetition / Boundary Notes

当前最重要的边界与重复现实：

1. Plane 采样存在多路径并存
   - 语义路径：`PlaneSemanticIntentResolver` + `PlaneFallbackSamplingService`
   - legacy 路径：`PlaneLegacyExplicitSampling`
   - 主渲染与 hit test 仍部分依赖 legacy

2. Preview 体系存在重复/并行实现风险
   - `ProjectPreviewRenderer.swift` 内部存在两个 `enum ProjectPreviewRenderer` 声明位置
   - 文件同时包含 semantic/fallback 预览逻辑与 legacy explicit sampling 路径

3. WorkspaceKit 承担了本不完全属于 workspace 的数学语义桥接
   - `MathNodeSemanticLowering.swift` 位于 `EMathicaWorkspaceKit`
   - structured-input 到 `Expr` lowering 尚未完全独立到数学核心或输入核心

4. DocumentKit 中 package 正式文件管理尚未完成
   - 实际运行依赖 `LocalProjectStore`
   - `ProjectFileManagerPlaceholder` 仍是 TODO

## 6. Independent Buildability

| Repo / Package | Independent Build/Test Reality |
| --- | --- |
| `SharedLibraries/EMathicaMathCore` | 可独立测试 |
| `SharedLibraries/EMathicaMathInputKit` | 可独立测试 |
| `SharedLibraries/EMathicaWorkspaceKit` | 可独立测试 |
| `SharedLibraries/EMathicaFormulaDisplayKit` | 可独立测试 |
| `SharedLibraries/EMathicaDocumentKit` | 可独立测试，但测试覆盖极弱 |
| `SharedLibraries/EMathicaThemeKit` | 可独立测试 |
| `SharedLibraries/EMathicaHomeFeature` | 可独立测试，但测试覆盖极弱 |
| `eMathica` | iOS Simulator build 成功 |
| `OpenMathInkCollector` | iOS Simulator build 成功 |
| `OpenMathInkDataset` | 未发现可构建工程 |
| `eMathica-Hub` | 未发现可构建主工程 |

