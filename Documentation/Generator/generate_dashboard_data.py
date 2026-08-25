#!/usr/bin/env python3
"""eMathica Dashboard Data Generator（Phase 6B-2）。

聚合 Structured Documentation，生成：
    Documentation/Generated/dashboard-data.json

该 JSON 是 **Generated View**，不是事实来源：
    - 顶层含 `"generated": true, "doNotEdit": true` 标记；
    - 数据完全来自现有文档（Modules/*.md、Knowledge/*、AI/*）；
    - Dashboard（HTML/JS）只读本文件，不硬编码任何状态。

用法:
    python3 Documentation/Generator/generate_dashboard_data.py [--root <repo-root>]

依赖 generator_common.py（共享解析/排序/ADR）。
"""

from __future__ import annotations

import argparse
import json
import re
from pathlib import Path

from generator_common import (
    load_adrs,
    load_modules,
    module_to_adrs,
    parse_front_matter,
    resolve_root,
    sort_modules,
)

OUTPUT_REL = Path("Generated") / "dashboard-data.json"


def read(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8")
    except (FileNotFoundError, OSError):
        return ""


# 显示标题：camelCase → 空格分隔（专有名词例外，避免误拆）。
TITLE_EXCEPTIONS = {"OpenMathInk": "OpenMathInk"}


def display_title(name: str) -> str:
    if name in TITLE_EXCEPTIONS:
        return TITLE_EXCEPTIONS[name]
    parts = re.sub(r"([a-z0-9])([A-Z])", r"\1 \2", name).split()
    return " ".join(parts) if parts else name


def node_current(meta: dict) -> tuple[str | None, str, int]:
    """节点顶部数据：current_version 存在时取该版本条目，否则取顶层 status/progress。"""
    current = meta.get("current_version")
    versions = meta.get("versions") or []
    if current is not None:
        for v in versions if isinstance(versions, list) else []:
            if isinstance(v, dict) and v.get("version") == current:
                return current, str(v.get("status", "")), int(v.get("progress", 0))
    return None, str(meta.get("status", "")), _int(meta.get("progress", ""))


def _int(value) -> int:
    try:
        return int(value)
    except (TypeError, ValueError):
        return 0


def adr_decision(text: str) -> str:
    in_decision = False
    for ln in text.splitlines():
        if ln.startswith("## Decision"):
            in_decision = True
            continue
        if in_decision and ln.strip():
            return ln.strip()
    return ""


def parse_known_issues(text: str) -> list[dict]:
    """AI/KnownIssues.md → [{section, columns, rows}]（不发明字段，按表原样提取）。"""
    tables: list[dict] = []
    current_section = "Known Issues"
    current: list[list[str]] = []
    for line in text.splitlines():
        stripped = line.strip()
        if stripped.startswith("#"):
            if stripped.startswith("#"):
                current_section = stripped.lstrip("#").strip()
            continue
        if stripped.startswith("|"):
            current.append([c.strip() for c in stripped.strip("|").split("|")])
        else:
            if current:
                tables.append(_table_obj(current_section, current))
                current = []
    if current:
        tables.append(_table_obj(current_section, current))
    return tables


def _table_obj(section: str, rows: list[list[str]]) -> dict:
    header = rows[0] if rows else []
    # 第二行为 markdown 分隔行（由 - 和 : 组成）时跳过
    body = rows[1:]
    if body and all(set(c) <= {"-", ":", " "} and c for c in body[0]):
        body = body[1:]
    records = []
    for row in body:
        record = {}
        for i, col in enumerate(header):
            record[col] = row[i] if i < len(row) else ""
        records.append(record)
    return {"section": section, "columns": header, "rows": records}


def build(root: Path) -> dict:
    doc = root / "Documentation"
    modules_dir = doc / "Modules"
    decisions_dir = doc / "Knowledge" / "DecisionRecords"

    # modules
    modules, _ = load_modules(modules_dir)
    modules = sort_modules(modules)
    adrs = load_adrs(decisions_dir)
    module_adr_map = module_to_adrs(adrs)

    module_list = []
    for m in modules:
        deps = m.get("dependencies") or []
        if isinstance(deps, str):
            deps = [deps]
        deps = [d for d in deps if d]
        name = m["module"]
        progress = m.get("progress", "")
        try:
            progress = int(progress)
        except (TypeError, ValueError):
            progress = None
        module_list.append({
            "name": name,
            "category": m.get("category", ""),
            "status": m.get("status", ""),
            "progress": progress,
            "priority": m.get("priority", ""),
            "architectureRole": m.get("architecture_role") or "unknown",
            "dependencies": deps,
            "documents": {
                "design": f"Modules/{name}/Design.md",
                "development": f"Modules/{name}/Development.md",
                "status": f"Modules/{name}/Status.md",
            },
            "relatedADR": module_adr_map.get(name, []),
        })

    # adrs
    adr_list = []
    for adr in sorted(adrs, key=lambda a: a["id"]):
        text = read(adr["path"])
        adr_list.append({
            "id": adr["id"],
            "title": adr["title"],
            "status": adr["status"],
            "modules": adr["modules"],
            "decision": adr_decision(text),
            "file": f"Knowledge/DecisionRecords/{adr['path'].name}",
        })

    # dependencies edges（文档依赖方向：from=被依赖, to=依赖者）
    dep_edges = []
    for m in module_list:
        for d in m["dependencies"]:
            dep_edges.append({"from": d, "to": m["name"]})

    # active tasks / blocked（ActiveTasks.md front matter 单一来源）
    active_tasks = []
    blocked = []
    tasks_meta = parse_front_matter(read(doc / "AI" / "ActiveTasks.md"))
    for t in tasks_meta.get("tasks") or []:
        if isinstance(t, dict):
            active_tasks.append({
                "module": t.get("module", ""),
                "task": t.get("task", ""),
                "priority": t.get("priority", ""),
                "status": t.get("status", ""),
                "note": t.get("note", ""),
            })
    for b in tasks_meta.get("blocked") or []:
        if isinstance(b, dict):
            blocked.append({"module": b.get("module", ""), "reason": b.get("reason", "")})

    # known issues（AI/KnownIssues.md 表格）
    known_issues = parse_known_issues(read(doc / "AI" / "KnownIssues.md"))

    high_priority = sum(1 for m in module_list if m["priority"] == "High")
    active_count = sum(1 for t in active_tasks if t["status"] == "Active")

    # development nodes（Phase 6.1C：节点 = 模块级开发节点；版本信息来自 current_version/versions）
    dev_nodes = []
    for m in modules:
        meta = m  # front matter 字典
        current, status, progress = node_current(meta)
        versions_raw = meta.get("versions") or []
        versions = []
        if isinstance(versions_raw, list):
            for v in versions_raw:
                if isinstance(v, dict) and v.get("version"):
                    versions.append({
                        "version": str(v["version"]),
                        "status": str(v.get("status", "")),
                        "progress": _int(v.get("progress", "")),
                    })
        name = m["module"]
        deps = m.get("dependencies") or []
        if isinstance(deps, str):
            deps = [deps]
        deps = [d for d in deps if d]
        dev_nodes.append({
            "id": name,
            "title": display_title(name),
            "module": name,
            "category": m.get("category", ""),
            "priority": m.get("priority", ""),
            "architectureRole": m.get("architecture_role") or "unknown",
            "currentVersion": current,
            "status": status,
            "progress": progress,
            "versions": versions,
            "dependencies": deps,
            "documents": {
                "design": f"Modules/{name}/Design.md",
                "development": f"Modules/{name}/Development.md",
                "status": f"Modules/{name}/Status.md",
            },
            "relatedADR": module_adr_map.get(name, []),
        })

    return {
        "generated": True,
        "doNotEdit": True,
        "source": "Documentation/Generator/generate_dashboard_data.py",
        "project": {
            "moduleCount": len(module_list),
            "highPriorityCount": high_priority,
            "activeTaskCount": active_count,
            "blockedCount": len(blocked),
            "adrCount": len(adr_list),
            "developmentNodeCount": len(dev_nodes),
        },
        "modules": module_list,
        "developmentNodes": dev_nodes,
        "adrs": adr_list,
        "dependencies": dep_edges,
        "activeTasks": active_tasks,
        "blocked": blocked,
        "knownIssues": known_issues,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="eMathica Dashboard Data Generator")
    parser.add_argument("--root", default=None, help="仓库根目录（默认取脚本所在目录向上两级）")
    args = parser.parse_args()

    root = resolve_root(Path(__file__), args.root)
    output_path = root / "Documentation" / OUTPUT_REL
    output_path.parent.mkdir(parents=True, exist_ok=True)

    data = build(root)
    output_path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"已生成 {output_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
