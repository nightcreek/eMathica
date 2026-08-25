# Phase 5K-8A — Set Expression Editing Architecture Audit

## Scope and method

This is a source-level, read-only audit. No production code, test, CAS, sampling, renderer, or artifact implementation was changed. The sole output of this phase is this report.

## Executive conclusion

Set objects preserve enough semantic and display source information to be edited in the future, but they do not currently have an editing transaction.

- New Set creation persists both `MathExpression.editorASTData` and a `SetDefinition` containing the semantic `SetExpression` plus tagged source text.
- The current Plane module deliberately rejects `.set` in `canEditExpression(for:)`; therefore a selected Set cannot enter the Formula editing session.
- The generic existing-object submit path only creates `DocumentObjectPatch(expression:)`. `DocumentObjectPatch` has no `setDefinition` field, so it cannot atomically change a Set's mathematical definition.
- Set artifact/cache invalidation APIs exist, but they are explicit utility APIs. No Workspace Set-edit transaction invokes them. Plane's current Set rendering instead constructs a fresh local `SetArtifactCache` for each scene construction; this produces a new result when a persisted definition changes, but it is not a retained incremental invalidation lifecycle.

Accordingly, future Set editing should be designed as a single semantic object transaction that updates the editable source and the derived `SetDefinition` together, then emits runtime invalidation after the document transaction is committed.

## 1. Persisted Set source representation

### Data ownership

```text
MathObject(type: .set)
 ├─ expression: MathExpression
 │   ├─ sourceExpression / rawInput / displayText / originalLatex
 │   └─ editorASTData: JSON-encoded EditorState (when created by Formula input)
 └─ setDefinition: SetDefinition
     ├─ boundSymbols: [Symbol]
     ├─ space: SetSpace
     ├─ valueExpression: SetExpression
     └─ sourceRepresentation: tagged source String
```

`MathObject` is `Codable`, so both branches above are persisted in the document. `SetDefinition` also has an explicit decoder compatible with the older `domain` field while writing `space` and (where representable) the legacy projection. Runtime `SetArtifact` data is not part of `MathObject` or the document persistence model.

| Information | Persisted today | Fidelity / limitation |
| --- | --- | --- |
| Set algebra and references | `SetDefinition.valueExpression: SetExpression` | Structural; operations and `SetReference` identity survive. |
| Bound variables and ambient space | `boundSymbols`, `SetSpace` | Preserved; binding is by the symbols in the predicate/tree. |
| Author-facing source kind | `SetDefinitionSourceRepresentation` | `setBuilder`, `elements`, or `operation`, each carrying only a `String`. |
| Formula editor tree | `MathExpression.editorASTData` | JSON `EditorState` is written when a Set is newly committed through Formula input. |
| Raw/source/display/LaTeX strings | `MathExpression` | Available independently from `SetDefinition.sourceRepresentation`. |
| Cursor, source-map, parse diagnostics | Not persisted as Set editing state | The editor state carries cursor/selection at creation time, but no Set-specific source map or validation record is persisted. |

### Creation path

`FormulaInputState.syncDerivedStrings` lowers the current `MathNode` through `CollectionSemanticRouter`. When a `SetDefinition` results, it is optionally passed through `RegionSemanticAnalyzer` and stored in `FormulaSemanticState.semanticValue` as `.set`.

```text
EditorState / MathNode
  -> FormulaInputState.syncDerivedStrings
  -> CollectionSemanticRouter + semantic lowering
  -> FormulaSemanticState(.set(SetDefinition))
  -> WorkspaceState.commitFormulaEditing (createNew)
  -> committedSetObject
  -> MathObject(type: .set, expression: ..., setDefinition: ...)
```

`committedSetObject` serializes the editor state into `MathExpression.editorASTData` and writes the source/LaTeX fields. It also uses `WorkspaceSetResolver.bindReferences(in:)` before persistence, enriching unambiguous named references with a stable object ID while retaining the display name.

This is a good foundation, but there are two parallel persisted views: `MathExpression` authoring data and `SetDefinition` semantic data. There is currently no invariant or transaction that guarantees they are updated together after creation.

### `SetExpression` is semantic, not editor syntax

`SetExpression` preserves semantic set structure:

```text
finite / condition / union / intersection / difference / complement
cartesianProduct / image / preimage / reference / named / ...
```

It is intentionally separate from `Expr` and is the right source for Set evaluation and dependency extraction. It must not become an editor AST. `SetDefinitionSourceRepresentation` is intentionally only a tagged string; it does not carry a `MathNode`, a source map, LaTeX tokens, formatting choices, or cursor anchors.

## 2. Reverse mapping audit

### Is `SetExpression -> MathNode` implemented?

No inverse mapper was found. Searches found lowering from `MathNode` to `SetDefinition`/`SetExpression`, and consumers of `valueExpression`, but no `SetExpression`-to-`MathNode`, `SetDefinition`-to-`MathNode`, or corresponding source serializer.

The current fallback used by `WorkspaceState.inputState(from:)` is:

