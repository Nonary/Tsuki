//! Link and use Tsuki's public API exactly as a downstream application would.
use moonlight_7::{PresentHook, Submission, timing_feed::StatsLayout, with_present_hook};

struct Overlay;

impl<'a> PresentHook<&'a mut Vec<u8>, ()> for Overlay {
    fn submit(
        &mut self,
        frame: &'a mut Vec<u8>,
        next: impl FnOnce(&'a mut Vec<u8>) -> Result<Submission, ()>,
    ) -> Result<Submission, ()> {
        frame.extend(StatsLayout::default().renderer_bytes());
        next(frame)
    }
}

#[test]
fn present_borrowed_frame_with_timing_layout() {
    let mut frame = vec![1];
    let sink = |frame: &mut Vec<u8>| {
        assert_eq!(frame, &[1, 100, 6, 10, 11, 0, 0]);
        Ok(Submission::Accepted)
    };
    assert_eq!(
        with_present_hook(sink, Overlay)(&mut frame),
        Ok(Submission::Accepted)
    );
}
