# 可编辑数学排版引擎架构（Editable Mathematical Typesetting）— Phase X+9

> **Current architecture — Phase X+9C-5 (2026-08-21).** The historical
> `FormulaTypesetting*` pipeline, its CoreText metrics provider, bitmap
> renderer, runtime selector, and comparison view have been retired. The
> current production display path is the single pipeline below; historical
> sections in this document describe earlier migration phases only.
>
> ```text
> FormulaDisplayDocument
>   -> EditableMathTreeMapper
>   -> EditableMathBox
>   -> EditableMathLayoutEngine
>   -> EditableMathLayoutResult
>   -> EditableMathRenderer
>   -> XITS Math glyphs / SwiftMath metrics bridge
> ```
>
> `EditableMathLayoutEngine` plus `SwiftMathEditableMetricsProvider` is the
> sole mathematical layout/metrics authority. `FormulaDisplayView(markup:)`
> and `FormulaDisplayView(document:)` enter this path unconditionally.
> Cursor and hit testing remain deferred to Phase X+9D; they must consume the
> recorded LayoutResult rather than reintroduce a second layout engine.

> 阶段：**建立基础**（不替换 FormulaEditorView、不修改现有渲染）。
> 包：`EMathicaFormulaDisplayKit`（SwiftPM，Swift 6 严格并发）。
> 新增代码：`Sources/EMathicaFormulaDisplayCore/Editable/` + Vendor 层 1 个公开桥文件。
> 状态：`swift build --disable-sandbox` + `swift test --disable-sandbox` 290 全绿（281 基线 + 9 新增）。

---

## 1. 目标架构

```
MathInput AST (MathInputKit)  ──►  FormulaDisplayDocument（显示投影）  ──►  EditableMathBox
                                                                                │
                                        Cursor / Selection ◄── Layout ── SwiftMath 度量
                                                                                │
                                                                              Renderer（Phase 2）
```

**设计决策：AST 直接耦合会反转依赖图。**

- `EMathicaFormulaDisplayKit` 只依赖 `MathInputKit` 的**显示投影**（`FormulaDisplayNode` /
  `FormulaDisplayDocument`），不直接依赖 MathInput AST。若可编辑引擎直接遍历 MathInput
  AST，则 Core 包将反向依赖输入包，破坏现有分层；且编辑态需要展示投影（占位/光标/插入标记），
  这部分语义只存在于 `FormulaDisplayDocument`。
- 因此编辑盒树（EditableMathBox）**从显示文档映射**，与 Typesetting 管线（`FormulaTypesettingEngine`）
  的输入一致，两条管线天然可互相校验（Phase 2 可加几何对拍）。

**本阶段范围**：Box Model（任务 1）+ 映射（任务 2）+ 度量/布局（任务 3）+ 测试（任务 4）。
Cursor/Selection/Renderer 仅作架构设计（第 5、6 节），Phase 2 实现。

---

## 2. Box Model 定义

文件：`Sources/EMathicaFormulaDisplayCore/Editable/EditableMathBox.swift`、
`EditableCursorAnchor.swift`、`EditableLayoutStyle.swift`。

### 2.1 坐标约定：y-down（全引擎统一）

- 原点在**盒左上角**，y 轴**向下**为正（与 SwiftUI 一致）。
- `EditableBoxFrame { width, height, baselineY }`：`baselineY` = 盒顶（y=0）到基线的
  y-down 偏移。
- **教训引用**：展示管线早期采用 y-up 坐标系（CoreGraphics 默认），与 SwiftUI 交互坐标
  方向相反，产生镜像/翻转 bug；本引擎从第一行代码起显式声明 y-down，文档强制约定，
  禁止任何局部坐标系翻转。

### 2.2 类型表

