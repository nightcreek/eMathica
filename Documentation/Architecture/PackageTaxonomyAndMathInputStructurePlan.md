# Package Taxonomy And MathInput Structure Plan

> **Date:** 2026-06-30
> **Scope:** 仅固化架构规划，不迁移源码，不修改 Xcode project，不修改 `Package.swift`，不删除任何文件。

---

## 1. 目标

本文件用于固化 eMathica 生态后续采用的 **Package-first / App-as-shell** 架构原则，并明确以下核心边界：

- Package 分类与归属；
- MathInput 与 MathStructure / AST 的职责切分；
- FormulaDisplay 的定位；
- Canvas、Document、ProjectStore、Contracts 的边界；
- App 本体应保留的最薄职责；
- Package、Target、File 三层的关系。

本规划面向未来演进，不要求本轮做任何源码迁移。

---

## 2. 总体架构原则

### 2.1 Package-first

eMathica 生态采用 **Package-first** 架构。

含义是：

- 稳定业务系统优先进入 Package；
- App 本体只保留启动入口、平台生命周期 glue、资源挂载、AppRootView、AppNavigationState、AppRoute，以及极薄的组合层；
- 不应因为“当前只被一个 App 使用”而把大块业务逻辑长期留在 App 内部；
- Shared module 应进入共享 Package；
- App-private module 也应尽量进入 App-private Package；
- App 只作为宿主壳层，不应成为业务源码垃圾桶。

### 2.2 Package 是独立完整系统

Package 不是 App 目录下的“子文件夹而已”，而是一个独立完整系统。

它应尽量满足：

- 可以独立理解；
- 可以独立构建；
- 可以独立测试；
- 可以独立演进；
- 对外暴露尽量少量 public 入口；
- 内部实现默认 `internal`。

### 2.3 Target 是组织层，不是架构层

Target 只是 Package 内部为了：

- 人类阅读；
- 文件组织；
- 依赖可视化；
- 局部隔离 Core / UI / Bridge / Export 职责

而采用的可选整理层。

结论：

- 小 Package 可以只有一个 target；
- 大 Package 在文件变多，或者 Core / UI / Bridge / Export 职责混杂，或者需要选择性依赖时，再拆多个 target；
- Target 不应反过来定义领域边界，领域边界先于 Target 存在。

### 2.4 File 是具体功能实现单元

File 是最小实现单元。

规划上应遵循：

- 领域概念先归类到 Package；
- 再决定是否需要多 target；
- 最后按文件拆分；
- 不要为了“文件还不多”而推迟 Package 化。

---

## 3. 顶层 Package 分类

未来统一采用以下顶层目录：

```text
Packages/
shared/
emathica-only/
openmathink-only/
```

这组目录是未来目标 Package 布局。当前物理 package root 仍然是 `SharedLibraries/`，不要把这里写成已经完成迁移后的现状。

其中：

- `shared/` 只放 eMathica App 与 OpenMathInkCollector 都真实需要的底层能力；
- `emathica-only/` 只服务 eMathica 数学创作 / 计算 / 画布 / 项目系统；
- `openmathink-only/` 只服务 OpenMathInkCollector 数据采集工具。

### 3.1 shared

`shared/` 只放两边都真实需要的基础能力。

当前应归入 shared 的方向包括：

- `EMathicaMathStructure`
- `EMathicaFormulaDisplay`
- `EMathicaMathInput`
- `OpenMathInkCore`

这里 **不要** 创建泛化的 `EMathicaCoreTypes`。

原因：

- `CoreTypes` 命名过大，容易变成不明确的全局类型垃圾桶；
- 基础类型应优先归属到具体系统中；
- 例如公式 ID 属于 `MathStructure`，stroke ID 属于 `OpenMathInkCore`，文档 ID 属于 `EMathicaDocument`。

### 3.2 emathica-only

