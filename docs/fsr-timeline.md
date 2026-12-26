# Tsuki FSR timing capture

In Tsuki, enable **Settings → Diagnostics → Trace presentation frames for debugging** and reconnect. Keep FSR enabled to diagnose whole-frame replacements. The checkbox leaves playback settings unchanged. On Linux it passes the same `--trace-dir` option as Windows.

After disconnecting, choose **Export latest recording (ZIP)**. Extract the ZIP and use `fsr.log.gz` below. PyroWave Vulkan sessions include this compressed event stream alongside the standard `session.txt` and `frames.csv`. The detailed stream carries Wayland feedback and projections. The CSV records original submissions.

On the Deck the diagnostics folder is `~/.var/app/io.github.Nonary.Sooki/data/Moonlight7/Moonlight7/vrr-diagnostics/`. Frame records contain timing and frame metadata, without pixels, packet contents, pairing data or command lines.

Capture continues until teardown. No duration, frame count or file size limit applies. Files persist until removed. Monitor free space for long captures. The writer compresses asynchronously and flushes about once per second. The queue holds up to 16,384 pending records. A full queue drops trace records without waiting for disk. Check the footer and shutdown log for loss or write failures. Capture itself adds some CPU overhead.

## Analyze a completed session

```sh
python3 scripts/fsr-timeline.py fsr.log.gz --hz 120 --csv attempts.csv --packets packets.csv
```

Use one session per invocation. A clean footer gives the number of records before the footer and the number lost. A truncated gzip file can be inspected with `gzip -dc` to recover its readable prefix. An incomplete file cannot establish full coverage.

For a 20 ms capture-to-display target, run
`python3 scripts/fsr-timeline.py fsr.log.gz --capture-budget-us 20000 --pacing-window 120`.
The budget uses unretimed originals with a mapped capture clock and confirmed hardware
presentation feedback. It includes displayed originals with packet loss and counts
estimates whose capture uncertainty straddles the target. The endpoint is the OS
flip. Panel response and scanout to a particular pixel are outside the measurement.

The stage report uses one matched set with valid packet, assembly, decode, draw
and flip timestamps. Times from capture are cumulative. Decode and draw may
overlap. Missing GPU queries reduce stage coverage while the endpoint count
stays intact. Check pacing separately across all flips, including projections.

