# Fixed-refresh handoff: physical Windows display fixture

This standalone test does **not** install a viewer, select a host, change a profile, or add a playback switch. It presents a moving, high-contrast, full-height bar pattern on the primary physical output. Run from an unlocked Windows desktop; Esc stops the run. Requires a single matched 120 Hz display path, D3D11.1, Windows 11 Presentation Manager, an x64 MSVC developer shell, and an existing compatible Moonlight 7 Windows package. Keep display mode, OS/monitor VRR settings, and scene fixed. Do not run over RDP or while a viewer is active.

```powershell
# On the trace machine: write only relative readiness offsets and RTP ticks.
python prepare.py frames.csv offsets.tsv         # seconds 28–41; optional start and end
# On the physical Windows console, from this checkout:
.\run.ps1 -Offsets offsets.tsv -Package "$env:USERPROFILE\Network Share\Moonlight7" -Results test-output-new
python score.py (Get-ChildItem test-output-new\*.csv).FullName
```

## What is compared

* **stock**: the archived `core.vrr` 1.4.2 plugin's fixed-refresh ULLM scheduling with pacing and existing lead recovery enabled, `SetTargetTime`, five available presentation buffers, and matched independent-flip feedback. Five resources are not five pending presents. Reproducing the recorded stock arm requires that historical provider; current builds retire its recovery bit.
* **one**: same Composition surface, resources, workload and plugin warm-up. The fixture overrides the chosen slot: don't submit the next picture until a matched display event for the preceding ID has arrived. Target the first upcoming refresh with 1 ms admission margin, based on the last flip and physical output period. Hold at most one replaceable **unsubmitted** picture. The previously displayed picture isn't counted as pending. Missing confirmation of a pending ID stops the trial. After a >100 ms producer gap with **no** unconfirmed ID, the test discards the stale grid, sends one synchronized ASAP picture, and waits for that picture’s own flip before resuming. No timeout authorizes a second enqueue.
* **sync / blank / aim**: the same waitable DXGI flip-discard swapchain, maximum frame latency 1. `sync` uses `Present(1,0)`. `blank` opportunistically looks for a blank edge if already near the bottom of scanout. `aim` deliberately allows up to one refresh plus 450 µs to find the edge. The latter is a test of whether the timing maneuver can be executed, not a preferred playback policy. Both require a qualified physical output, foreground window, recent matched predecessor, completed GPU event query, and a fresh active→blank raster transition; otherwise use V-Sync. No intentional active-scan flip. Post-call blank samples describe the CPU call boundary, **not where a tear landed**.

Each arm warms up first, then aligns replay start to a display observation plus a known phase (1 or 5 ms). `score.py` trims to seconds 1–12 of the injected segment. No pictures, network traffic, capture clock, or decode are replayed; the original trace's CPU-submission gaps drive synthetic frame availability. All input ages include waiting on the **client** side; delaying submission cannot by itself improve this metric. The fixture polls frequently and renders simple SDR bars: this is not a power, thermal, HDR, decode-load, or optical test.

## Reading the measurements

Composition `display` is a matched `IIndependentFlipFramePresentStatistics::GetDisplayedTime()` for the content tag, adapter, output source, and present ID. DXGI `display` is a **refresh reference** reconstructed from `DXGI_FRAME_STATISTICS`, not the time or line at which an immediate swap visually took effect. `due_to_flip` is from the synthetic frame's availability to the corresponding OS timestamp, **not** capture-to-photon or input latency. Count long intervals (>12.5 ms) only across consecutive matched OS IDs; also report omitted inputs, unmatched submissions and total extra refreshes. `max_unconfirmed` uses feedback arrival; `peak_matched_pending` separately counts submitted pictures whose matched Composition display time was still in the future at a handoff. It is blank for DXGI or insufficient coverage. A screenshot or backbuffer checksum cannot establish tear visibility: use an observer or a suitably calibrated high-speed camera on the panel.
