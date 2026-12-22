"""Check FIFO pacing votes and estimated delay independently from the event stream."""
from pathlib import Path
import runpy
import sys
from tempfile import TemporaryDirectory

fixtures = runpy.run_path(str(Path(__file__).with_name("test-replay-stalls.py")))


def verify(path, provider):
    options = ["--goals=9950,9995", "--window=10", "--jitter=0", "--buffer=4000"]
    summaries = fixtures["replay"]([path], options, provider)
    events = fixtures["replay"]([path], [*options, "--events"], provider)
    assert len(summaries) == 4
    for row in summaries:
        flips = [e for e in events if e["repair"] == row["repair"] and e["goal_bp"] == row["goal_bp"]]
        votes, motion, added = [], [], []
        last_gap = 0
        previous = immediate = 0
        projections = 0
        for e in flips:
            flip = int(e["flip"])
            intended = int(e["intended_us"])
            if previous:
                gap = flip - previous
                if last_gap:
                    votes.append((flip, abs(gap - last_gap) > 500))
                last_gap = gap
            if previous and intended:
                excess = max(0, abs(gap - intended) - 500)
                motion.append((flip, excess > 0, gap, gap * min(1, excess / intended)))
            if int(e["step"]):
                # These synthetic stalls insert a full motion step. Its
                # duration must be independent of the WSI deadline.
                assert abs(intended - int(e["motion"])) <= 12  # One RTP tick.
                immediate = flip
                projections += 1
            else:
                ready = max(int(e["gpu_end"]), int(e["submit"])) + int(e["ready_lead_us"])
                immediate = max(immediate + 8333, ready)
                assert immediate <= flip
                added.append(flip - immediate)
            previous = flip
        assert projections == int(row["projections"])
        if path.stem == "stalls":
            assert bool(projections) == bool(int(row["repair"]))
            if projections:
                # The first pause can precede repair warmup. A matched
                # long source interval must not be charged to playback.
                holds = [e for e in flips if int(e["interval"]) > 20000]
                assert len(holds) == int(row["holds_20ms"])
                # Count actual excess on these long steps too. Even a legitimate
                # pause can coincide with a late payload in this fixture.
                assert all(int(e["intended_us"]) > 2*8333 for e in holds)
                late = [e for e in holds if abs(int(e["interval"])-int(e["intended_us"])) > 500]
                assert len(late) <= 1
                assert all(int(e["seq"]) % 337 == 0 for e in late)
                assert float(row["pacing_pct"]) >= 99.50
        elif path.stem == "bursts":
            assert not projections and len(added) == fixtures["FRAMES"]
            assert float(row["pacing_pct"]) >= 99.50
        else:
            assert len(added) == fixtures["FRAMES"] and float(row["pacing_pct"]) == 100
            assert int(row["p50_us"]) < 20000
        assert len(votes) == int(row["comparisons"])
        assert sum(m for _, m in votes) == int(row["misses"])
        for prefix, pairs in (
            ("pacing_", motion), ("motion_accuracy_", motion),
            ("pacing_window_", [v for v in motion if v[0] > previous - 10_000_000]),
            ("motion_window_", [v for v in motion if v[0] > previous - 10_000_000]),
        ):
            missed = sum(p[1] for p in pairs)
            assert int(row[prefix + "misses"]) == missed
            assert int(row[prefix + "pairs"]) == len(pairs)
            loss = (sum(p[3] for p in pairs) / sum(p[2] for p in pairs)
                    if prefix.startswith("pacing") else missed / len(pairs))
            assert abs(float(row[prefix + "pct"]) - 100 * (1 - loss)) <= 0.0000051
        added.sort()
        for pct in (50, 95):
            assert int(row[f"added_p{pct}_us"]) == added[len(added) * pct // 100]


if __name__ == "__main__":
    provider = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else None
    with TemporaryDirectory() as tmp:
        for name in ("clean", "bursts", "stalls"):
            trace = fixtures["write_trace"](Path(tmp) / f"{name}.time", name != "clean", name == "stalls")
            verify(trace, provider)
    print("Full and rolling scores, repair coverage and fixed-work latency agree with flip events")
