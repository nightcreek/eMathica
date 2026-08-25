# eMathica Agent Skill Stack Design

## Purpose

eMathica 的开发不是单一编码任务，而是由多个能力层共同完成的数学创作系统工程。Skill Stack 的目标是让不同类型的 Skill 分工协作，而不是把更多规则堆叠进 `eMathica Development Skill`。

能力层包括：

- Project Domain：eMathica 的数学语义、对象模型、Notebook、计算与可视化身份。
- Architecture：对象身份、生命周期、模块边界、依赖方向与长期演进。
- Engineering：Swift 实现、仓库探索、重构、测试与工程诊断。
- Platform：SwiftUI、iOS、Metal、PencilKit 及平台运行时。
- Validation：构建、测试、运行时、性能和设备证据。

Stack 的首要原则是：数学语义和架构所有权不能被通用工程便利性、渲染结果或局部性能建议取代。

## Skill Layer Architecture

### Layer 0 — Agent Operating Rules

负责通用协作边界、用户授权、只读审计、变更范围、证据诚实性、并发工作保护和冲突处理。它定义 Agent 如何工作，不定义 eMathica 的数学内容。

### Layer 1 — eMathica Domain Skills

由 `eMathica Development Skill` 负责。它是本项目的领域权威，覆盖数学语义、结构化对象、对象身份、生命周期、Notebook 依赖、计算、投影、渲染消费者和验证边界。

### Layer 2 — Architecture and Design Skills

负责概念建模、架构审查、所有权定位、模块边界、替代方案、迁移和长期可扩展性。它们必须以 Layer 1 的数学语义为前提，不能把 UI、字符串、图像或网格变成语义权威。

### Layer 3 — Engineering Skills

负责仓库探索、Swift 工程、测试策略、重构和构建诊断。它们解决实现与验证问题，但不能自行改变领域模型或越过架构边界。

### Layer 4 — Platform Skills

负责 SwiftUI、iOS 交互、Metal、PencilKit 和平台 API。平台 Skill 只能作为数学对象和架构契约的消费者与实现支撑。

### Layer 5 — Validation and Optimization Skills

Validation 负责证据等级和失败边界；Optimization 负责在有基线、有测量和有回归验证时改善性能。二者不拥有数学语义，也不自动授权行为改变。

## Skill Priority Rules

同一任务适用多个 Skill 时，优先级为：

1. eMathica Development Skill
2. Architecture Review Skill
3. Engineering Skills
4. Platform Skills
5. Optimization Skills

项目架构原则高于通用优化建议。具体任务可以组合多个 Skill，但低层 Skill 不能覆盖高层 Skill 的语义、对象身份或所有权约束。Layer 0 的用户授权和明确只读边界是所有层都必须遵守的工作边界。

## Conflict Resolution

冲突按以下顺序解决：用户明确范围与授权 → eMathica 数学语义 → 对象模型与架构边界 → 工程正确性 → 平台惯例 → 性能与局部便利性。若冲突不能在证据和设计层面消解，应记录为未决问题，不用隐式 fallback 掩盖。

典型冲突：

```text
Performance Skill：降低采样质量以减少耗时
eMathica Skill：保持数学语义，并区分预览质量与最终数学对象
最终决策：数学语义优先；优先采用缓存、增量计算、自适应采样或分阶段预览，
          且必须保留质量边界和验证证据。
```

## Task Mapping

| 任务 | 推荐 Skill 组合 | 主要边界 |
| --- | --- | --- |
| 新增数学对象 | eMathica Development + Architecture Review + Testing Strategy | 先定义语义、身份、生命周期和消费者，再实现 |
| 3D 性能 | eMathica Development + Performance Engineering + Metal | 测量先于优化；不能用降低数学语义换取帧率 |
| Notebook 功能 | eMathica Development + SwiftUI + Testing Strategy | Notebook 保留对象引用、依赖和语义状态 |
| 共享模型演进 | eMathica Development + Architecture Review + Repository Exploration | 检查 Lowering、Serialization、Evaluation、Projection、Rendering、Editing、Tests 和外部消费者 |
| UI 或交互问题 | eMathica Development + Platform Skill + Testing Strategy | 先追踪语义和状态路径，再处理可见症状 |
| 重构 | eMathica Development + Architecture Review + Refactoring + Testing Strategy | 只有结构性证据足够时才重构，并说明兼容与迁移 |
| 构建或运行时故障 | eMathica Development + Repository Exploration + Engineering + Validation | 区分环境、生成物、依赖、源码和验证层级 |

## Skill Inventory

