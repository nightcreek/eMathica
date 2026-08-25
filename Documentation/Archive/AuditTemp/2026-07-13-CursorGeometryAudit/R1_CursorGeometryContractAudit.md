# Cursor Geometry Contract Audit

Date: 2026-07-13  
Scope: audit only, no production code changes

## Goal

Answer the current Phase 2C audit questions for the real chain:

`EditorState.cursor`
→ `MathFormula`
→ `FormulaDisplayDocument`
→ SwiftMath lowering
→ SwiftMath display tree
→ snapshot geometry
→ `Editor Preview`

## Reality Map

### 1. Current editor cursor enters FormulaDisplay as a single active token

Current bridge behavior is not “enumerate all legal insertion positions”. It only injects one active cursor token when the external `EditorCursor(path, offset)` exactly matches the current sequence boundary.

Evidence:

- `FormulaDisplayBridge.document(...)` passes external `EditorCursor` into `buildNode(...)`: `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/FormulaDisplayBridge.swift:5-19`
- Sequence injection is boundary-based and only checks the current cursor path/offset: `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/FormulaDisplayBridge.swift:63-95`
- `shouldInsertCursor(...)` is exact equality, not legal-position enumeration: `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/FormulaDisplayBridge.swift:254-260`
- Cursor token carries `id`, `sourcePath`, `fieldIdentity`, and `offset`: `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/FormulaDisplayBridge.swift:285-297`

Conclusion:

- Phase 2C is **not** starting from a full insertion-geometry map.
- The current implementation only supports one active cursor marker at a time.

---

### 2. The current preview path explicitly disables visible cursor overlay

The “spacing exists but no visible cursor” symptom is explained by preview policy, not by missing SwiftMath geometry.

Evidence:

- `FormulaReadOnlyDisplayResolver` always builds preview options with `cursorVisible: false` for both document and rawValue paths: `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/ObjectPanelFormulaDisplayResolver.swift:154-160`, `:210-216`
- `FormulaDisplayPreviewView` uses those resolved options and forwards them into `FormulaDisplayView`: `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaDisplayPreviewView.swift:61-89`, `:93-115`
- `FormulaDisplayView` only shows cursor overlay through `FormulaSwiftMathSnapshotView(showsCursor: ...)`: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaDisplayView.swift:146-160`
- `FormulaSwiftMathSnapshotView` renders the cursor only when `showsCursor == true`: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaSwiftMathSnapshotView.swift:48-56`

Conclusion:

- The current `\emcursor{}` / `\cursor{}` path still affects layout width.
- The snapshot may still contain `cursorAnchor`.
- The user does not see the blinking cursor in `Editor Preview` because the preview resolver hard-disables cursor visibility.

Answer to audit question 1:

- `\emcursor{}` currently has spacing but no visible overlay because `FormulaReadOnlyDisplayResolver` forces `cursorVisible: false` before `FormulaDisplayView` is created.

---

### 3. SwiftMath geometry does exist for the active cursor

The vendor path produces a real cursor anchor and returns it through the snapshot model.

Evidence:

- Lowering stores the active cursor token and emits `\emcursor{}` or `\emcursorthick{}`: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Support/FormulaReadOnlyRendering.swift:350-360`, `:801-807`
- Vendor render result includes `cursorAnchor`: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/EMathicaSwiftMathReadOnlyRenderer.swift:31-39`, `:120-136`
- Core snapshot stores `cursorAnchor`: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Support/FormulaReadOnlyRendering.swift:69-88`
- Core resolver maps vendor cursor geometry back into `FormulaCursorAnchor`: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Support/FormulaReadOnlyRendering.swift:203-246`
- Snapshot view can reconstruct `FormulaCursorState` directly from `snapshot.cursorAnchor`: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaSwiftMathSnapshotView.swift:72-75`
- Existing tests already assert snapshot cursor anchors exist: `SharedLibraries/EMathicaFormulaDisplayKit/Tests/FormulaReadOnlyRenderingTests/SwiftMathCursorGeometryTests.swift:5-31`

Answer to audit question 2:

- Yes, `FormulaCursorAnchor` reaches the FormulaDisplay snapshot layer.
- No, it is not surfaced back into `WorkspaceState` or `FormulaInputState`; it remains internal to `FormulaDisplayView` / `FormulaSwiftMathSnapshotView`.

---

### 4. ID mapping is only partially structured

The active cursor token starts from structured editor state, but the returned anchor is not yet a first-class `path + offset + affinity` model.

Evidence:

- Source cursor model is `EditorCursor(path, offset)`: `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorState.swift:13-20`
- Display cursor token stores `id`, `sourcePath`, `fieldIdentity`, and `offset`: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Model/FormulaDisplayDocument.swift:48-67`
- `FormulaCursorAnchor` stores `id`, `sourcePath`, `fieldIdentity`, but **not** a dedicated `offset` field: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Model/FormulaDisplayDocument.swift:87-152`
- When the snapshot is built, `FormulaCursorAnchor.id` is filled from `cursorToken.id`, and `sourcePath` / `fieldIdentity` are copied over, but `offset` is not separately preserved: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Support/FormulaReadOnlyRendering.swift:224-239`

