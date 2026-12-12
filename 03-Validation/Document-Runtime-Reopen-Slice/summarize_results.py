#!/usr/bin/env python3
import json
from pathlib import Path
from statistics import median

root = Path(__file__).parent / 'Results'
rows = ['# Release measurement summary', '', 'Times are median / p95 in milliseconds; each file has 3 warm-ups and 21 samples.', '', '| Blocks | Mode | Notebook read | Expr read | Formula edit | Expr edit | Publish | Archive save | Runtime open | Typed-ready reopen |', '|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|']
operations = ['activeReadNotebook','activeReadExpr','runtimeFormulaEdit','runtimeExprEdit','snapshotPublication','archiveSave','reopenDecode','reopenTypedReady']
for size in [100, 1000, 5000]:
    for mode in ['A','B','C']:
        path = root / f'timing-{size}-{mode}.json'
        if not path.exists(): continue
        data = json.loads(path.read_text())
        values = {item['operation']: item for item in data['timings']}
        fields = [f"{values[op]['medianNS']/1e6:.6f} / {values[op]['p95NS']/1e6:.6f}" for op in operations]
        rows.append(f'| {size} | {mode} | ' + ' | '.join(fields) + ' |')
rows += ['', '## Memory', '', 'Live heap deltas are from malloc_zone_statistics after subtracting each fresh process baseline; median of five processes, MiB. Peak RSS is process high-water RSS minus baseline RSS. It includes decode transients and allocator page retention, not just live typed values.', '', '| Blocks | Mode | Initial live heap | + one edit snapshot | + S0/S1/S2 | With archive bytes | Decode peak RSS delta | Max process RSS delta |', '|---:|---|---:|---:|---:|---:|---:|---:|']
for size in [100, 1000, 5000]:
    for mode in ['A','B','C']:
        path = root / f'memory-{size}-{mode}.json'
        if not path.exists(): continue
        data = json.loads(path.read_text())
        totals = {stage: [] for stage in ['initialOpen','oneEditedSnapshot','threeRetainedSnapshots','archiveWithSnapshots']}
        decode_peaks, final_peaks = [], []
        for run in data:
            points = {item['stage']: item for item in run['points']}
            baseline = points['baseline']
            for stage in totals:
                totals[stage].append((points[stage]['liveHeapBytes'] - baseline['liveHeapBytes']) / 2**20)
            decode_peaks.append((points.get('activeReadPeak', points['initialOpen'])['processPeakResidentBytes'] - baseline['residentBytes']) / 2**20)
            final_peaks.append((points['archiveWithSnapshots']['processPeakResidentBytes'] - baseline['residentBytes']) / 2**20)
        fields = [f'{median(totals[stage]):.3f}' for stage in totals] + [f'{median(decode_peaks):.3f}', f'{median(final_peaks):.3f}']
        rows.append(f'| {size} | {mode} | ' + ' | '.join(fields) + ' |')
(root / 'summary.md').write_text('\n'.join(rows) + '\n')
print('\n'.join(rows))
