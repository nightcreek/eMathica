# EditableMathRenderer Full Replacement Report

## Status: migration gate not passed — legacy removal not performed

Phase X+9C-3.1 preview cleanup is complete, but the requested X+9C-4 removal
cannot safely be executed from the current source under its stated constraints.
No default renderer, legacy runtime route, or Typesetting source was removed.

## Evidence

`EditableMathTreeMapper` currently supports only:

```text
sequence, text, operatorSymbol, fraction, sqrt, nthRoot,
superscript, subscript, scriptPair, placeholder, cursor,
insertionMarker, raw
```

It maps these fifteen production `FormulaDisplayNode` families to
`placeholderBox(.unsupported(...))`:

```text
function, matrix, cases, limit, largeOperator, integral,
parentheses, brackets, braces, absoluteValue, accent,
parametric2D, parametric3D, piecewise, error
```

The preview cleanup intentionally replaces that internal placeholder with a
neutral XITS `?`; it is a safe presentation fallback, not an implementation of
the missing mathematics. Setting the global default to Editable now and
deleting Typesetting would therefore silently replace valid existing formula
structures with `?` on the plane, notebook, object-list, and keyboard paths.

The current Typesetting implementation still has active source dependencies:

- `FormulaTypesettingBox.swift`
- `FormulaTypesettingEngine.swift`
- `FormulaTypesettingView.swift`
- `FormulaTypesettingCursorGeometry.swift`
- `FormulaTypesettingHitTarget.swift`
- `FormulaTypesettingBitmapFactory.swift`
- `FormulaDisplayView.swift`

The existing package test suite also explicitly verifies the legacy route and
Typesetting cursor/hit-test behavior. Deleting it before equivalent Editable
support exists would invalidate those product contracts rather than complete a
safe migration.

## Why this is outside the requested cleanup scope

The missing fifteen node families require structure mapping, mathematical
placement, decorations, and renderer fixtures. That necessarily changes the
Editable layout algorithm and expands Box-tree behavior, which Phase X+9C-3.1
explicitly prohibits. A generic fallback marker cannot meet the Phase X+9C-4
requirement that all FormulaDisplay content preserve its mathematical form.

## Required next migration stage

1. Implement and test Editable mapping/layout/rendering for all fifteen
   unsupported node families, beginning with delimiters, function, large
   operators, integral, matrix/cases, and accents.
2. Add representative end-to-end fixtures for every FormulaDisplay surface and
   prove no unsupported kind reaches production default rendering.
3. Change defaults to `.editableMathRenderer`, remove the Developer route
   selector, then delete the Typesetting runtime path and its tests in one
   migration revision.
4. Re-run package tests plus a fresh App deployment before declaring full
   replacement.

Until those prerequisites are met, retaining the explicit legacy route is the
only behavior that preserves all existing formula content.
