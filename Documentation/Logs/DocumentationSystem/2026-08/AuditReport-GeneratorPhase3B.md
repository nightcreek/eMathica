# Audit Report — Generator Phase 3B

> 日期：2026-08-24
> 范围：Git Hook 集成（pre-commit 自动校验 + 自动生成 + 产物漂移检测）
> 约束遵守：未修改 Swift 源码 / Package.swift / 测试 / 业务代码 / Status.md 数据内容；
> 未自动修改任何用户 Git 配置（安装脚本仅提供，不主动运行于用户仓库）

---

## 1. Hook 设计

### 文件

```text
eMathica-main/
├── .githooks/
│   └── pre-commit            ← 钩子脚本（可执行，随工作区版本化）
└── scripts/
    └── install-hooks.sh      ← 安装脚本（可选，配置 core.hooksPath）
```

采用 `.githooks/` 而非 `.git/hooks/`（后者不进入 Git，无法随仓库分发）。

### pre-commit 流程

```text
git commit
    ↓
1. check_documentation.py      —— Schema 校验（失败 → 阻止）
    ↓
2. generate_all.py             —— 重新生成 Roadmap / Dashboard / AI/GeneratedContext
    ↓
3. git diff --exit-code        —— 检测生成产物漂移（有变化 → 阻止 + 提示）
    ↓
commit allowed
```

### 关键设计点

- **跳过场景**：`Documentation/` 不在当前仓库树内时（如 eMathica / SharedLibraries 等子仓库提交）自动跳过；
- **确定性输出**：为配合漂移检测，三个生成器已移除时间戳（输出与输入一一对应，重复生成无 diff）；
- **路径归一化**：`pwd -P` 解析物理路径，避免 `/tmp → /private/tmp` 这类符号链接导致比较失败；
- **绕过通道**：`git commit --no-verify`。

### 安装方式

```bash
bash scripts/install-hooks.sh      # 或手动：git config core.hooksPath .githooks
```

安装脚本只在主动运行时才写 Git 配置；本任务未在用户仓库执行。

> 说明：eMathica-main 工作区本身当前不是 Git 仓库；钩子面向「仓库根 = eMathica-main
> 且包含 Documentation/」的仓库设计（初始化仓库后运行安装脚本即可生效）。

## 2. 验证结果（临时仓库实测）

在 `/tmp` 临时 Git 仓库中复制 `.githooks/pre-commit` 与 `Documentation/` 完整结构，
配置 `core.hooksPath` 后逐场景实测：

| 场景 | 操作 | 结果 |
|------|------|------|
| 初始提交 | `git add -A && git commit` | ✅ 钩子三步通过，提交成功 |
| 场景1（正常） | 修改 Status.md + 重新生成产物 + 全部暂存后提交 | ✅ 钩子通过，提交成功 |
| 场景2（Schema 错误） | `status: Bogus` 暂存提交 | ✅ **阻止提交**（check 失败，HEAD 未变） |
| 场景3（产物漂移） | 只暂存 Status.md（未含生成产物） | ✅ **阻止提交**（提示 `Generated files changed` + `git add` 指引，HEAD 未变） |

## 3. 已知问题与处理

- 测试中曾出现 `$VAR` 后紧跟全角标点（如 `），`）被 bash 解析进变量名导致 `unbound variable`：
  已统一改为 `${VAR}` 花括号形式（`.githooks/pre-commit` 与 `scripts/install-hooks.sh` 均已修复）。
- 生成器时间戳问题：重生成必然改变输出 → 钩子永远阻止提交。已移除三处时间戳，输出确定性验证通过
  （连续两次 `generate_all.py` 产物 diff 为空）。

## 4. 后续 CI 建议

CI 无需安装钩子，按相同顺序直接执行：

```bash
python3 Documentation/Generator/check_documentation.py
python3 Documentation/Generator/generate_all.py
git diff --exit-code -- Documentation/eMathica-Roadmap.md \
  Documentation/Dashboard.md \
  Documentation/AI/GeneratedContext.md
```

任一命令非零即 CI 失败。建议在仓库根 CI 或 eMathica-Hub 中挂载，保证提交内容与生成产物一致。

## 5. 文档

- `Documentation/Generator/GitHook.md`：安装方式 / 工作流程（三种情况）/ 绕过（`--no-verify`）/ CI 用法 / `EMATHICA_DOC_ROOT` 环境变量。
- `Documentation/Generator/README.md`：Git 集成一节指向 GitHook.md。

## 6. Phase 3 完成状态

Documentation Intelligence System 升级为 **Self Maintaining Documentation System**：

- 单一事实来源：`Modules/*/Status.md`；
- 自动生成：`generate_all.py`（Roadmap / Dashboard / AI/GeneratedContext）；
- 自动检查：`check_documentation.py`；
- Git 集成：`.githooks/pre-commit`（校验 → 生成 → 漂移检测 → 阻止/放行）；
- AI 快速上下文入口：`AI/GeneratedContext.md`。
