# MathKeyboardKey Reality Audit

日期: 2026-07-12

## 1. 真实主路径

当前 eMathica 实际使用的软件数学键盘显示链路是:

`WorkspaceView`
→ `MathInputKeyboardView`
→ `MathInputKeyboardSurfaceModel`
→ `MathInputKeyboardKeyView`
→ `MathInputKeyboardLabelView`
→ `MathInputKeyboardStyleBridge.presentation(for: key)`
→ `MathKeyboardFormulaLabelView` / `Text` / `Image`

代码证据:

- 入口: `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceView.swift`
- 键盘视图: `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputUI/MathInputKeyboardView.swift`
- 动态面板模型: `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputUI/MathInputKeyboardSurfaceModel.swift`
- 标签分发: `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputUI/MathInputKeyboardLabelView.swift`
- SwiftMath 标签入口: `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputUI/MathKeyboardFormulaLabelView.swift`

## 2. 遗留分叉路径

仍存在一条 Workspace 旧键盘适配链路，但当前不负责新的 MathInput 键盘显示:

`WorkspaceMathKeyboardAdapter`
→ `KeyboardKey`
→ `MathKeyboardView`

代码证据:

- `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Keyboard/WorkspaceMathKeyboardAdapter.swift`
- `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Keyboard/MathKeyboardView.swift`

现实判断:

- 主路径: `MathInputKeyboardView`
- 遗留路径: `WorkspaceMathKeyboardAdapter`
- 风险: 同一套 `MathKeyboardKey` 目前仍被两套显示系统消费, 但主 App 已优先走新路径。

## 3. 当前标签模型

当前键盘显示模型已经从“输入意图反推显示”收口为独立描述层:

`MathKeyboardLabelDescriptor`

类型:

- `text(String)`
- `symbol(markup:fallback:)`
- `formula(markup:fallback:)`
- `systemIcon(String)`

代码证据:

- `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Keyboard/MathKeyboardLabel.swift`

现实变化:

- 显示文本与输入 intent 已分离。
- `symbol` / `formula` 直接保存静态 SwiftMath-compatible markup。
- 不再由 `MathInputKeyboardStyleBridge` 从 `"sin"`、`"π"`、`"≤"` 之类文本临时合成公式 markup。

## 4. Renderer 分流规则

当前每个 key 的最终显示 renderer 如下:

| Label 类型 | 最终显示 | 说明 |
| --- | --- | --- |
| `text` | `Text` | 纯字母、数字、分页切换、普通标点 |
| `symbol` | `MathKeyboardFormulaLabelView` | 走 SwiftMath 静态 markup |
| `formula` | `MathKeyboardFormulaLabelView` | 走 SwiftMath 静态 markup |
| `systemIcon` | `Image(systemName:)` | 删除、左右、提交 |

代码证据:

- `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputUI/MathInputKeyboardLabelView.swift`
- `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputUI/MathInputKeyboardStyleBridge.swift`

## 5. Key Inventory

### 5.1 `123` 页

| Key ID | 当前 label | 当前 renderer | 输入 intent | 问题/备注 |
| --- | --- | --- | --- | --- |
| `numbers-x`, `numbers-y`, `numbers-e` | `text` | `Text` | `.input(.char)` | 与输入一致 |
| `numbers-pi` | `\pi` | SwiftMath | `.action(.insertSymbol("\\pi"))` | 从普通字符显示收口为数学符号 |
| `numbers-0...9` | `text` | `Text` | `.input(.number)` | 与输入一致 |
| `numbers-mul` | `\times` / fallback `×` | SwiftMath | `.input(.op("*"))` | 显示与语义统一为乘法 |
| `numbers-div` | `\frac{x}{y}` | SwiftMath | `.input(.template(.fraction))` | 已移除 placeholder |
| `numbers-superscript-square` | `x^{2}` | SwiftMath | `.input(.template(.superscript))` | 标签更直观 |
| `numbers-superscript-generic` | `x^{n}` | SwiftMath | `.input(.template(.superscript))` | 不再显示空上标 |
| `numbers-sqrt` | `\sqrt{x}` | SwiftMath | `.input(.template(.sqrt))` | 不再显示空根号 |
| `numbers-abs` | `|x|` | SwiftMath | `.input(.template(.absoluteValue))` | 不再使用空槽 |
| `numbers-plus`, `numbers-minus`, `numbers-lt`, `numbers-gt`, `numbers-leq`, `numbers-geq`, `numbers-eq` | `symbol` | SwiftMath | `.input(.op(...))` | 比较运算统一走数学标签 |
| `numbers-sin`, `numbers-cos`, `numbers-tan`, `numbers-log` | `\sin(x)` 等 | SwiftMath | `.input(.function)` | 参数范围明确 |
| `numbers-dot` | `text(".")` | `Text` | `.input(.char("."))` | 与输入一致 |
| `numbers-left`, `numbers-right`, `numbers-delete`, `numbers-submit` | `systemIcon` | SF Symbol | `.action(...)` | 不走公式链路 |

### 5.2 `f(x)` 页

