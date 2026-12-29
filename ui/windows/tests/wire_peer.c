/*
 * Synthetic peer for the host's real isolated display protocol. This test
 * draws a single blank RGB32 frame and speaks only the fixed fixture RPCs.
 * Windows uses no external CRT, Qt, USER32 or other desktop services. The Linux
 * launcher fixture invokes the same state machine after verifying confinement.
 */
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
static int confined(void) {
    BOOL in_job = FALSE;
    HANDLE token;
    DWORD container = 0, count = 0;
    TOKEN_ELEVATION elevation;
    TOKEN_GROUPS caps;
    static struct {
        TOKEN_MANDATORY_LABEL label;
        BYTE sid[SECURITY_MAX_SID_SIZE];
    } integrity;
    int ok;
    if (!IsProcessInJob(GetCurrentProcess(), NULL, &in_job) || !in_job ||
        GetFileType(GetStdHandle(STD_INPUT_HANDLE)) != FILE_TYPE_PIPE ||
        GetFileType(GetStdHandle(STD_OUTPUT_HANDLE)) != FILE_TYPE_PIPE ||
        !OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return 0;
    ok = GetTokenInformation(token, TokenIsAppContainer, &container, sizeof container, &count) &&
         container == 1 &&
         GetTokenInformation(token, TokenElevation, &elevation, sizeof elevation, &count) &&
         !elevation.TokenIsElevated &&
         GetTokenInformation(token, TokenCapabilities, &caps, sizeof caps, &count) &&
         caps.GroupCount == 0 &&
         GetTokenInformation(token, TokenIntegrityLevel, &integrity, sizeof integrity, &count) &&
         IsWellKnownSid(integrity.label.Label.Sid, WinLowLabelSid);
    CloseHandle(token);
    return ok;
}
static unsigned receive(char *buffer, unsigned size) {
    DWORD n = 0;
    return ReadFile(GetStdHandle(STD_INPUT_HANDLE), buffer, size, &n, NULL) ? n : 0;
}
static unsigned transmit(const char *buffer, unsigned size) {
    DWORD n = 0;
    return WriteFile(GetStdHandle(STD_OUTPUT_HANDLE), buffer, size, &n, NULL) ? n : 0;
}
#else
#include <errno.h>
#include <unistd.h>
static unsigned receive(char *buffer, unsigned size) {
    ssize_t n;
    do { n = read(STDIN_FILENO, buffer, size); } while (n < 0 && errno == EINTR);
    return n > 0 ? (unsigned)n : 0;
}
static unsigned transmit(const char *buffer, unsigned size) {
    ssize_t n;
    do { n = write(STDOUT_FILENO, buffer, size); } while (n < 0 && errno == EINTR);
    return n > 0 ? (unsigned)n : 0;
}
#endif

static int send_all(const char *data, unsigned size) {
    while (size) {
        unsigned n = transmit(data, size);
        if (!n || n > size) return 0;
        data += n;
        size -= n;
    }
    return 1;
}

static char line[2 * 1024 * 1024 + 1];
static int next_line(void) {
    static char buffer[8192];
    static unsigned offset, size;
    unsigned n = 0;
    while (n < sizeof line) {
        if (offset == size) {
            offset = 0;
            size = receive(buffer, sizeof buffer);
            if (!size) return 0;
        }
        line[n] = buffer[offset++];
        if (line[n] == '\n') {
            line[n] = '\0';
            return 1;
        }
        ++n;
    }
    return 0;
}

/* Only inspect exact tokens in host-produced compact JSON for this fixture.
 * This is not an input parser for production requests. */
static int contains(const char *token) {
    const char *p = line;
    while (*p) {
        unsigned i = 0;
        while (token[i] && p[i] == token[i]) ++i;
        if (!token[i]) return 1;
        ++p;
    }
    return 0;
}

static int header(uint32_t width, uint32_t height) {
    static unsigned char bytes[8];
    unsigned i;
    for (i = 0; i < 4; ++i) {
        bytes[i] = (unsigned char)(width >> (8 * i));
        bytes[i + 4] = (unsigned char)(height >> (8 * i));
    }
    return send_all((const char *)bytes, sizeof bytes);
}
static int packet(const char *text, unsigned size) {
    return header(0, size) && send_all(text, size);
}
#define SEND(text) packet(text, (unsigned)sizeof(text) - 1)
#define PEER "core.launcher-ui.wire"
#define RPC(seq, action, data) \
    SEND("{\"kind\":\"rpc\",\"body\":{\"op\":\"launcher.action/1\",\"seq\":" seq \
         ",\"action\":\"" action "\",\"body\":" data "}}")
#define SAVE(seq, ip, game, video) \
    RPC(seq, "saveStream", "{\"ep\":\"" ip "\",\"app\":\"" game "\",\"patch\":{\"video\":" video "}}")
#define HOST "192.0.2.4"
#define NEW "{\"kbps\":21000}"

static int frame(int first) {
    static const char pixels[640 * 360 * 4] = {0};
    if (!first) return SEND("{\"kind\":\"same\"}");
    return contains("\"w\":640") && contains("\"h\":360") &&
           header(640, 360) && send_all(pixels, sizeof pixels);
}

/* Each additional sequence runs in a fresh worker. A trusted test driver
 * sends one "right" gesture per new review, after returning focus to the
 * host. That gesture can arrive before an asynchronous reply. */
enum Event { ADVANCE, REPLY, DONE, PAIRED, MISMATCH, CONFIGURED, DECLINED,
             BANDWIDTH, MEASURED, EXPIRED, SAVED, EDITED, HOTPLUG, SCAN_DONE,
             ARTWORK, LIVE, PROBING, STOPPED_PROBE, DECODER_BACK };
static int pending, snapshot, network_message, probed, operation_reply, started, public_fields;
static int unavailable, page_version, navigation;
static int topology, inherited, candidates, covers, cover_session, stream_state, stopping;
static char cover_png[4096];
static char seat[33], previous_seat[33];
#define REPEAT4(x) x x x x
#define REVISION(x) REPEAT4(REPEAT4(REPEAT4(x)))
#define OTHER_PAGE "core.video-filter.other"

/* Every provider snapshot is host-produced compact JSON. No private
 * manager status or sibling edit token can travel with the projections. */
static int projection(void) {
    const char *revision;
    if (contains("manager-only") || contains("fixture_stale") || contains("fixture_unavailable") ||
        contains("privateNote") || contains(REVISION("e"))) return 0;
    if (!contains("\"op\":\"plugins\"")) return 1;
    if (contains("\"ok\":false")) {
        ++unavailable;
        return !contains("\"providers\":") && !contains("\"settingsPages\":");
    }
    if (!contains("\"providers\":[") || !contains("\"settingsPages\":[") ||
        !contains("\"id\":\"" PEER "\"") || !contains("\"id\":\"" OTHER_PAGE "\"") ||
        !contains("\"name\":\"Wire panel\"") || !contains("\"name\":\"Other panel\"") ||
        !contains("\"packaged\":true") || !contains("\"version\":\"1.0.0\"") ||
        !contains("\"contract\":\"launcher-ui/1\"") || !contains("\"kind\":\"boolean\"") ||
        !contains("\"key\":\"compact\"") || contains("\"installed\":") ||
        contains("\"repositories\":") || contains("\"code\":") || contains("\"message\":")) return 0;
    revision = strstr(line, "\"revision\":\"");
    if (!revision || strstr(revision + 1, "\"revision\":\"")) return 0;
    if (contains("\"revision\":\"" REVISION("1") "\"")) page_version = 1;
    else if (contains("\"revision\":\"" REVISION("2") "\"")) page_version = 2;
    else if (contains("\"revision\":\"" REVISION("3") "\"")) page_version = 3;
    else if (contains("\"revision\":\"" REVISION("4") "\"")) page_version = 4;
    else return 0;
    return (page_version == 4) == (contains("\"config\":{\"compact\":true}") &&
                                  contains("\"overridden\":[\"compact\"]"));
}

static const char *read_alias(const char *data, const char *key, char *buffer) {
    const char *id = strstr(data, key);
    if (!id) return NULL;
    id += strlen(key);
    if (strspn(id, "0123456789abcdef") != 32 || id[32] != '"') return NULL;
    memcpy(buffer, id, 32);
    buffer[32] = 0;
    return id + 33;
}

static int event(enum Event wanted) {
    if (wanted == ADVANCE && pending) {
        pending = 0;
        return 1;
    }
    while (next_line()) {
        if (!projection()) return 0;
        if (contains("tracing") || contains("02:12:34:56:78:") || contains("private diagnostic") ||
            contains("0123456789abcdef0123456789abcdef") || contains("\"proof\":") ||
            contains("\"private\":") || contains("secret") || contains("HTTPS port 47984") ||
            contains("Enter PIN") || contains("ui-pair-qr") || contains("0101010101010101") ||
            contains("\"8765\"") || contains("PIN 8765") || contains("\"pin\":") ||
            contains("pairingPin") || contains("pairingQr") ||
            contains("core.fixture") || contains("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa") ||
            contains("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb") ||
            contains("cccccccccccccccccccccccccccccccc") ||
            contains("dddddddddddddddddddddddddddddddd")) return 0;
        if (contains("\"kind\":\"frame\"")) {
            if (!frame(0)) return 0;
        } else if (contains("\"kind\":\"button\"")) {
            if (!contains("\"button\":\"right\"") || pending) return 0;
            if (wanted == ADVANCE) return 1;
            pending = 1;
        } else if (contains("\"kind\":\"rpc\"")) {
            if (contains("\"op\":\"launcher.reply/1\"")) return wanted == REPLY;
            if (contains("\"op\":\"sceneSettings.reply/1\"")) return wanted == EDITED;
            if (contains("\"op\":\"done\"")) return wanted == DONE;
            if (contains("\"op\":\"launcher.controllersChanged/1\"")) {
                if (++topology != 1 || contains("\"id\":") || contains("\"controllers\":")) return 0;
                if (wanted == HOTPLUG) return 1;
            }
            if (contains("\"op\":\"profiles/1\"")) {
                if (!contains("\"profiles\":{\"" HOST "\":") || !contains("\"overlay\":true") ||
                    !contains("\"kbps\":18000")) return 0;
                ++inherited;
            }
            if (contains("\"op\":\"candidate\"")) {
                if (++candidates != 1 || !contains("\"ep\":\"192.0.2.8\"") ||
                    !contains("\"name\":\"Synthetic PC 8\"")) return 0;
            }
            if (contains("\"op\":\"finished\"")) return wanted == SCAN_DONE;
            if (contains("\"op\":\"artwork\"")) {
                const char *png = strstr(line, "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAIIAAACC");
                size_t size;
                if (!cover_session || !png || !contains("\"generation\":1") || !contains("\"identity\":\"63\"") ||
                    !contains("\"id\":\"42\"") || contains("file:") || ++covers > 2) return 0;
                size = strcspn(png, "\"");
                if (size >= sizeof cover_png || size < 100) return 0;
                if (covers == 1) memcpy(cover_png, png, size);
                else if (size != strlen(cover_png) || memcmp(cover_png, png, size)) return 0;
                if (wanted == ARTWORK) return 1;
            }
            if (contains("\"op\":\"stageChanged\"") && contains("\"stage\":\"Starting\""))
                stream_state = 1;
            if (contains("\"op\":\"launchWarning\"") && contains("\"code\":\"notice\"") &&
                stream_state == 1) stream_state = 2;
            if (contains("\"op\":\"streamConnected\"") && wanted == LIVE) return stream_state == 2;
            if (contains("\"op\":\"snapshot\"") && contains("\"appid\":\"42\"") &&
                contains("\"ep\":\"" HOST "\"") &&
                contains(cover_session ? "\"identity\":\"63\"" : "\"identity\":\"61\"")) {
                ++snapshot;
                memcpy(previous_seat, seat, sizeof seat);
                seat[0] = 0;
                if (contains("\"generation\":\"") && !contains("\"generation\":\"\"") &&
                    !read_alias(line, "\"generation\":\"", seat)) return 0;
                if (seat[0] && contains("\"state\":\"local\"") &&
                    contains("\"fields\":{\"Hint\":[\"one\",\"two\"]}") &&
                    contains("\"overflow\":[\"LongList\"]")) public_fields = 1;
            }
            if (contains("\"op\":\"message\"") &&
                contains("Test infrastructure unreachable; the result is inconclusive."))
                network_message = 1;
            if (contains("\"op\":\"message\"") &&
                contains("Unverified PC response. Game running. Reports paired.")) probed = 1;
            if (contains("\"op\":\"operationReply\"") && contains("\"status\":409") &&
                contains("\"body\":\"616263\"")) operation_reply = 1;
            if (contains("\"op\":\"startFields\"") &&
                contains("\"Hint\":[\"one\",\"two\"]")) started = 1;
            if (wanted == PAIRED && contains("\"op\":\"availability\"") &&
                contains("\"ep\":\"" HOST "\"") && contains("\"identity\":\"61\"") &&
                contains("\"state\":\"paired\"")) return 1;
            if (contains("\"op\":\"calibration.state/1\"")) {
                if (wanted == MISMATCH && contains("\"generation\":1") &&
                    contains("\"canProbe\":false") && contains("Choose a saved, paired PC")) return 1;
                if (!contains("\"generation\":2") || !contains("\"ep\":\"" HOST "\"")) continue;
                if (wanted == CONFIGURED && contains("\"canProbe\":true")) return 1;
                if (wanted == DECLINED && contains("Calibration request declined.")) return 1;
                if (wanted == PROBING && contains("\"busy\":true") && contains("\"stopping\":false"))
                    return 1;
                if (wanted == STOPPED_PROBE && contains("\"stopping\":true")) stopping = 1;
                if (wanted == STOPPED_PROBE && stopping && contains("\"busy\":false") &&
                    contains("\"bandwidthReady\":false") && contains("\"resultsReady\":false")) return 1;
                if (wanted == DECODER_BACK && contains("\"bandwidthReady\":true") &&
                    contains("\"resultsReady\":false") && !contains("\"wire\":95000")) return 1;
                if (wanted == BANDWIDTH && contains("\"bandwidthReady\":true") &&
                    contains("\"usable\":100000")) return 1;
                if (wanted == MEASURED && contains("\"resultsReady\":true") &&
                    contains("\"wire\":95000") && contains("\"ms\":19")) return 1;
                if (wanted == EXPIRED && contains("The measurement was no longer current.")) return 1;
            }
            if (wanted == SAVED && contains("\"op\":\"calibration.saved/1\"") &&
                contains("\"generation\":2") && contains("\"ep\":\"" HOST "\"") &&
                contains("\"kbps\":95000")) return 1;
        }
    }
    return 0;
}

#define REPLIED(seq, action, ok) (event(REPLY) && contains("\"seq\":" seq ",") && \
    contains("\"action\":\"" action "\"") && contains("\"ok\":" ok))
