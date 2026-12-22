#include "sdl_timing.h"
#include "capture_clock.h"
#include "../../sdk/modules/client/qt-vrr/app/streaming/video/ffmpeg-renderers/pacer/capturelatency.h"
#include <cstdio>
#include <cstring>
#include <new>

// One SDL presentation thread owns the history. Reuse Moonlight's bounded
// per-ID records, freshness limits and percentile/coverage calculations.
struct SdlTiming {
    CaptureLatency capture, modeled;
    M7CaptureClock previous{};
    uint64_t host = 0;
};
SdlTiming *ml_timing_open() { return new (std::nothrow) SdlTiming; }
void ml_timing_close(SdlTiming *t) { delete t; }
void ml_timing_reset(SdlTiming *t) {
    t->capture.clear();
    t->modeled.clear();
    t->host = 0;
}

M7CaptureSample ml_timing_submit(SdlTiming *t, uint64_t id, uint64_t submit, const M7FrameMeta *meta) {
    Overlay::TimingGraphInput g{};
    g.submitted = g.idValid = true;
    g.submissionId = id;
    g.submissionUs = submit;
    if (!meta) return {};
    M7CaptureClock clock{};
    uint64_t mapped;
    const auto host = meta->capture_host_us;
    if (host && ml_capture_clock(host, &clock) &&
        CaptureLatency::mapCaptureTime(host,clock.offset_us,mapped) && mapped <= submit &&
        submit-mapped < 5000000) {
        if (!t) return {mapped,clock.uncertainty_us};
        const auto distance = host < t->host ? t->host-host : host-t->host;
        if (t->host && (clock.generation != t->previous.generation ||
            std::abs((long double)clock.offset_us - t->previous.offset_us) >
            (long double)clock.uncertainty_us + t->previous.uncertainty_us + distance / 2000.L))
            t->capture.clear();
        t->previous = clock;
        t->host = host;
        t->capture.record(g, host, clock.offset_us, clock.uncertainty_us, 0);
        return {mapped,clock.uncertainty_us};
    } else if (t) {
        if (host) { t->capture.clear(); t->host = 0; }
        if (meta->modeled_lead_us && meta->receive_us > meta->modeled_lead_us)
            t->modeled.record(g, meta->receive_us-meta->modeled_lead_us, 0, 0, 0);
    }
    return {};
}

void ml_timing_display(SdlTiming *t, uint64_t id, uint64_t timestamp, uint64_t error, int hardware) {
    Overlay::TimingGraphInput g{};
    g.displayValid = true;
    g.displayId = id;
    g.displayUs = timestamp;
    using Vrr13::PresentationTimeKind;
    const auto kind = hardware ? PresentationTimeKind::DisplayEvent : PresentationTimeKind::DisplayEstimate;
    t->capture.record(g, 0, 0, 0, error, kind);
    t->modeled.record(g, 0, 0, 0, error, kind);
}

void ml_timing_compact(SdlTiming *t, uint64_t now, const M7PolicyStats *policy,
                       const M7PacingScore *score, const M7DisplayHud *displayHud, int32_t flip, M7CompactText *compact) {
    using Vrr13::PresentationTimeKind;
    M7CaptureClock clock{};
    if (t->host && (!ml_capture_clock(0, &clock) || clock.generation != t->previous.generation)) {
        t->capture.clear();
        t->host = 0;
    }
    auto s = t->capture.stats(now);
    bool modeled = false;
    if (!s.valid || s.displayKind == PresentationTimeKind::Unavailable) {
        const auto fallback = t->modeled.stats(now);
        if (fallback.valid && (!s.valid || fallback.displayKind != PresentationTimeKind::Unavailable)) {
            s = fallback;
            modeled = true;
        }
    }
    M7CaptureStats capture{};
    if (s.valid) {
        const bool matched = s.displayKind != PresentationTimeKind::Unavailable;
        capture.median_us = s.medianUs;
        capture.p95_us = s.p95Us;
        capture.uncertainty_us = s.uncertaintyUs;
        capture.eligible = s.eligible;
        capture.displayed = s.displayed;
        capture.endpoint = matched ? (modeled ? M7_CAPTURE_MODELED_RENDER : M7_CAPTURE_DISPLAY)
                                   : (modeled ? M7_CAPTURE_MODELED_SUBMIT : M7_CAPTURE_SUBMIT);
    }
    ml_stats_compact_score(policy, score, displayHud, &capture, nullptr, flip, compact);
    if (!s.valid) compact->latency[0] = 0;
    else {
        const auto kind = s.displayKind;
        const char *end = kind == PresentationTimeKind::DisplayEvent ? "OS flip" :
                          kind == PresentationTimeKind::DisplayEstimate ? "estimated flip" : "submit only";
        const size_t len = std::strlen(compact->latency);
        std::snprintf(compact->latency+len,sizeof compact->latency-len,
                      " | 5 s, %s%s",modeled ? "modeled start, " : "",end);
    }
}
