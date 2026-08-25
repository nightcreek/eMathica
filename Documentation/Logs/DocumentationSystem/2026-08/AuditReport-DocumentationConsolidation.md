# Audit Report — Documentation Consolidation

> 日期：2026-08-24
> 类型：文档结构整理 + 内容迁移审计（未修改任何源码 / Package.swift / 测试 / 项目架构）
> 范围：`eMathica/Documentation/`、`OpenMathInkCollector/**/Documentation/`、`eMathica/Docs/`、`eMathica/eMathica/Docs/` 收敛至唯一根 `eMathica-main/Documentation/`

---

## 1. Removed

| 删除路径 | 说明 |
|----------|------|
| `eMathica/Documentation/` | 全部内容迁移（见 Migrated），目录删除；含空目录 `plot-sampling-audit/`、`plot-sampling-experiments/` 与 `.DS_Store` |
| `eMathica/Docs/` | 2 个文件迁移（NotebookWorkspaceMVP / AdaptiveSurfaceRefinementProductionAudit），目录删除 |
| `eMathica/eMathica/Docs/` | 4 个文件迁移 + README 索引删除（README 为入口索引，内容全部迁出后失效），目录删除 |
| `OpenMathInkCollector/OpenMathInkCollector/Documentation/` | 1 个文件迁移，目录删除 |
| `OpenMathInkCollector/OpenMathInkDatasetCore/Documentation/` | 2 个文件迁移，目录删除 |

`OpenMathInkDataset/`、`eMathica-Hub/` 经检查本就没有 Documentation 目录（无需处理）。

---

## 2. Migrated

| 来源 | 目标 | 原因 |
|------|------|------|
| `eMathica/Documentation/plot-sampling/`（README + 5 维护文档 + Archive，30 文件） | `Documentation/Archive/PlotSampling/` | 冻结采样证据，类型 C 历史归档，不删除 |
| `eMathica/Documentation/cas-audit/`（98 文件） | `Documentation/Archive/CAS/` | CAS 审计/P0.5 契约/阶段报告，类型 C |
| `eMathica/Documentation/formula-keyboard-audit/`（5 文件） | `Documentation/Archive/FormulaKeyboard/Audits/` | 历史审计，类型 C |
| `eMathica/Documentation/formula-keyboard-rfc/`（14 文件） | `Documentation/Archive/FormulaKeyboard/RFC/` | 设计 RFC（v1.0 已实现于包内），类型 C |
| `eMathica/Documentation/` 根目录 12 个 Surface V3 文件 | `Documentation/Archive/SurfaceSampling/` | 一次性 audit/debug/trace/验证，类型 C |
| `eMathica/Documentation/Archive/SurfaceSampling/AdaptiveSurfaceIncrementalAssemblyReport.md` | `Documentation/Archive/SurfaceSampling/` | 历史实验报告，类型 C |
| `eMathica/Docs/AdaptiveSurfaceRefinementProductionAudit.md` | `Documentation/Archive/SurfaceSampling/` | 生产审计（一次性），类型 C |
| `eMathica/Documentation/development/EngineeringDevelopmentPrinciples.md` | `Documentation/Knowledge/EngineeringDevelopmentPrinciples.md` | 仍有效的工程原则（Reality First 等），类型 A |
| `eMathica/Documentation/AI Engineering/eMathica-Agent-Skill-Stack-Design.md` | `Documentation/AI/eMathica-Agent-Skill-Stack-Design.md` | AI 协作/技能栈设计，仍相关，类型 A |
| `eMathica/Documentation/AI Engineering/Documentation-Authority-Cleanup-Audit.md` | `Documentation/Archive/AIEngineering/` | 完成型审计，类型 C |
| `eMathica/Docs/NotebookWorkspaceMVP.md` | `Documentation/Modules/Notebook/NotebookWorkspaceMVP.md` | Notebook 当前设计依据，类型 A，随模块保留 |
| `eMathica/eMathica/Docs/Plane/PlaneCurrentStatus.md`、`PlaneKnownIssues.md` | `Documentation/Archive/Plane/` | 2026-06 快照，内容已沉淀，类型 C |
| `eMathica/eMathica/Docs/Testing/TestingStrategyStatus.md` | `Documentation/Knowledge/TestingStrategy.md` | 当前验证实践（现有效），类型 A |
| `eMathica/eMathica/Docs/EMathicaGeoGebraCapabilityMatrix.md` | `Documentation/Modules/PlaneCalculator/EMathicaGeoGebraCapabilityMatrix.md` | Plane 能力对标参考，类型 A |
| `OpenMathInkCollector/OpenMathInkCollector/Documentation/DatasetCollectorUI.md` | `Documentation/Modules/OpenMathInk/DatasetCollectorUI.md` | Collector UI 架构/数据流，类型 A（§6 要求） |
| `OpenMathInkCollector/OpenMathInkDatasetCore/Documentation/Architecture.md` | `Documentation/Modules/OpenMathInk/DatasetCoreArchitecture.md` | 数据集核心格式/数据流，类型 A |
| `OpenMathInkCollector/OpenMathInkDatasetCore/Documentation/DatasetCollectionProtocol.md` | `Documentation/Modules/OpenMathInk/DatasetCollectionProtocol.md` | 采集协议，类型 A |