#define RUN(cmd, ip, args) \
    SEND("{\"kind\":\"rpc\",\"body\":{\"op\":\"run\",\"cmd\":\"" cmd \
         "\",\"ep\":\"" ip "\",\"args\":" args "}}")
#define FINISHED(ok) (event(DONE) && contains("\"ok\":" ok))
#define ADVANCE_REVIEW() event(ADVANCE)
#define EP "{\"ep\":\"" HOST "\"}"
#define GAME "{\"ep\":\"" HOST "\",\"app\":\"42\"}"

static const char *alias_from(const char *data, char *buffer) {
    return read_alias(data, "\"id\":\"", buffer);
}

static int save_controllers(unsigned seq, const char *first, const char *second) {
    char request[512];
    const int n = snprintf(request, sizeof request,
        "{\"kind\":\"rpc\",\"body\":{\"op\":\"launcher.action/1\",\"seq\":%u,"
        "\"action\":\"saveControllers\",\"body\":{\"controllers\":["
        "{\"id\":\"%s\",\"visible\":true,\"telemetry\":true},"
        "{\"id\":\"%s\",\"visible\":false,\"telemetry\":false}]}}}", seq, first, second);
    return n > 0 && (unsigned)n < sizeof request && packet(request, (unsigned)n);
}

static int controllers(void) {
    char first[33], second[33], changed[33];
    const char *more;
    if (!RPC("1", "controllers", "{}") || !REPLIED("1", "controllers", "false")) return 60;
    if (!ADVANCE_REVIEW() || !RPC("2", "controllers", "{}") ||
        !REPLIED("2", "controllers", "true") ||
        !contains("\"family\":\"xbox\"") || !contains("\"telemetryAvailable\":true")) return 61;
    more = alias_from(line, first);
    if (!more || !alias_from(more, second) || !strcmp(first, second)) return 62;
    /* Duplicate aliases and a request to share telemetry for an unavailable
     * device must be refused before prompting. */
    if (!save_controllers(3, second, second) || !REPLIED("3", "saveControllers", "false") ||
        !save_controllers(4, first, second) || !REPLIED("4", "saveControllers", "false")) return 63;
    if (!ADVANCE_REVIEW() || !save_controllers(5, second, first) ||
        !REPLIED("5", "saveControllers", "false")) return 64;
    if (!ADVANCE_REVIEW() || !save_controllers(6, second, first) ||
        !REPLIED("6", "saveControllers", "false") || (!topology && !event(HOTPLUG))) return 116;
    if (!ADVANCE_REVIEW() || !RPC("7", "controllers", "{}") ||
        !REPLIED("7", "controllers", "true") || contains(first) || contains(second)) return 117;
    more = alias_from(line, first);
    if (!more || !alias_from(more, second) || !strcmp(first, second)) return 118;
    if (!ADVANCE_REVIEW() || !save_controllers(8, second, first) ||
        !REPLIED("8", "saveControllers", "true") || !contains("\"visible\":false") ||
        !contains("\"telemetry\":true") || !alias_from(line, changed) ||
        contains(first) || contains(second)) return 65;
    if (!save_controllers(9, second, first) || !REPLIED("9", "saveControllers", "false")) return 66;
    if (!ADVANCE_REVIEW() || !RPC("10", "saveStream",
        "{\"ep\":\"\",\"app\":\"\",\"patch\":{\"overlay\":true}}") ||
        !REPLIED("10", "saveStream", "true") || inherited != 1 || topology != 1) return 119;
    return 0;
}

