# MathKeyboard Label Specification

日期: 2026-07-12

## 1. 规范目标

键盘按键标签只表示“这个键看起来是什么”，不表示“当前编辑结构是什么”。

正式链路:

`MathKeyboardKey`
→ `MathKeyboardLabelDescriptor`
→ 静态 SwiftMath-compatible markup / `Text` / `SF Symbol`
→ 键盘标签视图

禁止内容:

- `\placeholder`
- `\cursor`
- AST path
- field identity
- 选择态标记
- 编辑态控制命令

## 2. 渲染规则

| Descriptor | Renderer | 规则 |
| --- | --- | --- |
| `text` | `Text` | 普通字母、数字、分页切换、普通标点 |
| `symbol` | SwiftMath | 数学符号、比较符号、希腊字母、集合符号 |
| `formula` | SwiftMath | 分数、根号、上下标、函数、参数方程、分段函数 |
| `systemIcon` | `Image(systemName:)` | 删除、左右、提交 |

## 3. 页面与标签总表

### 3.1 `123`

| Key | 页面 | 新显示公式 | Renderer | Intent | 备注 |
| --- | --- | --- | --- | --- | --- |
| `numbers-x` | 123 | `x` | Text | `insert char x` | 普通变量 |
| `numbers-y` | 123 | `y` | Text | `insert char y` | 普通变量 |
| `numbers-pi` | 123 | `\pi` | SwiftMath | `insertSymbol(\pi)` | 数学常量 |
| `numbers-e` | 123 | `e` | Text | `insert char e` | 维持现有语义 |
| `numbers-0...9` | 123 | `0...9` | Text | `insert number` | 普通数字 |
| `numbers-mul` | 123 | `\times` | SwiftMath | `insert operator *` | 显示数学乘号 |
| `numbers-div` | 123 | `\frac{x}{y}` | SwiftMath | `insert fraction template` | 不显示空模板 |
| `numbers-superscript-square` | 123 | `x^{2}` | SwiftMath | `insert superscript template` | 平方 |
| `numbers-superscript-generic` | 123 | `x^{n}` | SwiftMath | `insert superscript template` | 一般上标 |
| `numbers-sqrt` | 123 | `\sqrt{x}` | SwiftMath | `insert sqrt template` | 平方根 |
| `numbers-abs` | 123 | `|x|` | SwiftMath | `insert absolute value template` | 绝对值 |
| `numbers-plus` | 123 | `+` | SwiftMath | `insert operator +` | 运算符 |
| `numbers-minus` | 123 | `-` | SwiftMath | `insert operator -` | 运算符 |
| `numbers-lt` | 123 | `<` | SwiftMath | `insert operator <` | 比较符号 |
| `numbers-gt` | 123 | `>` | SwiftMath | `insert operator >` | 比较符号 |
| `numbers-leq` | 123 | `\leq` | SwiftMath | `insert operator \leq` | 比较符号 |
| `numbers-geq` | 123 | `\geq` | SwiftMath | `insert operator \geq` | 比较符号 |
| `numbers-eq` | 123 | `=` | SwiftMath | `insert operator =` | 等号 |
| `numbers-sin` | 123 | `\sin(x)` | SwiftMath | `insert function sin` | 明确参数范围 |
| `numbers-cos` | 123 | `\cos(x)` | SwiftMath | `insert function cos` | 明确参数范围 |
| `numbers-tan` | 123 | `\tan(x)` | SwiftMath | `insert function tan` | 明确参数范围 |
| `numbers-log` | 123 | `\log(x)` | SwiftMath | `insert function log` | 明确参数范围 |
| `numbers-dot` | 123 | `.` | Text | `insert char .` | 普通字符 |
| `numbers-left/right/delete/submit` | 123 | system icon | SF Symbol | control action | 不走公式链路 |

### 3.2 `f(x)`

| Key | 页面 | 新显示公式 | Renderer | Intent | 备注 |
| --- | --- | --- | --- | --- | --- |
| `functions-sin` | f(x) | `\sin(x)` | SwiftMath | `insert function sin` | 默认加括号 |
| `functions-cos` | f(x) | `\cos(x)` | SwiftMath | `insert function cos` | 默认加括号 |
| `functions-tan` | f(x) | `\tan(x)` | SwiftMath | `insert function tan` | 默认加括号 |
| `functions-ln` | f(x) | `\ln(x)` | SwiftMath | `insert function ln` | 默认加括号 |
| `functions-log` | f(x) | `\log(x)` | SwiftMath | `insert function log` | 默认加括号 |
| `functions-exp` | f(x) | `e^{x}` | SwiftMath | `insert function exp` | 指数形式更直观 |
| `functions-abs` | f(x) | `|x|` | SwiftMath | `insert absolute value template` | 静态示例 |
| `functions-sqrt` | f(x) | `\sqrt{x}` | SwiftMath | `insert sqrt template` | 静态示例 |
| `functions-fraction` | f(x) | `\frac{x}{y}` | SwiftMath | `insert fraction template` | 静态示例 |
| `functions-superscript` | f(x) | `x^{n}` | SwiftMath | `insert superscript template` | 一般上标 |
| `functions-subscript` | f(x) | `x_{n}` | SwiftMath | `insert subscript template` | 下标 |
| `functions-parametric-2d` | f(x) | `\begin{cases}x=x(t)\\y=y(t)\end{cases}` | SwiftMath | `insert parametric 2D template` | 紧凑但可识别 |
| `functions-piecewise` | f(x) | `\begin{cases}x,&x\geq0\\-x,&x<0\end{cases}` | SwiftMath | `insert piecewise template` | 保留分段函数识别性 |
| `functions-parentheses` | f(x) | `(x)` | SwiftMath | `insert parentheses template` | 不显示空槽 |
| `functions-open/close-paren` | f(x) | `(` / `)` | Text | `insert char` | 普通字符 |
| `functions-x/y/t/e` | f(x) | `x` / `y` / `t` / `e` | Text | `insert char` | 普通字符 |
| `functions-pi` | f(x) | `\pi` | SwiftMath | `insertSymbol(\pi)` | 常量 |
| `functions-plus/minus` | f(x) | `+` / `-` | SwiftMath | `insert operator` | 运算符 |
| `functions-left/right/delete/submit` | f(x) | system icon | SF Symbol | control action | 不走公式链路 |

