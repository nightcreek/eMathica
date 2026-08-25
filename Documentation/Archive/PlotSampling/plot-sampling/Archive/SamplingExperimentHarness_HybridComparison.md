# Phase 1.5 Hybrid Strategy Comparison

The old ambiguous `screenInitialHybrid` name is replaced by two explicit test-only strategies:

| Strategy ID | Seed intervals | Refinement probes |
|---|---:|---|
| `screenInitialSingleMidpoint` | screen-driven | midpoint |
| `screenInitialMultiProbe` | screen-driven | 1/4, 1/2, 3/4 |

The two strategies share evaluator, viewport, budget, reference configuration, oracle and seed. Their strategy IDs and version are part of the deterministic hash.

In the balanced standard viewport matrix, `screenInitialMultiProbe` does not outperform `screenInitialSingleMidpoint` on `sin(10x)`, `sin(30x)` or `sin(100x)` feature recall. It has a higher probe cost per refined interval and reaches the same evaluation cap while producing lower recall in these cases. This is evidence against making multi-probe the unconditional default, not evidence that it is useless in every viewport or budget.
