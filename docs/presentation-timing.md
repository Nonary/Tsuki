# Presentation timing for developers

The Windows `stream` and `demo-video` commands support two independent, opt-in contracts. Use either without the other. Neither changes ownership of the frame, the GPU context, the network connection, or the scheduling decision.

```powershell
moonlight-7.exe demo-video --stats-layout=tv.json --timing-feed=run01.jsonl --presentation=fullscreen,1,0 --vrr=1,8ms,9950,120,500,1
```

**In-game display (`stats-layout/1`).** Start with [the TV example](../examples/timing/tv.json). Choose 1–5 distinct entries from `stream_stats`, `compact_vrr`, `capture_latency_estimate`, `capture_latency`, `vrr_policy`, `frametime_graph`, `cpu_submit_interval`, `cpu_prepare`, `independent_flip_interval`, `flip_minus_target`, `buffer_busy_skips`. The default (`stream_stats`, `compact_vrr`, `capture_latency_estimate`) follows the Windows Moonlight Qt **HostPC `4c64ebf9`** compact overlay, not ClientPC's `89a953e2` panel. To see the previously displayed detailed interval, input coverage and capture data, request `vrr_policy` and `capture_latency` explicitly. `frametime_graph` adds the graph above the text, as in Moonlight; all text entries retain their declared order. `scale_percent` is 75–175 relative to the reference overlay size, clamped to fit the output. Unknown keys, metric IDs, duplicate rows and layouts over 4 KiB are rejected. A layout enables stats at startup; Ctrl+Alt+Shift+S still toggles visibility. The presenter draws into the video target (no overlay HWND). No executable plugin or repository approval is needed for a local layout file.

**External tools (`presentation-timing/1`).** `--timing-feed=NEW-FILE` creates a JSON Lines file. Tail it live, use [the Python reader](../examples/timing/read.py), or deserialize into Rust's `moonlight_7::timing_feed::TimingSnapshot`. Check `contract` and tolerate additive fields and unknown presenter strings. The Windows presenter supplies the observations even when the HUD is hidden. Its snapshot calculation is shared with the in-game panel. The feed runs at up to 4 Hz, uses a bounded nonblocking queue, drops snapshots under pressure, and stops writing at 64 MiB. It never overwrites an existing file. No pixels, app titles, host addresses or input are included.

| Field | Meaning |
|---|---|
| `epoch`, `observed_us` | Reset generation and monotonic snapshot timestamp; compare only within one session and epoch. |
| `presenter` | `composition-timed`, `dxgi-guarded`, `dxgi-standard` (VRR off), or `dxgi-fallback` (requested, not eligible). Not a claim about panel state. |
| `stream_fps`, `output_mode_hz` | Requested stream rate and nominal Windows display mode. Neither is an instantaneous measured rate. |
| `cpu_submit_interval`, `cpu_prepare` | Interval between accepted Present call boundaries; CPU time preparing the render (including flush on composition), excluding any deadline wait. Not GPU completion. |
| `independent_flip_interval`, `flip_minus_target` | Interval between matched Windows display observations; signed difference between an observation and **its own** SetTargetTime. For fixed ULLM that time starts eligibility, about one third of a refresh before the intended flip. Use `fixed_refresh.flip_minus_refresh` to check deadlines. Missing OS records can widen an interval. |
| `flip_age_us`, `buffer_busy_skips` | Age of last matched independent flip, null if none; number of composition buffer-starvation skips in this epoch. Not a network-drop count. |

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
with `M7_FIXED_BUFFER_TIME` for millisecond profiles.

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

Core VRR 1.9.0 exports `m7_vrr_playout_v6`. Without a timed slot callback,
the presenter uses this clock with at least five swapchain images and a
buffer allowance above 25 ms. The viewer still
supports v4, v5 and smaller surfaces. Legacy frame-based inputs accept
0.25–6 frames on Linux and 0.25–4 on Windows. Older providers may still
apply their original frame-based limits.

Core VRR 1.9.1 adds `m7_vrr_playout_v6_smooth` for **Smooth VRR timing**.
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

### Deck GPU timing

