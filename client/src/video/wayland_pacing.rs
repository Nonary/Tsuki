// The Wayland tracker owns the loaded policy until its last callback is retired.
use super::{*, pacing_plugin::PacingPlugin};

pub(super) struct Request {
    pub presentation: Option<Presentation>,
    pub vrr: Option<VrrSettings>,
    pub ullm: bool,
    pub plugin: Option<crate::plugins::packaged::Arranged>,
    /// Outlives every tracker opened from this request.
    pub loaded: std::cell::RefCell<Option<PacingPlugin>>,
}

unsafe extern "C" {
    fn ml_feedback_schedule(
        tracker: *mut c_void,
        hz: i32,
        fps: i32,
        ullm: i32,
        pacing: i32,
        vrr: *const i32,
        fixed_budget: i32,
        path: *const c_char,
        table: *const c_void,
    ) -> i32;
    pub(super) fn ml_feedback_plan(
        tracker: *mut c_void,
        meta: *const FrameMeta,
        decoded: u64,
        start: u64,
        target: u64,
        period: u32,
        phase: u32,
        reconstructed: i32,
        overlap: u64,
    ) -> u64;
    fn ml_feedback_release(
        tracker: *mut c_void,
        target: u64,
        now: u64,
        lead: u64,
        earliest: u64,
        minimum: u64,
    ) -> u64;
    pub(super) fn ml_feedback_commit(tracker: *mut c_void, id: u64, submit: u64, ready: u64);
}

impl Request {
    pub fn requested(&self) -> bool {
        self.ullm
            || self.vrr.is_some_and(|v| v.0[0] == 1)
            || self.presentation.is_some_and(|p| p.pacing && p.vsync)
    }

    pub fn open(
        &self,
        canvas: &mut Canvas<Window>,
        mode: Mode,
    ) -> Result<(Option<WaylandFeedback>, bool, bool)> {
        let options = self.presentation.unwrap_or_default();
        let (feedback, active) = self.tracker(canvas.window(), mode)?;
        // With a Wayland gate the compositor supplies synchronization. Avoid a
        // second implicit EGL frame callback wait inside SDL_RenderPresent.
        if canvas.info().name == "opengl" && (self.presentation.is_some() || self.ullm) {
            let interval = i32::from(active == 0 && options.vsync);
            if unsafe { sdl2::sys::SDL_RenderSetVSync(canvas.raw(), interval) } != 0 {
                eprintln!("[display] swap interval {interval}: {}", sdl2::get_error());
            }
        }
        Ok((feedback, active != 0 && self.ullm, active == 2))
    }

    pub fn tracker(&self, window: &Window, mode: Mode) -> Result<(Option<WaylandFeedback>, i32)> {
        let options = self.presentation.unwrap_or_default();
        let mut feedback = None;
        let mut active = 0;
        if self.requested() && window.subsystem().current_video_driver() == "wayland" {
            let hz = window
                .display_index()
                .ok()
                .and_then(|i| window.subsystem().current_display_mode(i).ok())
                .map_or(0, |m| m.refresh_rate);
            let settings = self.vrr.map_or([0; 6], |v| v.for_stream(mode.fps));
            if let Some(ptr) = NonNull::new(unsafe { ml_feedback_open(window.raw().cast(), 1) }) {
                let tracker = WaylandFeedback(ptr);
                let mut plugin = self.loaded.borrow_mut();
                if plugin.is_none() && let Some(selected) = &self.plugin {
                    *plugin = PacingPlugin::load(selected).map_err(|e| {
                        crate::incident::warn("pacing.load", "Pacing plugin unavailable", e,
                            "Continuing without adaptive frame pacing")
                    }).ok();
                }
                active = unsafe {
                    ml_feedback_schedule(
                        ptr.as_ptr(),
                        hz,
                        mode.fps,
                        self.ullm.into(),
                        options.pacing.into(),
                        settings.as_ptr(),
                        self.vrr.is_some_and(VrrSettings::fixed_budget).into(),
                        plugin.as_ref().map_or(std::ptr::null(), PacingPlugin::planner),
                        plugin.as_ref().map_or(std::ptr::null(), PacingPlugin::table),
                    )
                };
                if let Some(plugin) = &mut *plugin { plugin.check(""); }
                if active != 0 {
                    feedback = Some(tracker);
                }
            }
        }
        Ok((feedback, active))
    }
}

