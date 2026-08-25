# eMathica Formula Rendering Baseline Report

## 1. Baseline Goal

本轮基准 fixture 的目的不是证明“渲染已经正确”，而是把正式项目文件链路固定下来，隔离出以下问题到底出现在哪一段：

`.emathica`
→ `LocalProjectStore`
→ `EMathicaDocument`
→ `MathObject.expression`
→ `WorkspaceObjectFormulaSource`
→ `FormulaDisplayDocument` / `rawValue`
→ `FormulaReadOnlyDisplayResolver`
→ `FormulaDisplayView`
→ SwiftMath / legacy backend

本轮明确绕过：

- MathInput 实时输入
- EditorState 现场编辑
- Editor Preview
- cursor / selection / placeholder 编辑态
- 软件键盘与实体键盘输入

## 2. Fixture Location

- Fixture package:
  [`FormulaRenderingBaseline.emathica`](/Users/night_creek/开发/eMathica-main/eMathica/DebugFixtures/FormulaRenderingBaseline.emathica)
- Metadata:
  [`metadata.json`](/Users/night_creek/开发/eMathica-main/eMathica/DebugFixtures/FormulaRenderingBaseline.emathica/metadata.json)
- Document payload:
  [`document.json`](/Users/night_creek/开发/eMathica-main/eMathica/DebugFixtures/FormulaRenderingBaseline.emathica/document.json)
- Builder:
  [`FormulaRenderingBaselineFixture.swift`](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/Infrastructure/FormulaRenderingBaselineFixture.swift)
- Debug importer:
  [`FormulaRenderingBaselineFixtureImporter.swift`](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/Infrastructure/FormulaRenderingBaselineFixtureImporter.swift)
- Debug open entry:
  [`AppRootView.swift`](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/AppRootView.swift)
- Verification tests:
  [`FormulaRenderingBaselineFixtureTests.swift`](/Users/night_creek/开发/eMathica-main/eMathica/eMathicaTests/FormulaRenderingBaselineFixtureTests.swift)

## 3. Real File Format

以当前代码现实为准，最小可打开项目包是目录式 `.emathica` package，而不是压缩包或单文件。

真实文件：

- `metadata.json`
- `document.json`
- `preview.png` 为可选

证据：

- 打开/保存目录布局定义在 [`EMathicaPackageLayout.swift`](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/Package/EMathicaPackageLayout.swift)
- `LocalProjectStore.loadProject(id:)` 读取 [`document.json`](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/EMathicaDocument.swift) 恢复文档，`listProjects()` 读取 `metadata.json` 建最近项目列表，见 [`LocalProjectStore.swift`](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/Services/LocalProjectStore.swift)

## 4. Object Inventory

总对象数：`48`

分组与数量：

- Group A 普通字符：6
- Group B 上标：6
- Group C 下标和上下标：5
- Group D 根号：6
- Group E 分数：6
- Group F 括号和定界符：7
- Group G 运算符：8
- Group H 综合公式：5

对象命名采用 `A01` ~ `H05`，对象名本身就是人工检查索引。

主要定义位置：

- [`FormulaRenderingBaselineFixture.swift:52`](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/Infrastructure/FormulaRenderingBaselineFixture.swift:52)

## 5. Data Representation Strategy

### Group A: structured objects

大部分基准对象采用 structured 存储，builder 会尽量生成并落盘以下字段：

- `displayText`
- `rawInput`
- `originalLatex`
- `editorASTData`
- `sourceExpression`
- `computeExpression`

目的：

- 让对象恢复后优先走 `editorASTData` / `sourceExpression`
- 让 ObjectPanel 能生成真实 `FormulaDisplayDocument`

### Group B: compatibility objects

少量对象故意只保存字符串兼容字段，不保存 `editorASTData` 和 `sourceExpression`，用于验证 fallback 路径。

当前包含的兼容对象：

- `F03` `\left(x+y\right)`
- `F04` `\left(\frac{x}{y}\right)`
- `F05` `[x+y]`
- `F06` `\{x+y\}`
- `H04` `\left(\frac{x+1}{x-1}\right)^2`
- `H05` `y=\frac{-b\pm\sqrt{b^2-4ac}}{2a}`

证据：

- [`FormulaRenderingBaselineFixture.swift:88`](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/Infrastructure/FormulaRenderingBaselineFixture.swift:88)
- [`FormulaRenderingBaselineFixture.swift:106`](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/Infrastructure/FormulaRenderingBaselineFixture.swift:106)

## 6. Real Load Chain

