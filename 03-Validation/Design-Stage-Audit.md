# 逐包设计阶段交付核对

状态：**静态设计交付核对；不是实现、编译、算法或产品验收。** 核对对象是现行 `02-Packages/package-map.json`、26 份 `02-Packages/*/Design.md`、七方向覆盖图及关系契约。旧 15 包表和按轮次保留的“待设计”语句属于历史快照；现行范围以入口索引和机器清单为准。

## 1. 按目标核对

| 目标要求 | 当前证据 | 判断边界 |
|---|---|---|
| 一次只细化一个包 | [逐轮记录](../04-History/Package-Design-Progress.md)记载第 1–65 轮的唯一包；第 65 轮仅整理 Document 当前实施基线 | 这是文档过程记录，不证明代码变更历史 |
| 规划需要的包 | 当前[清单](../02-Packages/package-map.json)列出 26 个唯一候选名；全部对应单独 `Design.md`。[25 项快照](package-map-snapshot.json)保留当时范围 | 26 是覆盖七个已列产品方向的候选范围，不是未来永不增包的保证 |
| 每包对外输入、输出、失败及消费者 | 下表逐包指出设计位置；各包文档均给出命名入口或能力组及接收规则 | 是可供接口实验的语义契约，不是已冻结、可编译签名 |
| 给后续计算器留下接入边界 | FunctionDefinitions、AudioCreation/Playback/Feature、Modeling/ModelingFeature、DataAnalysis/DataFeature 与 Recognition 等均有独立所有者；Notebook、Export、Persistence 保留跨域接收政策 | 编曲、完整 Blender/.ggb 兼容、任意隐式曲面等不因包归属而视为已设计完成 |
| 前后端分离 | [允许依赖图](../01-Architecture/Package-and-Target-Dependencies.md)与机器清单无后端→前端允许边；Formula/FormulaUI、Notebook/NotebookUI、领域后端/Feature 和 Canvas 分离 | 尚无真实 package manifest 或源码 import 审计，不能据此声称构建边界已执行 |
| 避免第二数学权威 | [关系契约](../01-Architecture/Cross-Feature-Object-Relations.md)和 Document 当前基线区分作者定义、引用、派生结果、展示实例、固定内容与保存 | 行为规格均 NOT_RUN，跨包调用仍需可控假消费者与真实场景验证 |

## 2. 逐包公开接口与接收位置

“入口”表示文档中列出的语义操作或能力组；“接收”表示明确的消费者和输出处理边界。链接进入各包当前设计，旧轮次仍可在原文追溯。

