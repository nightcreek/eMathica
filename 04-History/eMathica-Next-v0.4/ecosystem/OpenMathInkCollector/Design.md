# OpenMathInkCollector — Design

状态：DRAFT，候选采集工具；可由 SwiftUI/PencilKit 实现，但尚未决定是否 SwiftPM、独立 App 或跨平台产品。

## 目标与所有权

OpenMathInkCollector 是 OpenMathInk 的人类采集与标注工具，拥有采集会话、局部草稿、编辑交互、同意门槛、预览适配及显式导出。它将设备输入转换为 OpenMathInkSchema 样本，提供给 Pipeline 或其他正式导入方。它不拥有数据集发布许可、不负责训练、不负责识别模型推理，也不属于 eMathica 数学创作运行时。PencilKit drawing、图像预览与编辑光标都是来源/呈现信息，schema 中笔迹数据才是结构化记录。

## 输入、操作与输出

| 操作 | 输入 | 输出/失败 | 主要消费者 |
|---|---|---|---|
| 开始会话 | 采集方案、隐私/同意版本 | 可追溯会话；未同意时不能进入可贡献流程 | 贡献者 |
| 采集 | 平台笔迹事件、画布条件 | 临时笔迹缓冲；取消则丢弃或保留本地草稿 | 标注界面 |
| 标注与确认 | 原始输入、公式编辑器会话 | 原始标签及可选结构化引用；诊断保留不兼容状态 | 贡献者、审核员 |
| 导出 | 已确认样本、同意记录、格式版本 | Schema-compatible 数据包或逐项错误；不自动上传 | Pipeline、贡献者 |

示意 API：`capture(platformEvent) -> DraftStroke`；`confirm(draft, label) -> SchemaSample | Diagnostics`；`export(selection, destination) -> ExportReport`。UI adapter 可调用 FormulaModel、FormulaEditing、FormulaLayout 的明确入口呈现公式结构、编辑会话与布局；适配必须保留原始笔迹和公式来源，不能把预览图当标签真值。

## 源码依赖与数据流程

允许源码依赖：`[OpenMathInkSchema, FormulaModel, FormulaEditing, FormulaLayout]`，平台 UI adapter 位于工具内部明确 target。不得依赖 eMathica App、Workspace、CAS、Geometry、Sampling、Rendering runtime 或任何 ML 训练实现。依赖 Formula 包只为提供通用公式输入/显示能力，不表示 eMathica 产品依赖采集工具。流程为：平台输入→Collector 草稿/编辑→Schema 样本校验→本地确认→用户明确导出→独立 Pipeline 导入/发布。Collector 不源码依赖 Pipeline，交接通过格式化数据制品完成。

## 生命周期、授权与平台边界

采集会话、草稿、已确认样本、已导出副本是不同状态；导出不能抹去本地原始记录，除非明确删除操作与策略。Consent 文本版本、接受范围和导出时的用户动作应可审计；身份信息与笔迹数据分离存储并最小化，自动上传默认禁止。贡献者授权不能等同于数据集开放许可，发布 owner 仍需审核。平台适配把 PencilKit/触控等事件映射到 schema 的坐标与传感器字段；具体尺度映射必须标明，不应把设备单位伪装成通用单位。macOS、iPadOS 与非 Apple 平台能力分别验证。

## 旧项目证据与不可照搬之处

旧 Collector 实现了 PencilKit 采集、本地 JSON/PNG/`.drawing` 存储、Consent UI 与显式文件夹导出；Xcode 项目直接以相对路径依赖 SharedLibraries 中 EMathica-prefixed 的 MathInput、FormulaKeyboard、FormulaDisplay 和 Theme 包。当前 app 入口存在新 DatasetCollectorWorkspaceState，旧 AppRootView/测试仍留有 CollectorWorkspaceState 和另一套 V2 exporter；DatasetCore 包实际嵌在 Collector 仓库。可提取的是交互/数据流线索与兼容样例，不继承相对路径耦合、双状态源或旧格式即标准的假设。源码与测试未证明当前设备交互、隐私合规或 Next 运行成功。

## 首期、验收与保留方向

首期做一个会话：采集单个样本、添加/修改公式标签、显示诊断、显式确认并导出。验收要求：取消不产生确认样本；错误标签不覆盖旧值；同意未完成时阻止贡献型导出；导出带 schema/格式版本和校验报告；原始笔迹不被渲染替代；重复打开可恢复本地草稿；产品 eMathica 无需 Collector 或数据目录独立构建。测试包括 UI adapter 映射、存储迁移、权限/同意矩阵、格式兼容和取消/失败路径。后续再做批量采集、质量审核、键盘优化、多平台 adapter 与无障碍。

与 Pipeline 合并可减少初期目录，但会把交互工具和批处理/发布环境捆绑；拆成采集协议、画布协议、导出协议多个包则过早固定抽象。建议先单一工具项目、内部模块分层。

## 未决与开发边界

未决：FormulaModel/Editing/Layout 的最小消费接口、原始与规范标签的编辑策略、草稿加密/删除/备份、离线同意撤销、平台坐标转换、自动保存、导出时 consent 的具体字段。后续开发不得为了快捷将平台类型泄露给 Schema，也不得调用数据集作为 eMathica runtime 资产。

## 消费示例、委托任务与边界失败

示例：采集设备提供画布 800×600 points、两条有序笔画和公式编辑会话提交的原始标签 `x^2`；Collector adapter 映射坐标并构造 Schema 样本，显示字段验证结果。贡献者确认且 consent revision 有效后，导出含样本、来源、schema version 和 consent 证明的本地目录；Pipeline 读取导出制品并再次验证，不调用 Collector UI。格式正确、来源齐全且授权范围覆盖该用途，才可进入待发布批次；不得把预览 PNG 当作笔迹输入。

首个可委托任务：只梳理采集事件到 Schema 字段的映射和离线导出契约，不做 UI 或设备实现。前置未知为坐标换算、公式编辑输出中哪些字段允许持久化、consent 撤回语义；交付映射表、一个导出 fixture 和异常流程图。验收要求未知单位不冒充标准单位、未同意阻断贡献导出、导出不自动上传、与 Formula 包的依赖方向不反转。

边界失败例：一是设备事件带屏幕坐标却缺画布比例，不能直接标成 normalized；二是 FormulaLayout 只能显示失败时，不得把旧预览图或空图静默写成已标注样本。Collector 不判断公式数学正确性、不批准公开许可，也不调用训练模型写入产品文档。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[OpenMathInkSchema](../OpenMathInkSchema/Design.md)、[FormulaModel](../../packages/FormulaModel/Design.md)、[FormulaEditing](../../packages/FormulaEditing/Design.md)、[FormulaLayout](../../packages/FormulaLayout/Design.md)。

清单中的直接源码消费者：由 App、工具入口或外部制品消费端接入；详见本包接口表。消费者名单不是反向依赖。
