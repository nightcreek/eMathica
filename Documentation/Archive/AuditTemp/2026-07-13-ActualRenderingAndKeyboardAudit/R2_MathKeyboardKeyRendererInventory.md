# MathKeyboardKey Renderer Inventory

日期: 2026-07-13

## 审计目标

确认当前 eMathica 数学键盘里，每一类 `MathKeyboardKey` 最终到底走:

- SwiftMath
- 普通 `Text`
- `SF Symbol`
- Workspace 遗留 `legacy` 文本键盘
- 其他自定义拼装

本轮只审计显示路径，不修改输入语义。

## 1. 当前 App 的真实主路径

当前 Workspace 输入栏中使用的是:

`WorkspaceView`
→ `MathInputKeyboardView`
→ `MathInputKeyboardSurfaceModel`
→ `MathInputKeyboardKeyView`
→ `MathInputKeyboardLabelView`
→ `MathKeyboardFormulaLabelView` / `Text` / `Image(systemName:)`

代码证据:

- App 入口: [WorkspaceView.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceView.swift):994-1003
- 键盘容器: [MathInputKeyboardView.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputUI/MathInputKeyboardView.swift):35-109
- 运行时字母页替换: [MathInputKeyboardSurfaceModel.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputUI/MathInputKeyboardSurfaceModel.swift):35-114
- label 分发: [MathInputKeyboardLabelView.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputUI/MathInputKeyboardLabelView.swift):14-54
- SwiftMath label view: [MathKeyboardFormulaLabelView.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputUI/MathKeyboardFormulaLabelView.swift):12-56

## 2. 标签模型现实

`MathKeyboardKey` 当前把“显示”和“行为”拆开了:

- `label: MathKeyboardKeyLabel`
- `intent: MathKeyboardIntent`

代码证据:

- [MathKeyboardKey.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Keyboard/MathKeyboardKey.swift):9-28

显示模型为:

- `text(String)`
- `symbol(markup:fallback:)`
- `formula(markup:fallback:)`
- `systemIcon(String)`

代码证据:

- [MathKeyboardLabel.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Keyboard/MathKeyboardLabel.swift):3-42

结论:

- 当前已经存在统一 label model。
- 数学结构标签不再依赖 `FormulaDisplayDocument`。
- `\placeholder` / `\cursor` 检查也已在 label descriptor 层收口。

## 3. Renderer 分流规则

`MathInputKeyboardLabelView` 的现实分流:

| Label 类型 | 最终 View | Renderer |
| --- | --- | --- |
| `formula` | `MathKeyboardFormulaLabelView` | SwiftMath |
| `symbol` | `MathKeyboardFormulaLabelView` | SwiftMath |
| `text` | `Text` | 普通 SwiftUI 文本 |
| `systemIcon` | `Image(systemName:)` | SF Symbol |

代码证据:

- [MathInputKeyboardLabelView.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputUI/MathInputKeyboardLabelView.swift):14-54

`MathKeyboardFormulaLabelView` 的现实分流:

- 先用 `FormulaReadOnlyRenderProbe.measure(... backend: .swiftMath)` 探测
- 成功: `FormulaDisplayView(rawValue: markup, backend: .swiftMath)`
- 失败:
  - Debug: 直接显示 `keyID + markup + error`
  - Release: 退回 `fallbackText`

代码证据:

- [MathKeyboardFormulaLabelView.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputUI/MathKeyboardFormulaLabelView.swift):12-56

结论:

- 当前数学键盘里的结构化数学标签，主路径确实统一走 SwiftMath。
- 但 Release 仍保留静态文字 fallback。

## 4. 各页面 Inventory

## 4.1 `123`

