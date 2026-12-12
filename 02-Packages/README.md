# eMathica Next：逐包设计文档集（原 15 包基线）

状态：**DRAFT，供评审；Package 目录与公共契约仍在演进。** 2026-10-14 已增加 MathSemantics→Sampling→Plane 与 Formula→SymbolicComputation→macOS App 的首阶段源码纵切，见各包设计末尾及[集成报告](../03-Validation/Sampling-and-CAS-Integration-2026-10-14.md)。这不表示 26 个候选包均已有实现。

本版从 15 包工作基线演进，当前清单包含 26 项，均有详细设计草案。以下清单与依赖图是**现行候选范围**；“第几轮”的段落是设计演进记录。完整产品愿景的最终包清单尚未冻结；设计文件齐备不等于公开签名、算法或产品已验证。

## 总体约束

- [架构边界与设计顺序](../01-Architecture/Project-Family-and-Boundaries.md)
- [Package 与 Target 依赖图](../01-Architecture/Package-and-Target-Dependencies.md)
- [能力注入与 Feature 边界](../01-Architecture/Capability-Injection-and-Feature-Boundaries.md)
- [首批评审与后续任务](../01-Architecture/Implementation-Sequence-and-Decision-Gates.md)
- [机器可读依赖上限](package-map.json)
- [产品能力覆盖图：四步规划第 1 步](../01-Architecture/Product-Capability-Coverage.md)
- [Data 产品总体设计](../01-Architecture/Data-Product-Design.md)
- [跨功能对象关系契约：第 2 步](../01-Architecture/Cross-Feature-Object-Relations.md)
- [逐包设计阶段交付核对](../03-Validation/Design-Stage-Audit.md)
- [架构决策状态与验证门槛](../03-Validation/Architecture-Decision-Status.md)；机器状态源为 [`architecture-decisions.json`](../03-Validation/architecture-decisions.json)
- [Document 基础契约原型报告](../03-Validation/Document-Foundation-Prototype-Report.md)
- [从接口稿到实现证据的门禁](../01-Architecture/Implementation-Sequence-and-Decision-Gates.md)

## 逐包细化阶段

Document 的详细设计基线仍以 [Document 详细设计](Document/Design.md)为入口。此前第 64 轮 [Notebook 嵌入交付与完整性复核](Notebook/Design.md)保留在[进度记录](../04-History/Package-Design-Progress.md)。多数包的行为断言仍未执行；Sampling、PlaneFeature、SymbolicComputation 和 macOS App 有范围受限的自动测试，不能代替其它包或整产品验收。后端算法与前端显示仍按所有权分包。

当前清单 26 项，其中 26 份详细草案已形成。这个计数不代表全产品愿景已覆盖：三维 Geometry 基础对象和 Sampling 受限曲面任务都只有设计候选、无真实算法或建模质量验证，隐式曲面与复杂建模操作仍缺；DataAnalysis 已有受限真实表格/描述统计 SwiftPM 切片，但 DataFeature 和完整产品工作流仍未验证；音频预览捕获的接线与行为仍待验证。各架构决策的验证状态以[决策状态表](../03-Validation/Architecture-Decision-Status.md)为准。

设计文档仍不等于冻结签名或全产品运行证明。当前代码与验证覆盖明确的 Sampling、Plane、CAS 和 DataAnalysis 首切范围；Data 的 CLI/保存重开检查是验证宿主，不能外推为 DataFeature UI 或原生作品发布已完成。

## 现行 26 包详细设计

