# F1 Font Source and Checksum

审计日期：2026-07-10  
工作方式：只读下载 + `/tmp` 临时渲染，不写入正式源码仓库

## 结论摘要

| 字体 | 正式上游 | 固定版本 | Git tag / commit | 发布包 | 发布包 SHA-256 | 字体文件 | 字体文件 SHA-256 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| XITS Math | GitHub `aliftype/xits`，CTAN `fonts/xits` 交叉核对 | `1.302` | tag `v1.302` -> commit `81258e3318693741a50bd921d87c73d497103d37` | `xits.zip` | `9f7d6711ba0892936a78399777e8656b03ef6001ab0d8493758e4727bebdd4cd` | `XITSMath-Regular.otf` | `3025792adb0b7072ace08bf5726d341de32f2254612ddec6dd98271a8dd29689` |
| Euler Math | CTAN `pkg/euler-math` | `0.75` | 无官方 Git commit 作为发布锚点；使用 CTAN 发布版本 | `euler-math.zip` | `c1514d6b93c6dc64d3853e9557e8b4c6dd85b7aab321a3237a50901734dca400` | `Euler-Math.otf` | `d6faf2b5f507aab84990b5fb144675a57dbd6b2b3c216947b99fb1dc9b140529` |
| Asana Math | CTAN `pkg/asana-math` | `000.962` | 无官方 Git commit 作为发布锚点；使用 CTAN 发布版本 | `Asana-Math.zip` | `eda6ac7c8100e38edee6078856f5ada08b99b46de52067f0df29e865127c5aa4` | `Asana-Math.otf` | `9fa3bd7294acd349162ca119351212f7712d26442a3089abcb70bb327b03caf1` |

## 下载来源与固定点

### XITS Math

- 正式上游仓库：<https://github.com/aliftype/xits>
- 交叉核对页：<https://ctan.org/texarchive/fonts/xits>
- 临时下载包：`https://mirrors.ctan.org/fonts/xits.zip`
- 本地 Git 克隆：`/tmp/emathica-font-evaluation/xits-upstream`
- 本地确认：
  - `master` HEAD：`e2c551983514dfb5e95cf5e6e5754ba9bae4a367`
  - tag `v1.302`
  - tag 对应 commit：`81258e3318693741a50bd921d87c73d497103d37`
- 一致性验证：
  - `git show 81258e3318693741a50bd921d87c73d497103d37:XITSMath-Regular.otf | shasum -a 256`
  - 输出与 CTAN 包内 `XITSMath-Regular.otf` 一致，均为 `3025792adb0b7072ace08bf5726d341de32f2254612ddec6dd98271a8dd29689`

### Euler Math

- 正式上游页：<https://ctan.org/pkg/euler-math>
- 临时下载包：`https://mirrors.ctan.org/fonts/euler-math.zip`
- CTAN 页面版本：`0.75`
- CTAN 页面发布日期：`2026-02-18`
- 维护者：`Daniel Flipo`
- 现实说明：本轮未发现与 CTAN 发布同等级的官方 Git release 固定点，因此版本锚点使用 CTAN 发布版本本身。

### Asana Math

- 正式上游页：<https://ctan.org/pkg/asana-math>
- 临时下载包：`https://mirrors.ctan.org/fonts/Asana-Math.zip`
- CTAN 页面版本：`000.962`
- CTAN 页面发布日期：`2025-11-19`
- 维护者：`Apostolos Syropoulos`
- 现实说明：CTAN 下载路径区分大小写，`asana-math.zip` 返回 404，`Asana-Math.zip` 为实际发布包。

## 文件大小

| 文件 | 大小 |
| --- | ---: |
| `xits.zip` | `974672` bytes |
| `euler-math.zip` | `1884578` bytes |
| `Asana-Math.zip` | `865740` bytes |
| `XITSMath-Regular.otf` | `548096` bytes |
| `Euler-Math.otf` | `438432` bytes |
| `Asana-Math.otf` | `435872` bytes |

## 本轮统一渲染所用临时字体路径

为避免 SwiftMath 内置旧版字体影响视觉结论，本轮只在 `/tmp` 的临时 SwiftMath 副本中替换了三份资源：

- `/tmp/SwiftMath-vendoring-audit/Sources/SwiftMath/mathFonts.bundle/xits-math.otf`
- `/tmp/SwiftMath-vendoring-audit/Sources/SwiftMath/mathFonts.bundle/Euler-Math.otf`
- `/tmp/SwiftMath-vendoring-audit/Sources/SwiftMath/mathFonts.bundle/Asana-Math.otf`

并使用同目录脚本重新生成：

- `xits-math.plist`
- `Euler-Math.plist`
- `Asana-Math.plist`

脚本：

- `/tmp/SwiftMath-vendoring-audit/Sources/SwiftMath/mathFonts.bundle/math_table_to_plist.py`

以上修改仅存在于 `/tmp`，不属于正式仓库变更。
