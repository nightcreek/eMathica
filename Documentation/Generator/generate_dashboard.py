#!/usr/bin/env python3
"""eMathica Dashboard Generator。

读取 Documentation/Modules/*/Status.md 的 front matter，
生成 Documentation/Dashboard.md（GENERATED FILE）——面向开发者阅读的状态总览表。

Dashboard 定位：状态查看（表格形式）。

用法:
    python3 Documentation/Generator/generate_dashboard.py [--root <repo-root>]

依赖 generator_common.py（共享解析/校验/排序）。
"""

from __future__ import annotations

import argparse
from pathlib import Path

from generator_common import format_progress, load_modules, resolve_root, sort_modules

HEADER = (
    "<!-- GENERATED FILE -->\n"
    "<!-- DO NOT EDIT MANUALLY -->\n"
    "<!-- Source: Documentation/Modules/*/Status.md -->\n"
    "<!-- Regenerate with: python3 Documentation/Generator/generate_dashboard.py -->\n"
)


def render_dashboard(modules: list[dict]) -> str:
    lines = [
        HEADER,
        "# eMathica Development Dashboard",
        "",
        "> 面向开发者的模块状态总览。唯一事实来源：`Documentation/Modules/*/Status.md`（不要手工编辑本文件）。",
        "> 共 " + str(len(modules)) + " 个模块。",
        "",
        "| Module | Category | Status | Progress | Priority |",
        "|--------|----------|--------|:--------:|:--------:|",
    ]
    for m in modules:
        lines.append(
            f"| {m['module']} | {m['category']} | {m['status']} | {format_progress(m)} | {m['priority']} |"
        )
    lines += [
        "",
        "## Notes",
        "",
        "- 进度为估算值（见各模块 Status.md 的 Current Stage）。",
        "- 详细设计 / 阶段历史 / 已知问题分别见 `Modules/*/Design.md`、`Development.md`、`AI/KnownIssues.md`。",
        "",
    ]
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description="eMathica Dashboard Generator")
    parser.add_argument("--root", default=None, help="仓库根目录（默认取脚本所在目录向上两级）")
    args = parser.parse_args()

    root = resolve_root(Path(__file__), args.root)
    modules_dir = root / "Documentation" / "Modules"
    output_path = root / "Documentation" / "Dashboard.md"

    if not modules_dir.is_dir():
        print(f"错误: 未找到模块目录 {modules_dir}")
        return 1

    modules, _ = load_modules(modules_dir)
    modules = sort_modules(modules)

    output_path.write_text(render_dashboard(modules), encoding="utf-8")
    print(f"已生成 {output_path}（{len(modules)} 个模块）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
