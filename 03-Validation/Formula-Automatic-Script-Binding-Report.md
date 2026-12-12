# Formula 脚标自动绑定首片报告

日期：2026-10-14  
状态：自动化测试通过；当前 macOS Debug Playground 窗口通过代表性验收。

## 结果

折叠光标位于某个 Formula 结构序列中时，平方、通用上标和下标现在通过 Formula 的结构位置查询，绑定光标前最近的完整、可绑定节点。此行为不解析文本，也不改变 Formula AST 类型。

- `Formula.precedingItem(before:)` 在光标所属的结构序列中返回前一节点及其结构选区；可用于根序列、分子/分母、矩阵单元格等位置。
- FormulaUI 统一使用该结构查询处理 square、superscript 和 subscript。
- 运算符、空位置、条件、空槽、未完成模板及其他不完整节点不会被误认为完整底数；这些位置仍采用已有的空底数模板行为。
- 显式选区分支保持原有包裹语义。
- 新脚标通过现有 Formula edit proposal / host history 提交，Undo/Redo 不另建状态。

## 修改范围

- `02-Packages/Formula/Sources/Formula/Formula.swift`：增加结构序列中的前驱节点查询。
- `02-Packages/FormulaUI/Sources/FormulaUI/AuthoringResolver.swift`：脚标意图改为使用同一个结构绑定规则，并过滤未完成底数。
- Formula 与 FormulaUI 测试：覆盖嵌套序列、数字、分组、分母、根式、矩阵单元格、空槽、不完整分组及运算符之后的情况。
- `eMathica/eMathicaTests/eMathicaTests.swift`：通过 MathKeyboard → FormulaUI → Playground host 覆盖 `x²`、`x+1²`、括号分组平方和 host Undo/Redo。

## 自动化验证

- `02-Packages/Formula`：`swift test`，71 项通过。
- `02-Packages/FormulaUI`：`swift test`，FormulaUI 核心 49 项与 Apple adapter 14 项通过。
- macOS Debug App：`xcodebuild -quiet -project eMathica/eMathica.xcodeproj -scheme eMathica -configuration Debug -sdk macosx -derivedDataPath /private/tmp/emathica-script-derived test -only-testing:eMathicaTests`，7 项通过。

首次使用另一 DerivedData 目录时出现 `samplingViewport` 参数签名与缓存模块不一致的编译错误；换到干净的 DerivedData 目录后当前工作树成功构建并通过上述测试。Plane 源码不在本次修改范围内。

## 真实 Playground 窗口验收

在当前工作树编译的 `/private/tmp/emathica-script-derived/Build/Products/Debug/eMathica.app` 中，通过正式 MathKeyboard 点击输入并查看 Playground 的 Formula 结构、LayoutPlan fragments 与字号：

1. 输入 `x`，点击平方键，结构为 `superscript(base: [symbol("x")], script: [number("2")])`，预览显示上标形式 `x²`。
2. 输入 `x+1`，点击平方键，结构为 `symbol("x"), add, superscript(base: [number("1")], script: [number("2")])`，预览显示 `x+1²`。这确认只绑定紧邻光标的 `1`，符合本任务明确要求。
3. 输入并选中 `x+1`，点击括号分组，再把光标移到分组之后，点击平方键；结构为 `superscript(base: [group(parentheses, [x, add, 1])], script: [number("2")])`，预览显示整体括号平方。
4. 对 `x+1²` 执行 Playground Undo，结构恢复为 `x+1`；Redo 恢复上标节点。

窗口状态由 CUA accessibility snapshot 验证。没有保存独立截图文件。完成验收后已发送 Command-Q；随后 CUA App 状态确认 `eMathica.eMathica` 为 `isRunning: false`。

## 限制

- 本轮重点验收平方；通用上标和下标采用同一 resolver 规则，并由 FormulaUI 自动化测试覆盖，未逐一在窗口里重复点击验收。
- 括号分组整体平方在真实窗口通过；任意复杂嵌套结构的手工窗口组合不在首片范围内。
- `x+1²` 按用户指定语义是 `x + (1²)`；如果将来需要默认解释为 `(x+1)²`，应由明确选区或先插入分组表达，而不通过隐式优先级猜测实现。
