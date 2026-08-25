# Git Hook Integration — Documentation

> eMathica Documentation Roadmap 的 repository-local pre-commit 集成。

## 安装

在包含 `Documentation/`、`.githooks/` 和 `scripts/` 的仓库根执行：

```bash
bash scripts/install-hooks.sh
```

它只配置当前仓库的 `core.hooksPath`，不会自动执行 Git commit，也不会修改源码。

当前工作区的 aggregate root 不是 Git 仓库时，安装脚本会明确失败；应在实际的 Documentation Git 仓库中运行。

## 触发条件

只有以下 staged 文件发生变化时才运行：

```text
Documentation/Modules/**/Status.md
Documentation/Modules/**/Development.md
Documentation/AI/ActiveTasks.md
Documentation/AI/KnownIssues.md
Documentation/Generator/**
Documentation/eMathica-Roadmap.md
```

无相关变化时 Hook 快速跳过，因此无关源码提交不会重新生成 Roadmap。

## 单一入口

Hook 调用：

```bash
python3 Documentation/Generator/validate_and_generate.py
```

内部链路为：

```text
parse_phase_steps.py
    → check_documentation.py
    → generate_roadmap.py
    → check_documentation.py
```

所有步骤必须成功。成功后 Hook 自动执行：

```bash
git add Documentation/eMathica-Roadmap.md
```

`git add` 不会重新触发 pre-commit，因此不会递归。

## 失败行为

以下情况阻止 commit：

- malformed roadmap YAML；
- required field 缺失；
- 非法 status 或 order；
- 重复 Phase / Step ID；
- 无效 dependency target；
- Documentation Validator 失败；
- Generator failure 或 warning / degraded generation。

Generator 的 Roadmap 写入使用 atomic replacement。失败时保留最后一份有效 Roadmap，不写入 partial output。

## 手动执行

```bash
python3 Documentation/Generator/validate_and_generate.py
```

生成文件是 projection，不是 source of truth，并且标记为：

```text
GENERATED FILE
DO NOT EDIT MANUALLY
```

不要手动维护 `Documentation/eMathica-Roadmap.md`。如果手动修改后提交，相关 Roadmap 文件本身会触发 Hook，Generator 将其恢复为 source-derived 内容并重新 staged。

## 紧急绕过

```bash
git commit --no-verify
```

绕过 Hook 不代表 Roadmap 已验证。之后必须重新执行：

```bash
python3 Documentation/Generator/validate_and_generate.py
git add Documentation/eMathica-Roadmap.md
```