```text
editorASTData exists
  -> decode EditorState
otherwise
  -> choose MathExpression.sourceExpression/rawInput/originalLatex/displayText
  -> SimpleMathParser.parseSource
  -> character sequence if parsing fails
```

That mechanism is generic and does not inspect `setDefinition`.

### Consequences for representative forms

| Form | Semantic source retained | Exact structural editor reconstruction today |
| --- | --- | --- |
| `A ∪ B` | Yes: `.union([.reference(...) ...])`, including stable reference IDs when bound | Only if the original editor AST is present. There is no formatter/inverse builder from the Set tree. |
| `x²+y²<1` as a region Set | Yes: condition predicate, `boundSymbols`, space, and source string | Only if `editorASTData` is present. Re-parsing text is best-effort, not a semantic inverse. |
| finite elements | Yes: `.finite([Expr])` plus source string | Same limitation; original separators/formatting cannot be guaranteed from semantic data. |

`SetExpression` cannot in general reconstruct the original editing structure: semantic normalization may alter finite-element order/duplicates, an `Expr` does not preserve all authored parenthesis/layout choices, and several concrete surface spellings can map to the same semantic tree. It is suitable for a generated presentation fallback, not the authoritative source of an editable `MathNode`.

## 3. Current editing, document mutation, and inspector paths

### Formula editing APIs

`WorkspaceState.beginEditingObjectExpression(_:)` delegates eligibility to the active module provider. The Plane provider explicitly permits only `.function`, `.point`, `.circle`, and `.parameter`; it returns `false` for `.set` (as well as collections and sequences). Thus the current user-facing Plane editing path never opens a Set editing session.

The inspector has a Set-specific presentation (`SetInspectorPresentation` and the Set section of `ObjectInspectorPanel`), but it is explicitly a read-only projection: definition source, visualization kind, space, bound symbols, layers, and diagnostics. Its controls are style controls, not a definition editor.

### Generic update path and its boundary

If a caller bypassed the Plane admission gate, `loadExpressionForEditing` could load the stored `editorASTData` and `submitEditingObject` could lower the new input. But `submitEditingObject` currently follows an expression-only path:

```text
FormulaInputState
  -> input canonicalizer
  -> buildExpressionForCommit
  -> DocumentObjectPatch(expression: updated MathExpression)
  -> EMathicaDocument.apply(.updateObject)
```

`DocumentObjectPatch` has fields for expression, geometry, position, style, and parameter values, but no `setDefinition` or `clearSetDefinition` field. `EMathicaDocument.apply(.updateObject)` therefore cannot replace `MathObject.setDefinition`. It would leave the old Set semantic definition in place while changing only its display/editor metadata. This is the decisive reason the generic expression-edit route is not a valid Set-edit route.

### Transactions and undo/redo

`WorkspaceState.performRecordedDocumentMutation` snapshots the full `EMathicaDocument` before and after a mutation into `WorkspaceUndoStep`. `performUndo` and `performRedo` replace the document with those snapshots. This mechanism can provide correct document-level undo/redo for Set edits if and only if the future edit is emitted as one document mutation that includes both source and `SetDefinition` changes.

There is no Set-specific patch/command today, and no existing Set edit test was found covering commit, undo, redo, reference rebinding, or artifact invalidation.

## 4. Artifact, sampling, and Plane update audit

### Runtime capabilities that already exist

```text
SetDefinition + SetEvaluationContext
  -> SetEvaluationEngine
  -> SetArtifactKey(setID, definitionRevision, contextFingerprint)
  -> SetArtifact
      -> semantic / membership / spatial / sampling representations
```

`SetArtifactCache.invalidate(sourceSetID:)` marks matching artifacts `invalidated`, clears membership cache stores, removes representations, and retains the invalidated artifact entry. `SetEvaluationEngine.invalidate` can also traverse transitive Set-to-Set dependents via `SetDependencyGraph`. The overload receiving `GeometrySamplingArtifactCache` invalidates geometry sampling artifacts that consumed the affected runtime artifact IDs. These are explicit APIs; the engine does not itself observe document changes.

`SetRegionRenderingBridge.invalidate` also exists as a Plane-content helper. It converts a matching prior region content value to `.needsSampling` when its source revision differs.

### Actual Plane Set rendering path

The active Plane scene construction has a direct runtime route:

```text
MathObject(.set)
  -> PlaneRenderSceneConstructionService.makeSetRenderLayerObjects
  -> RegionSemanticAnalyzer + SetRenderLayer
  -> SetEvaluationEngine.evaluate
  -> SetRepresentationGenerationPipeline
     semantic -> membership -> sampling
  -> SampleSet2D
  -> PlaneSampleSetSceneAdapter
  -> PlaneRenderObject / PlaneRenderScene
```

This route preserves `sourceDomainID`, and the sampling representation carries artifact provenance. It uses `SetVisualizationIdentity.fingerprint` of the actual `SetDefinition` as part of the definition revision, so a changed persisted definition produces a different artifact key when a scene is rebuilt.

