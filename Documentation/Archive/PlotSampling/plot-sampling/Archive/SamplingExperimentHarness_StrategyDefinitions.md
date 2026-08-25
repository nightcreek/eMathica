# Sampling Experiment Harness Strategy Definitions

## Uniform

在参数范围内按 `initialIntervalCount` 等距建立区间，输出端点，不做自适应细分。它是固定步长性能和混叠基线，不读取生产 quality preset。

## Single Midpoint Adaptive

每个区间计算端点和 `1/2` probe，在屏幕空间比较 probe 位置与端点弦的线性插值误差；超过 `screenErrorTolerance` 或超过最大屏幕线段长度时递归二分。

当前实现具备：

- 最大 evaluator budget；
- 最大点数；
- 最大递归深度；
- cancellation；
- depth/预算终止状态；
- deterministic parameter order。

它有意保留单中点对称振荡漏采风险。

## Multi-Probe Adaptive

每个区间确定性检查 `1/4`、`1/2`、`3/4`，取三个屏幕弦误差的最大值作为细分依据。重复参数通过实验 cache 记录，probe 位置不随机。

总请求数不必总是高于 Single-Midpoint：更高的单次 probe 成本可能换来较少递归。Phase 1 必须同时比较 `evaluationRequests`、`actualEvaluations`、`cacheHits`、输出点数和误差。

## Screen-Initial + Single Midpoint

Stable strategy ID: `screenInitialSingleMidpoint`.

先按 logical viewport dimension 和 `logicalPointSpacing` 计算初始区间数，再在这些区间上使用单中点细分。strategy ID 与 version 进入 deterministic hash。

## Screen-Initial + Multi-Probe

Stable strategy ID: `screenInitialMultiProbe`.

先按 logical viewport dimension 和 `logicalPointSpacing` 计算初始区间数，再在这些区间上使用 1/4、1/2、3/4 Multi-Probe 细分。它不是 physical-pixel sampler，也没有接入显示 scale。

当前实现使用：

```text
logical screen size
 -> initial interval count
 -> selected midpoint or multi-probe refinement
 -> shared budget enforcement
```

它仍不是生产算法，尤其没有多尺度探索、频率分析或稳定 zoom reuse。

## Explicit non-goals

本阶段没有实现随机 probe、低差异序列、导数/曲率、区间算术、CAS singularity hint、艺术采样、adaptive Marching Squares、quadtree、GPU、SIMD 或生产缓存。
