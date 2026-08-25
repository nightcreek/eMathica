# eMathica 3D Calculator 交互层架构审计（第一阶段：只读）

> 审计日期：2026-08-16
> 审计方式：只读源码审计（未修改任何代码）
> 范围：Surface Runtime V3 的 Preview/Settled 管线、交互调度、zoom 增量路径
> 目标：定位「预览延迟高」「zoom 无实时反馈」「preview 被主动跳过」的根因，并给出不触碰采样引擎的最小改造方案

---

## 0. 结论摘要

V3 引擎的数学正确性、缓存复用、原子发布契约均已成熟（与 `SurfaceSamplingV3ImplementationAudit.md` 结论一致）。
当前体验问题的**根因不在采样引擎，而在产品层的发布粒度与调度策略**：

| # | 根因 | 直接影响 | 证据 |
|---|---|---|---|
| R1 | 一次 Preview = 一次**完整原子 generation**，无硬性时间预算（`previewGenerationBudgetMilliseconds` 是死参数） | 首次出图 = 整块集采样 + 全 mesh 重建 + 全量上传 | `SurfaceRuntimeQualityV3.swift:26,51`；coordinator 中无任何引用 |
| R2 | 发布是**全有或全无**：整块集完成后才一次性 publish 到渲染器，生成过程中用户看不到任何东西 | 交互期间拖动无反馈 | `MixedExplicitSurfaceRuntimeV3.swift:268-414` |
| R3 | 每次 generation（含 delta）仍**全量重建所有 block 的 mesh fragment** + 全 mesh 校验 + 全量 GPU 上传；mesh fragment 无缓存 | delta 也不便宜，zoom 扩展区域无法快速出现 | `RegularAdaptiveMeshAssemblyV3.swift:23-43`；`lruInvariant=meshLRU NOT IMPLEMENTED` |
| R4 | 协调路径在 MainActor 上串行执行 lowering / CAS feature map / special request 解析 / trace | 每次 viewport 变化重复这些开销 | `SurfaceRuntimeV3ShadowCoordinator.swift:264-635` |
| R5 | 固定 150ms settled 延迟 + 16ms 合并窗口；连续 zoom 时中间 preview 全部被 supersede，**只有最终目标会显示** | zoom 过程画面冻结在旧 artifact | `SurfaceRuntimeV3ShadowCoordinator.swift:1444-1447, 146-148` |
| Z1 | tick scale 是 viewport range 的**阶梯函数**，微小 zoom 即可跨档；tick scale 属于 `SurfaceSamplingIdentityV3`，变化即**全量重生成** | zoom 触发整块集重建，已有区域也重采样/重建 | `MathematicalViewport3D.swift:27-41`；`SamplingTickScaleResolverV3.swift:44-48`；`DyadicSamplingFoundationV3.swift:107-142` |
| Z2 | preview/settled 的 profile 不同 → identity 不同 → **settled 恒为 FullGeneration**（新 runtime 空状态起步） | preview 出的图不能增量升级为 settled | `SurfaceGenerationCoordinatorV3.swift:243-249` |
| R6 | 隐式曲面 preview 太重（[-5,5]³ 下 1000 个 block × 64 采样/block ≈ 64k 求值），且 `ReuseFirstPreviewAdmissionPolicyV1` 在「旧 artifact 已覆盖 + 交互频率高」时 **skip preview** | 拖动无反馈（正是问题 3 的日志现象） | `SurfaceRuntimeV3ShadowCoordinator.swift:813-874, 778-812` |

**关键判断**：要实现 GeoGebra 3D 级体验，不需要重写 `Surface Sampling V3`，也不需要改变 block 语义。
需要的是三样东西，全部位于 coordinator / renderer 层：

1. **把「首次可见」从「完整 generation」里拆出来**（interactive preview layer）；
2. **让渲染器能按 block 渐进接收，而非整块原子替换**（progressive mesh rendering）；
3. **让 zoom 在同 tick scale 内走 delta、跨 tick scale 时保留旧图并后台粗图补位**（zoom incremental update）。

---

## 1. 现状：真实 Preview/Settled 调用链

