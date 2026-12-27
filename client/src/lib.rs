//! Keep the existing Rust import path for downstream applications.
// Link the implementation for consumers that only use the library target.
extern crate streaming_abi as _;
pub use streaming_sdk::presentation::{PresentHook, Submission, timing_feed, with_present_hook};
