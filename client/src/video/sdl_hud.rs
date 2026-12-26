use super::*;

#[derive(Default)]
#[repr(C)]
pub(super) struct CaptureSample {
    pub client_us: u64,
    pub uncertainty_us: u64,
}

unsafe extern "C" {
    fn ml_stats_start(now: u64, settings: *const i32);
    pub(super) fn ml_stats_decode(now: u64, assembled: u64, start: u64);
    pub(super) fn ml_stats_render(now: u64, decoded: u64, start: u64, submit: u64, accepted: i32, repair: i32);
    fn ml_sdl_hud_open(renderer: *mut c_void, font: *const u8, len: i32) -> *mut c_void;
    fn ml_sdl_hud_timing(hud: *mut c_void) -> *mut c_void;
    fn ml_timing_submit(timing: *mut c_void, id: u64, submit: u64, meta: *const FrameMeta) -> CaptureSample;
    fn ml_timing_reset(timing: *mut c_void);
    fn ml_feedback_gate(tracker: *mut c_void, timing: *mut c_void);
    fn ml_feedback_poll_stats(tracker: *mut c_void, timing: *mut c_void);
    #[cfg(linux_pyrowave)]
    fn ml_sdl_hud_pixels(
        hud: *mut c_void,
        width: *mut i32,
        height: *mut i32,
        stride: *mut i32,
        revision: *mut u64,
    ) -> *const u32;
    fn ml_sdl_hud_close(hud: *mut c_void);
    fn ml_sdl_hud_draw(
        hud: *mut c_void,
        renderer: *mut c_void,
        now: u64,
        width: u32,
        height: u32,
        fps: i32,
        codec: *const c_char,
        tracker: *mut c_void,
    ) -> i32;
}

// Owned by SdlRenderer, which borrows the canvas for its entire lifetime.
pub(super) struct Hud {
    handle: Option<NonNull<c_void>>,
    pub enabled: bool,
    failed: bool,
    codec: CString,
    mode: Mode,
}

impl Hud {
    pub fn new(mode: Mode, profile: Profile, vrr: Option<VrrSettings>) -> Self {
        let settings = vrr.map(|v| v.for_stream(mode.fps));
        unsafe {
            ml_stats_start(
                ml_frame_clock(),
                settings.as_ref().map_or(std::ptr::null(), |v| v.as_ptr()),
            )
        };
        let name = match profile.0 {
            1 | 4 => "H.264",
            0x100..=0x800 => "HEVC",
            0x1000..=0x8000 => "AV1",
            _ => "PyroWave",
        };
        let depth = match (profile.ten(), profile.1) {
            (true, true) => " 10-bit HDR",
            (true, false) => " 10-bit SDR",
            _ => "",
        };
        let chroma = if profile.full() { " 4:4:4" } else { "" };
        let codec = format!("{name}{depth}{chroma}");
        #[cfg(test)]
        let codec = if std::env::var_os("SOOKI_TEST_TIMELINE").is_some() {
            let ullm = if std::env::var_os("SOOKI_TEST_DISABLE_ULLM").is_some() {
                "OFF"
            } else {
                "ON"
            };
            format!("{codec} | Replay ULLM {ullm}")
        } else {
            codec
        };
        Self {
            handle: None,
            enabled: false,
            failed: false,
            mode,
            codec: CString::new(codec).unwrap(),
        }
    }

    pub fn reset(&mut self) {
        if let Some(h) = self.handle {
            unsafe { ml_timing_reset(ml_sdl_hud_timing(h.as_ptr())) };
        }
    }

    pub(super) fn sample(&mut self, id: u64, submit: u64, meta: Option<&FrameMeta>, trace: bool) -> CaptureSample {
        let timing = self.timing_ptr();
        if timing.is_null() && !trace {
            return CaptureSample::default();
        }
        unsafe { ml_timing_submit(timing, id, submit, meta.map_or(std::ptr::null(), std::ptr::from_ref)) }
    }

    pub(super) fn timing_ptr(&mut self) -> *mut c_void {
        self
            .handle
            .filter(|_| self.enabled)
            .map_or(std::ptr::null_mut(), |h| unsafe {
                ml_sdl_hud_timing(h.as_ptr())
            })
    }

    pub fn poll(&mut self, tracker: &WaylandFeedback, gate: bool) {
        let timing = self.timing_ptr();
        if gate {
            unsafe { ml_feedback_gate(tracker.0.as_ptr(), timing) };
        } else {
            unsafe { ml_feedback_poll_stats(tracker.0.as_ptr(), timing) };
        }
    }

    pub fn draw(&mut self, canvas: &mut Canvas<Window>, tracker: Option<&WaylandFeedback>) -> i32 {
        self.raster(canvas.raw().cast(), tracker)
    }

    #[cfg(linux_pyrowave)]
    pub fn pixels(
        &mut self,
        tracker: Option<&WaylandFeedback>,
    ) -> (*const u32, i32, i32, i32, u64) {
        self.raster(std::ptr::null_mut(), tracker);
        if self.enabled
            && !self.failed
            && let Some(h) = self.handle
        {
            let (mut w, mut hgt, mut stride, mut revision) = (0, 0, 0, 0);
            let ptr = unsafe {
                ml_sdl_hud_pixels(h.as_ptr(), &mut w, &mut hgt, &mut stride, &mut revision)
            };
            return (ptr, w, hgt, stride, revision);
        }
        (std::ptr::null(), 0, 0, 0, 0)
    }

    fn raster(&mut self, renderer: *mut c_void, tracker: Option<&WaylandFeedback>) -> i32 {
        if !self.enabled || self.failed {
            return 0;
        }
        static FONT: &[u8] = include_bytes!("../../assets/ModeSeven.ttf");
        // The font stays resident for the lifetime of the native FreeType face.
        if self.handle.is_none() {
            self.handle = NonNull::new(unsafe {
                ml_sdl_hud_open(renderer, FONT.as_ptr(), FONT.len() as i32)
            });
        }
        let bottom = self.handle.map_or(-1, |h| unsafe {
            ml_sdl_hud_draw(
                h.as_ptr(),
                renderer,
                ml_frame_clock(),
                self.mode.width,
                self.mode.height,
                self.mode.fps,
                self.codec.as_ptr(),
                tracker.map_or(std::ptr::null_mut(), |f| f.0.as_ptr()),
            )
        });
        if bottom < 0 {
            self.failed = true;
            eprintln!("[stats] overlay disabled: {}", sdl2::get_error());
            return 0;
        }
        bottom
    }
}

impl Drop for Hud {
    fn drop(&mut self) {
        if let Some(h) = self.handle {
            unsafe { ml_sdl_hud_close(h.as_ptr()) };
        }
    }
}