At 3840×2160 or higher and 100 FPS or above, the 10-bit 4:4:4 PyroWave
viewer requests a stable GPU performance level on AMD device 1002:1435.
The request can increase power use and fan speed. It applies only when the
driver reports automatic mode and ends when the viewer closes.
Set `SOOKI_DECK_GPU_HOLD=0` at launch to opt out.

For an offscreen hardware comparison, run `test_present clip.bin 580` with
`SOOKI_BENCH_116=1 SOOKI_BENCH_MOTION=1 SOOKI_PYRO_ASYNC_COMPUTE=1`.
Compare hold values 0 and 1 on the same two alternating 4K pictures.
This measures GPU service time without the compositor, host or network.

### Headless Deck replay

For the preset comparison, build the same replay executable as
`scripts/replay-stalls.sh` and pass each contiguous input segment with
its adjacent `.env` and `.cost` files. Python requires NumPy.

```bash
scratch=$(mktemp -d)
cmake -S client/native/core-vrr -B "$scratch/plugin" -DCMAKE_BUILD_TYPE=Release
cmake --build "$scratch/plugin" -j6
cc -std=c11 -O2 -c client/native/tests/fifo_replay.c -o "$scratch/clock.o"
rustc --edition 2024 -O -C link-arg="$scratch/clock.o" scripts/replay-stalls.rs -o "$scratch/replay"
python3 scripts/replay-presets.py "$scratch/replay" "$scratch/plugin/core.vrr.so" \
  output/timed-slot-replay/full{0,1}.time
```

The CSV reports pooled nearest-rank P95 as `p95_us`. The `limit_met`
column compares that percentile with the allowance. `over_limit` counts
individual overruns. `over_p95_5s` counts the full five-second windows
above budget out of `windows_5s`, evaluated at each matched original
with at least 32 pairs. These independent replay measurements include
queue changes and can differ from the live estimate.

The paired run uses `--immediate` to remove original holds and header
lookahead. It replays the same packets, costs, noise seed, repair setting
and one-pending gate. Compare flip timestamps for the same original in
each run. Report unpaired originals separately. Percentages pool eligible
time including startup. Rolling attainment counts only samples with a
complete preset window within one segment.

Run from the repository root. Generate a packet timeline from a complete
FSR trace or use an existing `.time` file. The replay uses virtual time and
requires no running viewer, display or GPU.

```bash
python3 scripts/fsr-timeline.py fsr.log.gz --stall-timeline /tmp/game.time
bash scripts/replay-stalls.sh --goals=9900,9950,9995 --jitter /tmp/game.time
```

To include the actual provider's rolling score, pass a matching Linux build.
The host and frame repair code always come from the current working tree.

```bash
cmake -S client/native/core-vrr -B build/core-vrr
cmake --build build/core-vrr
bash scripts/replay-stalls.sh --goals=9900,9950,9995 --jitter \
  --provider=./build/core-vrr/core.vrr.so /tmp/game.time
python3 scripts/test-replay-stalls.py ./build/core-vrr/core.vrr.so
```

Use `--provider=.../core.vrr.so --pending=1` with a current provider
to exercise timed slots at every depth. Use `--buffer-ms=4,8,16` to test
the launcher budgets or `--buffer=1000` for a legacy one-frame profile. The three-pending replay uses
the legacy FIFO scheduler and requires more than 2,900 thousandths.
The sweep defaults to four frames. `--buffer=4000,5500,6000` runs four,
five and a half, and six frames. Use `--jitter=0,1,2,3` to repeat each
setting across four seeds.
The model uses a 116 FPS stream and 120 Hz panel. The defaults are
`--tolerance=500` (250–2000 µs in 50 µs steps) and `--window=120`
(10–300 seconds). The rolling CSV column names include the selected
duration. With v6 the replay checks the viewer's final HUD miss count and
denominator against independently counted simulated scanouts.
Each goal starts from an empty clock with identical
packet and workload inputs. Default
original service is 5 ms. Use `--busy` for varying service or `--costs=FILE`
for one service duration in µs per input packet, including the 1 ms draw.
For a complete original-only trace, estimate service as GPU completion
minus the later of decode submission and the previous GPU completion.
`--jitter=SEED` samples the central LG phase distribution deterministically.
`--jitter` uses seed zero. The display model takes the latest of the
previous flip plus 8,333 µs, the request minus 1,431 µs with optional
jitter, and GPU readiness or submission plus 5,300 µs. Actual compositor
stalls, GPU contention and dropped inputs can differ.

