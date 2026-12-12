# FormulaModel — Design

状态：DRAFT；候选逻辑 Package，未批准、未实现、未验证。下述 API 是行为示意，不是已冻结代码。

## 目标与权威

FormulaModel 拥有可持久化、可跨模块传递的公式记法结构：用户写入的 token、命令、显式分组、上下标边界、环境边界和有界的原始/未知扩展载荷。它回答“公式记法中有哪些结构及其顺序”，不宣称其语义解释或视觉布局。一个线性结构可作为候选起点，但具体节点、schema 与版本尚未冻结。

它不拥有数学 Expr、语义等价、求值、光标/选择/撤销、布局盒、字体、渲染或文档 Entity ID。FormulaModel 中的符号拼写与 MathSemantics.Symbol 不是同一事实；二者的转换由 FormulaInterpretation 负责。源文本、公式记法结构和语义解释必须分别标识，不能同时成为可独立编辑的权威。

## 依赖与消费者

允许源码依赖：`[]`。不得依赖 MathSemantics、FormulaEditing、FormulaLayout、SwiftUI、排版库、CAS、Workspace 或持久化包。消费者：FormulaEditing、FormulaLayout、FormulaInterpretation、Notebook/DocumentModel 与公式导入导出适配器；消费者不意味着 FormulaModel 依赖这些模块。

## 操作表

| 操作 | 输入 | 输出 / 失败 | 消费者 |
|---|---|---|---|
| 创建结构 | 有序公式元素 | 有效 Formula；边界/环境不配对等返回结构诊断 | Editing、Layout、Interpretation |
| 查询子结构/范围 | Formula、结构位置 | 节点及稳定结构位置；越界/陈旧位置返回显式失败 | Editing、Layout |
| 规范序列化 | Formula、编码版本 | 记法字符串或格式化错误；只规范记法不化简数学 | 导出、迁移 |
| 解码 | 字节/字符串及 schema 版本 | Formula、迁移诊断或拒绝损坏已知数据 | Storage adapter |
| 保留未知扩展 | 未识别元素与原载荷 | 若格式策略允许，原载荷可读写但标为不可解释 | Storage、未来插件 |

示意：`decode(data, version) -> Decoded<Formula, diagnostics>`；未知数据不应被默默降级为普通文字。空公式、编辑器占位符、未完成编辑的语义需要分开规定。

## 跨包流程

持久化适配器从一致的已提交文档快照取得 Formula 并编码。编辑器创建自己的候选编辑状态，通过 FormulaEditing 生成新的 Formula 值；文档用例检查当前编辑事务仍有效后提交此值。FormulaInterpretation 读取同一提交值以产生 Expr/诊断；FormulaLayout 读取它派生布局计划。两个消费者不能反向修改 FormulaModel。保存过程中候选编辑不混入普通快照；撤销历史暂不要求跨重开持久化。

## 生命周期与兼容

Formula 是不可变值快照；编辑过程中可能有不完整候选，但是否允许将其作为已提交 Formula 保存，须由明确文档契约决定。结构位置必须能区分来源 Formula 发生变化后的陈旧引用。schema 版本、未知元素保留、格式迁移和原始记法边界必须明确；FormulaModel 不直接读写文件或 URL。核心模型保持非平台化；Foundation 使用与否仍需构建矩阵证明跨平台。

## 旧项目线索与风险

旧 MathFormula 设计提出结构化记法、显式分组、脚本/环境边界、规范化不改变数学含义、FormulaDisplay 只读等可提取原则。不能直接继承旧递归 enum、MathInput AST 变第二权威、SwiftMath/显示树作为持久源、rawLaTeX 成为正常路径或 Codable 自动等于兼容保证。旧跨模块迁移材料是线索，非 Next schema 决策。

## 首期范围与验收

首期覆盖常见 token、命令、显式结构组、scripts、fraction/root 参数组、matrix/cases 环境边界、空结构和受限 raw/extension；不追求完整 TeX。验收：记法往返保留结构；规范化不做化简/展开/求值；畸形已知结构拒绝且附位置诊断；未知项按明示策略保留或拒绝，不变成普通文字；编辑状态、Expr、布局数据不会编码进公式模型。

## 未决与方案比较

未决：线性元素与树形视图的内存形状、稳定位置表示、未知 payload 可编辑程度、schema 版本迁移以及未完成公式持久化。与 MathSemantics 合并可减少桥接，却会令源记法与含义互相污染；把 token/command/group 各拆包会制造无价值的依赖边。建议 FormulaModel 单一窄 owner，结构设计以编辑、语义转换和兼容样例共同试验后定型。

## 后续开发约束

新增元素须声明记法范围、结构合法性、canonical 输出、迁移/未知行为及 Editing/Layout/Interpretation 的处理。不能把 token 拼写解释成数学事实，不能加入 UI、字体或实体身份字段。

## 消费示例、首个委托任务与拒绝边界

消费示例：FormulaEditing 收到插入“根号组”的编辑意图，在当前编辑会话产出候选 Formula；调用方核对候选基于的源结构仍是会话当前值，且结构诊断为空，再将候选交宿主提交。提交后 FormulaLayout 可读取该结构生成版面，FormulaInterpretation 独立返回语义诊断。若根号参数缺失，结构可作为未完成编辑候选，但不得被包装为已完成语义；若遇到未知命令，按未知扩展策略保留原节点或拒绝，不能降格成普通文本以伪造成功。

首个委托任务：收集并定义一组小型公式结构样例，覆盖 token、显式分组、上下标、fraction/root、空组和未知节点；不选择最终树/线性存储结构。前置问题是明确“结构合法”与“编辑中未完成”的样例差别。交付包括输入结构、规范输出、位置诊断和未知内容往返记录；验证由 Editing/Layout/Interpretation 消费同一值且均不改写它。不得据此冻结 schema 版本策略。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：无内部包依赖。

清单中的直接源码消费者：[FormulaEditing](../FormulaEditing/Design.md)、[FormulaLayout](../FormulaLayout/Design.md)、[FormulaInterpretation](../FormulaInterpretation/Design.md)、[NotebookModel](../NotebookModel/Design.md)、[MathInputUI](../MathInputUI/Design.md)、[RecognitionRuntime](../RecognitionRuntime/Design.md)、[PlaneFeature](../PlaneFeature/Design.md)、[NotebookFeature](../NotebookFeature/Design.md)、[OpenMathInkCollector](../../ecosystem/OpenMathInkCollector/Design.md)。消费者名单不是反向依赖。