| 包及性质 | 公开输入/输出所在节 | 消费、扩展或前后端边界 |
|---|---|---|
| [MathSemantics](../02-Packages/MathSemantics/Design.md) · 后端 | §4 公开入口、§12 新节点入口 | §5 消费者、§6 节点演化；无平台显示 |
| [Formula](../02-Packages/Formula/Design.md) · 后端 | §4 记法/编辑/解释五组操作 | §8 未来消费者；布局交 FormulaUI |
| [Geometry](../02-Packages/Geometry/Design.md) · 后端 | §3 统一 `geo.*` 五组入口 | §9–10 扩展与跨领域消费；点/圆/空间对象留包内 |
| [SymbolicComputation](../02-Packages/SymbolicComputation/Design.md) · 后端 | §3 五组入口 | §8、§15 条件化结果和未来消费者 |
| [NumericalComputation](../02-Packages/NumericalComputation/Design.md) · 后端 | §4 四组入口 | §6、§15 误差/失败与用途接纳 |
| [Sampling](../02-Packages/Sampling/Design.md) · 后端 | §3 四类入口 | §8、§15 能力注入、前端/曲面消费者；无绘制 |
| [Document](../02-Packages/Document/Design.md) · 后端协调 | §0.2 六组窄权限端口 | §0.4 跨包接收、§0.5 首个验证切片 |
| [Canvas](../02-Packages/Canvas/Design.md) · 前端 | §4 五组显示入口 | §2、§16 场景接收；不拥有数学定义 |
| [Persistence](../02-Packages/Persistence/Design.md) · 后端存储 | §3 五组保存/恢复入口 | §9、§18–20 codec、正式发布和 Document 回执 |
| [Export](../02-Packages/Export/Design.md) · 后端交付 | §3 五组输出入口 | §18 提供者/消费者与逐项损失 |
| [Notebook](../02-Packages/Notebook/Design.md) · 后端内容 | §3 五类内容入口 | §7–8 未来嵌入及前端接收；不做排版 |
| [Recognition](../02-Packages/Recognition/Design.md) · 后端 | §4 五组识别入口 | §8、§14–15 Formula/Notebook 确认边界 |
| [PlaneFeature](../02-Packages/PlaneFeature/Design.md) · 前端组合 | §3 五组用例入口 | §8、§9 领域调用和未来计算器交接 |
| [SpaceFeature](../02-Packages/SpaceFeature/Design.md) · 前端组合 | §3 五组空间用例入口 | §8–9 模型消费者与受限曲面交接 |
| [ProductUI](../02-Packages/ProductUI/Design.md) · 前端 | §3 四组控件/意图能力 | §8、§14–15 多产品接收；无数学算法 |
| [FormulaUI](../02-Packages/FormulaUI/Design.md) · 前端 | §3 五组布局/命中/输入入口 | §8、§14 公式消费者和来源依据 |
| [NotebookUI](../02-Packages/NotebookUI/Design.md) · 前端 | §3 五组页面/嵌入入口 | §15 保存/导出/后续领域接收 |
| [FunctionDefinitions](../02-Packages/FunctionDefinitions/Design.md) · 后端 | §4 函数定义五组接口 | §8–9 图形、声音、笔记与未来消费者 |
| [AudioCreation](../02-Packages/AudioCreation/Design.md) · 后端 | §3 构造、分析、计划、渲染入口 | §4 注入提供者、§9 播放/导出/数据接收；无设备 UI |
| [AudioPlayback](../02-Packages/AudioPlayback/Design.md) · 设备后端 | §3 五组设备运行入口 | §9 AudioFeature 接收；不做合成或界面 |
| [AudioFeature](../02-Packages/AudioFeature/Design.md) · 前端组合 | §3 五组试听/比较用例入口 | §20、§24 Notebook/导出/数据交接 |
| [Modeling](../02-Packages/Modeling/Design.md) · 后端 | §4 五组建模入口 | §5、§8–9 包内操作扩展与空间/导出消费者 |
| [ModelingFeature](../02-Packages/ModelingFeature/Design.md) · 前端组合 | §3 五组建模用例入口 | §9、§22 源/模型/双视图交接 |
| [DataAnalysis](../02-Packages/DataAnalysis/Design.md) · 后端 | §4 五组数据/统计/实验入口；2026-10-23 首个真实表格/CSV/描述统计 Package 切片，见[报告](Data-First-Slice-Report.md) | §9、§20 数据结果证据与跨域消费者；全套算法验收未完成，无图表 UI |
| [DataFeature](../02-Packages/DataFeature/Design.md) · 前端组合 | §3 五组表格/图表/任务入口 | §16、§21 跨功能来源与输出；实现仍 NOT_RUN |

## 3. 现阶段不得越级的结论

本核对只证明候选包、设计文件、声明入口、消费者位置和允许依赖在文本层齐备。三个隔离 SwiftPM 原型已经局部证明 typed partition A、typed identity，以及 value-based partition B/fixture 领域引用/跨分区原子提交可编译并满足各自列出的案例；它们不证明真实 target 无反向依赖、算法数学正确、平台设备行为、正式文件发布、六平台互通或产品交互可用。`validation.json` 中各产品行为规格的执行数仍为零；各包文档中的 `NOT_RUN` 仍是产品层真实状态。

后续优先完成 Document 两分区/双视图协调、Persistence 领域 codec 与 Data 的正式同目标发布接线、Geometry 与 Sampling 真实求值及质量、AudioCreation/Playback 试听、Modeling 重建映射，以及 DataFeature 的真实表格/图表/结果接纳。DataAnalysis 首切的局部测试和验证宿主不能升级成完整 Data 或整个 eMathica Next 已验证。