// Keep the fine wait inside the requested hold. An early sleep return
// or a stationary/backwards clock must not turn it into a busy wait.
const FINE_WAIT_US: u64 = 100;
fn finish_hold(release: u64, mut clock: impl FnMut() -> u64) {
    let mut last = clock();
    let mut stalled = 0;
    while last < release && release - last <= FINE_WAIT_US && stalled < 64 {
        std::hint::spin_loop();
        let now = clock();
        if now < last {
            break;
        }
        stalled = if now == last { stalled + 1 } else { 0 };
        last = now;
    }
}

// Both presenters issue GPU work before this single admission wait. A repair
// proposal can also schedule a slot without a Wayland timing provider.
pub(super) fn wait_for_slot(
    gate: Option<&WaylandFeedback>,
    scheduled: bool,
    hud: &mut sdl_hud::Hud,
    repair: Option<&mut smoothing::Smoothing>,
    frame: &Frame,
    reconstructed: bool,
    minimum: u64,
    start: &mut u64,
) -> u64 {
    let (plan, period, phase, lead, earliest) = repair
        .as_ref()
        .map_or((0, 0, 0, 1600, 0), |r| (r.target, r.period, r.phase, r.lead, r.earliest));
    let mut target = plan;
    if let Some(f) = gate {
        target = unsafe {
            ml_feedback_plan(
                f.0.as_ptr(),
                &frame.1,
                frame.4,
                *start,
                target,
                period,
                phase,
                reconstructed.into(),
                repair.as_ref().map_or(0, |r| r.overlap),
            )
        };
    }
    let before = unsafe { ml_frame_clock() };
    if scheduled && let Some(f) = gate {
        hud.poll(f, true);
    }
    let now = unsafe { ml_frame_clock() };
    // Adjust this WSI request, not the source clock used by the next FSR slot.
    let present = if scheduled && let Some(f) = gate {
        unsafe { ml_feedback_release(f.0.as_ptr(), target, now, lead, earliest, minimum) }
    } else {
        target
    };
    let release = present.saturating_sub(lead);
    let paced = period != 0 && target == plan && plan != 0;
    if release > now {
        // Only finish an existing, accepted repair hold on the monotonic
        // clock. A scheduler wakeup can consume most of a 250 us tolerance.
        let fine = if paced || (minimum != 0 && present == minimum) { FINE_WAIT_US } else { 0 };
        let sleep = (release - now).saturating_sub(fine);
        if sleep != 0 {
            thread::sleep(Duration::from_micros(sleep));
        }
        if fine != 0 {
            finish_hold(release, || unsafe { ml_frame_clock() });
        }
    }
    let after = unsafe { ml_frame_clock() };
    if let Some(repair) = repair {
        if paced && release > now {
            repair.hold = now..release.min(after);
        }
        repair.target = target;
    }
    *start += after.saturating_sub(before);
    present
}

#[cfg(test)]
#[test]
fn fine_wait_stops_at_deadline_and_on_bad_clocks() {
    let mut now = 900;
    finish_hold(1000, || {
        now += 1;
        now
    });
    assert_eq!(now, 1000);
    for (start, step, reads) in [(800, 0, 1), (1001, 0, 1), (990, 0, 65), (990, 1, 2)] {
        let mut count = 0;
        finish_hold(1000, || {
            count += 1;
            assert!(count <= reads);
            start - count * step
        });
        assert_eq!(count, reads);
    }
}
