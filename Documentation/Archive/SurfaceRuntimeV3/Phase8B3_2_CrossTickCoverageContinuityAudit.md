# Phase 8B-3.2 — Cross Tick Coverage Continuity Audit（No Behavior Change）

## 结论摘要

- **tick scale 变化是「完整身份重建」**：`SamplingTickScaleV3` 是 `SurfaceSamplingIdentityV3` 的一部分 → coordinator 为每个新 scale 创建**新 runtime Entry**（新 `SurfaceGenerationCoordinatorV3` → 首个 generation 为 `full`）。
- **旧 artifact 在 renderer 中保留**：`.publish` 是「同 objectID 原子替换」，tick 变化不触发 `.remove` → 旧网格在真实坐标下继续显示。
- **coverage 是 scale-agnostic 且跨 tick 保留**：`ExplicitArtifactCoverage.covers(block:)` 按**真实坐标**比较 → tick 变化后旧 coverage 不清空，内圈新 block 仍被判定为 covered。
- **根因（设备所见空白/停滞）更可能**：
  1. 放大（coarse→fine）：新 target 的 block **全部**被旧 coverage 覆盖 → `missingBlockCount=0` → preview guard（`!coveredBlocks.contains`）**抑制所有 patch** → 整个 viewport 只靠旧粗 mesh 顶着，直到 fine generation 发布（resolution stall）。
  2. 缩小（fine→coarse）：新 block 变大，**部分重叠块**（不全在旧 coverage 内）会以粗 preview patch 覆盖，其中可能覆盖旧细网格区域 → 内部出现退化/空白感。
- **推荐 Phase 8B-3.2A 修改位置**：coordinator explicit 路径的 coverage 判定处（`coveredBlocks` 计算 + preview guard），引入跨 tick continuity 策略（见 §6），而非采样/网格/renderer。

## 1. Tick Change 完整调用链（Phase 1）

```
MagnifyGesture.onChanged
  → dispatch(.setSpaceViewportState)               // zoom 只改 viewport ranges
  → beginRegionSampling(immediatePreview: true)     // isInteracting → interactivePreview
  → surfaceRuntimeV3Shadow.refresh(...)
      → SamplingTickScaleResolverPolicyV1.resolve(ticks:)  // majorTickStep → tick scale
      → SurfaceSamplingIdentityV3(..., samplingTickScale: scale, ...)
      → entries[objectID].identity == identity ?    // ← 发现 scale 改变处
            reuse existing entry
        : create NEW runtime Entry                   // 新 MeshFragmentLRUCache + 新 generation coordinator
      → ActiveBlockSetPlannerV3.plan(bounds, newScale)  // 新 scale 的 target blocks
      → coveredBlocks = blocks.filter(coverage.covers)  // scale-agnostic 真实坐标
      → coverageDisposition (coverageFull / coverageReuse / coverageExpansion)
      → entry.mixed.refresh(demand)                  // 新 runtime 首个 generation == .full
      → .published(artifact) → renderUpdate(.publish) // 原子替换旧 artifact
```

| 问题 | 答案 |
| --- | --- |
| 谁发现 scale 改变？ | `SurfaceRuntimeV3ShadowCoordinator.refresh` L500：`entries[objectID].identity == identity` 全身份比较 |
| 谁决定 full generation？ | 新 runtime Entry 自带的 `SurfaceGenerationCoordinatorV3`，首个请求必为 `full`（无 previous 状态） |
| 谁决定旧 artifact 保留？ | renderer 持有上一 `.publish` 的 primitive，无 tick 变化触发的 `.remove`；coordinator 的 `explicitArtifactCoverages` 也跨 tick 保留 |

## 2. Artifact Lifetime Model（Phase 2）

