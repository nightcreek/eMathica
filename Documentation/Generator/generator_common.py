#!/usr/bin/env python3
"""eMathica Generator 共享核心（Phase 3A）。

统一负责：
  - Front Matter 解析
  - 模块加载（Documentation/Modules/*/Status.md）
  - Schema 校验（status / category / priority / progress）
  - 排序（priority -> category -> module）

所有生成器与检查器调用本模块，避免复制 parser / loader / validator。
仅使用 Python 3 标准库。
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

# --------------------------------------------------------------------------- #
# 契约常量（与 Generator/schema.md 一致）
# --------------------------------------------------------------------------- #
REQUIRED_FIELDS = ("module", "category", "status", "progress", "priority")

VALID_STATUS = {
    "Planned", "Designed", "Implementing",
    "Testing", "Stabilizing", "Completed", "Deprecated",
}
VALID_CATEGORY = {
    "Core Computation", "Calculator", "Input", "Infrastructure",
    "Rendering", "UI", "Extension", "Ecosystem",
}
VALID_PRIORITY = {"High", "Medium", "Low"}
PRIORITY_ORDER = {"High": 0, "Medium": 1, "Low": 2}

GENERATED_MARKER = "GENERATED FILE"


# --------------------------------------------------------------------------- #
# 路径解析
# --------------------------------------------------------------------------- #
def default_root(script_path: Path) -> Path:
    """脚本位于 <root>/Documentation/Generator/ 时，向上两级得到仓库根。"""
    return script_path.resolve().parents[2]


def resolve_root(script_path: Path, override: str | None) -> Path:
    if override:
        return Path(override).resolve()
    return default_root(script_path)


# --------------------------------------------------------------------------- #
# Front Matter 解析（极简 YAML 子集）
# 支持：key: value（标量）/ key: [ - item ]（列表）/ key: [ - k: v ... ]（对象列表）
# --------------------------------------------------------------------------- #
def _fm_indent(line: str) -> int:
    return len(line) - len(line.lstrip())


def _fm_clean(value: str) -> str:
    """剥离首尾成对引号（YAML 标量）。"""
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in ('"', "'"):
        return value[1:-1]
    return value


def _fm_parse_block(lines: list[str], base: int):
    """解析一个缩进块（map 或 seq），原地消费 lines。返回值。"""
    if not lines:
        return {}
    if lines[0].lstrip().startswith("- "):
        return _fm_parse_seq(lines, base)
    return _fm_parse_map(lines, base)


def _fm_parse_map(lines: list[str], base: int) -> dict:
    data: dict[str, object] = {}
    while lines:
        raw = lines[0]
        if _fm_indent(raw) < base or raw.lstrip().startswith("- "):
            break
        key, sep, value = raw.lstrip().partition(":")
        if not sep:
            lines.pop(0)
            continue
        key = key.strip()
        value = _fm_clean(value)
        lines.pop(0)
        if value == "[]":
            data[key] = []
        elif value:
            data[key] = value
        else:
            block = []
            while lines and _fm_indent(lines[0]) > base:
                block.append(lines.pop(0))
            if block:
                data[key] = _fm_parse_block(block, _fm_indent(block[0]))
            else:
                data[key] = []
    return data


def _fm_parse_seq(lines: list[str], base: int) -> list:
    items: list = []
    while lines:
        raw = lines[0]
        if _fm_indent(raw) != base or not raw.lstrip().startswith("- "):
            break
        rest = raw.lstrip()[2:].lstrip()
        lines.pop(0)
        if ":" in rest:
            key, _, val = rest.partition(":")
            key = key.strip()
            val = _fm_clean(val)
            item: dict[str, object] = {key: (val if val != "[]" else [])}
            block = []
            while lines and _fm_indent(lines[0]) > base:
                block.append(lines.pop(0))
            if block:
                sub = _fm_parse_block(block, _fm_indent(block[0]))
                if isinstance(sub, dict):
                    item.update(sub)
            items.append(item)
        else:
            items.append(rest)
    return items


def parse_front_matter(text: str) -> dict:
    """解析文件首部 ``--- ... ---`` 块。

    支持标量 ``key: value``、列表 ``key:\\n  - item``、对象列表
    ``key:\\n  - k1: v1\\n    k2: v2``。忽略注释行（# 开头）。
    """
    m = re.match(r"^---\n(.*?)\n---", text, re.DOTALL)
    if not m:
        return {}
    lines = [ln for ln in m.group(1).splitlines()
             if ln.strip() and not ln.lstrip().startswith("#")]
    return _fm_parse_map(lines, 0)


# --------------------------------------------------------------------------- #
# Schema 校验
# --------------------------------------------------------------------------- #
def validate(meta: dict, label: str) -> list[str]:
    """校验 front matter 字段，返回问题列表（空 = 通过）。"""
    problems: list[str] = []
    missing = [f for f in REQUIRED_FIELDS if f not in meta]
    if missing:
        problems.append(f"{label}: 缺少字段 {missing}")
        return problems  # 缺字段即停止细分，避免级联噪音

    if meta["category"] not in VALID_CATEGORY:
        problems.append(f"{label}: category={meta['category']!r} 不在白名单 {sorted(VALID_CATEGORY)}")
    if meta["status"] not in VALID_STATUS:
        problems.append(f"{label}: status={meta['status']!r} 不在白名单 {sorted(VALID_STATUS)}")
    if meta["priority"] not in VALID_PRIORITY:
        problems.append(f"{label}: priority={meta['priority']!r} 不在白名单 {sorted(VALID_PRIORITY)}")
    try:
        progress = int(meta["progress"])
        if not 0 <= progress <= 100:
            problems.append(f"{label}: progress={meta['progress']!r} 越界 (0-100)")
    except ValueError:
        problems.append(f"{label}: progress={meta['progress']!r} 不是整数")
    return problems


# --------------------------------------------------------------------------- #
# Version-aware 校验（Phase 6.1B）
# --------------------------------------------------------------------------- #
def validate_versions(meta: dict, label: str) -> list[str]:
    """校验可选版本字段（current_version / versions）。

    规则：
      - 声明 current_version 时 versions 必须非空且含该版本（否则 FAIL）；
      - version id 在节点内唯一；
      - 每个版本 status 合法、progress 0-100；
      - 顶层 status/progress 必须与 current_version 条目一致（节点显示即当前版本）。
    Version-less 节点（无 current_version）合法，不强制添加版本。
    """
    problems: list[str] = []
    current = meta.get("current_version")
    versions = meta.get("versions") or []
    if current is None:
        return problems
    if not isinstance(versions, list) or not versions:
        problems.append(f"{label}: 声明 current_version={current!r} 但 versions 缺失或为空")
        return problems

    seen: set[str] = set()
    current_entry: dict | None = None
    for v in versions:
        if not isinstance(v, dict):
            problems.append(f"{label}: versions 条目格式错误（应为对象）")
            continue
        vid = str(v.get("version", "")).strip()
        if not vid:
            problems.append(f"{label}: versions 条目缺少 version")
            continue
        if vid in seen:
            problems.append(f"{label}: version {vid!r} 重复（同一节点内必须唯一）")
        seen.add(vid)
        vstatus = v.get("status", "")
        if vstatus not in VALID_STATUS:
            problems.append(f"{label}: version {vid!r} status={vstatus!r} 不在白名单 {sorted(VALID_STATUS)}")
        try:
            vprogress = int(v.get("progress", ""))
            if not 0 <= vprogress <= 100:
                problems.append(f"{label}: version {vid!r} progress={vprogress!r} 越界 (0-100)")
        except (TypeError, ValueError):
            problems.append(f"{label}: version {vid!r} progress 非整数")
        if vid == current:
            current_entry = v

    if current_entry is None:
        problems.append(f"{label}: current_version={current!r} 不在 versions 中")
        return problems

    # 节点显示数据必须来自 current_version：顶层必须与当前版本一致
    if meta.get("status") != current_entry.get("status"):
        problems.append(f"{label}: 顶层 status={meta.get('status')!r} 与 current_version 的 status={current_entry.get('status')!r} 不一致")
    try:
        top_progress = int(meta.get("progress", ""))
        cur_progress = int(current_entry.get("progress", ""))
        if top_progress != cur_progress:
            problems.append(f"{label}: 顶层 progress={top_progress!r} 与 current_version 的 progress={cur_progress!r} 不一致")
    except (TypeError, ValueError):
        problems.append(f"{label}: 顶层 progress 或 current_version progress 非整数")
    return problems


# --------------------------------------------------------------------------- #
# 模块加载与排序
# --------------------------------------------------------------------------- #
def load_modules(modules_dir: Path) -> tuple[list[dict], list[str]]:
    """读取 Modules/*/Status.md。

    返回 (modules, problems)：
      - modules：含合法 module 字段的元数据列表（含有问题项，由调用方决定是否丢弃）；
      - problems：schema 校验问题列表。
    """
    modules: list[dict] = []
    problems: list[str] = []
    for status_path in sorted(modules_dir.glob("*/Status.md")):
        meta = parse_front_matter(status_path.read_text(encoding="utf-8"))
        label = f"{status_path.parent.name}/{status_path.name}"
        if not meta.get("module"):
            problems.append(f"{label}: 缺少 module 字段或 front matter，已跳过")
            continue
        problems.extend(validate(meta, label))
        modules.append(meta)
    return modules, problems


