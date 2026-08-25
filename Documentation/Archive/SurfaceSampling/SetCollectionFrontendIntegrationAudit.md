# Set & Collection Frontend Integration Audit

**Phase:** 5K-9A  
**Method:** read-only source and existing-test audit. No runtime device claim is made in this document.

## 1. Production frontend flow

```text
Plane WorkspaceView input dock
  ├─ FormulaEditingDisplayView
  │   ├─ touch Formula Keyboard / WorkspaceFormulaKeyboardDispatcher
  │   └─ UIKit HardwareKeyboardCaptureView / HardwareKeyboardSemanticMapper
  ↓
FormulaInputState.editorState (MathNode)
  ↓ syncDerivedStrings(context:)
MathNodeStructuralParser + MathFormulaProjection / FormulaDisplay
  ↓
CollectionSemanticRouter
  ↓
MathNodeSemanticLowering + SemanticOperationBuilder
  ↓
FormulaSemanticState
  ├─ Expr.collection                 (List)
  ├─ SequenceSemanticIR              (Sequence)
  ├─ SetDefinition + SetVisualizationIntent (Set)
  └─ Expr / GraphClassifier          (ordinary graph expression)
  ↓
WorkspaceState.commitFormulaEditing()
  ├─ SemanticValue.set → MathObject(.set)
  ├─ Sequence suggestion → SequenceCreatorSheet → MathObject(.sequence)
  ├─ Collection generator → MathObject(.collection)
  └─ all other direct submissions → generic MathExpression / MathObject(.function)
  ↓
PlaneWorkspaceModuleProvider → PlaneCanvasView → PlaneCanvasSceneHost
  ↓
PlaneRenderSceneConstructionService
  ↓
SetVisualizationIntent → SetRenderLayer[]
  ↓
WorkspaceRuntimeArtifactStore
  ↓
SetArtifact → MembershipRepresentation → SamplingRepresentation
  ↓
SampleSet2D → PlaneSampleSetSceneAdapter → immutable PlaneRenderScene
  ↓
PlaneCanvasSceneRenderer
```

The FormulaDisplay path is structural and available before semantic commitment:
`MathNode.syntax.bracketCollection`, `.binaryOperator`, and `.ellipsis` project through `MathFormulaProjection` into `FormulaDisplayPreviewView`. It displays source structure; it does not provide a Set-specific mathematical preview.

## 2. Capability matrix

Legend: **Reachable** = normal production UI has a complete path; **Partial** = some production stages exist but a user-visible or operation-specific link is absent; **Backend only** = implemented API/test path without a normal frontend route; **Blocked** = code contains a confirmed break.

