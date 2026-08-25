<!-- GENERATED FILE -->
<!-- DO NOT EDIT MANUALLY -->
<!-- Source: Knowledge/*, Modules/*/Status.md, AI/CurrentContext.md, AI/ActiveTasks.md, AI/KnownIssues.md -->
<!-- Regenerate with: python3 Documentation/Generator/generate_ai_context.py -->

# eMathica — AI Generated Context

> 自动生成的 AI 快速上下文视图（来源见各小节标题）。人工维护的 `AI/CurrentContext.md` 是事实来源之一，不冲突。

## Project Snapshot

> **数学创作，不止于计算。**
> eMathica 是一个数学创作平台，让每个人都能用数学表达、探索和创作。

eMathica 的定位不是计算器，而是一个以**数学表达和创作为中心**的应用：把数学表达式经语义对象、可靠采样与可视化，最终转化为可创作、可分享的数学作品（数学艺术）。

| 计算器 | 职责 |
|--------|------|
| Plane Calculator | 2D 数学世界：函数/关系、显式/参数/极坐标/隐式曲线、点线圆、构造、区域、2D 数学艺术 |
| Solid Calculator | 3D 数学世界：空间几何、3D 曲线、显式/参数/隐式曲面、体与场（分阶段）、稳定 3D 可视化 |
| Notebook Calculator | 文档工作区：排序/分组/呈现、内嵌 Formula/CAS/Plane/Solid 结果、中性工件引用、保存/撤销/导出编排 |

> 完整说明见 `Knowledge/ProjectIdentity.md`。

## Architecture Principles

- 1. 语义层优先
- 2. 对象模型先于消费方
- 3. 统一语义，分离实现
- 4. 渲染器是消费者，不是意义来源
- 5. 精确与近似分离
- 6. 数学定义是权威，网格/GPU 缓冲是派生缓存
- 7. Single Ownership Rule（单一所有权）
- 8. 显式状态，拒绝静默
- 9. 域保持（Domain Preservation）
- 10. 三张图分离
- 11. 数学变换 ≠ 渲染实例
- 12. App-as-shell / Package-first
- 13. 实时视口不等待数学管线
- 14. 交互服务于理解
- 15. 接口冻结先行
- 16. AI 是长期协作者
- 17. 数学诚实（Mathematical Honesty）

> 完整原则与解释见 `Knowledge/ArchitecturePrinciples.md`。

## Key Architecture Decisions

### ADR-001 — MathObject 与 ObjectKind 架构
- Status: Adopted
- Decision: 1. 引入 `ObjectKind` 点分记号身份体系（`domain.subtype`），规划 38 种、12 域；内置类型保留类型化 Swift 构造器。
- Modules: MathEngine, GeometryKernel, Notebook, PlaneCalculator, SpaceCalculator
> 详见：`Knowledge/DecisionRecords/ADR-001-MathObject-ObjectKind.md`

### ADR-002 — Expr 与 UI/渲染分离（数学定义是权威）
- Status: Adopted
- Decision: 1. 精确与符号 `Expr` 是数学值的唯一权威表示；数值求值是显式请求后的派生结果。
- Modules: MathEngine, GeometryKernel, SamplingEngine, SurfaceRuntime, PlaneCalculator, WorkspaceInfrastructure
> 详见：`Knowledge/DecisionRecords/ADR-002-Expr-UI-Separation.md`

### ADR-003 — Notebook Reference Model（组合层，非第二数学模型）
- Status: Adopted
- Decision: 1. **Notebook 是组合层（composition layer），不是第二数学模型。**
- Modules: Notebook, DocumentAndExport, CommandSystem
> 详见：`Knowledge/DecisionRecords/ADR-003-Notebook-Reference-Model.md`

### ADR-004 — Surface Runtime V3（3D 曲面运行时第三代）
- Status: Adopted
- Decision: 1. **V3 是生产曲面运行时**：V3 coordinator 统一 surface sampling、progressive preview（粗→细）、cross-tick 采样复用（settled reuse）、mesh fragment LRU 缓存、revision fence 与 stale 结果抑制。
- Modules: SurfaceRuntime, SpaceCalculator
> 详见：`Knowledge/DecisionRecords/ADR-004-Surface-Runtime-V3.md`

