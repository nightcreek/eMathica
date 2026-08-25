# SamplingEngine — Design

## Purpose
SamplingEngine 是 eMathica 的 Core Computation 模块，对应 `SharedLibraries/EMathicaSamplingEngine` 包。
它是独立于 CAS 与渲染的数学可靠性模块，把几何定义（经 GeometryKernel）转换为可靠、
可检查、可复现的样本，为 2D/3D 渲染与导出提供数学证据。

架构依据：
- GeometryKernel/Architecture.md §6 与 Roadmap.md Phase 2；
- 2D 采样冻结证据：`Documentation/Archive/PlotSampling/README.md`；
- 可靠性审计：包内 Documentation/Phase6_5SamplingReliability.md；
- legacy 说明：SurfaceMeshStitcherV2Legacy.md。

## Product Goal
构建可靠的 2D/3D 数学采样基础设施，并迁移已验证的 2D 资产
（不提升未经验证的启发式算法）：
- 输出包含证据与属性的样本，而非裸点列/裸三角形；
- 数学采样必须通过质量门后，艺术采样才允许交付；
- 每种受支持表示至少有一个生产批准的策略族，但不承诺单一全局默认策略。

## Core Concept
- **策略 + 证据 + 证书**：每次采样由显式策略（带版本）驱动，
  产出样本、分析/求值证据与可复现证书。
- **无全局默认策略结论**：现有采样证据不足以支撑单一全局默认策略；
  策略选择保持显式、由请求方声明。
- **SamplingQualityGate**：未解决（unresolved）、无效（invalid）、拓扑、超预算等情况
  一律判为 failed，不伪造成功。
- **分析证据**：MathCore 分析证据（经 ExpressionAnalysisProvider）可指导策略选择
  （奇异性/域提示等），但不决定采样点数量。

## Architecture Idea
- **数学诚实**：无法确定的输出显式报告（Warning/conditional/failed），绝不静默通过。
  依据 Phase 6.5 可靠性审计证据：
  - sin(100x) 在 8 样本预算下 → Warning/conditional（不静默通过）；
  - tan(x) 奇异性 → 不静默 validated；
  - sqrt(x²-y²) 无效区域 → 不虚构样本。
- **域保持**：采样不跨已知无效区间；符号预处理不得抹掉源定义域的空洞与条件
  （与 MathEngine 域保持原则一致）。
- **独立访问边界**：只经注入的 `ExpressionAnalysisProvider` 访问 MathCore 分析能力，
  不调用 `CASOperationDispatcher`、CAS 命令桥或 Command Runtime。
- **可取消、可预算、可复现**：采样受预算与取消控制，输出确定性可哈希。

## Design Constraints
- 直接依赖 GeometryCore 与 MathCore；分析契约几何无关。
- 已知限制：CurveSampleResult 目前是有序样本列表而非分段曲线拓扑——
  拓扑表达为后续演进项，不冒充已解决。
- 2D SamplingCore 资产仍待从 MathCore 提取（Phase 2A），
  提取采用保留历史的文件移动、不复制算法体。
- SurfaceMeshStitcherV2 已降级为 legacy（默认关闭）。
- 艺术采样只能消费已验证样本；数学采样质量门通过前艺术采样不得交付。
