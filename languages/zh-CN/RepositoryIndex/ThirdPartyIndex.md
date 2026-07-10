# Third-Party Index

> eMathica 项目族当前已正式落位的第三方源码与字体总览入口。

本索引只提供项目族级总览，不替代实际使用仓库中的完整许可证原文、来源记录、文件清单和本地修改记录。

## 当前总览

| 组件 | 内容类型 | 上游 | 固定版本 / 锚点 | 许可证 | 实际使用仓库 | 使用模块 | 使用方式 | 本地声明路径 | 本地修改 | 字体角色 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| SwiftMath | 源码 | `https://github.com/mgriebling/SwiftMath` | commit `1d2c90827e9c3908269d810d055fb03b7da5fd53` | MIT | `SharedLibraries` | `EMathicaFormulaDisplayKit/EMathicaFormulaDisplayVendor` | 受控源码 vendor | `SharedLibraries/THIRD_PARTY_NOTICES.md` and `SharedLibraries/ThirdParty/Licenses/SwiftMath/` | 是，见 `MODIFICATIONS.md` | N/A |
| XITS Math | 字体 | `https://github.com/aliftype/xits` and CTAN `fonts/xits` | `1.302`, tag `v1.302`, commit `81258e3318693741a50bd921d87c73d497103d37` | SIL Open Font License 1.1 | `SharedLibraries` | `EMathicaFormulaDisplayKit/EMathicaFormulaDisplayVendor` | 字体资源分发 | `SharedLibraries/ThirdParty/Licenses/Fonts/XITSMath/` | 否，字体文件原样使用 | `standard` |
| Euler Math | 字体 | CTAN `pkg/euler-math` | `0.75`, release date `2026-02-18` | SIL Open Font License 1.1 for the font file | `SharedLibraries` | `EMathicaFormulaDisplayKit/EMathicaFormulaDisplayVendor` | 字体资源分发 | `SharedLibraries/ThirdParty/Licenses/Fonts/EulerMath/` | 否，字体文件原样使用 | `handwrittenResult` |
| Asana Math | 字体 | CTAN `pkg/asana-math` | `000.962`, release date `2025-11-19` | SIL Open Font License 1.1 | `SharedLibraries` | `EMathicaFormulaDisplayKit/EMathicaFormulaDisplayVendor` | 字体资源分发 | `SharedLibraries/ThirdParty/Licenses/Fonts/AsanaMath/` | 否，字体文件原样使用 | `decorative` |

## 说明

- Hub 记录的是项目族总览入口。
- 实际使用仓库 `SharedLibraries` 仍必须独立保存：
  - 许可证原文
  - 固定版本 / commit / release date
  - 文件清单
  - 修改记录
- SwiftMath 的 public API 不得直接泄漏到业务模块；当前实际边界为：
  - `EMathicaFormulaDisplayCore` -> `EMathicaFormulaDisplayVendor`
  - `EMathicaWorkspaceKit`、`Plane`、`Notebook` 不直接 import vendor target
