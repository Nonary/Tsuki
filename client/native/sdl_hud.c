// Composite the classic stats after video repair, before the viewer's single swap.
#include <SDL.h>
#include <inttypes.h>
#include <stdlib.h>
#include <string.h>
#include <ft2build.h>
#include FT_FREETYPE_H
#include "stream_text.h"
#include "pacing_text.h"
#include "sdl_timing.h"

enum { WIDTH = 1180, STEP = 23, HEIGHT = 16 * STEP + 4 };
typedef struct {
    FT_Library library;
    FT_Face face;
    SDL_Texture *texture;
    SDL_Rect area;
    uint64_t refresh, revision;
    SdlTiming *timing;
    M7CompactText compact;
    uint64_t swaps, presented;
    uint64_t matched_swaps, matched, accepted, worst_us;
    M7StreamStats previous;
    // Rasterize each ModeSeven glyph only once. Numeric refreshes must not
    // run hundreds of FreeType loads on the presentation thread.
    uint32_t glyph[128][STEP][20];
    uint8_t advance[128];
    uint32_t pixels[HEIGHT][WIDTH];
} SdlHud;

void ml_sdl_hud_close(SdlHud *h) {
    if (!h) return;
    if (h->texture) SDL_DestroyTexture(h->texture);
    if (h->face) FT_Done_Face(h->face);
    if (h->library) FT_Done_FreeType(h->library);
    ml_timing_close(h->timing);
    free(h);
}

SdlHud *ml_sdl_hud_open(SDL_Renderer *renderer, const uint8_t *font, int length) {
    SdlHud *h = calloc(1, sizeof *h);
    if (!h) return NULL;
    h->timing = ml_timing_open();
    if (!h->timing) goto fail;
    if (FT_Init_FreeType(&h->library) ||
        FT_New_Memory_Face(h->library, font, length, 0, &h->face) ||
        FT_Set_Pixel_Sizes(h->face, 0, 20)) {
        SDL_SetError("Could not load ModeSeven");
        goto fail;
    }
    if (!renderer) return h; // Vulkan samples the cached raster directly.
    h->texture = SDL_CreateTexture(renderer, SDL_PIXELFORMAT_ARGB8888,
                                   SDL_TEXTUREACCESS_STREAMING, WIDTH, HEIGHT);
    if (!h->texture || SDL_SetTextureBlendMode(h->texture, SDL_BLENDMODE_BLEND))
        goto fail;
    SDL_SetTextureScaleMode(h->texture, SDL_ScaleModeLinear);
    return h;
fail:
    ml_sdl_hud_close(h);
    return NULL;
}

static void cache_glyph(SdlHud *h, unsigned code) {
    uint8_t alpha[STEP+4][24] = {0};
    int advance = 12;
    if (code == 127) { // ModeSeven lacks U+00B1.
        for (int i=0; i<10; ++i) {
            memset(&alpha[9+i][7],255,2);
            memset(&alpha[13][3+i],255,1);
            memset(&alpha[14][3+i],255,1);
            memset(&alpha[19][3+i],255,1);
            memset(&alpha[20][3+i],255,1);
        }
    } else if (!FT_Load_Char(h->face, code, FT_LOAD_RENDER)) {
        FT_GlyphSlot g = h->face->glyph;
        advance = SDL_clamp((int)(g->advance.x>>6),1,20);
        for (int j=0; j<(int)g->bitmap.rows; ++j) {
            int y = 20-g->bitmap_top+j;
            if (y<2 || y>=STEP+2) continue;
            for (int i=0; i<(int)g->bitmap.width; ++i) {
                int x = 2+g->bitmap_left+i;
                if (x>=2 && x<advance+2) alpha[y][x] = g->bitmap.buffer[j*g->bitmap.pitch+i];
            }
        }
    }
    h->advance[code] = advance;
    for (int y=2; y<STEP+2; ++y) {
        for (int x=2; x<advance+2; ++x) {
            unsigned a = alpha[y][x], edge = alpha[y-2][x-2];
            for (int dy=-1; dy<=1; ++dy)
                for (int dx=-1; dx<=1; ++dx)
                    edge = SDL_max(edge,alpha[y+dy][x+dx]);
            if (edge)
                h->glyph[code][y-2][x-2] = (edge<<24) | ((212*a/edge)<<16) | ((255*a/edge)<<8);
        }
    }
}

