# Notebook — Design

## Purpose
Notebook 是 eMathica 的组合层与文档工作台，而非第二个数学模型。它组织、排序与呈现已有数学工件（Formula、CAS、Plane、Solid 结果），记录解释与创作历史，并编排保存/加载/撤销/导出。

## Product Goal
- 文档工作流：嵌入 Formula、CAS、Plane、Solid 结果；支持解释与创作历史；中性工件引用；保存、加载、撤销与导出编排。
- Notebook 不拥有数学实现：不 import 具体几何包即可保留工件，通过 DocumentArtifactEnvelope 中性 schema 信封实现分离。
- Notebook 组合呈现基础计算器（Plane/Solid/CAS）的工件，不成为任一基础计算器的反向依赖。
- 兼容性：旧包（无 notebook.json）仍可加载，解析为空 notebook；schema 演进向前兼容（v1 blocks → v2 RichTextDocument）。

## Core Concept
- 引用而非复制：
  - Formula Cell 只存 EditorState + ObjectReference；
  - MathObject 留在 document.json，由 Plane 语义降级路径创建；
  - Text Cell 内联引用与 Object Cell 投影均只保留稳定对象 ID（与可选投影 ID），不复制渲染 LaTeX、Expr 或 MathObject。
- Cell provenance 与对象依赖分离：Cell 依赖/出处与 Geometry 对象依赖是两套图，共享 ID 但不共享边语义；Cell 顺序不是数学求值顺序。
- 数学真相唯一：MathObject 是项目拥有的数学真相，Notebook 永不复制 Expr、采样点、网格或 GPU 资源。
- 状态与失效分离：Notebook 依赖图是失效索引，不拥有 MathObjects、渲染资源、采样或重算。

## Architecture Idea
- notebook.json 是 document.json 的可选兄弟文件：旧包缺失时解析为空 notebook；写入原子且从不重写 document.json。
- 会话与失效：NotebookWorkspaceSession 向 ProjectDependencyGraphKit 添加 Cell 与 MathObject 节点；Object Cell 以 visualizes 边指向其 MathObject；对象变更推进图级 revision 并标记反向可达 Cell 陈旧；图仅作失效索引。
- 编辑记录：NotebookWorkspaceTransaction（before/after 快照）；Formula 事务生命周期 pending/committed/failed/cancelled，仅 committed 进入 undo/redo；失败保留诊断而非撤销条目。
- Text Cell 持久化 RichTextDocument（schema v2，兼容 v1 blocks）。
- ObjectProjection 持久化类型化投影种类（planeGraph / planeGeometry / spaceSurface / spaceGeometry 等）；cell 视图只认识 registry 与渲染器无关的 ObjectProjection，缺失适配器返回诊断；标准 registry 含 Plane 与 Space 适配器，Animation/Data 渲染器有意不包含。
- Notebook 命令是 CommandRuntime 之上的适配器，CASCommandBackend 是唯一执行层；命令准备无副作用；NotebookCommandResultArtifact 挂在 DerivationCell 上是历史记录，非响应式重算；源对象 revision 变更仅将其标记陈旧。
- 初始命令集：simplify / expand / factor / differentiate / substitute。适配器通过既有语义表达式路径降低源 MathObject，只持久化类型化 CASOperationResult、CommandKit 诊断、输入/输出 ObjectReference 与 MathCore DerivationStep；输出 MathObject 经既有 Plane 表达式管线创建。
- 结构化代换从已 lowered 的 Expr 收集变量，保留精确 Symbol 身份；无原始字符串/LaTeX 解析器参与。
- Space 投影集成：SpaceObjectProjectionRenderer 从引用 MathObject 建立显示请求并嵌入既有 SpaceCanvasView；不通过 Notebook 传递 mesh、采样数据或 Metal 句柄；Space 运行时保持曲面采样、运行时准入与渲染的唯一所有者。
- 创作工作流：每个 Cell 支持 insert-after、duplicate、Text/Formula 转换、删除与有序移动，均作为独立 Notebook 事务；Text Cell 可追加 FormulaReference/ObjectReference 内联值，视觉芯片按稳定 ID 解析项目对象，富文本不复制公式/Expr/投影载荷。
- 渲染计划边界：NotebookRenderPlanBuilder 从 NotebookDocument 派生非持久化有序呈现计划，只保留源 Cell ID、稳定对象/工件引用与呈现元数据；Markdown/PDF 渲染器只消费该计划。

## Design Constraints
- Notebook 不拥有 Expr 求值、几何降级、采样、渲染算法。
- 缺失引用产生诊断而非合成对象；失败不进入 undo。
- 命令失败绝不调用文档变更闭包、不推进图 revision、不进 undo，仅保留为 failed 事务诊断。
- Canvas/导出不得复制 Cell 载荷、MathObject、Expr、网格、位图或 GPU 资源。
- MathObject 保持既有 schema，不内嵌 revision 计数（会话以稳定对象 ID 比对快照并推进图级 revision）。