| Package | 对外输出 | 主要接收者与边界 |
|---|---|---|
| [MathSemantics](MathSemantics/Design.md) | 不可变数学值、结构校验与遍历 | 领域与计算包接收语义值，不从本包取得求值或显示 |
| [Formula](Formula/Design.md) | 记法、纯编辑候选、语义解释与来源映射 | 宿主决定作者权威和提交；布局由 FormulaUI 承担 |
| [Geometry](Geometry/Design.md) | 统一 `geo.*` 定义、依赖、求值与退化诊断 | Feature 接收候选和结果；不取得 Canvas 显示权威 |
| [FunctionDefinitions](FunctionDefinitions/Design.md) | 函数签名、范围、Condition 与绑定 | 绘图、音频、计算和数据用例按固定定义接收 |
| [SymbolicComputation](SymbolicComputation/Design.md) | 带条件与证据的符号结果 | 宿主按用途检查完整性，不把结果当作者定义 |
| [NumericalComputation](NumericalComputation/Design.md) | 数值结果、精度、条件与失败状态 | Sampling、几何、音频和数据通过窄端口接收 |
| [Sampling](Sampling/Design.md) | 分段/面片候选、覆盖与目标质量证据 | Plane、Space、Modeling 等选择结果；不返回 Canvas 类型 |
| [Document](Document/Design.md) | 一致读取、原子编辑、目标资格、捕获与历史 | Feature 和宿主按权限接收；领域算法不得取得写入口 |
| [Canvas](Canvas/Design.md) | 只读场景的实际帧、命中线索与显示意图 | 各前端宿主适配后端结果；命中/帧不是数学权威 |
| [Persistence](Persistence/Design.md) | 原生作品计划、发布回执与恢复候选 | Document 的已提交捕获进入保存；回执只确认对应目标与提交 |
| [Export](Export/Design.md) | 外部制品、逐项损失/验证与交付回执 | 各领域提供者经宿主注入；导出不确认 Document 已保存 |
| [Notebook](Notebook/Design.md) | 块内容、关系/资源摘要与纯变更候选 | NotebookUI 和宿主消费；后端不导入领域前端或播放器 |
| [Recognition](Recognition/Design.md) | 带来源与质量的识别候选 | Formula/Notebook 用例须经用户确认后提交 |
| [Modeling](Modeling/Design.md) | 生成模型/直接网格定义、评价、拓扑映射与冲突 | ModelingFeature 接收；不从 Canvas 面片建立作者拓扑 |
| [DataAnalysis](DataAnalysis/Design.md) | 作者表、处理/统计/实验结果及样本证据 | DataFeature 接收并呈现；后端无图表、控件与研发 ML 依赖 |
| [AudioCreation](AudioCreation/Design.md) | 音色定义、C/S 分析与固定离线声音制品 | AudioFeature/Export 接收；设备播放与波形显示在别处 |
| [AudioPlayback](AudioPlayback/Design.md) | 固定 PCM 的设备准备、传输与停止回执 | AudioFeature 按真实设备证据呈现；不理解数学定义 |
| [FormulaUI](FormulaUI/Design.md) | 公式布局、命中与平台书写意图 | Feature/NotebookUI 接收；语义与作者记法归 Formula |
| [MathKeyboard](MathKeyboard/Design.md) | 结构化键盘意图与输入路由 | FormulaUI / Feature 消费意图；键盘不拥有公式、历史或 Plane 状态 |
| [NotebookUI](NotebookUI/Design.md) | 页面交互、嵌入呈现与编辑意图 | 宿主提交 Notebook 内容；虚拟化不缩小保存/导出范围 |
| [ProductUI](ProductUI/Design.md) | 通用控件状态、意图与宿主回执展示 | Feature 接收；无领域定义或算法依赖 |
| [PlaneFeature](PlaneFeature/Design.md) | 平面工具用例、编辑/结果接纳与交接 | 组合 Document、领域与 Canvas，不提供新数学真相 |
| [SpaceFeature](SpaceFeature/Design.md) | 三维工具、约束意图、曲面预览与交接 | 组合领域后端及 Canvas；显示面片不成为模型作者面 |
| [AudioFeature](AudioFeature/Design.md) | 塑形/试听/A-B 比较与预设交接 | 前端消费声音制品和设备回执；不实施 DSP 或设备回调 |
| [ModelingFeature](ModelingFeature/Design.md) | 模型选择、编辑、冲突修复与输出意图 | 前端复核作者拓扑身份；后端不导入本包 |
| [DataFeature](DataFeature/Design.md) | 表格/图表、任务选择与跨功能交接 | 前端展示样本证据；抽稀点不成为统计输入 |

这些是设计契约，不是已冻结的可编译签名。允许源码依赖见[现行依赖图](../01-Architecture/Package-and-Target-Dependencies.md)；每包的输入、输出、失败行为和首个消费者以其 `Design.md` 为准。

文档门禁命令见[项目入口](../README.md)，用于检查清单、依赖 DAG、26 份设计、本地链接和决策状态同步。

## 下一阶段的验证顺序

第 1 步覆盖图、第 2 步关系契约、第 3 步 Document 和现行 26 包详细草案均已形成。三个隔离 Swift 原型分别验证了 typed partition 候选 A、早期身份边界，以及 value-based 候选 B/真实 fixture 载荷引用/跨分区原子提交的局部行为；状态见[决策状态表](../03-Validation/Architecture-Decision-Status.md)，原型证据见[原型报告](../03-Validation/Document-Foundation-Prototype-Report.md)。2026-10-14 源码区已形成 Sampling→Plane/CAS→Formula/App 两条受限真实 Package 纵切；范围和门槛见[集成报告](../03-Validation/Sampling-and-CAS-Integration-2026-10-14.md)。其它纵切仍待实现：MathSemantics→Geometry→Document→Plane、Document→Persistence→Reopen、NumericalComputation→Sampling→持久化结果发布。完整产品工作流与其余设计规格仍未验收。

## 与旧资料的关系

[旧 v0.4 文档集](../04-History/eMathica-Next-v0.4/README.md)保留为能力与历史设计参考；其中 24 个产品包拓扑不再是当前规划。旧 34 篇文档不能直接算作本版 15 包详细设计已完成。OpenMathInk、WriterGlyph、ML 继续属于项目族，训练/数据发布不混入产品运行时包。
