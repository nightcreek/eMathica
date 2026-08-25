# AI Current Context — eMathica

> 给新进入的 AI Agent（ChatGPT / Codex / DeepSeek 等）的快速上下文。
> 阅读顺序：本文件 → `Knowledge/ProjectIdentity.md` → `Knowledge/ArchitecturePrinciples.md` → `Modules/*/Status.md` → `eMathica-Roadmap.md`。

## 这是什么项目

eMathica 是一个**数学创作平台**（口号「数学创作，不止于计算」），不是计算器。
核心流程：数学表达式 → 语义对象 → 规范几何表示 → 验证采样 → 2D/3D 可视化 → 可选艺术变换 → 数学创作。

生态由 5 个仓库组成：eMathica Core（主应用）、SharedLibraries（约 23 个 Swift Package）、
OpenMathInk Collector（手写数据采集，MVP 完成）、OpenMathInk Dataset（规划中）、eMathica-Hub（生态门户）。

## 当前工程组织

- **App-as-shell / Package-first**：App target 只做导航、状态拼装、concrete service 注入；可复用逻辑进 `SharedLibraries/` 的 Swift package。
- `Packages/shared/`、`Packages/emathica-only/`、`Packages/openmathink-only/` 是未来 taxonomy 目标，不是当前事实。
- 计算器层次：基础计算器 Plane / Solid / Notebook；扩展计算器 Modeling / Music / Data。

## 当前开发阶段（2026-08）

- **主开发模块：Plane**（Phase 2：稳定化与回归覆盖，P0）。
- HomeFeature 已 package 化完成；空间化 Module Carousel 已交付（2026-08-18）。
- GeometryKernel Phase 1A/1B（空间/点/向量/规范表示/求值契约）已实现；1C-1E 规划中。
- SamplingEngine 独立包已建立；Phase 6.5 可靠性审计完成；2D 资产从 MathCore 提取（2A）待做。
- SurfaceRuntime V3 已完成 V1/V2 legacy 清理（2026-08-16），V3-only 生产化进行中。
- ExportKit：PNG/SVG/MOV 导出已实现，PNG/SVG 渲染器解耦迁移中。
- 已知 P1 缺口：WorkspaceKit 测试用 `PlaneGeometryStubs` 导致 11 个测试失败；函数命名双路径；删除源对象依赖策略未冻结。

## 最重要的架构红线（详见 ArchitecturePrinciples.md）

1. 数学定义是权威；mesh/GPU 缓冲是派生缓存。
2. 渲染器/UI 是消费者，不是数学意义来源。
3. 显式状态，拒绝静默：`defined/conditional/unevaluated/undefined/missingDependency/unsupported`。
4. Single Ownership Rule：每个数学能力恰有一个权威所有者。
5. 精确/符号 `Expr` 永不被采样数值替换；小数不猜测为有理数。
6. 域保持：符号预处理不静默扩大源域。
7. 采样：策略 + 证据 + 证书；无全局默认策略。
8. 三图分离：数学依赖 DAG / Notebook provenance / render scene graph。
9. 帧循环不等待 CAS/求值/采样。
10. 接口冻结先行；渲染演示不是数学质量门槛。

## 文档地图（当前 Documentation/ 布局）

```
Documentation/
├── Knowledge/                 # 项目身份、架构原则、术语、ADR、工程原则、测试策略
│   └── DecisionRecords/       # ADR-001..006
├── Modules/                   # 14 个模块 × (Design/Development/Status)
│   ├── Notebook/NotebookWorkspaceMVP.md          # Notebook MVP 设计（原 eMathica/Docs/）
│   ├── PlaneCalculator/EMathicaGeoGebraCapabilityMatrix.md
│   └── OpenMathInk/{DatasetCollectorUI, DatasetCoreArchitecture, DatasetCollectionProtocol}.md
├── AI/                        # CurrentContext / ActiveTasks / KnownIssues / Agent-Skill-Stack-Design
├── eMathica-Roadmap.md        # 由 Status.md 汇总（本目录的事实来源）
├── Generator/                 # 从 Status.md 生成 Roadmap/Dashboard/AIContext 的规范
├── GeometryKernel/            # 几何内核冻结契约——仍权威（勿改）
├── 3DGeometryKernel/          # 3D-first 提案——已被 GeometryKernel 取代，历史证据
├── Design/                    # UI 设计：交互语言/Plane 渲染场景/首页画廊
└── Archive/                   # 历史归档（含迁移并入的旧 eMathica/Documentation 内容）
    ├── PlotSampling/          # 冻结采样证据（原 eMathica/Documentation/plot-sampling）
    ├── CAS/                   # CAS 审计/契约/阶段报告（原 cas-audit）
    ├── FormulaKeyboard/       # Audits/ + RFC/（原 formula-keyboard-*）
    ├── SurfaceSampling/       # Surface V3 审计/验证/trace（原根目录 12 文件）
    ├── Plane/                 # 2026-06 Plane 状态/已知问题快照
    └── AIEngineering/         # 文档权威性清理审计（原 AI Engineering/）
```

## 与旧文档的关系

- `Documentation/GeometryKernel/*` 仍是几何/采样架构的权威来源。
- `Documentation/3DGeometryKernel/*` 已被取代，仅历史证据。
- `eMathica/eMathica/AI/Core/*`（Architecture / ObjectSystem / Roadmap）是主应用侧长期知识库。
- `Documentation/Archive/Plane/*`（2026-06-16 快照）是 Plane 状态与已知问题的历史归档，内容已沉淀到 `Modules/PlaneCalculator/*` 与 `AI/KnownIssues.md`。
