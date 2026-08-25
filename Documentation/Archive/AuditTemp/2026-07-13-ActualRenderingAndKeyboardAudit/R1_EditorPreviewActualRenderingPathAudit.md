# Editor Preview Actual Rendering Path Audit

日期: 2026-07-13

## 审计目标

围绕唯一复现式:

- 目标视觉式: `\left|\sqrt{\quad}\right|`
- 当前真实编辑态结构: `absoluteValue -> sqrt -> empty field`

回答两个问题:

1. 嵌套根号是否在最终 SwiftMath snapshot 中仍然存在。
2. 如果 snapshot 正常，实际 Editor Preview 为什么仍可能异常。

## 1. 当前真实链路

当前 Editor Preview 主链路不是字符串直通，而是:

`EditorState.root`
→ `MathInputProjectionAdapter.formulaSnapshot`
→ `MathInputProjectionAdapter.displayDocument`
→ `FormulaDisplayPreviewView`
→ `FormulaReadOnlyDisplayResolver`
→ `FormulaDisplayView(document:)`
→ `FormulaSwiftMathSnapshotView`

代码证据:

- 投影入口: [MathInputProjectionAdapter.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/MathInputProjectionAdapter.swift):7-35
- Preview bridge: [FormulaDisplayPreviewView.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaDisplayPreviewView.swift):30-110
- 编辑态双层视图: [FormulaEditingDisplayView.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaEditingDisplayView.swift):28-45
- Snapshot 显示层: [FormulaSwiftMathSnapshotView.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaSwiftMathSnapshotView.swift):19-56

## 2. 真实阶段快照

本轮通过临时只读测试抓取了同一结构在 WorkspaceKit 与 FormulaDisplayKit 两侧的阶段数据。

执行命令:

- `cd /Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit && swift test --filter TempEditorPreviewAuditTests`
- `cd /Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit && swift test --filter TempNestedRenderingAuditTests`

### 2.1 WorkspaceKit 侧

临时测试输出:

- `root = sequence([template(absoluteValue(content: template(sqrt(radicand: placeholder))))])`
- `mathFormula = sequence([template(absoluteValue(fields: [template(sqrt(fields: [sequence([])]))]))])`
- `displayDocument = sequence([absoluteValue(sqrt(sequence([placeholder]))), cursor])`
- `serialized = |\sqrt{\placeholder{}}|\cursor{}`
- `fallbackLatex = \left|\sqrt{}\right|`
- `resolved = formula(... backend: swiftMath, fallbackReason: nil)`

结论:

- `EditorState.root` 正常。
- `MathFormula` 保留了 `absoluteValue -> sqrt -> empty field`。
- `FormulaDisplayDocument` 也保留了 `absoluteValue -> sqrt -> placeholder`。
- Editor Preview resolver 明确走的是 `.formula` 路径，没有退回 plain text，也没有 diagnostic fallback。

### 2.2 FormulaDisplayKit 侧

临时测试输出:

- `serialized = |\sqrt{\placeholder{}}|`
- `loweredLatex = |\sqrt{\emplaceholder{}}|`
- `parserError = nil`
- `parserMathList = \vert \sqrt{{}}\vert`
- `directLatex = \left|\sqrt{\quad}\right|`
- `directParserError = nil`
- `directParserMathList = \left| \sqrt{\quad }\right|`
- `snapshotWidth = 35.0`
- `snapshotHeight = 29.0`
- `snapshotBaseline = 21.075994426965714`
- `placeholderAnchors = [context: radicalRadicand, rect width: 22.0, rect height: 17.600011146068574, sourcePath: [\"absoluteValue\", \"sqrt\", \"radicand\"]]`

结论:

- 当前 production-style Document lowering 没有丢掉根号。
- SwiftMath parser 成功，内层 radical 仍在 `MathList` 中。
- 最终 SwiftMath snapshot 尺寸有效，且 placeholder anchor 位于 `radicalRadicand` 上下文。

## 3. 对照结论

| 阶段 | 结果 |
| --- | --- |
| `EditorState.root` | 保留绝对值包裹根号 |
| `MathFormula` | 保留 `absoluteValue -> sqrt -> sequence([])` |
| `FormulaDisplayDocument` | 保留 `absoluteValue -> sqrt -> placeholder` |
| Serializer | `|\sqrt{\placeholder{}}|\cursor{}` |
| SwiftMath lowering | `|\sqrt{\emplaceholder{}}|` |
| SwiftMath parser | 成功，radical 仍存在 |
| SwiftMath snapshot | 尺寸正常，非空 |
| Editor Preview resolver | 走 `.formula`，`fallbackReason = nil` |

结论:

`absoluteValue(sqrt(empty))` 在“数据层 → lowering → parser → snapshot”这条链上没有消失。