- `SurfaceRuntimeRepresentationManagerV3` **不存在于当前代码**；等效物是 coordinator 的 `explicitArtifactCoverages`/`implicitArtifactCoverages` + renderer 单 artifact 模型。
- 当前模型是 **「old authoritative + partial new preview patches」**：
  - 旧 authoritative artifact：`.publish` 原子替换（[SpaceCanvasView.applyV3ProductRenderUpdate](eMathica/CalculatorModules/Space/Views/SpaceCanvasView.swift#L524-L549)），新 generation 期间持续显示。
  - Preview patches：瞬态 identity 叠加层，仅在 **missing** block 上发射（guard `!coveredBlocks.contains`）。
- 关键缺口：**没有「保留 coverage + missing block 增量 refinement」的跨 tick 组合语义**；被保留的块不产生任何 preview，旧分辨率顶到发布为止。

## 3. Coverage 判定逻辑（Phase 3）

判定式（explicit 路径 L616-L668）：

```
bounds = viewport.xRange / viewport.yRange
targetBlocks = plan(bounds, newScale)
coveredBlocks = targetBlocks.filter { previousCoverage.covers($0) }   // 真实坐标全包含
missingBlocks = targetBlocks - coveredBlocks
coverageDisposition = coveredBlocks.isEmpty ? coverageFull
                    : missingBlocks.isEmpty ? coverageReuse
                    : coverageExpansion
```

### Coverage Decision Table（engine 级验证，`CrossTickCoverageContinuityAuditV3Tests`）

| 情形 | 旧 coverage | 新 target | retained | missing | ratio |
| --- | --- | --- | --- | --- | --- |
| same tick 缩小 | scale1 [0,2)² | scale1 [0,4)²（16 块） | 4 | 12 | 0.25 |
| cross tick 缩小 | scale1 [0,2)² | scale2 [0,4)²（4 块） | 1 | 3 | 0.25 |
| cross tick 放大 | scale2 [0,4)² | scale1 [0,4)²（16 块） | **16** | **0** | **1.0** |

### retainedBlockCount 为什么可能为 0

代码上 `covers()` 是 scale-agnostic，tick 变化**不会**导致 `retainedBlockCount=0`（`discardReason` 只会是 `tickScaleMismatch` 而 coverage 仍参与判定）。真正的 display 缺口在**相反方向**：
- **放大跨 tick**：`missing=0` → 无 preview → 旧粗 mesh 顶满 viewport（用户所见「不能立即填充新 viewport / 等待新 generation」）。
- **缩小跨 tick**：内圈块 retained 靠旧细 mesh（正常），但**部分重叠的大块**以粗 preview patch 覆盖到旧细网格上方 → 内部视觉退化。

## 4. Cross Tick Block Overlap 可行性（Phase 4）

- block 真实范围 `[x·scale, (x+1)·scale)²` 可直接计算（`SamplingBlockIDV3` 解构），重叠判定/比率是纯数学，无实现障碍。
- 例：旧 `scale1 block(0,0)` [0,1)² 与新 `scale2 block(0,0)` [0,2)² → 面积重叠 **1/4**；新 `block(1,0)` [2,4)² → **0**。
- 因此「旧 coverage → 新 scale retained/missing」已经可用真实坐标映射（即 `covers()`），**不需要新的 block mapping**；缺的是**策略**而不是映射。

## 5. Cross Tick Continuity 可实现性

**可实现，且改动面小。** 需要的是 coordinator 层的**跨 tick continuity 策略**：

1. **放大（coarse→fine，missing=0）**：preview guard 应放宽为「跨 tick 时始终发射 refinement preview」，即使块在旧 coverage 内 —— 旧粗 mesh + 渐进细 patch。
2. **缩小（fine→coarse）**：partial-overlap 块不整块覆盖旧细区域；可先以旧 artifact 为中心保留、仅对完全 missing 的块发 preview。
3. 与 8B-3.1A 的 canonical sample reuse 正交：continuity 只影响 **显示层发布节奏**，不触碰采样/网格/身份。

风险：不得退化为 viewport cache（8B-2 边界）；策略必须仍以数学 block identity 为准。

## 6. 推荐 Phase 8B-3.2A 修改位置

**插入点：`SurfaceRuntimeV3ShadowCoordinator` explicit 路径**

- 位置 1（判定）：L616-L668 的 `coveredBlocks` / `coverageDisposition` 计算处 —— 增加 `samplingTickCompatible=false` 分支的 continuity 决策（镜像 implicit 路径已有的 `useCoveragePreviewProfile` 模式，但保持 explicit 语义）。
- 位置 2（preview guard）：L777-L786 的 `previewFragmentSink` guard —— 跨 tick 时允许对 retained 块发 refinement patch（策略化，非全量）。
- 位置 3（发布）：L855-L879 publish 段 —— 记录「old artifact → new artifact」的 continuity 结果，供 `crossTickCoverageAudit` 收敛验证。

## 交付物

- [SurfaceRuntimeV3ShadowCoordinator.swift](eMathica/CalculatorModules/Space/Services/SurfaceRuntimeV3ShadowCoordinator.swift)：tick 转换分支新增 `category=crossTickCoverageAudit`（8 字段，**不改变任何行为**）。
- [CrossTickCoverageContinuityAuditV3Tests.swift](EMathicaSamplingEngine/Tests/EMathicaSamplingEngineTests/V3/CrossTickCoverageContinuityAuditV3Tests.swift)（新增，5 项全通过）：coverage 判定表 / 重叠可行性 / Scenario A/B/C。
- Regression：`EMathicaSamplingEngine` **548 tests / 90 suites**（543+5）、RenderingCore 70/13、SurfaceRenderingBridge 47/12；app 层 `swiftc -parse` 通过。无 sampling / mesh / renderer / admission 行为变化。

## Trace 示例（Zoom Out 跨 tick）

```
[SurfaceV3Trace] category=crossTickCoverageAudit
oldTickScale=1.0
newTickScale=2.0
oldArtifactID=…-uuid-…
newGenerationID=42
retainedBlockCount=1
missingBlockCount=3
coverageRatio=0.25
discardReason=tickScaleMismatch
```

## 最终形态（目标）

```
现在：
old artifact ──tick change──✗── new artifact（full generation，期间 blank/stall）

未来（8B-3.2A）：
old artifact ──┬── retained coverage（旧 mesh 继续显示）
               └── missing/refinement block generation（渐进 patch）
                            ↓
                       new artifact（原子替换）
```