| case | 职责 | frame | children | cursorAnchors |
|---|---|---|---|---|
| `symbolBox(EditableSymbolContent)` | 字符串 + role(symbol/number/operator/raw) + fontRole（本阶段 upright） | advanceWidth × (ascender+descender)，基线=ascender | `[]` | beforeStart(offset 0) / afterEnd(offset 文本长度) |
| `rowBox([EditableMathBox])` | 水平排列，逻辑序=视觉序，**显式 LTR** | 宽=Σ子宽+间距；高/基线=共同基线对齐（基线=max 子基线，高=基线以上+基线以下 max） | 子盒数组 | 每子盒锚点以索引为前缀（另含符号盒字符偏移） |
| `fractionBox(numerator, denominator)` | 分式 | 轴线定位分数线 ruleY=max(axisHeight, −contentTop)，高=分子顶到分母底，基线=ruleY | `[numerator, denominator]` | beforeStart / numerator(zone=.insideFractionNumerator, path [0,…]) / denominator(zone=.insideFractionDenominator, path [1,…]) / afterEnd |
| `radicalBox(radicand, degree?)` | 根式（degree 可空） | 根号字形宽+radicand 宽；覆盖线=ruleThickness+verticalGap；基线=radicand 基线 | `[radicand, degree?]` | beforeStart / radicand(zone=.insideRadicand, path [0,…]) / degree(zone=.onSuperscript, path [1,…]) / afterEnd |
| `scriptBox(base, subscript?, superscript?)` | 上/下标 | 基盒字号不变，脚本×scriptScale；宽=base+max(上/下标)宽；基线=基盒基线 | `[base, sub?, sup?]`（nil 过滤紧凑） | beforeStart / base(zone=.onBase, [0,…]) / sub(zone=.onSubscript, [1,…]) / sup(zone=.onSuperscript, [2,…]；无 sub 时 [1,…]) / afterEnd |
| `placeholderBox(EditablePlaceholderContent)` | emptyField / unsupported(描述) / insertionMarker | 固定占位宽高（比例×字号）；insertionMarker 零宽 | `[]` | insidePlaceholder |
| `cursorBox(EditableCursorToken)` | 零宽光标 token（保留自 FormulaDisplayCursorToken） | 零宽、高=行高 | `[]` | 不产出（由容器提供前后锚点） |

- `EditableMathBox` 为 `indirect enum` + 每 case 携带 `frame: EditableBoxFrame` 关联值：
  mapper 构建时 frame=`.zero`（未布局），布局引擎后序递归**返回填充 frame 的新树**
  （enum 不可变 ⇒ 新树语义，`EditableMathLayoutEngine.laidOut`）。
- `EditableBoxFrame` / 全部 content 类型：`Equatable, Sendable`，value semantics。
- `EditableLayoutStyle`：baseFontSize=22、scriptScale=0.7、interBoxSpacing=1.0、
  axisHeightRatio=0.25、fractionRuleThicknessRatio=0.06、fractionGapMinRatio=0.1、
  superscriptShiftUpRatio=0.45、subscriptShiftDownRatio=0.25、
  radicalRuleThicknessRatio=0.06、radicalVerticalGapRatio=0.08、
  placeholderWidthRatio=1.0、placeholderHeightRatio=1.1（字段 public 可调）。

---

## 3. AST/Document 映射

文件：`Sources/EMathicaFormulaDisplayCore/Editable/EditableMathTreeMapper.swift`。

### 3.1 支持子集（Phase X+9）

| FormulaDisplayNode case | → EditableMathBox | 说明 |
|---|---|---|
| `.sequence` | `rowBox`（保序） | 逻辑序=视觉序，显式 LTR |
| `.text(_:role:)` | `symbolBox`（role 透传 symbol/number/raw） | fontRole=upright |
| `.operatorSymbol` | `symbolBox(role: .operatorSymbol)` | |
| `.fraction` | `fractionBox` | |
| `.sqrt` | `radicalBox(degree: nil)` | |
| `.nthRoot(index, radicand)` | `radicalBox(degree: 映射 index)` | |
| `.superscript` / `.subscript` / `.scriptPair` | `scriptBox` | 含可空脚本 |
| `.placeholder` | `placeholderBox(.emptyField)` | 保留 token.id |
| `.cursor` | `cursorBox`（零宽） | 保留 token（供后续 cursor 设计） |
| `.insertionMarker` | `placeholderBox(.insertionMarker)` | 零宽；保留 `id.stableStringValue`，与 FormulaDisplayBridge insertion token 对接 |
| `.raw` | `symbolBox(role: .raw)` | 仅内容载体，非布局依据的字符串拼接 |

