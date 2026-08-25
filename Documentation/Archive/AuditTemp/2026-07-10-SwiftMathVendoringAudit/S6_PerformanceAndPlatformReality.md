# S6 Performance And Platform Reality

## 1. Commands executed

Upstream:

- `cd /tmp/SwiftMath-vendoring-audit && swift test`
- `cd /tmp/SwiftMath-vendoring-audit-1.7.3 && swift test`

Temporary harness:

- `/tmp/swiftmath_audit_main` using `swift run -c release`
- `/tmp/swiftmath_audit_release` using `swift run -c release`

Local eMathica package:

- `cd SharedLibraries/EMathicaFormulaDisplayKit && swift test`

## 2. Build/test summary

| Target | Result | Notes |
| --- | --- | --- |
| SwiftMath `main` | Pass | `569` tests, `2` skipped, `0` failures |
| SwiftMath `1.7.3` | Fail | `108` tests, `7` failures, font-related |
| Local `EMathicaFormulaDisplayKit` | Pass | `114` tests, `0` failures |

## 3. Platform/export capability audit

| Capability | Status | Evidence | Notes |
| --- | --- | --- | --- |
| UIKit/AppKit view rendering | Upstream has | `MTMathUILabel.swift:51`, README usage examples | Apple platforms only |
| SwiftUI direct wrapper | Not shipped as source target | README examples only | eMathica must provide its own wrapper |
| Offscreen `UIImage`/`NSImage` | Upstream has | `MathImage.swift:58-109` | good for thumbnail/export |
| CoreGraphics draw into context | Upstream has | `display.draw(context)` across display types | useful for PDF/bitmap wrapper |
| Transparent background | Supported | drawing fills only when local background color exists | practical yes |
| High-resolution PNG | Via wrapper | offscreen image + app-side encoding | easy |
| PDF vector context | Via wrapper | display tree draws into `CGContext` | needs eMathica wrapper |
| Dynamic font size | Supported | `fontSize` on `MTMathUILabel` and `MathImage` | real |
| Dark mode | Partial | text/background colors are configurable, no semantic automatic dark-style system | app must set colors |
| Accessibility label | Not built in | no direct accessibility-string layer found | app-side work needed |
| Native non-Apple platforms | Not suitable | CoreText/AppKit/UIKit coupling | out of scope for v1 |

## 4. Main-candidate harness results

Selected results from `main` commit `1d2c90827e9c3908269d810d055fb03b7da5fd53`:

| Case | Status | Total time |
| --- | --- | --- |
| basic arithmetic | ok | `1.425ms` |
| `\dfrac` | ok | `0.090ms` |
| nested sqrt/fraction | ok | `0.591ms` |
| large operators | ok | `0.512ms` |
| `cases` | ok | `0.348ms` |
| `aligned` | ok | `0.121ms` |
| `pmatrix*` | ok | `0.364ms` |
| `smallmatrix` | ok | `0.339ms` |
| long formula | ok | `2.699ms` |
| narrow width | ok | `0.361ms` |

## 5. Performance mini-benchmark

Average times over 20 iterations on the temporary `main` harness:

| Case | Avg parse | Avg layout | Avg draw | Avg total |
| --- | --- | --- | --- | --- |
| short formula | `0.002ms` | `0.076ms` | `0.001ms` | `0.043ms` |
| three-level fraction | `0.005ms` | `0.107ms` | `0.001ms` | `0.062ms` |
| three-level root | `0.005ms` | `0.926ms` | `0.001ms` | `0.477ms` |
| 5x5 matrix | `0.022ms` | `1.186ms` | `0.001ms` | `0.644ms` |
| 10x10 matrix | `0.076ms` | `2.486ms` | `0.001ms` | `1.374ms` |
| long sum/integral | `0.020ms` | `1.114ms` | `0.001ms` | `0.584ms` |

Incremental update test:

- `100` consecutive single-character updates
- average total per update: `0.099ms`
- total: `9.856ms`

Interpretation:

- read-only display is fast enough for per-keystroke refresh at this scale
- layout dominates draw time
- draw itself is cheap once display tree exists

## 6. Main-thread reality

Observed code paths are UI-centric:

- `MTMathUILabel` is a view
- font registration uses CoreText APIs
- AppKit/UIKit image creation occurs in image helpers

Practical reading:

- parse/layout work could potentially be isolated later
- current straightforward integration should assume UI-facing render objects are main-thread sensitive

## 7. Local package contrast

Current eMathica `EMathicaFormulaDisplayKit` test suite is green, but its engine is intentionally simpler:

- parser is custom and limited
- layout is estimated box-based
- cursor and placeholder semantics are already owned locally

Evidence:

- `FormulaDisplayEngine.swift:15-20`
- `FormulaDisplayParser.swift:169-227`
- `FormulaLayoutMetrics.swift:19-22`

Conclusion:

- SwiftMath improves formula coverage and typographic realism
- eMathica already has its own semantic/test shell that should stay in front
