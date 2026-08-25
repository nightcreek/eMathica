# Phase 8B-3.2A — Cross Tick Coverage Continuity Implementation

## 结论摘要

- 新增 **Cross Tick Coverage Continuity Policy**（纯判定，只改变「哪些 block 可以发射 preview patch」）。
- **coarse→fine**：retained block 现在允许渐进 refinement preview，消除 resolution stall。
- **fine→coarse**：covered（旧 fine）block 永不发布 coarse patch，preview 只给 genuinelyMissing 外圈。
- 采样、网格、拓扑、身份、renderer authoritative publish 契约**全部未动**。

## 1. Continuity Classification 设计

新增 [CrossTickCoverageContinuityV3.swift](EMathicaSamplingEngine/Sources/EMathicaSamplingEngine/V3/CrossTickCoverageContinuityV3.swift)（共享库，`ReuseFirstPreviewAdmissionPolicyV1` 同层先例，便于引擎级测试）：

| 分类 | 条件 | preview 资格 | 语义 |
| --- | --- | --- | --- |
| `retainedCompatible` | covered + same tick | 否 | 维持现有逻辑（missing-only） |
| `retainedNeedsRefinement` | covered + coarse→fine | **是** | 旧粗 mesh 作 fallback，同时渐进细 patch |
| `retainedHigherQuality` | covered + fine→coarse | 否 | 旧 fine mesh 保留，粗 patch 不覆盖它 |
| `genuinelyMissing` | 未 covered | 是 | 继续生成 preview patch |

方向判定：`oldTickScale.value > newTickScale.value` → coarseToFine（zoom in）；`<` → fineToCoarse（zoom out）；`==` → sameTick；无旧 artifact → initial。`continuityPolicy` 字符串：`missingOnly` / `progressiveRefinement` / `coveragePreservation`。

## 2/3. coarse→fine 与 fine→coarse 修改

全部在 [SurfaceRuntimeV3ShadowCoordinator.swift](eMathica/CalculatorModules/Space/Services/SurfaceRuntimeV3ShadowCoordinator.swift)（explicit 路径，3 处）：

1. **决策点**（`coveredBlocks` 计算后）：`CrossTickCoverageContinuityPolicyV3.classify(targetBlocks:oldTickScale:newTickScale:isSpatiallyCovered:)`，spatial 判定继续使用 `coverage.covers(block:)`（**未改**，真实坐标设计正确；未创建任何 block mapping）。
2. **preview sink guard**：`!coveredBlocks.contains(block)` → `continuityDecision.isPreviewEligible(block)`。
3. **trace**：`crossTickCoverageAudit` 移至此决策点发射（tick 变化时），报告分类计数。

效果：
- **coarse→fine**：旧粗 authoritative 保留在 renderer（未删）；新 fine generation 每个 block 采样完成后立即发射 patch，渐进覆盖 → 不再「长时间停留在旧粗分辨率后突然整体刷新」。
- **fine→coarse**：旧 fine authoritative 保留；粗 generation 只对 genuinelyMissing 外圈发 patch → 旧 fine 区域不被粗 patch 覆盖 → 无视觉退化。

## 4. Preview Eligibility 规则

| 情形 | eligible |
| --- | --- |
| same tick：covered | 否（不变） |
| same tick：missing | 是（不变） |
| coarse→fine：covered（retainedNeedsRefinement） | **是**（新增） |
| coarse→fine：missing | 是 |
| fine→coarse：covered（retainedHigherQuality） | 否（不变，但语义强化：保护旧 fine） |
| fine→coarse：missing（genuinelyMissing） | 是 |
| initial（无旧 artifact） | 全部是（= 现状） |

## 5. Authoritative Publish 契约（Phase 5）

未修改 renderer 的 `.publish` / `.remove` 语义；preview 仍是瞬态 overlay。最终仍为 `old authoritative → new validated → atomic replace`（[SpaceCanvasView.applyV3ProductRenderUpdate](eMathica/CalculatorModules/Space/Views/SpaceCanvasView.swift#L524-L549) 未动）。

## 6. Trace 示例

```
[SurfaceV3Trace] category=crossTickCoverageAudit
oldTickScale=2.0
newTickScale=1.0
direction=coarseToFine
oldArtifactID=…-uuid-…
newGenerationID=42
targetBlockCount=16
retainedCompatibleCount=0
retainedNeedsRefinementCount=16
retainedHigherQualityCount=0
genuinelyMissingCount=0
previewEligibleBlockCount=16
previewSuppressedBlockCount=0
continuityPolicy=progressiveRefinement
```

## 7. Tests

新增 [CrossTickCoverageContinuityV3Tests.swift](EMathicaSamplingEngine/Tests/EMathicaSamplingEngineTests/V3/CrossTickCoverageContinuityV3Tests.swift)（7 项全通过）：

| Case | 场景 | 断言 |
| --- | --- | --- |
| A | same tick [0,2)²→[0,4)² | retainedCompatible=4 / missing=12 / eligible=12（行为不变） |
| B | coarse→fine scale2→scale1 [0,4)² | retainedNeedsRefinement=16 / eligible=16（**missing=0 不再导致 eligible=0**） |
| C | fine→coarse scale1→scale2 | retainedHigherQuality=4 / eligible=0（不覆盖旧 fine） |
| C2 | fine→coarse 扩展 viewport | 内块 retainedHigherQuality=1 / 外圈 genuinelyMissing=3 / eligible=3 |
| D | 1→2→4→2→1 振荡 | 每步方向/分类/eligible 正确且确定性 |
| trace | 字段形状 | 13 字段全部验证 |
| initial | 无旧 artifact | 全部 genuinelyMissing / eligible（= 现状） |

## 8. 是否修改 sampling / mesh / renderer

**否。** 本阶段只改变「跨 tick generation 期间 preview patch 的发布资格」：

- 未修改 `SurfaceSamplingIdentityV3` / `MathematicalEvaluationIdentityV3` / `DyadicSampleKeyV3` / `DyadicSampleStoreV3` / `MeshFragmentCacheKeyV3` / `MeshFragmentLRUCacheV3` / topology / triangle 生成。
- `coverage.covers(block:)` 未改；未创建 block mapping；未实现 viewport cache / cross tick mesh canonical reuse。
- renderer `.publish` / `.remove` / preview 瞬态语义未动。

## Regression

- `EMathicaSamplingEngine`：**555 tests / 91 suites** 通过（548 + 7 新增）
- `EMathicaRenderingCore`：70 tests / 13 suites 通过
- `EMathicaSurfaceRenderingBridge`：47 tests / 12 suites 通过
- app 层 coordinator `swiftc -parse` 通过（沙箱环境无法 xcodebuild）

sampling value / sample identity / mesh topology / triangle generation / authoritative artifact 无变化。

## 实机验收指引

- 连续 zoom 穿越多个 majorTick scale，z=x²+y²：
  - **coarse→fine**：旧粗曲面立即存在，随后 fine patch 渐进覆盖，无「突然整体刷新」。
  - **fine→coarse**：旧细曲面继续显示，新增外围区域逐渐长出，粗 preview 不覆盖已有 fine 区域。
- z=sin(x²+y²)：只验收跨 tick coverage continuity；高频采样质量留给 8B-4。
- 采集 `crossTickCoverageAudit`（direction / classification 计数 / continuityPolicy）确认分类与预期一致。
