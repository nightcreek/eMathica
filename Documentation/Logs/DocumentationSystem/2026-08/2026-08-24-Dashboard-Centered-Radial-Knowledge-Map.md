# 2026-08-24 — Dashboard Centered Radial Knowledge Map（Phase 6.2.1）

> 日期：2026-08-24
> 范围：Knowledge Map 从 top-down category grid 升级为 Centered Radial / Hub-and-Spoke 布局
> 依据 Phase 6.3 日志规则：本文档直接写入 `Documentation/Logs/DocumentationSystem/2026-08/`
> 约束遵守：未修改 Swift 业务代码 / Documentation Knowledge Model / Status·Development·ADR 事实内容 /
> Version-aware 规则 / Generator 基础架构 / Dashboard 数据事实来源（dashboard-data.json 未改动）

---

## Layout Change

- **Old**：top-down category grid（CSS `auto-fit` 列布局，分类为列标题，节点纵向排布）。
- **New**：Centered Radial / Hub-and-Spoke——
  - `eMathica` 作为**中心核心节点**（190×76，明显大于分类与节点），副标题显示 `N Development Nodes`；
  - Category 按**加权极角**环绕中心分布（弧段 ∝ 节点数，重分类占更大角度，半径略外移）——
    非均匀角度，视觉平衡而非完美圆形；
  - Development Nodes 沿所属分类的**射线向外展开**；
  - 全部位置由 JS 计算（`computeLayout`），无硬编码坐标、不写入数据；
  - 两轮确定性碰撞外推，保证节点间距 ≥ 节点高度（无重叠）；
  - 容器尺寸 = 内容包围盒 + 边距（内容驱动高度，无固定画布、无缩放）。

## Connector Semantics

- **Hierarchy**（`kmLines`）：eMathica → Category → Node，中心→中心柔和曲线，中性色实线，无箭头；
- **Dependency**（`kmDep`，默认空）：选中节点后显示——
  - `dep-line`：低饱和实线 + 箭头，`dependency ──▶ 选中节点`（箭头指向依赖者/消费者）；
  - `dpt-line`：点线 + 箭头，`选中节点 ┄┄▶ dependent`；
  - 方向语义与 Phase 6.2 全局一致（`MathEngine ──▶ Notebook`）；
  - 选中时显示文字 Legend `Depends on / Dependent`。

## Responsive Behavior

| 宽度（.km-main） | 布局 |
|------------------|------|
| ≥ 640px | radial（baseR = clamp(130, cw×0.20, 270)，重分类外移） |
| < 640px | tree/group 回退：eMathica 在上，分类纵向排列、节点水平排列 |

- `ResizeObserver` 监听 `.km-main`，尺寸变化自动重算布局/连接线；字体加载完成后重算。
- 节点字号与尺寸固定（150×44，13px/12px 文本），不随窗口整体缩放。

## Preserved

- Version-aware progress 颜色（红0%→黄50%→绿100% 连续插值；`V3 · 35%` 显示与颜色按 current version）；
- Detail Panel（6.2 紧凑头 + 分组可折叠 + 空节隐藏 + Version-less 隐藏 Versions）；
- 依赖高亮（选中节点时无关节点降透明，不重排地图）；
- Search（展开分类 → 重排 → scrollIntoView → 高亮 → 详情；不缩放）；
- Category Collapse（折叠隐藏节点与标签，布局重算利用空间；键盘可操作）；
- 三主 Tab（Knowledge Map / Development / Issues & Decisions）+ 全局搜索路由；
- 可访问性：节点/分类均为 `<button>`，Tab/Enter/Space/focus-visible。

## Validation（§27 场景）

| 场景 | 结果 |
|------|------|
| 1. Initial Layout | ✅ eMathica 居中，Category 环绕，节点沿射线向外，非 top-down grid |
| 2. All Nodes Visible | ✅ 14 节点默认全部可见（几何验证：任意布局均 14 节点） |
| 3. No Zoom Canvas | ✅ 无 `+ − Reset View`；无 wheel/拖拽（grep=0） |
| 4. Node Readability | ✅ 节点固定 150×44、字号固定，无整体缩放 |
| 5. Notebook Selection | ✅ 选中不重排；`dep-line` 由 WorkspaceInfrastructure/MathEngine/DocumentAndExport/CommandSystem 指向 Notebook（数据验证） |
| 6. Category Collapse | ✅ 折叠 Calculator → Plane/Notebook/Space 隐藏，其余分类重算布局 |
| 7. Version-aware | ✅ SurfaceRuntime `V3 · 35%`，颜色按 35% |
| 8. Resize | ✅ 1100/800px → radial（节点最小间距 62px，无重叠）；500px → tree（间距 110px） |
| 9. Search | ✅ locateNode：展开 → 重排 → 滚动 → 高亮 → 详情 |
| 10. Existing Views | ✅ Development / Issues & Decisions 无回退 |

额外：`node --check` 通过；布局几何 node 断言通过（加权角度非均匀：-0.90…3.14…-1.80 rad）；
静态服务器四资源 HTTP 200；Generator 未改动、`generate_all.py` 输出确定性。

## Known Limitations

1. 分类标签宽度用估算值参与 bbox；极端长分类名可能溢出少量 padding（overflow visible，连接线以实测校正）。
2. 碰撞外推为局部启发式（2 轮），未来节点增多时可增加轮次或半径约束。
3. tree 回退仅用于极窄屏；中等宽度仍保持 radial 中心结构感（符合 §18）。