| Input / feature | Input and AST | Semantic result | Preview | Commit / object panel | Plane / selection / inspector | Edit, invalidation, persistence | Current classification |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `[1,2,3]` | Touch keyboard exposes `[`, `]`, comma; structural bracket AST exists. | `Expr.collection(FiniteCollection)`; router destination is List. | FormulaDisplay can display the brackets; no collection-specific graph preview. | Direct Return follows generic commit, not `insertCollectionResult`; `MathObject(.collection)` is only created by the collection-generator action. Literal list has no generator suggestion. | No Plane list visualization; collection object can appear in object panel only when created by another route. | Collection is not admitted to formula editing in the Plane provider. Codable model exists. | **Blocked for direct List creation** |
| `[f(x)]` | Same structural input capability. | List/`Expr.collection` if lowering succeeds. | FormulaDisplay structure only. | Same direct-commit bypass as `[1,2,3]`; no list action is offered for an already-list expression. | No list visualization. | No list edit admission. | **Blocked for direct List creation** |
| `[1,2,3,...]` | `[`, `]`, comma and period are touch-accessible; three periods or `…` are structurally recognized as ellipsis. Hardware input passes period as a character. No dedicated ellipsis key. | `SequenceSemanticIR.preview`, not `Expr.collection`. | FormulaDisplay projection is available; semantic hint offers “创建序列”. | Reachable only after accepting the sequence suggestion and completing `SequenceCreatorSheet`; then `insertSequenceDefinition` creates `.sequence`. | No Plane sequence visualization. | Sequence is not admitted to expression editing in the Plane provider. | **Partial: object creation reachable through suggestion flow** |
| `A ∪ B` | `∪` is exposed on the scientific advanced keyboard as `\\cup`; AST/lowering understands union. | `SetDefinition.operation(.union(reference(A), reference(B)))`. | FormulaDisplay can show the operator, but draft Plane preview has no Set consumer. | A Set object is committed; references are bound to object IDs only when workspace names resolve. Default newly-created names are `S`, `S2`, …; this UI does not expose an object rename control. | The production scene first asks `RegionSemanticAnalyzer` to classify the operation. A referenced `SetExpression.reference` is unsupported there, so `SetRenderLayer[]` is empty before artifact resolution. | The saved operation structure and references persist; it can be edited. Rendering of named operations remains absent. | **Blocked for named-operation visualization** |
| `A ∩ B` | `∩` is exposed as `\\cap`. | `SetDefinition.operation(.intersection(...))`. | Same as union. | Same as union. | Same reference-classification block as union. | Same as union. | **Blocked for named-operation visualization** |
| `A \\ B` | No touch keyboard Set-difference key exists. Hardware keyboard passes `\\` as a character, and legacy lowering recognizes it. | `SetDefinition.operation(.difference(...))`. | Same as union. | Same as union if typed/pasted successfully. | Same reference-classification block as union. | Same as union. | **Partial input; blocked visualization** |
| `A ⊕ B` | No touch keyboard direct-sum key exists. Hardware keyboard passes it as a character if the platform provides it. | `Expr.function(.custom("concat"), ...)`, not a Set operation. | FormulaDisplay can project the character. | Direct submission uses the generic expression path. | No Set / List / Sequence visual consumer. | No dedicated edit or inspector semantics. | **Backend semantic compatibility only** |
| `x²+y²<1` | Ordinary symbols, powers, `+`, `<` are available. | `RegionSemanticAnalyzer` promotes exactly a two-variable inequality over `x,y` to `SemanticValue.set`, `SetSpace.realProduct(2)`, and `continuousRegion`. Equality remains the ordinary implicit-curve route. | FormulaDisplay is available. **Draft Plane preview is blocked:** `PlaneDraftPreviewService` requires `semanticState.expression` plus graph classification, while this path has `SemanticValue.set` and no graph expression. | Return commits `MathObject(.set)` with `MathExpression`, editor AST data, source and `SetDefinition`. | Reachable after commit: the scene builds region and boundary layers, obtains membership and sampling representations, adapts `SampleSet2D`, and Set hit testing selects the parent Set object. | Selected Set auto-reveals the inspector; “编辑定义” starts Formula editing. Valid Set commit is atomic, publishes invalidation, rebuilds Plane scene. Codable tests cover Set definition/expression round trip. | **Reachable after commit; draft visualization blocked** |
| Finite/discrete point Set, e.g. `{(1,2),(3,4)}` | Braces, parentheses and comma are touch-accessible. | Braced finite Set lowers to `SetDefinition.elements`; `RegionSemanticAnalyzer` recognizes two-tuples as `discretePoints`. | FormulaDisplay is available; no Set-specific draft visual consumer. | Return commits `.set`. | Reachable after commit: a point Set render layer is adapted to Plane markers; hit testing returns the Set object and point element metadata internally. | Same Set edit/invalidation/persistence path. | **Reachable after commit; draft visualization blocked** |
| Inline mixed Set, e.g. `{x,y | x²+y²<1} ∪ {(2,2)}` | Braces, comma, union and ordinary operators are exposed. Current set-builder syntax binds `x,y`, not parenthesized `(x,y)`. | Union of inline region and finite 2D tuples is classified as `mixed(region:points:)`. | FormulaDisplay is available; no Set-specific draft visual consumer. | Return commits one `.set` retaining the union source structure. | Reachable after commit when both operands are inline: `SetRenderLayer` yields region plus point layers; scene construction samples the region and transports points separately. | Same Set edit/invalidation/persistence path. | **Reachable after commit, with syntax constraint** |
| Inline region union/intersection/difference | Operators lower and visualization tests cover inline condition trees. | Retained structured `SetExpression` operation. | No Set draft preview. | Commits as `.set`. | Region renderer can use a conditional operation’s membership representation; exact finite/interval cases may resolve first. This applies to inline operands, not `reference(A)` operands. | Same Set lifecycle. | **Reachable after commit for inline compatible regions** |