```
Math Input / Zoom / 公式编辑
   │
   ▼
SpaceCanvasView
   ├─ onAppear / onChange(objects) / onChange(viewportState)   [SpaceCanvasView.swift:258-270]
   │    └─ beginRegionSampling(immediatePreview:)              [SpaceCanvasView.swift:595]
   │         └─ surfaceRuntimeV3Shadow.refresh(objects:displayViewport:qualityState:renderUpdate:)  [SurfaceRuntimeV3ShadowCoordinator.swift:169]
   │              │
   │              │  qualityState = (immediatePreview || isInteracting) ? .interactivePreview : .settled
   │              │
   │              ├─ explicit z=f(x,y)：refresh(object:...)     [L264-635]
   │              │    ├─ SamplingTickScaleResolverPolicyV1.resolve(axisTicks, .explicit)   [L304-305]
   │              │    ├─ SurfaceSamplingIdentityV3（含 tickScale + profile）→ 命中/重建 runtime  [L307-407]
   │              │    │    └─ tick scale 或 profile 变化 → 新 MixedExplicitSurfaceRuntimeV3（空状态）→ FULL
   │              │    ├─ entry.scheduler.submit() / acquire()（latest-wins + 16ms 窗口）   [L409-418]
   │              │    ├─ CAS feature map + special request 解析（MainActor）              [L423-496]
   │              │    └─ MixedExplicitSurfaceRuntimeV3.refresh(...)（actor，off-main）
   │              │         = 采样 added/全部 block → topology → makeFragments(全部 regular) → assemble(全部) → validate → publish  [L129-414]
   │              │
   │              ├─ implicit F(x,y,z)=0：refreshImplicit(...)  [L672-1222]
   │              │    ├─ CoverageDebt / CoveragePreviewPolicy(-1) / PreviewAdmissionPolicy  [L719-874]
   │              │    └─ block probe + MT meshing（1000 block 级重负载）
   │              │
   │              └─ renderUpdate?(.publish(artifact))  [L519 / L1077]
   │                   └─ SpaceCanvasView.applyV3ProductRenderUpdate → bridge → Mathematical3DView.update
   │                        └─ MathematicalMetalView(mathematicalView:) → MetalHost.setMathematicalView（全量重快照 + 可能全量上传）  [MathematicalMetalViewHost.swift:128-307]
   │
   └─ preview 完成后 150ms → scheduleSettledRefresh → refresh(qualityState:.settled)   [L1437-1457]
        └─ 新 profile("balanced") → 新 identity → 新 runtime → FULL generation（-3，采样复用但全量重建）
```

两阶段（preview `-2` / settled `-3`）**已经存在**，且采样复用（`canonicalSampleReuse`）确实有效。
问题在于两阶段的**发布方式**：都是「整块集采样完 → 全 mesh 重建 → 一次原子替换」。

---

## 2. Preview Pipeline 详细分析

### 2.1 质量状态机

`SurfaceRuntimeQualityStateV3` = `.interactivePreview | .settled | .highQuality`（`SurfaceRuntimeQualityV3.swift:7-13`）。
状态只在 coordinator 层存在，**不进入** `MathematicalEvaluationIdentityV3`（采样值可跨状态复用，这是对的）。

`InteractivePreviewPolicyV1` 默认参数（`SurfaceRuntimeQualityV3.swift:28-36`）：

| 参数 | 值 | 实际使用情况 |
|---|---|---|
| `previewBaseExponent` | `-2`（每 block 4×4=25 采样） | 用于 explicit preview runtime |
| `previewMaxRegularRefinement` | `1` | **未真正生效**（product 用 fixed-exponent init，fidelity estimator 未接入 product） |
| `settledDelayMilliseconds` | `150` | 用于 `scheduleSettledRefresh` |
| `previewCoalescingWindowMilliseconds` | `16` | 用于 `SurfaceGenerationSchedulerV3.acquire` 的 sleep |
| `previewGenerationBudgetMilliseconds` | `100` | **死参数**：全仓仅定义与 precondition，无任何消费点 |

### 2.2 Explicit Preview 流程