**内容补充**：`Modules/PlaneCalculator/Development.md` 新增「2026-06 能力差距审计（历史快照）」Phase，补入 vs GeoGebra 完成度（整体 ~50%：对象 ~55%/构造 ~45%/动态 ~60%/绘图 ~70%/CAS ~30%/输入 ~65%/面板 ~35%/导出 ~25%）与主闭环回归通过项——此前模块文档未覆盖该数据。

**新增索引**：`Documentation/Archive/README.md`（归档子目录索引与注意事项）。

---

## 3. Preserved

| 保留内容 | 位置 | 说明 |
|----------|------|------|
| 各子项目 `README.md` | 各仓库根 | 类型 B，项目简介/使用/构建，不迁移 |
| `OpenMathInkCollector/README.md`、`STATUS.md`、`ROADMAP.md` | OpenMathInkCollector | 类型 B/D 仓库级状态与路线，保留 |
| `OpenMathInkDataset/README.md` | OpenMathInkDataset | 类型 B |
| `eMathica/README.md`、`STATUS.md` | eMathica 仓库根 | 类型 B；引用已更新指向新 Documentation |
| `eMathica/eMathika/AI/`（AI/Core、ProductDesign） | eMathica 应用内 | 类型 A，但属应用内长期知识库；本次未动，见 Remaining Issues |
| `Documentation/GeometryKernel/`、`Documentation/3DGeometryKernel/` | 唯一根内 | 按任务 §8 不处理：冻结契约仍权威 / superseded 历史证据 |
| `SharedLibraries/**/Documentation/`（包内文档） | 各包 | 独立仓库内的包级文档，超出本次范围，见 Remaining Issues |

---

## 4. Remaining Issues

1. **`Documentation/GeometryKernel/README.md`（§3.1）与 `AgentTasks.md` 仍引用旧路径 `eMathica/Documentation/plot-sampling/...`**：按 §8 约定未改动该目录；实际内容已移至 `Documentation/Archive/PlotSampling/`。需未来单独授权更新。
2. **归档文档内部旧路径自引用**：`Archive/CAS/*` 等约百处自引用 `eMathica/Documentation/cas-audit/...`（文档脚注）。属历史归档外观问题，未批量改写。
3. **`eMathica/eMathica/AI/`（Core/Architecture、ObjectSystem、Roadmap、ProductDesign）与唯一根并存**：`AI/README.md` 仍作为主应用侧知识入口。建议未来收敛或明确其与 `Documentation/Knowledge/`、`Documentation/AI/` 的边界。
4. **`SharedLibraries/**/Documentation/` 包内文档**（CommandKit、FormulaKeyboardKit、SamplingEngine、NotebookCore、MathematicalBrushKit、DependencyGraphKit、NotebookBrushCanvasKit 等）：属独立仓库，按本任务验证范围保留；如需统一，应另立仓库级任务。
5. **`Modules/OpenMathInk/` 新迁入 3 份设计文档**：尚未被该模块的 Design/Status 文档链接引用，未来可在更新模块文档时补充交叉链接。
6. **`Archive/PlotSampling/README.md` 原「长期维护」定位**：冻结证据已归档；后续采样结论更新应写入 `Modules/SamplingEngine/` 与 `AI/KnownIssues.md`，不再改归档。

---

## 5. 验证结果

- `find eMathica OpenMathInkCollector -type d \( -name Documentation -o -name Docs \)` → **无结果**。
- 唯一 Documentation Root：`eMathica-main/Documentation/`。
- 迁移计数：PlotSampling 30 / CAS 98 / FormulaKeyboard 17 / SurfaceSampling 14 / Plane 2 / AIEngineering 1，共 **162 个历史文件** 归档保留，未删除任何有价值文档。
- 未修改任何源码、Package.swift、测试或项目架构。

## 6. 结论

子项目内独立 Documentation 已收敛，唯一文档真相源 `eMathica-main/Documentation/` 就绪。
下一阶段（Roadmap Generator + Git Hook Automation）可直接以 `Modules/*/Status.md` 为稳定输入。
