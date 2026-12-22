"""Score complete fixture CSVs; independent flip times vs DXGI refresh references are distinct."""
import csv
import bisect
import math
import statistics
import sys
from pathlib import Path


def score(path):
    with path.open() as f:
        frames = [{k: int(v) for k, v in row.items()} for row in csv.DictReader(f) if row['warm'] == '0']
    origin = frames[0]['due']
    w = [f for f in frames if origin + 1_000_000 <= f['due'] < origin + 12_000_000]
    matched = [f for f in w if f['display']]
    # A missing observation isn't a repeated scanout. Only score adjacent OS IDs.
    pairs = [(a, b) for a, b in zip(matched, matched[1:]) if b['present'] == a['present'] + 1]
    gaps = [b['display'] - a['display'] for a, b in pairs]
    ages = sorted((f['display']-f['due'])/1000 for f in matched)
    notice = sorted((f['notice']-f['display'])/1000 for f in matched)
    def q95(x): return x[math.ceil(.95*len(x))-1]
    assert len(w) > 1000 and ages and ages[0] >= 0 and notice[0] >= 0, 'unqualified output'
    # For Composition only. At submission count accepted, not-yet-displayed
    # pictures using actual matched timestamps (not feedback arrival). Refuse
    # to publish a depth if earlier submitted IDs have missing observations.
    peak = ''
    comp = path.stem.startswith(('one-', 'stock-'))
    earlier = [f for f in frames if f['present'] and f['submit'] <= w[-1]['due'] + 100_000]
    if comp and all(f['display'] for f in earlier):
        submitted = sorted(f['submit'] for f in earlier)
        displayed = sorted(f['display'] for f in earlier)
        peak = max(bisect.bisect_right(submitted, f['submit']) - bisect.bisect_right(displayed, f['submit'])
                   for f in w if f['present'])
    return [path.stem, len(w), sum(bool(f['present']) for f in w), len(matched), len(gaps),
            sum(d>12500 for d in gaps), sum(max(0,round(d/(1e6/120))-1) for d in gaps),
            f'{statistics.median(ages):.2f}', f'{q95(ages):.2f}', f'{q95(notice):.2f}',
            max(f['prior_unconfirmed']+1 for f in w if f['present']),peak,sum(f['immediate'] for f in w),
            sum(f['immediate'] and f['post_blank']==1 for f in w)]


if __name__ == '__main__':
    writer = csv.writer(sys.stdout)
    writer.writerow('arm input submitted matched consecutive long_intervals extra_refreshes due_to_flip_median_ms due_to_flip_p95_ms feedback_lag_p95_ms max_unconfirmed peak_matched_pending immediate still_in_blank_after_call'.split())
    for name in sys.argv[1:]:
        writer.writerow(score(Path(name)))
