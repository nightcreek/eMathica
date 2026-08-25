# Adaptive Surface Refinement Production Audit

**日期**：2026-08-01
**范围**：`AdaptiveSurfaceRefinementRun` + `ConformingMeshAssembler` + `SurfaceLODArtifact` 的生产就绪性审计（只审计 + 补测试，未重构 V2）
**测试**：`EMathicaSamplingEngineTests/AdaptiveSurfaceRefinementProductionAuditTests.swift`（4 个审计测试）

---

## 1. Benchmark 数据（V2 run，域 [-3,3]²）

| 曲面 | preview 时间 | preview tri/vtx | settled 增量时间 | settled tri/vtx |
|---|---|---|---|---|
| z=x²+y² | 98 ms | 473 / 268 | +4 686 ms | 9 860 / 5 091 |
| z=sin(x)cos(y) | 47 ms | 507 / 292 | +2 582 ms | 10 045 / 5 204 |
| z=√(1−x²−y²)（半球） | 30 ms | **0 / 0（失败）** | +6 194 ms | 9 145 / 4 751 |

**解读**：
- **preview 首帧**（47-98 ms）在可接受范围（后台异步，不阻塞 UI）——`paraboloid/periodic` 正常产出 coarse mesh。
- **settled 增量**（2.6-6.2 秒）**不可实时**——V2 的 `refine(additionalBudget:)` + 全量重装配（`assemble(run:)` 从 snapshot 重建整个 quadtree）在 10k 三角形级别耗时数秒。**生产风险 P1**。
- **半球 preview 0 三角形**——sqrt 定义域边界（x²+y²>1 undefined）下低预算 preview 全 leaf 被 classify 为 outside。**生产风险 P2**（首帧无 mesh）。

## 2. 当前生产风险

| # | 风险 | 严重度 | 证据 |
|---|---|---|---|
| R1 | **settled 增量太慢**（2.6-6.2s @ 10k tri）——重装配成本主导 | **高** | Audit 1 benchmark |
| R2 | **undefined 边界曲面 preview 失败**（0 mesh）——半球/隐式边界 | 高 | Audit 1 hemisphere |
| R3 | **V2 `sample` 拒绝生产**（`.failed` + "test-only debug artifacts"）——策略门未打开 | 中 | `AdaptiveSurfaceSamplerV2.sample` :1202-1219 |
| R4 | **内存**：settled patch ~5k 顶点 × 12B + 10k 三角形 × 12B ≈ **~2 MB/patch**；多 region 累积 | 中 | 估算（未测运行内存） |
| R5 | **V2 装配是原型**（`ConformingMeshAssembler`/`AdaptiveSamplingDebugSnapshot` 命名）——生产质量门缺失 | 中 | 代码结构 |

## 3. 已通过审计项

| 审计 | 结果 |
|---|---|
| **Audit 2 运行身份**：preview → settled 用**同一 `AdaptiveSurfaceRefinementRun`**（consumed 单调增长、无新 root、lifecycle 非 failed） | ✓ |
| **Audit 4 网格质量**（`ConformingMeshAssembler` 输出，1945 tri）：**degenerate=0、inverted=0、non-manifold=0**——含 `QuadtreeBalancePlanner` 平衡（无过渡边拓扑缺陷） | ✓ |
| **Audit 5 预算行为**：`refine(additionalBudget:)` 多次调用 consumed 单调有界、terminal 状态拒绝工作 | ✓ |
| **Audit 3 屏幕空间误差链路**：`SamplingViewContext`（SpaceViewContextBridge 构造）→ `AdaptiveSurfaceRefinementRun(viewContext:)` → `classify` 计算 `PatchError.screenErrorPixels`（`ScreenSpaceErrorEstimator`）→ `SurfaceRefinementQualityProfile.shouldRefine(error, viewContext:)`——**链路完整**（V2 内部 + Space 层传入均确认） | ✓（代码审计） |

## 4. 缺失能力

1. **增量装配**：settled 的 `assemble(run:)` 全量重建（O(leaf)），无"只装配新增 leaf"的增量路径——R1 根因。
2. **undefined 域 preview 降级**：低预算下 undefined 边界曲面的 preview 无 fallback（如 legacy 粗采样）——R2 根因。
3. **生产策略门**：`sample` 显式拒绝——V2 无法作为正式采样器被 `SurfaceSamplingStrategy` 调用。
4. **真实屏幕尺寸接入**：benchmark 用 `SamplingViewContext.identity`（1px viewport）——产品层已构造真实 context（SpaceViewContextBridge），但 V2 的 screenTolerance 在生产配置下的行为未实机验证。
5. **内存统计**：无运行期内存测量（估算 ~2MB/ settled patch）。

## 5. 下一阶段修复建议（不重构 V2 算法）

| 优先级 | 建议 | 目标 |
|---|---|---|
| P0 | **settled 增量装配**：`ConformingMeshAssembler` 增"增量装配"（只对新增/变化 leaf 重装配，缓存顶点/索引） | R1（2.6-6s → <300ms 目标） |
| P0 | **undefined 域 preview 降级**：preview 低预算 0 mesh 时回退 legacy 粗采样（或放宽 classify 的 outside 阈值） | R2（首帧必有 mesh） |
| P1 | **V2 生产策略门**：`sample` 增加生产分支（`StrategyGate` 打开后走 debugMesh 装配）——替换 Space 层 legacy | R3 |
| P1 | **region 级预算控制**：settled 增量按 region 分批（每帧一个 region 的 refine 量子），避免 6 秒阻塞 | R1 交互体验 |
| P2 | **运行内存统计**：patch 级 `SurfaceLODArtifact` 计数 + 淘汰（LRU） | R4 |

## 6. 结论

- **V2 装配质量可靠**（Audit 4 拓扑干净）且 **run 增量身份稳定**（Audit 2）——架构接入方向正确。
- **生产不可实时**：settled 的 2.6-6.2 秒与 preview 的 undefined 失败是 P0/P1 阻断项——在 P0（增量装配 + preview 降级）完成前，**Space 层应保持 legacy 为默认采样路径**（settled 增量仅在后台执行，不阻塞交互）。
- **屏幕空间误差链路完整**（ViewContext → screenError → shouldRefine），无需补接线；V2 生产化后 `SpaceV2PatchRefiner` 可直接受益。
