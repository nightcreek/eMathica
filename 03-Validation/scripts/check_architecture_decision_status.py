#!/usr/bin/env python3
"""Check structured D01-D07 status data, its Markdown view, and duplicate claims."""

from __future__ import annotations

import re
import json
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
CANONICAL = ROOT / "03-Validation/Architecture-Decision-Status.md"
REGISTRY = ROOT / "03-Validation/architecture-decisions.json"
VALID = {
    "PROPOSED",
    "PROTOTYPED",
    "VERTICAL_SLICE_VALIDATED",
    "FROZEN",
    "REOPENED",
    "SUPERSEDED",
}
EXPECTED = {f"D{i:02}" for i in range(1, 8)}
ROW = re.compile(r"^\|\s*(D\d{2})\s+([^|]+?)\s*\|\s*`([^`]+)`\s*\|", re.MULTILINE)
ID = re.compile(r"\bD\d{2}\b")
STATUS_CLAIM = re.compile(
    r"\b(D\d{2})\b.{0,80}\b(?:PROPOSED|PROTOTYPED|VERTICAL_SLICE_VALIDATED|FROZEN|REOPENED|SUPERSEDED)\b"
    r"|\b(?:PROPOSED|PROTOTYPED|VERTICAL_SLICE_VALIDATED|FROZEN|REOPENED|SUPERSEDED)\b.{0,80}\b(D\d{2})\b"
)
STALE_CLAIM = re.compile(
    r"\bD03\b.{0,100}(?:待编译实验|待接口实验|尚未证明可编译|未证明其可编译)"
    r"|\bD01\b.{0,100}(?:仍待最小接口试验|待最小接口试验|仍待接口原型比较)"
)


def main() -> int:
    registry = json.loads(REGISTRY.read_text(encoding="utf-8"))
    registry_items = registry.get("decisions", [])
    registry_by_id = {item.get("id"): item for item in registry_items}
    text = CANONICAL.read_text(encoding="utf-8")
    rows = ROW.findall(text)
    ids = [decision_id for decision_id, _, _ in rows]
    errors: list[str] = []

    if registry.get("schemaVersion") != 1:
        errors.append("architecture-decisions.json schemaVersion must be 1")
    registry_ids = [item.get("id") for item in registry_items]
    if len(registry_ids) != len(set(registry_ids)):
        errors.append("architecture-decisions.json contains duplicate decision IDs")
    if set(registry_ids) != EXPECTED:
        errors.append(
            f"architecture-decisions.json IDs must be {sorted(EXPECTED)}, "
            f"found {sorted(set(registry_ids))}"
        )
    for item in registry_items:
        if item.get("status") not in VALID:
            errors.append(f"{item.get('id')} has invalid registry status {item.get('status')!r}")
        if not isinstance(item.get("title"), str) or not item["title"].strip():
            errors.append(f"{item.get('id')} has no non-empty title")

    if len(ids) != len(set(ids)):
        errors.append("canonical table contains duplicate decision IDs")
    if set(ids) != EXPECTED:
        errors.append(f"canonical table IDs must be {sorted(EXPECTED)}, found {sorted(set(ids))}")
    for decision_id, title, status in rows:
        if status not in VALID:
            errors.append(f"{decision_id} has invalid status {status!r}")
        registered = registry_by_id.get(decision_id)
        if registered is None:
            continue
        if status != registered.get("status"):
            errors.append(
                f"{decision_id} Markdown status {status!r} does not match registry "
                f"{registered.get('status')!r}"
            )
        if title.strip() != registered.get("title"):
            errors.append(
                f"{decision_id} Markdown title {title.strip()!r} does not match registry "
                f"{registered.get('title')!r}"
            )

    current_roots = [ROOT / "01-Architecture", ROOT / "02-Packages", ROOT / "03-Validation"]
    for current_root in current_roots:
        for path in current_root.rglob("*.md"):
            if path == CANONICAL:
                continue
            body = path.read_text(encoding="utf-8")
            referenced_ids = ID.findall(body)
            for decision_id in referenced_ids:
                if decision_id not in EXPECTED:
                    errors.append(
                        f"{path.relative_to(ROOT)} references unknown decision {decision_id}"
                    )
            if referenced_ids and "Architecture-Decision-Status.md" not in body:
                errors.append(
                    f"{path.relative_to(ROOT)} references a decision without linking the canonical status table"
                )
            for line_number, line in enumerate(body.splitlines(), 1):
                if STATUS_CLAIM.search(line):
                    errors.append(
                        f"{path.relative_to(ROOT)}:{line_number} repeats a decision status; "
                        "use the canonical status table instead"
                    )
                if STALE_CLAIM.search(line):
                    errors.append(
                        f"{path.relative_to(ROOT)}:{line_number} contains a stale prototype-state phrase"
                    )

    if errors:
        print("Architecture decision status check FAILED:")
        print("\n".join(f"- {error}" for error in errors))
        return 1
    print(
        f"Architecture decision status check passed: {len(rows)} structured decisions, "
        "Markdown view synchronized, no duplicate claims."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
