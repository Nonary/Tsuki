"""Bound repair-off pacing with fixed work. Read replay-stalls --events on stdin."""
import csv
import sys
from collections import deque
from itertools import groupby
from operator import itemgetter


# Same virtual device as replay-stalls.rs. This is a diagnostic on the
# resulting schedule, never an input to either playout or the score.
FPS, REFRESH, LEAD, BAND = 116, 8333, 5300, 500
NOMINAL_PHASE = -1431
KEYS = ("buffer_per_mille", "goal_bp", "jitter_seed", "repair")


def incompatible(past, early, late):
    # Three flip times i < j < k give two mean intervals over m and q
    # steps. If every adjacent interval change is <= BAND, the difference
    # of these means is <= BAND * (m + q) / 2 (average the pairwise
    # bounds). Test both directions even with the most favorable endpoints.
    # Multiply by 2*m*q to keep the exact 500 us boundary inclusive.
    for q, (j_lo, j_hi) in enumerate(past, 1):
        for distance in range(q + 1, len(past) + 1):
            i_lo, i_hi = past[distance - 1]
            m = distance - q
            bound = BAND * distance * m * q
            if (2 * ((early - j_hi) * m - (j_hi - i_lo) * q) > bound or
                    2 * ((j_lo - i_hi) * q - (late - j_lo) * m) > bound):
                return True
    return False


def miss_lower_bound(windows):
    # Search triples up to eight intervals apart. Missing a longer
    # constraint only weakens the bound. At a conflict ending at k keep
    # k-1 and k, so the next conflict can only charge comparisons from
    # k+1 onwards. No two witnesses can be paid for by the same hitch.
    past = deque(maxlen=8)
    forced = 0
    for early, late in windows:
        if incompatible(past, early, late):
            forced += 1
            while len(past) > 1:
                past.pop()
        past.appendleft((early, late))
    return forced


def analyze(events, allowance, goal):
    age = allowance * 1000 // FPS
    count = observed = extensions = 0
    smooth_ready = cleared = 0

    def windows():
        nonlocal count, observed, extensions, smooth_ready, cleared
        early = late = previous = interval = 0
        requests = deque(maxlen=3)
        for event in events:
            flip = int(event["flip"])
            ready = max(int(event["gpu_end"]), int(event["submit"])) + int(event.get("ready_lead_us", LEAD))
            if int(event["step"]) or flip < max(ready, previous + REFRESH):
                raise ValueError("expected original-only Deck replay in display order")
            target = int(event["due"]) + NOMINAL_PHASE
            requests.append((previous, target, ready <= target))
            if count >= 2 and abs(flip - previous - interval) > BAND:
                observed += 1
                (prior, a, ok_a), (_, b, ok_b), (_, c, ok_c) = requests
                if ok_a and ok_b and ok_c and abs(c - 2*b + a) <= BAND:
                    smooth_ready += 1
                    # Keep the actual prior flip, replacing only the phase
                    # of these three ready requests. Earlier delay can
                    # still carry through the refresh floor.
                    a = max(a, prior + REFRESH)
                    b = max(b, a + REFRESH)
                    c = max(c, b + REFRESH)
                    cleared += abs(c - 2*b + a) <= BAND
            interval, previous = flip - previous, flip
            count += 1
            early = max(ready, early + REFRESH)
            # Give the ideal planner the entire request budget, ignoring
            # early compositor phase. Allow any measured later flip too.
            late = max(ready, int(event["first"]) + age, late + REFRESH)
            if flip > late:
                extensions += 1
                late = flip
            yield early, late

    forced = miss_lower_bound(windows())
    comparisons = count - 2
    if comparisons <= 0 or forced > observed:
        raise ValueError("need at least three consistent original flips")
    allowed = comparisons * (10000 - goal) // 10000
    return dict(comparisons=comparisons, observed_misses=observed, allowed_misses=allowed,
                forced_at_least=forced, goal_ruled_out=int(forced > allowed),
                upper_pct=f"{100 * (comparisons - forced) / comparisons:.5f}",
                extended_windows=extensions, smooth_ready_misses=smooth_ready,
                cleared_at_nominal_phase=cleared)


if __name__ == "__main__":
    if len(sys.argv) != 1:
        sys.exit(__doc__)
    writer = None
    for key, rows in groupby(csv.DictReader(sys.stdin), itemgetter(*KEYS)):
        config = dict(zip(KEYS, map(int, key), strict=True))
        if config["repair"]:
            continue  # Projection timing and original selection are free to change.
        result = analyze(rows, config["buffer_per_mille"], config["goal_bp"])
        if writer is None:
            writer = csv.DictWriter(sys.stdout, [*config, *result])
            writer.writeheader()
        writer.writerow({**config, **result})
    if writer is None:
        sys.exit(__doc__)
