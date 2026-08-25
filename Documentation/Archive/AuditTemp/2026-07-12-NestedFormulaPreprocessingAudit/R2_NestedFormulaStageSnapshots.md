# Nested Formula Stage Snapshots

## 说明

本文件记录本轮临时审计测试抓到的阶段快照。

阶段：

AST  
→ MathFormula  
→ FormulaDisplayDocument  
→ Serializer  
→ SwiftMath Lowered Input  
→ SwiftMath Parser Result

## A. 单层结构基准

### A1. `\sqrt{x}`

- AST:
  - `template(sqrt, {radicand: symbol("x")})`
- MathFormula:
  - `template(sqrt, [symbol("x")])`
- DisplayDocument:
  - `sqrt(text("x"))`
- Serializer:
  - `\sqrt{x}`
- Lowered:
  - `\sqrt{x}`
- Parser:
  - 可正常解析；非本轮异常点。

### A2. `\frac{x}{y}`

- AST:
  - `template(fraction, {numerator: symbol("x"), denominator: symbol("y")})`
- MathFormula:
  - `template(fraction, [symbol("x"), symbol("y")])`
- DisplayDocument:
  - `fraction(text("x"), text("y"))`
- Serializer:
  - `\frac{x}{y}`
- Lowered:
  - `\frac{x}{y}`
- Parser:
  - 可正常解析；非本轮异常点。

## B. 两层嵌套结构

### B1. `abs(sqrt(x))`

- AST:
  - `template(absoluteValue, {content: template(sqrt, {radicand: symbol("x")})})`
- MathFormula:
  - `template(absoluteValue, [template(sqrt, [symbol("x")])])`
- DisplayDocument:
  - `absoluteValue(sqrt(text("x")))`
- Serializer:
  - `|\sqrt{x}|`
- Lowered:
  - `|\sqrt{x}|`
- SwiftMath final input:
  - `|\sqrt{x}|`
- Parser:
  - `[\|, \sqrt{[x]}, \|]` 类似结构，radical 保留。

### B2. `sqrt(frac(empty, y))`

- AST:
  - `template(sqrt, {radicand: template(fraction, {numerator: placeholder, denominator: symbol("y")})})`
- MathFormula:
  - `template(sqrt, [template(fraction, [sequence([]), symbol("y")])])`
- DisplayDocument:
  - `sqrt(fraction(sequence([placeholder]), text("y")))`
- Serializer:
  - `\sqrt{\frac{\placeholder{}}{y}}`
- Lowered:
  - `\sqrt{\frac{\emplaceholder{}}{y}}`
- SwiftMath final input:
  - `\sqrt{\frac{\emplaceholder{}}{y}}`
- Parser:
  - `[\sqrt{[\frac{[]}{[y]}]}]`
- 结果：
  - 根号、分数、placeholder 均保留。

### B3. `frac(sqrt(empty), y)`

- AST:
  - `template(fraction, {numerator: template(sqrt, {radicand: placeholder}), denominator: symbol("y")})`
- MathFormula:
  - `template(fraction, [sequence([]), symbol("y")])`
- DisplayDocument:
  - `fraction(sequence([placeholder]), text("y"))`
- Serializer:
  - `\frac{\placeholder{}}{y}`
- Lowered:
  - 如果直接从当前 AST 路径走，`sqrt` 已丢失，所以不会出现 `\sqrt`.
  - 如果直接构造 Document，正确 lowering 是 `\frac{\sqrt{\emplaceholder{}}}{y}`。
- SwiftMath final input:
  - 当前 AST 路径：不含 `\sqrt`
  - 直接构造 Document 路径：含 `\sqrt`
- Parser:
  - 直接构造 Document 路径：`[\frac{[\sqrt{[]}]}{[y]}]`
- 结果：
  - 根号消失点在 Projection，而不是 parser。

## C. 含空字段的嵌套结构

### C1. `abs(sqrt(empty))`

这是本轮最高优先级复现项。

- AST:
  - `template(absoluteValue, {content: template(sqrt, {radicand: placeholder})})`
- MathFormula:
  - `template(absoluteValue, [sequence([])])`
- DisplayDocument:
  - `absoluteValue(sequence([placeholder]))`
- Serializer:
  - `|\placeholder{}|`
- Lowered from current AST path:
  - 没有 `\sqrt`
- Lowered from manually constructed Document:
  - `|\sqrt{\emplaceholder{}}|`
- SwiftMath static input control:
  - `\left|\sqrt{\quad}\right|`
- SwiftMath parser for static control:
  - `[\inner[|]{[\sqrt{[]}]}[|]]`
