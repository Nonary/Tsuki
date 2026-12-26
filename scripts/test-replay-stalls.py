"""Headless Deck goal regression. Optionally pass a matching core.vrr.so."""
import csv
import random
import runpy
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parents[1]
GOALS = [9900, 9950, 9995]
ALLOWANCES = [4000, 5500, 6000]
BUFFER_SWEEP = "--buffer=" + ",".join(map(str, ALLOWANCES))
FRAMES = 16000  # Longer than the rolling 120 second window.


def write_trace(path, bursts=False, stalls=False):
    rng = random.Random(19)
    end = 0
    with path.open("w") as out:
        for i in range(FRAMES):
            ticks = round(i * 90000 / 116) + (i // 337 * 1800 if stalls else 0)
            first = round(ticks * 100 / 9)
            body = 4000
            if bursts:
                if i:
                    first += rng.randrange(-1200, 1201)
                body = rng.randrange(3200, 5200)
                if rng.randrange(100) < 2:
                    body += rng.randrange(6000, 14000)
            end = max(first + body, end + 1)
            print(ticks, first, end, file=out)
    return path


def replay(paths, options, provider=None):
    args = ["bash", "scripts/replay-stalls.sh", *options]
    if provider:
        args.append(f"--provider={provider}")
    result = subprocess.check_output([*args, *paths], cwd=ROOT, text=True)
    return list(csv.DictReader(result.splitlines()))


def check_sweep(paths, rows, allowance, provider):
    assert len(rows) == len(paths) * 2 * len(GOALS)
    for row in rows:
        real = int(row["originals"])
        assert real + int(row["skipped"]) == FRAMES
        assert real + int(row["projections"]) - 2 == int(row["comparisons"])
        assert int(row["nonforward"]) == 0
        assert 0 < int(row["last_120s_comparisons"]) < int(row["comparisons"])
        assert int(row["last_120s_misses"]) <= int(row["misses"])
        assert 0 <= int(row["met_120s"]) <= int(row["comparisons"])
        assert int(row["buffer_per_mille"]) == allowance
        # Total packet age includes unavoidable work. The FIFO surface
        # bounds it independently of the paired added-latency comparison.
        assert 0 < int(row["age_p50_us"]) <= int(row["age_max_us"]) <= 25000 + 3*8333 + 8333//3
        assert int(row["stale_25ms"]) == int(row["overshot"]) == 0
        if row["repair"] == "0":
            assert real == FRAMES and int(row["projections"]) == int(row["retimed"]) == 0
        if provider:
            assert row["provider_display"] == "1"
            assert 0 < int(row["provider_eligible"]) < real - 2
            assert 0 <= float(row["provider_quality_pct"]) <= 100
            assert 0 < int(row["provider_evaluated_us"]) <= 120_100_000
        else:
            assert not row["provider_quality_pct"] and not row["provider_evaluated_us"]
    for path in paths:
        for repair in ("0", "1"):
            sweep = [r for r in rows if r["trace"] == str(path) and r["repair"] == repair]
            assert [int(r["goal_bp"]) for r in sweep] == GOALS
            scores = [float(r["pacing_pct"]) for r in sweep]
            if path.stem == "clean":
                assert scores == [100] * len(GOALS)
                assert all(int(r["p50_us"]) < 20000 for r in sweep)
                assert len({r["age_p50_us"] for r in sweep}) == 1
                assert all(int(r["projections"]) == 0 for r in sweep)
            else:
                # A higher goal can legitimately tie when a trace is
                # already smooth or every useful depth is exhausted.
                assert scores[0] <= scores[1] <= scores[2], sweep
                if allowance >= 5500 or path.stem == "bursts":
                    assert scores[1] >= 99.50, sweep
                if allowance >= 5500:
                    assert scores[0] < scores[2], sweep
                if path.stem == "bursts":
                    # Newer headers are already visible during the delayed
                    # payloads. Let the buffer absorb those bursts intact.
                    assert all(int(r["originals"]) == FRAMES and int(r["projections"]) == 0
                               for r in sweep), sweep
            if path.stem == "bursts" and provider:
                reported = [float(r["provider_pct"]) for r in sweep]
                assert reported[0] <= reported[1] <= reported[2], sweep
            if path.stem == "stalls":
                if repair == "1":
                    assert all(int(r["projections"]) > 0 for r in sweep)
                    # A deeper FIFO may follow a 28.6 ms host step exactly.
                    # A projection or long step must account for every pause.
                    pauses = (FRAMES-1)//337
                    for r in sweep:
                        holds = int(r["holds_20ms"])
                        assert holds < pauses and holds + int(r["projections"]) >= pauses
                        assert float(r["pacing_pct"]) >= min(99.50, int(r["goal_bp"])/100)
                else:
                    # Exactly one long flip per 20 ms source pause, even
                    # when a larger allowance could conceal those pauses.
                    assert all(int(r["holds_20ms"]) == (FRAMES-1)//337 for r in sweep)
    # The provider supplies a smoothed reference that also drives buffer decisions.
    return [{k: v for k, v in row.items()
             if not k.startswith(("provider_", "motion_accuracy_", "motion_window_"))} for row in rows]


def check_scanouts(path, summary):
    # Cross-check the simulated decisions with the same trace analyzer used
    # on physical runs. Neither the pressure nor the HUD is the denominator.
    history = runpy.run_path(str(ROOT / "scripts/fsr-timeline.py"))["raw_flip_pacing"]
    events = replay([path], ["--events", "--buffer=6000", "--jitter", "--goals=9950"])
    single = replay([path], ["--events", "--buffer=6000", "--jitter", "--goals=9950", "--pending=1"])
    assert {e["repair"] for e in single} == {"0", "1"}
    assert all(int(e["pending"]) == 0 for e in single)
    budget = runpy.run_path(str(ROOT / "scripts/replay-budget.py"))
    fixed_work = budget["analyze"]((e for e in events if e["repair"] == "0"), 6000, 9950)
    for repair in ("0", "1"):
        row = next(r for r in summary if r["trace"] == str(path) and r["repair"] == repair
                   and r["goal_bp"] == "9950")
        flips = []
        for event in events:
            if event["repair"] != repair:
                continue
            assert 0 <= int(event["pending"]) < 3
            assert 0 <= int(event["pressure"]) <= 30000
            assert int(event["flip"]) >= max(int(event["gpu_end"]), int(event["submit"])) + 5300
            flips.append(dict(flip=int(event["flip"]), result="original" if event["step"] == "0" else "swap"))
        total, misses, dwell = history(flips, 500, 120_000_000)
        assert (total, misses, dwell[9950]) == tuple(int(row[k]) for k in ("comparisons", "misses", "exact_120s"))
        if repair == "0":
            assert (total, misses) == (fixed_work["comparisons"], fixed_work["observed_misses"])
            assert fixed_work["forced_at_least"] <= misses
            assert float(row["pacing_pct"]) >= 99.50
            assert not fixed_work["goal_ruled_out"]
        last = [b["flip"] - a["flip"] for a, b in zip(flips, flips[1:])]
        failures = [int(abs(a-b) > 500) for a, b in zip(last, last[1:])]
        recent = [miss for miss, f in zip(failures, flips[2:], strict=True)
                  if f["flip"] > flips[-1]["flip"] - 120_000_000]
        assert len(recent) == int(row["last_120s_comparisons"])
        assert sum(recent) == int(row["last_120s_misses"])
        assert abs(100 * (1-sum(recent)/len(recent)) - float(row["last_120s_pct"])) < 0.000006


def check_budget():
    budget = runpy.run_path(str(ROOT / "scripts/replay-budget.py"))
    bound = budget["miss_lower_bound"]
    # A late middle flip turns two even requests into gaps of 9.4 and 8.6 ms.
    rows = [dict(first=100000, gpu_end=110000, submit=110000, step=0, due=due+1431, flip=flip)
            for due, flip in [(120000, 120000), (129000, 129400), (138000, 138000)]]
    result = budget["analyze"](rows, 4000, 9950)
    assert result["observed_misses"] == result["smooth_ready_misses"] == result["cleared_at_nominal_phase"] == 1
    rows[1]["gpu_end"] = 124100
    assert budget["analyze"](rows, 4000, 9950)["smooth_ready_misses"] == 0
    assert bound([(0, 0), (9000, 9000), (18500, 18500)]) == 0
    assert bound([(0, 0), (9000, 9000), (18501, 18501)]) == 1
    assert bound([(0, 0), (9501, 9501), (18501, 18501)]) == 1
    # Any individual triple of neighbors can fit, but the two means
    # across the flexible middle window require at least one hitch.
    assert bound([(0, 0), (9000, 9000), (18000, 20000), (29000, 29000)]) == 1
    rng = random.Random(67)
    for _ in range(100):
        t = 0
        points = []
        for _ in range(50):
            t += rng.randint(8333, 10200)
            points.append(t)
        observed = sum(abs(a - 2*b + c) > 500 for a, b, c in zip(points, points[1:], points[2:]))
        assert bound([(t, t) for t in points]) == observed
        # Relaxed windows include this real assignment. A sound bound
        # cannot charge any comparison twice or exceed that miss count.
        windows = [(t - rng.randrange(1000), t + rng.randrange(1000)) for t in points]
        assert bound(windows) <= observed


def check_recovery(path):
    # Clean input, repeated source pauses, uninterrupted clean input again.
    # A permanently deep buffer would score well but fail this check.
    with path.open("w") as out:
        for i in range(11000):
            stalls = max(0, min(3000, i - 3000)) // 240
            ticks = round(90000*i/116) + 1800*stalls
            first = round(ticks * 100 / 9)
            print(ticks, first, first + 4000, file=out)
    # Following the host pauses must not buy extra reserve at any goal.
    for window, goal in ((10, 9950), (120, 9950), (120, 9995)):
        events = replay([path], ["--events", BUFFER_SWEEP, "--jitter",
                                 f"--goals={goal}", f"--window={window}"])
        for mode in ("0", "1"):
            for allowance in ALLOWANCES:
                rows = [e for e in events if int(e["buffer_per_mille"]) == allowance
                        and e["repair"] == mode]
                age = [int(e["age_us"]) for e in rows if e["step"] == "0"]
                assert len(age) == 11000 and age[200] == age[2800] < 21_000
                if allowance == 4000:
                    # Each of the twelve 20 ms source pauses can force one
                    # long interval. Do not repeat it on the next original.
                    assert sum(int(e["interval"]) > 20_000 for e in rows) <= 12
                peak = max(age[3000:6100])
                assert peak <= allowance * 1000 // 116
                assert peak == age[2800], (mode, allowance, window, goal, peak, age[2800])
                if window == 10:
                    assert all(v == age[2800] for v in age[-1000:])


def check_burst_release(path, clean, bursts, provider=None):
    # Keep the same RTP clock. The burst history is still in the 120 s
    # window for the whole clean tail, so expiration cannot pass this test.
    start = 4000
    lines = bursts.read_text().splitlines()[:start] + clean.read_text().splitlines()[start:8000]
    path.write_text("\n".join(lines) + "\n")
    events = replay([path], ["--events", "--jitter", "--buffer=4000,6000", "--goals=9950"], provider)
    for mode in ("0", "1"):
        for allowance in ("4000", "6000"):
            rows = [e for e in events if e["repair"] == mode and e["buffer_per_mille"] == allowance]
            assert len(rows) == len(lines) and all(e["step"] == "0" for e in rows)
            latency = [int(e["flip"]) - int(e["first"]) for e in rows]
            # One late payload must not drag its successors up to the six-frame cap.
            assert max(latency[:start]) < 35_000
            assert int(rows[start]["age_us"]) > 21_000
            assert max(latency[start+2000:]) < 18_000
            dt = [int(e["interval"]) for e in rows[start+10:]]
            assert all(abs(b-a) <= 500 for a, b in zip(dt, dt[1:]))


def check_smooth(path, provider=None):
    # Small, real RTP variations can look different while both scores
    # are perfect. Check actual scanout intervals in both repair modes.
    rng = random.Random(19)
    with path.open("w") as out:
        for i in range(1800):
            ticks = 1500*i + (rng.randint(-12, 12) if i else 0)
            rx = round(ticks*100/9)
            print(ticks, rx, rx+4000, file=out)
    options = ["--goals=9950", "--events"]
    smooth = replay([path], options, provider)
    normal = replay([path], [*options, "--no-smooth"], provider)
    for mode in ("0", "1"):
        def changes(rows):
            dt = [int(e["interval"]) for e in rows if e["repair"] == mode and int(e["seq"]) > 300]
            assert len(dt) == 1499
            return [abs(b-a) for a,b in zip(dt,dt[1:])]
        a, b = changes(smooth), changes(normal)
        assert max(a) <= 500 and max(b) <= 500
        assert sum(a) < sum(b)


def check_tolerance(path):
    def sample(band):
        rows = replay([path], ["--buffer=6000", "--goals=9950", "--jitter",
                               "--window=10", f"--tolerance={band}"])
        assert len(rows) == 2
        for r in rows:
            assert 0 < int(r["last_10s_comparisons"]) <= 1201
            assert int(r["last_10s_misses"]) <= int(r["misses"])
        return [int(r["age_p50_us"]) for r in rows]
    for tight, loose in zip(sample(250), sample(1000), strict=True):
        assert tight > loose


def check_timed_slots(clean, provider):
    budgets = [1, 4, 7, 8, 16, 50]
    fixed = "--buffer-ms=" + ",".join(map(str, budgets))
    rows = replay([clean], [fixed, "--goals=9900", "--pending=1", "--jitter=1"], provider)
    assert {(int(r["buffer_per_mille"]), r["repair"]) for r in rows} == {
        (ms * 116, repair) for ms in budgets for repair in ("0", "1")
    }
    options = ["--buffer=1000", "--goals=9950", "--pending=1", "--jitter=1"]
    rows = replay([clean], options, provider)
    assert {r["repair"] for r in rows} == {"0", "1"}
    for row in rows:
        assert float(row["pacing_pct"]) == 100
        assert int(row["age_p50_us"]) <= int(row["age_max_us"]) < 15_000
        assert int(row["added_p50_us"]) < 500
        assert row["gate_forced_misses"] == ("0" if row["repair"] == "0" else "")
    # The callback alone uses the whole interval on every eighth frame.
    # No amount of earlier GPU work can recover these one-pending slots.
    env = clean.with_suffix(".env")
    env.write_text("".join(f"200 550 - {8600 if i%8==0 else 0}\n" for i in range(FRAMES)))
    rows = replay([clean], [*options, f"--environment={env}"], provider)
    ordinary = next(r for r in rows if r["repair"] == "0")
    assert 0 < int(ordinary["gate_forced_misses"]) <= int(ordinary["pacing_misses"])


def run(paths, provider=None):
    rows = replay(paths, ["--jitter=0,17", BUFFER_SWEEP,
                          "--goals=" + ",".join(map(str, GOALS))], provider)
    assert len(rows) == len(paths) * 4 * len(ALLOWANCES) * len(GOALS)
    groups = {}
    for seed in (0, 17):
        for allowance in ALLOWANCES:
            subset = [r for r in rows if int(r["jitter_seed"]) == seed and int(r["buffer_per_mille"]) == allowance]
            groups[seed, allowance] = check_sweep(paths, subset, allowance, provider)
    return groups


if __name__ == "__main__":
    check_budget()
    with TemporaryDirectory() as tmp:
        folder = Path(tmp)
        traces = [
            write_trace(folder / "clean.time"),
            write_trace(folder / "bursts.time", bursts=True),
            write_trace(folder / "stalls.time", bursts=True, stalls=True),
        ]
        groups = run(traces)
        check_scanouts(traces[-1], groups[0, 6000])
        check_recovery(folder / "recovery.time")
        check_burst_release(folder / "burst-release.time", traces[0], traces[1],
                            Path(sys.argv[1]).resolve() if len(sys.argv)>1 else None)
        check_tolerance(traces[-1])
        check_smooth(folder / "smooth.time", Path(sys.argv[1]).resolve() if len(sys.argv)>1 else None)
        for (seed, allowance), deep in groups.items():
            if allowance == 4000:
                continue
            for a, b in zip(groups[seed, 4000], deep, strict=True):
                if a["goal_bp"] != "9950":
                    continue
                if Path(a["trace"]).stem in ("clean", "bursts"):
                    assert abs(int(a["p50_us"]) - int(b["p50_us"])) < 500
                    assert int(b["misses"]) <= int(a["misses"])
                else:
                    assert float(b["pacing_pct"]) >= float(a["pacing_pct"]), (a, b)
                    if b["repair"] == "0":
                        assert b["age_p50_us"] == a["age_p50_us"]
        if len(sys.argv) > 1:
            provider = Path(sys.argv[1]).resolve()
            check_timed_slots(traces[0], provider)
            run(traces, provider)
        print("Adaptive FIFO goal sweeps passed with repair off and on")