| Key ID | 当前 label | 当前 renderer | 输入 intent | 问题/备注 |
| --- | --- | --- | --- | --- |
| `functions-sin`, `functions-cos`, `functions-tan`, `functions-ln`, `functions-log` | `\sin(x)` 等 | SwiftMath | `.input(.function)` | 已加静态括号 |
| `functions-exp` | `e^{x}` | SwiftMath | `.input(.function("exp"))` | 与指数语义更接近 |
| `functions-abs`, `functions-sqrt`, `functions-fraction` | `|x|`, `\sqrt{x}`, `\frac{x}{y}` | SwiftMath | `.input(.template)` | 已移除 placeholder |
| `functions-superscript`, `functions-subscript` | `x^{n}`, `x_{n}` | SwiftMath | `.input(.template)` | 标签与模板语义一致 |
| `functions-parametric-2d` | `\begin{cases}x=x(t)\\y=y(t)\end{cases}` | SwiftMath | `.action(.insertTemplate(.parametricEquation2D))` | 仍属 legacy template intent, 但显示已结构化 |
| `functions-piecewise` | `\begin{cases}x,&x\geq0\\-x,&x<0\end{cases}` | SwiftMath | `.action(.insertTemplate(.piecewise(rows: 2)))` | 仍属 legacy template intent, 但显示已结构化 |
| `functions-parentheses` | `(x)` | SwiftMath | `.input(.template(.parentheses))` | 不再显示空括号 |
| `functions-open-paren`, `functions-close-paren`, `functions-x`, `functions-y`, `functions-t`, `functions-e` | `text` | `Text` | `.input(.char)` | 与输入一致 |
| `functions-pi` | `\pi` | SwiftMath | `.action(.insertSymbol("\\pi"))` | 与数字页一致 |
| `functions-plus`, `functions-minus` | `symbol` | SwiftMath | `.input(.op)` | 与语义一致 |
| 控制键 | `systemIcon` | SF Symbol | `.action(...)` | 不走公式链路 |

### 5.3 `ABC` 页

静态面板中有一组旧的字母键定义, 但真实显示时会被 `MathInputKeyboardSurfaceModel` 的动态字母页替换。

动态生成规则:

- 拉丁小写: 26 个 `text`
- 拉丁大写: 26 个 `text`
- 希腊小写: 24 个 `symbol(markup:fallback:)`
- 希腊大写: 24 个 `symbol(markup:fallback:)`
- 大小写切换: `text("Aa")`
- 拉丁/希腊切换: `text("a/α")`
- 左右/删除/提交: `systemIcon`

代码证据:

- 动态生成: `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputUI/MathInputKeyboardSurfaceModel.swift`

现实判断:

- 这里已经存在“布局定义”和“运行时替换”双层结构。
- `ABC` 面板静态字母表是重复定义, 不是最终主显示来源。

### 5.4 `符号` 页

| Key ID | 当前 label | 当前 renderer | 输入 intent | 问题/备注 |
| --- | --- | --- | --- | --- |
| `symbols-lt`, `symbols-gt`, `symbols-leq`, `symbols-geq`, `symbols-neq` | `symbol` | SwiftMath | `.input(.op)` | 数学比较符号统一 |
| `symbols-plus`, `symbols-minus`, `symbols-mul`, `symbols-div`, `symbols-eq` | `symbol` | SwiftMath | `.input(.op)` | 显示与运算一致 |
| `symbols-theta`, `symbols-alpha`, `symbols-beta`, `symbols-infty`, `symbols-in`, `symbols-not-in`, `symbols-empty` | LaTeX 符号 markup | SwiftMath | `.action(.insertSymbol)` | 符号显示已数学化 |
| `symbols-open/close-paren`, `symbols-open/close-bracket`, `symbols-open/close-brace`, `symbols-bar`, `symbols-comma` | `text` | `Text` | `.input(.char)` | 与输入一致 |
| 控制键 | `systemIcon` | SF Symbol | `.action(...)` | 不走公式链路 |

## 6. Label 类型统计

基于当前源码现实, 标签来源分为:

| Label 类型 | 现实来源 | 主要使用位置 |
| --- | --- | --- |
| 纯文字 `text` | 数字、拉丁字母、标点、切换键 | `Text` |
| 数学符号 `symbol` | 运算符、比较符号、希腊符号、集合符号 | SwiftMath |
| 数学结构 `formula` | 分数、根号、上下标、函数、参数方程、分段函数 | SwiftMath |
| 系统图标 `systemIcon` | 删除、左右、提交 | SF Symbol |

当前已清除的旧类型:

- 编辑态 placeholder markup 作为键盘标签
- 从 plain text 临时推导 `formulaMarkup`

## 7. 发现的问题

### 已修正

1. `MathKeyboardStyleBridge` 过去会从 `"sin"`、`"π"` 等文本动态生成公式标签。
   - 风险: 显示层和输入语义耦合, 容易泄漏 `\placeholder{}`。

2. 分数、根号、上标、分段函数、参数方程标签曾直接显示空模板。
   - 风险: 按键标签依赖编辑态渲染能力, 不符合“静态 UI 标签”边界。

3. 同一 `MathKeyboardKey` 在新旧链路中存在两套显示。
   - 当前状态: 主链路已统一到 `MathKeyboardLabelDescriptor`；旧链路仍保留兼容标题映射。

### 仍存在但本轮未扩大的风险

1. `ABC` 面板静态定义与 `MathInputKeyboardSurfaceModel` 动态字母生成重复。
   - 影响: 职责边界不够清晰。
   - 当前主路径: 动态生成。

2. `functions-parametric-2d` 与 `functions-piecewise` 的输入 intent 仍走 `.action(.insertTemplate(...))` 的 legacy 分支。
   - 本轮只收口显示, 没改输入行为。

3. `WorkspaceMathKeyboardAdapter` 仍保留自己的旧式标题文案。
   - 当前不阻塞主 App 键盘, 但属于遗留显示分叉。

## 8. 本轮现实结论

- 键盘标签已经可以从编辑态 `FormulaDisplayDocument` 主链路中解耦。
- 当前最合适的稳定边界是:
  - `MathKeyboardKey` 负责 intent
  - `MathKeyboardLabelDescriptor` 负责显示
  - `MathKeyboardFormulaLabelView` 负责静态 SwiftMath 标签渲染
- 对象区、Inspector、Editor Preview 的公式链路不应再反向影响键盘标签设计。
