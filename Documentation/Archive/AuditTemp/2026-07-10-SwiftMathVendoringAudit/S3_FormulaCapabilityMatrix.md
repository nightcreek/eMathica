# S3 Formula Capability Matrix

## 1. Validation method

Evidence sources used together:

- upstream code inspection
- upstream `swift test`
- temporary harness against pinned `main` commit `1d2c90827e9c3908269d810d055fb03b7da5fd53`
- temporary contrast harness against tag `1.7.3`

Harness result legend:

- `ok`
- `parser_error`
- `render_error`
- `partial_no_image`
- `silent_failure`

## 2. Core matrix

| Capability | `main` status | `1.7.3` status | Evidence | eMathica v1 need |
| --- | --- | --- | --- | --- |
| Plain variables/numbers | Supported | Supported | harness `basic_arithmetic` | Yes |
| Four operations | Supported | Supported | harness `basic_arithmetic` | Yes |
| `\frac` | Supported | Supported | upstream tests + local package already uses `\frac` style semantics | Yes |
| `\dfrac` | Supported | Missing | `main` harness `fraction_display` ok; `1.7.3` parser error | Yes |
| `\tfrac` | Supported | likely missing with `dfrac` family | `MTMathListBuilder.swift:800-814` on `main`; absent in release harness path reality | Yes |
| `\cfrac` | Supported | weaker/uncertain | `MTMathListBuilder.swift:776-799` on `main`; harness `continued_fraction` ok | Nice to have |
| `\sqrt{}` | Supported | Supported | harness `sqrt_nested` | Yes |
| `\sqrt[n]{}` | Supported | Supported | upstream tests and harness nested cube root | Yes |
| Nested radicals | Supported | Supported | harness `sqrt_nested`, `deep_nesting` | Yes |
| Superscript | Supported | Supported | harness `scripts` | Yes |
| Subscript | Supported | Supported | harness `scripts` | Yes |
| Script pair | Supported | Supported | harness `scripts`; upstream tests | Yes |
| Auto delimiters `\left...\right` | Supported | Supported | harness `auto_delimiters`; dedicated left/right tests on `main` | Yes |
| Large operators | Supported | Supported | harness `large_ops`; operator tables in factory | Yes |
| `\sum` | Supported | Supported | `MTMathAtomFactory.swift:457-459` | Yes |
| `\prod` | Supported | Supported | `MTMathAtomFactory.swift:457-459` | Yes |
| `\lim` | Supported | Supported | `MTMathAtomFactory.swift:445-454` | Yes |
| `\int`, `\iint`, `\iiint`, `\iiiint` | Supported | Supported | `MTMathAtomFactory.swift:460-464`; harness `large_ops` | Yes |
| Greek letters | Supported | Supported | harness `greek_bold_vec`; local eMathica parser tests are far more limited | Yes |
| Vector / bold symbols | Supported | Supported | harness `greek_bold_vec`; many upstream tests | Yes |
| `cases` | Supported | Supported | harness `cases`; `MTMathAtomFactory.swift:1101-1115` | Yes |
| `aligned` | Supported | Supported | harness `aligned`; `MTMathAtomFactory.swift:1037-1068` | Yes |
| General multiline width-constrained rendering | Supported | much weaker | `main` tokenization path + many `MTMathUILabelLineWrappingTests`; release lacks that scale of coverage | Yes |

## 3. Matrix family

| Matrix form | `main` | `1.7.3` | Evidence | Need |
| --- | --- | --- | --- | --- |
| `matrix` | Supported | Supported | harness `matrix` | Yes |
| `pmatrix` | Supported | Supported | harness `pmatrix` | Yes |
| `bmatrix` | Supported | likely supported | harness `bmatrix` | Yes |
| `vmatrix` | Supported | likely supported | harness `vmatrix` | Yes |
| `Vmatrix` | Supported | likely supported | harness `Vmatrix` | Yes |
| `matrix*` alignment variants | Supported | Missing/uncertain | `MTMathAtomFactory.swift:963-969` on `main` | Yes |
| `pmatrix*` | Supported | Missing | harness `pmatrix_star` | Yes |
| `smallmatrix` | Supported | Missing | harness `smallmatrix`; `MTMathAtomFactory.swift:962,1007-1018` | Yes |
| Nested fraction/root in matrix cell | Supported | not verified | harness `matrix_nested_content` | Yes |

## 4. Edge input reality on `main`

| Input | Result | Evidence |
| --- | --- | --- |
| empty string | renders zero-size empty output | harness `empty_string` |
| whitespace only | renders zero-size empty output | harness `whitespace_only` |
| invalid command | parser error | harness `invalid_command` |
| missing brace | parser error | harness `missing_brace` |
| unclosed environment | parser error | harness `unclosed_env` |
| inconsistent matrix columns | accepted and rendered | harness `inconsistent_matrix` |
| unmatched `\left/\right` | parser error | harness `unpaired_left_right` |
| unicode math chars | partially renders | harness `unicode_math_chars` produced tiny output, so acceptance exists but typography breadth needs deeper audit |
| long formula | renders | harness `long_formula` |
| deep nesting | renders | harness `deep_nesting` |
| narrow width | renders under width constraint | harness `narrow_width` |

Important caveat:

- inconsistent matrix columns are not rejected in `main`; they are rendered.
- this is not a crash, but it means row-shape normalization policy should be explicitly decided by eMathica adapter/tests.

## 5. Release-vs-main decision evidence

Minimal but decisive contrast:

- `1.7.3` rejected `\dfrac`
- `1.7.3` rejected `pmatrix*`
- `1.7.3` rejected `smallmatrix`
- `main` accepted all three

This is enough to say:

- `1.7.3` does not satisfy eMathica v1 formula needs as stated in this audit.
- `main` does satisfy the first-pass formula set for read-only display.

## 6. eMathica v1 fit

### Supported enough for v1 display path

- fraction family
- radicals including degree
- script pairs
- matrix family including starred/aligned variants on `main`
- piecewise / aligned
- large operators
- constrained width display

### Still needs eMathica-side validation after vendoring

- exact matrix cell alignment policy
- placeholder and cursor visual semantics
- hit testing metadata extraction
- export consistency with object-panel / thumbnail sizes
- malformed matrix policy
