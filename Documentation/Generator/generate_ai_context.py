#!/usr/bin/env python3
"""eMathica AI Context Generator（Phase 4）。

聚合各事实来源，生成 Documentation/AI/GeneratedContext.md——
供 ChatGPT / Codex / DeepSeek 等 AI Agent 快速读取项目状态的**生成视图**。

不替代人工维护的 AI/CurrentContext.md（该文件仍是事实来源之一）。

内容与来源:
    ## Project Snapshot              <- Knowledge/ProjectIdentity.md
    ## Architecture Principles       <- Knowledge/ArchitecturePrinciples.md
    ## Key Architecture Decisions    <- Knowledge/DecisionRecords/ADR-*.md（仅标题/状态/摘要）
    ## Module Status                 <- Modules/*/Status.md
    ## Module Dependencies           <- Modules/*/Status.md (dependencies)
    ## Current Development Focus     <- AI/ActiveTasks.md (focus front matter) + AI/CurrentContext.md
    ## Known Issues                  <- AI/KnownIssues.md

用法:
    python3 Documentation/Generator/generate_ai_context.py [--root <repo-root>]

依赖 generator_common.py（共享解析/排序）。
"""

from __future__ import annotations

import argparse
from pathlib import Path

from generator_common import (
    format_progress,
    load_adrs,
    load_modules,
    parse_front_matter,
    resolve_root,
    sort_modules,
)

HEADER = (
    "<!-- GENERATED FILE -->\n"
    "<!-- DO NOT EDIT MANUALLY -->\n"
    "<!-- Source: Knowledge/*, Modules/*/Status.md, "
    "AI/CurrentContext.md, AI/ActiveTasks.md, AI/KnownIssues.md -->\n"
    "<!-- Regenerate with: python3 Documentation/Generator/generate_ai_context.py -->\n"
)


