# CI / Multi-Repository Collaboration — eMathica Documentation

> Phase 5B。说明 Documentation 的 CI 校验、多仓库协作规则与本地 Hook 职责。
> 相关文件：`scripts/ci-documentation.sh`、`.github/workflows/documentation.yml`、
> `check_repo_changes.py`、`repository_module_map.json`。

---

## 1. 多仓库角色（5B-1）

```text
eMathica-Hub/                            ← Project Documentation Repository / Root
├── Documentation/                       唯一 Documentation Intelligence System（Source of Truth）
├── .githooks/                           pre-commit 钩子
└── scripts/                             install-hooks.sh / ci-documentation.sh

eMathica/         ┐
SharedLibraries/  ├─ Product / Code Repositories
OpenMathInkCollector/ │   只负责：源码 / 测试 / README / 仓库基础说明
eMathica-Hub/     │   不建立独立 Documentation Intelligence System
OpenMathInkDataset/ ┘
```

- Documentation 只有一个 Source of Truth：`eMathica-Hub/Documentation/`。
- 子仓库不复制 Documentation 目录，也不安装完整 Hook（见 §5）。

## 2. CI 执行命令（5B-2）

```bash
python3 Documentation/Generator/check_documentation.py
python3 Documentation/Generator/generate_all.py
git diff --exit-code -- Documentation/
```

本地等价：`bash scripts/ci-documentation.sh`（1 Schema 校验 → 2 知识完整性 → 3 生成 → 4 漂移检测）。

## 3. 退出码与 Error / Warning 策略

| 命令 | 非零含义 | 分类 |
|------|----------|------|
| `check_documentation.py` | Schema 错误（status/category/priority/progress/字段缺失、Roadmap 非生成文件） | **Error** |
| `check_knowledge_integrity.py` | ADR id 重复 / status 非法 / 引用不存在模块 / Status dependencies 引用不存在模块 / ActiveTasks 引用不存在模块 | **Error** |
| `generate_all.py` | 任一生成器执行失败 | **Error** |
| `git diff --exit-code -- Documentation/` | 生成产物漂移（未提交重新生成的产物） | **Error** |
| `check_dependencies.py`（Dependency Audit） | 恒 0；输出 Confirmed / Documentation-only / Possible Missing / Unknown | **Warning only** |
| `check_repo_changes.py` | 恒 0；代码变化但模块文档未变化 → WARNING | **Warning only** |

原则：Schema / 非法引用 / 漂移 → 阻止；文档依赖与代码依赖的差异、代码变更未同步文档 → 只警告。

## 4. 多仓库变更感知（5B-3）

- `repository_module_map.json`：`changed repo path → potentially affected documentation module`（不是架构依赖）。
- `check_repo_changes.py`：输入 git diff 路径，输出受影响模块警告；若 `Modules/<M>/Status.md` /
  `Development.md` 未随代码变更，提示评估是否更新文档。第一版不强制失败。

## 5. 本地 Hook 与远程 CI 职责

| | 本地 pre-commit（`.githooks/pre-commit`） | 远程 CI（`documentation.yml`） |
|---|---|---|
| 触发 | `git commit` | push / PR |
| 内容 | staged Roadmap 输入变化时：`validate_and_generate.py` → 自动 stage Roadmap | CI 可直接运行同一入口，并按需要增加多仓库变更感知 |
| 范围 | 仓库根包含 `Documentation/` 时生效；子仓库提交自动跳过（5B-5） | 根仓库 CI 运行 |
| 绕过 | `git commit --no-verify` | 无法绕过（除非跳过 CI） |

- 子仓库不复制完整 Hook：`Documentation` 不在其树内时，根 Hook 自动跳过。
- 在实际的 Documentation Git 根中：`bash scripts/install-hooks.sh` 一次性启用；当前 aggregate 工作区不是 Git 根时，安装脚本会明确拒绝。

## 6. 变更契约（5B-4）

| 变更类型 | 文档要求 |
|----------|----------|
| Bug Fix | 通常可选；影响 Known Issues / Status / 架构事实时必须更新 |
| Feature / Phase Change | 必须考虑 `Development.md` + `Status.md` |
| Architecture Change | 必须考虑 `Design.md` + ADR + `Development.md` + `Status.md` |
| Deprecated / Removed Feature | 必须考虑 `Status` + `Development` + ADR / Archive |

原则：人工只维护事实源（`Modules/*/Status.md`、`Knowledge/*`、`AI/ActiveTasks.md` front matter）；
生成产物由 Generator 产出，不手改。
