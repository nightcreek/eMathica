# FormulaUI Real Metrics Contract Probe

> 历史基线报告：本文记录 shaping/MATH 契约首片之前的 probe 结论。2026-10-09 的实现与新测量见[FormulaUI Shaping & Math Metrics First Slice](FormulaUI-Shaping-and-Math-Metrics-First-Slice-Report.md)，其数据 supersede 本文的“当前状态”判断和性能结论；本文保留原始 before 数据以便对照。

状态（基线）：**PROBE COMPLETE / 当时 `REAL_METRICS_CONTRACT_VALIDATED_FOR_FIRST_RENDER` 未达到。**

## 1. 范围与方法

Probe package 位于 [`FormulaUI-Real-Metrics-Probe`](FormulaUI-Real-Metrics-Probe/README.md)。其 test target 直接依赖 Formula 和 FormulaUI，并使用 CoreText/CoreGraphics/Foundation；实际依赖图只有 `probe → FormulaUI → Formula` 及 `probe → Formula`。CoreText/CoreGraphics 没有进入 FormulaUI 或 Formula 源码。

真实文字度量使用 CoreText `CTLine`。每个样本记录 glyph count、glyph advance、typographic ascent/descent/leading、ink bounds、glyph 对应 UTF-16 string index、run font、逐 Unicode scalar 的 prefix offsets。Real metrics adapter 仅在测试 target 实现 `FormulaLayoutMetrics`，不包含缓存。性能分解读取 FormulaUI 已有的 test-only performance instrumentation；对照 metrics 转发到真实 `FixedLayoutMetrics`。

性能每组取 Release build 多次样本中位数：通常 5 次，wide 5,000 取 3 次。shape time 是 `glyphAdvance` 中 CoreText line 创建和测量的累计时间；此值会包含当前 adapter 每次请求重新 shaping 的代价。报告不外推到有缓存或批量 shaping 的生产字体后端。

## 2. 字体及可复现性

| 项目 | 实测值 |
|---|---|
| 数学字体 | `/System/Library/Fonts/Supplemental/STIXTwoMath.otf`（引用系统现有字体，未复制） |
| PostScript name | `STIXTwoMath-Regular` |
| Font version | `Version 2.13 b171` |
| 测试字号 / units per em | 20 pt / 1,000 |
| OpenType MATH | 存在；`MathVariants` offset 非零 |
| 被测文本 fallback | 未发生；每个实际 run 都使用请求字体 |
| 主机 | macOS 27.2（Build 26B5091g），Apple Swift 6.4，arm64e |

另用系统 `STIXTwoText`、`TimesNewRomanPSMT`、`Georgia` 检查 text shaping。不同 macOS 字体版本、fallback 栈与 shaping 结果不由本机数据推断；报告只对以上环境和版本负责。

## 3. 真实 shaping 结果

下列 advance / offset 单位均为 20 pt 下的 point。cluster 列是 CoreText glyph 对应的 UTF-16 string index；prefix 列是从 string index 取得的 caret offset。

| 文本 | glyph 数 | 总 advance | glyph cluster 起点 | prefix offsets | 观察 |
|---|---:|---:|---|---|---|
| `x` | 1 | 9.58 | `0` | `0, 9.58` | 单 glyph |
| `x+y` | 3 | 33.64 | `0,1,2` | `0,9.58,23.98,33.64` | 普通公式字符 |
| `123456` | 6 | 59.40 | `0,1,2,3,4,5` | `0,9.9,19.8,29.7,39.6,49.5,59.4` | 每位 digit advance 均为 9.9 |
| `sin` | 3 | 25.12 | `0,1,2` | `0,7.9,13.6,25.12` | 单个字符串 shaping |
| `αβγ` | 3 | 30.94 | `0,1,2` | `0,11.12,21.62,30.94` | Greek 覆盖在主字体内 |
| `≤` | 1 | 14.40 | `0` | `0,14.4` | Unicode relation |
| `∑∫√` | 3 | 48.28 | `0,1,2` | `0,18.72,32.4,48.28` | 数学符号 run |
| `AV` | 2 | 25.96 | `0,1` | `0,13.36,25.96` | STIX Two Math pair kerning |
| `ffi` | 3 | 18.18 | `0,1,2` | `0,6.14,12.38,18.18` | 本次字体/config 未观察到 ligature substitution |
| `office` | 6 | 46.66 | `0,1,2,3,4,5` | `0,10.28,16.42,22.66,28.46,37.38,46.66` | cluster 与 scalar 边界恰好一一对应，仅限此样本 |
| `á`（`a` + combining acute） | 1 | 9.60 | `0` | `0,0,9.6` | 两个 Unicode scalar 合成一个 glyph cluster；中间 string index 没有前进 |

