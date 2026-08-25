# Phase 8A-2 — Explicit Surface Progressive Preview Prototype

> 日期：2026-08-16
> 范围：仅 `z = f(x, y)` 显式曲面的最小可行 Progressive Preview
> 前置：Phase 8A-1（interaction-driven settled / admission / coalescing 修正）已通过

---

## 1. 目标与结论

目标不是提高最终 mesh 生成速度，而是**在完整 generation 完成前，renderer 已能显示部分完成的 surface**。

结论：已实现一个 **non-authoritative rendering side channel**。单个 Regular block 采样完成后即通过 `previewFragmentSink` 流出，以临时对象身份写入渲染器；authoritative artifact 发布时整体替换并清理所有 preview shell。

引擎级实测（本机，100-block 平面，exponent -3）：

```
firstPreviewFragmentMs = 2.21ms
fullGenerationMs       = 140.98ms   (约 64×)
```

渲染端 batching 额外 ≤ 1 frame（16ms），因此 `timeToFirstPreviewVisible ≈ firstFragmentMs + ≤16ms`，**远小于 full generation**。

---

## 2. 任务 1 调查结论：最小安全 preview unit

| 检查项 | 结论 | 证据 |
|---|---|---|
| 最早可独立渲染的 block fragment | `MixedExplicitSurfaceRuntimeV3.refresh` 的 block 循环内，`regularSampler.sample(block:)` 返回 `.regular` 后，`sampled.mesh` 即可独立渲染 | `MixedExplicitSurfaceRuntimeV3.swift` block 循环 |
| fragment 数据 | `vertices: [SurfaceSample]`（含 position）、`triangles: [[Int]]`、`block: SamplingBlockIDV3`；normals 由 `MetalRenderBackend.upload` 按 position+indices 计算 | `CanonicalMeshAssemblyV3.swift`；`MetalRenderBackend.swift:95` |
| 是否依赖 global topology assemble | **否**。三角形使用局部索引；跨 block 共享边顶点 position 相同，逐 block 渲染几何一致。transition fan 只影响相邻不等密度 block，而产品路径为固定 exponent（无自适应），`sample.mesh` 即该 block 的最终几何 | `RegularAdaptiveMeshAssemblerV3.swift:23-43`；product fixed-exponent init |

结论：**单 block 局部 mesh 是安全的最小 preview unit**，无需等全局 assemble。

---

## 3. 实现架构

```
MixedExplicitSurfaceRuntimeV3.refresh(demand, cancellationToken:, previewFragmentSink:)
        │  （每次 Regular block 采样完成后回调，默认 nil）
        ▼
SurfacePreviewBlockMeshV3 { block, vertices, triangles }   （非权威，不进 generation/active/cache/topology）
        │
        ▼
SurfaceRuntimeV3ShadowCoordinator（@MainActor）
  - sink 守卫：expectedGeneration == generation 且
               lastPreviewGenerationID[objectID] == ticket.targetRevision（拒绝 stale/cancelled/superseded）
  - 生命周期：acquire 时 clear 上一 generation；publish/fail/cancel/stale 时清理跟踪
        │
        ▼
SurfaceV3ProductRenderUpdate
  .previewFragment(surfaceObjectID, generationID, block, mesh)
  .clearPreviewGeneration(surfaceObjectID, generationID)
  .publish(SurfaceRenderArtifactV3)          （既有）
  .remove(GeometryObjectID)                  （既有）
        │
        ▼
SurfaceRenderArtifactRenderingBridgeV3.preparePreviewFragment(...)   → 临时身份 primitive
        │
        ▼
SpaceCanvasView.applyV3ProductRenderUpdate
  - 每 fragment 入队 pending（每 ~16ms flush 一次，纯 renderer consumption batching）
  - 临时对象身份 namespace：(surface, generation, block) → GeometryObjectID
  - publish：清空该 surface 全部 preview 后写 authoritative
  - clear/remove：按 generation / surface 清理
        │
        ▼
Mathematical3DView / MathematicalMetalViewHost
```

### 关键设计点

1. **非权威 side channel**：`previewFragmentSink` 是 `refresh` 的可选参数（默认 nil）。不进入 `SurfaceSamplingIdentityV3`、不写入 `activeArtifact`、不触碰 sample cache、不注册 topology。Sink 只读 `sampled.mesh`。
2. **临时身份命名空间**：view 用 `(surfaceObjectID, generationID, block)` 生成独立 `GeometryObjectID`，preview 永远不是 surface 的正式 `GeometryObject`。
3. **stale 拒绝**：sink 转发到 MainActor 时双重守卫（coordinator generation + per-surface preview generation），publish/clear 后还会清 `lastPreviewGenerationID`，排队中的旧 fragment 无法复活。
4. **生命周期（对应 Task 4）**：
   - generation 开始：旧 authoritative artifact 不动，不清屏。
   - block 完成：新 fragment 增量覆盖。
   - supersede：新 generation acquire 时 clear 上一 generation 的 transient fragments。
   - publish：view 清空该 surface 全部 preview 后写 authoritative。
   - fail/cancel/stale：`clearPreviewFragmentsIfCurrent` 只清当前 generation（`lastPreviewGenerationID` 匹配才动），旧 authoritative 保留。
