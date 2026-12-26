# FSR whole-frame pacing at ±500 µs — 16 December 2026

**Historical results.** The percentages and weighted loss below predate the current Core VRR score and [FSR motion miss counters](judder-repair.md#linux-and-steam-deck). They are not comparable to current scores.

**Result: zero loss in the model, not on the Steam Deck.** A [hardware replay](#steam-deck-hardware-replay) measured all 1,739 display intervals and found 229 misses at ±500 µs. This investigation concerns the scheduled Wayland/Vulkan PyroWave whole-frame path, not DXGI, OpenGL or the phase-based smoother. No Windows package or Deck release was installed.

## What controls the deadline

1. The receive queue supplies sequence, RTP, first-packet and assembly times. The presenter can attempt a replacement while waiting or before decode. A nonblocking GPU-slot/image acquisition can fail; in that case the original path stays available. A successful replacement suppresses an original depicting the same slot, not a real picture representing later motion.
2. `Presenter::submit` in `client/src/video/vulkan.rs` bypasses the phase planner in whole-frame mode. Core VRR still plans originals and sees their measured handoffs. The **199/200 rule and phase planner's goal-based on/off logic do not decide these replacements**. The Wayland one-pending gate runs before `ml_feedback_release`; `m7_whole_target` then owns the final real-frame request. This branch returns before the separate phase feedback correction. No evidence of a second phase controller overriding a whole-frame correction.
3. Vulkan submission is asynchronous. A previous request or submission can be earlier than the end of the actual draw. Scheduling the next interval from that earlier time creates an early catch-up even when the previous picture was late. `DeadlineSwap::observe` now shares a single forecast (decode submission plus the recent measured GPU service average) with `ml_feedback_commit`. Both use the later of forecast, target and submission **for the next slot only**. No fence wait, larger age limit or rewritten measurement. The estimate cannot predict an isolated spike or know outstanding queue work.
4. The fallback cutoff now leaves enough time for a measured replacement that costs a little more than a real picture, without adding both GPU costs. Stale slow estimates allow a bounded retry. Stable below-cap sources can protect a narrow class of late timestamp spikes. A real rate change with an identical first step remains ambiguous; the rule can replace one good original. See [policy details](judder-repair.md#whole-frame-replacement-in-0322).
5. Original handoffs omit replacement transitions. `M7WholeCadence` measures adjacent correlated flips separately, advancing projected motion by the requested step, not by the observed lateness. **Flip pacing** used the same loss shape as the former Core VRR score: `actual × min(1, max(0, |actual − intended| − tolerance) / intended)`. Sum loss and actual time before dividing. Exactly 500 µs incurs zero loss here; the distinct phase planner may act at equality. Unmatched observations break the chain. Coverage, raw loss, drops and hitches matter even when the score rounds to 100. Neither counter proves pixel quality or can catch a source hitch that shifts motion and display time together without independent cadence information.

## Identical recorded arrivals, simulated GPU and display

Working tree based on `9689b7e`, including existing local 0.3.22 changes. Before-policy replay reproduced the existing `strict-profile.csv` from the local 0.3.22 checks. Five recordings (188,539 source rows); grouped input SHA-256 `a1e576cd1f8b5d91a7c66f3df37c811dd0c11ee1b30971c90663338e387c2adc`. Requested 116/120 Hz, VRR `1,4000,9995,300,500,0`. Assumed 6,000 µs real GPU, 3,106 µs projection, 4,873 µs compositor and 300 µs callback. These are not measured individual GPU or panel times. The ordinary control runs the same VRR provider without whole-frame release or replacement; it is not the overlay's estimated delta.

| Metric | Ordinary VRR | Before | Changed |
|---|---:|---:|---:|
| Interval misses / tested pairs | 31,345 / 187,891 | 1,846 / 187,932 | 1,314 / 187,933 |
| Time-weighted matched flip score | 97.2363% | 99.6373% | 99.7049% |
| Mean absolute interval error (µs) | 466.7 | 107.3 | 98.6 |
| Swaps | 0 | 2,564 | 2,210 |
| Early / late swaps | — | 68 / 24 | 2 / 22 |
| Misses recovering from swaps | — | 343 | 272 |
| Queue drops / source discontinuities | 0 / 643 | 0 / 643 | 0 / 643 |
| Isolated long-gap flags | 4,389 | 3,143 | 3,172 |

Counts differ because some projections insert a new picture instead of replacing one. One interval per profile was outside the matched scorer's motion range; the independent interval test retains it. No recording passes the strict gate. The longest clean matched stretch on these inputs was **42.769488 s**. Long-gap flags are not necessarily game hitches. They rose by 29 from the previous policy.

| Input | Original-handoff HUD before → changed (%) | Changed error p95 / p99 / p99.9 / max (µs) | Packet to modeled flip p95 before → changed (ms) |
|---|---:|---:|---:|
| live4z | 99.7725 → 99.6461 | 187 / 461 / 12,960 / 55,421 | 26.490 → 27.050 |
| live5b | 99.7452 → 99.5422 | 187 / 2,976 / 16,131 / 29,290 | 28.056 → 28.425 |
| live5e | 99.9723 → 99.9460 | 187 / 187 / 5,250 / 42,253 | 24.144 → 24.853 |
| live6b | 99.9872 → 99.9361 | 187 / 187 / 3,040 / 11,643 | 24.453 → 25.068 |
| live6c | 99.9826 → 99.9729 | 187 / 187 / 187 / 23,565 | 22.895 → 23.102 |

The last periodic HUD score regressed on all five recordings compared with previous FSR, despite improved measured-model interval errors. Handoff timing and delivered intervals differ when the GPU finishes late. Packet-to-flip is not end-to-end latency; the 25 ms cap applies to the request, not scanout. Do not treat this as a release pass.

Using `SOOKI_REPLAY_FLIPS=1`, classify the first applicable condition for every miss: motion shorter than refresh minus tolerance (2), swap (24), refresh floor (43), GPU finish later than request and submission (546), submission later than request (0), request clipped to first packet + 25 ms (628), other target (71). These are limiting timestamps, not unique causal proof. Of the age-limited misses 626 were early; of the GPU-limited misses 490 were late. Faster reserve recovery trials produced 1,601, 1,329 and 1,324 misses. Moving the current request to the predicted GPU end did not reduce misses. Neither change was retained.

## Reproducible controls

```bash
bash scripts/replay-whole-frame.sh --self-test
awk -v fps=144 -v hz=165 -v overload=1 -f scripts/whole-frame-duration.awk > /tmp/fsr-144.txt
SOOKI_REPLAY_FPS=144 bash scripts/replay-whole-frame.sh < /tmp/fsr-144.txt
SOOKI_REPLAY_FPS=144 SOOKI_REPLAY_BASELINE=ordinary bash scripts/replay-whole-frame.sh < /tmp/fsr-144.txt
bash scripts/replay-whole-frame.sh --require-perfect --deck-model  # expected failure
```

- 301 s with complete coverage, zero unrounded modeled flip loss, zero nominal or motion misses, no queue drops or gaps, and all evaluated original HUD samples at 1,000,000 ppm: 60/120, 90/120, 116/120, 120/144, 144/165 FPS/Hz. This covers 10, 30, 60 and 300 seconds in each steady and periodic 12 ms packet-delay control. No swaps on steady input. With delays at 116 FPS, 873 swaps and no misses versus 873 misses with ordinary VRR. These controls also passed on the previous FSR policy. They do not prove unrounded handoff loss from the ppm API.
- All 36 generated source, packet, rate-change and hitch controls pass (53,076 pairs); the previous four below-cap +1 ms cases incurred 240 nominal misses despite matching RTP. All 12 short steady/delay cases pass. The rolling replay reproduced 65 checkpoints and rejected six corrupted traces.
- Overload adds variable work and an 8.5 ms GPU spike immediately after every other delayed slot. At 120 and 144 FPS this causes 904 and 3,252 misses respectively, **even with a perfect original HUD**. The Deck sensitivity model passed 9/12; the mixed, GPU and combined 13 ms delay cases still had 38, 44 and 37 misses. No claim of complete coverage of all legacy fault suites.

## Headless control and platform limits

A local 3840×2160 PyroWave Vulkan replay ran at 116 FPS on a headless 120 Hz Gamescope output. An initial compositor disconnect interrupted one run. Isolated reruns completed. Last ~10 s handoff reports: off 99.5518%, on 99.7262%, below 99.95%. There were 20 versus 6 stale inputs and 48 versus 54 compositor intervals over 12.931 ms. A separate traced run reproduced two score checkpoints through 1,157 submissions, with 231 more outside the last report. **No hardware-vsync feedback and no confirmed replacements**: these runs test rendering and accounting only, not panel improvement. GPU utilization, motion fidelity and capture-to-display latency were not validated. HostPC's configured hostname did not resolve; Windows build, publication, shortcut and playback are unverified.

## Steam Deck hardware replay

**Measurement defect fixed; timing goal not met.** KWin frequently delivered Wayland `HW_CLOCK | HW_COMPLETION | VSYNC` callbacks about 0.11 ms before the reported display time. The clock bridge accepts up to 1 ms ahead, but `m7_fixed_match` and Core VRR’s prediction history independently reject future observations. One baseline had 682 hardware presentations and only 3/681 scored intervals. Another rejected 1,361 of 1,380 real samples. A nearly empty denominator could hide most of the judder.

Scheduled Vulkan VRR now validates the pending ID and submission, saves the hardware timestamp, target and original motion, then retires the sample on a later poll when the clock has caught up. No sleep, timestamp clamping, change to the score, tolerance or packet-age limit. Only matched originals reach the provider, once. A projected frame advances the hardware cadence independently. Discard/suspension invalidates pending correlation. The `after_callback` count is not a rejection count. In the first corrected 1440p run all 1,729 originals reached the provider with observation time at or after the flip. This fixes lost observations, not GPU completion jitter.

### Conditions and results

Isolated fullscreen `direct_wayland_replay` in the existing Tsuki Flatpak, RADV VANGOGH, KDE Wayland, external 3840×2160 120 Hz VRR HDR10, RGB10 FIFO, one pending, no HUD, `zero_copy=0` (composited). Each row uses 1,740 source positions at 116 FPS over 15 s. These are real GPU and display events with **synthetic deliveries**, not a paired game, network stream, image-quality test or measurement of photons. No installed package, pairing or display settings changed.

- 1440p: 48-picture PyroWave 10-bit 4:2:0 HDR pan loop, 182.4 Mbps, 8 ms delivery delay on frame 16 of each 20. First pair on then off, second pair off then on with 1.5 s for the window to settle before any pictures. Last run has tracing disabled.
- 4K: five-picture 10-bit 4:4:4 HDR loop, 654.4 Mbps, 6 ms periodic delay, on then off. All rows use `1,4000,9995,300,500,0`. Identical input schedules do not guarantee identical GPU or delivery times.
- Scores weight only covered adjacent motion intervals. Coverage is scored/possible pairs of presentations; stale counts are input pictures lost before decode. No warm-up samples removed. For traced runs, join hardware flips to the committed frame ID and source sequence/RTP (90 kHz); advance projected motion by the requested step, not the observed error. P99 is absolute interval error over covered pairs. The off rows use this independent calculation, not an estimated FSR delta. On rows agreed with the native interval counters. No Wayland discards in these runs.

| Input | FSR | Coverage | Stale | Misses | Into swap | Recovery | Weighted score | P99 µs |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| 1440p | on | 1719/1728 | 11 | 221 | 0/0 | 0/0 | 99.1197% | 914 |
| 1440p | off | 1718/1728 | 11 | 177 | — | — | 98.6720% | 3019 |
| 1440p settled | off | 1739/1739 | 0 | 165 | — | — | 98.8010% | 2909 |
| 1440p settled | on | 1732/1735 | 4 | 230 | 23/29 | 0/29 | 99.1535% | 1122 |
| 1440p settled, untraced | on | 1739/1739 | 0 | 229 | 44/58 | 1/58 | 99.3293% | — |
| 4K | on | 1708/1721 | 18 | 121 | 0/73 | 67/73 | 99.0128% | 1472 |
| 4K | off | 1716/1726 | 13 | 155 | — | — | 98.3655% | 2333 |

**The higher score does not mean fewer misses.** At 1440p both traced pairs traded smaller tail errors for more excursions over 500 µs. Even with no swaps the first on run missed 221 ordinary intervals. Of the settled on run’s 1,735 intervals, 923 were within 5 µs of the 8,333 µs refresh floor instead of the nominal 8,621 µs period. The longest gap was 34.45 ms. The untraced run still had 184/1,623 ordinary misses, plus the swap and recovery misses. All 1,740 presentations were hardware-timed; loss was 100,528.357 µs over 14,989,610 µs. These are not passing results. Among the six final traced runs the longest continuous covered streak was 0.850 s (4K on); no 10 s clean run. A separate 60 FPS control had 64 misses in 839/839 covered intervals.

Latency also matters. In the settled 1440p pair, median original first-packet-to-flip after the first second rose from 16.52 to 19.14 ms (P95 17.87 to 21.64 ms). The 4K pair went from 15.60 to 17.03 ms (P95 17.13 to 19.43 ms). These exclude projections, which have no original packet. Not end-to-end latency or proof of a policy regression relative to a previous build.

### Rejected changes and remaining work

A temporary bounded timed-submission wait for expensive frames reduced 4K recovery misses from 151 to 30 across two alternating baseline/candidate pairs. But total misses **increased from 212 to 220** as later originals slipped. Shorter waits varied between runs. Advancing the Vulkan timestamp alone still left 53/68 and 55/68 late 1440p projections. Delaying just the next decode reduced late projections in one trial to 1/42 but introduced 9 recovery misses and higher queue time. These probes are not enabled in the source. The evidence does not establish a competing policy or a single GPU bottleneck. Compare compositor scheduling and GPU-ready timestamps on a direct-scanout-capable output versus this composited one before changing deadlines again.

To reproduce with a compatible encoded fixture, use the ignored `direct_wayland_replay` test with `SOOKI_TEST_PYROWAVE_1440P_420` or `SOOKI_TEST_PYROWAVE_444` set to the matching clip, `SOOKI_TEST_REPAIR_ROOT` set to the packaged core-plugins directory, `SOOKI_TEST_MOTION=all`, `SOOKI_TEST_NO_HUD=1`, `SOOKI_TEST_MASTERING=1000`, `SOOKI_TEST_STEADY=1`, `SOOKI_TEST_VRR=1,4000,9995,300,500,0`, `SOOKI_TEST_FPS=116`, `SOOKI_TEST_FRAMES=1740`, `SOOKI_TEST_DELAY_US=8000` (4K: `6000`), and optionally `SOOKI_TEST_CONNECT_MS=1500`. Set `SOOKI_TEST_DISABLE_REPAIR=1` only for off. Use `SOOKI_FRAME_TIMING=1` for traces. Off-control records lack whole-frame release decisions and are now tagged `pace-control` rather than `pace-v1`.

The rolling verifier now handles a real `plan → reset → release → commit` sequence after a feedback-gate timeout. The previously rejected trace reproduced its checkpoint through 538 originals; the three final traced FSR runs each reproduced both periodic HUD checkpoints. Checkpoint verification is not hardware score verification. Workspace tests, native lifecycle and pacing-adapter tests and the whole-frame replay self-test passed. The Deck test programs and inputs were removed. A five-minute paired streaming validation is still outstanding.

## Scheduling change: protect an accepted replacement from the next decode

`DeadlineSwap::recovery_wait` changes when the Vulkan presenter starts GPU work, not the display timestamp or the scoring rule. Previously it could submit the successor decode immediately after queuing the replacement. On an adjacent, steady return after one projection, the presenter now sleeps only out of the time left after reserving the real GPU service estimate and 1,600 µs submission lead. The maximum requested sleep is half the returning step. If RTP shortened the step, use the shorter budget. Do nothing if the budget is exhausted, the forecast is missing, the original packet deadline would be exceeded, or the return isn't continuous. The simulator calls the same function before retiring the next GPU sample and charges modeled wake overhead. No extra frame, spin loop, fence wait, or score adjustment. Scheduling can still oversleep, and the service estimate isn't a guarantee.

### Paired hardware measurements

[Individual Deck runs](fsr-deck-recovery.csv) use the above hardware replay settings, 1.5 s connection delay, tracing enabled and FSR **on in both builds**. `baseline` includes the measurement fix but not this decode guard. `slack` is the retained policy. Each set has two 15 s runs per build, in the order recorded; each run starts a fresh process. Each score below pools lost and evaluated time, not percentages. Interval counts and losses were independently reconstructed from the trace and matched against the renderer. The CSV reports stale inputs and pending presentations at teardown separately. P99 uses all covered intervals; packet latency uses originals after the first second. These short, synthetic runs have different counts of stalls, stale pictures and successful replacements, not identical GPU schedules.

| Input, periodic delay | Policy | Misses / covered | Into swap | Recovery | Ordinary | P99 µs | Flip score |
|---|---|---:|---:|---:|---:|---:|---:|
| 1440p, 8.6 ms | baseline | 463/3453 | 73/97 | 3/97 | 387/3259 | 1318 | 99.3245% |
| 1440p, 8.6 ms | slack | 437/3448 | 1/71 | 12/71 | 424/3306 | 876 | 99.4042% |
| 1440p, 8 ms | baseline | 452/3456 | 87/116 | 4/116 | 361/3224 | 1366 | 99.2258% |
| 1440p, 8 ms | slack | 454/3476 | 1/94 | 19/94 | 434/3288 | 889 | 99.4118% |
| 4K, 6 ms | baseline | 253/3451 | 2/160 | 153/159 | 98/3132 | 1461 | 99.1852% |
| 4K, 6 ms | slack | 267/3445 | 0/155 | 146/155 | 121/3135 | 1410 | 99.3829% |

Pooled across the two 1440p schedules, late replacements fell from 160/213 to 2/165, but ordinary misses rose from 748 to 858 and recovery misses from 7 to 31. Total misses went from 915/6909 to 891/6924. P99 fell from 1,340 to 885 µs. Median packet-to-flip latency increased from 18.31 to 19.18 ms (P95 26.02 to 26.06 ms). At 8 ms alone there were two **more** misses over 20 more covered pairs. This is a reduction in the severity of judder, not a general solution to the 500 µs target.

At 4K the real GPU cost forecast before the 155 returns was at least 7,543 µs. Adding the lead exceeded the ~8,621 µs step, so **none** qualified for the wait, compared with 165/165 within the cost budget at 1440p. Differences in the 4K control are run-to-run variation. In the separate `rejected` experiment the controller could wait even if decode had to start before the projected handoff. This reduced 4K recovery misses from 114/119 to 78/135 but raised total misses from 227 to 241. It is not in the retained code. Neither trial proves the GPU was the only source of contention.

### 30-second confirmation, 1440p at 116 FPS

`confirm` uses the final source after adding bounds checks and regression tests, not the rejected 4K branch. The two fresh 3,480-input runs used 8 ms of delay on every twentieth input, baseline first. The guard brought all 148 hardware-matched swaps within tolerance versus 61 late out of 90 in the baseline. P99 fell from 1,264 to 892 µs. But misses **increased** from 461/3,470 to 474/3,458: ordinary 396 → 438 and recovery 4 → 36. Weighted scores were 99.42408% and 99.42755%. Stale inputs increased from 4 to 11; one pending presentation at shutdown in each run. Median / P95 original packet-to-flip changed from 18.674 / 22.599 ms to 17.961 / 22.258 ms. The longest uninterrupted clean measured interval in the candidate was 133 ms. The improvement is specific to swap timing and tail error. The data do **not** establish fewer total violations, a meaningful overall score improvement, or suitability for deployment.

Each confirmation trace reproduced five rolling HUD checkpoints. The five historical modeled CSV rows were byte-identical with and without the guard: that model doesn't simulate GPU contention with the compositor. The workspace, standalone replay tests, feedback lifecycle, pacing adapter, rolling replay and offscreen launcher suite passed. All temporary test files were removed from the Deck; the installed Flatpak was not modified.

## Earlier wakeup and bounded recovery

Offline comparison of the feedback build and the working tree using the [timeline replay](fsr-timeline.md). Replay each of sU9nvm, QgXguR and YKlk56 separately at 116 FPS on 120 Hz with smooth timing enabled. The table pools the cost scenarios by summing lost and evaluated microseconds before calculating the score. Miss counts use the simulator's adjacent intervals. Scored motion pairs can exclude discontinuities. The same three recordings informed tuning, so these are development results.

| Policy | Misses / intervals | Swaps | Drops | Weighted flip score |
|---|---:|---:|---:|---:|
| Ordinary VRR | 68,177 / 202,987 | 0 | 3 | 96.7490% |
| Updated whole-frame schedule without projections | 20,020 / 202,987 | 0 | 3 | 98.9055% |
| Previous feedback build | 18,967 / 203,269 | 2,968 | 7 | 99.0240% |
| Bounded correction alone | 18,625 / 203,269 | 2,892 | 6 | 99.0287% |
| Bounded correction and earlier wakeup | 18,616 / 203,269 | 2,896 | 6 | 99.0283% |

Use `SOOKI_REPLAY_BASELINE=ordinary` or `SOOKI_REPLAY_BASELINE=schedule-only` for the two controls. Both retain the same simulated input and display pipeline. Ordinary disables whole-frame scheduling. Schedule-only keeps its original-frame planning and feedback but never attempts a replacement. Neither measures FSR-off playback on hardware.

The phase correction accounted for most of the reduction. The earlier wakeup alone removed nine more misses but slightly worsened the pooled weighted score. Its benefit is clearer under a narrow GPU margin. The new self-test delays every twentieth packet by 13 ms with a 6 ms projection that occasionally takes 6.5 ms. Across 11,999 intervals, 119 misses fell to zero with the same 600 replacements. The test keeps an 80 µs simulated wake delay. Starting all replacements earlier also displaced ready originals in development runs, so only the idle wakeup moves.

With both changes, injected 8 ms input work every 100 frames reduced the before/after comparison to 19,013 versus 18,671 misses. Submission-driven display gave 18,945 versus 18,586. The raw-delay model increased queue drops from 11 to 13. In the cost model, P95 packet-to-flip changed by +0.100, −0.037 and +0.238 ms respectively. The five historical fixed-cost controls went from 1,302 to 1,300 misses with no drops. No result here demonstrates 99.95% on the Deck or evaluates the visual accuracy of reconstructed pixels.
