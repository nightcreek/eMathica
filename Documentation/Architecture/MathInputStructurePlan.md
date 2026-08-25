# Math Input, Structure, Preview, and Keyboard Logic Boundary Plan

> 本文是 MathInput 边界的长期有效架构说明，作为 `PackageTaxonomyAndMathInputStructurePlan.md` 的聚焦补充。
>
> 目标不是描述“理想 UI 长什么样”，而是固定：MathInput 负责什么、不负责什么，以及结构层、预览层、键盘逻辑和 UI surface 的分工。

## 1. Purpose

本项目中的 MathInput 应理解为 **数学输入能力层**，而不是 SwiftUI 输入界面层。

它可以提供：

- 输入动作；
- 输入状态；
- 键盘 action vocabulary；
- LaTeX / source 输入入口；
- 字符归一化；
- 模板插入规则；
- 光标与选择语义。

它不应该长期承载：

- SwiftUI 键盘视图；
- 按键排版；
- 视觉主题；
- app-specific input surface；
- 未来所有结构 / 预览 / 键盘 UI 的实现细节。

本边界在体验优化之前必须先固定，否则后续只会把能力层继续做成 UI / 结构 / 预览的大杂烩。

---

## 2. Current Reality

当前真实 package 是 `[SharedLibraries/EMathicaMathInputKit](../../SharedLibraries/EMathicaMathInputKit)`.

当前 targets 是：

- `EMathicaMathInputCore`
- `EMathicaMathInputUI`

其中 `EMathicaMathInputUI` 目前只是占位 target，不应被误读为真实完成的 UI 层。

| Area | Current home | Current status | Boundary problem |
|---|---|---|---|
| AST / structure | `Sources/EMathicaMathInputCore/AST/MathEditorAST.swift` | 真实可用；定义 `MathNode`、`TemplateNode`、`TemplateKind`、`FieldID` | 结构层与编辑态辅助逻辑仍混在同一个 core target 中 |
| editor state | `Sources/EMathicaMathInputCore/AST/MathEditorState.swift`、`State/MathInputSession.swift` | 真实可用；提供编辑态与 session facade | session 同时派生 source / display / compute 字符串，边界偏宽 |
| input controller | `Sources/EMathicaMathInputCore/Engine/MathEditorEngine.swift` | 真实可用；负责输入动作驱动 | 逻辑层和结构层仍在同一 target 中 |
| cursor navigation | `Sources/EMathicaMathInputCore/Engine/EditorCursorNavigator.swift` | 真实可用；负责 cursor movement semantics | 这是 keyboard logic，不是 UI，但目前仍与结构/序列化并置 |
| template definition | `Sources/EMathicaMathInputCore/Engine/TemplateDefinition.swift` | 真实可用；负责模板字段、tab 顺序、箭头导航 | 属于键盘逻辑与模板规则，但不是 SwiftUI keyboard view |
| serialization | `Sources/EMathicaMathInputCore/Serialization/MathEditorSerialization.swift` | 真实可用；负责 source projection、JSON/序列化、解析相关逻辑 | 解析 / 序列化 / preview 仍混在 core 中 |
| parser | `Sources/EMathicaMathInputCore/Serialization/MathEditorSerialization.swift` | 真实可用；`MathParser` / `SimpleMathParser` 属于当前 core | AST / parse / structure 的长期归属还需进一步拆分 |
| renderer / preview | `Sources/EMathicaMathInputCore/Serialization/MathEditorSerialization.swift`、`LatexMathRenderer`、`MathRenderer` | 真实可用；提供 preview/render boundary | preview 能力目前在 core 中，但已经不是 MathInput UI 本身 |
| UI placeholder | `Sources/EMathicaMathInputUI/Placeholder.swift` | 占位符 | 不能把它写成已经完成的 SwiftUI 输入界面 |
| external consumers | `EMathicaWorkspaceKit`、`eMathica`、`OpenMathInkCollector` | 真实存在 | 这是基础依赖，边界变化必须兼容消费者 |

---

## 3. Target Boundary

### 3.1 Structure

| Future area | Responsibility | Should own | Should not own |
|---|---|---|---|
| Structure | 公式的结构化表示与 AST contract | `MathNode`、`TemplateNode`、`TemplateKind`、`FieldID`、`EditorState`、`EditorCursor`、structured formula representation、AST serialization contract | SwiftUI keyboard UI、canvas rendering、app-specific object model |

### 3.2 MathInput

| Future area | Responsibility | Should own | Should not own |
|---|---|---|---|
| MathInput | 数学输入能力层的统一 facade | input session、input actions、character normalization、editing facade、paste LaTeX/source entry、keyboard action vocabulary | SwiftUI input view、visual keyboard layout、long-term formula rendering、app-specific CAS、object panel UI |