单次 `refresh(object:...)`（`SurfaceRuntimeV3ShadowCoordinator.swift:264-635`）：

1. lowering + 分类 + 依赖轴检查（z 之外直接 retire）。
2. `majorTickStep(xRange/yRange)` → `AxisTickContextV3` → `SamplingTickScaleResolverPolicyV1.resolve` → `SamplingTickScaleV3 = 2^floor(log2(step))`。
3. 构造 `SurfaceSamplingIdentityV3`（含 tick scale、profile id/version、strategy、featureMap 版本）。
   - **tick scale 变化、或 preview↔settled profile 变化 → `entries[objectID]` 被整体替换为新 runtime（空 active 状态）**。
4. `entry.scheduler.submit()`：latest-wins，`targetRevision+1`，取消在跑的 token；`acquire` 先 sleep 16ms。
5. MainActor 上：CAS feature map 分析 + 逐 block special request 解析。
6. `mixed.refresh`（actor）：`beginDelta`/`beginFull` → 采样 → topology → `makeFragments` → `assemble` → `validate` → `publish`（原子）。
7. 回 MainActor：`renderUpdate?(.publish(artifact))` → bridge → `Mathematical3DView.update` → MetalHost 全量重快照 + GPU 上传。

### 2.3 Implicit Preview 流程（含 admission skip）

`refreshImplicit`（`SurfaceRuntimeV3ShadowCoordinator.swift:672-1222`）：

- **负载量级**：显式是 2D block（[-5,5] 下 100 个）；隐式是 3D block（[-5,5]³ 下 **1000 个**）。
  preview `-2` 每 block 4³=64 采样 → **64k 求值**；settled `-3` → 8³=512 → **512k 求值**。这是 implicit preview 慢的数学原因。
- **coverage-debt 机制**：`CoverageDebtV3` + `CoveragePreviewPolicyV1`（最粗 `-1` lattice）+ 缺失区域补齐。
- **admission skip（问题 3 的直接来源）**：`ReuseFirstPreviewAdmissionPolicyV1`（`SurfaceRuntimeQualityV3.swift:196-221`）：
  当「已有可用 artifact 且 requested 区域已 fully covered 且 最近 preview 耗时 ≥ 100ms 且 交互间隔 < preview 耗时」→ `skippedNotUseful`，**本次 preview 直接不生成**（`SurfaceRuntimeV3ShadowCoordinator.swift:828-873`）。
  日志即 `[SurfaceV3Preview] disposition=skippedNotUseful ... skipReason=fidelityPreviewTooSlow`。
  设计意图（reuse-first）是合理的，但后果是：**旧 artifact 虽然覆盖了区域，却是旧数学目标/旧精度的图**，用户拖动（zoom/pan）时画面完全不动。
- explicit 路径**没有** admission 策略 → 每次都会生成，但**没有任何中途显示**。

### 2.4 调度与合并

`SurfaceGenerationSchedulerV3`（`SurfaceGenerationSchedulingV3.swift:102-213`）是**每 surface 串行 latest-wins**：
- `submit`：targetRevision+1、cancel 在跑 token。
- `acquire`：先 sleep 合并窗口（16ms），再校验 latest-wins。
- 只有**最新 ticket** 能真正执行，中间全部被 supersede。
- 问题：`refresh(objects:...)`（L169-262）创建的新 `refreshTask` **不会 cancel 旧的 `refreshTask`**。旧 task 的 group 子任务仍会在 MainActor 上继续跑（虽然最后因 generation 不匹配而丢弃），并且会再次 `scheduler.submit()`，与新的 ticket 竞争 —— 造成无效的提交/回退轮次。

---

## 3. Preview Latency 高的根因

### R1 —— Preview 没有时间预算，只有「完整 generation」

`previewGenerationBudgetMilliseconds = 100` 从定义到使用全部缺失。preview 的实际代价 = 一次完整 generation：

- 显式：100 block × 25 采样 + 100 fragment 重建 + 全 mesh assemble/validate + 全量 GPU 上传。
- 隐式：1000 block × 64 采样（4³）+ probe + MT meshing。

「100ms 内出图」目前只是**设计意图**，不是可执行约束。没有任何代码在 100ms 处截断、降级或提前发布。

