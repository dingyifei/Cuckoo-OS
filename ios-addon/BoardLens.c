/* The picture of a dashboard page (BoardLens.h), drawn by the glasses' own code.
 *
 * The one phone source that includes the firmware's files by path. The parts, in this order:
 *   1. the stock base that the firmware's headers want named (none of its layouts is used here), and stand-ins for the stock calls of
 *      tb_main.c, renamed by a macro so that no such name exists in the app;
 *   2. the firmware's headers and font tables;
 *   3. the drawing calls of board.h, over a canvas of bytes in place of LVGL objects;
 *   4. the clock (tb_clock.c needs LVGL objects and RayNeo's font): the same choices and places, from the digit tables;
 *   5. the firmware's drawing files, unchanged;
 *   6. a page at rest, as board.c builds it, and the example data.
 * The drawing files define functions that are not static. All of it is hidden, so none becomes an export of the addon.
 * It must not include a header of ios-addon/board: that would be a second set of the same names. */
#include "BoardLens.h"
#include <time.h>

#pragma GCC visibility push(hidden)

/* ---- 1. the base and the stock calls ---- */
#define TD_STOCK_10412 0
#define TD_STOCK_1055 0
#define TD_STOCK_10512 0
#define TD_STOCK_10611 0
#define TD_STOCK_10722 1
#include "../firmware/src/firmware_profile.h"

#define stream_tick tio_lens_tick
#define stock_units_get tio_lens_units
#define stock_units_temp tio_lens_units_temp
#define stock_service_registry tio_lens_registry
#define stock_service_find tio_lens_find
#define native_label_text tio_lens_label_text
#define native_text_color tio_lens_text_color
#define tb_fail_event tio_lens_fail
#define fm_board_live tio_lens_live
static uint32_t stream_tick(void) { return 0; }
static void *stock_units_get(void) { return NULL; }                     /* Celsius */
static int stock_units_temp(void *units) { (void)units; return 0; }
static void *stock_service_registry(void) { return NULL; }              /* the tail's live_set says whether the recorder runs */
static void *stock_service_find(void *registry, const void *name) { (void)registry; (void)name; return NULL; }
static void native_label_text(void *label, const char *text) { (void)label; (void)text; }   /* only for changes in place: none here */
static void native_text_color(void *label, uint32_t color, uint32_t part) { (void)label; (void)color; (void)part; }
static void tb_fail_event(unsigned event, unsigned result) { (void)event; (void)result; }

/* ---- 2. the firmware's headers ---- */
#include "../firmware/src/board-emu-v2/board.h"
#include "../firmware/src/board-emu-v2/tb_clock.h"
#include "../firmware/src/board-emu-v2/tb_live.h"
#include "BoardClockBox.h"   /* the sizes of the clocks in RayNeo's font */
#include "../firmware/src/common-v1/tio_text.h"
#include "../firmware/src/common-v1/tio_ui.h"
#include "../firmware/src/global-remote-v1/lang_flag.h"
#include "../firmware/src/font-v1/font_test.h"
#include "../firmware/src/font-v1/font_tables.inc"

_Static_assert(TIO_BOARD_LENS_W == TB_W && TIO_BOARD_LENS_H == TB_H, "the lens");
_Static_assert(TIO_BOARD_LENS_CLOCKS == TB_REC_BLOCKS_MAX, "a page of clocks");

/* The example that is drawn now. fm_board_live has no argument to hand it over with. */
static const TSLive *LensLive;
bool fm_board_live(uint32_t now, TSLive *out) { (void)now; *out = *LensLive; return true; }

/* ---- 3. the canvas ---- */
/* TBCur.root points to it. missing counts the characters that no table holds. */
typedef struct { uint8_t *gray; TIOBoardLensResult *out; unsigned missing; } LensCanvas;