本清单以当前 Agent 会话暴露的 Skill 元数据和本机可读 Skill 文件为依据。`<recommended_plugins>` 仅表示可推荐但未安装的插件，不作为已安装 Skill 证据。

### Already Available

- `eMathica Development Skill`：已安装，路径为 `/Users/night_creek/.codex/skills/eMathica-Development-Skill/SKILL.md`；是 Layer 1 的领域权威。
- 本轮新增的 21 个公开 Skill 已安装到 `/Users/night_creek/.codex/skills/`；详细映射见下文 `Installed Skill Mapping`。
- `browser:control-in-app-browser`、`computer-use:computer-use`：可用于浏览器和本机 App 交互；属于工具型平台支撑，不替代架构或验证策略。
- `visualize:visualize`：可用于交互式可视化；不能成为数学语义来源。
- `documents:documents`、`pdf:pdf`、`presentations:Presentations`、`spreadsheets:Spreadsheets`：属于工件处理 Skill，仅在任务涉及相应工件时启用。
- `openai-docs`、`plugin-management`、`skill-creator`、`skill-installer`、`plugin-creator`：属于 Agent/Skill 管理能力，与 eMathica 领域能力不同。
- `hatch-pet`、网站、模板及外部服务相关 Skill：当前存在于环境或推荐目录，但不属于 eMathica 核心开发栈。

### Missing but Recommended

以下能力仍没有通过本轮公开搜索找到足够可靠、通用且适合直接安装的现成 Skill：

- PencilKit / Apple Pencil 深度交互 Skill；目前公开候选要么是浅层 HIG 指南，要么许可证或维护边界不适合作为可安装工程 Skill。
- Numerical Computing、Symbolic Mathematics / CAS 专用 Skill；现有候选多绑定 Python/SymPy，不能直接承担 eMathica 的 Swift 数学对象语义。
- Benchmarking / Performance Regression 专用 Skill；已有 `performance-profiling` 覆盖测量驱动的性能分析，但没有找到质量足够、职责清晰的回归基准 Skill。

Architecture、Testing、Debugging、Performance、Refactoring、SwiftUI、Swift Concurrency、Swift Testing 和 Accessibility 已由本轮安装的窄职责 Skill 部分覆盖。它们仍不替代 `eMathica Development Skill` 的领域职责。

### Installed Skill Mapping

