# Nested Empty Field Rendering Design

日期：2026-07-13  
性质：设计与验证结论，不修改 production 实现。

## 目标规则

统一目标应是：

1. 结构节点永远保留。
2. 只有真正的空叶子字段，在最终送入 SwiftMath 时才 lowering 为 `\quad`。
3. `\quad` 只是最终排版载体，不是编辑态结构模型。

## 本轮证据支持的设计

### 1. SwiftMath 能承担最终排版

本轮静态直送能力矩阵已经证明：

- `\sqrt{\quad}`
- `\frac{\quad}{y}`
- `\left|\sqrt{\quad}\right|`
- `\sqrt{\frac{\quad}{y}}`
- `\sin\left(\sqrt{\frac{\quad}{y}}\right)`
- `matrix/cases/piecewise/parametric`
- `sum/integral/limit`

都可以被 SwiftMath 解析并排版。

所以设计上可以把最终排版责任明确放到：

`FormulaDisplayDocument -> SwiftMath lowering -> SwiftMath`

而不需要再担心“多层 `\quad` 结构本身不被 SwiftMath 支持”。

### 2. 当前 production lowering 不是 `\quad`

当前现实是：

- serialized 文档仍然是 `\placeholder{}`
- production lowering 把它变成 `\emplaceholder{}`

证据见：

- [`formula_display_current_lowering.md`](/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/formula_display_current_lowering.md)

所以这轮设计应明确区分：

- 当前现实实现
- 目标规则

目标规则是：  
**最终 SwiftMath 输入应改成 quad-like 空白，而不是继续依赖自定义 placeholder command。**

## 正式设计建议

### 设计不变量 1：模板节点不能因为“内部为空”而消失

正确：

- `sqrt(empty)` -> `\sqrt{\quad}`
- `fraction(empty, y)` -> `\frac{\quad}{y}`
- `abs(sqrt(empty))` -> `\left|\sqrt{\quad}\right|`
- `sin(sqrt(empty))` -> `\sin(\sqrt{\quad})`

错误：

- `sqrt(empty)` -> `\quad`
- `abs(sqrt(empty))` -> `\left|\quad\right|`
- `sin(sqrt(empty))` -> `\sin(\quad)`

### 设计不变量 2：空叶子与空模板必须分开处理

允许直接作为“空字段”处理的只能是：

- placeholder leaf
- empty sequence
- 缺失 field

不允许直接替换成空字段的是：

- sqrt
- fraction
- absoluteValue
- parentheses / brackets / braces
- functionCall
- matrix cell
- cases / piecewise / parametric 容器字段

### 设计不变量 3：container 必须递归保留子结构

matrix / cases / piecewise / parametric 的每个 field / cell 都必须继续递归：

- 若 cell 内是模板，则保留模板
- 只有 cell 内最末端空叶子才变空字段

不能采用“容器字段只接受可见文本”的隐式规则。

### 设计不变量 4：函数语义与排版语义分开

当前 lowering 已经证明一个正确方向：

- serialized: `sin(\sqrt{\placeholder{}})`
- lowered: `\sin(\sqrt{\emplaceholder{}})`

这说明：

- 上游结构语义可以保留为 function node
- 最终 SwiftMath 输入再转换为 `\sin(...)`

目标设计中，这条规则应继续保留，只把空字段载体从 `\emplaceholder{}` 改为 `\quad`。

## 推荐目标链路

```text
MathInput AST
  -> MathFormulaProjection
  -> FormulaDisplayDocument
  -> SwiftMath lowering
  -> final LaTeX with quad-like empty leaves
  -> SwiftMath
```

其中只有最后一步 lowering 才允许出现 `\quad`。

## 推荐修复边界

下一轮 production 修复如果启动，建议遵守：

### 可修改

- `MathFormulaProjection`
- `FormulaDisplayBridge`
- `FormulaDisplaySwiftMathLowerer`
- 容器字段的递归保留逻辑

### 不应顺手修改

- SwiftMath vendor
- Editor Preview 容器布局
- cursor
- placeholder overlay
- keyboard
- legacy renderer

原因：

- 本轮证据已经把“SwiftMath 能不能画”与“结构有没有保留”拆开了。
- 现在最有信息增益的修复位置是 projection / document / lowering，而不是继续扩大到 UI 或 vendor。

## 这轮设计能支持的判断分支

### 情况 A

静态 `\quad` 多层结构全部正常。  
本轮结果：**是**。

### 情况 C

AST 路径最终 LaTeX 与静态目标不等价。  
本轮结果：**部分成立**。

更准确地说：

- 有些路径已经等价，比如 `sqrt(fraction(empty, y))`
- 有些路径仍被折叠，比如 `abs(sqrt(empty))`

### 情况 D

最终 LaTeX 等价但 App 仍不显示，则问题在 snapshot / 容器。  
本轮没有直接重跑 Editor Preview live 容器，因此不对这一步下新结论；但本轮已经证明，至少在“静态 `\quad` 多层结构”层面，SwiftMath 不是阻塞点。

## 下一轮最值得做的事情

如果进入 production 修复，建议顺序是：

1. 把“结构保留 / 空叶子替换”写成统一递归不变量。
2. 对以下场景补齐自动测试：
   - function argument
   - fraction child
   - superscript/subscript child
   - matrix cell
   - piecewise row field
   - parametric field
3. 只在最终 lowering 阶段把空叶子改成 `\quad`。
4. 再做一次 `static quad` vs `AST path final LaTeX` 等价性复核。

## 本轮最终判断

本轮可以明确回答：

- SwiftMath 能画多层 `\quad` 结构：**能**
- 当前系统是否已经遵守“结构永远保留、只有空叶子才降成空白”：**还没有**
- 当前最该修的点：**Projection / container field recursion / final empty-leaf lowering**