### R2 —— 全有或全无的原子发布，生成期间零可见反馈

`MixedExplicitSurfaceRuntimeV3.refresh`（`L129-414`）与 `ImplicitSurfaceRuntimeV3` 都是：
采样全部 block → 组装完整 mesh → `publish` 一个 `SurfaceRenderArtifactV3` → coordinator 一次 `renderUpdate?(.publish)`。
`publish` 契约还要求 `artifact.activeBlocks == request.targetBlocks`（`SurfaceGenerationCoordinatorV3.swift:289`），结构上就不允许部分发布。

**没有任何机制把「已完成 block」的中间结果给到渲染器。** 用户看到的画面 = 上一代 artifact 直到整代完成。

### R3 —— delta 也做全量 mesh 工作（无 mesh fragment 缓存）

`generation.kind == .delta` 时，**采样**确实只做 added blocks（`MixedExplicitSurfaceRuntimeV3.swift:199`），但：
- `RegularAdaptiveMeshAssemblerV3.makeFragments(samples: candidateRegular)`（`RegularAdaptiveMeshAssemblyV3.swift:23-43`）对**全部 regular block** 重建 fragment；
- `TopologyMeshAssemblerV3().assemble` 对**全部 fragment** 合并；
- `SurfaceTopologyValidatorV3.validate` 对**整个 mesh** 校验（O(E×V) 的 geometric T-junction audit 需显式 work budget 才能跑，见 `MixedExplicitSurfaceRuntimeV3.swift:714-725`）；
- Metal host 全量重快照 + 上传。
- `lruInvariant` 显式记录 `meshLRU=NOT IMPLEMENTED`（`SurfaceRuntimeV3ShadowCoordinator.swift:576-582`）。

所以 zoom 扩展哪怕只新增少量 block，也要等整块集的 mesh 重建 + 上传完成才更新。

### R4 —— MainActor 协调开销

每次 refresh（每次 viewport 变化）对每个 surface 都在 MainActor 上执行：lowering、分类、feature map 分析、逐 block special 解析、trace 记录。
DEBUG 默认开启 V3 trace（`SpaceRuntimeConfiguration.surfaceV3TraceEnabled`），大量 `print` 与 `MathematicalRenderingDiagnostics` 日志叠加。低端设备上这些不是主因，但属于可避免的串行开销。

### R5 —— 固定延迟叠加

- 每次 `refresh` 的 `acquire` 都 sleep 16ms（合并窗口），即使没有竞争。
- preview 完成后 150ms 才启动 settled。
- V2/legacy 路径另有 350ms（preview→interactive）+ 1s（interactive→settled）固定 sleep（`SpaceCanvasView.swift:698,722`）。

### R6 —— 隐式 preview 太重 + admission 主动跳过

见 §2.3。64k~512k 求值 + admission skip 的组合 = 交互期完全没有新帧。

---

## 4. Zoom 无实时反馈的根因

### Z1 —— tick scale 阶梯跳变 = identity 变化 = 全量重生成

zoom → `viewportState` → `displayViewport` → `majorTickStep(for:)`（`MathematicalViewport3D.swift:27-41`）是 **1→2→5→10 的阶梯函数**：

| range | span | majorTickStep | tick scale `2^floor(log2(step))` |
|---|---|---|---|
| [-5,5] | 10 | 1 | 1 |
| [-8,8] | 16 | 2 | 2 |
| [-20,20] | 40 | 5 | 4 |

`SamplingTickScaleResolverPolicyV1.resolve` = `2^floor(log2(anchor))`（`SamplingTickScaleResolverV3.swift:44-48`）。
而 tick scale 在 `SurfaceSamplingIdentityV3` 里（`DyadicSamplingFoundationV3.swift:107-142`），
`beginDelta` 只在 `activeArtifact.identity == identity` 时才允许 delta（`SurfaceGenerationCoordinatorV3.swift:243-249`）→
**tick scale 一变化 = FULL generation**，整个 block 集按新格子重建（旧 scale 的采样虽因 `MathematicalEvaluationIdentityV3` 共享而部分命中，但 mesh/topology/scheduling 全部重启）。
连续缩放手势中，`majorTickStep` 在档位边界来回横跳 → 反复 full regen。

