# eMathica Next Package 设计文档集

> 当前规划已收敛为 [15 Package 基线与首批详细设计](../../02-Packages/README.md)。本目录保留作能力及历史设计参考，以下 24 个产品包拓扑不再是现行清单；历史压缩包保持不变。

版本：v0.4 接口消费与开发交接补充稿。状态：DRAFT / RESERVED，尚未冻结；没有创建运行时代码或执行产品测试。

本次交付覆盖 **24 个 eMathica 候选 Package + 10 个生态能力包/工具项目**，每项均有独立 Design.md。生态项目不全是 SwiftPM 包；OCR/TTS 是预留边界稿。文档覆盖面不等于同时实施范围，也不代表 34 个独立仓库。

Geometry 统一对外，点、线、圆在其内部细分。其他包按权威与消费者边界组织；若后续验证支持合并 manifest，可以共仓/共发布，但应保留模块依赖和职责限制。

## 阅读入口

1. [共同设计约束](00-共同设计约束.md)：本轮对话已明确的行为与尚未冻结的问题。
2. [包地图与依赖方向](01-包地图与依赖方向.md)：每包直接源码依赖与跨项目发布边界。
3. [跨包调用与验收](02-跨包调用与验收.md)：实际如何传入、接收、校验、提交，以及14项协调案例。
4. [开发交接与实施顺序](03-开发交接与实施顺序.md)：后续模型的阅读范围、首期任务与验收边界。
5. [旧能力覆盖与未决项](04-旧能力覆盖与未决项.md)：哪些旧能力进入设计、哪些仍保留研究。
6. [文档检查结果](05-文档检查结果.md)：本轮静态检查范围，不是运行时验证。
7. [首批跨包接口接线草案](06-首批跨包接口接线草案.md)：D01/D03候选接法及必须验证的反例。
8. [逐包开发任务索引](07-逐包开发任务索引.md)：34项首个任务、前置问题与消费者。
9. [补充创作能力承接](08-补充创作能力承接与范围.md)：艺术采样、笔刷、场景与富文本等尚未确定包边界的能力。

## eMathica 包清单

| 包 | 职责 | 状态 |
|---|---|---|
| [MathSemantics](packages/MathSemantics/Design.md) | 数学含义、表达式、符号与精确性状态 | DRAFT |
| [FormulaModel](packages/FormulaModel/Design.md) | 持久公式记法与结构位置 | DRAFT |
| [FormulaEditing](packages/FormulaEditing/Design.md) | 公式编辑会话、光标与编辑历史 | DRAFT |
| [FormulaLayout](packages/FormulaLayout/Design.md) | 只读排版、结构命中与布局查询 | DRAFT |
| [FormulaInterpretation](packages/FormulaInterpretation/Design.md) | 公式到数学语义的显式解释与来源映射 | DRAFT |
| [Geometry](packages/Geometry/Design.md) | 统一 geo.* 几何入口，包内细分点线圆与操作 | DRAFT |
| [SymbolicComputation](packages/SymbolicComputation/Design.md) | 符号变换、CAS 与条件结果 | DRAFT |
| [NumericalComputation](packages/NumericalComputation/Design.md) | 数值求值、误差与计算条件 | DRAFT |
| [Sampling](packages/Sampling/Design.md) | 定义域、预算与派生采样表示 | DRAFT |
| [DocumentModel](packages/DocumentModel/Design.md) | 对象身份、不可变快照与载荷边界 | DRAFT |
| [DocumentRuntime](packages/DocumentRuntime/Design.md) | 编辑会话、提交、历史及一致性协调 | DRAFT |
| [Presentation](packages/Presentation/Design.md) | 展示实例、相机、样式与视图关联 | DRAFT |
| [Projection](packages/Projection/Design.md) | 从数学输入到用途明确的投影表示 | DRAFT |
| [Rendering](packages/Rendering/Design.md) | 平台绘制与图形资源生命周期 | DRAFT |
| [Persistence](packages/Persistence/Design.md) | 文件格式、显式迁移和保存发布 | DRAFT |
| [Export](packages/Export/Design.md) | 格式输出计划、质量要求与注入提供者 | DRAFT |
| [Command](packages/Command/Design.md) | 窄类型化意图分发，不拥有全部业务 | DRAFT |
| [NotebookModel](packages/NotebookModel/Design.md) | 内容、Cell、对象引用与推导来源 | DRAFT |
| [ProductUI](packages/ProductUI/Design.md) | eMathica 专属样式和共用 UI 组件 | DRAFT |
| [MathInputUI](packages/MathInputUI/Design.md) | 平台输入事件、公式编辑与布局适配 | DRAFT |
| [RecognitionRuntime](packages/RecognitionRuntime/Design.md) | 产品侧推理制品消费与候选接纳 | DRAFT |
| [PlaneFeature](packages/PlaneFeature/Design.md) | 首个二维几何画板验收产品 | DRAFT |
| [NotebookFeature](packages/NotebookFeature/Design.md) | Notebook 内容编辑、计算与嵌入用例 | DRAFT |
| [SpaceFeature](packages/SpaceFeature/Design.md) | 三维交互与后续空间产品能力 | DRAFT |

## 生态能力包与工具项目

| 包/项目 | 职责 | 状态 |
|---|---|---|
| [OpenMathInkSchema](ecosystem/OpenMathInkSchema/Design.md) | 识别数据契约与验证 | DRAFT |
| [OpenMathInkPipeline](ecosystem/OpenMathInkPipeline/Design.md) | 识别数据清洗、分割和发布 | DRAFT |
| [OpenMathInkCollector](ecosystem/OpenMathInkCollector/Design.md) | 识别数据采集工具与平台适配 | DRAFT |
| [WriterGlyphSchema](ecosystem/WriterGlyphSchema/Design.md) | 生成/风格数据的独立契约 | DRAFT |
| [WriterGlyphPipeline](ecosystem/WriterGlyphPipeline/Design.md) | 生成数据处理与发布 | DRAFT |
| [WriterGlyphCollector](ecosystem/WriterGlyphCollector/Design.md) | 生成数据采集工具 | DRAFT |
| [HandwritingRecognition](ecosystem/HandwritingRecognition/Design.md) | 识别模型研发、评估和制品发布 | DRAFT |
| [HandwritingGeneration](ecosystem/HandwritingGeneration/Design.md) | 生成模型研发、评估和制品发布 | DRAFT |
| [OCR](ecosystem/OCR/Design.md) | 预留 OCR 能力边界，路线未定 | RESERVED |
| [TTS](ecosystem/TTS/Design.md) | 预留 TTS 能力边界，路线未定 | RESERVED |

## 如何使用

将本目录作为设计输入整体保留。实施单个包时只加载共同约束、包地图、目标 Design.md、它的直接依赖与实际消费者相关章节，不要求把所有文档塞入同一模型上下文。源码直接依赖以 [package-map.json](package-map.json) 为可检查的候选清单，文档中的消费者和制品流不增加反向源码边。

这一轮只完成设计文档及静态一致性检查。各包中的“验收”均为待执行条件；后续实现需要按任务范围取得行为证据。设计语义、候选接口形状、旧实现事实与当前验证状态不得混写。


## v0.4 补充

每份Design.md新增具体消费示例、首个可委托任务及边界失败例。包数量和允许依赖未增加；D01—D08仍按各自证据解决。跨包接线稿提供可试验候选，不声称公开签名已编译或行为已验证。
