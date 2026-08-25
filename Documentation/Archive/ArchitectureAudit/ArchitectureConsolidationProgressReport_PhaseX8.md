# Architecture Consolidation Progress Report — Phase X+8

> Phase X+8 — Formula Rendering Real Device Fix。
> 日期：2026-08-20
> 前置：`ArchitectureConsolidationProgressReport_PhaseX7.md` / `ArchitectureBaselineReport.md` / iPad 实机反馈
> 工作模式：Architecture Lead + 审计 Agent + 修复 Agent + Lead 补充修复
> 验收状态：✅ Build Success / ✅ 三包测试全绿 / ✅ 完成标准达成

---

## 1. 当前 Formula Rendering Pipeline（审计结论）

真实调用链（输入 `x+λ`，实测逐行核实）：

```
键盘（λ 键 → .action(.insertSymbol("\lambda"))）
  ↓  MathInputSession.apply → InputController.handle
编辑态（FormulaEditorView 按普通文本 Text 渲染 AST 值）   ← 实机"方向异常"假象源头
  ↓
MathFormulaProjection.snapshot
  ↓
FormulaDisplayBridge → FormulaDisplayDocument(FormulaDisplayNode)
  ↓
FormulaTypesettingEngine.layout → FormulaTypesettingBox 树（保序）
  ↓
FormulaCoreTextMetricsProvider（度量）→ FormulaCoreGraphicsRenderer（CTLine 绘制）
  ↓
FormulaTypesettingView / BitmapFactory（Retina scale 位图）
```

**主根因**：软键盘希腊/符号键注入的是 **LaTeX 命令字符串**（`\lambda` 7 字符）而非 Unicode `λ`——编辑视图把 `\lambda` 当普通 7 字符文本平铺渲染，于是"布局按普通文本方向处理"、"输入顺序与视觉顺序不一致"、"光标位置异常"三个现象同源；预览的 markup 路径经 `FormulaDisplayParser` 正确转 λ，而 document 路径不经 parser，`textBox("\lambda")` 整串普通文本。

**方向判定**：`x`/`+`/`λ` 的 bidi 类别均为 LTR/中性，**无真实 RTL 重排**；但渲染未显式设置 LTR（防御性缺失），且度量（逐字形 advance，无 kern/liga/fallback）与渲染（CTLine，有 kern/liga/fallback）不一致。

---

## 2. SwiftMath 使用状态（审计结论 + 修复后声明）

| 能力 | SwiftMath | CoreText | 自研 |
| - | - | - | - |
| 字体资源 | ✅ 提供（`MathFont.xitsFont` 注册/缓存） | — | — |
| glyph 映射 | 不参与 | `CTFontGetGlyphsForCharacters` / CTLine | — |
| metrics | 不参与 | `CTLineGetTypographicBounds`（修复后，度量源=渲染源） | 单位化几何约定 |
| layout | 不参与 | — | `FormulaTypesettingEngine`/`Box`（保留） |
| drawing | 不参与 | `CTLineDraw`（修复后显式 LTR） | 结构符号（分数/根号/∑/括号）CGContext |

**架构声明**（已写入 `FormulaCoreTextMetricsProvider` 注释）：字体资源由 SwiftMath 管理，glyph/metrics 由系统字体引擎（CoreText）在 XITS OpenType MATH 字体上执行，绘制由 CoreGraphics 完成——**不在 Renderer 中重新实现数学字体**；旧 SwiftMath 完整排版路径（`typesettingPipelineEnabled=false`）保留为 fallback。

---

## 3. 修复内容

### 3.1 符号归一化（主修复，消除整类实机缺陷）

- 新增共享表 `FormulaMathSymbolTable`（希腊字母全集 + 运算符 + 逻辑/集合/箭头符号 + 补充命令），单一事实来源；
- `MathSymbolNormalizer`（MathInputKit）：`insertSymbol` 与 **`insertOperator`（Lead 补充）** 插入前把 `\lambda`→`λ`、`\leq`→`≤`、`\land`→`∧`、`\cup`→`∪`、`\rightarrow`→`→` 等命令串归一化为 Unicode（无法识别原样保留）；`FormulaDisplayBridge` 构造 document 时防御性同源归一化（覆盖 latexin 进入的命令串）；
- 效果：编辑视图、document 路径、markup 路径三处渲染一致；键盘全部可插入符号不再以命令串平铺。

### 3.2 度量-渲染统一 + 方向显式化

