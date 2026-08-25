#!/usr/bin/env bash
# ============================================================================
# eMathica Documentation Git Hook 安装脚本（可选）
#
# 作用：配置当前仓库 core.hooksPath = .githooks，使 pre-commit 钩子生效。
#
# 用法：
#   bash scripts/install-hooks.sh
#
# 注意：
#   - 本脚本只在你主动运行时才修改 Git 配置；不会被自动执行。
#   - 适用于「仓库根 = eMathica-main」的仓库（即 Documentation/ 所在仓库）。
#   - eMathica-main 工作区本身暂不是 Git 仓库时，脚本会提示并退出。
#   - 子仓库（eMathica / SharedLibraries 等）不包含 Documentation，无需安装。
# ============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(git -C "$SCRIPT_DIR/.." rev-parse --show-toplevel 2>/dev/null || true)"

if [ -z "$REPO_ROOT" ]; then
  echo "错误：${SCRIPT_DIR}/.. 不在 Git 工作树中，无法安装钩子。"
  echo "请从包含 Documentation/、.githooks/ 和 scripts/ 的仓库根运行此脚本。"
  exit 1
fi

cd "$REPO_ROOT"

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "错误：${REPO_ROOT} 不是 Git 仓库，无法安装钩子。"
  exit 1
fi

if [ ! -f ".githooks/pre-commit" ]; then
  echo "错误：未找到 .githooks/pre-commit。"
  exit 1
fi

git config core.hooksPath .githooks
echo "已配置 core.hooksPath = .githooks（仓库：${REPO_ROOT}）。"
echo "下次 git commit 将自动运行文档检查与生成（可用 --no-verify 绕过）。"