### 3.3 Keyboard Logic

| Future area | Responsibility | Should own | Should not own |
|---|---|---|---|
| Keyboard Logic | 输入面板的行为语义 | `KeyboardAction`、template insertion rules、arrow navigation、tab order、panel/action vocabulary | SwiftUI button view、visual keyboard style、app theme、platform-specific layout |

### 3.4 Formula Preview / Rendering

| Future area | Responsibility | Should own | Should not own |
|---|---|---|---|
| Formula Preview / Rendering | 可复用公式渲染边界 | formula preview protocol、LaTeX/source preview、object panel formula display、canvas formula display reusable rendering | input editing state mutation、app document persistence、Collector-specific image export hacks |

### 3.5 Presentation / UI Surface

| Future area | Responsibility | Should own | Should not own |
|---|---|---|---|
| Presentation / UI Surface | 用户可见交互界面 | SwiftUI input surface、visual keyboard、input toolbar、platform-specific touch / pointer interactions | MathInput core implementation |

说明：

- 这不是 `EMathicaMathInputCore` 的长期职责；
- 当前 `EMathicaMathInputUI` 只是 placeholder，不代表最终 UI 归属已经确定；
- 真实 UI surface 更适合放在 `EMathicaWorkspaceKit`、app feature layer，或者未来单独的 presentation package 中。

---

## 4. API Mismatch List

当前审计时，发现以下失配需要后续处理：

1. `OpenMathInkCollector` 仍调用 `MathInputSession.exportASTJSON`、`importASTJSON(from:)`、`convertToMathFormat()`、`convertToLaTeX()`，但当前 `EMathicaMathInputKit` 源码中未找到对应定义；
2. `OpenMathInkCollector` 的 `LatexRenderService` 似乎把 `MathRenderer` 当成 concrete object 使用，但当前包内 `MathRenderer` 是 protocol，`LatexMathRenderer` 才是 concrete type；
3. `EMathicaMathInputUIPlaceholder` 不应长期作为 public API；
4. `debugTree`、`String.indented` 这类 debug helper 后续应评估是否收口。

这些问题不应通过“继续扩大 MathInput 核心职责”来解决，而应通过兼容层、consumer 修正或 target 边界调整来处理。

---

## 5. Target Strategy

### 5.1 Short term

- 不新建顶层 `eMathicaSymbol.package`；
- 先在现有 `EMathicaMathInputKit` 内固定非 UI 的边界；
- 继续把 current reality 和 future target 分开写清楚；
- 先解决 API mismatch，再考虑 target split。

### 5.2 Possible future targets

如果后续拆分，优先考虑：

- `EMathicaMathStructure`
- `EMathicaMathInputCore`
- `EMathicaMathKeyboardLogic`
- `EMathicaFormulaPreview`

不建议把具体 SwiftUI keyboard UI 作为 MathInput core target 的一部分。

### 5.3 `EMathicaMathInputUI` 的处理建议

`EMathicaMathInputUI` 目前需要重新评估，可能的方向包括：

- 删除；
- 改名；
- 保留为 optional presentation target；
- 或迁移到 `EMathicaWorkspaceKit` / app side；
- 不要默认把它当作已经完成的 UI 层。

---

## 6. Verification

当前验证路径应为：

1. `cd SharedLibraries/EMathicaMathInputKit && swift test`
2. 编译相关消费者：
   - `EMathicaWorkspaceKit`
   - `eMathica`
   - `OpenMathInkCollector`

验证重点不是“UI 看起来像不像”，而是：

- 能否保持输入能力层的稳定性；
- 能否避免结构 / 预览 / UI 边界继续混叠；
- 能否在不扩大 core 职责的前提下兼容当前 consumer。

---

## 7. Recommended Next Steps

### M2: API mismatch audit and compatibility plan

目标：

- 只读确认 `Collector` / `WorkspaceKit` / `eMathica` 的真实编译关系；
- 找出是否存在 broken API；
- 决定是补 compatibility shim，还是改 consumer。

### M3: Low-risk public API cleanup

目标：

- 收口 placeholder / debug helpers；
- 不改变行为；
- 不扩大 core 职责。

### M4: Target split design

目标：

- 只设计 target graph，不先大规模拆文件；
- 把 structure / input / keyboard logic / preview / presentation 分开考虑；
- 先固定职责，再决定物理拆分。

### M5: Input experience improvement

目标：

- 在边界稳定后再优化体验；
- 体验优化主要属于 consumer / presentation layer，不应让 MathInput core 单独背负 UI 设计。

