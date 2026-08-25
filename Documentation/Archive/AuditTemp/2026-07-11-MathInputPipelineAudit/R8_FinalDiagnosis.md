# R8 Final Diagnosis

## 1. 根因分类

### A. MathInput 问题

结论：`局部存在，但不是当前公式结构错乱的首要根因`

证据：

- 编辑态 AST 是结构化的：`MathNode + TemplateNode`
- 软件键盘和硬件键盘最终都进入同一个 `InputController.handle`
- 但两种输入方式的结构意图覆盖不同，尤其括号/分数/根号等模板快捷能力不一致

判断：

- “键盘行为不一致”确实属于 MathInput 边界问题
- “基础上标/根号/分数布局错乱”目前不像是 MathInput AST 直接生成错误结构

### B. AST 问题

结论：`当前证据偏弱`

证据：

- `MathNode` 本身对 fraction / sqrt / superscript / parentheses 都是结构化表达
- cursor 也不写进 AST

判断：

- AST 不是本轮最强嫌疑源

### C. Bridge / Projection 问题

结论：`高优先级，高可信根因`

证据：

- `MathFormulaProjection` 仅完整支持部分模板；大量模板降级为 `rawLatex`
- `FormulaDisplayBridge` 只处理部分 `MathTemplateKind`
- cursor 通过 bridge 注入 display node，并最终可能被序列化成 `\cursor{}`

判断：

- 这是当前最明显的结构信息损失点
- 也是“输入预览和对象区结果不一致”的最合理上游根因之一

### D. FormulaDisplay 问题

结论：`高优先级，较高可信`

证据：

- 即使已经拿到 `FormulaDisplayDocument`，legacy / SwiftMath 路径仍会再字符串化
- `FormulaDisplayDocumentSerializer` 把 cursor 转成 `\cursor{}`
- legacy core renderer 以 `FormulaDisplayMarkup` 为输入

判断：

- FormulaDisplay 公开边界看似独立，但内部仍大量依赖字符串
- 这使 display model 的结构优势被部分抵消

### E. SwiftMath adapter 问题

结论：`中高优先级，但当前证据不如 Projection/Boundary 直接`

证据：

- SwiftMath 现实输入是 LaTeX 字符串
- 若基础结构在 `document` 中正确、在 serializer 中也正确，布局错误仍可能出在 adapter / typesetting

判断：

- 对基础结构重叠、radical/fraction metrics 异常，SwiftMath adapter 仍是嫌疑点
- 但它不是本轮最早发生的信息丢失点

### F. SwiftUI layout 问题

结论：`中优先级，Editor Preview 特有风险`

证据：

- `FormulaEditingDisplayView` 使用 `ZStack` 同时叠加 `FormulaDisplayPreviewView` 和近透明 `FormulaEditorView`
- 两层采用不同布局系统

判断：

- 它更像放大器，不一定是根因
- 但足以造成“看起来重叠/点击不准/尺寸不齐”

## 2. 优先级排序

| 问题 | 严重程度 | 归类 | 建议 |
|---|---|---|---|
| `MathFormulaProjection` 对多类模板降级为 `rawLatex` | 高 | Bridge / Projection | 先补结构覆盖 |
| `FormulaDisplayDocument` 进入 renderer 前再次字符串化 | 高 | FormulaDisplay boundary | 收紧 document 边界 |
| cursor 在 display serializer 中转成 `\cursor{}`，fallback 存在泄漏风险 | 高 | Bridge / FormulaDisplay | 分离可见 fallback 与 cursor-bearing markup |
| Editor Preview 双层布局模型不一致 | 高 | SwiftUI layout | 校准可见层与命中层尺寸模型 |
| 硬件键盘与内置键盘模板能力不一致 | 中 | MathInput | 统一输入意图层 |
| 未发现 Workspace 主路径接入 LaTeX paste | 中 | Input normalization | 若需要该能力，应显式接入并审计 |
| 历史字符串工具 `FormulaPreviewFormatter` 仍存在 | 低 | Legacy path | 标记废弃或清理调用面 |

## 3. 最终判断

### 当前最可能的根因组合

不是单一问题，而是组合问题：

1. `MathInput AST` 本身基本正确
2. `MathFormulaProjection / FormulaDisplayBridge` 对模板覆盖不完整，导致结构在进入显示层前已经降级
3. `FormulaDisplay` 内部仍把 document 序列化回字符串
4. `Editor Preview` 叠加了一层与可见 renderer 不同模型的 `FormulaEditorView`

### 对用户原始问题的直接回答

> “公式显示错误到底是因为输入系统生成了错误结构，还是因为 FormulaDisplay 渲染错误？”

当前代码证据支持的结论是：

- **不是以 AST 错结构为主。**
- **更像是 `Projection / Bridge / FormulaDisplay boundary` 的组合问题。**
- 对基础结构布局异常，`SwiftMath adapter` 和 `Editor Preview` 双层布局仍需一起看，但最先发生结构退化的是 projection/bridge。

## 4. 修改路线建议

本轮只给路线，不实施。

### Step 1

先补全 `MathFormulaProjection` 与 `FormulaDisplayBridge` 的模板覆盖，减少 `rawLatex` 降级面。

目标：

- nthRoot
- subscriptSuperscript
- matrix
- cases / piecewise 通用行数
- integral / sum / product / limit

### Step 2

收紧 FormulaDisplay 边界，减少 `Document -> String -> Parse` 回转。

最低目标：

- Editor Preview / ObjectPanel / Inspector 的主路径都以 `FormulaDisplayDocument` 为 authoritative input
- fallback 不再消费可能含 `\cursor{}` 的 display markup

### Step 3

把 Editor Preview 的可见层和命中层几何模型对齐。

最低目标：

- `FormulaDisplayPreviewView` 与 `FormulaEditorView` 共享一致的 baseline/height 假设
- 明确 cursor anchor 来源，只允许 overlay 使用 display geometry

## 5. 是否可以进入修复阶段

可以。

原因：

- 当前已经能清楚区分：
  - AST 层大体正确
  - 高风险断点在 projection / bridge / display boundary
- 下一轮修复不应再从“重做输入系统”开始，而应优先修 `Projection -> Document -> Renderer` 这段链路