## 3. Input and FormulaDisplay availability

### Touch Formula Keyboard

Present and dispatched through `WorkspaceFormulaKeyboardDispatcher`:

- brackets `[` and `]`, braces, parentheses, comma, and period;
- `∪` and `∩` from the scientific advanced page (`\\cup`, `\\cap`);
- ordinary arithmetic and relation operators.

Not present as touch keys:

- Set difference `\\` / `∖`;
- direct sum `⊕`;
- a dedicated ellipsis key.

The touch period key permits the textual spelling `...`; the structural parser then emits `MathNode.syntax.ellipsis`. The hardware mapper maps only `+ - = * / < > ,` as operators. Other printable mathematical characters, including `\\` and `⊕`, are passed as characters; Set difference therefore relies on the legacy textual lowering path instead of the structural binary-operator path.

### FormulaDisplay

`MathFormulaProjection` has explicit structural projections for bracket collections, binary operators, ellipsis and special symbols. `FormulaDisplayPreviewView` consumes this snapshot in the normal Workspace input dock. This confirms formula rendering of the syntax structure, but no code makes a semantic preview card for `SemanticValue.set`, List or Sequence.

## 4. Preview and object-creation findings

### Preview split

The code has two separate preview concepts:

1. **Formula preview:** FormulaDisplay renders the current MathNode source structure for all listed forms.
2. **Plane draft preview:** `PlaneDraftPreviewService` resolves only an `Expr` plus `GraphClassification` to `GraphIntent` and `SampleSet2D`.

The latter is a confirmed break for a newly typed Set: it treats the absence of `semanticState.expression` and `graphClassification` as `missing_semantic_state`. Therefore a user can type and commit `x²+y²<1`, but cannot see its Set region as the in-progress Plane draft. The committed object uses the separate Set artifact scene path and can render.

### Object creation split

`WorkspaceState.commitFormulaEditing()` has a first-class Set branch. It checks `semanticValue.setDefinition` before generic expression construction and creates a Set object with persisted editor AST. Sequence creation is intentionally suggestion-driven. List literal lowering does not have an equivalent branch:

```text
[1,2,3] → SemanticValue.expr(Expr.collection)
        → generic buildExpressionForCommit
        → committedObject(...)
        → MathObject(.function)
```

The existing `.collection` object route is `insertCollectionResult`, called after the collection generator workflow. `CollectionSuggestionProvider` explicitly excludes `Expr.collection`; consequently a literal List has neither an automatic commit branch nor an offered collection action.

## 5. Set Inspector, selection and editing

This path is production-connected for a rendered Set on Plane:

```text
Plane select tool tap
  ↓
PlaneHitTestService.hitTestSet
  ↓ SetHitTestBridge (semantic Set membership; not sampled-cell identity)
dispatch(.selectObject)
  ↓
PlaneWorkspaceModuleProvider.autoRevealsInspectorOnSelection
  ↓
ObjectInspectorPanel → SetInspectorPresentation
  ↓ “编辑定义”
WorkspaceState.beginEditingObjectExpression(objectID)
  ↓
Formula editing session
  ↓ valid SemanticValue.set
SetObjectEditTransaction
  ↓
one DocumentCommand.updateSetObject mutation
```

The edit loader first restores `MathExpression.editorASTData`; then it uses stored source fields; it falls back to `SetDefinition.sourceRepresentation` only last. A non-Set semantic result produces the in-session diagnostic banner and does not mutate the document. The Plane provider deliberately denies expression editing for `.collection` and `.sequence`.