### ADR-005 — Sampling Architecture（策略 + 证据，无全局默认）
- Status: Adopted
- Decision: 1. 采样是独立数学可靠性模块（`EMathicaSamplingEngine`），依赖 GeometryCore 求值接口与 MathCore 的窄 `ExpressionAnalysisProvider` 契约；不调用 `CASOperationDispatcher`/应用命令。
- Modules: SamplingEngine, MathEngine, GeometryKernel, SurfaceRuntime, PlaneCalculator
> 详见：`Knowledge/DecisionRecords/ADR-005-Sampling-Architecture.md`

### ADR-006 — CAS 语义边界（Geometry 构建、MathCore 执行）
- Status: Adopted
- Decision: 1. **几何包直接使用 MathCore `Expr`**：不引入第二 `GeometryExpression` 语言；坐标/方程/变换一律构造 `Expr` 树。
- Modules: MathEngine, GeometryKernel, SamplingEngine, CommandSystem
> 详见：`Knowledge/DecisionRecords/ADR-006-CAS-Semantic-Boundary.md`

## Module Status

| Module | Category | Status | Progress | Priority |
|--------|----------|--------|:--------:|:--------:|
| PlaneCalculator | Calculator | Stabilizing | 70% | High |
| GeometryKernel | Core Computation | Implementing | 45% | High |
| MathEngine | Core Computation | Stabilizing | 75% | High |
| SamplingEngine | Core Computation | Implementing | 40% | High |
| SurfaceRuntime | Rendering | Implementing | 35% | High |
| Notebook | Calculator | Designed | 15% | Medium |
| SpaceCalculator | Calculator | Implementing | 25% | Medium |
| CommandSystem | Infrastructure | Stabilizing | 70% | Medium |
| DocumentAndExport | Infrastructure | Stabilizing | 60% | Medium |
| WorkspaceInfrastructure | Infrastructure | Stabilizing | 65% | Medium |
| MathInput | Input | Stabilizing | 65% | Medium |
| HomeAndTheme | UI | Completed | 90% | Medium |
| OpenMathInk | Ecosystem | Stabilizing | 40% | Low |
| ArtisticModeling | Extension | Implementing | 15% | Low |

## Module Dependencies

**PlaneCalculator** depends:
- MathEngine
- GeometryKernel
- SamplingEngine
- CommandSystem
- WorkspaceInfrastructure

**GeometryKernel** depends:
- MathEngine

**MathEngine**（无依赖）

**SamplingEngine** depends:
- MathEngine
- GeometryKernel

**SurfaceRuntime** depends:
- GeometryKernel
- SamplingEngine
- MathEngine

**Notebook** depends:
- WorkspaceInfrastructure
- MathEngine
- DocumentAndExport
- CommandSystem

**SpaceCalculator** depends:
- MathEngine
- GeometryKernel
- SamplingEngine
- SurfaceRuntime
- WorkspaceInfrastructure

**CommandSystem** depends:
- MathEngine
- GeometryKernel

**DocumentAndExport** depends:
- MathEngine

**WorkspaceInfrastructure** depends:
- MathEngine
- GeometryKernel
- SamplingEngine
- MathInput
- DocumentAndExport
- CommandSystem

**MathInput** depends:
- MathEngine
- CommandSystem

**HomeAndTheme** depends:
- DocumentAndExport
- WorkspaceInfrastructure

**OpenMathInk** depends:
- MathInput
- DocumentAndExport

**ArtisticModeling** depends:
- MathEngine
- GeometryKernel
- SamplingEngine
- SurfaceRuntime

> 依赖来源：各模块 Status.md 的 `dependencies` 字段。图视图见 `Generated/DependencyGraph.md`。

## Current Development Focus

### High Priority（AI/ActiveTasks.md）

1. PlaneCalculator — Plane 稳定化与回归覆盖（Phase 2）
2. WorkspaceInfrastructure — 修复 WorkspaceKit PlaneGeometryStubs 导致的 11 个测试失败
3. DocumentAndExport — PNG/SVG 导出渲染器与 App 侧服务解耦
4. Notebook — Notebook 集成（Phase 5）

### Blocked

- SpaceCalculator：Solid 深化与 SurfaceRuntime 统一采样依赖 SamplingEngine Phase 2 生产门与 GeometryCore 契约
- ArtisticModeling：Artistic Sampling 依赖采样生产门与标准渲染（数学门之后另立）
- PlaneCalculator：legacy sampler 移除依赖 parity 证据与统一采样路径收敛

## Known Issues

