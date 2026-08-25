# Surface Sampling V3 实现审计报告（只读）

> **Archive note（Phase 8A-2.5A）：** 本文是历史实现审计快照。V1/V2 产品运行时已删除，
> V3 是唯一 surface runtime；文中关于「V2 仍为默认」「v2Validation/v3Shadow 生产路径」等
> 描述不再代表当前架构。保留作历史记录，不作为当前生产路径描述。

> 审计日期：2026-08（本仓库当前状态）
> 审计方式：只读源码审计 + 可运行 V3 focused/全量测试
> 核心问题：按照 Surface Sampling V3 的既定架构设计，目前仓库中的真实实现完成到了哪里？

---

## 1. Executive Summary

**结论：V3 处于"架构与引擎实现基本完整、产品路径部分接入、设备验证完全未完成"的 Phase 7 前夜状态。** 文档所声称的 Phase 7 "Controlled Cutover preparation" 大体准确，但存在多处**过时与夸大**：一处 V3 测试实际失败（文档声称全绿）、RenderingCore 失败数与文档记录不符、cross-tick sample 复用已在引擎层实现并被测试证明（文档仍写 NOT IMPLEMENTED）、v3Runtime 的 adaptive fidelity 仍未进产品路径（文档已如实披露）。

关键事实（全部来自源码）：

- **V3 真实调用链存在且完整**：`SpaceCanvasView → SurfaceRuntimeV3ShadowCoordinator → MixedExplicitSurfaceRuntimeV3 / ImplicitSurfaceRuntimeV3 → SurfaceRenderArtifactV3 → SurfaceRenderArtifactRenderingBridgeV3 → Mathematical3DView → MathematicalMetalView(mathematicalView:) → MathematicalMetalViewHost`。这是真实代码路径，不是设计文档。
- **v3Runtime 是真实的 V3 renderer writer**（`applyV3ProductRenderUpdate` 直接写 `Mathematical3DView.update`）；**v3Shadow 是纯 evidence path**（V2 可见 + V3 trace）。
- **Camera 与 Sampling 完全分离**：V3 引擎 31 个源码文件中 Camera 只出现在注释里；`SurfaceSamplingIdentityV3`/`DyadicSampleKeyV3`/`SamplingBlockIDV3` 均无 Camera 字段。
- **产品路径的 Regular 采样仍固定 exponent**（preview `-2` / settled `-3`），adaptive fidelity（`RegularExplicitFidelityEstimatorV3`）只存在于 engine/runtime 层，未进入 v3Runtime——与文档披露一致。
- **Implicit 已进入产品路径**（`refreshImplicit`），sphere/cone 在 CAS 分类下为 `.regular` 可真实显示；但只有 `F(x,y,z)=0` 且变量恰为 `{x,y,z}` 的形式可 lowering。
- **device validation 完全缺失**：本机无 iOS 26.5 平台，产品 scheme 无法编译；所有 device 相关 gate（visual flow、camera-only trace、frame timing）均为 `notObserved`/`notInstrumented`。

---

## 2. Actual V3 Runtime Pipeline（真实源码调用链）

**v3Runtime（V3 写渲染器）**：

```
SpaceCanvasView.beginRegionSampling(.v3Runtime)                      [SpaceCanvasView.swift:595-616]
 └─ SurfaceRuntimeV3ShadowCoordinator.refresh(objects:displayViewport:qualityState:renderUpdate:)  [SurfaceRuntimeV3ShadowCoordinator.swift:169]
     ├─ explicit z=f(x,y)：refresh(object:displayViewport:...)        [l.264-635]
     │    ├─ SpaceGeometryExpressionClassifier.classify(lowered)     [SpaceExplicitSurfacePipeline.swift:16]
     │    ├─ 非 z 依赖轴 → retire（reject）                          [l.298-302]
     │    ├─ SamplingTickScaleResolverPolicyV1.resolve(AxisTickContextV3, .explicit)  [l.304-305]
     │    ├─ CASMathematicalFeatureMapAnalyzerV3().analyze(...)      [l.423]
     │    ├─ DefaultSpecialExplicitRequestResolverV3.resolve(block:) 每 block 分类      [l.463-495]
     │    └─ MixedExplicitSurfaceRuntimeV3.refresh(MixedExplicitSurfaceSamplingDemandV3) [l.497]
     │         （固定 regularExponent：interactivePreview -2 / settled -3，l.367）
     ├─ implicit F(x,y,z)=0：refreshImplicit(...)                    [l.672-1100]
     │    ├─ ImplicitSurfaceRequestFactoryV3.make（仅 equation/relation 且 vars=={x,y,z}）[ImplicitSurfaceSemanticV3.swift:35]
     │    ├─ ImplicitRegularFidelityPolicyV3（preview -2 / settled -3）[l.693-699]
     │    ├─ CAS feature==.regular 才准入，否则 defer                 [l.948-957]
     │    ├─ ImplicitBlockCrossingProbeV3.classify + DefaultImplicitBlockFidelityEstimatorV3 [l.1000-1031]
     │    └─ ImplicitSurfaceRuntimeV3.refresh(targetBlocks:requests:)（MarchingTetrahedra strategy）[l.1066]
     └─ renderUpdate?(.publish(SurfaceRenderArtifactV3))             [l.519 / l.1077]
          └─ SpaceCanvasView.applyV3ProductRenderUpdate              [SpaceCanvasView.swift:647]
               └─ SurfaceRenderArtifactRenderingBridgeV3.prepare(artifact) → .renderable(MathematicalRenderPrimitive)  [SurfaceRenderArtifactRenderingBridgeV3.swift:30]
                    └─ Mathematical3DView.update(primitive)          [Mathematical3DView.swift:152]
                         └─ MathematicalMetalView(mathematicalView: rendererView)  [SpaceCanvasView.swift:147]
                              └─ MathematicalMetalViewHost（MTKViewDelegate，draw loop、DisplayCube 六平面 clip）[MathematicalMetalViewHost.swift:414-426, 614-616]
```