`emathica-only/` 只服务 eMathica 的数学创作、计算、画布、项目系统。

当前包括：

- `EMathicaTheme`
- `EMathicaDocument`
- `EMathicaProjectStore`
- `EMathicaCanvas`
- `EMathicaCAS`
- `EMathicaGraphing`
- `EMathicaSampling`
- `EMathicaHomeFeature`
- `EMathicaPlaneFeature`
- `EMathicaSpaceFeature`
- `EMathicaNotebookFeature`
- `EMathicaModuleContracts`

### 3.3 openmathink-only

`openmathink-only/` 只服务 OpenMathInkCollector 数据采集工具。

当前包括：

- `OpenMathInkCollectorTheme`
- `OpenMathInkDataset`
- `OpenMathInkCollectorCore`
- `OpenMathInkCollectorHandwriting`
- `OpenMathInkCollectorFiles`
- `OpenMathInkCollectorDatasetExport`
- `OpenMathInkCollectorOnboarding`
- `OpenMathInkCollectorSettings`
- `OpenMathInkCollectorFeature`

OpenMathInkCollector 的定位是 **数据采集工具**，不是第二个 eMathica。

因此它不应依赖：

- Canvas
- CAS
- Graphing
- Sampling
- Workspace
- Plane
- Space
- Notebook

这些能力属于 eMathica 创作系统，不属于采集工具的核心依赖面。

---

## 4. App Shell 边界

App 本体只保留以下职责：

- 启动入口；
- `AppRootView`；
- `AppNavigationState`；
- `AppRoute`；
- 平台生命周期 glue；
- 资源挂载；
- 极薄的 composition / wiring 层。

App 不是业务系统的归宿。

### 4.1 App 内允许保留的内容

App 内允许保留：

- 启动代码；
- 路由选择；
- Scene / life-cycle glue；
- 仅用于把多个 Package 串起来的最薄组合层；
- 平台资源挂载；
- 极少量不值得单独下沉的入口适配。

### 4.2 App 内不应长期保留的内容

App 内不应长期保留：

- 大块业务源码；
- 稳定且可独立构建的模块；
- 输入系统；
- 画布系统；
- 文档系统；
- 项目存储系统；
- 公式显示系统；
- 采样 / 计算 / 图形判定系统；
- 采集工具的核心业务层。

---

## 5. MathInput 设计边界

`EMathicaMathInput` 是 eMathica 的统一数学输入系统，不是单纯的数学键盘。

### 5.1 Keyboard 只是 MathInput 的一个子系统

Keyboard 只是：

- 一个输入源；
- 一个 UI 子系统；
- 一个键盘 profile / layout / panel 的承载层。

它不是整个输入系统本身。

### 5.2 MathInput 负责什么

`EMathicaMathInput` 负责：

- Input Source
- `MathInputSession`
- `input(String)`
- `perform(Action)`
- `MathInputCommand`
- `MathInputCommandParser`
- `EditableFormula`
- `MathCursor`
- `MathSelection`
- `MathPlaceholder`
- `MathInputHistory`
- Keyboard Profile
- Keyboard Panel
- Keyboard Layout
- Keyboard Key

### 5.3 MathInput 不负责什么

`EMathicaMathInput` 不负责：

- CAS
- Evaluator
- Graphing
- Sampling
- Document
- Workspace
- Canvas
- Formula rendering implementation

但 `MathInput` 可以依赖 `FormulaDisplay`，用于：

- 键盘按键显示；
- 输入区预览；
- 候选公式显示。

### 5.4 输入入口

保留统一内容输入入口：

```text
input(String)
```

例如：

- `input("1")`
- `input("+")`
- `input("\\alpha")`
- `input("\\frac{}{}")`
- `input("{}^{}")`

但要明确：

- `input(String)` 只是外部输入源提交数学内容的统一入口；
- 它不是内部唯一表示；
- 编辑操作不要伪装成字符串。

