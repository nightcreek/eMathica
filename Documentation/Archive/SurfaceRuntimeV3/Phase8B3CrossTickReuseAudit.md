# Phase 8B-3.0 — Cross Tick Canonical Reuse Audit（No Behavior Change）

## 结论摘要

- **sample 跨 tick reuse 已经在结构中可用**：`DyadicCoordinateV3` 归一化 + `DyadicSampleKeyV3` 只含 `mathematicalIdentity`（不含 tick scale）+ 共享 `DyadicSampleStoreV3` → 同一数学点在任意 tick scale 下 key 相同，coarse 网格点集是 fine 网格点集的子集 → coarse-after-fine 完全命中。
- **mesh 跨 tick reuse 当前不可行（verbatim）**：`MeshFragmentCacheKeyV3` 含 `samplingTickScale` 与 `block`（block 自带 scale），且不同 scale 的 block 平铺与每块 vertex lattice 不同。
- **推荐进入 8B-3.1 实施 sample 层面的显式跨 tick 复用；mesh 层面仅可做 canonical 化设计（fan 模板 scale 无关），不做 verbatim 复用。**

## 1. 当前 Tick Identity 设计（Phase 1）

### Identity Boundary

tick scale 参与位置：

| 身份 | 是否含 tick scale | 说明 |
| --- | --- | --- |
| `DyadicSampleKeyV3` | **否** | `mathematicalIdentity + [DyadicCoordinateV3]`；坐标**归一化**（`numerator/exponent` 约分到最简 dyadic），同一实数点任意 scale 表示同一 key |
| `SamplingBlockIDV3` | **是** | `twoD(scale, x, y)`，坐标为 **scale 相对整数**；同一世界区域在不同 scale 下是不同 block ID |
| `MeshFragmentCacheKeyV3` | **是** | 含 `samplingTickScale` 与 `block`（scale 出现两次） |
| `mathematicalEvaluationIdentity` | **否** | `sourceObjectID + sourceRevision + environmentRevision`，纯数学语义 |

### 为什么当前阻止跨 tick reuse

