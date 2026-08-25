# eMathica Interactive Documentation Dashboard

> 只读 · 生成视图 · 项目知识浏览器（Phase 6）
>
> **不是** eMathica 用户功能，也不是新的事实来源。

## 定位

```text
Structured Documentation
        ↓
Generator（generate_all.py）
        ↓
Generated/dashboard-data.json   ← GENERATED · DO NOT EDIT
        ↓
本 Dashboard（HTML/CSS/JS 只读渲染）
```

所有模块状态 / ADR / 依赖 / 任务 / 问题数据均来自
`Documentation/Generated/dashboard-data.json`（由 `generate_dashboard_data.py` 自动生成）。
**禁止在 JavaScript 中硬编码任何模块列表、ADR 映射、依赖或任务状态。**

## 运行方式

数据通过 `fetch('../Generated/dashboard-data.json')` 加载；浏览器会阻止 `file://` 下的本地 fetch，
请用静态服务器运行：

```bash
cd Documentation
python3 -m http.server 8080
```

然后访问 <http://localhost:8080/Dashboard/>。

## 信息架构（Phase 6.2）

顶部主导航收敛为三个主页面：

```text
Knowledge Map          ← 项目结构 / Category / 节点 / 版本 / 进度 / 依赖关系 / 详情 / 轻量 Summary
Development            ← 当前开发活动（High Priority / Active Tasks / Blocked）
Issues & Decisions     ← Known Issues | ADRs（内部子 Tab）
```

- Overview / Modules / Dependencies / Known Issues / ADRs 不再作为独立主页面；
- 全局 Search 保留在页面顶部（非独立页面），结果按类型路由：Node→Knowledge Map、Task→Development、
  Issue→Issues、ADR→Decisions。
- **依赖语义（固定方向）**：箭头指向依赖者/消费者（`MathEngine ──▶ Notebook`）。
  默认只显示层级线；选中节点后才显示依赖线（低饱和实线+箭头=Depends on，点线+箭头=Dependent），
  并显示文字 Legend（`Depends on / Dependent`），不靠颜色线型猜测。

## 功能（6C + Phase 6.1 + 6.2）

- **Knowledge Map（默认入口）**：**Centered Radial / Hub-and-Spoke** 布局（Phase 6.2.1，无缩放/平移/Reset View）。
  - `eMathica` 位于视觉中心（明显大于其他元素）；Category 按**加权极角**环绕分布（重分类占更大弧段）并采用
    **两层半径**（Category 明显离开核心 R1，Nodes 在 R1+R2 继续向外）；节点沿分支方向**扇形展开**
    （方向感知：顶/底分支横向、左/右分支纵向），多节点分支更宽；位置由 JS 动态计算（不写入数据，无硬编码坐标）；
    轻量碰撞外推保证无重叠；
  - 窄屏（<640px）自动回退为 tree/group 布局；均为 auto layout，容器高度由内容决定；
  - 所有开发节点默认可见；节点颜色 = **当前版本进度**（红0%→黄50%→绿100% 连续插值，边框/左状态条/极浅底色）；
    **Foundation Capability** 节点（MathEngine/GeometryKernel/SamplingEngine/SurfaceRuntime）标题前有
    中性蓝灰 `◆` Signal（独立于 progress 颜色；Consumer/Unknown 无 ◆），详情面板标注 "Foundation Capability"；
  - 节点标注：有版本 → `V3 · 35%`；无版本 → `35%`；只显示 current_version 的状态；
  - 层级连接线（eMathica→Category→Node，中性实线无箭头）随布局自动重算；依赖线仅选中时显示并带方向箭头
    （实线=Depends on、点线=Dependent，箭头指向依赖者/消费者）；
  - 点击节点 → 右侧详情面板（紧凑头 + 分组可折叠 + 空节不显示 + Version-less 隐藏 Versions）；
  - 选中节点不重排地图；分类折叠允许重算布局；搜索命中 → 展开 → 滚动居中 → 高亮 → 详情；
  - 节点为 `<button>`，Tab / Enter / Space / focus-visible 可访问；`ResizeObserver` 响应容器变化。
- **Development**：High Priority（Active 任务）+ Blocked，按模块过滤。
- **Issues & Decisions**：`Issues`（KnownIssues.md 表格，模块过滤 + 搜索）| `Decisions`（ADR 列表：ID/标题/状态/相关模块/摘要，点击跳转 ADR 文档，支持搜索）。

## 数据与版本规则（Phase 6.1）

- `dashboard-data.json` 新增 `developmentNodes`：每模块一个开发节点，含 `currentVersion / status / progress / versions[]`。
- **节点顶部数据必须来自 `current_version` 对应版本**（`generate_dashboard_data.py` 的 `node_current`）；
  无版本节点（Version-less）使用顶层 status/progress。
- 前端不猜测版本：`current_version` 缺失即显示无版本样式；颜色仅由 progress 连续插值（不写死 status→颜色映射）。
- 版本字段校验由 `check_knowledge_integrity.py` 执行（current_version 必须在 versions、版本唯一、progress 0-100、
  status 合法、顶层与当前版本一致）。

## 设计原则

1. **Read Only**：不支持任何编辑（Status / Task / ADR）；
2. **No Second Source of Truth**：所有状态来自 `dashboard-data.json`；
3. **Progressive Enhancement**：Dashboard 无法运行时，Markdown 文档系统（Roadmap / Dashboard.md /
   GeneratedContext / DocumentationIndex）仍然完整可用；
4. **Lightweight**：纯 HTML + CSS + 原生 JS，无框架、无构建、无 npm。

## 重新生成数据

```bash
python3 Documentation/Generator/generate_all.py
```

或单独：

```bash
python3 Documentation/Generator/generate_dashboard_data.py
```

Dashboard 的 HTML/CSS/JS 是手写源文件（非生成），不会被 Generator 覆盖。