### 6.1 Disk to document

链路：

`.emathica` package
→ `LocalProjectStore.loadProject(id:)`
→ decode `EMathicaDocument`
→ restore `[MathObject]`

证据：

- [`LocalProjectStore.swift`](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/Services/LocalProjectStore.swift)
- [`EMathicaDocument.swift`](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/EMathicaDocument.swift)

### 6.2 Object to read-only formula source

ObjectPanel 主路径：

`MathObject.expression`
→ `WorkspaceObjectExpressionDisplayResolver.editorState(for:)`
→ `FormulaInputState(editorState:)`
→ `MathInputProjectionAdapter.displayDocument(from:)`
→ `WorkspaceObjectFormulaSource.make(for:)`
→ `FormulaReadOnlyDisplayResolver`

证据：

- [`WorkspaceObjectFormulaSource.swift:29`](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/WorkspaceObjectFormulaSource.swift:29)

恢复优先级：

1. `editorASTData`
2. `sourceExpression` 通过 `SimpleMathParser.parseSource`
3. 否则退回字符串 markup 路径

证据：

- [`WorkspaceObjectRowView.swift`](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/WorkspaceObjectRowView.swift)
- [`WorkspaceState.swift:1232`](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift:1232)

### 6.3 Raw fallback path

没有 editor state 时，markup 优先级是：

1. 特殊 rawInput 前缀 `\parametric{` / `\piecewise{`
2. `displayText`
3. `originalLatex`
4. `rawInput`

证据：

- [`WorkspaceObjectRowView.swift:616`](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/WorkspaceObjectRowView.swift:616)

## 7. Surface Reality

### ObjectPanel

当前最接近“正式结构化只读显示”。

现实链路：

`MathObject`
→ `WorkspaceObjectFormulaSource.make(for:)`
→ structured object 可带 `FormulaDisplayDocument`
→ `FormulaDisplayView(document:...)`
→ backend resolver

结论：

- 这是本轮最关键的 baseline surface。
- 它能够验证 `.emathica` 恢复后的结构化显示是否连通。

### Inspector

当前并不完整复用 ObjectPanel 的 structured `document`。

现实链路：

`WorkspaceObjectFormulaSource.make(for:)`
→ `InspectorFormulaSourceBuilder.primaryDisplaySource(for:)`
→ 仅复制 `rawValue` / `fallbackText`
→ `.surface = .inspector`
→ 重新走 rawValue 渲染

证据：

- [`InspectorFormulaSourceBuilder.swift:49`](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Inspector/InspectorFormulaSourceBuilder.swift:49)

结论：

- Inspector 是正式只读显示 surface，但当前不是“携带同一个 `FormulaDisplayDocument` 到 Inspector”。
- 因此它可用于验证 surface 一致性问题，但不能证明它与 ObjectPanel 完全同链路。

### Canvas

当前不属于本轮同一公式渲染链路。

现实情况：

- Plane 画布对象标签仍通过 `Canvas` + `Text(label)` 绘制
- 尚未进入 `FormulaDisplayDocument` / SwiftMath 只读链路

证据：

- [`PlaneObjectRendererView.swift`](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/CalculatorModules/Plane/Views/PlaneObjectRendererView.swift)

结论：

- 本轮不能用此 fixture 证明 Canvas 已与 ObjectPanel / Inspector 一致。
- 如果用户在 Canvas 看到不同表现，这首先是 surface 差异，不应直接归咎于 `.emathica` 恢复。

## 8. Debug Open Entry

本轮新增 Debug-only 打开入口：

- Home 页按钮：`Open Formula Rendering Baseline`

作用：

- 从仓库内 fixture 目录读取 package
- 复制到真实 `LocalProjectStore` 项目目录
- 调用正常项目打开链路

不会做的事：

- 不直接构造 `WorkspaceState`
- 不直接注入对象数组
- 不直接调用 renderer

证据：

- [`AppRootView.swift`](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/AppRootView.swift)
- [`FormulaRenderingBaselineFixtureImporter.swift`](/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/Infrastructure/FormulaRenderingBaselineFixtureImporter.swift)

## 9. Automated Verification Status

### 9.1 Builder / fixture consistency tests

已编写测试覆盖：

- fixture inventory
- committed fixture 与 builder 一致
- 通过 `LocalProjectStore` 加载
- structured object 的 `FormulaDisplayDocument` 恢复
- compatibility object 的 markup 路径恢复
- 基础几何合理性检查
- Inspector primary line 可渲染性检查