Current reality:

- Mapping is currently:
  - `EditorCursor(path, offset)`
  - → `FormulaDisplayCursorToken(id: "cursor:<path>@<offset>", sourcePath, fieldIdentity, offset)`
  - → `FormulaCursorAnchor(id, sourcePath, fieldIdentity, rect, baseline, ascent, descent, context)`

Answer to audit question 3:

- The ID is derived from `EditorState.cursor.path/offset`, so there is a real correspondence.
- But the returned anchor does **not** yet expose `offset` as a structured field.
- Today the offset survives only inside the cursor token before render, and indirectly inside the stringified `id`.

---

### 5. Current anchor coordinate space is snapshot-local top-left space

The anchor coordinates are computed in the rendered SwiftMath image coordinate system after the display list has been laid out.

Evidence:

- `MathImage.asImage()` positions the root display list and then calls `findCursorAnchor(in: displayList, accumulatedOrigin: .zero, ...)`: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathBundle/MathImage.swift:125-157`
- `MTCursorDisplay.anchorBounds(at:)` builds a rect relative to the accumulated display origin: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathRender/MTMathListDisplay.swift:613-633`
- `FormulaCursorOverlay` uses `anchor.x`, `anchor.baseline`, `anchor.ascent`, `anchor.descent`, and `anchor.rect.size.width` directly inside the snapshot view’s top-leading `ZStack`: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaCursorOverlay.swift:25-35`
- `FormulaSwiftMathSnapshotView` fixes the visible frame to `snapshot.size` and places overlays in that local frame: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplaySwiftUI/FormulaSwiftMathSnapshotView.swift:27-62`

Answer to audit question 4:

- Anchor coordinates are snapshot-local coordinates in the SwiftMath image frame, with origin at the snapshot’s top-left aligned container.

---

### 6. Coordinate conversion into `FormulaEditingDisplayView` is currently implicit and one-way

There is no explicit geometry handoff from snapshot-local coordinates back into `WorkspaceKit`.

Evidence:

- `FormulaEditingDisplayView` simply overlays `FormulaEditorView` on top of `FormulaDisplayPreviewView`: `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaEditingDisplayView.swift:30-50`
- No type named `FormulaGeometryMap`, `insertionAnchors`, or node/field anchor transport exists in production code: `rg` over `SharedLibraries/EMathicaFormulaDisplayKit`, `SharedLibraries/EMathicaWorkspaceKit`, `SharedLibraries/EMathicaMathInputKit`
- `FormulaEditorView` uses its own local coordinate space `"FormulaEditorSpace"` and own `GeometryReader`-based hit regions: `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Keyboard/FormulaEditorView.swift:58-83`, `:744-780`

Current reality:

- SwiftMath anchor coordinates stay inside `FormulaDisplayView`.
- `FormulaEditorView` does not read them.
- `WorkspaceState.focusEditor(at:)` still receives cursor positions from the legacy hit-region system, not from SwiftMath geometry: `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceView.swift:827-846`

Answer to audit question 5:

- Snapshot-local coordinates are **not** currently converted into `FormulaEditingDisplayView` / `WorkspaceState` as a formal geometry contract.
- The visible overlay path and the tap-hit path are still separate systems.

---

### 7. The old `FormulaEditorView` still owns tap resolution

The transparent legacy layer is still the live hit-testing surface for editor taps.

Evidence:

- `FormulaEditingDisplayView` overlays `FormulaEditorView` on top of the visible preview: `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaEditingDisplayView.swift:38-48`
- `FormulaEditorView` attaches a high-priority drag/tap gesture and resolves taps to `EditorCursor`: `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Keyboard/FormulaEditorView.swift:58-72`
- `FormulaEditorView` is hidden with `.hidden()`, not disabled for hit-testing: `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Keyboard/FormulaEditorView.swift:82`, `:741-749`
- `WorkspaceView` forwards `onTapCursor` to `state.focusEditor(at:)`: `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceView.swift:832-839`

Answer to audit question 10:

- Yes, the transparent old `FormulaEditorView` still intercepts editor taps and determines the resulting `EditorCursor`.
- It is intentionally kept as the current interaction layer.

---

### 8. Vendor geometry extraction is cursor/placeholder-specific, not general-purpose

