# eMathica File Format Reality Audit

日期：2026-07-12

## 1. 当前 `.emathica` 的真实形态

结论：

- 当前 `.emathica` 是目录包，不是单文件，也不是压缩包。
- 当前正式打开链路只要求包内存在 `metadata.json` 与 `document.json`。
- `preview.png` 为可选文件。

证据：

- 包扩展名与文件名定义：`[EMathicaPackageLayout.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/Package/EMathicaPackageLayout.swift)`
- 正式本地项目存储实现：`[LocalProjectStore.swift](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/Services/LocalProjectStore.swift)`

## 2. 当前包内真实文件

当前正式代码实际读写：

- `metadata.json`
- `document.json`
- `preview.png`（可选）

证据：

- 创建项目时写入 metadata/document，并尝试更新 preview：`[LocalProjectStore.swift](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/Services/LocalProjectStore.swift)`
- 读取项目时只强制检查 `document.json` 是否存在：`[LocalProjectStore.swift](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/Services/LocalProjectStore.swift)`

## 3. 当前最小可打开 `.emathica` 文件要求

最小要求：

1. 包目录名满足 `<UUID>.emathica`
2. 包内存在合法 `document.json`
3. 包目录存在

注意：

- `metadata.json` 对 `loadProject(id:)` 不是硬前置，但对 `listProjects()` 和 Home 列表可见性是硬要求。
- 因此“可被正式打开且可被 Home 发现”的最小基线应同时包含：
  - `metadata.json`
  - `document.json`

证据：

- `loadProject(id:)` 只检查 package 目录和 `document.json`：`[LocalProjectStore.swift](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/Services/LocalProjectStore.swift)`
- `listProjects()` 通过读取 `metadata.json` 组装最近项目：`[LocalProjectStore.swift](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/Services/LocalProjectStore.swift)`

## 4. 当前清单文件与 schema 入口

当前实际项目清单不是 `project.json`，而是：

- `metadata.json` 对应 `ProjectMetadata`
- `document.json` 对应 `EMathicaDocument`

证据：

- `ProjectMetadata`：`[ProjectMetadata.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/ProjectMetadata.swift)`
- `EMathicaDocument`：`[EMathicaDocument.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/EMathicaDocument.swift)`

## 5. 公式对象实际存储位置

公式对象当前存储在：

- `document.json`
  - `EMathicaDocument.objects: [MathObject]`
  - `MathObject.expression: MathExpression`

证据：

- `EMathicaDocument.objects`：`[EMathicaDocument.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/EMathicaDocument.swift)`
- `MathObject`：`[MathObject.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/MathObject.swift)`
- `MathExpression`：`[MathExpression.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/MathExpression.swift)`

## 6. 公式表达字段的现实优先级

### 6.1 进入“编辑恢复”的优先级

`WorkspaceState.editableExpression(for:)` 当前优先级：

1. `sourceExpression`
2. `rawInput`
3. `originalLatex`
4. `displayText`

证据：

- `[WorkspaceState.swift:1233](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift:1233)`

### 6.2 进入对象区/检查器 FormulaDisplayDocument 的优先级

`WorkspaceObjectExpressionDisplayResolver.editorState(for:)` 当前优先级：

1. `editorASTData` 可解码时，直接恢复 `EditorState`
2. 否则若 `sourceExpression` 非空，则用 `SimpleMathParser.parseSource(sourceExpression)` 重建
3. 否则无 `EditorState`

证据：

- `[WorkspaceObjectRowView.swift:586](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/WorkspaceObjectRowView.swift:586)`

### 6.3 对象区/检查器 raw fallback 的优先级

当拿不到 `EditorState` 时：

1. `displayText`
2. `originalLatex`
3. `rawInput`

特殊例外：

- 若 `rawInput` 以 `\\parametric{` 或 `\\piecewise{` 开头，则优先直接走 `rawInput`

证据：

- `[WorkspaceObjectRowView.swift:611](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/WorkspaceObjectRowView.swift:611)`

## 7. `editorASTData` 是否必需

结论：

- 不是硬必需。
- 但如果希望对象区/检查器稳定进入 `FormulaDisplayDocument` 主路径，`editorASTData` 或可被 `parseSource` 恢复的 `sourceExpression` 至少要有一个。

现实影响：

- 没有 `editorASTData` 时，仍可能通过 `sourceExpression` 恢复 `EditorState`。
- 但对于 parser 当前不支持的公式，缺少 `editorASTData` 会直接掉到 raw/string 路径。

证据：

- 编辑恢复测试：`[PlaneFunctionMetadataSaveLoadTests.swift](/Users/night_creek/开发/eMathica-main/eMathica/eMathicaTests/PlaneFunctionMetadataSaveLoadTests.swift)`
- 解析器能力边界：`[MathEditorSerialization.swift:503](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Serialization/MathEditorSerialization.swift:503)`