Use `--pending=1` for the current Ultra Low Latency presentation gate.
The default `--pending=3` reproduces the older recording setup for paired
comparisons. Callback lag includes time spent waiting for the client to
poll. Reusing the lag from a different queue depth can artificially stall
the worker. Check first-packet age and queue growth before interpreting
the score. A run with unbounded backlog cannot predict live latency.

For a complete, lossless 116 FPS recording from the 120 Hz LG with repair
disabled, export the measured environment too. Use a fresh output prefix.

```bash
python3 scripts/fsr-timeline.py original.log.gz --hz 120 --deck-profile /tmp/lg
bash scripts/replay-stalls.sh --buffer=4000 --goals=9900,9950,9995 --jitter=0 \
  --provider=./build/core-vrr/core.vrr.so --costs=/tmp/lg.cost \
  --environment=/tmp/lg.env /tmp/lg.time
```

The three files hold packet times, unqueued GPU service and the measured
CPU delays, compositor phase and callback lag respectively. The exporter
measures pre-decode delay from the later of packet assembly and the
previous submission. Replay already serializes that worker. A dash in the
phase column uses the modeled phase when GPU work or the previous refresh
could have determined the recorded flip. An optional fifth column gives
the measured wait in microseconds from the later of GPU readiness and
submission to flip when the original request missed its nominal slot.
Replay uses this as a readiness floor in place of 5,300 µs. This assumes
the wait follows readiness under a changed deadline. Compare against
earlier four-column exports to measure sensitivity. Projections have no matched
measurement. Run each variant with the same seeds. Never feed the original
flip or the original repair decision into the playback clock.

Compare each goal at the same ceiling, then sweep ceilings at a fixed goal.
For example, to find the lowest setting that covers a recording in both
repair modes, compare the worst `pacing_pct` over the same seeds and check
the latency on originals. Use the following command with the three
exported files.

```bash
bash scripts/replay-stalls.sh --goals=9950 --jitter=0,1,2,3 \
  --buffer=4000,4250,4500,4750,5000,5250,5500,5750,6000 \
  --provider=./build/core-vrr/core.vrr.so --costs=/tmp/lg.cost \
  --environment=/tmp/lg.env /tmp/lg.time > /tmp/lg-sweep.csv
```

For a paired Smooth comparison with Core VRR 1.9.1, repeat the command
with `--no-smooth` and a separate output file. The default enables Smooth.
Keep the input, service costs, environment, buffer and seeds identical.

- `gate_forced_misses` gives a lower bound for repair-off runs with
  one pending presentation. Assume every eligible step uses its largest
  passing interval. Propagate the callback, worker handoff, GPU costs
  and readiness floor. Each conflict forces at least one miss. Restart
  at the conflict or a break in the reference so witnesses are disjoint.
  The bound assumes the replay's work, callback delays, display lead
  and eligible steps. It cannot rule out a different live workload.
- `pacing_pct`, `pacing_misses` and `pacing_pairs` cover all simulated
  flip intervals with an intended motion step. The percentage weights severity.
  The counts give raw tolerance exceedances and eligible intervals. `pacing_window_*` covers the selected history at the final flip.
- `motion_accuracy_*` and `motion_window_*` report binary tolerance passes
  over the run and final window. Event field `intended_us` is zero for an
  unpaired motion interval. Use the matching provider for cadence adjustments.
- `added_p50_us` and `added_p95_us` compare each original against immediate
  presentation with identical submission, GPU completion, display lead and
  refresh floor. Projections occupy both timelines. These estimates exclude
  changes in workload and time spent waiting before submission.
- `raw_pct` measures changes in adjacent flip gaps without a source reference. `exact_120s` counts comparisons where the trailing
  raw score rounds to the requested goal, including warmup. `met_120s`
  counts comparisons meeting or exceeding the goal before rounding.
  `last_120s_pct` covers just the last window with its own miss count and
  denominator.
- `provider_quality_pct` is the original-only provider score and `provider_evaluated_us`
  is its measured duration. `provider_pct` reports the binary pass rate
  from the counts at the last matched callback.
  Check `provider_eligible`, `provider_excluded` and `provider_display`
  (1 for matched simulated flips, 0 for handoffs). `provider_exact` counts
  original display updates with the binary pass rate rounded to the goal. Provider fields are empty
  without the plugin or a score denominator.
