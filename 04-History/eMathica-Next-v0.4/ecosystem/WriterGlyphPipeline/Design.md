# WriterGlyphPipeline — Design

状态：DRAFT，候选数据处理工程；旧项目没有已验证的 WriterGlyph 流水线。

## 目标与所有权

WriterGlyphPipeline 负责生成笔迹样本的导入、审查、质量报告、去重、分组、数据划分和发布。它拥有数据集产品和发布过程，不拥有 WriterGlyphSchema 字段定义、不运行生成模型，也不承担通用 ML 训练编排。输出必须使每条生成轨迹可追溯到输入条件、模型制品、处理规则和授权状态。

## 输入、操作与输出

| 操作 | 输入 | 输出/失败 | 主要消费者 |
|---|---|---|---|
| 接收 | 版本化 WriterGlyphSchema 文件、生成 artifact manifest | 隔离区批次；缺失版本/来源时拒收或待审 | 数据维护者 |
| 检查 | 批次、质量规则、授权状态 | 结构、重复、覆盖、分布及许可诊断 | 评审者 |
| 规划划分 | 样本、作者/模型/提示词分组策略、seed | 可复现划分清单及泄漏检查 | Generation、评估环境 |
| 发布 | 批次、批准记录、版本策略 | 数据集包、hash manifest、质量报告 | 训练与评估项目 |

示意操作：`audit(batch, rules) -> AuditReport`、`partition(batch, groupingPolicy, seed) -> SplitManifest`、`publish(approvedBatch) -> DatasetArtifact`。Pipeline 可以对样本排序或构造派生标签视图，但禁止覆盖输入轨迹和生成来源。

## 源码依赖与流程

允许源码依赖：`[WriterGlyphSchema]`。不得依赖 WriterGlyphCollector UI、HandwritingGeneration 代码或权重、OpenMathInkSchema、eMathica、SharedTraining。流程为生成工具导出 artifact→Collector/导入适配器形成 schema 样本→Pipeline 审核与切分→版本化发布→模型项目按 artifact URI/hash 消费。模型制品可作为数据 provenance，不形成源码依赖。

## 版本、授权、平台与制品

Schema、Pipeline 工具、质量规则、数据集版本、划分策略和生成模型版本单独标识。划分必须记录分组键来源与seed；相同作者、同一生成批次或近重复轨迹泄漏风险要被显式评估。许可证、作者/风格授权范围、撤回状态和可否用于训练/再分发必须与批次绑定。状态不清楚时阻止训练集发布或标成隔离。Pipeline 可运行在研究者平台，但核心处理需明确环境并对同输入产生可检查结果；生成的图像/轨迹等大型制品在外部制品存储，源码仓库仅保留小型测试样例与校验清单。

## 旧项目证据

旧仓库没有找到 WriterGlyph 名称、实现、schema、数据或训练流水线。OpenMathInk DatasetCore 有验证、统计与 writer-aware split 的代码和测试，是一种工程模式参考；不可把它描述为已完成 WriterGlyph pipeline，也不能默认其 anonymousWriterID、hash 分组或训练/验证/测试比例适合生成模型评估。

## 首期、验收与保留方向

首期接收一批 schema fixture，输出 validation report、分组清单和可校验 manifest。验收要求：无授权记录不发布；原输入 hash 在处理前后保持；同规则/seed可重放；同一作者或来源组不跨集合；报告记录排除原因、工具 revision、规则版本与样本数；Pipeline 不要求安装生成模型训练环境。后续加入人工质量评分汇总、重复检测、增量版本差异与撤回重发布流程。

将其并入生成训练项目会让数据规则受训练栈和模型升级牵制；拆成若干微型验证包则提高版本协调成本。建议以可独立运行的数据处理项目起步，内部边界按数据治理、质量评估、发布流程逐渐明确。

## 未决与模型约束

未决：适用授权模板、匿名/风格分组、近重复判据、评估集冻结策略、seed 和模型制品记录的充分性、人工审核流程、删除/撤回后的旧版处置。下游不得把统计分布当模型性能证明，也不得从图像相似度推定轨迹质量。

## 制品示例、委托任务与边界失败

示例：输入清单引用 300 条 WriterGlyphSchema 记录、2 个生成模型 hash、许可批次和评估规则版本。Pipeline 先隔离来源不完整记录，检查重复与轨迹范围，再以 model/source group 固定划分，输出数据包、分组清单、报告和逐文件 hash。HandwritingGeneration 项目可消费经批准的训练制品；评估项目须读取冻结测试版本。它们按 URI/hash 消费，不导入 Pipeline 源码。接受条件是许可覆盖用途、所有保留项可追溯、划分泄漏检查通过。

首个可委托任务：产出 WriterGlyph 发布 manifest 草案与一个纯合成 fixture 流程，不处理真实贡献者数据。前置未知为分组策略 owner、授权撤回时的历史版本处理和质量批准角色；交付字段说明、流程图、拒绝用例与重放说明。验收为源输入不变、相同规则可复核、manifest 可定位每个模型来源及排除理由，不依赖训练框架。

边界失败例：一是同一来源模型生成的近重复样本跨 train/test，须标记风险或拒绝发布，不能由样本数量掩盖；二是风格授权不足时不能因数据已匿名就发布训练集。Pipeline 不补造 provenance、不生成样本，也不宣称数据分布代表真实书写群体。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[WriterGlyphSchema](../WriterGlyphSchema/Design.md)。

清单中的直接源码消费者：由 App、工具入口或外部制品消费端接入；详见本包接口表。消费者名单不是反向依赖。