static int connectivity(void) {
    if (!RPC("1", "wake", "{\"ep\":\"192.0.2.5\"}") || !REPLIED("1", "wake", "false") ||
        !RPC("2", "wake", "{\"ep\":\"" HOST "\",\"mac\":\"02:12:34:56:78:9a\"}") ||
        !REPLIED("2", "wake", "false")) return 67;
    if (!RPC("3", "wake", EP) || !REPLIED("3", "wake", "false")) return 68;
    if (!ADVANCE_REVIEW() || !RPC("4", "wake", EP) || !REPLIED("4", "wake", "false")) return 69;
    if (!ADVANCE_REVIEW() || !RPC("5", "wake", EP) || !REPLIED("5", "wake", "true")) return 70;
    if (!RUN("test-network", "192.0.2.5", "[]") || !FINISHED("false") ||
        !RUN("test-network", HOST, "[\"192.0.2.5\"]") || !FINISHED("false")) return 71;
    if (!ADVANCE_REVIEW() || !RUN("test-network", HOST, "[]") || !FINISHED("true") ||
        !network_message) return 72;
    if (!RUN("test-network", HOST, "[]") || !FINISHED("false")) return 73;
    return 0;
}

static int has_preferences(void) {
    return contains("\"overlay\":true") && contains("\"kbps\":24000") &&
           contains("\"swapPad\":true") && contains("1,8ms,9950,120,500,1");
}
static int preferences(void) {
    if (!RPC("1", "setAutoDiscovery", "{\"enabled\":false}") ||
        !REPLIED("1", "setAutoDiscovery", "true") || !contains("\"enabled\":false")) return 74;
    if (!ADVANCE_REVIEW() || !RPC("2", "saveStream",
        "{\"ep\":\"" HOST "\",\"app\":\"\",\"patch\":{\"overlay\":true,"
        "\"vrr\":\"1,8ms,9950,120,500,1\",\"video\":{\"kbps\":24000,"
        "\"input\":{\"swapPad\":true}}}}") ||
        !REPLIED("2", "saveStream", "true") || !has_preferences()) return 75;
    if (!ADVANCE_REVIEW() || !RPC("3", "renamePc",
        "{\"ep\":\"" HOST "\",\"label\":\"Fixture renamed\"}") ||
        !REPLIED("3", "renamePc", "true") || !contains("Fixture renamed")) return 76;
    return 0;
}

