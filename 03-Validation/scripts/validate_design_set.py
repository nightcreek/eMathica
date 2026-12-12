#!/usr/bin/env python3
"""Validate the current package map, design files, DAG, and local Markdown links."""

from __future__ import annotations

import json
import re
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
LINK = re.compile(r"\[[^\]]*\]\(([^)]+)\)")


def main() -> int:
    package_map = json.loads((ROOT / "02-Packages/package-map.json").read_text(encoding="utf-8"))
    packages = package_map["packages"]
    by_name = {item["name"]: item for item in packages}
    errors: list[str] = []

    if len(by_name) != len(packages):
        errors.append("package-map.json contains duplicate package names")

    graph: dict[str, list[str]] = {}
    for item in packages:
        name = item["name"]
        dependencies = item["allowedDependencies"]
        graph[name] = dependencies
        for dependency in dependencies:
            if dependency not in by_name:
                errors.append(f"{name} depends on unknown package {dependency}")
        design = ROOT / "02-Packages" / item["detailedDesign"]
        if not design.is_file():
            errors.append(f"{name} is missing detailed design {item['detailedDesign']}")

    visited: set[str] = set()
    active: set[str] = set()

    def visit(name: str) -> None:
        if name in active:
            errors.append(f"dependency cycle reaches {name}")
            return
        if name in visited:
            return
        active.add(name)
        for dependency in graph.get(name, []):
            visit(dependency)
        active.remove(name)
        visited.add(name)

    for name in graph:
        visit(name)

    link_count = 0
    for document in ROOT.rglob("*.md"): 
        body = document.read_text(encoding="utf-8")
        for match in LINK.finditer(body):
            target = match.group(1).strip().strip("<>")
            if "://" in target or target.startswith("#"):
                continue
            target = target.split("#", 1)[0]
            target = re.sub(r":\d+$", "", target)
            destination = (document.parent / target).resolve()
            if not destination.exists():
                errors.append(
                    f"{document.relative_to(ROOT)} has missing local link target {target}"
                )
            else:
                link_count += 1

    if errors:
        print("Design-set validation FAILED:")
        print("\n".join(f"- {error}" for error in errors))
        return 1

    print(
        json.dumps(
            {
                "packages": len(packages),
                "allowedEdges": sum(len(item["allowedDependencies"]) for item in packages),
                "acyclic": True,
                "detailedDesigns": len(packages),
                "validLocalLinks": link_count,
            },
            ensure_ascii=False,
            sort_keys=True,
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