| Skill | Source / pinned commit | License | Installed path | Primary capability | Recommended eMathica task types |
| --- | --- | --- | --- | --- | --- |
| `swiftui-pro` | `twostraws/SwiftUI-Agent-Skill` @ `be297ff80dddec529af1f9b1f1f114aab6c9d11c` | MIT | `/Users/night_creek/.codex/skills/swiftui-pro` | SwiftUI state, identity, layout, accessibility, performance and Instruments workflow | Home SwiftUI interaction; Notebook UI; UI-consumer review |
| `swift-concurrency-pro` | `twostraws/Swift-Concurrency-Agent-Skill` @ `bee3f69ba17142da148d3c5406f148ed62592b69` | MIT | `/Users/night_creek/.codex/skills/swift-concurrency-pro` | Swift concurrency, actors, Sendable, task groups and async/await correctness | Notebook dependencies; Surface Runtime tasks; async computation |
| `swift-testing-pro` | `twostraws/Swift-Testing-Agent-Skill` @ `2d6bba14a3c8bf3694f218b92fffe617c41ae43e` | MIT | `/Users/night_creek/.codex/skills/swift-testing-pro` | Modern Swift Testing APIs and test design | Mathematical model evolution; package and product tests |
| `swift-api-design-guidelines-skill` | `Erikote04/Swift-API-Design-Guidelines-Agent-Skill` @ `36cdc1b5680f5d6c5c52c353a6857d176f4929e8` | MIT | `/Users/night_creek/.codex/skills/swift-api-design-guidelines-skill` | Swift API naming, labels, terminology and documentation | New semantic objects; public package APIs; CAS interfaces |
| `ios-accessibility` | `dadederk/iOS-Accessibility-Agent-Skill` @ `dcc3a36ce1d0099341d545c1af4eb5a8c989bf66` | MIT | `/Users/night_creek/.codex/skills/ios-accessibility` | VoiceOver, Dynamic Type, assistive technologies and manual testing | Home interaction; Notebook handwriting controls; iOS UI audits |
| `architecture-decisions` | `jwilger/agent-skills` @ `e2f5e19add7de48e750b3116ceaaf344f2ac1628` | CC0-1.0 | `/Users/night_creek/.codex/skills/architecture-decisions` | Research-first ADR lifecycle and explicit decision governance | Mathematical model evolution; architecture boundary decisions |
| `debugging-protocol` | `jwilger/agent-skills` @ `e2f5e19add7de48e750b3116ceaaf344f2ac1628` | CC0-1.0 | `/Users/night_creek/.codex/skills/debugging-protocol` | Reproduce, compare, test hypotheses and verify root cause | Notebook handwriting bug; Set / Region rendering; build failure |
| `tdd` | `jwilger/agent-skills` @ `e2f5e19add7de48e750b3116ceaaf344f2ac1628` | CC0-1.0 | `/Users/night_creek/.codex/skills/tdd` | Test-first red-green-refactor workflow | New semantic behavior; regression protection; CAS development |
| `code-review` | `jwilger/agent-skills` @ `e2f5e19add7de48e750b3116ceaaf344f2ac1628` | CC0-1.0 | `/Users/night_creek/.codex/skills/code-review` | Spec, quality and domain-integrity review | Shared model changes; rendering consumer review; PR audit |
| `performance-profiling` | `arjunprabhulal/agent-skills` @ `42dd24080fce6d731d00e2a1134f398c3da4171b` | MIT | `/Users/night_creek/.codex/skills/performance-profiling` | Measurement-first profiling and before/after evidence | Surface Runtime performance; sampling and cache performance |
| `refactoring` | `arjunprabhulal/agent-skills` @ `42dd24080fce6d731d00e2a1134f398c3da4171b` | MIT | `/Users/night_creek/.codex/skills/refactoring` | Behavior-preserving, reversible structural refactoring | Swift package cleanup; architecture migration; UI extraction |
| `unit-testing` | `arjunprabhulal/agent-skills` @ `42dd24080fce6d731d00e2a1134f398c3da4171b` | MIT | `/Users/night_creek/.codex/skills/unit-testing` | Stable-seam and characterization unit testing | CAS; Set / Region semantics; sampling contracts |
| `explore` | `oil-oil/codex-explore-skill` @ `1f798d8fb1953cf7becce1ebb82967f0f0bee67b` | MIT | `/Users/night_creek/.codex/skills/explore` | Read-only broad reconnaissance, slice-based exploration and key-files handoff | Repository navigation; dependency tracing; architecture investigation; large refactors |
| `codebase-discovery` | `DiUS/agent-toolkit` @ `2aaf288fa4ec3ee721ee09bcba8a66d7aa4b8ed0` | MIT | `/Users/night_creek/.codex/skills/codebase-discovery` | Domain, architecture, workflow and ownership discovery for poorly documented codebases | Architecture investigation; onboarding; subsystem ownership and data-flow mapping |
| `geometry-expert` | `vosslab/vosslab-skills` @ `b8313a6111b7344bee78ec29953828eb38e5253e` | MIT | `/Users/night_creek/.codex/skills/geometry-expert` | Computational geometry contracts, topology, degeneracies, tolerances and invariant-based tests | Geometry engine; Region rendering; surface sampling; mesh topology |
| `creating-metal4-shader-pipelines` | `apple/game-porting-toolkit` @ `4f42344c90be22112f46becc3fb9687f423f2f88` | Apache-2.0 | `/Users/night_creek/.codex/skills/creating-metal4-shader-pipelines` | Metal 4 render/compute/mesh pipeline descriptors, compilation, caching and reflection | Surface Runtime pipeline work; 3D rendering; shader pipeline diagnosis |
| `managing-metal4-resources` | `apple/game-porting-toolkit` @ `4f42344c90be22112f46becc3fb9687f423f2f88` | Apache-2.0 | `/Users/night_creek/.codex/skills/managing-metal4-resources` | Metal 4 buffers, textures, heaps, residency, aliasing and deferred destruction | Mesh buffers; resource lifetime; GPU memory faults; Surface Runtime |
| `managing-metal4-synchronization` | `apple/game-porting-toolkit` @ `4f42344c90be22112f46becc3fb9687f423f2f88` | Apache-2.0 | `/Users/night_creek/.codex/skills/managing-metal4-synchronization` | Metal 4 barriers, fences, events and resource-state synchronization | GPU hazards; frame correctness; cross-queue rendering |
| `using-gpucapture` | `apple/game-porting-toolkit` @ `4f42344c90be22112f46becc3fb9687f423f2f88` | Apache-2.0 | `/Users/night_creek/.codex/skills/using-gpucapture` | Capturing Metal GPU traces and frame workloads | GPU profiling; Surface Runtime performance evidence |
| `using-gpudebug` | `apple/game-porting-toolkit` @ `4f42344c90be22112f46becc3fb9687f423f2f88` | Apache-2.0 | `/Users/night_creek/.codex/skills/using-gpudebug` | Inspecting `.gputrace` draw calls, encoders, bindings, textures and shaders | GPU trace diagnosis; missing geometry; buffer and pipeline inspection |
| `debugging-rendering-issues` | `apple/game-porting-toolkit` @ `4f42344c90be22112f46becc3fb9687f423f2f88` | Apache-2.0 | `/Users/night_creek/.codex/skills/debugging-rendering-issues` | Structured Metal rendering diagnosis for blank, corrupted or incorrect output | Set / Region rendering; 3D renderer diagnosis; z-fighting and color errors |

