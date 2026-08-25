# Phase 8A-2.5A — V1/V2 Legacy Cleanup

> 日期：2026-08-16
> 范围：eMathica Space 模块的 app 层 V1/V2 产品运行时清理（V3-only 收尾）
> 约束遵守：未修改 SurfaceSampling V3 / Progressive Preview / SurfaceRuntimeV3ShadowCoordinator / V3 rendering lifecycle；未新增任何 V2 compatibility type。

---

## 1. Legacy Audit Summary（Phase 1）

### 依赖图（删除前）

```
SpaceCanvasView（生产）
 └─ SurfaceRuntimeFacadeV2（mode 选择边界）
     ├─ SurfaceRuntimeControllerV2  ← 引用已删除的 SurfacePatchLifecycleEventV2（构建错误源头）
     │     ├─ SurfaceSamplingSessionV2 / V2MeshAssembler / SurfacePatchStreamingV2（引擎共享库）
     │     ├─ SurfaceRuntimeBoundedEvaluatorV2 / SurfaceRuntimeDiagnosticsV2 / SurfaceRuntimeExpressionSourceV2
     │     └─ makeLifecycleEvents(from: SurfaceRenderSnapshotV2, delta: SurfaceRenderDeltaV2) → [SurfacePatchLifecycleEventV2]
     ├─ SurfaceRuntimeDispatcherV2 → SurfaceRuntimeRendererConsumer / SurfaceRuntimeRendererConsumerV2
     ├─ SurfaceRuntimeUnifiedMeshConsumerV2
     └─ SurfaceRuntimeRepresentationConsumerV2 → SurfaceRuntimeRepresentationViewportClipperV2

SpaceCanvasView（生产，legacy surface 采样路径）
 ├─ beginLegacyRegionSampling / sampleMissingRegions / upgradeVisiblePatches / renderVisiblePatches / updateSurfacePatch
 ├─ SpaceSurfaceSamplingCoordinator / SpaceSurfaceSamplingWorker / SpaceSurfaceSamplingJob / SpaceSurfaceSettledJob
 ├─ SpaceRegionSampler / SpaceV2PatchRefiner / SpacePatchMeshStore（含 SpaceMeshClipper）/ SpacePatchMetadataStore
 └─ SpaceViewContextBridge
```

### Phase 3 特别审计：SurfaceRuntimeControllerV2

| 问题 | 回答 |
|---|---|
| 1. 是否仍然初始化？ | 是（`SurfaceRuntimeFacadeV2()` 为 `SpaceCanvasView` 的 `@State`） |
| 2. 是否仍然进入 SpaceCanvasView？ | 是（作为 `.v3Shadow`/`.legacy`/`.v2Validation` 分支的 mode 边界） |
| 3. 是否仍然进入 renderer pipeline？ | 是（`v2Validation` 下经 representation consumer 写 `Mathematical3DView`） |
| 4. 是否有任何 V3 代码依赖它？ | **否**。V3 coordinator 不依赖 facade/controller；依赖仅来自 `SpaceCanvasView` 的旧分支 |

**判断**：production reference ≠ 0，但参考链路的唯一来源是 facade 的 V1/V2 模式分支——而 facade/controller 正是「不再需要的 compatibility layer」。按任务目标（V3-only + 不补 `SurfacePatchLifecycleEventV2`），正确动作是**删除整条 V2 产品运行时链并使 SpaceCanvasView 只走 V3**，而非修复或恢复 V2 类型。

### 分类结论（Phase 2）

| 类别 | 文件 | 处理 |
|---|---|---|
| A（完全废弃，无 V3 依赖） | Controller/Facade/Dispatcher/Unified/Representation consumers/ViewportClipper/RendererConsumer(s)/BoundedEvaluator/Diagnostics；legacy 采样服务 5 文件 | 删除 |
| B（旧 API wrapper） | `SurfaceRuntimeFacadeV2`（内部 V2 采样 + 模式分发） | 删除；调用点迁移为直接 V3 |
| C（保留，V3 依赖） | `SurfaceRuntimeExpressionSourceV2`（`loweredExpression`/`fingerprint`）、`SpaceExplicitSurfacePipeline.swift`（`SpaceGeometryExpressionClassifier`）——均由 V3 coordinator 使用 | 保留（不改名，改需触碰禁止修改的 coordinator） |

---

## 2. Deleted Files

