# S1 Upstream And License Audit

## 1. Audit scope

- Upstream repository: `https://github.com/mgriebling/SwiftMath`
- Local read-only audit clones:
  - `main`: `/tmp/SwiftMath-vendoring-audit`
  - `1.7.3`: `/tmp/SwiftMath-vendoring-audit-1.7.3`
- eMathica policy files read first:
  - `eMathica-Hub/languages/zh-CN/Policies/KnowledgeStandard.md`
  - `eMathica-Hub/languages/zh-CN/Policies/ThirdPartyOpenSourceGovernance.md`

## 2. Upstream candidates

| Role | Ref | Commit | Date | Reality |
| --- | --- | --- | --- | --- |
| Stable candidate | `1.7.3` | `fa8244ed032f4a1ade4cb0571bf87d2f1a9fd2d7` | 2025-08-03 | Latest formal tag found locally |
| Frontier candidate | `main` | `1d2c90827e9c3908269d810d055fb03b7da5fd53` | 2026-06-29 | Current default-branch HEAD |

Additional upstream facts:

- Default branch: `main`
- Swift tools version: `5.7`
  - Evidence: `Package.swift:1`
- Minimum platforms:
  - iOS 11
  - macOS 12
  - Evidence: `Package.swift:9`
- Products and targets:
  - one library product `SwiftMath`
  - one source target `SwiftMath`
  - one test target `SwiftMathTests`
  - no external package dependencies
  - Evidence: `Package.swift:10-31`

## 3. Maintenance state

- `main` is actively maintained.
  - Evidence: `git log -1 --format='%H %ci %s'` on `main` produced `1d2c90827e9c3908269d810d055fb03b7da5fd53 2026-06-29 ... fix/issue-66-left-right-duplication`.
- `1.7.3..main` contains substantial drift.
  - Evidence: `git diff --stat 1.7.3..main` shows `61 files changed, 18744 insertions(+), 1615 deletions(-)`.
- Mainline changes are not cosmetic only. They include parser, matrix, line wrapping, tokenization, display generation, and large test additions.
  - Evidence: diff hits in:
    - `Sources/SwiftMath/MathRender/MTMathListBuilder.swift`
    - `Sources/SwiftMath/MathRender/MTMathAtomFactory.swift`
    - `Sources/SwiftMath/MathRender/MTMathUILabel.swift`
    - `Sources/SwiftMath/MathRender/MTTypesetter.swift`
    - `Sources/SwiftMath/MathRender/Tokenization/*`
    - `Tests/SwiftMathTests/*`

## 4. Build and test reality

### `main`

- Command: `cd /tmp/SwiftMath-vendoring-audit && swift test`
- Result: success
- Reality:
  - `569` tests executed
  - `2` skipped
  - `0` failures

### `1.7.3`

- Command: `cd /tmp/SwiftMath-vendoring-audit-1.7.3 && swift test`
- Result: failed
- Reality:
  - `108` tests executed
  - `7` failures
  - failures concentrated in `MathFontTests.testMathFontScript`

Conclusion:

- The formal tag is not the healthiest candidate in current macOS reality.
- Mainline is materially better tested and locally passes.

## 5. Why release is weaker for eMathica v1

Real capability regression evidence from the same temporary harness:

| Case | `main` | `1.7.3` | Evidence |
| --- | --- | --- | --- |
| `\dfrac` | Works | Parser error `Invalid command \dfrac` | temporary harness output |
| `pmatrix*` | Works | Parser error | temporary harness output |
| `smallmatrix` | Works | `Unknown environment smallmatrix` | temporary harness output |
| matrix family baseline support | Present | Partial | `MTMathAtomFactory.swift:955-1036` on `main` |

Recommendation from version reality alone:

- Do not pin v1 to `1.7.3`.
- If SwiftMath is adopted, pin to a reviewed `main` commit, not the latest moving branch name.

## 6. Source license

- Repository license: MIT
  - Evidence: root `LICENSE`
  - Copyright line:
    - `Copyright (c) 2023 Computer Inspirations`
- MIT permissions cover:
  - use
  - copy
  - modify
  - merge
  - publish
  - distribute
  - sublicense
  - sell
- MIT obligation:
  - preserve copyright notice and permission notice

This is compatible with vendor, modification, and app redistribution, provided notices are preserved.

## 7. Upstream derivation chain

- SwiftMath explicitly states it is a Swift translation of `iosMath` v0.9.5.
  - Evidence: `README.md` project introduction
