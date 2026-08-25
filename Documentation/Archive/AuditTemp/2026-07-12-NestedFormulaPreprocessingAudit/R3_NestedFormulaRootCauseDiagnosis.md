# Nested Formula Root Cause Diagnosis

## 最终判定

本轮主根因归类：

`Projection 丢失`

更具体地说，是：

`MathNode.isEmptyForEditing`
+
`MathFormulaProjection.projectField(_:)`

把“内部全空的模板子节点”整体视为 empty field，导致 `sqrt(empty)`、`fraction(empty, y)` 这种本应保留父结构的嵌套表达在 projection 阶段被扁平化成 `.sequence([])`。

## 根因树

### 根因 A

`MathNode.isEmptyForEditing` 会把“所有字段都 empty 的 template”视为 empty。

证据：

- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorAST.swift:89-99`

影响：

- `sqrt(placeholder)` 被视为 empty
- `superscript(base: x, exponent: sqrt(placeholder))` 中 exponent 被视为 empty
- `fraction(numerator: sqrt(placeholder), denominator: y)` 中 numerator 被视为 empty

### 根因 B

`MathFormulaProjection.projectField(_:)` 对 empty node 的处理不是“保留父结构 + 空 field”，而是直接返回 `.sequence([])`。

证据：

- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/MathFormulaProjection.swift:230-238`

影响：

- 子模板一旦被判空，外层父结构拿到的就不再是 `template(sqrt, ...)`，而是 plain empty sequence。

### 根因 C

`FormulaDisplayBridge` 会忠实地把 `.sequence([])` 变成 placeholder，因此后面看到的是 placeholder，而不是丢失行为发生地。

证据：

- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/FormulaDisplayBridge.swift:63-95`

影响：

- 从 DisplayDocument/serializer 看起来像“绝对值内部只有 placeholder”
- 但 placeholder 不是 Bridge 主动替换掉根号，而是承接 Projection 后留下的 empty sequence。

## 非根因排除

### 非根因 1：FormulaDisplayBridge 不递归

排除。

证据：

- `buildTemplate` 对 `sqrt`、`fraction`、`absoluteValue`、`matrix`、`cases` 都递归调用 `field(...)`，见 `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/FormulaDisplayBridge.swift:97-237`。

### 非根因 2：FormulaDisplaySwiftMathLowerer 贪婪替换

排除。

证据：

- lowerer 是结构化递归拼接，不是正则整串替换，见 `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Support/FormulaReadOnlyRendering.swift:224-380` 与 `:621-680`。
- `\emplaceholder{}` / `\emcursor{}` 在 SwiftMath parser 中被显式识别为命令分支，见 `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathRender/MTMathListBuilder.swift:915-923`。

### 非根因 3：SwiftMath parser 不支持嵌套根号

排除。

证据：

- 静态控制组：
  - `\left|\sqrt{\quad}\right|`
  - `\sqrt{\frac{\quad}{y}}`
  - `\frac{\sqrt{\quad}}{y}`
  - `x^{\sqrt{\quad}}`
  都 parse 成功，并在 `MathList` 中保留 radical。

### 非根因 4：SwiftMath renderer 不支持结构化 Document 的嵌套 lowering

排除。

证据：

- 直接构造 `FormulaDisplayDocument` 后：
  - `absoluteValue(sqrt(placeholder))` → `|\sqrt{\emplaceholder{}}|`
  - `fraction(sqrt(placeholder), y)` → `\frac{\sqrt{\emplaceholder{}}}{y}`
  - `x^{\sqrt{\emplaceholder{}}}`
  都能成功 `measure(document: ..., backend: .swiftMath)`。

## 误判矩阵

| 输入结构 | 当前 projection 输出 | 正确语义输出 | 是否误删父结构 |
| --- | --- | --- | --- |
| `sqrt(empty)` | `sequence([])` | `template(sqrt, [sequence([])])` | 是 |
| `abs(sqrt(empty))` | `template(absoluteValue, [sequence([])])` | `template(absoluteValue, [template(sqrt, [sequence([])])])` | 是 |
| `frac(sqrt(empty), y)` | `template(fraction, [sequence([]), symbol("y")])` | `template(fraction, [template(sqrt, [sequence([])]), symbol("y")])` | 是 |
| `x^{sqrt(empty)}` | `template(superscript, [symbol("x"), sequence([])])` | `template(superscript, [symbol("x"), template(sqrt, [sequence([])])])` | 是 |
| `sin(sqrt(empty))` | `function(sin, [sequence([])])` | `function(sin, [template(sqrt, [sequence([])])])` | 是 |
| `sqrt(frac(empty, y))` | `template(sqrt, [template(fraction, [sequence([]), symbol("y")])])` | 同左 | 否 |

## 关于 `\left|\sqrt{\quad}\right|`

本轮必须回答的问题之一是：

> `\left|\sqrt{\quad}\right|` 最终传给 SwiftMath 的真实字符串是什么？

答案需要分路径说清：

### 静态 LaTeX 直送路径

真实字符串就是：

`\left|\sqrt{\quad}\right|`

SwiftMath parser 结果：

- `[\inner[|]{[\sqrt{[]}]}[|]]`

### 当前结构化 production 路径中的同类表达

如果上游结构已经在 Projection 保留下来，则当前 lowering 真实输出是：

`|\sqrt{\emplaceholder{}}|`

如果上游结构在 Projection 已经丢失，则当前 production 真实输出会退化成：

`|\emplaceholder{}|`

或 serializer 侧对应的：

`|\placeholder{}|`

因此：

- `\left|\sqrt{\quad}\right|` 本身不是当前 production path 的真实最终输入；
- production path 对应的“保留结构版”更接近 `|\sqrt{\emplaceholder{}}|`。

## 额外发现

### `functionCall` lowering 差异

`FormulaDisplaySwiftMathLowerer.lowerFunction` 当前对 `sin/cos/tan/...` 会输出：

- `sin(...)`

而不是：

- `\sin(...)`

证据：

- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Support/FormulaReadOnlyRendering.swift:644-660`
- 实测 parser 输出：
  - `sin(\sqrt{\emplaceholder{}})` → `[s, i, n, (, \sqrt{[]}, )]`

这不是本轮嵌套根号丢失的主根因，但它会让函数名走普通字符路径而非 large-operator 路径。

## 最终回答

1. `\left|\sqrt{\quad}\right|` 静态直送 SwiftMath parser 正常，根号不会在 parser 阶段消失。
2. 当前根号消失的主要位置是 `MathFormulaProjection.projectField(_:)`，不是 Bridge、不是 lowering、不是 SwiftMath parser。
3. `FormulaDisplayDocument` → `FormulaDisplaySwiftMathLowerer` 这段对于嵌套结构是递归且可工作的。
4. placeholder lowering 没有发现贪婪替换误删父结构的证据。
5. 真正的高风险逻辑是“把全空模板整体判成 empty field”，它会把 `sqrt(empty)`、`frac(sqrt(empty), y)`、`x^{sqrt(empty)}` 这类结构提前拍扁。
