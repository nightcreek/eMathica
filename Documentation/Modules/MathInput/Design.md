# MathInput — Design

## Purpose

MathInput 在 eMathica 中定义为"数学输入能力层"，而不是"输入界面层"（UI surface）。

它回答的问题是：用户如何把数学语义送进系统、如何维护编辑中的数学结构，以及如何在编辑与显示之间保持语义一致。UI 呈现不属于本层的职责范围。

本设计依据 `EMathicaMathInputKit` 的边界事实与 `EMathicaFormulaDisplayKit`、`EMathicaFormulaKeyboardKit` 的既有能力划分。

## Product Goal

让用户以结构化的方式输入数学，而不是把数学当作普通文本。输入过程应当产生带结构的 AST，供解析、显示、导出与计算共享，避免"输入是一种格式、内部是另一种格式"的割裂。

产品期望的终点是：真实的 SwiftUI 数学键盘 surface 作为消费者接入能力层，而不是能力层自身去实现 UI。

当前事实基线：

- `EMathicaMathInputCore` 是当前真实可用的核心能力层。
- `EMathicaMathInputUI` 目前只是占位 target，只有 Placeholder.swift，不能被当作已完成的真实 UI 实现。
- 当前没有真实的 SwiftUI 数学键盘 surface 落在这个 package 内。

## Core Concept

- 输入语义模型先于布局：先定义"输入一个结构"（AST、模板、光标移动语义），再考虑"键盘长什么样"。
- 键盘动作词汇与 UI 解耦：键盘产生的是一组动作/词汇（insert template、move cursor 等），与具体视图布局无关，因此同一套词汇可被不同 surface 复用。
- 公式显示是渲染消费者：显示层消费输入产生的结构，不反向定义输入语义。
- LaTeX 是导入导出格式，不是内部表示：内部以结构化的 AST/语义模型为准，LaTeX 只负责与外界的交换。

## Architecture Idea

能力层划分为三个协作部分：

- `EMathicaMathInputCore`：输入能力核心，混合了 AST/structure、editor state、input controller、cursor navigation、template definition、serialization、parser、renderer/preview protocol。
- `EMathicaFormulaDisplayKit`：公式显示基础设施，提供 markup parser、display node model、formula layout engine、render plans 与 hit regions、SwiftUI render adapter、active editor cursor canvas；底层是 SwiftMath vendor 与 XITS/Euler/Asana 字体资源。
- `EMathicaFormulaKeyboardKit`：键盘定义模型，v1.0 架构规范（2026-07-17 合并）确立静态定义模型、语义词汇、四模式结构、builtin keyboards、accessible readiness 边界、prepared layouts 与 runtime host 边界。

`EMathicaMathInputUI` 仅为占位 target（Placeholder.swift），用于预留 UI 归属，不代表真实 SwiftUI 键盘已完成。

## Architecture Idea (continued)

SwiftUI 键盘视图不应落在 MathInput 能力层内：真实 UI surface 应放在 `EMathicaWorkspaceKit`、app feature，或未来独立的 presentation package 中。

能力层与 UI surface 的分离是长期边界，避免把 AST/preview/keyboard UI 继续塞进核心。`EditorCursorNavigator` / `TemplateDefinitionRegistry` 当前属于 keyboard logic，不等于 keyboard UI；`MathRenderer` / `LatexMathRenderer` 当前属于 preview / rendering boundary。

## Design Constraints

- MathInput 可以负责 input session、input actions、character normalization、paste LaTeX/source entry、keyboard action vocabulary、template insertion rules、cursor movement semantics。
- MathInput 不负责 SwiftUI keyboard view、visual key layout、theme/color/glass style、app-specific toolbar、object panel UI、canvas UI。
- 不应把未来所有 AST/preview/keyboard UI 继续塞进 `EMathicaMathInputCore`；能力层保持"语义 + 逻辑"，呈现与外观交给消费者。
- 公式显示依赖第三方字体与 SwiftMath vendor，需遵守第三方许可与字体资源管理约束。
- 能力层的长期边界以 Architecture 文档为准。
- 本设计不涉及具体 Bug、临时实现细节或单次修改记录。
