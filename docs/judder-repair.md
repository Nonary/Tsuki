# FSR Frame Smoothing

Turn on **Settings → Video → FSR Frame Smoothing** to help absorb microstuttering and judder in games with uneven frame pacing. Smoothing normally keeps the original frame count. On eligible Vulkan streams it can insert predicted pictures during a short stall. Windows uses scheduled VRR for full smoothing. Linux uses Vulkan for PyroWave and SDL OpenGL for other supported codecs. Both paths can run on a fixed-refresh display. Allow one extra frame of latency. Actual delay varies with frame delivery and GPU work. The switch is off by default, applies to all hosts and saves immediately. Reconnect to apply changes. Turning it off bypasses the repair module, including its scheduling and pixel correction. **Smooth VRR timing** remains an independent option for adjusting ordinary VRR timestamps.

**Video → VRR → Frame interval tolerance (ms)** sets the timing window for each host. In the phase-based smoother, a picture at least 0.50 ms early or late can trigger correction at the default tolerance. A smaller tolerance can increase GPU work and motion artifacts. A stream without a VRR profile uses 0.50 ms. Starting in version 0.3.1, the plugin ignores the old separate threshold. Existing users keep their On or Off choice.

**Plugins → FSR Frame Smoothing** edits the same switch. Choose **Save settings** to commit the change. Pressing Back with unsaved changes focuses Save. Choose **Discard** to leave the saved value unchanged.

## What the 99.50% target means

This section describes the phase planner, not the whole-frame replacement path below. Starting with FSR Frame Smoothing 0.3.14 and Core VRR 1.6.3, FSR aims to keep **199 of every 200 real handoff intervals** inside the selected tolerance on scheduled VRR. This target is independent of the saved VRR smoothness goal. The [overlay score](#pacing-score) weights excess timing error by interval duration. Neither measure guarantees the same result at the panel.

FSR compares consecutive successful handoffs with the motion between their pictures. It uses the requested shader phase for a reconstruction and the original RTP timestamp for an unchanged picture. An error exactly at the tolerance counts as a miss. A source break or failed submission restarts the measurement. Predictions and fixed-refresh playback do not train this reserve.

After each block of 200 intervals, two or more misses including a late interval request another 0.5 ms of reserve, up to 1 ms extra. One miss leaves it unchanged. A clean block gives back 0.5 ms. The scheduler moves toward the new reserve gradually, within the existing single hold and 25 ms deadline limit. It never waits for a future source frame.

## Linux and Steam Deck

With FSR off, Wayland presents each original using Core VRR’s deadline, subject to the queue and packet-age limits. [Predictive timed FIFO](presentation-timing.md#adaptive-playout-on-wayland) uses one clock for both modes. With FSR enabled it can use a projection to cover a stall. Confirmed projections count toward the pressure that grows the buffer. The timed FIFO HUD includes confirmed projections and returns. Wayland estimates can still appear in latency telemetry.

## Pacing score

With Frame Smoothing enabled, open the performance overlay with **Ctrl+Alt+Shift+S**.
On the Deck with PyroWave, scheduled Wayland VRR, Core VRR 1.6.5 and
FSR Frame Smoothing 0.3.17, the overlay can show these figures.

```text
Adaptive buffer: 1.50 ms | Submit to flip (median): 4.00 ms | Pixels changed 1.00%
Smoothness: 99.87% | Goal: 99.50% | FSR est. +0.12 pp | Passes 12.5% | Edited 5.0%
```

* **Passes** is the share of successfully submitted real frames that ran the
  shader. A timing adjustment alone does not count.
* **Edited** is the share of completed real frames where FSR changed at least
  one video pixel. A shader can keep the entire original.
* **Pixels changed** is the fraction of all video pixels that changed, including
  frames that bypassed the shader in the denominator. The GPU compares the
  reconstructed RGB with the original at 8-bit SDR or 10-bit HDR precision
  before overlays. A one-code change counts even if it is hard to see.
  The counters arrive two frames after submission. Extra stall predictions
  are excluded. Hardware without the required fragment operations shows
  only shader activity. On fixed refresh the counts cover the session.
* **FSR est.** is the assisted handoff score minus the estimated ordinary
  VRR handoff score in percentage points.
  A second instance of the same timing controller uses the original input,
  smoothing settings and readiness observations. It observes real handoffs
  when running unassisted. During a repair it models the ordinary deadline,
  submission lead and preceding handoff without the FSR hold. Starting in
  Core VRR 1.6.6 it applies the same observed delay after the planned release
  to both paths. Identical handoff sequences with the same intended intervals
  contribute zero to the difference. A negative value means the assisted score fell
  below the ordinary estimate. Earlier repairs can affect the rolling score
  even while the shader is idle. GPU service and packet delivery still come
  from the current run. This estimates the
  combined scheduling and reconstruction effect on the score. It cannot
  reproduce a separate FSR-off run or measure perceived improvement.
  On paths labeled **Motion vs RTP** the older comparison holds handoff
  times fixed and substitutes original timestamps next to shader passes.

On this Deck path the first second of scored intervals runs on ordinary VRR.
The planner compares paired ordinary and assisted misses in one-second
blocks. It starts repair after at least two ordinary misses in a block
that exceeds the saved budget. Four quiet blocks return to ordinary VRR.
If assisted misses exceed ordinary misses by more than the block budget,
the next block runs unassisted. Stall prediction remains separate.

The [pacing score](presentation-timing.md#score-accounting) counts one
miss per displayed interval outside the tolerance around its intended duration. Confirmed presentations take priority
when available. The comparison estimates ordinary scheduling during an
intervention. An accepted repair period sets the reference for both playback windows. The original RTP still drives delivery analysis.
Older pacing providers keep their
previous scoring behavior. The Windows rebuild installer checks the bundled pair
with `plugins check-pacing --require-timing-proposals`. The stream log should
show `timing proposals true` and `FSR Frame Smoothing active` when enabled.
During scheduled VRR playback, `[judder] pacing score` reports the same
rolling score as the overlay, along with the evaluated time, goal, tolerance,
shader pass count and estimated contribution when available. With FSR disabled,
the updated backend logs the ordinary score and marks the entry `FSR off`.
A timing candidate is a source phase error. A shader pass attempts a correction.
Neither counter measures how many deadlines the presenter met.
