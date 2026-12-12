# Sampling Math Stress

This is a reusable command-line harness that imports the production `Sampling` package and calls its default `SamplingEngine.sample` entry point, including bounded automatic budget recovery. It has no UI dependency and does not copy the production sampler.

Run from the repository root:

```sh
swift run --package-path 03-Validation/Sampling-Math-Stress SamplingMathStress 03-Validation/Sampling-Math-Stress/Results
```

The deterministic matrix contains the 15 explicit, 8 parametric, and 7 polar seed definitions from the objective. The runner constructs a structured `Expr` for every request and supplies a separate recursive numeric evaluator for that same AST; a second, direct formula implementation provides dense reference observations. Each seed runs at four transformation settings (base, phase/offset, frequency/amplitude, and monotone nonuniform parameter remapping for parametric curves) and three panned viewport scales with a 960×640 non-equal pixel aspect ratio, for 360 requests. Each request records the exact formula, transformation values, actual domain, viewport, quality, budget, counts, status, per-case duration, pointwise evaluator/reference agreement, and a dense numeric chord-error diagnostic in `results.json`. Up to 20 SVGs are retained, with the first representative cases and high-error cases prioritized.

The dense evaluator is a finite diagnostic, not mathematical ground truth or a proof of continuity. A `null` error means no valid comparison chord was available; an infinite error indicates a reference evaluation was undefined inside an emitted chord. The harness reports the production result as returned and does not smooth, interpolate, or repair its segments.
