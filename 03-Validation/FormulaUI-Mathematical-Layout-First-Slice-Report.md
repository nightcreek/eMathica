# FormulaUI 数学布局与模板排版首片报告

日期：2026-10-14  
范围：FormulaUI 既有 LayoutPlan 中的可组合二维模板排版；未修改 Formula AST、序列化模型、MathKeyboard、CAS 或 Package 依赖。

## 当前基线

Formula 保持数学结构、branch identity 和 canonical FormulaPosition 的所有权。FormulaUI 的 LayoutPlan 消费 Formula 分支与合法位置，统一承载测量、放置、caret stop、结构区域、绘制 fragments 和 hit geometry。现有固定/真实字体度量已提供 shaped glyph、advance、ink bounds、math axis、fraction gaps、script scale/shift 和受限 radical 信息；Apple CoreText/CoreGraphics adapter 位于 FormulaUIApple。此前多数模板虽有 Formula 分支，却将主要内容水平拼接，矩阵也缺少按内容高度调整的分隔符。

这次采用 LayoutPlan 内部私有的组合放置方式：按水平偏移与相对父基线放置已测量片段，再由 placement bounds 合成整体布局范围。模板分支身份不变，caret、selection、hit test 与 renderer 继续消费同一份 LayoutPlan 几何。没有引入第二棵 Formula 树或新的通用排版引擎。

## 本轮布局覆盖

| 模板族 | 本轮结果 | 仍有限制 |
|---|---|---|
| Matrix / 括号矩阵 | 行列单元格保持分支与行列位置；分隔符依内容高度放大 | 统一缩放现有 glyph，不是 OpenType MATH delimiter variants/assembly |
| 幂与组合上下标 | 指数高于底数；直接嵌套的上/下标共用右侧脚标列 | 更复杂多层脚标组合与 TeX 风格间距仍需扩展验证 |
| 带底对数、二项式 | 底数落在基线下；二项式上下分支堆叠并包围括号 | 目前使用简化基线/间距策略 |
| 根式模板 | indexed/cube root 具备根指数、被开方内容与横线的二维放置 | 普通 squareRoot 仍受 provider 单字形高度限制；根号 glyph 没有通用 assembly |
| 分段函数 | value/condition 成对成行并对齐，左 brace 随总高度放大 | brace 为缩放 glyph，不是数学字体伸展部件 |
| 积分、求和、乘积 | 上下限分层；变量、被积/求和表达式和微分项按当前模板契约放置 | 算子体量及不同数学字体的 MATH 参数仍未做跨字体校准 |
| 导数、极限 | 导数分子/分母二维排列并带数学轴规则；lim 的趋近分支置于算子下 | 尚无完整 TeX spacing、复杂趋近语法或多行折行策略 |
| 其他模板 | 仍可显示，保持原有紧凑水平组合 | 向量、参数化、集合构造、量词、gradient 等不是本轮二维升级目标 |

## 身份、编辑与持久化边界

没有修改 `/02-Packages/Formula/Sources/Formula/Formula.swift` 或其编码/解码实现。因此 Formula case、分支顺序、FormulaPosition 路径和持久化结构没有因布局而改变。新增几何测试比较模板逻辑位置与 caret stop，并检查嵌套脚标、上下限、矩阵行列和分段行的相对布局。布局只是 Formula 结构的投影，不把屏幕坐标序列化为数学事实。

本轮修复范围只含由新增放置引起的 caret geometry 一致性；没有发现并处理更广泛的上下导航、selection policy、模板删除或撤销行为变化。那些交互问题仍由 Formula/FormulaUI 编辑契约负责，未扩展为本轮新目标。

## 真实字体截图

使用本机 STIX Two Math，通过 CoreText 度量与 CoreGraphics offscreen renderer 生成：

- [矩阵](FormulaUI-Mathematical-Layout-Screenshots/eMathica-formula-layout-matrix.png)
- [分段函数](FormulaUI-Mathematical-Layout-Screenshots/eMathica-formula-layout-piecewise.png)
- [带上下限求和](FormulaUI-Mathematical-Layout-Screenshots/eMathica-formula-layout-bounded-sum.png)
- [导数](FormulaUI-Mathematical-Layout-Screenshots/eMathica-formula-layout-derivative.png)
- [带底对数](FormulaUI-Mathematical-Layout-Screenshots/eMathica-formula-layout-log-base.png)
- [带指数根式](FormulaUI-Mathematical-Layout-Screenshots/eMathica-formula-layout-indexed-root.png)
- [极限](FormulaUI-Mathematical-Layout-Screenshots/eMathica-formula-layout-limit.png)
- [带上下限积分](FormulaUI-Mathematical-Layout-Screenshots/eMathica-formula-layout-bounded-integral.png)

这些是固定测试 fixture 的离屏渲染证据，不是实际 macOS 产品窗口截图，也不证明不同窗口尺寸、字体 fallback 或其他 Apple 平台的视觉验收。本轮没有启动测试用 eMathica App。

## 验证结果

- `swift test --package-path 02-Packages/FormulaUI`：通过，43 个 FormulaUI core Swift Testing 用例与 9 个 FormulaUIApple/CoreText 用例。
- `swift test --package-path 02-Packages/Formula`：通过，65 个测试。
- `swift test --package-path 02-Packages/MathKeyboard`：通过，14 个测试。
- 新增 FormulaUI core 测试覆盖二维模板放置和 branch geometry；Apple 测试覆盖真实 STIX Two Math 度量、离屏绘制与 Formula 位置/caret stop 对齐。
- `python3 03-Validation/scripts/validate_design_set.py`：通过；26 个 Packages、68 条允许依赖边、DAG 无环、944 个本地 Markdown 链接有效。

## 未完成与风险

1. 普通根式仍无法保证超出单字形能力后的符号伸展；索引/立方根横线组合不是完整 radical assembly。
2. 矩阵分隔符、分段 brace 等使用缩放 glyph，不保证各字体的视觉粗细与光学比例。
3. 大部分未列出的模板仍为紧凑水平布局；目标“逐步升级”并不等于全部模板二维化。
4. 尚未验证真实产品 View 下的动态字号、换行、bidi、触摸命中、辅助功能和跨平台一致性。
5. 复杂嵌套公式的极端尺寸、深层递归和性能边界需要后续针对性测试。

## 建议后续

先以真实产品窗口验证上述截图代表的结构和 caret 命中，再单独评估可复用的 MATH delimiter/radical assembly；随后扩展其余模板族及换行策略。selection、上下导航、结构删除/撤销应作为独立交互纵切处理，避免把排版几何与编辑策略混为一谈。