- `p50_us` and `p95_us` measure first packet to modeled flip on originals.
  `age_p50_us` and `age_max_us` describe the controller's working reserve.
  Check holds over 20 ms, worst interval, superseded originals and
  `stale_25ms` (admission risk with a newer packet ready). The model retains
  these inputs instead of silently skipping difficult comparisons.
- `before_header` counts projections committed before seeing the next
  timestamp. `short_return` counts those leaving less than a refresh to
  that sample and `overshot` counts those reaching or crossing it.
  With one input file, add `--events` to inspect each modeled flip instead
  of the summaries. Times are in µs and pressure is in ten-thousandths
  of a hitch. A jitter seed of −1 means no added jitter.
  Omitting `--goals` keeps the earlier single-run motion replay.

### When the raw jitter target cannot fit

The following offline check keeps the modeled GPU completions and
submissions fixed. It considers every original in order with repair off.
Repair can change the number of flips, so the check skips that arm.

```bash
bash scripts/replay-stalls.sh --events --goals=9950 --buffer=4000,5500,6000 \
  --jitter=0 --costs=/tmp/lg.cost --environment=/tmp/lg.env /tmp/lg.time \
  | python3 scripts/replay-budget.py
```

`smooth_ready_misses` counts failed triples where all three requested
times were achievable given GPU and submission lead at nominal phase,
and the two requested gaps differed by at most 500 µs.
`cleared_at_nominal_phase` counts how many of those misses disappear
when replacing only the three offsets with −1,431 µs, retaining the
real preceding simulated flip and the refresh floor. This diagnostic
isolates sensitivity to offset variation. It cannot identify the
hardware or compositor component responsible.

An ideal planner may choose any flip between the earliest possible
scanout and the packet-age ceiling. Both endpoints respect the previous
refresh and readiness. If an observed flip is even later, allow it too
and count the extension. For consecutive runs of `m` and `q` intervals
without a hitch, the two mean intervals can differ by at most
`500 × (m + q) / 2` µs. This follows by averaging the 500 µs bound over
all pairs of intervals across the two runs.

If even the most favorable timestamps violate this inequality, that span
requires at least one miss. The checker counts disjoint comparisons only.
When `forced_at_least` exceeds `allowed_misses`, even advance knowledge of
the packets cannot reach the goal **with those fixed work times**.
Otherwise the test is inconclusive. `upper_pct` is an optimistic bound.
Changing the GPU schedule, skipping frames, or inserting projections
changes the problem.

### Provider comparison

To compare two local plugin builds on identical inputs, run
`scripts/replay-vrr-tolerance.sh BEFORE.so AFTER.so [frames.csv ...]`.
`flip_pct` is recomputed across the full modeled run, before exclusions.
`reported_pct` and `evaluated_us` come from the provider's pacing snapshot.
`score_source` identifies the measurement clock. `eligible`,
`preventable`, `unavoidable` and the matched/accepted counts cover the
measurement window before the clean tail.
These columns are blank for providers without the count API. Recorded inputs
replay network timestamps and service costs for Low Latency, Balanced,
Smooth and a narrower tolerance.

When scheduled VRR has fresh independent flips,
**Submit to flip (median)** shows the measured time from Present entry to
the matching Windows flip for the last 120 submissions, limited to two
seconds. The row omits this measurement after 250 ms without a fresh flip.
The capture latency row includes earlier stages and uses a five-second window.

For scheduled VRR, `frames.csv` leaves `fixed_mode` empty. Use nonzero
`display_us` and `observed_us` for matched flips. Compare `display_us` with
the same frame's `target_us` to identify early or late presentation. For
intervals, use consecutive frame IDs with matched flips in the same epoch.

