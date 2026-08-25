# Audit Report — Generator Phase 6.1

> 日期：2026-08-24
> 范围：Version-Aware Interactive Development Knowledge Map
> 约束遵守：未修改 Swift 业务代码；未从文件名/日期猜测 current version；未用历史版本覆盖当前状态；
> 未对所有节点强制版本；未用历史平均 progress；未创建 Dashboard 专属人工数据；未引入框架/后端/数据库

---

## 6.1A — Development Node & Version Data Audit

重点读取：`Modules/{SurfaceRuntime,SamplingEngine,Notebook,PlaneCalculator,MathEngine}/Development.md` 与 `Status.md`、
`Knowledge/DecisionRecords/ADR-004`（Surface Runtime V3）、`ADR-005`（Sampling）。

| Module | Development Node | Version Info Available | Current Version Confirmed | Evidence |
|--------|------------------|------------------------|---------------------------|----------|
| SurfaceRuntime | Surface Runtime（V1 交互 / V2 Efficient / V3 生产） | ✅ V1/V2/V3 | ✅ **V3** | ADR-004；Development.md Phase 8A-2.5A（V1/V2 legacy 清理 2026-08-16）；Status.md Current Stage |
| SamplingEngine | 统一采样（Phase 2A–2F 为主轴） | ✗ 无版本编号 | Unknown | Development.md 按 Phase 组织；仅 surface-mesh 层有 `SurfaceMeshStitcherV2` legacy（非模块版本） |
| Notebook | Notebook Workspace（MVP → Core 包 → UnifiedCanvas） | ✗（schema v2 为文档 schema，非模块版本） | Unknown | Development.md 三 Phase |
| PlaneCalculator | Plane MVP 主闭环 | ✗ | Unknown | Development.md Phase 0–2 + 2026-06 能力差距审计 |
| MathEngine | MathCore / CAS / Math Analysis | ✗ | Unknown | Development.md Phase 0–1.5 |
| 其余 9 模块 | 模块级开发节点 | 无版本证据 | Unknown | 未发现版本演进描述 |

**结论**：仅 SurfaceRuntime 具有确认的版本演进（V1/V2 Deprecated、V3 现行）。其余模块保持 **Version-less 节点**，
不自行补版本。Development Node 定义：每模块一个长期开发节点（模块即节点）；ADR-004 中提及的 Preview Runtime /
Mesh Pipeline 等为 V3 能力描述，无独立状态文档，不生成独立节点（遵守「不要自动生成不存在的开发节点」）。

## 6.1B — Version-Aware Documentation Schema

- `Modules/SurfaceRuntime/Status.md` 新增（最小侵入，置于既有 front matter）：

```yaml
current_version: V3
versions:
  - version: V1
    status: Deprecated
    progress: 100
  - version: V2
    status: Deprecated
    progress: 100
  - version: V3
    status: Implementing
    progress: 35
```

- `generator_common.validate_versions`（共享校验）：
  current_version 必须在 versions 中；version id 节点内唯一；每版本 status 合法、progress 0-100；
  **顶层 status/progress 与 current_version 条目一致**（强制「节点显示即当前版本」）。
- `check_knowledge_integrity.py` 新增 `check_status_versions`，违规 exit 非零。
- Version-less 节点合法，不强制版本。未建立第二套数据库。

## 6.1C — Development Node Structured Data

`generate_dashboard_data.py` 输出 `developmentNodes[]`（14 个，每模块一个）：

```json
{
  "id": "SurfaceRuntime", "title": "Surface Runtime", "module": "SurfaceRuntime",
  "category": "Rendering", "priority": "High",
  "currentVersion": "V3", "status": "Implementing", "progress": 35,
  "versions": [ {"version": "V1", "status": "Deprecated", "progress": 100}, ... ],
  "dependencies": [...], "documents": {...}, "relatedADR": [...]
}
```

- **节点顶部 status/progress 必须来自 current_version 对应版本**（`node_current()`）；无版本节点取顶层。
- 标题为 camelCase → 空格显示变换（OpenMathInk 例外），非事实数据。
- `project.developmentNodeCount` 已加入概览。

## 6.1D–I — Knowledge Map 前端

