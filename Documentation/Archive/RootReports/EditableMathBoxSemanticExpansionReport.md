# EditableMathBox Semantic Expansion Report

Phase: X+9C-6B.1

## 1. 新增 Box 类型

- `functionBox(functionName:argument:frame:)`
  - 函数名是一个直立 XITS `symbolBox`，参数是独立的 `EditableMathBox`。
  - 零参数函数保留为 `functionBox`，其参数位置是编辑态 placeholder；preview 会按既有规则隐藏它。
- `groupBox(delimiter:content:frame:)`
  - 支持 `parentheses`、`brackets`、`braces`、`absoluteValue`。
  - delimiter 保持语义，而不是降级为普通文本字符。
- 新增函数名、函数参数和 group 内容的 cursor-anchor zone，为后续 cursor / selection 使用保留结构边界。

## 2. Mapper 变化

`EditableMathTreeMapper` 现在映射：

```text
FormulaDisplayNode.function       -> EditableMathBox.functionBox
FormulaDisplayNode.parentheses    -> EditableMathBox.groupBox(.parentheses)
FormulaDisplayNode.brackets       -> EditableMathBox.groupBox(.brackets)
FormulaDisplayNode.braces         -> EditableMathBox.groupBox(.braces)
FormulaDisplayNode.absoluteValue  -> EditableMathBox.groupBox(.absoluteValue)
```

多参数 function 的参数列表收敛为一个 `rowBox`；单参数保留其原始结构。因此 fraction、script、radical 可继续嵌套在 function 或 group 内，且不产生 `unsupportedBox`。

## 3. Layout 与 Renderer 支持

- `EditableMathLayoutEngine` 只增加新 Box 的接口处理：函数名/参数按已布局 child 的真实 baseline 对齐；没有改动 fraction、radical 或 script 的既有数学公式。
- `groupBox` 的 content placement 与左右 delimiter glyph frame/baseline 均写入 `EditableMathLayoutResult`。delimiter 作为 `delimiterGlyph` decoration 由 renderer 直接消费。
- `EditableMathRenderer` 只增加对已记录 delimiter decoration 的绘制分支，仍不查询 metrics、不计算宽度、不重算 baseline 或坐标。
- 函数名和 delimiter 均经现有 XITS Math glyph 路径绘制；变量的 math italic 路径不变。

## 4. 修改文件

- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/EditableMathBox.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/EditableCursorAnchor.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/EditableMathTreeMapper.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/EditableMathLayoutEngine.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/EditableMathLayoutResult.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/EditableMathRenderer.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/EditableMathGeometryTrace.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/EditableMathTreeTrace.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Tests/EMathicaFormulaDisplayCoreTests/EditableMathBoxSemanticExpansionTests.swift`
- Existing mapping and preview tests updated for the newly supported semantic nodes.

No changes were made to `MathematicalSemanticInputNormalizer`, `MathSemanticEditOperation`, MathInput AST, Formula parser, legacy rendering, or existing fraction/radical/script placement formulas.

## 5. Test results

| Scope | Result |
| --- | --- |
| `EMathicaFormulaDisplayKit: swift build` | Passed |
| `EMathicaFormulaDisplayKit: swift test` | Passed: 235 tests |
| New `EditableMathBoxSemanticExpansionTests` | Passed: 4 tests |
| `EMathicaMathInputKit: swift build` | Passed |
| `EMathicaMathInputKit: swift test` | 157 passed, 1 existing UI metric failure |
| `EMathicaWorkspaceKit: swift build` | Passed |
| `EMathicaWorkspaceKit: swift test` | Passed: 258 tests |

The remaining MathInputKit failure is `MathInputKeyboardViewTests.testKeyboardFormulaMetricsKeepParametricTemplateCompact`: measured width `181.104` is not less than `120.0`. It is a pre-existing keyboard UI metric assertion outside this phase's allowed scope; no keyboard/UI metric code was changed here.

## 6. Runtime verification

Package-level CoreGraphics tests rendered `functionBox`, `groupBox`, nested fraction, radical, and script output from `EditableMathLayoutResult` and confirmed non-empty pixels without an `unsupportedBox` fallback.

No physical-device or simulator interaction was run in this phase. The required follow-up manual flow is to enter `sin(x)`, `x^(1/2)`, `(a+b)/(c+d)`, `sqrt(sin(x))`, and `\\frac{1}{sin(x)}` in the formula input UI, then verify that the EditableMathRenderer preview contains no `?`, `□`, or raw unsupported token.