**App target（16 个）**
- `SurfaceRuntimeControllerV2.swift`（构建错误源头）
- `SurfaceRuntimeFacadeV2.swift`
- `SurfaceRuntimeDispatcherV2.swift`
- `SurfaceRuntimeUnifiedMeshConsumerV2.swift`
- `SurfaceRuntimeRepresentationConsumerV2.swift`
- `SurfaceRuntimeRepresentationViewportClipperV2.swift`
- `SurfaceRuntimeRendererConsumer.swift`
- `SurfaceRuntimeRendererConsumerV2.swift`
- `SurfaceRuntimeBoundedEvaluatorV2.swift`
- `SurfaceRuntimeDiagnosticsV2.swift`
- `SpaceSurfaceSamplingCoordinator.swift`
- `SpaceRegionSampler.swift`
- `SpacePatchMeshStore.swift`（含 `SpaceMeshClipper`）
- `SpacePatchMetadataStore.swift`
- `SpaceV2PatchRefiner.swift`
- `SpaceViewContextBridge.swift`

**Test target（12 个）**
- `eMathicaTests/SurfaceRuntimeControllerV2Tests.swift`（根级游离文件）
- `eMathica/eMathicaTests/`：`SurfaceRuntimeControllerV2Tests`、`SurfaceRuntimeContractV2Tests`、`SurfaceRuntimeRepresentationConsumerTests`、`SurfaceRuntimeRendererConsumerTests`、`SurfaceRuntimeRepresentationFullRebuildTests`、`SurfaceRuntimeValidationLayerV2Tests`、`SpaceRuntimeConfigurationTests`、`SurfaceViewportExpansionTests`、`SpaceMeshClipperTests`、`SpaceRegionSamplerTests`、`SurfaceMeshCacheIdentityTests`、`SpaceExplicitSurfacePipelineTests`

> 工程使用 `PBXFileSystemSynchronizedRootGroup`，删除文件即从 target 移除，无需改 pbxproj。

## 3. Modified Files

- `eMathica/.../Space/Views/SpaceCanvasView.swift` — 重写为 V3-only：删除 facade 与全部 legacy 采样状态/方法（`beginLegacyRegionSampling` 等）；`beginRegionSampling`/`rendererView`/gestures/`handleViewportChange`/`beginInteraction`/`endInteraction` 全部无条件走 V3 coordinator 与 DisplayCube；保留 wireframe 画布、点/线/面工具、V3 progressive preview（fragment flush/transient 对象/authoritative 替换）。
- `eMathica/.../Space/Services/SpaceRuntimeConfiguration.swift` — 仅保留 `surfaceV3TraceEnabled`（V3 coordinator 依赖）；删除 `SurfaceRuntimeMode`/模式解析/`SurfaceRuntimeMeshPipelineV2`/V2-only env flags。

## 4. Preserved Compatibility Files

- `SurfaceRuntimeExpressionSourceV2.swift` — 语义 lowering 助手，V3 coordinator 依赖（Category C）。
- `SpaceExplicitSurfacePipeline.swift` — 含 `SpaceGeometryExpressionClassifier`，V3 coordinator 依赖（Category C）。
- 引擎 `EMathicaSamplingEngine` V2 采样库（`SurfaceSamplingSessionV2` 等）与 `EMathicaSurfaceRenderingBridge` V2 适配层 — **共享库遗留层**，仍被 bridge 生产源码与其测试消费；删除会连锁破坏 bridge/engine 测试（违反「不得新增失败」）。列为独立后续任务。

## 5. 为什么删除而不是修复

1. `SurfacePatchLifecycleEventV2`/`SurfaceRendererSnapshotV2` 等类型已无定义，说明近期清理已开始移除 lifecycle/snapshot-diff 体系；controller 是残留孤儿。
2. facade/controller 唯一价值是 V1/V2 渲染路径（`v2Validation` 曾是 Release 默认）——这正是任务要求移除的 compatibility layer。
3. 修复 = 补回 V2 类型 = 违反「禁止新增 V2 compatibility type」「不要为了保持旧测试通过而恢复旧架构」。
4. 删除后 `SpaceCanvasView` 直接调用 V3 coordinator，progressive preview 成为唯一 surface 路径，与目标架构图一致。

## 6. Build Result

- **eMathica iOS target**：本机无 iOS 26.5 平台，无法在本环境编译；已通过 `swiftc -parse` 语法校验（重写文件 + 全 Space 模块无残留引用）。需在装有 iOS 26.5 的机器上验证 `xcodebuild`（工程为文件系统同步组，删除即生效）。
- 关键修复确认：`SurfacePatchLifecycleEventV2` / `SurfaceRenderSnapshotV2` / `SurfaceRenderDeltaV2` 在 app 层零引用，原报错路径已整条移除。

## 7. Test Result

- `EMathicaSamplingEngine`：**519 tests / 86 suites，0 失败**（未变）。
- `EMathicaSurfaceRenderingBridge`：**47 tests / 12 suites，0 失败**（未变）。
- 删除的 V2 测试属于 app 测试 target（本机不可编译运行），随其测试对象一并移除，无「保留旧测试以维持架构」的妥协。
