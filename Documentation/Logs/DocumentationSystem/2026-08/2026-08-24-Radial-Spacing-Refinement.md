# 2026-08-24 — Radial Spacing and Branch Separation Refinement（Phase 6.2.1B）

> 日期：2026-08-24
> 范围：Knowledge Map 径向间距与分支展开优化（纯前端）
> 依据 Phase 6.3 日志规则：本文档直接写入 `Documentation/Logs/DocumentationSystem/2026-08/`
> 约束遵守：未改 Documentation 数据模型 / Generator / Status·Development·ADR / Version-aware 规则 /
> 信息架构 / Detail Panel / Dependency 语义

---

## Spacing Problem（修复前）

1. Category 离 `eMathica` 中心过近（原 baseR ≈ cw×0.20，节点沿射线叠放）；
2. 同一 Category 内节点沿径向纵向堆叠，形成 `Category → Node → Node → Node`，视觉拥挤；
3. 多节点与单节点 Category 半径差异仅 12px，几乎同层；
4. 节点之间依赖 CSS margin 碰运气，存在接近/重叠；
5. Category label 与节点间距不足（节点紧贴 label 下方）。

## Layout Algorithm Changes

- **两层半径模型**：
  - `categoryRadius = R1 = max(170, min(330, (cw-40)×0.22))`（动态，基于容器，不硬编码）；
  - `nodeRadius = R1 + R2`，`R2 = 84`（分类 → 节点清晰径向间距，label 不再贴节点）；
- **加权弧段**：`span = weight/totalW × 2π`，`weight = max(1, nodeCount)`——3-node 分支更宽（≈77°），1-node 更窄（≈26°）；
- **方向感知扇形展开**：节点在 `R1+R2` 半径上沿**切线方向**铺开（`t = (i-(n-1)/2)×gap`，gap 由扇区弧宽缩放）——
  顶部/底部分支横向展开、左/右分支纵向展开，不再是简单纵向堆叠；单节点分支位于分类正外方；
- **最小间距 + 轻量碰撞**：节点间距下限 `minDist = NODE_W + 8`，两两外推 3 轮（确定性，无物理引擎）；
- **容器中心**：基于 `.km` 内容区（bbox 适配 + `margin:0 auto`），右侧 Detail Panel 宽度已由 flex 布局让出，
  中心不偏左；高度由内容 extents 决定（更大工作区，仍无 zoom/pan）；
- **依赖线弓形**：二次贝塞尔，控制点向**远离核心**方向偏移（`bow ≤ min(len,170)×0.28`），避免穿过中心节点/其他模块。

## Validation

几何断言（复刻 computeLayout + 碰撞，Node 实测）：

| 项 | 结果 |
|----|------|
| 宽 1100 / 中 800：14 节点、无包围盒重叠 | ✅ 最小间距 151 / 146px |
| 窄 520：tree 回退、无重叠 | ✅ 115px（纵向间距 > 节点高） |
| 双层半径：每节点半径 > 其分类半径 + 50px | ✅ |
| 分类半径 ≥ 170（明显离开核心） | ✅ |
| 方向感知：顶部分支横向展开、右偏下分支纵向展开 | ✅ Calculator dx/dy=260/207；Core Computation dx/dy=144/299 |

辅助：`node --check dashboard.js` 通过；静态服务器四资源 HTTP 200；Generator 未改动、`generate_all.py` exit 0；
Dashboard 目录无临时测试文件残留。

## Files Changed

- `Documentation/Dashboard/dashboard.js`（computeLayout 双层半径+扇形展开 / 碰撞 minDist+3 轮 / drawDepLines 弓形）
- `Documentation/Dashboard/README.md`（布局描述更新）
- `index.html` / `dashboard.css` / Generator / schema **未改动**

## Remaining Visual Limitations

1. 扇形展开受扇区弧宽约束，宽分类的边侧节点可能与相邻单节点分支贴近，由碰撞外推兜底；
2. 依赖线弓形为全局"远离核心"策略，个别跨大扇区连线仍可能途经其他分支（低对比可接受）；
3. tree 回退下节点纵向间距（110px）小于横向（162px），属预期折中。