### eMathica Task Mapping

| eMathica task | Recommended loading order |
| --- | --- |
| Notebook handwriting bug | `eMathica Development Skill` + `debugging-protocol` + `swiftui-pro` + `ios-accessibility` + `swift-testing-pro` |
| Set / Region rendering | `eMathica Development Skill` + `debugging-protocol` + `unit-testing` + `code-review` |
| Surface Runtime performance | `eMathica Development Skill` + `performance-profiling` + `swift-concurrency-pro` + `swiftui-pro` when the consumer is SwiftUI |
| Home SwiftUI interaction | `eMathica Development Skill` + `swiftui-pro` + `ios-accessibility` + `swift-testing-pro` |
| Mathematical model evolution | `eMathica Development Skill` + `architecture-decisions` + `code-review` + `swift-api-design-guidelines-skill` + `unit-testing` |
| Build failure | `eMathica Development Skill` + `debugging-protocol` + `code-review` + `swift-concurrency-pro` when concurrency is involved |
| CAS development | `eMathica Development Skill` + `architecture-decisions` + `swift-api-design-guidelines-skill` + `tdd` + `unit-testing` |
| Geometry / Sampling | `eMathica Development Skill` + `geometry-expert` + `architecture-decisions` + `performance-profiling` + `unit-testing` |
| Architecture investigation | `eMathica Development Skill` + `explore` + `codebase-discovery` + `code-review` |
| Surface Runtime / Metal | `eMathica Development Skill` + `creating-metal4-shader-pipelines` + `managing-metal4-resources` + `managing-metal4-synchronization` + `using-gpucapture` / `using-gpudebug` |

### Not Needed

- 与 eMathica 数学、架构、Swift/iOS 工程或验证无关的外部服务、内容生产、交易、旅行、音乐和营销 Skill。
- 已由 `eMathica Development Skill` 明确覆盖的重复性数学架构规则。
- 没有可靠来源、职责模糊、会把渲染或性能置于数学语义之上的低质量 Skill。
- 仅因出现在推荐插件列表中就安装的 Skill。

## Recommended Skill Acquisition

### Priority 1 — 必须

- Software Architecture Review → `architecture-decisions` + `code-review`
- Testing Strategy → `tdd` + `unit-testing` + `swift-testing-pro`
- Swift Engineering → `swift-api-design-guidelines-skill` + `swift-concurrency-pro`
- Repository Exploration → `explore` + `codebase-discovery`

本轮获取状态：前三项已通过公开来源审计并安装；Repository Exploration 已由 `explore` 与 `codebase-discovery` 覆盖。

### Priority 2 — 建议

- Performance Engineering → `performance-profiling`
- SwiftUI Architecture → `swiftui-pro`
- Refactoring → `refactoring`

这些 Skill 作为 Layer 3/4 的窄职责补充，服从 eMathica 语义与架构优先级；SwiftUI 或性能 Skill 不应自动推动 UI 重构或质量降低。

### Priority 3 — 未来

- Metal Graphics → Apple `game-porting-toolkit` 的 Metal 4 管线、资源、同步、GPU capture/debug 和渲染诊断 Skill；仅在当前 SDK/API 适用时启用
- iOS Interaction Design → `ios-accessibility` 可覆盖部分辅助功能验证，完整交互设计仍缺失
- Advanced Mathematical Modeling → No suitable existing Skill found

它们应在对应产品能力进入明确设计或实现阶段时获取，不作为当前默认栈的一部分。

## Install Missing Skills

本次安装决策：成功安装 21 个 Skill。

安装前检查已完成：

1. 检查当前会话可用 Skill 与本机 Skill 文件。
2. 查询官方 OpenAI curated Skill catalog。
3. 比较目标职责、重复关系和潜在优先级冲突。
4. 对每个候选检查了来源、维护者、许可证、最近提交、Skill 结构、引用资源和可执行内容。
5. 仅安装职责清晰、可审计、通用且与 `eMathica Development Skill` 可按优先级共存的候选。