### Z2 —— latest-wins 丢弃中间结果，画面停在旧 artifact

连续 zoom 时每个 viewport 变化都触发 `refresh` → 新 ticket supersede 旧 ticket（且旧 task 不取消、还会再抢一次）→
**只有手势结束后最后一个目标会完成并发布**；过程中 GPU 上始终是手势前的旧 artifact。
这正是「拖动没有反馈」的最直接体感来源，与 R2 是同一个根因的两面。

### Z3 —— 无缩放方向的「已有区域保留」机制

- 同 tick scale 放大/缩小：应只处理新增 block（delta），但 delta 仍全量重建 mesh（R3）。
- 跨 tick scale：旧 artifact（旧格子）无法与新格子共存，也没有「旧图保持显示、新图后台生成」的两层机制（`CoveragePreviewPolicyV1` 目前只用于 implicit 的 coverage 补齐）。

---

## 5. 约束边界（本次改造不得触碰）

- ❌ 不重写 `Surface Sampling V3`（`EMathicaSamplingEngine/V3/*` 的采样/网格/拓扑语义）。
- ❌ 不删除 block-based sampling / 不引入 block 内局部细分。
- ❌ 不改变数学语义、不改变 `DyadicSampleKeyV3`/`MathematicalEvaluationIdentityV3` 的 cache 身份。
- ❌ 不破坏 `SurfaceGenerationCoordinatorV3` 的原子发布与 `SharedBoundaryTopologyStoreV3` 的 ownership 契约。
- ❌ 不引入第三方图形框架。
- ✅ 允许：coordinator 层的调度/准入策略、renderer 层的呈现粒度、`SurfaceRenderArtifactRenderingBridgeV3` 之后的消费方式。

改造落点全部在：`eMathica/.../Space/Services/SurfaceRuntimeV3ShadowCoordinator.swift`、
`SpaceCanvasView.swift`、`EMathicaSurfaceRenderingBridge`、`MathematicalMetalViewHost`。

---

## 6. 最小改造方案（分三阶段，均不动采样引擎）

### Phase A —— 调度与准入修正（纯 coordinator / view 层，改动最小）

目标：消除「白等」「被 skip」「固定延迟」这三类体感问题，不改任何采样语义。

| 项 | 改动 | 落点 | 风险 |
|---|---|---|---|
| A1 | settled 不再用固定 150ms 计时器，改为**手势结束（`endInteractionIfNeeded`）驱动**；preview artifact 一直保持可见直到 settled 替换 | `scheduleSettledRefresh` 逻辑移入 `SpaceCanvasView.endInteractionIfNeeded` 回调 | 低 |
| A2 | `refresh()` 新 task 到来时**取消旧 `refreshTask`**（避免旧 task 子任务再次 submit 抢占新 ticket 的无效回退） | `SurfaceRuntimeV3ShadowCoordinator.refresh` L223 | 低 |
| A3 | 让 `previewGenerationBudgetMilliseconds` 真正生效：作为「coarse 就发布」信号——interactive 阶段 preview 用时超预算时，本次结果仍发布（已有逻辑），但不再被 150ms/16ms 等固定延迟追加拖慢；语义从「跳过」改为「降级」 | `SurfaceRuntimeV3ShadowCoordinator` | 低 |
| A4 | **禁用/反转 admission skip**：`ReuseFirstPreviewAdmissionPolicyV1` 只在「旧 artifact 的数学目标与请求完全一致且请求区域 fully covered」时允许 skip；否则（区域未覆盖 / 数学目标变了）**立即生成**（implicit 用 `coverage-preview`(-1) 粗图，不用普通 preview） | `refreshImplicit` L813-874 | 中：隐式交互期 CPU 增加，但换来回显 |
| A5 | `acquire` 的 16ms sleep 在 product 路径置 0（`previewCoalescingWindowMilliseconds = 0`），合并依赖 latest-wins 即可，不再每代 sleep | `InteractivePreviewPolicyV1` 参数 / `previewCoalescingPolicy()` | 低 |

