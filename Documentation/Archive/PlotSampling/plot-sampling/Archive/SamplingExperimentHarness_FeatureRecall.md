# Phase 1.5 Feature Recall

## Scope

Feature recall is an experiment oracle, not production sampling logic. The current implementation supports analytic zero and extremum candidates for `sin(kx)` with `k = 1, 10, 30, 100`, plus zero candidates for `sin(x²)` and a finite, screen-resolvable subset for `sin(1/x)`.

The balanced configuration uses a fixed `minimumResolvableScreenSpacing` of 4 logical points. Features closer than this after viewport projection are excluded from the primary recall denominator, while the analytic candidate count remains bounded and observable.

## Observed features

Observed zero crossings come from sign changes between adjacent points in the same segment. Observed extrema come from discrete slope sign changes. Segment boundaries, invalid samples and long edges are never used to infer additional features. A long edge crossing several theoretical zeros counts as at most one observed crossing.

`aliasingSuspected` is a diagnostic heuristic. It is set when recall is low or the output density is too low for the expected feature count; it is not a mathematical proof of aliasing.

## Limitations

`sin(x²)` extrema are intentionally not reported in Phase 1.5. `sin(1/x)` is evaluated only over a finite analytic candidate cap and then filtered by screen resolvability. No result claims recovery of its infinite oscillation structure.
