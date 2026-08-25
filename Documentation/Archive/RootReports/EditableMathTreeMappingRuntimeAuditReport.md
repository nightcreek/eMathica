# EditableMathTree Mapping Runtime Audit

Phase: X+9C-6A.2  
Date: 2026-08-21  
Scope: diagnostics and tests only. No `EditableMathLayoutEngine`, renderer, font, parser, MathInput AST, or Box-model behavior was changed.

## Diagnostic route

```text
FormulaDisplayDocument.root
  -> EditableMathTreeMapper.makeTree(style:)
  -> EditableMathTreeTrace (DEBUG only)
  -> EditableMathLayoutEngine
  -> EditableMathRenderer
```

`FormulaDisplayView.makeEditableMathStorage` now emits the trace before layout when either `FormulaDisplayOptions.debugFramesEnabled` is enabled or the DEBUG process environment contains:

```text
EMATHICA_EDITABLE_TREE_TRACE=1
```

Every trace begins with:

```text
[EditableMathTreeMapper] Trace: X+9C-6A.2 build=<CFBundleVersion|package-debug>
```

and then dumps both the `FormulaDisplayDocument` node tree and the mapped, pre-layout `EditableMathBox` tree. Each editable node includes its `boxType`, semantic role/value, children, and the current frame placeholder (`width=0, height=0, baseline=0`). The trace contains no renderer or layout mutation.

## Representative trace evidence

For a correctly structured fraction script, the document and editable tree have the expected shape:

```text
FormulaDisplayDocument:
  scriptPair
    base: text(x)
    subscript: fraction(text(1), text(2))
    superscript: fraction(text(3), text(4))

EditableMathBox:
  scriptBox
    base: symbolBox(x)
    subscript: fractionBox(symbolBox(1), symbolBox(2))
    superscript: fractionBox(symbolBox(3), symbolBox(4))
```

For raw markup `x^(1/2)`, the current parser produces a `superscript` whose exponent is `parentheses(...)`. The mapper does not support `parentheses`, so the actual editable tree is:

```text
scriptBox
  base: symbolBox(x)
  superscript: unsupportedBox
    semanticType: unsupported(parentheses)
```

The same applies to both script bodies in raw `x_(1/2)^(3/4)`. This is an established Document-to-Tree loss before `EditableMathLayoutEngine` runs; it is not a fraction layout or glyph-rendering result.

## Input and mapping audit

| Input/source form | FormulaDisplayDocument | EditableMathBox result | Finding |
| --- | --- | --- | --- |
| Structured exponent containing structured fraction | `superscript/scriptPair -> fraction` | `scriptBox -> fractionBox` | Preserved correctly. |
| Raw `x^(1/2)` | `superscript -> parentheses` | `scriptBox -> unsupportedBox(parentheses)` | Mapping coverage gap. |
| Structured fraction `(a+b)/(c+d)` equivalent | `fraction -> sequence` children | `fractionBox -> rowBox` children | Preserved correctly. |
| Structured square-root template / `\\sqrt{x}` markup | `sqrt` | `radicalBox` | Preserved correctly. |
| Literal raw `√x` markup | `sequence(raw("√"), text("x"))` | `rowBox(symbolBox raw √, symbolBox x)` | Literal glyph is not a structured sqrt command. |
| MathInput function template (`sin`, `cos`, `tan`, `log`, `ln`) | `function(name:arguments:)` | `unsupportedBox(function(name))` | Definite mapper gap. |
| Plain text `sin` | symbol text, not `function` | `symbolBox("sin")` | No input normalization into a function template. |

The MathInput projection itself preserves structured function semantics: function templates become `MathFormula.function`, and `FormulaDisplayBridge` converts that to `FormulaDisplayNode.function`. The loss is at `EditableMathTreeMapper`, which intentionally maps every `.function` to `placeholderBox(.unsupported("function(name)"))`.

There is currently no `functionBox` case in `EditableMathBox`; adding one would be a Box-model change and is outside this diagnostic phase.

## Tests and build evidence

- Added `EditableMathTreeMappingTraceTests` (6 tests): structured script/fraction preservation, raw script loss, combined scripts, structured/literal radical forms, function fallback, and plain-text versus semantic-function paths.
- `swift test --filter EditableMathTreeMappingTraceTests`: **6 passed, 0 failed**.
- `EMathicaFormulaDisplayKit`: `swift test`: **231 passed, 0 failed**.
- `EMathicaWorkspaceKit`: `swift build && swift test`: **build succeeded; 258 tests passed**. The initial sandboxed command could not write Xcode's shared clang module cache; the rerun with that cache available succeeded. Existing unrelated compiler warnings remain.

## Files changed

- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Editable/EditableMathTreeTrace.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaDisplayView.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Tests/EMathicaFormulaDisplayCoreTests/EditableMathTreeMappingTraceTests.swift`
- `EditableMathTreeMappingRuntimeAuditReport.md`

## Required answers

1. **Does `x^(1/2)` enter the correct `scriptBox + fractionBox`?**  
   **No for the current raw-markup form.** It reaches `scriptBox`, but `(1/2)` is a `parentheses` document node and becomes `unsupportedBox(parentheses)`. **Yes only when upstream supplies a structured fraction as the script field.**

2. **Does a radical enter `radicalBox`?**  
   **Yes for the structured square-root input path** (`MathInput` sqrt template or `\\sqrt{x}`). **No for literal raw `√x` markup**, which is currently just raw glyph text followed by `x`.

3. **Do `sin` / `cos` / `log` enter `functionBox`?**  
   **No.** Structured function input reaches `FormulaDisplayNode.function`, then intentionally becomes `unsupportedBox(function(...))`; no `functionBox` exists. Plain typed `sin` remains ordinary symbol text and is not normalized into a function structure.

4. **Where do the current reported failures originate?**  
   **A. Input / Mapping**, specifically parser/normalization form plus the unsupported branches of `EditableMathTreeMapper`. This audit found no new evidence implicating B (`EditableMathLayoutEngine`) or C (`EditableMathRenderer`) for these cases. The prior geometry trace remains the evidence that the renderer consumes layout geometry without a duplicate coordinate transform or baseline recalculation.

## Runtime collection procedure

Run a DEBUG app with `EMATHICA_EDITABLE_TREE_TRACE=1`, then exercise the actual FormulaEditingDisplayView with structured fraction, sqrt, and function keyboard templates. Capture the `[EditableMathTreeMapper] Trace: X+9C-6A.2` identity followed by `[EditableMathTreeTrace]`. This audit adds the required hooks but does not claim an iOS-device trace capture, because no simulator/device interaction was performed in this phase.

## Next repair boundary

The next phase should decide the supported semantic surface deliberately: delimiter nodes required inside scripts, structured function representation, and any user-input normalization policy. It should add mapper support and regression tests at the Document-to-EditableMathBox boundary, then rerun the existing layout/renderer geometry tests. No layout or renderer correction is justified from the evidence above.
