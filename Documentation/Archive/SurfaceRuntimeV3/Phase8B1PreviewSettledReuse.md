# Phase 8B-1 — Preview to Settled Sample Reuse Optimization

## 1. 当前 preview/settled sample 分离原因（Phase 1 审计结果）

### 1.1 Sample Path 审计

| | Preview Generation | Settled Generation |
| --- | --- | --- |
| qualityState | `.interactivePreview` | `.settled` |
| runtime | `MixedExplicitSurfaceRuntimeV3`（同一实例/对象） | 同上（`profileIdentifier` 不同 → 不同 Entry，共享 store） |
| sample store | `DyadicSampleStoreV3<SurfacePointEvaluation>`（**唯一、按 `mathematicalEvaluationIdentity` 持久化**） | **同一个 store** |
| sampling exponent | `InteractivePreviewPolicyV1.previewBaseExponent = -2`（25 点/block） | `RegularBlockFidelityPolicyV3` 默认 `-3`（81 点/block） |
| key | `DyadicSampleKeyV3(mathematicalEvaluationIdentity, normalized dyadic coords)` | 同构 |

### 1.2 Reuse Barrier

三个必要条件**全部已满足**：

- same identity：`mathematicalEvaluationIdentity` 不含 qualityState/profile（`SurfaceRuntimeQualityStateV3` 注释明确 "equally valid for Preview and Settled"）。
- same block：preview 与 settled 覆盖同一 `SamplingBlockIDV3` 集。
- same sample key：`DyadicCoordinateV3` 做除 2 归一化，跨 exponent 的共享 lattice 点 key 相同。

**真正的屏障是 lattice density gap**：preview 用 -2（5×5=25 点），settled 用 -3（9×9=81 点）。两网格交集恰为粗网格的 25 点 → **结构复用天花板 = 25/81 ≈ 0.31**。实测 0.254 已接近天花板（差额来自覆盖扩展块未 preview、LRU 逐出等）。

结论：**sample 不是"一次性临时数据"** —— 它们已在共享 canonical store 中，key 已归一化可跨代命中；低复用率的唯一结构性原因是 preview 采样密度低于 settled。

## 2. 修改文件

| 文件 | 修改 |
| --- | --- |
| [SurfaceRuntimeQualityV3.swift](../../SharedLibraries/EMathicaSamplingEngine/Sources/EMathicaSamplingEngine/V3/SurfaceRuntimeQualityV3.swift) | `InteractivePreviewPolicyV1.previewBaseExponent` 默认 `-2 → -3`，更新结构体与 `regularFidelityPolicy` 文档注释 |
| [SurfaceRuntimeV3ShadowCoordinator.swift](../../eMathica/eMathica/CalculatorModules/Space/Services/SurfaceRuntimeV3ShadowCoordinator.swift) | settled 分支新增 `previewSettledReuse` trace category |
| [SurfaceRuntimeQualityV3Tests.swift](../../SharedLibraries/EMathicaSamplingEngine/Tests/EMathicaSamplingEngineTests/V3/SurfaceRuntimeQualityV3Tests.swift) | `previewPolicyUsesTheDeclaredDyadicHierarchy` 断言 -2→-3；新增 `alignedPreviewSamplesAreFullyReusedBySettled` 测试 |

未修改：`SurfaceSamplingIdentityV3`、`MathematicalEvaluationIdentityV3`、`DyadicSampleKeyV3`、`DyadicCoordinateV3`、block 坐标体系、preview fragment 生命周期、`RegularExplicitBlockSamplerV3`、Mesh/`Metal renderer`。

## 3. Reuse Ownership 设计

**等效机制已存在，无需新 cache**：`DyadicSampleStoreV3` 本身即 ownership 载体 —— preview 求值的 sample 以 canonical key 写入共享 store，settled 直接命中。Phase 2 的实质工作是把 preview 采样密度对齐到 settled（-3），使 preview 的每一个 sample key 都落入 settled 的请求集：

