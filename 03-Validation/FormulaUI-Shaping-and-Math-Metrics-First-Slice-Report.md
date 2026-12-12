# FormulaUI Shaping & Math Metrics First Slice

状态：**受限首个 renderer contract 已验证；通用根式 assembly、跨字体 fallback 与真实绘制仍未验证。** 本轮改动 FormulaUI core 契约/LayoutPlan、隔离 CoreText probe 与本报告；Formula、FormulaUI package 依赖和产品 renderer 均未扩展。

## 1. 实现范围

FormulaUI 新增平台无关的 immutable shaping 值：

- `ResolvedShapedRun` 保存总 advance、typographic ascent/descent、ink bounds、scalar boundary caret offsets，以及一个或多个 `ResolvedFontRun`。
- 每个 resolved font run 保存字体 identity/fallback 标记、glyph ID、baseline-relative glyph position/advance 和 Unicode-scalar source cluster range。
- `LayoutFragment` 保存实际用于布局的 shaped run、Plan-local glyph origin/scale；radical fragment 保存 resolved radical assembly。后续 renderer 可以直接消费 Plan 中的 glyph facts，不必再次 shape。
- `glyphAdvance` 现在只是 `shape(...).advance` 的便利扩展，不再是独立的宽度来源。
- `FixedLayoutMetrics` 提供确定性的 synthetic shaping。CoreText provider 仍只在 probe test target，FormulaUI core 未导入平台框架。

一个 Formula atom 可以包含多个 font runs；Formula 位置仍是 Formula 的 canonical position，cluster/source range 只存在于视觉 shaping/Plan 数据中。

## 2. 数学几何

metrics contract 现在分别表达 math axis、fraction rule thickness、numerator/denominator gaps、script scale、superscript/subscript shift，以及 radical gap/rule/extra ascender。

STIX Two Math（20 pt，macOS 27.2，字体版本 `Version 2.13 b171`）的关键参数和实测 Plan 对照：

| 项目 | STIX MATH 值 | Plan 实测 | 结果 |
|---|---:|---:|---|
| math axis height | 5.160 pt | fraction rule center 距 Plan baseline 5.160 pt | 一致 |
| fraction rule thickness | 1.360 pt | 1.360 pt | 一致 |
| numerator gap | 1.360 pt | 按 numerator descent 计算，独立消费 | 一致 |
| denominator gap | 1.360 pt | 按 denominator ascent 计算，独立消费 | 一致 |
| superscript shift up | 7.200 pt | caret baseline shift 7.200 pt | 一致 |
| subscript shift down | 4.200 pt | caret baseline shift 4.200 pt | 一致 |
| script scale | 70% | 两类 script 均使用 provider scale | 一致 |
| radical gap / rule / extra ascender | 1.700 / 1.360 / 1.560 pt | 进入 requested height 与 vinculum 几何 | 输入已接通；变体 assembly 未实现 |

Fraction rule 现在绕 math axis 定位；上下标使用两个独立 shift。固定度量与 STIX probe 均验证 caret baseline 和结构几何一致。

## 3. Number caret 与 shaping cluster

`number("123456")` 的 7 个 canonical Formula stop 中，5 个内部 stop 使用 resolved run 的 scalar boundary offsets；STIX CoreText 对照误差为 **0.000 pt**。首尾仍是 Formula sequence gap，不修改 FormulaPosition。

`number("á")` 的 STIX run 是 1 glyph / 1 cluster，scalar boundary offsets 为 `0, 0, 9.6`，cluster range 为 scalar `0..<2`。LayoutPlan 内部 leaf offset 与 CoreText prefix offset 相同：两个结构位置可以共享 x；partial selection 按 cluster 覆盖完整 glyph advance。raw-number 可包含哪些字符仍是独立 lexical `POLICY_GAP`。

STIX fixture 中 `AV` 仍由一次整体 shaping 保留 pair kerning：`symbol("AV")` Plan advance 25.96 pt。`ffi` 在当前 STIX 配置仍为 3 glyph，不能据此宣称 ligature substitution 已验证。