Current SwiftMath traversal only extracts:

- one active `cursor`
- placeholder anchors

It does not extract:

- arbitrary node bounds
- field bounds
- insertion anchor arrays
- matrix cell bounds
- cases row bounds

Evidence:

- `MathImage.asImage()` only calls `findCursorAnchor(...)` and `findPlaceholderAnchors(...)`: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathBundle/MathImage.swift:154-157`
- The traversal methods explicitly handle `MTCursorDisplay`, `MTPlaceholderDisplay`, `MTMathListDisplay`, `MTFractionDisplay`, `MTRadicalDisplay`, `MTLargeOpLimitsDisplay`, `MTLineDisplay`, and `MTAccentDisplay`: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathBundle/MathImage.swift:181-340`
- There is no generic `nodeAnchors`, `fieldAnchors`, or `insertionAnchors` structure in the current model: global code search result

Answer to audit questions 8 and 9:

- Current display tree extraction can return placeholder/cursor geometry inside nested structures.
- It cannot currently return general node bounds or field bounds.
- It also does not expose matrix/cases cell geometry as first-class anchors.

---

### 9. Current cursor spacing reserves layout width; it is not zero-width

The display object is zero-width, but the tokenized layout element is not.

Evidence:

- `MTCursorDisplay.width = 0`: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathRender/MTMathListDisplay.swift:616-624`
- But `tokenizeCursor(...)` assigns `MTBreakableElement.width = placeholderAdvance`, where `placeholderAdvance` comes from editor spacing measurement: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathRender/Tokenization/MTAtomTokenizer.swift:269-302`
- Available spacing kinds are only `.quad`, `.mediumSpace`, `.thickSpace`: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathRender/MTMathList.swift:330-354`
- `measureEditorSpacing(...)` has no zero-width mode: `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathRender/Tokenization/MTElementWidthCalculator.swift:113-130`

Answer to audit question 7:

- In principle, the display tree can host an invisible anchor object (`MTCursorDisplay.width = 0`).
- In the current tokenization pipeline, however, a cursor marker still consumes positive layout width.
- So the current implementation cannot generate “all insertion markers” without changing formula spacing.

Implication:

- A future full insertion-map design needs either:
  - a true zero-width editor marker kind, or
  - geometry extraction from structural boundaries instead of visible spacing elements.

---

## Direct Answers To The 10 Audit Questions

1. Current `\emcursor{}` has spacing but no visible overlay because preview resolution forces `cursorVisible: false`, while lowering still emits a cursor token.
2. `FormulaCursorAnchor` does reach the FormulaDisplay snapshot layer, but it is not surfaced into WorkspaceKit state.
3. The anchor ID is derived from `EditorState.cursor.path/offset`, but the returned anchor lacks a structured `offset` field.
4. Anchor coordinates are snapshot-local coordinates in the SwiftMath image/frame coordinate system.
5. There is no formal coordinate conversion from snapshot-local space back into `FormulaEditingDisplayView` / `WorkspaceState`; visible and interactive paths are still separate.
6. SwiftMath display tree currently marks only the active cursor and placeholders, not ordinary insertion positions.
7. Zero-width marker geometry is not available through the current editor-spacing pipeline; the display object is zero-width, but token layout width is still positive.
8. Generic node/field bounds are not currently extracted from the display tree.
9. Matrix/cases cell geometry is not currently exposed as first-class anchors.
10. The transparent old `FormulaEditorView` still intercepts taps and remains the active hit-testing path.

## Phase 2C Readiness

### What already exists

- External editor cursor model: `EditorCursor(path, offset)`
- Structured cursor token injection into `FormulaDisplayDocument`
- SwiftMath cursor anchor extraction with math context
- Placeholder anchors with source identity
- Snapshot-local cursor overlay renderer

### What is still missing before tap-to-position can be real

1. A structured `FormulaInsertionID`
2. Full legal insertion-position enumeration
3. A geometry map that leaves `FormulaDisplayView`
4. Field/node/cell anchors
5. A stable coordinate bridge from snapshot-local space into editor interaction space
6. Removal or demotion of legacy `FormulaEditorView` hit-region ownership

## Recommended next implementation order

1. Phase 2C-2
   - keep single active cursor only
   - surface `FormulaCursorAnchor` out of `FormulaDisplayView`
   - bind visible cursor overlay in editor preview to real SwiftMath anchor
2. Phase 2C-3
   - add `FormulaInsertionID`
   - enumerate all legal insertion positions in bridge output
   - do not enable tap navigation yet
3. Phase 2C-4
   - add `FormulaGeometryMap`
   - move tap hit-testing from `FormulaEditorView` regions to SwiftMath geometry
4. Phase 2C-5
   - arrow navigation and structural movement

