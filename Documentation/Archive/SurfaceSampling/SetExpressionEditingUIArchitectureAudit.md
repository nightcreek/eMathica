# Set Expression Editing UI Architecture Audit

## Scope and conclusion

This is a read-only architecture audit of the UI path for editing an existing
first-class `MathObject(.set)`. No production source, renderer, sampling,
runtime cache, MathInput, CAS, or Set evaluation implementation was changed.

The required Workspace transaction and Formula-session plumbing already exist.
In the Plane module, a Set can enter the generic formula editor and its commit
uses `SetObjectEditTransaction`, which atomically updates `MathExpression` and
`SetDefinition`. The missing UI work is primarily an explicit Inspector edit
entry point and Set-oriented presentation/validation affordances, not a new
editor, renderer, or Plane-only object model.

## 1. Existing object editing flow

### Lifecycle

```text
Object-panel row / formula bar
        |
        v
WorkspaceState.beginEditingObjectExpression(objectID)
        |  moduleProvider.canEditExpression(object)
        v
WorkspaceState.loadExpressionForEditing
        |
        +-- editorASTData -> decoded EditorState (preferred)
        +-- otherwise sourceExpression/rawInput/originalLatex/displayText
        +-- Set-only final fallback: SetDefinition.sourceRepresentation.source
        v
FormulaEditSession(.editExisting(objectID)) + FormulaInputState
        |
        v
FormulaInputState.syncDerivedStrings
        |
        v
CollectionSemanticRouter / MathNodeSemanticLowering
        |
        v
FormulaSemanticState.semanticValue
        |
        +-- .set(SetDefinition) for a valid Set edit
        +-- .expr / .sequence / diagnostics otherwise
        v
WorkspaceState.commitFormulaEditing
        |
        v
WorkspaceState.submitEditingObject
        |
        +-- non-Set: DocumentObjectPatch(expression:)
        +-- Set: submitEditingSetObject
                  |
                  v
             SetObjectEditTransaction
                  |
                  v
             EMathicaDocument.updateSetObject
                  |
                  v
             one recorded Workspace undo step
```

`WorkspaceState` is the transaction owner. It creates the session, restores
the editable source, performs lowering/validation through the existing input
state, and chooses the appropriate document patch at commit time. The Formula
Editor is not responsible for creating `SetDefinition` directly; it only owns
the editable `EditorState` and requests semantic synchronization.

### Admission capability

`WorkspaceModuleProviding` defines `canEditExpression(for:)`. The Plane
implementation returns `true` for `.set` alongside function, point, circle,
and parameter objects. `WorkspaceState.beginEditingObjectExpression` and the
formula-bar path both enforce this capability before opening an existing-object
session.

This means Set edit admission is Workspace-object based, not dependent on a
Plane render layer or a sampled region. Other modules must explicitly opt in
through their own `WorkspaceModuleProviding` implementation; the protocol
default is `false`.

### Atomic persistence and undo/redo

`SetObjectEditPatch` contains both `MathExpression` and `SetDefinition`.
`EMathicaDocument.apply(.updateSetObject)` updates both fields in one document
replacement. `WorkspaceState.commitSetObjectEdit` wraps that replacement in
`performRecordedDocumentMutation(title: "编辑集合")`.

Therefore the object UUID, selection identity, persistence payload, and one
undo/redo entry are preserved. A semantic failure produces
`SetObjectEditValidation.invalid` and does not mutate the document.

Relevant implementation files:

| Responsibility | File |
| --- | --- |
| Session, restore, validation, commit, undo ownership | `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift` |
| Formula session state | `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Input/FormulaEditSession.swift` |
| Editor/semantic synchronized state | `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Keyboard/FormulaInputState.swift`, `StructuredInput/FormulaInputState+Sync.swift` |
| Typed Set transaction contract | `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetObjectEditTransaction.swift` |
| Atomic persisted patch | `SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/DocumentObjectPatch.swift` |
| Document application | `SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/EMathicaDocument.swift` |
| Plane admission decision | `eMathica/CalculatorModules/Plane/PlaneWorkspaceModuleProvider.swift` |

## 2. Inspector architecture

`ObjectInspectorPanel` selects the current Workspace object and provides a
Set-specific `setSection`. That section consumes `SetInspectorPresentation`
and renders the following read-only values:

- source definition text;
- visualization category (`continuousRegion`, `discretePoints`, `mixed`, or
  `unsupported`);