## 4. SwiftUI 容器与可见性审计

### 4.1 `FormulaSwiftMathSnapshotView`

`FormulaSwiftMathSnapshotView` 直接用 snapshot 自身尺寸设置 image frame:

- image frame: `snapshot.size.width/height`
- 外层 ZStack frame: `snapshot.size.width/height`

代码证据:

- [FormulaSwiftMathSnapshotView.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaSwiftMathSnapshotView.swift):21-56

现实判断:

- snapshot view 自身没有 `.clipped()`
- 没有 `.mask()`
- 没有 `.scaleEffect()`
- 没有固定高度覆盖 snapshot 本身

### 4.2 `FormulaDisplayPreviewView`

Editor Preview 的可见公式层外包了一层:

- `ScrollView(.horizontal)`
- 内层 `FormulaDisplayView(...).fixedSize(horizontal: true, vertical: false)`

代码证据:

- [FormulaDisplayPreviewView.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaDisplayPreviewView.swift):56-84

现实判断:

- 没有 `.clipped()`
- 没有 `.mask()`
- 没有固定 `frame(height:)`
- 也没有显式 `scaleEffect`

### 4.3 `FormulaEditingDisplayView`

真正的编辑态视图不是单层 Preview，而是:

- 下层: `FormulaDisplayPreviewView`
- 上层: `FormulaEditorView.opacity(0.015)`

代码证据:

- [FormulaEditingDisplayView.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaEditingDisplayView.swift):28-45

这意味着:

- 实际布局尺寸由 `ZStack` 两层共同决定。
- 透明 `FormulaEditorView` 虽然几乎不可见，但仍参与 layout。

### 4.4 外层 Workspace 容器

编辑态被包在:

- `.frame(minHeight: FormulaEditorView.preferredHeight(...))`
- `.fixedSize(horizontal: false, vertical: true)`
- `.frame(maxWidth: .infinity, alignment: .leading)`

代码证据:

- [WorkspaceView.swift](/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceView.swift):841-847

现实判断:

- 这里确实有固定的最小高度策略。
- 但没有发现对 Preview 层的显式裁切。
- 真正的风险点不是“根号在 snapshot 内被剪掉”，而是“双层布局模型的理想尺寸不一致”。

## 5. 对“是否被裁掉”的回答

### 5.1 已经确认的事实

1. 嵌套根号存在于最终 SwiftMath snapshot 中。
2. Editor Preview resolver 没有 fallback。
3. `FormulaSwiftMathSnapshotView` 本身没有 clip/mask/scale。

### 5.2 仍需谨慎的部分

本轮没有直接在 Simulator 中抓取 live frame 数值，因此:

- 无法给出“Editor Preview 最终像素 frame”这一项的运行时绝对值。
- 但从当前代码现实看，问题已经不在数据或 snapshot 生成链路。

### 5.3 当前最可信结论

如果真实 App 中仍出现“内层根号看不见”，更可能是:

- `FormulaDisplayPreviewView` 与 `FormulaEditorView` 双层 ZStack 的尺寸协同问题
- `FormulaEditorView` 的旧交互布局仍在参与容器理想尺寸计算
- 而不是 `Document`、SwiftMath lowering、parser 或 snapshot 本身丢失了根号

## 6. 回答任务要求

1. 嵌套根号是否存在于最终 SwiftMath snapshot  
是。已通过临时测试拿到 `snapshotWidth/Height/Baseline` 和 parser 结果，radical 未丢失。

2. 是否在 SwiftUI frame 中被裁掉  
未发现 `FormulaSwiftMathSnapshotView` 或 `FormulaDisplayPreviewView` 上的显式 clip/mask/fixed-height crop。若真实界面仍异常，最可疑的是双层 ZStack 的共同 layout，而不是 snapshot view 自身裁剪。

3. 哪一层决定最终尺寸  
编辑态最终尺寸由 `FormulaEditingDisplayView` 的 `ZStack` 和外层 `WorkspaceView` 的 `minHeight + fixedSize(vertical: true)` 共同决定。

4. 透明 `FormulaEditorView` 是否参与并影响布局  
是。虽然 `opacity(0.015)`，但仍参与 `ZStack` layout。

5. 是否存在 clip、mask、fixed frame、scale  
- `FormulaSwiftMathSnapshotView`: 未发现
- `FormulaDisplayPreviewView`: 未发现
- `WorkspaceView` 编辑容器: 有 `minHeight` 和 `fixedSize(vertical: true)`，但不是直接裁剪 snapshot 的 `.clipped()`

6. 独立 snapshot 与实际 Editor Preview 是否一致  
数据链路一致，resolver 结果一致；当前没有证据表明 snapshot 本身异常。剩余差异集中在 Editor Preview 的双层 SwiftUI 布局。
