# S4 Font And Resource License Audit

## 1. Resource inventory

Discovered in `Sources/SwiftMath/mathFonts.bundle/`:

- Fonts: `12`
- Font metric plists: `12`
- License texts: `3`
- helper script: `1`

License texts present:

- `LICENSE`
- `OFL.txt`
- `GUST-FONT-LICENSE.txt`

## 2. Confirmed repository-local license texts

### `OFL.txt`

Reality from file text:

- SIL Open Font License 1.1 text is present
- allows use, study, copy, merge, embed, modify, redistribute, sell with software
- modified versions cannot use Reserved Font Name without permission
- Evidence: `OFL.txt:19-39`, `OFL.txt:61-88`

### `GUST-FONT-LICENSE.txt`

Reality from file text:

- distributed/modified under LPPL 1.3c or later
- requests renaming for derived works, but states that request is not legally required
- Evidence: `GUST-FONT-LICENSE.txt:10-19`

### `mathFonts.bundle/LICENSE`

Reality from file text:

- MIT license
- `Copyright (c) 2013 MathChat`
- Evidence: `mathFonts.bundle/LICENSE:1-20`

Important note:

- this file does not by itself prove that all 12 bundled fonts are MIT
- it only proves one MathChat-associated bundled resource license text exists

## 3. Per-font status

| Font | File | Repo-local mapping status | License status | App embed/redistribute status | Notes |
| --- | --- | --- | --- | --- | --- |
| Latin Modern Math | `latinmodern-math.otf` | Confirmed by README | GUST | Likely yes under GUST/LPPL conditions | `README.md:704-709` |
| TeX Gyre Termes Math | `texgyretermes-math.otf` | Confirmed by README | GUST | Likely yes under GUST/LPPL conditions | `README.md:709-710` |
| XITS Math | `xits-math.otf` | Confirmed by README | OFL | Yes, subject to OFL/RFN conditions | `README.md:711-712` |
| KpMath Light | `KpMath-Light.otf` | Confirmed by README | OFL | Yes, subject to OFL/RFN conditions | `README.md:713-714` |
| KpMath Sans | `KpMath-Sans.otf` | Confirmed by README | OFL | Yes, subject to OFL/RFN conditions | `README.md:713-714` |
| Asana Math | `Asana-Math.otf` | Not mapped in repo docs | Unconfirmed from repo-local evidence | Unknown until mapped | No explicit local mapping found |
| Euler Math | `Euler-Math.otf` | Not mapped in repo docs | Unconfirmed from repo-local evidence | Unknown until mapped | No explicit local mapping found |
| Fira Math | `FiraMath-Regular.otf` | Not mapped in repo docs | Unconfirmed from repo-local evidence | Unknown until mapped | No explicit local mapping found |
| Garamond Math | `Garamond-Math.otf` | Not mapped in repo docs | Unconfirmed from repo-local evidence | Unknown until mapped | No explicit local mapping found |
| Lete Sans Math | `LeteSansMath.otf` | Not mapped in repo docs | Unconfirmed from repo-local evidence | Unknown until mapped | No explicit local mapping found |
| Libertinus Math | `LibertinusMath-Regular.otf` | Not mapped in repo docs | Unconfirmed from repo-local evidence | Unknown until mapped | No explicit local mapping found |
| Noto Sans Math | `NotoSansMath-Regular.otf` | Not mapped in repo docs | Unconfirmed from repo-local evidence | Unknown until mapped | No explicit local mapping found |

## 4. Resource governance conclusion

What is confirmed:

- SwiftMath source code license is MIT
- at least three different license texts exist in the bundled resources
- not all fonts share the same license

What is not confirmed:

- exact license mapping for 7 bundled fonts
- whether all bundled fonts may be redistributed in final app under the exact current filenames
- whether any Reserved Font Name restrictions apply to fonts not mapped in repo text

## 5. eMathica action required before vendoring

Must complete before formal import:

- identify upstream source URL for every bundled font
- identify exact license for every bundled font
- record whether app embedding is allowed
- record whether modified redistribution is allowed
- record whether Reserved Font Name or rename constraints apply
- decide whether to vendor all fonts or only the minimum subset

## 6. Practical recommendation

- For eMathica v1, prefer minimizing bundled fonts.
- Start with one confirmed primary font if possible.
- Do not vendor the full font bundle into the formal repository until each font is mapped to:
  - source
  - exact license
  - redistribution rule
  - modification rule
  - name-retention rule

Current audit verdict on fonts:

- **Not all font licenses are confirmed.**
- This remains a blocking governance item for formal vendoring.