## 4. Radical capability

平台无关 contract 可以表达请求的 minimum height、single glyph / variant / glyph assembly 构造类型、glyph pieces 与位置、vinculum、最大 single-glyph 高度，以及请求高度是否满足。FormulaUI 当前没有通用 MathVariants 解码/组装。

CoreText probe 的 STIX Two Math 确认字体带 `MathVariants`，但 adapter 明确返回 `.limited` / `singleGlyph`，没有伪称 stretched radical 已通过。`√x` 的请求高度为 24.620 pt，单字形能力上限为 25.300 pt，vinculum 几何已进入 Plan；更高的根式（分子、分母各为三位数字）请求 48.700 pt，超过单字形上限，Plan diagnostics 标出受限，首个 renderer 应将其视为 unsupported。STIX 本机结果不能推广到其他字体或平台。

因此 root renderer 的首期支持范围只能是 provider 明确判定 `minimumHeightSatisfied` 的 single-glyph 区间；超出区间需拒绝/降级。通用 variant/assembly 是后续工作，不属于已验证能力。

## 5. Plan-local measurement reuse

LayoutBuilder 现在在每次 Plan build 中生成一次 measured tree：递归子结构、shape result 和 subtree box 都由 place 阶段复用。没有 persistent/global font cache 或 incremental layout。wide fixture 的每个 notation atom 恰好调用一次 shape；deep/mixed 的 shape 调用数等于实际文本 atom 加 generated delimiter/radical glyph 数，place 阶段不再调用 metrics。

所有时间为 Release 多次样本中位数，单位 ms。性能运行使用同一 Formula fixtures 和 STIX adapter；旧值取自原报告的初始 baseline。

| Fixture | 阶段 | 旧 Plan | 新 Plan | 旧 measure / 新 measured-tree | 旧 place / 新 place | 旧 shape calls / 新 shape calls | 旧 shaping / 新 shaping |
|---|---|---:|---:|---:|---:|---:|---:|
| wide 5,000 | real | 195.506 | 48.158 | 32.295 / 40.354 | 159.185 / 3.864 | 29,000 / 5,000 | 183.811 / 31.879 |
| deep 100 | real | 81.450 | 2.967 | 0.336 / 1.068 | 80.240 / 1.111 | 11,930 / 126 | 74.051 / 0.779 |
| mixed 50 | real | 37.174 | 5.903 | 2.598 / 4.442 | 33.846 / 0.671 | 5,550 / 550 | 34.383 / 3.373 |

新实现完整阶段表：

| Shape | nodes / depth | Plan fixed / real | measured-tree fixed / real | place fixed / real | traversal fixed / real | finalization fixed / real | real shape calls / shape time |
|---|---:|---:|---:|---:|---:|---:|---:|
| wide 100 | 100 / 0 | 0.216 / 1.030 | 0.036 / 0.864 | 0.078 / 0.075 | 0.010 / 0.008 | 0.089 / 0.085 | 100 / 0.689 |
| wide 1,000 | 1,000 / 0 | 1.911 / 9.834 | 0.307 / 8.236 | 0.816 / 0.832 | 0.075 / 0.074 | 0.707 / 0.695 | 1,000 / 6.481 |
| wide 5,000 | 5,000 / 0 | 9.885 / 48.158 | 1.548 / 40.354 | 4.154 / 3.864 | 0.358 / 0.355 | 3.712 / 3.604 | 5,000 / 31.879 |
| deep 25 | 38 / 25 | 0.213 / 0.429 | 0.018 / 0.258 | 0.106 / 0.090 | 0.009 / 0.005 | 0.080 / 0.075 | 32 / 0.189 |
| deep 50 | 76 / 50 | 0.573 / 1.051 | 0.033 / 0.511 | 0.299 / 0.298 | 0.012 / 0.012 | 0.229 / 0.229 | 63 / 0.382 |
| deep 100 | 151 / 100 | 1.965 / 2.967 | 0.074 / 1.068 | 1.072 / 1.111 | 0.032 / 0.031 | 0.764 / 0.762 | 126 / 0.779 |
| mixed 10 | 140 / 3 | 0.349 / 1.196 | 0.048 / 0.909 | 0.144 / 0.140 | 0.016 / 0.015 | 0.138 / 0.133 | 110 / 0.668 |
| mixed 50 | 700 / 3 | 1.702 / 5.903 | 0.233 / 4.442 | 0.673 / 0.671 | 0.072 / 0.071 | 0.724 / 0.731 | 550 / 3.373 |

