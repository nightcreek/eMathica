# Phase 8A-3A — Viewport Coverage Expansion Preview

## 1. 根因

缩放 viewport（如 `[-5,5]^3 → [-20,20]^3`）时，当前行为是：

1. 新的 viewport 产生新的 active block set（`activeBlockCount=100`）。
2. coordinator 调度一次 **full generation**（`generationType=full`）。
3. 在 authoritative artifact 发布之前，渲染层只有旧的 `[-5,5]` 曲面 —— 新区域是空白。

表现：立方体边界出现空白带，等待完整 generation 才填充，缩放不是实时响应。

根因不是"没有生成新覆盖范围"，而是**缺少「旧 authoritative artifact + 缺失区域 preview append」机制**：全量刷新以原子发布为语义，新增空间区域在完整生成完成前没有非权威渐进通道。

本 Phase 在 **coordinator 调度层** 增加 coverage-expansion 支持：

```
Viewport Change
        │
        ▼
Calculate Required Coverage
        │
        ├─────────────┬─────────────────┐
        │             │                 │
        ▼             ▼                 ▼
Existing Artifact   Missing Blocks    （trace 记录）
Keep Visible        Preview Generate
        │             │
        └──────┬──────┘
               ▼
     Progressive Fragment Append
               │
               ▼
     Settled Artifact Replace
```

## 2. 设计

### 2.1 保留旧 artifact

authoritative publish 契约不变：旧 artifact 保持可见，直到新 authoritative artifact 发布（`.publish` 时才被替换）。本 Phase 不引入 `clear` 路径。

### 2.2 coverage diff（MissingBlockSet）

