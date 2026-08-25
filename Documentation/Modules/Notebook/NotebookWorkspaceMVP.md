# Notebook Workspace MVP

`eMathica Notebook` is a composition layer, not a second mathematical model. A Formula Cell stores only its structured `EditorState` and a stable `ObjectReference`; the referenced `MathObject` remains in `document.json` and is created or updated by the existing Plane semantic-lowering path.

`notebook.json` is an optional sibling of `document.json` inside an `.emathica` package. Older packages remain loadable because its absence resolves to a new empty notebook. Notebook writes are atomic and never rewrite or replace `document.json`.

For the MVP, `NotebookWorkspaceSession` adds Cell and MathObject nodes to `ProjectDependencyGraphKit`. Object Cells have a `visualizes` edge to their MathObject. A changed object advances the graph revision and marks reverse-reachable Object Cells stale; SwiftUI observes that session state and redraws the existing Plane projection. The graph is an invalidation index only: it does not own MathObjects, rendering resources, sampling, or recomputation.

`MathObject` is intentionally unchanged and has no embedded revision counter. The session compares project-owned object snapshots and advances the graph-owned revision for that stable object ID; this is the revision used by Notebook references and stale queries.

## Stabilization boundaries

Notebook edits are recorded as `NotebookWorkspaceTransaction` values with
before/after snapshots of cells, graph revisions, stale markers, diagnostics,
and referenced-object evidence. A Formula Cell edit is held as one pending
transaction until the existing Workspace command updates its MathObject. Undo
or redo restores the Notebook snapshot and delegates that MathObject mutation
once to the existing Workspace undo stack, so graph invalidation and projection
refresh never appear as extra user-visible undo steps.

Formula transactions have an explicit lifecycle: `pending`, `committed`,
`failed`, or `cancelled`. Only committed transactions are added to undo/redo.
When the existing command handler returns no document mutation with an error,
the session restores the pending transaction's original snapshot before it can
advance an object revision or stale a projection. The failed record retains the
attempted command/source and an error diagnostic for inspection; it is never an
undo entry.

Text Cells now persist `RichTextDocument` rather than Markdown. Schema v2
decodes the former schema-v1 `blocks` shape and normalizes it to rich inline
elements. References remain IDs only, so missing objects continue to surface as
diagnostics rather than duplicated mathematical state.

Object Cells select rendering through `ObjectProjectionRenderer`. Notebook cell
views know only the registry and the renderer-neutral `ObjectProjection`;
missing adapters return a `missingObjectProjectionRenderer` diagnostic. The
standard registry initially contains the existing Plane and Space adapters;
Animation and Data renderers are intentionally not included.

## Space projection integration

`ObjectProjection` now persists a typed `ObjectProjectionKind`: `planeGraph`,
`planeGeometry`, `spaceSurface`, or `spaceGeometry`, plus presentation-only
settings such as `workPlane`. Existing identifier/options records migrate when
read. The standard renderer registry maps these kinds to adapters without
Notebook cell views branching on feature type.

`SpaceObjectProjectionRenderer` creates a display request from the referenced
MathObject and then embeds the existing `SpaceCanvasView`. It passes no mesh,
sampling data, or Metal handles through Notebook. The Space runtime remains the
sole owner of surface sampling, runtime admission, and Metal rendering.

## Command result artifacts

Notebook command execution is an adapter over `CommandRuntime`, with
`CASCommandBackend` remaining the sole execution layer. The initial recorded
commands are simplify, expand, factor, differentiate, and substitute. The
adapter lowers the source MathObject through the existing semantic expression
path, persists only the typed `CASOperationResult`, CommandKit diagnostics,
input/output `ObjectReference`s, and MathCore `DerivationStep`s, then creates
the output MathObject through the existing Plane expression pipeline.

`NotebookCommandResultArtifact` is attached to a `DerivationCell`. The
projection-free artifact deliberately excludes CommandKit graph/document
payloads, renderer caches, sampled data, and GPU resources. A source-object
revision change marks its artifact stale; it is a historical record, not a
reactive recomputation request. The derivation cell supports collapsed and
expanded structured-step presentation; its equality/result header toggles on
double click.

Command preparation is side-effect free. The Notebook transaction commits only
after the caller applies the prepared output MathObject to the existing project
document and the session observes it during synchronization. Command failures
never invoke that document mutation closure, never advance a graph revision,
and are retained only as failed transaction diagnostics—not undo entries.

## Authoring workflow

Formula and Object Cells expose a registry-backed Notebook command menu for
the currently supported CommandKit operations. Selecting a command serializes
only a `CommandInvocation` and source object ID into a module command. The
module handler calls the existing runtime, applies its result through the
normal document command path, and the Notebook session commits the derivation
artifact only after it observes that output object.

Each Cell also supports insert-after, duplicate, conversion between blank Text
and Formula authoring cells, deletion, and ordered movement as individual
Notebook transactions. Text Cells can append FormulaReference or
ObjectReference inline values. Their visual chips resolve the project object
by stable ID; no formula, Expr, projection payload, or rendered object is
copied into rich text.

## Structured substitution

Choosing **Substitute** opens a binding editor before a command transaction is
created. Its selectable variables are collected from the source object's
already-lowered `Expr`, preserving the exact `Symbol` identities used by CAS.
The replacement is authored in a fresh `MathInputSession`; its `EditorState`
is lowered through `MathNodeSemanticLowering` to an `Expr`. Only that typed
result forms `SymbolSubstitution`. No raw formula/LaTeX string parser or
Notebook-specific expression parser participates in this path. Invalid editor
lowering leaves the sheet open; a CommandKit rejection rolls back the pending
Notebook transaction without a document mutation or undo entry.
