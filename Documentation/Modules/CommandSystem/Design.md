# CommandSystem — Design

## Purpose

CommandSystem 把"用户意图"转化为可执行的、可查询的、类型化的命令，由工作区与应用分别承担编排与变更职责。

它解决的是：不要让 UI 文本或隐式行为决定命令语义，而是让命令本身显式、可测、可扩展。命令层是连接输入、工作区与数学能力后端（CAS / Geometry / Graph）的中枢。

## Product Goal

命令产出类型化结果，只有应用适配器（app adapter）可以变更文档。

最终形态是：任意能力后端以统一协议注册，工作区/应用通过命令消费数学能力，并能在运行期查询某能力是否可用、为何不可用（结构化可用性状态）。

## Core Concept

- 命令语义显式：命令 ID、参数、上下文、结果都有明确模型，不依赖字符串解析。
- 不解析 UI 文本：命令上下文携带 lowered Expr 与对象引用，语义从结构中来，而非从界面文字中来。
- WorkspaceEffect 仅限瞬态表现：命令处理后的效果若属于瞬态呈现（动画、高亮等），只做表现层处理，不构成文档变更。
- 能力可查询：可用性以结构化状态表达，包括 available / invalidSelection / missingCapability / unresolvedReference / invalidArguments / backendUnavailable。

## Architecture Idea

命令执行分为四层协作：

- Core：`CommandID`、`CommandModels`、`CommandRegistry`、`CommandContextResolution`、`CommandRuntimeBridges`，负责命令的注册、上下文解析与运行桥接。
- Backends：`CASCommandBackend`、`GeometryCommandBackend`、`GraphCommandBackend`、`UnavailableCommandBackend`；backends 以类型擦除方式接入，不可用能力由 `UnavailableCommandBackend` 返回显式状态。
- Runtime bridges：连接命令执行与运行时行为（与 GeometryKernel/Architecture.md §9-10 的边界约定一致）。
- 消费方：Workspace 在命令处理后应用 document operations/effects，应用适配器是唯一变更文档的入口。

## Architecture Idea (continued)

已知的结构性权衡：

- `GraphCommandBackend` 直接拥有 `GraphIntentSampler2D`（采样实现），属于设计缺陷——CommandKit 不应拥有采样实现。
- `CreatedObject` 元数据不能无损编码类型化几何记录，类型化结果表达有限。

两者均规划通过 versioned neutral artifact envelope 与采样所有权迁移解决；本层保持"命令只编排、不持有计算实现"的长期方向。命令能力矩阵记录于 `EMathicaCommandKit/Documentation/`（RuntimeArchitecture、ExecutionFlow、CapabilityMatrix）。

## Design Constraints

- 命令语义必须显式可测，可用性必须可结构化查询，不得依赖 UI 文本解析。
- WorkspaceEffect 仅用于瞬态表现，不得携带持久文档变更。
- 只有应用适配器可以变更文档；命令层不直接修改文档。
- 不可用路径必须显式返回状态，禁止静默失败。
- 采样/渲染等重型计算实现不应被 CommandKit 长期持有（规划迁移）。
- 本设计不涉及具体 Bug、临时实现细节或单次修改记录。