#define OVERRIDE "{\"fps\":90,\"kbps\":34000}"
#define STREAM_FIELDS(data) \
    SEND("{\"kind\":\"rpc\",\"body\":{\"op\":\"run\",\"cmd\":\"stream\",\"ep\":\"" HOST \
         "\",\"args\":[\"42\",\"--launch\",\"--mode=1920x1080x60\",\"--bitrate=18000\"]," \
         "\"invocation\":" data "}}")
static int games(void) {
    if (!SAVE("1", HOST, "42", OVERRIDE) || !REPLIED("1", "saveStream", "false")) return 77;
    if (!RUN("ui-library-v3", HOST, "[]") || !FINISHED("true") || !snapshot || !public_fields) return 78;
    if (!SAVE("2", HOST, "43", OVERRIDE) || !REPLIED("2", "saveStream", "false")) return 79;
    if (!ADVANCE_REVIEW() || !SAVE("3", HOST, "42", OVERRIDE) ||
        !REPLIED("3", "saveStream", "false")) return 80;
    if (!ADVANCE_REVIEW() || !SAVE("4", HOST, "42", OVERRIDE) ||
        !REPLIED("4", "saveStream", "true")) return 81;
    if (!RPC("5", "loadStream", GAME) || !REPLIED("5", "loadStream", "true") ||
        !contains("\"kbps\":34000") || !contains("\"fps\":90") ||
        !contains("\"kbps\":18000")) return 82;
    if (!STREAM_FIELDS("{\"run\":\"foreign\"}") || !FINISHED("false") ||
        !ADVANCE_REVIEW() || !STREAM_FIELDS("{\"values\":{\"Mode\":\"m1\"}}") ||
        !FINISHED("true") || !started) return 83;
    if (!ADVANCE_REVIEW() || !RPC("6", "clearGame", GAME) ||
        !REPLIED("6", "clearGame", "true") || !contains("\"overrides\":{}")) return 84;
    return 0;
}