CoreText 默认 shaping 下，`STIXTwoMath-Regular` 和 `STIXTwoText` 的 `AV` advance 都为 25.96 pt，而分别 shaping `A`、`V` 再相加为 27.96 pt；`TimesNewRomanPSMT` 分别为 26.309 pt 对 28.887 pt。Formula fixture 的单一 `symbol("AV")` Plan 宽度是 25.96 pt；分成 `symbol("A"), symbol("V")` 后是 29.56 pt（分别测量宽度再加 1.6 pt node spacing）。差值 3.60 pt 由 pair kerning 和当前独立节点 spacing 共同形成。`ffi` 在本次数学和文本字体试样中均得到 3 glyph；尽管尝试显式启用 common liga，仍未观测到 ligature，故 ligature substitution 行为标为 **UNVERIFIED**。Kerning 路径已得到实测覆盖。

CoreText typographic metrics 为 ascent 15.24 pt、descent 4.76 pt、leading 5 pt。`x` 的 ink bounds 为 `(-0.04, 0, 9.68, 9.46)`，说明 advance 与 ink 宽度不同，ink 也可能略超出 advance 起点。

## 4. Formula 与 LayoutPlan fixtures

所有布局使用同一真实 metrics adapter 和 10,000 pt 单行宽度。Formula 位置仍由 Formula 生成；Plan geometry 仍来自现有 LayoutPlan。

| Fixture | bounds (宽×高) | baseline | fragments / carets / regions | 诊断 |
|---|---:|---:|---:|---:|
| `x + 123` | 56.88 × 20.00 | 15.24 | 5 / 6 / 0 | 0 |
| Greek + `≤` | 39.42 × 20.00 | 15.24 | 3 / 4 / 0 | 0 |
| `sin x` | 36.30 × 20.00 | 15.24 | 2 / 3 / 0 | 0 |
| explicit group | 51.36 × 20.00 | 15.24 | 5 / 6 / 2 | 0 |
| fraction | 29.60 × 44.08 | 22.04 | 4 / 7 / 3 | 0 |
| root + empty slot | 25.48 × 21.56 | 16.80 | 1 / 5 / 4 | 0 |
| superscript | 16.51 × 28.67 | 23.91 | 2 / 6 / 3 | 0 |
| subscript | 16.53 × 39.15 | 15.24 | 2 / 6 / 3 | 0 |
| nested fraction/root/script | 51.18 × 54.31 | 23.60 | 7 / 14 / 8 | 0 |
| incomplete | 18.64 × 20.00 | 15.24 | 1 / 2 / 0 | 1 incomplete diagnostic |

上述数据证明真实标量度量可驱动现有 Plan 完成受支持节点的几何生成；它不证明这些 fragment 已可直接绘制成数学上合格的公式。

## 5. Caret、cluster 与几何一致性

### 数字 caret

`Formula(number("123456"))` 有 7 个 canonical stops：首尾分别是 sequence gaps，中间是 5 个 leaf offsets。按 Formula 起点平移后，每个 Plan caret 的 x 与 CoreText 同一整段 `123456` 的 prefix offset 差值均为 **0.000 pt**；整个宽度均为 59.400 pt。这个有限样本中，现有逐 digit 测量没有累积漂移。

Raw number grammar 尚未限制为数字。`number("á")` 的 LayoutPlan offsets 为 `0, 9.6, 9.6`，而 CoreText 整体 run 的 scalar prefix offsets 为 `0, 0, 9.6`，且两个 scalar 只形成一个 glyph cluster。中间 Formula leaf position 因而不能由当前逐 scalar `glyphAdvance` 正确放到 CoreText 的 cluster boundary。分类为 **POLICY_GAP + CONTRACT_FRICTION**：这不推翻 ASCII digits 结果，但在 number lexeme 允许 combining sequence 时必须有明确定义，不能猜测 glyph 与 scalar 一一对应。

### Atomic symbol/operator

