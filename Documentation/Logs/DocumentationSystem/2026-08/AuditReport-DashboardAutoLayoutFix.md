# Audit Report — Dashboard Auto-Layout Fix（Phase 6.1.1）

> 日期：2026-08-24
> 范围：将 Zoomable/Pannable Canvas 替换为 Responsive Auto-Layout Knowledge Map（纯前端）
> 约束遵守：未修改 Documentation Knowledge Model / 项目状态数据 / Swift 业务代码 / Generator 架构；
> 未为布局新增任何数据字段（x/y/zoom/canvasPosition）

---

## 变更文件

仅修改 `Documentation/Dashboard/`：`index.html`、`dashboard.css`、`dashboard.js`、`README.md`。
`generate_dashboard_data.py` 未改动（现有数据足以布局）。

## Removed（已删除）

| 项 | 说明 |
|----|------|
| Zoom 控件（＋ / － / Reset View） | 从 index.html 移除 |
| zoom / pan / camera 状态 | `MAP.tx / ty / k`、`MAP_LAYOUT`、`NODE_W/H` 常量删除 |
| 画布变换 | `fitView` / `updateTransform` / `zoomAt` / `bindMapControls` / `renderMap`（SVG canvas 渲染）删除 |
| 指针拖动画布 | mousedown/mousemove 拖拽逻辑删除 |
| 滚轮缩放 | wheel 监听删除（页面滚轮恢复正常滚动） |
| 失效代码 | `clearSelection`（原仅被已移除的 Reset 调用）删除 |

残留检查：`dashboard.js/css/html` 中无 `mapZoom*`、`mapReset`、`mapCanvas`、`map-svg`、`map-node/edge/cat`、
`fitView`、`zoomAt`、`updateTransform`、`bindMapControls` 等引用。

## New Layout（新布局）

- **响应式列**：`.km-grid` 使用 `grid-template-columns: repeat(auto-fit, minmax(190px, 1fr))`——
  宽窗口 4-6 列 → 中 3-4 → 窄 2 → 极窄 1；节点 `min-width` 保持约 190px，**窗口变窄改变列数而非缩小节点**。
- **内容驱动高度**：不再固定 `height: 600px` 画布；容器高度由分类数与节点行数决定。
- **自动节点定位**：Category 作为网格列，开发节点在其下方纵向排布；分类过多自动换行成多行。
- **Root 节点**：`eMathica` 位于顶部中央，字号 22px 加粗，层级高于普通节点。
- **连接线自动重算**：`drawConnectors()` 基于 DOM 实测位置绘制 eMathica→Category→Node 柔和曲线
  （`hier-cat` / `hier-node`，低对比、无箭头）；`ResizeObserver` + 字体加载完成后重算。
- **依赖线仅在选中时显示**：`drawDepLines()` 选中节点时绘制 dependencies（虚线）/ dependents（点线），
  默认不铺开成蜘蛛网；隐藏节点连线自动跳过。
- **选中不高亮移动地图**：`selectNode` 只改类 + 重绘依赖线 + 打开详情，普通点击不产生画面跳动。
- **搜索定位重构**：`locateNode` = 展开父分类 → 重算连接线 → `scrollIntoView({block:'center'})` → 高亮 → 打开详情，无缩放。

## Preserved（保留）

- 版本感知颜色：`progressColor`（红0%→黄50%→绿100% 连续插值）与 `nodeTopText`（`V3 · 35%` / `35%`）未变；
  current_version 决定显示 progress，历史版本不影响节点颜色（S7 数据验证：SurfaceRuntime `V3 · 35`）；
- Detail Panel：11 项内容（Current Version / Status / Progress / Priority / Versions / Dependencies / Dependents /
  Active Tasks / Known Issues / Related ADR / Documents），桌面端右栏 sticky，窄屏转为上下布局；
- Dependency Highlight：选中节点时无关节点降透明（`.dim`），入边虚线 / 出边点线；
- Search：节点 / 版本 / ADR / 任务 / 问题，节点命中自动定位；
- Category Collapse：折叠隐藏节点并重排连接线，其他分类由网格自动重排；
- 可访问性增强：节点与分类均为 `<button>`（Tab / Enter / Space 原生支持）+ `:focus-visible` 样式；
- 既有视图全部保留（Overview / Modules / Dependencies / Development / Known Issues / ADRs / Search），
  Knowledge Map 仍为默认入口。

## Validation（6.1.1 §22 场景）

| 场景 | 结果 |
|------|------|
| 1. Initial Load | ✅ km 结构（kmRoot/kmGrid/km-lines/km-dep）就绪；14 节点由 CSS auto-fit 完整呈现，无固定画布/空白居中小图 |
| 2. Controls Removed | ✅ index.html 无 `mapZoom*` / `Reset View`；无 wheel/拖拽监听；页面滚轮恢复正常 |
| 3. Desktop Resize | ✅ auto-fit 网格 + `ResizeObserver` 自动重排列数/节点/连接线（文字不缩放、节点不重叠） |
| 4. Node Selection | ✅ `selectNode`：仅加类 + 依赖线 + 详情，地图不移动；依赖高亮保留 |
| 5. Search | ✅ `locateNode`：展开分类 → 滚动居中 → 高亮 → 详情，无缩放 |
| 6. Category Collapse | ✅ `.collapsed` 隐藏节点 + 连接线重算 + 网格自动重排；展开恢复 |
| 7. Version State | ✅ `progressColor` / `nodeTopText` 未动；SurfaceRuntime 节点 = `V3 · 35%`，颜色按 35% |
| 8. Deterministic | ✅ Generator 未改动；连续 `generate_all.py` 输出无 diff |

静态服务器实测：`index.html` / `dashboard.js` / `dashboard.css` / `Generated/dashboard-data.json` 均 HTTP 200；
`node --check dashboard.js` 通过；残留引用检查为空。

## 核心验收达成

> **用户打开页面即可直接阅读整个开发版图，而不需要操作、缩放或寻找画布。**

```text
Open Dashboard → Readable Knowledge Map → Click Node → Detail Panel
```

## 已知限制

1. 跨多行分类的 root→category 连接线可能跨越其他列，采用低对比柔和曲线降低视觉干扰；若后续分类增多可改为
   仅绘制首行连线 + 行首分类标注。
2. `scrollIntoView` 定位节点时滚动的是整个页面（无独立地图滚动容器），行为符合预期但非局部滚动。
