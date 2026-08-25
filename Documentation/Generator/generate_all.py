#!/usr/bin/env python3
"""eMathica 统一文档生成入口（Phase 3A + 5A）。

一次执行完整生成流程：
    check_documentation.py      （校验）
        ↓
    check_knowledge_integrity.py（知识完整性：ADR / 依赖 / ActiveTasks 引用）
        ↓
    generate_roadmap.py         （Roadmap）
        ↓
    generate_dashboard.py       （Dashboard）
        ↓
    generate_ai_context.py      （AI Context）
        ↓
    generate_dependency_graph.py（依赖图）
        ↓
    check_dependencies.py       （依赖审计，advisory）
        ↓
    generate_index.py           （文档索引）
        ↓
    generate_dashboard_data.py  （Dashboard 数据，GENERATED JSON）

任意校验/生成失败即终止并返回非零退出码（依赖审计为 advisory，正常恒 0）。

用法:
    python3 Documentation/Generator/generate_all.py [--root <repo-root>]
"""

from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent

STEPS = [
    ("Validation", "check_documentation.py"),
    ("Knowledge Integrity", "check_knowledge_integrity.py"),
    ("Roadmap", "generate_roadmap.py"),
    ("Dashboard", "generate_dashboard.py"),
    ("AI Context", "generate_ai_context.py"),
    ("Dependency Graph", "generate_dependency_graph.py"),
    ("Dependency Audit", "check_dependencies.py"),
    ("Index", "generate_index.py"),
    ("Dashboard Data", "generate_dashboard_data.py"),
]


def run_step(label: str, script: str, root_override: str | None, workspace_root: str | None) -> bool:
    cmd = [sys.executable, str(SCRIPT_DIR / script)]
    if root_override:
        cmd += ["--root", root_override]
    if script == "check_dependencies.py" and workspace_root:
        cmd += ["--workspace-root", workspace_root]
    proc = subprocess.run(cmd, capture_output=True, text=True)
    ok = proc.returncode == 0
    print(f"{'✓' if ok else '✗'} {label}")
    for stream in (proc.stdout, proc.stderr):
        text = stream.strip()
        if text:
            for line in text.splitlines():
                print(f"    {line}")
    if not ok:
        print(f"步骤 '{label}' 失败（exit {proc.returncode}），生成终止。")
    return ok


def main() -> int:
    parser = argparse.ArgumentParser(description="eMathica 统一文档生成")
    parser.add_argument("--root", default=None, help="仓库根目录（默认取脚本所在目录向上两级）")
    parser.add_argument(
        "--workspace-root",
        default=None,
        help="可选 aggregate workspace root，仅供 Dependency Audit 读取外部 code evidence",
    )
    args = parser.parse_args()

    results: list[bool] = []
    for label, script in STEPS:
        ok = run_step(label, script, args.root, args.workspace_root)
        results.append(ok)
        if not ok:
            break

    print()
    if all(results):
        print("Documentation Generation Completed")
        for (label, _), ok in zip(STEPS, results):
            print(f"{'✓' if ok else '✗'} {label}")
        return 0
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
