# FormulaUI 数学字体伸展与排版质量报告

日期：2026-10-14  
状态：**assembly 方向错误已修复；package/build 通过；产品窗口验证部分通过**

历史状态说明：本报告原先记录的 `cases` 窗口验收失败/未确认，是该次旧构建的历史快照。2026-10-14 后续在当前 MathKeyboard Debug App 中已实际插入并编辑两行 cases，完成条件/值分支导航、嵌套分数输入和 Undo/Redo。该新证据仍是代表性首片验收，不代表所有 cases 变体、字号或屏幕交互均通过。详见 [MathKeyboard 全键位结构化输入覆盖报告](MathKeyboard-Structured-Input-Coverage.md)。

## 范围

在既有 FormulaUI `LayoutPlan`、字体 provider 和 CoreGraphics renderer 内增加垂直 OpenType MATH stretch。未修改 Formula AST、FormulaPosition、序列化结构、CAS、MathKeyboard、package 依赖或布局架构。本轮主要检查高矩阵/分段内容分隔符、根号和嵌套结构。

## 旧版算法与 OpenType MATH

旧版 iOS/iPadOS `FormulaDisplay` 的 `StretchyGlyphResolver` 使用两步策略：先选择满足最小高度的 MATH variant；没有合适 variant 时再用 assembly parts 和 extender 拼接。旧版还通过字体 MATH metrics adapter 读取字体数据。本实现复用了这个算法次序和连接器约束思路，没有搬入旧版 UI/显示对象模型，也没有将任何 STIX 参数写死为通用值。

