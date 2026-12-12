# OpenMathInkPipeline — Design

状态：DRAFT，候选数据工程项目/逻辑包；不是 ML 训练包，不代表旧项目已有完整流水线。

## 目标与所有权

OpenMathInkPipeline 拥有识别数据从接收记录到可追溯数据发布制品的批处理流程：导入、验证、人工审核状态汇总、规范化视图、质量统计、数据划分、打包和发布清单。它不拥有样本字段定义（由 OpenMathInkSchema 拥有），不采集笔迹，不训练模型，也不决定数学语义。它产出数据集制品及诊断报告；模型项目消费已发布制品，不反向依赖 Pipeline 源码。

## 输入、操作与输出

| 操作 | 输入 | 输出/失败 | 主要消费者 |
|---|---|---|---|
| 导入 | Schema 版本样本、来源清单 | 导入批次及逐条诊断；未知格式拒绝或隔离 | 数据维护者 |
| 校验/审核 | 批次、prompt corpus、审核标记 | 可定位问题、重复项/覆盖统计；不静默修数 | 数据维护者、发布审核 |
| 划分 | 样本、分组键、显式策略与 seed | 可复现的 train/validation/test 清单；参数非法时报错 | HandwritingRecognition |
| 发布 | 已通过门槛的批次、许可与版本元数据 | 内容清单、哈希、数据制品与报告 | 训练项目、审计者 |

示意操作：`validate(batch, policy) -> ValidationReport`；`split(batch, config, seed) -> SplitManifest`；`publish(approvedBatch, metadata) -> DatasetArtifact + Provenance`。发布必须记录输入版本、工具 revision、策略/seed、排除原因、计数和每个制品校验值。统计不得自动变成验收判断；发布门槛由具名规则版本声明。

## 依赖与跨项目流程

允许源码依赖：`[OpenMathInkSchema]`。不得依赖 Collector UI、eMathica、HandwritingRecognition、HandwritingGeneration 或训练框架。Collector 将符合 schema 的文件夹交付；Pipeline 导入并校验，生成带数据版本与 split 清单的发布制品；Recognition 训练配置只引用该制品版本和校验值。这个发布关系不是 Pipeline→Recognition 的源码依赖，也不要求模型项目安装数据处理环境。

## 生命周期、版本、平台与授权

Pipeline 代码版本、schema 版本、数据集版本、处理规则版本和模型版本各自独立记录。操作应尽量可重放；对非确定性或人工审核步骤记录操作者/时间/决策来源，但避免将可识别身份泄露给训练输入。平台相关采集文件须通过明确 importer 转为 schema 记录；发布不得暗中依赖 PencilKit 或 Apple UI。大型样本、图片和生成制品放对象存储/数据制品库，仓库只保存规则、样例和 manifest。授权清单须与数据批次绑定；许可未知、同意范围不足或来源不明时阻止公开发布，而不是由模型训练方自行解释。

## 旧项目证据与边界

旧 `OpenMathInkDatasetCore` 包已有 validator、prompt coverage、writer-aware split 和 JSON 导出逻辑，测试源码覆盖确定性与作者泄漏；但实现被放在 Collector 仓库，独立 Dataset 仓库仍标注格式未定/License TBD。它证明有可提取算法线索，不证明已发布真实数据流水线。迁移时保留固定 split、来源追踪和显式校验的意图，重审旧 hash 分配、阈值、默认 80/10/10 和匿名作者键是否满足正式评估协议。

## 首期、验收与保留方向

首期建立离线导入—校验—划分—清单输出的最小闭环。验收包括同输入/版本/seed 输出稳定；重复样本、无效坐标、未知 prompt、作者跨集合泄漏可定位；许可缺失阻断发布；manifest 能从制品反查 schema、工具 revision、数据来源及排除项；eMathica 产品可不安装该工具独立构建。后续加入人工复核队列、质量抽样、增量发布和签名。禁止将模型训练或模型评估编排塞入 Pipeline。

将 Pipeline 与 Recognition 合并可简化初期调度，却会让数据发布绑死模型环境和节奏；将每个校验步骤拆成独立包则会造成过早抽象。当前以一个有清晰命令边界的工程项目为建议形态，内部以后按真实变化率拆分。

## 未决与开发约束

未决项：数据授权审核主体、不可逆去标识策略、数据版本语义、split 策略与跨版本重划分、人工排除的记录要求、制品存储后端、发布是否签名。后续模型不得臆造数据、静默删除样本或把清洗结果覆盖原始输入；必须保持原始输入只读并可追溯。

## 制品示例、委托任务与边界失败

示例：输入清单含 1200 个 Schema v1 样本文件、来源批次、许可记录、prompt corpus revision 和只读源目录；Pipeline 解码验证、生成问题报告，按预先固定的 writer 分组策略和 seed 输出 split manifest，再发布包含文件哈希、计数、工具 revision 与排除原因的制品。HandwritingRecognition 仅在数据版本和 hash 与实验配置相符、split 无 writer leakage 且许可标记允许训练时接受；否则只可用于隔离审查，不得训练。重新发布不能覆盖既有版本。

首个可委托任务：设计离线导入/发布清单与小型 fixture，不实现云端存储。前置未知为数据授权 owner、版本命名及人工审核责任；交付输入/输出 manifest、校验报告示例、失败案例和重放步骤。验收为同一输入/策略/seed 得到可比较清单，损坏文件可定位，许可未知阻止公开发布，源样本保持只读且哈希不变。

边界失败例：一是 anonymous writer 被拆进训练与测试时，即使样本数和格式检查通过，也必须拒绝该 split；二是无许可或 provenance 的样本不能通过“质量高”例外发布。Pipeline 不训练模型、不修补原始笔迹，也不让 eMathica 构建依赖完整数据集。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[OpenMathInkSchema](../OpenMathInkSchema/Design.md)。

清单中的直接源码消费者：由 App、工具入口或外部制品消费端接入；详见本包接口表。消费者名单不是反向依赖。
