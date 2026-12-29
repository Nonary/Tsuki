// Headless SDK fixture compiled once for both the trusted and worker tests.
// A session succeeds only if both roles receive the requested game profile.
// The provider has no network, device, file or environment dependencies.
#include "stream_provider.h"
#include <stdlib.h>
#include <string.h>

static void *create(const StreamingOpenV1 *args) {
    if (!args || args->window || args->size < sizeof(*args)) return NULL;
    return calloc(1, 1);
}

static void reset(void *state) { *(uint8_t *)state = 0; }

static int matches(const uint8_t *p, size_t n, const char *part) {
    const size_t len = strlen(part);
    if (!p || len > n) return 0;
    for (size_t i = 0; i <= n - len; ++i)
        if (!memcmp(p + i, part, len)) return 1;
    return 0;
}

static uint8_t profile(const uint8_t *request, size_t size) {
    // These fixtures use compact SDK-generated JSON with a fixed app/host.
    if (!matches(request, size, "\"address\":\"demo:7\"") ||
        !matches(request, size, "\"app\":\"42\"") ||
        !matches(request, size, "\"host\":\"a\"")) return 0;
    if (matches(request, size, "\"width\":1920") && matches(request, size, "\"height\":1080") &&
        matches(request, size, "\"fps\":90") && matches(request, size, "\"bitrate_kbps\":20000"))
        return 1;
    if (matches(request, size, "\"width\":2560") && matches(request, size, "\"height\":1440") &&
        matches(request, size, "\"fps\":60") && matches(request, size, "\"bitrate_kbps\":40000"))
        return 2;
    return 0;
}

static int32_t command(void *state, const char *op, const uint8_t *args, size_t n,
                       StreamingWriteV1 write, void *out) {
    (void)state;
    if (!strcmp(op, "authorize")) {
        const uint8_t chosen = profile(args, n);
        return chosen ? write(out, &chosen, 1) : -3;
    }
    if (!matches(args, n, "\"demo:7\"")) return -4;
    const char *reply = NULL;
    if (!strcmp(op, "ui-status-v1")) reply = "paired 61";
    else if (!strcmp(op, "ui-library-v3"))
#ifdef TEST_LIBRARY_VIEW
        reply = "{\"identity\":\"a\",\"name\":\"Room\",\"idle\":false,\"apps\":["
                "{\"id\":\"u\",\"name\":\"Kept\",\"running\":false},"
                "{\"id\":\"42\",\"name\":\"Co-op: Maze\",\"running\":false},"
                "{\"id\":\"43\",\"name\":\"Tools: Settings\",\"running\":false},"
                "{\"id\":\"44\",\"name\":\"Tools: Active\",\"running\":true},"
                "{\"id\":\"45\",\"name\":\"Tools: Private\",\"running\":false}]}";
#else
        reply = "{\"identity\":\"a\",\"name\":\"Room\",\"idle\":true,"
                "\"apps\":[{\"id\":\"42\",\"name\":\"Example\",\"running\":false}]}";
#endif
    return reply ? write(out, (const uint8_t *)reply, strlen(reply)) : -5;
}

static int32_t negotiate(void *state, const uint8_t *request, size_t n,
                         const uint8_t *ticket, size_t bytes,
                         StreamingWriteV1 write, void *out) {
    if (bytes != 1 || !ticket || !*ticket || *ticket != profile(request, n)) return -6;
    *(uint8_t *)state = 1;
    static const uint8_t reply[] = "{\"video\":null}";
    return write(out, reply, sizeof(reply) - 1);
}

static int32_t start(void *state, const StreamingStreamIoV1 *io) {
    if (*(uint8_t *)state != 1 || !io || io->version != 1 || io->stopped(io->context)) return -7;
    *(uint8_t *)state = 2;
    return 0;
}

static int32_t pump(void *state, const StreamingStreamIoV1 *io, uint64_t wait) {
    if (*(uint8_t *)state != 2 || !wait) return -8;
    return io->now_us() ? 1 : 0;
}

static int32_t event(void *state, const StreamingStreamIoV1 *io, const uint8_t *json, size_t bytes) {
    return state && io && json && bytes ? 0 : -9;
}

static void stop(void *state, const StreamingStreamIoV1 *io) {
    (void)io;
    reset(state);
}

#define BASE(role, type) {.version = STREAMING_MEDIA_ABI, .size = sizeof(type), .contract = role "/1", \
    .id = "core." role ".launcher-test", .open = create, .close = free, .reset = reset}

STREAMING_MEDIA_EXPORT const StreamingMediaV1 *streaming_get_provider_v1(const char *contract) {
    static const StreamingHostProviderV1 host = {BASE("host-provider", StreamingHostProviderV1), command};
    static const StreamingSessionProviderV1 session = {
        BASE("session-provider", StreamingSessionProviderV1), negotiate, start, pump, event, stop};
    if (!strcmp(host.base.contract, contract)) return &host.base;
    if (!strcmp(session.base.contract, contract)) return &session.base;
    return NULL;
}
