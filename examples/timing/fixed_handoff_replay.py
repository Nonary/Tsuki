"""Offline fixed-refresh handoff comparison; this does not change viewer settings.

Example: python3 examples/timing/fixed_handoff_replay.py frames.csv 120 .9 15 78.8
Arguments after refresh Hz are seconds from the first submission: start of locked
refresh grid (pre-roll), start and end of scoring. Use a single fixed-refresh,
Composition session. Decode/driver behavior is not simulated. The input is the
original CPU submission boundary, not GPU-ready time. All policies see the same
projected refresh grid; the trial assumes prompt notice of each consumed present.
"""
import argparse
import bisect
import csv
import math
import statistics


def project(rows, period):
    """Targets are eligibility times one third of a refresh before planned flips."""
    if not rows:
        raise ValueError('empty pre-roll')
    if any(r['result'] != 0 or r['immediate'] or not r['submitted_us'] or
           r['epoch'] != rows[0]['epoch'] for r in rows):
        raise ValueError('need one uninterrupted, synchronized epoch of accepted presents')
    flips, planned = [rows[0]['target_us'] + period / 3], [0]
    for i, (a, b) in enumerate(zip(rows, rows[1:]), 1):
        step = b['target_us'] - a['target_us']
        n = round(step / period)
        if (b['submitted_us'] < a['submitted_us'] or not 1 <= n <= 240 or
                abs(step - n * period) > 0.02 * period):
            raise ValueError('targets are not on a stable refresh grid; check Hz and pre-roll')
        last = flips[-1]
        flips.extend(last + j * step / n for j in range(1, n + 1))
        planned.extend([i - 1] * (n - 1) + [i])
    return flips, planned


def single_pending(ready, flips, margin):
    """One OS present for the upcoming flip + one replaceable uncommitted picture.

    Service the held picture as soon as the previous flip frees the single OS
    slot; do not queue a second present. Only an uncommitted picture can be
    superseded. A missed cutoff repeats the currently displayed picture.
    """
    if margin <= 0 or any(b - a <= margin for a, b in zip(flips, flips[1:])):
        raise ValueError('margin must be positive and smaller than one refresh')
    local = shown = -1
    index = 0
    selected = []
    for flip in flips:
        pending, local = local, -1
        while index < len(ready) and ready[index] <= flip:
            if pending < 0 and ready[index] <= flip - margin:
                pending = index
            else:
                local = index
            index += 1
        if pending >= 0:
            shown = pending
        selected.append(shown)
    return selected


def score(selection, flips, ready, lo, hi):
    if lo < 1 or lo >= hi or selection[lo - 1] < 0:
        raise ValueError('need a displayed picture in pre-roll and a nonempty scoring window')
    repeat = superseded = 0
    ages = []
    for i in range(lo, hi):
        previous, current = selection[i - 1:i + 1]
        if current == previous:
            repeat += 1
        else:
            superseded += current - previous - 1
            ages.append((flips[i] - ready[current]) / 1000)
    ages.sort()
    return repeat, superseded, (statistics.median(ages) if ages else math.nan), (ages[math.ceil(.95 * len(ages)) - 1] if ages else math.nan)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('trace')
    for name in ('hz', 'preroll_start', 'score_start', 'score_end'):
        p.add_argument(name, type=float)
    a = p.parse_args()
    with open(a.trace, newline='') as f:
        rows = [{k: int(v[k]) for k in ('submitted_us', 'target_us', 'result', 'immediate', 'epoch')}
                for v in csv.DictReader(f)]
    if not rows or not (a.hz > 0 and 0 <= a.preroll_start < a.score_start < a.score_end):
        p.error('need a trace, positive Hz, and ordered pre-roll/start/end times')
    zero = rows[0]['submitted_us']
    rows = [r for r in rows if r['submitted_us'] >= zero + a.preroll_start * 1e6]
    flips, planned = project(rows, 1e6 / a.hz)
    ready = [r['submitted_us'] for r in rows]
    if zero + a.score_end * 1e6 > flips[-1]:
        p.error('score window extends beyond the trace')
    lo, hi = (bisect.bisect_left(flips, zero + t * 1e6) for t in (a.score_start, a.score_end))
    print('policy,assumed_margin_us,repeated_slots,superseded_pictures,median_ready_to_flip_ms,p95_ready_to_flip_ms')

    def report(name, margin, selection):
        repeat, skip, median, p95 = score(selection, flips, ready, lo, hi)
        print(f'{name},{margin},{repeat},{skip},{median:.2f},{p95:.2f}')

    report('recorded_targets', '', planned)
    for margin in (500, 1000, 1500, 2000):
        if margin >= 1e6 / a.hz:
            continue
        report('single_pending', margin, single_pending(ready, flips, margin))
        newest = [bisect.bisect_right(ready, t - margin) - 1 for t in flips]
        report('always_newest', margin, newest)


if __name__ == '__main__':
    main()
