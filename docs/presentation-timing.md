# Presentation timing for developers

On Linux and Windows the built-in presenters support two independent, opt-in contracts for `stream` and `demo-video`. A separate application can use both through the [SDK runtime](../sdk/runtime/presentation-timing.md).

```sh
tsuki demo-video --stats-layout=examples/timing/tv.json --timing-feed=run01.jsonl
```

```powershell
tsuki.exe demo-video --stats-layout=tv.json --timing-feed=run01.jsonl --presentation=fullscreen,1,0 --vrr=1,8ms,9950,120,500,1
```

**In-game display (`stats-layout/1`).** Start with [the TV example](../examples/timing/tv.json). Choose 1–5 distinct entries from `stream_stats`, `compact_vrr`, `capture_latency_estimate`, `capture_latency`, `vrr_policy`, `frametime_graph`, `cpu_submit_interval`, `cpu_prepare`, `independent_flip_interval`, `flip_minus_target`, `buffer_busy_skips`. The default (`stream_stats`, `compact_vrr`, `capture_latency_estimate`) follows the Windows Moonlight Qt `4c64ebf9` compact overlay. To see the previously displayed detailed interval, input coverage and capture data, request `vrr_policy` and `capture_latency` explicitly. `frametime_graph` adds the graph above the text, as in Moonlight; all text entries retain their declared order. `scale_percent` is 75–175 relative to the reference overlay size, clamped to fit the output. Unknown keys, metric IDs, duplicate rows and layouts over 4 KiB are rejected. A layout enables stats at startup; Ctrl+Alt+Shift+S still toggles visibility. The presenter draws into the video target (no overlay HWND). No executable plugin or repository approval is needed for a local layout file.

