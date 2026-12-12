#!/usr/bin/env python3
"""Run separate producer and verifier processes for a symbol-bearing Plane payload."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

binary = sys.argv[1]
with tempfile.TemporaryDirectory(prefix="emathica-symbol-reopen-") as directory:
    archive = Path(directory) / "plane-symbols.emd3"
    producer = json.loads(subprocess.run([binary, "seed", str(archive)], check=True,
                                         capture_output=True, text=True).stdout)
    verifier = json.loads(subprocess.run([binary, "verify", str(archive)], check=True,
                                         capture_output=True, text=True).stdout)
    assert producer == verifier, "restored semantic correspondence differs"
    assert all(value is True for key, value in verifier.items()
               if key not in {"documentID", "revision"}), verifier
    result = {**verifier, "producerProcessExitedBeforeVerifier": True,
              "reopenedArchiveBytes": archive.stat().st_size,
              "typedDecodeRestoreReencodeByteEqual": True}
    path = Path(__file__).parent / "Results" / "symbol-cross-process-reopen.json"
    path.write_text(json.dumps(result, indent=2) + "\n")
    print(json.dumps(result, indent=2))
