# Nested Formula Preprocessing Audit

日期：2026-07-12

## 任务范围

本轮只审计，不修改生产代码。

重点链路：

MathInput AST  
→ MathFormulaProjection  
→ MathFormula  
→ FormulaDisplayBridge  
→ FormulaDisplayDocument  
→ FormulaDisplaySwiftMathLowerer  
→ 最终 SwiftMath 输入字符串  
→ SwiftMath parser

## 结论摘要

### 结论 1

`\left|\sqrt{\quad}\right|` 这类静态 LaTeX 直送 SwiftMath parser 是正常的，根号不会在 SwiftMath parser 阶段消失。

证据：

- `MTMathListBuilder` 直接支持 `sqrt`、`emplaceholder`、`left/right` 等命令，见 `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathRender/MTMathListBuilder.swift:900-924`。
- 临时 vendor 审计测试输出：
  - 输入：`\left|\sqrt{\quad}\right|`
  - parser 结果：`[\inner[|]{[\sqrt{[]}]}[|]]`
  - 说明 radical 仍存在于 parser 输出中。

### 结论 2

结构化 `FormulaDisplayDocument` 路径本身也能把嵌套根号正确 lowering 成 SwiftMath 可解析输入；如果直接构造 `absoluteValue(sqrt(placeholder))`，最终送给 SwiftMath 的真实字符串是：

`|\sqrt{\emplaceholder{}}|`

证据：

- SwiftMath 正式只读路径不是直接用 `FormulaDisplayDocumentSerializer`，而是 `FormulaDisplayContentResolver.resolve(document:...)` 先调用 `FormulaDisplaySwiftMathLowerer.lower(document)`，见 `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Support/FormulaReadOnlyRendering.swift:58-79`。
- `FormulaDisplaySwiftMathLowerer` 对 `absoluteValue`、`sqrt`、`fraction`、`superscript` 都是递归 lowering，见：
  - `.../FormulaReadOnlyRendering.swift:289-311`
  - `.../FormulaReadOnlyRendering.swift:372-396`
  - `.../FormulaReadOnlyRendering.swift:621-680`
- 临时 lowering 审计测试输出：
  - `absoluteValue(sqrt(placeholder))` → `|\sqrt{\emplaceholder{}}|`
  - `sqrt(fraction(placeholder, y))` → `\sqrt{\frac{\emplaceholder{}}{y}}`
  - `fraction(sqrt(placeholder), y)` → `\frac{\sqrt{\emplaceholder{}}}{y}`

### 结论 3

当前“嵌套结构 + 空字段”问题的第一根因不在 SwiftMath，而在 `MathFormulaProjection.projectField(_:)` 和 `MathNode.isEmptyForEditing` 的组合逻辑：它会把“一个内部全空的模板节点”整体视为 empty field，从而在 projection 阶段直接丢掉父子结构中的那个子模板。

证据：

- `MathNode.isEmptyForEditing` 对 template 的判断是：`template.fields.allSatisfy { $0.node.isEmptyForEditing }`，见 `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorAST.swift:89-99`。
- `MathFormulaProjection.projectField(_:)` 对 `node.isEmptyForEditing == true` 的处理是直接返回 `.sequence([])`，见 `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/MathFormulaProjection.swift:230-238`。
- 因此：
  - `sqrt(placeholder)` 在 AST 层是 template
  - 但因为它的 radicand 为空，整个 `sqrt` template 被 `projectField(_:)` 折叠成 `.sequence([])`
  - 后续 `FormulaDisplayBridge` 才把 `.sequence([])` 转成 placeholder
  - 最终不再保留 `sqrt`

### 结论 4

`FormulaDisplayBridge` 本身没有再丢嵌套；它对 `MathFormula.template(.sqrt/.fraction/.absoluteValue/...)` 是递归建树，field 缺失时也只是补 `.sequence(buildSequence([]))`，而不是主动删除父结构。

证据：

- `buildTemplate` 中 `sqrt` / `fraction` / `absoluteValue` / `matrix` / `cases` 都继续走 `field(...)` 递归，见 `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/FormulaDisplayBridge.swift:97-237`。
- `field(...)` 缺失时返回 `.sequence(buildSequence([], ...))`，见 `.../FormulaDisplayBridge.swift:240-252`。
- `buildSequence([])` 会插入 placeholder token，见 `.../FormulaDisplayBridge.swift:63-95`。

### 结论 5

本轮未发现 placeholder lowering 使用“贪婪字符串替换”导致外层命令被误删的证据。当前 `\emplaceholder{}` / `\emcursor{}` 不是后处理正则替换，而是 SwiftMath parser 内部显式识别的命令。

证据：

- `FormulaDisplaySwiftMathLowerer` 直接发出 `\emplaceholder{}` / `\emcursor{}`，见 `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Support/FormulaReadOnlyRendering.swift:562-576`。
- `MTMathListBuilder` 对 `emplaceholder` / `emcursor` 是显式分支，不是字符串替换，见 `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathRender/MTMathListBuilder.swift:915-923`。

## 分层现实

### 1. MathInput AST

真实空结构判断来自 `MathNode.isEmptyForEditing`：

- `placeholder` → empty
- `sequence([])` → empty
- `template(all fields empty)` → empty

这意味着：

- `sqrt(empty)` 会被判定为 empty template
- `fraction(sqrt(empty), y)` 中的 numerator 也会被判定为 empty field

### 2. MathFormulaProjection

递归支持：