static int raster(SdlHud *h, const M7StreamLines *lines) {
    memset(h->pixels,0,sizeof h->pixels);
    int width = 0;
    for (unsigned row=0; row<lines->count; ++row) {
        int pen = 2;
        for (const unsigned char *p=(const unsigned char *)lines->text[row]; *p; ++p) {
            unsigned c = *p;
            if (c==0xc2 && p[1]==0xb1) { ++p; c=127; }
            if (c>127) continue;
            if (!h->advance[c]) cache_glyph(h,c);
            int advance = h->advance[c];
            if (pen+advance>WIDTH) break;
            for (int y=0; y<STEP; ++y)
                memcpy(&h->pixels[row*STEP+y][pen],h->glyph[c][y],advance*sizeof(uint32_t));
            pen += advance;
        }
        width = SDL_max(width,pen+4);
    }
    h->area = (SDL_Rect){0,0,SDL_min(width,WIDTH),lines->count*STEP+4};
    ++h->revision;
    if (!h->texture) return 0;
    return SDL_UpdateTexture(h->texture,&h->area,h->pixels,sizeof h->pixels[0]);
}

SdlTiming *ml_sdl_hud_timing(SdlHud *h) { return h->timing; }

// Session motion diagnostics include replacement flips and count misses per pair.
static void append_motion(char *out, size_t size, M7DisplayPacing display) {
    const uint64_t possible = display.presented ? display.presented-1 : 0;
    snprintf(out,size," | Motion misses %" PRIu64 " | Pairs %" PRIu64 "/%" PRIu64,
             display.misses,display.pairs,possible);
}

static void append_replay_score(M7StreamLines *lines, const M7PacingScore *score) {
    char *row = lines->text[lines->count++];
    char worst[32] = "N/A";
    if (score->eligible || score->unavoidable)
        snprintf(worst, sizeof worst, "%.3f ms", score->worst_us / 1000.);
    snprintf(row, sizeof lines->text[0],
             "Raw misses %" PRIu64 "/%" PRIu64 " | Worst error %s | Display matched %" PRIu64 "/%" PRIu64 " accepted",
             score->failed+score->unavoidable, score->eligible+score->unavoidable, worst,
             score->matched,score->accepted);
}

