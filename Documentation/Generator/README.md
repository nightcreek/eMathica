# Documentation Generator

> 目标：从 `Documentation/Modules/*/Status.md`（唯一事实来源）自动生成：
> - `eMathica-Roadmap.md`（项目导航：模块层级 + 当前阶段 + 完成度，Mermaid mindmap 可点击跳转）
> - `Dashboard.md`（开发者阅读的模块状态总览）
> - `AI/GeneratedContext.md`（AI Agent 快速上下文视图：架构原则 / ADR 摘要 / 模块状态与依赖 / 开发焦点 / 已知问题）
> - `Generated/DependencyGraph.md`（模块依赖图）
> - `Generated/DocumentationIndex.md`（文档导航索引）
>
> 实现状态：Phase 1–5（生成器 + Hook + CI）+ Phase 6（结构清理 + Interactive Dashboard）。

## 文件

| 文件 | 作用 |
|------|------|
| `generator_common.py` | **共享核心**：front matter 解析（标量/列表/对象列表）/ 模块加载 / schema 校验 / 统一排序 / ADR 加载 |
| `generate_all.py` | **统一入口**：8 步流程（见下） |
| `generate_roadmap.py` | 生成 `eMathica-Roadmap.md`（GENERATED FILE + Mermaid mindmap + 模块节点 click 导航） |
| `validate_and_generate.py` | Roadmap 单一入口：Phase / Step Parser → Documentation Validator → Roadmap Generator → Validator |
| `generate_dashboard.py` | 生成 `Dashboard.md`（模块状态总览表） |
| `generate_ai_context.py` | 生成 `AI/GeneratedContext.md`（聚合 ProjectIdentity / ArchitecturePrinciples / ADR / Status / Dependencies / ActiveTasks / KnownIssues） |
| `generate_dependency_graph.py` | 生成 `Generated/DependencyGraph.md`（依赖表 + Mermaid graph TD） |
| `generate_index.py` | 生成 `Generated/DocumentationIndex.md`（Related ADR 由 ADR front matter 自动推导，无静态映射） |
| `generate_dashboard_data.py` | 生成 `Generated/dashboard-data.json`（Interactive Dashboard 的只读数据视图，GENERATED） |
| `check_documentation.py` | 校验：模块文件完整性 / Status 元数据合法性 / Roadmap 为生成文件 / **Root Cleanliness（Phase 6.3：Documentation/ 根目录 *.md 白名单 = README.md · Dashboard.md · eMathica-Roadmap.md，开发日志必须移入 Logs/DocumentationSystem/YYYY-MM/）** |
| `check_knowledge_integrity.py` | 校验：ADR id 唯一 / status 合法 / ADR·Status·ActiveTasks 引用模块存在 / repository_module_map.json 合法 |
| `check_dependencies.py` | 依赖审计（advisory）：Package.swift vs Status.md dependencies → `Generated/DependencyAudit.md`（映射源 = repository_module_map.json） |
| `check_repo_changes.py` | 多仓库变更感知（advisory）：changed path → 受影响模块 → 文档未变警告（映射源 = repository_module_map.json） |
| `repository_module_map.json` | **单一映射源**（Phase 6A）：changed repo/package path → 潜在受影响模块（供 check_dependencies 与 check_repo_changes 共用） |
| `schema.md` | Status.md front matter 数据契约（唯一解析依据） |
| `GitHook.md` | Git Hook 集成说明（安装 / 工作流 / 绕过 / CI） |
| `CI.md` | CI 命令 / 退出码 / Warning vs Error / 多仓库角色 / 变更契约 |

运行时仅依赖 Python 3 标准库（无第三方依赖）。

## Generator Architecture

```text
generator_common.py（共享核心：解析 / 校验 / 排序 / ADR）
        │
        ├── generate_roadmap.py          ──► eMathica-Roadmap.md
        ├── generate_dashboard.py        ──► Dashboard.md
        ├── generate_ai_context.py       ──► AI/GeneratedContext.md
        ├── generate_dependency_graph.py ──► Generated/DependencyGraph.md
        ├── generate_index.py            ──► Generated/DocumentationIndex.md
        ├── check_documentation.py       （校验）
        ├── check_knowledge_integrity.py （知识完整性校验）
        ├── check_dependencies.py        ──► Generated/DependencyAudit.md（advisory）
        └── check_repo_changes.py        （多仓库变更感知，advisory）

generate_all.py（统一入口）：
  check_documentation → check_knowledge_integrity → roadmap → dashboard → ai_context
  → dependency_graph → dependency_audit → index → dashboard_data
```

## Interactive Dashboard（Phase 6）

