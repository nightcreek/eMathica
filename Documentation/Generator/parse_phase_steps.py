#!/usr/bin/env python3
"""Read and validate embedded Phase / Step roadmap blocks.

This is a read-only pilot parser. It intentionally supports only the small
YAML subset used by Development.md roadmap blocks and never writes files.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path


ALLOWED_STATUSES = {
    "Developing",
    "Planned",
    "Designed",
    "Implementing",
    "Testing",
    "Stabilizing",
    "Completed",
    "Blocked",
    "Deprecated",
}

SCALAR_KEYS = {
    "id",
    "name",
    "order",
    "status",
    "current",
    "next",
    "next_action",
    "validation_state",
}


class SchemaError(ValueError):
    pass


def scalar(value: str):
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
        return value[1:-1]
    if value == "true":
        return True
    if value == "false":
        return False
    if re.fullmatch(r"-?\d+", value):
        return int(value)
    return value


def key_value(line: str, expected_indent: int):
    indent = len(line) - len(line.lstrip(" "))
    if indent != expected_indent:
        raise SchemaError(f"unexpected indentation: {line!r}")
    text = line.strip()
    key, separator, value = text.partition(":")
    if not separator or not key:
        raise SchemaError(f"expected key: value: {line!r}")
    return key.strip(), scalar(value)


def extract_blocks(text: str) -> list[list[str]]:
    pattern = re.compile(r"^```yaml\s*$\n(.*?)^```\s*$", re.MULTILINE | re.DOTALL)
    blocks = []
    for match in pattern.finditer(text):
        lines = [line.rstrip() for line in match.group(1).splitlines()]
        if any(line.strip() == "roadmap:" for line in lines):
            blocks.append(lines)
    return blocks


def parse_block(lines: list[str], source: str) -> dict:
    if not lines or lines[0].strip() != "roadmap:":
        raise SchemaError(f"{source}: roadmap root is missing")

    phase: dict[str, object] = {"steps": []}
    steps: list[dict[str, object]] = phase["steps"]  # type: ignore[assignment]
    mode = "phase"
    step: dict[str, object] | None = None
    list_key: str | None = None

    for raw in lines[1:]:
        if not raw.strip() or raw.lstrip().startswith("#"):
            continue
        indent = len(raw) - len(raw.lstrip(" "))
        text = raw.strip()

        if indent == 2 and text == "steps: []":
            mode = "steps"
            list_key = None
            continue

        if indent == 2 and text == "steps:":
            mode = "steps"
            list_key = None
            continue

        if indent == 2 and text.endswith(":") and text[:-1] in {"depends_on"}:
            key = text[:-1]
            if key in phase:
                raise SchemaError(f"{source}: duplicate key {key}")
            phase[key] = []
            list_key = key
            mode = "phase-list"
            continue

        if mode == "phase-list" and indent == 4 and text.startswith("- "):
            phase[list_key].append(scalar(text[2:]))  # type: ignore[union-attr]
            continue

        if mode == "steps" and indent == 4 and text.startswith("- "):
            rest = text[2:].strip()
            key, separator, value = rest.partition(":")
            if not separator or key != "id":
                raise SchemaError(f"{source}: each step must start with '- id:'")
            step = {"id": scalar(value)}
            steps.append(step)
            continue

        if mode == "steps" and indent == 6 and step is not None:
            key, value = key_value(raw, 6)
            if key not in SCALAR_KEYS and key != "depends_on":
                raise SchemaError(f"{source}: unsupported step key {key!r}")
            if key in step:
                raise SchemaError(f"{source}: duplicate step key {key}")
            step[key] = value
            continue

        if indent == 2 and mode in {"phase", "phase-list"}:
            key, value = key_value(raw, 2)
            if key not in SCALAR_KEYS and key != "depends_on":
                raise SchemaError(f"{source}: unsupported phase key {key!r}")
            if key in phase:
                raise SchemaError(f"{source}: duplicate phase key {key}")
            phase[key] = value
            mode = "phase"
            list_key = None
            continue

        if mode == "steps" and indent == 4 and text == "depends_on:":
            if step is None:
                raise SchemaError(f"{source}: step depends_on without a step")
            step["depends_on"] = []
            list_key = "step.depends_on"
            mode = "step-list"
            continue

        if mode == "step-list" and indent == 6 and text.startswith("- "):
            step["depends_on"].append(scalar(text[2:]))  # type: ignore[union-attr]
            continue

        raise SchemaError(f"{source}: unsupported roadmap line: {raw!r}")

    required = {"id", "name", "order", "status", "current"}
    missing = sorted(required - phase.keys())
    if missing:
        raise SchemaError(f"{source}: phase missing required keys: {', '.join(missing)}")
    if not isinstance(phase["id"], str) or not phase["id"]:
        raise SchemaError(f"{source}: phase id must be a non-empty string")
    if not isinstance(phase["name"], str) or not phase["name"]:
        raise SchemaError(f"{source}: phase name must be a non-empty string")
    if not isinstance(phase["order"], int):
        raise SchemaError(f"{source}: phase order must be an integer")
    if phase["status"] not in ALLOWED_STATUSES:
        raise SchemaError(f"{source}: invalid phase status {phase['status']!r}")
    if not isinstance(phase["current"], bool):
        raise SchemaError(f"{source}: phase current must be boolean")

    step_required = {"id", "name", "order", "status", "current"}
    step_ids: set[str] = set()
    for item in steps:
        missing = sorted(step_required - item.keys())
        if missing:
            raise SchemaError(f"{source}: step missing required keys: {', '.join(missing)}")
        step_id = item["id"]
        if not isinstance(step_id, str) or not step_id:
            raise SchemaError(f"{source}: step id must be a non-empty string")
        if step_id in step_ids:
            raise SchemaError(f"{source}: duplicate step id {step_id}")
        step_ids.add(step_id)
        if not isinstance(item["name"], str) or not item["name"]:
            raise SchemaError(f"{source}: step name must be a non-empty string")
        if not isinstance(item["order"], int):
            raise SchemaError(f"{source}: step order must be an integer")
        if item["status"] not in ALLOWED_STATUSES:
            raise SchemaError(f"{source}: invalid step status {item['status']!r}")
        if not isinstance(item["current"], bool):
            raise SchemaError(f"{source}: step current must be boolean")

    return phase


def parse_file(path: Path) -> dict:
    text = path.read_text(encoding="utf-8")
    blocks = extract_blocks(text)
    if not blocks:
        raise SchemaError(f"{path}: no roadmap YAML block found")
    phases = [
        parse_block(block, f"{path} [phase block {index}]")
        for index, block in enumerate(blocks, start=1)
    ]
    phase_ids = [phase["id"] for phase in phases]
    if len(phase_ids) != len(set(phase_ids)):
        duplicates = sorted({phase_id for phase_id in phase_ids if phase_ids.count(phase_id) > 1})
        raise SchemaError(f"{path}: duplicate phase id(s): {', '.join(duplicates)}")

    all_phase_ids = set(phase_ids)
    all_step_ids = {step["id"] for phase in phases for step in phase["steps"]}
    for phase in phases:
        for target in phase.get("depends_on", []):
            if target not in all_phase_ids:
                raise SchemaError(f"{path}: unknown phase dependency {target}")
        for step in phase["steps"]:
            for target in step.get("depends_on", []):
                if target not in all_step_ids:
                    raise SchemaError(f"{path}: unknown step dependency {target}")

    return {
        "module": path.parent.name,
        "file": str(path),
        "phases": sorted(phases, key=lambda item: (item["order"], item["id"])),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate embedded eMathica Phase / Step roadmap blocks")
    parser.add_argument("paths", nargs="+", type=Path)
    args = parser.parse_args()

    results = []
    try:
        for path in args.paths:
            results.append(parse_file(path))
    except (OSError, SchemaError) as error:
        print(f"VALIDATION FAILED: {error}", file=sys.stderr)
        return 1

    global_phase_ids: list[str] = []
    global_step_ids: list[str] = []
    for result in results:
        global_phase_ids.extend(phase["id"] for phase in result["phases"])
        global_step_ids.extend(
            step["id"] for phase in result["phases"] for step in phase["steps"]
        )
    if len(global_phase_ids) != len(set(global_phase_ids)):
        duplicates = sorted({item for item in global_phase_ids if global_phase_ids.count(item) > 1})
        print(
            "VALIDATION FAILED: duplicate phase id across modules: " + ", ".join(duplicates),
            file=sys.stderr,
        )
        return 1
    if len(global_step_ids) != len(set(global_step_ids)):
        duplicates = sorted({item for item in global_step_ids if global_step_ids.count(item) > 1})
        print(
            "VALIDATION FAILED: duplicate step id across modules: " + ", ".join(duplicates),
            file=sys.stderr,
        )
        return 1

    print(json.dumps({"modules": results}, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