| 父结构 | 子结构 | 递归保留 | 备注 |
| --- | --- | --- | --- |
| `sqrt` | `fraction(x,y)` | 是 | `\sqrt{\frac{x}{y}}` 正常 |
| `fraction` | `sqrt(x)` | 是 | `\frac{\sqrt{x}}{y}` 正常 |
| `absoluteValue` | `sqrt(x)` | 是 | `|\sqrt{x}|` 正常 |
| `absoluteValue` | `sqrt(empty)` | 否 | `sqrt(empty)` 在 projection 前被整体判空 |
| `fraction` | `sqrt(empty)` | 否 | numerator 被整体折叠为空 |
| `superscript` | `sqrt(empty)` | 否 | exponent 被整体折叠为空 |
| `function(sin)` | `sqrt(empty)` | 否 | argument 被整体折叠为空 |
| `matrix cell` | `sqrt(x)` / `frac(x,y)` | 是 | 非空嵌套结构正常 |
| `cases row` | `sqrt(x)` / `frac(x,y)` | 是 | 非空嵌套结构正常 |

### 3. FormulaDisplayBridge

`FormulaDisplayBridge` 的现实是：

- 非空结构：递归转成结构化 `FormulaDisplayNode`
- 空 field：转成 `.sequence([placeholder])`
- 不会自行把 `sqrt` 改写成 placeholder

因此本轮问题不是 Bridge 主动丢嵌套。

### 4. FormulaDisplayDocumentSerializer

`FormulaDisplayDocumentSerializer` 仍会把结构化 placeholder/cursor 序列化成：

- `\placeholder{}`
- `\cursor{}`

见 `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Support/FormulaDisplayDocumentSerializer.swift:10-92`。

但这条更像 legacy / markup 路径；SwiftMath 的正式 document 路径不是直接用这里的字符串。

### 5. SwiftMath lowering

正式 document → SwiftMath 走 `FormulaDisplaySwiftMathLowerer`。

它的真实行为：

- placeholder → `\emplaceholder{}`
- cursor → `\emcursor{}` / `\emcursorthick{}`
- `sqrt` / `fraction` / `absoluteValue` / `superscript` 都递归保留
- `absoluteValue` 当前 lowering 成 `|...|`，不是 `\left|...\right|`
- `function(sin)` 当前 lowering 成 `sin(...)`，不是 `\sin(...)`

## 回答本轮 7 个核心问题

### 1. `\left|\sqrt{\quad}\right|` 最终传给 SwiftMath 的真实字符串是什么？

如果走“静态 LaTeX 直送 SwiftMath”路径，真实字符串就是：

`\left|\sqrt{\quad}\right|`

如果走当前结构化 Document 正常 lowering 路径，对应的同类结构真实字符串是：

`|\sqrt{\emplaceholder{}}|`

注意：当前 production `absoluteValue` 并不会 lowering 成 `\left|...\right|`。

### 2. 根号是在 Projection、Bridge、Serializer、lowering 还是 SwiftMath parser 阶段消失？

本轮证据指向：

- 对“非空嵌套结构”，根号不会消失。
- 对“内层结构本身全空”的情况，如 `abs(sqrt(empty))`、`fraction(sqrt(empty), y)`、`x^{sqrt(empty)}`，根号在 **MathFormulaProjection** 阶段就已经消失。

### 3. 静态 LaTeX 直送 SwiftMath 是否正常？

正常。`direct_abs_sqrt_quad`、`direct_sqrt_frac_quad_y`、`direct_frac_sqrt_quad_y`、`direct_superscript_sqrt_quad`、`direct_sin_sqrt_quad` 都 parse 成功，且 radical 保留在 `MathList` 中。

### 4. 结构化 Document 路径是否生成等价输入？

对直接构造的 `FormulaDisplayDocument` 来说，等价输入是成立的：

- `absoluteValue(sqrt(placeholder))` → `|\sqrt{\emplaceholder{}}|`
- `fraction(sqrt(placeholder), y)` → `\frac{\sqrt{\emplaceholder{}}}{y}`
- `x^{sqrt(placeholder)}` → `x^{\sqrt{\emplaceholder{}}}`

这些字符串都能被 SwiftMath parser 正常保留 radical。

### 5. 是否存在空字段误删父结构？

存在，而且是本轮主要根因。

不是 serializer 或 SwiftMath 删除父结构，而是 projection 把“全空模板子节点”整体判成 empty field，导致父结构拿到的根本不是 `sqrt(empty)`，而是 `.sequence([])`。

### 6. 是否存在 placeholder lowering 的贪婪替换？

本轮未发现。当前不是正则替换，而是 parser 显式识别 `emplaceholder` 命令。

### 7. 是否存在 container 不递归 child 的情况？

对于本轮检查到的：

- `absoluteValue`
- `sqrt`
- `fraction`
- `superscript`
- `matrix`
- `cases`

在 Bridge 和 SwiftMath lowering 层都能递归 child。

问题不在 container 本身不递归，而在它拿到 child 之前，projection 已经把某些“全空子模板”折叠掉。

## 风险附记

本轮还发现一个独立但相关的行为差异：

- `FormulaDisplaySwiftMathLowerer.lowerFunction` 当前会输出 `sin(...)` 而不是 `\sin(...)`，见 `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Support/FormulaReadOnlyRendering.swift:621-660`。
- SwiftMath parser 会把它解析为普通字符 `s, i, n` 加括号，而不是 large operator `sin`。

这不是本轮“根号消失”的主根因，但属于真实 lowering 偏差。