Phase A 预期：输入后 preview 尽快出图、拖动不再被 skip、settled 在真正空闲时才跑。

### Phase B —— 渐进发布层（additive，渲染器层）

目标：让「生成过程中能看到东西」成为可能（问题 1 与 2 的核心）。

核心思路：**不改变引擎的原子 publish**，但在引擎的 block 遍历处增加一个可选的、非权威的 progress 回调，
渲染器侧把「已完成 block 的粗粒度 fragment」即时显示为 preview shell；authoritative artifact 发布时整体替换。

| 项 | 改动 | 落点 | 风险 |
|---|---|---|---|
| B1 | `MixedExplicitSurfaceRuntimeV3.refresh` / `ImplicitSurfaceRuntimeV3.refresh` 增加可选 `onBlockComplete: ((SamplingBlockIDV3, TopologyMeshFragmentV3) -> Void)?`，在每个 block 采样+mesh 完成后回调（纯通知，不参与 generation identity / 不写 store / 不影响 publish 契约） | `EMathicaSamplingEngine/V3/*RuntimeV3.swift`（仅加参数与一行回调，语义不变） | 中：属于引擎文件修改，但**只加可选闭包**，默认 nil 时行为完全不变 |
| B2 | coordinator 把 B1 的 progress 转发给 renderer writer：`SurfaceV3ProductRenderUpdate` 增加 `.previewBlock(block, fragment)`（带 preview objectID 前缀 `preview:<object>:<block>`），publish 时 `.publish` 一次性移除所有 preview shell 并写入完整 artifact | `SurfaceRuntimeV3ShadowCoordinator` + `SurfaceRenderArtifactRenderingBridgeV3` | 中 |
| B3 | `MathematicalMetalViewHost` 支持按 preview objectID 增量 upload（现有 `update(sample:)` 已是按 objectID 增量替换，可直接复用；只需在 `applyV3ProductRenderUpdate` 里按 block 粒度构造 `MathematicalRenderPrimitive`） | `SpaceCanvasView.applyV3ProductRenderUpdate` + bridge | 低-中 |

- **为什么安全**：B1 的回调不进入 generation/topology/store 生命周期；preview shell 是渲染层临时对象，authoritative 发布路径不变；约束「不破坏 cache 与 representation 生命周期」满足。
- **为什么是「最小」**：不需要 fragment LRU、不需要 per-block GPU 资源管理、不需要新框架；每 block 的 `TopologyMeshFragmentV3` 本身就自带 block 级拓扑，是天然的渐进单位。

### Phase C —— Zoom 增量（coordinator 层）

目标：让 zoom 在同 scale 内走真实 delta 并渐进显示，跨 scale 时保留旧图、后台粗图补位。

| 项 | 改动 | 落点 | 风险 |
|---|---|---|---|
| C1 | **tick scale 滞回**：coordinator 保留上一 `SamplingTickScaleV3`，仅当新 anchor 相对旧 scale 稳定越档（如新 anchor ≥ 2× 或 ≤ 0.5× 旧档值）才切换。不修改 `SamplingTickScaleResolverPolicyV1`（引擎不变），在 coordinator 决策层加滞回 | `SurfaceRuntimeV3ShadowCoordinator`（tick 解析处 L304/L682） | 中：档位切换时机需设备验证 |
| C2 | 同 scale zoom：已自动是 delta（`beginDelta`），配合 Phase B 的 progress，新增区域按 block 渐进出现；不再全量重建（mesh fragment 缓存可作为后续增强，本轮不做） | 复用 B1/B2 | 低 |
| C3 | 跨 scale zoom：把 `CoveragePreviewPolicyV1`（-1 粗图）从 implicit 推广到 explicit——新 scale 目标以 coverage-preview 后台生成并保留旧 artifact 可见，替换只在粗图 validated 后发生 | `refresh(object:...)` 参照 `refreshImplicit` 的 coverage 逻辑 | 中 |

---

## 7. 度量与验收（沿用既有 trace，不新增遥测系统）

