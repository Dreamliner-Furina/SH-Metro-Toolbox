"""Summarize rolling.csv, preserving pairing by seed across tasks and regimes."""
import csv
from collections import Counter, defaultdict
from itertools import product
from pathlib import Path
from statistics import mean
import sys

source = Path(sys.argv[1] if len(sys.argv) > 1 else 'docs/experiments/rolling.csv')
with source.open() as f:
    rows = list(csv.DictReader(f))
measures = ('n', 'top1', 'top3', 'changed', 'wins', 'losses', 'neural')
groups = defaultdict(Counter)
paired = defaultdict(Counter)
calibration = defaultdict(list)
for r in rows:
    case, task, method, phase = (r[k] for k in ('case', 'task', 'method', 'phase'))
    counts = Counter({k: int(r[k]) for k in measures})
    assert len(r['hits']) == counts['n'] and r['hits'].count('1') == counts['top1']
    if case.startswith('toy'):
        groups[case, method].update(counts)
        continue
    groups[phase + '-' + task, method].update(counts)
    if phase == 'future':
        groups[case, method].update(counts)
        paired[method][r['seed']] += counts['top1']
    if method == 'hybrid':
        probs = list(map(float, r['confidence'].split()))
        assert len(probs) == counts['n']
        calibration[phase].extend(zip(probs, map(int, r['hits'])))

for (group, method), c in sorted(groups.items()):
    print(group, method, *(c[k] for k in measures))
for phase, pairs in calibration.items():
    bins = defaultdict(list)
    for p, y in pairs:
        bins[min(int(5*p), 4)].append((p, y))
    brier = mean((p-y)**2 for p, y in pairs)
    ece = sum(abs(sum(p-y for p, y in bucket)) for bucket in bins.values()) / len(pairs)
    print('calibration', phase, len(pairs), 'Brier', round(brier, 4), 'ECE5', round(ece, 4))
for a, b in [('hybrid', 'rule'), ('hybrid', 'old'), ('hybrid', 'memory'), ('uiHybrid', 'uiRule')]:
    # Enumerate all 5^5 resamples of five whole seed blocks. Descriptive
    # spread under this generator, not a passenger-level confidence interval.
    gain = [paired[a][k] - paired[b][k] for k in sorted(paired[a])]
    samples = sorted(map(sum, product(gain, repeat=len(gain))))
    print('paired', a, b, gain, 'sum', sum(gain), 'p2.5/p97.5',
          samples[int(len(samples)*.025)], samples[int(len(samples)*.975)])