Use the actual display rate for `--hz` to count long source intervals separately from flip timing. The [v5 source gap check](fsr-core-slots.md#timed-fifo-v5) uses five previous intervals and the RTP distance between adjacent confirmed originals. A count includes intervals where the header was too late, the display queue was full or the GPU had insufficient time. The trace lacks per-frame HDR state. A missing original or broken sequence restarts the history.

A swap with a positive `gap_us` is an insertion. That field gives the entire original interval and `period` gives its first part. Displayed replacements exclude insertions. A confirmed fill requires feedback for the original on each side and the inserted picture associated with that pair. The report counts how often both parts met tolerance and how often unfilled pauses still passed the ordinary timing check. Neither measure evaluates pixel quality.

The report splits early and late intervals by projection type. `Matched motion misses` counts pairs outside tolerance against the requested motion step. When originals were retimed, `Original motion misses` compares the same measured intervals with available unmodified source steps. Each miss counts once. Neither count is the Core VRR pacing score. An opposite miss means the step into a generated image and the step back to an original both exceeded tolerance in opposite directions. A late anchor can shorten the first interval even when the projection met its absolute deadline. Check the preceding original's `flip_vs_target_us` along with the projection's `flip_vs_release_us`.

V6 records `motion_start` and `motion_cutoff` on the real picture that supplies the motion field. A swap attempt with `staged=1` uses that field. The measured estimates `motion_est` and `finish_est` cover search and shading. Compare prepared, queued and confirmed totals separately. A packet can arrive after search and still win the slot.

- Each presentation attempt has a unique `id`. A swap's `anchor` points to its last original. Its `step` counts projections from that pair. GPU samples normally arrive two decoder slots later and may finish out of order. Declined attempts have no present or flip.
- Displayed replacement share uses all confirmed original and swap flips. Further predictions count displayed swaps with `step > 1`. For each superseded picture with a matching `preceding_id` and sequence, the analyzer compares `assembled` with `gpu_deadline - render_est` when both estimates are available. This estimates how many originals could still have begun decoding. It cannot prove that they would have reached scanout on time.
- Packet records use the stream sequence and 90 kHz RTP timestamp. They include capacity and stale evictions, superseded pictures and decode decisions. Packet coverage begins with queued access units. It cannot account for packets that never arrived or pictures rejected before queuing.
- Times are client monotonic microseconds unless labeled otherwise. For originals, compare receive, assembly, decode call and queue, GPU decode, acquire, draw, policy plan, gate exit, release target and Vulkan call boundaries. For swaps compare the cutoff, decision, estimated GPU costs, predicted handoff and previous matched visible time plus the motion period.
- In the whole-frame viewer, `draw_to_plan_us` includes the input pass after queuing the draw. `gate_us` measures the following wait. For projections, `handoff` remains the forecast used for admission. `swap_release` is the request after the previous flip is known. `swap_adjustment_us` reports the difference. The visible target used for scoring stays fixed. Older traces lack the adjustment field.
- `wsi_ns` is the raw Vulkan target in its own domain. For `timed` and `asap` submissions the analyzer estimates client time from the calibration bracket and the lead. An expired timed FIFO deadline requests the calibrated current time (`asap`, zero lead). An untimed request with no timestamp can report `no_lead`. Unsupported timing and clock failures have separate statuses. A zero absolute GPU timestamp means unavailable. GPU mapping uses a bracketed device clock sample and reports the bracket and driver deviation. It cannot bound all drift.
- `callback` is listener dispatch, not receipt by the kernel. `flip` is compositor feedback, not optical scanout. Negative callback lag can be legitimate. Check `result` for acceptance, rejection, discard, timeout or disposal. The analyzer excludes rejected flips from display intervals and does not infer missing timestamps. The analyzer separates ordinary, replacement and recovery intervals. Recovery advances the last valid original RTP by the predicted motion steps only when the anchor and visible predecessor match. Sequence gaps outside the supported recovery window remain unscored.

## Compare deadline requests

The helper calls the timed FIFO v2 source clock once per recorded original. It keeps the original selection, HDR format and recorded gate exit time fixed. The native helper also accepts `--v1` on its own command line for the previous source clock. Supply the display rate and configured buffer allowance in thousandths of a frame. For the 120 Hz smooth profile use the following commands.

```sh
cc -std=c11 client/native/tests/recorded_playout.c -o /tmp/recorded_playout
python3 scripts/fsr-timeline.py fsr.log.gz --hz 120 --allowance 4000 --compare-clock /tmp/recorded_playout
python3 scripts/fsr-timeline.py fsr.log.gz --hz 120 --allowance 4000 --compare-clock /tmp/recorded_playout --buffered
```

The `--buffered` command exercises the v4 display buffer with the same recorded input. It needs a complete trace with display lead samples. It consumes each original's GPU timestamp only on reuse of the corresponding decode slot, when the recorded query had already retired. It uses the last reported display lead or a refresh during warmup. The actual queue, selection and compositor may behave differently when the buffer is active.

The report counts a missing deadline as a failed pair and also lists those pairs separately. The GPU comparison uses the old recording's measured completion timestamps. The matched motion misses always describe the original recording.

In v2, `display_lead` is the estimated time required between GPU completion and the requested presentation timestamp. A positive `gpu_vs_deadline_us` means the image finished after that earlier deadline. For FIFO replacements compare GPU completion and flip with `swap_release` using `gpu_vs_release_us` and `flip_vs_release_us`. The separate `target` field on a replacement refers to the preceding visible flip plus the motion period when known.

On the timed FIFO path, `gate_us` includes waiting for the previous presentation to retire. With v4 buffering, `fifo_base` is the nominal RTP deadline and `fifo_extra` is the additional delay in microseconds. `outstanding` counts pending feedback objects at commit, at most one with Ultra Low Latency. Older traces can show two or three. `wsi_retries` counts clock resampling attempts before a single submission.

For a projection with `fifo=1`, the prior flip may still be pending at submission, leaving `visible` and `target` zero. Use `swap_release` for the requested deadline. The analyzer joins the confirmed predecessor by commit order and anchor, uses `period` for its motion interval, and checks pixel displacement against the cumulative `span`. A missing or discarded presentation breaks the chain.

## Replay a completed whole-frame recording

The offline replay below models the earlier single-pending path only.

For the 116 FPS Deck recording on a 120 Hz output with smooth timing enabled, use the following commands from the checkout.

```sh
python3 scripts/fsr-timeline.py fsr.log.gz --hz 120 --replay /tmp/deck-rows.txt
SOOKI_REPLAY_FPS=116 SOOKI_REPLAY_SMOOTH=1 bash scripts/replay-whole-frame.sh </tmp/deck-rows.txt
SOOKI_REPLAY_FPS=116 SOOKI_REPLAY_SMOOTH=1 SOOKI_REPLAY_POLL=draw bash scripts/replay-whole-frame.sh </tmp/deck-rows.txt
SOOKI_REPLAY_FPS=116 SOOKI_REPLAY_SMOOTH=1 SOOKI_REPLAY_DISPLAY=submit bash scripts/replay-whole-frame.sh </tmp/deck-rows.txt
```

Use the actual output rate. The exporter needs a complete trace with both ordinary and projected GPU samples. It preserves recorded first-packet and assembly times, including evicted packets. It uses the median decision-to-GPU-end time for projections, and assumes immediate dispatch at the modeled flip. The player still chooses which pictures to display. The four rows are sensitivity tests.

- `fixed` uses median real GPU and compositor delays.
- `variable` reuses each original's observed time from the latest of GPU completion, request and submission to display. For intervals within 50 µs of the refresh floor or shorter, it substitutes the median unconstrained delay.
- `cost` also varies measured GPU decode-to-draw spans by source sequence.
- `raw` uses the observed residual delay even at the refresh floor. This can count refresh waiting twice. Missing original samples use median costs in all cases.

`SOOKI_REPLAY_POLL=before` inserts 8 ms of viewer work every 100 inputs before the decision. `overlap` moves it between asynchronous decode and draw. `draw` runs it after queuing both GPU stages, matching the current whole-frame viewer. Leave the variable unset to omit the injection. These stalls are synthetic. A trace alone cannot identify which operation blocked the viewer.

By default the simulator waits for the requested timestamp, GPU completion and submission. `SOOKI_REPLAY_DISPLAY=submit` substitutes submission plus the normal 1,600 µs lead for the timestamp, so that early submission can cause an early flip. Both models add compositor delay and respect the refresh floor. This tests sensitivity to compositor behavior. It cannot predict a different hardware flip from a recorded one.

A swap with `decision_result=expired` missed its admission window. Its estimated projection duration exceeded remaining time plus tolerance. No image was acquired and no presentation should be expected for this attempt.

## Projection timing

Run `python3 scripts/test-fsr-timeline.py` for the trace reader checks. The session footer includes `[core-slot]` preparation and selection events. The analyzer attaches preparation to the last decoded original and selection to the submitted replacement. A prepared image can be discarded.

For a matched replacement, `source_pair_us` is the interval between adjacent decoded originals. Phase 1 is the most recent original. The analyzer uses `phase_ppm` when available and assumes one full displacement per step on older recordings. `projection_error_us` compares the total requested displacement in source-time units with the total scheduled span. This remains separate from the single-interval flip error and Core VRR pacing score. See the [variable-rate comparison](fsr-core-slots.md#live-failure-and-variable-rate-pixel-correction).

### Does the replacement depict the right instant?

For a chain of predictions, compare every flip with the last displayed original. The CSV's `swap_phase_error_us` is elapsed time since that flip minus the original's interpolation advance and the requested displacement time. A positive value means the predicted motion lags the display clock. The HUD's **Swap phase misses** uses the sum of the requested periods from that same original, including its advance once. It shows misses over matched projections. The motion miss count still measures adjacent steps.

For example, in the live v8 recording, attempt 36539 advanced 19.911 ms and flipped 24.677 ms after original 36538. Attempt 36540 advanced another 12.144 ms and flipped 12.337 ms later. The second interval passed ±0.5 ms, but the second picture requested 32.055 ms of motion after 37.014 ms had elapsed. A constant-speed pan would now be 4.959 ms behind even with a perfect motion vector.

Neither measurement can check the actual displaced pixels. For a native 3840×2160 HDR 4:2:0 check, build the [Linux Vulkan test targets](linux-runbook.md#pyrowave-on-linux) and run

```sh
target/pyro/fixture 1 0 swaps.bin swaps
target/pyro/test_present swaps swaps.bin
```

The fixture uses the source-pair and replacement durations of two on-time v8 swaps, 10.067 → 13.611 ms and 13.400 → 9.144 ms. It pans a texture at five speeds. Each triplet contains two inputs and a withheld reference rendered at the replacement time. The test decodes the reference separately, resets history, then runs the staged motion search and projection on only the two inputs. It checks the RGB10 readback against the reference where the green channel should change by more than 20 codes. It reports how many sampled pixels repeated the previous picture exactly, mean absolute green error versus holding the picture, and changes to fixed strokes. These are synthetic constant-speed pans. Gameplay can change velocity, turn or reveal new objects.

#### 4K swap comparison

The running v8 Deck build was `5483f8da262a`. A ten-minute snapshot through packet 52053 contained 1,003 matched projections, including gap insertions. Of 887 within ±500 µs of the preceding step, eight missed the cumulative time from the original. The snapshot had no closing footer. No game pixels were captured.

The table compares the local Vulkan shader before and after expanding the search for poorly matched motion on inputs above 1440p. Both runs used an RTX 4090 and the same 10-bit fixture (SHA-256 `761ec62a641dbe51009f2bdcccb8a959b08a5abb80fd7ea0432453fb7e375a70`). Each row lists the two durations in the order above. Error is the mean absolute difference in 10-bit green codes against the withheld image.

| Horizontal speed (px/10 ms) | Stale samples before | Stale samples after | Error before | Error after |
| --- | --- | --- | --- | --- |
| 1.5 | 2.45%, 3.17% | 2.45%, 3.17% | 13.21, 10.64 | 13.21, 10.64 |
| 5 | 2.59%, 2.03% | 2.59%, 2.03% | 12.76, 10.68 | 12.76, 10.68 |
| 12 | 4.20%, 1.05% | 3.70%, 1.03% | 16.35, 10.38 | 16.54, 10.43 |
| 27 | 48.71%, 76.18% | 1.96%, 4.63% | 109.66, 192.46 | 17.00, 24.94 |
| 37 | 45.71%, 22.39% | 4.26%, 4.99% | 144.24, 166.71 | 29.10, 28.63 |

The middle speed had slightly higher error. Changed stationary samples peaked at 280/8,480 after the change versus 759/8,480 before. Some individual cases regressed, including 33 → 59 changes at 27 px/10 ms on the longer replacement. The wider search adds GPU work when the short search fails. Its effect on Deck deadlines and live visual quality is unmeasured.

## Watch a trace on the Vulkan presenter

The recording supplies the RTP time, first packet and complete picture time for each picture. The flight scene supplies moving pixels. The camera samples the source clock. No game video, original packet payload, controller input or live network is required. This exercises PyroWave decode, the repair shader, scheduling, actual presentation and feedback on the output. The host, network, content-dependent GPU cost and physical panel response can still differ from a gaming session.

Select a continuous range in a complete, lossless trace. The start is the recorded packet number. The second argument is a count. For a Linux host with Cairo, FFmpeg with zscale and the project's 10-bit PyroWave fixture encoder, the following produces the 1440p HDR input. Substitute a range present in the recording. Budget about 2.1 GiB for 2,400 pictures.

```bash
set -eo pipefail
python3 scripts/fsr-timeline.py fsr.log.gz --hz 120 --render-timeline game.time --range 4400 2400
c++ -std=c++17 -O2 scripts/fsr-flight.cpp $(pkg-config --cflags --libs cairo) -o flight
./flight game.time | ffmpeg -nostdin -hide_banner -loglevel error -f rawvideo \
    -s 2560x1440 -pix_fmt bgr0 -r 100 -i pipe:0 \
    -vf "format=gbrpf32le,zscale=rangein=full:primariesin=709:matrixin=gbr:transferin=iec61966-2-1:primaries=2020:transfer=smpte2084:matrix=2020_ncl:range=limited:npl=280,format=yuv420p10le" \
    -f rawvideo -pix_fmt yuv420p10le - | target/pyro/fixture 1 0 game.bin raw1440 "$(wc -l < game.time)"
sha256sum game.bin game.time
```

FFmpeg's raw pipe rate has no effect on playback. The .time file contains one row per picture with relative RTP ticks at 90 kHz and two relative microsecond timestamps sharing the first packet's origin. Use identical inputs and plugin binaries for comparisons. Rebuild the test executable for each version. Use the target's matching runtime with a real Wayland display. These settings reproduce the Deck run with the timing graph and stats visible.

```bash
unset SOOKI_TEST_NO_HUD SOOKI_TEST_DISABLE_REPAIR SOOKI_TEST_DELAY_US
export SDL_VIDEODRIVER=wayland SOOKI_CORE_SLOTS=1 SOOKI_TIMED_FIFO=1
export SOOKI_TEST_PYROWAVE_1440P_420="$PWD/game.bin" SOOKI_TEST_TIMELINE="$PWD/game.time"
export SOOKI_TEST_MOTION=all SOOKI_TEST_STEADY=1 SOOKI_TEST_FPS=116
export SOOKI_TEST_FRAMES="$(wc -l < game.time)" SOOKI_TEST_VRR=1,4000,9995,300,500,1
export SOOKI_TEST_MASTERING=1000 SOOKI_TEST_CONNECT_MS=1000
export SOOKI_TEST_REPAIR_ROOT="$PWD/core-plugins" SOOKI_TEST_TRACE_DIR="$PWD/results"
mkdir -p "$SOOKI_TEST_TRACE_DIR"
cargo test --release --offline --locked --bin moonlight-7 direct_wayland_replay -- --ignored --nocapture
```

For a timing-only run with a short encoded clip, set
`SOOKI_TEST_LOOP_CLIP=1` and keep `SOOKI_TEST_FRAMES` equal to the number
of recorded packet times. The renderer cycles the clip, so GPU cost and
motion no longer correspond to the original scene. For the four-frame
99.50% profile use `SOOKI_TEST_VRR=1,4000,9950,120,500,1`. Set
`SOOKI_TEST_DISABLE_REPAIR=1` for the control and unset it for the paired run.

### Compare Capture-to-Render with ULLM off and on

Use a complete live trace containing calibrated capture timestamps. Select a
contiguous range of original picture sequence numbers that has a valid capture
and first packet for every picture. For example, to replay 1,624 pictures
starting at sequence 5,000, generate a timing file with a fourth column.

```bash
python3 scripts/fsr-timeline.py fsr.log.gz --render-timeline capture.time --range 5000 1624 --replay-capture
export SOOKI_TEST_TIMELINE="$PWD/capture.time" SOOKI_TEST_FRAMES=1624 SOOKI_TEST_LOOP_CLIP=1
export SOOKI_TEST_DISABLE_REPAIR=1 SOOKI_TEST_STEADY=1
unset SOOKI_TEST_NO_HUD
```

Use the same encoded clip, VRR settings and display for both runs. Run
`direct_wayland_replay` once with `SOOKI_TEST_DISABLE_ULLM=1` and again
with that variable unset. Use separate trace directories. The HUD identifies
the mode and marks the capture start as modeled. The fourth column stores
each original capture-to-first-packet delay in microseconds. The test subtracts
it from the replayed first packet and matches that start to the new Wayland
flip. The analyzer reports `replay_capture_to_flip_us` separately from live
`capture_to_flip_us`. Three-column files preserve the existing arrival-only
replay. The replay measures fresh client work with recorded host and network
delays. It does not measure a new host capture, input latency or panel response.

Use `python3 scripts/fsr-timeline.py fsr.log.gz --pacing-window 120`
to compare raw adjacent flip intervals, including confirmed replacements
and insertions. The full-trace percentage counts changes within the
recorded tolerance. The rolling count measures how often the raw score
rounds to 99.50% at an evaluated frame, including warmup. This differs
from the provider's eligible-original HUD score and the motion metric.

For complete recordings with `pacing_interval_us`, the same command also
reports the **Smoothness 5s median** and the final selected window using M6 severity sampled at each eligible flip, including
warmup. Each display interval is compared with its recorded intended
spacing. Zero means the frame had no eligible predecessor. The five-second
window is independent of `--pacing-window`.

The replay prints the number of recorded times it loaded. The steady flag keeps HDR and stats enabled throughout. The trace clock overrides synthetic arrival and source times. Check the replay log, the trace footer and the output format. Compare relative RTP values and both packet clocks against the selected recording, including packets that did not reach decode. Render tests use a wall clock. Wake-up error and differences between system clocks can affect delivery.

**Raw adjacent flip intervals** includes every successive gap comparison. **Motion accuracy** compares recorded intervals with the intended motion step over the trace. The motion metrics require `pacing_interval_us` and use the tolerance saved with the recording.

The older **Flip pacing** diagnostic is time weighted. Its denominator is the sum of matched display intervals. A long hold can score perfectly when the source also paused. The lower pacing score comes from the pacing policy. Inspect the number of incoming gaps, their displayed insertions, both sides of each repair, long holds and latency separately. In v7, `advance_ticks` records the time taken off an interpolated original and `pair_next_rtp` records the header that confirmed it. The analyzer also prints **Original clock pacing** against the unmodified source intervals to expose the cost of intentionally resampling motion.