- `vrr_policy` is null before a decision and off the adaptive and scheduled fixed-refresh paths. On scheduled fixed refresh it reports standing whole-refresh lead, not a VRR goal or physical queue depth. `applied_us` is the input delay used for the target, not a latency measurement. `requested_us`, `cap_us`, `target_us` (learned input target), and `extra_us` (scheduled smoothing/recovery) are distinct. `samples` counts retained qualified inputs; `evidence_valid` qualifies the learned target. The applied buffer and extra delay, not the cap and target, make up the planned total.
- `coverage_frames`, `coverage_misses`, `coverage_window_us` are the controller's actual outcomes over its trailing history. Compute coverage only with a nonzero denominator. Divide `quality_ppm` by 10,000 for the [pacing percentage](#score-accounting) when `evaluated_us` is nonzero, compared against `goal_ppm`. Read recent display hitch statistics (`present_hitches`, `worst_added_us`) only with `present_intervals > 0`.
- `stream_stats` is null until a completed sampling interval exists. Counts are per `duration_us`; `live=0` denotes a local fixture, not an observed network connection. `missing` counts gaps in received stream frame numbers, not missing RTP packets. `decode_us` and `decode_queue_us` use `decode_samples`; `render_us` and `after_output_us` use accepted `rendered` frames. Host processing min/max/sum use tenths of a millisecond with `host_frames`; `rtt_ms=0` and `smooth_valid=0` mean unavailable.
- `graph_frames` exposes the latest **64** submitted-frame records from the same bounded history used by the 240-frame in-game graph. Snapshots overlap so late display feedback can update earlier frames. Join by session, epoch and `frame`; do not interpolate gaps. Zero interval means unavailable. `display_kind` is 0 (no interval), 1 (display events), or 2 (matched DXGI refresh references, **not** an independent flip). `valid` bits 1, 2, 4, 8 qualify the signed network, decode-ready, producer offsets and learned `target_us` respectively. Offsets are relative to the retimed cadence slot; compare net producer need with `buffer_us`; tolerance is already credited. `extra_us` is separate. External consumers should tolerate older snapshots without these objects.

### Offline next-frame prediction (Windows VRR traces)

This offline experiment answers a diagnostic question:
*when frame N comes out of the decoder, how late might frame N+1 finish
arriving, and when might its decoded output be ready?* It issues two upper
(p95) timing forecasts, not a buffer setting. It does not adjust the queue,
request a new host FPS, or run inference in the viewer.

1. In a Windows build with the extended recorder, enable VRR and **Diagnostics →
   Trace presentation frames for debugging**. Reconnect and play, disconnect, then
   **Export latest recording (ZIP)**. Extract each `frames.csv` to a separate
   directory. CLI alternative: add `--trace-dir=<absolute directory>` to a
   Windows VRR stream. A timing-feed JSONL or an older CSV lacks the required
   producer timestamps; the local demo has no genuine network arrivals.
2. Record separate training and held-out sessions at the same negotiated FPS.
   Include stable delivery, bursty Wi-Fi and decoder load in **both** sets;
   report each held-out session separately. Do not randomly split adjacent
   frames or use copies of the same session in both sets. Keep the host scene,
   display mode, decoder, pacing settings and network condition with each
   capture. No uploads, Python packages or GPU are needed for analysis.
3. For example, with 116 FPS recordings:

   ```sh
   python3 examples/timing/forecast_vrr.py --fps 116 \
     --train wired-train/frames.csv wifi-train/frames.csv \
     --test wired-test/frames.csv wifi-test/frames.csv --save-model fit.json
   ```

All four methods score the **same eligible next frames**: nominal cadence
(no prediction of jitter), rolling empirical p95, a scalar Kalman estimate
with an empirical upper tail, and a small conditional linear p95 model.
Only the last method fits coefficients on training sessions; those coefficients
are frozen for testing. All methods can use completed history within the test
session. The optional JSON records the fitted weights; it is not a viewer
configuration. The nominal forecast is a baseline, **not** a simulation of
Moonlight's production controller.

`receive_us` (first receive), `reassembled_us`, `decode_submit_us` and
`decoded_us` (client observation of decoded output, not GPU completion) are
local timestamps attached to the decoded picture. Previous assembly/output
intervals, assembly span, pre-decode wait, time to decoded output and the
previous packet-loss indicator are inputs. The forecast targets are the next
reassembly and output intervals; the next frame's RTP, plan, submission and
present outcome are **not** inputs. An earlier pacing wait can still affect
later decoder availability. This is an observable pipeline, not an isolated
measurement of network delay or GPU contention.

