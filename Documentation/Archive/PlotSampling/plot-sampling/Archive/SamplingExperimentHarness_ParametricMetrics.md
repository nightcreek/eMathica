# Phase 1.5 Parametric Metrics

Parameter curves are evaluated as parameter requests, not as a single opaque scalar evaluation.

The result records:

- `parameterRequests` and `parameterCacheHits`;
- `xEvaluatorExecutions` and `yEvaluatorExecutions`;
- `totalScalarEvaluatorExecutions`;
- circle radial and closure metrics where an analytic unit-circle oracle exists.

The current fixture evaluates x(t) and y(t) through two evaluator calls. This is a measurement of the experiment adapter's observable calls, not a count of every internal AST node evaluation.

`circle` has radial and closure metrics. `Lissajous` has reference geometry and segment metrics but no claim of complete self-intersection topology recognition. `cusp` remains a first-generation geometry case; cusp-neighborhood feature recall is not yet a formal oracle.