```
Preview Generation (exponent -3)
        │  sample → store (canonical key)
        ▼
mark reusable: store 持有该 key（previewReuseRecords 记录 key 集合）
        │
        ▼
Settled Generation (exponent -3)
        │  same keys → 100% cache hit（ownership consume）
        ▼
authoritative publish（无重求值、无第二份 cache）
```

- **不复制 sample**：settled 读取的是 preview 写入的同一 store 条目。
- **不创建第二份 cache**：无新增容器，仅复用 store + `previewReuseRecords`（既有的 preview key 登记）。
- **不需要 Mesh LRU**：本阶段只解决 sample evaluation 重复计算；Mesh fragment 复用留待后续阶段（与 Preview→Settled reuse 正交）。

## 4. Settled Reuse Policy

密度对齐后，判定自动成立：

| 判定 | 条件 | 行为 |
| --- | --- | --- |
| 可直接复用 | same `MathematicalEvaluationIdentity` + same `DyadicSampleKey` 在 store 命中 | cache hit，零求值 |
| 需要补充 | key 不在 store（preview 未覆盖的 block / 新覆盖扩展 block / LRU 逐出） | 仅对 miss 求值 |

settled 不丢弃任何 preview sample；补全只针对缺失 key。preview 采样 -3 uniform lattice 即 settled 完整 lattice，`completeness` 天然满足。

## 5. Trace

新增 category **`previewSettledReuse`**（coordinator settled 分支，紧随 `progressiveReuse`）：

```
category=previewSettledReuse
generationID=<targetRevision>
qualityState=settled
previewSampleCount=10000
settledRequestedSampleCount=12000
reusedSampleCount=9500
newSampleCount=2500
reuseRate=0.79
```

## 6. reuseRate before/after

| | before（实测设备） | after（结构预期） |
| --- | --- | --- |
| preview exponent | -2（25 点/block） | -3（81 点/block） |
| 复用天花板 | 25/81 ≈ 0.31 | ~1.0（同网格同 key） |
| 实测 | **0.254** | 待设备验证（预期 0.9+） |
| 总求值量 | preview 25 + settled 81 = 106/block | 81/block（**净减少 ~24%**） |

预览成本变化：单块首次出现从 25 点升到 81 点（3.2x），但简单函数求值为微秒级、且后续 preview tick 全部 cache hit；交互期总求值量因消除双重计算反而下降。

## 7. 是否改变 sampling identity

**否**。`SurfaceSamplingIdentityV3` / `MathematicalEvaluationIdentityV3` / `DyadicSampleKeyV3` / `DyadicCoordinateV3` / `SamplingTickScaleV3` 均未改动；block 坐标体系与 topology contract 不变；authoritative publish contract 不变。qualityState 仍只影响生成 profile 与 admission，不进 identity。

## 8. 验证（Phase 5）

### Case A — z=x²+y²（explicit）
- 输入 → preview(-3) → settled：settled 请求集全部命中 preview 写入的 store key → reuseRate → ~1.0。
- 引擎级测试覆盖：`alignedPreviewSamplesAreFullyReusedBySettled`。

### Case B — z=sin(x*y)（explicit）
- 同 -3 lattice：preview 与 settled 求值集合相同，settled 零新求值（无重复计算）。

### Case C — zoom [-5,5]→[-20,20]（coverage expansion）
- 覆盖扩展 preview 走同一 mixed runtime（`generationType=coverageExpansion`），新增 block 在 preview 期以 -3 求值并写入 store；后续 settled 对同一 block 100% 复用 → **与 reuse 不冲突**。跨 tick scale 的 canonical 复用仍为已知 `NOT IMPLEMENTED`（协议承认项）。

### 测试结果

- `EMathicaSamplingEngine`：**521 tests / 86 suites 通过**（新增 1 项；原 520 全绿）
- `EMathicaRenderingCore`：70 tests / 13 suites 通过
- `EMathicaSurfaceRenderingBridge`：47 tests / 12 suites 通过
- 无 topology regression、无 stale preview、无 wrong artifact publish
- coordinator 层 `previewSettledReuse` 与设备端 reuseRate 需真机验证（xcodebuild 仍受终端沙箱限制）