### 3.2 未支持 → placeholderBox（禁止字符串/Text fallback）

`function / matrix / cases / limit / largeOperator / integral / parentheses / brackets /
braces / absoluteValue / accent / parametric2D / parametric3D / piecewise / error`
→ `placeholderBox(.unsupported(kindDescription))`。

- **禁止字符串 fallback**（如把 matrix 拼成一行文本渲染）、**禁止用 `Text`/`AttributedString`
  渲染公式** —— 否则布局几何与真实排版分叉，且丢失结构语义；
- 暴露 `supportedKinds()`（13 个 case 名）与 `unsupportedKinds(from:)`（去重排序收集）
  供测试与 Phase 2 规划；架构文档声明 Phase 2 支持子集扩展（先做 parentheses/fraction
  嵌套优先级最高）。

---

## 4. SwiftMath 接入方式（Layout Core）

文件：`EditableMathMetricsProviding.swift`、`SwiftMathEditableMetricsProvider.swift`、
Vendor 层 `EMathicaMathTableMetrics.swift`（新增公开桥）。

### 4.1 SwiftMath 只提供 glyph / metrics / font，不管理编辑状态

- **字体资源**：`MathFont.xitsFont.ctFont(withSize:)`（SwiftMath `BundleManager` 注册/
  缓存 `mathFonts.bundle` 的 XITS Math，线程安全，`@unchecked Sendable`）。
- **字形度量**：CoreText `CTFontGetGlyphsForCharacters` + `CTFontGetAdvancesForGlyphs`
  （逐字形累加），与后续 Renderer 的 `CTLineDraw` 同源字体。
- **OpenType MATH 常量**：SwiftMath `MTFontMathTable`（`axisHeight` / `fractionRuleThickness` /
  `fractionNumeratorShiftUp` / `fractionDenominatorShiftDown` / `radicalRuleThickness` /
  `radicalVerticalGap`）。

### 4.2 实际源码核对结论（偏差记录）

- `MTFontMathTable`（`MathRender/MTFontMathTable.swift:43`）与 `MTFontMathTableV2`
  （`MathBundle/MTFontMathTableV2.swift:23`）均为 **internal**；`MTFontV2.mathTable`
  （`MathBundle/MTFontV2.swift:59`）亦为 internal —— Core 无法直接访问。
- 因此**新增** Vendor 层公开桥 `EMathicaMathTableMetrics.swift`（纯新增文件，**未修改
  任何现有 SwiftMath 源码**），按点值暴露上述常量；`MTFontMathTableV2.constantFromTable`
  对缺失键返回 `.zero`（`MTFontMathTableV2.swift:46-51`），故桥内 `positive(...)` 兜底：
  常量缺失/非正时按字体比例默认值（0.25em / 0.06em / 0.375em / 0.3em / 0.06em / 0.08em）。
- 同源校验测试：`provider.advanceWidth == CTFontGetAdvancesForGlyphs(MathFont.xitsFont.ctFont)`
  （同字体同 API）。

### 4.3 语义边界

- 本阶段符号一律 **upright**（不按 role 切换斜体/字体变体）；`EditableSymbolContent.fontRole`
  记录 mathVariant 意图，**math 斜体语义列入后续项**（XITS 有 math italic 字形，Phase 2 按
  role 选择字体变体并加入 italic correction）。
- Layout Core = 纯布局（box in → box out），无 UI、无状态、无绘制；Renderer 与
  Cursor 层单独设计（第 5、6 节）。

---

## 5. 后续 Cursor 设计

文件：`EditableCursorAnchor.swift`（本阶段已落地结构）。

- `EditableCursorAnchor { boxPath: [Int], zone: EditableCursorZone, offset: Int? }`：
  - `boxPath`：沿 `children` 索引的路径（根 `[]`）；
  - `zone`：`beforeStart / afterEnd / insideFractionNumerator / insideFractionDenominator /
    insideRadicand / onBase / onSuperscript / onSubscript / insidePlaceholder`；
  - `offset`：符号盒内字符偏移（仅 symbolBox 锚点非 nil）。
