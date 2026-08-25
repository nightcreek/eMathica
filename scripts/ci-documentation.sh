#!/usr/bin/env bash
# ============================================================================
# eMathica Documentation CI runner（本地等价物 / GitHub Actions 核心步骤）
#
# 流程：
#   1. check_documentation.py         —— Schema 校验
#   2. check_knowledge_integrity.py   —— 知识完整性（ADR / 依赖 / ActiveTasks 引用）
#   3. generate_all.py                —— 重新生成全部产物
#   4. git diff --exit-code -- Documentation/ —— 产物漂移检测
#
# 退出码：
#   0 = 全部通过；非零 = CI 失败（Schema 错误 / 非法引用 / 生成失败 / 产物漂移）。
#
# 用法（在 Git 仓库根，即包含 Documentation/ 的仓库）：
#   bash scripts/ci-documentation.sh
# ============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$ROOT"

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "错误：CI 需在 Git 仓库中运行（git diff 漂移检测依赖）。" >&2
  exit 1
fi

echo "== 1/4 Schema 校验 =="
python3 Documentation/Generator/check_documentation.py

echo "== 2/4 知识完整性 =="
python3 Documentation/Generator/check_knowledge_integrity.py

echo "== 3/4 重新生成全部产物 =="
python3 Documentation/Generator/generate_all.py

echo "== 4/4 检测生成产物漂移 =="
git diff --exit-code -- Documentation/
echo "CI: Documentation 一致（Schema ✓ / Integrity ✓ / 生成产物无漂移 ✓）"