However, two lifecycle limits matter for editing design:

1. `makeSceneUsingViewport` declares a fresh `SetArtifactCache` locally on every scene construction. It is not a retained Workspace cache, so its cache reuse/invalidation is per scene build rather than a long-lived editing lifecycle.
2. The scene construction path directly adapts `SampleSet2D` with `PlaneSampleSetSceneAdapter`; it does not call `SetRegionRenderingBridge`. The bridge and its explicit invalidation helper are isolated infrastructure, not the active scene-construction invalidation path.

### Actual change-to-render trace

Today, there is no valid Set-definition edit event. Therefore the complete automatic trace requested for future editing is not connected:

```text
SetDefinition change
  -X-> DocumentObjectPatch / EMathicaDocument update
  -X-> Workspace Set dependency refresh
  -X-> SetArtifactCache.invalidate
  -X-> retained sampling/Plane content invalidation
```

What does exist is conditional behavior: if some future or external code replaces a `MathObject.setDefinition` and causes the Plane scene to rebuild, Plane samples from the new definition and new structural revision. That is recomputation during scene construction, not an event-driven invalidation contract.

## 5. Recommended future editing architecture (design only)

### Source of truth

Keep two deliberately different persisted views, but give them one commit boundary:

- Authoritative editable source: standard `EditorState`/`MathNode` owned by MathInput and persisted in `MathExpression.editorASTData`, accompanied by source/LaTeX projections already stored in `MathExpression`.
- Authoritative mathematical definition: the derived `SetDefinition`, including its `SetExpression`, bound symbols, space, and source representation.
- Runtime-only derivative: `SetArtifact` and all representations. Never put this into the user document.

Do not make `SetExpression` the editor AST, and do not make sampled geometry the source of truth.

### Proposed transaction boundary

```text
Set edit session (existing object ID)
  -> MathInput edits MathNode / EditorState
  -> structural validation + semantic lowering
  -> candidate SetDefinition
  -> Workspace snapshot binds unambiguous SetReference object IDs
  -> one document command/patch atomically writes:
       MathExpression source + editorASTData + projections
       SetDefinition
       (optionally validated object name)
  -> commit document mutation as one undo step
  -> post-commit runtime coordinator:
       rebuild SetDependencyGraph edge(s)
       invalidate changed Set and transitive Set-dependent artifacts
       invalidate dependent geometry-sampling artifacts
       mark any retained Plane region content stale
```

Undo and redo must use the same post-document-change coordinator. A snapshot replacement alone restores semantic document data, but it does not notify a retained runtime artifact cache. Invalidation should be idempotent and based on object ID plus old/new structural definition revision.

### Required extension points

1. Add a Set-capable document update payload (or a strongly typed Set update command) that can atomically update `MathExpression` and `SetDefinition`. Do not model this as an expression-only patch followed by a second mutation.
2. Add a Set-aware edit admission policy in the module provider; the existing Plane provider's `.set -> false` is the current UI boundary.
3. Add a Workspace Set-edit coordinator that performs reference binding, dependency graph refresh, and post-commit artifact invalidation. Keep `SetEvaluator` independent of `WorkspaceState` by passing resolvers and snapshots at the coordinator boundary.
4. Define legacy migration: prefer persisted `editorASTData`; otherwise parse `MathExpression.sourceExpression`/`rawInput`, then use `SetDefinition.sourceRepresentation.source` only as a fallback. If a faithful editable AST cannot be reconstructed, show a diagnostic rather than silently claiming exact formatting preservation.
5. Make Set editing tests cover creation-to-edit, semantic failure without mutation, operation/reference identity across rename, undo/redo, artifact invalidation, and re-render from the new revision.

## Important files inspected

| Responsibility | File |
| --- | --- |
| Set object definition and source tag | `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SetDefinition.swift` |
| Set algebra tree | `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/SetCore/SetExpression.swift` |
| Object and expression persistence fields | `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/MathObject.swift`, `MathExpression.swift` |
| Input synchronization and Set lowering | `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/FormulaInputState+Sync.swift` |
| Set creation, generic editing, undo/redo | `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift` |
| Document patch/application | `SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/DocumentObjectPatch.swift`, `EMathicaDocument.swift` |
| Dependency and artifact lifecycle APIs | `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetDependencyGraph.swift`, `SetEvaluationEngine.swift`, `SetArtifactCache.swift` |
| Plane Set sampling/render path | `eMathica/eMathica/CalculatorModules/Plane/Services/PlaneRenderSceneConstructionService.swift` |
| Plane Set edit admission | `eMathica/eMathica/CalculatorModules/Plane/PlaneWorkspaceModuleProvider.swift` |
| Isolated Plane region bridge | `eMathica/eMathica/CalculatorModules/Plane/Services/SetRegionRenderingBridge.swift` |

## Validation

No tests were run because this was a read-only architecture audit. File-level searches and direct source inspection were used to establish all findings above.

