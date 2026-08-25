# CommandSystem — Development

按阶段整理的开发历程。阶段名以证据为准，未来计划单独列出并标记为 Planned。

## 阶段总览

- Phase 命令框架基础（Completed）
- Phase 后端能力矩阵（Completed）
- Phase Geometry/Sampling 后端迁移与中性工件信封（Planned）

# Phase 命令框架基础

```yaml
roadmap:
  id: command-system.command-framework
  name: Command framework foundation
  order: 10
  status: Completed
  current: false
  steps:
    - id: command-system.command-framework.runtime
      name: Command runtime and registry
      order: 10
      status: Completed
      current: false
    - id: command-system.command-framework.context
      name: Command context resolution
      order: 20
      status: Completed
      current: false
```

Status: Completed
Goal: 建立显式、可查询的命令执行框架，使"用户意图 → 命令 → 类型化结果"的路径语义清晰。
Implementation:
- 在 `EMathicaCommandKit` Core 下落地 `CommandID`、`CommandModels`、`CommandRegistry`、`CommandContextResolution`、`CommandRuntimeBridges`。
- `CommandContext` 携带 lowered Expr 与对象引用，语义从结构中来。
Validation:
- `EMathicaCommandKit` 测试覆盖 backend protocol、context resolution、registry、runtime bridge 等。
- GeometryKernel/Architecture.md §9-10 记录命令层与几何内核的边界约定。
Known Issues:
- 命令上下文仅携带 lowered Expr 与对象引用，类型化结果表达仍有限。
Next Step:
- 扩展后端体系与能力矩阵，使可用性可结构化查询。

# Phase 后端能力矩阵

```yaml
roadmap:
  id: command-system.backend-capability-matrix
  name: Backend capability matrix
  order: 20
  status: Completed
  current: false
  next: true
  steps:
    - id: command-system.backend-capability-matrix.backends
      name: Typed command backends
      order: 10
      status: Completed
      current: false
    - id: command-system.backend-capability-matrix.availability
      name: Explicit backend availability states
      order: 20
      status: Completed
      current: false
```

Status: Completed
Goal: 用结构化可用性状态表达后端能力边界。
Implementation:
- `CASCommandBackend`、`GeometryCommandBackend`、`GraphCommandBackend`、`UnavailableCommandBackend` 就位。
- backends 类型擦除；不可用 backend 返回显式状态，避免静默失败。
- 可用性状态枚举：available / invalidSelection / missingCapability / unresolvedReference / invalidArguments / backendUnavailable。
Validation:
- CapabilityMatrix 与 `EMathicaCommandKit/Documentation/`（RuntimeArchitecture、ExecutionFlow、CapabilityMatrix）随实现维护。
Known Issues:
- Workspace 消费路径仅限瞬态表现（WorkspaceEffect）。
- 命令产出的类型化结果尚不能无损表达几何记录。
Next Step:
- 规划 Geometry/Sampling 后端迁移与中性工件信封。

# Phase Geometry/Sampling 后端迁移与中性工件信封

```yaml
roadmap:
  id: command-system.geometry-sampling-artifact-envelope
  name: Geometry/Sampling backend migration and neutral artifact envelope
  order: 30
  status: Planned
  current: false
  next: true
  next_action: 明确采样实现的新归属与中性工件信封的 schema 版本化方案后实施。
  steps:
    - id: command-system.geometry-sampling-artifact-envelope.sampling-ownership
      name: Move sampling implementation ownership
      order: 10
      status: Planned
      current: false
    - id: command-system.geometry-sampling-artifact-envelope.artifact-envelope
      name: Versioned neutral artifact envelope
      order: 20
      status: Planned
      current: false
```

Status: Planned
Goal: 修正设计缺陷并完善类型化结果表达。
Implementation:
- 规划其一：`GraphCommandBackend` 当前直接拥有 `GraphIntentSampler2D`，CommandKit 不应拥有采样实现，需迁移采样所有权。
- 规划其二：`CreatedObject` 元数据当前不能无损编码类型化几何记录，规划引入 versioned neutral artifact envelope。
Validation:
- Unknown（尚未实施）。
Known Issues:
- 两项均为既有结构问题：采样实现所有权错位、几何记录编码有损。
Next Step:
- 明确采样实现的新归属与中性工件信封的 schema 版本化方案后实施。