| Key | Label 类型 | 最终 View | 是否 SwiftMath | 备注 |
| --- | --- | --- | --- | --- |
| `numbers-x`, `numbers-y`, `numbers-e`, `numbers-dot`, `0...9` | `text` | `Text` | 否 | 普通字符/数字 |
| `numbers-pi` | `symbol` | `MathKeyboardFormulaLabelView` | 是 | `\pi` |
| `numbers-mul` | `symbol` | `MathKeyboardFormulaLabelView` | 是 | `\times` |
| `numbers-plus`, `numbers-minus`, `numbers-lt`, `numbers-gt`, `numbers-leq`, `numbers-geq`, `numbers-eq` | `symbol` | `MathKeyboardFormulaLabelView` | 是 | 比较/运算符 |
| `numbers-div`, `numbers-superscript-square`, `numbers-superscript-generic`, `numbers-sqrt`, `numbers-abs` | `formula` | `MathKeyboardFormulaLabelView` | 是 | 分数/根号/模板 |
| `numbers-sin`, `numbers-cos`, `numbers-tan`, `numbers-log` | `formula` | `MathKeyboardFormulaLabelView` | 是 | `\sin(x)` 等 |
| `numbers-left`, `numbers-right`, `numbers-delete`, `numbers-submit` | `systemIcon` | `Image(systemName:)` | 否 | 控制键 |

代码证据:

- [MathKeyboardLayout.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Keyboard/MathKeyboardLayout.swift):34-111

## 4.2 `f(x)`

| Key | Label 类型 | 最终 View | 是否 SwiftMath | 备注 |
| --- | --- | --- | --- | --- |
| `functions-sin`, `functions-cos`, `functions-tan`, `functions-ln`, `functions-log`, `functions-exp` | `formula` | `MathKeyboardFormulaLabelView` | 是 | 函数标签 |
| `functions-abs`, `functions-sqrt`, `functions-fraction`, `functions-superscript`, `functions-subscript`, `functions-parentheses` | `formula` | `MathKeyboardFormulaLabelView` | 是 | 结构模板 |
| `functions-parametric-2d`, `functions-piecewise` | `formula` | `MathKeyboardFormulaLabelView` | 是 | 显示是 SwiftMath，但 intent 仍是 legacy `.action(.insertTemplate(...))` |
| `functions-open-paren`, `functions-close-paren`, `functions-x`, `functions-y`, `functions-t`, `functions-e` | `text` | `Text` | 否 | 普通字符 |
| `functions-pi`, `functions-plus`, `functions-minus` | `symbol` | `MathKeyboardFormulaLabelView` | 是 | 常量/运算符 |
| `functions-left`, `functions-right`, `functions-delete`, `functions-submit` | `systemIcon` | `Image(systemName:)` | 否 | 控制键 |

代码证据:

- [MathKeyboardLayout.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Keyboard/MathKeyboardLayout.swift):114-198

## 4.3 `ABC`

当前主 App 不直接使用 `MathKeyboardLayouts.standard` 里静态 `alphabet` 行，而是运行时替换成 `MathInputKeyboardSurfaceModel.alphabetRows`。

主路径:

- 拉丁字母: `text` → `Text`
- 希腊字母: `symbol` → SwiftMath
- `Aa` / `a/α`: `text` → `Text`
- 左右/删除/提交: `systemIcon` → `Image(systemName:)`

代码证据:

- 面板替换: [MathInputKeyboardSurfaceModel.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputUI/MathInputKeyboardSurfaceModel.swift):35-46
- 拉丁字母: [MathInputKeyboardSurfaceModel.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputUI/MathInputKeyboardSurfaceModel.swift):162-170
- 希腊字母: [MathInputKeyboardSurfaceModel.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputUI/MathInputKeyboardSurfaceModel.swift):173-181
- 切换键: [MathInputKeyboardSurfaceModel.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputUI/MathInputKeyboardSurfaceModel.swift):184-201

结论:

- `ABC` 页存在“静态 layout 定义”和“运行时动态字母页”两套来源。
- 当前真实显示来源是运行时动态页，不是静态 `MathKeyboardLayouts.standard.alphabet`。

## 4.4 `符号`