### 3.3 `ABC`

| Key | 页面 | 新显示公式 | Renderer | Intent | 备注 |
| --- | --- | --- | --- | --- | --- |
| 拉丁小写 26 键 | ABC | `a...z` | Text | `insert char` | 动态生成 |
| 拉丁大写 26 键 | ABC | `A...Z` | Text | `insert char` | 动态生成 |
| 希腊小写 24 键 | `\alpha...\omega` | SwiftMath | `insertSymbol` | 动态生成 |
| 希腊大写 24 键 | `\Gamma...\Omega` | SwiftMath | `insertSymbol` | 动态生成 |
| `alphabet-toggle-case` | ABC | `Aa` | Text | none | 仅切换显示态 |
| `alphabet-toggle-script` | ABC | `a/α` | Text | none | 仅切换显示态 |
| `alphabet-open/close-paren` | ABC | `(` / `)` | Text | `insert char` | 普通字符 |
| `alphabet-comma/period` | ABC | `,` / `.` | Text | `insert char` | 普通字符 |
| `alphabet-eq` | ABC | `=` | SwiftMath | `insert operator =` | 与其它页一致 |
| `alphabet-left/right/delete/submit` | ABC | system icon | SF Symbol | control action | 不走公式链路 |

### 3.4 `符号`

| Key | 页面 | 新显示公式 | Renderer | Intent | 备注 |
| --- | --- | --- | --- | --- | --- |
| `symbols-lt/gt/leq/geq/neq` | 符号 | `<`, `>`, `\leq`, `\geq`, `\neq` | SwiftMath | `insert operator` | 比较符号 |
| `symbols-plus/minus/mul/div/eq` | 符号 | `+`, `-`, `\times`, `/`, `=` | SwiftMath | `insert operator` | 运算符 |
| `symbols-theta/alpha/beta` | 符号 | `\theta`, `\alpha`, `\beta` | SwiftMath | `insertSymbol` | 希腊字母 |
| `symbols-infty/in/not-in/empty` | 符号 | `\infty`, `\in`, `\notin`, `\emptyset` | SwiftMath | `insertSymbol` | 集合与无穷 |
| `symbols-open/close-paren` | 符号 | `(` / `)` | Text | `insert char` | 普通字符 |
| `symbols-open/close-bracket` | 符号 | `[` / `]` | Text | `insert char` | 普通字符 |
| `symbols-open/close-brace` | 符号 | `{` / `}` | Text | `insert char` | 普通字符 |
| `symbols-bar` | 符号 | `|` | Text | `insert char` | 普通字符 |
| `symbols-comma` | 符号 | `,` | Text | `insert char` | 普通字符 |
| `symbols-delete/submit` | 符号 | system icon | SF Symbol | control action | 不走公式链路 |

## 4. 当前标签约束

### 必须

- 所有 `formula` / `symbol` label 都必须是静态 SwiftMath-compatible markup。
- 所有公式标签必须能通过 `FormulaReadOnlyRenderProbe` 成功测量。
- 不得包含 `\placeholder` 或 `\cursor`。
- 函数标签应明确参数范围。

### 建议

- 简单字符优先 `Text`，不要为了统一而强行走公式链路。
- 复杂结构在可读前提下保持紧凑。
- fallback 文本要与点击行为语义一致。

### 禁止

- 从 plain text 在运行时猜测出公式标签。
- 用编辑态空模板作为键帽图标。
- 在 release 中把 SwiftMath parse error 直接显示在按键上。

## 5. 现实验证结果

本轮新增和修正的自动测试覆盖了以下事实:

- 所有静态公式标签都不含 `\placeholder` / `\cursor`
- 所有静态公式标签都能通过 SwiftMath probe
- `text` / `symbol` / `formula` / `systemIcon` 四类显示入口都能初始化
- 函数标签已从 `sin` 变为 `\sin(x)` 这种明确参数边界的形式

相关测试文件:

- `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Tests/EMathicaMathInputCoreTests/MathKeyboardSemanticModelTests.swift`
- `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaMathInputKit/Tests/EMathicaMathInputUITests/MathInputKeyboardViewTests.swift`
- `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Tests/EMathicaWorkspaceKitTests/MathKeyboardLayoutTests.swift`

## 6. 进入下一阶段前的结论

当前键盘标签系统已经满足本轮目标:

- 已完成现实链路审计
- 已与编辑态公式 document 解耦
- 已建立静态 SwiftMath 标签规范
- 已去除 placeholder / cursor 控制命令泄漏

下一阶段如果继续做键盘相关工作, 合适方向是:

1. 清理 `ABC` 静态面板与动态字母页重复定义
2. 收口 `WorkspaceMathKeyboardAdapter` 的旧式 fallback 文案
3. 在真机上复核复杂标签在小尺寸 keycap 中的缩放与居中
