# Adaptive Surface Incremental Assembly Report

**日期**：2026-08-01
**范围**：`AdaptiveSurfaceRefinementRun` → mesh 装配的增量优化（未修改采样算法 / error model / TriangleMesh / RenderingCore / Metal / Camera / Region Cache）
**测试**：`IncrementalMeshAssemblyTests`（3 个）

---

## 1. 诊断（settled 慢的根因定位）

分阶段计时（z=x²+y²，settled 增量 19000 预算，debug 构建）：

| 阶段 | 耗时 |
|---|---|
| `refine(additionalBudget: 19000)`（采样） | **1.6 s** |
| `ConformingMeshAssembler.assemble(run:)`（装配） | **40+ s（占 96%）** |

**结论**：settled 慢的 96% 在**全量装配**（`QuadtreeBalancePlanner` 全局平衡 + `requiresMidpoint` 的 O(leaf²) 邻居查找），不在采样——**增量装配是正确且必要的方向**。

## 2. Changed leaf 获取方式

- 每次装配前 `ConformingMeshAssembler.leafPatches(from: run.makeSnapshot())`（O(leaf)，快）
- 缓存上一轮的 leaf 记录（`id/chartID/depth/u/v bounds`，`LeafRecord: Hashable`）
- **diff**：新 leaves 中不在缓存的 = **changed**（新增/替换）——无需修改 `AdaptiveSurfaceRefinementRun`（外部 tracking，符合"只增加最小 tracking"）

## 3. Incremental Assembly 架构（最终落地）

```
IncrementalMeshAssembler
  ├─ 缓存：cachedLeafRecords + cachedMesh
  ├─ diff：changed == 0 → 复用缓存（零装配）
  └─ changed > 0 → ConformingMeshAssembler.assemble(run:)（正确性保证）
```

**轻量装配实验（已回退）**：实现了一个**无全局 balance** 的自装配（顶点按 (u,v) 去重 + 边中点 + ear-clip，depth 分桶 O(leaf) 邻居查找）——**20ms（80 倍快）**——**但拓扑质量失败**（1945 tri 中 degenerate=11 / inverted=12 / nonManifold=13）——**根因**：无 `QuadtreeBalancePlanner` 时相邻 leaf 深度差过大 → 复杂 ear-clip 边界产生退化/反转/非流形面——**全局 balance 是 crack-free 输出的必要条件**（非纯优化）。**已回退**，正确性优先。

## 4. Benchmark 对比（z=x²+y²，debug 构建）

| 路径 | 时间 | 质量（degenerate/inverted/nonManifold） |
|---|---|---|
| 全量 `ConformingMeshAssembler`（每次） | 1 704 ms | 0 / 0 / 0 |
| **IncrementalMeshAssembler（changed>0）** | 1 582 ms | 0 / 0 / 0 |
| **IncrementalMeshAssembler（收敛后复用）** | **0 ms** | 0 / 0 / 0 |
| ~~无 balance 轻量装配~~（实验） | 20 ms | **11 / 12 / 13（回退）** |

**目标 <500ms 未达成**（changed>0 场景仍 1.6s，因回退 conforming 全量）；**复用场景 0ms 达成**。

## 5. Topology 验证

- conforming 路径：`degenerate=0、inverted=0、non-manifold=0`（1945 tri）✓
- 复用路径：缓存 mesh 原样（质量继承）✓
- 无 crack：balance + canonical 顶点共享保证（conforming 装配固有）✓

## 6. Artifact 身份稳定

- `IncrementalMeshAssembler` 是**装配层**（run 外部）——`SurfaceLODArtifact`/`patchID`/region 身份由 `SpaceV2PatchRefiner` 保持（不变）——只更新 mesh 内容 ✓（前轮验证）

## 7. 后续风险与建议

| # | 风险 | 建议 |
|---|---|---|
| R1 | changed>0 仍全量装配（1.6s）——**<500ms 目标未达** | **局部 balance 装配**（P0）：只对 changed leaf + 其邻域做 `QuadtreeBalancePlanner` 的局部平衡与 ear-clip，其余 leaf 的三角形/顶点缓存复用——正确性需 balance 约束（深度差 ≤1）在 changed 邻域内保持 |
| R2 | 轻量路径质量失败（无 balance） | 若做局部装配，必须包含邻域 balance（不能跳过）——R1 的局部方案是正解 |
| R3 | O(leaf²) 邻居查找 | depth 分桶已实验（20ms 证明有效）——局部 balance 方案沿用 |
| R4 | 原型命名（Prototype/debug） | V2 Production Integration（后续阶段）统一 |

## 8. 结论

- **已达成**：changed 检测 + 收敛后**零装配复用**（0ms）；质量保持 conforming 水准（0 缺陷）；身份稳定。
- **未达成**：changed>0 的 <500ms 目标（仍 1.6s）——**根因是全局 balance 无法跳过**（质量必需）。
- **下一步（P0）**：局部 balance 增量装配——只对 changed leaf 邻域做 balance + 三角形生成，缓存未变区域——预计将 1.6s 降至百毫秒级（debug 构建）。