#define REQUEST(seq, action, body, ok) \
    (RPC(seq, action, body) && REPLIED(seq, action, ok))
#define VIEW(seq, action, body, ok) \
    (ADVANCE_REVIEW() && REQUEST(seq, action, body, ok))
#define HIDE(value) "{\"ep\":\"" HOST "\",\"app\":\"42\",\"hidden\":" value "}"
static int views(void) {
    if (!REQUEST("1", "setDirect", GAME, "false") ||
        !RUN("ui-library-v3", HOST, "[]") || !FINISHED("true") || snapshot != 1) return 86;
    if (!ADVANCE_REVIEW() ||
        !SEND("{\"kind\":\"rpc\",\"body\":{\"op\":\"peerOperation/1\",\"generation\":1,"
              "\"call\":{\"operation\":\"sample\"}}}") ||
        !FINISHED("true") || !operation_reply) return 87;
    if (!REQUEST("2", "setDirect", "{\"ep\":\"" HOST "\",\"app\":\"77\"}", "false") ||
        !VIEW("3", "setDirect", GAME, "false") ||
        !VIEW("4", "setDirect", GAME, "false")) return 88;
    if (!VIEW("5", "setDirect", GAME, "true") || !contains("\"directApp\":\"42\"") ||
        !REQUEST("6", "setHidden", HIDE("true"), "false") ||
        !VIEW("7", "setDirect", "{\"ep\":\"" HOST "\",\"app\":\"\"}", "true") ||
        !contains("\"directApp\":\"\"")) return 89;
    if (!VIEW("8", "setHidden", HIDE("true"), "true") || !contains("\"hiddenApps\":[\"42\"]") ||
        !REQUEST("9", "setDirect", GAME, "false") ||
        !VIEW("10", "setHidden", HIDE("false"), "false") ||
        !VIEW("11", "setHidden", HIDE("false"), "true") || !contains("\"hiddenApps\":[]")) return 90;
    if (!VIEW("12", "setLaunchPreference", "{\"ep\":\"" HOST "\",\"enabled\":true}", "true") ||
        !contains("\"always\":true")) return 91;
    return 0;
}

