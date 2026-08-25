# Surface Sampling V3 — Green Baseline & Legacy Sampling Cleanup

**日期**：2026-08-15
**范围**：Phase 7A-2 受控清理——恢复干净测试基线 + 删除已证明过期的旧采样实现/测试/辅助代码。不新增功能，不弱化 renderer admission，不删除仍服务于默认产品/回滚的 V2 runtime。

---

## 1. Task A — Green Baseline（已完成，0 unexpected failures）

### A1. ImplicitSurfaceStrategyV3Tests（stale delta 契约测试）

- **根因**：`ImplicitSurfaceRuntimeV3.refresh` 的 delta 契约已改为"只接受新增 block 的 request"（`requiredRequestBlocks == delta.addedBlocks`），而旧测试按 superseded 契约提交 retained + added 全量 requests。
- **修复**：`implicitRuntimePublishesAndRetainsOnDeferredDelta` 更新为当前契约——no-work 复用提交 `requests: []`、delta+defer 提交 `targetBlocks:` 全量 + `requests:` 仅新增；并**新增负向覆盖**：旧契约（全量提交）必须抛 `.incompleteTargetRequestSet`。未修改产品 runtime。
- 结果：`ImplicitSurfaceStrategyV3Tests` 9/9。

### A2. RenderingCoreTests（5 个失败）

- **判定**：OBSOLETE TEST（非 IMPLEMENTATION BUG）。测试构造了**拓扑无效的 surface primitive**（单点、空 `triangleIndices`），而 `MathematicalRenderAdmissionController` 明确要求 surface 满足 `vertexCount > 0 && indexCount > 0 && indexCount % 3 == 0` 且索引在界内——当前 admission 正确拒绝，**未弱化 admission**。
- **修复**：`mathematicalViewIncrementalRevisionUpdate` 改用有效 surface 构造（3 点 + 1 三角形），保留 stale-revision / cache-identity 断言。结果：EMathicaRenderingCore 51/51。

---

## 2. Task B — Legacy Sampling Scheme Audit（全仓方案清单）

| 方案 | 分类 | 说明 |
|---|---|---|
| V3（`V3/` 31 文件） | **ACTIVE V3** | v3Runtime 产品 writer + v3Shadow evidence；SamplingTickScale → ActiveBlockSet → Regular/Special/Implicit → DyadicSampleStoreV3 → SharedBoundaryTopology → Generation → SurfaceRenderArtifactV3 → Bridge → Mathematical3DView → Metal |
| V2 production（`SurfaceSamplingSessionV2` 链 + `SurfaceRuntimeControllerV2`/Facade/RepresentationConsumer/UnifiedMeshConsumer） | **ACTIVE PRODUCT / ACTIVE ROLLBACK** | 默认产品路径（`v2Validation`）；`legacy` 显式回退；v3Shadow 的可见渲染器 |
| V2 legacy stitch（`SurfaceMeshStitcherV2`） | **COMPATIBILITY REQUIRED** | 经 `EMATHICA_ENABLE_LEGACY_STITCH=1` 启用的回退/修复层；被 app 引用 |
| Space 旧采样 services（`SpaceRegionSampler`、`SpaceSurfaceSamplingCoordinator`、`SpacePatchMeshStore`、`SpacePatchMetadataStore`、`SpaceWireframeRenderer`、`SpaceV2PatchRefiner`） | **ACTIVE** | 被 `SpaceCanvasView` 直接调用（`refreshExplicitSurfacePipeline` / legacy 路径） |
| `AdaptiveSurfaceSamplerV2` / `AdaptiveSurfaceMeshPrototype`（含 `ConformingMeshAssembler`） | **ACTIVE** | 经 `SpaceSurfaceSamplingCoordinator` → `ConformingMeshAssembler` → `AdaptiveSurfaceRefinementRun` 产品链 |
| V3 isolated runtime / cutover gate（`RegularSurfaceRuntimeV3`、`SurfaceSamplingCutoverGateV3`） | **TEST-ONLY REQUIRED** | V3 架构组件（isolated lifecycle shell / executable cutover contract），保留 |
| `SamplingQualityGate`（含 `SamplingStabilityReport`） | **UNKNOWN → KEEP** | 无产品引用，但 `SamplingStabilityReport` 被验证 ACTIVE sampler 的有效测试（`SamplingStressAuditTests`）依赖 → 不满足删除条件 7，保留 |
| deprecated 兼容成员（`SurfaceSamplingSessionV2.mesh`、`SurfacePatchNode.mesh`、`setMesh(_:error:for:)`） | **KEEP（有调用者）** | 被有效测试或 ACTIVE 采样链使用；删除需大改测试，收益低 |

---

## 3. Task C/D — Deleted Proven Obsolete Implementations & Dead Tests

删除前逐项满足 8 项条件（无产品/v3Shadow/v3Runtime/V2 rollback/bridge/格式兼容/有效测试/public API 依赖）。