Read the excluded counts too. Missing/invalid producer stamps, discontinuous
frame IDs, sequence gaps and presenter epochs break history. Each segment has
a 16-interval warm-up. Frames whose first receive was already observed by the
previous decoder output are not scored: this tests **advance notice**, not
prediction halfway through assembly. The score doesn't cover lost pictures
that never made decoder output; a trace with many excluded frames says little
about those periods.

- **p95 loss (µs)** is mean quantile (pinball) loss, not p95 absolute error.
  An actual event 100 µs later than forecast costs 95 µs; 100 µs earlier costs
  5 µs. Lower is better when comparing the same endpoint on the same frames.
- **Coverage** is the fraction at or before the forecast. Compare with 95%;
  100% can simply mean the forecaster is always too pessimistic.
- **Offset vs nominal** is the signed average adjustment to the predicted
  timestamp, not a delay applied to a frame.

At 116 FPS / 120 Hz the nominal interval difference is only **287 µs**. That
is not a standing buffer budget or a measured flip deadline. Before giving a
model any control, replay a *bounded* timing recommendation against the current
scheduler on identical producer traces. Check added latency, cadence error,
drops and queue occupancy separately, including on clean LAN. Then verify
on hardware with matched display events: neither a good producer forecast nor
a modeled deadline hit proves a reduction in visible stutter.

### Capture-to-present latency (Windows, additive in version 1)

`capture_latency` is a detailed HUD row and an optional feed object. A compatible
live host supplies a per-picture monotonic capture-start timestamp. The pinned
common-c transport negotiates this extension and estimates the offset from
encrypted clock probes. `MOONLIGHT_CAPTURE_TIMING=0` opts out. Fixtures, a
missing capture start, or an unsupported host cannot generate a latency sample.
RTP dates, host processing latency and half-RTT are not substitutes.

Read `endpoint` before interpreting `median_us` and `p95_us`:

- `display_event`: capture to the platform-reported display event. Windows
  must match the independent flip's surface, output and present ID to this
  particular accepted frame. Not input-to-photon latency.
- `dxgi_refresh_estimate`: ordinary fixed-refresh DXGI with V-Sync. Match
  the accepted frame by `PresentCount`, then estimate its display refresh as
  `SyncQPCTime + (PresentRefreshCount - SyncRefreshCount) / refresh_hz` (with
  times in seconds). This adds the estimated post-submit wait **per frame**
  before computing the median and p95. The offset uses the nominal output
  refresh and wrap-aware counters. Invalid, stale, or pre-submit projections
  are discarded. This isn't an independent flip: it can include time blocked
  inside Present, GPU work, and compositor or V-Sync wait.
- `dxgi_present_window`: ordinary DXGI with V-Sync **off** (including tearing), or guarded adaptive DXGI where fixed-refresh projection is inappropriate.
  After Windows reports a matching `PresentCount`, the OS presentation for
  that image lies between entry to its accepted `Present` and the poll that
  obtained that report. The timing feed gives the median / p95 of the
  per-frame midpoints. Its uncertainty includes clock uncertainty, timestamp
  quantization and the largest applicable half-window in the samples. Slow
  feedback widens the
  interval; polls more than 100 ms after submission are not used. Missing or
  skipped IDs are not inferred. No refresh period is added: a vblank reference
  can predate the submit or fall on either side of a mid-scan flip. The midpoint
  is not a measured flip, a tear-line location, or the time a pixel lit up.
- `submit_estimate`: capture to entry into the accepted Present call. Used when
  no matched display event or DXGI estimate is fresh (two seconds); this is
  **not scanout**. A scheduled target alone never counts as a display timestamp.
- `null` (or field absent in an older build): no qualifying result. An invalid
  clock, generation change, or presenter reset clears the old history.

