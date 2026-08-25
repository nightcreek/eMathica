# Mathematical Semantic Input Normalization Architecture

Phase: X+9C-6B.0  
Date: 2026-08-22

## Outcome

Mathematical input now has a source-independent semantic boundary before it is materialized into the existing mutable editor AST. The implementation does not introduce a Formula Box model and does not use the renderer, font layer, or layout engine for semantic interpretation.

```text
Keyboard / hardware character input / structure key
                         |
                         v
               MathSemanticEditOperation
                         |
                         v
               MathNode + EditorState (cursor-owned)
                         |
                         v
                  MathFormula snapshot
                         |
                         v
              FormulaDisplayBridge / Document

Paste text / LaTeX input
                         |
                         v
    MathematicalSemanticInputNormalizer
                         |
                         v
       MathematicalSemanticExpression
                         |
                         v
    MathematicalSemanticEditorMaterializer
                         |
                         v
               MathNode + EditorState
```

`MathFormula` remains the immutable display snapshot and is not used as an editing surface. `MathNode + EditorState` remains the sole mutable editor state and cursor owner.

## Semantic AST

`MathematicalSemanticExpression` is the normalizer's source-independent AST. Its Phase X+9C-6B.0 subset includes:

- Arithmetic: `add`, `subtract`, `multiply`, `divide`.
- Structural: `power`, `subscripted`, `radical`, `group`, `placeholder`.
- Semantic function: `function(name:argument:)`.
- Formula relation support required by `y=ax+b`: `relation`.
- Atoms: `identifier`, `number`.

It serializes to a canonical LaTeX-like form and lowers to existing `MathFormula` templates:

```text
divide(a, b)        -> MathTemplateFormula.fraction -> FormulaDisplayNode.fraction
power(x, 2)         -> MathTemplateFormula.superscript -> FormulaDisplayNode.superscript
radical(x)          -> MathTemplateFormula.sqrt -> FormulaDisplayNode.sqrt
function(sin, x)    -> MathFormula.function -> FormulaDisplayNode.function
```

No supported normalized form is lowered as raw `/`, `÷`, `√`, or `sin` display text.

## Input normalization

| Input spellings | Unified semantic result |
| --- | --- |
| `a/b`, `a÷b`, `\frac{a}{b}` | `divide(a, b)` |
| `√x`, `sqrt(x)`, `\sqrt{x}` | `radical(x)` |
| `sin`, `\sin`, `sin(x)` | `function("sin", placeholder/x)` |
| `x^2`, `x^{2}` | `power(x, 2)` |
| `y=ax+b` | `relation("=", y, add(multiply(a, x), b))` |

`MathInputSession.paste(_:)` normalizes supported pasted source and materializes it into the current editor AST. `latexin(_:)` uses the normalizer first for this core subset, then retains the existing parser as compatibility fallback for expressions outside the subset.

For ordinary keystrokes, `InputController` now treats `/` and `÷` as fraction insertion, `√` as radical insertion, `^` as power insertion, and `_` as subscript insertion. A completed plain suffix `sin`, `cos`, `tan`, `log`, `ln`, or `exp` is replaced with the same function template used by a structure-keyboard function key. This means plain `s` + `i` + `n` ends at the function argument field rather than as three final display symbols.

## Cursor-aware edit operations

`MathSemanticEditOperation` provides:

```text
insertFraction
insertPower
insertSubscript
insertFunction(name)
insertRadical
```

`MathSemanticEditTransformer.applying(_:to:)` returns a new `EditorState`, so both the editor AST and cursor are explicit in one result.

Implemented operand capture:

```text
y=ax+b| + InsertFraction
  -> y=ax+\frac{b}{|}

x| + InsertPower
  -> x^{|}

x+y| + InsertRadical
  -> x+\sqrt{y|}
```

## FormulaDisplayDocument boundary

The supported normalized session paths reach `FormulaDisplayBridge` through existing `MathFormula.function` and `MathTemplateFormula` cases, therefore produce structural `FormulaDisplayNode.function`, `.fraction`, `.sqrt`, `.superscript`, and `.subscript` nodes. The display bridge itself was deliberately not made a late normalizer: doing so collapses per-character projected sequences and breaks the established decimal/cursor insertion-anchor contract.

Direct callers of `FormulaDisplayView(markup:)` still own their raw markup parsing route. This phase normalizes **MathInput entry paths**; it does not remove the public display parser or change its compatibility behavior.

## Deliberate next boundary

The normalizer solves inconsistent input meaning, not the Phase X+9C-6A.2 mapper gap. `EditableMathTreeMapper` still maps `FormulaDisplayNode.function` and `FormulaDisplayNode.parentheses` to unsupported placeholders. The next semantic expansion should add renderer-independent editable-tree handling for functions and groups/delimiters, then validate the already-stable input structures end-to-end.

## Files changed

- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Semantic/MathematicalSemanticInputNormalizer.swift`
- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Semantic/MathSemanticEditOperation.swift`
- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Engine/MathEditorEngine.swift`
- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/State/MathInputSession.swift`
- `SharedLibraries/EMathicaMathInputKit/Tests/EMathicaMathInputCoreTests/MathematicalSemanticInputNormalizerTests.swift`
- `MathematicalSemanticInputNormalizationArchitectureReport.md`

## Verification

- `swift build` in `EMathicaMathInputKit`: **passed**.
- `MathematicalSemanticInputNormalizerTests`: **9 passed**.
- `FormulaDisplayKit swift test`: **231 passed, 0 failed**.
- `WorkspaceKit swift build && swift test`: **build passed; 258 tests passed**.
- Full `EMathicaMathInputKit swift test`: new semantic tests and all core projection/cursor tests passed, but the package has one unrelated existing UI metric failure:

```text
MathInputKeyboardViewTests.testKeyboardFormulaMetricsKeepParametricTemplateCompact
178.068 is not less than 120.0
```

The failing file and keyboard metric path are outside this phase's modified files; it was reproduced in isolation and was not changed to keep the semantic-input scope intact.
