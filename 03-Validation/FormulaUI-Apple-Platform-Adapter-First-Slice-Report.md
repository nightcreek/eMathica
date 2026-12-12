# FormulaUI Apple Platform Adapter First Slice

日期：2026-10-09  
状态：`APPLE_RENDERING_BACKEND_FIRST_SLICE_READY`（macOS offscreen 首片）

## Package 与资源边界

在现有 `02-Packages/FormulaUI` SwiftPM Package 中新增 `FormulaUIApple` product/target。生产依赖为 `FormulaUIApple → FormulaUI → Formula`；FormulaUIAppleTests 额外直接依赖 Formula，只用于建立真实 Formula fixtures。FormulaUI core 和 Formula 没有 CoreText/CoreGraphics/AppKit/UIKit 导入。

正式入口是 `CoreTextFormulaLayoutMetrics`、`CoreTextFormulaLayout` / `CoreTextFontResourceLease`、`CoreGraphicsFormulaRenderer` 与 `FormulaRenderStyle`。Host 注入 CTFont 与显式 revision；通过 `makeLayout(using:)` 包住 FormulaUI Plan 构建。构建期间只暂存本次 shaping 实际用到的 primary/fallback CTFonts，随后将 Plan 使用的字体移入绑定完整 `LayoutBasis` 的 lease，并清掉 provider 暂存。Lease 生命周期由调用方覆盖 Plan 的绘制期。

font identity 不使用 PostScript name 单独标识，当前不透明值包含 face/full name、version、resource URL、size、units per em、traits、variation 与 feature attributes。该编码不是持久格式。fallback resolver/catalog 和 host 字体配置变化时，调用方/资源系统负责修改 provider revision；本首片没有系统目录变化监听器。

## CoreText 与 renderer

CoreText 一次 shaping 结果提供 advance、typographic ascent/descent、ink bounds、glyph IDs/positions/advances、跨 fallback font runs 的 cluster/source range，以及 Unicode scalar boundary offsets。OpenType MATH 表为 axis height、fraction rule 与独立 numerator/denominator gaps、script scale 和独立上/下标 shift、radical gaps/rule/extra ascender 提供输入；缺失常量使用明确的字体比例 fallback。

Renderer 输入只有 immutable LayoutPlan、匹配的 font resource lease、CGContext、颜色样式和 Plan-local caret/selection rect。调用路径直接消费 Plan glyph/rule/radical facts；没有 metrics/provider 参数或 text-to-glyph API。绘制前先验证完整 LayoutBasis、所有 font resource、glyph ID 与 radical 支持范围，避免部分绘制后才发现不支持。根式仅接受 `singleGlyph && minimumHeightSatisfied`；超限 root 仍保留 Plan diagnostic，并返回 `unsupportedRadical`。

## 验证

FormulaUI Package Debug：37 tests passed（core 30，Apple adapter 7）。覆盖 `x + 123`、fraction、superscript/subscript、小根式、高根式、`123456`、`á` combining cluster、`x漢` 的真实 fallback、错误 basis lease、MATH rule/axis 与 super/sub shift，以及从 Plan 传入 renderer 的 caret/selection。`x漢` 测试在建 layout 的 provider 生命周期结束后仍能成功绘制，证明 lease 强持有所需 primary/fallback CTFonts。renderer 不接受 provider，因此绘制阶段不能重新调用 shaping；source target 中没有 CTLine/CTRun 创建或 shape 调用。

Release Apple suite：8 tests passed，其中额外的一项 100/1,000/5,000 atom 性能 probe 使用 5 次样本中位数。结果与先前 renderer probe 的 draw 时间并排如下：

| Atoms | Glyphs | Probe draw (ms) | Apple target draw (ms) | Apple Plan + lease (ms) |
|---:|---:|---:|---:|---:|
| 100 | 199 | 0.116 | 0.104 | 0.844 |
| 1,000 | 1,999 | 0.785 | 0.829 | 8.998 |
| 5,000 | 9,998 | 3.541 | 4.063 | 44.816 |

当前差异约为 -10%、+6%、+15%，没有数量级回退。对照 probe 与正式 suite 的样本数和构建上下文不同，因此这些小幅差值不作为优化结论。Plan + lease 列包含 CoreText shaping 与本次资源 lease 建立。

Debug `swift test` 在 FormulaUI Package 全部通过。Release Apple suite 实际运行并通过；聚合 Release SwiftPM 命令因受限执行环境在 `dsymutil` 阶段返回 `Operation not permitted`，且其余 core Release test bundle 因同一构建中断而缺失。该 sandbox 限制没有影响已编译的 Apple Release suite 执行，但不能报告整个 Package Release `swift test` 命令成功。

## 结论与限制

- Probe 的 CoreText shaping、字体资源 lease 与 CoreGraphics renderer 已进入正式 Apple target。
- FormulaUI core 仍无平台依赖，FormulaUIApple 生产 target 只依赖 FormulaUI。
- renderer 的公开入口只接收 Plan 与 lease，形状信息来自 Plan，不重新 shaping。
- fallback 实际字体按各自 `ResolvedFontIdentity` 留存并绘制；revision 责任已明确。
- Public API 保持小范围 DRAFT；未加入 probe audit/counter/benchmark 类型。
- 已达到受限 `APPLE_RENDERING_BACKEND_FIRST_SLICE_READY`，范围仅 macOS offscreen。
- 未验证产品 view、触摸/指针、键盘/IME、窗口或设备像素呈现、其他 Apple 平台、跨平台 glyph identity、fallback catalog 自动监视、通用 radical assembly、换行/bidi、动态字体与最终视觉样式。

## 复现

```sh
cd 02-Packages/FormulaUI
SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/emathica-clang-module-cache \
  swift test --disable-sandbox --scratch-path /private/tmp/formulaui-all-build
SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/emathica-clang-module-cache \
  swift test -c release --disable-sandbox --scratch-path /private/tmp/formulaui-all-release \
  -Xswiftc -DFORMULAUI_APPLE_PERFORMANCE_PROBE
SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/emathica-clang-module-cache \
  swift test -c release --skip-build --disable-sandbox --scratch-path /private/tmp/formulaui-all-release
```

在当前受限环境中，第二条命令编译 Release tests 后于 `dsymutil` 返回 `Operation not permitted`；第三条执行已生成的 Apple Release suite（8 tests passed），但同次聚合调用无法加载未生成的既有 core Release test bundle。普通本地开发环境可使用常规 `swift test` 命令。
