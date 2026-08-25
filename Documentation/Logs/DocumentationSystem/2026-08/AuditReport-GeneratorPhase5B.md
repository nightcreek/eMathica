# Audit Report — Generator Phase 5B

> 日期：2026-08-24
> 范围：CI / 多仓库协作（仓库角色、CI 工作流、变更感知、变更契约、Hook 兼容）
> 约束遵守：未为子仓库创建 Documentation；未将 Warning 升级为 CI Failure；未实现 Interactive Dashboard

---

## 1. 仓库角色（5B-1）

```text
eMathica-main/                     Project Documentation Repository / Root
├── Documentation/                 唯一 Source of Truth（+ .githooks/ + scripts/）
├── eMathica/         ┐
├── SharedLibraries/  ├─ Product / Code Repositories（源码/测试/README，无独立 Documentation System）
├── OpenMathInkCollector/ │
├── eMathica-Hub/     │
└── OpenMathInkDataset/ ┘
```

## 2. 新增文件

| 文件 | 作用 |
|------|------|
| `scripts/ci-documentation.sh` | CI 运行器：Schema → 知识完整性 → 生成 → 漂移检测 |
| `.github/workflows/documentation.yml` | GitHub Actions 模板（根仓库初始化 Git 后启用；含 paths 过滤与变更感知步骤） |
| `Documentation/Generator/CI.md` | CI 命令 / 退出码 / Warning vs Error / 多仓库角色 / 本地 Hook vs CI |
| `Documentation/Generator/repository_module_map.json` | changed repo path → 潜在受影响模块 |
| `Documentation/Generator/check_repo_changes.py` | 多仓库变更感知（advisory）：代码变化但模块文档未变 → WARNING |
| `Documentation/Generator/.gitignore` | 排除 `__pycache__/`、`*.pyc`，避免漂移误报 |

## 3. CI 流程与错误策略（5B-2）

```bash
python3 Documentation/Generator/check_documentation.py
python3 Documentation/Generator/generate_all.py
git diff --exit-code -- Documentation/
```

**Fail（Error）**：Schema 错误 / ADR 非法引用（id 重复、status 非法、modules 不存在）/ Status dependencies 引用不存在 /
ActiveTasks 引用不存在 / 生成失败 / 产物漂移。
**Warning（不阻止）**：文档依赖与代码依赖差异（Dependency Audit）、代码变更未同步模块文档（Repo Change Awareness）。

## 4. 多仓库变更感知（5B-3）

- 映射为 `changed repo path → [modules]`（非架构依赖）；最长前缀匹配；
- 相关模块 `Status.md` / `Development.md` 未随代码变更 → WARNING，第一版不强制失败；
- 已在 GitHub workflow 中集成（`check_repo_changes.py --paths-file /dev/stdin`，`|| true` 保证 advisory）。

## 5. 变更契约（5B-4）

见 `Documentation/Generator/README.md`「文档变更契约」与 `CI.md` §6：
Bug Fix 可选（除非影响 Known Issues/Status/架构事实）；Feature/Phase 必须考虑 Development+Status；
Architecture 必须考虑 Design+ADR+Development+Status；Deprecated/Removed 必须考虑 Status+Development+ADR/Archive。

## 6. 根 Hook 兼容（5B-5）

- `.githooks/pre-commit` 保留「Documentation 不在仓库树内自动跳过」行为；子仓库不复制 Hook；
- 漂移检测列表已加入 `Generated/DependencyAudit.md`；
- 未来根仓库初始化后：`bash scripts/install-hooks.sh` 一键启用。

## 7. 验证结果（临时仓库实测）

| 场景 | 操作 | 结果 |
|------|------|------|
| 1. 文档完整 | 复制完整 Documentation + Package.swift 证据，`bash scripts/ci-documentation.sh` | ✅ **exit 0**（CI pass） |
| 2. 改 Status 未重新生成 | 只提交 `Status.md`（--no-verify），运行 CI | ✅ **exit 1**（漂移 diff 显示 Roadmap/Dashboard 变化） |
| 3. 非法 ADR module | ADR front matter modules 加入 `FakeModule` 后提交，运行 CI | ✅ **exit 1**（知识完整性拦截） |
| 4. 代码变化文档未变 | `check_repo_changes.py --paths SharedLibraries/EMathicaSamplingEngine/... ...` | ✅ **WARNING ×2，exit 0**（advisory 不阻止） |
| 5. 连续生成 | 两次 `generate_all.py` + `git status` | ✅ **无 diff** |

## 8. 后续建议

1. **根仓库初始化**：`eMathica-main` 成为 Git 根后启用 workflow 并运行 `install-hooks.sh`；
2. **CI 触发范围**：当前 workflow 用 paths 过滤（Documentation/、.githooks/、scripts/、workflow 自身）；
3. **变更感知映射收敛**：`repository_module_map.json` 与 `check_dependencies.py` 的 `PACKAGE_TO_MODULE` 建议合并为单一数据源；
4. **PR 评论机器人**（可选）：把 advisory warning 汇总到 PR 评论而非仅日志；
5. Interactive Dashboard 留待后续阶段（本阶段未实现）。
