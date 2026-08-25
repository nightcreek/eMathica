#!/usr/bin/env python3
"""Validate Phase / Step documentation and regenerate the Roadmap atomically."""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path


def run_step(label: str, command: list[str], cwd: Path, capture: bool = False) -> subprocess.CompletedProcess[str]:
    print(f"[roadmap] {label}")
    result = subprocess.run(command, cwd=cwd, text=True, capture_output=capture)
    if capture and result.returncode != 0 and result.stderr:
        print(result.stderr.rstrip(), file=sys.stderr)
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate and generate the eMathica Documentation Roadmap")
    parser.add_argument("--root", default=None, help="repository root; defaults to the project root")
    args = parser.parse_args()

    script = Path(__file__).resolve()
    root = Path(args.root).resolve() if args.root else script.parents[2]
    documentation = root / "Documentation"
    generator = documentation / "Generator"
    modules = documentation / "Modules"
    phase_parser = generator / "parse_phase_steps.py"
    documentation_validator = generator / "check_documentation.py"
    roadmap_generator = generator / "generate_roadmap.py"

    if not modules.is_dir():
        print(f"[roadmap] missing Documentation/Modules under {root}", file=sys.stderr)
        return 1
    development_files = sorted(str(path) for path in modules.glob("*/Development.md"))
    if not development_files:
        print(f"[roadmap] no module Development.md files under {modules}", file=sys.stderr)
        return 1

    parsed = run_step(
        "1/4 parse and validate Phase / Step blocks",
        [sys.executable, str(phase_parser), *development_files],
        root,
        capture=True,
    )
    if parsed.returncode != 0:
        return parsed.returncode
    try:
        data = json.loads(parsed.stdout)
        phase_count = sum(len(module["phases"]) for module in data["modules"])
        step_count = sum(
            len(phase["steps"])
            for module in data["modules"]
            for phase in module["phases"]
        )
        print(f"[roadmap] parsed {len(data['modules'])} modules / {phase_count} phases / {step_count} steps")
    except (KeyError, TypeError, ValueError) as error:
        print(f"[roadmap] parser returned invalid validation output: {error}", file=sys.stderr)
        return 1

    checked = run_step(
        "2/4 validate Documentation metadata",
        [sys.executable, str(documentation_validator), "--root", str(root)],
        root,
    )
    if checked.returncode != 0:
        return checked.returncode

    generated = run_step(
        "3/4 generate Roadmap",
        [sys.executable, str(roadmap_generator), "--root", str(root)],
        root,
    )
    if generated.returncode != 0:
        return generated.returncode

    checked_again = run_step(
        "4/4 validate generated Roadmap",
        [sys.executable, str(documentation_validator), "--root", str(root)],
        root,
    )
    if checked_again.returncode != 0:
        return checked_again.returncode

    print(f"[roadmap] success: {documentation / 'eMathica-Roadmap.md'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
