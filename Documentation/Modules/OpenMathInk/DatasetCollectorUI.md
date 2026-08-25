# OpenMathInk Collector UI Foundation

## Boundary

`DatasetCollectorRootView` is a UI consumer of `OpenMathInkDatasetCore`.
It has no dependency on eMathica Notebook, `MathObject`, CAS, a recognizer,
or a training runtime.

## Capture and persistence

```
PKCanvasView / PKDrawing
        |
DatasetInkDrawingAdapter
        |
InkStroke + InkPoint
        |
InkSample
        |
InkDatasetStore
```

PencilKit is a transient authoring surface only. The saved sample contains
structured points with relative time, pressure, altitude, and azimuth plus
canvas metadata and an enclosing bounding box. It does not contain a PNG,
bitmap, screenshot, or `PKDrawing` blob.

## Workflow

The UI supports a new draft, Pencil/finger drawing, raw-LaTex labeling,
validation, saving, sample-list selection, vector stroke review, and dataset
export. Saved samples are redrawn from `InkStroke` values by
`DatasetInkReviewView`, so inspecting a sample uses the same data that export
uses.

The collector also supports a compact prompted mode. A versioned prompt corpus
supplies a target expression and expected canonical label; the UI writes only
its stable prompt ID and corpus version to sample provenance. Raw LaTeX remains
a separate collector-entered field. The sidebar reports prompt coverage and
categories that have not yet been represented.

`DatasetCollectorWorkspaceState` keeps drawing undo/redo snapshots only in
memory. They are authoring state and deliberately do not change the persisted
dataset schema.

## Label extension point

The initial UI stores raw LaTex. `setMathInputCompatibleLabel(_:)` accepts the
opaque `MathInputCompatibleExpression` value supplied by a future MathInput
screen. DatasetCore neither parses that text nor interprets serialized AST
bytes; MathInput remains the future owner of that work.