## 6. Runtime refresh and persistence

### Committed Set edit

```text
SetObjectEditTransaction / undo / redo
  ↓ document.didSet
WorkspaceSetRuntimeInvalidationCoordinator.reconcile(before, after)
  ↓ invalidates SetArtifactCache and dependent Set / Geometry artifacts
WorkspaceRuntimeInvalidationStore.publish(revision, cause, affected IDs)
  ↓
PlaneRuntimeInvalidationConsumer
  ↓ only if current Plane object IDs intersect affected IDs
runtimeRefreshRevision changes
  ↓
PlaneCanvasSceneHost is rebuilt
  ↓
PlaneRenderSceneConstructionService demand-resolves representations
```

This is reachable from the Inspector Set-edit commit because `commitSetObjectEdit` performs a recorded document mutation. Undo and redo use the same document replacement observation and carry their respective causes. No evaluator, sampler or renderer is called directly by document mutation; they are demand-driven during scene reconstruction.

Set persistence is structurally supported: `MathObject(.set)`, object UUID, `SetDefinition`, `MathExpression`, source fields and `editorASTData` are Codable. Existing tests cover document codec round-trip, legacy decode without a Set payload, restoration of editor AST, and Set edit undo/redo. Runtime artifacts are intentionally not persisted; reopening regenerates them on demand.

## 7. Existing frontend blockers before physical-device acceptance

1. **Literal List commit has no List route.** `Expr.collection` is ignored by the direct commit decision and there is no literal-list suggestion action.
2. **Named Set operations cannot reach Plane layers.** `RegionSemanticAnalyzer` cannot classify `SetExpression.reference`; the scene never reaches artifact reference resolution for `A∪B`, `A∩B`, or `A\\B`.
3. **Set draft Plane preview is missing.** Draft sampling consumes GraphIntent only, not `SetVisualizationIntent` / Set artifacts.
4. **Touch keyboard lacks Set difference and direct sum.** Difference has a hardware/legacy textual fallback; direct sum has no normal touch entry and no Set visual consumer.
5. **Set builder UI syntax is narrower than the mathematical examples.** The lowering implementation accepts `{x,y | predicate}`, but its bound-symbol parser rejects `{(x,y) | predicate}` because `(x,y)` lowers as a tuple rather than a bound symbol.
6. **Suggestion priority implementation contradicts its intended order.** `SemanticSuggestionEngine.categoryPriority` returns priority `0` for both `.collection` and `.sequence`; its subsequent `.sequence` priority branch is unreachable. This conflicts with the existing regression test’s expected `collection → sequence → command` order. The current structural `[1,2,3]` route is not misclassified as a sequence (an existing test confirms this), but a simultaneous collection/sequence candidate will be ordered by confidence, not the documented category order.
7. **No user-facing object rename action was found in ObjectInspectorPanel or WorkspaceObjectRowView.** New Sets are named `S`, `S2`, … at commit. Named-reference operations are theoretically enterable with those names but not with an arbitrary user-chosen `A`/`B` through the inspected Plane UI.

## 8. Backend-complete but UI-unreachable or only partially reachable

- `MathObject(.collection)` persistence and panel representation: backend/model plus generator-only creation, not literal-list commit.
- `SetEvaluator`, Set references, dependency graph, membership, spatial Boolean reuse and Set artifact representations: usable by runtime infrastructure, but no production Set visualization path resolves a referenced operation before `RegionSemanticAnalyzer` rejects it.
- Sequence semantic operation policies: no sequence visual consumer and no formula editor admission for an existing Sequence.
- `⊕` concatenation semantic compatibility: lowerer/resolver return `custom("concat")`; no keyboard key, dedicated object type, preview or renderer consumer.
- Set region rendering bridge state and boundary metadata: present in the committed Plane scene path, but absent from draft previews.

## 9. Physical-device tests possible now

