# MathInput Nested Structure Preservation Audit

日期：2026-07-13  
范围：检查 `MathInput AST -> MathFormulaProjection -> FormulaDisplayDocument -> 当前 lowering` 对“多层结构 + 空字段”的现实行为。

## 结论

这条链路不是“全坏”，而是**部分结构保留、部分结构折叠**。

- 已保留的代表例子：
  - `sqrt(fraction(empty, y))`
  - `absoluteValue(sqrt(fraction(empty, y)))`
  - `sin(sqrt(fraction(empty, y)))`
  - `cases value = fraction(empty, y)`
- 仍被折叠的代表例子：
  - `absoluteValue(sqrt(empty))`
  - `fraction(sqrt(empty), y)`
  - `x^(sqrt(empty))`
  - `sin(sqrt(empty))`
  - `matrix cell = sqrt(empty)`
  - `piecewise condition = absoluteValue(empty)`
  - `parametric xField = sqrt(empty)`

也就是说，当前问题已经不是“所有嵌套结构都会在 Projection 阶段消失”，而是：

- **当内层模板本身只包含空叶子时，某些父字段仍会把整个子模板压扁成空 sequence。**
- **当内层模板内部还带有第二层真实结构时，Projection 能保留更多层级。**

## 原始快照

- 阶段快照：[`mathinput_nested_stage_snapshots.md`](/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/mathinput_nested_stage_snapshots.md)
- 当前 lowering：[`formula_display_current_lowering.md`](/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/formula_display_current_lowering.md)

## 分阶段判断

### A. AST 到 MathFormulaProjection

#### 已保留结构

1. `sqrt(fraction(empty, y))`

- AST：
  - `template(sqrt)`
  - child 是 `template(fraction)`
- MathFormula：
  - `template(sqrt)`
  - radicand 下仍有 `template(fraction)`
- 结论：
  - `sqrt` 与 `fraction` 两层都保留。

2. `absoluteValue(sqrt(fraction(empty, y)))`

- AST 中三层结构完整。
- MathFormula 中仍为：
  - `absoluteValue`
  - `sqrt`
  - `fraction`
- 结论：
  - 三层结构保留。

3. `sin(sqrt(fraction(empty, y)))`

- AST 中 `sin -> sqrt -> fraction`
- MathFormula 中仍为：
  - `function(sin)`
  - `template(sqrt)`
  - `template(fraction)`
- 结论：
  - 函数参数中的深层嵌套可保留。

#### 仍发生折叠

1. `absoluteValue(sqrt(empty))`

- AST：
  - `absoluteValue -> sqrt -> placeholder`
- MathFormula：
  - `absoluteValue -> sequence([])`
- Document：
  - `absoluteValue -> placeholder`
- serialized：
  - `|\placeholder{}|`
- 结论：
  - `sqrt` 在 Projection 阶段消失。

2. `fraction(sqrt(empty), y)`

- AST：
  - numerator 是 `sqrt(empty)`
- MathFormula：
  - numerator 直接变 `sequence([])`
- Document：
  - numerator 变 placeholder
- serialized：
  - `\frac{\placeholder{}}{y}`
- 结论：
  - numerator 内层 `sqrt` 被折叠。

3. `x^(sqrt(empty))`

- AST：
  - exponent 是 `sqrt(empty)`
- MathFormula：
  - exponent 变 `sequence([])`
- Document：
  - exponent 变 placeholder
- serialized：
  - `x^{\placeholder{}}`
- 结论：
  - exponent 内层 `sqrt` 被折叠。

4. `sin(sqrt(empty))`

- AST：
  - `function(sin)` argument 是 `sqrt(empty)`
- MathFormula：
  - argument 直接变 `sequence([])`
- Document：
  - argument 变 placeholder
- serialized：
  - `sin(\placeholder{})`
- 结论：
  - 函数参数中的单层空模板仍会丢失。

5. `matrix cell = sqrt(empty)`

- AST：
  - cell[0,0] 是 `sqrt(empty)`
- MathFormula：
  - cell[0,0] 变 `sequence([])`
- Document：
  - cell[0,0] 变 placeholder
- serialized：
  - `\begin{pmatrix}\placeholder{}&y\end{pmatrix}`
- 结论：
  - container cell 对“空内层模板”仍会折叠。

6. `piecewise condition = absoluteValue(empty)`

- AST：
  - rowCondition(0) 是 `absoluteValue(empty)`
- MathFormula：
  - rowCondition(0) 变 `sequence([])`
- Document：
  - rowCondition(0) 变 placeholder
- serialized：
  - `\begin{cases}x,&\placeholder{}\\\\y,&z\end{cases}`
- 结论：
  - piecewise condition 仍会折叠父模板。

7. `parametric xField = sqrt(empty)`

- AST：
  - x field 是 `sqrt(empty)`
- MathFormula：
  - x field 变 `sequence([])`
- Document：
  - x field 变 placeholder
- serialized：
  - `\begin{cases}x=\placeholder{}\\y=y\end{cases},\ t\in t`
- 结论：
  - parametric field 仍会折叠父模板。

### B. FormulaDisplayDocument 到当前 lowering

这一步本轮没有再丢结构；当前 production lowering 是：

- `.placeholder` -> `\emplaceholder{}`
- 函数名在 lowering 时升级为 SwiftMath 命令

证据：

- `absolute_sqrt_empty`
  - serialized: `|\sqrt{\placeholder{}}|`
  - lowered: `|\sqrt{\emplaceholder{}}|`
- `sqrt_fraction_empty_y`
  - serialized: `\sqrt{\frac{\placeholder{}}{y}}`
  - lowered: `\sqrt{\frac{\emplaceholder{}}{y}}`
- `function_sin_sqrt_empty`
  - serialized: `sin(\sqrt{\placeholder{}})`
  - lowered: `\sin(\sqrt{\emplaceholder{}})`

这说明：

- **只要 Document 里还有父结构，current lowering 会把父结构保留下去。**
- 当前设计任务里希望最终改成 `\quad`，但现实 production 还不是 `\quad`，而是 `\emplaceholder{}`。

## 现实判定

### 当前已经可以明确回答

1. “结构节点永远保留”这一规则，当前 **尚未完全成立**。
2. “只有空叶子才会最终退化为空字段”这一规则，当前 **只在一部分路径成立**。
3. “问题是否全部在 SwiftMath”这一判断，当前答案是 **否**。
4. “问题是否全部在 Projection”这一判断，当前也不是简单的全量，是 **条件性折叠**。

### 现在最接近根因的表述

`MathFormulaProjection.projectField(_:)` 目前虽然已经对 `template` 做了优先投影，但现实仍存在一组场景会把“只含空叶子的内层模板”折叠成 `sequence([])`，这些场景主要集中在：

- function argument
- fraction numerator / denominator 中的空模板子结构
- superscript exponent / subscript field 中的空模板子结构
- matrix / piecewise / parametric 等容器字段

## 对下一轮修复的直接含义

下一轮如果要实现用户提出的正式规则，应以这个不变量为准：

- 结构节点存在，就保留结构节点。
- 只有真正的空叶子字段，才在最终 SwiftMath lowering 阶段变成 `\quad`。

按本轮现实，至少需要继续补齐：

- function argument
- matrix cell
- piecewise field
- parametric field
- script field
- fraction child field

这些场景对“空模板子结构”的递归保留。
