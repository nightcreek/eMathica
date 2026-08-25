# CAS P0.5 — Plane Hit-Test Semantic Consumer

## Scope

The explicit X/Y fallback in `PlaneHitTestService` now enters the canonical
semantic sampling overload. This is a consumer-boundary migration only; it
does not change hit-test geometry, sample counts, or the implicit preview path.

## Change

```text
AlgebraExpression + [String: Double]
→ semanticExpression(from:)
→ Expr + [Symbol: Double]
→ PlaneLegacyExplicitSampling.sampleExplicitY/X
→ PlotSegment
→ screen-distance hit test
```

Conversion failure produces no segments and therefore no hit. The existing
legacy overload remains available for compatibility callers elsewhere.

## Preserved behavior

- explicit-Y sampling uses `min(2400, max(240, Int(width / 1.5)))`;
- explicit-X sampling uses `min(2400, max(240, Int(height / 1.5)))`;
- the same visible world rectangle is used;
- the same segment filtering and screen-distance threshold are used;
- parameter values retain their numeric values while crossing from string
  names to `Symbol` keys.

## Boundary status

The direct explicit X/Y Plane consumers are now semantic:

- `PlaneDraftPreviewService`;
- `PlaneObjectRendererView`;
- `PlaneHitTestService`.

`ProjectPreviewRenderer` remains outside this slice because its preview path
also contains implicit-curve handling and is a separate integration boundary.

## Validation

The existing `PlaneHitTestServiceTests` cover explicit hit detection and
discontinuity behavior. Package-level MathCore and WorkspaceKit tests remain
the executable evaluator regression coverage. The App test target is currently
blocked by unrelated existing `eMathicaTests` compilation errors in
FormulaKeyboard and thumbnail symbols; no production code was changed to work
around those failures.