The window covers five seconds of eligible unique captures. `eligible` counts
accepted, timestamped frames. With `display_event`, `dxgi_refresh_estimate` or `dxgi_present_window`,
`displayed` counts frames with that kind of match, and the percentiles are over
that subset only. Submit and display samples are never pooled. `uncertainty_us`
includes host/client clock correlation and timestamp quantization. For an OS-reported
flip that is the reported event time, not a measurement of the panel. For DXGI
we also bound the estimate by the matched frame's Present-entry / observation
interval: the larger distance from the projected refresh to either edge, or
the half-width when using a midpoint. The timing feed reports the largest
of those bounds in the percentile window. The HUD instead summarizes the
matched-frame intervals as described below. Older providers may only report
quantization for synchronized projections; the HUD shows N/A in that case.
Reconnect after changing output refresh to use the new mode.
The aggregation follows Moonlight Qt `b7557cb8`; `scripts/test-pacing-adapter.sh`
checks the quantiles, coverage, clock invalidation and decoder reordering.

### Which Moonlight did we port?

The compact and detailed Windows overlays use one layout across presenters:
**Capture-to-…: median / p95 / ± ms**. The endpoint label tells you whether the
numbers are tracked or estimated:

- **Capture-to-Render** uses OS-reported independent flip timestamps matched to
  individual frames. The ± is clock and timestamp uncertainty, not a
  measurement of panel response.
- **Capture-to-Present** uses DXGI feedback when there are no tracked flips. For
  each matched frame, the earliest possible OS presentation is entry to its
  accepted Present and the latest is the poll that reported that frame. After
  allowing for capture clock uncertainty, the provider takes percentiles of
  the lower and upper bounds over the same set of frames. For **fixed V-Sync**
  the HUD shows the median and p95 of the matched refresh projections, just
  like the timing feed. When the OS reports a frame shortly after its refresh,
  taking the midpoint between Present entry and that poll would erase about
  half of the post-submit wait. For **window-only** DXGI (V-Sync off or guarded
  adaptive), there is no such projection: the HUD uses the center of each
  percentile's bounds. In both cases ± covers the distance from the displayed
  **median** to the farther median bound, rounded outward to 0.1 ms. It is not
  an extra delay or a measurement of when a pixel lit up. A lower DXGI estimate
  alone is not evidence that DXGI was faster. Older providers without bounds show N/A.
- **Capture-to-Submit** is the fallback when no fresh present feedback exists.
  It ends at CPU submission. In fixed V-Sync the compact row waits for
  matched display feedback instead, so a shorter submission time cannot
  masquerade as a latency improvement. The detailed row retains the fallback.

The detailed layout also counts matched frames and names the timing source. The
HUD formatting does not change the timing feed's measured values or scheduling.

When a host has no mapped capture clock but supplies per-picture processing
latency, the HUD estimates each picture's capture start from its first packet's
arrival minus its host processing time and half the control RTT. The endpoint
label still describes how the frame's end was timed, including Render for a
matched OS flip. The model cannot bound one-way network error, so the row shows
**±N/A** and the detailed view identifies the modeled capture. With insufficient
samples the row shows **N/A**. Modeled readings never populate the clock-mapped
`capture_latency` feed. None of these times measures light from the panel.

F3 adds the graph's handoff hitch markers, pacing score and recent display timing issues. On Windows the HUD is composited into the video target; GDI, not SDL_ttf, rasterizes ModeSeven.

The original Qt worker remains available for fixed refresh and historical
replay tests. It does not make adaptive playback decisions.

`stream_stats.received_mbps` uses encoded picture bytes over the most recent ten completed 250-ms buckets. `received_bytes` is per stats window. `reassembly_us` uses `reassembly_samples`. `host_pacing_percent` requires `host_pacing_valid` and uses the selected VRR tolerance and history on the RTP clock (20 seconds with VRR disabled). It refreshes with the one-second stream stats. The older `smooth_percent` / `smooth_valid` variance metric is preserved for plugins.

### Fixed refresh with scheduled Windows Composition

Enable **Settings → Video → Ultra Low Latency** with **V-Sync** on,
then reconnect. When VRR is off or cannot be used, a qualified Windows
Composition output uses the fixed-refresh one-pending handoff automatically.
Neither Diagnostics nor Frame Pacing needs to be enabled. Ordinary DXGI does
not use this handoff, and VRR buffer settings do not apply to it.