## 8. 当前 parser 能力边界对基准文件构造的影响

`SimpleMathParser.parseLatex/parseSource` 当前可直接处理的典型结构：

- 普通字符
- 运算符
- `\frac`
- `\sqrt`
- `\sqrt[n]{...}`
- `^`
- `_`
- `\sin \cos \tan \ln \exp \log`
- `(...)`
- `|...|`

当前不宜假定它能恢复的结构：

- matrix
- cases
- sum
- product
- integral
- limit
- 更复杂环境命令

因此本轮基准文件必须拆为两组：

- Group A：能进入 `FormulaDisplayDocument` 的对象
  - 来源是 `editorASTData`
  - 或者 parser 可恢复的 `sourceExpression`
- Group B：兼容性对象
  - 明确允许只有字符串恢复路径
  - 用来观察 fallback 是否变形

证据：

- `parseCommand` 只覆盖少量命令：`[MathEditorSerialization.swift:538](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Serialization/MathEditorSerialization.swift:538)`
- `MathFormulaProjection` 对多类模板仍退化为 `rawLatex`：`[MathFormulaProjection.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/MathFormulaProjection.swift)`

## 9. 当前正式显示 surface 现实

### 已确认接入 FormulaDisplay / SwiftMath 的正式只读 surface

- ObjectPanel
- Inspector

证据：

- 对象区：`[WorkspaceObjectFormulaSource.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/WorkspaceObjectFormulaSource.swift)`
- 对象区 View：`[WorkspaceObjectRowView.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/WorkspaceObjectRowView.swift)`
- Inspector：`[ObjectInspectorPanel.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Inspector/ObjectInspectorPanel.swift)`

### 当前不应宣称接入同一公式渲染链路的 surface

- Plane canvas 对象标签

现实原因：

- 当前 Plane canvas 标签仍由 `Canvas` 内 `Text(label)` 直接绘制，不走 FormulaDisplay。

证据：

- `[PlaneObjectRendererView.swift:700](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/CalculatorModules/Plane/Views/PlaneObjectRendererView.swift:700)`

## 10. 文件版本与 migration 现实

当前可见版本字段：

- `ProjectMetadata.version` 默认 `"0.1"`

当前未看到独立 migration 层或版本分支 loader。

因此本轮 fixture 应直接生成当前代码原生格式，不应人为构造旧版包。

证据：

- `[ProjectMetadata.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/ProjectMetadata.swift)`
- `LocalProjectStore` 无 migration 分支：`[LocalProjectStore.swift](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/Services/LocalProjectStore.swift)`

## 11. `assets/preview/notebook/plugins` 等字段的现实状态

`ProjectPackageStructure` 中虽定义了：

- `projectJSONPath`
- `assetsPath`
- `previewPNGPath`
- `notebookJSONPath`
- `graphsPath`
- `pluginsPath`

但当前正式本地存储实现并不据此读写真实目录结构。

它们现在属于 document 内记录字段，不是当前 loader 的硬依赖。

证据：

- `ProjectPackageStructure`：`[ProjectPackageStructure.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/ProjectPackageStructure.swift)`
- `LocalProjectStore` 的实际 IO：`[LocalProjectStore.swift](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/Services/LocalProjectStore.swift)`

## 12. 对本轮基准文件构造的直接约束

本轮 `FormulaRenderingBaseline.emathica` 必须满足：

1. 是真实目录包
2. 包名使用固定 UUID 目录名
3. 至少包含 `metadata.json` 与 `document.json`
4. `document.json` 使用当前 `EMathicaPackageCodec` 现实编码格式
5. Group A / Group B 必须分开标记
6. 第一版 fixture 不包含：
   - `\cursor{}`
   - `FormulaDisplayNode.cursor`
   - placeholder 编辑态依赖
   - selection
7. 不能把 Plane canvas 写成“已经验证同一路径”；它当前只能作为对照 surface，不能作为同链路证据

## 13. 推荐实现策略

推荐：

1. 用正式模型生成 `EMathicaDocument`
2. 通过正式 JSON codec 生成 `metadata.json` 与 `document.json`
3. 将产物提交为仓库内真实 `.emathica` fixture
4. Debug 打开入口若需要，必须执行：
   - fixture 包复制/导入到 `LocalProjectStore` 管理目录
   - 再通过 `ProjectStore.loadProject(id:)` + 正式导航打开

不推荐：

- 直接构造 `WorkspaceState`
- 直接把 document 注入 renderer
- 只在 Swift 测试里硬编码公式数组代替 fixture 文件