static uint8_t lens_level(uint32_t color) { return (uint8_t)(color >> 8); }   /* the green byte */
static void lens_fill(LensCanvas *v, int x, int y, int w, int h, uint8_t g) {
    for (int r = y < 0 ? 0 : y; r < y + h && r < TB_H; r++)
        for (int c = x < 0 ? 0 : x; c < x + w && c < TB_W; c++) v->gray[r * TB_W + c] = g;
}
/* A character's two glyph words in f, or NULL. */
static const uint32_t *lens_glyph(const TFTFont *f, uint32_t cp) {
    const TFTDsc *d = f->dsc;
    for (unsigned i = 0; i < (d->bits & 0x1ffu); i++) {
        const TFTCmap *m = &d->cmaps[i];
        if (cp < m->range_start || cp >= m->range_start + m->range_length) continue;
        uint32_t at = cp - m->range_start, id = 0;
        if (m->type == TFT_ABI_CMAP_FORMAT0_TINY) id = m->glyph_id_start + at;
        else for (unsigned k = 0; k < m->list_length; k++) if (m->unicode_list[k] == at) { id = m->glyph_id_start + k; break; }
        if (id) return d->glyph_dsc + 2 * id;
    }
    return NULL;
}
typedef struct { int adv, box_w, box_h, ofs_x, ofs_y; const uint8_t *bits; } LensGlyph;
static LensGlyph lens_describe(const TFTFont *f, const uint32_t *w) {
    LensGlyph g = {(int)(((w[0] >> 20) + 8u) >> 4), (int)(w[1] & 255u), (int)(w[1] >> 8 & 255u), (int8_t)(w[1] >> 16), (int8_t)(w[1] >> 24),
                   ((const TFTDsc *)f->dsc)->glyph_bitmap + (w[0] & 0xfffffu)};
    return g;
}
/* s in one font at (x, y), clipped to w x h. Font NULL: the 24 px text, whose tables are 12 px and drawn doubled: Latin, then Chinese,
 * then the extension, the glasses' own order. A character in none of them draws nothing (the glasses would take one of RayNeo's fonts) and takes
 * the width that the layout gave it. */
static void lens_text(LensCanvas *v, const TFTFont *font, int x, int y, int w, int h, uint8_t level, const char *s) {
    static const TFTFont *const text[] = {&tft_lat24_font, &tft_cjk24_font, &tft_ext24_font};
    const TFTFont *first = font ? font : text[0];
    int by = font ? 1 : 2, pen = x, base = y + (int)(first->line_height - first->base_line);
    for (size_t i = 0; s && s[i];) {
        uint32_t cp = tb_utf8_next(s, &i);
        const TFTFont *f = first;
        const uint32_t *words = lens_glyph(f, cp);
        for (unsigned k = 1; !font && !words && k < sizeof text / sizeof text[0]; k++) words = lens_glyph(f = text[k], cp);
        if (!words) { v->missing++; pen += tb_cp_px(cp); continue; }
        LensGlyph g = lens_describe(f, words);
        int gx = pen + g.ofs_x * by, gy = base - (g.box_h + g.ofs_y) * by;
        for (int r = 0; r < g.box_h * by; r++)
            for (int c = 0; c < g.box_w * by; c++) {
                unsigned bit = (unsigned)(r / by * g.box_w + c / by);
                int px = gx + c, py = gy + r;
                if (!(g.bits[bit / 8] >> (7 - bit % 8) & 1u) || px < x || px >= x + w || py < y || py >= y + h) continue;
                if (px >= 0 && px < TB_W && py >= 0 && py < TB_H) v->gray[py * TB_W + px] = level;
            }
        pen += g.adv * by;
    }
}
/* Every call takes the cursor one child further, as the glasses' does: tb_main.c keeps child numbers. The handle they return is the canvas:
 * it is only compared with NULL. */