- SwiftMath parser for manually constructed Document lowering:
  - `[|, \sqrt{[]}, |]`

结论：

- 根号不是在 SwiftMath 中消失。
- 根号是在 Projection 阶段因为 `sqrt(empty)` 被整体判空而消失。

### C2. `x^{sqrt(empty)}`

- AST:
  - `template(superscript, {base: symbol("x"), exponent: template(sqrt, {radicand: placeholder})})`
- MathFormula:
  - `template(superscript, [symbol("x"), sequence([])])`
- DisplayDocument:
  - `superscript(text("x"), sequence([placeholder]))`
- Serializer:
  - `x^{\placeholder{}}`
- Lowered from current AST path:
  - 不含 `\sqrt`
- Lowered from manually constructed Document:
  - `x^{\sqrt{\emplaceholder{}}}`
- Parser for manually constructed Document lowering:
  - `[x^{[\sqrt{[]}]}]`

结论：

- `sqrt(empty)` 在 exponent 位置也会被 Projection 折叠。

### C3. `sin(sqrt(empty))`

- AST:
  - `template(sin, {argument: template(sqrt, {radicand: placeholder})})`
- MathFormula:
  - `function(sin, [sequence([])])`
- DisplayDocument:
  - `function(sin, [sequence([placeholder])])`
- Serializer:
  - `sin(\placeholder{})`
- Lowered from current AST path:
  - 不含 `\sqrt`
- Lowered from manually constructed Document:
  - `sin(\sqrt{\emplaceholder{}})`
- Parser for manually constructed Document lowering:
  - `[s, i, n, (, \sqrt{[]}, )]`

结论：

- 主问题仍是 Projection 折叠；
- 同时可见一个次级问题：lowerer 当前输出 `sin(...)`，不是 `\sin(...)`。

## D. 三层及以上嵌套

### D1. `\left|\sqrt{\frac{x}{y}}\right|`

- 静态 LaTeX 控制组可解析。
- parser 会保留 inner radical 与 fraction。
- 本轮未见 SwiftMath parser 主动丢结构的证据。

### D2. `\left(\sqrt{\frac{\quad}{\quad}}\right)`

- 通过结构类比，`sqrt(frac(placeholder, placeholder))` 只要在 Projection 后仍保留 `sqrt` 和 `frac`，SwiftMath parser 能接受。
- 本轮已通过 `sqrt(frac(placeholder, y))` 的直接 Document 路径证实这一点。

## E. 结构容器类

### E1. `cases`

- AST:
  - `cases(rows: 2)`，row 0 = `sqrt(x)`，row 1 = `frac(x, y)`
- MathFormula:
  - 两行都保留为 template
- DisplayDocument:
  - `cases([sqrt(x)], [frac(x,y)])`
- Serializer:
  - `\begin{cases}\sqrt{x}\\\\\frac{x}{y}\end{cases}`
- Parser:
  - parse 成功

### E2. `matrix`

- AST:
  - 2×2 matrix，含 `sqrt(x)`、`frac(x,y)`、`x^2`、`|x|`
- MathFormula:
  - 四格结构都保留
- DisplayDocument:
  - `matrix(pmatrix, ...)`
- Lowered:
  - `\begin{bmatrix}\sqrt{x}&\frac{x}{y}\\\\x^{2}&|x|\end{bmatrix}`
- Parser:
  - parse 成功

结论：

- 对非空 nested child，container 本身没有丢子节点。

## 关键对照表

| 公式 | 当前 AST 路径 | 直接构造 Document 路径 | 最终输入是否保留 `\sqrt` | 结论 |
| --- | --- | --- | --- | --- |
| `abs(sqrt(x))` | 保留 | 保留 | 是 | 正常 |
| `abs(sqrt(empty))` | 折叠成 `abs(placeholder)` | 保留 `abs(sqrt(placeholder))` | 当前 AST 路径否，Document 路径是 | Projection 丢失 |
| `sqrt(frac(empty,y))` | 保留 | 保留 | 是 | 正常 |
| `frac(sqrt(empty),y)` | 折叠成 `frac(placeholder,y)` | 保留 `frac(sqrt(placeholder),y)` | 当前 AST 路径否，Document 路径是 | Projection 丢失 |
| `x^{sqrt(empty)}` | 折叠成 `x^{placeholder}` | 保留 `x^{sqrt(placeholder)}` | 当前 AST 路径否，Document 路径是 | Projection 丢失 |
| `sin(sqrt(empty))` | 折叠成 `sin(placeholder)` | 保留 `sin(sqrt(placeholder))` | 当前 AST 路径否，Document 路径是 | Projection 丢失 |