**v3Shadow**：`surfaceRuntimeFacade.update(...)`（V2 采样 + V2 可见渲染，`SpaceCanvasView.swift:617-625`）+ `surfaceRuntimeV3Shadow.refresh(objects:displayViewport:)`（`renderUpdate == nil`，只写 `[SurfaceV3Trace]`）。确认是 evidence-only。

**v3Runtime 真正接受的输入**（按 lowering 源码判断）：
- ✅ `z=f(x,y)`（显式，依赖轴必须为 z）
- ✅ `F(x,y,z)=0` 方程/等号关系式且变量恰为 x,y,z（implicit，经 Marching Tetrahedra）
- ❌ `x=f(y,z)` / `y=f(x,z)`（`retireUnsupportedSurface` reason=non-z-explicit-orientation）
- ❌ parametric surface（classifier 无 parametric 分支）
- ❌ 一般 `tan(g(x,y))`、非原点奇异、非轴对齐 piecewise、CAS unresolved（显式 deferred）

---

## 3. Phase-by-Phase Completion（对照架构规范 §12 迁移阶段）

| 阶段 | 设计目标 | 实际状态 | 证据 |
|---|---|---|---|
| 0. Contract freeze | 规范、fixtures、benchmark schema | **COMPLETE**（引擎层） | 架构规范 §15；Foundation 测试含 fixture |
| 1. V3 foundation | dyadic IDs、resolver、shared boundary、cache、planner、coordinator | **COMPLETE**（isolated + 被 runtime 使用） | `DyadicSamplingFoundationV3`、`SharedBoundaryTopologyV3`、`SurfaceGenerationCoordinatorV3`；Foundation 16/16 |
| 2. Explicit Regular | tick-sized blocks、whole-block fidelity、deterministic meshing | **COMPLETE（engine）+ PARTIAL（product）** | `RegularExplicitBlockSamplerV3`、`RegularAdaptiveMeshAssemblerV3`；product 固定 -3 不用 adaptive |
| 3. Shared boundary topology | canonical profile、transition templates、validator | **COMPLETE（engine）** | `CanonicalEdgeProfileV3` 冲突拒绝、`RegularTransitionTopologyV3` 1:4；3/3+ 通过 |
| 4. Renderer/lifecycle | LRU tiers、pending/active、Metal clip、camera-only 不变量 | **PARTIAL** | 桥 + DisplayCube Metal 2/2 通过；mesh LRU 缺失；GPU/frame 遥测 notInstrumented |
| 5. CAS FeatureMap + Special | CAS-first、numeric fallback、boundary/cut/singular | **COMPLETE（窄语料）** | `DefaultSpecialExplicitRequestResolverV3` 只覆盖 4 类；其余 defer（如实） |
| 6. Implicit strategy | crossing state、mesher、shared-face validation | **COMPLETE（单 block 语料）+ product 已接** | `MarchingTetrahedraImplicitMeshingStrategyV3`、`ImplicitThreeVariableV3Tests` 8/8 |
| 7. Controlled cutover | feature flag、A/B、回退 | **NOT REACHED** | `SurfaceSamplingV3CutoverGate` 8 项证据中 device 类全部为空；无 product 调用点 |

---

## 4. Regular Path Status

