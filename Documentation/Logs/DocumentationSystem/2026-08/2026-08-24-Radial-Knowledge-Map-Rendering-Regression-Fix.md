# 2026-08-24 — Radial Knowledge Map Rendering Regression Fix（Phase 6.2.1A）

> 日期：2026-08-24
> 范围：修复 Phase 6.2.1 重构后 Knowledge Map 主体空白（Summary/Footer 正常）的回归
> 依据 Phase 6.3 日志规则：本文档直接写入 `Documentation/Logs/DocumentationSystem/2026-08/`
> 约束遵守：未重做 UI / 未改 Documentation 数据模型 / 未改 Status·Development·ADR / 未重新设计 radial layout

---

## Root Cause

`dashboard.js` 的 `relayout()` 内（rAF 回调）：

```js
place(core, pos.core.x, pos.core.y);   // ← core 未在 relayout 作用域声明
```

`core` 是 `renderKnowledgeMap()` 的**局部变量**，`relayout()` 内没有声明/获取该元素。
运行到该行抛出 **`ReferenceError: core is not defined`**（第一条 JS 异常），中断 rAF 回调：

- 后续分类标签与节点的 `place()` 定位从未执行（元素保持无偏移的绝对定位，堆叠在容器左上角）；
- 层级连接线/依赖线从未绘制；
- `.km` 高度塌陷 → Knowledge Map 区域空白，而 Summary（`renderKMSummary` 在 `renderKnowledgeMap` 之前执行）与 Footer 正常。

调用链停点：`init → renderKnowledgeMap → requestAnimationFrame → relayout → place(core)`。

## Minimal Fix

1. `relayout()` 顶部重新获取核心节点：
   ```js
   const core = $('kmCore'); // 核心节点由 renderKnowledgeMap 创建
   if (!km || !layer || !core) return;
   ```
2. 防御回退（§10）：新增 `showMapError(msg)`——布局抛错时在分支层显示
   `Knowledge Map could not be rendered.` + `layout error: <msg>`，并 `console.error`，不再静默空白；
   `relayout` 主体包 `try/catch`，并对每个 item 增加 `Number.isFinite(x/y)` 断言（不合法即抛错走回退）。
3. 顺带修复：清理 `catEls` 死变量时遗留的 `catEls[cat.name] = lbl;` 引用（移除）。
4. 新增 `.km-error` CSS（Panel 居中提示样式）。

## Files Changed

- `Documentation/Dashboard/dashboard.js`（根因修复 + 防御回退 + 死代码清理）
- `Documentation/Dashboard/dashboard.css`（`.km-error` 样式）
- `index.html` **未改动**（HTML/JS 容器 ID 经核对一致：`kmContainer` / `kmBranchLayer` / `kmLines` / `kmDep` / `kmSummary` / `depLegend` / `nodeDetail`）
- Generator / `dashboard-data.json` schema **未改动**

## Validation

无浏览器冒烟测试（Node + 最小 DOM shim 执行完整 init 链路）：

| 场景 | 结果 |
|------|------|
| 1. Initial Load | ✅ 1 core（eMathica）+ 8 Category + 14 Development Nodes 全部渲染 |
| 2. Data | ✅ 读取真实 `dashboard-data.json`，14 节点聚合自 `developmentNodes[].category`（无 `data.categories` 假设） |
| 3. Console | ✅ 无未捕获异常（修复前第一条异常 = `ReferenceError: core is not defined` @ relayout） |
| 4. Layout | ✅ km 容器 916×828（有限、>0）；所有节点/核心 left/top 为有限值；连接线路径已绘制 |
| 5. Selection | ✅ `selectNode` 不重排地图；Detail Panel / 依赖线逻辑未改动 |
| 6. Resize | ✅ `ResizeObserver` 监听 `.km-main`，re-layout 路径与初始相同（同一 `relayout`） |
| 7. Category Collapse | ✅ `toggleCategory → relayout`（同一路径，防御 try/catch 覆盖） |
| 8. Search | ✅ `locateNode`（展开 → 重排 → 滚动 → 高亮 → 详情）未改动 |

辅助验证：`node --check dashboard.js` 通过；静态服务器四资源 HTTP 200；Generator 未改动、连续生成无 diff；
Dashboard 目录已清理（无临时测试文件残留）。

## Preserved（Phase 6.2.1 全部要求）

eMathica 居中 / Category 环绕 / Nodes 沿射线展开；无 zoom / pan / Reset View / top-down grid；
progress 颜色与 version-aware 状态；Detail Panel；dependency 语义（箭头指向依赖者，默认隐藏）；
Development / Issues & Decisions 页面。

## Remaining

- 冒烟测试为开发期验证工具，验证后已删除；如后续引入正式测试基础设施（CI），可将其固化为可重复用例。
