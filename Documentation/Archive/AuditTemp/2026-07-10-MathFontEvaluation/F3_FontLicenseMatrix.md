# F3 Font License Matrix

审计原则：

- 只依据正式发布包、字体内部 metadata、正式上游页面和上游仓库交叉核对
- 不推测未写明的版权主体
- 不因为 SwiftMath 源码是 MIT 就推断字体同样是 MIT

## 许可证矩阵

| 项目 | XITS Math | Euler Math | Asana Math |
| --- | --- | --- | --- |
| 许可证名称 | SIL Open Font License 1.1 | 字体：SIL Open Font License 1.1；LaTeX 支持文件：LPPL 1.3c+ | SIL Open Font License 1.1 |
| 许可证原文是否存在于发布包 | 是，`OFL.txt` | 字体包内未见独立 OFL 正文文件；README 只给出 OFL URL。LPPL 也只是 README 指向 CTAN 路径 | 是，README 内嵌 OFL 正文 |
| 是否允许嵌入 App | 是 | 是 | 是 |
| 是否允许原样重新分发 | 是，但不能单独出售字体本身 | 是，但需遵守 OFL | 是，但不能单独出售字体本身 |
| 是否允许修改 | 是 | 是 | 是 |
| 修改后是否要求改名 | 是，若触发 RFN 约束 | 未发现明确 RFN 声明；当前不能据此要求改名 | 是，触发 RFN 约束时必须改名 |
| Reserved Font Name | `STIX Fonts`、`TM Math` | 本轮在 CTAN README、字体 metadata 中均未发现明确 RFN 声明 | `Asana Math`、`pxfonts`、`gsmn1000` |
| 是否要求保留许可证 | 是 | 是 | 是 |
| 是否需要额外署名 | 保留版权与许可证即可；未见额外署名条款 | 保留版权与许可证即可；LaTeX 支持文件另受 LPPL 管理 | 保留版权与许可证即可；OFL 中不得把作者名用于推广修改版 |
| 未确认事项 | 字体 metadata 的 copyright 字段异常，正式归属应以 `OFL.txt` 为准 | 正式发布包内未自带独立 OFL 正文；正式 vendoring 时必须补齐 authoritative OFL 原文归档 | 无阻塞性未确认事项 |

## 分字体结论

### XITS Math

证据：

- `/tmp/emathica-font-evaluation/unpacked/xits/xits/OFL.txt`
- `/tmp/emathica-font-evaluation/unpacked/xits/xits/README.txt`

结论：

- 可嵌入、可随 App 原样分发、可修改。
- 若将来做本地修改并形成 Modified Version，需要避开 RFN。
- 许可证原文随包提供，适合正式第三方归档。

### Euler Math

证据：

- `/tmp/emathica-font-evaluation/unpacked/euler-math/euler-math/README.md`
- `/tmp/emathica-font-evaluation/unpacked/euler-math/euler-math/Euler-Math.otf` metadata
- CTAN 包页面版本与日期信息

结论：

- 字体本体按 OFL 1.1 管理，LaTeX 支持文件按 LPPL 管理。
- 可嵌入、可原样分发、可修改。
- 现实缺口：
  - 当前发布包没有像 XITS / Asana 那样把完整 OFL 正文离线随包带上。
  - 因此正式 vendoring 前，必须额外保存 authoritative OFL 原文，不能只留 URL。

### Asana Math

证据：

- `/tmp/emathica-font-evaluation/unpacked/Asana-Math/Asana-Math/README`
- `/tmp/emathica-font-evaluation/unpacked/Asana-Math/Asana-Math/FontLog.txt`
- 字体内部 metadata

结论：

- 可嵌入、可原样分发、可修改。
- 存在多个 RFN，正式修改版不可继续沿用对应保留名称。
- 许可证正文在正式发布包内可离线查看，适合正式第三方归档。

## 对 eMathica 后续正式引入的直接要求

1. 实际使用仓库必须保存三类信息：
   - 许可证原文
   - 固定版本/commit/发布日期
   - 字体文件清单与 SHA-256
2. Euler Math 正式引入前必须额外补齐：
   - authoritative OFL 1.1 原文
   - 字体文件与 LaTeX 支持文件的分层声明
3. 如将来改字形、补 glyph、改 metrics：
   - XITS / Asana 必须重新评估 RFN 改名要求
4. SwiftMath 或 FormulaDisplayKit 不得把这些第三方字体类型直接泄漏到业务模块公共 API。
