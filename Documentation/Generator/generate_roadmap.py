#!/usr/bin/env python3
"""eMathica Roadmap Generator。

读取 Documentation/Modules/*/Status.md 的 front matter，以及已迁移的
Development.md roadmap blocks，生成 Documentation/eMathica-Roadmap.md
（GENERATED FILE，含 Mermaid mindmap）。

Roadmap 定位：项目导航（模块 / 状态 / 完成度），不含 Bug / Issue / Phase 历史。
Mermaid 模块节点带 click 链接 -> Modules/<Module>/Status.md；状态节点不加链接。

用法:
    python3 Documentation/Generator/generate_roadmap.py [--root <repo-root>]

依赖 generator_common.py（共享模块解析/校验/排序）和
parse_phase_steps.py（只读 Phase / Step 解析器）。
"""

from __future__ import annotations

import argparse
import os
import sys
import tempfile
from pathlib import Path

from generator_common import (
    format_progress,
    load_modules,
    resolve_root,
    sort_modules,
)
from parse_phase_steps import SchemaError, extract_blocks, parse_file

HEADER = (
    "<!-- GENERATED FILE -->\n"
    "<!-- DO NOT EDIT MANUALLY -->\n"
    "<!-- Source: Documentation/Modules/*/Status.md + embedded Development.md roadmap blocks -->\n"
    "<!-- Regenerate with: python3 Documentation/Generator/generate_roadmap.py -->\n"
)


def state_label(status: str, current: bool = False, next_node: bool = False) -> str:
    markers = []
    if current:
        markers.append("Current")
    if next_node:
        markers.append("Next")
    return f"{status} · {' · '.join(markers)}" if markers else status


def render_mindmap(modules: list[dict], roadmap_data: dict[str, dict]) -> str:
    """Render Category -> Module -> Phase -> Step without inferring state."""
    lines = ["```mermaid", "mindmap", "  root((eMathica))"]
    categories: dict[str, list[dict]] = {}
    for module in modules:
        categories.setdefault(module["category"], []).append(module)

    for category, category_modules in categories.items():
        lines.append(f"    {category}")
        for module in category_modules:
            name = module["module"]
            lines.append(f"      {name}")
            progress = format_progress(module)
            module_state = f"{module['status']} ({progress})" if progress != "Unknown" else module["status"]
            lines.append(f"        {module_state}")

            roadmap = roadmap_data.get(name)
            if not roadmap:
                continue
            for phase in roadmap["phases"]:
                lines.append(f"        {phase['name']}")
                lines.append(
                    f"          {state_label(phase['status'], phase['current'], phase.get('next', False))}"
                )
                for step in phase["steps"]:
                    lines.append(f"          {step['name']}")
                    lines.append(
                        f"            {state_label(step['status'], step['current'], step.get('next', False))}"
                    )

    # Keep stable Module links. Phase and Step links are provided in detail
    # tables because Mermaid mindmap heading anchors are not stable enough.
    for module in modules:
        lines.append(f'click {module["module"]} href "Modules/{module["module"]}/Status.md"')
    lines.append("```")
    return "\n".join(lines)


def render_table(modules: list[dict]) -> str:
    lines = [
        "| Module | Category | Status | Progress | Priority |",
        "|--------|----------|--------|:--------:|:--------:|",
    ]
    for m in modules:
        lines.append(
            f"| {m['module']} | {m['category']} | {m['status']} | {format_progress(m)} | {m['priority']} |"
        )
    return "\n".join(lines)


def load_roadmap_data(root: Path, modules: list[dict], warnings: list[str]) -> dict[str, dict]:
    result: dict[str, dict] = {}
    for module in modules:
        path = root / "Documentation" / "Modules" / module["module"] / "Development.md"
        if not path.is_file():
            continue
        text = path.read_text(encoding="utf-8")
        if not extract_blocks(text):
            continue
        try:
            result[module["module"]] = parse_file(path)
        except (OSError, SchemaError) as error:
            warnings.append(f"{module['module']}: Phase / Step roadmap skipped ({error})")
    return result


def render_details(modules: list[dict], roadmap_data: dict[str, dict]) -> list[str]:
    if not roadmap_data:
        return []

    lines = [
        "## Phase / Step Details",
        "",
        "| Module | Phase | Phase Status | Current | Next | Next Action |",
        "|--------|-------|--------------|---------|------|-------------|",
    ]
    for module in modules:
        roadmap = roadmap_data.get(module["module"])
        if not roadmap:
            continue
        development = f"Modules/{module['module']}/Development.md"
        for phase in roadmap["phases"]:
            lines.append(
                f"| [{module['module']}](Modules/{module['module']}/Status.md) "
                f"| [{phase['name']}]({development}) "
                f"| {phase['status']} | {'Yes' if phase['current'] else 'No'} "
                f"| {'Yes' if phase.get('next', False) else 'No'} "
                f"| {phase.get('next_action', '') or '—'} |"
            )

    lines += [
        "",
        "| Module | Phase | Step | Status | Current | Next |",
        "|--------|-------|------|--------|---------|------|",
    ]
    for module in modules:
        roadmap = roadmap_data.get(module["module"])
        if not roadmap:
            continue
        development = f"Modules/{module['module']}/Development.md"
        for phase in roadmap["phases"]:
            for step in phase["steps"]:
                lines.append(
                    f"| {module['module']} | {phase['name']} "
                    f"| [{step['name']}]({development}) "
                    f"| {step['status']} | {'Yes' if step['current'] else 'No'} "
                    f"| {'Yes' if step.get('next', False) else 'No'} |"
                )
    lines.append("")
    return lines