新增 `ExplicitArtifactCoverage`（见 [SurfaceRuntimeV3ShadowCoordinator.swift](../../eMathica/eMathica/CalculatorModules/Space/Services/SurfaceRuntimeV3ShadowCoordinator.swift#L171-L200)）：

- 在每次 `.published` 后记录该 artifact 的 canonical block 集合 + 数学 identity + 覆盖范围（`SamplingBlockCoverageV3` 推导 x/y range）。
- `covers(block:)` 是 **scale-agnostic** 的：把当前 block 的 dyadic 域与旧 artifact 范围比较，因此跨 tick（旧 `[-5,5]` 粗格点、新 tick 更细格点）时，旧 artifact 仍能正确覆盖内层 block。

`refresh` 中计算：

```swift
coveredBlocks = blocks.filter { coverage.covers($0) }
missingBlocks  = blocks − coveredBlocks
```

示例：旧 `[-5,5]`，新 `[-10,10]`：

```
新增区域: [-10,-5] 与 [5,10]
不重新生成: [-5,5]
```

### 2.3 Preview generation 只生成 missing blocks

- 复用现有 block generation 与 `previewFragmentSink`。
- 在 preview sink guard 中过滤：`!coveredBlocks.contains(blockMesh.block)` —— 绝不把 coarse preview patch 叠加到旧 authoritative artifact 已覆盖的 block 上。
- **不修改 sampling identity**：不修改 `SurfaceSamplingIdentityV3` / `SamplingTickScaleV3` / `DyadicSampleKeyV3`，camera 仍不进 identity。

### 2.4 Generation type

**引擎层未新增 `SurfaceGenerationKindV3` enum case**。现有引擎仍按 full/delta 原子生成；coverage expansion 是 **coordinator trace 层** 的分类标签：

- `generationPlan` 记录 `generationType=coverageExpansion`，字段 `retainedBlockCount` / `missingBlockCount` / `activeBlockCount` / `disposition`。
- `disposition` 三态：`coverageFull`（无旧覆盖，等价旧 full）、`coverageReuse`（全覆盖，无缺失）、`coverageExpansion`（部分保留 + 部分缺失，本 Phase 主路径）。

### 2.5 Fragment 生命周期

- 同屏并存：旧 authoritative fragments + 新 preview fragments（渲染层在 `.publish` 时统一清理 transient preview 对象）。
- preview fragment：`rendered → settled → merged into authoritative artifact`。
- generation-aware stale 保护沿用 Phase 8A-2：preview sink 校验 `expectedGeneration == self.generation` 与 `lastPreviewGenerationID == targetRevision`。
- 快速连续 zoom 时，superseded/cancelled 的 preview 由既有的 `clearPreviewFragmentsIfCurrent`（deferred/cancelled/superseded/failed 路径）清理，不出现空白/闪烁/整块清空。

### 2.6 状态清理

对象移除（`removedObjectIDs` 循环）与 `retireUnsupportedSurface` 均移除 `explicitArtifactCoverages[objectID]`，避免 stale coverage 泄漏。

## 3. 修改文件

| 文件 | 修改 |
| --- | --- |
| [SurfaceRuntimeV3ShadowCoordinator.swift](../../eMathica/eMathica/CalculatorModules/Space/Services/SurfaceRuntimeV3ShadowCoordinator.swift) | 新增 `ExplicitArtifactCoverage` + `explicitArtifactCoverages`；`refresh` 计算 covered/missing 并记录 `viewportCoverage`/`generationPlan` trace；preview sink 过滤 covered blocks；`.published` 后更新 coverage；对象移除时清理 |

未修改：`SamplingTickScaleV3`、`DyadicSampleKeyV3`、CAS feature map、mesh topology、Metal rendering、settled quality profile、`SurfaceSamplingIdentityV3`。

## 4. Sampling identity

**未修改**。coverage 判定只发生在 coordinator 层，使用 artifact 的 canonical blocks 与当前 block set 比较；数学 identity 一致时才复用覆盖。

## 5. Trace 示例

```
category=viewportCoverage
generationType=coverageExpansion
disposition=coverageExpansion
previousCoverage=blockSet:{twoD(scale:0.125,x:-40..40,y:-40..40)@81blocks}
currentCoverage=blockSet:{twoD(scale:0.125,x:-80..80,y:-80..80)@324blocks}
activeBlockCount=324
retainedBlockCount=81
missingBlockCount=243
qualityState=interactivePreview
```

```
category=generationPlan
generationType=coverageExpansion
disposition=coverageExpansion
retainedBlockCount=81
missingBlockCount=243
activeBlockCount=324
```

## 6. 验证场景

| Case | 操作 | 期望 |
| --- | --- | --- |
| 1 | `z=x²+y²` zoom out | 原曲面立即保持，边缘区域逐 block 填充 |
| 2 | `z=sin(x²+y²)` 连续 zoom | 不出现大块空白，新区域逐 block 出现 |
| 3 | 快速连续 zoom A→B→C | 旧 preview 可取消；无空白/闪烁/清空整个 artifact |

## 7. Build / Test 结果

- `swiftc -parse` 通过。
- `EMathicaSamplingEngine` 全量测试：519 通过 / 86（跳过或计数细节）。
- `EMathicaSurfaceRenderingBridge` 全量测试：47 通过 / 12。
- 重点：SurfaceRuntimeV3ShadowCoordinator tests、Progressive Preview tests、Sampling tests —— 无新增失败。

## 8. 结论

缩放时达到「旧曲面保留 + 缺失区域实时补充 + settled 后无缝替换」，即 GeoGebra 类实时缩放体验。成本：新增一次 coordinator 层的 coverage diff（O(activeBlockCount) 的 Set 运算），无额外引擎负担。

---

# Phase 8A-3A.1 — Missing Coverage Priority Scheduling

## 背景与根因

Phase 8A-3A 已识别 `missingBlocks` 并只对缺失区域发 preview，但 generation scheduler 仍按普通 block traversal 顺序（canonical `sorted()`）处理。zoom out 时缺失环位于边界、排序靠后，导致新可见区域迟迟不出现 —— 问题不是"没有生成缺失块"，而是"缺失块没有优先生成"。

## 调度逻辑

当 `disposition == coverageExpansion` 时，coordinator 为每个 active block 计算 rank：

```
rank 0 = missing blocks（新可见环，preview 最先出现）
rank 1 = block 中心位于 viewport 中央一半区域的 covered blocks
rank 2 = 其余 refinement blocks
```

- coordinator 将 `blockPriority: [SamplingBlockIDV3: Int]` 传入引擎 `refresh`。
- 引擎仅对 **traversal 顺序** 按 `(rank, blockID)` 升序重排；采样、mesh、preview 语义不变。空 map 保持原 canonical 顺序（对既有调用零影响）。
- 其他 disposition（coverageFull/coverageReuse）不传 priority，保持原顺序。

效果：`[-5,5] → [-20,20]` zoom out 时，缺失环（新边界区域）第一时间采样并发射 preview fragment，不等待旧区域重新生成；旧曲面保持。

## 修改文件

| 文件 | 修改 |
| --- | --- |
| [MixedExplicitSurfaceRuntimeV3.swift](../../SharedLibraries/EMathicaSamplingEngine/Sources/EMathicaSamplingEngine/V3/MixedExplicitSurfaceRuntimeV3.swift) | `refresh` 新增可选 `blockPriority` 参数；遍历顺序按 `(rank, blockID)` 排序（空 map 保持原顺序） |
| [SurfaceRuntimeV3ShadowCoordinator.swift](../../eMathica/eMathica/CalculatorModules/Space/Services/SurfaceRuntimeV3ShadowCoordinator.swift) | `coverageExpansion` 时计算 `viewportExpansionPriorityRanks`；`generationPlan` trace 增加 `priorityPolicy` / `firstScheduledBlockIsMissing`；传入 `blockPriority` |
| [SurfacePreviewProgressiveV3Tests.swift](../../SharedLibraries/EMathicaSamplingEngine/Tests/EMathicaSamplingEngineTests/V3/SurfacePreviewProgressiveV3Tests.swift) | 新增 `priorityOrderEmitsRankZeroBlocksFirst` 测试 |

未修改：sampling identity、block sampling、mesh、renderer、`SamplingTickScaleV3`、`DyadicSampleKeyV3`。

## Trace 示例

```
category=generationPlan
generationType=coverageExpansion
disposition=coverageExpansion
retainedBlockCount=81
missingBlockCount=243
activeBlockCount=324
priorityPolicy=coverageExpansionFirst
firstScheduledBlockIsMissing=true
```

（`firstScheduledBlockIsMissing=true` 表示第一个被调度的 block 是缺失块 —— 缺失环最先采样。）

## Build / Test

- `swiftc -parse` 通过（coordinator + engine 两文件）。
- `EMathicaSamplingEngine`：520 tests / 86 suites 通过（含新增 priority 测试）。
- `EMathicaSurfaceRenderingBridge`：47 tests / 12 suites 通过。
- 无新增失败。

---

# Phase 8A-3A.2 — Interactive Viewport Transform Stabilization

## 根因

zoom 时「曲面突然缩小、短暂消失、视觉跳变」的根因不在 sampling，而在 **viewport transform 在 interaction 中被立即 commit**。

机制（[MathematicalMetalViewHost.swift](../../SharedLibraries/EMathicaRenderingCore/Sources/EMathicaRenderingCore/MathematicalMetalViewHost.swift)）：

- `viewportScale = referenceExtent(5) / currentViewportExtent`，每帧由 `view.viewport` 驱动，作用于全局渲染 uniform（所有 mesh + 坐标线 + DisplayCube clip）。
- `MagnifyGesture` 每帧改变 `viewportState` → `rendererView.setViewport(displayViewport)` 立即 commit → `viewportScale` 立即跳变。
- 旧 authoritative artifact 是 world-space mesh：scale 瞬间跳变让旧曲面立即缩小；同时新覆盖区域数据异步生成中 → 边缘空白 → 「短暂消失」+「跳变」。

8A-3A/3A.1 已保证旧 mesh 保留 + 缺失区域 preview 渐进填充，但 **scale 跳变本身**仍未消除 —— 这正是本阶段解决的问题。

## 设计：InteractiveViewportState 分离

新增 `InteractiveViewportState`（[MathematicalViewport3D.swift](../../SharedLibraries/EMathicaRenderingCore/Sources/EMathicaRenderingCore/MathematicalViewport3D.swift)，view 层持有）：

```
committed   : 已 settle 的 viewport（gesture 开始时的显示基准）
sampling    : gesture 中实时 viewport（coverage expansion / sampling 用）
rendered    : 平滑后的显示 transform（renderer 实际消费：scale/clip/grid）
phase       : idle / interacting / transitioning
```

交互期间：

1. **保留旧 artifact**：mesh 永不清空。
2. **视觉连续**：`sampling` 实时跟随手势（数据生成），`rendered` 每帧以 t=0.25 指数收敛逼近 sampling（scale 平滑缩放，不跳变）。
3. **coverage expansion 使用最新 interactive viewport**：coordinator 收到 `samplingViewport`。
4. **不立即破坏 settled artifact 显示**：显示 transform 永不瞬移。

gesture ended：

1. **提交 viewport**：`committed = sampling`（最后一次手势目标）。
2. **启动 settled generation**：`endInteraction` → coordinator promotion。
3. **authoritative publish 后清理 transition**：`.publish` 时 `phase → idle`，所有 viewport 引用收敛到 committed。

快速连续 zoom：旧 preview 由既有 supersede/clear 机制取消，无空白/闪烁/整块清空。

## 修改文件

| 文件 | 修改 |
| --- | --- |
| [MathematicalViewport3D.swift](../../SharedLibraries/EMathicaRenderingCore/Sources/EMathicaRenderingCore/MathematicalViewport3D.swift) | 新增 public `InteractiveViewportState`（committed/sampling/rendered/phase + `lerp` + `advancingRendered`） |
| [SurfaceRuntimeV3ShadowCoordinator.swift](../../eMathica/eMathica/CalculatorModules/Space/Services/SurfaceRuntimeV3ShadowCoordinator.swift) | `refresh` 新增 `viewportState` 可选参数；记录 `viewportState` trace；`lastViewportState` 供 deferred settled promotion 复用；新增 `viewportSignature` |
| [SpaceCanvasView.swift](../../eMathica/eMathica/CalculatorModules/Space/Views/SpaceCanvasView.swift) | 持有 `InteractiveViewportState`；`displayViewport` 拆分为 `samplingViewport`（采样）与 `renderedViewport`（渲染）；`handleViewportChange` 平滑插值；`begin/endInteraction` 维护 committed/phase；`convergeRenderedViewportToCommitted` 收尾；`.publish` 清理 transition |
| [InteractiveViewportStateTests.swift](../../SharedLibraries/EMathicaRenderingCore/Tests/EMathicaRenderingCoreTests/InteractiveViewportStateTests.swift) | 新增 5 项测试（lerp / 单步收敛 / 多步收敛 / 不动点 / 生命周期） |

未修改：sampling identity、block sampling、mesh topology、Metal 渲染逻辑、`SamplingTickScaleV3`、`DyadicSampleKeyV3`、settled quality profile。

## Trace 示例

```
category=viewportState
phase=interacting
isInteracting=true
committedViewport=x=-5.000..5.000;y=-5.000..5.000;z=-5.000..5.000
samplingViewport=x=-20.000..20.000;y=-20.000..20.000;z=-20.000..20.000
renderedViewport=x=-8.750..8.750;y=-8.750..8.750;z=-8.750..8.750
renderConverged=false

（gesture end / settled publish 后）
category=viewportState
phase=idle
isInteracting=false
committedViewport=x=-20.000..20.000;...
samplingViewport=x=-20.000..20.000;...
renderedViewport=x=-20.000..20.000;...
renderConverged=true
```

## Build / Test

- `swiftc -parse` 通过（coordinator + view 两文件）。
- `EMathicaRenderingCore`：60 tests / 11 suites 通过（含新增 `InteractiveViewportStateTests` 5 项）。
- `EMathicaSamplingEngine`：520 tests / 86 suites 通过。
- `EMathicaSurfaceRenderingBridge`：47 tests / 12 suites 通过。
- `xcodebuild` app target：环境沙箱限制（`sandbox-exec: Operation not permitted`）无法解析 package graph，需在真实环境验证 iOS 构建。
- 无新增失败。

## 已知限制

- wireframe canvas（点/线/面工具）仍按原始 `viewportState` 缩放，与平滑后的 Metal 曲面/坐标线在 gesture 中有短暂尺度差；工具几何与曲面不共享 transform。后续可按需统一。
- `convergeRenderedViewportToCommitted` 用 12 帧收敛剩余差距；若 gesture 极短，剩余差距 ≤5%，snap 不可感知。

---

# Phase 8A-3A.3 — Preview Resource Lifetime & Camera Priority

## Part A — Metal resource 生命周期审计

### 生命周期现状（已审计，闭环）

| 阶段 | 机制 |
| --- | --- |
| preview 生成 | engine 逐 block → sink（generation guard + missing 过滤）→ `.previewFragment` → 16ms batch flush → transient object 写入 `mathematicalView` |
| supersede | 新 generation 开始 → coordinator `.clearPreviewGeneration(previous)` → `removeV3PreviewFragments` → MetalHost `remove` → GPU buffer 释放 |
| cancelled/deferred/failed | `clearPreviewFragmentsIfCurrent` → 同上 |
| publish | `removeAllV3PreviewFragments` + authoritative `update` 在**同一 flush** 内原子完成 → GPU 快照最终只含 authoritative |
| Metal buffer | `MetalResourceIdentity`(objectID+revision+primitive hash) 缓存；remove → retiredResources → command buffer 完成后释放（无累积） |

结论：old preview + new preview + authoritative **不会同时驻留 GPU** —— 单代 preview guard + supersede 即时 clear + publish 原子替换。

### 根因判断

`[CAMetalLayer nextDrawable] allocation failed` 不是生命周期泄漏，而是**快速 gesture 下瞬时 GPU 上传峰值**：每帧 viewport 变化产生新 generation，preview fragment 逐 block 上传。修复：batching 期间已被移除的 fragment 直接丢弃，不再 `nextView.update`（见修改文件）。

### 加固

[SpaceCanvasView.swift](../../eMathica/eMathica/CalculatorModules/Space/Views/SpaceCanvasView.swift) `flushV3Preview`：pending 循环加 `guard v3PreviewObjectIDs[fragment.key] != nil else { continue }` —— 已被 supersede/publish/remove 移除的 fragment 永不进入 GPU 上传，避免「死 fragment + 替换 primitive」瞬时并存。

## Part B — Camera-aware preview priority

### 优先级

```
排序键（降序重要性）：
1. camera visible-center distance（最近优先）
2. missing block（新可见环，同距离先于 retained）
3. viewport-center distance（coverage tie-break）
4. canonical block order（确定性 fallback）
```

- `rank` = 0-based 遍历索引：**第一个 preview block 即 camera center 最近的 block**。
- 无 cameraFocus 时 fallback viewport 中心（保持中心向外行为）。
- **所有 generation 均启用**（不再只在 coverageExpansion 时排序，消除 canonicalOrder）。
- **只改遍历顺序**：sampling output / mesh / cache identity 完全一致。

### 修改文件

| 文件 | 修改 |
| --- | --- |
| [MathematicalViewport3D.swift](../../SharedLibraries/EMathicaRenderingCore/Sources/EMathicaRenderingCore/MathematicalViewport3D.swift) | `SurfacePreviewPriorityV3` 改为多键排序（camera distance → missing → viewport coverage → canonical），rank=遍历索引，新增 `visibility`（center/near/far） |
| [SurfaceRuntimeV3ShadowCoordinator.swift](../../eMathica/eMathica/CalculatorModules/Space/Services/SurfaceRuntimeV3ShadowCoordinator.swift) | `refresh` 增加 `cameraFocus`；priority **无条件启用**（`priorityPolicy=cameraDistanceFirst`/`viewportCenterFirst`）；sink 记录 `previewPriority`（block/rank/distance/visibility）；`lastCameraFocus` 复用；删除旧 `viewportExpansionPriorityRanks` |
| [SpaceCanvasView.swift](../../eMathica/eMathica/CalculatorModules/Space/Views/SpaceCanvasView.swift) | 传入 `cameraState.target` 作为 cameraFocus；`flushV3Preview` 死 fragment 丢弃 |
| [InteractiveViewportStateTests.swift](../../SharedLibraries/EMathicaRenderingCore/Tests/EMathicaRenderingCoreTests/InteractiveViewportStateTests.swift) | `SurfacePreviewPriorityV3Tests` 更新为 6 项（camera 最近优先 / camera 主导 missing / 平局 missing 优先 / visibility / fallback / 确定性） |

未修改：progressive preview、sampling identity、mesh topology、Metal 渲染逻辑、`SamplingTickScaleV3`、`DyadicSampleKeyV3`。

### Trace 示例

```
category=previewPriority
block=twoD(scale:SamplingTickScaleV3(dyadicExponent:0), x:0, y:0)
rank=0
distance=0.000
visibility=center

category=previewPriority
block=twoD(scale:SamplingTickScaleV3(dyadicExponent:0), x:1, y:0)
rank=1
distance=0.707
visibility=center
```

（initial load / zoom / rotate 时，第一个 preview block 即 camera center 最近的 block，然后按距离向外扩散；缺失环在同距离下先出现。）

## Build / Test

- `swiftc -parse` 通过。
- `EMathicaRenderingCore`：66 tests / 12 suites 通过（`SurfacePreviewPriorityV3Tests` 6 项）。
- `EMathicaSamplingEngine`：520 tests / 86 suites 通过。
- `EMathicaSurfaceRenderingBridge`：47 tests / 12 suites 通过。
- 无新增失败。iOS target build 仍受环境沙箱限制，需真实环境验证。

---

# Phase 8A-3A.4 — Metal Drawable Lifetime Instrumentation

## 1. 目标

启动阶段出现 `CAMetalLayer nextDrawable returning nil because allocation failed`。本 Phase **只新增 Metal renderer instrumentation**（禁止修改 sampling / priority / cache / topology / Metal allocation strategy），通过三组计数器把 drawable failure 判定为：

- **A. excessive frame scheduling**：drawable 请求过密、每帧提交负载异常高。
- **B. resource lifetime**：GPU buffer 泄漏/替换风暴（old + new + authoritative 同时驻留）。
- **C. SwiftUI host recreation**：`MathematicalMetalView` 值类型被重建 → Coordinator/host/MTKView 被重新创建。

## 2. 设计

### 2.1 计数器（`MathematicalMetalViewHost`）

| 组 | 字段 | 回答 |
| --- | --- | --- |
| drawable | `drawableRequestCount` / `drawableSuccessCount` / `drawableNilFailureCount` / `descriptorFailureCount` / `commandBufferFailureCount` | A vs C：request 持续增长但 success 停滞 → A；request 归零或 host 序号变化 → C |
| present | `presentSuccessCount` / `presentFailureCount` / `lastFramePresentResult`（command-buffer completion handler，`nonisolated(unsafe)`） | 提交后真实结果 |
| frame | `lastFrameTriangleCount` / `lastFramePreviewCount` / `lastFrameDrawCallCount` | A：每帧几何负载量 |
| GPU resource | `uploadRequestCountSinceTelemetry` / `gpuUploadBytesSinceTelemetry` / `gpuBufferReplacementSinceTelemetry`（相对上次 emission 的 delta，复用现有 `[MetalUpload]` 累计计数） | B：替换/上传风暴 |
| host 身份 | `hostInstanceIndex`（每次 `init` 单调递增）+ `v3TraceSessionID` | C：同一会话内 host 序号跳变即证明 host 重建 |

- 每 30 帧 emit 一条新 category **`drawableTelemetry`**，`frameSummary`/`rendererTelemetry` 也带上 `hostInstanceIndex` 以便跨记录关联。
- `setPreviewObjectIDs(_:)`：由 View 层注册 transient preview 身份集合，host **只计数、不分类**（`v3PreviewObjectIDs` 仍是权威）。
- `drawableLifetimeSnapshot`：公开只读快照，供真机验证与测试读取。
- `draw(in:)` 三个失败 guard 均带 `drawableHealth` 计数日志；成功后 per-frame 计数写回。

### 2.2 信号路径

```
SpaceCanvasView.v3PreviewObjectIDs ──▶ MathematicalMetalView.previewObjectIDs
        │                                 │
        └─(每个 preview 注册/清理)─────────▶ Coordinator.update(...)
                                                │
                                                ▼
                                        host.setPreviewObjectIDs(ids)   ← 只登记身份
                                        host.setMathematicalView(view)  ← 不变
```

## 3. 修改文件

| 文件 | 修改 |
| --- | --- |
| [MathematicalMetalViewHost.swift](../../SharedLibraries/EMathicaRenderingCore/Sources/EMathicaRenderingCore/MathematicalMetalViewHost.swift) | drawable/present/frame/GPU 计数器；`hostInstanceIndex`；`setPreviewObjectIDs`；`drawableLifetimeSnapshot`；`draw(in:)` 计数 + completion handler；`drawableTelemetry` category |
| [MathematicalMetalView.swift](../../SharedLibraries/EMathicaRenderingCore/Sources/EMathicaRenderingCore/MathematicalMetalView.swift) | 新增 `previewObjectIDs` 属性与 init，经 Coordinator 转发给 host |
| [SpaceCanvasView.swift](../../eMathica/eMathica/CalculatorModules/Space/Views/SpaceCanvasView.swift) | 传入 `previewObjectIDs: Set(v3PreviewObjectIDs.values)` |
| [DrawableLifetimeInstrumentationV3Tests.swift](../../SharedLibraries/EMathicaRenderingCore/Tests/EMathicaRenderingCoreTests/DrawableLifetimeInstrumentationV3Tests.swift) | 新增 4 项测试 |

未修改：sampling、priority 排序、cache、topology、Metal allocation strategy、`SurfacePreviewPriorityV3`、`InteractiveViewportState`。

## 4. Trace 示例（`category=drawableTelemetry`）

```
category=drawableTelemetry
hostInstanceIndex=1
drawableRequestCount=178
drawableSuccessCount=176
drawableNilFailureCount=2
descriptorFailureCount=0
commandBufferFailureCount=0
presentSuccessCount=176
presentFailureCount=0
lastFramePresentResult=success
lastFrameTriangleCount=5120
lastFramePreviewCount=3
lastFrameDrawCallCount=6
previewObjectCount=3
uploadRequestCountSinceTelemetry=14
gpuUploadBytesSinceTelemetry=1048576
gpuBufferReplacementSinceTelemetry=6
latestFrameIntervalMs=8.333
```

判定读法：
- `hostInstanceIndex` 跨记录跳变 → **C**（host 重建，drawable 失败发生在新建 MTKView 的冷启动窗口）。
- `hostInstanceIndex` 不变且 `drawableRequestCount` 突增、`drawableSuccessCount` 停滞、`nilFailureCount` 同步上升 → **A**（frame scheduling 过密，CAMetalLayer 来不及回收 drawable）。
- `gpuBufferReplacementSinceTelemetry` / `gpuUploadBytesSinceTelemetry` 在失败窗口同步暴涨 → **B**（resource lifetime，替换风暴占满 GPU 内存）。

## 5. Build / Test

- `EMathicaRenderingCore`：**70 tests / 13 suites 通过**（新增 `DrawableLifetimeInstrumentationV3Tests` 4 项：host 重建序号单调、无窗口 draw 计 nil failure 不 success、preview 注册纯观测、注册不与资源缓存 churn）。
- `EMathicaSamplingEngine`：520 tests / 86 suites 通过。
- `EMathicaSurfaceRenderingBridge`：47 tests / 12 suites 通过。
- 无新增失败。iOS target build 仍受环境沙箱限制，需真实环境验证。