static void *lens_label(TBCur *c, const TFTFont *font, int x, int y, int w, int h, uint32_t color, const char *s) {
    lens_text(c->root, font, x, y, w, h, lens_level(color), s);
    c->k++;
    return c->root;
}
void *tb_label(TBCur *c, int x, int y, int w, uint32_t color, const char *s) { return lens_label(c, NULL, x, y, w, TB_TEXT_H, color, s); }
void *tb_label_in(TBCur *c, int x, int y, int w, int h, uint32_t color, const char *s, void *f) { return lens_label(c, f, x, y, w, h, color, s); }
void *tb_icon_label(TBCur *c, int x, int y, int w, int h, uint32_t color, const char *s) { return lens_label(c, &tft_tbi24_font, x, y, w, h, color, s); }
void *tb_text_fit(TBCur *c, int x, int y, int w, uint32_t color, const char *s) {
    char fit[TB_TXT + TB_DAY_MARK_MAX + 4];
    (void)tb_fit(s, w, fit, sizeof fit);
    return tb_label(c, x, y, w, color, fit);
}
void *tb_box(TBCur *c, int x, int y, int w, int h, uint32_t color, bool shown) {
    if (shown) lens_fill(c->root, x, y, w, h, lens_level(color));
    c->k++;
    return c->root;
}
void *tb_bar(TBCur *c, int x, int y, int w, int h, int radius, uint32_t color) { (void)radius; return tb_box(c, x, y, w, h, color, true); }
void tb_place_label(void *label, int x, int y, int w) { (void)label; (void)x; (void)y; (void)w; }
void *tb_child_at(void *root, uint32_t i) { (void)root; (void)i; return NULL; }
const char *tb_str(unsigned key, unsigned lang) { return tio_text(key, lang == TLG_ZH ? TLG_ZH : TLG_EN); }
void tb_gmtime(int64_t t, TBTm *out) {
    time_t at = (time_t)t;
    struct tm s = {0};
    if (!gmtime_r(&at, &s)) { s.tm_mday = 1; s.tm_year = 70; s.tm_wday = 4; }
    *out = (TBTm){s.tm_sec, s.tm_min, s.tm_hour, s.tm_mday, s.tm_mon, s.tm_year, s.tm_wday, s.tm_yday};
}
/* The edge stop is not a page at rest and is never drawn here. */
const void *tb_icon48_font(TBTail *t) { (void)t; return NULL; }
void tb_icon48_used(TBTail *t, void *label) { (void)t; (void)label; }

