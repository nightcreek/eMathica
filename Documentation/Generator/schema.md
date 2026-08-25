# schema.md — Status.md 数据契约

> 本文件定义 `Modules/<ModuleName>/Status.md` 的机器可读结构，是 Generator 的解析依据。
>
> 实现状态：**Phase 1 + Phase 2 + Phase 3A 已实现**——共享核心 `generator_common.py`
> 提供解析/校验/排序；`generate_roadmap.py`、`generate_dashboard.py`、`generate_ai_context.py`
> 生成产物；`generate_all.py` 统一入口；`check_documentation.py` 校验。
> 均为 Python 3 标准库，无第三方依赖。

## 0. Generator Architecture

```text
generator_common.py               共享核心（解析 / 校验 / 排序，sort 规则 priority→category→module）
    ├── generate_roadmap.py       → eMathica-Roadmap.md   （项目导航；模块节点 click → Modules/<M>/Status.md）
    ├── generate_dashboard.py     → Dashboard.md          （状态查看；表格）
    ├── generate_ai_context.py    → AI/GeneratedContext.md（AI Agent 上下文视图；含架构原则/ADR 摘要/模块依赖）
    ├── generate_dependency_graph.py → Generated/DependencyGraph.md（模块依赖表 + Mermaid graph）
    ├── generate_index.py         → Generated/DocumentationIndex.md（文档导航索引 + Related ADR）
    ├── generate_dashboard_data.py→ Generated/dashboard-data.json（Interactive Dashboard 数据，GENERATED）
    ├── check_documentation.py    （校验；generate_all.py 首步执行）
    ├── check_knowledge_integrity.py（知识完整性校验，含 repository_module_map.json 校验）
    ├── check_dependencies.py     （依赖审计，advisory；映射源 = repository_module_map.json）
    └── check_repo_changes.py     （多仓库变更感知，advisory；映射源 = repository_module_map.json）

generate_all.py                  统一入口：check → integrity → roadmap → dashboard → ai_context
                                  → dependency_graph → dependency_audit → index → dashboard_data
```

## 1. Front Matter（必填）

YAML 块位于文件首部，`---` 包裹。

```yaml
---
module: 模块名            # 字符串，与目录名一致，如 SurfaceRuntime
category: 类别            # 见 §3 白名单
status: 状态              # 见 §2 白名单
progress: 0-100           # 整数，估算完成度
priority: 优先级          # High | Medium | Low
dependencies:             # 可选；本模块依赖的其它模块名列表（生成依赖图）
  - MathEngine
  - GeometryKernel
---
```

## 2. 字段约束

### status（状态白名单）

| 值 | 含义 |
|----|------|
| Planned | 已规划，未开始 |
| Designed | 设计完成，未实现 |
| Implementing | 实现中 |
| Testing | 测试/验证中 |
| Stabilizing | 功能完成，稳定化/回归中 |
| Completed | 完成 |
| Deprecated | 已弃用 |

### category（类别白名单）

`Core Computation` / `Calculator` / `Input` / `Infrastructure` / `Rendering` / `UI` / `Extension` / `Ecosystem`

> 不在白名单内的值：生成器应告警并跳过或按 Unknown 归类。

### progress

- 类型：整数（0–100）。
- 语义：基于文档证据的**估算**，非精确度量。
- 边界：越界（<0 或 >100）→ 生成器报错。

### priority

`High` / `Medium` / `Low` 三值。

### dependencies（可选，Phase 4B）

- 列表字段：`dependencies:` 下用 `  - 模块名` 列出本模块依赖的模块。
- 仅引用存在的模块名；可空（`dependencies: []`）。
- 解析器（`generator_common.parse_front_matter`）支持标量与列表两种写法。
- 用途：生成 `Generated/DependencyGraph.md` 与 AI Context 的 Module Dependencies 节。

### current_version / versions（可选，Phase 6.1B）

- 仅给**有确认版本演进证据**的开发节点使用；普通节点（Version-less）不强制。
- `current_version: V3` 必须显式声明；Generator 不得从版本号/日期自动猜测 current。
- `versions:` 为版本列表：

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

- 校验（`generator_common.validate_versions`，`check_knowledge_integrity.py` 执行）：
  声明 current_version 时 versions 必须非空且含该版本；version id 节点内唯一；每版本 status 合法、
  progress 0-100；**顶层 status/progress 必须与 current_version 条目一致**（节点显示即当前版本）。违规 exit 非零。
- 用途：Dashboard Knowledge Map 的节点标注（`V3 · 35%`）与颜色（按 current version progress）。

## 3. 正文结构（约定，非强制解析）

```
## Current Stage:   # 当前阶段一句话 + 估算说明
## Completed:       # 已完成（列表）
## Developing:      # 进行中（列表）
## Blocked:         # 阻塞项（无则写 Unknown / 无）
## Next:            # 下一步（列表）
```

## 4. 解析示例

```yaml
module: SamplingEngine
category: Core Computation
status: Implementing
progress: 40
priority: High
```