| 检查项 | 状态 | 源码证据 |
|---|---|---|
| tick-sized block 为采样基本单位 | ✅ Implemented + product | `ActiveBlockSetPlannerV3.plan`（完整 block，`range.upperBound.nextDown` 不引入零面积 block）；product 经 `MixedExplicitSurfaceRuntimeV3` |
| 整块统一 dyadic density | ✅ | `RegularExplicitBlockSamplerV3.sample`：单一 `samplingExponent` 均匀 lattice，无局部细分 |
| 禁止 block 内局部 subdivision | ✅ | 类型结构上不可能（uniform grid only） |
| whole-block refinement | ✅ engine / ❌ product | `RegularBlockRefinementSelectorV3.selectExponent`（整数档位）；`RegularExplicitFidelityEstimatorV3` 接入 `RegularSurfaceRuntimeV3`/`MixedExplicitSurfaceRuntimeV3` 的 fidelity-policy init；**product 用 fixed-exponent init（l.367），adaptive 未进 v3Runtime** |
| baseExponent=-3 +3 policy | ✅ | `RegularBlockFidelityPolicyV3(baseExponent:-3, maxAdaptiveRefinement:3)`；product settled 用 balanced |
| 相邻不同 exponent transition | ✅ | `RegularAdaptiveMeshAssemblerV3`：coarse block 边界 fan 替换，1:4 测试通过 |
| 避免 T-junction | ✅（确定性 fan，无通用 Delaunay） | `RegularTransitionTopologyV3Tests`；`SurfaceTopologyValidatorV3.geometricTJunctionCount`（debug-only，O(E×V)） |
| 相邻 block 复用 canonical samples | ✅ | `DyadicSampleKeyV3` 按 mathematicalEvaluationIdentity + canonical coords；测试 "adjacent regular blocks reuse canonical shared dyadic samples" |
| fidelity estimator 进入产品 runtime | ❌ 仅 engine | 见上；trace 字段 `adaptiveRefinement=deferredUntilScheduledReplacement`（l.394-395） |
| initial preview / settled refinement | ✅ 实现 | preview -2（T/4）→ 150ms 后 settled -3（T/8）FullGeneration（identity 的 profile 变化） |

**特别确认**：`v3Runtime` 当前确实固定以 `baseExponent=-3`（settled）生成第一版 settled artifact、`-2` 为 preview；adaptive fidelity 只在 engine/test 层，注释明确说明这是有意取舍（首次可见 artifact 不能被 fidelity sweep 延迟）。

---

## 5. Special Path Status

| 情况 | 状态 | 分类 | 源码 |
|---|---|---|---|
| domain boundary（sqrt 型） | ✅ numeric bisection 定位 non-dyadic 事件 + boundary-conforming polygon | **Product reachable**（经 v3Runtime resolver） | `DomainBoundarySpecialCriterionV3`、`DomainBoundaryPolygonMesherV3`（仅单组件/两个 crossing，否则 defer） |
| tan(x)/tan(y) | ✅ 代数 `π/2+nπ` cut、局部 dyadic 排除核 | **Product reachable** | `TangentAxisAlignedSpecialCutResolverV3` + `AxisAlignedSpecialCutCriterionV3` |
| 1/(x²+y²) | ✅ origin 邻域排除 | **Product reachable** | `DirectOriginSingularityResolverV3` + `PointSpecialExclusionCriterionV3` |
| 1/(x²+y²+0.1)（近奇点 corpus） | ⚠️ 被当作 origin singularity 排除 origin 邻域（数学上分母恒正有界，本不该排除） | **Product reachable，但有语义偏差** | resolver 只匹配分母"含 u²+v² 平方项"即 resolved（`AxisAlignedSpecialCutCriterionV3.swift:352`），`+0.1` 项被忽略 |
| axis-aligned piecewise cut | ✅ 精确参数空间 cut + 排除，无 jump bridge | **Product reachable** | `PiecewiseAxisAlignedSpecialCutResolverV3` |
| undefined region / 一般 discontinuity / transformed singularity / 非轴对齐 piecewise / CAS unresolved | ❌ 显式 defer | **Deferred intentionally** | `DefaultSpecialExplicitRequestResolverV3.resolve` 各 `deferred` 分支 |
| CAS FeatureMap 参与 runtime | ✅ 真实参与 | `CASMathematicalFeatureMapAnalyzerV3` 在 product 中调用（l.423/945），`featureClass(for:)` 驱动 Regular/Special/Implicit 路由 |
| non-dyadic topology event | ✅ owner-scoped | `CanonicalTopologyEventIDV3(owner:...)`，bisection 点作为 event 而非 sample key |
| event ownership | ✅ | `SharedBoundaryTopologyStoreV3.register(event:)` 冲突拒绝 |
| SpecialRefinementField | ✅ | anchored quadtree、+3 cap、2:1 balance 强制、canonical boundary profile |
| Special ↔ Regular 边界 | ⚠️ 仅在 profile 精确匹配时 admit | `MixedExplicitSurfaceRuntimeV3.mixedBoundaryCompatibilityError`：segmentCount 必须等于 Regular uniformResolution 且无 owner-scoped event，否则**整个 generation defer** |
| refined Special profile 遇 Regular | ⚠️ defer（不猜测） | 同上："Special shared edge requires an event-aware or unequal-density transition" |
| guessed crack repair / fabricated bridge | ✅ 不存在 | 所有非 admitted 混合边界 → `mixedBoundaryDeferred`；Special 拓扑只 fan `connected` leaves |