| 删除文件 | 删除 symbol | 原因 | 当前引用 | replacement |
|---|---|---|---|---|
| `Sources/.../SurfaceRenderAdapterV2.swift` | `SurfaceRenderAdapterV2` | 无产品引用（死岛） | 仅 `SurfaceRenderArtifactV2.swift` + 测试 | V3 `SurfaceRenderArtifactRenderingBridgeV3` |
| `eMathica/.../Space/Services/SpacePreviewRenderer.swift` | `SpacePreviewRenderer`、`SpacePreviewSurfaceKind` | **完全死代码**（全仓无引用；"low-precision preview" 旧 preview sampler，任务点名项） | 无 | V3 preview/settled 质量层级 |
| `eMathica/.../Space/Services/SurfacePatchLifecycleV2.swift` | `SurfacePatchLifecycleEventV2` | **完全死代码**（全仓无引用） | 无 | V2 `SurfaceSamplingSessionV2` 生命周期 |
| `eMathica/.../Space/Services/SurfaceRuntimeMetalConsumerV2.swift` | `SurfaceRuntimeMetalConsumerV2` | **完全死代码**（全仓无引用；"Phase 5C.1.2" 旧 consumer，被 `Mathematical3DView`+MetalHost 替代） | 无 | `Mathematical3DView` / `MathematicalMetalViewHost` |
| `eMathica/.../Space/Services/SurfaceRuntimeValidationLayerV2.swift` | `SurfaceRuntimeValidationLayerV2` | TEST-ONLY（仅 `SurfaceRuntimeValidationLayerV2Tests` 引用；验证层已被 current V2 dispatcher/consumer 替代） | 仅测试 1 用例 | `SurfaceRuntimeDispatcherV2` |
| `Sources/.../SurfaceRenderArtifactV2.swift` | `SurfaceRenderArtifactV2`、`SurfacePatchArtifactV2` | 只被被删 adapter 引用（死岛） | 仅 `SurfaceRenderAdapterV2.swift` | V3 `SurfaceRenderArtifactV3` |
| `Sources/.../SurfaceMeshStitchBenchmarkV2.swift` | `SurfaceMeshBenchmarkReportV2` 等 | benchmark-only，注释自证"intentionally not referenced by the runtime controller or renderer" | 仅测试 | 无（benchmark 已无产品意义） |
| `Sources/.../IncrementalMeshAssembler.swift` | `IncrementalMeshAssembler` | 无产品引用；被 `ConformingMeshAssembler`（ACTIVE）替代 | 仅测试 | `ConformingMeshAssembler` |
| `Sources/.../GeometrySamplingDomainAdapter.swift` | `GeometrySamplingDomainAdapter` | 无产品引用（`SetSamplingDomainAdapter` 为 ACTIVE 保留） | 仅测试 2 用例 | `SetSamplingDomainAdapter` |
| `Tests/.../SurfaceRenderAdapterV2Tests.swift` | 5 个用例 | implementation deleted + 只验证被删实现 | — | session 行为由其他测试覆盖 |
| `Tests/.../SurfaceMeshStitchBenchmarkV2Tests.swift` | 5 个用例 | 同上 | — | — |
| `Tests/.../IncrementalMeshAssemblyTests.swift` | 3 个用例 | 同上 | — | — |
| `Tests/.../SamplingDomainAdapterTests.swift`（仅删 2 个用例） | `geometryDomainProjectsOnlyAfterValidAdmission`、`geometryAdapterRejectsUnknownAdmission` | 只验证被删 `GeometrySamplingDomainAdapter`；其余 10 个 `SetSamplingDomainAdapter`（ACTIVE）用例保留 | — | — |

---

## 4. Task F — Deprecated API Cleanup

| 删除/修改 | 说明 |
|---|---|
| `SurfaceEvaluator.mesh(for:resolution:)`（永远返回 `nil` 的 deprecated compatibility shim） | 删除 extension；同步删除 `SurfaceEvaluatorTests` 4 处 shim 断言、`SurfaceMeshAssemblerV2Tests` 1 处调用改 `mesh: nil` |
| `SurfaceSamplingTreeSnapshotV2.triangleEstimate`（deprecated renamed） | 删除属性；`SurfaceBalanceBenchmarkV2Tests` 1 处改 `estimatedSampleCount` |

**保留**（有调用者/兼容需求）：`SurfaceSamplingSessionV2.mesh`、`SurfacePatchNode.mesh`、`SurfaceSamplingEngineV2.setMesh(_:error:for:)`——均被有效测试或 ACTIVE V2 采样链使用。

---

## 5. Task E — Documentation Cleanup

