# Cursor Geometry Implementation Proposal

Date: 2026-07-13  
Scope: design only

## Proposed contract

```text
EditorCursor(path, offset)
    ↓
FormulaInsertionID(path, offset, affinity)
    ↓
FormulaDisplayDocument markers
    ↓
SwiftMath layout
    ↓
FormulaGeometryMap
    ↓
Cursor overlay / tap hit-testing
```

## Why the current implementation is not enough

Current production code only supports:

- one active cursor token
- placeholder anchors
- legacy AST hit regions for tap resolution

It does **not** support:

- all legal insertion positions
- structured anchor IDs after render
- field-aware nearest insertion lookup
- matrix/cases cell geometry map

## Required model additions

### 1. `FormulaInsertionID`

Recommended fields:

- `sourcePath`
- `offset`
- `affinity`

Reason:

- current `FormulaCursorAnchor.id` is string-based and does not expose offset structurally
- tap-to-position needs a stable reverse mapping that does not parse strings

### 2. `FormulaGeometryMap`

Recommended shape:

- `cursorAnchor`
- `placeholderAnchors`
- `insertionAnchors`
- `fieldAnchors`
- `nodeAnchors`

### 3. Separate active and passive insertion markers

Current cursor token uses positive spacing width.

Future split:

- active marker:
  - visible cursor reserve
  - current medium/thick spacing policy
- passive marker:
  - zero-width or near-zero-width structural marker
  - must not spread all inline glyphs apart

## Required vendor-side extension points

### Already present

- dedicated `MTCursorDisplay`
- dedicated `MTPlaceholderDisplay`
- recursive display-tree traversal for nested contexts

### Missing

- generic “editor insertion marker” display class
- extraction of multiple insertion anchors
- extraction of generic field bounds
- extraction of table/cell bounds

## Suggested implementation stages

### Stage A

Expose active cursor geometry to `Editor Preview` as a first-class value.

Definition of done:

- active cursor anchor leaves `FormulaDisplayView`
- preview can render cursor from SwiftMath anchor without legacy caret drawing

### Stage B

Introduce passive insertion marker type.

Definition of done:

- bridge can enumerate all legal insertion points
- markers preserve identity
- formula width does not visibly expand

### Stage C

Build `FormulaGeometryMap`.

Definition of done:

- insertion anchors keyed by stable IDs
- placeholder anchors still preserved
- field-level geometry exists for fractions, radicals, scripts, functions, matrices, cases

### Stage D

Switch tap handling to geometry map.

Definition of done:

- `FormulaEditorView` no longer decides cursor placement from legacy hit regions
- tap resolution uses field-aware nearest insertion anchor

## Key risks

### Risk 1: layout drift from passive insertion markers

Cause:

- current cursor tokenization assigns positive width

Mitigation:

- add a zero-width marker kind instead of reusing current cursor spacing

### Risk 2: table/cases cell geometry remains opaque

Cause:

- current extraction only exposes cursor/placeholder anchors

Mitigation:

- add explicit traversal and cell-bound capture in vendor display walk

### Risk 3: dual interaction systems diverge

Cause:

- visible SwiftMath layer and hidden `FormulaEditorView` still use separate geometry truths

Mitigation:

- phase out legacy hit regions once insertion geometry map is stable

## Recommendation

Do not begin tap-to-position yet.

First implementation slice should be:

1. surface active `FormulaCursorAnchor` out of FormulaDisplay
2. render visible cursor from that anchor in editor preview
3. keep legacy tap handling temporarily

That gives one verified closed loop:

`EditorCursor`
→ `FormulaDisplay cursor token`
→ SwiftMath anchor
→ visible cursor overlay

before the larger insertion-map migration begins.
