# Formula Editor Playground 首片报告

日期：2026-10-14  
状态：首个 Debug-only 编辑宿主已接入；自动化覆盖和本机窗口验证按证据分开记录。

## 用途与边界

`Formula Editor Playground` 是 macOS Debug App 中的独立验证入口，用于检查 Formula 结构、FormulaUI 排版/编辑位置，以及 MathKeyboard intent 到 FormulaUI authoring 的接线。它不依赖 Plane、FunctionDefinitions、语义解释或 CAS；合法但不完整的编辑结构可以继续显示。该入口位于 `#if DEBUG` 内，Release 不提供该 Playground 导航入口。

现有 Package 产品仍是实现来源，没有复制 Formula AST 或 FormulaUI authoring resolver。App-owned model 只接受 FormulaUI proposal、持有当前 Formula/selection/layout 与 Playground 局部 Undo/Redo 快照。MathKeyboard 只发 typed intent。Undo/Redo 由 Playground host 响应，不由 MathKeyboard 维护历史。

链路：

```text
MathKeyboardApple / macOS editor event
→ MathKeyboard intent or FormulaUI event
→ AuthoringSession proposal
→ host applies Formula edit and confirms result
→ FormulaUI LayoutPlan/CoreText layout
→ CoreGraphics renderer
```

宿主不发起 Formula interpretation，也不接触 FunctionDefinition、Sampling 或 Plane graph state。

## 已接入能力

- 点击键盘与 macOS 键盘输入产生符号、数字、基础运算、分组、模板、导航、删除、Undo/Redo、Confirm intent。
- 鼠标点击定位 caret，拖动创建 selection；Shift+方向键扩展 selection。
- 当前 LayoutPlan 提供 hit-test、caret geometry 与 selection geometry，绘制和交互使用同一坐标变换。
- 键盘 fraction 和 cases 能创建真实 Formula 节点；选区可包裹为 fraction。
- Debug 面板显示 Formula basis/结构、selection 地址、render surface、LayoutPlan bounds/baseline、fragment/caret-stop 摘要、glyph/font/fallback 信息和 diagnostics。
- Playground 宽度改变时重建 LayoutPlan；渲染错误会显示在状态行。

## 自动集成验证

`eMathicaTests` 当前覆盖：

1. Keyboard intent 输入 `x+1`、Select All 后包裹 fraction，检查 numerator 含原结构、denominator 为空，并验证 Undo/Redo。
2. 插入两行 cases，在第一行输入 `x`，通过 FormulaUI selection change 选择该分支，再使用 square intent 包裹；精确检查四个分支为 `x²`、`x≥0`、`−x`、`x<0`。同时检查结构导航、比较 intent 与 Undo/Redo host history。
3. 选区删除及 Formula host Undo/Redo。

命令与结果：`xcodebuild -quiet -project eMathica/eMathica.xcodeproj -scheme eMathica -configuration Debug -sdk macosx -derivedDataPath /private/tmp/emathica-playground-derived test -only-testing:eMathicaTests`；3 项通过。自动测试证明模型/adapter/host 的集成路径，不证明窗口像素呈现或实际指针事件。

Debug App 与 Release App target 均构建成功。Release 编译只报告 `MathKeyboardFormulaKeycap.swift` 中一个不可达 `default` 分支 warning。完成窗口验收后，已退出 `/private/tmp/emathica-playground-derived` 下的测试 App。

## 本机 Debug 窗口验证

验证对象为当前工作树构建的 macOS Debug App，实际打开 Debug-only Playground 并通过正式 MathKeyboard 操作：

- 从全空 Formula 用正式 MathKeyboard 点击输入 `x`、`+`、`1`；Debug 结构显示 `symbol("x"), typedOperation(.add), number("1")`。点击 Select All 和分数键后，屏幕出现二维分式，原表达式进入 numerator，caret 位于空 denominator。
- 删除分式后通过 cases 键插入模板，再点击 x；屏幕显示伸展大括号、四个占位分支和第一 value branch 的 x/caret。
- 实测 nested cases 分支中，caret 后直接点 square 会创建一个空 base 的上标模板，不会自动把分支前一个节点绑定为 base。准确的 x² 路径是先选中分支中的 x，再点 square；这一结构化 selection + keyboard intent 路径由自动集成测试覆盖。CUA 坐标拖选在此环境返回 `noWindowsAvailable`，因此“窗口内拖选 x 后点 square”未通过真实指针实测，不能宣称完整窗口闭环已验收。

因此，窗口层面已验证键盘输入 `x+1`、选区包裹分式、cases 模板插入及第一分支 x；自动集成测试验证了完整两行 piecewise Formula 结构。窗口中的 x 选区包裹、完整两行逐键输入，以及 `x²+1` 与完整 `x²/2` 尚未完成实测。语义解释和绘图链有意不属于本 Playground。

## 诊断与限制

首次窗口检查发现公式绘制坐标未与 NSView bounds/命中坐标一致，导致布局存在但字形未在预期可见位置。将同一 `FormulaEditorCoordinateTransform` 用于绘制和指针反投影后，真实字体 glyph、分式线、cases 大括号与 caret 均可见。当前水平起点使用 App 视图的固定 80pt inset，以适配 renderer 的布局坐标；未来 surface/renderer 若变更坐标契约，需要同步调整并增加截图或几何测试。

Playground 的本地 history 是开发宿主的最小状态，不代表 Document history/persistence 集成。平台输入法 composition、复杂跨分支选择、完整鼠标 selection UX、Release UI 行为与其他平台均未由此报告宣称通过。两行 cases 的完整窗口交互仍待单独补验。