During synchronized warm-up, Windows may compose several pictures before it
starts reporting independent flips. Once the newest accepted present is
confirmed (same surface, present ID, adapter and monitor source), the renderer
will not submit another picture until the previous one has its own display
event. A free texture is not that event. Keep at most one decoded picture
waiting locally. If the last flip was confirmed during decode and the waiting
picture is at least one stream interval older, use the newer picture. For
closely spaced decoder outputs, submit the waiting picture first and check
admission again. A closed gate keeps only the latest picture. Replacing a
picture counts as a pacing skip. After rendering, select the first refresh
at least 1 ms away using the physical mode period and the previous flip. Set eligibility
one third of a period inside that window. No standing buffer is requested and
no tearing flip is issued. The stream, scanout and producer stalls can still
cost time; a zero standing buffer is **not** zero latency.

After a long producer gap with no outstanding present, use one synchronized
ASAP picture rather than an old grid. If an outstanding ID cannot be confirmed
within 100 ms, **do not** open the gate on a timeout: discard the old manager,
log the loss, and requalify with synchronized ASAP presents on a fresh surface.
The one-pending bound only applies while qualified. The compact HUD and the
`fixed_one_pending_active` timing-feed field distinguish qualification from
active pacing. The field is absent outside this path.

### Measuring fixed V-Sync latency

The compact Windows HUD uses the single capture latency row described above.
The optional timing feed also measures decoder output and submission to the
matched flip or projected refresh. Those intervals use the client clock and
work without a host capture clock.

The `fixed_refresh` object in the timing feed is absent outside synchronized
fixed presentation. Its `mode` identifies `qualifying`, `ullm`,
`composition_control` or `dxgi_vsync`. Its `endpoint` identifies
`display_event` or `dxgi_refresh_estimate`. `period_us` is the mode-derived
refresh period, or null if unknown. `accepted` counts successful submissions
in the most recent 120 frame IDs and two seconds. `matched` is the usable
subset for both `decode_to_display` and `submit_to_display`. Warm-up is
excluded. Latency metrics are null without fresh matches.

For active ULLM the feed reports `late_refreshes`. The denominator
is `flip_minus_refresh.samples`, the matched frames with a nonzero intended
refresh. `late_refreshes` counts pictures at least half a period late, i.e.
nearest to a later refresh. Both fields are null when no frames qualify.
Synchronized ASAP frames have no planned deadline. A 116 FPS source on
120 Hz leaves four refreshes per second without a new picture even under ideal
delivery. A long interval alone does not indicate a missed deadline.

Enable **Diagnostics → Trace presentation frames for debugging** and reconnect,
or add `--trace-dir=ABSOLUTE-DIRECTORY` to `stream` or `demo-video`.
The exported `frames.csv` keeps submission order and appends the effective
`fixed_mode`, `period_us`, OS `present_id`, CPU `prepared_us` (after rendering),
`planned_refresh_us`, `display_us` and the feedback poll time `observed_us`.
`target_us` retains the eligibility timestamp for scheduled ULLM.
Only accepted and ID-matched fixed presentations have a display timestamp.
The recorder queues up to 64 rows without waiting for feedback. Missing,
reset, skipped and unresolved final frames retain zeros. Compare only within
one recording and epoch. Do not subtract percentiles across stages.

For a same-endpoint control, use **the same explicit FPS, display mode,
decoder, scene and pacing flags** in both runs. The CLI-only
`--fixed-composition-control` uses the provider's ordinary fixed slot planner
on the same Composition presenter without the one-pending gate. It requires
V-Sync on and VRR off and fails if Composition is unavailable. It is separate
from ordinary DXGI V-Sync. Run the following 4K60 comparison from the
Windows package directory.

```powershell
.\moonlight-7-ui-backend.exe demo-video --presentation=borderless,1,1 --vrr=0 --fixed-composition-control --trace-dir="$env:TEMP\control"
.\moonlight-7-ui-backend.exe demo-video --presentation=borderless,1,1 --vrr=0 --ultra-low-latency --trace-dir="$env:TEMP\ullm"
```

Run `python3 examples/timing/score_fixed.py control.zip ullm.zip` on exported
recordings or pass the individual `frames.csv` files from each session. The report separates
epochs, warm-up, skipped and unmatched pictures. It checks adjacent present
IDs for submissions before the previous confirmation, and separates actual
misses from scheduling past the next refresh due to the preparation margin.
Compare first-packet and decoder-output latency alongside coverage, skips
and the tail. The local demo lacks network arrivals and host timing.
Neither Windows timestamp measures panel response or input-to-photon latency.
