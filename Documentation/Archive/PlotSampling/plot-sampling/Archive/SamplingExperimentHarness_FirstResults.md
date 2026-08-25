# Sampling Experiment Harness First Results

> 结果来源：2026-07-17，`SAMPLING_EXPERIMENT_SUMMARY=1 swift test --filter SamplingExperimentTests/phaseOneMatrixPrintsJsonlWhenExplicitlyRequested`。  
> 这是实验 reference sampling 的近似指标，不是数学真值证明。

## Shared budget

所有下表 case 使用同一个 balanced budget：最多 512 次参数 evaluation、256 输出点、32 segments、深度 8；cache enabled。

## Observed results

| Curve | Strategy | Actual eval | Requests | Cache hits | Points | Segments | Max screen error | Termination |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| sine | Uniform | 17 | 32 | 15 | 17 | 1 | 2.583 | completed |
| sine | Single midpoint | 65 | 144 | 79 | 33 | 1 | 0.638 |
| sine | Multi-probe | 129 | 240 | 111 | 33 | 1 | 0.638 |
| sine | Screen-initial | 257 | 320 | 63 | 65 | 1 | 0.162 |
| sin(100x) | Uniform | 17 | 32 | 15 | 17 | 1 | 106.020 | completed |
| sin(100x) | Single midpoint | 512 | 2215 | 1703 | 256 | 1 | 474.981 | point budget |
| sin(100x) | Multi-probe | 512 | 1619 | 1106 | 215 | 1 | 481.417 | evaluation budget |
| sin(100x) | Screen-initial | 512 | 1265 | 752 | 110 | 1 | 494.034 | evaluation budget |
| 1/x | Uniform | 17 | 32 | 15 | 16 | 2 | 5376.092 | completed |
| 1/x | Single midpoint | 71 | 166 | 95 | 36 | 2 | 5376.092 | completed |
| 1/x | Multi-probe | 139 | 274 | 135 | 36 | 2 | 5376.092 | completed |
| 1/x | Screen-initial | 363 | 594 | 231 | 92 | 2 | 5120.005 | completed |
| abs(x) | Uniform | 17 | 32 | 15 | 17 | 1 | ~0 | completed |
| abs(x) | Single midpoint | 65 | 144 | 79 | 33 | 1 | ~0 | completed |
| abs(x) | Multi-probe | 129 | 240 | 111 | 33 | 1 | ~0 | completed |
| abs(x) | Screen-initial | 257 | 320 | 63 | 65 | 1 | ~0 | completed |

## Interpretation

### Existing fact from experiment

- Single midpoint clearly fails to provide a reliable high-frequency result for `sin(100x)` under this budget: it reaches the point budget and has a large reference error.
- Multi-probe also reaches the evaluation budget and does not show lower max error than uniform in this first setup.
- Screen-initial creates more initial detail, but the measured high-frequency error is still large; this experiment does not prove improved feature recall.
- `1/x` produces two segments in all four strategies and the oracle reports no incorrect connection across the excluded parameter. Large reference error remains because asymptotic geometry is not solved by this first harness.

### Inference

The current reference metric is sensitive to asymptotic screen distance and does not alone separate “missed oscillation” from “poor approximation of a large-value branch”. A dedicated known-feature oracle is required before declaring a high-frequency winner.

### Recommendation

Do not promote any strategy to production from these results. The data supports a Phase 2 candidate composed of screen-initial density plus multi-probe refinement, but only after adding feature recall and safer discontinuity metrics.