内部流程应是：

```text
input(String)
-> MathInputCommandParser
-> MathInputCommand
-> EditableFormula
```

编辑操作应使用：

- `perform(.deleteBackward)`
- `perform(.moveCursor(.left))`
- `perform(.commit)`

而不是把删除、移动、提交伪装成字符串拼接。

---

## 6. EditableFormula 归属

`EditableFormula` 属于 `EMathicaMathInput`，而不是 `EMathicaMathStructure`。

原因是：

- `EditableFormula` 是编辑态公式；
- 它允许不完整结构；
- 它强依赖光标、选择区、占位符、当前键盘行为、模板插入规则、删除规则、移动规则、输入历史；
- 这些都是 MathInput 的职责，不应污染 MathStructure / AST。

建议链路为：

```text
Input Source
-> input(String) / perform(Action)
-> MathInputSession
-> MathInputCommand
-> EditableFormula
-> FormulaSyntaxNode
-> MathExpression
```

其中：

- `EditableFormula` 属于 `EMathicaMathInput`
- `FormulaSyntaxNode` 属于 `EMathicaMathStructure`
- `MathExpression` 属于 `EMathicaMathStructure`

---

## 7. MathStructure / AST 初步边界

`EMathicaMathStructure` 是 shared package。

它负责：

- `FormulaSyntaxNode`
- `MathExpression`
- LaTeX bridge
- Serialization
- Syntax -> Semantic conversion

它不负责：

- 用户输入过程；
- 光标；
- 键盘；
- 占位符编辑；
- 公式渲染实现；
- CAS 计算；
- 图像采样；
- 文档存储；
- 画布显示。

### 7.1 两类核心结构

`FormulaSyntaxNode`：

- 负责公式写法结构；
- 服务 LaTeX；
- 服务 FormulaDisplay；
- 服务 Collector 标注预览；
- 服务 Document 存储。

`MathExpression`：

- 负责数学语义结构；
- 服务 CAS；
- 服务 Graphing；
- 服务 Sampling；
- 服务表达式分析；
- 服务数学对象依赖。

### 7.2 说明

本轮只固化边界，不定义完整 Swift enum。

AST 的内部层次、节点枚举、桥接协议等后续单独讨论。

---

## 8. FormulaDisplay 设计边界

`EMathicaFormulaDisplay` 是 shared package。

它使用 **LaTeX** 作为公式渲染基础。

原因：

- LaTeX 渲染方案成熟；
- LaTeX 代码通用性高；
- eMathica 与 OpenMathInkCollector 都需要一致的公式显示效果；
- 数学键盘按键显示可以直接使用 LaTeX；
- OpenMathInkCollector 需要显示真实目标公式与标注预览。

### 8.1 FormulaDisplay 负责什么

`EMathicaFormulaDisplay` 负责：

- LaTeX -> 可见公式
- `FormulaSyntaxNode` -> LaTeX -> 可见公式
- `MathExpression` -> LaTeX -> 可见公式
- 键盘按键公式显示
- 输入区公式预览
- Collector 标注目标公式显示
- eMathica 对象区 / 笔记 / 画布文字中的基础公式显示

### 8.2 FormulaDisplay 不负责什么

`EMathicaFormulaDisplay` 不负责：

- Canvas 坐标系统；
- Plane / Space 对象布局；
- Workspace 状态；
- CAS 计算；
- Graphing；
- Sampling；
- 插件 runtime。

### 8.3 依赖方向

建议依赖方向为：

- `MathInput` 可以依赖 `FormulaDisplay`
- `FormulaDisplay` 可以依赖 `MathStructure`
- `FormulaDisplay` 不应该依赖 `MathInput`

---

## 9. Canvas / Feature / Workspace 边界

### 9.1 EMathicaCanvas

`EMathicaCanvas` 是 `emathica-only`。

Canvas 负责二维和三维画布显示，包括：

