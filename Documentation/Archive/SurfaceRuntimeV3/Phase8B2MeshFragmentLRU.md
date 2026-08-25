# Phase 8B-2 — Mesh Fragment LRU

## 1. 当前 Mesh Fragment 生命周期（Phase 1 审计）

### 创建入口

`TopologyMeshFragmentV3` 的唯一 Regular 创建路径：

```
Sample lookup (DyadicSampleStoreV3)
        ↓
Topology build (publishTopology: canonical vertices / edges / profiles)
        ↓
RegularAdaptiveMeshAssemblerV3.makeFragments
        ↓
CanonicalMeshFragmentV3 → TopologyMeshFragmentV3(regularFragment:)
```

- Regular：`MixedExplicitSurfaceRuntimeV3.refresh` → `RegularAdaptiveMeshAssemblerV3().makeFragments(samples:)` → `map(TopologyMeshFragmentV3.init(regularFragment:))`
- Special：`meshSpecial` → `SpecialExplicitTopologyMesherV3` / `DomainBoundaryPolygonMesherV3`

### 生命周期（修改前）

```
created → assembled (TopologyMeshAssemblerV3.assemble)
        → published (SurfaceRenderArtifactV3)
        → discard（下一次 generation 全量重建，retained block 也重建）
```

审计结论：**retained block 的 fragment 每次 delta generation 都重新构造**——即使 block 数学身份、采样、邻居完全未变。这正是本阶段消除的浪费。

## 2. Cache Key 设计（Phase 2）

新增 [MeshFragmentCacheKeyV3.swift](EMathicaSamplingEngine/Sources/EMathicaSamplingEngine/V3/MeshFragmentCacheKeyV3.swift)：

| 字段 | 说明 |
| --- | --- |
| `surfaceID` | `GeometryObjectID` |
| `block` | `SamplingBlockIDV3`（含 tick scale 与块坐标） |
| `mathematicalIdentity` | `SurfaceSamplingIdentityV3.mathematicalEvaluationIdentity` |
| `samplingTickScale` | 采样 tick 尺度 |
| `strategyVersion` / `featureMapVersion` | 采样策略语义 |
| `samplingExponent` | 整块 lattice 分辨率（决定三角化） |
| `finerNeighborExponents` | 4 邻域中**严格更细** block 的 exponent（仅它们改变 adaptive fan） |
| `topologyVersion` | 默认 `"canonical-topology-v1"`，契约变更时 bump |

**显式排除**：camera、viewport、frame index、quality state、`profileIdentifier`/`profileVersion`（preview 与 settled 共享 canonical lattice，必须复用同一 fragment；8B-1 已证明两代 lattice 对齐）。

`finerNeighborExponents` 只捕获严格更细邻域：等密度邻域的增删（平移/缩放时大量发生）**不改变 key**，否则 pan/zoom 会无效化全部 retained fragment。

## 3. LRU 实现位置（Phase 3）

- [MeshFragmentLRUCacheV3.swift](EMathicaSamplingEngine/Sources/EMathicaSamplingEngine/V3/MeshFragmentLRUCacheV3.swift)（新增）：`actor`，线程安全；`lookup`（命中刷新 `lastAccess`）/ `insert` / `removeAll` / `metrics`；**bounded + deterministic LRU**（oldest `lastAccess` 逐出，与 `DyadicSampleStoreV3` 同策略）。
- [RegularAdaptiveMeshAssemblyV3.swift](EMathicaSamplingEngine/Sources/EMathicaSamplingEngine/V3/RegularAdaptiveMeshAssemblyV3.swift)（新增 API）：`makeFragments(for: samples:)` 子集构建（cache-miss 路径，用 full sample 集作邻域上下文保证 fan 正确）；`finerNeighborExponents(of:than:in:)`。
- [MixedExplicitSurfaceRuntimeV3.swift](EMathicaSamplingEngine/Sources/EMathicaSamplingEngine/V3/MixedExplicitSurfaceRuntimeV3.swift)：`meshFragmentCache` 属性 + `buildTopologyRegularFragments` 集成点；`meshFragmentCacheMetrics()` 只读访问器。
- [SpaceRuntimeConfiguration.swift](eMathica/CalculatorModules/Space/Services/SpaceRuntimeConfiguration.swift)：`meshFragmentCacheCapacity`——显式 env `EMATHICA_SURFACE_MESH_FRAGMENT_CACHE_CAPACITY` 优先；无显式时 **DEBUG 64 / Release 512**。
- [SurfaceRuntimeV3ShadowCoordinator.swift](eMathica/CalculatorModules/Space/Services/SurfaceRuntimeV3ShadowCoordinator.swift)：runtime 创建时注入 cache。

