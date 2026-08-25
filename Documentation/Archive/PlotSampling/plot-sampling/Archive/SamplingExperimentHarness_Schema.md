# Sampling Experiment Harness Schema

Schema version: 2 for Phase 1.5.

## Experiment case

`SamplingExperimentCase` 包含：

- `id`
- `curve`
- `viewport`
- `budget`
- `strategy`
- `strategyVersion`
- `seed`

`seed` 本阶段没有被数学策略使用，但保留在 schema 中，以便后续 exploratory/artistic 复用相同 case 格式。

## Viewport

`SamplingExperimentViewport` 包含：

- world `xRange` / `yRange`；
- logical `pixelWidth` / `pixelHeight`；
- stable viewport ID。

实验使用 logical screen size，不把 Retina physical pixel 直接当成初始采样数量。

## Budget

`SamplingExperimentBudget` 包含：

- `initialIntervalCount`
- `maximumEvaluations`
- `maximumOutputPoints`
- `maximumSegments`
- `maximumSubdivisionDepth`
- `maximumDurationMilliseconds`
- `screenErrorTolerance`
- `maximumScreenSegmentLength`
- `logicalPointSpacing`
- `enableEvaluationCache`
- `visibleBoundsExpansion`
- `minimumResolvableScreenSpacing`
- `referenceDensity`
- `referenceStrategyVersion`

终止原因：

`completed`、`evaluationBudgetExceeded`、`pointBudgetExceeded`、`segmentBudgetExceeded`、`depthLimitReached`、`timeBudgetExceeded`、`cancelled`、`internalFailure`。

## Metrics

Phase 1.5 additionally outputs feature recall, branch-aware error, excluded reference counts, unsafe edge diagnostics, parameter/x/y evaluator counts, circle radial/closure metrics and efficiency fields. Viewport pair comparisons are represented by `SamplingExperimentViewportComparison` and report density shift, topology change, repeatability and reuse potential.

`actualEvaluations` remains one parameter evaluation. Phase 1.5 separately records `parameterRequests`, `parameterCacheHits`, `xEvaluatorExecutions`, `yEvaluatorExecutions` and `totalScalarEvaluatorExecutions`. These are adapter-observable evaluator calls, not a claim about every internal AST node.

无法可靠测量的字段应为 `null`，而不是零。

## JSONL

`SamplingExperimentResult.jsonLine` 使用 `JSONEncoder` 和 sorted keys，每个 result 独立一行。当前 JSON 结构将 metrics 放在 `metrics` 对象内，并保留：

- `schemaVersion`
- case/strategy/curve/viewport/budget IDs
- `seed`
- reference configuration and resolvable spacing
- `status`
- `durationMilliseconds`
- `budgetTerminationReason`
- `gitCommit`
- `timestamp`
- `segments`

特殊浮点值不会直接写入 JSON；指标使用 optional/null 语义。

## Deterministic hash

hash 输入包括策略 ID/version、curve、完整 viewport、完整实验 budget、reference version/density、resolvable spacing、seed、termination reason、segment 顺序、point 顺序、parameter/x/y/depth/provenance。

浮点 canonicalization：

- `-0.0` 与 `0.0` 统一为 `0`；
- NaN/Infinity 使用稳定文本；
- 其他 Double 使用 bit pattern；
- 不包含 timestamp、duration、内存地址或临时路径。