- 二维 / 三维画布显示基础；
- viewport；
- 缩放 / 平移；
- 图层管理；
- 图形对象绘制入口；
- 显示高亮基础；
- 将其他系统生成的绘图结果画出来。

Canvas 不负责：

- CAS；
- 公式解析；
- 函数采样本身；
- 项目存储；
- 首页作品管理；
- 数据采集。

### 9.2 PlaneFeature / SpaceFeature

`EMathicaPlaneFeature` 与 `EMathicaSpaceFeature` 是具体计算器种类 + Feature 组合层。

它们不应直接实现底层算法，而应组合调用：

- Canvas
- CAS
- Graphing
- Sampling
- MathInput
- FormulaDisplay
- MathStructure

### 9.3 Canvas 与 Feature 的关系

Canvas 是显示基础设施。

PlaneFeature / SpaceFeature 是产品功能组合层。

因此：

- PlaneFeature 属于 Canvas 生态；
- 但不应物理塞进 Canvas package；
- 它们应通过清晰依赖调用 Canvas，而不是把产品逻辑写进基础设施包。

### 9.4 Workspace 的暂定定位

Workspace 暂时不作为独立 package。

它更像 eMathica App 的封装 / 组合层，负责：

- 当前调用的画板种类；
- 启用的 tools；
- 使用哪个 keyboard；
- 当前画板配置；
- feature 组合与路由。

如果未来 Workspace 变成稳定可独立构建系统，再单独评估是否 package 化。

---

## 10. Document / ProjectStore 边界

### 10.1 EMathicaDocument

`EMathicaDocument` 是 `emathica-only`。

它负责：

- `.emathica` 文件定义；
- eMathica 作品文档结构；
- 临时存储的过程内容；
- 作品内部数据结构；
- 未来导入 / 导出格式。

### 10.2 EMathicaProjectStore

`EMathicaProjectStore` 是 `emathica-only`。

它负责：

- 首页显示作品；
- 最近使用；
- 项目列表；
- 项目缩略图索引；
- 本地作品入口。

### 10.3 Document 与 ProjectStore 的边界

边界应明确为：

- `ProjectStore` 负责“有哪些作品、首页怎么展示”；
- `Document` 负责“一个作品文件里面是什么”。

两者不要混成一个泛化的存储桶。

### 10.4 OpenMathInkDataset / SampleManifest

`OpenMathInkDataset` / `SampleManifest` 属于 `openmathink-only`。

它们不属于 `EMathicaDocument`。

采集数据集与 eMathica 作品文档是两套不同系统。

---

## 11. CAS / Graphing / Sampling 边界

这三者均为 `emathica-only`。

### 11.1 EMathicaCAS

职责：

- 表达式规范化；
- 计算；
- 求值。

### 11.2 EMathicaGraphing

职责：

- 判断图像类型；
- 生成 `GraphIntent`。

### 11.3 EMathicaSampling

职责：

- 根据 `GraphIntent` 采样。

### 11.4 EMathicaCanvas

职责：

- 显示采样结果。

### 11.5 链路

大致链路应为：

```text
MathStructure
-> CAS
-> Graphing
-> Sampling
-> Canvas
```

### 11.6 依赖范围

CAS / Graphing / Sampling 不属于 OpenMathInkCollector 依赖范围。

采集工具不应回头依赖这些 eMathica 创作能力。

---

## 12. ModuleContracts 边界

当前不使用 `PluginSystem` 这个名称。

建议使用：

`EMathicaModuleContracts`

### 12.1 职责

`EMathicaModuleContracts` 负责：

- 定义 eMathica 内部模块之间调用的稳定协议；
- 作为未来插件 API 的候选来源；
- 后期再决定哪些 contract 可以开放给插件，哪些只能内部使用。

### 12.2 非职责

它不是插件运行时。

未来如果需要真正插件系统，再单独设计：