- `SetSpace` description and bound symbols;
- semantic render-layer kinds; and
- an analyzer diagnostic when unsupported.

`SetInspectorPresentation` deliberately derives this snapshot from
`SetDefinition`, `RegionSemanticAnalyzer`, and `SetRenderLayer`. It does not
read sampling geometry, rewrite `SetExpression`, or expose mutation commands.

### Current gap

`ObjectInspectorPanel` has no edit button, no callback for
`beginEditingObjectExpression`, and no Set-specific operation controls. The
generic Object Panel is currently the interactive owner: `WorkspaceObjectRowView`
calls `onEditExpression`, and `AlgebraObjectPanelView` forwards it to
`WorkspaceState.beginEditingObjectExpression`.

Consequently, an Inspector edit affordance should call the existing Workspace
entry point rather than duplicate source restoration or transaction logic.
The Inspector should remain a presentation/command surface, not a second
Formula editor or a Set evaluator.

Relevant files:

| Responsibility | File |
| --- | --- |
| Inspector container and read-only Set section | `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Inspector/ObjectInspectorPanel.swift` |
| Set Inspector snapshot | `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetInspectorPresentation.swift` |
| Existing editable row and action menu | `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/WorkspaceObjectRowView.swift` |
| Object-panel action routing | `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/ObjectPanel/AlgebraObjectPanelView.swift` |

## 3. Render interaction identity

The render interaction stack already retains sufficient identity to select a
Set without selecting a sampled cell or point primitive.

```text
SetDefinition + MathObject.id
        |
        v
SetVisualizationIntent
        |
        v
SetRenderLayer
  └─ SetRenderInteractionMetadata
       - sourceSetObjectID
       - layerKind
       - sourceDefinition
        |
        v
SetHitTestBridge
        |
        +-- region     -> parent Set
        +-- point      -> parent Set + finite element Expr
        +-- boundary   -> parent Set boundary
```

`SetHitTestBridge` evaluates semantic layers and returns
`SetRenderHitTarget`; it intentionally does not use sampling primitives, so
selection remains stable across sampling-density changes. `PlaneHitTestService`
creates identity-bearing layers from a `MathObject(.set)` and resolves set
references from the current object collection.

This is sufficient for a future selected Set to open the existing Workspace
formula editor by `sourceSetObjectID`. It is not, by itself, an edit command or
Inspector presentation bridge.

Relevant files:

| Responsibility | File |
| --- | --- |
| Layer and source identity model | `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetRenderLayer.swift` |
| Renderer-independent hit-test bridge | `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetHitTestBridge.swift` |
| Plane hit-test integration | `eMathica/CalculatorModules/Plane/Services/PlaneHitTestService.swift` |

## 4. Formula editor and Set semantic compatibility

`MathExpression` persists the editor-facing representations required to reopen
a formula session: `editorASTData`, `sourceExpression`, `rawInput`,
`originalLatex`, `displayText`, and `computeExpression`. The restore precedence
in `WorkspaceState.inputState(for:)` and `editableExpression(for:)` is:

1. decode `MathExpression.editorASTData` as `EditorState`;
2. use `sourceExpression`;
3. use `rawInput`;
4. use `originalLatex`;
5. use `displayText`; and
6. only for a Set, use `SetDefinition.sourceRepresentation.source` as the
   final fallback.

The final fallback is intentionally source text only. The current system does
not reconstruct a structural editor AST from `SetExpression`, which preserves
the distinction between a user-authored expression and internal set algebra.

`MathNode` preserves syntax-only structural nodes, including bracket
collections, binary operators, ellipsis, and special symbols.
`FormulaInputState.syncDerivedStrings` invokes the existing semantic router and
records `SemanticValue.set(SetDefinition)` when lowering succeeds. It also
routes a two-dimensional inequality through `RegionSemanticAnalyzer` where
appropriate. `FormulaSemanticState` keeps `SemanticValue` separate from the
legacy expression compatibility projection; a Set is not inserted into `Expr`.

At Set commit, `submitEditingSetObject` requires
`semanticState.semanticValue?.setDefinition`, binds resolvable workspace
references to stable object IDs, builds a new `MathExpression` from the live
editor state, and commits them together. Diagnostics block the mutation.

Relevant files:

