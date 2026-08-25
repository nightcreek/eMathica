#!/usr/bin/env python3
"""eMathica Knowledge Integrity Checker（Phase 5A-4）。

检查知识层数据一致性：
  1. ADR 元数据：id 唯一、status 合法、modules 指向存在模块
  2. Status.md dependencies：指向存在模块
  3. ActiveTasks：module 引用指向存在模块（缺省 module = 全局任务，不检查）

用法:
    python3 Documentation/Generator/check_knowledge_integrity.py [--root <repo-root>]

退出码: 0 = 通过; 1 = 存在违规（供 CI / git hook 阻止）。

依赖 generator_common.py（共享解析）。
"""

from __future__ import annotations

import argparse
from pathlib import Path

from generator_common import (
    ADR_STATUS_WHITELIST,
    load_adrs,
    load_modules,
    parse_front_matter,
    resolve_root,
    validate_repository_module_map,
    validate_versions,
)


def module_names(modules_dir: Path) -> set[str]:
    modules, _ = load_modules(modules_dir)
    return {m["module"] for m in modules}


def check_adrs(decisions_dir: Path, known_modules: set[str], report: list[str]) -> int:
    failures = 0
    adrs = load_adrs(decisions_dir)
    seen: dict[str, str] = {}
    for adr in adrs:
        label = adr["path"].name
        # id 唯一
        if adr["id"] in seen:
            report.append(f"[FAIL] ADR id 重复：{adr['id']}（{seen[adr['id']]} 与 {label}）")
            failures += 1
        else:
            seen[adr["id"]] = label
        # status 合法
        if adr["status"] not in ADR_STATUS_WHITELIST:
            report.append(f"[FAIL] {label}: status={adr['status']!r} 不在白名单 {sorted(ADR_STATUS_WHITELIST)}")
            failures += 1
        # modules 存在
        for module in adr["modules"]:
            if module not in known_modules:
                report.append(f"[FAIL] {label}: modules 引用不存在的模块 {module!r}")
                failures += 1
    return failures


def check_status_dependencies(modules_dir: Path, known_modules: set[str], report: list[str]) -> int:
    failures = 0
    modules, _ = load_modules(modules_dir)
    for m in modules:
        deps = m.get("dependencies") or []
        if isinstance(deps, str):
            deps = [deps]
        for dep in deps:
            if dep and dep not in known_modules:
                report.append(f"[FAIL] {m['module']}/Status.md: dependencies 引用不存在的模块 {dep!r}")
                failures += 1
    return failures


def check_active_tasks(active_tasks: Path, known_modules: set[str], report: list[str]) -> int:
    if not active_tasks.is_file():
        return 0  # 文件缺失由其它检查负责
    meta = parse_front_matter(active_tasks.read_text(encoding="utf-8"))
    failures = 0
    for key in ("tasks", "blocked"):
        items = meta.get(key) or []
        if isinstance(items, str):
            items = [items]
        for item in items:
            if not isinstance(item, dict):
                continue
            module = item.get("module")
            if module and module not in known_modules:
                report.append(f"[FAIL] ActiveTasks {key}: module 引用不存在的模块 {module!r}")
                failures += 1
    return failures


def check_status_versions(modules_dir: Path, report: list[str]) -> int:
    """校验 Status.md 版本字段（Phase 6.1B）。"""
    failures = 0
    modules, _ = load_modules(modules_dir)
    for m in modules:
        problems = validate_versions(m, f"{m['module']}/Status.md")
        for problem in problems:
            report.append(f"[FAIL] {problem}")
        failures += len(problems)
    return failures


def check_repo_mapping(known_modules: set[str], report: list[str]) -> int:
    """校验 repository_module_map.json（Phase 6A-3）。"""
    problems = validate_repository_module_map(known_modules)
    for problem in problems:
        report.append(f"[FAIL] {problem}")
    return len(problems)


ARCH_ROLE_WHITELIST = {"foundation", "consumer", "unknown"}


def check_architecture_roles(modules_dir: Path, report: list[str]) -> int:
    """校验 Status.md architecture_role（Phase 6.2.1C）：可选字段，取值限 foundation/consumer/unknown。"""
    failures = 0
    modules, _ = load_modules(modules_dir)
    for m in modules:
        role = m.get("architecture_role")
        if role is None:
            continue  # unknown：可省略
        if role not in ARCH_ROLE_WHITELIST:
            report.append(f"[FAIL] {m['module']}/Status.md: architecture_role={role!r} 不在白名单 {sorted(ARCH_ROLE_WHITELIST)}")
            failures += 1
    return failures


def main() -> int:
    parser = argparse.ArgumentParser(description="eMathica Knowledge Integrity Checker")
    parser.add_argument("--root", default=None, help="仓库根目录（默认取脚本所在目录向上两级）")
    args = parser.parse_args()

    root = resolve_root(Path(__file__), args.root)
    doc = root / "Documentation"
    modules_dir = doc / "Modules"
    decisions_dir = doc / "Knowledge" / "DecisionRecords"
    active_tasks = doc / "AI" / "ActiveTasks.md"

    if not modules_dir.is_dir():
        print(f"[FAIL] 未找到模块目录 {modules_dir}")
        return 1

    known = module_names(modules_dir)
    report: list[str] = []
    failures = 0

    failures += check_adrs(decisions_dir, known, report)
    failures += check_status_dependencies(modules_dir, known, report)
    failures += check_status_versions(modules_dir, report)
    failures += check_architecture_roles(modules_dir, report)
    failures += check_active_tasks(active_tasks, known, report)
    failures += check_repo_mapping(known, report)

    print(f"知识完整性检查: ADR {len(load_adrs(decisions_dir))} 份 / 模块 {len(known)} 个 / ActiveTasks 1 份 / RepoMap 1 份")
    for line in report:
        print(line)
    if failures:
        print(f"\n结果: {failures} 项违规")
        return 1
    print("\n结果: 全部通过")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
