# Audit Report — Dashboard Phase 6.2（Information Architecture Consolidation）

> 日期：2026-08-24
> 范围：Dashboard 信息架构收敛 + 依赖关系语义统一 + Detail Panel 压缩与分组
> 约束遵守：未修改 Swift 业务代码 / Documentation Knowledge Model / Status·Development·ADR 事实内容 /
> Generator 基础架构 / Version-aware 规则；`dashboard-data.json` 未改动

---

## 变更文件

仅修改 `Documentation/Dashboard/`：`index.html`、`dashboard.css`、`dashboard.js`、`README.md`。
Generator 与数据未改动（现有数据足以完成合并）。

## Removed Views（已移除的独立页面）

| 页面 | 去向 |
|------|------|
| Overview | 收敛为 Knowledge Map 顶部**轻量 Summary**（`14 Development Nodes · 4 High Priority · …`，一行小字，不抢主视觉） |
| Modules | Knowledge Map 即 Module/Node Browser（点击节点 → 详情） |
| Dependencies | 依赖探索直接进入 Knowledge Map（选中节点显示） |
| Known Issues | 并入 **Issues & Decisions → Issues** 子页 |
| ADRs | 并入 **Issues & Decisions → Decisions** 子页 |

对应 JS/CSS/HTML 清理：`renderOverview` / `renderModules` / `showModuleDetail` / `renderDeps` / `highlightDep` /
`renderADRs` / `renderIssues`（旧版）及 `.cards/.card/.grid/.mcard/.dep-canvas/.dep-node/.dep-edge/.quicklinks/.detail`
等样式全部移除；残留引用检查为空。

## New Information Architecture（§2）

```text
Knowledge Map          ← 结构 / Category / 节点 / 版本 / 进度 / 依赖关系 / 详情 / 轻量 Summary
Development            ← 当前开发活动（High Priority / Active Tasks / Blocked）
Issues & Decisions     ← Issues | Decisions（内部子 Tab）
```

全局 Search 保留在顶部（非独立页面）。

## Dependency Semantics（§7）

- **默认状态**：只显示层级线（eMathica→Category→Node，中性实线，无箭头）；依赖线默认不绘制（`kmDep` 为空）。
- **选中节点后**：显示依赖线并带**方向箭头**——
  - `dep-line`：低饱和实线 + 箭头，`dependency ──▶ 选中节点`；
  - `dpt-line`：点线 + 箭头，`选中节点 ┄┄▶ dependent`。
- **方向全局固定**：箭头指向依赖者/消费者（`MathEngine ──▶ Notebook`）；DATA 中 `{from: dependency, to: dependent}` 与此一致。
- **Legend（§7.5）**：选中节点时显示文字 Legend `Depends on / Dependent`（`#depLegend`），不只靠颜色/线型。

## Detail Panel Refinement（§11–14）

- 紧凑头：`Surface Runtime / Implementing / V3 · 35% · High Priority`（或 `15% · Medium Priority`）；
- 分组顺序：Development → Dependencies → Tasks → Issues → Decisions → Documents；
- 可折叠：Dependencies/Tasks/Issues/Decisions/Documents 带折叠头（默认 Development、Dependencies 展开，其余收起）；
- 空节不显示（`detailSection` 检测空 body 返回 null）；**Version-less 节点隐藏整个 Versions 区**（仅 `versions.length>0` 显示）。

## Issues & Decisions（§9）

- 内部子 Tab `Issues | Decisions`（`showIDTab`）；
- Issues：KnownIssues 表格 + **Module filter** + Search；Decisions：ADR 列表（ID/标题/状态/相关模块/摘要）+ ADR 搜索。

## Search Routing（§15）

Node/Version → Knowledge Map（locate）；Task → Development；Issue → Issues；ADR → Decisions。

## Validation（§18 场景）

| 场景 | 结果 |
|------|------|
| 1. 顶部仅 3 Tab | ✅ `data-tab` 只有 map/dev/issues；Overview/Modules/Dependencies/Known Issues/ADRs 无独立 Tab |
| 2. KM 承担原 Overview/Modules/Dependencies 职责 | ✅ 轻量 Summary + 节点浏览 + 选中依赖探索 + 详情 |
| 3. 默认不显示大量依赖线 | ✅ `kmDep` 默认为空；仅 `selectNode` 后填充 |
| 4. 点击 Notebook 显示 `MathEngine → Notebook` 等 | ✅ 数据验证：Notebook depends on [WorkspaceInfrastructure, MathEngine, DocumentAndExport, CommandSystem]；`dep-line` 由 dependency 指向选中节点（箭头向依赖者） |
| 5. Legend 明确解释 | ✅ `#depLegend`：`Depends on / Dependent`（选中时显示） |
| 6. Version-less 不显示空 Versions | ✅ `PlaneCalculator versions=[]` → Development 节不渲染 Versions |
| 7. Issues / Decisions 正常工作 | ✅ 内部子 Tab + 模块过滤 + 两处搜索 |
| 8. 全局搜索按类型路由 | ✅ Node→map / Task→dev / Issue→issues / ADR→decisions |

额外：`node --check` 通过；静态服务器四资源 HTTP 200；Generator 未改动、连续 `generate_all.py` 无 diff。

## Final Acceptance

信息架构从「多个平级功能页面」收敛为：

```text
Knowledge Map → 项目结构与关系
Development → 当前开发活动
Issues & Decisions → 问题与架构决策
```

## Known Limitations

1. `Issues` 模块过滤基于「单元格包含模块名」匹配（与 Phase 6 相同），非精确字段；后续可给 KnownIssues.md 增加结构化 front matter。
2. 依赖 Legend 仅在选中节点时显示（符合 §7.5「选中节点时显示」）；未选中时无依赖相关图例。
3. 详情面板 Tasks/Issues/Decisions/Documents 默认折叠，用户需点击展开——符合 §14「其他根据是否有数据决定」的收起默认。
