# F4 Visual Comparison

统一渲染路径：

- 引擎：临时 SwiftMath 副本 `/tmp/SwiftMath-vendoring-audit`
- 基础 commit：`1d2c90827e9c3908269d810d055fb03b7da5fd53`
- 本轮仅在 `/tmp` 替换字体资源并重生成 `plist`
- 样张生成器：
  - `/tmp/emathica-font-evaluation/render-harness/Package.swift`
  - `/tmp/emathica-font-evaluation/render-harness/Sources/MathFontRenderHarness/main.swift`

输出目录：

- `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-10-MathFontEvaluation/Samples`

## 样张文件

- `FontComparison_Standard.png`
- `FontComparison_Algebra.png`
- `FontComparison_Matrix.png`
- `FontComparison_CasesAligned.png`
- `FontComparison_AlphabetStyles.png`
- `FontComparison_NotebookResult.png`
- `MathFontComparison.pdf`
- `render-log.json`

## 统一现实

1. 三种字体都能在同一条 SwiftMath 渲染链路下完成基础公式、cases、aligned、矩阵、Notebook 结果场景的可视渲染。
2. `\mathscr` 在三种字体上全部失败，失败点一致，且 `render-log.json` 明确报 `ParseError (2): Invalid command \mathscr`。
3. 因此该失败属于 SwiftMath 当前 LaTeX 命令支持边界，不属于某一字体字形缺失。

## 样张级评价

### XITS Math

| 维度 | 评价 | 证据 |
| --- | --- | --- |
| 常规公式清晰度 | 优秀 | `FontComparison_Standard.png` 中分数、根号、求和、积分最平衡 |
| 密集对象区适用性 | 优秀 | `FontComparison_Matrix.png` 的 4x4 矩阵最稳，字宽和括号比例自然 |
| 分数和根号质量 | 优秀 | 分数横线厚度和根号转折最稳定 |
| 矩阵质量 | 优秀 | 行列距、括号与中括号外形最接近“标准教科书数学排版” |
| 小字号表现 | 良好 | 比 Euler 和 Asana 更稳，但观感偏传统 |
| 是否过于传统或沉重 | 一般 | 不难看，但艺术性最弱，默认 UI 会偏学术与正式 |

### Euler Math

| 维度 | 评价 | 证据 |
| --- | --- | --- |
| 手写感 | 优秀 | `FontComparison_NotebookResult.png` 中结果项最有“老师手写批注”质感 |
| 结果可读性 | 良好 | 短结果如 `x^2 + C` 很清楚；长式子比 XITS 更松散 |
| 与用户笔迹混排潜力 | 良好 | 倾斜和笔画节奏适合放在 Notebook 自动结果区 |
| 数字和运算符表现 | 一般 | 数字与运算符偏个性化，做常规 UI 默认字体会显得不够中性 |
| 长公式适用性 | 一般 | `FontComparison_Standard.png` 和 `FontComparison_Matrix.png` 中长式子可读，但不如 XITS 稳 |
| 适合“系统自动结果”而不是常规 UI | 优秀 | 正适合小段结果、推导结论、手写气质补充，而非主显示字体 |

### Asana Math

| 维度 | 评价 | 证据 |
| --- | --- | --- |
| 装饰性 | 优秀 | `FontComparison_AlphabetStyles.png` 中 `\mathcal{F}` 最有风格 |
| 花体字母表现 | 优秀 | `\mathcal` 效果明显强于 XITS 和 Euler |
| 矩阵和长公式可读性 | 一般 | `FontComparison_Matrix.png` 中括号和字形更有性格，但长矩阵稍显飘 |
| 标题和海报场景 | 良好 | 适合做“艺术公式显示”或特色标题 |
| 是否适合整条公式 | 一般 | 短式子很好看，长式子和大积分会显得太有存在感 |
| 是否更适合局部装饰而非默认字体 | 优秀 | 适合专门编辑器或艺术展示，不适合全局默认数学 UI |

## Notebook 混排结论

样张：

- `FontComparison_NotebookResult.png`

观察：

1. `XITS Input + Euler Result` 的基线肉眼上可接受，没有出现明显上下漂移。
2. Euler 结果区确实比 XITS 更像“系统在手写笔记旁补写了一条答案”。
3. 这种混排更适合短结果：
   - `x^2 + C`
   - `0`
   - `2\pi`
   - `\frac{1}{2}`
4. 若结果区变成长矩阵或长积分推导，Euler 的个性会过强，建议回退到 XITS 或只在结果摘要用 Euler。

## 解析器边界

`render-log.json` 显示：

- `\mathcal{F}`：成功
- `\mathscr{L}`：失败
- `\mathfrak{g}`：成功
- `\mathbb{R}`：成功
- `\mathbf{A}`：成功

因此当前边界是：

- 字体本身可承载多种数学字母样式
- 但 SwiftMath 当前命令支持尚未覆盖 `\mathscr`

这意味着正式集成期如果需要 script alphabet，不能把问题归咎于字体选择，应该在渲染引擎支持层处理。