### 集成后的生成流程（Phase 4）

```
Sample lookup
        ↓
MeshFragmentCache.lookup(key)
    hit → reuse fragment（不 rebuild）
    miss → RegularAdaptiveMeshAssemblerV3.makeFragments(for: misses)
         → TopologyMeshFragmentV3(regularFragment:)
         → cache.insert
```

无 cache（`nil`）时行为与原全量构建逐字节一致。

## 4. hit/miss Trace（Phase 5）

新增 `category=meshFragmentReuse`，每个请求的 Regular block 一条：

```
category=meshFragmentReuse
surfaceID=47000000-…-4700
block=twoD(scale: …, x: 0, y: 1)
cacheHit=true
cacheMiss=false
fragmentVertices=81
fragmentTriangles=128
cacheSize=9
evictionCount=0
```

## 5. 验证结果（Phase 6）

新增 [MeshFragmentLRUCacheV3Tests.swift](EMathicaSamplingEngine/Tests/EMathicaSamplingEngineTests/V3/MeshFragmentLRUCacheV3Tests.swift)（8 项，全通过）：

| Case | 场景 | 结果 |
| --- | --- | --- |
| Key | profile 变化（preview/settled）key 相等；exponent/tickScale/更细邻居变化 key 不等 | pass |
| LRU | capacity=2，insert a/b，lookup a，insert c → 逐出 b；`evictionCount=1` | pass |
| Case A | 首载 3×3 全 miss（9）；settled 同集 no-work reuse 返回同一 artifact；扩展覆盖 9 hit + 3 miss | pass |
| Case B | zoom [-2,2]→[-3,3]：retained 16 hit + 外环 20 miss；返回 [-2,2]：**16 hit + 0 miss，返回 generation reuseRate=1.0，artifact 与首次逐字节相等** | pass |
| Case C | 平移 0…3 → 1…4：6 shared hit + 3 新增 miss | pass |
| Case D | 跨 tick scale 独立 cache：粗尺度 2×2 全 miss，无跨尺度复用 | pass |
| 不变性 | cached build 与 uncached build `vertices`/`triangles` 完全一致 | pass |

指标：`meshFragmentCacheMetrics()` 提供 `entryCount / hitCount / missCount / evictionCount / reuseRate`。zoom 返回 generation 的 `meshFragmentReuseRate = 1.0`（>80% 目标达成）。

## 6. Memory Limit

- 每 surface runtime 一个 `MeshFragmentLRUCacheV3`，capacity：DEBUG 64 / Release 512（`EMATHICA_SURFACE_MESH_FRAGMENT_CACHE_CAPACITY` 可覆盖）。
- 每条 entry 持有单个 `TopologyMeshFragmentV3`（per-block 顶点/索引，~81 vertices + 128 triangles @ exponent -3），512 上限 ≈ 数千 KB 级，有界。
- `TopologyMeshFragmentV3` 不含渲染 buffer，生命周期不跨 camera/frame。

## 7. 是否改变 Geometry Behavior

**否**。

- 未修改 sampling identity、`DyadicSampleStoreV3`、topology contract、triangle 生成规则、renderer。
- cache 只做「命中则复用已构造 fragment」，miss 路径走与原 `makeFragments(samples:)` 完全相同的 assembler 代码；`finerNeighborExponents` 与 assembler 的 fan 判定共用同一 `finerNeighbor` 规则。
- 缓存键明确为**数学 block identity**，不是 viewport cache：缩放/平移不会污染、不会内存爆炸，为 8B-3 Cross Tick Canonical Reuse 与 8B-4 Oscillation-aware Refinement 保留可演进基础。

## Regression

- `EMathicaSamplingEngine`：**530 tests / 87 suites** 通过（含新增 8 项）
- `EMathicaRenderingCore`：70 tests / 13 suites 通过
- `EMathicaSurfaceRenderingBridge`：47 tests / 12 suites 通过
- app 层 `SpaceRuntimeConfiguration` / `SurfaceRuntimeV3ShadowCoordinator`：`swiftc -parse` 通过（沙箱环境无法 xcodebuild）

无 topology change、triangle count change、artifact mismatch。

## 最终状态

V3 Runtime 从「Sample cache」升级为「Sample cache + Geometry cache」：

```
Sample cache（DyadicSampleStoreV3，跨 preview/settled 复用求值）
+
Geometry cache（MeshFragmentLRUCacheV3，跨 generation/zoom 复用 fragment）
```

减少 settled publish 与 viewport 回退时的重复 mesh 构造、vertex/index rebuild 与 assembly 工作。
