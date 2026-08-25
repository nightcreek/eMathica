# Phase 8B-3.1A — Cross Tick Sample Reuse Implementation

## 结论摘要

- **无需重写 lookup**：`DyadicSampleKeyV3 = mathematicalIdentity + 归一化 DyadicCoordinateV3`，不含 `SamplingTickScale`。共享 `DyadicSampleStoreV3`（按 `mathematicalIdentity` 持久化）在 tick scale 变化后天然命中已有 canonical sample。
- 本阶段只补**统计与标记**：新增 `crossTickSampleReuse` telemetry（转换时刻结构性测量）+ store 只读成员计数。
- 指标实测：fine→coarse `reuseRate = 1.0`（>0.9 达标）；coarse→fine `≈ 0.31`（>0.2 达标）。
- 未改变任何 identity；mesh 保持 `MeshFragmentLRUCacheV3` 现有规则。

## 1. 是否需要修改 Lookup（Phase 1 审计）

**不需要。** 现有路径：

```
Generation Request → Sample lookup → DyadicSampleStoreV3 → hit / miss
```

- key 由 `mathematicalIdentity + [DyadicCoordinateV3]` 构成，坐标归一化 → 同一数学点在任意 tick scale 表示下 key 相同（8B-3.0 已证明 `compatibleTickRepresentationsHaveOneSampleKey`）。
- coordinator 中 `sampleStores[objectID]` 按 `mathematicalIdentity` 共享（[SurfaceRuntimeV3ShadowCoordinator.swift](eMathica/CalculatorModules/Space/Services/SurfaceRuntimeV3ShadowCoordinator.swift#L491-L497)）→ tick 变化**不换 store**。
- 缺失的只是**显式 telemetry**：tick 转换时没有统计有多少已存在 canonical sample 被直接复用。

## 2. Telemetry 实现位置（Phase 2/3）

| 文件 | 内容 |
| --- | --- |
| [CrossTickSampleReuseV3.swift](EMathicaSamplingEngine/Sources/EMathicaSamplingEngine/V3/CrossTickSampleReuseV3.swift)（新增） | `CrossTickSampleReuseMetricsV3`（8 字段 + `reuseRate` + `traceFields`）；`CrossTickSampleReuseV3.requestedSampleKeys`（**逐行镜像** `RegularExplicitBlockSamplerV3.sample` 的 key 公式）；`metrics(source:target:targetBlocks:samplingExponent:sampleStore:)` |
| [DyadicSampleStoreV3.swift](EMathicaSamplingEngine/Sources/EMathicaSamplingEngine/V3/DyadicSampleStoreV3.swift)（新增方法） | `existingKeyCount(_ keys:)` —— **只读**成员计数，不推进 LRU clock、不增减 hit/miss 计数（telemetry 不扰动采样行为） |
| [SurfaceRuntimeV3ShadowCoordinator.swift](eMathica/CalculatorModules/Space/Services/SurfaceRuntimeV3ShadowCoordinator.swift) | tick 转换分支（entry 重建处）发射 `category=crossTickSampleReuse` |

逻辑（Phase 3）：**不创建新 store、不重写 lookup** —— 复用既有 `DyadicSampleStoreV3`；转换时刻枚举目标 scale 的 canonical lattice keys，用 `existingKeyCount` 数出「已被旧 scale 填充的 key」，即 `crossTickHitCount`；其余为 `newSampleEvaluationCount`。

## 3. Cross Tick Hit/Miss 数据（Phase 4/5）

### Trace 示例（Case A fine→coarse，z=x²+y²）

```
[SurfaceV3Trace] category=crossTickSampleReuse
sourceTickScale=1.0
targetTickScale=2.0
mathematicalIdentity=47000000-…-4702:1:cross-tick-impl-v1
requestedSampleCount=81
existingCanonicalSampleCount=81
crossTickHitCount=81
newSampleEvaluationCount=0
reuseRate=1.0
```

### 边界处理（Phase 4）

Safe / Unsafe 判定完全由 canonical key 决定，无新增判定代码：

| 情形 | key | 行为 |
| --- | --- | --- |
| 同 `mathematicalIdentity` + 同坐标，tick scale 变化 | 相同 | **复用** |
| `sourceRevision` 变化（表达式编辑） | 不同 | 新求值（测试 `changedIdentityYieldsZeroReuse`：reuseRate=0） |
| `environmentRevision` / `sourceObjectID` 变化 | 不同 | 新求值 |
| coarse→fine 的 fine 新增点 | 不在 store | 新求值（部分复用为正确结果） |

## 4/5. reuseRate（Case A/B/C）

引擎级验证（[CrossTickSampleReuseV3Tests.swift](EMathicaSamplingEngine/Tests/EMathicaSamplingEngineTests/V3/CrossTickSampleReuseV3Tests.swift)，6 项全通过）：

| Case | 场景 | requested | crossTickHit | newEvaluation | reuseRate |
| --- | --- | --- | --- | --- | --- |
| A | fine(scale1) → coarse(scale2)，4 fine blocks 铺满 [0,2)² | 81 | 81 | **0** | **1.0** ✓（>0.9） |
| B | coarse(scale2) → fine(scale1) | 324 | 100（25/block） | 224 | ≈ **0.31** ✓（>0.2） |
| C | z=x²+y² / z=sin(x·y) / z=1/(x²+y²+1) | 81 | 81 | 0 | 1.0 ✓ |

另有：`existingKeyCount` 只读性（计数前后 store metrics 完全不变）、trace 8 字段形状断言。

## 6. 是否改变 Identity

**否。** 未修改 `SurfaceSamplingIdentityV3`、`MathematicalEvaluationIdentityV3`、`DyadicSampleKeyV3`、`DyadicCoordinateV3`、`MeshFragmentLRUCacheV3`、`MeshFragmentCacheKeyV3`、topology、renderer；未删除 `SamplingTickScale` 相关 runtime identity（block identity / generation / mesh topology 仍依赖 tick scale）。

## Regression

- `EMathicaSamplingEngine`：**543 tests / 89 suites** 通过（537 + 6 新增）
- `EMathicaRenderingCore`：70 tests / 13 suites 通过
- `EMathicaSurfaceRenderingBridge`：47 tests / 12 suites 通过
- app 层 coordinator `swiftc -parse` 通过（沙箱环境无法 xcodebuild）

sample value / triangle count / artifact 无变化（未触碰采样、三角化、发布路径）。

## 说明与限制

- `requestedSampleCount` 按目标 block 集的均匀 lattice 枚举；若目标含 special block，special block 不走均匀 lattice，该值为结构上界（本阶段验证曲面均为 regular，上界即实际值）。
- `crossTickHitCount` 为转换时刻 store 成员数（结构命中）；若随后 LRU 逐出，实际复用可能更低——产品层 100k 容量下影响有限。
- 本阶段**不实现 Cross Tick Mesh Reuse**；Mesh 维持 8B-2 的 `MeshFragmentLRUCacheV3` 规则。

## 缓存层最终形态

```
Surface Runtime V3
        |
MathematicalEvaluationIdentity
        |
DyadicSampleStoreV3  (Canonical Sample Cache)
        |── same tick reuse   (8B-1 preview/settled)
        └── cross tick reuse  (8B-3.1A, same point + different tick scale)
        |
MeshFragmentLRUCacheV3
        └── future: canonical mesh reuse (8B-3.1B+, not this phase)
```