---

## 6. Implicit Path Status

| 组件 | 状态 | 证据 |
|---|---|---|
| ImplicitCrossingDetectorV3 / ImplicitCornerEvidenceV3 | ✅ | `ImplicitSurfaceStrategyV3.swift:99-128`，符号/无效证据分类，与 feature class 正交 |
| canonical T³ block | ✅ | `ImplicitBlockTopologyV3`，corners/faces；`ImplicitBlockCrossingProbeV3` |
| Marching Tetrahedra | ✅ | 六 tetrahedra case table，统一 dyadic lattice 路径（`meshUniformDyadicLattice`） |
| canonical zero events | ✅ | `implicit-zero-set` owner-scoped edge events，跨 tetrahedra 位稳定（`1 - localT` 位不一致有注释处理） |
| adjacent-block shared topology | ✅ | `SharedFaceCrossingProfileV3` byte-equivalent 契约；测试 "Adjacent implicit blocks own one canonical shared face" |
| scalar cache | ✅ | `DyadicSampleStoreV3<ImplicitScalarSampleV3>`（product capacity 250,000），跨 tick 复用测试通过 |
| topology validation | ✅ | `SurfaceTopologyValidatorV3` pre-publication |
| **产品路径接入** | ✅ **已进入 eMathica Space 产品路径** | `SurfaceRuntimeV3ShadowCoordinator.refreshImplicit`（l.672）在 v3Runtime/v3Shadow 均真实运行；`renderUpdate?(.publish)`（l.1077） |

**重点回答**：Implicit V3 **不是**"算法基础完成但 isolated"——`refreshImplicit` 已接入 v3Runtime 产品路径。sphere（`x²+y²+z²=r²`）与 cone（`x²+y²-z²=0`）经 CAS 分类为 `.regular`（无 boundaries/discontinuities/singularities/unresolved，completeness=.partial 仅因 implicitZeroSet 非空，不触发 unresolved），可经 v3Runtime 真实显示（`ImplicitThreeVariableV3Tests` 的 sphere/cone corpus 在 engine 层验证）。限制：仅 `F(x,y,z)=0` 等式 lowering、非 regular feature 一律 defer、无 octree 自适应、无跨 block watertightness 证明、无 device 性能证据。

---

## 7. Runtime / Renderer Integration

- **SurfaceRuntimeMode 四模式**（`SpaceRuntimeConfiguration.swift`）：`legacy`（显式回退）、`v2Validation`（**默认**，V2 采样+表示 runtime）、`v3Shadow`（V2 可见 + V3 trace）、`v3Runtime`（opt-in V3 采样+写渲染器）。Release 构建强制 `v2Validation`。
- **v3Shadow 确认**：= V3 sampling + V2 visible renderer；`rendererBoundary` trace 写 `rendererWriter=notApplicableShadow`、`v3RendererIntegration=notApplicableShadow`、`metalClipping=notApplicableShadow`（l.1485-1495）——是 evidence/comparison path，不是 V3 renderer validation。
- **v3Runtime 确认**：`applyV3ProductRenderUpdate` 写 `[SurfaceRuntimeV3Writer] disposition=published ... rendererWriter=v3Runtime metalClipping=enabled`（`SpaceCanvasView.swift:655`）；DisplayCube 六平面 clip 只在此模式启用（l.363-371）。
- **DisplayCube**：`MathematicalDisplayCube` 是 RenderingCore 的 renderer-only state；`MathematicalMetalViewHost` 在 `setMathematicalView` 中只更新 uniforms（l.121-123），fragment shader 里六个 world-space 平面裁剪（l.614-616），**不改变 CPU mesh topology/sampling identity**。Metal shader 编译测试通过（`DisplayCubeMetalClippingV3Tests` 2/2），但**不是 device visual validation**。
- **明确未接入的层**：GPU buffer replacement / upload bytes / frame timing 在 trace 中全部 `notInstrumented`（l.1501-1506）；`SurfaceSamplingV3CutoverGate` 无 product 调用点（仅 engine 测试）。

---

## 8. Incremental Generation & Cache Status

