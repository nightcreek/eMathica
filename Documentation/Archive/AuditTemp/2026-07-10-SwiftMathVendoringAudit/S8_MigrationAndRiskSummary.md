# S8 Migration And Risk Summary

## 1. Final conclusion

Verdict: **有条件推荐 vendor**

Why not plain `推荐 vendor` yet:

- source-code license is fine
- actual formula capability on pinned `main` is strong
- but font/resource licensing is not fully mapped
- editor-grade cursor/hit-testing needs a controlled vendor-side adapter or light modifications

## 2. Recommended pinned candidate

- Recommended pin for first implementation audit baseline:
  - `1d2c90827e9c3908269d810d055fb03b7da5fd53`
- Do not pin:
  - floating `main`
  - `1.7.3`

## 3. Migration phases

### 1. Vendor import and notices landing

- Scope:
  - add vendored source target
  - add local third-party notices and license texts
- Done when:
  - package builds
  - notices exist in actual repo
  - Hub index updated
- Rollback:
  - remove vendor target only
- Third-party file modification:
  - maybe no, if importing upstream as-is first

### 2. Upstream build and test reproduction

- Scope:
  - reproduce `main` build/test inside local package
- Done when:
  - vendored package tests pass or mirrored compatibility tests pass
- Rollback:
  - stay on current self-renderer

### 3. Read-only adapter

- Scope:
  - `FormulaDisplayMarkup` -> vendor-backed read-only render path
- Done when:
  - preview path can render existing formula samples
- Rollback:
  - feature flag to old renderer

### 4. A/B comparison path

- Scope:
  - render same markup with old and new engines in tests/screenshots
- Done when:
  - agreed sample set passes
- Rollback:
  - keep vendor disabled per surface

### 5. AST serializer bridge

- Scope:
  - eMathica AST/edit projection -> controlled markup subset
- Done when:
  - object panel and preview formulas are stable
- Rollback:
  - keep old display path for unsupported cases

### 6. Cursor anchor

- Scope:
  - vendor-internal cursor anchor and geometry extraction
- Done when:
  - stable caret position in scripts/fractions/radicals/matrices
- Rollback:
  - editor still uses old self-rendered path

### 7. Placeholder

- Scope:
  - placeholder atom mapping
- Done when:
  - empty numerator/denominator/radicand/cell all visible and clickable
- Rollback:
  - old editor path only

### 8. Selection and hit testing

- Scope:
  - neutral geometry extraction
- Done when:
  - click, drag, and structural selection work
- Rollback:
  - vendor remains read-only display only

### 9. Input-surface switch

- Scope:
  - formula editor surface
- Done when:
  - end-to-end interactive editor stable
- Rollback:
  - feature flag

### 10. Object panel and notebook wider switch

- Scope:
  - object rows, read-only notebook formulas, previews
- Done when:
  - visual regressions cleared

### 11. Export validation

- Scope:
  - thumbnail, PNG, PDF, final app notices
- Done when:
  - export uses correct fonts and legal notices exist

### 12. Old renderer removal

- Scope:
  - remove self-rendered formula core only after parity threshold
- Done when:
  - no dependent surfaces still need old path

## 4. Risk table

| Risk | Level | Evidence |
| --- | --- | --- |
| Upstream maintenance drift | Medium | `1.7.3..main` is very large; future rebases cost real work |
| Vendoring upgrade risk | Medium | many fixes spread across parser/typesetter/tokenization |
| Font license mapping | **Blocking** | 7 bundled fonts not fully mapped from repo-local evidence |
| Font payload size | Medium | 12 bundled fonts + 12 plists |
| Swift version compatibility | Low | tools `5.7`, local builds succeeded |
| iOS/macOS platform divergence | Medium | view wrappers are platform-specific, though Apple-only is viable |
| Cursor anchor complexity | High | needs vendor-internal geometry bridge |
| Hit testing capability | High | `position` is internal; public API alone is insufficient |
| Matrix layout edge cases | Medium | inconsistent columns are accepted, not rejected |
| Incomplete LaTeX error handling | Medium | parser errors exist, but malformed matrix policy may not match eMathica needs |
| Per-keystroke performance | Low-Medium | current harness fast, but real editor path with geometry extraction still unmeasured |
| Multiline formula support | Medium | strong on `main`, but should be locked with local tests |
| Accessibility | Medium | no built-in semantic accessibility layer found |
| Cross-platform reuse outside Apple | High | CoreText/AppKit/UIKit coupling |
| Long-term local fork maintenance | High | editor-specific modifications will create a fork seam |

## 5. Required blockers before actual integration

Must resolve first:

1. map every bundled font to exact source and license
2. decide final pinned commit
3. define vendor target as internal-only dependency
4. design eMathica-owned geometry adapter API
5. choose whether cursor is injected as:
   - internal markup command
   - direct math-list anchor

## 6. Recommendation summary

### Recommendation category

- **有条件推荐 vendor**

### Conditions

- use pinned `main` commit, not `1.7.3`
- keep eMathica public API and AST
- do not leak SwiftMath types outside vendor boundary
- finish font governance before formal import
- expect light SwiftMath modifications or vendor-internal adapter code for cursor/selection