/* ---- 4. the clock ---- */
/* The digit table of a pixel, segment or dot-matrix clock. */
static const TFTFont *lens_digits(TBClockPick p) {
    static const TFTFont *const pixel[4] = {&tft_clk24_font, &tft_clk48_font, &tft_clk72_font, &tft_clk96_font};
    static const TFTFont *const segment[3] = {&tft_seg34_font, &tft_seg51_font, &tft_seg68_font};
    static const TFTFont *const dots[3] = {&tft_dot28_font, &tft_dot49_font, &tft_dot63_font};
    unsigned s = p.size > TB_SIZE_XL ? TB_SIZE_XL : p.size;
    if (p.style == TB_STYLE_SEGMENT && s >= TB_SIZE_M) return segment[s - TB_SIZE_M];
    if (p.style == TB_STYLE_DOTS && s >= TB_SIZE_M) return dots[s - TB_SIZE_M];
    return pixel[s];
}
/* The ink of the widest time in f, from a label's top left (tb_clock.c measure_ink), the label's width, and the widest digit. */
typedef struct { int x0, x1, y0, y1, adv, digit; } LensInk;
static LensInk lens_ink(const TFTFont *f) {
    LensInk k = {1 << 20, -(1 << 20), 1 << 20, -(1 << 20), 0, 0};
    for (unsigned place = 0; place < 5; place++) {
        int widest = 0;
        for (const char *s = place == 2 ? ":" : "0123456789"; *s; s++) {
            const uint32_t *words = lens_glyph(f, (uint8_t)*s);
            if (!words) continue;
            LensGlyph g = lens_describe(f, words);
            int left = k.adv + g.ofs_x, top = (int)(f->line_height - f->base_line) - g.box_h - g.ofs_y;
            if (g.box_w && g.box_h) {
                if (left < k.x0) k.x0 = left;
                if (left + g.box_w > k.x1) k.x1 = left + g.box_w;
                if (top < k.y0) k.y0 = top;
                if (top + g.box_h > k.y1) k.y1 = top + g.box_h;
            }
            if (g.adv > widest) widest = g.adv;
        }
        if (place != 2 && widest > k.digit) k.digit = widest;
        k.adv += widest;
    }
    return k;
}
/* The clock p in Main's box from the layout (at), or in the middle of a block (r). */
static void lens_clock(TBCur *c, TBClockPick p, const TBRect *r, const TBRect *at, int64_t now, bool h12, bool high) {
    LensCanvas *v = c->root;
    uint8_t level = lens_level(!high && tb_clock_level(p) == TB_CLOCK_LEVEL_FULL ? TIO_LENS_FULL : TIO_LENS_HIGH);
    char text[6];
    bool one = false;
    c->k++;
    tb_clock_text_fmt(text, now, h12, &one);
    if (p.style == TB_STYLE_ANALOGUE) {
        static uint8_t face[112 * 112];
        int d = tb_analog_px(p.size), ink = d - 2 * TB_AN_INSET;
        if (d <= 0 || (size_t)(d * d) > sizeof face) { c->ok = false; return; }
        int x = (r ? r->x + (r->w - ink) / 2 : at->x) - TB_AN_INSET, y = (r ? r->y + (r->h - ink) / 2 : at->y) - TB_AN_INSET;
        uint32_t minute = tb_minute_of(now);
        tb_analog_draw(face, d, d, minute / 60u % 24u, minute % 60u, level);
        for (int i = 0; i < d; i++) for (int k = 0; k < d; k++) lens_fill(v, x + k, y + i, 1, 1, face[i * d + k]);
        return;
    }
    if (tb_clock_vector(p.style)) {
        int w = 0, h = 0;
        TIOBoardLensClock *o = &v->out->clock[v->out->clocks];
        if (v->out->clocks >= TIO_BOARD_LENS_CLOCKS || !tio_board_clock_box(NULL, &p, &w, &h)) { c->ok = false; return; }
        v->out->clocks++;
        o->x = (int16_t)(r ? r->x + (r->w - w) / 2 : at->x);
        o->y = (int16_t)(r ? r->y + (r->h - h) / 2 : at->y);
        o->w = (int16_t)w; o->h = (int16_t)h;
        for (unsigned i = 0; i < sizeof o->text; i++) o->text[i] = text[i];
        o->style = p.style; o->size = p.size; o->gray = level;
        return;
    }
    const TFTFont *f = lens_digits(p);
    LensInk k = lens_ink(f);
    int x = (r ? r->x + (r->w - (k.x1 - k.x0)) / 2 : at->x) - k.x0, y = (r ? r->y + (r->h - (k.y1 - k.y0)) / 2 : at->y) - k.y0;
    int line = (int)f->line_height;
    /* An hour of one digit moves one digit to the right, so the minutes stay where they are. */
    lens_text(v, f, x + (one ? k.digit : 0), y, k.adv > k.x1 ? k.adv : k.x1, line > k.y1 ? line : k.y1, level, text);
}
bool tb_clock_main_box(void *tail, TBClockPick *p, int *w, int *h) { return tio_board_clock_box(tail, p, w, h); }
void *tb_clock_main(TBTail *t, TBCur *c, const uint8_t *strip, const TBCtx *x) {
    const TBMainLay *L = x->lay;
    (void)t; (void)strip;
    if (L->hidden) return NULL;
    lens_clock(c, L->pick, NULL, &L->clock, x->now, L->h12, L->pos == TB_POS_TOP);
    if (L->mark.w) (void)tb_label(c, L->mark.x, L->mark.y, L->mark.w, TIO_LENS_MID, tb_str(tb_clock_pm(x->now) ? TT_BOARD_PM : TT_BOARD_AM, x->lang));
    return NULL;
}
void tb_clock_block(TBCur *c, const TBBlock *b, const TBRect *r, const TBCtx *x) {
    lens_clock(c, tb_clock_fit(tb_clock_block_style(b->arg, x->main_style), r->w, r->h), r, NULL, x->now,
               x->rec && (x->rec[TB_REC_MAIN_CLOCK + 3] & TB_FMT_12H), false);
}
/* For changes in place, which a picture has none of. */
bool tb_clock_owns(TBTail *t, const void *label) { (void)t; (void)label; return false; }
bool tb_clock_main_drawn(TBTail *t, TBClockPick *p, int *w, int *h) { (void)t; (void)p; (void)w; (void)h; return false; }
bool tb_clock_main_date(TBTail *t, unsigned *at) { (void)t; (void)at; return false; }
bool tb_clock_mark_moved(TBTail *t, const TBRect *mark) { (void)t; (void)mark; return false; }
void tb_clocks_minute(TBTail *t, int64_t now, void *skip) { (void)t; (void)now; (void)skip; }