**增长判断：** wide 100→1,000→5,000 的 real Plan 为 1.030→9.834→48.158 ms，shape calls 与 notation node 数同阶，接近线性。deep 的 node 数每级约翻倍；measured-tree 与 shape time 近似按节点增长，place 在深度 50→100 从 0.298 增至 1.111 ms，可能包含路径/region 处理的深度开销，但当前绝对值与总 Plan 不构成 measured blocker，暂列后续观察项。mixed 10→50 的 real Plan 为 1.196→5.903 ms，接近线性。

性能结论：此前 place 内重复递归 measure 和重复 shaping 的 blocker 已消除。新主要成本集中在 measured-tree 阶段（wide 5k 约 40.4 ms，其中 CoreText shaping 约 31.9 ms，占 total 约 66.2%）。没有证据要求现在加跨 Plan cache 或增量 layout。

## 6. 状态矩阵

- **`CONTRACT_BLOCKER_RESOLVED`**：Plan 保存 resolved shaping facts；glyph/cluster/font identity 不再靠 renderer 重做 shaping 才能获得。math axis、独立 fraction gaps、上下标 shift 已进入实际布局算法。
- **`PERFORMANCE_BLOCKER_RESOLVED`**：单次 Plan build 对 measured subtree 和 shaped result 做局部复用；每个真实文本 atom 不会因 measure/place 被反复 shaping。
- **`CONTRACT_FRICTION`**：跨 atom 的 run-level kerning/ligature 仍受 Formula atom 边界限制；真实 fallback 本轮未触发，故多字体 fallback shaping 与其 LayoutPlan 稳定性未验证。CoreText adapter 是 macOS probe，不是生产字体 provider。
- **`MATH_LAYOUT_UNVERIFIED`**：仅一个 STIX 字体与单行几何；没有验证其他 MATH 字体、font fallback、不同字号、实际像素绘制、MathVariants assembly 或复杂 root 拼装。
- **`POLICY_GAP`**：raw number lexeme 字符政策仍开放；combining caret 映射已正确消费 shaping offsets，但是否允许任意 combining text 仍待 authoring policy。

## 7. 验证与结论

FormulaUI debug tests：30 个测试通过；FormulaUI Release + `FORMULA_PERFORMANCE_PROBE`：32 个测试通过。CoreText probe debug 和 Release probe 通过；Release 性能只测本机/macOS/STIX 数据。Core target/Package 仍只依赖 Formula，CoreText/CoreGraphics/Foundation 只存在于 `03-Validation` probe。

`REAL_METRICS_CONTRACT_VALIDATED_FOR_FIRST_RENDER` **达到受限首片范围**：renderer 可以只消费 LayoutPlan 中的 shaped runs、几何和 MATH facts；根式仅支持 provider 明确标记高度满足的 single-glyph 范围。复杂 stretch root、跨字体 fallback 和平台绘制仍是未完成项，不包含在此状态内。

运行：

```sh
cd 02-Packages/FormulaUI && swift test
cd 02-Packages/FormulaUI && swift test -c release -Xswiftc -DFORMULA_PERFORMANCE_PROBE
cd 03-Validation/FormulaUI-Real-Metrics-Probe && swift test
cd 03-Validation/FormulaUI-Real-Metrics-Probe && swift test -c release -Xswiftc -DFORMULA_PERFORMANCE_PROBE
```