def sort_modules(modules: list[dict]) -> list[dict]:
    """统一排序：priority（High→Medium→Low）→ category → module。确定性输出。"""
    return sorted(
        modules,
        key=lambda m: (
            PRIORITY_ORDER.get(m.get("priority"), 9),
            m.get("category", ""),
            m.get("module", ""),
        ),
    )


def format_progress(meta: dict) -> str:
    progress = meta.get("progress", "Unknown")
    if isinstance(progress, str) and progress.isdigit():
        return f"{progress}%"
    return str(progress) if progress else "Unknown"


# --------------------------------------------------------------------------- #
# ADR 加载（Phase 5A-2：元数据在 front matter，module 关系由数据驱动）
# --------------------------------------------------------------------------- #
ADR_STATUS_WHITELIST = {"Adopted", "Accepted", "Proposed", "Rejected", "Superseded", "Deprecated"}


def load_adrs(decisions_dir: Path) -> list[dict]:
    """读取 Knowledge/DecisionRecords/ADR-*.md 的 front matter。

    返回列表，每项含 id / status / modules / path / title：
      - id、status、modules 来自 front matter（缺失时给出默认值并在 meta_missing 中标记）；
      - title 来自文件首个 `# ` 标题。
    """
    adrs: list[dict] = []
    for path in sorted(decisions_dir.glob("ADR-*.md")):
        text = path.read_text(encoding="utf-8", errors="replace")
        meta = parse_front_matter(text)
        title = next((ln[2:].strip() for ln in text.splitlines() if ln.startswith("# ")), path.stem)
        modules = meta.get("modules") or []
        if isinstance(modules, str):
            modules = [modules]
        adrs.append({
            "id": str(meta.get("id") or path.stem),
            "status": str(meta.get("status") or "Unknown"),
            "modules": [m for m in modules if m],
            "path": path,
            "title": title,
            "_meta_ok": bool(meta.get("id")) and bool(meta.get("status")) and bool(modules),
        })
    return adrs