生成器输出一行：

```
| SamplingEngine | Core Computation | Implementing | 40% | High |
```

## 5. 校验规则（生成器实现时）

1. `module` 必须与所在目录名一致。
2. `status`、`category`、`priority` 必须在白名单内。
3. `progress` 为 0–100 整数。
4. 五个正文小节标题必须存在（可空内容，但标题保留）。
5. 解析失败的文件：跳过并记录在生成报告，不阻塞其他模块。

## 6. 扩展预留

- `tags: [a, b]`（可选）：附加标签，如 `deprecated-since: 2026-08`。
- 生成器只读取 front matter 与五个小节标题；正文内容细节（如 Development.md）不参与生成。

## 7. 生成产物（Phase 2）

所有生成产物顶部带 `<!-- GENERATED FILE -->` / `<!-- DO NOT EDIT MANUALLY -->`，禁止手改。
三个生成器排序规则一致：`priority（High→Medium→Low）→ category → module`。

### 7.1 Roadmap — `generate_roadmap.py` → `eMathica-Roadmap.md`

- 内容：Mermaid mindmap（根 `eMathica` → 每个 `module` 一级节点 → `status (progress%)`）+ Status Summary 表。
- **Roadmap Navigation**：模块节点附带 `click <Module> href "Modules/<Module>/Status.md"`，
  点击跳转到对应模块文档；状态节点（`status (progress%)`）不加链接（仅展示）。
- 不含：Bug / Known Issues 明细 / Phase 历史 / 代码 / Commit。

### 7.2 Dashboard — `generate_dashboard.py` → `Dashboard.md`

- 字段：`Module | Category | Status | Progress | Priority`（即 front matter 五字段）。

### 7.3 AI Context — `generate_ai_context.py` → `AI/GeneratedContext.md`

| 小节 | 数据来源 |
|------|----------|
| Project Snapshot | `Knowledge/ProjectIdentity.md`（一句话定位 + 计算器层次） |
| Architecture Principles | `Knowledge/ArchitecturePrinciples.md`（各原则标题） |
| Key Architecture Decisions | `Knowledge/DecisionRecords/ADR-*.md`（仅标题 / Status / Decision 摘要，完整内容跳转 ADR） |
| Module Status | `Modules/*/Status.md`（五字段表） |
| Module Dependencies | `Modules/*/Status.md`（dependencies 字段） |
| Current Development Focus | `AI/ActiveTasks.md`（focus front matter，High Priority + Blocked；无则回退表提取） |
| Known Issues | `AI/KnownIssues.md`（表格提取） |

- 该文件是**生成视图**，不替代人工维护的 `AI/CurrentContext.md`；后者仍是事实来源之一。
- 提取失败（文件缺失/结构变更）时输出占位说明并不阻塞生成。

### 7.4 Dependency Graph — `generate_dependency_graph.py` → `Generated/DependencyGraph.md`

- 输入：各模块 Status.md 的 `dependencies` 字段。
- 输出：依赖表 + Mermaid `graph TD`（`MathEngine --> SamplingEngine` 方向：被依赖 → 依赖者）。

### 7.5 Documentation Index — `generate_index.py` → `Generated/DocumentationIndex.md`

- 输入：`Modules/*`（三件套路径）+ `Knowledge/DecisionRecords/ADR-*.md`。
- 输出：Knowledge 索引、每模块 Design/Development/Status + Related ADR、生成产物索引。
- Related ADR 映射：由 ADR front matter `modules` 字段自动推导（Phase 5A-2，无静态映射）。

### 7.6 Dashboard Data — `generate_dashboard_data.py` → `Generated/dashboard-data.json`（Phase 6 + 6.1）

- 输入：`Modules/*.md`、`Knowledge/*`、`AI/ActiveTasks.md`、`AI/KnownIssues.md`、ADR front matter。
- 输出：`{generated, doNotEdit, project, modules[], developmentNodes[], adrs[], dependencies[], activeTasks[], blocked[], knownIssues[]}`。
- `developmentNodes`（Phase 6.1C）：每模块一个开发节点，含 id/title/module/category/priority/currentVersion/status/progress/
  versions[]/documents/relatedADR；**status 与 progress 取自 current_version 对应版本**（无版本节点取顶层）。
- 顶层含 `"generated": true, "doNotEdit": true` 标记；是 **Generated View**，不是事实来源。
- 供 `Documentation/Dashboard/`（HTML/CSS/JS 只读）渲染；Dashboard 前端不硬编码任何状态。

### 7.7 repository_module_map.json（Phase 6A 单一映射源）

- 形式：`{"path": ["Module", ...]}`（也兼容 `{"repositories": {...}}` 嵌套形式）。
- 同时服务于 `check_dependencies.py`（package→module 代码证据）与 `check_repo_changes.py`（变更感知）。
- 由 `check_knowledge_integrity.py` 校验（JSON 合法 / 模块存在 / 非空 / 无重复）。