#define COMMAND(cmd, ip, args, ok) (RUN(cmd, ip, args) && FINISHED(ok))
#define REVIEW(cmd, ip, args, ok) (ADVANCE_REVIEW() && COMMAND(cmd, ip, args, ok))
#define QUIT "ui-quit-session-v1"
#define OTHER "192.0.2.5"
#define ISOLATE(ip) "{\"ep\":\"" ip "\",\"enabled\":true}"
static int quit_seat(const char *alias, int approved) {
    char request[256];
    const int n = snprintf(request, sizeof request,
        "{\"kind\":\"rpc\",\"body\":{\"op\":\"run\",\"cmd\":\"" QUIT "\",\"ep\":\"" HOST
        "\",\"args\":[\"43\",\"core.multiseat\",\"%s\"]}}", alias);
    if (n <= 0 || (unsigned)n >= sizeof request || !packet(request, (unsigned)n)) return 0;
    return approved ? FINISHED("true") : FINISHED("false");
}
static int library(void) {
    if (!COMMAND("refresh-library", HOST, "[]", "false") ||
        !COMMAND("sleep", HOST, "[]", "false") ||
        !COMMAND("restore-library", OTHER, "[]", "false") ||
        !COMMAND("restore-library", HOST, "[]", "false") || snapshot) return 92;
    if (!REVIEW("restore-library", HOST, "[]", "false") || snapshot ||
        !REVIEW("restore-library", HOST, "[]", "true") || snapshot != 1 || !seat[0]) return 93;
    if (!COMMAND("refresh-library", HOST, "[]", "true") || snapshot != 2 ||
        !seat[0] || !previous_seat[0] || !strcmp(seat, previous_seat)) return 94;
    if (!REQUEST("1", "setLaunchPreference", ISOLATE(OTHER), "false") ||
        !VIEW("2", "setLaunchPreference", ISOLATE(HOST), "false") ||
        !VIEW("3", "setLaunchPreference", ISOLATE(HOST), "false") ||
        !contains("\"always\":false")) return 107;
    if (!COMMAND("sleep", OTHER, "[]", "false") || !COMMAND("sleep", HOST, "[\"61\"]", "false") ||
        !REVIEW("sleep", HOST, "[]", "false") || !REVIEW("sleep", HOST, "[]", "true")) return 95;
    if (!COMMAND(QUIT, HOST, "[\"43\"]", "false") || !quit_seat(previous_seat, 0) ||
        !ADVANCE_REVIEW() || !quit_seat(seat, 1) ||
        !REVIEW(QUIT, HOST, "[\"42\"]", "false") ||
        !REVIEW(QUIT, HOST, "[\"42\"]", "true")) return 96;
    if (!REQUEST("4", "forgetPc", "{\"ep\":\"" OTHER "\"}", "false") ||
        !VIEW("5", "forgetPc", EP, "false") || !VIEW("6", "forgetPc", EP, "false") ||
        !VIEW("7", "forgetPc", EP, "true") || !contains("\"present\":false")) return 97;
    if (!COMMAND("refresh-library", HOST, "[]", "false") ||
        !COMMAND(QUIT, HOST, "[\"42\"]", "false") ||
        !REQUEST("8", "setHidden", HIDE("true"), "false")) return 98;
    return 0;
}

static int commands(void) {
    if (!COMMAND("pair", OTHER, "[]", "false") || !COMMAND("pair", HOST, "[\"extra\"]", "false") ||
        !COMMAND("pair", HOST, "[]", "false")) return 99;
    if (!ADVANCE_REVIEW() || !RUN("pair", HOST, "[]") || !ADVANCE_REVIEW() ||
        !SEND("{\"kind\":\"rpc\",\"body\":{\"op\":\"cancelPair\"}}") ||
        !FINISHED("false")) return 100;
    if (!COMMAND("probe", OTHER, "[]", "false") || !COMMAND("probe", HOST, "[\"extra\"]", "false") ||
        !REVIEW("probe", HOST, "[]", "true") || !probed ||
        !COMMAND("probe", HOST, "[]", "false")) return 101;
    if (!COMMAND("demo-video", HOST, "[]", "false") ||
        !COMMAND("demo-video", "", "[\"--bitrate=32000\"]", "false") ||
        !REVIEW("demo-video", "", "[\"--stats\"]", "false") ||
        !REVIEW("demo-video", "", "[\"--stats\"]", "true")) return 102;
    return 0;
}

#define CONFIGURE(generation, id) \
    SEND("{\"kind\":\"rpc\",\"body\":{\"op\":\"calibration/1\",\"command\":\"configure\"," \
         "\"ep\":\"" HOST "\",\"identity\":\"" id "\",\"fps\":60,\"quality\":1," \
         "\"generation\":" generation "}}")
#define CAL(command, extra) \
    SEND("{\"kind\":\"rpc\",\"body\":{\"op\":\"calibration/1\",\"generation\":2," \
         "\"command\":\"" command "\"" extra "}}")
