#!/usr/bin/env python3
"""Check a synthetic fixture's combined WAYLAND_DEBUG and Tsuki trace."""

from dataclasses import dataclass
from pathlib import Path
import re
import sys


@dataclass
class Request:
    surface: int
    frame: int | None = None
    generation: int | None = None
    dimensions: tuple[int, int] | None = None
    retired: bool = False
    committed: bool = False
    terminal: str | None = None
    values: tuple[int, ...] = ()


def require(condition, description):
    if not condition:
        raise ValueError(description)


def verify(lines, require_resize=False, require_replacement=False, report_cadence=False):
    active = {}
    next_commit = {}
    dma_parameters = {}
    buffer_sizes = {}
    attachment = {}
    previous_commits = {}
    stable_sizes = {}
    verified_generations = {}
    retired = 0
    retired_callbacks = 0
    disposed_locally = 0
    generation_now = None
    live_surfaces = {}
    surface_lifetime = 0
    frames = set()
    clock = None
    raw_clock = None
    totals = []
    requested = 0
    results = {"presented": 0, "discarded": 0}
    disposed_total = 0
    clocks_seen = set()
    abandoned_proxies = set()
    flags_seen = set()
    timestamps = {}
    for line in lines:
        if match := re.search(r"-> wl_compositor#\d+\.create_surface\(new id wl_surface#(\d+)\)", line):
            surface = int(match[1])
            require(surface not in live_surfaces, "Surface ID reused while live")
            surface_lifetime += 1
            live_surfaces[surface] = (surface, surface_lifetime)
        elif match := re.search(r"-> wl_surface#(\d+)\.destroy\(", line):
            surface = int(match[1])
            require(surface in live_surfaces and surface not in next_commit and
                    not any(request.surface == surface for request in active.values()),
                    "Surface destroyed before its feedback tracker finished")
            del live_surfaces[surface]
            attachment.pop(surface, None)
            previous_commits.pop(surface, None)
        elif match := re.search(r"wp_presentation#\d+\.clock_id\((\d+)\)", line):
            raw_clock = int(match[1])
        elif match := re.search(r"\[wayland\] compositor clock=(\d+) generation=(\d+)", line):
            clock = int(match[1])
            require(clock == raw_clock, "Compositor clock report does not match wire")
            generation_now = int(match[2])
            require(generation_now == max(verified_generations, default=0) + 1,
                    "Fresh tracker did not open the next generation")
            clocks_seen.add(clock)
        elif match := re.search(
            r"-> wp_presentation#\d+\.feedback\(wl_surface#(\d+), new id wp_presentation_feedback#(\d+)\)", line
        ):
            surface, proxy = map(int, match.groups())
            require(surface in live_surfaces and surface not in next_commit and proxy not in active, "Overlapping commit or reused live proxy")
            abandoned_proxies.discard(proxy)
            active[proxy] = next_commit[surface] = Request(surface)
        elif match := re.search(
            r"\[wayland\] requested frame=(\d+) surface=(\d+) feedback=(\d+)"
            r" generation=(\d+) width=(\d+) height=(\d+)", line
        ):
            frame, surface, proxy, generation, width, height = map(int, match.groups())
            request = active.get(proxy)
            require(request is not None, "Feedback log references an unknown or closed proxy")
            require(clock is not None and generation == generation_now and frame not in frames
                    and request.surface == surface and request.frame is None,
                    "Invalid frame-to-proxy attribution")
            request.frame = frame
            request.generation = generation
            request.dimensions = (width, height)
            if require_resize and verified_generations and generation not in verified_generations:
                require(stable_sizes.get(generation) == request.dimensions,
                        "The resumed generation was not reported stable")
                require(previous_commits.get(surface, [])[-2:] ==
                        [(request.dimensions, False)] * 2,
                        "The resumed generation lacked two preceding untracked commits at the new size")
            frames.add(frame)
            requested += 1
        elif match := re.search(r"\[wayland\] resize generation=(\d+);", line):
            require(generation_now is not None and int(match[1]) == generation_now + 1
                    and all(request.retired for request in active.values()),
                    "Resize did not retire the preceding generation")
            generation_now = int(match[1])
        elif match := re.search(
            r"\[wayland\] drawable stable generation=(\d+) width=(\d+) height=(\d+)", line
        ):
            generation, width, height = map(int, match.groups())
            require(generation == generation_now, "Drawable stabilized in an inactive generation")
            stable_sizes[generation] = (width, height)
        elif match := re.search(r"-> zwp_linux_buffer_params_v1#(\d+)\.create\((\d+), (\d+),", line):
            dma_parameters[int(match[1])] = int(match[2]), int(match[3])
        elif match := re.search(
            r"zwp_linux_buffer_params_v1#(\d+)\.created\(new id wl_buffer#(\d+)\)", line
        ):
            buffer_sizes[int(match[2])] = dma_parameters.pop(int(match[1]))
        elif match := re.search(
            r"-> zwp_linux_buffer_params_v1#\d+\.create_immed\(new id wl_buffer#(\d+), (\d+), (\d+),", line
        ):
            buffer_sizes[int(match[1])] = int(match[2]), int(match[3])
        elif match := re.search(
            r"-> wl_shm_pool#\d+\.create_buffer\(new id wl_buffer#(\d+), \d+, (\d+), (\d+),", line
        ):
            buffer_sizes[int(match[1])] = int(match[2]), int(match[3])
        elif match := re.search(r"-> wl_surface#(\d+)\.attach\(([^,]+),", line):
            surface = int(match[1])
            attachment[surface] = int(match[2].split("#")[1]) if match[2].startswith("wl_buffer#") else None
        elif match := re.search(r"-> wl_surface#(\d+)\.commit\(", line):
            surface = int(match[1])
            buffer = attachment.pop(surface, None)
            dimensions = buffer_sizes.get(buffer)
            request = next_commit.pop(surface, None)
            if request:
                require(request.frame is not None and buffer is not None,
                        f"Frame {request.frame} feedback was followed by a commit without a buffer attachment")
                if require_resize or require_replacement:
                    require(dimensions == request.dimensions,
                            f"Frame {request.frame} attached {dimensions}, expected {request.dimensions}")
                request.committed = True
                state = (live_surfaces[surface], request.dimensions)
                require(verified_generations.setdefault(request.generation, state) == state,
                        "A generation spans more than one surface or drawable size")
            previous_commits[surface] = (previous_commits.get(surface, []) +
                                          [(dimensions, request is not None)])[-2:]
        elif match := re.search(r"\[wayland\] retired frame=(\d+) feedback=(\d+) generation=(\d+)", line):
            frame, proxy, generation = map(int, match.groups())
            request = active.get(proxy)
            require(request is not None, "Feedback log references an unknown or closed proxy")
            require(request.committed and request.frame == frame and request.generation == generation
                    and generation == generation_now and not request.retired,
                    "Invalid frame retirement")
            request.retired = True
            retired += 1
        elif match := re.search(r"\[wayland\] disposed frame=(\d+) feedback=(\d+) generation=(\d+)", line):
            frame, proxy, generation = map(int, match.groups())
            request = active.pop(proxy, None)
            require(request is not None and request.committed and not request.retired
                    and request.frame == frame and request.generation == generation,
                    "Disposal did not match a unique committed pending frame")
            abandoned_proxies.add(proxy)
            disposed_locally += 1
        elif match := re.search(
            r"\[wayland\] retired callback frame=(\d+) generation=(\d+) feedback=(\d+)", line
        ):
            frame, generation, proxy = map(int, match.groups())
            request = active.pop(proxy, None)
            require(request is not None, "Duplicate or unknown client terminal")
            require(request.retired and request.terminal and request.frame == frame
                    and request.generation == generation, "Late event did not match the retired request")
            retired_callbacks += 1
        elif match := re.search(r"wp_presentation_feedback#(\d+)\.(presented|discarded)\(([^)]*)\)", line):
            proxy = int(match[1])
            if proxy in abandoned_proxies:
                continue
            request = active.get(proxy)
            require(request is not None, "Feedback log references an unknown or closed proxy")
            require(request.committed and request.terminal is None, "Wire terminal without a unique committed frame")
            request.terminal = match[2]
            if match[3]:
                request.values = tuple(map(int, match[3].split(",")))
        elif match := re.search(r"\[wayland\] (presented|discarded) frame=(\d+) feedback=(\d+)(.*)", line):
            result, frame, proxy = match[1], int(match[2]), int(match[3])
            request = active.pop(proxy, None)
            require(request is not None, "Duplicate or unknown client terminal")
            require(request.frame == frame and request.terminal == result and not request.retired
                    and request.generation == generation_now
                    and re.search(rf"\bgeneration={request.generation}\b", match[4]),
                    "Result differs from wire terminal or reports a retired frame")
            if result == "presented":
                values = {key: int(value, 0) for key, value in re.findall(r"(\w+)=(0x[\da-f]+|\d+)", match[4])}
                hi, lo, nsec, refresh, seq_hi, seq_lo, flags = request.values
                require(values == {"clock": clock, "seconds": hi << 32 | lo, "nanoseconds": nsec,
                                   "refresh_ns": refresh, "sequence": seq_hi << 32 | seq_lo, "flags": flags,
                                   "generation": request.generation},
                        f"Presentation values differ from wire for frame {frame}")
                flags_seen.add(flags)
                if report_cadence:
                    timestamps[frame] = (len(totals), request.generation, clock,
                                         values["seconds"] * 1_000_000_000 + nsec)
            results[result] += 1
        elif "[wayland] totals" in line:
            summary = {key: int(value) for key, value in re.findall(r"(\w+)=(\d+)", line)}
            disposed = retired + disposed_locally
            require(not next_commit and all(request.retired for request in active.values())
                    and requested == sum(results.values()) + disposed
                    and summary["retired_callbacks"] == retired_callbacks and summary["requested"] == requested
                    and summary["pending_disposed"] == disposed
                    and all(summary[kind] == count for kind, count in results.items()),
                    "Feedback accounting did not reconcile before tracker teardown")
            totals.append(summary)
            disposed_total += disposed
            abandoned_proxies.update(active)
            active.clear()
            retired = requested = retired_callbacks = disposed_locally = 0
            generation_now = None
            results = {"presented": 0, "discarded": 0}
            clock = raw_clock = None
    total_presented = sum(summary["presented"] for summary in totals)
    total_discarded = sum(summary["discarded"] for summary in totals)
    require(total_presented and not active and not next_commit,
            "Missing presentation evidence or an unreconciled tracker")
    require(all(surface not in live_surfaces.values() for surface, _ in verified_generations.values()),
            "A tracked surface lifetime did not finish")
    require(sum(summary["requested"] for summary in totals) == len(frames),
            "Tracker totals omitted numbered requests")
    if require_replacement:
        require(len(totals) == 2 and all(summary["presented"] for summary in totals),
                "Expected two completed trackers with real presentation callbacks")
    if require_resize:
        require(len(verified_generations) >= 2
                and len({surface for surface, _ in verified_generations.values()}) == 1
                and len({size for _, size in verified_generations.values()}) >= 2,
                "Expected tracked commits on one surface at two different drawable sizes")
        for generation, ((surface, _), dimensions) in verified_generations.items():
            print(f"Verified generation {generation}, wl_surface#{surface}, buffer {dimensions[0]}×{dimensions[1]}")
    print(f"Verified {len(frames)} numbered requests against their next buffer commits, "
          f"{total_presented} presented, {total_discarded} discarded, "
          f"{disposed_total} pending disposed, clocks={sorted(clocks_seen)}, flags={sorted(flags_seen)}")

    if report_cadence:
        report_fixture_cadence(lines, totals, timestamps)


