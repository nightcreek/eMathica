# Documentation Archive

> 历史归档索引。归档内容**只读保留**，不作为当前架构/状态的权威来源。
> 当前事实来源：`Documentation/Modules/*/Status.md`、`Documentation/Knowledge/`、`Documentation/AI/`。
> 2026-08-24 文档收敛后并入旧 `eMathica/Documentation/`、`eMathica/Docs/`、`eMathica/eMathica/Docs/` 的历史内容。

## 子目录

| 目录 | 内容 | 来源 |
|------|------|------|
| `PlotSampling/` | 2D 采样冻结证据：架构/实验框架/指标/策略评估/生产就绪 + 实验归档 | 原 `eMathica/Documentation/plot-sampling/` |
| `CAS/` | CAS 审计、P0.5 契约、多项式/Groebner/因式分解/微分 架构与阶段报告 | 原 `eMathica/Documentation/cas-audit/` |
| `FormulaKeyboard/` | `Audits/`（公式键盘历史审计）、`RFC/`（公式键盘设计 RFC） | 原 `eMathica/Documentation/formula-keyboard-*` |
| `SurfaceSampling/` | Surface V3 架构规格、开发状态、实现审计、设备验证、trace 与一次性 audit；AdaptiveSurface 实验/审计 | 原 `eMathica/Documentation/` 根目录 12 文件 + `Archive/SurfaceSampling/` + `eMathica/Docs/` 2 文件 |
| `Plane/` | 2026-06-16 Plane 当前状态与已知问题快照（内容已沉淀至 `Modules/PlaneCalculator/` 与 `AI/KnownIssues.md`） | 原 `eMathica/eMathica/Docs/Plane/` |
| `AIEngineering/` | 文档权威性清理审计（2026-07 前序 A/B/C 分类审计） | 原 `eMathica/Documentation/AI Engineering/` |
| `GeometryKernel/` | 几何内核早期审计材料 | 既有 |
| `SurfaceRuntimeV3/` | Surface Runtime V3 各 Phase 报告（8A/8B 系列） | 既有 |
| `General/` | Export / Home / 其他专题审计 | 既有 |
| `RootReports/` | 早期根报告（EditableMath 等） | 既有 |
| `ArchitectureAudit/`、`AuditTemp/` | 架构审计与临时审计 | 既有 |

## 注意事项

- 归档文档内部可能仍含旧路径自引用（如 `eMathica/Documentation/cas-audit/...`），属已知外观问题，不批量改写。
- `Documentation/GeometryKernel/README.md`、`AgentTasks.md` 等仍引用旧 `eMathica/Documentation/plot-sampling/` 路径；因 GeometryKernel 目录按约定不改动，链接暂为失效，需后续单独处理（见 `AuditReport-DocumentationConsolidation.md`）。