def read(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8")
    except FileNotFoundError:
        return ""
    except OSError as exc:
        print(f"警告: 读取 {path} 失败: {exc}")
        return ""


def extract_section(text: str, heading_prefix: str) -> str:
    """返回第一个标题文本以 heading_prefix 开头的小节内容（不含标题行）。"""
    out: list[str] = []
    started = False
    for line in text.splitlines():
        stripped = line.lstrip()
        if stripped.startswith("#"):
            title = stripped.lstrip("#").strip()
            if not started and title.startswith(heading_prefix):
                started = True
            elif started:
                break
        elif started:
            out.append(line)
    return "\n".join(out).strip()


def extract_tables(text: str) -> list[str]:
    """提取所有连续 markdown 表格（以 | 开头的行为一组）。"""
    tables: list[str] = []
    current: list[str] = []
    for line in text.splitlines():
        if line.strip().startswith("|"):
            current.append(line.strip())
        else:
            if current:
                tables.append("\n".join(current))
                current = []
    if current:
        tables.append("\n".join(current))
    return tables


# --------------------------------------------------------------------------- #
# Project Snapshot
# --------------------------------------------------------------------------- #
def render_snapshot(project_identity: Path) -> str:
    text = read(project_identity)
    if not text:
        return "（未找到 `Knowledge/ProjectIdentity.md`）"
    section = extract_section(text, "一句话定位")
    tables = extract_tables(text)
    calc_table = next((t for t in tables if "基础计算器" in t or "计算器" in t), None)
    parts = [section] if section else []
    if calc_table:
        parts += ["", calc_table]
    if not parts:
        parts = ["（ProjectIdentity.md 结构已变更，未能提取快照；请直接阅读源文件）"]
    return "\n".join(parts) + "\n\n> 完整说明见 `Knowledge/ProjectIdentity.md`。"


# --------------------------------------------------------------------------- #
# Architecture Principles（4A）
# --------------------------------------------------------------------------- #
def render_architecture_principles(path: Path) -> str:
    text = read(path)
    if not text:
        return "（未找到 `Knowledge/ArchitecturePrinciples.md`）"
    bullets: list[str] = []
    for line in text.splitlines():
        stripped = line.strip()
        if stripped.startswith("## "):
            title = stripped[3:].strip()
            bullets.append(f"- {title}")
    if not bullets:
        return "（ArchitecturePrinciples.md 结构已变更，未提取到原则）"
    return "\n".join(bullets) + "\n\n> 完整原则与解释见 `Knowledge/ArchitecturePrinciples.md`。"


# --------------------------------------------------------------------------- #
# Key Architecture Decisions（4A：仅标题 / 状态 / Decision 摘要）
# --------------------------------------------------------------------------- #
def render_adr_summary(decisions_dir: Path) -> str:
    """仅标题 / Status（front matter 优先）/ Decision 摘要，完整内容跳转 ADR。"""
    adrs = load_adrs(decisions_dir)
    if not adrs:
        return "（未找到 ADR 文件）"
    parts: list[str] = []
    for adr in adrs:
        text = read(adr["path"])
        status = adr["status"] if adr["status"] != "Unknown" else "Unknown"
        decision = ""
        in_decision = False
        for ln in text.splitlines():
            if ln.startswith("## Decision"):
                in_decision = True
                continue
            if in_decision and ln.strip():
                decision = ln.strip()
                break
        parts += [
            f"### {adr['title']}",
            f"- Status: {status}",
            f"- Decision: {decision}" if decision else "- Decision: （未提取到摘要，见原文）",
            f"- Modules: {', '.join(adr['modules']) if adr['modules'] else '—'}",
            f"> 详见：`Knowledge/DecisionRecords/{adr['path'].name}`",
            "",
        ]
    return "\n".join(parts).strip()


# --------------------------------------------------------------------------- #
# Module Status / Dependencies
# --------------------------------------------------------------------------- #
def _load_sorted_modules(modules_dir: Path) -> list[dict]:
    modules, _ = load_modules(modules_dir)
    return sort_modules(modules)


def render_module_status(modules_dir: Path) -> str:
    modules = _load_sorted_modules(modules_dir)
    if not modules:
        return "（未找到模块 Status.md）"
    lines = ["| Module | Category | Status | Progress | Priority |",
             "|--------|----------|--------|:--------:|:--------:|"]
    for m in modules:
        lines.append(f"| {m['module']} | {m['category']} | {m['status']} | {format_progress(m)} | {m['priority']} |")
    return "\n".join(lines)


def render_module_dependencies(modules_dir: Path) -> str:
    """按模块输出 depends 列表（4B）。"""
    modules = _load_sorted_modules(modules_dir)
    if not modules:
        return "（未找到模块 Status.md）"
    parts: list[str] = []
    for m in modules:
        deps = m.get("dependencies") or []
        if isinstance(deps, str):
            deps = [deps]
        deps = [d for d in deps if d]
        if deps:
            parts.append(f"**{m['module']}** depends:")
            parts += [f"- {d}" for d in deps]
        else:
            parts.append(f"**{m['module']}**（无依赖）")
        parts.append("")
    return "\n".join(parts).strip() + "\n\n> 依赖来源：各模块 Status.md 的 `dependencies` 字段。图视图见 `Generated/DependencyGraph.md`。"


# --------------------------------------------------------------------------- #
# Current Development Focus（5A-3：单一事实来源 = ActiveTasks front matter）
# --------------------------------------------------------------------------- #
def render_focus(current_context: Path, active_tasks: Path) -> str:
    at_text = read(active_tasks)
    cc_text = read(current_context)
    parts: list[str] = []

    meta = parse_front_matter(at_text)
    tasks = meta.get("tasks") or []
    blocked = meta.get("blocked") or []
    if isinstance(tasks, str):
        tasks = [tasks]
    if isinstance(blocked, str):
        blocked = [blocked]

    if tasks:
        active = [t for t in tasks if isinstance(t, dict) and t.get("status") == "Active"]
        parts += ["### High Priority（AI/ActiveTasks.md）", ""]
        if active:
            for i, t in enumerate(active, 1):
                mod = t.get("module")
                parts.append(f"{i}. {mod} — {t['task']}" if mod else f"{i}. {t['task']}")
        else:
            parts.append("（无 Active 任务）")
        parts += ["", "### Blocked", ""]
        if blocked:
            for b in blocked:
                if isinstance(b, dict):
                    mod = b.get("module")
                    reason = b.get("reason", "")
                    parts.append(f"- {mod}：{reason}" if mod else f"- {reason}")
                else:
                    parts.append(f"- {b}")
        else:
            parts.append("None")
    else:
        # 回退：CurrentContext 当前阶段 + ActiveTasks 旧表格提取（兼容无 front matter 场景）
        stage = extract_section(cc_text, "当前开发阶段")
        if stage:
            parts += ["### Current Stage（AI/CurrentContext.md）", "", stage]
        for label, prefix in (("P0", "P0"), ("P1", "P1")):
            section = extract_section(at_text, prefix)
            if section:
                parts += ["", f"### {label}（AI/ActiveTasks.md）", "", section]

    if not parts:
        parts = ["（未能提取开发焦点，请直接阅读 AI/CurrentContext.md 与 AI/ActiveTasks.md）"]
    return "\n".join(parts)


def render_known_issues(known_issues: Path) -> str:
    text = read(known_issues)
    if not text:
        return "（未找到 `AI/KnownIssues.md`）"
    tables = extract_tables(text)
    if not tables:
        return "（AI/KnownIssues.md 中未找到表格；请直接阅读源文件）"
    return "\n\n".join(tables) + "\n\n> 完整问题清单见 `AI/KnownIssues.md`。"


# --------------------------------------------------------------------------- #
# 主流程
# --------------------------------------------------------------------------- #
def main() -> int:
    parser = argparse.ArgumentParser(description="eMathica AI Context Generator")
    parser.add_argument("--root", default=None, help="仓库根目录（默认取脚本所在目录向上两级）")
    args = parser.parse_args()

    root = resolve_root(Path(__file__), args.root)
    doc = root / "Documentation"
    sources = {
        "project_identity": doc / "Knowledge" / "ProjectIdentity.md",
        "principles": doc / "Knowledge" / "ArchitecturePrinciples.md",
        "decisions": doc / "Knowledge" / "DecisionRecords",
        "current_context": doc / "AI" / "CurrentContext.md",
        "active_tasks": doc / "AI" / "ActiveTasks.md",
        "known_issues": doc / "AI" / "KnownIssues.md",
    }
    output_path = doc / "AI" / "GeneratedContext.md"

    sections = [
        HEADER,
        "# eMathica — AI Generated Context",
        "",
        "> 自动生成的 AI 快速上下文视图（来源见各小节标题）。人工维护的 `AI/CurrentContext.md` 是事实来源之一，不冲突。",
        "",
        "## Project Snapshot",
        "",
        render_snapshot(sources["project_identity"]),
        "",
        "## Architecture Principles",
        "",
        render_architecture_principles(sources["principles"]),
        "",
        "## Key Architecture Decisions",
        "",
        render_adr_summary(sources["decisions"]),
        "",
        "## Module Status",
        "",
        render_module_status(doc / "Modules"),
        "",
        "## Module Dependencies",
        "",
        render_module_dependencies(doc / "Modules"),
        "",
        "## Current Development Focus",
        "",
        render_focus(sources["current_context"], sources["active_tasks"]),
        "",
        "## Known Issues",
        "",
        render_known_issues(sources["known_issues"]),
        "",
    ]
    output_path.write_text("\n".join(sections), encoding="utf-8")
    print(f"已生成 {output_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