| 问题 | 优先级 | 来源 | 状态 |
|------|--------|------|------|
| WorkspaceKit 测试上下文用 `PlaneGeometryStubs`（空解析器）替代真实 `PlaneGeometryResolver`，导致 11 个 `PlaneGeometryDependencyTests` 失败（IMPLEMENTATION_REGRESSION） | P1 | PlaneKnownIssues.md (2026-06-16) | 未确认修复 |
| 函数命名双路径：Path 1（WorkspaceState 计数 +1，95% 使用）与 Path 2（nextFunctionName）不一致，导数占用编号导致 `f1, f_1', f4` 跳号 | P1 | PlaneCurrentStatus.md | 未确认修复 |
| 删除源对象依赖策略未冻结（unlink vs deleteAffected 双策略、三个删除入口行为略异） | P1 | PlaneCurrentStatus.md | 未确认修复 |
| 输入栏创建/编辑模式不可区分、提交错误不可见（lastErrorMessage 无 banner） | P1 | PlaneCurrentStatus.md | 未确认修复 |
| macOS 硬件键盘捕获缺失（UIKit-only） | P1 | PlaneCurrentStatus.md | 未确认修复 |
| 紧凑窗口键盘 216pt 主导、冗余玻璃层 | P2 | PlaneKnownIssues.md | 未确认修复 |
| `isCounterClockwise` 数值不稳定（近共线弧点可能选错 sweep 方向） | P2 | PlaneKnownIssues.md | 未确认修复 |

| 问题 | 优先级 | 来源 | 状态 |
|------|--------|------|------|
| `CurveSampleResult` 是有序样本列表而非分段曲线拓扑，无法自身证明整条曲线 | — | Phase6_5SamplingReliability.md | 已记录为已知限制 |
| `sin(100x)` 8 样本预算 → Warning/conditional；`tan(x)` 奇异性不可静默标记 validated；`sqrt(x²-y²)` 无效区域不虚构 | — | Phase6_5SamplingReliability.md | 审计结论，修复策略未定 |
| 2D 采样资产仍在 MathCore 单 target 内，未提取到 SamplingEngine（Phase 2A 待做） | — | GeometryKernel/Architecture.md | 规划中 |
| 无全局默认采样策略（证据不足），Plane 存在多条采样路径待收敛 | — | plot-sampling 冻结文档 | 规划中 |

| 问题 | 优先级 | 来源 | 状态 |
|------|--------|------|------|
| `EMathicaWorkspaceKit` README 列 4 个依赖，Package.swift 实际声明 9 个（含 GeometryCore、SamplingEngine、CommandKit、FormulaDisplayKit、FormulaKeyboardKit） | — | 包 README vs Package.swift | 文档未同步 |
| `EMathicaMathCore` README 所列子模块（SamplingCore/SemanticCore/SpaceMathCore/Viewport）与磁盘 Sources 目录不完全一致 | — | 包 README vs 磁盘 | 文档未同步 |
| `EMathicaMathInputUI` 是占位 target（仅 Placeholder.swift），无真实 SwiftUI 键盘 surface | — | MathInputKit README | 已知占位 |
| `Documentation/3DGeometryKernel/*` 已被 `Documentation/GeometryKernel/*` 取代，但文件仍在（历史证据） | — | 架构文档 | 保留，勿当权威 |
| 顶层 `Documentation/` 存在旧目录（Architecture/Archive/Design/GeometryKernel/3DGeometryKernel）与新的 Modules/Knowledge/AI 结构并存 | — | 本审计 | 重复记录见 AuditReport，勿删除 |

| 问题 | 说明 |
|------|------|
| `GraphCommandBackend` 直接拥有 `GraphIntentSampler2D` | CommandKit 不应拥有采样实现；规划移入集成包 |
| `CreatedObject` 字符串元数据不能无损编码类型化几何记录 | 规划增加 versioned neutral artifact envelope |
| `MathObject` 混合数学/文档/表现状态；`GeometryDefinition` 混合 2D 锚点与数值 3D 视图值 | 规划迁移为类型化版本化工件 |
| 全局 `DependencyGraph` 是空占位；Plane 用 switch 扫描依赖 | 规划在 GeometryCore 实现真实 typed DAG |
| Space `WorldPoint3D`/`Vector3D` 数值视图类型与符号 GeometryCore 类型存在名称冲突风险 | 规划兼容性改名窗口 |

> 完整问题清单见 `AI/KnownIssues.md`。
