# MathKeyboard 设计

状态：DRAFT。首个 Swift 前端纵切用于 macOS realtime plot，并提供 SwiftUI 产品视图。HTML 原型只提供布局与交互参考；其 textarea、LaTeX 字符串插入和演示识别逻辑不进入本 Package。

## 职责与权威

`MathKeyboard` 定义键盘 transient state、按键可用性和 `MathKeyboardIntent`。意图描述用户动作，不携带 `FormulaNode`、`FormulaEdit`、公式位置或语义结果。`MathKeyboardApple` 只呈现键位、模式、左右手布局、shift、变式菜单和手写面板壳，并将动作回调给宿主。

正式链路为：

```text
MathKeyboard UI
→ MathKeyboardIntent
→ FormulaUI adapter / host action
→ FormulaUI authoring proposal
→ host confirmation
→ Formula
```

FormulaUI authoring session 持有当前结构位置和 selection。宿主拥有 Formula 确认、语义解释、FunctionDefinition、history 与下游 Plane 状态。Keyboard 不拥有 Formula tree、selection authority、history、Sampling 或 graph state。layer、alphabet、shift、handedness 和 handwriting panel 均为 transient presentation state。

## Intent 与映射

键盘操作经 `MathKeyboardFormulaUIAdapter` 映射到 FormulaUI authoring event。数字和小数点走 grapheme 输入；运算符使用 `FormulaOperator`，函数/命名构造与集合/逻辑量词使用 `FormulaTemplateKind` 或现有结构节点，π与符号使用明确符号/常量输入。除号、斜杠和除法键统一请求分式结构。键盘不把功能构造降级为 `FormulaNode.operation(String)`。Undo、Redo 和 Confirm 是 host action。切层、换字母、shift、左右手与手写 panel 操作不会生成 Formula edit。

适配器不复制 `AuthoringResolver`，不构造 Formula AST，也不做名字解析。当前 Plane host 的符号 scope 只声明 `x`；未声明符号的按键不会暗中创建 declaration，host 保持 FormulaUI 的 unresolved-symbol 诊断。

## 首片键位能力

当前目录的三个主键层各含 24 个键，并包含目录中声明的全部长按变体。每个可输入键/变体都有 FormulaUI 路由：算术/集合/逻辑运算是 typed operator 或 condition；分式、幂、根式、函数、矩阵、cases、参数式、向量、微积分、集合构造和量词为可编辑 Formula branch。矩阵/分段/参数式的维度由键位变体固定，槽位内容可继续编辑；本轮没有增加行列/分支拓扑编辑命令。除 sin/cos 与既有基础 Expr 记法外，结构能存储、排版和编辑不表示当前 MathSemantics/CAS 可解释或计算它。当前 Plane scope 只声明 `x`；其他符号仍作为作者候选输入，不按名称自动创建 declaration。纵向导航通过 Formula branch target 与 LayoutPlan 候选解析；手写识别仍保持 UI/host 边界。

模板 selection 行为由 FormulaUI resolver 与 Formula edit contract 决定。键盘只发送 typed template command，不读取或改写 Formula AST，也不移动选区。对于 FormulaUI 已定义的 fraction、root、group、function、power/subscript 与 generic template branch，resolver 可把同一 sequence 的非空选区表达为单个 wrap proposal；不兼容的跨 branch / sequence selection 明确不处理并保留 selection。键盘不承担包裹规则或 history；host 接受 wrap 后以单个 Formula edit 事务记录 undo/redo。

### 按键视觉与命中层级

按键采用从外到内的明确层级：`Button` 命中区域覆盖完整键帽；键位文字/公式字形位于前景；Liquid Glass 或旧系统材质、色调和描边作为背景层绘制。视觉材质不得遮挡标签或缩小按键的可点击区域。长按变式菜单仍由同一个 Button 承载，键盘 intent 路由保持不变。

## HTML 参考与平台范围

首片复现固定数字/变量区、主键区与独立 dock、函数/字母/运算/集合逻辑层、左右手镜像、Undo/Redo/删除/确认/方向导航、shift 与 Latin/Greek 切换、按键变式菜单、手写 panel 壳，以及 SwiftUI 系统材质支持的明暗环境。字母层采用 HTML 的 QWERTY 物理布局、数字行、Latin/Greek 映射及独立 2×4 数学符号区。HTML 有 6×4 切换键区、5×4 固定键区、长按变式菜单、导航与手写板。系统 SwiftUI 主题承担浅/深外观；不复制 HTML 调参器、Inspector、textarea 和手写识别。

首个 host 是 macOS realtime plot。SwiftUI frontend 本身可构建于 macOS/iOS target；iPad 横屏适配需设备级布局验收，iPhone/竖屏及最终视觉、无障碍规范不在本 slice 的已验证范围。

## Handwriting

面板包含 drawing placeholder、Clear、Cancel、Confirm 状态入口。它不执行识别，也不把确认映射成固定示例 Formula。未来识别应输出 Formula candidate 或 typed intent，再由 FormulaUI/host 决定提交。

## 变更边界

增加按键只要映射到现有 typed FormulaUI contract，属于键盘层扩展。新增 Formula 结构能力、selection 语义、数学解释规则或 history ownership 不属于键盘扩展，应由对应 Package 单独设计。不得将字符串解析或第二份可写 Formula 引入键盘。
