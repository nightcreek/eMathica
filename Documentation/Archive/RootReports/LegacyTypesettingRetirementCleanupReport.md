# Legacy Typesetting Retirement & Architecture Cleanup Report

Date: 2026-08-21

## Legacy reference audit

Before cleanup, `FormulaTypesettingEngine`, `FormulaTypesettingBox`,
`FormulaTypesettingRenderer`, and `legacyTypesetting` appeared in four groups:

| Category | Disposition |
|---|---|
| Production runtime | `FormulaDisplayView` legacy branch, `FormulaTypesettingView`, CoreText metrics, bitmap renderer, and comparison view — removed |
| Configuration/debug | `FormulaDisplayRenderingMode`, `typesettingPipelineEnabled`, Workspace runtime override, renderer selector/trace branch — removed |
| Dedicated tests | Engine, box, hit-test, cursor, comparison, metrics and MathInput Typesetting integration tests — retired with the implementation |
| Historical documents | Earlier Phase X+4/X+5 reports retain historical references; current architecture document is explicitly superseded |

## Deleted content

- Entire `Sources/EMathicaFormulaDisplayCore/Typesetting/` implementation:
  `FormulaTypesettingEngine`, `FormulaTypesettingBox`, CoreText metrics,
  CoreGraphics renderer, bitmap factory, cursor/hit-test support, style, and
  pipeline comparison.
- `FormulaTypesettingView` and `FormulaTypesettingComparisonView`.
- Runtime renderer mode/feature-flag configuration and the former
  `legacyTypesetting` route.
- Dedicated Typesetting test suites and the MathInput-to-Typesetting
  integration suite.

## Retained verification

- Editable box/layout/renderer and visual tests remain.
- FormulaDisplay tests now assert that `FormulaDisplayView` contains no
  `FormulaTypesetting` reference and initializes the single editable branch.
- Keyboard semantic rendering coverage now measures the projected document
  using `FormulaReadOnlyRenderProbe`, which is backed by EditableMath layout.
- Existing SwiftMath vendor/font tests remain; the XITS resource and metrics
  bridge were not changed.

## Current architecture

```text
FormulaDisplayDocument
  -> EditableMathTreeMapper
  -> EditableMathBox
  -> EditableMathLayoutEngine
  -> EditableMathLayoutResult
  -> EditableMathRenderer
  -> XITS Math glyph rendering
```

`FormulaDisplayView(markup:)` and `FormulaDisplayView(document:)` always use
this path. DEBUG route evidence is now unambiguous:

```text
[FormulaRendererRoute] renderer=EditableMathRenderer
```

## Documentation

`Documentation/Architecture/EditableMathematicalTypesettingArchitecture.md`
now states the current single-path architecture and marks the older
Typesetting material as historical migration context.

## Validation

```text
EMathicaFormulaDisplayKit
  swift build: success
  swift test: 214 tests, 0 failures

EMathicaWorkspaceKit
  swift build: success
  swift test: 150 XCTest tests, 0 failures
  Swift Testing: 258 tests in 31 suites passed
```

No source occurrence of `FormulaTypesettingEngine`, `FormulaTypesettingBox`,
`FormulaTypesettingRenderer`, `FormulaCoreTextMetricsProvider`, or
`legacyTypesetting` remains. The only match is the negative source assertion
that protects this retirement.

## Next phase

Phase X+9C-6 should calibrate only EditableMathRenderer visual output
(font treatment, spacing, baseline, and mathematical typographic detail).
Phase X+9D should add cursor and hit testing by consuming LayoutResult frames
and anchors; it must not recreate a box model or layout engine.