测试文件：

- [`FormulaRenderingBaselineFixtureTests.swift`](/Users/night_creek/开发/eMathica-main/eMathica/eMathicaTests/FormulaRenderingBaselineFixtureTests.swift)

### 9.2 Current reality

这些测试目前没有完整跑通，不是因为本轮新增代码编译失败，而是因为现有 `eMathicaTests` target 已经存在无关编译错误。

本轮实际遇到的既有阻塞包括：

- `MathKeyboardVisualMetrics` 缺少若干属性
- `PlatformThumbnailImage` 缺失
- `ProjectThumbnailImageLoader` 缺失
- 多个既有测试文件依赖当前不可编译的预览/缩略图符号

结论：

- 当前自动测试覆盖已经落地到代码层。
- 但它们仍受整个 `eMathicaTests` 目标现有编译状态阻塞。

## 10. Build Reality

### Debug build

命令：

```bash
xcodebuild \
  -project eMathica/eMathica.xcodeproj \
  -scheme eMathica \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/emathica_baseline_build_dd \
  CODE_SIGNING_ALLOWED=NO \
  build
```

结果：

- `BUILD SUCCEEDED`

说明：

- fixture builder
- fixture importer
- Debug 打开入口

均已进入真实 App 构建。

### Release build

命令：

```bash
xcodebuild \
  -project eMathica/eMathica.xcodeproj \
  -scheme eMathica \
  -configuration Release \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/emathica_baseline_release_dd \
  CODE_SIGNING_ALLOWED=NO \
  build
```

结果：

- `BUILD SUCCEEDED`

说明：

- 本轮新增入口没有破坏 Release 构建。
- 是否在 Release 隐藏该入口，仍应以实际 `#if DEBUG` 代码和运行时 UI 为准做人工确认。

## 11. Manual Verification Entry

当前最真实的人工检查方式：

1. Debug 构建运行 App。
2. 在 Home 页点击 `Open Formula Rendering Baseline`。
3. 通过正常项目打开流程进入 Workspace。
4. 逐项检查对象名 `A01` ~ `H05`。

建议优先检查：

- ObjectPanel
- Inspector

Canvas 只作为“当前未统一 surface 的对照项”，不要把它当成本轮同链路结论。

## 12. What This Baseline Can Answer

如果 ObjectPanel structured 对象也显示异常，则问题已不再局限于 Editor Preview，范围应缩到：

`.emathica` 恢复
→ Object expression restore
→ `FormulaDisplayDocument`
→ `FormulaReadOnlyDisplayResolver`
→ SwiftMath adapter / backend

如果 ObjectPanel 正常、Editor Preview 异常，则问题更可能集中在：

- MathInput projection
- 编辑态实时结构
- cursor / placeholder
- Editor Preview 容器布局

如果 ObjectPanel 正常、Inspector 异常，则优先检查：

- Inspector 只保留 `rawValue` 的重建路径
- surface 容器约束
- multiline / minHeight / width 策略

如果 structured 对象正常、compatibility 对象异常，则优先检查：

- `displayText` / `originalLatex` / `rawInput` 优先级
- 兼容字符串 parser
- 旧对象恢复路径

## 13. Non-Automatic Visual Items

本轮自动验证不能替代人工视觉验收。以下项目仍需用户或后续实机检查确认：

- `abcde` 是否出现 `abc...`
- `x^{a+b}` 是否重叠
- `\sqrt{\frac{x}{y}}` 是否裁切或横线异常
- `\frac{\frac{a}{b}}{\frac{c}{d}}` 是否拥挤或碰撞
- `\sqrt[3]{x}` 的根指标位置
- `y=\frac{-b\pm\sqrt{b^2-4ac}}{2a}` 在 ObjectPanel 与 Inspector 是否一致

## 14. Current Bottom Line

本轮已经建立了一个真实、可打开、可重复导入的 `.emathica` 基准文件，并且它走的是正式项目文件加载链路，而不是 Debug 硬编码对象数组。

当前已确认：

- `.emathica` 真实格式已审计清楚
- baseline fixture 已落盘
- Debug / Release App 构建均通过
- ObjectPanel 是当前最真实的 structured FormulaDisplay baseline surface
- Inspector 是正式只读 surface，但当前仍是 rawValue 重建路径
- Canvas 目前不在同一 FormulaDisplay / SwiftMath 链路内

当前未确认：

- 这些公式在真机或模拟器中的视觉正确性
- 现有 `eMathicaTests` 阻塞解除前的完整自动测试结果
