# Cursor Architecture Audit

## Scope

This audit verifies the real cursor path across:

- `EMathicaMathInputCore`
- `EMathicaFormulaDisplayCore`
- `EMathicaFormulaDisplayVendor`
- `EMathicaWorkspaceKit`

The goal is to place a bridge layer and a SwiftMath cursor atom without changing editor mutation logic.

## Findings

### 1. Current MathInput cursor representation

Evidence:

- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorState.swift`
- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorAST.swift`

Reality:

- Cursor is `EditorCursor(path: [EditorPathComponent], offset: Int)`.
- Selection is `EditorSelection(anchor: EditorCursor, focus: EditorCursor)`.
- `EditorPathComponent` is path-based:
  - `.sequenceIndex(Int)`
  - `.templateField(FieldID)`

Conclusion:

- Cursor is not a flat index.
- Cursor is not a stable node reference.
- Selection is external editor state and should remain outside display documents.

### 2. AST stable identifier status

Evidence:

- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorAST.swift`
- workspace-wide search for `ASTNodeID`, `FormulaNodeIdentifier`

Reality:

- No stable AST node identifier exists in current editor structures.
- Current addressing is path-based only.

Conclusion:

- This phase should not introduce AST identity changes.
- Bridge output must remain display-only and derived from existing path/offset cursor state.

### 3. Current editor preview display chain

Evidence:

- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/MathInputProjectionAdapter.swift`
- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/FormulaDisplayProjection.swift`

Current chain:

`EditorState`
→ `MathFormulaProjection.snapshot(from:)`
→ `FormulaDisplayProjection.displayout(source:cursor:)`
→ `FormulaDisplayMarkup`
→ read-only renderer

Reality:

- `FormulaDisplayProjection` already injects `\cursor{}` markers.
- The current display path is still string projection, not an explicit display document.

Conclusion:

- The smallest safe bridge is:

`MathFormula + EditorCursor`
→ `FormulaDisplayBridge`
→ `FormulaDisplayDocument`
→ serialized markup
→ renderer

### 4. Existing legacy cursor support

Evidence:

- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Model/FormulaDisplayNode.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Parser/FormulaDisplayParser.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Layout/FormulaLayoutEngine.swift`

Reality:

- Legacy FormulaDisplay already has:
  - `.cursor` node
  - parser support for `\cursor{}`
  - cursor layout box generation
  - cursor render elements and geometry

Conclusion:

- This phase does not need to invent a new cursor concept.
- SwiftMath only needs to reach parity with the existing display document model.

### 5. SwiftMath insertion points

Evidence:

- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/SwiftMath/MathRender/MTMathList.swift`
- `.../MTMathListBuilder.swift`
- `.../MTTypesetter.swift`
- `.../Tokenization/MTAtomTokenizer.swift`
- `.../MTMathListDisplay.swift`
- `.../SwiftMath/MathBundle/MathImage.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayVendor/EMathicaSwiftMathReadOnlyRenderer.swift`

Reality:

- `MTMathAtomType` has no cursor case.
- Parser does not recognize `\cursor`.
- Tokenization path is the real layout path used by `MTTypesetter.createLineForMathList`.
- `MathImage` already owns final layout positioning before image export.

Conclusion:

- Cursor support must be added at:
  - atom type
  - parser command handling
  - tokenization/layout display generation
  - final layout extraction in `MathImage`

### 6. Package boundary constraint

Evidence:

- `SharedLibraries/EMathicaMathInputKit/Package.swift`
- `SharedLibraries/EMathicaFormulaDisplayKit/Package.swift`

Reality:

- `EMathicaMathInputKit` already depends on `EMathicaFormulaDisplayKit`.
- `EMathicaFormulaDisplayKit` currently has no dependency on `EMathicaMathInputKit`.

Conclusion:

- Bridge cannot be implemented inside FormulaDisplayKit by importing MathInput types.
- Doing so would create a package cycle.

Decision:

- Keep display document model in `EMathicaFormulaDisplayCore`.
- Put MathInput-specific bridge implementation in `EMathicaMathInputCore`.

## Implementation Direction

1. Add `FormulaDisplayDocument` to `EMathicaFormulaDisplayCore`.
2. Add `FormulaDisplayBridge` to `EMathicaMathInputCore`.
3. Make `FormulaDisplayProjection` a compatibility wrapper over the bridge.
4. Add SwiftMath `MTCursorAtom`.
5. Export cursor geometry from SwiftMath layout, but do not draw a cursor yet.
