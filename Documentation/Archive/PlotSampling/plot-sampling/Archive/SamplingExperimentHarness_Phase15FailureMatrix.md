# Phase 1.5 Failure Matrix

| Case | Result | Interpretation |
|---|---|---|
| `sin(10x)` | screen + multi has lower recall than screen + single | Probe cost consumes the shared evaluation budget |
| `sin(30x)` | all strategies miss a substantial fraction | Current one-dimensional budget is insufficient |
| `sin(100x)` | all strategies alias; screen + multi is lowest recall | Screen seeding alone is not a high-frequency guarantee |
| `sin(1/x)` | finite, resolvable subset only | Infinite oscillation cannot be scored as fully recoverable |
| `1/x` | two branches, branch error interpretable | Legacy max error remains asymptote-dominated |
| `tan(x)` | cross-pole connection remains possible | Branch oracle exposes a real safety failure |
| `circle` | radial/closure metrics available | Suitable first parametric baseline |
| `Lissajous` | geometry measurable; topology not complete | Do not claim all self-intersections detected |
| `cusp` | budget-sensitive large errors | Requires cusp-specific feature oracle later |

These are measured outcomes under one fixed matrix, not universal rankings.