字体数据依据 OpenType MATH 的 `MathVariants`、`MathGlyphConstruction`、`GlyphAssembly` 与 `MinConnectorOverlap` 语义处理。Apple CoreText 的 `CTFontCopyTable` 用于读取字体表数据。依据：[OpenType MATH table](https://learn.microsoft.com/en-us/typography/opentype/spec/math)、[Apple CTFontCopyTable](https://developer.apple.com/documentation/coretext/ctfontcopytable%28_%3A_%3A%3A%29?language=objc)。

## 实现

- 平台无关 shaping contract 新增可选垂直 stretch 结果：construction 类型、所需高度、extent、满足状态和有字体身份的 glyph pieces。未实现 MATH 能力的 provider 默认返回 `nil`。
- CoreText provider 为主字体和实际 fallback font 分别缓存/解析 MATH 数据，读取垂直 variants/assemblies。先取满足高度的最小 variant；否则按每个 assembly part 的 full advance、相邻 connector capacity、字体 `MinConnectorOverlap` 和 extender 重复数计算可行 assembly。重复次数有上限，避免恶意/极端字体数据造成无界工作。
- groups、matrix、parenthesized matrix、binomial 和 piecewise 的分隔符使用 Plan-owned variant/assembly pieces。indexed/cube root 使用同一 stretch provider，radicand 上方横线仍由 LayoutPlan 的数学几何绘制。
- CoreGraphics renderer 只消费 Plan 中的 glyph pieces 和 rule；不在绘制阶段重新测量或重新选择字体结构。caret、selection、hit-test 和绘制仍来自同一个 LayoutPlan。
- 字体没有合用 MATH stretch 数据时，普通 delimiter 保留原 glyph、scale=1，并记录 fallback diagnostic；不将 glyph 拉宽/拉高冒充 stretch。根号 fallback 仍是明确的受限 single-glyph capability。

## 字体与截图证据

所有截图由本机 STIX Two Math / Helvetica 真实字体和 CoreText/CoreGraphics offscreen path 生成。伸展结果保持 glyph 轮廓比例；radical vinculum 是独立规则几何。

**高矩阵（STIX Two Math）**

![STIX Two Math 高矩阵伸展](FormulaUI-Math-Stretch-Screenshots/stix-two-math-tall-matrix-detail.png)

**分段函数大括号（STIX Two Math）**

![STIX Two Math 分段函数大括号伸展](FormulaUI-Math-Stretch-Screenshots/stix-two-math-piecewise-brace-detail.png)

**复杂带分数根式（STIX Two Math）**

![STIX Two Math indexed root](FormulaUI-Math-Stretch-Screenshots/stix-two-math-indexed-root-detail.png)

**无 MATH stretch 字体 fallback 与伸展字体对比**

![STIX variant 与 Helvetica 无 MATH fallback 对比](FormulaUI-Math-Stretch-Screenshots/math-variant-vs-no-math-fallback.png)

截图目录还包含 cube root、原尺寸矩阵/分段/根式，以及 fallback 单独图：[FormulaUI-Math-Stretch-Screenshots](FormulaUI-Math-Stretch-Screenshots/)。

### Assembly 接缝调查与修正

原实现把 LayoutPlan 的 y 坐标按向上坐标处理：OpenType 垂直 assembly 列表中的第一个部件（底部部件）被放到上边，后续部件向下堆叠。LayoutPlan/renderer 则使用 y-down 几何。这是矩阵括号和 piecewise brace 接缝方向异常的首要根因，不是 `CTFontDrawGlyphs` 对 glyph 做了裁剪。

修复后，首个部件放在较大的 y（底部），后续部件向较小的 y 放置；相邻偏移仍由 `fullAdvance - overlap` 累积。Overlap 继续受两端 connector 长度最小值和字体 `MinConnectorOverlap` 限制，没有增大 connector overlap 来掩盖接缝。部件字体和尺寸保持原值；renderer 仍在同一 Plan 坐标中绘制各 glyph，没有对部件单独裁剪。

用相同的嵌套分数矩阵、相同的两行 piecewise 公式重跑修复前后截图。反向装配导致的拓扑/接头方向问题已消失；STIX assembly 仍能看到少量短的水平连接过渡。它们出现在 glyph part 的接头轮廓处，且不是独立的渲染裁剪缝。现有证据把剩余观感归为字体部件轮廓与连接器重叠形成的可见轮廓变化；尚不能排除目标像素尺寸下的光栅化加重了短接头的可见度。没有对字体轮廓或 connector 数值做未经字体数据支持的修补。

修正后的截图：

| 高矩阵修正前 | 高矩阵修正后 |
|---|---|
| ![修正前](FormulaUI-Math-Stretch-Screenshots/matrix-before-bottom-top-fix.png) | ![修正后](FormulaUI-Math-Stretch-Screenshots/matrix-after-bottom-top-fix.png) |

| 分段函数修正前 | 分段函数修正后 |
|---|---|
| ![修正前](FormulaUI-Math-Stretch-Screenshots/piecewise-before-bottom-top-fix.png) | ![修正后](FormulaUI-Math-Stretch-Screenshots/piecewise-after-bottom-top-fix.png) |

上表图片来自相同公式 fixture 的裁切图；图片画布裁切尺寸不同，不用于像素差分。多字号截图用于检查伸展随字号/目标高度的变化：

| STIX Two Math字号 | 目标矩阵行数 | 矩阵截图 | indexed root 截图 | 观察 |
|---:|---:|---|---|---|
| 14 pt | 2 | ![14pt matrix](FormulaUI-Math-Stretch-Screenshots/stix-matrix-14pt-2rows.png) | ![14pt root](FormulaUI-Math-Stretch-Screenshots/stix-root-14pt.png) | 小字号、较低 assembly；指数位于根号左上，根式横线覆盖被开方分数。 |
| 20 pt | 4 | ![20pt matrix](FormulaUI-Math-Stretch-Screenshots/stix-matrix-20pt-4rows.png) | ![20pt root](FormulaUI-Math-Stretch-Screenshots/stix-root-20pt.png) | 中字号多行矩阵；根指数、分数与横线间距保持可辨。 |
| 32 pt | 6 | ![32pt matrix](FormulaUI-Math-Stretch-Screenshots/stix-matrix-32pt-6rows.png) | ![32pt root](FormulaUI-Math-Stretch-Screenshots/stix-root-32pt.png) | 大字号/高目标矩阵；伸展继续使用 assembly，未把基础 glyph 非均匀拉伸。 |

一轮受控实验曾把每个 part 的 glyph origin 直接对齐 advance 位置。该做法使 indexed root 的根号笔画与独立 vinculum 明显错位，说明 root 组件还需要以其 radicand baseline/ascent/descent 居中；因此已撤回该实验，保留 glyph ink-center 与 assembly extent 对齐的现行方式。该实验没有进入最终实现。

## 编辑几何和数据保持

新增 pieces 仅影响绘制片段，不改变源 Formula 节点、分支顺序或 FormulaPosition。测试断言矩阵/cases 的 caret positions 与 Formula canonical logical positions 一致，伸展 glyph 片段仍由 Plan 输出。序列化结构未改，故不需要格式迁移；本轮未新增持久化字段。

## 验证结果（伸展修复轮次历史快照）

以下计数和 App 路径记录属于本报告原始的伸展修复验收轮次，不是 2026-10-14 MathKeyboard 全键位验收的最新测试结果；最新键盘/Formula/FormulaUI 计数见 [MathKeyboard 全键位结构化输入覆盖报告](MathKeyboard-Structured-Input-Coverage.md)。

| 验证 | 结果 |
|---|---|
| FormulaUI package（core） | 43 tests passed |
| FormulaUI Apple/CoreText tests | 13 tests passed，包括 STIX variants/assembly、bottom-to-top 放置、3 组字号/目标高度截图几何和 Helvetica 明确 fallback |
| Formula package | 65 tests passed |
| MathKeyboard package | 14 tests passed；存在一条既有 `MathKeyboardFormulaKeycap.swift:162` unreachable default warning |
| macOS eMathica Debug App | `xcodebuild` `BUILD SUCCEEDED` |
| 真实 App 窗口（本报告当时的历史记录） | 当时的构建中尝试用 `cases` 键插入分段模板，预览没有稳定显示，故当时记为未通过/未确认。此后已在 2026-10-14 当前 Debug App 以正式键盘完成 cases 两行结构、条件/值分支导航、嵌套分数和 Undo/Redo；本报告早先的失败记录不再代表当前窗口状态。当前验证范围和限制见 [MathKeyboard 全键位结构化输入覆盖报告](MathKeyboard-Structured-Input-Coverage.md)。矩阵人工拖选、全目录键位窗口操作和屏幕级 selection 几何仍未宣称通过。 |

App 使用当前构建产物 `/private/tmp/eMathica-formula-derived/Build/Products/Debug/eMathica.app`。本轮通过系统菜单执行 Quit。桌面工具的应用库存仍报告有两个同 bundle identifier 的 eMathica app entry，因此无法从该库存确认所有相关进程均已退出；没有继续退出另一个可能属于用户的实例。

## 限制与后续风险

1. 实测字体只覆盖 STIX Two Math 与一个没有 MATH stretch data 的 fallback 字体；其他字体、字体版本、字号和 fallback run 仍需覆盖。
2. STIX assembly 在修正后仍可见少量 connector 轮廓过渡；不同 CoreText raster scale 可能改变其显著程度。当前没有证据支持修改 STIX 字体数据，也没有做 pixel-snap 或自绘轮廓修补。
3. 本轮只实现垂直伸展，尚无水平 stretchy operator、斜向组装、stretchy accent 或 TeX 风格 extensible arrow。
4. 没有 MATH 表的字体不能自动合成笔画完整且比例合理的 delimiter；当前选择保留原 glyph 并给出 diagnostic，极高内容仍可能包围不足。
5. 本报告首次验收时未能确认 cases 模板；2026-10-14 后续当前 Debug App 已通过代表性 cases 输入/编辑窗口验证。逐个 cases 变体、其他模板的完整窗口交互仍未验证，详见 [MathKeyboard 全键位结构化输入覆盖报告](MathKeyboard-Structured-Input-Coverage.md)。
6. 未验证所有 renderer（iOS/iPadOS）及不同动态字体/缩放环境，也未做正式 pixel-snapshot threshold。

## 相关代码与设计

- [Shaping.swift](../02-Packages/FormulaUI/Sources/FormulaUI/Shaping.swift)
- [CoreTextFormulaLayoutMetrics.swift](../02-Packages/FormulaUI/Sources/FormulaUIApple/CoreTextFormulaLayoutMetrics.swift)
- [LayoutPlan.swift](../02-Packages/FormulaUI/Sources/FormulaUI/LayoutPlan.swift)
- [CoreGraphicsFormulaRenderer.swift](../02-Packages/FormulaUI/Sources/FormulaUIApple/CoreGraphicsFormulaRenderer.swift)
- [FormulaUI Design](../02-Packages/FormulaUI/Design.md) §17.9.1
