# Core VRR presentation experiment

For current behavior see [Adaptive playout on Wayland](presentation-timing.md#adaptive-playout-on-wayland)
and [Headless Deck replay](presentation-timing.md#headless-deck-replay).
The current provider exports `m7_vrr_playout_v5`. The experiment numbers
below identify earlier renderer revisions and are independent of the
provider symbol version.

**Historical experiments.** Flip percentages below used the retired time-weighted metric. Do not compare them to current Core VRR scores. The [FSR diagnostics](judder-repair.md#linux-and-steam-deck) now count missed motion steps and matched pairs. Also check the share of real pictures, consecutive predictions, recovery misses and user observations. A prediction can be on time even if its pixels look wrong.

## Regular Tsuki gameplay and replacement quality

Regular Tsuki `523de2ae4825` (timed FIFO v2) showed judder and blotchiness on the Deck. The [timing analyzer](fsr-timeline.md) found the following in two separate sessions at a 116 FPS cap and ±500 µs tolerance. The second row is a snapshot during playback, without a session footer. Neither trace contains pixels.

| Trace | Matched seconds | Flip pacing | Replacements / confirmed flips | Further predictions from the same pair | Superseded pictures assembled by estimated decode deadline |
| --- | ---: | ---: | ---: | ---: | ---: |
| Completed, 24,054 records, zero trace loss | 45.217 | 92.55585% | 1,026 / 3,561 (28.81%) | 390 | 566 / 1,021 |
| Live prefix | 381.958 | 95.24158% | 8,048 / 33,172 (24.26%) | 2,919 | 4,359 / 8,018 |

The completed trace has SHA-256 `a2349c4832ac3ccaf2ba305b7b8e2be49cf0bcfa7399b00571d5a1aa048c05ad`. Of 636 first predictions, 616 committed while a real picture still had time by the renderer's own estimate. The median early decision across the first predictions was 2.842 ms. A slower fallback moved the decision earlier. The predictor could then advance the same two originals for several more frames. In the longer sample, 5,777 predictions were within tolerance. The score cannot detect a stationary region next to an incorrectly displaced one. Packet damage also affected 31 displayed originals in the completed trace and 148 in the longer sample.

### Timed FIFO v3

Preparation and selection have separate deadlines. The first packet supplies the sampling time. Tsuki can prepare an image offscreen if there is room for both jobs. It keeps the real frame eligible through the last estimated decode start, including a packet already assembled when the viewer wakes late. After that it may use a fallback that still fits. Long gaps beyond twice the last source interval go to the decoder. One replacement retires the pair until two adjacent, undamaged originals arrive.

For example, v2 committed to replacing frame 322 at 5,158,281 µs. It assembled at 5,159,317 µs with an estimated latest decode start of 5,160,487 µs. The v3 test uses those recorded values and checks both prepared and unprepared decisions.

Regular Tsuki `f4c4165b2c15` logged v3 with replacements enabled on the Deck. The busy 4K HDR run (SHA-256 `d362eb1376b66a840cfd2b258e80e447ab8750e8daccbb79b773805a736ba01f`) recorded 27,618 events with zero trace loss. Flip pacing was **94.47774% over 45.399 matched seconds**. There were 111 replacements in 3,817 confirmed presentations (2.91%), no chained predictions and no early supersessions among 110 matching packet receipts. Ordinary pairs accounted for 2.231 of 2.507 seconds of timing loss. These sessions used different gameplay.

### Timed FIFO v4

The RTP cursor keeps its existing first-packet limit. A separate display buffer uses the unused part of the configured allowance, up to 10 ms. At 116 FPS and four frames the total ceiling is 34,482 µs from first packet. Each retired original reports how much its GPU completion plus estimated display lead exceeded its unadjusted deadline. The buffer tracks the second-largest shortfall in each of two consecutive two-second windows and uses the larger of those two values. One outlier cannot raise it. With a 500 µs tolerance the offset grows by at most 125 µs per original and shrinks by at most 31 µs. A reduction cannot push the interval below one refresh. Fallbacks use the same offset and retain the v3 selection rules.

On a suitable timed surface the renderer requests five images to select buffered timing. Ultra Low Latency permits one outstanding presentation regardless of surface capacity. Core VRR 1.9.6 also supports [adaptive playout](presentation-timing.md#adaptive-playout-on-wayland) with three images for profiles up to 25 ms. Older providers retain their earlier behavior. A bad clock bracket or excessive calibration error can trigger one fresh sample before submission. Frame 5749 of a second recording had a 114 µs bracket and fell back to a CPU wait lasting 18.6 ms. The test exercises this case and a failed retry, checking that each submits exactly once.

The [recorded clock check](fsr-timeline.md#compare-deadline-requests) reproduced all 3,706 v3 original deadlines in the busy trace. It kept their GPU timestamps, arrival order, original selection and gate times fixed.

| Measure | v3 recorded | v4 requests |
| --- | ---: | ---: |
| Ordinary pairs with either GPU completion less than 7 ms ahead of target | 828 / 3,552 | 97 / 3,552 |
| Recorded GPU finish after deadline, or missing deadline | 96 / 3,706 | 16 / 3,706 |
| Median first packet to requested presentation | 22.538 ms | 29.861 ms |

The median **per-picture** deadline increase was 9.201 ms for pictures with both targets. In a separate 495.842-second matched prefix of ongoing v3 playback, it was 3.477 ms, including a median of zero in the first 90 seconds. That snapshot lacked a footer. None of these deadline comparisons measures new flip times, latency at the panel or visual quality. Check for `Timed FIFO v4`, `images=5`, actual buffer offset and confirmed flips on the next launch.

### Timed FIFO v5

The completed v4 recording from regular Tsuki `6e62fc1468a9` had 41,206 records and zero trace loss. It scored **99.78476% over 61.099 matched seconds**. At 120 Hz the source gap check found 55 unusually long intervals between confirmed originals. Of these, 54 were within 500 µs of the requested interval. Faithfully reproducing the game's pause earns full credit under this measure. The trace has SHA-256 `d824f11563636f19431a1d54faca9532506ff2a734b0124a9e173482759e9342`.

With FSR enabled on a buffered surface, v5 can put one extra picture inside a confirmed source interval. It requires the next sequence's RTP timestamp and five adjacent intervals from undamaged originals in the same format. The interval must span at least two refreshes, reach 1.5 times the median of those intervals and stay within 50 ms. The projection uses the latest decoded pair. Its target is halfway through the gap or slightly later within the middle third if the header arrived late. Each part must allow at least one refresh, and projected displacement is capped at twice the last pair's displacement.

Admission requires queue space and a time budget for projection, the real draw and the display lead. The projection leaves the original's FIFO clock, packet and deadline intact. It retires the prediction for this pair. The display buffer retains the v4 ceiling. With insufficient time the ordinary v4 decision still applies. The viewer cannot reconstruct missing game state or reliably predict an abrupt turn.

The regression test for frame 3520 uses the captured 28.8 ms interval, header arrival, FIFO base, buffer offset and last logged GPU estimates. It requests an intermediate image at 35,924,900 µs and retains the original at 35,939,300 µs. For a separate 42.844 ms interval the header arrives too late for a safe insertion. These tests check scheduling decisions. Measuring visible improvement requires new presentation feedback and gameplay.

### Timed FIFO v6

The completed v5 run from regular Tsuki `d891a65284f3` scored 99.75168% over 50.376 matched seconds. All 40 intervals into generated pictures met the 500 µs tolerance. One of the 39 measured returns missed. A second, longer v5 recording showed why a single timing offset would be unreliable. Its 374.428-second prefix scored 99.53338%. The prefix had no session footer.

| Generated picture in the longer v5 sample | Early interval | Late interval | Early return | Late return |
| --- | ---: | ---: | ---: | ---: |
| Gap insertion | 19 / 385 | 7 / 385 | 11 / 383 | 1 / 383 |
| Replacement | 4 / 157 | 4 / 157 | 5 / 157 | 11 / 157 |

Frames 6305 and 6377 were replacements that ran 1512 and 1073 µs long. The following real pictures ran 1500 and 1017 µs short. Other sequences had a late original before an on-time projection. Presentation feedback for that original can still be pending when the GPU starts the projection.

With v6, when a full offscreen image cannot fit, the renderer can prepare only the motion field before the last viable decode start. The field depends on the last two decoded pictures. The scheduler learns the search and final pixel costs from retired Vulkan queries. It budgets the search and a real decode together. The real packet retains its original opportunity and can also win spare time before the final pixel pass. Only a selected replacement acquires an output image. A new original, a reset or a consumed prediction invalidates the field. The v5 gap insertion rules and buffering ceiling stay unchanged.

The Deck timestamps in the regression tests are from v5, which recorded only the combined GPU time. The tests specify example splits explicitly. They check decisions, without predicting the Deck's v6 score. The local 4K Vulkan test compares staged output to the direct path at phases 1.6 and 2.6667 and checks the next real frame after both selection and cancellation.

### Timed FIFO v7

A long game interval and a pair of uneven steps need different repairs. V7 separates the source timestamp history from the two most recent decoded pictures. A complete input that lost its slot to a projection still contributes its timestamp. After another genuine draw, a gap repair can use the two decoded pictures spanning this skipped input. The shader scales displacement by the full time between those two pictures. Loss, unaccounted skips or changes of format break continuity.

* **Game stalls.** When the next header is overdue, the GPU may search for motion between the last two real pictures. This does not acquire a display image. Only a confirmed source gap can use that search to insert a picture. The v5 midpoint is preferred. If it has passed, keep one refresh on each side and respect the limit of two measured displacements. Retain the actual incoming picture. The first offscreen projection image is allocated and cleared during setup on the buffered path.
* **Uneven steps.** With a long interval between two shorter ones, wait for a published next header within the available budget. A previous trial inferred the next step from past alternation. In one run that made 27 of 52 inferred pairs less even. V7 requires the header. The current Vulkan decode has a per-slot fence. Wait only for a candidate with a known shorter successor, bounded by the latest viable interpolation start and one nominal frame. Give the preceding picture its display lead. On timeout draw the current picture normally.
* **Motion and timing.** Bring the longer step forward by at most half the difference and no more than one fifth of that step. Both GPU shading and presentation use the same integer RTP advance. The next original has its unmodified deadline. A projection immediately after a correction includes the undisplayed remainder exactly once. The source cursor, original planes and four-frame ceiling are unchanged. The scaled shader checks both sides of thin fixed strokes before moving pixels. A test pan at 4K matched 239,932 moving samples with zero changes among 24,371 sampled fixed pixels. This synthetic check cannot establish visual quality for a particular game.

#### Deck comparison

The [watchable replay](fsr-timeline.md#watch-a-trace-on-the-vulkan-presenter) uses the v6 session with SHA-256 `bd8948a30586009be7ec07b29455c62161fe08b2c7100f99e30e4494769ed468` and packets 4400–6799 inclusive. All 2,400 pictures use the same 1440p HDR flight scene at their original relative RTP times, first packet times and assembly times. Output is 3840×2160, 120 Hz, RGB10 HDR10 with five FIFO images, a 116 FPS cap and ±500 µs tolerance. Stats and the timing graph are enabled. Both replays use the same executable test harness source, HUD layout and Core VRR plugin. The timing file hashes to `16e6a7a4c39d09c87299896d9b1521c1d4cc695a26ff8cde91b73bf0efdc8481` and the picture file to `6c3c03ed9a3744c5a11c668c1016deec44994eb215fe40a9187c49bff29d6e08`.

The denominator is fixed at 60 incoming gaps. Each spans at least two refreshes and 1.5 times the median of the preceding five valid input intervals. A filled gap requires a confirmed intermediate picture and both original endpoints. The on-time column requires both steps within tolerance. A sustained alternating run covers at least six consecutive intervals, with successive changes alternating sign and at least 2 ms in magnitude. Long holds include unmatched display intervals. Timing scores only cover matched intervals.

| Build | Matched flip pacing | Misses / matched | Filled / 60 | Both on time / 60 | Holds >20 ms | Longest hold | Alternating runs | Median first packet to flip |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| v6 A | 99.37007% | 48 / 2,432 | 35 | 33 | 26 | 37.66 ms | 23 | 27.16 ms |
| v6 B | 99.35519% | 49 / 2,433 | 36 | 35 | 25 | 47.02 ms | 21 | 26.95 ms |
| v7 A | 99.40151% | 46 / 2,449 | 50 | 45 | 13 | 35.22 ms | 7 | 26.93 ms |
| v7 B | 99.48795% | 39 / 2,451 | 52 | 49 | 12 | 35.66 ms | 6 | 27.03 ms |

These are two runs of each version. Both v6 runs preceded the final v7 runs. Earlier candidate runs exposed a first-use allocation stall, with holds of 83 and 108 ms. The final runs had no pre-decode drops. Each v6 run dropped one input. V7 replaced 41 and 65 late pictures, compared with 57 and 38 for v6. No run chained projections. Every replay preserved all 2,400 relative RTP timestamps. Differences in relative arrival and assembly clocks reached 507 µs. The timing records had complete footers and zero reported loss.

V7 retimed 182 and 161 original frames. Every recorded lookahead value matched the following input timestamp. The pacing calculation compares actual intervals with the requested sampled motion, including retiming. Comparing against the untouched RTP intervals instead gives 97.94566% and 98.16444% for v7. The two scores answer different questions. The hold counts and spacing changes are independent of that choice. In packets 5215–5216 the baseline displayed about 12.1 and 8.9 ms, versus 10.5 and 10.5 ms on v7. The 12.5 and 8.7 ms pair at 5219–5220 remained uneven.

The 99.95% goal is open. Both final runs still show misses around packets 6117 and 6645. At 6645 the picture finished assembling well past its intended display time, after a replacement had already used the last pair. The one-projection limit prevents a second extrapolation from stale pixels. Full-session live playback and the user's assessment of judder and artifacts remain separate checks. The installed v7 Flatpak revision is `5a6fc226f4b9`, with v6 `fa35eb7f5d0c` retained for rollback.

## Timed FIFO gameplay and GPU readiness

Regular Tsuki revision `dd922114b210` logged `timed_fifo=true`, two pending images, 24,818 hardware confirmations, zero timeouts and zero discards on the Deck. The 4K HDR compositor reported no direct scanout. The complete 116 FPS, 120 Hz session recorded 172,304 events with zero loss (SHA-256 `1318c8f0da32a1233de3f93452ea81612e2721f2abc8a69d166ddc29009376b6`). Matched flip pacing was **90.18470%** across 24,661 intervals and 279.564 seconds. The earlier gameplay session was a different workload.

All 1,634 projections requested the right motion duration within tolerance. Of those, 1,491 missed the display interval by over 500 µs. The median replacement completed on the GPU 1.016 ms after its Vulkan target. The median subsequent wait to a confirmed flip was 5.340 ms. For 1,013 of 1,147 matched recoveries, the returning original also missed tolerance. Among ordinary pairs with both GPU completions more than 8 ms ahead of their timestamps, 137 of 9,949 missed. When the smaller lead was above 2 ms and at most 4 ms, 2,438 of 2,909 missed.

### Timed FIFO v2

The new provider reserves the configured buffer subject to the 25 ms first-packet cap. RTP continues through a damaged but decodable image with valid timing. Damaged images stay out of prediction and scoring. The renderer collects calibrated completion timestamps from retired slots with diagnostics on or off. The Wayland adapter matches each original to its flip by presentation ID. The difference between the 5th percentiles of GPU-to-flip and target-to-flip estimates how early the GPU must finish. The estimate is bounded by one refresh. Both offscreen preparation and the final replacement decision now work backward from this earlier deadline.

Using the [recorded deadline check](fsr-timeline.md#compare-deadline-requests) on that same session, the number of ordinary pairs with both recorded GPU completions at least 7 ms ahead of their deadlines rose from 11,783 to 19,875 of 21,880. Median first-packet to requested deadline increased from 18.942 ms to 22.951 ms. These figures hold the recorded GPU work, original selection and decision times fixed. They cannot predict new flip timing or replacement rates. Check for `Timed FIFO v2, measured GPU readiness` and nonzero `display_lead` after warmup in the new session.

## Source clock and timed FIFO

The six-minute recording below showed 4,280 consecutive originals completing assembly while the previous original was between preparation and submission. Vulkan reported timed requests for 24,146 of 24,832 originals. The output used a three-image FIFO swapchain. These observations motivated removing the normal CPU hold before submission.

With `SOOKI_CORE_SLOTS=1`, the matching provider, FIFO, at least three swapchain images and a calibrated Vulkan presentation clock, the new path logs `timed_fifo=true`. Set `SOOKI_TIMED_FIFO=0` to disable timed FIFO. Both paths wait for the previous presentation to retire before committing another. With FSR off and no adaptive playout, the worker uses ordinary Core VRR deadlines. No replacement clock, recovery or extra display buffer is active. The following source-clock rules apply only with whole-frame FSR enabled.

- Core maps the 90 kHz RTP timeline to a client deadline at the start of each continuous run. Fractional ticks carry across frames. A late submit, estimated GPU completion or delayed flip cannot move the source cursor. Invalid samples, age limits, large gaps and format changes can reset it. The original first-packet limit remains 25 ms for the base cursor. The v4 display buffer is applied separately.
- A first packet wakes the viewer before assembly finishes. The RTP span sets both the deadline and the pixel displacement from the last decoded pair. Versions 1 and 2 allowed repeated predictions and could infer a missing timestamp from stable history. Version 3 requires the header and limits the pair to one prediction.
- The worker submits the image with its GPU-ready semaphore once the previous presentation retires. It returns ownership of the Vulkan queue to the viewer after submission. Ultra Low Latency permits one outstanding presentation. An expired deadline uses the calibrated current time. If calibration fails, the worker waits on the CPU for any remaining time.
- Each Wayland feedback object carries the commit order, source motion and release details for its own image. The next callback frees a queue entry. A replacement's intended interval is measured from the confirmed preceding flip, even when that flip was unknown at submission. Lost feedback breaks the measurement chain.

### Recorded request comparison

The [clock check](fsr-timeline.md#compare-deadline-requests) used the complete gameplay recording below, 116 FPS, 120 Hz and a four-frame allowance. It holds the selected originals, packet times, decision times and recorded GPU completions fixed. It uses the same 21,748 matched ordinary intervals for both columns. The trace lacks per-frame HDR state, so the check assumes a continuous HDR format.

| Measure | Recorded requests | New source clock |
| --- | ---: | ---: |
| Adjacent deadline spacing outside ±500 µs or missing | 8,141 | 689 |
| Of those, pairs missing a deadline | 0 | 192 |
| Median first packet to requested deadline, present deadlines only | 16.588 ms | 19.599 ms |
| Recorded GPU completion after a nonzero deadline | 2,315 | 3,161 |
| No scheduled deadline, immediate submission | 0 | 609 |

The last two rows cover 24,832 originals. More requests follow the game's cadence, but some are too early for the recorded GPU work. The comparison cannot measure how earlier submission changes decode availability, swapchain waits, replacement choices or the compositor. Only a new hardware run can measure that tradeoff. Compare actual matched flip pacing, callback coverage, latency and queue drops with the same workload and settings. The offline single-pending simulator cannot evaluate timed FIFO.

## Earlier single-pending experiment

The following results predate timed FIFO. For this comparison on the current source set `SOOKI_TIMED_FIFO=0` for both runs, then vary `SOOKI_CORE_SLOTS` on Linux Wayland PyroWave playback with scheduled VRR and Ultra Low Latency.

- With whole-frame FSR enabled, Core VRR owns the timing of originals, replacements and recovery. It previews the next deadline for preparation and finalizes release using display feedback. A flip constrained by the refresh limit cannot reliably tell us how much sooner a frame could have displayed.
- Vulkan can prepare a projection offscreen without holding a swapchain image. A viable original can still win. Preparing a discarded frame consumes GPU time, so the planner budgets for both jobs.
- A worker handles timed presentation while the viewer can poll input. One presentation can be outstanding. The viewer synchronizes before reusing the renderer. The Wayland tracker compares adjacent original handoffs with confirmed flips and accounts separately for transitions into and out of replacements.

## Steam Deck measurements

[Per-run data in execution order](fsr-core-slots-deck.csv). Each fullscreen run used the same 1440p HDR PyroWave pan loop, 1,740 frames at 116 fps, 4K 120 Hz HDR VRR output and the installed Tsuki Flatpak runtime. The backend and pacing plugin ran from a temporary directory. The stress input adds 8 ms when the zero-based frame index modulo 20 is 16. No live network stream was involved. The revised build ran in a second batch, so GPU and compositor load could vary.

| Path | Delay | Flip pacing | Intervals over 1.5 periods | Recovery misses |
| --- | ---: | ---: | ---: | ---: |
| Existing, two runs | 8 ms | 99.3853% | 2 | 0/172 |
| First redesign, two runs | 8 ms | 94.7008% | 86 | 0/90 |
| Revised, two runs | 8 ms | 99.2677% | 5 | 42/184 |
| Revised with repair, one run | None | 99.4434% | 1 | No replacements |
| Revised without repair, one run | None | 99.1873% | 1 | No replacements |

The score is 100 × (1 − total loss / total evaluated time) over matched Wayland display intervals with ±500 µs tolerance. See [the loss calculation](fsr-pacing-investigation.md). Startup is included. Both baseline runs and both revised stress runs had a long first interval. The three additional long intervals occurred in the second revised run at original IDs 129, 165 and 288. Wayland feedback does not measure physical panel output.

The first redesign repeatedly missed delayed inputs when the fallback cost exceeded the original cost. The revision allows preparation while input is absent and limits phase correction at the refresh floor. The changes were tested together. In the revised stress runs, 399 of 402 ordinary flip misses had in-tolerance handoffs. Even the clean repair-enabled run had 241 such misses with zero replacements. This localizes most ordinary misses to the span between handoff and display feedback. It does not isolate GPU completion, compositor scheduling or scanout. The separate recovery regression warrants tracking the first original after each projection through those same stages.

### Reproduction

Use the ignored `direct_wayland_replay` test with `--ignored --nocapture` in a matching runtime. Set `SOOKI_TEST_PYROWAVE_1440P_420` to the clip (SHA-256 `e7e34f01f917d6e8f312fda828f737c227488aec40d79b6ee9d50d506c09c214`) and `SOOKI_TEST_REPAIR_ROOT` to the matching plugin directory.

```sh
export SDL_VIDEODRIVER=wayland SOOKI_FRAME_TIMING=1
export SOOKI_TEST_MOTION=all SOOKI_TEST_STEADY=1 SOOKI_TEST_NO_HUD=1
export SOOKI_TEST_VRR=1,4000,9995,300,500,1 SOOKI_TEST_FPS=116
export SOOKI_TEST_FRAMES=1740 SOOKI_TEST_MASTERING=1000 SOOKI_TEST_CONNECT_MS=1500
export SOOKI_TEST_DELAY_US=8000
```

Compare `SOOKI_CORE_SLOTS=0` and `1` with repair enabled. For clean controls use zero delay and compare an unset `SOOKI_TEST_DISABLE_REPAIR` with `1`. Use the final hardware counters. Intermediate checkpoints overlap.

## Offline comparison

The same three Deck input traces with recorded costs produced 99.0283% existing and 99.1187% revised in simulation. Misses fell from 18,616/203,269 to 15,878/203,282 and queue drops from six to two. Replacements rose from 2,896 to 3,966. Modeled p95 packet-to-flip latency fell on all three traces by 0.39–1.00 ms. Five other recordings slipped from 99.6960% to 99.6944%. The simulator models discarded work and assumes a 250 µs copy. These results do not reproduce the measured Deck ranking.

Run `bash scripts/replay-whole-frame.sh --self-test` with each value of `SOOKI_CORE_SLOTS` to check synthetic timing, hitch handling and trace validation.

## Live failure and variable-rate pixel correction

Regular Tsuki revision `5070119f809a` logged the Core VRR worker with replacements enabled on the Deck. The 116 FPS setting was a cap. The median interval between source timestamps was 12.022 ms and the 95th percentile was 22.511 ms. Unlike the steady pan, this stream repeatedly changed speed. The full trace (SHA-256 `3d26c690f4446eb8af188614c010d5e92b99cab7a9084909d1d586f8746e3d8e`) contains 187,443 records with zero reported loss, including 639 preparation and 124 selection events. There were 26,894 confirmed presentations and 85 requests without usable feedback.

**Matched flip pacing was 94.10678%** across 25,948 intervals (344.956 seconds evaluated). Ordinary intervals missed ±500 µs 9,265/21,748 times. Replacements missed 1,539/2,137 and the first returning originals missed 1,330/2,063. Of the ordinary misses, 4,433 had an in-tolerance handoff. Both application timing and the downstream presentation path contribute.

### Separate the time shown from the time of display

The old renderer always extrapolated one displacement per replacement. A displacement measured across 14.311 ms was applied to an 8.344 ms step at attempt 17824. The measured flip interval was 8.335 ms. Despite excellent display timing, a constant-velocity pan would move about 72% too far on pixels accepting that vector. Across the session, 1,777/2,137 matched replacements had a projection span error above 500 µs, including 455 whose flips met tolerance. This diagnoses the requested motion. Trace data alone cannot tell which pixels moved or whether the game kept moving at the same velocity.

In the new source, Core VRR projections use the elapsed time from the last original divided by the time between decoded originals. Fractional phases use the existing pixel reconstruction and stationary detail checks. Exact whole steps keep the fast path. If a new packet changes the intended time after speculative rendering, the stale image is ineligible and the original can proceed. Ordinary decoded frames still bypass reconstruction in this mode.

### Pixel and timing tests

Run the Vulkan test with a 10-bit 4:2:0 diagonal fixture after building the PyroWave targets.

```sh
fixture=$(mktemp)
target/pyro/fixture 1 0 "$fixture" diagonal
target/pyro/test_present projection "$fixture"
```

The 1440p source is rendered at 4K. Moving samples must differ by over 32 green codes between the two reference pictures. The test accepts a projection within 16 of the next decoded 10-bit green code. Fixed checks use exact packed pixel equality against the last original. The two projection modes alternate for 40 warmed GPU samples each on an RTX 4090.

| Source interval → requested step | Whole-step matches | Fractional matches | Fixed changes after correction | Median GPU time, whole → fractional |
| --- | ---: | ---: | ---: | ---: |
| 15 → 9 ms | 26,893 / 271,917 | 271,917 / 271,917 | 0 / 24,371 | 120 → 135 µs |
| 9 → 15 ms | 22,876 / 287,357 | 287,357 / 287,357 | 0 / 24,371 | 120 → 138 µs |

These are synthetic constant-velocity pixel checks. The same live packet input in the [cost replay](fsr-timeline.md) scored 95.09113% for the installed policy and 95.08181% with stale images rejected. Raising every modeled projection cost by 15% gave 95.01541%. This last run is a sensitivity check. Actual Deck GPU cost remains unmeasured. The timing model cannot score the visible effect of the pixel changes. The 99.95% pacing goal is still open.
