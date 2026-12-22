"""Compare 116 FPS Deck presets against paired no-hold runs of the same trace.

Pass the replay-stalls executable, core.vrr.so and one or more .time files.
Each segment needs its matching .env and .cost sidecars. Requires NumPy.
"""
import argparse
import csv
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

PRESETS = [('Low Latency', 500, 9900, 120), ('Balanced', 1000, 9950, 120),
           ('Smooth', 4000, 9995, 120)]


def replay(args, preset, path, baseline):
    _, frames, goal, window = preset
    cmd = [str(args.replay.resolve()), f'--provider={args.provider.resolve()}', '--pending=1',
           f'--buffer={frames}', f'--goals={goal}', f'--window={window}', '--tolerance=500',
           '--events', f'--jitter={args.seeds}', f'--environment={path.with_suffix(".env")}',
           f'--costs={path.with_suffix(".cost")}', str(path)]
    if baseline:
        cmd.insert(1, '--immediate')
    with subprocess.Popen(cmd, stdout=subprocess.PIPE) as proc:
        names = proc.stdout.readline().decode().strip().split(',')
        data = np.loadtxt(proc.stdout, delimiter=',', dtype='i8', ndmin=2)
        if proc.wait():
            raise subprocess.CalledProcessError(proc.returncode, cmd)
        return {key: col for key, col in zip(names, data.T, strict=True)}


def measure(args, preset, path):
    active, base = (replay(args, preset, path, baseline) for baseline in (False, True))
    for repair in (0, 1):
        for seed in map(int, args.seeds.split(',')):
            def select(events):
                mask = (events['repair'] == repair) & (events['jitter_seed'] == seed)
                return {k: v[mask] for k, v in events.items()}

            a, b = select(active), select(base)
            pairs = (a['intended_us'] > 0) & (a['interval'] > 0)
            actual, intended = a['interval'][pairs], a['intended_us'][pairs]
            loss = actual * np.clip((abs(actual - intended) - 500) / intended, 0, 1)
            stamps = a['flip'][pairs]
            window = preset[3] * 1_000_000
            left = np.searchsorted(stamps, stamps - window, side='right')

            def rolling(values):
                total = np.r_[0, values.cumsum()]
                return total[1:] - total[left]

            time = rolling(actual)
            target = rolling(loss) * 10000 <= time * (10000 - preset[2])
            mature = stamps >= a['flip'][0] + window
            # The projection schedule may change. Only compare a source picture
            # with that same original in the same segment and noise realization.
            ia, ib = (np.flatnonzero(x['step'] == 0) for x in (a, b))
            for data, idx in ((a, ia), (b, ib)):
                assert np.unique(data['seq'][idx]).size == len(idx)
            _, i, j = np.intersect1d(a['seq'][ia], b['seq'][ib], return_indices=True)
            u, v = ia[i], ib[j]
            for key in ('first', 'end', 'rtp'):
                assert np.array_equal(a[key][u], b[key][v])
            delta = a['flip'][u] - b['flip'][v]
            limit = b['flip'][v] + preset[1]*1000//116
            over = a['flip'][u] > limit
            # Independent 5 s P95 check. Count over-budget originals in
            # each full window, excluding unpaired pictures on either side.
            at = a['flip'][u]
            begin = np.searchsorted(at, at - 5_000_000, side='right')
            size = np.arange(1, len(at)+1) - begin
            count = np.r_[0, over.cumsum()]
            full = (at >= a['flip'][0] + 5_000_000) & (size >= 32)
            above = count[1:] - count[begin] > size // 20
            ready = np.maximum(a['gpu_end'][u], a['submit'][u]) + a['ready_lead_us'][u]
            # These are overlapping diagnostics on actual overruns.
            details = ((over & (a['due'][u] > limit)).sum(), (over & (ready > limit)).sum(),
                       (over & (a['interval'][u] == 8333)).sum())
            yield (repair, seed), (loss.sum(), actual.sum(), len(actual), mature.sum(),
                                   (target & mature).sum(), len(a['step']) - len(ia),
                                   len(ia) - len(u), len(ib) - len(v), *details, full.sum(), (full & above).sum()), delta


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('replay', type=Path)
    parser.add_argument('provider', type=Path)
    parser.add_argument('segments', type=Path, nargs='+')
    parser.add_argument('--seeds', default='0,1,2,3')
    args = parser.parse_args()
    writer = csv.writer(sys.stdout, lineterminator='\n')
    writer.writerow('preset,repair,seed,goal_pct,window_s,score_pct,pairs,mature_pairs,met_pairs,'
                    'projections,active_only,baseline_only,request_over,ready_over,refresh_bound,windows_5s,over_p95_5s,matched,limit_us,p50_us,p95_us,max_us,'
                    'over_limit,score_met,limit_met'.split(','))

    def run(job):
        return list(measure(args, *job))

    jobs = [(p, path) for p in PRESETS for path in args.segments]
    with ThreadPoolExecutor(max_workers=4) as pool:
        results = dict(zip(jobs, pool.map(run, jobs), strict=True))
    for preset in PRESETS:
        name, frames, goal, window = preset
        budget = frames * 1000 // 116
        for group in zip(*(results[preset, path] for path in args.segments), strict=True):
            key = group[0][0]
            assert all(k == key for k, _, _ in group)
            loss, duration, *counts = map(sum, zip(*(x for _, x, _ in group), strict=True))
            delta = np.concatenate([d for _, _, d in group])
            score = 100 * (1 - loss / duration)
            over = (delta > budget).sum()
            rank = len(delta) - 1 - len(delta)//20
            p95 = np.partition(delta, rank)[rank]
            writer.writerow([name, *key, goal / 100, window, f'{score:.5f}', *counts, len(delta),
                             budget, np.percentile(delta, 50, method='nearest'), p95, delta.max(),
                             over, int(score >= goal / 100), int(p95 <= budget)])


if __name__ == '__main__':
    main()