def render_dependency_view(roadmap_data: dict[str, dict]) -> list[str]:
    labels: dict[str, str] = {}
    edges: list[tuple[str, str]] = []
    counter = 0
    for roadmap in roadmap_data.values():
        for phase in roadmap["phases"]:
            labels[phase["id"]] = f"n{counter}"
            counter += 1
            for step in phase["steps"]:
                labels[step["id"]] = f"n{counter}"
                counter += 1

    for roadmap in roadmap_data.values():
        for phase in roadmap["phases"]:
            for target in phase.get("depends_on", []):
                edges.append((labels[target], labels[phase["id"]]))
            for step in phase["steps"]:
                for target in step.get("depends_on", []):
                    edges.append((labels[target], labels[step["id"]]))

    if not edges:
        return []

    lines = ["## Structured Dependency View", "", "```mermaid", "flowchart TD"]
    for roadmap in roadmap_data.values():
        for phase in roadmap["phases"]:
            phase_node = labels[phase["id"]]
            lines.append(f"  {phase_node}[{phase['name']}]")
            for step in phase["steps"]:
                step_node = labels[step["id"]]
                lines.append(f"  {step_node}[{step['name']}]")
    for source, target in edges:
        lines.append(f"  {source} --> {target}")
    lines += ["```", ""]
    return lines


def render_roadmap(modules: list[dict], warnings: list[str], roadmap_data: dict[str, dict]) -> str:
    parts = [
        HEADER,
        "# eMathica Development Roadmap",
        "",
        "> Module 状态事实来源：`Documentation/Modules/*/Status.md`；Phase / Step 事实来源：已迁移的 `Development.md` roadmap blocks。",
        "> 共 " + str(len(modules)) + " 个模块。",
        "",
        "## Module Overview",
        "",
    ]
    parts += [render_mindmap(modules, roadmap_data), "", "## Status Summary", "", render_table(modules), ""]
    parts += render_details(modules, roadmap_data)
    parts += render_dependency_view(roadmap_data)
    if warnings:
        parts += ["## Warnings", ""] + [f"- {w}" for w in warnings] + [""]
    parts += [
        "## Notes",
        "",
        "- 进度为估算值（见各模块 Status.md 的 Current Stage）。",
        "- Mermaid 模块节点可点击跳转到 `Modules/<Module>/Status.md`；Phase / Step 详情链接到对应 `Development.md`。",
        "- 本 Roadmap 不自动计算 Module progress、Module status 或 next；只渲染已声明数据。",
        "- 本 Roadmap 不包含 Bug / Known Issues / ADR 详情；这些属于对应源文档。",
        "",
    ]
    return "\n".join(parts)


def validate_generated_output(text: str, modules: list[dict]) -> None:
    """Validate the minimum integrity contract before replacing the generated view."""
    required_markers = ("<!-- GENERATED FILE -->", "<!-- DO NOT EDIT MANUALLY -->")
    missing = [marker for marker in required_markers if marker not in text]
    if missing:
        raise RuntimeError(f"generated roadmap missing marker(s): {', '.join(missing)}")

    try:
        summary = text.split("## Status Summary", 1)[1].split("## Phase / Step Details", 1)[0]
    except IndexError as error:
        raise RuntimeError("generated roadmap missing Status Summary section") from error

    rows = [
        line
        for line in summary.splitlines()
        if line.startswith("| ")
        and not line.startswith("| Module |")
        and set(line.replace("|", "").replace("-", "").replace(":", "").strip())
    ]
    if len(rows) != len(modules):
        raise RuntimeError(
            f"generated roadmap module row count mismatch: expected {len(modules)}, got {len(rows)}"
        )
    for module in modules:
        if f"| {module['module']} |" not in summary:
            raise RuntimeError(f"generated roadmap missing module {module['module']}")


def main() -> int:
    parser = argparse.ArgumentParser(description="eMathica Roadmap Generator")
    parser.add_argument("--root", default=None, help="仓库根目录（默认取脚本所在目录向上两级）")
    args = parser.parse_args()

    root = resolve_root(Path(__file__), args.root)
    modules_dir = root / "Documentation" / "Modules"
    output_path = root / "Documentation" / "eMathica-Roadmap.md"

    if not modules_dir.is_dir():
        print(f"错误: 未找到模块目录 {modules_dir}")
        return 1

    modules, warnings = load_modules(modules_dir)
    modules = sort_modules(modules)
    roadmap_data = load_roadmap_data(root, modules, warnings)

    if warnings:
        for w in warnings:
            print(f"  [警告] {w}")
        return 2  # 有警告时不替换现有生成文件；CI / Git Hook 可据此失败

    try:
        rendered = render_roadmap(modules, warnings, roadmap_data)
        validate_generated_output(rendered, modules)
        temporary_path: str | None = None
        try:
            with tempfile.NamedTemporaryFile(
                mode="w",
                encoding="utf-8",
                dir=output_path.parent,
                prefix=f".{output_path.name}.",
                suffix=".tmp",
                delete=False,
            ) as temporary:
                temporary.write(rendered)
                temporary.flush()
                os.fsync(temporary.fileno())
                temporary_path = temporary.name
            os.replace(temporary_path, output_path)
            temporary_path = None
        finally:
            if temporary_path:
                Path(temporary_path).unlink(missing_ok=True)
    except (OSError, RuntimeError) as error:
        print(f"生成失败，保留现有 Roadmap: {error}", file=sys.stderr)
        return 1

    print(f"已生成 {output_path}（{len(modules)} 个模块）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