- **GenerationDelta 被真实使用**：`MixedExplicitSurfaceRuntimeV3.refresh` 中 `generation.kind == .full ? target : delta?.addedBlocks`（只重建 added）；retained fragments 直接从 `activeRegular`/`activeSpecialFragments` 复用；`meshBuildCount` 只计 rebuiltFragments。`invalidatedBlocks` 非空时 `beginDelta` 自动升级为 FullGeneration（`SurfaceGenerationCoordinatorV3.beginDelta` l.250-258）。**Same ActiveBlockSet → sample evaluations=0、mesh rebuild=0**（`sameBlockSetInvariant` trace，l.155-177）。
- **Cache key 确认**：`DyadicSampleKeyV3 = MathematicalEvaluationIdentityV3 + canonical coordinates`，**不含 tick scale**（`DyadicSamplingFoundationV3.swift:210-222`）。`SurfaceSamplingIdentityV3`（含 tick scale）只参与 generation 身份，不参与 sample key。

| 复用类型 | 状态 |
|---|---|
| same block reuse | ✅（actor LRU，hitCount 累计） |
| adjacent block reuse | ✅（canonical 边样本同一 key；测试通过） |
| pan return reuse（sample） | ✅（product 中 `sampleStores` 按 `MathematicalEvaluationIdentityV3` 跨请求保留，l.327-333；`lruInvariant` 报 `sampleLRU=available`） |
| pan return reuse（mesh fragment） | ❌（`lruInvariant` 显式 `meshLRU=NOT IMPLEMENTED`，返回区域必须重建 mesh） |
| cross-tick reuse | ✅ **引擎层已实现并有测试**（"cross-tick generations reuse canonical evaluations without re-evaluation"；"adjacent cross-tick blocks retain canonical shared-edge samples"）——**与 DeviceValidationProtocol 的 "NOT IMPLEMENTED" 冲突，见 Document Drift** |
| removed mesh fragment LRU | ❌ 不存在（removedBlocks 直接丢弃，`candidateRegular.removeValue`） |

---

## 9. Camera / Viewport Separation

- **Camera rotation 不触发 sampling/generation/mesh/artifact**：Camera drag 只调 `beginCameraSequence/recordCameraUpdate/endCameraSequence`（trace 基线对比，`SurfaceRuntimeV3ShadowCoordinator.swift:132-167`），不调用 refresh；`SpaceCanvasView.swift:390-418`。`cameraInvariant` trace 检查 `generationChanges==0 && evaluations==0 && meshRebuilds==0 && artifactReplacements==0`。
- **数学 zoom/pan 经 AxisTicks→SamplingTickScale→ActiveBlockSet 驱动**：`MagnifyGesture → viewportState → displayViewport → beginRegionSampling → refresh`（`SpaceCanvasView.swift:562-590, 268`）；`majorTickStep → AxisTickContextV3 → SamplingTickScaleResolverPolicyV1 → ActiveBlockSetPlannerV3.plan`（`SurfaceRuntimeV3ShadowCoordinator.swift:215-221, 429`）。
- **Camera 不存在于 `SurfaceSamplingIdentityV3` / `DyadicSampleKeyV3` / `SamplingTickScaleV3` / `SamplingBlockIDV3`**（grep 验证：V3 engine 源码中 Camera 仅出现在注释）。**未发现 architecture violation。**

---

## 10. Topology Guarantees

- **ownership**：`SharedBoundaryTopologyStoreV3` 唯一 owner；`CanonicalEdgeProfileV3` 竞争 profile 拒绝（`conflictingEdgeProfile`）；事件冲突拒绝（`conflictingTopologyEvent`）。
- **canonical identity**：`CanonicalVertexIDV3` 为 canonical dyadic 坐标，非 dyadic 事件以 `CanonicalTopologyEventIDV3(owner:...)` 挂载，mesh 以 `SurfaceTopologyVertexIDV3.dyadic/.event` 去重，绝不按浮点邻近去重。
- **regular/regular transition**：最强 profile（最高密度）注册 + deterministic fan。
- **regular/special transition**：仅精确 dyadic profile 匹配且无 owner-scoped event 时 admit；否则 **defer 整个 AtomicTopologyUpdateGroup**。
- **implicit shared face**：`SharedFaceCrossingProfileV3` 要求 byte-equivalent ordered 证据 + 相同 crossing event IDs；相邻 block 只能引用同一 face。
- **atomic publication**：`publish` 要求 delta addedBlocks ⊆ topology groups，否则 `rejectedIncompleteTopologyGroup`。
- **当前所有会导致 deferred 的情形**：
  1. Special 边界 profile ≠ Regular uniformResolution（unequal-density 混合过渡）
  2. non-dyadic Special event 落在 Regular 共享边
  3. 任何不支持的 Special criterion（tan(g)、transformed singularity、非轴对齐 piecewise、CAS unresolved）
  4. implicit 非 regular feature、zero 接触 canonical 顶点、undefined/non-finite scalar、`T³` 退化块、sign 分区 unresolved
  5. DomainBoundary 多组件/非两个 crossing（`DomainBoundaryPolygonMesherV3`）
  6. mixedBoundary 不匹配时整个 generation 的其余常规 block 也一并 defer（group 级）