static int measurements(void) {
    if (!SEND("{\"kind\":\"rpc\",\"body\":{\"op\":\"check\",\"ep\":\"" HOST "\"}}") ||
        !event(PAIRED) || !CONFIGURE("1", "62") || !event(MISMATCH) ||
        !CONFIGURE("2", "61") || !event(CONFIGURED)) return 103;
    if (!CAL("bandwidth", "") || !event(DECLINED) ||
        !ADVANCE_REVIEW() || !CAL("bandwidth", "") || !event(BANDWIDTH)) return 104;
    if (!ADVANCE_REVIEW() || !CAL("decoder", "") || !event(MEASURED)) return 105;
    if (!CAL("back", "") || !event(DECODER_BACK) ||
        !ADVANCE_REVIEW() || !CAL("decoder", "") || !event(MEASURED)) return 120;
    if (!ADVANCE_REVIEW() || !CAL("apply", ",\"index\":3") || !event(EXPIRED) ||
        !ADVANCE_REVIEW() || !CAL("apply", ",\"index\":3") || !event(SAVED)) return 106;
    return 0;
}

#define CONTROL(name) SEND("{\"kind\":\"rpc\",\"body\":{\"op\":\"" name "\"}}")
static int stop_measurement(void) {
    if (!SEND("{\"kind\":\"rpc\",\"body\":{\"op\":\"check\",\"ep\":\"" HOST "\"}}") ||
        !event(PAIRED) || !CONFIGURE("2", "61") || !event(CONFIGURED) ||
        !CAL("bandwidth", "") || !event(PROBING)) return 121;
    return ADVANCE_REVIEW() && CAL("stop", "") && event(STOPPED_PROBE) ? 0 : 122;
}
static int discovery(int decline, int stop) {
    if (!CONTROL("scan")) return 123;
    if (stop && (!ADVANCE_REVIEW() || !CONTROL("stopScan"))) return 124;
    if (!event(SCAN_DONE) || candidates != (!decline && !stop)) return 125;
    if (!decline && !stop && (!CONTROL("scan") || !event(SCAN_DONE) || candidates != 1)) return 126;
    return 0;
}

#define ART(generation, id) \
    SEND("{\"kind\":\"rpc\",\"body\":{\"op\":\"artwork/1\",\"generation\":" generation \
         ",\"id\":\"" id "\"}}")
static int playback(void) {
    cover_session = 1;
    if (!COMMAND("ui-library-v3", HOST, "[]", "true") || snapshot != 1 ||
        (!covers && !event(ARTWORK))) return 127;
    if (!SEND("{\"kind\":\"rpc\",\"body\":{\"op\":\"selection/1\",\"generation\":0,\"app\":\"43\"}}") ||
        !SEND("{\"kind\":\"rpc\",\"body\":{\"op\":\"selection/1\",\"generation\":1,\"app\":\"42\"}}") ||
        !ART("0", "42") || !ART("1", "43") || !ART("1", "42") ||
        !event(ARTWORK) || covers != 2) return 128;
    if (!ADVANCE_REVIEW() ||
        !SEND("{\"kind\":\"rpc\",\"body\":{\"op\":\"peerOperation/1\",\"generation\":1,"
              "\"call\":{\"operation\":\"sample\"}}}") ||
        !ADVANCE_REVIEW() || !CONTROL("cancelPeerOperation") || !FINISHED("false") ||
        operation_reply) return 129;
    if (!ADVANCE_REVIEW() || !RUN("stream", HOST, "[\"42\",\"--resume\"]") ||
        !event(LIVE) || !ADVANCE_REVIEW() || !CONTROL("disconnectLocal") ||
        !FINISHED("true") || operation_reply || covers != 2 || contains("\"exitingViewer\":true")) return 130;
    return 0;
}

#define PAGE_EDIT(seq, digit, value, extra, ok) \
    (SEND("{\"kind\":\"rpc\",\"body\":{\"op\":\"sceneSettings/1\",\"seq\":" seq \
          ",\"revision\":\"" REVISION(digit) "\",\"overrides\":{\"compact\":" value "}" extra "}}") && \
     event(EDITED) && contains("\"seq\":" seq "}") && contains("\"ok\":" ok))
static int manager(void) {
    if (navigation != 4 || !contains("\"family\":\"xbox\"") ||
        unavailable != 1 || page_version != 1) return 108;
    if (!PAGE_EDIT("1", "1", "true", ",\"id\":\"" OTHER_PAGE "\"", "false") ||
        !PAGE_EDIT("2", "e", "true", "", "false") ||
        !PAGE_EDIT("3", "1", "1", "", "false") ||
        !PAGE_EDIT("4", "1", "true", "", "false")) return 109;
    if (!ADVANCE_REVIEW() || !PAGE_EDIT("5", "1", "true", "", "false") || page_version != 2 ||
        !PAGE_EDIT("6", "1", "true", "", "false")) return 110;
    if (!ADVANCE_REVIEW() || !PAGE_EDIT("7", "2", "true", "", "false")) return 111;
    if (!ADVANCE_REVIEW() || page_version != 3 ||
        !PAGE_EDIT("8", "3", "true", "", "true") || page_version != 4 ||
        !PAGE_EDIT("9", "3", "true", "", "false")) return 112;
    if (!ADVANCE_REVIEW() ||
        !SEND("{\"kind\":\"rpc\",\"body\":{\"op\":\"showSettings/1\",\"page\":\"core.unknown\"}}") ||
        !SEND("{\"kind\":\"rpc\",\"body\":{\"op\":\"showSettings/1\",\"page\":\"" PEER "\"}}") ||
        !ADVANCE_REVIEW()) return 113;
    return 0;
}