`symbol("ffi")` 含 3 个 Unicode scalar、得到 3 glyph，Formula 只提供 atom 两端的 2 个 caret stops；即使一个 atom 最终 shaping 为一个 ligature glyph，其内部也没有 Formula position 需要插值。所选 `≤` 则是 1 scalar/1 glyph。结论是**目前 atom 两端能稳定表示，不等于 scalar 与 glyph 可互换**。

### fraction / script / root

STIX Two Math 的 OpenType MATH 值（由 font table 读取并与系统字体 XML dump 核对）：

| 常量 | 20 pt 下的值 | 当前 FormulaLayoutMetrics 表达 |
|---|---:|---|
| `AxisHeight` | 5.16 pt | 无字段 |
| `FractionRuleThickness` | 1.36 pt | `fractionRuleThickness` 可直接表达 |
| `FractionNumeratorGapMin` | 1.36 pt | 与 denominator gap 合并为同一个 `fractionGap`；此字体两者恰相等 |
| `FractionDenominatorGapMin` | 1.36 pt | 同上 |
| `ScriptPercentScaleDown` | 70% | `scriptScale` 可直接表达 |
| `SuperscriptShiftUp` | 7.20 pt | 无字段；目前由同一启发式推导 |
| `SubscriptShiftDown` | 4.20 pt | 无字段；目前由同一启发式推导 |
| `RadicalVerticalGap` | 1.70 pt | 无字段 |
| `RadicalRuleThickness` | 1.36 pt | 无字段 |
| `RadicalExtraAscender` | 1.56 pt | 可折入 `radicalAscent`，但失去独立来源和值 |
| MathVariants | 表存在 | 没有 stretch variant / assembly 表达 |

geometry probe 中 fraction rule 的 y 与 Formula baseline 相同；数学轴应在 baseline 上方 5.16 pt，差值为 **5.16 pt**。上下标当前结构 baseline 偏移均为 9.906 pt；对应字体 MATH 常量分别是上移 7.20 pt、下移 4.20 pt。由此可见当前布局算法既缺 math axis 输入，也没有分别消费上/下标定位常量。

root + empty slot 只有一个 `radical` fragment；Plan 没有独立 radical rule 或 stretch assembly。平方根 glyph 自身 ink 高 23.74 pt，但这不能把根号上划线延伸到长 radicand。现有 radical advance/ascent 只能给静态 glyph 的基础尺寸，不能表达 MATH 变体构造。

对 `x`，LayoutPlan fragment/selection 为 `0,0,9.58,20`；CoreText ink 转换到 Plan 坐标后为 `-0.04,5.78,9.68,9.46`；caret 高 20 pt。selection 当前覆盖 advance box/typographic box，不是 ink bounds。这适合做字符范围高亮的基底，但不能代替 ink geometry；Plan 也没有独立 glyph-specific ascent/descent 或 italic correction。

## 6. Release 性能

单位 ms；各 fixture 同时构建真实 CoreText metrics 与转发 `FixedLayoutMetrics` 的 Plan。节点数含所有子 branch 节点；`measureNodeCalls` 是 LayoutBuilder 实际递归 measure 次数，`metricsCalls` 是 `glyphAdvance` 调用次数。`structuralTraversal` 为 canonical stop enumeration stage。

