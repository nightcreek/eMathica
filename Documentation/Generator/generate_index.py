#!/usr/bin/env python3
"""eMathica Documentation Index Generator（Phase 4D）。

生成 Documentation/Generated/DocumentationIndex.md（GENERATED FILE）——
自动汇总「模块 → Design / Development / Status + Related ADR」，
帮助 AI 与人类快速定位文档。

用法:
    python3 Documentation/Generator/generate_index.py [--root <repo-root>]

依赖 generator_common.py（共享解析/排序）。
"""

from __future__ import annotations

import argparse
from pathlib import Path

from generator_common import load_adrs, load_modules, module_to_adrs, resolve_root, sort_modules

HEADER = (
    "<!-- GENERATED FILE -->\n"
    "<!-- DO NOT EDIT MANUALLY -->\n"
    "<!-- Source: Documentation/Modules/*, Knowledge/DecisionRecords/ADR-*.md (front matter) -->\n"
    "<!-- Regenerate with: python3 Documentation/Generator/generate_index.py -->\n"
)

KNOWLEDGE_FILES = [
    ("Project Identity", "Knowledge/ProjectIdentity.md"),
    ("Architecture Principles", "Knowledge/ArchitecturePrinciples.md"),
    ("Terminology", "Knowledge/Terminology.md"),
]

GENERATED_FILES = [
    ("Roadmap", "eMathica-Roadmap.md"),
    ("Dashboard", "Dashboard.md"),
    ("AI Context", "AI/GeneratedContext.md"),
    ("Dependency Graph", "Generated/DependencyGraph.md"),
    ("Dependency Audit", "Generated/DependencyAudit.md"),
    ("Documentation Index", "Generated/DocumentationIndex.md"),
    ("Dashboard Data", "Generated/dashboard-data.json"),
    ("Interactive Dashboard", "Dashboard/index.html"),
]


def adr_list(decisions_dir: Path) -> list[str]:
    return [adr["path"].name for adr in load_adrs(decisions_dir)]


def render_knowledge(decisions_dir: Path) -> str:
    parts = ["## Knowledge", ""]
    for title, path in KNOWLEDGE_FILES:
        parts.append(f"- {title}: `{path}`")
    adrs = adr_list(decisions_dir)
    if adrs:
        parts += ["", "### Decision Records", ""]
        for adr in adrs:
            parts.append(f"- `Knowledge/DecisionRecords/{adr}`")
    return "\n".join(parts)


def render_modules(modules_dir: Path, module_adr_map: dict[str, list[str]]) -> str:
    modules, _ = load_modules(modules_dir)
    modules = sort_modules(modules)
    parts = ["## Modules", ""]
    for m in modules:
        name = m["module"]
        parts += [
            f"### {name}",
            f"- Design: `Modules/{name}/Design.md`",
            f"- Development: `Modules/{name}/Development.md`",
            f"- Status: `Modules/{name}/Status.md`",
        ]
        related = module_adr_map.get(name, [])
        if related:
            parts.append("- Related ADR: " + ", ".join(related))
        parts.append("")
    return "\n".join(parts).strip()


def render_generated() -> str:
    parts = ["## Generated Outputs", ""]
    for title, path in GENERATED_FILES:
        parts.append(f"- {title}: `{path}`")
    return "\n".join(parts)


def main() -> int:
    parser = argparse.ArgumentParser(description="eMathica Documentation Index Generator")
    parser.add_argument("--root", default=None, help="仓库根目录（默认取脚本所在目录向上两级）")
    args = parser.parse_args()

    root = resolve_root(Path(__file__), args.root)
    doc = root / "Documentation"
    modules_dir = doc / "Modules"
    decisions_dir = doc / "Knowledge" / "DecisionRecords"
    output_path = doc / "Generated" / "DocumentationIndex.md"

    if not modules_dir.is_dir():
        print(f"错误: 未找到模块目录 {modules_dir}")
        return 1

    output_path.parent.mkdir(parents=True, exist_ok=True)
    adrs = load_adrs(decisions_dir)
    module_adr_map = module_to_adrs(adrs)
    content = "\n".join([
        HEADER,
        "# eMathica Documentation Index",
        "",
        "> 文档导航索引（自动生成）。Related ADR 由各 ADR front matter 的 `modules` 字段自动推导。",
        "",
        render_knowledge(decisions_dir),
        "",
        render_modules(modules_dir, module_adr_map),
        "",
        render_generated(),
        "",
    ])
    output_path.write_text(content, encoding="utf-8")
    print(f"已生成 {output_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