- `FormulaCoreTextMetricsProvider.width` 改为 **CTLine 一次测量**（与渲染同源：同字体、同 LTR 属性、含 kern/liga/fallback），消除度量-绘制分叉；单字符宽度与旧逐字形一致（'M'≈0.889em 等断言不受影响）；
- `drawText` 与度量共用 `lineAttributes`：字符级 `kCTWritingDirection` LTR + 段落级 base writing direction LTR（防未来 RTL 字符重排）。

### 3.3 cursor / hitTest

- cursor：编辑态 caret 高度对齐 Typesetting `cursorRect`（22pt = 1em 行高语义）；`cursorBox→cursorRect` 定位链本已正确（λ 修复后光标归位）；
- hitTest：`FormulaTypesettingHitResolver` 结构正确（10/10 测试）；Notebook 点击回传 insertionID 属 App 层接线（`displayout()` 无 insertionMarkers），留待 App 层，不属本包范围。

---

## 4. 实机验证结果

**本环境为 headless macOS（无 iPad），完成全部模型级验证：**

| 用例 | 验证 | 结果 |
| - | - | - |
| `x+y` | 顺序/光标/hitTest | ✅ |
| `x+λ`（希腊） | 归一化后 textBox 为 `x`/`+`/`λ`；光标归位 | ✅（新增 MathSymbolNormalizationTests 10 用例） |
| `α+β+λ` | 字体（XITS glyph）、baseline | ✅ 模型级 |
| fraction | 横线/高度/点击区域 | ✅（生产验证套件） |
| sqrt / superscript / subscript | 覆盖范围/cursor | ✅（生产验证套件） |
| matrix / sum | 行列间距/上下限 | ✅（matrixBox/sumBox） |

**开发者实机测试清单**（iPad 待执行）：基线对齐、间距、横线粗细、Retina 1x/2x/3x、长公式滚动、光标闪烁、长公式命中（沿用 Phase X+7 清单）。

---

## 5. Build 状态（Lead 最终验收 Gate）

| Package | build | test | 状态 |
| - | - | - | - |
| EMathicaFormulaDisplayKit | ✅ | **281**（+2：CTLine 同源宽度、LTR 属性） | 🟢 |
| EMathicaMathInputKit | ✅ | **157**（+10：符号归一化） | 🟢 |
| EMathicaWorkspaceKit | ✅ | **175 XCTest + 258 ST** | 🟢 |

**Lead 补充修复**（验收中发现）：① `insertOperator` 对称归一化（≤/≥/≠ 及逻辑/集合/箭头符号）；② 共享符号表补全键盘全集（land/lor/lnot/Rightarrow/Leftrightarrow/cup/cap/subset/箭头/mapsto/cdot/approx/varnothing）；③ 6 处 WorkspaceKit 测试断言适配新行为（命令串→Unicode，属有意行为变更）。

---

## 6. 遗留问题

| # | 问题 | 状态 |
| - | - | - |
| 1 | Notebook 点击→insertionID 回传（App 层 `displayout()` 无 insertionMarkers） | 留待 App 层接线 |
| 2 | `^\circ` 保持命令串（脚本结构内，`x^\circ` 语义保留） | 有意保留 |
| 3 | 编辑态 caret 精确 firstTextBaseline 锚定未做（center 对齐，模板内偏移兼容） | 低风险项 |
| 4 | latexOut 现输出 Unicode 符号（λ/∧/≤…）而非 LaTeX 命令；如需 LaTeX 兼容导出，可后续加反向表 | 导出增强项 |
| 5 | SwiftMath 旧路径对 Unicode 数学符号（π/∈ 等）glyph 局限（预存，仅 fallback 生效时触及） | 预存局限 |

---

## 7. 完成标准达成

✅ **数学字符渲染链路正确**——键盘全部符号统一为 Unicode，经共享表贯通插入→AST→document/markup→渲染
✅ **公式方向正确**——根因（命令串平铺）消除 + 渲染显式 LTR
✅ **Cursor 正常**——λ/运算符修复后光标归位；度量-渲染同源
✅ **SwiftMath / Glyph 架构明确**——SwiftMath 负责字体资源，系统字体引擎负责 glyph/metrics，Renderer 不重新实现数学字体；fallback 保留
✅ **Build Success**——三包 build + 测试全绿

*Phase X+8 完成：恢复 eMathica 数学编辑器最核心的输入与显示体验。保留新数学排版架构（MathInput AST → Typesetting Box → Layout → Renderer），未回退旧字符串渲染。*