/* ---- 5. the glasses' drawing code ---- */
#include "../firmware/src/board-emu-v2/tb_blocks.c"
#include "../firmware/src/board-emu-v2/tb_main.c"

/* ---- 6. a page at rest ---- */
/* What Main would show with room for everything (TIOBoardLensResult.wanted). */
static uint16_t lens_wanted(const uint8_t *record, const TBData *d, const TBCtx *x, bool recorder) {
    TBMLIn in;
    relevant(record, d, x, LensLive, recorder, &in);
    unsigned lines = in.lines;
    if ((record[TB_REC_FLAGS] & TB_FLAG_ROUTE) && (lines & 1u << TB_LN_TURN)) lines = 1u << TB_LN_TURN;
    return (uint16_t)(lines | (unsigned)in.chips << TB_LINES);
}
/* A line that is drawn as its chip is wanted as that chip. */
static uint16_t lens_as_chips(uint16_t wanted, uint16_t shown) {
    static const uint8_t pair[3][2] = {{TB_LN_TIMER, TB_CH_TIMER}, {TB_LN_SOON, TB_CH_SOON}, {TB_LN_TURN, TB_CH_TURN}};
    for (unsigned i = 0; i < 3; i++)
        if (shown & TB_ML_CHIP_BIT(pair[i][1])) wanted = (uint16_t)((wanted & ~TB_ML_LINE_BIT(pair[i][0])) | TB_ML_CHIP_BIT(pair[i][1]));
    return wanted;
}
/* The page as board.c fill builds it, with nothing selected. The caller gives the language, the time and the battery in x and an empty
 * canvas and result; d is not const because Main writes the temperature's unit into it. */
static bool lens_page(const uint8_t *record, int page, TBData *d, TBCtx *x, const TSLive *live, bool recorder, LensCanvas *v) {
    static TBTail tail;
    TBPage pg;
    TBCur c = {v, 0, false, true, &tail};
    __builtin_memset(&tail, 0, sizeof tail);
    tail.page = (int8_t)page;
    tail.data = d;
    tail.lang = (uint8_t)x->lang;
    tail.timer_child = TB_TIMER_CHILD_NONE;
    if (recorder) tail.live_set = TB_ML_CHIP_BIT(TB_CH_REC);
    LensLive = live;
    x->main_style = record[TB_REC_MAIN_CLOCK];
    x->more = tb_strip_has_l2(record);
    x->rec = record;
    x->tail = &tail;
    x->mode = TB_SEL_COLUMN;
    tb_gmtime(x->now, &x->today);
    if (page ? tb_strip_side(record, page, &pg) : tb_strip_main(record, &pg)) {
        tb_pager(&c, record, page, tb_frame_pager_y(tb_page_frame(&pg)), TB_EDGE_OFF);
        tb_status_side(&tail, &c, &pg, x);
        tb_side_page(&tail, &c, &pg, d, x, false);
    } else {
        uint16_t wanted = lens_wanted(record, d, x, recorder);
        tb_pager(&c, record, 0, TB_PAGER_Y, TB_EDGE_OFF);
        tb_main_page(&tail, &c, record, d, x);
        v->out->shown = tail.live_set;
        v->out->wanted = lens_as_chips(wanted, tail.live_set);
    }
    LensLive = NULL;
    return c.ok;
}

/* The example. Every character is in the glasses' own tables. */
static const char *const LensTodo[2][TB_ROWS] = {
    {"Prepare slides for Monday's review", "Pick up parcel", "Pay rent"}, {"整理周一方案评审的幻灯片", "取快递", "交房租"}};
static const char *const LensEvent[2][3] = {{"Design review", "Dentist", "Dinner with Lin"}, {"方案评审", "牙医复诊", "和小林吃饭"}};
static const char *const LensSong[2] = {"Morning light", "晨光"};
static const char *const LensRoad[2] = {"Nanjing Rd", "南京路"};

