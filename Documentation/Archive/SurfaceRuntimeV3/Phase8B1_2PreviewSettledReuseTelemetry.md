# Phase 8B-1.2 — Preview Settled Reuse Telemetry

## 1. Reuse Boundary 位置（Phase 1 审计）

### Preview Sample Production Boundary

- **写入点**：[RegularExplicitBlockSamplerV3.sample](EMathicaSamplingEngine/Sources/EMathicaSamplingEngine/V3/RegularExplicitSamplingV3.swift#L113) → `sampleStore.insert(evaluation, for: key)`。preview 生成的 canonical sample 直接写入**共享** `DyadicSampleStoreV3`（按 `mathematicalEvaluationIdentity` 持久化）。
- **采集点**：[SurfaceRuntimeV3ShadowCoordinator.swift](eMathica/CalculatorModules/Space/Services/SurfaceRuntimeV3ShadowCoordinator.swift#L854) preview publish 时 `activeRegularSampleKeys()` → `PreviewReuseRecord`（含 `generationID`、key 集、publish 时间）。

### Settled Sample Consumption Boundary

- **查找点**：同一 `sample()` → `sampleStore.value(for: key)`（L105）。**hit = 直接复用**；**miss = 新求值 + insert**。
- **请求集**：settled publish 时 `activeRegularSampleKeys()` 为该代的完整请求 key 集。

判定完全位于共享 store 的 hit/miss：同一 canonical key（dyadic 归一化）preview 已求值即被 settled 命中。

## 2. Telemetry 实现位置（Phase 2/3）

| 文件 | 内容 |
| --- | --- |
| [PreviewSettledReuseMetricsV3.swift](EMathicaSamplingEngine/Sources/EMathicaSamplingEngine/V3/PreviewSettledReuseMetricsV3.swift)（新增） | 轻量统计对象：`surfaceID / previewGenerationID / previewSampleCount / settledGenerationID / settledRequestedSampleCount / reusedSampleCount`，派生 `newSampleCount` 与 `reuseRate`，输出 `traceFields` |
| [SurfaceRuntimeV3ShadowCoordinator.swift](eMathica/CalculatorModules/Space/Services/SurfaceRuntimeV3ShadowCoordinator.swift) | `PreviewReuseRecord` 增加 `generationID`；settled 分支构造 `PreviewSettledReuseMetricsV3` 并 emit `category=previewSettledReuse` |

生命周期：preview generation start → preview publish 采集 key 集（登记 previewGenerationID）→ settled generation 请求 key 集 → 交集 → emit 最终 metric。

## 3. Trace 示例

```
[SurfaceV3Trace] category=previewSettledReuse
surfaceID=8B1C…-surface
previewGenerationID=42
previewSampleCount=10000
settledGenerationID=43
settledRequestedSampleCount=12000
reusedSampleCount=9500
newSampleCount=2500
reuseRate=0.792
```

## 4/5. reuseRate（z=x²+y² / z=sin(x*y)）

引擎级验证（`SurfacePreviewProgressiveV3Tests.settledReusesPreviewPublishedSamplesAtRuntimeLevel`）：preview(-3) publish 后 settled(-3) 复用 → `reuseRate > 0.9`、`newSampleCount == 0`（同 block 集）。

真机 Case A/B 的 `previewSettledReuse` 实测值待新构建验证（当前设备安装的是 Phase 8A-4 构建，pre-8B-1）。预期：
- Case A（z=x²+y²，同 viewport 静止 settled）：reuseRate 接近 1.0
- Case B（z=sin(x*y)）：高变化区可能触发 `requiresSpecial`，special block 不进入 `regularSampleKeys`，regular 部分仍应高复用
- Case C（zoom 扩展）：`newSampleCount` 随新增 block 合理增长，已有区域 `reusedSampleCount` 保持

## 6. 是否修改行为

**否**。仅统计与 trace：
- 未修改 sampling identity、`DyadicSampleStoreV3`、cache lookup、generation scheduling、representation、renderer
- `PreviewReuseRecord.generationID` 为登记字段（只读采集）
- 行为验证：`EMathicaSamplingEngine` **522 tests / 86 suites** 通过（新增 1 项）、`EMathicaRenderingCore` 70/13、`EMathicaSurfaceRenderingBridge` 47/12，无 sampling/artifact/renderer 变化

## 验收指标

- 引擎级结构预期 `reuseRate ≈ 1.0`（同网格同 key）
- 设备级验收：短期 >0.5、理想 >0.8 —— 待真机采集确认
- 若设备值 <0.5：按协议分析 preview/settled coverage 差异、refinement 差异、special block 差异，不修改代码