When [Tsuki runs inside a managed stream](../ui/windows/README.md#tsuki-as-a-service), the network rows show the outer client’s connection. The host reports received FPS, unusable and repaired frames, round trip, frame receipt time, recoveries and keyframe requests once per second. After three seconds without a report, the viewer returns to local statistics. These reports cannot measure the outer client’s decode or display timing.

**External tools (`presentation-timing/1`).** `--timing-feed=NEW-FILE` creates a JSON Lines file. Tail it live, use [the Python reader](../examples/timing/read.py), or deserialize into Rust's `tsuki::timing_feed::TimingSnapshot`. Check `contract` and tolerate additive fields and unknown presenter strings. The built-in presenters supply observations even when the HUD is hidden. The feed and the in-game panel share the same snapshot calculation. The feed runs at up to 4 Hz, uses a bounded nonblocking queue, drops snapshots under pressure, and stops writing at 64 MiB. It never overwrites an existing file. No pixels, app titles, host addresses or input are included.

| Field | Meaning |
|---|---|
| `epoch`, `observed_us` | Reset generation and monotonic snapshot timestamp; compare only within one session and epoch. |
| `presenter` | Linux uses `sdl-software`, `sdl-opengl` or `pyrowave-vulkan`. Windows uses `composition-timed`, `dxgi-guarded`, `dxgi-standard` (VRR off) or `dxgi-fallback` (requested, ineligible). |
| `stream_fps`, `output_mode_hz` | Requested stream rate and nominal display mode. Neither is an instantaneous measured rate. |
| `cpu_submit_interval`, `cpu_prepare` | Interval between accepted Present call boundaries; CPU time preparing the render (including flush on composition), excluding any deadline wait. Not GPU completion. |
| `independent_flip_interval`, `flip_minus_target` | Interval between matched display observations and the signed difference between a display event and its own target. Linux requires hardware feedback for both frames of an interval. Windows uses SetTargetTime. For fixed ULLM that time starts eligibility, about one third of a refresh before the intended flip. Use `fixed_refresh.flip_minus_refresh` to check deadlines. Missing OS records can widen an interval. |
| `flip_age_us`, `buffer_busy_skips` | Age of last matched independent flip, null if none; number of Windows composition buffer-starvation skips in this epoch, zero on Linux. |

Each metric is `null` when unavailable, otherwise `{ "samples": n, "median_us": m, "p95_us": p }` over the most recent 120 observations no older than two seconds. Display metrics additionally require a matched flip less than 250 ms old. A DXGI refresh reference is not an independent flip. These are OS and CPU observations, not optical timing or input-to-photon latency. The API is read-only, not a native DLL ABI or permission for a downloaded plugin to replace the pacer.

### Policy, stream and graph fields (additive in version 1)

**VRR buffer** estimates the delay added beyond available headroom. A
reading of **0.00 ms** means the typical frame fits without an extra
wait. Low Latency and Balanced can therefore show the same latency.
The preset limits the available reserve. The graph and timing feed keep
the original coverage budget for diagnostics.

An earlier accepted deadline first removes any later scheduling phase;
if it cuts 3 ms into an 8 ms reserve, only 5 ms remains for coverage and
release feedback. It does not reduce the standing request for the next
frame. Neither a later submission nor a later slot increases input coverage.

During continuous scheduled playback, the recovery adjustment has two
limits. The combined reserve can move by at most one tolerance in either
direction when recovery can absorb that change. The planned interval
must also stay within one tolerance of the last accepted interval when
possible. The current nominal deadline already includes the host gap and
cadence correction. For example, with a steady previous buffer, a host
gap increase of 300 µs leaves 200 µs for growth at 500 µs tolerance.
A reversal counts against the prior interval too. The controller backs
off a proposed adjustment toward neutral without trying to reproduce
a host stall. Late readiness, minimum display spacing, queue limits,
external timing overrides and timeline resets can still force larger
changes. The HUD refreshes every 250 ms on Linux, so a single update
can include several steps.

### Interval-feedback playback

The ordinary Core VRR planner uses the vendored Moonlight Qt interval-feedback
controller (`VrrTimingController` + `IntervalBuffer`). The source clock unwraps
RTP at 90 kHz, tracks clock drift, and separates source cadence from network
delivery, decode readiness and display spacing. The profile allowance caps the
adaptive reserve. Fixed millisecond budgets stay constant as source cadence
changes. Legacy frame budgets follow the fitted source period. `MaskedReserve` releases
reserves that are fully masked by late delivery or the display floor.
On presenters without timed Vulkan feedback, Core VRR's `effective_plan`
reports the delay left after preparation, readiness and display spacing.

With repair enabled on Wayland, the older timed FIFO starts its hold at assembly. Where the
profile leaves room below the 25 ms first-packet limit, the scheduler adds
the fifth percentile of retired original GPU work and replaces submission
lead with the larger of submission lead and calibrated compositor lead.
The correction moves by at most a quarter of the tolerance per original.
It can increase latency.

### Adaptive playout on Wayland

On Wayland with Core VRR 1.9.6 or later, all timed Vulkan FIFO presets
use the same smoothed RTP slots and one pending presentation, with or
without frame repair. The renderer requests five swapchain images where
available and the scheduler works with as few as three. Until RTP locks,
the worker uses the provider's ordinary deadline.

The launcher presets use the same time budgets at every stream rate.
Each uses 500 µs tolerance. Linux uses a 120-second window for all three.
Windows uses 60, 120 and 300 seconds respectively.

| Preset | Smoothness target | Added delay budget |
|---|---:|---:|
| Low Latency | 99.00% | 4 ms |
| Balanced | 99.50% | 8 ms |
| Smooth | 99.95% | 16 ms |

Editing **Buffer allowance (ms)** selects **Custom** and keeps the current
target, history, tolerance and Smooth VRR timing setting. Reconnect to apply.
For example, increasing Low Latency to 7 ms on Linux with smoothing enabled
gives `--vrr=1,7ms,9900,120,500,1`. The launcher accepts 1–50 whole ms.
The independent queue and age limits can restrict how much can be used.

The launcher recognizes complete saved preset combinations, including the
earlier Linux 60/300-second windows, and maps them to these defaults. Other
saved frame budgets stay relative until the user edits the allowance.
Bare CLI numbers still mean thousandths of a source frame. The native
pacing API receives the equivalent value at the negotiated stream FPS
with `STREAMING_FIXED_BUFFER_TIME` for millisecond profiles.

At startup the worker estimates one refresh for GPU work, half a refresh
for presentation and up to two tolerances of the configured allowance.
It then matches each original's GPU completion and confirmed flip by ID.
Each trial accounts for submission, GPU readiness, the observed minimum
time from readiness to flip, early compositor phase, the previous flip
and the one-pending gate. The second-lowest service estimate in each
block of 32 matched originals sets the baseline for trial selection.
Growth requires fresh matched feedback, a measured smoothness deficit
and room under the P95 limit. Changes to the reserve share the
tolerance with source retiming. Projections count in the score and
occupy a slot without contributing an original GPU sample.

Timed slots also bound the reserve using the last five seconds of
matched originals. After 32 samples, take the 95th percentile of the
estimated unbuffered display offsets from the source slot and allow one
more refresh for a late picture. If the current offset exceeds that
bound, release it gradually even while an old miss keeps the longer
smoothness score below goal. Sustained increases in service time raise
the bound again. All presets retain their own latency and score limits.

The trace field `fifo_age` in this mode measures the offset from the
source slot, including ordinary service. Use the matched buffer estimate
for added latency. A slot can start several milliseconds after the first
packet. Using the same ceiling for both clocks can clip every request to
packet arrival plus a constant, reproducing arrival jitter on screen.

The packet safety limit is the smaller of 54 ms and 25 ms plus three and
a third refresh periods. Decode can start after the flip two pictures
back. To stay within the 25 ms ingress limit, the largest offset trial
uses at most 25 ms plus two refresh periods, also bounded by the packet
safety limit. Subtract two tolerances for callback and scheduling jitter
and round down to whole milliseconds. At 120 Hz and 500 µs tolerance
this allows a 40 ms slot offset and a 52.776 ms packet lifetime. Either
safety bound can limit growth before the desired score or P95 is reached.

The time from readiness to flip can change
during playback. A shorter measurement lowers the estimate immediately.
To raise it, the presenter checks the minimum over four complete blocks
of 32 matched originals. At least two flips in the latest block must be
late beyond tolerance after compositor phase correction and clear of
the refresh floor. The existing compositor lead cap still applies.
The HUD keeps the estimate used for each sample so a later change in
service time does not change the estimated cost of earlier holds.

#### Older providers

Core VRR 1.9.0 exports `streaming_vrr_playout_v6`. Without a timed slot callback,
the presenter uses this clock with at least five swapchain images and a
buffer allowance above 25 ms. The viewer still
supports v4, v5 and smaller surfaces. Legacy frame-based inputs accept
0.25–6 frames on Linux and 0.25–4 on Windows. Older providers may still
apply their original frame-based limits.

Core VRR 1.9.1 adds `streaming_vrr_playout_v6_smooth` for **Smooth VRR timing**.
The final deadline, previews and buffer trials all use the selected planner.
The standard planner retains its packet jitter filter. With Smooth enabled,
when both the preceding interval and the filtered source period exceed one
refresh period by more than twice the tolerance, the planner holds changes
smaller than one tenth of the tolerance. Larger changes can use three fifths
of the tolerance per step. GPU readiness and the packet age cap still apply.
Core VRR 1.9.5 also damps small deadline changes near refresh in Smooth
mode. For consecutive originals whose current and filtered source periods
are within two tolerances of the refresh floor, the next request gap is
`(phase + 30 × rate + 225 × previous gap) / 256`, rounded to microseconds.
Here `phase` is the time from the previous request anchor to the filtered
arrival plus the selected reserve. At constant cadence the unclipped
controller has a repeated pole at 15/16. This spreads corrections over
several frames so a late flip followed by a minimum refresh interval has
more room inside the tolerance. Backlogs of more than half a refresh,
projections and source discontinuities retain the faster recovery rules.

Core VRR 1.9.3 limits how long a late original can stretch subsequent
intervals. Near refresh, if the request is already half a refresh behind
and gradual recovery would add another half, resume the filtered rate.
After a pause spanning more than two refreshes, use the next
near-refresh RTP interval directly when the source rate has recovered.
The readiness and refresh floors still apply.

#### Added delay and score feedback

The Wayland timed FIFO presenter treats the profile as a limit on the
**95th percentile of estimated added delay** over five seconds. At both
116 and 157 FPS, Low Latency uses 4,000 µs. Individual holds can exceed
the allowance.

For each matched original the controller estimates immediate presentation
from assembly, GPU work, minimum compositor delay and the previous
immediate flip plus one refresh. For consecutive originals, GPU service
starts at the later of decode submission and the previous GPU completion.
This keeps work already queued on the GPU out of the current frame's
service estimate. On the legacy deep queue the controller uses the fastest
work from the current and four previous blocks of 32 originals so waiting
behind held frames does not inflate the baseline. Added delay ends at
the earlier of the deadline and confirmed flip. Projections and missing
GPU samples contribute no latency votes. The HUD shows the median of
these same estimates. The controller uses their P95.

On fast displays, the measured GPU-to-flip time plus the early phase
of timed requests can exceed the initial five-sixths-refresh estimate.
After four blocks and at least two late flips clear of the refresh
floor in the last block, use the measured minimum GPU-to-flip time
directly, capped at five sixths of a refresh. Convert to request time
separately. If a consecutive original arrived after the prior submit
and its decode did not overlap the prior GPU work, include its dispatch
time in this baseline. An original waiting behind the gate gets no such
credit.

When that correction applies and the recent P95–P5 readiness spread
exceeds the allowance, a single offset cannot cover the spread. Near
refresh, project the last matched unbuffered flip forward by one or two
refreshes. At 157 FPS on 165 Hz, each frame can recover only about
310 µs of a preceding delay. The scheduler can use that temporary room
while below both the score goal and the delay limit. It leaves one
tolerance for phase variation, respects the same source retiming limits,
and releases the extra room as the display catches up. The five-second
P95 readiness ceiling plus one refresh still limits persistent buffering.

The controller needs 32 latency samples and 32 comparisons to grow.
It uses the preset history for smoothness and the nearest rank for P95.
At most floor(N/20) holds can exceed the allowance. A second ordering
of the same samples estimates the working age that would use the budget.
As the age approaches that estimate, the controller probes remaining
P95 headroom gradually. At the P95 limit or the measured goal, growth
stops. Above the limit the controller eases back toward the estimated
budget. Old overshoots can persist until they leave the window.
Stale feedback suspends growth and a gap in matched originals requires
a new block of latency measurements.

With Ultra Low Latency the next picture can be prepared while the
previous presentation retires. Only fresh display feedback extends
admission for contiguous pictures, up to 25 ms. On the Vulkan timed
FIFO path, an independent compute queue can decode one fresh consecutive
PyroWave original while the presentation worker waits for a flip.
The viewer checks the queue at handoff and then polls input. If the
queue was empty, the viewer can wake as soon as the picture is assembled
or the previous flip frees the worker. The worker never waits for a new
packet. Shared graphics queues and frame repair skip this overlap.

Actual added latency can exceed the estimate when repair changes GPU
load, the previous display slot or which originals survive. Use paired
replay to check those effects.

The viewer runs timing-only versions of the same scheduler at 1 ms steps
inside the allowance. They share the observed arrivals, packet assembly,
published headers, GPU completions, display lead and refresh floor. A
confirmed projection keeps its displayed interval in every trial. The
next original resumes from that interval. An unknown GPU time costs the
same at every depth. No trial renders a frame or waits for a fence.
When neither readiness nor refresh explains a timing deviation, the
reserve model uses half the measured phase error. This is a heuristic
midway between assuming the error disappears and assuming it follows
every alternative request. The actual score, pressure, and replayed
display events always use the full timing variation.

- The trials guide reductions after the score reaches its goal.
  Prefer the shallowest qualifying trial, then the lowest loss fraction
  if none qualifies. Ties favor the shallower trial. The predicted
  scores cannot veto growth below the goal within the active bounds.
- Keep the startup reserve until there are 32 pairs of consecutive
  originals to support a reduction. During the first two seconds, require
  a clean block at every trial depth before reducing it. After a miss during the first five
  seconds, pause reductions until all depths have a clean 32-frame block
  or the five seconds expire. Release toward the shallowest qualifying
  trial when the measured score meets the goal.
- When measured playback meets the goal, release old burst protection
  if every trial and the display pass continuously for six misses' worth
  of comparisons (1,200 at 99.50%). A projection, missing GPU evidence
  or a feedback gap breaks the run. All older misses stay in the window.
- At 500 µs tolerance, the age moves up by at most 125 µs or down by
  25 µs per original. After 64 consecutive clean comparisons at every
  depth, release can reach 125 µs per original if the shallowest trial
  has zero misses in the window. The v5 pressure counter still informs cadence
  recovery.

The five-second log reports working age, measured misses, goal status,
estimated P95 delay, allowance and matched sample count. The simulator
holds observed GPU work and replacement decisions fixed within each
trial. Actual outcomes can differ if changing the delay changes the
queue, repair decisions or compositor timing. Compare measured scores
and latency on repeat runs.

On the legacy deep FIFO path, the worker can spend up to 5 ms of
existing slack waiting for the next packet header. It leaves a refresh
plus a third before the deadline. A filtered RTP rate, this header when
available, the prior display interval and receive phase guide the next
deadline. The controller usually spends only part of the tolerance on
planned interval changes. A late assembly or the age limit can force a
larger step. After 32 observations the recovery floor uses a moving average
of GPU service and bounded display lead. Time behind the previous GPU job
and interpolation work do not count as ordinary service.

Predictive FIFO distinguishes a replacement from a gap insertion.
For a replacement, the viewer checks that the previous draw could reach
its scheduled scan given estimated GPU completion and display lead.
While the packet is still assembling it can prepare motion vectors.
It defers the pixel pass so a real packet that wins the slot can start
decoding without waiting behind a speculative draw.

During silence the viewer can stage a private gap image. A header can
still veto it. The motion must cover the whole requested step or the
viewer waits for a timestamp. The usual limit is one and a half
refreshes. For the first insertion after two long source intervals
(at least 20 ms and two refreshes each, within a refresh of one another),
an on-time draw can support a midpoint instead. That step is limited to
half the preceding pair interval plus tolerance, capped at 20 ms.
After one prediction, the viewer waits for a timestamp before extending
motion if the preceding real draw took the full 25 ms packet-age budget
or a replacement already advanced more than a refresh beyond the last
known timestamp.

With a confirmed endpoint, the viewer checks how many steps remain
including the returning original. If repeating the proposed interval
for all those steps would exceed the remaining source time by more
than the tolerance, it skips that insertion.

### Score accounting

Host pacing, Smoothness and Smoothness 5s use M6 severity scoring.
Every valid interval contributes its actual duration. Only the error
outside tolerance costs time. At 500 µs tolerance, a 501 µs error on
a 10 ms intended step costs 0.01% of that interval's displayed time.
An error of 500 µs costs zero. Missing references contribute nothing.

```text
excess = max(0, abs(actual − intended) − tolerance)
lost time = actual × min(1, excess / intended)
smoothness = 100 × (1 − sum(lost time) / sum(actual))
```

**Host pacing** checks RTP intervals against the local source cadence
estimated from neighboring intervals. **Smoothness** checks playback
against the corresponding source interval including accepted smoothing
or repair. If the host produces 8, 8, 12 and 8 ms gaps and playback follows
them exactly, playback gets four passes. A client delay can stretch one
interval and compress the next. Both count if each exceeds tolerance.

Both use the selected VRR history. **Smoothness 5s** shows the most recent
five seconds of confirmed display intervals. During the first five seconds
the two timed FIFO scores agree. After that, older misses can affect only
the longer window. **Goal** applies to the full window using unrounded lost time.

Core VRR uses matched display times while feedback is complete and fresh.
Otherwise it uses a separate handoff history measuring the later of
submission and the scheduled slot. On timed FIFO the HUD and buffer use
confirmed flips including projections and their return to originals.
Stale feedback suspends scoring and growth. The controller compares
different buffer depths against the same motion steps. Repair compares
ordinary and assisted timing against their respective intended steps.

On Wayland timed Vulkan, **VRR buffer** shows estimated median added
delay over five seconds of matched originals. With one pending presentation,
holding a flip can delay the next submission and the start of a later
decode. Both timed-slot and deep FIFO controllers use assembly as the
starting point for the unbuffered estimate so those waits are visible.
Each sample retains its own calibration. Different GPU costs, compositor
timing and refresh spacing can still change capture-to-display latency
at the same estimated buffer depth. Missing or stale samples show **N/A**.

Older timed providers without the P95 controller compare two timelines
with the same observed submission and GPU completion times. Only one
honors the timed request. That fallback cannot measure delays that
occurred before submission.

The compact rows label the counts **Display misses** or **Handoff misses**.
Both Wayland paths show Smooth VRR status and packet-to-flip and
submit-to-flip medians over the same confirmed originals. Packet age
includes processing and queue time.
**Capture-to-Render** starts earlier, at host capture, and includes the wait
through the matching display event. The HUD labels a modeled start, estimated
flip or submit-only endpoint when applicable. Adding the plan to any of
these measurements would count time twice. The OS flip timestamp does
not include the panel's internal processing.

With timing tracing enabled, `fifo_age` and `smooth_vrr` identify the active
plan. On confirmed flips, `pacing_interval_us` records the intended spacing
used for **Smoothness 5s**. Zero marks an unpaired event. Older traces lack this
field and cannot reconstruct the exact smoothed reference.
`capture_client` is a synchronized capture time in client microseconds.
`scripts/fsr-timeline.py` derives `capture_to_flip_us` only for confirmed
originals with a valid capture and submission. Earlier traces lack this field.

The Linux PyroWave receiver records the encoded byte count and the host's
processing time before queue admission. Match `ingress` to the source sequence
and RTP timestamp. Vibeshine measures `host_processing_us` from capture to
frame header creation in 100 µs increments. `header_to_receive_us` includes
packetization, send pacing, transit and receiver scheduling. Small negative
values can come from clock uncertainty. Zero and saturated host fields are
excluded from this comparison.

The optional `video-pacing/1` callback `score` exposes the provider's
counts on originals. `failed` counts misses and `eligible` counts all valid
pairs. The legacy `unavoidable` field is zero. The timed FIFO presenter
publishes its own all-flip history in the viewer snapshot.