static void lens_example(const uint8_t *record, const TIOBoardLensWant *want, TBData *d, TSLive *live) {
    unsigned zh = want->zh ? 1u : 0u;
    uint32_t now = tb_u32_time(want->now), first;
    TBTm today, day;
    __builtin_memset(d, 0, sizeof *d);
    __builtin_memset(live, 0, sizeof *live);
    live->phone = true;
    if (want->scene == TIO_BOARD_LENS_BUSY) {
        /* Within the layout's own countdown, whatever its minutes are. */
        uint32_t soon = record[TB_REC_MAIN_SOON], minutes = soon < 2u ? 1u : soon > 10u ? 10u : soon - 1u;
        first = (now / 60u + minutes) * 60u;
        if (soon && first - now >= soon * 60u) first = now + soon * 60u - 1u;
        live->pomodoro = true;
        live->pomodoro_ms = 750000u;      /* 12:30 */
        live->music_playing = true;
        live->music_title = LensSong[zh];
    } else first = (now + 3600u + 1799u) / 1800u * 1800u;   /* the next half hour that is an hour or more away */
    if (want->scene == TIO_BOARD_LENS_ROUTE) {
        live->nav_active = live->nav_turn = true;
        live->nav_icon = 3;               /* a right turn: turn_icon's order */
        live->nav_turn_m = 300;
        live->nav_remaining_m = 1200;
        (void)tb_put(live->nav_road, 0, sizeof live->nav_road, LensRoad[zh]);
    }
    d->todoN = 4;                         /* one more than a list shows */
    for (unsigned i = 0; i < TB_ROWS; i++) (void)tb_put(d->todo[i], 0, TB_TXT, LensTodo[zh][i]);
    d->schedN = 3;
    for (unsigned i = 0; i < TB_SCHED_MAX; i++) d->title_of[i] = i < 3 ? (uint8_t)i : TB_NO_TITLE;
    tb_gmtime(want->now, &today);
    for (unsigned i = 0; i < 3; i++) {
        static const uint32_t after[3] = {0, 90 * 60, 4 * 3600};
        TBEventTime *e = &d->times[i];
        e->start = first + after[i];
        e->end = e->start + 3600u;
        tb_gmtime(e->start, &day);
        e->tomorrow = day.year != today.year || day.yday != today.yday;
        (void)tb_put(d->titles[i], 0, TB_TXT, LensEvent[zh][i]);
    }
    d->wx_temp = 18;
    d->wx_icon = 101;                     /* partly cloudy */
    d->wx_have = 1;
}

#pragma GCC visibility pop

bool tio_board_lens_draw(const uint8_t *record, size_t length, int page, const TIOBoardLensWant *want,
                         uint8_t gray[TIO_BOARD_LENS_H * TIO_BOARD_LENS_W], TIOBoardLensResult *out) {
    static TBData data;
    TSLive live;
    __builtin_memset(gray, 0, TIO_BOARD_LENS_H * TIO_BOARD_LENS_W);
    __builtin_memset(out, 0, sizeof *out);
    if (tb_record_check(record, length, 0, NULL) != TB_CHK_OK) return false;
    if (page < -(int)record[TB_REC_NLEFT] || page > (int)record[TB_REC_NRIGHT]) return false;
    LensCanvas canvas = {gray, out, 0};
    TBCtx x = {.lang = want->zh ? TLG_ZH : TLG_EN, .now = want->now, .level = want->level > 100 ? -1 : want->level, .charging = want->charging != 0};
    lens_example(record, want, &data, &live);
    out->ok = lens_page(record, page, &data, &x, &live, want->scene == TIO_BOARD_LENS_BUSY, &canvas);
    return out->ok;
}
const char *tio_board_lens_tile_name(unsigned type, unsigned arg, bool zh) {
    TBBlock b = {.type = (uint8_t)type, .arg = (uint8_t)arg};
    if (type > UINT8_MAX || arg > UINT8_MAX || !tb_is_tile(type) || !tb_check_arg(type, arg, 0)) return "";
    return tb_target_name(tb_block_app(&b), zh ? TLG_ZH : TLG_EN);
}
const char *tio_board_lens_page_name(unsigned title, bool zh) { return tb_str(title_key(title), zh ? TLG_ZH : TLG_EN); }