| Key | Label 类型 | 最终 View | 是否 SwiftMath | 备注 |
| --- | --- | --- | --- | --- |
| `symbols-lt`, `symbols-gt`, `symbols-leq`, `symbols-geq`, `symbols-neq` | `symbol` | `MathKeyboardFormulaLabelView` | 是 | 比较符号 |
| `symbols-plus`, `symbols-minus`, `symbols-mul`, `symbols-div`, `symbols-eq` | `symbol` | `MathKeyboardFormulaLabelView` | 是 | 运算符 |
| `symbols-theta`, `symbols-alpha`, `symbols-beta`, `symbols-infty`, `symbols-in`, `symbols-not-in`, `symbols-empty` | `symbol` | `MathKeyboardFormulaLabelView` | 是 | 希腊/集合符号 |
| `symbols-open/close-paren`, `symbols-open/close-bracket`, `symbols-open/close-brace`, `symbols-bar`, `symbols-comma` | `text` | `Text` | 否 | 普通字符 |
| `symbols-delete`, `symbols-submit` | `systemIcon` | `Image(systemName:)` | 否 | 控制键 |

代码证据:

- [MathKeyboardLayout.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Keyboard/MathKeyboardLayout.swift):251-320

## 5. 遗留分叉路径

WorkspaceKit 里仍保留一条旧式键盘显示链:

`WorkspaceMathKeyboardAdapter`
→ `KeyboardKey(coreKey:)`
→ `legacyLabel(for:)`
→ `MathKeyboardView`

代码证据:

- adapter: [WorkspaceMathKeyboardAdapter.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Keyboard/WorkspaceMathKeyboardAdapter.swift):3-68
- 旧键模型: [KeyboardKey.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Keyboard/KeyboardKey.swift):98-105

这条路径的特点:

- 不走 SwiftMath
- 直接退化成 `title/subtitle` 文案
- 例如 `functions-piecewise -> ("分段", "cases")`

现实判断:

- 它目前仍然存在于仓库中。
- 但当前 Workspace 输入栏使用的是 `MathInputKeyboardView`，不是这条旧链。

## 6. 关键结论

1. 每个 key 的最终 renderer  
当前主 App 路径里已经明确分成 `SwiftMath / Text / SF Symbol` 三类，没有走旧 FormulaDisplay renderer。

2. 哪些数学结构仍未走 SwiftMath  
在当前主键盘路径中，结构化数学标签都走 SwiftMath。未走 SwiftMath 的主要是普通字符、数字、切换键和系统控制键。

3. 哪些 key 走了 Text fallback  
主路径中的 `text` keys 是设计如此，不算异常 fallback。  
真正的 Release fallback 只发生在 `MathKeyboardFormulaLabelView` 的 SwiftMath probe 失败时。

4. 哪些 fallback 是预期，哪些不是  
- 预期: `ABC`、`123`、普通标点、系统控制键
- 非预期: 结构化数学标签在 Release 下回退到纯文本

5. 是否存在相同 key 在不同页面走不同 renderer  
存在“同一语义集合的不同类型处理”，但页面内规则基本一致。更大的重复来自:
   - `ABC` 页的静态 layout
   - `ABC` 页的动态 surface model
   - Workspace 遗留 `legacyLabel`

6. 当前键盘是否真正有统一的 label model  
是。`MathKeyboardLabelDescriptor` 已经成为主路径统一显示模型。  
但仓库里仍保留一套旧的 `WorkspaceMathKeyboardAdapter + KeyboardKey(title/subtitle)` 兼容链。

## 7. 当前最值得继续处理的点

1. `ABC` 静态 panel 与 `MathInputKeyboardSurfaceModel` 的动态字母页重复定义。
2. `functions-parametric-2d` / `functions-piecewise` 的显示已 SwiftMath 化，但输入 intent 仍是 legacy `.action(.insertTemplate(...))`。
3. Workspace 遗留 `legacyLabel(for:)` 仍保留另一套文本文案，不适合长期与新 label model 并存。
