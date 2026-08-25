# Terminology — eMathica

> 术语表：帮助新的 AI Agent 与协作者使用统一词汇。条目 = 术语 / 定义 / 归属（如适用）。
> 事实来源：`eMathica/AI/Core/ObjectSystem.md`、`Documentation/GeometryKernel/*`、各包 README。

## 数学与对象模型

| 术语 | 定义 |
|------|------|
| `Expr` | MathCore 的精确/符号标量表达式，支持整数/有理数/小数文本/实数值/符号/函数/方程/元组/向量/矩阵/赋值/定义。几何坐标与方程一律使用 `Expr`，不引入字符串表达式格式。 |
| `Symbol` | 符号变量，带有 role（如 variable）。CAS 使用符号身份。 |
| CAS | 计算机代数系统：求值、化简、展开、因式分解、求解、微分等代数能力。代数权威属于 MathCore。 |
| `MathObject` | app 层当前混合对象模型：表达式显示、2D 位置/点、slider、几何定义与依赖、状态、样式、可见性。长期目标：迁移为类型化几何工件，不继续膨胀。 |
| `ObjectKind` | 对象种类标识，点分记号 `domain.subtype`（如 `point.2d`、`curve.explicit2d`）。规划 38 种、12 域；当前 `MathObjectType` 仅 9 种，3D 变体经 `GeometryDefinition.kind` 组合表达（存在类型泄漏）。 |
| `GraphIntent` | Plane 2D 绘图意图：显式/隐式/参数/极坐标/点/圆/圆锥/分段。适配后收窄为 Plane-specific，不是普适几何真理。 |
| `MathAnalysis` / `ExpressionAnalysisProvider` | MathCore 拥有的几何无关分析契约：化简、导数、定义域、奇异性、正则性证据；供 SamplingEngine 注入消费。 |
| `ObjectReference` | 稳定对象引用（UUID）。Notebook 只存引用，不复制公式/投影负载。 |

## 几何内核

| 术语 | 定义 |
|------|------|
| `EuclideanSpace` | 维度感知空间，v1 保证 `R²`/`R³`；构造器校验坐标数与维度一致；`R³` 叉积仅经能力服务暴露。 |
| `GeometryPoint` / `GeometryVector` | 坐标为 `Expr` 的符号点/向量。数值求值使用独立快照类型。 |
| Semantic Object | 语义对象回答「用户创建了什么」（如 `Circle(center, radius)`）。 |
| Canonical Representation | 规范表示回答「如何求值/分析/采样」（显式/参数/隐式/仿射/有限复合/构造/场/区域族）。降级非破坏。 |
| `GeometryDomain` | 定义域（`knownValid / restricted / unknown`），限制是保留数据，Core 不推断。 |
| `GeometryArtifact` | 版本化几何工件：id、schemaID/version、semanticKind、payload、definition、provenance、revision。样式/可见性/相机不入数学工件。 |
| `GeometryDefinition` | 定义即数据（literal / semanticConstruction / derived），对象与符号依赖由定义推导，无可编辑的独立依赖列表。 |
| Dependency DAG | 数学依赖图：输入→依赖者反向索引、派生→输入正向索引、环检测、确定性拓扑序、revision/cache key、缺输入状态。 |
| `DocumentArtifactEnvelope` | DocumentKit 的中性工件信封（schemaID/version/payload），让 Notebook 无需导入 GeometryCore 也能保留未知工件。 |
| `missingDependency` | 缺输入状态：删除源对象时保留派生定义，状态变为 missingDependency，由 UI 提供 restore/rebind/detach/cascade 选项。 |

## 采样

