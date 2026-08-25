# WorkspaceInfrastructure — Design

## Purpose

WorkspaceInfrastructure 对应 `EMathicaWorkspaceKit`，是计算器工作区的基础设施包。它回答"工作区如何组织"：视图/状态/布局、工具系统、对象面板、检查器、输入集成、命令系统、工具栏如何协作，使各种数学模块（Calculator 模块）能够在统一宿主中运行与编排。

## Product Goal

让工作区成为模块宿主与命令编排层：模块通过 `WorkspaceModuleProviding` / `CalculatorModuleType` 接入，命令在统一上下文中执行，对象在面板与检查器中以一致的方式呈现，输入经结构化路径进入语义层。目标是模块可插、命令可编排、语义可诊断。

## Core Concept

- 工作区是模块宿主与命令编排层：工作区负责承载模块、编排命令与工具，而不是自行实现具体数学语义。
- WorkspaceEffect 仅限瞬态表现：命令/工具产生的效果若为瞬态呈现，只做表现层处理，不构成持久文档变更。
- 语义降级显式诊断：当输入无法完整提升为语义时，以显式、可诊断的方式降级（StructuredInput），而不是静默失败。
- 几何依赖树集中在 ObjectPanel：几何对象的依赖关系在对象面板中呈现与维护。

## Architecture Idea

工作区基础设施按职责组织为多个目录：

- Workspace 核心：`WorkspaceView` / `WorkspaceState` / `WorkspaceLayout`、`WorkspaceConfiguration`、`WorkspaceModuleProviding`、`CalculatorModuleType`。
- Commands/：模块与工作区命令处理，衔接命令系统。
- Tools/ 与 Toolbar/：工具定义（图标/动作/分组）与浮动工具组呈现。
- ObjectPanel/：代数对象面板与几何依赖树。
- Inspector/：几何检查器面板。
- Input/ 与 Keyboard/：草稿数学、公式编辑、键盘捕获与公式编辑器视图。
- History/：已删除对象历史与会话历史。
- StructuredInput/：语义降级、诊断展示。
- Protocols/ 与 Shared/：Canonicalizers、Navigation、Naming 服务、formatters、icons、stubs。

## Architecture Idea (continued)

输入路径采用结构化语义：公式/草稿经 canonicalization 与语义降级进入 `FormulaSemanticState`，诊断以显式方式呈现。依赖注入经协议（`GeometryDependencyServiceProtocol`、`InputCanonicalizerProtocol`、`SemanticIntentAdapterProtocol` 等），保证模块可替换。

依赖边界以 `Package.swift` 实际声明为准（共 9 个依赖，含 `EMathicaGeometryCore`、`EMathicaSamplingEngine`、`EMathicaCommandKit`、`EMathicaFormulaDisplayKit`、`EMathicaFormulaKeyboardKit` 等），README 所列 4 个依赖为过时描述。

## Design Constraints

- WorkspaceEffect 仅用于瞬态表现，不得携带持久文档变更。
- 语义降级必须显式并带诊断，禁止静默吞掉输入语义。
- 测试上下文不得用空解析 stub 替代真实解析器（已知 P1 问题来源）。
- 依赖清单以 `Package.swift` 为准，README 依赖描述需保持同步。
- 本设计不涉及具体 Bug、临时实现细节或单次修改记录。
