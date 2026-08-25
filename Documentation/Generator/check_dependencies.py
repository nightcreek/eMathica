#!/usr/bin/env python3
"""eMathica Dependency Validation（Phase 5A-1，advisory）。

分析 SharedLibraries/*/Package.swift 中可可靠读取的 package 依赖，
与 Modules/*/Status.md 的 `dependencies` 字段对比，生成：
    Documentation/Generated/DependencyAudit.md

边界（不自动改写任何文件）：
  - 代码 package 依赖 ≠ Documentation Module 依赖；仅分类标注：
      Confirmed        文档声明且有代码依赖证据
      Documentation-only 文档声明但无代码证据（可能是架构/产品依赖）
      Possible Missing 有代码依赖但文档未声明（advisory）
      Unknown          无对应 package 证据（模块暂无包映射）
  - 本脚本仅输出审计视图；退出码恒为 0（advisory），违规引用由 check_knowledge_integrity.py 负责。

用法:
    python3 Documentation/Generator/check_dependencies.py [--root <repo-root>]
"""

from __future__ import annotations

import argparse
import re
from pathlib import Path

from generator_common import (
    load_modules,
    load_repository_map,
    resolve_root,
    sort_modules,
)

HEADER = (
    "<!-- GENERATED FILE -->\n"
    "<!-- DO NOT EDIT MANUALLY -->\n"
    "<!-- Source: SharedLibraries/*/Package.swift + Modules/*/Status.md (dependencies) -->\n"
    "<!-- Regenerate with: python3 Documentation/Generator/check_dependencies.py -->\n"
)

PACKAGE_REF_RE = re.compile(r'\.package\(path:\s*"([^"]+)"')


def build_package_to_module(repository_map: dict) -> dict[str, str]:
    """由 SharedLibraries 的 repository-relative mapping 构造 package → module。"""
    package_to_module: dict[str, str] = {}
    paths = (repository_map.get("module_paths", {}) or {}).get("SharedLibraries", {})
    if not isinstance(paths, dict):
        return package_to_module
    for path, modules in paths.items():
        package = str(path).rstrip("/").split("/")[-1]
        if package and isinstance(modules, list) and modules:
            package_to_module[package] = str(modules[0])
    return package_to_module


def parse_package_deps(package_dir: Path) -> set[str]:
    """返回包引用的 package 名集合（基于 .package(path:) 的末段）。"""
    refs: set[str] = set()
    for manifest in sorted(package_dir.glob("Package.swift")):
        text = manifest.read_text(encoding="utf-8", errors="replace")
        for match in PACKAGE_REF_RE.finditer(text):
            path = match.group(1)
            refs.add(path.rstrip("/").split("/")[-1])
    return refs


def build_code_graph(shared_dir: Path, package_to_module: dict[str, str]) -> dict[str, set[str]]:
    """module -> code-evidence 依赖 module 集合。"""
    module_deps: dict[str, set[str]] = {}
    for package_dir in sorted(shared_dir.iterdir()):
        if not package_dir.is_dir():
            continue
        module = package_to_module.get(package_dir.name)
        if module is None:
            continue
        for ref in parse_package_deps(package_dir):
            ref_module = package_to_module.get(ref)
            if ref_module and ref_module != module:
                module_deps.setdefault(module, set()).add(ref_module)
    return module_deps


def classify(declared: list[str], code_deps: set[str]) -> tuple[str, list[str]]:
    """返回 (每项分类描述, Possible Missing 列表)。"""
    code_deps = code_deps or set()
    entries = []
    for dep in declared:
        if dep in code_deps:
            entries.append(f"{dep}（Confirmed）")
        else:
            entries.append(f"{dep}（Documentation-only）")
    missing = sorted(code_deps - set(declared))
    return ", ".join(entries) if entries else "—", missing


def main() -> int:
    parser = argparse.ArgumentParser(description="eMathica Dependency Validation")
    parser.add_argument("--root", default=None, help="仓库根目录（默认取脚本所在目录向上两级）")
    parser.add_argument(
        "--workspace-root",
        default=None,
        help="可选 aggregate workspace root，用于读取外部 SharedLibraries code evidence",
    )
    args = parser.parse_args()

    root = resolve_root(Path(__file__), args.root)
    modules_dir = root / "Documentation" / "Modules"
    workspace_root = Path(args.workspace_root).resolve() if args.workspace_root else None
    shared_dir = workspace_root / "SharedLibraries" if workspace_root else None
    output_path = root / "Documentation" / "Generated" / "DependencyAudit.md"

    if not modules_dir.is_dir():
        print(f"错误: 缺少模块目录 {modules_dir}")
        return 1

    modules, _ = load_modules(modules_dir)
    modules = sort_modules(modules)
    repository_map = load_repository_map()
    package_to_module = build_package_to_module(repository_map)
    code_evidence_available = bool(shared_dir and shared_dir.is_dir())
    code_graph = (
        build_code_graph(shared_dir, package_to_module)
        if code_evidence_available and shared_dir is not None
        else {}
    )

    output_path.parent.mkdir(parents=True, exist_ok=True)
    lines = [
        HEADER,
        "# eMathica Dependency Audit",
        "",
        "> 代码依赖（可选 workspace/SharedLibraries/*/Package.swift）vs 文档依赖（Modules/*/Status.md `dependencies`）对比。",
        "> **advisory**：差异为提示，不自动修改任何文件；代码依赖 ≠ 文档依赖属正常情况。",
        f"> Code evidence: {'available at ' + str(shared_dir) if code_evidence_available else 'unavailable (no workspace root supplied or SharedLibraries is absent)' }.",
        "",
        "## Audit Table",
        "",
        "| Module | Documentation Depends On | Code Evidence Depends On | Classification |",
        "|--------|--------------------------|---------------------------|----------------|",
    ]
    audit_notes: list[str] = []
    for m in modules:
        declared = m.get("dependencies") or []
        if isinstance(declared, str):
            declared = [declared]
        declared = [d for d in declared if d]
        code_deps = code_graph.get(m["module"], set())
        if code_evidence_available:
            classification, missing = classify(declared, code_deps)
            code_text = ", ".join(sorted(code_deps)) if code_deps else "—"
        else:
            classification, missing = "Code evidence unavailable", []
            code_text = "unavailable"
        lines.append(f"| {m['module']} | {', '.join(declared) if declared else '—'} | {code_text} | {classification} |")
        for item in missing:
            audit_notes.append(f"- **{m['module']}**：代码依赖 {item} 但文档未声明（Possible Missing，advisory）")
        if code_evidence_available and not code_graph.get(m["module"]) and declared:
            audit_notes.append(f"- **{m['module']}**：无对应 package 证据（Unknown）")

    lines += ["", "## Advisory Notes", ""]
    lines += audit_notes if audit_notes else ["- 无差异提示。"]
    lines += [
        "",
        "## 说明",
        "",
        "- Confirmed：文档声明且有代码依赖证据；Documentation-only：有代码证据可用但未匹配（架构/产品依赖属正常）；",
        "  Possible Missing：有代码依赖但文档未声明（advisory）；Unknown：模块暂无 package 证据。",
        "- Code evidence unavailable：未提供 aggregate workspace root 或 SharedLibraries 不存在，不对代码架构作结论。",
        "- 包→模块映射统一由 `repository_module_map.json` 提供（Phase 6A，单一映射源）。",
        "",
    ]
    output_path.write_text("\n".join(lines), encoding="utf-8")
    print(f"已生成 {output_path}（advisory，exit 0）")
    if audit_notes:
        print("提示（不阻止）：")
        for note in audit_notes:
            print(f"  {note}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
