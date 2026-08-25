#!/usr/bin/env python3
"""eMathica Dependency Graph Generator（Phase 4B）。

读取 Modules/*/Status.md 的 `dependencies` 字段，
生成 Documentation/Generated/DependencyGraph.md（GENERATED FILE）——
帮助 AI 与人类理解模块关系。

用法:
    python3 Documentation/Generator/generate_dependency_graph.py [--root <repo-root>]

依赖 generator_common.py（共享解析/排序）。
"""

from __future__ import annotations

import argparse
from pathlib import Path

from generator_common import load_modules, resolve_root, sort_modules

HEADER = (
    "<!-- GENERATED FILE -->\n"
    "<!-- DO NOT EDIT MANUALLY -->\n"
    "<!-- Source: Documentation/Modules/*/Status.md (dependencies) -->\n"
    "<!-- Regenerate with: python3 Documentation/Generator/generate_dependency_graph.py -->\n"
)


def collect(modules_dir: Path) -> list[dict]:
    modules, _ = load_modules(modules_dir)
    return sort_modules(modules)


def render_table(modules: list[dict]) -> str:
    lines = ["| Module | Depends On |", "|--------|-----------|"]
    for m in modules:
        deps = m.get("dependencies") or []
        if isinstance(deps, str):
            deps = [deps]
        deps = [d for d in deps if d]
        lines.append(f"| {m['module']} | {', '.join(deps) if deps else '—'} |")
    return "\n".join(lines)


def render_mermaid(modules: list[dict]) -> str:
    lines = ["```mermaid", "graph TD"]
    for m in modules:
        deps = m.get("dependencies") or []
        if isinstance(deps, str):
            deps = [deps]
        for d in deps:
            if d:
                lines.append(f"    {d} --> {m['module']}")
    lines.append("```")
    return "\n".join(lines)


def render(modules: list[dict]) -> str:
    return "\n".join([
        HEADER,
        "# eMathica Module Dependency Graph",
        "",
        "> 模块依赖关系（方向：被依赖 → 依赖者，如 `MathEngine --> SamplingEngine`）。",
        "> 来源：各模块 Status.md 的 `dependencies` 字段（基于包依赖与架构分层推导，非源码事实）。",
        "",
        "## Dependency Table",
        "",
        render_table(modules),
        "",
        "## Dependency Graph (Mermaid)",
        "",
        render_mermaid(modules),
        "",
        "## Notes",
        "",
        "- 基础层（MathEngine）无依赖；扩展层（ArtisticModeling / OpenMathInk）依赖基础产物。",
        "- 依赖只反映模块间关系，不表达运行时调用方向。",
        "",
    ])


def main() -> int:
    parser = argparse.ArgumentParser(description="eMathica Dependency Graph Generator")
    parser.add_argument("--root", default=None, help="仓库根目录（默认取脚本所在目录向上两级）")
    args = parser.parse_args()

    root = resolve_root(Path(__file__), args.root)
    modules_dir = root / "Documentation" / "Modules"
    output_path = root / "Documentation" / "Generated" / "DependencyGraph.md"

    if not modules_dir.is_dir():
        print(f"错误: 未找到模块目录 {modules_dir}")
        return 1

    output_path.parent.mkdir(parents=True, exist_ok=True)
    modules = collect(modules_dir)
    output_path.write_text(render(modules), encoding="utf-8")
    print(f"已生成 {output_path}（{len(modules)} 个模块）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