The following are appropriate acceptance checks without new implementation:

1. Enter `x²+y²<1`, commit it, and verify a selected violet Set object renders a filled region plus boundary in Plane.
2. Tap the committed region with the Plane Select tool; verify the selected object is the Set, not an individual sampled cell.
3. Open the auto-revealed inspector, use “编辑定义”, replace the radius threshold (for example `<1` with `<4`), commit, then verify the rendered region changes.
4. Undo and redo that edit; verify the visible region follows each document state.
5. Save/reopen the document, select the Set, choose “编辑定义”, and verify the original structural formula can be edited again.
6. Enter `{(1,2),(3,4)}`, commit it, and verify Plane marker rendering plus selection/inspector/editing.
7. Enter the inline mixed spelling `{x,y|x²+y²<1} ∪ {(2,2)}`, commit it, and verify separate region and marker content. This test must use the currently accepted `x,y` binding syntax rather than `(x,y)`.
8. Enter `[1,2,3,...]`, accept “创建序列”, and verify that a Sequence object is created. It is an object-creation test, not a graph-rendering test.

## 10. Physical-device tests that must wait

1. Direct Return on `[1,2,3]` or `[f(x)]` yielding a `.collection` object.
2. Touch-only entry of `A\\B` and `A⊕B`.
3. Rendering any named reference operation such as `S∪S2`, `S∩S2`, or `S\\S2`.
4. Live Set region preview while a formula is still being typed, before committing.
5. Editing an existing List or Sequence through the Formula editor.
6. User workflow creating two Sets as arbitrary display names `A` and `B`, then referencing those names.

## 11. Minimal implementation phases before broad physical-device acceptance

1. **Collection commit admission:** add a semantic commit route for `Expr.collection` or route literals to a deliberate List action; keep List distinct from mathematical Set.
2. **Set-reference visualization resolution:** resolve/reclassify `SetExpression.reference` at the visualization boundary using the Workspace resolver, while preserving reference provenance and fallback diagnostics.
3. **Set draft preview adapter:** bridge `SetVisualizationIntent` to the existing Set artifact/sampling path for `PlaneDraftPreviewService`; do not route it through GraphIntent.
4. **Input completeness and naming:** add touch keys for difference/direct sum as separately scoped decisions, and expose a safe object rename path or a reference-picker so named Set operations are user-authorable.
5. **Suggestion ordering repair:** make the implementation match the existing `collection → sequence → command` priority contract, then add a UI-level regression for competing suggestions.

## Recommendation

The next implementation phase should be **named Set-operation visualization resolution**, not renderer work: make the Plane visualization boundary resolve `SetExpression.reference` (or carry an explicitly unresolved diagnostic) before calling `RegionSemanticAnalyzer`. It unlocks the central `A ∪ B`, `A ∩ B`, and `A \\ B` feature line while preserving the existing Set artifact, membership and renderer boundaries. The Set draft-preview bridge should follow as a separate, narrowly scoped phase.

## Evidence files inspected

- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/FormulaInputState+Sync.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/CollectionSemanticRouting.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/MathNodeSemanticLowering.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Suggestion/SemanticSuggestionEngine.swift`
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Inspector/ObjectInspectorPanel.swift`
- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorAST.swift`
- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/MathFormulaProjection.swift`
- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Keyboard/HardwareKeyboardSemanticMapper.swift`
- `SharedLibraries/EMathicaFormulaKeyboardKit/Sources/EMathicaFormulaKeyboardBuiltin/Definitions/FormulaKeyboardBuiltinDefinitions.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SetVisualizationIntent.swift`
- `eMathica/eMathica/CalculatorModules/Plane/Services/PlaneDraftPreviewService.swift`
- `eMathica/eMathica/CalculatorModules/Plane/Services/PlaneRenderSceneConstructionService.swift`
- `eMathica/eMathica/CalculatorModules/Plane/Services/PlaneHitTestService.swift`
- `eMathica/eMathica/CalculatorModules/Plane/Views/PlaneCanvasView.swift`
