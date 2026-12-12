#!/usr/bin/env python3
"""Run sequential optimized measurements; producer and reopen verifier are separate processes."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile

parser = argparse.ArgumentParser()
parser.add_argument('--binary', required=True)
parser.add_argument('--output', type=Path, default=Path(__file__).parent / 'Results')
parser.add_argument('--sizes', type=int, nargs='+', default=[100, 1000, 5000])
parser.add_argument('--proof-only', action='store_true')
args = parser.parse_args()
args.output.mkdir(parents=True, exist_ok=True)

def run(*command):
    return subprocess.run([args.binary, *map(str, command)], text=True, capture_output=True, check=True).stdout

def store(name, value):
    (args.output / name).write_text(json.dumps(value, ensure_ascii=False, indent=2) + '\n')

proofs = []
with tempfile.TemporaryDirectory(prefix='emathica-d03-') as temporary:
    for size in args.sizes:
        path = Path(temporary) / f'{size}.emd3'
        produced = json.loads(run('seed', path, size))
        reencoded = Path(temporary) / f'{size}-reencoded.emd3'
        restored = json.loads(run('verify', path, reencoded))
        assert produced == restored, 'cross-process content/identity/revision mismatch'
        assert path.read_bytes() == reencoded.read_bytes(), 'typed decode/re-encode bytes mismatch'
        proofs.append({'blocks': size, 'revision': restored['revision'], 'documentID': restored['document'],
                       'blockIDsEqual': True, 'authorNotationEqual': True, 'semanticStructureEqual': True,
                       'archiveBytes': path.stat().st_size, 'producerProcessExitedBeforeReopen': True,
                       'exactReencodedArchiveBytesEqual': True})
        if args.proof_only:
            continue
        for mode in ['A', 'B', 'C']:
            print(f'{size} {mode}: timing', flush=True)
            store(f'timing-{size}-{mode}.json', json.loads(run('timing', path, mode)))
            print(f'{size} {mode}: five fresh memory processes', flush=True)
            store(f'memory-{size}-{mode}.json', [json.loads(run('memory', path, mode)) for _ in range(5)])
        if size == max(args.sizes):
            unknown = Path(temporary) / 'unknown.emd3'
            run('add-unknown', path, unknown)
            store('memory-unknown-C.json', [json.loads(run('memory', unknown, 'C')) for _ in range(5)])
    store('cross-process-reopen.json', proofs)
print('All independent producer/reopen comparisons passed.', flush=True)
