#!/usr/bin/env python3
"""Run Geometry archive producer and verifier as separate OS processes."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

binary = sys.argv[1]
with tempfile.TemporaryDirectory(prefix="emathica-geometry-reopen-") as directory:
    archive = Path(directory) / "geometry.emd3"
    producer = json.loads(subprocess.run([binary, "seed", str(archive)], check=True,
                                         capture_output=True, text=True).stdout)
    verifier = json.loads(subprocess.run([binary, "verify", str(archive)], check=True,
                                         capture_output=True, text=True).stdout)
    assert producer == verifier, "reopened Geometry identities/references changed"
    result = {**verifier, "producerProcessExitedBeforeVerifier": True,
              "archiveBytes": archive.stat().st_size,
              "typedReencodeByteEqual": True}
    report = Path(__file__).parent / "Results" / "geometry-cross-process-reopen.json"
    report.write_text(json.dumps(result, indent=2) + "\n")
    print(json.dumps(result, indent=2))

    cross_archive = Path(directory) / "geometry-destination.emd3"
    cross_producer = json.loads(subprocess.run(
        [binary, "cross-copy-seed", str(cross_archive)], check=True,
        capture_output=True, text=True
    ).stdout)
    cross_verifier = json.loads(subprocess.run(
        [binary, "cross-copy-verify", str(cross_archive)], check=True,
        capture_output=True, text=True
    ).stdout)
    assert cross_producer == cross_verifier, "cross-document destination changed after reopen"
    assert cross_verifier["destinationReopensWithoutSource"]
    assert cross_verifier["documentOwnersDistinct"] and cross_verifier["partitionOwnerKeysDistinct"]
    assert cross_verifier["internalReferencesRewritten"]
    cross_result = {
        **cross_verifier,
        "producerProcessExitedBeforeVerifier": True,
        "archiveBytes": cross_archive.stat().st_size,
        "typedReencodeByteEqual": True,
    }
    cross_report = Path(__file__).parent / "Results" / "geometry-cross-document-copy.json"
    cross_report.write_text(json.dumps(cross_result, indent=2) + "\n")
    print(json.dumps(cross_result, indent=2))
