# Experiment Framework

## Purpose

Experiment Framework 定义所有 Plot Sampling 实验的统一协议。它不描述某个 Strategy 的优缺点；Strategy 结论统一维护在 [Strategy Evaluation](StrategyEvaluation.md)。

## Experiment case

每个实验由稳定的 `Experiment Case` 表达：

- case ID；
- curve fixture；
- Viewport；
- Budget；
- Sampling Strategy；
- Strategy Version；
- Seed；
- Reference Version；
- Oracle Version；
- Schema Version。

## Runner lifecycle

```text
case
 → evaluator adapter
 → strategy execution
 → budget / cancellation checks
 → renderer-neutral result
 → reference comparison
 → oracle evaluation
 → JSONL result
```

Runner 必须保持输入、求值预算、输出顺序和 hash 的确定性。取消应返回部分结果及明确的 termination state。

## Shared protocol

所有实验使用同一套：

- Budget：maximum evaluations、output points、segments、subdivision depth 和可选 duration；
- Viewport Matrix：standard、zoomedIn、zoomedOut、offOrigin、nonSquare、asymmetricScale；
- Test Matrix：固定 curve fixtures 与显式 case 组合；
- Evaluator counter：parameter request、cache hit、scalar evaluator execution；
- Reference Sampling：高密度实验近似，不是数学真值；
- Oracle：实验评价元数据，不进入生产 SamplingCore；
- JSONL：每 case 一行，字段可独立解析；
- Deterministic Hash：包含可重现输入、Strategy Version、Reference Version、Oracle Version 和有序输出结构。

实验配置变化必须升级或明确变更对应的 Version，避免错误复用旧结果。

## Adaptive surface experiment extension

Phase 6.8 的 surface 实验必须保持在 test/harness 边界，不改变生产 strategy。每个 surface case 追加：

- parameter-domain bounds；
- normalized quality；
- maximum triangles；
- maximum output vertices；
- maximum evaluations；
- maximum refinement depth；
- refinement estimator version；
- balancing/triangulation version。

固定首批 fixture：

| Category | Fixture | Required observation |
|---|---|---|
| Flat | `z=x+y` | root leaf，2 triangles |
| Globally curved | `z=x²+y²` | quality 单调且 budget 有界 |
| Local curvature | localized bump / quartic | refinement 集中在高变化区域 |
| Discontinuity | restricted/undefined patch | 不跨 boundary 连接 |
| Parametric | sphere patch | normal variation 与 seam/topology |

test-only reference scheduler 用于冻结 best-first、triangle budget、2:1 balance、failure status 和 deterministic tie-break。它不是几何精度证据，也不是 production implementation。