### Acquisition Status

- Installed：21 个，全部固定到本轮审计的公开 Git commit。
- Reused：`eMathica Development Skill` v1.3、现有 Agent Operating Rules，以及当前环境已有的浏览器、计算机使用、可视化和工件处理 Skill。
- Rejected：dpearson2699/swift-ios-skills 暂不安装（PolyForm Perimeter 非竞业限制，且整库规模过大）；haowu77/ios-idb-skill 暂不安装（`setup.sh` 会自动安装 Homebrew、idb_companion 和 Python 包，超出本轮必要范围）；heirloomlogic/AgentSkills 的 Metal/HIG 候选暂不安装（共享聚合库、来源混合，且包含额外可执行脚本，无法达到本轮最小信任边界）。
- Remaining：PencilKit 深度 Skill、Numerical Computing、Symbolic Mathematics / CAS、Benchmark Regression Skill。

后续若找到候选，必须先检查 Skill 目标、来源可信度、内容质量、职责边界、与 eMathica Development Skill 的冲突和安装目录；不得覆盖或修改 `/Users/night_creek/.codex/skills/eMathica-Development-Skill`。

## Validation

### 1. Created Documents

- `Documentation/AI/eMathica-Agent-Skill-Stack-Design.md`

### 2. Installed Skills

- 本次新增安装 21 个，完整清单见 `Installed Skill Mapping`。
- 已确认 `eMathica Development Skill` 存在且可读取；其 SHA-256 为 `c96add58dd656a21c14411f76aafdd1b8f8e6d3e0dfce0ae8d6b2493fec5ee15`；其内容未修改。

### 3. Skill Priority Structure

```text
Layer 0  Agent Operating Rules
    ↓
Layer 1  eMathica Development Skill
    ↓
Layer 2  Architecture and Design
    ↓
Layer 3  Engineering
    ↓
Layer 4  Platform
    ↓
Layer 5  Validation and Optimization
```

优先级：eMathica Development → Architecture Review → Engineering → Platform → Optimization。

### 4. Conflict Analysis

- 数学语义、对象身份和架构所有权高于局部工程便利性。
- 预览速度可以优化，但不能把预览表示当作数学对象，也不能无证据降低最终语义质量。
- 平台 Skill 只能消费或实现上层契约，不能成为语义权威。
- `swiftui-pro` 的性能、状态和 View identity 建议只作用于 UI 消费者；若与数学对象身份或 Notebook 依赖冲突，`eMathica Development Skill` 优先。
- `performance-profiling` 强制测量后优化，与 eMathica 的精确性/近似性分离原则一致；不能单独授权降低采样或显示质量。
- `tdd`、`unit-testing` 和 `swift-testing-pro` 提供工程验证流程，但测试通过仍不能宣称数学语义或设备行为已完成验证。
- `ios-accessibility` 明确要求手工辅助功能验证；它不能把静态 UI 检查升级为真实用户或设备证据。
- 没有可审查来源的近似 Skill 不应因为名称相似而安装。
- `explore` 和 `codebase-discovery` 只提供调查、导航和文档化流程；它们不能定义数学语义，也不能把调查结果自动升级为架构授权。
- `geometry-expert` 的拓扑、容差、退化和不变量建议属于计算几何工程层；eMathica 的对象身份、语义模型和最终采样契约仍由 `eMathica Development Skill` 决定。
- Apple Metal Skill 主要面向 Metal 4 和 GPU 诊断；若当前产品目标不是 Metal 4，必须以实际 SDK/API 和工程证据为准，不能机械套用。Metal 资源、网格或 trace 仍只是 Renderer/Runtime 消费层产物。
- Apple Pencil / PencilKit 尚未安装深度 Skill；Notebook ink 的生命周期、持久化和对象语义继续由 eMathica Skill 与现有工程审计流程约束。

### 5. Final Agent Skill Stack

当前最终栈由 `eMathica Development Skill` 作为领域核心，配合已安装的 Architecture、Engineering、Platform 和 Validation Skill 按任务组合使用。所有新增 Skill 都是消费者、审查器或工程流程助手，不拥有数学语义、对象身份、Notebook 对象语义或 Renderer 所有权。

## Scope and Non-Goals

本设计不修改 eMathica 源码，不修改 `eMathica Development Skill`，不把通用规则复制进该 Skill，也不降低其优先级。它建立的是组合关系、获取门槛和冲突处理方式，而不是新增一套替代性开发规则。