int wire_peer(void) {
    int painted = 0, step = 0, west = 0, reopened;
    if (!next_line() || !contains("\"kind\":\"init\"") || !contains("\"op\":\"init\"") ||
        !contains("\"id\":\"" PEER "\"") || !contains("\"savedPcs\":{\"" HOST "\":") ||
        !contains("\"profiles\":") || !contains("\"canWake\":") ||
        contains("tracing") || contains("02:12:34:56:78:")) return 41;
    reopened = contains("\"kbps\":24000");
    if ((!reopened && !contains("\"kbps\":18000")) || !SEND("{\"kind\":\"ready\"}")) return 41;
    while (next_line()) {
        if (!projection()) return 114;
        if (contains("\"kind\":\"gamepad\"") || contains("\"kind\":\"physical\"")) {
            if ((navigation == 0 && contains("\"value\":true")) ||
                (navigation == 1 && contains("\"method\":\"mouse\"")) ||
                (navigation == 2 && contains("\"method\":\"keyboard\"")) ||
                (navigation == 3 && contains("\"value\":false"))) ++navigation;
            else return 115;
            continue;
        }
        if (contains("\"kind\":\"frame\"")) {
            if (!frame(!painted)) return 42;
            painted = 1;
            continue;
        }
        if (contains("\"kind\":\"button\"")) {
            if (!painted) return 43;
            if (reopened) {
                if (!contains("\"button\":\"north\"") ||
                    !RPC("1", "loadStream", "{\"ep\":\"" HOST "\",\"app\":\"\"}") ||
                    !REPLIED("1", "loadStream", "true") || !has_preferences()) return 85;
                return 0;
            }
            if (!step && contains("\"button\":\"left\"")) return controllers();
            if (!step && contains("\"button\":\"up\"")) return connectivity();
            if (!step && contains("\"button\":\"down\"")) return games();
            if (!step && contains("\"button\":\"l\"")) return preferences();
            if (!step && contains("\"button\":\"r\"")) return views();
            if (!step && contains("\"button\":\"back\"")) return library();
            if (!step && contains("\"button\":\"start\"")) return commands();
            if (!step && contains("\"button\":\"guide\"")) return measurements();
            if (!step && contains("\"button\":\"leftstick\"")) return manager();
            if (!step && contains("\"button\":\"scanDenied\"")) return discovery(1, 0);
            if (!step && contains("\"button\":\"scan\"")) return discovery(0, 0);
            if (!step && contains("\"button\":\"stopScan\"")) return discovery(0, 1);
            if (!step && contains("\"button\":\"stopTest\"")) return stop_measurement();
            if (!step && contains("\"button\":\"playback\"")) return playback();
            if (step == 0 && contains("\"button\":\"south\"")) {
                if (!SAVE("1", "192.0.2.5", "", NEW)) return 44;
                step = 1;
            } else if (step == 5 && contains("\"button\":\"east\"")) {
                if (!SAVE("5", HOST, "", NEW)) return 45;
                step = 6;
            } else if (step >= 6 && step <= 8 && !west && contains("\"button\":\"west\"")) {
                west = 1;
                if (step == 8) {
                    if (!SAVE("7", HOST, "", "{\"kbps\":23000}")) return 46;
                    step = 9;
                }
            } else if (step == 9 && contains("\"button\":\"north\"")) {
                /* Leave the last request awaiting consent. The host must
                 * revoke it and dismiss the modal window on worker exit. */
                return 0;
            } else return 47;
            continue;
        }
        if (!contains("\"op\":\"launcher.reply/1\"")) continue;
        if (!contains("\"kind\":\"rpc\"") || contains("tracing")) return 48;
        if (step >= 1 && step <= 4) {
            if (!contains("\"ok\":false") || !contains("\"action\":\"saveStream\"")) return 49;
            if (step == 1 && (!contains("\"seq\":1") || !SAVE("2", HOST, "42", NEW))) return 50;
            if (step == 2 && (!contains("\"seq\":2") ||
                !SAVE("3", HOST, "", "{\"tracing\":false}"))) return 51;
            if (step == 3 && (!contains("\"seq\":3") || !SAVE("4", HOST, "", NEW))) return 52;
            if (step == 4 && (!contains("\"seq\":4") || !contains("\"kbps\":18000"))) return 53;
            ++step;
        } else if (step == 6) {
            if (!contains("\"seq\":5") || !contains("\"ok\":true") || !contains("\"kbps\":21000") ||
                !RPC("6", "loadStream", "{\"ep\":\"" HOST "\",\"app\":\"\"}")) return 54;
            step = 7;
        } else if (step == 7) {
            if (!contains("\"seq\":6") || !contains("\"ok\":true") ||
                !contains("\"action\":\"loadStream\"") || !contains("\"kbps\":21000")) return 55;
            if (west && !SAVE("7", HOST, "", "{\"kbps\":23000}")) return 46;
            step = west ? 9 : 8;
        } else return 56;
    }
    return 57;
}

#ifdef _WIN32
int main(void) {
    return confined() ? wire_peer() : 40;
}
#endif
