# Phase 1.5 Results

## Configuration

Results below use the balanced test budget, standard viewport, evaluation cache enabled, 4 logical-point minimum resolvable spacing and the fixed reference strategy `reference-uniform-v1` at density 1024. Reference sampling is an experimental approximation, not mathematical truth.

| Curve | Strategy | Zero recall | Extrema recall | Evaluations | Efficiency |
|---|---|---:|---:|---:|---:|
| `sin(10x)` | single-midpoint | 0.677 | 0.688 | 512 | 0.0840 |
| `sin(10x)` | multi-probe | 0.387 | 0.375 | 512 | 0.0469 |
| `sin(10x)` | screen + single | 0.677 | 0.688 | 512 | 0.0840 |
| `sin(10x)` | screen + multi | 0.355 | 0.344 | 512 | 0.0430 |
| `sin(30x)` | single-midpoint | 0.253 | 0.260 | 512 | 0.0957 |
| `sin(30x)` | multi-probe | 0.126 | 0.135 | 512 | 0.0488 |
| `sin(30x)` | screen + single | 0.284 | 0.281 | 512 | 0.1055 |
| `sin(30x)` | screen + multi | 0.137 | 0.146 | 512 | 0.0527 |
| `sin(100x)` | single-midpoint | 0.224 | 0.217 | 512 | 0.0918 |
| `sin(100x)` | multi-probe | 0.187 | 0.189 | 512 | 0.0781 |
| `sin(100x)` | screen + single | 0.215 | 0.208 | 512 | 0.0879 |
| `sin(100x)` | screen + multi | 0.103 | 0.094 | 512 | 0.0410 |

The denominator is the screen-resolvable oracle set, not the unfiltered analytic set. The data does not establish a globally superior strategy.

## Branch and parametric observations

`1/x` remains two segments. Its branch mean error is approximately 0.63 px for uniform and approximately 0.03–0.07 px for adaptive variants in this run, while the legacy maximum error remains thousands of pixels near the asymptote. `tan(x)` still exposes unsafe cross-pole behavior in the current sampler and therefore remains a failure case.

Circle radial and closure metrics are available. Lissajous reference geometry is measurable, but complete self-intersection topology is not claimed. Cusp remains sensitive to the current reference parameterization and budget.
