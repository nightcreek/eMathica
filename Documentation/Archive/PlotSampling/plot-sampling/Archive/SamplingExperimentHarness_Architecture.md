# Sampling Experiment Harness Architecture

> Phase 1.1；仅实验代码；不属于生产采样 API。

## Target choice

本阶段采用现有 `EMathicaMathCoreTests` 测试 target，新增目录：

```text
SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SamplingExperiments/
```

没有新增 product、executable target 或 `Package.swift` 修改。

选择测试 target 的原因：

- 实验当前需要测试断言、临时 JSONL 和固定 fixture，不需要 App 或 CLI 生命周期；
- 可直接复用 `ExprEvaluator`、`SamplingViewport2D` 和当前 implicit sampler；
- 不改变正式依赖图；
- 不会被 Plane、Workspace 或 App 依赖；
- 后续如果需要批量命令行运行，可以在协议稳定后再抽出 experimental executable。

## Dependency boundary

```text
EMathicaMathCoreTests/SamplingExperiments
    -> @testable EMathicaMathCore
        -> ExprEvaluator / SamplingViewport2D / ImplicitCurveSampler2D
```

实验策略只产生 renderer-neutral 的 `SamplingExperimentSegment` 和 `SamplingExperimentPoint`。不依赖 SwiftUI、Canvas、Path、Metal、Plane 或 Workspace。

## Isolation guarantee

- 生产 `SamplingCore` 源码未修改；
- `GraphIntentSampler2D` 默认行为未修改；
- 未接入 Plane、preview、hit-test 或 committed render；
- 未修改质量 preset；
- 未删除 legacy sampling；
- 未新建 `EMathicaPlotSamplingKit`。

## Extension points

后续可在本目录加入：

- reference strategy version；
- parameter-curve fixtures；
- richer evaluator state mapping；
- CSV/JSONL file sink；
- feature recall oracle。

本阶段不实现 derivative、curvature、random probing、exploratory backend、artistic backend、adaptive implicit quadtree 或 production cache。