- 默认入口改为 **Knowledge Map**；Overview / Modules / Dependencies / Development / Known Issues / ADRs / Search 保留。
- 层级：Project（eMathica）→ Category（列）→ Development Node；**所有节点默认可见**，分类可折叠。
- 节点视觉（6.1E）：中性背景 + progress 边框色 + 左侧 5px 状态条 + 极浅 tint（opacity 0.07）；
  进度色为红(0%)→黄(50%)→绿(100%) **连续插值**（`progressColor`），**不写死 status→颜色**。
- 节点标注：有版本 → `V3 · 35%`；无版本 → `35%`；完整 status 点击后显示。
- 交互（6.1F/G）：点击节点 → 右侧详情面板（Current Version / Status / Progress / Priority / Versions / Dependencies /
  Dependents / Active Tasks / Known Issues / Related ADR / Documents）；Versions 区可点击历史版本（仅显示结构化信息 +
  指向 Development.md，不生成虚假内容）；拖动平移 / 滚轮缩放 / Reset View / 分类折叠。
- 依赖高亮（6.1H）：选中节点 → 无关节点降透明（opacity .18）；dependencies 入边虚线、dependents 出边点线，低饱和色。
- 搜索（6.1G）：节点 / 版本 / 模块 / ADR / 任务 / 问题；节点命中 → `locateNode` 自动展开父分类、平移缩放居中、高亮并打开详情。
- 技术栈（6.1K）：纯 HTML/CSS/Vanilla JS/SVG，无 D3、无框架、无构建。

## 6.1J — Data & Generator Integration

- `generate_dashboard_data.py` 已输出 developmentNodes；`generate_all.py` 流程不变（dashboard_data 步骤已含）；
- `.githooks/pre-commit` 漂移检测已含 `dashboard-data.json`；CI（`git diff --exit-code -- Documentation/`）自动覆盖；
- `check_knowledge_integrity.py` 已含版本校验——Hook / CI 无需重新设计。

## 6.1L — Validation Scenarios

| 场景 | 结果 |
|------|------|
| 1. Version Selection（V2=100 / V3=40 / current=V3） | ✅ 节点 = `V3 · 40%`（临时副本实测）；`progressColor(40)` 偏红黄非绿（node 断言） |
| 2. Completed Latest（V3=100） | ✅ `progressColor(100) = rgb(40,160,80)` 绿（node 断言） |
| 3. No Version（CAS 75%） | ✅ `nodeTopText` → `75%`，无版本标注 |
| 4. Unknown Version | ✅ 保持 Version-less（PlaneCalculator：currentVersion=null、versions=[]） |
| 5. Click Expand | ✅ 详情面板含全部 11 项内容（代码路径 + 数据字段完备） |
| 6. Search Locate | ✅ doSearch 含节点/版本命中 → locateNode（展开分类/居中/高亮/选中） |
| 7. Deterministic | ✅ 连续 generate_all 无 diff |
| 8. CI / Hook 漂移 | ✅ 改 `current_version`→V4（不在 versions）→ CI exit 1（integrity 拦截）；合法改版未重新生成 → CI exit 1（dashboard-data 漂移） |

静态服务器实测：`Dashboard/index.html`、`dashboard.js`、`dashboard.css`、`Generated/dashboard-data.json` 全部 HTTP 200。

## 核心验收标准达成

> **节点存在表示开发内容存在；节点颜色表示当前版本开发进度；Version 标注表示当前开发代际；点击节点才展示完整知识。**

- 14 个开发节点默认全部可见，颜色按各自 current_version 的 progress；
- SurfaceRuntime 标注 `V3 · 35%`（V1/V2 仅存在于详情 Versions 区，不影响节点颜色）；
- 其余节点无版本标注，仅 `progress%`。

## 已知限制 / 后续

1. **每模块一个开发节点**：数据模型已支持未来子节点（`developmentNodes[].module` 关联），当前按审计结论为 1:1；
   若后续出现确认的独立子节点（如 Preview Runtime），在 Status.md 中建立对应节点文档后即可进入地图。
2. **历史版本仅结构化信息**：版本级详情依赖模块 Development.md 内的对应小节，当前未逐版本拆分文档；
   点击历史版本仅显示 status/progress + 跳转链接，不生成虚假内容。
3. **布局为分类列布局**：节点重叠不涉及（列内纵向排布）；依赖跨列连线在缩放较小时可能拥挤，属已知视觉权衡。
4. **版本校验含「顶层与当前版本一致」**：新增版本条目或改当前版本时需同步顶层 status/progress，否则 integrity 报错
   （有意为之，强制单一当前状态）。
