# Audit Report — eMathica Documentation Intelligence System 初始化

> 日期：2026-08-24
> 类型：只读审计 + 文档整理（未修改任何源码 / Package.swift / 测试；未删除任何旧文档）
> 范围：`eMathica-main/` 整体项目，Documentation 建在 `eMathica-main/Documentation/`

---

## 1. 已读取的资料

### 架构与知识库
- `eMathica/eMathica/AI/README.md`、`AI/Core/Architecture.md`、`AI/Core/ObjectSystem.md`、`AI/Core/Roadmap.md`、`AI/ProductDesign/README.md`
- `Documentation/GeometryKernel/README.md`、`Architecture.md`（统一数学几何与采样架构）、`Roadmap.md`
- `Documentation/GeometryKernel/` 冻结契约：`ContractFreeze.md`、`SchemaFreeze.md`、`AgentBoundary.md`、`ModuleResponsibilities.md`、`AgentTasks.md`
- `Documentation/3DGeometryKernel/Architecture.md`、`Roadmap.md`（被取代的 3D-first 提案）

### 设计文档
- `Documentation/Design/UIInteractionLanguage.md`、`PlaneRenderSceneDesign.md`、`HomeGalleryUIDesign.md`

### 模块现状
- `Documentation/Archive/Plane/PlaneCurrentStatus.md`、`PlaneKnownIssues.md`（原 `eMathica/eMathica/Docs/Plane/`，2026-06-16 快照）
- `Documentation/Modules/Notebook/NotebookWorkspaceMVP.md`（原 `eMathica/Docs/`）
- `Documentation/Archive/PlotSampling/README.md`（原 `eMathica/Documentation/plot-sampling/`，冻结采样证据）
- `SharedLibraries/` 全部 23 个包的目录与关键 README（MathCore / DocumentKit / ExportKit / HomeFeature / MathInputKit / WorkspaceKit / ThemeKit 等）
- `EMathicaSamplingEngine/Documentation/Phase6_5SamplingReliability.md`、`SurfaceMeshStitcherV2Legacy.md`
- `Documentation/Archive/SurfaceRuntimeV3/Phase8A25ALegacyCleanup.md`（V1/V2 legacy 清理）

### 子项目
- `eMathica-Hub/README.md`、`ROADMAP.md`、`STATUS.md`、`languages/zh-CN/README.md`
- `OpenMathInkCollector/README.md`、`STATUS.md`、`ROADMAP.md`
- `OpenMathInkDataset/README.md`

### Git 历史
- 5 个仓库各自的 `git log`（eMathica、SharedLibraries、OpenMathInkCollector、eMathica-Hub、OpenMathInkDataset）
- `SharedLibraries/THIRD_PARTY_NOTICES.md`（SwiftMath / XITS / Euler / Asana 第三方治理）

---

## 2. 创建的文档

### `Documentation/Knowledge/`
| 文件 | 内容 |
|------|------|
| `ProjectIdentity.md` | eMathica 定位、核心流程、产品目标、计算器层次、生态、工程组织 |
| `ArchitecturePrinciples.md` | 17 条长期架构原则 |
| `Terminology.md` | 术语表（数学/几何/采样/渲染/文档/命令/生态） |
| `DecisionRecords/ADR-001..006` | MathObject-ObjectKind / Expr-UI 分离 / Notebook Reference Model / Surface Runtime V3 / Sampling Architecture / CAS 语义边界 |

### `Documentation/Modules/`（14 模块 × 3 文件 = 42 份）
`MathEngine`、`GeometryKernel`、`SamplingEngine`、`SurfaceRuntime`、`PlaneCalculator`、`SpaceCalculator`、`Notebook`、`MathInput`、`CommandSystem`、`DocumentAndExport`、`HomeAndTheme`、`WorkspaceInfrastructure`、`ArtisticModeling`、`OpenMathInk`
（每模块：`Design.md` 设计动机 / `Development.md` 按 Phase 发展 / `Status.md` 含 front matter 的当前事实）

### `Documentation/AI/`
`CurrentContext.md`（新 AI 快速进入）、`ActiveTasks.md`（活跃任务）、`KnownIssues.md`（已知问题）