- `EMathicaPluginContracts`
- `EMathicaPluginRuntime`

---

## 13. 分层关系摘要

推荐理解为以下层次：

```text
App Shell
  -> Package Composition
    -> Feature Packages
      -> Core Packages
        -> File-level implementations
```

### 13.1 典型依赖方向

```text
Input Source
  -> EMathicaMathInput
  -> EMathicaMathStructure
  -> EMathicaFormulaDisplay

MathExpression
  -> EMathicaCAS
  -> EMathicaGraphing
  -> EMathicaSampling
  -> EMathicaCanvas

EMathicaDocument
  -> EMathicaProjectStore
  -> EMathicaHomeFeature

OpenMathInkCollectorCore
  -> OpenMathInkCollectorHandwriting
  -> OpenMathInkCollectorFiles
  -> OpenMathInkCollectorDatasetExport
```

### 13.2 不推荐的反向依赖

以下反向依赖应尽量避免：

- Canvas 反向依赖 CAS / Document / ProjectStore；
- FormulaDisplay 反向依赖 MathInput；
- MathStructure 反向依赖输入过程；
- OpenMathInkCollector 反向依赖 eMathica 创作系统；
- App 反向承载大块业务逻辑。

---

## 14. 命名约束

### 14.1 推荐命名方式

推荐使用明确系统名：

- `EMathicaMathStructure`
- `EMathicaFormulaDisplay`
- `EMathicaMathInput`
- `OpenMathInkCore`
- `EMathicaDocument`
- `EMathicaProjectStore`
- `EMathicaCanvas`
- `EMathicaCAS`
- `EMathicaGraphing`
- `EMathicaSampling`
- `EMathicaModuleContracts`

### 14.2 不推荐的命名方式

不推荐：

- `EMathicaCoreTypes`
- `CommonCore`
- `SharedCore`
- 过度抽象的全局类型桶命名

原则是：

- 名字必须指向具体系统；
- 基础类型不要游离在系统之外。

---

## 15. 现阶段决策记录

### 15.1 本轮固化的结论

- eMathica 生态采用 Package-first / App-as-shell；
- App 只保留极薄 shell；
- 稳定业务系统尽量 Package 化；
- Package 是独立完整系统；
- Target 是组织层，不是领域边界；
- File 是实现单元；
- `EMathicaMathInput` 是统一数学输入系统，不是单纯键盘；
- `EditableFormula` 属于 `EMathicaMathInput`；
- `EMathicaMathStructure` 负责 Syntax / Semantic / Serialization / LaTeX bridge；
- `EMathicaFormulaDisplay` 负责 LaTeX 显示体系；
- `EMathicaCanvas`、`EMathicaCAS`、`EMathicaGraphing`、`EMathicaSampling` 属于 eMathica 创作系统；
- `EMathicaDocument` 与 `EMathicaProjectStore` 边界必须分开；
- `EMathicaModuleContracts` 取代 `PluginSystem` 作为内部契约名称；
- OpenMathInkCollector 是数据采集工具，不应依赖 eMathica 创作系统。

### 15.2 本轮不做的事

本轮不做：

- 源码迁移；
- Xcode project 修改；
- `Package.swift` 修改；
- 文件删除；
- 目录移动；
- 目录重命名；
- 业务逻辑修改；
- CAS / Graphing / Sampling / Workspace / ProjectStore 运行逻辑改动。

---

## 16. 后续建议

如果后续需要把这份规划继续推进到可执行层，建议按以下顺序展开：

1. 先补 `shared/` 的边界图；
2. 再补 `EMathicaMathInput` 的输入命令图；
3. 再补 `MathStructure / FormulaDisplay` 的依赖矩阵；
4. 再补 `emathica-only` 与 `openmathink-only` 的包拆分清单；
5. 最后再决定哪些 App 内残留属于 `App-private Package Candidate`，哪些已经是 `Stale Residue`。