| Shape | size | nodes / depth | stops / fragments / regions | Plan fixed | Plan CoreText | measure fixed / real | place fixed / real | traversal fixed / real | finalization fixed / real | measure calls | metric calls real | shaping real |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| wide | 100 | 100 / 0 | 181 / 180 / 0 | 0.197 | 3.978 | 0.006 / 0.657 | 0.102 / 3.222 | 0.009 / 0.008 | 0.080 / 0.076 | 400 | 580 | 3.759 |
| wide | 1,000 | 1,000 / 0 | 1,801 / 1,800 / 0 | 1.888 | 39.130 | 0.063 / 6.413 | 1.070 / 31.950 | 0.073 / 0.078 | 0.682 / 0.690 | 4,000 | 5,800 | 36.915 |
| wide | 5,000 | 5,000 / 0 | 9,001 / 9,000 / 0 | 9.725 | 195.506 | 0.298 / 32.295 | 5.352 / 159.185 | 0.365 / 0.376 | 3.699 / 3.662 | 20,000 | 29,000 | 183.811 |
| deep | 25 | 38 / 25 | 76 / 38 / 62 | 0.469 | 6.093 | 0.005 / 0.089 | 0.381 / 5.904 | 0.006 / 0.007 | 0.078 / 0.079 | 2,317 | 880 | 5.519 |
| deep | 50 | 76 / 50 | 152 / 76 / 125 | 1.723 | 21.557 | 0.010 / 0.171 | 1.471 / 21.108 | 0.014 / 0.018 | 0.232 / 0.237 | 8,892 | 3,181 | 19.544 |
| deep | 100 | 151 / 100 | 302 / 151 / 250 | 6.595 | 81.450 | 0.020 / 0.336 | 5.720 / 80.240 | 0.043 / 0.053 | 0.768 / 0.780 | 34,504 | 11,930 | 74.051 |
| mixed | 10 | 140 / 3 | 261 / 150 / 150 | 0.447 | 7.646 | 0.014 / 0.537 | 0.283 / 6.951 | 0.015 / 0.017 | 0.134 / 0.140 | 1,540 | 1,110 | 7.082 |
| mixed | 50 | 700 / 3 | 1,301 / 750 / 750 | 2.239 | 37.174 | 0.067 / 2.598 | 1.374 / 33.846 | 0.074 / 0.080 | 0.712 / 0.737 | 7,700 | 5,550 | 34.383 |

**增长判定**：wide 100→1,000→5,000 下 real Plan 约 4.0→39.1→195.5 ms，接近随节点数线性增长；canonical traversal 约 0.01→0.08→0.38 ms，不是新热点。deep 每 2 倍深度带来约 3.7–3.8 倍 metrics calls 和 shaping time（depth 25→50→100 为 880→3,181→11,930 次调用），稳定显示嵌套测量重复工作的深度超线性增长。mixed 10→50 下 Plan 约 5 倍增长，整体近线性。

现有 real `place` stage 占 Plan 主成本，shaping 时间约占 wide 5,000 的 94%、deep 100 的 91%、mixed 50 的 92%。因此：**当前无缓存直接 CoreText adapter 下，实时计划生成对 1,000+ wide、deep 50+ 或 mixed 50 已是 `MEASURED_BLOCKER`；重复递归 measure 是值得进入下一轮的 `MEASURED_OPTIMIZATION`，深树已呈超线性趋势。** 但本轮没有做缓存或 measured-tree 对照，不能断言 measured-tree 单独就能解决：重复创建 CTLine 与重复遍历的贡献尚未分离。按约束，本轮未加入任何性能优化。

## 7. Contract 状态矩阵

### `CONTRACT_OK`

- FormulaUI core 仍只依赖 Formula；平台 API 仅在独立 probe test target。
- CoreText shaping 可为单个 notation atom 返回真实总 advance 与全局 typographic metrics。
- 本次字体和字符 fixture 未 fallback；LayoutBasis 的受控字体 identity 可以稳定复用在该 probe 中。
- `123456` 每个数字内部 caret 与整 run CoreText prefix offset 完全一致，Canonical number edge 仍为 sequence gaps。
- 受支持 Formula fixtures 均生成合法 Plan 和 caret stops；empty slot、incomplete 未丢失。

### `CONTRACT_FRICTION`

- `glyphAdvance(String)` 只有总宽度，拿不到 glyph id/position、cluster range、prefix caret offsets、ink bounds、fallback run identity。
- symbol atom 可一次成形，但 Formula 多个相邻 symbol node 分别调用度量时不能保留整段 kerning/ligature shaping；`AV` 实测差 2.0–2.578 pt。
- LayoutPlan 没有 per-run font identity/fallback、glyph-specific vertical metrics、italic correction；当前字体集未触发 fallback，所以 fallback 后的计划/绘制一致性仍未证实。
- 一个 `fractionGap` 压缩 numerator/denominator 两值；当前 STIX 两者相等，其他数学字体未验证。
- 当前根号使用静态 radical fragment，不含 MATH variant/assembly、独立 radical gap/rule 或覆盖 radicand 的上划线几何。
- raw number 允许 combining sequence 时，Unicode-scalar Formula position 不等同于 CoreText grapheme/cluster offset；这需要 number lexical policy，不应通过 UI 猜测。
- `ffi` ligature 实际替换未观测到；虽然 kerning 已验证，ligature path 仍为 `UNVERIFIED`。

### `CONTRACT_BLOCKER`

