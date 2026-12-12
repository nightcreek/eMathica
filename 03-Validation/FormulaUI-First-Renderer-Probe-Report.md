# FormulaUI First Renderer Probe

日期：2026-10-09  
状态：`FIRST_RENDERER_CONTRACT_VALIDATED`（仅限本次 macOS/CoreText offscreen probe）

## 范围与环境

在既有隔离验证 Package `03-Validation/FormulaUI-Real-Metrics-Probe` 中增加 CoreGraphics/CoreText test-only renderer。依赖仍为 `probe → FormulaUI → Formula`；`02-Packages/FormulaUI` core 没有平台 framework import，SwiftPM Package 也未增加依赖。

本机环境为 macOS 27.2 (Build 26B5091g)，Apple Swift 6.4 arm64e。主数学字体为 STIX Two Math，PostScript name `STIXTwoMath-Regular`，Version 2.13 b171，20 pt，OpenType MATH table 存在。明确触发 fallback 的 `x漢` 使用 STIX Two Math 与 STSongti SC，后者 Version 22.0d2e1。没有复制字体资产。

renderer 输入只有不可变 `LayoutPlan`、平台侧字体资源 lease、offscreen `CGContext`，以及由调用者从 LayoutPlan 得到的 caret/selection 几何。文本到 glyph 的解析只发生在 plan build 时。renderer 只通过 `CTFontDrawGlyphs` 绘制 Plan 提供的 glyph IDs、positions 和 advances；不持有 FormulaLayoutMetrics，也没有 `CTLine` / `CTRun` / text-to-glyph 调用。

## Font Resource Contract

单独的 PostScript name 不能唯一标识一个可复现的字体实例。probe adapter 因此把资源 key 编成不透明字符串，包含 PostScript/full name、font version、size、units per em、symbolic traits、font URL、variation 与 feature attributes。该字符串仅是平台无关 Plan 中的 identity value，不包含 CTFont 类型。

CoreText adapter 在 shaping 时把每个 `ResolvedFontIdentity` 对应的实际 CTFont 保存在平台侧 registry；Plan 完成后创建 `CoreTextFontResourceLease`，lease 只包含该 Plan 实际使用的字体资源并绑定完整 `LayoutBasis`。lease 持有 CTFont 强引用，覆盖 Plan 渲染期；renderer 先检查 lease 与 Plan basis 相等，再校验 glyph ID 对应字体的 glyph count。不同 size、字体 identity 或 provider revision 会得到不同 LayoutBasis；用不匹配的 provider 为旧 Plan 建 lease 会被拒绝。

fallback 字体 identity 位于各自的 `ResolvedFontRun`，因此 `x漢` 的两个 glyph 分别在 STIX 和 STSongti 资源中解释；测得两个 glyph、两个资源，Plan ink 与对应字体 glyph bounds 的联合框差为 0。`metrics.revision` 必须覆盖 fallback resolver/catalog 的变化，因为 LayoutBasis 在构建开始时无法提前列出之后可能被 shaping 选择的 fallback runs。probe 用 revision 改变验证 basis 分离。

这个 lease 是短生命周期、平台侧资源桥，不是跨进程 Plan 序列化或字体缓存。产品 provider 必须同样保留 shaping 实际选中的字体资源，或以等价且可校验的 resource resolver 重建它们；不能只凭 PostScript name 猜测 fallback。

## Offscreen 绘制证据

fixture 覆盖 `x + 123`、`sin x`、Greek/relation、显式 group、fraction、superscript、subscript、nested fraction/root/script、empty slot、incomplete、`number("123456")` 与 combining `number("á")`。renderer 为这些 Plan 直接提交 glyph 与结构 stroke 到 bitmap CGContext；draw 前后 shape-call 数保持一致。

