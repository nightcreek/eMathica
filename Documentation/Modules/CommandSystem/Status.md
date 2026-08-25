---
module: CommandSystem
category: Infrastructure
status: Stabilizing
progress: 70
priority: Medium
dependencies:
  - MathEngine
  - GeometryKernel
---

## Current Stage:

CommandSystem 正处于 Stabilizing 阶段。

progress 为估算值 70：命令框架、后端体系与能力矩阵已稳定可用，工作区与应用的消费路径已建立；剩余的重构（采样实现所有权、中性工件信封）尚未实施，故未进入 Completed。

稳定化的重点是把可用性状态枚举与各后端返回语义对齐，保证运行期查询结果可靠。

后端能力矩阵是能力可查询的权威记录，变更可用性语义时需同步维护。

## Completed:

- 命令框架基础：`CommandID`、`CommandModels`、`CommandRegistry`、`CommandContextResolution`、`CommandRuntimeBridges` 就位；`CommandContext` 携带 lowered Expr 与对象引用。
- 后端体系：`CASCommandBackend`、`GeometryCommandBackend`、`GraphCommandBackend`、`UnavailableCommandBackend`；backends 类型擦除；不可用 backend 返回显式状态。
- 后端能力矩阵：`CapabilityMatrix` 与 `EMathicaCommandKit/Documentation/`（RuntimeArchitecture、ExecutionFlow、CapabilityMatrix）记录能力可查询。
- 消费路径：Workspace 在命令处理后应用 document operations/effects；命令产出类型化结果，只有应用适配器变更文档。

## Developing:

- 可用性状态的结构化使用与对齐（available / invalidSelection / missingCapability / unresolvedReference / invalidArguments / backendUnavailable）。
- 各后端返回语义与可用性状态的映射核对（如 backendUnavailable 与 `UnavailableCommandBackend` 的对应）。

## Blocked:

- 无硬性阻塞。
- 两项重构（CommandKit 不应拥有采样实现、类型化几何记录的无损编码）为规划事项，尚未启动。

## Next:

- 实施 Geometry/Sampling 后端迁移：`GraphCommandBackend` 当前直接拥有 `GraphIntentSampler2D`，规划为 CommandKit 不再拥有采样实现（设计缺陷修复）。
- 为 CreatedObject 引入 versioned neutral artifact envelope，使类型化几何记录可无损编码。
- 持续对齐可用性状态枚举与各后端返回语义。