int ml_sdl_hud_draw(SdlHud *h, SDL_Renderer *renderer, uint64_t now,
                    uint32_t width, uint32_t height, int fps, const char *codec, void *tracker) {
    if (!h->area.w || now >= h->refresh) {
        M7StreamStats stats;
        ml_stats_read(now, &stats);
        M7PolicyStats policy = {0};
        M7PacingScore score = {0};
        int32_t flip = -1;
        M7RepaintStats repaint = ml_stats_repaint();
        int fixed = ml_feedback_snapshot(tracker,now,&policy,&flip,&repaint,&score);
        const M7DisplayHud displayHud = ml_feedback_display_hud(tracker,now);
        M7CompactText compact;
        ml_timing_compact(h->timing,now,&policy,&score,&displayHud,flip,&compact);
        if (fixed) SDL_strlcpy(compact.policy,"Fixed ULLM: one pending frame maximum\n",sizeof compact.policy);
        ml_stats_append_repaint(compact.policy,sizeof compact.policy,&repaint,0);
        const M7DisplayPacing display = ml_feedback_display_pacing(tracker);
        const uint64_t swaps = display.swaps, frames = display.presented;
        if (!h->refresh || h->swaps != swaps || h->presented != frames ||
            h->matched_swaps != display.matched_swaps || h->matched != score.matched ||
            h->accepted != score.accepted || h->worst_us != score.worst_us ||
            memcmp(&stats, &h->previous, sizeof stats) ||
            strcmp(compact.policy,h->compact.policy) || strcmp(compact.latency,h->compact.latency)) {
            M7StreamLines lines;
            m7_stream_layout(&lines, &stats, width, height, fps, codec, policy.active && policy.goal_ppm);
            h->matched = score.matched;
            h->accepted = score.accepted;
            h->worst_us = score.worst_us;
            h->swaps = swaps;
            h->presented = frames;
            const int replay = !stats.live && display.fifo_version && stats.duration_us;
            if (replay) {
                // Local replay has no host or network.
                lines.count = 3;
                snprintf(lines.text[0], sizeof lines.text[0], "Replay v%u  %ux%u  %.1f decoded FPS",
                         display.fifo_version, width, height, stats.decoded * 1000000. / stats.duration_us);
                size_t used = strlen(lines.text[0]);
                append_motion(lines.text[0]+used, sizeof lines.text[0]-used, display);
                snprintf(lines.text[1], sizeof lines.text[1],
                         "Displayed %" PRIu64 "  |  FSR swaps %" PRIu64 "  |  Retimed %" PRIu64,
                         frames, swaps, display.retimed);
                snprintf(lines.text[2], sizeof lines.text[2], "GPU decode %.2f ms  |  Draw %.2f ms  |  Matched %.1f s",
                         stats.decode_samples ? stats.decode_us / (1000. * stats.decode_samples) : 0.,
                         stats.gpu_draw_us / 1000., display.evaluated_us / 1000000.);
            } else if (frames && stats.duration_us && lines.count >= 2) {
                char *row = lines.text[lines.count-1];
                size_t used = strlen(row);
                snprintf(row+used,sizeof lines.text[0]-used," | FSR swaps %" PRIu64 "/%" PRIu64 " (%.1f%%)",
                         swaps,frames,100.*swaps/frames);
                if (display.retimed) {
                    used = strlen(row);
                    snprintf(row+used, sizeof lines.text[0]-used, " | Retimed %" PRIu64, display.retimed);
                }
                if (frames > 1) {
                    // Keep coverage visible even when frame counts reach six digits.
                    char *rate = lines.text[1]; // received bitrate, also on local fixtures
                    used = strlen(rate);
                    append_motion(rate+used, sizeof lines.text[1]-used, display);
                }
            }
            h->matched_swaps = display.matched_swaps;
            if (display.fifo_version && display.matched_swaps && lines.count >= 3) {
                char *row = lines.text[2];
                size_t used = strlen(row);
                snprintf(row+used, sizeof lines.text[2]-used,
                         " | Swap phase misses %" PRIu64 "/%" PRIu64,
                         display.phase_misses, display.matched_swaps);
            }
            if (replay && !fixed && policy.active && policy.goal_ppm && score.window_us)
                append_replay_score(&lines, &score);
            h->compact = compact;
            for (char *line=compact.policy; *line && lines.count<SDL_arraysize(lines.text);) {
                char *end = strchr(line,'\n');
                if (end) *end = 0;
                SDL_strlcpy(lines.text[lines.count++],line,sizeof lines.text[0]);
                if (!end) break;
                line = end+1;
            }
            if (*compact.latency && lines.count < SDL_arraysize(lines.text))
                SDL_strlcpy(lines.text[lines.count++],compact.latency,sizeof lines.text[0]);
            if (raster(h, &lines)) return -1;
            h->previous = stats;
        }
        h->refresh = now + 250000;
    }
    if (!renderer) return 0;
    int w, v;
    if (SDL_GetRendererOutputSize(renderer, &w, &v)) return -1;
    if (w <= 16 || v <= 16) return 0;
    float scale = w >= 3840 && v >= 2160 ? 1.3f : 1.f;
    scale = SDL_min(scale, (float)(w-16)/h->area.w);
    scale = SDL_min(scale, (float)(v-16)/h->area.h);
    SDL_Rect dst = {8, 8, h->area.w*scale, h->area.h*scale};
    if (SDL_RenderCopy(renderer, h->texture, &h->area, &dst)) return -1;
    return dst.y + dst.h;
}

const uint32_t *ml_sdl_hud_pixels(SdlHud *h, int *width, int *height, int *stride, uint64_t *revision) {
    *width = h->area.w;
    *height = h->area.h;
    *stride = WIDTH;
    *revision = h->revision;
    return &h->pixels[0][0];
}
