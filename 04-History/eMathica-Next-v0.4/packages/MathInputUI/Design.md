# MathInputUI 设计

状态：DRAFT；eMathica 平台输入适配候选，未实现。服从 [共同约束](../../00-共同设计约束.md)。

## 职责与所有权

把键盘、指针、触控、输入法事件映射为 FormulaEditing 的动作；将 FormulaLayout 的结构几何映射为光标和选择反馈。本包拥有平台视图生命周期，不拥有最终持久公式、不解释数学含义，也不自动提交文档。

## 依赖

允许 FormulaModel、FormulaEditing、FormulaLayout、ProductUI。禁止 DocumentRuntime、Geometry、CAS、Persistence、RecognitionRuntime。识别候选可由宿主转换成合法公式编辑动作后输入；不要让所有输入方式互相依赖。

平台 UI target 可依赖 SwiftUI/UIKit/AppKit。编辑和布局核心留在其各自包。相较把 UI 放 FormulaEditing，这样可让 Collector 复用核心而自建平台入口；代价是宿主需要提供会话和提交回调。

## 公开接口

| 操作/入口 | 输入 | 输出/失败 | 宿主如何接收 |
|---|---|---|---|
| FormulaEditorView | 编辑会话句柄、显示环境、事件回调 | 平台视图 | Feature 控制会话绑定与文档提交 |
| handlePlatformInput | 键盘/输入法/触控事件 | 标准编辑动作或不支持事件 | FormulaEditing 执行动作并返回新编辑状态 |
| resolvePointer | 布局计划与指针坐标 | 结构位置或未命中/过期布局 | 转为编辑器可接受位置，不以像素坐标持久化 |
| requestCommit / requestCancel | 明确用户动作 | 宿主事件 | Feature 决定事务与业务校验；组件不能暗中保存 |
| presentSelection | 会话位置与匹配布局计划 | 光标/选区/可访问描述 | 布局与公式不匹配时重新请求布局 |

## 跨包流程

用户输入字符 → MathInputUI 适配事件 → FormulaEditing 产生候选 FormulaModel → FormulaLayout 生成当前结构布局 → UI 显示。用户确认时，宿主取得候选公式并进入语义转换/文档用例。语义不支持与排版成功可以同时存在，不能通过可显示推定可计算。

## 生命周期与失败

输入法组合状态尚未完成时，焦点切换、确认和取消的政策需显式规定。组件销毁不应把临时文本误提交。旧布局命中不得修改新公式位置；布局版本核对属于本输入目标的有效性检查。事件在两个编辑器间路由必须指向指定会话，不能依赖全局当前编辑器。

## 迁移依据

旧 MathInputSession 与 FormulaDisplay 的结构位置查询可参考；旧 Cursor/bridge/字符串兼容通路不作为新权威。重点保留编辑与只读布局分工，重新验证 IME、光标和撤销行为。

## 首期与验收

首期键盘公式输入、选择、确认/取消及结构点击；手写识别经宿主接入。验收：光标不进入持久公式；取消不提交；旧布局点击被拒绝或重算；两个编辑器不串会话；IME 与撤销边界明确；公式 UI 成功不掩盖语义诊断。

未决：平台版本、键盘工具组和具体Swift视图签名。后续模型不得顺手合并 FormulaModel/MathSemantics，也不得在组件内创建全局文档或调用 CAS。

## 消费示例、首个委托任务与拒绝边界

示例：宿主提供FormulaEditing会话，点击公式时先检查布局计划仍对应候选公式，再用FormulaLayout返回结构位置，交编辑器执行移动光标。确认动作返回候选公式给宿主；宿主完成文档提交后组件才呈现已提交状态。输入法事件先转成中立组合动作，不能把平台事件对象送入编辑核心。

首个任务：接一个公式编辑会话和一种键盘输入入口，完成点击结构位置、组合输入、确认与取消。前置为FormulaModel结构位置及FormulaEditing动作契约，交付宿主调用样例和平台适配；验收旧布局点击被拒绝、取消不写文档、两个控件不串焦点目标。

拒绝边界：旧计划命中不得猜成邻近合法位置；输入法组合未结束时失焦不能隐式提交半成品，必须采用明确策略。后端解释失败不能通过能正常排版而被消除。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[FormulaModel](../FormulaModel/Design.md)、[FormulaEditing](../FormulaEditing/Design.md)、[FormulaLayout](../FormulaLayout/Design.md)、[ProductUI](../ProductUI/Design.md)。

清单中的直接源码消费者：[PlaneFeature](../PlaneFeature/Design.md)、[NotebookFeature](../NotebookFeature/Design.md)、[SpaceFeature](../SpaceFeature/Design.md)。消费者名单不是反向依赖。