| 指标 | 来源 category | 通过标准 |
|---|---|---|
| 输入→首次 preview 发布 | `progressiveLatency`（`latestInputToPreviewPublishMs`） | < 100ms（显式）；implicit < 300ms 或先出 coverage 粗图 |
| 交互期不再 skip | `previewAdmission`（`previewDisposition`） | 区域未覆盖或目标变化时无 `skippedNotUseful` |
| zoom 增量 | `generationPlan`（`generationType=delta`）/ `samplingContext` | 同 scale zoom 全部为 delta，无意外 full |
| preview→settled 采样复用 | `progressiveReuse`（`previewToSettledSampleReuseRate`） | 保持现有高复用率（回归） |
| 画面不冻结 | `generationLifecycle` / `SurfaceV3Implicit`（`timeToFirstNewCoverageMs`） | 手势中新增区域按 block 渐进出现 |
| tick 稳定性 | `tickScaleInvariant` / `samplingContext` | 连续 zoom 不跨档时不出现 `samplingTickScaleChanged` |

回归底线：`EMathicaSamplingEngine` 全量测试 516 项中除既有 1 个 stale 失败外不得新增失败；`EMathicaSurfaceRenderingBridge` 45/45；V2/legacy 路径行为不变。

---

## 8. 明确不做的事（本轮/本方案）

- ❌ 不实现 mesh fragment LRU（留作后续；返回区域复用收益另议）。
- ❌ 不把 `RegularExplicitFidelityEstimatorV3` 的 adaptive 接进 product（独立计划项，且会推迟首图）。
- ❌ 不改 `SurfaceSamplingIdentityV3` 结构、不改 `DyadicSampleKeyV3` 身份、不改 profile 语义。
- ❌ 不新增 per-block GPU 资源生命周期（Phase B 的 preview shell 用临时 objectID + 现有 `update(sample:)` 即可）。

---

## 附录：证据索引

| 现象 | 源码证据 |
|---|---|
| preview 无时间预算 | `SurfaceRuntimeQualityV3.swift:26,36,51`（仅定义）；coordinator 无消费点 |
| 原子发布 / 无中途反馈 | `MixedExplicitSurfaceRuntimeV3.swift:268-414`；`SurfaceGenerationCoordinatorV3.swift:289`（`activeBlocks == targetBlocks`） |
| delta 仍全量 mesh 工作 | `RegularAdaptiveMeshAssemblyV3.swift:23-43`；`SurfaceRuntimeV3ShadowCoordinator.swift:576-582`（`meshLRU NOT IMPLEMENTED`） |
| tick scale 阶梯 + identity 变化→full | `MathematicalViewport3D.swift:27-41`；`SamplingTickScaleResolverV3.swift:44-48`；`SurfaceGenerationCoordinatorV3.swift:243-249`；`DyadicSamplingFoundationV3.swift:107-142` |
| settled 恒为 full（profile 变化） | `SurfaceRuntimeQualityV3.swift:54-67`；`SurfaceGenerationCoordinatorV3.swift:243-249` |
| 固定延迟 | `SurfaceRuntimeV3ShadowCoordinator.swift:1444-1447`（150ms）、`SurfaceGenerationSchedulingV3.swift:146-148`（16ms）、`SpaceCanvasView.swift:698,722`（350ms/1s） |
| admission skip | `SurfaceRuntimeQualityV3.swift:196-221`（策略）；`SurfaceRuntimeV3ShadowCoordinator.swift:828-873`（skip 分支）、`778-812`（reuse 分支） |
| implicit 负载量级 | `SurfaceRuntimeV3ShadowCoordinator.swift:1000-1031`（逐 block probe）；3D block 结构 `DyadicSamplingFoundationV3.swift:183-206` |
| refreshTask 未取消 | `SurfaceRuntimeV3ShadowCoordinator.swift:223`（`refreshTask = Task{...}` 无先 cancel） |
| 渲染器全量重快照 | `MathematicalMetalViewHost.swift:128-307`（`setMathematicalView`） |

---

*本审计未修改任何代码。下一步（Phase 2）建议按 §6 的 Phase A → B → C 顺序实施，每阶段独立验证 §7 指标。*