- 每盒产出规则见 2.2 表；fractionBox 示例 = 4 组锚点（before/after + 分子/分母内部）。
- Phase 2：
  - 点击 → 命中盒树（按 y-down frame 与基线求最近锚点）→ 生成 `boxPath+zone+offset`；
  - 编辑态 selection = 两个锚点之间的盒/字符区间投影（与 `FormulaCursorState` 对齐）；
  - 与 `FormulaDisplayBridge` 的 insertion token 对接：`.insertionMarker` 盒已保留
    `stableStringValue`，cursor/selection 变更可写回显示文档。

---

## 6. 后续 Renderer 设计

- 盒树 → 绘制：逐盒递归，`CTLineDraw`（符号/占位文本）与矢量路径（分数线/根号覆盖线）
  混合；**单路径**绘制顺序 = 前序遍历（先父后子，与布局同序遍历，避免重复计算变换）。
- 显式 LTR：所有多字符串使用与 Typesetting 管线相同的 LTR 属性集
  （`kCTWritingDirectionAttributeName` + 段落 baseWritingDirection=LTR，吸取根因 2 教训）。
- 光标/选区以 boxPath 定位绘制（零宽光标 = 竖线，选区 = 盒区间高亮）。
- 本阶段**不实现 Renderer**（仅设计）；渲染几何以 `EditableBoxFrame` 为唯一事实源，
  禁止 Renderer 自行重算度量。

---

## 7. 与现有 Typesetting 管线关系

- **并存**：现有展示管线（FormulaLayoutPlan / Typesetting / FormulaEditorView）不动；
  本引擎为"可编辑渲染"方向的新基础，二者共享同一输入（FormulaDisplayDocument）与同一
  字体源（XITS Math）。
- **未来统一方向**：可编辑渲染成熟后（Phase 2+），几何可做与 Typesetting 管线的
  **对拍测试**（同类公式两种几何差异审计），逐步收敛为单一渲染后端；在此之前的
  FormulaEditorView 为 **legacy**（保留，不迁移）。
- 明确边界：本阶段不写回、不替换、不 shadow 现有路径。

---

## 8. 边界与禁止项

- 不改 MathInput AST（MathInputKit）；不改 Keyboard；
- 不删除/修改现有 FormulaDisplay / Typesetting / FormulaEditorView 渲染路径；
- 不用 `Text` / `AttributedString` 渲染公式（布局与渲染同源，禁止文本兜底）；
- 不生成公式图片作为编辑方案；
- 不新增 Package；不给 Package.swift 加包外依赖（Vendor 桥为同包新增文件，零依赖变更）；
- 不修改其它包。

---

## 9. 验证结果与遗留风险

**验证**：`swift build --disable-sandbox` 通过（仅 1 条既有 `#TemporaryPointers` 警告，
位于 `FormulaCoreTextMetricsProvider.swift:90`，非本次改动）；
`swift test --disable-sandbox`：**290 tests / 0 failures**（281 基线 + 9 新增
`EditableMathBoxTests`）。

**遗留风险**：
1. `MTFontMathTable` 为 Vendor internal → 依赖新增公开桥 `EMathicaMathTableMetrics`；
   若未来 SwiftMath 升级改变常量来源，桥是唯一改动点；
2. math 斜体语义未实现（本阶段 upright + fontRole 记录），Phase 2 需按 role 切换
   XITS math italic 并引入 italic correction（影响 `x²` 等脚本间距）；
3. 分式/根式采用显示样式简化（分子分母同字号、根号未做可伸缩字形/装配），与 TeX
   text style 行为不同；`superscriptShiftUpRatio` 等为样式比例，未取自 math table
   （SuperscriptShiftUp 未入协议，列为 Phase 2）；
4. `advanceWidth` 按 UTF-16 code unit 逐字形，BMP 之外代理对退化为 notdef 宽度
   （与展示管线 `FormulaCoreTextMetricsProvider` 已知限制一致）；
5. rowBox 间距为统一值 `interBoxSpacing`，未按角色（二元运算符薄空格）细化。