- **sample 层**：`DyadicSampleStoreV3` 按 `mathematicalIdentity` 共享（[SurfaceRuntimeV3ShadowCoordinator.swift](eMathica/CalculatorModules/Space/Services/SurfaceRuntimeV3ShadowCoordinator.swift#L491-L497)），tick scale 变化不改变 key → **sample 未被阻止**（已被既有测试 `compatibleTickRepresentationsHaveOneSampleKey` 证明）。
- **runtime / mesh 层**：runtime entry 按完整 identity（含 tick scale）重建 → 新 runtime + **新空 MeshFragmentLRUCacheV3**；block ID 是 scale 相对整数 → 同区域跨 scale 无法对齐 block → **mesh 被阻止**。
- 产品侧 `ReuseFirstPreviewAdmissionPolicyV1.samplingTickCompatible=false` 强制 tick 变化后重新生成（zoom 需要新反馈），此策略与跨 tick 缓存复用**不冲突**：生成仍会发生，只是复用已有 canonical sample。

## 2. Dyadic Lattice 数学关系（Phase 2）

固定 `samplingExponent = k`，scale `s` 的绝对 lattice spacing：`h = 2^(s.dyadicExponent + k)`。

- 相邻 dyadic scale：`h_coarse = 2^Δ · h_fine`（Δ = 整数）。
- **coarse lattice ⊂ fine lattice**：coarse 点 `j·h_c = (j·2^Δ)·h_f` 恒在 fine 格点上。
- **整数倍映射**：coarse 格点索引 `j` ↔ fine 格点索引 `j·2^Δ`；`DyadicCoordinateV3` 归一化使两表示产生**相同 key**。

### Lattice Relationship Matrix（k = -3，scale 1/2/4）

| 方向 | spacing | factor | 子集 | 每 target block 结构重叠点数 |
| --- | --- | --- | --- | --- |
| 1 → 2（fine→coarse） | 0.125 → 0.25 | 2 | coarse ⊂ fine | (8+1)² = 81（全重叠） |
| 2 → 1（coarse→fine） | 0.25 → 0.125 | 2 | 非子集 | (8/2+1)² = 25 |
| 1 → 4 | 0.125 → 0.5 | 4 | coarse ⊂ fine | 81 |
| 4 → 1 | 0.5 → 0.125 | 4 | 非子集 | (8/4+1)² = 9 |
| 1 → 1 | — | 1 | 相同 | 81 |

注：`(8+1)²=81` 是 exponent -3 时每 block 的 lattice 点数（resolution 8 → 9×9）。

## 3. Sample Reuse 可行性（Phase 3）

### Safe reuse（结构上全部满足）

- **same mathematical identity**：同 surface 对象仅 tick scale 变化时，`sourceObjectID/sourceRevision/environmentRevision` 不变 ✓
- **same coordinate**：`DyadicCoordinateV3` 归一化 → 同实数点同 key ✓
- **same function domain / evaluation semantics**：同一 `ExplicitSurfaceEvaluator` ✓

**经验证据**（[CrossTickReuseAuditV3Tests.swift](EMathicaSamplingEngine/Tests/EMathicaSamplingEngineTests/V3/CrossTickReuseAuditV3Tests.swift)，z=x²+y² / z=sin(x·y) / z=1/(x²+y²+1) × scale1→scale2）：

- **coarse-after-fine**：coarse block 81 个 lattice 点全部命中，`miss delta = 0`，`hit delta = 81`。
- **fine-after-coarse**：100 次跨 tick 结构命中（25/block）+ 16 次 fine pass 内相邻块共享边界 key 命中 = 116 hit / 208 miss，与「顺序 canonical store」模型逐位一致。
- **同坐标跨 scale 同 key**（既有 `compatibleTickRepresentationsHaveOneSampleKey`）：T=1/k=-4、T=0.5/k=-3、T=2/k=-5 产生 1 个 key。

### Unsafe reuse（必须隔离）

- `sourceRevision` 变化（表达式编辑）→ 新 `mathematicalEvaluationIdentity` → 同坐标重新求值（隔离测试通过）。
- `environmentRevision` / `sourceObjectID` 变化同理。
- fine-after-coarse：只有 coarse 子集可复用，其余必须新求值（正确行为，非 bug）。

## 4. Mesh Reuse 可行性（Phase 4）

### MeshFragmentCacheKeyV3 字段分析

| 字段 | 必须保留 | 未来可 canonical 化 |
| --- | --- | --- |
| `surfaceID` | ✓ | — |
| `block` | ✓（现为 scale 相对整数） | 改为 canonical 角点身份后可跨 scale 对齐 |
| `mathematicalIdentity` | ✓ | — |
| `samplingTickScale` | ✓（当前必须） | 与 block canonical 化联动后可去掉 |
| `samplingExponent` | ✓（每块 lattice 分辨率） | — |
| `finerNeighborExponents` | ✓ | 已是相对关系，scale 无关 |

### 关键结论：adaptive fan 依赖什么？

- `RegularAdaptiveMeshAssemblerV3.finerNeighbor` 的判定只比较 **neighbor exponent 关系**（`candidate.samplingExponent < sample.samplingExponent`、resolution 整除、ratio 为 2 的幂）——**与绝对 tick scale 无关**。
- 验证：相同相对配置（自身 -3、邻域 -4）在 scale 1 与 scale 2 下 `finerNeighborExponents` 输出相同 `[-4]`。
- 但 fan 的**具体顶点消费**来自同 scale 邻域的 canonical vertices → fan 模板 scale 无关，concrete fragment 不是。

### Cross Tick Mesh Reuse Boundary

- **verbatim fragment 复用：不安全**。不同 scale 下 block 平铺不同、每块 vertex lattice 不同（spacing 0.125 vs 0.25），几何不恒等；coarse 块覆盖 f×f 个 fine 块，无法用任一 fine fragment 替换。
- 已存在的**部分安全复用**：`SharedBoundaryTopologyStoreV3` 按 canonical 坐标注册顶点/边/profile，跨 scale 同世界坐标的 canonical 顶点天然共享（mesh 组装的 boundary scaffold 层）。
- 未来 8B-3.1 若要 mesh 复用，方向是 **canonical 化**（canonical 角点 block 身份 + 绝对 spacing 归一化），而不是把现有 fragment 直接换 key。

## 5. 风险分析

| 风险 | 等级 | 说明与缓解 |
| --- | --- | --- |
| coarse-after-fine 依赖「fine 已覆盖该区域」 | 低 | 结构上所有 coarse 点都是 dyadic 点且可被 fine 覆盖；未覆盖区域自然 miss |
| `sampleStores` 100k LRU 逐出导致跨 tick 命中下降 | 中 | 深度 zoom 往返可能逐出旧 fine sample；容量可配置，需 8B-3.1 评估 |
| 把 mesh cache 做成 viewport cache（8B-2 边界） | 高（若误做） | 本审计结论坚持数学 block identity 方向；不做 viewport→mesh |
| fine-after-coarse 被误判为可全复用 | 中 | 明确只复用 coarse 子集；`mathematicalIdentity` 变化必须隔离（已测） |
| `samplingExponent` 变化（preview -2/-3、settled -3）与 tick 变化叠加 | 中 | 两者独立进入 key；若未来 canonical 化需同时归一化 exponent 与 scale |
| 设备真机 trace 未跑 | 低 | `crossTickReuseAudit` trace 已接入 coordinator 的 tick scale 变更分支，待下个构建采集 |

## 6. 是否推荐进入 Phase 8B-3.1

**推荐（有条件）。**

- **sample 层**：立即实施低风险 —— 复用已有共享 store 机制，显式跨 tick 复用几乎零成本；8B-3.1 可验证的收益：深度 zoom 往返的 `newSampleEvaluationCount` 下降、`sampleCacheHitRate` 提升。
- **mesh 层**：不推荐 verbatim 复用。8B-3.1 若做 mesh，只做 canonical 化设计（fan 模板 scale 无关 → 可复用模板与 finerNeighborExponents 捕获；block 身份改 canonical 角点），且必须与 8B-3/8B-4（Cross Tick Canonical Reuse / Oscillation-aware Refinement）一起演进，避免推翻缓存体系。

## 交付物

- [CrossTickReuseAuditV3.swift](EMathicaSamplingEngine/Sources/EMathicaSamplingEngine/V3/CrossTickReuseAuditV3.swift)（新增）：只读审计工具 + `crossTickReuseAudit` trace 字段。
- [SurfaceRuntimeV3ShadowCoordinator.swift](eMathica/CalculatorModules/Space/Services/SurfaceRuntimeV3ShadowCoordinator.swift)：tick scale 变更分支新增 `category=crossTickReuseAudit` trace（**不执行任何 reuse**）。
- [CrossTickReuseAuditV3Tests.swift](EMathicaSamplingEngine/Tests/EMathicaSamplingEngineTests/V3/CrossTickReuseAuditV3Tests.swift)（新增，7 项全通过）：lattice 矩阵 / sample 复用边界 / mesh 边界 / trace 形状。
- Regression：`EMathicaSamplingEngine` **537 tests / 88 suites** 通过（530 + 7 新增）；app 层 coordinator `swiftc -parse` 通过。无 sampling / cache / scheduler / topology / renderer 行为变化。

## Trace 示例

```
[SurfaceV3Trace] category=crossTickReuseAudit
sourceTickScale=1.0
targetTickScale=2.0
sourceBlock=twoD(scale:0,x:0,y:0)
targetBlock=twoD(scale:1,x:0,y:0)
coordinateMapping=integer-multiple:2
sampleOverlapCount=81
meshOverlapPossible=false
```
