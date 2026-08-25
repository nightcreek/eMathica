#!/usr/bin/env python3
"""eMathica Multi-Repository Change Detection（Phase 5B-3，advisory）。

输入：git diff 得到的变更路径列表。
输出：受影响模块的变更感知警告（WARNING，不失败）。

规则：
  - 仓库路径 → 潜在受影响模块，见 repository_module_map.json（changed path → [modules]）；
  - 若相关模块的 Status.md / Development.md 在同一变更集中未变化 → 输出 WARNING；
  - 第一版不强制失败（很多代码改动只是内部修复，无需更新开发状态）。

用法：
    python3 Documentation/Generator/check_repo_changes.py --paths "a b c"
    python3 Documentation/Generator/check_repo_changes.py --paths-file changed.txt
    git diff --name-only | python3 Documentation/Generator/check_repo_changes.py

退出码恒为 0（advisory；供 CI 收集日志，不阻塞）。
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from generator_common import load_repository_map


def build_path_mappings(repository_map: dict, repository: str | None) -> dict[str, list[str]]:
    """构造当前输入路径语义下的 prefix → modules 映射。"""
    mappings: dict[str, list[str]] = {}
    repositories = repository_map.get("repositories", {})
    module_paths = repository_map.get("module_paths", {})
    if not isinstance(repositories, dict) or not isinstance(module_paths, dict):
        return mappings
    for name, paths in module_paths.items():
        if repository and name != repository:
            continue
        if not isinstance(paths, dict):
            continue
        metadata = repositories.get(name, {})
        aggregate_root = str((metadata or {}).get("aggregate_workspace_path", name)).strip("/")
        for relative_path, modules in paths.items():
            if not isinstance(modules, list):
                continue
            relative_path = str(relative_path).strip("/")
            prefix = relative_path if repository else aggregate_root
            if repository and relative_path == ".":
                prefix = ""
            if relative_path and relative_path != "." and not repository:
                prefix = f"{aggregate_root}/{relative_path}"
            mappings[prefix] = [m for m in modules if isinstance(m, str)]
    return mappings


def match_modules(path: str, path_mappings: dict[str, list[str]]) -> list[str]:
    """最长前缀匹配：changed path -> affected modules。"""
    hits: list[str] = []
    for prefix in sorted(path_mappings, key=len, reverse=True):
        if not prefix or path == prefix or path.startswith(prefix + "/"):
            hits.extend(path_mappings[prefix])
            break
    return hits


def main() -> int:
    parser = argparse.ArgumentParser(description="eMathica Repo Change Detection")
    parser.add_argument("--paths", nargs="*", help="变更路径列表")
    parser.add_argument("--paths-file", default=None, help="含变更路径的文件（每行一个）")
    parser.add_argument(
        "--repository",
        default=None,
        help="可选 repository identity；提供后，输入 paths 按该 repository-relative 解释",
    )
    args = parser.parse_args()

    changed: set[str] = set()
    if args.paths_file:
        changed.update(p.strip() for p in Path(args.paths_file).read_text().splitlines() if p.strip())
    if args.paths:
        changed.update(args.paths)
    if not changed and not sys.stdin.isatty():
        changed.update(p.strip() for p in sys.stdin.read().splitlines() if p.strip())

    if not changed:
        print("check_repo_changes: 无变更路径输入。")
        return 0

    repository_map = load_repository_map()
    path_mappings = build_path_mappings(repository_map, args.repository)
    if not path_mappings:
        print("[警告] repository_module_map.json 无法解析，变更感知跳过（advisory）。")
        return 0
    affected: dict[str, list[str]] = {}
    unmapped: list[str] = []
    for path in sorted(changed):
        modules = match_modules(path, path_mappings)
        if not modules:
            unmapped.append(path)
        for module in modules:
            affected.setdefault(module, []).append(path)

    for path in unmapped:
        print(f"[UNMAPPED] 无法映射变更路径：{path}（advisory，不阻止）")

    warnings = 0
    for module, paths in sorted(affected.items()):
        doc_changed = any(
            path in changed
            for path in (
                f"Documentation/Modules/{module}/Status.md",
                f"Documentation/Modules/{module}/Development.md",
            )
        )
        if not doc_changed:
            warnings += 1
            print(f"[WARNING] 代码路径变化可能影响模块 {module}（{', '.join(paths)}），"
                  f"但 Modules/{module}/Status.md / Development.md 未变化。请评估是否需要更新文档。")

    print(
        f"check_repo_changes: 变更 {len(changed)} 条，影响模块 {len(affected)} 个，"
        f"警告 {warnings} 条，未映射 {len(unmapped)} 条（advisory，不阻止）。"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