---

## 11. Completion Matrix

| Capability | Designed | Implemented | Tested | Product Integrated | Device Validated | Status |
|---|---|---|---|---|---|---|
| Dyadic coordinates | ✅ | ✅ | ✅ | ✅ | ❌ | COMPLETE |
| Tick scale | ✅ | ✅ | ✅ | ✅ | ❌ | COMPLETE |
| Regular blocks | ✅ | ✅ | ✅ | ✅ | ❌ | COMPLETE |
| Whole-block refinement | ✅ | ✅（engine） | ✅ | ❌（product 固定 -3/-2） | ❌ | PARTIAL |
| Regular unequal-density transition | ✅ | ✅ | ✅ | ✅ | ❌ | COMPLETE |
| Sample LRU | ✅ | ✅ | ✅ | ✅ | ❌ | COMPLETE |
| Cross-tick cache reuse | ✅ | ✅（sample key 不含 tick） | ✅ | ✅（shared store） | ❌ | COMPLETE（引擎层；文档误标 NOT IMPLEMENTED） |
| Mesh fragment LRU | ✅ | ❌ | ❌ | ❌ | ❌ | NOT IMPLEMENTED |
| Shared boundary topology | ✅ | ✅ | ✅ | ✅ | ❌ | COMPLETE |
| Special refinement | ✅ | ✅（quadtree 2:1 +3） | ✅ | ✅ | ❌ | COMPLETE |
| Domain boundary | ✅ | ✅（numeric fallback） | ✅ | ✅ | ❌ | COMPLETE |
| Tangent discontinuity | ✅ | ✅（直变量 tan） | ✅ | ✅ | ❌ | COMPLETE |
| Singularity | ✅ | ✅（direct origin） | ✅ | ✅ | ❌ | PARTIAL（仅原点型；transformed defer） |
| Piecewise cut | ✅ | ✅（轴对齐） | ✅ | ✅ | ❌ | COMPLETE |
| Regular/Special transition | ✅ | ⚠️ 仅精确匹配 | ✅ | ✅（否则 defer） | ❌ | PARTIAL（非 dyadic/不等密度过渡缺失） |
| Implicit crossing | ✅ | ✅ | ✅ | ✅ | ❌ | COMPLETE |
| Implicit meshing | ✅ | ✅（MT，单 block） | ✅ | ✅ | ❌ | PARTIAL（无 octree/watertightness 证明） |
| Implicit product integration | ✅ | ✅（v3Runtime 已接） | ✅（engine） | ✅ | ❌ | COMPLETE（engine 级；device 未验） |
| GenerationDelta | ✅ | ✅ | ✅ | ✅ | ❌ | COMPLETE |
| No-work reuse | ✅ | ✅ | ✅ | ✅ | ❌ | COMPLETE |
| Camera invariance | ✅ | ✅ | ✅（engine trace） | ✅（代码路径） | ❌ | COMPLETE（实现）；UNVERIFIED（device trace） |
| Renderer bridge | ✅ | ✅ | ✅（1/1） | ✅ | ❌ | COMPLETE |
| V3 renderer writer | ✅ | ✅ | ⚠️（仅 bridge/编译级） | ✅（v3Runtime opt-in） | ❌ | PARTIAL |
| DisplayCube clipping | ✅ | ✅（shader 六平面） | ✅（编译 2/2） | ✅（v3Runtime） | ❌ | PARTIAL（shader 测试 ≠ device 视觉验证） |
| GPU resource telemetry | ✅ | ❌ | ❌ | ❌ | ❌ | NOT IMPLEMENTED（notInstrumented） |
| Frame timing telemetry | ✅ | ❌ | ❌ | ❌ | ❌ | NOT IMPLEMENTED（notInstrumented） |
| Device validation | ✅ | — | — | — | ❌ | UNVERIFIED |
| V2 rollback | ✅ | ✅（legacy/v2Validation 默认） | ⚠️（模式选择有测试外证据） | ✅ | ❌ | COMPLETE（实现）；UNVERIFIED（device 回退） |

---

## 12. Document Drift

**Accurate（准确）**：
- v3Shadow 是 V2-visible evidence-only；v3Runtime 是 opt-in V3 writer；V2 默认、legacy 回退。
- v3Runtime 初始发布固定 baseExponent、adaptive fidelity 未进产品路径。
- mesh fragment LRU 缺失、GPU/frame telemetry `notInstrumented`。
- Special 窄语料（直变量 tan、direct-origin、轴对齐 piecewise、numeric domain boundary）与"其余 defer"的边界描述。
- Camera-only 不触发 V3 sampling 工作。
- iOS 编译在本机不可行（"no eligible iOS destination"）。

