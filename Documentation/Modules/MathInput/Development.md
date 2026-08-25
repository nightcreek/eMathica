# MathInput — Development

按阶段整理的开发历程。阶段名以证据为准，未来计划单独列出并标记为 Planned。

## 阶段总览

- Phase 0 输入系统基础（Completed）
- Phase Formula Display 集成（Completed）
- Phase Formula Keyboard v1.0 架构规范与实现（Completed）
- Phase 真实 SwiftUI 键盘 surface（Planned）

# Phase 0 输入系统基础

```yaml
roadmap:
  id: math-input.input-foundation
  name: Input system foundation
  order: 10
  status: Completed
  current: false
  steps:
    - id: math-input.input-foundation.core
      name: Math input core capability layer
      order: 10
      status: Completed
      current: false
    - id: math-input.input-foundation.ui-placeholder
      name: MathInputUI placeholder target
      order: 20
      status: Completed
      current: false
```

Status: Completed
Goal: 建立数学输入能力核心，覆盖 AST/structure、editor state、input controller、cursor navigation、template definition、serialization、parser、renderer/preview protocol。
Implementation:
- 在 `EMathicaMathInputCore` 中落地输入能力层的核心混合体。
- `EMathicaMathInputUI` 仅作为占位 target（Placeholder.swift）存在，不承载真实 UI。
Validation:
- `EMathicaMathInputKit` 通过 `swift test`。
- 相关消费者（`EMathicaWorkspaceKit`、`eMathica`、`OpenMathInkCollector`）编译通过。
Known Issues:
- `EMathicaMathInputUI` 为占位实现，不代表真实 SwiftUI 键盘已完成。
Next Step:
- 集成公式显示能力，使输入结构可被显示层消费。

# Phase Formula Display 集成

```yaml
roadmap:
  id: math-input.formula-display
  name: Formula Display integration
  order: 20
  status: Completed
  current: false
  next: true
  steps:
    - id: math-input.formula-display.rendering-infrastructure
      name: Formula display infrastructure
      order: 10
      status: Completed
      current: false
```

Status: Completed
Goal: 提供公式显示基础设施，让输入产生的结构可以按数学排版规则渲染，并支持编辑态光标呈现。
Implementation:
- 由 `EMathicaFormulaDisplayKit` 提供 markup parser、display node model、formula layout engine、render plans 与 hit regions、SwiftUI render adapter、active editor cursor canvas。
- 底层为 SwiftMath vendor 与 XITS/Euler/Asana 字体资源。
Validation:
- 显示层与输入层协议对接可编译、可测试。
- 字体与 vendor 来源记录于第三方声明（THIRD_PARTY_NOTICES.md）。
Known Issues:
- 显示能力依赖第三方渲染实现与字体资源，需持续维护许可与版本。
Next Step:
- 定义键盘动作词汇与静态定义模型，为真实键盘 surface 做准备。

# Phase Formula Keyboard v1.0 架构规范与实现

```yaml
roadmap:
  id: math-input.formula-keyboard-v1
  name: Formula Keyboard v1.0 architecture and implementation
  order: 30
  status: Completed
  current: false
  next: true
  steps:
    - id: math-input.formula-keyboard-v1.definition-model
      name: Static definition model and semantic vocabulary
      order: 10
      status: Completed
      current: false
    - id: math-input.formula-keyboard-v1.mode-structure
      name: Four-mode keyboard structure and runtime boundary
      order: 20
      status: Completed
      current: false
```

Status: Completed
Goal: 确立键盘定义层 v1.0 架构规范，使键盘以"静态定义模型 + 语义词汇"的方式表达，与具体 UI 布局解耦。
Implementation:
- v1.0 架构规范（2026-07-17 合并）覆盖静态定义模型、语义词汇、四模式结构、builtin keyboards、accessible readiness 边界、prepared layouts 与 runtime host 边界。
- 配套文档见 `EMathicaFormulaKeyboardKit/Documentation/`（FormulaKeyboardDesignSpecification_v1.0、SemanticVocabulary、FormulaKeyboardFourModeStructure 等）。
Validation:
- 规范文档与实现随 `EMathicaFormulaKeyboardKit/Documentation/` 持续维护。
Known Issues:
- 尚无真实 SwiftUI 键盘 surface 消费该定义层，边界仅停留在能力层内部。
Next Step:
- 规划真实 SwiftUI 键盘 surface 的落地位置（WorkspaceKit / app feature / 未来 presentation package）。

# Phase 真实 SwiftUI 键盘 surface

```yaml
roadmap:
  id: math-input.swiftui-keyboard-surface
  name: Real SwiftUI keyboard surface
  order: 40
  status: Planned
  current: false
  next: true
  steps:
    - id: math-input.swiftui-keyboard-surface.host-selection
      name: Keyboard surface host selection
      order: 10
      status: Planned
      current: false
    - id: math-input.swiftui-keyboard-surface.view
      name: Interactive SwiftUI keyboard view
      order: 20
      status: Planned
      current: false
```

Status: Planned
Goal: 把 v1.0 定义模型映射为可交互的真实 SwiftUI 键盘视图，接入工作区输入路径。
Implementation:
- Unknown（尚未实施）。
Validation:
- Unknown。
Known Issues:
- UI 归属仍未最终确定；`EMathicaMathInputUI` 占位 target 不代表最终归属。
Next Step:
- 确定 surface 宿主（WorkspaceKit、app feature 或未来 presentation package）后再实施。
