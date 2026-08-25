# F2 Font Metadata

数据来源：

- `fontTools.ttLib.TTFont`
- `otfinfo -i`
- `fc-scan`
- 字体文件本体：
  - `/tmp/emathica-font-evaluation/unpacked/xits/xits/XITSMath-Regular.otf`
  - `/tmp/emathica-font-evaluation/unpacked/euler-math/euler-math/Euler-Math.otf`
  - `/tmp/emathica-font-evaluation/unpacked/Asana-Math/Asana-Math/Asana-Math.otf`

辅助导出：

- `/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-10-MathFontEvaluation/font-metadata.json`

## 元数据总表

| 字体 | Family Name | Subfamily | Full Name | PostScript Name | Version | Unique ID | Designer | License URL | MATH table |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| XITS Math | `XITS Math` | `Regular` | `XITS Math` | `XITSMath-Regular` | `Version 1.302` | `1.302;ALIF;XITSMath-Regular` | `MicroPress Inc., with final additions and corrections provided by Coen Hoffman, Elsevier (retired)` | `http://www.stixfonts.org/user_license.html` | 有 |
| Euler Math | `Euler Math` | `Math` | `Euler Math` | `Euler-Math` | `Version 0.75` | `FontForge 2.0 : Euler Math : 2026-02-18` | `Hermann Zapf` | `http://scripts.sil.org/OFL` | 有 |
| Asana Math | `Asana Math` | `Regular` | `Asana Math` | `Asana-Math` | `Version 000.962` | `FontForge : Asana Math : 3-10-2007` | 字体 name table 未填；README 归属 `Apostolos Syropoulos` | `http://scripts.sil.org/ofl` | 有 |

## 排版与几何数据

| 字体 | glyph count | units per em | ascender | descender | bounding box |
| --- | ---: | ---: | ---: | ---: | --- |
| XITS Math | `4559` | `1000` | `750` | `-250` | `[-970, -906, 3238, 2566]` |
| Euler Math | `3531` | `1000` | `800` | `-200` | `[-924, -1251, 3027, 3000]` |
| Asana Math | `3451` | `1000` | `943` | `-286` | `[-1255, -1803, 4581, 3175]` |

## 版权与许可字段现实

### XITS Math

- `copyright`
  - 字体 name table 的 `nameID=0` 返回了异常值 `Alternate Arabic math symbols`
  - 这不足以作为版权归属主证据
- 更可靠证据：
  - `/tmp/emathica-font-evaluation/unpacked/xits/xits/OFL.txt`
  - `/tmp/emathica-font-evaluation/unpacked/xits/xits/README.txt`
- 结论：
  - 版权归属以 `OFL.txt` 为准，不以该异常 metadata 字段为准

### Euler Math

- `copyright`
  - `American Mathematical Society`
  - `Khaled Hosny`
  - `Daniel Flipo`
- `description`
  - 明确写明 AMS Euler 的手写哲学与 Hermann Zapf 设计背景
- `license_description`
  - 仅简短写明 `SIL Open Font License, Version 1.1`
  - 未内嵌完整 OFL 正文

### Asana Math

- `copyright`
  - `Apostolos Syropoulos`
  - `Young Ryu`
  - `Claudio Beccari`
- `license_description`
  - 直接内嵌 OFL 1.1 正文和 RFN 声明
- `designer`
  - name table 未填
  - 设计归属应结合 README 与 license text 判断

## SwiftMath 资源版本差异

本轮视觉样张没有直接使用 SwiftMath 原带旧版字体，而是先确认现实差异后替换为本轮审计版本。

| 字体 | SwiftMath 原带版本 | 本轮审计版本 | 结论 |
| --- | --- | --- | --- |
| XITS Math | `1.108` | `1.302` | 原带版本明显过旧，不适合直接用于本轮视觉判断 |
| Euler Math | `0.61` | `0.75` | 原带版本过旧，且近版本有字形与 over/underbrace 调整 |
| Asana Math | `000.958` | `000.962` | 差距较小，但仍非当前候选正式版 |

证据来自对 `/tmp/SwiftMath-vendoring-audit/Sources/SwiftMath/mathFonts.bundle/*.otf` 的 `otfinfo -i` 读取。
