# R2 — Placeholder Quad Comparison

## 结论

- 当前 placeholder 问题在 SwiftMath 只读链路里的第一现实结论不是“metrics 偏差”，而是：
  `\placeholder{}` 直接被 SwiftMath 路径判定为 `unsupportedCommand`。
- 对照组 `\quad` 在同一条
  `FormulaDisplay` → `SwiftMath adapter` → `SwiftMath`
  链路下可以稳定成功渲染，并在 script / radical / fraction / delimiter 场景返回有效几何值。
- 因此，本轮结论优先落在：
  “当前 placeholder 并未作为 SwiftMath 可布局占位节点被接受”
  而不是
  “placeholder 已被接受，但 box metrics 不正确”。

## 实验目标

验证“不完整数学结构的渲染异常，是否由当前 placeholder 的排版方式导致”。

## 实验链路

两组均使用同一条正式读路径：

`FormulaDisplay markup`
→ `FormulaReadOnlyRenderProbe`
→ `FormulaDisplayContentResolver`
→ `SwiftMath`

没有出现一组走 `Text()`、另一组直接走底层 vendor 的分叉。

证据：

- 调试页：
  `/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/Debug/PlaceholderRenderingComparisonView.swift`
- 自动测试：
  `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Tests/FormulaReadOnlyRenderingTests/PlaceholderQuadComparisonTests.swift`

## 对照公式

### Placeholder vs `\quad`

- `x^{\placeholder{}}` vs `x^{\quad}`
- `x_{\placeholder{}}` vs `x_{\quad}`
- `\sqrt{\placeholder{}}` vs `\sqrt{\quad}`
- `\frac{\placeholder{}}{y}` vs `\frac{\quad}{y}`
- `\frac{x}{\placeholder{}}` vs `\frac{x}{\quad}`
- `\left(\placeholder{}\right)` vs `\left(\quad\right)`
- `\sqrt{x^{\placeholder{}}}` vs `\sqrt{x^{\quad}}`

### Cursor 单独对照

- `x^{\cursor{}}` vs `x^{\,}`

## 三种字号

- 16
- 24
- 36

## 自动测试结果

执行命令：

```bash
cd /Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit
swift test --filter PlaceholderQuadComparisonTests
```

结果：

- 3 tests
- 0 failures

测试覆盖：

- `testPlaceholderAndQuadPairsProduceFiniteSwiftMathMeasurements`
- `testQuadControlCasesStayCloseToNormalReferenceHeights`
- `testCursorScriptCaseHasStableAnchorAndFiniteBounds`

## 关键现实结果

### 1. 当前 placeholder 组

三种字号、全部 placeholder 场景的直接结果都一致：

- `status=failure`
- `reason=unsupportedCommand`
- `message=Invalid command \placeholder`

代表性输出：

```text
size=16 current status=failure reason=unsupportedCommand message=Invalid command \placeholder markup=x^{\placeholder{}}
size=24 current status=failure reason=unsupportedCommand message=Invalid command \placeholder markup=\sqrt{\placeholder{}}
size=36 current status=failure reason=unsupportedCommand message=Invalid command \placeholder markup=\frac{x}{\placeholder{}}
```

### 2. `\quad` 对照组

三种字号、全部 `\quad` 场景均成功返回有限几何值。

代表性输出：

| 字号 | 公式 | width | height | baseline | 结论 |
| --- | --- | ---: | ---: | ---: | --- |
| 16 | `x^{\quad}` | 9.00 | 8.00 | 7.06 | 成功 |
| 16 | `\sqrt{\quad}` | 15.00 | 21.00 | 12.93 | 成功 |
| 16 | `\frac{x}{\quad}` | 9.00 | 28.00 | 16.34 | 成功 |
| 24 | `x_{\quad}` | 14.00 | 17.00 | 10.58 | 成功 |
| 24 | `\frac{\quad}{y}` | 12.00 | 36.00 | 13.92 | 成功 |
| 24 | `\sqrt{x^{\quad}}` | 36.00 | 32.00 | 24.58 | 成功 |
| 36 | `x^{\quad}` | 20.00 | 17.00 | 15.88 | 成功 |
| 36 | `\left(\quad\right)` | 32.00 | 31.00 | 24.35 | 成功 |
| 36 | `\sqrt{x^{\quad}}` | 54.00 | 47.00 | 36.86 | 成功 |

### 3. Cursor 对照

`x^{\cursor{}}` 与 `x^{\,}` 的测试结果：

- cursor anchor 存在；
- 尺寸为有限值；
- script 高度漂移被限制在测试阈值内。

这说明 cursor 自定义链路至少已经能走到“可布局 + 可取 anchor”的阶段，和当前 placeholder 的失败形态不同。

## 根因判断

### 当前最强证据支持

情况 A 的一个更早版本：

- 不是“placeholder metrics 与 `\quad` 不同，所以导致排版异常”；
- 而是“当前 `\placeholder{}` 在 SwiftMath 只读链路中根本没有被当成合法可布局命令接住”。

因此，若后续要继续修复 placeholder，优先方向应为：

1. 保留 eMathica 内部 placeholder 语义；
2. 在进入 SwiftMath 前进行专门 lowering；
3. 将渲染占位行为变成 quad-like 或等价的稳定布局节点；
4. placeholder 的虚线框、高亮、点击区域由 eMathica overlay 负责，而不是直接把 `\placeholder{}` 原样交给 SwiftMath。

## 对后续修复的含义

### 可以明确排除的假设

- “当前 placeholder 只是宽高有一点不合理”。

因为本轮直接证据表明它先在 parser/command 层就失败了。

### 仍需后续验证的假设

- editor preview 中出现的复杂布局异常，是否还叠加了：
  - AST → display lowering 问题
  - SwiftUI 容器裁剪问题
  - cursor / placeholder overlay 几何换算问题

这部分本轮没有直接改生产逻辑，只完成了隔离实验。

## Debug 对照入口

本轮新增 Debug-only 对照页：

- `Developer → Placeholder Rendering Comparison`

位置：

- `/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/AppRootView.swift`
- `/Users/night_creek/开发/eMathica-main/eMathica/eMathica/App/Debug/PlaceholderRenderingComparisonView.swift`

页面展示：

- 当前实现
- `\quad` 对照
- 三种字号
- 公式源码
- 宽高 / baseline / ascent / descent
- 成功 / 失败状态

## 自动测试文件

- `/Users/night_creek/开发/eMathica-main/SharedLibraries/EMathicaFormulaDisplayKit/Tests/FormulaReadOnlyRenderingTests/PlaceholderQuadComparisonTests.swift`

## 人工实机检查项

虽然本轮自动结果已经足够说明 parser 层问题，但如果继续做 UI 验证，建议仍观察：

- 空上标时 base 是否下沉
- 空根号是否异常撑高
- 空分子 / 空分母是否异常改变 fraction height
- 长公式中是否出现额外裁剪或省略号

## 最终判断

- 问题 1：`.emathica` 测试文件能否由正式 writer 生成并正常打开？
  - 本轮答案：能。
- 问题 2：不完整公式使用 `\quad` 后，SwiftMath 是否恢复正常渲染？
  - 本轮答案：在当前对照实验中，是。` \quad ` 组可以稳定成功渲染并返回有效几何。