| 文档 | 分类 | 处理 |
|---|---|---|
| `eMathica/Documentation/SurfaceSamplingV3ArchitectureSpecification.md` | CURRENT | 保留 |
| `eMathica/Documentation/SurfaceSamplingV3DevelopmentStatus.md` | CURRENT | 保留 |
| `eMathica/Documentation/SurfaceV3DeviceValidationProtocol.md` | CURRENT | 保留 |
| `eMathica/Documentation/SurfaceSamplingV3SingularitySemanticFix.md` | CURRENT | 保留 |
| `eMathica/Documentation/SurfaceSamplingV3ImplementationAudit.md` | CURRENT | 从仓库根目录**移入** `eMathica/Documentation/` 统一管理 |
| `SharedLibraries/EMathicaSamplingEngine/Documentation/SurfaceMeshStitcherV2Legacy.md` | CURRENT（准确描述现存 legacy stitch 回退层） | 保留 |
| `SharedLibraries/EMathicaSamplingEngine/Documentation/Phase6_5SamplingReliability.md` | HISTORICAL BUT USEFUL（描述现存 V2 系统审计） | 保留 |
| `eMathica/Documentation/plot-sampling*` | 2D 绘图采样，不在 3D surface 范围 | 保留 |
| `eMathica/Docs/AdaptiveSurfaceIncrementalAssemblyReport.md` | **HISTORICAL BUT USEFUL → 归档**（描述刚被删除的 `IncrementalMeshAssembler` 实验；性能诊断历史有演化价值） | **移入 `eMathica/Documentation/Archive/SurfaceSampling/`** |
| `eMathica/Docs/AdaptiveSurfaceRefinementProductionAudit.md` | CURRENT（描述 ACTIVE 的 `AdaptiveSurfaceRefinementRun` + `ConformingMeshAssembler` 审计） | 保留 |
| 仓库根目录其余审计 md（Plane/Set/MathInput/Runtime 等） | 历史审计资产，非 3D surface 范围 | 保留原位 |

未发现描述已废弃架构的 OBSOLETE 文档（V2 架构仍 ACTIVE，所有文档均描述现存系统）。

---

## 6. Validation

| 命令（`--disable-sandbox`） | 结果 |
|---|---|
| `swift test`（EMathicaSamplingEngine） | **510 tests / 85 suites，0 unexpected failures** |
| `swift test`（EMathicaRenderingCore，`.build` 缓存清理后） | **51 / 9，0 failures** |
| `swift test`（EMathicaSurfaceRenderingBridge） | **45 / 12，0 failures** |
| 被删类型全仓残留检查（6 类型 × swift 源码） | CLEAN（无 dangling references） |
| eMathicaTests（app 测试）对被删类型引用 | 无 |
| 构建缓存 | `EMathicaRenderingCore/.build` 因引用已删文件陈旧，清理后重建成功（SwiftPM 缓存问题，非代码问题） |

**测试计数变化**：引擎 525 → 510（删除 15 个 obsolete 用例：3 个整测试文件 13 例 + `SamplingDomainAdapterTests` 2 例）；app 层 `SurfaceRuntimeValidationLayerV2Tests` 删除 1 个用例（保留 `SurfaceRuntimeConfigurationV2` 用例，该类型 ACTIVE）。

---

## 7. Remaining Blockers

1. **eMathica app（iOS scheme）无法在本机编译**：无 iOS 26.5 平台 / 无 macOS destination（pre-existing，非本次引入）。产品路径静态引用已通过全仓 grep 验证，但 product 编译验证仍不可执行。
2. `SurfaceSamplingEngineV2.setMesh(_:error:for:)` 等 deprecated API 仍被测试使用（保留决策，见 §4）——编译期 deprecation warning 存在，非失败。
3. `EMathicaSamplingEngine` 与 `EMathicaSurfaceRenderingBridge` 的 `.build` 缓存未强制清理（当前测试通过；若出现陈旧缓存构建错误，清理对应 `.build` 即可）。

---

## 8. UNKNOWN / 无法确认是否可删（一律 KEEP）

- `SamplingQualityGate.swift`：`SamplingStabilityReport` 被验证 ACTIVE sampler 的有效测试依赖（§2）。
- 根目录历史审计 md 中的 surface 相关项（`Documentation/Archive/RootReports/SurfaceRuntimeRepresentationConsumerV2CompileAudit.md`）：描述的 V2 representation consumer 架构仍 ACTIVE。
- `SamplingStressAuditTests` 前 4 个用例与 `SamplingContractTests` 其余 30+ 用例：验证 ACTIVE V2/V3 行为，保留。
- deprecated 兼容成员（`session.mesh`、`node.mesh`、`setMesh`）：有调用者。

## 9. Final Goal 达成情况

仓库现在只保留：
- 当前有效 V2（默认产品 + rollback + v3Shadow 可见渲染）✓
- 当前 V3（v3Runtime/v3Shadow + engine）✓
- 必要 rollback / compatibility（legacy、stitch fallback）✓

已删除的均为**证明无产品调用且被替代**的历史实现；`SamplingQualityGate` 等因测试依赖保留并记录在案。全仓 3 个可编译包的测试基线为 **0 unexpected failures**。
