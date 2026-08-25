# Sampling Experiment Harness Failure Matrix

| Case | Uniform | Single midpoint | Multi-probe | Screen-initial hybrid |
|---|---|---|---|---|
| `sin(x)` | completed, coarse error | lower error | same first error as midpoint, more requests | lowest measured error, more points |
| `sin(100x)` | completed but severe aliasing/reference error | point budget; large error | evaluation budget; partial output; large error | evaluation budget; more initial points but still large error |
| `sin(1/x)` | fixture registered; not in compact first matrix | fixture registered; not in compact first matrix | fixture registered; not in compact first matrix | fixture registered; not in compact first matrix |
| `1/x` | two segments, large asymptotic error | two segments, more requests, same large asymptotic error | two segments, more requests, same large asymptotic error | two segments, more points, slightly lower measured error |
| `abs(x)` | completed; effectively exact on reference | completed; unnecessary extra work | completed; more probe work without visible error benefit | completed; densest output without visible error benefit |
| `sqrt(abs(x))` | fixture registered | fixture registered | fixture registered | fixture registered |
| circle | parametric fixture ready | parametric fixture ready | parametric fixture ready | parametric fixture ready |
| Lissajous | parametric fixture ready | parametric fixture ready | parametric fixture ready | parametric fixture ready |

## Important limitations

- This is a first failure matrix, not a universal ranking.
- The compact first result run directly measured `sine`, `sin(100x)`, `1/x` and `abs(x)`.
- `sin(1/x)`, Lissajous and cusp are registered and covered by model/evaluator paths but require a wider matrix run before quantitative claims.
- `cubeRoot` is explicitly blocked by current evaluator support for `cbrt`; it is not reported as a successful curve run.
- No high-frequency feature recall oracle exists yet; “severe aliasing” is inferred from reference error and coarse output, not a theorem.

