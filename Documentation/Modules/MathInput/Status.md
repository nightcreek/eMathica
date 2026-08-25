---
module: MathInput
category: Input
status: Stabilizing
progress: 65
priority: Medium
dependencies:
  - MathEngine
  - CommandSystem
---

## Current Stage:

MathInput 正处于 Stabilizing 阶段。

progress 为估算值 65：输入能力核心、公式显示集成与键盘定义层 v1.0 已具备，但真实 SwiftUI 键盘 surface 尚未落地，能力层到 UI 的完整消费链路尚未闭环，因此未进入 Completed。

稳定化的重点是把 v1.0 定义层与显示层之间的消费契约打磨清楚，为 surface 落地做好准备。

## Completed:

- `EMathicaMathInputCore`：输入能力核心（AST/structure、editor state、input controller、cursor navigation、template definition、serialization、parser、renderer/preview protocol）。
- Formula Display 集成：`EMathicaFormulaDisplayKit` 提供 markup parser、display node model、formula layout engine、render plans 与 hit regions、SwiftUI render adapter、active editor cursor canvas；底层 SwiftMath vendor + XITS/Euler/Asana 字体。
- Formula Keyboard v1.0 架构规范与实现：静态定义模型、语义词汇、四模式结构、builtin keyboards、accessible readiness 边界、prepared layouts 与 runtime host 边界（规范 2026-07-17 合并）。
- `EMathicaMathInputUI` 占位 target 就位，预留 UI 归属。

## Developing:

- Formula Keyboard v1.0 定义的消费路径：定义模型 → prepared layouts → runtime host 的衔接与验证。
- 能力层各组成部分之间的边界收敛（AST/preview/keyboard UI 不再继续塞进核心）。
- builtin keyboards 覆盖与 accessible readiness 边界的落实。

## Blocked:

- 无硬性阻塞。
- UI surface 归属（WorkspaceKit / app feature / 未来 presentation package）尚未最终确定，真实 SwiftUI 键盘因此未启动，属于规划待决而非技术阻塞。

## Next:

- 确定真实 SwiftUI 键盘 surface 的宿主与实现计划（Planned）。
- 在 surface 落地前保持能力层 API 稳定，收口 v1.0 定义模型对外契约。
- 补充能力层到显示层的端到端验证。
- 评估四模式结构与 builtin keyboards 在真实 surface 中的命中度，必要时修订 v1.0 定义模型。
