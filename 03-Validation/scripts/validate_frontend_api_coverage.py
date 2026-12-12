#!/usr/bin/env python3
"""Check that public Swift API symbols occur in their frontend contracts.

This lexical check covers public method names, external argument labels, explicit
public property names, and cases declared by public enums. It does not validate
parameter semantics, errors, cancellation, ownership, examples, tests, or implementation claims.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
GROUPS = {
    "Notebook": (
        [ROOT / "02-Packages/Notebook/Sources/Notebook"],
        ROOT / "02-Packages/Notebook/NOTEBOOK-FRONTEND-API.md",
    ),
    "Audio": (
        [
            ROOT / "02-Packages/AudioCreation/Sources/AudioCreation",
            ROOT / "02-Packages/AudioFeature/Sources/AudioFeature",
            ROOT / "02-Packages/AudioPlayback/Sources/AudioPlayback",
        ],
        ROOT / "02-Packages/AudioCreation/AUDIO-FRONTEND-API.md",
    ),
}
DECLARATION = re.compile(
    r"public\s+(?:(?:static|class|nonisolated|mutating|nonmutating|final|override|"
    r"convenience|distributed|isolated)\s+)*(?:func|init)\s+"
    r"([A-Za-z_][A-Za-z0-9_]*)\s*\("
)
PROPERTY = re.compile(r"public\s+(?:(?:static|class|override|final)\s+)*(?:let|var)\s+([A-Za-z_][A-Za-z0-9_]*)")
PUBLIC_ENUM = re.compile(r"^(\s*)public\s+(?:indirect\s+)?enum\s+[A-Za-z_][A-Za-z0-9_]*\b")
ENUM_CASE = re.compile(r"^\s*case\s+(.+?)\s*$")


def split_arguments(arguments: str) -> list[str]:
    result: list[str] = []
    start = 0
    depth = 0
    for index, character in enumerate(arguments):
        if character in "(<[{":
            depth += 1
        elif character in ")>]}" and depth:
            depth -= 1
        elif character == "," and depth == 0:
            result.append(arguments[start:index].strip())
            start = index + 1
    tail = arguments[start:].strip()
    if tail:
        result.append(tail)
    return result


def declaration_inventory(source_dirs: list[Path]) -> tuple[set[str], set[str], set[str]]:
    methods: set[str] = set()
    labels: set[str] = set()
    properties: set[str] = set()
    for source_dir in source_dirs:
        for source in source_dir.rglob("*.swift"):
            content = source.read_text(encoding="utf-8")
            properties.update(PROPERTY.findall(content))
            for match in DECLARATION.finditer(content):
                name = match.group(1)
                if name != "init":
                    methods.add(name)
                cursor = match.end()
                depth = 1
                while cursor < len(content) and depth:
                    if content[cursor] == "(":
                        depth += 1
                    elif content[cursor] == ")":
                        depth -= 1
                    cursor += 1
                signature = content[match.end() : cursor - 1]
                for argument in split_arguments(signature):
                    declaration = argument.split("=", 1)[0].split(":", 1)[0].strip().split()
                    if not declaration:
                        continue
                    external_label = declaration[0]
                    labels.add(declaration[-1] if external_label == "_" else external_label)
    return methods, labels, properties


def public_enum_cases(source_dirs: list[Path]) -> set[str]:
    cases: set[str] = set()
    for source_dir in source_dirs:
        for source in source_dir.rglob("*.swift"):
            lines = source.read_text(encoding="utf-8").splitlines()
            for start, line in enumerate(lines):
                declaration = PUBLIC_ENUM.match(line)
                if not declaration:
                    continue
                case_indent = len(declaration.group(1)) + 4
                # Several small public enums are intentionally kept on one line.
                # The original line-only scan skipped those cases entirely.
                same_line_body = line.partition("{")[2].rpartition("}")[0]
                if same_line_body and "{" in line and "}" in line:
                    inline_case = re.search(r"\bcase\s+(.+)$", same_line_body)
                    if inline_case:
                        for item in split_arguments(inline_case.group(1)):
                            name = re.match(r"([A-Za-z_][A-Za-z0-9_]*)", item.strip())
                            if name:
                                cases.add(name.group(1))
                    continue
                depth = 0
                for index in range(start, len(lines)):
                    current = lines[index]
                    if depth == 1:
                        match = ENUM_CASE.match(current)
                        indentation = len(current) - len(current.lstrip())
                        if match and indentation == case_indent:
                            for item in split_arguments(match.group(1)):
                                name = re.match(r"([A-Za-z_][A-Za-z0-9_]*)", item.strip())
                                if name:
                                    cases.add(name.group(1))
                    depth += current.count("{") - current.count("}")
                    if index > start and depth <= 0:
                        break
    return cases


def main() -> int:
    failed = False
    for name, (source_dirs, contract_path) in GROUPS.items():
        methods, labels, properties = declaration_inventory(source_dirs)
        cases = public_enum_cases(source_dirs)
        contract = contract_path.read_text(encoding="utf-8")
        missing_methods = sorted(method for method in methods if method not in contract)
        missing_labels = sorted(label for label in labels if label not in contract)
        missing_properties = sorted(name for name in properties if name not in contract)
        missing_cases = sorted(name for name in cases if name not in contract)
        print(
            f"{name}: {len(methods)} public method names, {len(labels)} public argument labels, "
            f"{len(properties)} public property names, {len(cases)} public enum cases; "
            f"{len(missing_methods)} methods, {len(missing_labels)} labels, "
            f"{len(missing_properties)} properties, and {len(missing_cases)} cases absent"
        )
        if missing_methods:
            failed = True
            print("  Missing methods: " + ", ".join(missing_methods))
        if missing_labels:
            failed = True
            print("  Missing argument labels: " + ", ".join(missing_labels))
        if missing_properties:
            failed = True
            print("  Missing property names: " + ", ".join(missing_properties))
        if missing_cases:
            failed = True
            print("  Missing enum case names: " + ", ".join(missing_cases))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
