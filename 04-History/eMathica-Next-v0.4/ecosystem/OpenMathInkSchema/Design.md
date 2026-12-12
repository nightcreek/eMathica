# OpenMathInkSchema — Design

状态：DRAFT，候选逻辑 Package；未批准为正式数据标准，未创建产品代码或运行测试。

## 目标与所有权

OpenMathInkSchema 拥有识别数据集的可交换样本与标注契约。它定义“采集到什么结构化证据”，不负责采集交互、清洗发布流程、识别算法或产品数学语义。Collector、Pipeline 与 HandwritingRecognition 可以消费同一契约，但消费者数量不改变 schema 的单一所有权。样本 ID、笔迹点/笔画、画布单位、原始标签、可选规范标签、提示词来源与非识别性采集 provenance 都属于本契约；它们不是 eMathica 的 Entity。

## 输入、操作与输出

| 操作 | 输入 | 输出/失败 | 主要消费者 |
|---|---|---|---|
| 解码与编码 | 带格式标识和版本的样本载荷 | 结构化样本；未知版本或损坏载荷产生诊断 | Collector、Pipeline、识别训练 |
| 验证 | 样本及可选 prompt corpus | 分级、可定位的问题列表；不修正原值 | Collector、Pipeline |
| 兼容读取 | 已支持的旧版本记录 | 保真载荷或显式不支持结果 | Pipeline、迁移工具 |

概念签名示意：`decode(bytes, formatVersion) -> Sample | DecodeDiagnostic`、`validate(sample, corpus?) -> [Issue]`。样本保留笔画顺序、点坐标/时间/压力等观测字段、画布单位、原始 LaTeX 与可选规范标签。标签可承载不透明的公式编辑来源数据，但 schema 不解析、不证明其数学等价，也不以 AST 或预览图替代原始标签。

## 依赖与跨包流程

允许源码依赖：`[]`。不得依赖 Collector、FormulaModel、FormulaEditing、FormulaLayout、ML 框架、OCR 或任何 eMathica 产品包。跨包流程为 Collector 通过平台适配取得笔迹、构造 schema 样本并校验；Pipeline 从版本化数据制品读取样本并再次校验；识别训练读取同一发布版本和划分清单。源码依赖图不表达数据制品消费关系。

## 生命周期、版本、平台与授权

schema 版本标识描述字段与语义兼容，不等同于数据集发行版或 Collector 版本。新增可选字段、改变单位、时间基准、笔画顺序或标签意义都需要明确兼容策略、迁移样例及诊断。未知字段是否原样保留、未知版本可否重存是未决问题；实现不得静默丢字段并宣称无损兼容。核心值模型应避免平台绘制类型；Foundation-only 仍不足以证明跨平台支持，目标平台清单和实际构建需另行验证。

schema 不拥有贡献者身份、同意记录或数据授权结论。样本只可携带经数据治理批准的匿名 provenance；授权范围、许可文本和撤回处理由数据集发布 owner 负责，Pipeline 必须将适用许可与来源关联到具体数据制品。

## 旧项目证据与迁移

旧 Collector 仓库中的 `OpenMathInkDatasetCore` 提供 InkPoint/InkStroke/InkSample、prompt corpus、验证器和 JSON codec；代码声明其不依赖 PencilKit/CAS/OCR/ML，适合作为迁移线索。该包物理上位于 Collector 仓库，独立 OpenMathInkDataset 仓库仍称格式设计未开始；旧 Collector 又存在并行导出格式。因此这些类型不能被称为已冻结或已发布标准，字段也需与 Next 语义逐项复核。

## 首期、验收与保留方向

首期冻结一份最小样例集及字段/单位/时间语义，验证往返编码、未知版本诊断、非法坐标/空笔画/标签错误报告、旧版本迁移和不丢原始笔迹。后续再考虑 InkML 导入导出、扩展传感器通道及跨语言实现。测试须为每个格式版本提供固定样例、兼容矩阵、拒绝/保留未知字段案例和隐私字段扫描；未运行测试不声明通过。

相比把 schema 与 Pipeline 合并，可让训练和采集工具仅消费轻量契约，代价是需要显式版本化数据文件；相比再拆 Stroke、Label、Provenance 多包，当前单一语义契约减少协调面，只有独立版本节奏出现后才拆分。

## 未决与开发边界

待决定：坐标规范、时间基准、同一作者分组键的隐私与生命周期、AST 载荷稳定性、未知字段保留规则、公共 JSON canonicalization，以及许可元数据的具体格式。后续模型不得把样本格式升级当作产品数学对象变更，不得自动规范化覆盖原始标签，也不得把图片存在视为笔迹有效。

## 消费示例、委托任务与边界失败

示例：导入器收到 `schemaVersion=1`、`coordinateUnit=normalized`、有序 strokes、原始 LaTeX `x^2` 和来源批次 ID；先解码，再调用样本验证。若成功，Collector 接受结构化样本进入待确认列表，Pipeline 只在来源清单与格式版本匹配后接收制品；若未知版本或 pressure 越界，分别拒绝解码或返回字段级诊断，不自动夹紧数值。消费者接受条件是原始轨迹、标签和来源均可追溯，不能只因 JSON 可解析就视为有效样本。

首个可委托任务：只做 schema 样例和验证规则审查，不实现包。前置未知为坐标时间基准、pressure 取值范围和匿名来源键政策；交付字段表、至少三份有效/无效 JSON fixture、兼容矩阵及决策问题。验收要求每个字段有单位/语义/可空规则，非法载荷有稳定诊断，原始标签不被规范化覆盖，且不引入其他源码依赖。

边界失败例：一是缺 `schemaVersion` 的旧包不能默认为当前版并静默保存；二是 LaTeX 可解析但没有对应授权记录时，Schema 可以描述样本，却不能代替 Pipeline 批准发布。其他对象的 Entity ID、展示样式和产品 Workspace 状态不得进入此契约。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：无内部包依赖。

清单中的直接源码消费者：[OpenMathInkPipeline](../OpenMathInkPipeline/Design.md)、[OpenMathInkCollector](../OpenMathInkCollector/Design.md)、[HandwritingRecognition](../HandwritingRecognition/Design.md)。消费者名单不是反向依赖。