- Many files preserve derivation language such as:
  - `Translated from an Objective-C implementation by Kostub Deshmukh.`
  - Evidence examples:
    - `Sources/SwiftMath/MathRender/MTBezierPath.swift:1-6`
    - `Sources/SwiftMath/MathRender/MTMathListBuilder.swift:1-6`
    - `Sources/SwiftMath/MathRender/MTMathListDisplay.swift:1-6`

Audit implication:

- eMathica cannot treat SwiftMath as wholly original upstream-independent code.
- Vendor records should keep both:
  - SwiftMath upstream identity
  - preserved file-level derivation statements where present

## 8. File-level header reality

Swift source count under `Sources/SwiftMath`: `28`

Header classification from first 8 lines:

| Category | Count | Reality |
| --- | --- | --- |
| Has MIT/license text in file header | 21 | usually also includes translation note |
| Has explicit `Translated from ...` | 15 | good provenance retention |
| Only `Created by ...` without MIT/source header | 5 | vendor-time source header required by eMathica policy |
| No useful header at all | 1 | vendor-time source header required |

Files with only `Created by ...` style header:

- `Sources/SwiftMath/MathBundle/MTFontMathTableV2.swift`
- `Sources/SwiftMath/MathBundle/MTFontV2.swift`
- `Sources/SwiftMath/MathBundle/MathFont.swift`
- `Sources/SwiftMath/MathBundle/MathImage.swift`
- `Sources/SwiftMath/MathRender/MTMathImage.swift`

File with effectively no provenance/license header:

- `Sources/SwiftMath/MathRender/RWLock.swift`

eMathica governance consequence:

- these files cannot be vendor-copied blindly
- they need repository-local source headers added during vendoring
- original upstream commit and local notice path must be recorded

## 9. Font/resource license reality

Bundled font files discovered in `Sources/SwiftMath/mathFonts.bundle/`:

- `Asana-Math.otf`
- `Euler-Math.otf`
- `FiraMath-Regular.otf`
- `Garamond-Math.otf`
- `KpMath-Light.otf`
- `KpMath-Sans.otf`
- `LeteSansMath.otf`
- `LibertinusMath-Regular.otf`
- `NotoSansMath-Regular.otf`
- `latinmodern-math.otf`
- `texgyretermes-math.otf`
- `xits-math.otf`

License texts present in the bundle:

- `LICENSE`
  - MIT
  - `Copyright (c) 2013 MathChat`
- `OFL.txt`
  - SIL Open Font License 1.1 text
  - includes Reserved Font Name constraints
- `GUST-FONT-LICENSE.txt`
  - LPPL/GUST family license text

Confirmed mapping from repository text only:

- `latinmodern-math.otf` -> GUST
  - Evidence: `README.md:704-714`
- `texgyretermes-math.otf` -> GUST
  - Evidence: `README.md:704-714`
- `xits-math.otf` -> OFL
  - Evidence: `README.md:711-712`
- `KpMath-Light.otf` -> OFL
  - Evidence: `README.md:713-714`
- `KpMath-Sans.otf` -> OFL
  - Evidence: `README.md:713-714`

Not fully confirmed from repository-local evidence:

- `Asana-Math.otf`
- `Euler-Math.otf`
- `FiraMath-Regular.otf`
- `Garamond-Math.otf`
- `LeteSansMath.otf`
- `LibertinusMath-Regular.otf`
- `NotoSansMath-Regular.otf`

Conclusion:

- Source-code license is confirmed.
- Font/resource licensing is not fully confirmed.
- This is a real governance blocker before official vendoring.

## 10. Final version recommendation

### Stable candidate

- `1.7.3`
- commit `fa8244ed032f4a1ade4cb0571bf87d2f1a9fd2d7`
- status: not recommended for eMathica v1 pinning

Why:

- local `swift test` failures
- missing formula features important to v1
- weaker public API on macOS than current `main`

### Frontier candidate

- `main`
- commit `1d2c90827e9c3908269d810d055fb03b7da5fd53`
- status: recommended candidate for further controlled vendoring review

Why:

- locally healthy tests
- actual support for `\dfrac`, starred matrices, `smallmatrix`, line wrapping fixes
- much stronger evidence base for matrix and narrow-width rendering

### Overall conclusion

- SwiftMath is license-compatible for vendor at source-code level.
- SwiftMath is not ready for direct formal vendoring until font mapping is completed.
- If eMathica proceeds, it should pin a fixed reviewed `main` commit, not `1.7.3`, and not the symbolic branch name `main`.
