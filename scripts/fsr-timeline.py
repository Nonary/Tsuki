"""Join one Tsuki FSR trace by presentation attempt, never by log order."""
import argparse
import collections
import csv
import gzip
import pathlib
import re
import statistics
import subprocess
import sys


def read_trace(lines):
    rows, packets, settings = {}, [], {}
    ingress = {}
    records = 0
    for line in lines:
        # The trace writer counts offscreen work in the same session footer.
        # Preparation belongs to the anchor even if a real frame later wins.
        if "[core-slot] " in line:
            event = line.split("[core-slot] ", 1)[1].strip()
            prepared = re.fullmatch(r"prepared_after=(\d+) start=(\d+) cutoff=(\d+)", event)
            selected = re.fullmatch(r"selected=(\d+) step=(\d+)", event)
            if prepared:
                serial, start, cutoff = map(int, prepared.groups())
                values = {"projection_start": start, "projection_cutoff": cutoff}
            elif selected:
                serial, step = map(int, selected.groups())
                values = {"prepared_step": step}
            else:
                raise ValueError(f"Invalid core slot record: {event}")
            row = rows.setdefault(serial, {"id": serial})
            if row.keys() & values.keys():
                raise ValueError(f"Duplicate core slot record for attempt {serial}")
            row.update(values)
            records += 1
            continue
        if "[fsr-v1] " not in line:
            continue
        fields = {k: int(v) if re.fullmatch(r"-?\d+", v) else v
                  for k, v in re.findall(r"(\w+)=([^\s]+)", line.split("[fsr-v1] ", 1)[1])}
        if fields.get("session") == "end":
            settings.update(lost=fields["lost"], records=fields["records"], parsed=records)
            continue
        records += 1
        if fields.get("session") == "begin":
            if settings or rows:
                raise ValueError("Expected a single playback session")
            settings = fields
        elif "ingress" in fields:
            key = fields["ingress"], fields["rtp"]
            # Do not attribute an ambiguous observation across a reset.
            ingress[key] = None if key in ingress else (fields["host_processing_us"], fields["bytes"])
        elif "packet" in fields:
            packets.append(fields)
        elif "id" in fields:
            serial = fields.pop("id")
            row = rows.setdefault(serial, {"id": serial})
            if row.keys() & fields.keys():
                raise ValueError(f"Duplicate trace fields for attempt {serial}")
            row.update(fields)
    if not rows:
        raise ValueError("No FSR presentation attempts found")
    def attach(row, sequence):
        observation = ingress.get((row.get(sequence), row.get("rtp")))
        if observation:
            host, row["encoded_bytes"] = observation
            # Zero is unavailable. The maximum wire value can be saturated.
            if 0 < host < 6553500:
                row["host_processing_us"] = host

    for row in rows.values():
        if row.get("kind") == "original":
            attach(row, "seq")
    for packet in packets:
        attach(packet, "packet")
    return [rows[k] for k in sorted(rows)], packets, settings


