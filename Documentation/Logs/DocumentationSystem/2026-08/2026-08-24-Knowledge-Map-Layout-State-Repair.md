# 2026-08-24 — Knowledge Map Layout & Interaction State Repair（Phase 6.2.1D）

> 日期：2026-08-24
> 范围：修复 radial Knowledge Map 的布局遮挡与交互状态不可恢复问题
> 依据 Phase 6.3 日志规则：本文档直接写入 `Documentation/Logs/DocumentationSystem/2026-08/`
> 约束遵守：未改 Generator / dashboard-data schema / Swift 代码 / dependency 语义 / version-aware / 信息架构

---

## 1. Interaction State Machine（先修，不再先调坐标）

统一状态：`selectedNode` / `collapsedCategories` / `dependencyOverlay` / `detailPanelState`，彼此独立。

### 1.1 分类标签永存（核心修复）

- **原 Bug**：`visibleCategories()` 整体过滤折叠分类 → relayout 中折叠分类的 label 不在 pos → `display:none`；
  分类标签消失 → 无法再次点击恢复 → 只能刷新。**正是用户报告的"Category 消失"根因。**
- **修复**：
  - 新增 `allCategories()`（渲染用：8 个标签 + 14 个节点一次建全，折叠只隐藏不删除）；
  - `visibleCategories()`（布局用）仅清空折叠分类的 nodes（标签恒有位置）；
  - `relayout().place()` 增加 `display = ''` 恢复（分类展开/重置后节点与标签重新可见）；
  - `toggleCategory` 只切换 collapsed 集合，不再手动 pre-hide。

### 1.2 中心 eMathica = Reset

- `.km-core` 改为 `<button>`（`type=button`，`title="恢复默认视图"`，可键盘操作），`onclick = resetMap`；
- `resetMap()`：`collapsed.clear()` + `clearSelection()` + `relayout()`；
- `clearSelection()`：清 selection / selectedVersion / sel·dim 类 / 依赖 overlay（`kmDep` 清空）/ depLegend / Detail Panel；
  不触碰折叠态、不重排布局（地图稳定）。

### 1.3 撤销选择（可选但已实现）

- `selectNode`：再次点击当前选中节点 → `clearSelection()`（§14）。

### 1.4 搜索不破坏折叠态

- `locateNode`：`MAP.collapsed.delete(node.category)` 仅展开目标分类，其他折叠分类保留（§6）。

### 1.5 Resize 状态保持

- `ResizeObserver → relayout` 不触碰 collapsed/selection → 状态不丢（场景 6 冒烟断言通过）。

## 2. Layout Model — Sector First

- 流程：`eMathica → 分配扇区 → 放置分类锚点 → 扇区内放节点 → 碰撞 → 连接线`。
- **加权扇区**：`weight = max(1, 1 + (n-1)×0.5)`——3-node（weight 2，≈65.5°）明显大于 1-node（weight 1，≈32.7°），
  避免纯线性权重下轻分类过窄/重分类挤压。
- **扇区内按角度铺开**：节点在 `R1+R2` 外环上以角度放置并钳制在 `[start+margin, end-margin]`，
  **不再独立绕中心堆放、不越出本扇区**；折叠分类保留标签（weight 1 小扇区）。
- **边距修正**：`nodeHalfAng = atan(14/nodeRing)`（原 `atan((NODE_W/2+10)/nodeRing)` 过大，
  会把 3 节点分支在扇区内压挤重叠）。
- **碰撞**：节点 `minDist = NODE_W+8`，3 轮外推；**新增标签避让**（label-label，2 轮）。
- 半径：`R1 = max(190, min(360, avail×0.24))`、`R2 = 86`（更大工作区，高度由内容决定，无缩放）。

## 3. Connectors

- 层级线中心→中心柔和曲线（不变）；依赖 overlay 仅在选中时绘制，弓形远离核心（6.2.1B 保留）。

## 4. Validation

| 场景 | 结果 |
|------|------|
| 1. 14 节点全部可见、无遮挡 | ✅ 几何断言（含碰撞）：cw=1100/800 节点无重叠、标签无重叠 |
| 2. 分类折叠可逆 | ✅ 冒烟：折叠隐藏节点、标签永在；再次点击恢复 |
| 3. 点击 eMathica 重置 | ✅ 冒烟：全部展开 + 无选择 + 无 overlay + detail 关闭 |
| 4. 选中 MathEngine → overlay；再点核心完全恢复 | ✅ 冒烟 |
| 5. 折叠 Calculator+Core 后搜索 Notebook → 仅展开 Calculator | ✅ 冒烟：Core 折叠态保留 |
| 6. relayout（resize）后折叠/选择不丢 | ✅ 冒烟 |
| 7. 多节点分类无重叠 | ✅ 几何断言（sector-first + 碰撞） |
| 8. Console 无 uncaught | ✅ `node --check` + 冒烟全链无异常 |

辅助：`generate_all` exit 0、`check_knowledge_integrity` exit 0、连续两次无 diff、服务器四资源 HTTP 200。

## Files Changed

- `Documentation/Dashboard/dashboard.js`（状态机 + sector-first 布局 + 标签避让 + 核心按钮）
- `Documentation/Dashboard/dashboard.css`（`.km-core` button 样式 / hover / focus-visible）
- `index.html` / Generator / schema **未改动**

## Remaining / Notes

1. 碰撞外推为兜底，极端窄扇区仍可能把节点略推出本扇区（可接受，保持可读优先）；
2. 折叠分类占一个小扇区（weight 1）保留标签，其余分类按新权重重排；
3. 冒烟/几何测试为开发期验证工具，验证后已删除（与既往阶段一致）。
