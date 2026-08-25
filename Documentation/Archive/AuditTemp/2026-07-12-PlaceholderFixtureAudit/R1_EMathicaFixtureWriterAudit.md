# R1 — EMathica Fixture Writer Audit

## 结论

- 本轮已改为通过 eMathica 正式保存链路生成合法 `.emathica` fixture。
- 当前可验证的正式链路为：
  `FormulaRenderingBaselineFixture.build()`
  → `LocalProjectStore.createProject(metadata:document:)`
  → 写入 `metadata.json` / `document.json`
  → `LocalProjectStore.loadProject(id:)`
  → 复制生成出的合法包到 repo fixture 位置。
- 新 fixture 已重新生成到：
  `/Users/night_creek/开发/eMathica-main/eMathica/DebugFixtures/FormulaRenderingBaseline.emathica`
- 自动验证已覆盖：
  writer → loader round-trip、对象数量、对象名称、正式 loader 打开、FormulaDisplayDocument 生成、SwiftMath 基础渲染。

## 上次 fixture 无法打开的现实原因

### 1. app 当前没有“任意外部 `.emathica` 文件直接打开”入口

证据：

- App 启动只创建 `LocalProjectStore` 和 `AppNavigationState`：
  `/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/EMathicaApp.swift`
- Workspace 打开路径基于 `ProjectStore.loadProject(id:)`，不是外部 URL：
  `/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/AppNavigationState.swift`
- 当前 `App` 目录下未发现 `DocumentGroup`、`onOpenURL`、`UIDocumentPicker`、`fileImporter` 等外部文件打开入口。

因此，仓库中的 `.emathica` fixture 即使内容正确，也不能直接靠“点击 repo 中目录”进入 app 主路径；必须先进入 `LocalProjectStore` 管理的项目目录，再由正式项目列表打开。

### 2. 上次 fixture 不是通过正式 writer 链路产出

本轮前用户明确指出“Codex 直接构造的 `.emathica` 文件无法被 app 打开”。这说明上次文件缺少正式 writer 兼容性证明。

本轮修复方式：

- 不再手写 JSON 或拼目录结构。
- 统一改为调用：
  `/Users/night_creek/开发/eMathica-main/eMathica/eMathica/Services/LocalProjectStore.swift`
  中的真实创建和保存逻辑。

## 当前正式 writer / loader 链路

### Writer

证据：

- `LocalProjectStore.createProject` 写入：
  - `metadata.json`
  - `document.json`
  - 可选 `preview.png`
  文件：
  `/Users/night_creek/开发/eMathica-main/eMathica/eMathica/Services/LocalProjectStore.swift`
- 包布局常量：
  `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/Package/EMathicaPackageLayout.swift`
  - `metadata.json`
  - `document.json`
  - `preview.png`

### Loader

证据：

- `LocalProjectStore.loadProject(id:)` 通过 package URL 读取 `document.json`：
  `/Users/night_creek/开发/eMathica-main/eMathica/eMathica/Services/LocalProjectStore.swift`
- `listProjects()` 依赖 `metadata.json`：
  同文件。

## 最小合法项目结构

根据当前 writer/loader 现实，最小可被正式链路识别的 package 至少需要：

```text
<ProjectID>.emathica/
├── metadata.json
└── document.json
```

说明：

- `preview.png` 当前是可选项。
- `loadProject(id:)` 直接依赖 `document.json`。
- `listProjects()` 依赖 `metadata.json`。
- 因此想要“能出现在项目列表并能打开”，两者都应存在。

## 新 fixture 生成方法

实现位置：

- `/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/Infrastructure/FormulaRenderingBaselineFixture.swift`
- `/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/Infrastructure/FormulaRenderingBaselineFixtureWriter.swift`
- `/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/Infrastructure/FormulaRenderingBaselineFixtureImporter.swift`

### 生成步骤

1. `FormulaRenderingBaselineFixture.build()` 生成正式 `EMathicaDocument`。
2. `FormulaRenderingBaselineFixtureWriter.exportFixture(to:)` 创建临时 `LocalProjectStore`。
3. 调用 `store.createProject(metadata:document:)` 走真实 writer。
4. 调用 `store.loadProject(id:)` 做正式 loader 回读验证。
5. 将 writer 产出的 package 复制到：
   `/Users/night_creek/开发/eMathica-main/eMathica/DebugFixtures/FormulaRenderingBaseline.emathica`

### Debug 入口

本轮新增 Debug-only 入口：

- `Developer → Generate Valid Formula Rendering Fixture`
- `Developer → Open Valid Formula Rendering Fixture`

入口位置：

- `/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/AppRootView.swift`

其中 “Open” 流程并不是直接读取 repo 文件，而是：

1. 先重新生成 repo fixture；
2. 再导入到本地 `LocalProjectStore` 项目目录；
3. 通过正式项目列表导航打开。

## Fixture 内容

当前 fixture 只包含完整公式，不包含 cursor 或 placeholder：

| 名称 | 公式 |
| --- | --- |
| A01 | `abcde` |
| A02 | `abcdefghij` |
| B01 | `x^2` |
| B02 | `e^{xy}` |
| C01 | `\sqrt{x}` |
| C02 | `\sqrt{x^2+y^2}` |
| D01 | `\frac{x}{y}` |
| D02 | `\frac{\sqrt{x^2+1}}{a+b}` |
| E01 | `x_i^2` |
| F01 | `\left(\frac{x+1}{x-1}\right)^2` |

来源：

- `/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/Infrastructure/FormulaRenderingBaselineFixture.swift`

## 打开验证结果

### 自动测试

测试文件：

- `/Users/night_creek/开发/eMathica-main/eMathica/eMathicaTests/FormulaRenderingBaselineFixtureTests.swift`

已实现的验证：

- `fixtureWriterRoundTripCreatesOpenablePackage`
  - writer 生成 package
  - `metadata.json` / `document.json` 存在
  - `store.loadProject(id:)` 成功
- `committedFixturePackageMatchesWriterOutputShape`
  - repo fixture 与当前 writer 输出的 metadata / object inventory 对齐
- `writerLoadedFixtureCanBeImportedIntoLocalProjectStore`
  - 复制到正式 `Projects/` 目录后
  - `loadProject`
  - `listProjects`
  都成功
- `structuredFixtureCasesRestoreDisplayDocumentsAndRender`
  - 每个对象都能生成 `WorkspaceObjectFormulaSource.document`
  - 且序列化结果不含 `\cursor{}` / `\placeholder{}`

### 当前验证结论

- 正式 writer 可以生成合法 package。
- 正式 loader 可以重新打开该 package。
- 导入正式 `LocalProjectStore` 后，可以通过 app 真实项目主路径打开。

## 本轮产物路径

- repo fixture：
  `/Users/night_creek/开发/eMathica-main/eMathica/DebugFixtures/FormulaRenderingBaseline.emathica`
- Debug 生成器：
  `/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/Infrastructure/FormulaRenderingBaselineFixtureWriter.swift`

## 仍需人工确认的部分

- 在真实 Simulator/App 中逐项观察 ObjectPanel / Inspector / Canvas 是否视觉一致。
- 这一步不由 writer audit 自动宣称“已视觉正确”，只确认“文件有效并能走正式项目链路打开”。
