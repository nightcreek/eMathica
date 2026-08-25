# EditableMathRenderer Route Activation Fix Report

## 1. 问题根因

真实编辑入口已经把 `WorkspaceState.effectiveReadOnlyFormulaDisplayConfiguration`
传给 `FormulaEditingDisplayView`，但 DEBUG 的 backend override 曾在
`WorkspaceState` 中重新构造 `FormulaRenderingConfiguration` 时只保留
`backend` 和 `fontRole`。构造器默认值因此把：

- `renderingMode` 重置为 `.legacyTypesetting`；
- `showsRendererDebugInfo` 重置为 `false`。

所以一旦使用开发期 backend override，原本要求的
`.editableMathRenderer` 路由会在进入输入预览前丢失。

## 2. 实际调用链

```text
WorkspaceInlineInputDock
  -> FormulaEditingDisplayView(configuration: effectiveReadOnlyFormulaDisplayConfiguration)
  -> FormulaDisplayPreviewView(configuration: configuration)
  -> FormulaReadOnlyDisplayResolver.resolve(..., configuration: configuration)
  -> FormulaDisplayOptions(renderingMode: configuration.renderingMode)
  -> FormulaDisplayView(document: ..., options: effectiveOptions)
  -> EditableMathTreeMapper
  -> EditableMathLayoutEngine
  -> EditableMathRenderer
```

`FormulaDisplayPreviewView.effectiveOptions` 已保留 `renderingMode`，
`FormulaReadOnlyDisplayResolver.preferredOptions` 也已将该值传入
`FormulaDisplayOptions`。丢失点仅为上述 DEBUG runtime override。

## 3. 修改文件

- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/ObjectPanelFormulaDebugRuntime.swift`
  - runtime state 现在保存 renderer mode 与 debug overlay 状态。
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift`
  - backend override 合并当前完整配置；新增仅作用于 runtime 的 renderer mode override。
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceView.swift`
  - DEBUG 文档菜单增加显式 `Formula Renderer` 选择：`FormulaTypesettingRenderer` 或 `EditableMathRenderer (XITS Math)`。
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaDisplayView.swift`
  - 在启用 debug 信息的 legacy typesetting 分支显示 `Renderer: FormulaTypesettingRenderer`；editable 分支继续显示既有 `Renderer: EditableMathRenderer` 与 `Font: XITS Math`。
- `SharedLibraries/EMathicaWorkspaceKit/Tests/EMathicaWorkspaceKitTests/ObjectPanelFormulaRuntimeToggleTests.swift`
  - 覆盖 backend override 后 editable route/debug 信息不丢失，以及开发期 route activation 不修改 workspace 配置。
- `SharedLibraries/EMathicaFormulaDisplayKit/Tests/EMathicaFormulaDisplaySwiftUITests/FormulaDisplayViewTests.swift`
  - 锁定 legacy renderer identity debug overlay 的接入。

未修改 `EditableMathBox`、`EditableMathLayoutEngine`、`EditableMathRenderer`、SwiftMath metrics/font，亦未改动 cursor、hit-test、selection、MathInput AST、Keyboard、CAS 或 Notebook 数据结构。

## 4. Routing 修复方式

旧逻辑根据 runtime override 新建一个默认配置。新逻辑让
`FormulaDisplayRuntimeState` 持有完整 route metadata，并让 backend override
以当前有效配置为基线，仅替换 backend。选择 editable renderer 时，开发期
runtime override 设置：

```text
renderingMode = .editableMathRenderer
showsRendererDebugInfo = true
```

该 override 不写入 document，也不修改 `readOnlyFormulaDisplayConfiguration`；
清除 override 后仍回到原有 legacy default/fallback。

## 5. LaTeX/Text fallback 审计

原始 `\\frac{x}{y}`、`\\`、`{}` 与系统字体的直接来源是
`FormulaDisplayPreviewView` 的 `.plainText` 分支：

```text
FormulaReadOnlyDisplayResolver -> .plainText -> Text(...).font(.system(...))
```

该分支可由空输出或 render probe failure 触发。此次不扩大 mapper 支持范围；
当 editable route 的完整配置抵达 resolver 时，probe 优先测量 editable layout，
成功后返回 `.formula`，从而进入 `FormulaDisplayView` 的 editable renderer
分支而不是上述 plain-text fallback。

## 6. 验证结果

在 `SharedLibraries/EMathicaFormulaDisplayKit`：

```text
swift build  -> BUILD SUCCESS
swift test   -> 304 tests, 0 failures
```

在 `SharedLibraries/EMathicaWorkspaceKit`：

```text
swift build  -> BUILD SUCCESS
swift test   -> 258 tests, 0 failures
```

现有编译警告来自无关的 duplicate switch case、deprecated legacy keyboard 与
private extension access modifiers；本次没有引入新的 build failure。

## 7. 实机验证步骤

1. 使用 Debug 配置运行 App，打开一个含输入栏的 workspace。
2. 打开文档菜单，在 `Developer -> Formula Renderer` 选择 `EditableMathRenderer (XITS Math)`。
3. 聚焦 `FormulaEditingDisplayView`，输入 `x+y`。
4. 确认公式区域显示：

   ```text
   Renderer: EditableMathRenderer
   Font: XITS Math
   ```

5. 再选择 `FormulaTypesettingRenderer`，确认显示：

   ```text
   Renderer: FormulaTypesettingRenderer
   ```

6. 清除 `Read-only Formula Backend` override 或重新选择 project default，确认既有 legacy fallback 行为保持不变。

本阶段完成 package-level build/test；尚未在此自动化环境中操作 iOS/macOS App UI，因此上述视觉确认仍需在实际 Debug App 中执行。
