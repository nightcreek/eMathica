# WriterGlyphCollector — Design

状态：DRAFT，候选人工采集与审核工具；旧项目无此产品实证。

## 目标与所有权

WriterGlyphCollector 为 WriterGlyph 数据集收集、浏览、标注和审核生成或人工书写的笔迹记录。它可以面向内部研究者、受邀贡献者或内容作者，但具体产品对象和权限模式尚未确定。工具拥有采集会话与用户交互，使用 WriterGlyphSchema 表达已确认记录；它不拥有 schema 版本、不决定公开许可、不训练模型，也不管理产品用户的 eMathica Workspace。

## 输入、操作与输出

| 操作 | 输入 | 输出/失败 | 主要消费者 |
|---|---|---|---|
| 建立采集任务 | 提示、目标内容、经批准的条件/授权文本 | 带版本任务定义；策略缺失则不能开始 | 研究者/贡献者 |
| 录入/导入笔迹 | 设备事件或已生成 artifact | 本地草稿及来源信息；不可映射字段保留诊断 | 标注者 |
| 审阅 | 草稿、标签、条件与质量规则提示 | 接受、修改、拒绝或待复核状态 | 数据维护者 |
| 导出 | 已审核记录、Schema 版本 | 交接文件和清单；不含未经授权内容 | WriterGlyphPipeline |

示意操作：`begin(task) -> Session`、`review(sample, decision) -> ReviewRecord`、`export(approvedIDs) -> HandoffArtifact`。显示的轨迹、缩略图和统计只是审阅视图；保存时以结构化轨迹与决策记录为准。

## 源码依赖与流程

允许源码依赖：`[WriterGlyphSchema]`。不得依赖 OpenMathInkSchema、eMathica 产品、HandwritingGeneration 模型包、训练框架或 Pipeline 实现。生成结果若用于审阅，通过带版本的外部 artifact 导入；Collector 将其映射为 schema 记录并附来源，不因来源是模型就自动通过质量审核。提交后通过文件/对象存储交接给 Pipeline，而非让采集 UI 直接执行发布或训练。

## 生命周期、授权与平台边界

任务定义、编辑草稿、审核决策、导出副本分别留痕。撤回授权后冻结相关记录、限制后续使用并通知数据 owner；具体删除/保留由经批准策略决定。若记录涉及真实作者风格，应提供明确用途、范围、署名/匿名选择和退出机制；匿名化不能替代授权。设备输入通过平台 adapter 映射坐标单位与笔画事件，原始设备数据按最小必要原则保存。平台 UI 可使用原生框架，schema 与审核记录不应依赖 UI 类型。

## 旧项目证据与排除

旧 eMathica-main 未发现 WriterGlyph Collector 或相关测试、工程配置、数据集。OpenMathInkCollector 的 PencilKit 画布、局部草稿、Consent UI 和手动导出可作交互参考，但并不证明 WriterGlyph 的授权设计或生成笔迹审核流程存在。不得复制 OpenMathInk 采集的 LaTeX 标注方式来替代生成条件或作者授权。

## 首期与验收

首期做一个研究者可导入生成 artifact 并人工判读的最小工具，先不开放公众采集。验收：导入失败说明具体字段；编辑前后可追踪来源；审核决策有身份角色/时间/规则版本；拒绝与待审样本不会进入普通导出；导出可被 Schema validator 读取；本地媒体缓存删除后仍保留必要结构化记录；平台权限不自动上传数据。之后再决定 PencilKit、桌面绘图、浏览器标注或真实贡献者流程。

把 Collector 合进 Pipeline 会混合人工交互与批处理；把每种设备拆成独立产品则会重复审核规则。建议一个工具边界内设平台 adapter，只有真实平台维护主体不同再独立拆分。

## 未决与后续开发限制

未决：目标用户、数据采集是否需要真人作者、生成样本与人工样本如何区别、授权文案及版本、reviewer 权限、冲突合并、离线加密、数据删除与保留、无障碍和跨平台支持。后续模型不得预设合法同意已取得，不得伪造作者/模型 provenance 或把审阅通过称为数学/模型质量证明。

## 消费示例、委托任务与边界失败

示例：研究者导入带 WriterGlyphSchema 版本、目标条件、生成模型 hash 的候选轨迹；Collector 校验结构并显示来源，审核者选择“待复核”，记录决策规则 revision，随后仅导出已批准 ID 和审核记录交给 Pipeline。Pipeline 接受前仍独立复验 Schema 与授权。原始 artifact 保持只读，绘制预览不替代轨迹，拒绝样本不混入正常发布目录。

首个可委托任务：只设计研究者导入—查看 provenance—给出审核决定—导出 manifest 的离线流程，不实现真实采集 App。前置未知为目标用户、审核角色、授权文本、导入制品格式及本地保留期限；交付状态图、屏幕无关用例、导入/导出 fixture 和失败清单。验收是每项决定可回溯到样本与规则版本，拒绝/待审状态不会被误报为通过，Schema 版本缺失时明确阻断。

边界失败例：一是artifact声称模型 A，但其 hash 与manifest不符，Collector隔离并报告；二是审核者无对应权限或授权状态已撤回时，不能导出供训练的批准批次。工具不能自行认定风格许可、不能代表 Pipeline 发布，也不将旧 OpenMathInk consent 当成 WriterGlyph 授权。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[WriterGlyphSchema](../WriterGlyphSchema/Design.md)。

清单中的直接源码消费者：由 App、工具入口或外部制品消费端接入；详见本包接口表。消费者名单不是反向依赖。