| 术语 | 定义 |
|------|------|
| `SamplingRequest` | 采样请求：profile、domain、viewport metric、误差容差、求值/基元预算、最大深度、分析策略、对象 revision、策略版本。 |
| Sampling Profile | preview / interactive / balanced / precise / export / experiment。Profile 选择约束，不是未文档化的通用算法。 |
| `ValidatedCurveSamples` / `ValidatedSurfaceSamples` | 带属性与证据的样本（位置、参数、切线/法线、曲率、branchID、局部误差、有效性）＋ `SamplingCertificate`。 |
| `SamplingCertificate` | 证据：完成状态、误差、未解决区域、间断证据、分析状态/provenance、保留域证据、求值次数、策略版本、确定性哈希、源 revision。 |
| 数学诚实 | 显式误差目标/确定性/预算/诊断/特征证据/未解决报告；不冒充「证明了无遗漏」。 |
| `SamplingQualityGate` | 质量门：未解决区域/无效区域/拓扑问题/超预算 → `failed`，不得返回可展示的 pass。 |

## 渲染与运行时

| 术语 | 定义 |
|------|------|
| `PlaneRenderScene` | 渲染器无关的不可变场景：对象身份、GraphIntent、采样几何、区域拓扑、样式、z-order、视口、诊断。输出目标不直接读 `SampleSet2D`，不解析 GraphIntent，不调用采样器。 |
| `SpaceWireframeRenderer` | Space 现有 CPU 投影 wireframe 渲染器；保留为回归/临时 fallback，不是最终 Metal 表面渲染器。 |
| Surface Runtime V3 | 3D 曲面运行时第三代（V1/V2 legacy 已于 2026-08-16 清理为 V3-only）；含 V3 coordinator、progressive preview、cross-tick 采样复用、mesh fragment LRU。 |
| `Mathematical3DView` / `MathematicalMetalView` | RenderingCore 的 3D 视图与 Metal 渲染宿主。Metal 是主渲染后端；SceneKit 不作为新基础；RealityKit 仅可选空间适配器。 |
| 最新完整快照 | 实时视口渲染的不可变场景快照；stale 采样结果不能发布。 |

## 文档、命令与工作区

| 术语 | 定义 |
|------|------|
| `.emathica` package | 项目文件包：`project.json + preview.png + assets/`；`notebook.json` 是可选的 document.json 兄弟。 |
| `NotebookWorkspaceTransaction` | Notebook 编辑的 before/after 快照事务；Formula 事务生命周期 `pending / committed / failed / cancelled`，仅 committed 进入 undo/redo。 |
| `ProjectPreviewAsset` | 首页预览资产，不固定 `preview.png`，规划 `preview@2x.png / preview.animation / preview.3d`。 |
| `CommandContext` | 携带 lowered `Expr` 与对象引用的命令上下文；命令不解析 UI 文本。 |
| `WorkspaceEffect` | 仅限瞬态表现行为（焦点、选择、相机、通知）；对象创建/替换必须是 document command。 |
| `WorkspaceModuleProviding` | 工作区模块提供方；WorkspaceKit 是计算器工作区基础设施（视图/状态/布局/工具/对象面板/命令/键盘）。 |
| `CalculatorModuleType` | 计算器模块类型注册（Plane/Space/Notebook/Notes/Modeling/Music/Data）。 |

## 生态与数据

| 术语 | 定义 |
|------|------|
| OpenMathInk | 手写数学数据管道：Collector 采集+LaTeX 标注，Dataset 开源数据集（规划中）。Collector 不依赖 eMathica-only 创作能力（Canvas/CAS/Graphing/Sampling）。 |
| eMathica-Hub | 生态门户仓库：哲学文档、仓库索引、愿景。 |
| SharedLibraries | 当前真实物理 Swift Package root（约 23 个包）；未来 taxonomy（shared / emathica-only / openmathink-only）是目标不是现状。 |

## 状态与文档约定

| 术语 | 定义 |
|------|------|
| Module Status | Planned / Designed / Implementing / Testing / Stabilizing / Completed / Deprecated（Development.md 与 Status.md 使用）。 |
| ADR | Architecture Decision Record：Context / Problem / Decision / Consequences。 |
| Single Ownership Rule | 每个数学能力恰有一个权威所有者（见 ArchitecturePrinciples #7）。 |
