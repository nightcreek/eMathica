# Audit Report — Generator Phase 6

> 日期：2026-08-24
> 范围：结构清理（映射单一来源）+ Interactive Documentation Dashboard（只读生成视图）
> 约束遵守：未 `git init`、未修改用户 Git remote/config、未自动运行 install-hooks.sh、
> 未引入任何前端框架 / npm / Node 构建；Dashboard 未成为新事实来源

---

## 6A — Structural Cleanup

### 6A-1/6A-2 Repository → Module Mapping Single Source

- `repository_module_map.json` 成为 **唯一映射事实源**（`{"path": ["Module", ...]}`，兼容 `{"repositories": {...}}` 嵌套形式）。
- `check_dependencies.py` 的硬编码 `PACKAGE_TO_MODULE` **已删除**，改为从映射文件构造 package→module；
- `check_repo_changes.py` 改用共享加载器（`generator_common.load_repository_module_map`）；
- 最终：`repository_module_map.json → check_dependencies.py + check_repo_changes.py`。

### 6A-3 Mapping Validation

- `generator_common` 新增 `load_repository_module_map` / `validate_repository_module_map`（共享 validator）；
- `check_knowledge_integrity.py` 新增 RepoMap 检查：JSON 合法 / 模块存在 / 列表非空 / 无重复条目，违规 **exit 非零**。

### 6A-4 Root Git Deployment Boundary

- 复核 `.githooks/pre-commit`、`scripts/install-hooks.sh`、`scripts/ci-documentation.sh`、`.github/workflows/documentation.yml`
  全部以 `eMathica-main/` 为根（路径取脚本父目录 / `pwd -P`）；
- `install-hooks.sh` 路径归一化统一为 `pwd -P`；
- **未执行** `git init` / 修改 remote / 修改 config / 自动安装 Hook —— 仅 Deployment Readiness。

### 6A 验证

`check_knowledge_integrity`（含 RepoMap）exit 0 · `check_dependencies` advisory · `check_repo_changes` advisory ·
`generate_all` exit 0 · 连续生成无 diff ✅

## 6B — Interactive Documentation Dashboard Foundation

### 新增：`generate_dashboard_data.py` → `Generated/dashboard-data.json`

- 顶层标记：`"generated": true, "doNotEdit": true, "source": ...`（GENERATED · DO NOT EDIT）；
- 结构：`project`（moduleCount / highPriorityCount / activeTaskCount / blockedCount / adrCount）、
  `modules[]`（name/category/status/progress/priority/dependencies/documents/relatedADR）、
  `adrs[]`、`dependencies[]`（from→to 边）、`activeTasks[]`、`blocked[]`、`knownIssues[]`（表格原样提取，不发明字段）；
- 数据全部来自现有 Structured Documentation，**没有** 新建人工事实源。

### 新增：`Documentation/Dashboard/`

- `index.html` + `dashboard.css` + `dashboard.js` + `README.md` —— 纯 HTML/CSS/Vanilla JS，零依赖；
- 运行：`cd Documentation && python3 -m http.server 8080` → http://localhost:8080/Dashboard/；
- 数据通过 `fetch('../Generated/dashboard-data.json')` 加载；`file://` 下浏览器阻止 fetch，README 已注明需静态服务器。

## 6C — Dashboard Interaction & Navigation

| 视图 | 内容 |
|------|------|
| Overview | 模块数 / High Priority / Active Tasks / Blocked / ADR 数 + 快捷导航 |
| Modules | category / status / priority 过滤 + 卡片网格；点击展开详情（状态/进度/依赖/Related ADR/Active Tasks/Known Issues/Design·Development·Status 文档跳转） |
| Dependencies | 分层 SVG 依赖图（无框架）；点击节点高亮 dependencies（入边）与 dependents（出边） |
| Development | High Priority（Active 任务）+ Blocked，按模块过滤 |
| Known Issues | 来自 KnownIssues.md 表格，支持搜索 |
| ADRs | ID / 标题 / 状态 / 相关模块 / Decision 摘要，点击跳转 ADR Markdown |
| Search | 本地字符串搜索（模块 / ADR / 任务 / 问题），点击结果跳转对应视图 |

- Roadmap 的 Mermaid click 导航保留，Dashboard 不替代 Roadmap；
- 前端零硬编码：模块列表 / ADR 映射 / 依赖 / 任务状态全部来自 `dashboard-data.json`。

## 6D — Generator / Git / CI Integration

- `generate_all.py` 9 步流程：`check → integrity → roadmap → dashboard → ai_context → dependency_graph → dependency_audit → index → dashboard_data`；
- `.githooks/pre-commit` 漂移检测列表新增 `Generated/dashboard-data.json`；Dashboard HTML/CSS/JS 是手写源文件，**不参与生成与漂移检测**；
- `scripts/ci-documentation.sh` / workflow 的 `git diff --exit-code -- Documentation/` 已覆盖 dashboard-data 漂移（无需改动）。

### 6D 验证（临时副本 + 真实工作区）

| 场景 | 结果 |
|------|------|
| 1. Dashboard Data 生成 | ✅ `generate_all` exit 0 |
| 2. 改 Status 进度 75→77 | ✅ dashboard-data 中 MathEngine progress=77 |
| 3. 新增 ADR-007（Proposed，modules=[OpenMathInk]） | ✅ 自动进入 dashboard-data.adrs，含标题/状态/模块/摘要 |
| 4. 新增 ActiveTask（OpenMathInk，Active） | ✅ 自动进入 activeTasks，activeTaskCount 更新 |
| 5. 连续两次 generate_all | ✅ 无 diff |

静态服务器连通性：`curl --noproxy '*'` 下 `dashboard-data.json` / `Dashboard/index.html` / `js` / `css` 均 200。

## 最终系统形态

```text
Structured Knowledge → Integrity Validation → Generator
    ├── Roadmap · Dashboard.md · AI Context · DependencyGraph · DependencyAudit · Index
    └── dashboard-data.json（GENERATED）→ Interactive Dashboard（只读）
Git Hook（pre-commit 校验 + 生成 + 漂移检测）· CI（ci-documentation.sh + workflow）· Multi-Repo Awareness
```

## Non-Goals 确认

未实现：编辑功能 / AI Chatbot / 自动改 Status·ADR / 自动生成开发计划 / 后端 / 数据库 /
npm·React 工程 / eMathica App 内置 Dashboard / 自动初始化根 Git / 修改用户 Git remote/config。

## 已知限制 / 后续

1. **Dashboard 需静态服务器**：`file://` 直开会因浏览器限制无法加载 JSON（README 已说明）；如需 file:// 支持可后续将数据以 `<script>` 内联（会引入第二个生成文件，权衡后未做）。
2. **依赖图布局为简单分层**：节点重叠时可能拥挤；后续可做简单力导向或按类别分列。
3. **Known Issues 按「单元格包含模块名」匹配**：非精确；后续可给 KnownIssues.md 增加结构化 front matter 精确关联。
4. **进度为估算值**（与 Status.md 一致）：Dashboard 不计算任何未定义的项目总百分比。