**Stale（落后于源码）**：
- `SurfaceV3DeviceValidationProtocol.md`（l.99-100）："The current dyadic cache key includes sampling identity. Cross-tick-scale canonical reuse is therefore not proven and is reported as NOT IMPLEMENTED" —— **源码 `DyadicSampleKeyV3` 用 `MathematicalEvaluationIdentityV3`（不含 tick scale）**；引擎测试 "cross-tick generations reuse canonical evaluations without re-evaluation" 通过；shadow coordinator 的 `tickScaleInvariant` trace 也写 `canonicalSampleReuse=available`。应改为"引擎层已实现并测试；device trace 未验证"。
- `DevelopmentStatus.md` 测试计数：声称 `485/82`（08-13）与 `491/83`（08-14）全绿；当前实测 516 tests/87 suites、**1 个失败**（见 §13）。
- `DevelopmentStatus.md`（l.142）："focused V3 renderer-bridge and DisplayCube Metal tests pass. A full EMathicaRenderingCore run ... one pre-existing RenderingCoreTests fixture failure" —— 当前实测 RenderingCore 51 tests/9 suites **5 个失败**，且全部集中在另一个测试（"Mathematical 3D view rejects stale revisions and preserves cache identity"，不是文档说的 "one point no triangle indices" 用例）。同根因（admission 更严格）但记录对象已不同。

**Overstated（文档声称完成、源码只能证明部分）**：
- `DevelopmentStatus.md` "Verification: swift test --filter ImplicitSurfaceStrategyV3Tests: 8/8 passed"（Phase 6 foundations）——当前 8/9（1 个契约测试失败）。
- "Current phase: Phase 7 — Controlled Cutover preparation (all available SamplingEngine and renderer-bridge automatic gates passed)" —— engine 测试实际 515/516（1 失败）；"all gates passed" 不成立。

**Missing（源码有、文档没记）**：
- `ImplicitThreeVariableV3Tests`（8 个，含 sphere 4³ shell 闭合、cone/plane/oscillatory corpus、cross-tick implicit scalar 复用、coverage 扩展只 mesh 新 block）——文档未记录这一套件。
- product 层 preview/settled 的**coverage-debt 机制**（`CoverageDebtV3`、`coverage-preview` profile、`previewAdmission` skip 逻辑）——shadow coordinator 中大量实现，文档未提及。
- `ImplicitRegularFidelityPolicyV3` preview -2 / settled -3 的产品隐式策略与"旧实现只改 telemetry 未真正换 lattice"的历史修正注释。
- `z=1/(x²+y²+0.1)` 在 V3 中被 `DirectOriginSingularityResolverV3` 当作 origin singularity 排除（数学上有界，V2 正常渲染）——语义偏差未记录。

**建议修改（本任务不实施）**：更新测试计数与失败项；修正 cross-tick 状态表述；更新 RenderingCore 失败描述；补充 implicit 三变量语料与 coverage-debt 机制记录；注明近奇点 corpus 在 V3 下的处理差异。

---

## 13. Current Blocking Issues

1. **`ImplicitSurfaceStrategyV3Tests.implicitRuntimePublishesAndRetainsOnDeferredDelta` 失败**（`.incompleteTargetRequestSet`）：`ImplicitSurfaceRuntimeV3.refresh` 的 delta 契约已改为"只接受新增 block 的 request"（`requiredRequestBlocks = addedBlocks`），而该测试仍传完整 request set（retained + added）。产品路径传参符合新契约（`blocksToPrepare = target - previousActive`），故**不影响产品**；属 stale test，但阻断"全绿"声明。
2. **RenderingCore 5 个 V2 测试失败**（`RenderingCoreTests` stale-revision 用例）：surface primitive admission 更严格后测试未同步。V3 无关但污染全仓测试状态。
3. **device validation 完全缺失**：iOS 26.5 平台未安装，product scheme 无 macOS destination；camera-only trace、delta invariant、返回复用、六平面 clip 视觉、frame stall 全部 `notObserved`。
4. **GPU/frame 遥测未桥接**：`gpuBufferReplacementCount/gpuUploadBytes/frameTiming = notInstrumented`（shadow coordinator l.1501-1506），`SurfaceV3DeviceTraceAnalyzerV3` 无法给出设备级帧结论。
5. **adaptive fidelity 未进产品**：v3Runtime 永远固定 `-3/-2`，`RegularExplicitFidelityEstimatorV3` 的 settled replacement generation 是明确未完成的计划项。
6. **本机 SwiftPM sandbox 不可用**（`sandbox-exec: Operation not permitted`），必须 `--disable-sandbox` 才能跑测试——环境限制，非源码问题。

---

## 14. Recommended Next Development Phase

**阶段判断：V3 处于 Phase 7（Controlled Cutover）的"实现侧基本就绪、证据侧严重欠缺"位置——engine/architecture 完成度高于 product/device 完成度。**

