# HandwritingRecognition — Design

状态：DRAFT，候选模型研发项目；依赖契约已限定，模型、训练策略和产品路线未定。

## 目标与所有权

HandwritingRecognition 负责从数学手写轨迹提出可供用户确认的识别候选。项目拥有模型训练、评估、输入编码、模型转换和发布来源记录；不拥有笔迹 schema（OpenMathInkSchema）、数据集清洗发布（OpenMathInkPipeline）、公式编辑状态或数学解释。预测结果是模型假设，不能直接成为 eMathica 的数学真值，也不能因语法可解析就推断用户原意。

## 输入、操作与输出

| 操作 | 输入 | 输出/失败 | 主要消费者 |
|---|---|---|---|
| 训练 | 版本化 OpenMathInk 数据制品、训练配置/环境 | 权重、日志、指标和来源 manifest；来源不全则不形成正式发布 | 模型维护者 |
| 评估 | 冻结 split、候选模型、明确指标 | 可复现评估报告与错误分层；不覆盖原标签 | 研究者、发布评审 |
| 推理 | InkSample/明确支持的图像输入、运行选项 | 有序候选、置信信息、覆盖范围与诊断；资源/格式不支持时显式返回 | Collector、eMathica 输入适配器 |
| 发布 | 通过门槛的模型及转换结果 | 模型制品、输入输出契约、校验值和兼容矩阵 | 产品 runtime adapter |

示意调用：`recognize(sample, options) -> RecognitionCandidates | RecognitionDiagnostic`。候选可含原始识别串、备选项、局部跨度、分数类型及模型 revision。若需 FormulaModel 或 MathSemantics 对接，由产品侧 adapter 解释并呈现编辑确认，不把公式模型加为训练项目源码依赖。

## 依赖与跨项目流程

允许源码依赖：`[OpenMathInkSchema]`。不得源码依赖 OpenMathInkPipeline、Collector UI、WriterGlyph、eMathica、FormulaModel、CAS、SharedTraining 或 OCR。训练过程读取 Pipeline 发布的带哈希数据制品；推理产品读取独立发布模型 artifact，通过已记录的输入契约调用；eMathica 再由 FormulaModel/Editing adapter 将候选纳入编辑会话。这是数据与模型制品流，不是产品对 Dataset 工程或训练环境的运行时源码依赖。

## 版本、诊断、平台与授权

必须分别记录训练代码 revision、schema 版本、数据集/split hash、tokenizer/编码版本、配置、随机性/环境、权重 hash、转换工具及运行时平台。接口需区分低置信、不完整输入、拒绝、资源限制、模型不支持与技术失败；分数未校准时不得称为概率。产品推理包不得自动携带训练集或研究日志。数据许可须允许训练该模型，部署许可与数据再分发许可分开核验。平台支持由模型格式、硬件和 runtime 矩阵决定，不默认随 SwiftPM 或 Apple 平台成立。

## 旧项目证据与迁移边界

旧仓库中存在 OpenMathInk 采集原型、DatasetCore schema/validator，以及 Hub 的 `Writing to Character.mlproj` Create ML 项目配置；独立 OpenMathInkDataset 仓库仍称未采集且格式/License 未定。没有据此确认训练代码、正式数据版本、评估协议、模型权重或可部署推理 artifact。Create ML 配置只作研究线索，绝不视为可迁移产品能力或已验证识别精度。

## 首期、验收与保留方向

首期选择一个任务和固定 dataset artifact，建立基线评估与输入编码文档，再决定模型。验收包括数据/代码/配置可追溯、训练/验证/测试无 writer 泄漏、同一 artifact 可复现评估、原始标签保持不可变、错误类型有分层、部署模型与训练模型通过固定样例一致性检查、坏输入显式诊断。任何准确率阈值需由产品用途和评估集预先声明。后续才考虑端侧量化、流式笔迹输入、候选交互和多语言扩展。

把 Recognition 合并入 Pipeline 会让模型实验绑架数据发布；拆成 tokenizer、trainer、evaluator 等多个独立项目则可能早于稳定契约。建议一个模型能力项目内部模块化，待有多个真实模型/团队再抽窄工具。

## 未决与后续模型约束

未决：输入是否同时支持 raster、候选格式和跨度映射、置信校准、在线延迟/内存预算、端侧模型格式、数据授权覆盖、用户纠错反馈是否进入训练。开发者不得输出“已识别数学事实”，不得静默规范化原始笔迹或把用户纠错自动回流训练。

## 制品消费示例、委托任务与边界失败

示例：训练配置锁定 OpenMathInk 数据集 URI/hash、schema revision、冻结 split、前处理版本和代码 revision；训练后发布包含权重 hash、模型格式、输入样例与评估报告的 manifest。推理消费者加载已批准模型，对 InkSample 返回候选字符串、未校准分数类型和诊断。产品 adapter 只在输入契约匹配、资源预算允许时展示候选；进入公式编辑仍需用户或明确用例接受。格式转换、训练集不是 runtime 依赖。

首个可委托任务：做训练/推理边界与 artifact manifest 的契约 spike，不选模型、不运行训练。前置未知为首期任务语料、输入是否只支持笔迹、候选结构和端侧目标；交付输入样例、模型清单、诊断分类、评估方案及最小兼容矩阵。验收要求训练数据可追溯、未校准分数不标概率、产品消费制品无需 Pipeline 或训练环境。

边界失败例：一是测试集与训练集存在作者泄漏时，准确率不得作为发布证据；二是模型输入 schema 或前处理版本不匹配，推理必须返回不兼容诊断，不能尝试猜测转换。低置信候选不成为数学事实，图片 OCR 和公式语义解释也不由此包接管。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[OpenMathInkSchema](../OpenMathInkSchema/Design.md)。

清单中的直接源码消费者：由 App、工具入口或外部制品消费端接入；详见本包接口表。消费者名单不是反向依赖。