def module_to_adrs(adrs: list[dict]) -> dict[str, list[str]]:
    """由 ADR front matter 的 modules 反推出 Module → [ADR ids]（Phase 5A-2）。"""
    mapping: dict[str, list[str]] = {}
    for adr in adrs:
        for module in adr["modules"]:
            mapping.setdefault(module, []).append(adr["id"])
    for module in mapping:
        mapping[module].sort()
    return mapping


# --------------------------------------------------------------------------- #
# Repository / Package → Module 映射（Phase 6A：唯一映射事实源）
# --------------------------------------------------------------------------- #
def load_repository_map(map_path: Path | None = None) -> dict:
    """读取结构化 repository identity / path mapping。

    ``repositories`` 保存 repository identity 与 aggregate workspace path；
    ``module_paths`` 保存 repository-relative package/path → Documentation Module。
    """
    path = map_path or (Path(__file__).resolve().parent / "repository_module_map.json")
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (FileNotFoundError, json.JSONDecodeError, OSError):
        return {}
    return data if isinstance(data, dict) else {}


def load_repository_module_map(map_path: Path | None = None) -> dict[str, list[str]]:
    """返回 aggregate-relative path → Documentation Module 的兼容投影。

    主 Schema 将 repository identity、aggregate workspace path 和
    repository-relative path 分开保存；变更感知仍使用此投影做路径匹配。
    也兼容旧的平铺格式，便于渐进迁移。
    """
    data = load_repository_map(map_path)
    module_paths = data.get("module_paths")
    if isinstance(module_paths, dict):
        out: dict[str, list[str]] = {}
        for repository, paths in module_paths.items():
            if not isinstance(paths, dict):
                continue
            aggregate_prefix = str(
                (data.get("repositories", {}).get(repository, {}) or {}).get(
                    "aggregate_workspace_path", repository
                )
            ).strip("/")
            for relative_path, modules in paths.items():
                if not isinstance(modules, list):
                    continue
                relative_path = str(relative_path).strip("/")
                prefix = aggregate_prefix
                if relative_path and relative_path != ".":
                    prefix = f"{aggregate_prefix}/{relative_path}"
                out[prefix] = [m for m in modules if isinstance(m, str)]
        return out

    # Legacy nested form: {"repositories": {"path": {"modules": [...]}}}
    repos = data.get("repositories")
    if isinstance(repos, dict):
        out = {}
        for key, value in repos.items():
            if isinstance(value, dict) and isinstance(value.get("modules"), list):
                out[str(key)] = [m for m in value["modules"] if isinstance(m, str)]
        return out
    # 平铺形式：{"path": ["Module", ...]}
    out = {}
    for key, value in data.items():
        if isinstance(key, str) and isinstance(value, list):
            out[key] = [m for m in value if isinstance(m, str)]
    return out


def validate_repository_module_map(known_modules: set[str], map_path: Path | None = None) -> list[str]:
    """校验 repository_module_map.json：合法 / 模块存在 / 非空 / 无重复条目。"""
    problems: list[str] = []
    data = load_repository_module_map(map_path)
    if not data:
        return ["repository_module_map.json 无法解析或为空（或格式不受支持）"]
    for path, modules in data.items():
        if not path.strip():
            problems.append("mapping: 存在空 path 键")
        if not isinstance(modules, list) or not modules:
            problems.append(f"mapping {path!r}: modules 列表为空或缺失")
            continue
        for module in modules:
            if module not in known_modules:
                problems.append(f"mapping {path!r}: 模块 {module!r} 不存在")
        if len(set(modules)) != len(modules):
            problems.append(f"mapping {path!r}: modules 存在重复条目")
    return problems


def err(message: str) -> None:
    print(message, file=sys.stderr)