工程完成度估计（非测试通过率）：

- **Architecture implementation completeness: ≈ 85%**（contract 全部落实，Camera 分离/atomicity/topology ownership 无违背；缺 mesh LRU、event-aware 混合过渡、octree）
- **Sampling engine completeness: ≈ 80%**（Regular/窄 Special/单 block Implicit 完整；adaptive fidelity 未进产品、Special 语料窄、Implicit 无自适应与 watertightness 证明）
- **Product integration completeness: ≈ 45%**（v3Runtime 已接入 z=f(x,y) 与 F(x,y,z)=0；非 z 朝向/parametric 未接；GPU 与 frame 遥测未桥接；cutover gate 无产品调用点）
- **Device validation completeness: ≈ 0%**（无任何真实设备 session 证据）
- **Overall V3 cutover readiness: ≈ 15–20%**（V2 仍是正确且唯一的默认；只有实现可编译的证据，不足以支持任何切换）

**下一阶段最值得做的 3–5 项（按优先级，不实施）**：

1. **同步 stale 测试并恢复"全绿"基线**：修正 `ImplicitSurfaceStrategyV3Tests` 的 delta 契约用例（按新契约只提交 added block），并决定 RenderingCore stale-revision 测试的处理（更新 fixture 或 admission 契约）；这是 cutover 前置的可验证前提。
2. **完成一次真实设备 batched session（按 DeviceValidationProtocol 单次流程）**：`v3Runtime` 跑 7 个 corpus + rotation/zoom/block-crossing/tick-change/return，用 `SurfaceV3TraceAnalyzer` 生成离线摘要；这是 8 项 cutover gate 中最大的缺口。
3. **桥接 Metal host GPU/frame 遥测到 V3 JSONL**：`gpuBufferReplacementCount`、`gpuUploadBytes`、`frameTiming` 目前 `notInstrumented`，不桥接则 device 会话无法证明渲染成本与六平面 clip 效果。
4. **把 adaptive fidelity 作为显式 settled replacement generation 排入 v3Runtime**（当前 trace 字段 `deferredUntilScheduledReplacement` 的未完成项），用 preview→settled sample 复用率验证收益。
5. **补齐剩余 cutover gate 实现**：mesh fragment LRU（返回区域复用）、`SurfaceSamplingV3CutoverGate` 的产品调用点（flag 决策接入），以及为 `1/(x²+y²+c)` 类近奇点语料修正 singularity resolver 的识别（区分真正奇点与有界位移分母）。

---

## 最终判断

**Surface Sampling V3 当前处于"Phase 7 前夜的实现完成态"——引擎与架构层完成度约八成，产品接入约一半，设备验证为零；距离可辩护的 cutover 决策还差一次真实的 iPad 会话、GPU/frame 遥测桥接、以及两组 stale 测试的同步。** 文档对"已实现"的总体描述基本可信，但对"测试全绿""cross-tick 未实现""RenderingCore 单失败"三处的表述需要按 §12 修正。

---

## 附：测试执行记录（本机实测）

| 命令（`--disable-sandbox`） | 结果 |
|---|---|
| `swift test --filter SurfaceSamplingV3FoundationTests` | 16/16 通过（含跨 tick sample 复用、same-block no-work、invalidation→full） |
| `swift test --filter "RegularExplicitSamplingV3Tests\|RegularTransitionTopologyV3Tests"` | 8/8 通过 |
| `swift test --filter "SpecialExplicitSurfaceRuntimeV3Tests\|ImplicitSurfaceStrategyV3Tests\|SurfaceSamplingV3CorpusTests\|SurfaceSamplingCutoverGateV3Tests"` | 18 测试，1 失败（Implicit 契约用例） |
| `swift test --filter "ImplicitThreeVariableV3Tests\|MixedExplicitSurfaceRuntimeV3Tests"` | 13/13 通过（sphere/cone 三变量语料） |
| `swift test`（EMathicaSamplingEngine 全量） | 516 tests / 87 suites，515 通过，1 失败 |
| `swift test --filter DisplayCubeMetalClippingV3Tests`（RenderingCore） | 2/2 通过（shader 编译 + resource identity） |
| `swift test --filter SurfaceRenderArtifactRenderingBridgeV3Tests`（RenderingBridge） | 1/1 通过 |
| `swift test`（EMathicaRenderingCore 全量） | 51 tests / 9 suites，5 失败（全部集中在 1 个 V2 stale 测试） |
| 带 sandbox 运行 | 失败：`sandbox-exec: Operation not permitted`（环境限制，非源码问题） |
| eMathica product（iOS scheme） | 本机无法编译（无 iOS 26.5 平台 / 无 macOS destination）——产品路径结论基于静态源码审计 |
