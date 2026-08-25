# Phase 1.5 Branch-Aware Error

The original maximum screen error is retained for continuity, but it is not suitable as the only metric near asymptotes. Phase 1.5 adds a branch-aware view for `1/x`, `tan(x)`, `log(x)` and `sqrt(x)`.

## Measurements

- `branchMaximumScreenError`, `branchMeanScreenError` and `branchP90ScreenError` use only reference points that are valid for the curve and inside a fixed viewport expansion margin.
- Candidate segments are matched by parameter interval, so a branch on the opposite side of a discontinuity cannot become the nearest geometry.
- `excludedReferencePointCount` records reference points removed by domain or visible-bound filtering.
- `crossedExcludedIntervals` remains a safety metric and is independent of geometric error.
- `unsafeLargeScreenEdges` records unusually long edges near known excluded parameters.

## Interpretation

For `1/x`, the two output branches remain separate and branch error becomes interpretable, while the legacy maximum error remains dominated by large values near zero. For `tan(x)`, the current first-generation sampler can still connect across several poles; this is a measured failure, not hidden by the branch metric.

The oracle is test-only and must not be moved into `SamplingCore`.