def derive(rows):
    last = None
    previous_original = None
    for r in rows:
        def delta(name, end, start):
            if r.get(end, 0) > 0 and r.get(start, 0) > 0:
                r[name] = r[end] - r[start]

        delta("assembly_us", "assembled", "receive")
        delta("queue_us", "decode_call", "assembled")
        delta("acquire_us", "acquired", "acquire")
        delta("draw_to_plan_us", "prepared", "drawn")
        delta("gate_us", "gate_exit", "prepared")
        delta("release_wait_us", "submit", "gate_exit")
        delta("present_us", "vk_leave", "vk_enter")
        delta("decision_lag_us", "decision", "cutoff")
        delta("callback_lag_us", "callback", "flip")
        delta("request_delta_us", "handoff", "target")
        delta("swap_adjustment_us", "swap_release", "handoff")
        if r.get("wsi") in ("timed", "asap"):
            r["wsi_target_us"] = (r["wsi_before"] + r["wsi_after"])//2 + r["lead"]
            delta("wsi_vs_target_us", "wsi_target_us", "swap_release" if r.get("fifo") else "target")
        if r.get("fifo") and r.get("swap_release"):
            delta("gpu_vs_release_us", "gpu_end", "swap_release")
            delta("flip_vs_release_us", "flip", "swap_release")
        if r.get("target") and "display_lead" in r and r.get("kind") == "original":
            r["gpu_deadline"] = r["target"] - r["display_lead"]
        delta("gpu_vs_deadline_us", "gpu_end", "gpu_deadline")
        # Preserve rejected timestamps as evidence, never as scored flips.
        accepted = r.get("result") in ("original", "swap") and r.get("flip", 0) > 0
        if r.get("gpu_end") and "deviation_ns" in r and "calibration_us" in r:
            r["gpu_uncertainty_us"] = (r["calibration_us"]+1)//2 + (r["deviation_ns"]+999)//1000 + 1
            delta("gpu_span_us", "gpu_end", "decode_start")
            delta("gpu_vs_target_us", "gpu_end", "target")
        if accepted:
            if (r.get("result") == "original" and 0 < r.get("replay_capture", 0)
                    <= r.get("receive", 0) <= r.get("submit", 0) <= r["flip"]):
                delta("replay_capture_to_flip_us", "flip", "replay_capture")
            if r.get("result") == "original" and 0 < r.get("capture_client", 0) <= r.get("submit", 0) <= r["flip"]:
                delta("capture_to_flip_us", "flip", "capture_client")
                if r["capture_client"] <= r.get("receive", 0) <= r.get("assembled", 0) <= r["submit"]:
                    delta("capture_to_receive_us", "receive", "capture_client")
                    # Includes host packetization, send pacing, transit and
                    # client receive scheduling. Preserve clock error signs.
                    delta("header_to_receive_us", "capture_to_receive_us", "host_processing_us")
                    delta("capture_to_assembled_us", "assembled", "capture_client")
                    if r["assembled"] <= r.get("gpu_end", 0) <= r["flip"]:
                        delta("capture_to_gpu_end_us", "gpu_end", "capture_client")
                        # TOP of draw and BOTTOM of decode can overlap.
                        if r["assembled"] <= r.get("decode_start", 0) <= r.get("decode_end", 0) <= r["gpu_end"]:
                            delta("gpu_decode_us", "decode_end", "decode_start")
                        if r["assembled"] <= r.get("gpu_start", 0) <= r["gpu_end"]:
                            delta("gpu_draw_us", "gpu_end", "gpu_start")
            delta("gpu_to_flip_us", "flip", "gpu_end")
            delta("packet_to_flip_us", "flip", "receive")
            delta("submit_to_flip_us", "flip", "vk_enter")
            delta("flip_vs_target_us", "flip", "target")
        if r.get("decision_result") in ("gate", "unavailable", "expired"):
            continue
        # Pixel displacement is measured between decoded originals, even if
        # display feedback timed out. The requested sample time and the flip
        # time are separate measurements. Older logs always used whole steps.
        if r.get("kind") == "original":
            prev, previous_original = previous_original, r
            if (prev and not prev.get("lost") and not r.get("lost")
                    and 1 <= (r["seq"] - prev["seq"]) % 2**32 <= 5):
                ticks = (r["rtp"] - prev["rtp"]) % 2**32
                if 0 < ticks <= 9000:
                    # A decoded pair may span up to four superseded pictures.
                    # Only adjacent inputs count as a source interval.
                    r["decoded_pair_us"] = (ticks * 100 + 4) // 9
                    if (r["seq"] - prev["seq"]) % 2**32 == 1:
                        r["source_pair_us"] = r["decoded_pair_us"]
        elif (r.get("kind") == "swap" and previous_original
              and previous_original["id"] == r.get("anchor")
              and "decoded_pair_us" in previous_original and r.get("period") and r.get("step")):
            pair = previous_original["decoded_pair_us"]
            if "pair_us" in r:
                r["pair_error_us"] = r["pair_us"] - pair
            ppm = r.get("phase_ppm", (1 + r["step"]) * 1_000_000)
            r["source_pair_us"] = pair
            r["projected_span_us"] = (pair * (ppm - 1_000_000) + 500_000) // 1_000_000
            r["projection_error_us"] = r["projected_span_us"] - r.get("span", r["period"] * r["step"])
        if accepted and r.get("kind") == "original" and not r.get("lost") and "rtp" in r:
            r.update(source_seq=r["seq"], source_id=r["id"], raw_motion_rtp=r["rtp"],
                     motion_rtp=(r["rtp"] - r.get("advance_ticks", 0)) % 2**32)
        if accepted and last and r["flip"] > last["flip"]:
            r["interval_us"] = r["flip"] - last["flip"]
            # Timed FIFO queues before prior feedback. Match by commit order
            # and source sequence, never by a forecast of the preceding flip.
            fifo = r.get("fifo") == 1
            anchor = "motion_rtp" in last and r.get("anchor") == last.get("source_id")
            covered = 1
            linked = r.get("visible") == last["flip"]
            if fifo and r.get("kind") == "swap":
                covered = (r["seq"] - last["source_seq"]) % 2**32 if anchor else 0
                previous = last.get("covered", 0)
                linked = covered > 0 and covered in (previous, previous + 1)
            if r.get("kind") == "swap" and linked and r.get("period"):
                # A projection starts from the decoded planes. The previous
                # interpolated image stopped slightly short of that origin.
                advance = last.get("advance_ticks", 0) if fifo else 0
                r["raw_motion_us"] = r["period"]
                r["motion_us"] = r["period"] + (advance*100+4)//9
                r["pair"] = "into_swap"
                if anchor:
                    if "projected_span_us" in r and "motion_rtp" in previous_original:
                        # The shader always samples from the real planes. A
                        # retimed original was shown before its decoded RTP.
                        advance_us = (previous_original.get("advance_ticks", 0)*100+4)//9
                        elapsed = r["flip"] - previous_original["flip"]
                        r["swap_phase_error_us"] = elapsed - advance_us - r["projected_span_us"]
                    r["covered"] = covered
                    r["source_id"] = last["source_id"]
                    r["source_seq"] = last["source_seq"]
                    r["raw_motion_rtp"] = (last["raw_motion_rtp"] + (r["period"]*9+50)//100) % 2**32
                    r["motion_rtp"] = (last["motion_rtp"] + (r["motion_us"]*9+50)//100) % 2**32
            elif "motion_rtp" in r and "motion_rtp" in last:
                recovery = last.get("kind") == "swap"
                step = (r["source_seq"] - last["source_seq"]) % 2**32
                ticks = (r["motion_rtp"] - last["motion_rtp"]) % 2**32
                covered = last.get("covered", 0)
                if (step == covered + 1 or (recovery and step == covered)) and 0 < ticks <= 9000:
                    r["pair"] = "recovery" if recovery else "ordinary"
                    r["motion_us"] = (ticks*100 + 4)//9
                    raw = (r["raw_motion_rtp"] - last["raw_motion_rtp"]) % 2**32
                    if 0 < raw <= 9000:
                        r["raw_motion_us"] = (raw*100 + 4)//9
            if "motion_us" in r:
                r["interval_error_us"] = r["interval_us"] - r["motion_us"]
        last = r if accepted else None


def gap_attempt(r):
    return bool(r.get("gap_us") or r.get("pending_gap"))


def replacement_stats(rows, packets):
    flips = [r for r in rows if r.get("result") in ("original", "swap") and r.get("flip", 0) > 0]
    swaps = {r["id"]: r for r in flips if r["result"] == "swap" and not gap_attempt(r)}
    repeated = sum(r.get("step", 1) > 1 for r in swaps.values())
    # An attempt ID disambiguates packet sequence wrap and repeated
    # predictions for the same source slot. Count each receipt only once.
    margins = {}
    for p in packets:
        r = swaps.get(p.get("preceding_id"))
        if (p.get("action") == "superseded" and p.get("assembled", 0) > 0
                and r and r.get("seq") == p["packet"]
                and r.get("gpu_deadline", 0) > 0 and r.get("render_est", 0) > 0):
            margins[r["id"]] = r["gpu_deadline"] - r["render_est"] - p["assembled"]
    return len(flips), len(swaps), repeated, len(margins), sum(m >= 0 for m in margins.values())


def swap_timing(rows, tolerance):
    """Count errors into and out of each kind of confirmed projection."""
    groups = collections.defaultdict(collections.Counter)
    previous = None
    for r in rows:
        if r.get("result") not in ("original", "swap") or not r.get("flip", 0):
            continue
        if r.get("pair") == "into_swap":
            name = "gap insertion" if gap_attempt(r) else "replacement"
            stats = groups[name]
            side = "into"
        elif r.get("pair") == "recovery" and previous and previous.get("pair") == "into_swap":
            name = "gap insertion" if gap_attempt(previous) else "replacement"
            stats = groups[name]
            side = "return"
        else:
            previous = r
            continue
        error = r["interval_error_us"]
        stats[side] += 1
        if abs(error) > tolerance:
            stats[side + ("_early" if error < 0 else "_late")] += 1
            if side == "return" and error * previous["interval_error_us"] < 0 and abs(previous["interval_error_us"]) > tolerance:
                stats["opposite"] += 1
        previous = r
    return groups


def confirmed_repairs(rows):
    """Join every intermediate flip to both real endpoints, in presentation order."""
    start, mids = None, []
    for r in rows:
        if r.get("result") == "swap" and r.get("flip", 0) > 0:
            mids.append(r)
            continue
        if r.get("kind") != "original":
            continue
        end = r if r.get("result") == "original" and r.get("flip", 0) > 0 and not r.get("lost") else None
        if start and end and mids and end.get("pair") == "recovery" and end.get("source_pair_us"):
            span, elapsed = end["source_pair_us"], 0
            for step, mid in enumerate(mids, 1):
                elapsed += mid.get("period", 0)
                # A silence prediction only becomes evidence of gap repair
                # after the same real endpoint arrives and brackets it.
                if (mid.get("pair") != "into_swap" or mid.get("anchor") != start["id"]
                        or mid.get("seq") != end["seq"] or mid.get("step") != step
                        or mid.get("period", 0) <= 0 or elapsed >= span
                        or mid.get("span", elapsed) != elapsed or mid.get("pair_error_us", 0)
                        or abs(mid.get("projection_error_us", 0)) > 1
                        or (mid.get("gap_us") != span and not
                            (mid.get("pending_gap") and not mid.get("gap_us")))):
                    break
            else:
                yield start, (*mids, end)
        start, mids = end, []


def source_gaps(rows, hz, all_steps=False):
    """Find long intervals between confirmed originals, even with several flips in between."""
    refresh = 1_000_000 // hz
    history = collections.deque(maxlen=5)
    previous = None
    repairs = {group[-1]["id"]: group[:-1] for _, group in confirmed_repairs(rows)}
    for r in rows:
        if r.get("kind") != "original":
            continue
        valid = r.get("result") == "original" and r.get("flip", 0) > 0 and not r.get("lost")
        # derive() measures source_pair_us from the two original RTP values.
        # motion_us on a recovery only describes the part after the insert.
        span = r.get("source_pair_us", 0)
        if previous is None or not valid or span < 5000:
            history.clear()
        else:
            if (len(history) == 5 and span >= 2 * refresh
                    and 2 * span >= 3 * statistics.median(history)):
                steps = repairs.get(r["id"])
                yield r, steps if all_steps or not steps else steps[-1]
            if span <= 50000:
                history.append(span)
            else:
                history.clear()
        previous = r if valid else None


def display_variation(rows, threshold=2000):
    """Measure visible holds and sustained alternation without using the requested clock."""
    holds, swings = [], []
    previous = direction = length = runs = 0
    for r in rows:
        if r.get("result") not in ("swap", "original") or not r.get("flip"):
            continue
        current = r.get("interval_us", 0)
        if current:
            holds.append(current)
        if current and previous:
            delta = current - previous
            swings.append(abs(delta))
            if abs(delta) >= threshold:
                length = length + 1 if direction * delta < 0 else 1
                runs += length == 5  # Five reversals of spacing span six intervals.
                direction = delta
            else:
                direction = length = 0
        else:
            direction = length = 0
        previous = current
    return holds, swings, runs


def display_votes(rows, tolerance):
    """Eligible flips with the presenter's committed motion reference."""
    for row in rows:
        intended = row.get("pacing_interval_us", 0)
        actual = row.get("interval_us", 0)
        if intended > 0 and actual > 0 and row.get("flip"):
            yield row["flip"], abs(actual - intended) > tolerance


def display_severity(rows, tolerance, window_us):
    """M6 loss on the committed motion clock, including confirmed projections."""
    recent = collections.deque()
    duration = loss = 0
    for row in rows:
        at = row.get("flip")
        intended = row.get("pacing_interval_us", 0)
        actual = row.get("interval_us", 0)
        if not at or actual <= 0 or intended <= 0:
            continue
        while recent and recent[0][0] <= at - window_us:
            _, dt, cost = recent.popleft()
            duration -= dt
            loss -= cost
        excess = max(0, abs(actual-intended) - tolerance)
        cost = actual * min(1, excess/intended)
        recent.append((at, actual, cost))
        duration += actual
        loss += cost
        yield 100 * (1 - loss/duration)


def display_pass_windows(rows, tolerance):
    """Raw five-second exceedance counts at each eligible flip."""
    recent = collections.deque()
    missed = 0
    for at, miss in display_votes(rows, tolerance):
        while recent and recent[0][0] <= at - 5_000_000:
            missed -= recent.popleft()[1]
        recent.append((at, miss))
        missed += miss
        yield len(recent), missed


def raw_flip_pacing(rows, tolerance, window_us):
    """All confirmed flips, including projections. No cap exemptions or handoff fallback."""
    history = collections.deque()
    previous = interval = misses = total = failures = 0
    dwell = collections.Counter()
    for row in rows:
        if row.get("decision_result") in ("gate", "unavailable", "expired"):
            continue
        at = row.get("flip", 0)
        if row.get("result") not in ("original", "swap") or not at or at <= previous:
            previous = interval = 0
            continue
        gap = at-previous if previous else 0
        if interval:
            while history and history[0][0] <= at-window_us:
                misses -= history.popleft()[1]
            miss = abs(gap-interval) > tolerance
            history.append((at, miss))
            misses += miss
            failures += miss
            total += 1
            # Round to HUD precision at every evaluated frame, including warmup.
            dwell[round(10000*(len(history)-misses)/len(history))] += 1
        previous, interval = at, gap
    return total, failures, dwell


def packet_gaps(rows, packets, hz):
    """Keep the same stall denominator even when different packets were replaced."""
    refresh = 1_000_000 // hz
    history = collections.deque(maxlen=5)
    # Require the correct decoded endpoints and a confirmed insertion in
    # display order. Superseding a packet cannot make its hitch disappear.
    filled = {}
    for start, group in confirmed_repairs(rows):
        end = group[-1]
        filled[start["seq"], start["rtp"], end["seq"], end["rtp"]] = group
    for a, b in zip(packets, packets[1:]):
        if (any(k not in r for r in (a, b) for k in ("packet", "rtp"))
                or (b["packet"] - a["packet"]) % 2**32 != 1):
            history.clear()
            continue
        span = (((b["rtp"] - a["rtp"]) % 2**32)*100 + 4)//9
        if len(history) == 5 and span >= 2 * refresh and 2 * span >= 3 * statistics.median(history):
            pair = filled.get((a["packet"], a["rtp"], b["packet"], b["rtp"]))
            yield b["packet"], span, pair
        if 5000 <= span <= 50000:
            history.append(span)
        else:
            history.clear()


def save(path, rows):
    with path.open("w", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=list(dict.fromkeys(k for r in rows for k in r)))
        writer.writeheader()
        writer.writerows(rows)


def replay_input(path, hz, rows, packets, settings):
    """Hold arrivals fixed. Model GPU cost and compositor lag, never future targets."""
    if not 20 <= hz <= 1000 or not packets or settings.get("lost") != 0 or settings["parsed"] != settings["records"]:
        raise ValueError("Replay needs a complete trace, queued packets and a valid display rate")
    refresh = 1_000_000 // hz
    originals = {r["seq"]: r for r in rows if r.get("result") == "original"}
    projections = [r["gpu_end"] - r["decision"] for r in rows
                   if r.get("result") == "swap" and r.get("gpu_end", 0) > r["decision"]]
    spans = [r["gpu_span_us"] for r in originals.values() if r.get("gpu_span_us", 0) > 0]
    # A refresh-limited interval conceals how soon the compositor could have
    # displayed the image. Report both the raw and median-imputed cases.
    delays = {seq: max(0, r["flip"] - max(r["target"], r["gpu_end"], r["vk_enter"]))
              for seq, r in originals.items() if r.get("gpu_end") and r.get("vk_enter")}
    free = {seq: lag for seq, lag in delays.items()
            if originals[seq].get("interval_us", 0) > refresh + 50}
    if not spans or not projections or not free:
        raise ValueError("No usable GPU, projection or unconstrained display samples")
    service, projection, center = (int(statistics.median(v)) for v in (spans, projections, free.values()))
    with path.open("w") as out:
        for name, samples in (("fixed", {}), ("variable", free), ("raw", delays), ("cost", free)):
            for p in packets:
                seq = p["packet"]
                gpu = service
                if name in ("raw", "cost"):
                    gpu = originals.get(seq, {}).get("gpu_span_us") or service
                print(name, seq, p["rtp"], p["receive"], p["assembled"], 0,
                      max(1001, gpu), projection, samples.get(seq, center), 0, refresh, file=out)


def compare_deadlines(rows, settings, program, hz, allowance, buffered=False):
    """Keep the original selections and every observed decision time fixed."""
    if settings.get("lost") != 0 or settings.get("parsed") != settings.get("records"):
        raise ValueError("Clock comparison requires a complete recording")
    originals = [r for r in rows if r.get("kind") == "original" and "gate_exit" in r]
    if not originals:
        raise ValueError("No recorded original release decisions")
    columns = ("seq", "rtp", "receive", "assembled", "gate_exit", "lost")
    lines = [f"{settings['fps']} {hz} {allowance}"]
    command = [program]
    if buffered:
        if not all("display_lead" in r for r in originals):
            raise ValueError("Buffered comparison requires original display lead samples")
        command.append("--buffered")
        lines.append(str(settings["tolerance"]))
    for r in originals:
        values = [r[k] for k in columns]
        if buffered:
            values.extend((r.get("gpu_end", 0), r.get("sampled", 0), r["display_lead"]))
        lines.append(" ".join(map(str, values)))
    result = subprocess.check_output(command, input="\n".join(lines) + "\n", text=True)
    for r, time in zip(originals, result.split(), strict=True):
        r["source_deadline_us"] = int(time)
    pairs = [(a, b) for a, b in zip(originals, originals[1:]) if b.get("pair") == "ordinary"
             and (b["seq"] - a["seq"]) % 2**32 == 1]
    overlap = sum(a["prepared"] < b["assembled"] < a["submit"]
                  and (b["seq"] - a["seq"]) % 2**32 == 1
                  for a, b in zip(originals, originals[1:]))
    print("Next consecutive original assembled during hold", overlap)
    print("Recorded decisions only, no new display observations")
    for key in ("target", "source_deadline_us"):
        missing = sum(not a[key] or not b[key] for a, b in pairs)
        errors = sum(abs(b[key] - a[key] - b["motion_us"]) > settings["tolerance"]
                     for a, b in pairs if a[key] and b[key])
        delays = [r[key] - r["receive"] for r in originals if r[key]]
        gpu = [r for r in originals if r.get("gpu_end")]
        late = sum(r["gpu_end"] > r[key] for r in gpu if r[key])
        print(key, "off cadence or missing", missing + errors, "of", len(pairs),
              "including missing", missing, "median packet to deadline us",
              statistics.median(delays) if delays else "unavailable")
        print(key, "recorded GPU end after deadline", late, "no deadline",
              sum(not r[key] for r in gpu), "of", len(gpu))
        observed = [(a, b) for a, b in pairs if a.get("gpu_end") and b.get("gpu_end")]
        for margin in (7000, 8000):
            early = sum(min(a[key] - a["gpu_end"], b[key] - b["gpu_end"]) >= margin
                        for a, b in observed)
            print(key, "ordinary pairs with both GPU completions at least",
                  margin, "us early", early, "of", len(observed))


def render_timeline(packets, first, count, *, capture=False):
    """One complete PyroWave picture per packet record, in receive order."""
    if count < 1:
        raise ValueError("Expected a positive picture count")
    start = next((i for i, p in enumerate(packets) if p["packet"] == first), None)
    if start is None or start + count > len(packets):
        raise ValueError("Recording does not cover the requested range")
    origin = prev = packets[start]
    lines = []
    for i, packet in enumerate(packets[start:start+count]):
        if (packet["packet"] != (first+i) % 2**32 or packet["receive"] < prev["receive"]
                or packet["assembled"] < prev["assembled"] or packet["assembled"] < packet["receive"]):
            raise ValueError("Missing or reordered picture in replay range")
        ticks = (packet["rtp"] - origin["rtp"]) % 2**32
        lead = ""
        if capture:
            stamp = packet.get("capture_client", 0)
            delay = packet["receive"] - stamp
            if not stamp or not 0 < delay < 5_000_000:
                raise ValueError("Missing or invalid capture time in replay range")
            lead = f" {delay}"
        lines.append(f'{ticks} {packet["receive"]-origin["receive"]} {packet["assembled"]-origin["receive"]}{lead}\n')
        prev = packet
    return "".join(lines)


def stall_timeline(packets):
    """Preserve sequence gaps for the causal simulator, without fabricating arrivals."""
    timed = [p for p in packets if p.get("receive", 0) > 0 and p.get("assembled", 0) > 0]
    if not timed:
        raise ValueError("No complete arrival timestamps")
    origin = prev = timed[0]
    lines = []
    for p in timed:
        if (p["receive"] < prev["receive"] or p["assembled"] < prev["assembled"]
                or p["assembled"] < p["receive"]):
            raise ValueError("Reordered packet timestamp")
        ticks = (p["rtp"] - origin["rtp"]) % 2**32
        lines.append(f'{ticks} {p["receive"]-origin["receive"]} '
                     f'{p["assembled"]-origin["receive"]} {p["packet"]}\n')
        prev = p
    return "".join(lines), len(packets) - len(timed)


def capture_budget(rows, budget):
    """Keep every timed hardware flip in the endpoint denominator, even without GPU queries."""
    originals = [r for r in rows if r.get("kind") == r.get("result") == "original" and r.get("flip", 0) > 0]
    # Same VSYNC, HW_CLOCK and HW_COMPLETION bits required by wayland_feedback.c.
    timed = [r for r in originals if not r.get("advance_ticks")
             and r.get("flags", 0) & 7 == 7 and "capture_to_flip_us" in r
             and r.get("capture_uncertainty_us", -1) >= 0]
    print("Timed hardware originals", len(timed), "of", len(originals), "displayed originals,",
          sum(bool(r.get("lost")) for r in timed), "with packet loss")
    if not timed:
        return
    met = sum(r["capture_to_flip_us"] <= budget for r in timed)
    below = sum(r["capture_to_flip_us"] + r["capture_uncertainty_us"] <= budget for r in timed)
    above = sum(r["capture_to_flip_us"] - r["capture_uncertainty_us"] > budget for r in timed)
    print(f"Capture to flip <= {budget} us {met}/{len(timed)} by estimate, "
          f"{below} within, {above} over, {len(timed)-below-above} overlap with capture uncertainty")

    def report(group, key):
        values = sorted(r[key] for r in group)
        if values:
            print(f"  {key} n={len(values)} median={statistics.median(values):g} "
                  f"p95={values[round(.95*(len(values)-1))]}")

    report(timed, "capture_to_flip_us")
    report(timed, "capture_uncertainty_us")
    for key in ("host_processing_us", "header_to_receive_us"):
        report([r for r in timed if key in r], key)
    stages = ("capture_to_receive_us", "capture_to_assembled_us", "capture_to_gpu_end_us",
              "capture_to_flip_us", "gpu_decode_us", "gpu_draw_us", "gpu_to_flip_us")
    matched = [r for r in timed if all(k in r for k in stages)]
    print("Matched pipeline samples", len(matched), "of", len(timed))
    for key in stages:
        report(matched, key)


def deck_profile(rows):
    """Separate input, GPU service and LG 120 Hz environment from a repair-off trace."""
    if len(rows) < 3:
        raise ValueError("Expected at least three matched originals")
    packets, costs, environment = [], [], []
    prev = None
    for r in rows:
        required = ("receive", "assembled", "decode_call", "drawn", "submit", "gpu_end",
                    "target", "flip", "callback")
        if (r.get("kind") != "original" or r.get("result") != "original" or r.get("lost", 0)
                or r.get("advance_ticks", 0) or any(r.get(k, 0) <= 0 for k in required)
                or prev and (r["seq"] != (prev["seq"] + 1) % 2**32 or r["flip"] <= prev["flip"])):
            raise ValueError("Deck profile requires consecutive matched, unrepaired originals")
        packets.append(dict(packet=r["seq"], rtp=r["rtp"], receive=r["receive"], assembled=r["assembled"]))
        # Queuing behind a previous draw is simulated separately. Charging
        # that time to the next GPU job as well would amplify every stall.
        cost = r["gpu_end"] - max(r["decode_call"], prev["gpu_end"] if prev else 0)
        # Replay serializes the worker behind its previous submission.
        # Only the wait after both assembly and that submission is new.
        cpu = r["decode_call"] - max(r["assembled"], prev["submit"] if prev else 0)
        draw = r["drawn"] - r["decode_call"]
        if cost < 1000 or cpu < 0 or draw < 150:
            raise ValueError(f'Incompatible timing sample at sequence {r["seq"]}')
        costs.append(f"{cost}\n")
        # A late GPU or a busy panel can hide the compositor phase. Only
        # measure it clear of both limits, retaining the rare long tail.
        phase = "-"
        ready_lead = ""
        if (prev and r["flip"] - prev["flip"] > 8450
                and r["flip"] - max(r["gpu_end"], r["submit"]) > 6200):
            ready = max(r["gpu_end"], r["submit"])
            if ready + 5300 > r["target"] - 1431:
                # A missed request cannot identify compositor phase. Retain
                # the observed wait after readiness as a separate floor.
                ready_lead = f' {r["flip"] - ready}'
            else:
                phase = r["flip"] - r["target"]
        lag = max(0, r["callback"] - r["flip"])
        environment.append(f"{cpu} {draw} {phase} {lag}{ready_lead}\n")
        prev = r
    return stall_timeline(packets)[0], "".join(costs), "".join(environment)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=pathlib.Path)
    parser.add_argument("--csv", type=pathlib.Path)
    parser.add_argument("--packets", type=pathlib.Path)
    parser.add_argument("--replay", type=pathlib.Path, help="write whole-frame replay inputs")
    parser.add_argument("--hz", type=int, help="display rate for source gap counts and replay")
    parser.add_argument("--compare-clock", type=pathlib.Path, help="path to the recorded_playout test executable")
    parser.add_argument("--buffered", action="store_true", help="use retired GPU times with the v4 clock")
    parser.add_argument("--allowance", type=int, help="VRR buffering allowance in thousandths of a frame")
    parser.add_argument("--render-timeline", type=pathlib.Path, help="write real-time Vulkan replay timestamps")
    parser.add_argument("--replay-capture", action="store_true",
                        help="include each original's measured capture-to-first-packet delay in the replay")
    parser.add_argument("--stall-timeline", type=pathlib.Path, help="write all timed packets for replay-stalls.sh")
    parser.add_argument("--deck-profile", type=pathlib.Path, metavar="PREFIX",
                        help="export .time, .cost and .env inputs from a Deck/LG repair-off run")
    parser.add_argument("--range", type=int, nargs=2, metavar=("FIRST_PACKET", "COUNT"))
    parser.add_argument("--pacing-window", type=int, metavar="SECONDS",
                        help="report motion accuracy, display smoothness and dwell at 99.50%%")
    parser.add_argument("--capture-budget-us", type=int,
                        help="compare timed originals with a capture-to-flip budget and report matched stages")
    args = parser.parse_args()
    if args.capture_budget_us is not None and args.capture_budget_us <= 0:
        parser.error("--capture-budget-us must be positive")
    if args.pacing_window is not None and args.pacing_window <= 0:
        parser.error("--pacing-window must be positive")
    if bool(args.range) != bool(args.render_timeline):
        parser.error("--render-timeline and --range must be used together")
    if args.replay_capture and not args.render_timeline:
        parser.error("--replay-capture requires --render-timeline")
    if args.hz is not None and args.hz <= 0:
        parser.error("--hz must be positive")
    if args.replay and not args.hz:
        parser.error("--replay requires --hz")
    if args.buffered and not args.compare_clock:
        parser.error("--buffered requires --compare-clock")
    opener = gzip.open if args.log.suffix == ".gz" else open
    with opener(args.log, "rt", errors="replace") as f:
        rows, packets, settings = read_trace(f)
    if args.render_timeline or args.stall_timeline or args.deck_profile:
        if settings.get("lost", 1) or settings["parsed"] != settings["records"]:
            parser.error("Replay requires a complete recording without lost trace records")
    if args.deck_profile:
        if args.hz != 120 or settings.get("fps") != 116:
            parser.error("--deck-profile requires a 116 FPS recording and --hz 120")
        if packets and (len(packets) != len(rows) or any(p.get("action") != "decode" for p in packets)):
            parser.error("--deck-profile requires every input to be decoded")
        for ext, text in zip(("time", "cost", "env"), deck_profile(rows), strict=True):
            pathlib.Path(f"{args.deck_profile}.{ext}").write_text(text)
    if args.stall_timeline:
        text, missing = stall_timeline(packets)
        args.stall_timeline.write_text(text)
        print("Replay inputs", len(packets) - missing, "missing arrival times", missing)
    if args.render_timeline:
        # Only submitted originals have mapped host timestamps. Require a
        # contiguous range so a missing picture cannot shift the latency data.
        inputs = ([dict(r, packet=r["seq"]) for r in rows if r.get("kind") == "original"]
                  if args.replay_capture else packets)
        args.render_timeline.write_text(render_timeline(inputs, *args.range, capture=args.replay_capture))
    derive(rows)
    if args.compare_clock:
        if not args.hz or not args.allowance:
            parser.error("Clock comparison requires --hz and --allowance")
        compare_deadlines(rows, settings, args.compare_clock, args.hz, args.allowance, args.buffered)
    if args.replay:
        replay_input(args.replay, args.hz, rows, packets, settings)
    if args.csv:
        save(args.csv, rows)
    if args.packets:
        save(args.packets, packets)
    if "lost" not in settings:
        print("WARNING: no session footer, coverage unverified")
    else:
        print("Trace records", settings["parsed"], "expected", settings["records"], "lost", settings["lost"])
        if settings["lost"] or settings["parsed"] != settings["records"]:
            print("WARNING: incomplete trace")
    if args.capture_budget_us:
        capture_budget(rows, args.capture_budget_us)
    print("Packet actions", dict(collections.Counter(p.get("action") for p in packets)))
    flips, swaps, repeated, measured, early = replacement_stats(rows, packets)
    if flips:
        print(f"Displayed replacements {swaps} of {flips} ({100*swaps/flips:.2f}%), "
              f"including {repeated} further predictions from the same pair")
    inserts = [r for r in rows if gap_attempt(r) and r.get("result") == "swap" and r.get("flip", 0) > 0]
    if args.hz or inserts:
        print("Displayed gap predictions", len(inserts), "before header", sum(r.get("pending_gap", 0) for r in inserts),
              "confirmed between originals", sum(len(group)-1 for _, group in confirmed_repairs(rows)))
    if args.pacing_window:
        if "tolerance" not in settings:
            parser.error("Display smoothness requires a recorded tolerance")
        if settings.get("lost") == 0 and settings["parsed"] == settings["records"]:
            votes = display_votes(rows, settings["tolerance"])
            pairs = misses = 0
            for _, miss in votes:
                pairs += 1
                misses += miss
            if pairs:
                print(f"Motion accuracy {100*(pairs-misses)/pairs:.5f}% ({misses}/{pairs} misses)")
            rates = list(display_severity(rows, settings["tolerance"], 5_000_000))
            if rates:
                window = list(display_severity(rows, settings["tolerance"], args.pacing_window*1_000_000))
                print(f"Smoothness 5s median {statistics.median(rates):.2f}% over {len(rates)} eligible flips, "
                      f"last {args.pacing_window}s {window[-1]:.5f}%")
        total, failed, dwell = raw_flip_pacing(rows, settings["tolerance"], args.pacing_window*1000000)
        if total:
            print(f"Raw adjacent flip intervals {100*(total-failed)/total:.4f}% ({failed}/{total} misses), "
                  f"{args.pacing_window}s rolling samples at 99.50%: {dwell[9950]}/{total}")
        else:
            print("No adjacent flip triples")
    holds, swings, runs = display_variation(rows)
    if swings:
        print("Display intervals", len(holds), "over 20 ms", sum(t > 20000 for t in holds),
              "longest us", max(holds), "median spacing change us", statistics.median(swings))
        print("Alternating runs of >=6 intervals changing by >=2 ms", runs)
    if args.hz:
        if packets:
            incoming = list(packet_gaps(rows, packets, args.hz))
            repairs = [pair for _, _, pair in incoming if pair]
            print("Incoming source gaps", len(incoming), "with confirmed intermediate and return", len(repairs))
            if "tolerance" in settings:
                timed = sum(max(abs(r["interval_error_us"]) for r in pair) <= settings["tolerance"]
                            for pair in repairs)
                print("Incoming gaps with all flips within tolerance", timed, "of", len(incoming))
                for threshold in (20000, 30000, 50000):
                    gaps = [group for _, span, group in incoming if span > threshold]
                    if gaps:
                        within = sum(bool(group) and all(
                            abs(r["interval_error_us"]) <= settings["tolerance"] and r["interval_us"] <= 20000
                            for r in group) for group in gaps)
                        print(f"Source gaps >{threshold//1000}ms with both originals, every step in tolerance "
                              f"and no hold >20ms: {within} of {len(gaps)}")
        gaps = list(source_gaps(rows, args.hz, all_steps=True))
        filled = [(r, mid) for r, mid in gaps if mid]
        print("Long source intervals between confirmed originals", len(gaps),
              "with confirmed intermediate flip", len(filled))
        if "tolerance" in settings:
            tol = settings["tolerance"]
            timely = sum(abs(r["interval_error_us"]) <= tol for r, mid in gaps
                         if mid is None and r.get("pair") == "ordinary")
            smooth = sum(all(abs(row["interval_error_us"]) <= tol for row in (*steps, r))
                         for r, steps in filled)
            print("Unfilled gaps within pacing tolerance", timely,
                  "filled gaps with all steps within tolerance", smooth)
    if measured:
        print("Superseded originals assembled by estimated decode deadline", early, "of", measured)
    prepared = sum("projection_start" in r for r in rows)
    selected = sum("prepared_step" in r for r in rows)
    if prepared or selected:
        print("Offscreen projections prepared", prepared, "selected", selected)
    searches = sum("motion_start" in r for r in rows)
    staged = [r for r in rows if r.get("staged")]
    if searches or staged:
        print("Motion searches prepared", searches, "used for a queued projection",
              sum(r.get("decision_result") == "queued" for r in staged),
              "confirmed", sum(r.get("result") == "swap" and r.get("flip", 0) > 0 for r in staged))
    for kind in ("original", "swap"):
        group = [r for r in rows if r.get("kind") == kind]
        queued = [r for r in group if r.get("decision_result") == "queued"]
        print(kind, len(group), "attempts,", len(queued), "queued")
        print("  outcomes", dict(collections.Counter(r.get("result", r.get("decision_result", "missing"))
                                                    for r in group)))
        print("  queued missing", {k: sum(not r.get(k) for r in queued)
                                    for k in ("vk_enter", "gpu_end", "callback", "result")})
        for key in ("gpu_uncertainty_us", "gpu_vs_target_us", "gpu_to_flip_us", "callback_lag_us",
                    "flip_vs_target_us", "packet_to_flip_us", "capture_to_flip_us",
                    "replay_capture_to_flip_us", "interval_error_us"):
            values = sorted(r[key] for r in group if key in r)
            if values:
                print(f"  {key} n={len(values)} median={values[len(values)//2]} p95={values[round(.95*(len(values)-1))]}")
                if key == "interval_error_us" and "tolerance" in settings:
                    print("  outside tolerance", sum(abs(v) > settings["tolerance"] for v in values))
    for pair in ("ordinary", "into_swap", "recovery"):
        intervals = [r["interval_error_us"] for r in rows if r.get("pair") == pair]
        if "tolerance" in settings:
            misses = sum(abs(v) > settings["tolerance"] for v in intervals)
            print(pair, "misses", misses, "of", len(intervals))
    if "tolerance" in settings:
        tolerance = settings["tolerance"]
        for name, s in sorted(swap_timing(rows, tolerance).items()):
            print(f"{name} intervals early {s['into_early']} late {s['into_late']} of {s['into']}, "
                  f"return early {s['return_early']} late {s['return_late']} of {s['return']}, "
                  f"opposite misses {s['opposite']}")
        matched = [r for r in rows if "interval_error_us" in r]
        if matched:
            misses = sum(abs(r["interval_error_us"]) > tolerance for r in matched)
            print("Matched motion misses", misses, "of", len(matched))
        planned = [r for r in rows if r.get("advance_ticks")]
        if planned:
            displayed = [r for r in planned if r.get("result") == "original" and r.get("flip")]
            confirmed = sum("pair_next_rtp" in r or r.get("pair_confirmed", 0) for r in displayed)
            print("Retimed originals", len(displayed), "of", len(planned), "with next header", confirmed)
            # Compare with the untouched source too: retiming changes the
            # intended motion step but not the measured display interval.
            raw = [r for r in matched if "raw_motion_us" in r]
            if raw:
                misses = sum(abs(r["interval_us"] - r["raw_motion_us"]) > tolerance for r in raw)
                print("Original motion misses", misses, "of", len(raw))
        swaps = [r for r in matched if r["pair"] == "into_swap" and "projection_error_us" in r]
        if swaps:
            wrong = [r for r in swaps if abs(r["projection_error_us"]) > tolerance]
            timely = sum(abs(r["interval_error_us"]) <= tolerance for r in wrong)
            print("Projection span outside tolerance", len(wrong), "of", len(swaps),
                  "including", timely, "with on-time flips")
            anchored = [r for r in swaps if "swap_phase_error_us" in r]
            if anchored:
                late = [r for r in anchored if abs(r["swap_phase_error_us"]) > tolerance]
                hidden = sum(abs(r["interval_error_us"]) <= tolerance for r in late)
                print("Swap phase misses from last original", len(late), "of", len(anchored),
                      "including", hidden, "with on-time last interval")
    print("Unclassified attempts", sum("kind" not in r for r in rows))


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, EOFError) as error:
        sys.exit(str(error))
