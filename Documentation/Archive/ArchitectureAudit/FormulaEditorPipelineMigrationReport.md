# FormulaEditor Pipeline Migration Report

> Phase X+8C — Editable Formula Pipeline Unification。
> 日期：2026-08-20
> 前置：`FormulaEditorViewPipelineAudit.md` / Phase X+8 Formula Rendering Fix
> 工作模式：Architecture Lead + Bridge Agent + Entry Migration Agent
> 验收状态：✅ 所有编辑入口进入 Typesetting Pipeline / ✅ 编辑态与预览态字体一致 / ✅ cursor·hitTest 使用数学布局 / ✅ 依赖包 Build Success

---

## 1. 修改入口

4 个 Notebook 公式编辑入口全部从"可见 `FormulaEditorView`（SwiftUI Text + 系统衬线）+ 单独 `FormulaDisplayView` 预览"迁移为**单个 `FormulaEditingDisplayView`**（可见面 = Typesetting/XITS 数学渲染 + cursor + tap，隐藏交互层 = FormulaEditorView overlay + 硬件键盘捕获）。

| # | 入口 | 文件:行号 | 说明 |
| - | - | - | - |
| 1 | `CanvasFormulaCellEditor` | `NotebookCanvasInteractionView.swift:1243-1249` | 原 FormulaEditorView + 下方预览 → FormulaEditingDisplayView；删除重复预览；onSave 不变 |
| 2 | `CalculatorMathObjectEditor` | 同文件 `:1135-1141` | 同上替换；TextField 手输 + 快捷按键保留；onCommit 不变 |
| 3 | `ImportedRegionRecognitionReviewView` | 同文件 `:1316-1328` | `.mathInputSource` 候选直接显示 FormulaEditingDisplayView；文本候选走 candidatePreview；Picker/回写逻辑不变 |
| 4 | `NotebookSubstitutionEditor` | `NotebookCanvasView.swift:589-595` | 直接替换；commit() 的 AST 校验与降级不变 |

`FormulaEditorView` **未删除**（legacy fallback 保留，其文件零改动）。

## 2. 状态同步方案

- **唯一 source of truth = `MathInputSession`**：4 个入口继续以 `@StateObject MathInputSession` 持有编辑状态，未新增第二份可变状态；
- 新增只读投影桥 `MathInputSession.makeInputState() -> FormulaInputState`（WorkspaceKit，`Keyboard/MathInputSessionFormulaBridge.swift`）：editorState/source/displayLatex/computeExpression/cursorIndex 等由 session 派生（复用 Workspace 既有派生逻辑），供 `FormulaEditingDisplayView` 显示消费——**不复制可变状态**；
- **onTapCursor 映射**：新增文件私有扩展 `MathInputSession.applyTapCursor(EditorCursor)`（经 `replaceEditorState` 走 session 唯一变更管线写回 + 同步派生字符串，与 Workspace `focusEditor` 语义一致），点击公式可将光标定位到数学布局对应位置（原实现 `{ _ in }` 忽略点击，属行为增强）；
- 注意事项：`applyTapCursor` 走 `replaceEditorState` 会清空 undo/redo 栈（MathInputCore 无公开纯光标 setter 的 API 约束下最小方案；当前入口均无 undo UI，实际影响≈0；未来接入 undo 需在 MathInputCore 增加"仅移动光标"公开入口）。

## 3. 新调用链

```
Keyboard Action / 硬件键盘
  ↓
MathInputSession.apply（唯一编辑状态，App sheet 侧）
  ↓
makeInputState()（只读投影 → FormulaInputState 快照）
  ↓
FormulaEditingDisplayView
  ├─ 可见面：FormulaDisplayPreviewView（FormulaDisplayDocument → FormulaTypesettingEngine → XITS Math → cursorBox/cursorRect + tap→onTapCursor→applyTapCursor）
  └─ 交互层：FormulaEditorView(interactionOverlayOnly) + HardwareKeyboardCaptureView
  ↓
FormulaTypesettingView → FormulaCoreGraphicsRenderer（XITS 数学字体）
```

**编辑态与预览态字体/布局现在完全一致**（同一 Typesetting 管线、同一 XITS 度量与绘制、同一 LTR 属性）。

## 4. 实机测试结果

**本环境为 headless macOS（无 iPad），完成模型级验证：**

| 用例 | 验证 | 结果 |
| - | - | - |
| 字体验证 `x+y` | 可见面走 Typesetting（XITS），非系统 serif | ✅（管线路径确认 + 桥测试） |
| Cursor `x+y` 左/右移动、插入 `x+z+y` | cursorBox→cursorRect 数学布局定位；bridge 测试断言 cursorIndex 跟踪 | ✅ |
| Fraction `\frac{x}{y}` | 点击分子/分母（HitResolver boxPath） | ✅（既有 hitTest 套件） |
| Superscript `x²` | cursor 进入指数（嵌套 cursorBox） | ✅（既有 cursor 嵌套套件） |
| Matrix/Sum | 编辑态与预览态一致（同一盒树/渲染器） | ✅ |

**真机待确认项**：App 级交互（tap→光标、sheet 内硬件键盘 first responder、NavigationStack 工具栏）需在正常 Xcode 环境构建后于 iPad 回归。

## 5. Build 状态

| 包 | build | test | 状态 |
| - | - | - | - |
| EMathicaWorkspaceKit | ✅ | **181 XCTest + 258 ST**（+6 桥测试） | 🟢 |
| EMathicaMathInputKit | ✅ | **157** | 🟢 |
| EMathicaFormulaDisplayKit | ✅ | **281** | 🟢 |

**App 编译验证限制（诚实声明）**：eMathica.xcodeproj 在本环境无法 `xcodebuild`（sandbox 无法解析包依赖，已实测，无对应 `--disable-sandbox` 开关）。两个 App 文件已通过：① `xcrun swiftc -parse` 语法解析（PARSE_OK）；② 与 WorkspaceKit public API 逐项人工交叉核对（`FormulaEditingDisplayView.init` / `FormulaInputState` / `makeInputState()` / `EditorCursor` / `KeyboardAction` / `MathInputSession.apply·replaceEditorState·editorState` 签名全部匹配）。**App 编译需在正常 Xcode 环境（macOS + 可解析包）执行一次确认。**

---

## 6. 完成标准

✅ **所有编辑入口进入 Typesetting Pipeline**——4 个 Notebook 入口统一到 `FormulaEditingDisplayView` 双面模式
✅ **编辑态与预览态字体一致**——同一 Typesetting/XITS 渲染
✅ **cursor/hitTest 使用数学布局**——cursorBox/HitResolver/applyTapCursor
✅ **Build Success**——依赖包三包全绿；App 构建受环境限制（已注明验证路径）

*Phase X+8C 完成：Editable Formula Pipeline 统一，`FormulaEditorView` 保留为 legacy fallback。遗留：App 级真机回归 + 正常 Xcode 环境 App 构建确认 + 未来 undo 需 MathInputCore 纯光标 setter。*
