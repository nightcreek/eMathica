---
id: ADR-003
status: Adopted
modules:
  - Notebook
  - DocumentAndExport
  - CommandSystem
---

# ADR-003 — Notebook Reference Model（组合层，非第二数学模型）

**状态**：Adopted（MVP 设计已定，实现中）
**日期**：2026-06（NotebookWorkspaceMVP 设计）
**来源证据**：`Documentation/Modules/Notebook/NotebookWorkspaceMVP.md`、`Documentation/GeometryKernel/Architecture.md` §2.1、§9.3

## Context

eMathica 的 Notebook 需要承载文档工作流：公式、CAS 结果、Plane/Solid 结果、说明与创作历史。
但数学语义、求值、采样、渲染分属 MathCore/GeometryCore/SamplingEngine/Rendering。如果 Notebook 复制结果或内嵌实现，会制造第二套数学事实。

## Problem

- 把 cell 顺序当数学求值顺序会令编辑脆弱；
- 复制公式/采样结果导致陈旧副本与身份漂移；
- Notebook 引入具体几何包以「保存工件」会造成包环。

## Decision

1. **Notebook 是组合层（composition layer），不是第二数学模型。**
   Formula Cell 只存结构化 `EditorState` + 稳定 `ObjectReference`；被引用的 `MathObject` 留在 `document.json`，由既有 Plane 语义降级路径创建/更新。
2. `notebook.json` 是 `.emathica` 包内 `document.json` 的可选兄弟文件。
3. 图是**失效索引**：不拥有 MathObjects、渲染资源、采样或重算。
4. 编辑记录为 `NotebookWorkspaceTransaction`（before/after 快照）；Formula 事务生命周期 `pending / committed / failed / cancelled`，仅 committed 进入 undo/redo。
5. 中性工件信封 `DocumentArtifactEnvelope`（schemaID/version/payload）让 Notebook 无需导入 GeometryCore 也能保留未知几何工件。
6. Notebook 命令执行是 `CommandRuntime` 之上的适配器；`CASCommandBackend` 是唯一执行层。
7. 三张图分离：cell provenance 图 ≠ 数学依赖 DAG ≠ 渲染场景图。

## Consequences

- 正面：Notebook 与数学实现解耦；撤销/持久化/协作统一走 document 事务；身份由引用而非副本维持。
- 代价：Notebook 需要适配层（notebook adapter）把命令工件转成 undoable document transaction。
- 约束：`MathObject` 保持原样、无内嵌 revision 计数器；ProjectPreviewRenderer 等 app-private 服务留在 app 层。
