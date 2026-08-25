# S5 Cursor Placeholder Hit Testing Feasibility

## 1. Local eMathica baseline

Current `EMathicaFormulaDisplayCore` already models cursor and placeholder explicitly:

- `FormulaDisplayNode.cursor`
- `FormulaDisplayNode.placeholder`
- Evidence: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Model/FormulaDisplayNode.swift:19-36`

Current local layout metrics also encode explicit cursor/placeholder geometry:

- `cursorWidth`
- `placeholderWidth`
- `placeholderHeight`
- Evidence: `FormulaLayoutMetrics.swift:19-22`

Implication:

- eMathica should keep ownership of cursor/placeholder semantics.
- SwiftMath should become the rendering backend, not the owner of editing semantics.

## 2. SwiftMath placeholder reality

SwiftMath already has internal placeholder support at the atom level.

Evidence:

- atom type:
  - `MTMathList.swift:41-42`
- factory helpers:
  - `MTMathAtomFactory.swift:697-727`

What this means:

- placeholder is not foreign to the engine
- placeholder in fractions/radicals already has a real upstream representation

## 3. Cursor feasibility

### Best insertion layer

Recommended insertion layer: **math-list atom layer plus package-internal geometry side table**

Why:

- parser-only approach would force fake LaTeX commands through external markup
- display-only overlay approach loses structural position identity
- math-list atom insertion preserves structure before typesetting

Recommended representation:

- define a custom zero-width cursor anchor atom inside the vendor target
- typeset it into a display node with:
  - zero or near-zero width
  - stable baseline
  - stable parent path metadata

### Can it be zero-width?

- Feasible, but likely safer as near-zero-width than literally invisible to every spacing rule.
- Evidence:
  - upstream spacing table already special-cases atom categories in `MTTypesetter.swift:50-89`
  - placeholder is treated as ordinary there; a cursor anchor would need its own handling or a package-internal side-table path

### Can it produce stable coordinates?

Likely yes, with vendor modifications.

Why:

- display nodes carry:
  - `ascent`
  - `descent`
  - `width`
  - `range`
  - nested display structure
  - Evidence: `MTMathListDisplay.swift:85-104`, `MTMathListDisplay.swift:231-316`
- radicals and fractions already explicitly reposition nested children to support cursor logic
  - Evidence:
    - `MTMathListDisplay.swift:517-521`
    - comment says positioning is chosen so the cursor position finding algorithm works correctly

### Left/right affinity

Not solved out of the box.

Needed approach:

- eMathica keeps logical cursor affinity in its own editing state
- vendor adapter converts one logical cursor position into:
  - before-atom anchor
  - after-atom anchor
  - numerator-start / denominator-start / cell-start anchor

Conclusion:

- affinity should remain an eMathica concern, not a SwiftMath concern

## 4. Do we need to modify SwiftMath for cursor?

### Minimal answer

- Yes, if we want stable package-internal geometry extraction for cursor and selection.

### Why modification is needed

Public API gap observed in temporary harness:

- `MTDisplay.position` is not public outside the module
- `MTFontManager.fontManager` is not public outside the module
- temporary external harness hit these visibility walls immediately

Implication:

- if SwiftMath is vendored into its own internal target and used only through public upstream APIs, business code cannot access enough geometry for editor interactions
- therefore an internal adapter in the vendor target must expose neutral geometry, or SwiftMath must be lightly modified inside the vendor boundary

## 5. Placeholder strategy

Recommended strategy: **custom atom for editable live display, controlled serialization for export**

Why:

- upstream already supports placeholder atoms
- overlay-only placeholders are harder to hit-test and select inside fractions/radicals/matrices
- LaTeX-only placeholder commands would pollute export strings if not carefully stripped

Recommended flow:

- eMathica AST / edit state owns placeholder nodes
- adapter builds SwiftMath math-list with placeholder atoms
- export serializer omits live placeholder syntax from final saved/published LaTeX

This satisfies:

- visible
- clickable
- highlightable
- no accidental semantic meaning

## 6. Selection and hit testing feasibility

### What exists already

Display tree already stores enough structure to make selection feasible:

- `range` on each display
- `subDisplays` tree
- `atoms` for line displays
- `displayBounds()` helper on base display

Evidence:

- `MTMathListDisplay.swift:55-58`
- `MTMathListDisplay.swift:93-98`
- `MTMathListDisplay.swift:128-137`
- `MTMathListDisplay.swift:247-316`

### Main obstacle

- `position` is internal, not public
- geometry is therefore accessible only inside the module

### Feasible minimal modification

Add package-internal adapter utilities inside vendored target to walk display tree and emit neutral metadata:

- node id / atom path
- bounds rect
- baseline
- ascent/descent
- structural role
  - base
  - superscript
  - subscript
  - numerator
  - denominator
  - radicand
  - matrix cell

This should be emitted as eMathica-owned structs, not as public `MT*` types.

## 7. Matrix cell hit testing

Feasible, but requires module-internal traversal.

Reasons:

- matrixes are built as tables first, then laid out into nested display rows and columns
- row/column displays have synthetic range normalization in some paths
  - Evidence: `MTMathListDisplay.swift:345-356`
  - Evidence: `MTTypesetter.swift:1882-1906`

Risk:

- relying purely on text `range` may be insufficient for precise cell identity

Recommendation:

- expose explicit matrix row/column metadata in the adapter layer during traversal
- do not build cell selection purely from flat character ranges

## 8. Final feasibility conclusion

| Topic | Feasibility | Reality |
| --- | --- | --- |
| Cursor anchor | Medium-high | feasible with vendor-side adapter, not public-API-only |
| Placeholder | High | upstream atom support already exists |
| Selection | Medium | geometry exists, but must be extracted inside module |
| Hit testing | Medium | same issue as selection; matrix cells need extra metadata |
| No-modification path | Low | insufficient for editor-grade interactions |

Bottom line:

- Read-only display vendoring is feasible today.
- Editor-grade cursor/selection needs light controlled vendor modifications or an internal geometry adapter target.