5. **节流（Task 5）**：fragment 在 view 入队，约 1 frame 合并一次 flush；`publish/clear/remove` 立即 flush。不引入 generation 延迟，不恢复 Phase 8A-1 已删除的 coalescing sleep。
6. **避免闪烁**：overlay 语义——旧 authoritative artifact 保持，新 fragment 叠加其上，新 authoritative 发布时一次性替换。没有「先删旧图再重新长出」的路径。
7. **只支持 Explicit**：implicit runtime（`refreshImplicit`/`ImplicitSurfaceRuntimeV3`）未改动。

---

## 4. Trace（复用 `[SurfaceV3Trace]`，category `previewFragment`）

| 事件 | disposition | 关键字段 |
|---|---|---|
| generation requested | —（既有 `generationScheduling`） | qualityState / outcome |
| first fragment emitted | `firstEmitted` | `workStartToFirstFragmentMs`、`inputToFirstPreviewFragmentMs` |
| superseded / cancelled / deferred / failed | `cleared` | `reason`、`fragmentCount`、`previewLifetimeMs` |
| authoritative publish | `publishedCleanup` | `fragmentCount`、`previewLifetimeMs` |
| fragment rendered | —（view 日志 `[SurfaceV3PreviewWriter] disposition=rendered`） | surface/generation/block/vertices/triangles |

---

## 5. 修改文件

| 文件 | 修改 |
|---|---|
| `SharedLibraries/EMathicaSamplingEngine/.../V3/CanonicalMeshAssemblyV3.swift` | 新增 `SurfacePreviewBlockMeshV3`（block + vertices + triangles，非权威） |
| `SharedLibraries/EMathicaSamplingEngine/.../V3/MixedExplicitSurfaceRuntimeV3.swift` | `refresh` 增加 `previewFragmentSink` 参数；Regular block 采样完成后回调 |
| `SharedLibraries/EMathicaSurfaceRenderingBridge/.../SurfaceRenderArtifactRenderingBridgeV3.swift` | 新增 `preparePreviewFragment(previewObjectID:generationRevision:mesh:)` |
| `eMathica/.../Space/Services/SurfaceRuntimeV3ShadowCoordinator.swift` | `SurfaceV3ProductRenderUpdate` 增 `previewFragment`/`clearPreviewGeneration`；sink 构建与 stale 守卫；preview 生命周期状态与清理；`previewFragment` trace |
| `eMathica/.../Space/Views/SpaceCanvasView.swift` | transient preview 对象管理 + 16ms flush batching；publish/clear/remove 处理 |
| `EMathicaSamplingEngine/Tests/.../SurfacePreviewProgressiveV3Tests.swift` | 新增 5 个测试 |
| `EMathicaSurfaceRenderingBridge/Tests/.../SurfaceRenderArtifactRenderingBridgeV3Tests.swift` | 新增 2 个测试 |

---

## 6. 测试

- EMathicaSamplingEngine 全量：**519 tests / 86 suites，0 失败**（新增 5）。
- EMathicaSurfaceRenderingBridge 全量：**47 tests / 12 suites，0 失败**（新增 2）。
- 产品文件 `swiftc -parse` 通过；产品 target 需 iOS 26.5（本机未安装），同既有审计记录。

新增测试覆盖：
1. sink 每个 Regular block 恰好一个 fragment，局部拓扑有效，权威 artifact 与无 sink 运行一致（不改变 authoritative state）。
2. 取消 generation 只流出有界前缀 fragment（不残留）。
3. 开始前已取消的 generation 流出 0 个 fragment。
4. deferred generation 保留 previous authoritative artifact。
5. `firstPreviewFragmentMs << fullGenerationMs` 测量。
6. bridge：preview fragment → 临时身份 primitive，不影响 surface 对象；非有限坐标被拒绝。

---

## 7. 已知边界（不阻塞本阶段）

- Special block（tan 等）在 v1 不参与 preview，authoritative publish 时出现。
- view 的 batching 为 16ms 固定窗口（未用 CADisplayLink），`publish/clear/remove` 立即 flush。
- 产品层 lifecycle（supersede 清理、publish 清理）为代码路径，需真实设备会话验证（无 iOS 平台本机不可编译运行）。