- 没有 `mathAxisHeight`：当前 fraction rule 被放在 baseline，STIX MATH 轴要求偏移 5.16 pt。
- 没有上下标分别的 baseline shift：当前两者都用 9.906 pt，和字体给出的 7.20 / 4.20 pt 不符。
- `LayoutPlan` 只保存通用 fragment/caret geometry，没有保存可绘制的 resolved shaped run 或 cluster map；要实现绘制时需重新 shaping，无法保证绘制 glyph、caret、selection 使用同一次 shaping/fallback 事实。因此在“Plan 是几何唯一来源”的约束下，当前布局契约不足以批准首个真实绘制层。

## 8. 最小后续修改建议

只建议在开始首个真实 renderer 前补齐以下边界，不在本轮改 API：

1. 扩展测试/设计中的 metrics 结果，使一次 `shape(text, role)` 能返回 immutable resolved glyph run：glyph id 与 position/advance、UTF-16/scalar cluster mapping、prefix caret offsets、ink bounds、实际 run font identity/fallback。LayoutPlan 保存该结果；绘制层消费同一结果，不再重做 shaping。`glyphAdvance` 可作为 convenience，但不能单独支撑 renderer。
2. 增加数学轴高、fraction numerator/denominator gap、superscript/subscript 分别的 MATH shift。保留当前 FormulaPosition 为语义 position；cluster index 只作为 LayoutPlan 内的视觉映射。
3. 根号首个真实绘制 slice 至少需要可延伸的 radical glyph/assembly 和 vinculum 几何；若暂不做 MATH variant，必须在支持矩阵中明确限制根式最大范围/静态样式，而不能称其通过真实 MATH 布局验证。
4. 明确 raw number lexeme 是否限制到当前数字字符集，或允许按 CoreText cluster 在 UI 中具备 caret 的边界。结合真实 authoring 词法政策处理；不要改 Formula 的位置模型来迁就字体。
5. 另开受控性能对照，分别量化 measured-tree 与单次 shaping metric reuse；本 probe 中 5k wide/100 deep 的现有成本足以支持这项工作，但不足以判断二者中的单一赢家。

## 9. 验收结论

1. **当前 `FormulaLayoutMetrics` 是否足够？** 适合非视觉 Plan 和常规字符的宽度实验，不足以支撑首个可信的数学 renderer。
2. **`glyphAdvance(String)` 是否过于贫弱？** 是。对 atom 总宽度够用；对 glyph drawing、run fallback、cluster caret mapping 和 ink geometry 不够。
3. **number interior caret 与真实 shaping 是否一致？** 对 `123456` 完全一致，误差 0.000 pt；对合法但非数字的 combining raw lexeme 不一致，属待定词法政策范围。
4. **是否必须在 LayoutPlan 中保存 shaped-run / cluster 信息？** 是，若 LayoutPlan 继续是绘制、caret、selection 的统一几何事实来源。
5. **OpenType MATH constants 当前协议覆盖多少？** 直接覆盖所测核心项中的 fraction rule thickness、script scale；font ascent/descent 可直接适配。单一 fraction gap、radical ascent/advance 只能压缩/近似。math axis、分别的 numerator/denominator gaps（通用字体）、上下标定位、radical rule/gap/assembly 无法完整表达。
6. **real metrics 下 recursive measure/place 是否 blocker？** 无缓存直测路径下是规模 blocker：mixed 50 为 37.2 ms，wide 1,000 为 39.1 ms，wide 5,000 为 195.5 ms，deep 100 为 81.5 ms；主要时间落在 place 中的重复 CoreText shaping。下一轮应测 measured-tree 与 shaping reuse，不可从这组数断言只有树遍历导致慢。
7. **是否达到 `REAL_METRICS_CONTRACT_VALIDATED_FOR_FIRST_RENDER`？** **没有。** 缺少数学轴/上下标定位和同一 shaping 结果的可绘制/cluster 契约，根式延展也未具备。首片真实字体宽度与 caret probe 已通过，但不等同真实显示验收。

## 10. 运行与验证

在 macOS 上，从 probe 目录执行：

```sh
swift test
swift test -c release -Xswiftc -DFORMULA_PERFORMANCE_PROBE
```

验证结果：debug 4 个 Swift Testing probe 通过；Release + `FORMULA_PERFORMANCE_PROBE` 5 个 probe 通过。探针未修改或加入生产 Package 的 platform import、字体缓存、Layout API 或 renderer。