| Responsibility | File |
| --- | --- |
| Structural input AST | `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorAST.swift` |
| Semantic value distinction | `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SemanticValue.swift` |
| User Set source and algebra value | `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SetDefinition.swift` |
| Persisted editor/source fields | `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/MathExpression.swift` |
| Formula semantic state | `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/FormulaSemanticState.swift` |

## 5. Set-operation editing options

### Formula-only approach

Use the existing formula session for all initial Set editing, including
`A ∪ B`, `A ∩ B`, `A \\ B`, builder predicates, and finite elements. Lowering
owns classification, reference binding occurs just before transaction creation,
and source preservation is already implemented. This is the recommended first
version.

Benefits:

- one editing model for notebook, Plane, and future modules;
- preserves the user's operation source representation;
- keeps `SetExpression` as internal mathematics rather than UI state;
- uses the established validation, undo/redo, and runtime invalidation paths;
- avoids a second operation grammar and duplicate resolver rules.

### Inspector operation controls

Do not add operation-specific controls in the first version. Such controls
need an explicit UX policy for selecting operands, conflict/unresolved
reference diagnostics, source regeneration, and keyboard focus. They should
eventually be thin commands that construct/replace Formula editor AST, then
commit through the same Set transaction—not direct `SetDefinition` mutation.

### Dedicated Set editor

Not recommended for the first version. It would duplicate FormulaInput cursor,
source/LaTeX projection, lowering, diagnostics, semantic history, and commit
admission. It is justified only later for structured affordances such as a
visual finite-element table or guided bound-variable editor, and even then it
should output `EditorState`/source to the shared formula session.

## 6. Recommended first implementation scope

1. Add a clearly labeled **Edit Set** action to the existing Set Inspector
   section, shown only when `moduleProvider.canEditExpression(for: object)` is
   true. Its only action should be
   `WorkspaceState.beginEditingObjectExpression(object.id, openKeyboard: true)`.
2. Reuse the existing Formula Editor UI and its session title/commit lifecycle.
   Do not introduce a Set-specific modal, text field, or parser.
3. Keep commit validation as-is: require `.set(SetDefinition)`, then call
   `SetObjectEditTransaction` through `WorkspaceState`.
4. Show lowering diagnostics in the existing Formula editing error surface;
   optionally add a concise Set-context label, but do not move diagnostics into
   the Inspector transaction path.
5. On completion, rely on the existing Workspace document change and runtime
   invalidation coordination. The UI action must not call artifact evaluation,
   resampling, or renderer APIs.

## 7. Notebook compatibility

The edit model is already centered on `MathObject.id`, `WorkspaceState`,
`FormulaEditSession`, and `EMathicaDocument`, rather than on Plane layers.
`SetRenderInteractionMetadata` is only one way to obtain the selected Set ID
in the Plane. A notebook can select the same Workspace object and invoke
`beginEditingObjectExpression` without importing Plane hit testing, sampling,
or renderer types.

The only module-specific decision is expression-edit admission through
`WorkspaceModuleProviding`. A Notebook module that should support Sets must
return `true` for `.set`; it should not create a separate Set persistence or
editing transaction system.

## 8. Existing coverage and recommended next tests

Existing `SetObjectEditTransactionTests` cover atomic expression/definition
updates, semantic-rejection no-mutation behavior, and undo/redo restoration.
`SetInspectorPresentationTests` cover read-only definition/visualization/layer
snapshots. `SetHitTestBridgeTests` and `SetRenderLayerTests` cover semantic
interaction identity and layer semantics.

Before enabling the Inspector action, add focused UI/Workspace tests for:

1. Plane `.set` selection exposes the Inspector edit action and opens an
   `.editExisting(objectID:)` formula session.
2. `editorASTData` is preferred over all textual source fallbacks for a Set.
3. Each textual fallback restores source in the documented priority order.
4. A valid Formula session commit changes `MathExpression` and
   `SetDefinition` together and retains the object UUID.
5. An invalid Set edit leaves the document and open editing source unchanged.
6. Undo and redo from the UI route restore both representations.
7. A hit-tested Set identity selects the Workspace Set, then follows the same
   edit entry point as a Notebook/object-panel selection.

## Boundaries for the next UI phase

Modify only the Workspace UI command surface and its focused tests. Do not
modify MathInput AST/lowering, CAS, Set evaluation, render-layer calculation,
Plane renderer, sampling, Set artifact ownership, or runtime-cache behavior.
Those subsystems already provide the semantics and lifecycle that the UI should
consume.