def report_fixture_cadence(lines, totals, timestamps):
    submissions = [int(match[1]) for line in lines
                   if (match := re.fullmatch(r"video totals: access units \d+, decoded \d+, submitted (\d+)(?:, luma changes \d+)?", line))]
    require(len(submissions) == 1 and len(totals) == 1, "Expected one fixture and one tracker")
    submitted = submissions[0]
    totals = totals[0]
    withheld = sum(totals[key] for key in ("capacity_withheld", "unavailable_withheld",
                                          "inactive_withheld", "resizing_withheld"))
    require(totals["requested"] + withheld == submitted
            and totals["requested"] == totals["pending_disposed"] + totals["discarded"] + len(timestamps)
            and all(1 <= frame <= submitted for frame in timestamps),
            "Fixture submissions do not reconcile with feedback")
    intervals = []
    for frame in range(1, submitted):
        previous = timestamps.get(frame)
        following = timestamps.get(frame + 1)
        if previous is not None and following is not None and previous[:3] == following[:3]:
            interval = following[3] - previous[3]
            require(interval >= 0, "Compositor timestamps moved backward")
            intervals.append(interval)
    require(intervals, "No adjacent compositor intervals")
    intervals.sort()

    def percentile(percent):
        return intervals[(percent * len(intervals) + 99) // 100 - 1] / 1_000_000

    print(f"Cadence: {len(intervals)}/{submitted - 1} adjacent pairs, "
          f"p50={percentile(50):.3f} ms p95={percentile(95):.3f} ms max={percentile(100):.3f} ms; "
          f"missing timestamps={submitted - len(timestamps)} "
          f"(withheld={withheld}, discarded={totals['discarded']}, disposed={totals['pending_disposed']})")


def verify_replacement(lines):
    live = {}
    compositors = {}
    lifetime = 0
    destroyed = set()
    original = None
    replacement = None
    boundary = None
    ordinary_denied = False
    old_generation = None
    new_generation = None
    fresh_clock = False
    retired = False
    feedback_destroyed = False
    disposed = 0
    replacement_requests = set()
    staged = None
    attached = False
    frames = []
    changed = 0
    for line in lines:
        if match := re.search(r"-> wl_compositor#(\d+)\.create_surface\(new id wl_surface#(\d+)\)", line):
            compositor, surface = map(int, match.groups())
            require(surface not in live, "Surface ID reused before destruction")
            lifetime += 1
            live[surface] = (surface, lifetime)
            compositors[live[surface]] = compositor
        elif match := re.search(r"\[wayland\] requested frame=(\d+) surface=(\d+) feedback=\d+ generation=(\d+)", line):
            frame, surface, generation = map(int, match.groups())
            identity = live[surface]
            if boundary is None:
                require(original in (None, identity), "Original feedback changed surface lifetime")
                original = identity
                old_generation = generation
            else:
                require(fresh_clock and identity == replacement and generation == new_generation
                        and frame > boundary, "Replacement request lacked a new tracker, clock or surface")
                replacement_requests.add(frame)
        elif match := re.search(r"\[wayland\] (?:presented|discarded) frame=(\d+).*generation=(\d+)", line):
            if boundary is not None:
                frame, generation = map(int, match.groups())
                require(frame in replacement_requests and generation == new_generation,
                        "Retired feedback was attributed after the replacement boundary")
        elif match := re.search(r"\[wayland\] totals .*pending_disposed=(\d+)", line):
            if new_generation is None:
                disposed = int(match[1])
        elif match := re.search(r"\[test-wayland\] retiring original surface at frame=(\d+)", line):
            require(original is not None and boundary is None, "Unexpected retirement boundary")
            boundary = int(match[1])
        elif re.search(r"-> wp_presentation#\d+\.destroy\(", line):
            require(boundary is not None, "Feedback was destroyed before explicit retirement")
            if new_generation is None:
                feedback_destroyed = True
        elif "feedback retired for this playback" in line:
            retired = True
        elif match := re.search(r"-> wl_surface#(\d+)\.destroy\(", line):
            identity = live.pop(int(match[1]))
            require(staged is None, "Surface destroyed with an uncommitted numbered frame")
            if identity == original:
                require(feedback_destroyed and retired, "Original surface was destroyed before retiring and releasing its feedback tracker")
            destroyed.add(identity)
        elif "creating replacement canvas with same decoder" in line:
            require(original in destroyed, "Replacement opened before original surface destruction")
        elif match := re.search(r"-> xdg_wm_base#\d+\.get_xdg_surface\(new id xdg_surface#\d+, wl_surface#(\d+)\)", line):
            if boundary is not None:
                identity = live[int(match[1])]
                require(original in destroyed and identity != original, "Replacement did not create a new wl_surface lifetime")
                replacement = identity
        elif "retired timing requires an owned replacement" in line:
            require(retired and replacement is not None and new_generation is None,
                    "Ordinary enables must refuse to restart retired feedback")
            ordinary_denied = True
        elif match := re.search(r"\[wayland\] owned replacement tracker opened generation=(\d+)", line):
            require(ordinary_denied and new_generation is None, "Rebind lacked the controlled replacement boundary")
            new_generation = int(match[1])
            require(old_generation is not None and new_generation == old_generation + 1,
                    "Rebind must have a distinct next generation")
        elif match := re.search(r"\[wayland\] compositor clock=\d+ generation=(\d+)", line):
            if new_generation is not None:
                require(int(match[1]) == new_generation, "Replacement tracker used an old generation's clock event")
                fresh_clock = True
        elif match := re.search(r"\[test-wayland\] replacement frame=(\d+) changed=([01])", line):
            require(new_generation is not None and staged is None,
                    "Replacement input lacks a unique pending commitment")
            staged = int(match[1])
            changed += int(match[2])
            attached = False
        elif match := re.search(r"-> wl_surface#(\d+)\.attach\(([^,]+),", line):
            if staged is not None and live.get(int(match[1])) == replacement:
                attached = match[2].startswith("wl_buffer#")
        elif match := re.search(r"-> wl_surface#(\d+)\.commit\(", line):
            if staged is not None and live.get(int(match[1])) == replacement:
                require(attached, "Replacement input was followed by a commit without a buffer")
                frames.append(staged)
                staged = None
    require(original is not None and replacement is not None and original in destroyed
            and replacement in destroyed and staged is None, "Incomplete real surface lifetimes")
    require(compositors[original] == compositors[replacement] and disposed >= 1,
            "Expected the original compositor and an unresolved feedback request disposed at replacement")
    require(boundary is not None and frames == list(range(boundary + 1, 61)) and changed >= 2,
            "Replacement did not keep the original numbering or show changing renderer pixels")
    require(fresh_clock and replacement_requests and replacement_requests.issubset(frames),
            "Missing replacement clock or numbered feedback commits")
    print(f"Verified separate wl_surface lifetimes {original} → {replacement}, "
          f"{len(frames)} numbered replacement buffer commits, {changed} changed readbacks, "
          f"{len(replacement_requests)} feedback requests in generation {new_generation}")


def verify_visibility(lines, require_pending=False):
    trace = "\n".join(lines)
    before, hide, transition = trace.partition("[test-wayland] hiding fixture window after frame=20")
    hidden, show, after = transition.partition("[test-wayland] showing fixture window")
    require(hide and show, "Missing fixture hide/show boundaries")
    surface = re.search(r"\[wayland\] requested frame=\d+ surface=(\d+)", before)
    require(surface is not None, "Missing mapped feedback surface")
    surface = surface[1]
    creation = rf"-> wl_compositor#\d+\.create_surface\(new id wl_surface#{surface}\)"
    destruction = f"-> wl_surface#{surface}.destroy()"
    require(len(re.findall(creation, before)) == 1 and destruction not in before
            and not re.search(creation, transition) and transition.count(destruction) == 1,
            "The numeric wl_surface ID did not denote one continuous lifetime")
    role_pattern = rf"get_xdg_surface\(new id xdg_surface#(\d+), wl_surface#{surface}\)"
    old_role = re.search(role_pattern, before)
    require(old_role is not None, "Missing original XDG surface role")
    require(re.search(
        rf"-> xdg_surface#{old_role[1]}\.destroy\(\).*?"
        rf"-> wl_surface#{surface}\.attach\(nil,.*?"
        rf"-> wl_surface#{surface}\.commit\(\).*?"
        r"\[test-wayland\] SDL event retiring feedback: Hidden.*?"
        r"\[wayland\] totals .*?\[wayland\] feedback retired for this playback",
        hidden, re.S), "Hide did not unmap the surface and retire feedback through SDL Hidden")
    if require_pending:
        marker = re.search(r"\[test-wayland\] pending at hide frame=20 feedback=(\d+)\n$", before)
        require(marker is not None, "No exact client-pending frame at hide")
        proxy = marker[1]
        request = re.search(
            rf"\[wayland\] requested frame=20 surface={surface} feedback={proxy} generation=(\d+) ",
            before)
        require(request is not None, "Pending frame did not match a tracked real commit")
        result = rf"\[wayland\] (?:presented|discarded) frame=20 feedback={proxy}\b"
        require(not re.search(result, trace), "Pending frame was published as a terminal result")
        disposed = rf"\[wayland\] disposed frame=20 feedback={proxy} generation={request[1]}\b"
        require(re.search(
            r"SDL event retiring feedback: Hidden.*?" + disposed +
            r".*?surface transition; further correlation suspended.*?"
            r"\[wayland\] totals [^\n]*pending_disposed=1\b", hidden, re.S),
            "The exact pending frame was not disposed during hide before suspension completed")
        print(f"Verified frame 20 feedback={proxy} disposed locally with no terminal publication")
    role = re.search(role_pattern, after)
    require(role is not None and re.search(
        rf"-> xdg_surface#{role[1]}\.ack_configure\(\d+\)", after[role.end():].split("[test-wayland] replacement frame=", 1)[0]),
        "Show did not install and configure a fresh XDG role")
    shown = "[test-wayland] SDL Shown kept feedback retired"
    require(after.count(shown) == 1 and after.index(shown) > role.end(),
            "SDL Shown was not observed with timing still retired")
    retired_tail = transition if require_pending else transition.split(
        "[wayland] feedback retired for this playback", 1)[1]
    require(not re.search(r"wp_presentation#\d+\.feedback\(|"
                          r"\[wayland\] (?:requested|presented|discarded) frame=", retired_tail),
            "Feedback requested or published after retirement")
    token = re.compile(
        rf"(?P<readback>\[test-wayland\] replacement frame=(?P<frame>\d+) changed=(?P<changed>[01]))"
        rf"|(?P<attach>-> wl_surface#{surface}\.attach\((?P<buffer>[^,]+),)"
        rf"|(?P<commit>-> wl_surface#{surface}\.commit\(\))"
        rf"|(?P<destroy>-> wl_surface#{surface}\.destroy\(\))")
    require(f"-> wl_surface#{surface}.destroy()" not in hidden, "Hidden wl_surface was destroyed")
    pending = None
    frames = []
    changes = 0
    attached = False
    destroyed = False
    for match in token.finditer(after):
        if match["readback"]:
            require(pending is None and not destroyed, "Frame outside the remapped surface lifetime")
            pending = int(match["frame"])
            changes += int(match["changed"])
            attached = False
        elif match["attach"]:
            attached = match["buffer"].startswith("wl_buffer#")
        elif match["commit"] and pending is not None:
            require(attached, "Remapped frame committed without a buffer")
            frames.append(pending)
            pending = None
        elif match["destroy"]:
            require(frames == list(range(21, 61)), "wl_surface destroyed before all remapped output")
            destroyed = True
    require(destroyed and pending is None and changes >= 2, "Missing remapped motion or teardown")
    print(f"Verified Hidden retirement, Shown stayed retired, XDG role remap on wl_surface#{surface}, "
          f"{len(frames)} numbered remapped buffer commits and {changes} changed readbacks")


if __name__ == "__main__":
    modes = ("--require-resize", "--require-replacement", "--report-cadence", "--require-visibility", "--require-pending-hide")
    if len(sys.argv) not in (2, 3) or (len(sys.argv) == 3 and sys.argv[2] not in modes):
        raise SystemExit("Usage: check-wayland-feedback-trace.py COMBINED-TRACE [--require-resize | --require-replacement | --report-cadence | --require-visibility | --require-pending-hide]")
    lines = Path(sys.argv[1]).read_text().splitlines()
    if sys.argv[2:] == ["--require-pending-hide"]:
        verify_visibility(lines, require_pending=True)
    verify(lines, require_resize=sys.argv[2:] == ["--require-resize"],
           require_replacement=sys.argv[2:] == ["--require-replacement"],
           report_cadence=sys.argv[2:] == ["--report-cadence"])
    if sys.argv[2:] == ["--require-replacement"]:
        verify_replacement(lines)
    if sys.argv[2:] == ["--require-visibility"]:
        verify_visibility(lines)
