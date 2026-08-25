# Architecture Principles — eMathica

> 事实来源：`Documentation/GeometryKernel/Architecture.md`、`ModuleResponsibilities.md`、`ContractFreeze.md`、
> `eMathica/eMathica/AI/Core/Architecture.md`、`eMathica/AI/Core/Architecture.md`、`eMathica Development Skill`。
> 这些是从多年设计讨论中沉淀出的**长期架构原则**，不是某次修改的记录。

## 1. 语义层优先

输入、解析、语义表示、数学对象、计算、可视化、导出、Notebook 投影、UI 的职责必须分离。
追踪问题时从「输入 → 语义降级 → 对象/表达式模型 → 状态/依赖 → 运行时/计算 → 采样/缓存/表示 → 渲染/投影/导出 → 用户交互」逐层定位归属，而不是在症状位置直接修改。

## 2. 对象模型先于消费方

定义数学概念、语义、身份、生命周期与依赖关系，再设计其消费者。
用户与工具面对的是一等语义对象（点、线、圆、曲线、曲面……），不能用笼统的「隐式对象」工具替代。

## 3. 统一语义，分离实现

表达式、函数、集合、序列、几何、图形对象共享可理解的语义，但不强制塞进一个万能类型。
「统一」不等于「一个通用算法服务所有维度」。

## 4. 渲染器是消费者，不是意义来源

曲线、区域、网格、图像、UI 都是数学的**表示**，永远不是数学意义的来源。
Renderer、Canvas、UI、导出格式不得成为数学意义源头。

## 5. 精确与近似分离

数学精确、近似计算、预览质量、显示精度、资源预算必须分开。
- 精确/符号 `Expr` 永不被采样数值替换；
- 小数输入不猜测为精确有理数（`0.333333` ≠ `1/3`）；
- 浮点容差只存在于 Numeric Policy，绝不进入精确符号相等。

## 6. 数学定义是权威，网格/GPU 缓冲是派生缓存

- 定义与身份（revisioned）持久化为权威；网格、GPU 缓冲、拓扑顺序、缓存一律可重建。
- Mesh/缓存 schema 永不成为文档的数学真理来源。
- 一个渲染出的空白不能证明数学上的空。

## 7. Single Ownership Rule（单一所有权）

> Every mathematical capability has exactly one authoritative owner.
> 其他模块可调用其契约、消费其结果、保留其证据，但不得重实现该能力。临时兼容路径必须有明确 removal gate。

能力归属概览：
- `MathCore`：表达式真值、CAS、`ExpressionAnalysisProvider`（几何无关）；
- `GeometryCore`：语义对象、规范表示、依赖关系；
- `SamplingEngine`：离散化、细化、误差控制、验证；
- `Rendering`：仅可视化执行；
- `Notebook`：文档组织；
- `Modeling`：场景组合；
- `ArtisticSampling`：消费已验证数学采样，不是替代采样路径。

## 8. 显式状态，拒绝静默

未定义、未求值、缺依赖、不支持、未知、未解决，都是显式状态与诊断，而不是 `nil`、空网格或崩溃。
> Absence is never silently interpreted as mathematical emptiness.

分析证据分级：`proven / conditional / partial / unchanged / unsupported / invalid`。

## 9. 域保持（Domain Preservation）

符号预处理是**优化**，不是新定义：
- `(x²-1)/(x-1)` 可准备为 `x+1`，但必须保留 `x ≠ 1`；
- `sqrt(x-1)` 保留 `x ≥ 1`；
- 未知域/奇异性分析保持 `partial` / `unsupported`，不当作「无限制」；
- 符号化简绝不静默扩大源域。

## 10. 三张图分离

1. 数学依赖 DAG（哪些定义依赖哪些对象/符号）；
2. Notebook provenance 图（哪个 cell/命令产生了对象）；
3. 渲染场景图（transform/group 层级）。

它们可共享 ID，但一条边存在于一张图不代表存在于另一张。Notebook 顺序 / 场景父子关系永不成为数学真理。

## 11. 数学变换 ≠ 渲染实例

数学变换 `T(S)` 产生新的派生数学对象（持久化于定义）；
渲染实例变换只是同一数据在场景中的另一次出现（由渲染/建模表现层拥有）。
渲染实例永不静默改变几何依赖。

## 12. App-as-shell / Package-first

App target 负责导航、状态拼装、concrete service 注入；可复用逻辑进 Swift package；
emathica-only feature 逻辑可进 `EMathicaHomeFeature` 这类 package；app-private 服务留在 app 层。
保持 package public API 收敛。

## 13. 实时视口不等待数学管线

帧循环只渲染**最新完整的不可变快照**；渲染线程永不等待 CAS、依赖求值、采样、艺术变换、大缓冲上传或 shader 编译。
后台工作使用 revision fence 与 coarse-first 细化；stale 结果不能发布。

## 14. 交互服务于理解

减少认知与操作距离，但不隐藏、不改变数学语义。
统一空间交互语言：单击=查看/预览、双击=进入、长按=管理、拖动=浏览、双指=空间调整；动画保持空间连续，避免突然跳转。

## 15. 接口冻结先行

复杂能力的实现前先冻结契约（Contract Freeze）、schema（Schema Freeze）与代理边界（Agent Boundary）。
渲染演示不是数学质量门槛；每个阶段需要包边界检查、精确/符号往返、数值误差证据、确定性 fixture、显式 unsupported 状态、既有 Plane 回归证据。

## 16. AI 是长期协作者

AI Agent 是 eMathica 的长期工程协作者：先理解产品目标、设计意图、任务边界、归属层与可用证据，再动手；
报告越界风险，不静默扩大授权范围；按「审计 → 分类 → 设计 → 实现 → 验证 → 文档」工作。

## 17. 数学诚实（Mathematical Honesty）

「高精度」意味着：显式误差目标、确定性策略、有界预算、诊断、特征/间断证据、未解决区域报告、可复现策略版本。
它不意味着「证明没有漏掉任何特征」。没有解析正则性/区间界时，有限采样不能保证发现全部振荡。
