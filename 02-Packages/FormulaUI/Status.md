# FormulaUI Status

状态：**DRAFT / Formula 结构布局、命中与受控作者输入已实现局部纵切；跨平台及完整产品交互仍未验收。**

## Current Stage

- `FormulaUI` 提供受 Formula basis 约束的 LayoutPlan、结构命中、导航和受控 authoring proposals。
- `FormulaUIApple` 提供 CoreText 数学度量与字形资源、CoreGraphics 布局绘制，以及 macOS `FormulaAuthoringSurface` 交互展示适配。
- `FormulaAuthoringSurface` 接收宿主提供的 layout、FormulaBasis、caret/selection 几何和绘制样式；Basis 失配时不绘制且忽略输入。宿主仍拥有 Formula、selection 决策、语义解释、历史和提交。
- `FormulaAuthoringSurface` 不依赖 `MathKeyboard`。宿主可并列组合 `MathKeyboardApple.MathKeyboardView` 并路由其 typed intent。
- Authoring resolver 将数字和小数点保留在同一数字 run 中，确认后生成一个原始数字词素节点；宿主逐键显式确认时，仅对连续、已接纳且 caret/basis 未变化的键盘数字继续同一节点。数字词素的有效性仍由 Formula 语义解释负责。

## Completed

- 已纳入连到根号字形的横线、独立的 radicand 原点、overline、对数底定位及虚线占位符。包测试覆盖布局和离屏绘制；共享作者输入与平台边界不变。
- MathKeyboard 紧凑按键图例可单独缩放根号字形及垂直度量；FormulaUI 默认度量保持不变，根号资源租约覆盖缩放后的 CoreText 字体。见 `Development.md` 的 2026-11-07 记录。

- FormulaUI core 结构布局、命中与 authoring resolver 的当前包级测试覆盖见 `Development.md`。
- Apple 渲染 target 具有 CoreText/CoreGraphics backend 和 macOS 交互表面。
- 多位上标键盘回归已在 FormulaUI 与 PlaneFeature 包级验证；修复后的正式 Plane 产品窗口接线仍待验收。

## Developing

- macOS authoring surface 的产品宿主运行、IME、VoiceOver、可访问性结构及辅助输入仍需独立验证。

## Blocked

- 当前没有 package 构建阻塞。非 macOS 平台交互后端尚不存在，不能外推 macOS 验收为跨平台支持。

## Next

1. 在 Plane 与 Space 的产品窗口中分别验证 FormulaAuthoringSurface 的键盘、caret、范围选择、结构导航和失效布局拒绝行为。
2. 按实际宿主需求逐项验证 IME、VoiceOver、Dynamic Type 与辅助输入；未实现的平台继续返回不支持。