- 目录：`Documentation/Dashboard/`（index.html + dashboard.css + dashboard.js + README.md，纯 HTML/CSS/JS）。
- 数据：`Generated/dashboard-data.json`（由 `generate_dashboard_data.py` 生成，GENERATED · DO NOT EDIT）。
- Dashboard 是**只读生成视图**，不保存任何状态；前端不硬编码模块/ADR/任务。
- 运行：`cd Documentation && python3 -m http.server 8080` → http://localhost:8080/Dashboard/。
- 详见 `Documentation/Dashboard/README.md`。

公共逻辑只存在于 `generator_common.py`；各生成器不复制 parser / loader / validator。

## 工作流

```text
Modify Status.md
        ↓
Run generate_all.py
        ↓
Review Generated Files
        ↓
Commit
```

具体步骤：

1. 修改 `Documentation/Modules/<Module>/Status.md` 的 front matter（module / category / status / progress / priority / dependencies 可选）。
2. 一次完成校验与生成：

   ```bash
   python3 Documentation/Generator/generate_all.py
   ```

   （等价于依次运行 check_documentation.py → generate_roadmap.py → generate_dashboard.py → generate_ai_context.py → generate_dependency_graph.py → generate_index.py）
3. 人工 Review 生成产物：`eMathica-Roadmap.md` / `Dashboard.md` / `AI/GeneratedContext.md` / `Generated/DependencyGraph.md` / `Generated/DocumentationIndex.md`。
4. Commit。

## 生成规则（摘要）

- 三个产物顶部均带 `<!-- GENERATED FILE -->` / `<!-- DO NOT EDIT MANUALLY -->`，禁止手改。
- 排序统一：`priority（High→Medium→Low）→ category → module`（由 `generator_common.sort_modules` 保证三产物一致）。
- **Roadmap 定位：项目导航**。Mermaid mindmap 的模块节点带 `click <Module> href "Modules/<Module>/Status.md"` 跳转；状态节点（如 `Implementing (35%)`）不加链接（仅展示）。不含 Bug / Issue / Phase 历史。
- **Dashboard 定位：状态查看**。保持表格形式（Module / Category / Status / Progress / Priority）。
- **AI Context 定位：AI Agent 上下文**。Project Snapshot ← `Knowledge/ProjectIdentity.md`；Architecture Principles ← `Knowledge/ArchitecturePrinciples.md`；Key Architecture Decisions ← `Knowledge/DecisionRecords/ADR-*.md`（仅标题/Status/摘要）；Module Status + Dependencies ← `Modules/*/Status.md`；Current Development Focus ← `AI/ActiveTasks.md`（focus front matter）；Known Issues ← `AI/KnownIssues.md`。不替代人工维护的 `AI/CurrentContext.md`。
- **Dependency Graph 定位：模块关系**。`Generated/DependencyGraph.md` 由 Status.md `dependencies` 字段生成（依赖表 + Mermaid graph TD）。
- **Documentation Index 定位：查找导航**。`Generated/DocumentationIndex.md` 提供模块 → Design/Development/Status + Related ADR（映射见 `generate_index.py` 的 `MODULE_ADR_MAP`）。

## 校验规则

`check_documentation.py` 检查：

1. 每个 `Modules/<Name>/` 必须有 `Design.md` / `Development.md` / `Status.md`。
2. `Status.md` front matter 五字段存在且取值合法（白名单见 `schema.md`）。
3. `eMathica-Roadmap.md` 包含 `GENERATED FILE` 标记。

## 文档变更契约（5B-4）

| 变更类型 | 文档要求 |
|----------|----------|
| Bug Fix | 通常可选；影响 Known Issues / Status / 架构事实时必须更新 |
| Feature / Phase Change | 必须考虑 `Development.md` + `Status.md` |
| Architecture Change | 必须考虑 `Design.md` + ADR + `Development.md` + `Status.md` |
| Deprecated / Removed Feature | 必须考虑 `Status` + `Development` + ADR / Archive |

原则：人工只维护事实源（`Modules/*/Status.md`、`Knowledge/*`、`AI/ActiveTasks.md` front matter）；
生成产物由 Generator 产出，不手改。

## Git 集成

- Hook 脚本与安装方式见 `GitHook.md`（仅在相关 staged Documentation 输入变化时运行）。
- 安装（可选）：`scripts/install-hooks.sh`（配置 `git config core.hooksPath .githooks`）。
- 手动执行：`python3 Documentation/Generator/validate_and_generate.py`。
- CI 命令 / 退出码 / 多仓库角色见 `CI.md`；CI 运行器：`scripts/ci-documentation.sh`。
