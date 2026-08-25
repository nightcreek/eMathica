#!/usr/bin/env python3
"""eMathica Documentation Integrity Checker。

检查:
  1. 模块完整性 —— Modules/<Name>/ 必须包含 Design.md / Development.md / Status.md
  2. Status Metadata —— Status.md front matter 五字段存在且取值合法（复用 generator_common 校验）
  3. Roadmap —— Documentation/eMathica-Roadmap.md 包含 GENERATED FILE 标记
  4. Root Cleanliness（Phase 6.3）—— Documentation/ 根目录 *.md 仅允许白名单文件；
     开发日志（AuditReport-* / PhaseReport-* / ImplementationReport-* / ValidationReport-*）
     必须移入 Logs/DocumentationSystem/YYYY-MM/，根目录出现即失败。

用法:
    python3 Documentation/Generator/check_documentation.py [--root <repo-root>]
    python3 Documentation/Generator/check_documentation.py --report   # 输出完整清单

退出码: 0 = 全部通过; 1 = 存在失败项（用于 CI / git hook）。

依赖 generator_common.py（共享解析/校验）。
"""

from __future__ import annotations

import argparse
from pathlib import Path

from generator_common import GENERATED_MARKER, REQUIRED_FIELDS, validate, resolve_root

REQUIRED_MODULE_FILES = ("Design.md", "Development.md", "Status.md")
ROADMAP_PATH = "eMathica-Roadmap.md"

# Phase 6.3：根目录 Markdown 显式白名单（README.md / Dashboard.md / eMathica-Roadmap.md）
ROOT_MD_WHITELIST = {"README.md", "Dashboard.md", "eMathica-Roadmap.md"}
# 开发日志命名模式：直接写入根目录即失败
REPORT_NAME_PATTERNS = ("AuditReport-", "PhaseReport-", "ImplementationReport-", "ValidationReport-")


def parse_front_matter(text: str) -> dict:
    """委托 generator_common 解析（保留函数名以便调用）。"""
    from generator_common import parse_front_matter as _parse
    return _parse(text)


def check_module_files(module_dir: Path, report: list[str]) -> int:
    failures = 0
    missing = [f for f in REQUIRED_MODULE_FILES if not (module_dir / f).is_file()]
    if missing:
        failures += 1
        report.append(f"[FAIL] {module_dir.name}: 缺少 {', '.join(missing)}")
    return failures


def check_status_metadata(status_path: Path, report: list[str]) -> int:
    meta = parse_front_matter(status_path.read_text(encoding="utf-8"))
    label = f"{status_path.parent.name}/{status_path.name}"
    problems = validate(meta, label)
    missing = [f for f in REQUIRED_FIELDS if f not in meta]
    if missing:
        report.append(f"[FAIL] {label}: front matter 缺少字段 {missing}")
        return 1
    for problem in problems:
        report.append(f"[FAIL] {problem}")
    return len(problems)


def check_roadmap(root: Path, report: list[str]) -> int:
    path = root / "Documentation" / ROADMAP_PATH
    if not path.is_file():
        report.append(f"[FAIL] 缺少 {ROADMAP_PATH}")
        return 1
    text = path.read_text(encoding="utf-8")
    if GENERATED_MARKER not in text:
        report.append(f"[FAIL] {ROADMAP_PATH} 缺少 '{GENERATED_MARKER}' 标记（应为生成文件）")
        return 1
    return 0


def check_root_cleanliness(root: Path, report: list[str]) -> int:
    """Phase 6.3：Documentation/ 根目录 *.md 白名单校验。"""
    doc_dir = root / "Documentation"
    failures = 0
    for md in sorted(doc_dir.glob("*.md")):
        name = md.name
        if name in ROOT_MD_WHITELIST:
            continue
        if name.startswith(REPORT_NAME_PATTERNS):
            report.append(
                f"[FAIL] {name}: 开发日志不得位于 Documentation/ 根目录，"
                f"请迁移至 Logs/DocumentationSystem/YYYY-MM/（白名单: {sorted(ROOT_MD_WHITELIST)}）"
            )
        else:
            report.append(f"[FAIL] {name}: 根目录 Markdown 不在白名单 {sorted(ROOT_MD_WHITELIST)}")
        failures += 1
    return failures


def main() -> int:
    parser = argparse.ArgumentParser(description="eMathica Documentation Integrity Checker")
    parser.add_argument("--root", default=None, help="仓库根目录（默认取脚本所在目录向上两级）")
    parser.add_argument("--report", action="store_true", help="输出通过项清单")
    args = parser.parse_args()

    root = resolve_root(Path(__file__), args.root)
    modules_dir = root / "Documentation" / "Modules"

    if not modules_dir.is_dir():
        print(f"[FAIL] 未找到模块目录 {modules_dir}")
        return 1

    report: list[str] = []
    failures = 0

    # 1. 模块完整性 + 2. Status 元数据
    module_dirs = sorted(
        d for d in modules_dir.iterdir()
        if d.is_dir() and any(d.iterdir())  # 仅处理非空目录
    )
    for module_dir in module_dirs:
        failures += check_module_files(module_dir, report)
        status_path = module_dir / "Status.md"
        if status_path.is_file():
            failures += check_status_metadata(status_path, report)
        if args.report:
            ok = all((module_dir / f).is_file() for f in REQUIRED_MODULE_FILES)
            report.append(f"[OK]   {module_dir.name}: 模块文件完整" if ok else "")

    # 3. Roadmap
    failures += check_roadmap(root, report)

    # 4. Root Cleanliness（Phase 6.3）
    failures += check_root_cleanliness(root, report)

    print(f"检查项: 模块 {len(module_dirs)} 个 / Roadmap 1 项 / Root 白名单 1 项")
    for line in report:
        if line.strip():
            print(line)
    if failures:
        print(f"\n结果: {failures} 项失败")
        return 1
    print("\n结果: 全部通过")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