| 验证项 | 实测结果 |
|---|---|
| Glyph identity/position | audit 中绘制字体 identity、glyph ID、Plan-local x/baseline、advance 与 Plan 逐项相等；实际调用 `CTFontDrawGlyphs` 使用同一数组 |
| Ink geometry | `x` 的 Plan ink 与 `CTFontGetBoundingRectsForGlyphs` 均为 `-0.040 / 5.780 / 9.680 / 9.460 pt`，四项差值均为 `0.000 pt`。bitmap alpha bbox 为 `3 / 6 / 11 / 10 px`（含 4 pt x inset 与栅格取整） |
| Fallback | `x漢` 同一 shaped run 拆为 STIX Two Math 与 STSongti SC；两 font identities 均从 lease 解析，glyph IDs 分别在对应字体范围内，ink union 与 Plan ink 差值均为 0 |
| Fraction | renderer 绘制 LayoutPlan 的 fraction-rule rect；既有几何断言确认 rule center 相对 baseline 的偏移等于 STIX MATH axis height 5.160 pt，stroke thickness 等于 MATH rule thickness 1.360 pt |
| Scripts | renderer 消费各 script fragment 的 Plan glyph origin；baseline shift 分别是 superscript 7.200 pt 与 subscript 4.200 pt，与 provider 独立参数相同 |
| Caret / selection | 从 `LayoutPlan.caretGeometry` 和 `selectionGeometry` 得到的 rect 原样传给 renderer，audit 数值逐项相等；renderer 不推导 caret 或 selection |
| Combining | `á` 是一个 glyph / scalar cluster `0–2`；Formula 提供的三个 canonical stops（sequence 两端与一个 scalar interior）不被 renderer 扩增 |
| Radical | 普通 `√x` 为 `singleGlyph` 且 `minimumHeightSatisfied`；glyph 与 vinculum 都直接消费 Plan assembly 几何。请求高度 48.700 pt、单字形上限 25.300 pt 的高根式有 diagnostic，renderer 返回 unsupported |

高根式没有被伪装成通过。probe 未解码 STIX MathVariants，也没有 generic radical assembly。

## Release 性能

同一轮 Release test 中每个规模运行 3 次，取中位数。`atoms` 是 Formula node 数；`glyphs` 是 Plan 输出的实际 glyph 数。Plan build 含真实 CoreText shaping；font resolve 计时为 identity→本 Plan retained CTFont lease 的构建；draw 是 bitmap CGContext 的 glyph/stroke 提交，不含 context 创建。

| Atoms | Glyphs | Plan build (ms) | Font resolve (ms) | Draw (ms) | 总计 (ms) | Shape calls |
|---:|---:|---:|---:|---:|---:|---:|
| 100 | 199 | 1.999 | 0.021 | 0.116 | 2.136 | 100 |
| 1,000 | 1,999 | 14.456 | 0.149 | 0.785 | 15.390 | 1,000 |
| 5,000 | 9,998 | 71.418 | 0.680 | 3.541 | 75.638 | 5,000 |

这一小组数据随输入规模近似线性；Plan build 仍远高于 draw，且每 atom 一次 shape。没有进行 renderer 优化或复杂缓存设计。

## 状态与限制

- **`FIRST_RENDERER_CONTRACT_VALIDATED`**：在本次 macOS/CoreText probe 中，LayoutPlan 可直接驱动 glyph drawing、fraction/radical stroke、caret 与 selection；绘制期间没有二次 shaping。一个真实 fallback fixture 也通过 lease 闭环。
- **`RESOURCE_CONTRACT_BLOCKER`：本 probe 已由 sidecar lease 处理**：裸 PostScript name 不足以恢复唯一资源；实际 renderer 必须使用随 Plan 生命周期保留的资源 lease，并让 provider revision 覆盖 fallback resolver/catalog 变更。
- **仍未验证**：安装同 PostScript name 但不同 font binary/version 后的实时替换；真实 fallback catalog 更新时 provider revision 的系统监听；其他 macOS/iOS 字体后端；跨平台 glyph-ID 等价；高 DPI/pixel snapping、真实窗口合成与最终 UI；GPU renderer；超限 radical assembly。
- 本结果不表示产品 renderer、AppKit/SwiftUI hierarchy、设备交互或视觉风格已完成。

## 验证

```sh
cd 03-Validation/FormulaUI-Real-Metrics-Probe && swift test
cd 03-Validation/FormulaUI-Real-Metrics-Probe && swift test -c release -Xswiftc -DFORMULA_RENDERER_PERFORMANCE_PROBE
```

Debug probe：9 tests passed。Release（含 100/1,000/5,000 renderer benchmark）：10 tests passed。