### 其他
`eMathica-Roadmap.md`（Status.md 汇总，非事实来源）、`Generator/README.md` + `Generator/schema.md`（生成规范，脚本未实现）、本 `AuditReport.md`

---

## 3. 信息缺失 / Unknown 项

| 缺失项 | 影响 |
|--------|------|
| 仓库 split 前的 monorepo 历史不在当前 git（每个仓库根提交为 "Initial repository split"） | Phase 0-7 早期阶段的逐次开发记录无法从 git 还原；仅能从归档文档推断 |
| 近期开发（2026-07 后）大量未提交 git：HomeFeature package、Carousel、ExportKit、GeometryCore/SamplingEngine 实现、SurfaceRuntime V3 等 | git 历史与磁盘现状严重滞后（eMathica 仓库仅 14 个提交，最近为 2026-07-18） |
| 各 Status.md 的 `progress` 为估算值（文档证据推算） | 非精确度量，需后续人工校准 |
| Plane vs GeoGebra 完成度（~50% 等）来自 2026-06 快照 | 可能已过时，需重新验证 |
| WorkspaceKit 11 个测试失败、函数命名等 P1 问题的当前修复状态 | 未知，需在相关任务启动前验证 |
| ArtisticModeling（MathematicalBrushKit / ModelingCore）与 Notebook（NotebookCore）包的具体能力边界 | 仅读取了包结构，未逐文件审计 |
| 采样 Phase 6.5 各 fixture 的当前结果与后续修复计划 | 未知 |

---

## 4. 需要后续补充的模块 / 文档

1. **SamplingEngine**：2A 提取、策略矩阵与生产门进度、Phase 6.5 修复计划。
2. **SurfaceRuntime**：V3 coordinator 内部结构、progressive preview 与 cross-tick 复用细节、Benchmark 结果基线。
3. **Notebook**：UnifiedCanvas 架构实现状态、NotebookCore 包能力清单。
4. **ArtisticModeling**：MathematicalBrushKit / ModelingCore 深度审计。
5. **MathInput**：真实 SwiftUI 键盘 surface 落地后更新 Status；`EMathicaMathInputUI` 占位转正。
6. **SpaceCalculator**：Solid 计算器目标功能清单与 Metal 集成进度。
7. **Design.md 补充**：MathInput、CommandSystem、DocumentAndExport 的 Design 目前较依赖包 README，后续可补充更完整设计史。

---

## 5. 重复 / 建议（未删除任何旧文档）

| 现有内容 | 建议 |
|----------|------|
| `Documentation/GeometryKernel/*` 与新的 `Documentation/Modules/GeometryKernel/*` 并存 | GeometryKernel 冻结契约仍是权威；新模块文档引用它。未来可考虑只保留一份（如把契约移入 Modules/GeometryKernel/），但**当前勿删** |
| `Documentation/3DGeometryKernel/*` 已被取代 | 保留为历史证据（文档自身已声明 Superseded） |
| `eMathica/eMathica/AI/Core/*` 与新的 `Documentation/AI/` 并存 | 建议长期收敛为单一 AI 知识入口；当前互引即可 |
| `eMathica/eMathica/Docs/Plane/*`（2026-06-16 快照） | 内容已沉淀到 Modules/PlaneCalculator/* 与 AI/KnownIssues.md；原件归档至 Documentation/Archive/Plane/（见后续收敛审计报告） |
| `Documentation/Archive/` 大量历史 Phase 报告 | 只读归档，符合现有「长期维护 + 只读归档」策略 |

---

## 6. 审计结论

- 已完成 eMathica 项目第一版 Documentation Intelligence System：新 AI Agent 可通过
  `AI/CurrentContext.md` → `Knowledge/` → `Modules/*/Status.md` → `eMathica-Roadmap.md`
  快速理解：eMathica 是什么、有哪些模块、为什么这样设计、开发到哪、下一步做什么。
- 本任务遵守只读约束：未修改源码 / Package.swift / 测试，未删除旧文档，未重构目录。
- 后续每次状态变更应更新对应 `Modules/*/Status.md`，再由 Generator 重新生成 Roadmap（脚本待实现）。
