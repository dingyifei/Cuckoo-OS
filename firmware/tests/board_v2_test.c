/* Board system (src/board-emu-v2), host model. Host only: no device, no stock bytes. The gate runs
 * its device form through board_v2_host_test.py (test.py tmg23-board-v2); the emuOnly forms and switch
 * variants are built separately.
 *
 * The three module files are compiled into this file against the stubs below: a small LVGL model (objects with a child
 * list where LVGL 9 keeps it, a HIDDEN flag, DELETE callbacks, and for each object its place, size, colour, font and text),
 * timers with the user word where stock keeps it, and the stock calls the board makes (snapshot, local time, battery,
 * charging, gmtime_r, the I18nManager, the screen flag). It checks:
 *   - v1's readers (std::string short/long forms, vectors) and the new schedule fields, in a guest-word arena;
 *   - the tail: fill, constructor check with an overrunning constructor, arming, the 0x320 allocation;
 *   - the three pages to the designed pixel positions, both languages; the wheel (no wrap, consumed at the ends and
 *     during the 200 ms lock, other keys to stock); the tick (one change a minute, the chip on level or charging, the
 *     date on a new day, nothing else touched); wake to Main; a language change; applyDashboardUpdate (stock's record
 *     untouched; Main changes its lines in place; Right 1 rebuilds on a count change, changes texts in place otherwise;
 *     Left 1 changes nothing); the heap copy freed with the root; a dead board is plain stock; the fallback clock;
 *   - the first six screens (three pages x en/zh) rendered from the real pixel tables (font-v1/font_tables.inc:
 *     lat24 + cjk24 for text and icons, clk72 for the clock), measured with tests/lens_brightness.h; none may exceed 0.45.
 *     With an output directory argument the six renders are written there as 540x220 PGM files.
 * stage2() below: the keys that are never taken and the 1 s hold; the click hook (state 1 in each state, state 0 always forwarded untouched, no view forwarded); selection walks
 * with levels, the caret and the group bars, no snapshot read and the same tick; no highlight timer; holds back at each
 * level; a stock launch with its probe (opened, refused, gone, cancelled by a show, a page step and a root delete, kept across
 * a selection step and a data rebuild); TurboIO opens and refusals ("Did not open"); the back-to-board step; the Apps tile;
 * the name row; every side page in every selection state, both languages, with the message, under 0.45; a 200-step walk
 * with the heap and timers counted. It also builds with -DTB_CLICK_IN_VM_CHAIN=1, -DTB_BACK_TO_BOARD=0 and -DTB_TRACE=0.
 * stage3a() below: the edge stops (enter, the settle lock,
 * steps, the limits, OTA, leave by a step, a click, a hold, 3 s idle, screen off, a show, a foreign app; the page lock;
 * stock keys), the brightness calls against stubs, the quick-action tiles and the name row, the selection kept or cleared with the slow open,
 * the arrow heads on every page, the edge screens in both languages (with the auto hint under TB_BRIGHT_AUTO_HINT) under
 * 0.45, and 50 stop rounds with heap, timers and fonts counted; with -DTB_TEST_STRIP=1 the click-only and open stops,
 * Missing and Late. Variants: -DTB_TEST_STRIP=1, -DTB_BRIGHT_AUTO_HINT=1, -DTB_MODE_ONE_ENCODING=0, -DTB_NAME_ROW_EMPTY=0,
 * -DTB_KEEP_SEL_FOREIGN=0, -DTB_SCREEN_OFF_FAST=1.
 * clocks_main() below, built with -DTB_TEST_CLOCKS=1 and 2 (the
 * default build also compiles tb_clock.c in): Main from the record
 * (hollow XL with one text row; solid L with two); every clock of every test page by kind, objects, level, text and place
 * (hollow: nine labels, the shifts, the black one last; analogue: a canvas with its buffer, stride and gray level); the minute
 * on every page (texts and faces, no new object or heap); a data update on a clock page changes nothing; two rounds over
 * every page with the fonts, LVGL blocks, heap blocks and timers flat; thin with the light weight missing (the same object
 * as regular, or stock's built-in font) drawn solid; the measured step down; no vector font, no canvas, no heap for a face
 * (pixel digits of the size); no 24 px font at a root's death (the list kept, then freed); no LVGL heap for the list (Main's
 * fallback clock, a partial page); the stock root's death frees everything. Every test page rendered (the stock
 * vector fonts stood in for by the segment and dot-matrix tables), none over 0.45.
 * port_stock_new and stream_memalign malloc exactly what they are asked for, and the snapshot stub writes the last of the
 * 0xf8 bytes, so AddressSanitizer catches a short allocation or buffer; heap blocks are counted for leaks.
 *
 * Run from the repository root (host clang, AddressSanitizer; not -fsanitize=alignment: the board reads guest words):
 *   cc -std=c11 -Wall -Wextra -Werror -fsanitize=address -g $(python3 -I firmware/tests/host_layout.py --flags) \
 *      -DTIO_BOARD=1 -DTIO_EMU_ONLY=1 -DTIO_RELEASE_LABEL='"EMU-ONLY-TEST"' -I firmware/src firmware/tests/board_v2_test.c \
 *      firmware/src/common-v1/tio_text.c -o <scratch>/board_v2_test
 *   <scratch>/board_v2_test [<scratch>/renders]
 *   <scratch>/board_v2_test --render-record REC.bin|builtin FACTS.txt OUTDIR     (board_v2_test_render.inc)
 * and the same with -DTB_TEST_CLOCKS=1 and -DTB_TEST_CLOCKS=2 added to the cc line. A device tree (TMG23) is the same cc
 * line with only -DTIO_BOARD=1 (no TIO_EMU_ONLY, no label): TB_TRACE 0, no notice, no test strip. */
#include <stdio.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include <time.h>
#include "lens_brightness.h"
static uint8_t arena[65536];
#define BOARD_PTR(x) (arena + (uint32_t)(x))
/* Stock gmtime_r has the name of the host's; the board's calls go to the stub below, which uses the host's. */
static struct tm *host_gmtime_r(const time_t *t, struct tm *o) { return gmtime_r(t, o); }
#define gmtime_r tb_stock_gmtime_r
/* The board's record source is the getter tio_board_record (global-remote-v1/remote_native.c); this stub stands
 * in for it with a settable record and serial (host_rec NULL: the compiled-in record), and tio_board_record_prepare is
 * empty. The clock tests set host_rec; a stored record is not checked again by the board. */
#include "board-emu-v2/tb_strip.h"
static const uint8_t *host_rec;
static size_t host_rec_len;
static uint32_t host_serial;
static int host_prepares;
static int host_rec_none;   /* the getter gives no record (the board's strip check then fails) */
const uint8_t *tio_board_record(size_t *len, uint32_t *serial) {
  *serial = host_serial;
  if (host_rec_none) { *len = 0; return NULL; }
  if (host_rec) { *len = host_rec_len; return host_rec; }
  return tb_strip_default(len);
}
void tio_board_record_prepare(void) { host_prepares++; }
int td_gettid(void) { return 7; }   /* the board traces its thread id */
/* The last-app memory, as remote_native.c keeps it in the block: host_block false stands for "no controller
 * block" (the getter 0, the setter nothing); the setter refuses what tb_app_rememberable refuses. */
#include "board-emu-v2/tb_select.h"
static bool host_block = true;
static unsigned host_last_app;
static int host_last_sets;
unsigned tio_board_last_app(void) { return host_block ? host_last_app : 0u; }
/* The fast-turn level (remote_native.c tio_knob_fast), off but in stage_knob_fast: every other step of these tests is one stop. */
static unsigned host_fast;
unsigned tio_knob_fast(uint32_t now) { (void)now; return host_fast; }
void tio_board_last_app_set(unsigned app) { host_last_sets++; if (host_block && tb_app_rememberable(app)) host_last_app = app; }
/* TMG23: the failure events' per-boot latch (tb_guard.c tio_board_log_first, the rule tbg_latch of tb_guard.h): a mask,
 * reset by the tests that count a failure event more than once; host_log_controller false stands for "no guard block yet"
 * (before the guard's decision: only 161/1 is logged). The name is kept from the remote-controller latch it replaced. */
/* TMG23: the boot guard (tb_guard.c), stubbed: its own tests are board_guard_test.c. host_guard_allow false is a tripped
 * boot: the constructor leaves the tail unarmed. */
static bool host_guard_allow = true;
static int host_guard_calls;
bool tb_guard_allow(void) { host_guard_calls++; return host_guard_allow; }
static uint16_t host_logged;
static bool host_log_controller = true;
#include "board-emu-v2/tb_guard.h"   /* tbg_latch, the latch rule tb_guard.c uses */
bool tio_board_log_first(unsigned bit) { return tbg_latch(host_log_controller ? &host_logged : NULL, bit); }
#include "board-emu-v2/board.c"
#include "board-emu-v2/tb_blocks.c"
#include "board-emu-v2/tb_main.c"
#include "board-emu-v2/tb_clock.c"
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunused-const-variable"
#include "font-v1/font_tables.inc"
/* The view manager model: a buffer whose pointer is 4 bytes in (an unaligned word, as some tests want), big enough for the
 * manager words board.c and this test touch on the tree's base. 64 bytes on 1.0.6.11; on 1.0.7.22 the return-home word
 * is the last word (+0x48), so the buffer ends after it and holds the board and state words too. */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
#define BV2_VM_BYTES (4u + TIO_STOCK_MANAGER_RETURN_HOME + 4u)
_Static_assert(4u + TIO_STOCK_MANAGER_RETURN_HOME + 4u <= BV2_VM_BYTES && 4u + TIO_STOCK_MANAGER_STATE + 4u <= BV2_VM_BYTES && 4u + TB_STOCK_MANAGER_BOARD + sizeof(void *) <= BV2_VM_BYTES,
               "the view manager words fit the model");
#else
#define BV2_VM_BYTES 64
#endif
#pragma clang diagnostic pop

static int fails, checks;
#define CHECK(c) do { checks++; if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

/* ---- LVGL model ---- */
enum { K_BOX = 1, K_LABEL = 2, K_CANVAS = 3 };
typedef struct Obj {
  uint8_t head[16];            /* +8: the special attributes pointer (TIO_STOCK_OBJ_SPEC_ATTR) */
  uint8_t spec[48];            /* +0: children array (TIO_STOCK_SPEC_CHILDREN), +0x2c: u16 count (TIO_STOCK_SPEC_CHILD_CNT) */
  struct Obj *kids[64];
  struct Obj *parent;
  uint16_t n;
  uint32_t flags;
  int alive, adds, kind, sets;
  int x, y, w, h;
  uint32_t color, bg;
  const TFTFont *font;
  const uint8_t *buf;          /* a canvas: its buffer, size and stride, and how often it was invalidated */
  int cw, ch, stride, inval;
  char text[96];
  void (*on_delete)(void *);
  void *on_delete_user;
} Obj;
typedef struct { void *user; unsigned code, key; } FakeEvent;
static Obj pool[90000];   /* rebuilds per selection step (the model never reuses a deleted object); the fast-turn stage adds about 7,500 */
static int npool, deletes;
static void obj_sync(Obj *o) {
  void *sp = o->spec, *k = o->kids;
  uint16_t n = o->n;
  memcpy(o->head + TIO_STOCK_OBJ_SPEC_ATTR, &sp, sizeof sp);
  memcpy(o->spec + TIO_STOCK_SPEC_CHILDREN, &k, sizeof k);
  memcpy(o->spec + TIO_STOCK_SPEC_CHILD_CNT, &n, sizeof n);
}
static Obj *new_obj(Obj *parent, int kind) {
  if (npool >= (int)(sizeof pool / sizeof pool[0])) { printf("pool exhausted\n"); exit(2); }
  Obj *o = &pool[npool++];
  memset(o, 0, sizeof *o);
  o->alive = 1; o->kind = kind; o->parent = parent;
  if (parent) {
    if (parent->n >= 64) { printf("too many children\n"); exit(2); }
    parent->kids[parent->n++] = o;
    obj_sync(parent);
  }
  obj_sync(o);
  return o;
}
static void del_obj(Obj *o) {
  if (!o->alive) { printf("double delete\n"); fails++; return; }
  if (o->on_delete) { FakeEvent e = {o->on_delete_user, TIO_STOCK_EVENT_DELETE, 0}; o->on_delete(&e); }
  while (o->n) del_obj(o->kids[o->n - 1]);
  o->alive = 0;
  deletes++;
  if (o->parent) {
    Obj *p = o->parent;
    for (uint16_t i = 0; i < p->n; i++)
      if (p->kids[i] == o) { memmove(&p->kids[i], &p->kids[i + 1], (size_t)(p->n - i - 1) * sizeof p->kids[0]); p->n--; break; }
    obj_sync(p);
  }
}
static Obj *find_text(Obj *o, const char *s) {
  if (o->alive && o->kind == K_LABEL && strcmp(o->text, s) == 0 && !(o->flags & TIO_STOCK_OBJ_FLAG_HIDDEN)) return o;
  for (uint16_t i = 0; i < o->n; i++) { Obj *r = find_text(o->kids[i], s); if (r) return r; }
  return NULL;
}
static int sets_total(Obj *o) { int s = o->sets; for (uint16_t i = 0; i < o->n; i++) s += sets_total(o->kids[i]); return s; }
/* A digest of what a tree shows: every object's kind, flags, box, colour, font and text, in child order (FNV-1a). */
__attribute__((unused)) static uint64_t fnv(uint64_t h, const void *p, size_t n) { const uint8_t *b = p; while (n--) { h ^= *b++; h *= 0x100000001b3ull; } return h; }
__attribute__((unused)) static uint64_t tree_sig(const Obj *o, uint64_t h) {
  int v[8] = {o->alive, o->kind, o->x, o->y, o->w, o->h, (int)o->n, (int)o->flags};
  h = fnv(h, v, sizeof v); h = fnv(h, &o->color, sizeof o->color); h = fnv(h, &o->bg, sizeof o->bg); h = fnv(h, &o->font, sizeof o->font);
  h = fnv(h, o->text, strlen(o->text) + 1);
  for (uint16_t i = 0; i < o->n; i++) h = tree_sig(o->kids[i], h);
  return h;
}
/* Fonts: tft_page_font(24) is the module's 24 px node font (lat24, then cjk24: the 12 px tables, drawn doubled); menu_font(48,0) a stock vector font (not drawn here). */
static TFTFont font24[2], font48, stock24;
static bool fonts_out;   /* the start has not put the module's fonts in yet: tft_page_font(24) is stock's own font */
static int fail_create, fail_add_event, fail_heap, fail_font, fail_font24;
void *tio_lv_obj_create_ex(void *p, uint32_t f) { (void)f; return fail_create ? NULL : new_obj(p, K_BOX); }
static int fail_label;   /* TMG23: label creation fails (a partial page) */
void *native_label_create(void *p) { return fail_label ? NULL : new_obj(p, K_LABEL); }
void *tft_page_font(int a) { return a == 24 && !fail_font24 ? (void *)(fonts_out ? &stock24 : &font24[0]) : NULL; }
int tft_text_covered(const TFTFont *f, const char *s) { return f == &font24[0] && s && s[0]; }
void *menu_font(int a, int b) { (void)b; return a == 48 ? (void *)&font48 : NULL; }
void tio_lv_obj_delete(void *o) { del_obj(o); }
void tio_lv_obj_remove_flag(void *o, uint32_t f) { ((Obj *)o)->flags &= ~f; ((Obj *)o)->sets++; }
void tio_lv_obj_add_flag(void *o, uint32_t f) { ((Obj *)o)->flags |= f; ((Obj *)o)->adds++; ((Obj *)o)->sets++; }
bool native_has_flag(void *o, uint32_t f) { return (((Obj *)o)->flags & f) == f; }
void tio_lv_obj_set_size(void *a, int b, int c) { Obj *o = a; if (o->w != b || o->h != c) o->sets++; o->w = b; o->h = c; }
void native_align(void *a, int b, int c, int d) { Obj *o = a; CHECK(b == 1); if (o->x != c || o->y != d) o->sets++; o->x = c; o->y = d; }
/* Label calls on an object that is not a label write label fields past a plain lv_obj on the target: a failure here. */
static int wrong_kind;
static void need_label(Obj *o, const char *what) { if (o->kind != K_LABEL) { printf("FAIL: %s on a non-label object\n", what); fails++; wrong_kind++; } }
static void icon_font_check(const Obj *o, const char *s);   /* TMG23, below the font registries */
/* untrack_icon_once makes the next label given private-use text drop out of its parent's child list, so
 * tb_icon_label cannot find it (its untracked branch); the label goes back at its next font move. */
static int untrack_icon_once, untrack_hits;
static int untrack_batt_only;   /* only a battery icon (U+E018..E01D) is untracked */
static bool is_batt_icon(const char *s) {
  return s && (unsigned char)s[0] == 0xee && (unsigned char)s[1] == 0x80 && (unsigned char)s[2] >= 0x98 && (unsigned char)s[2] <= 0x9d && !s[3];
}
static Obj *untracked;
static bool has_pua(const char *s);
static void untrack(Obj *o) {
  Obj *p = o->parent;
  for (int i = 0; p && i < p->n; i++) if (p->kids[i] == o) { memmove(&p->kids[i], &p->kids[i + 1], (size_t)(p->n - i - 1) * sizeof p->kids[0]); p->n--; obj_sync(p); untracked = o; untrack_hits++; return; }
}
void native_label_text(void *o, const char *s) {
  need_label(o, "label text"); icon_font_check(o, s); snprintf(((Obj *)o)->text, sizeof ((Obj *)o)->text, "%s", s); ((Obj *)o)->sets++;
  if (untrack_icon_once && has_pua(s) && (!untrack_batt_only || is_batt_icon(s))) { untrack_icon_once = 0; untrack(o); }
}
/* TMG23: a label is never moved to a font outside the board's icon fonts while it holds private-use text
 * (LVGL re-measures at once, and the stock 24 px chain holds no icons since TMG23): counted, and the run asserts 0. */
static int pua_font_moves;
static void pua_move_check(const Obj *o, const void *font);   /* below the font registries */
void menu_text_font(void *a, void *b, uint32_t c) {
  (void)c; pua_move_check(a, b); ((Obj *)a)->font = b;
  if (a == untracked) { Obj *o = a, *p = o->parent; p->kids[p->n++] = o; obj_sync(p); untracked = NULL; }
}
void native_text_color(void *a, uint32_t b, uint32_t c) { (void)c; Obj *o = a; need_label(o, "text colour"); if (o->color != b) o->sets++; o->color = b; }
void dc_text_mode(void *a, int b) { (void)a; CHECK(b == 4); }
void dc_remove_style(void *a) { (void)a; }
void tio_lv_obj_set_style_bg_color(void *a, uint32_t b, uint32_t c) { (void)c; ((Obj *)a)->bg = b; }
void tio_lv_obj_set_style_bg_opa(void *a, uint8_t b, uint32_t c) { (void)a; (void)b; (void)c; }
void tio_lv_obj_set_style_radius(void *a, int b, uint32_t c) { (void)a; (void)b; (void)c; }
unsigned native_event_code(void *e) { return ((FakeEvent *)e)->code; }
unsigned native_event_key(void *e) { return ((FakeEvent *)e)->key; }
void *stream_event_user(void *e) { return ((FakeEvent *)e)->user; }
void *stream_add_event(void *o, void (*cb)(void *), uint32_t code, void *user) {
  if (fail_add_event) return NULL;
  CHECK(code == TIO_STOCK_EVENT_DELETE);
  ((Obj *)o)->on_delete = cb;
  ((Obj *)o)->on_delete_user = user;
  return o;
}
typedef struct { _Alignas(8) uint8_t buf[48]; void (*cb)(void *); int alive; uint32_t period; } Timer;
static Timer timers[1024];
static int ntimers, live_timers;
static void (*fail_timer_cb)(void *);   /* timer creation fails for this callback (tick or probe_tick) */
void *stream_timer_create(void (*cb)(void *), uint32_t period, void *user) {
  if (fail_timer_cb && cb == fail_timer_cb) return NULL;
  Timer *t = &timers[ntimers++];
  memset(t, 0, sizeof *t);
  t->cb = cb; t->alive = 1; t->period = period;
  memcpy(t->buf + 4 + TIO_STOCK_TIMER_USER, &user, sizeof user);
  live_timers++;
  return t->buf + 4;
}
static Timer *timer_of(void *h) { for (int i = 0; i < ntimers; i++) if (timers[i].buf + 4 == (uint8_t *)h) return &timers[i]; return NULL; }
void stream_timer_delete(void *h) { Timer *t = timer_of(h); if (!t || !t->alive) { printf("bad timer delete\n"); fails++; return; } t->alive = 0; live_timers--; }
static void run_timer(void *h) { Timer *t = timer_of(h); CHECK(t && t->alive); if (t && t->alive) t->cb(h); }
static int heap_blocks;
static int heap_fail_after = -1;   /* >= 0: that many allocations succeed, then every one fails */
void *stream_memalign(size_t a, size_t n) {
  if (fail_heap) return NULL;
  if (heap_fail_after == 0) return NULL;
  if (heap_fail_after > 0) heap_fail_after--;
  heap_blocks++;
  if (a < 64) return malloc(n);
  void *p = NULL;
  return posix_memalign(&p, a, n) ? NULL : p;
}
void stream_free(void *p) { if (p) heap_blocks--; free(p); }
static uint32_t tick_ms = 1000;
uint32_t stream_tick(void) { return tick_ms; }

/* ---- stock and system model ---- */
static int64_t now_value;
static int batt_value = 80;
static bool charging_value, screen_on = true;
static const char *lang_code = "en-US";
static uint8_t dummy[16];
void *nav_monitors(void) { return dummy; }
void *fm_system(void *a) { (void)a; return dummy; }
void *fm_battery_monitor(void *a) { (void)a; return dummy; }
int64_t fm_local_time(void *a) { (void)a; return now_value; }
/* The live status (focus_menu_native.c fm_board_live), by default the link up and nothing
 * live; tests/board_v2_test_4c.inc sets host_live. */
static TSLive host_live = {.phone = true};
static bool host_menu = true;
static int host_live_calls;
bool fm_board_live(uint32_t now, TSLive *out) { (void)now; host_live_calls++; *out = host_live; return host_menu; }
int fm_battery_level(void *a) { (void)a; return batt_value; }
bool fm_battery_charging(void *a) { (void)a; return charging_value; }
bool focus_screen_on(void) { return screen_on; }
static int gmtime_calls;
void *tb_stock_gmtime_r(const int64_t *t, void *out) {
  time_t tt = (time_t)*t;
  struct tm s;
  TBStockTm *o = out;
  gmtime_calls++;
  if (!host_gmtime_r(&tt, &s)) return NULL;
  o->sec = s.tm_sec; o->min = s.tm_min; o->hour = s.tm_hour; o->mday = s.tm_mday; o->mon = s.tm_mon; o->year = s.tm_year;
  o->wday = s.tm_wday; o->yday = s.tm_yday; o->isdst = 0;
  return out;
}
void *i18n_manager(void) { return dummy; }
const char *i18n_current_code(void *m) { CHECK(m == dummy); return lang_code; }
bool i18n_is_chinese(const char *c) { return c && (!strcmp(c, "zh-CN") || !strcmp(c, "zh-HK") || !strcmp(c, "zh-TW")); }
static uint32_t snap_todo, snap_sched;
static uint32_t snap_wx, snap_wx_gen;   /* the current weather's address and its generation (0: no weather) */
static int snapshot_calls;
void *dashboard_manager(void) { return dummy; }
int dashboard_snapshot(void *m, void *buf) {
  uint32_t *w = buf;
  CHECK(m == dummy);
  snapshot_calls++;
  for (unsigned i = 0; i < TB_STOCK_SNAPSHOT_BYTES / 4u; i++) w[i] = 0;   /* stock clears all 0xf8 bytes */
  w[TB_STOCK_SNAPSHOT_TODO] = snap_todo;
  w[TB_STOCK_SNAPSHOT_SCHEDULE] = snap_sched;
  w[TB_STOCK_SNAPSHOT_WEATHER] = snap_wx;
  w[TB_STOCK_SNAPSHOT_WX_GEN] = snap_wx_gen;
  return 1;
}
static char log_ring[64][200];
static unsigned log_at;
static int logs, trace165;
static int ev_count[8][8];   /* TMG23: [event - 160][result] lines logged */   /* trace165: the "font kept" trace line (event 165 result 1) */
void native_log(unsigned a, unsigned b, unsigned c, unsigned d, const char *f, ...) {
  (void)a; (void)b; (void)c; (void)d;
  char line[256];
  va_list ap;
  va_start(ap, f); vsnprintf(line, sizeof line, f, ap); va_end(ap);
  if (!strcmp(line, "[TurboBoard] event=165 result=1")) trace165++;
  unsigned ee, rr;   /* TMG23: every failure event line, counted by (event, result) */
  if (sscanf(line, "[TurboBoard] event=%u result=%u", &ee, &rr) == 2 && ee >= 160 && ee <= 167 && rr < 8) ev_count[ee - 160][rr]++;
  if (TB_INJECT && sscanf(line, "[TurboBoard] event=%u result=%u", &ee, &rr) == 2) printf("injected run: %s\n", line);   /* seen even if the run stops later */
  snprintf(log_ring[log_at++ % 64], sizeof log_ring[0], "%s", line);   /* the last 64 lines, for trace checks */
  logs++;
}
static size_t last_new;
void *port_stock_new(size_t n) { last_new = n; return malloc(n); }
static uint32_t ctor_bytes = TB_STOCK_BOARD_BYTES, ctor_args[4];
void stock_board_ctor(void *bv, uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
  memset(bv, 0, ctor_bytes);
  ctor_args[0] = a; ctor_args[1] = b; ctor_args[2] = c; ctor_args[3] = d;
}
static int show_calls, event_calls, apply_calls;
void stock_board_show(void *bv) {
  show_calls++;
  Obj *root = ptr(bv, TB_STOCK_BOARD_ROOT);
  if (root) root->flags &= ~(uint32_t)TIO_STOCK_OBJ_FLAG_HIDDEN;
}
static bool event_result;
bool stock_board_event(void *bv, void *e) { (void)bv; (void)e; event_calls++; return event_result; }
static uint8_t apply_ok = 1;
static Obj *apply_new_child_parent;
void *stock_board_apply(void *out, void *vm, uint32_t dirty, uint32_t layout, uint32_t data) {
  uint8_t *o = out;
  uint32_t l = apply_ok ? 0 : layout, d = apply_ok ? 0 : data;
  (void)vm;
  apply_calls++;
  memset(o, 0xee, 12);
  o[0] = apply_ok; o[1] = apply_ok ? 0 : (uint8_t)dirty;
  memcpy(o + 4, &l, 4); memcpy(o + 8, &d, 4);
  if (apply_new_child_parent) { (void)new_obj(apply_new_child_parent, K_BOX); apply_new_child_parent = NULL; }
  return out;
}
/* The stock calls of the click site, the launch and the back-to-board step. */
void *volatile tio_view_manager_global;   /* the stock ViewManager singleton (firmware_profile.h's tio_view_manager()) */
static int set_state_calls, report_calls, open_calls, board_open_calls;
static unsigned last_state, last_board_open;
static void *last_state_vm;
static const char *last_open, *top_app = "com.rayneo.liteos.launcher";
static bool board_open_result = true, refuse_after_leaving, open_kills_root;
static void *show_in_set_state;   /* a board whose show stock runs inside setState(0) */
void nav_set_state(void *vm, unsigned st) {
  set_state_calls++; last_state = st; last_state_vm = vm;
  memcpy((uint8_t *)vm + TIO_STOCK_MANAGER_STATE, &(uint32_t){st}, 4);   /* stock's setState changes the state word */
  if (st == 0 && show_in_set_state) m8_hook_board_show(show_in_set_state);
}
const char *nav_top_app(void) { return top_app; }
void native_report_activity(void) { report_calls++; }
static Obj *root;
int stock_app_open(const char *name) {
  open_calls++; last_open = name;
  if (open_kills_root && root) { for (uint16_t i = root->n; i > 0; i--) if (root->kids[i - 1]->on_delete) del_obj(root->kids[i - 1]); }   /* stock unloads our view */
  return name && *name ? 1 : 0;
}
bool tn_board_open(void *vm, unsigned app) {
  board_open_calls++; last_board_open = app;
  if (board_open_result || refuse_after_leaving) memcpy((uint8_t *)vm + TIO_STOCK_MANAGER_STATE, &(uint32_t){1}, 4);   /* the page's own setState */
  return board_open_result && !refuse_after_leaving;
}
static int live_fonts, fonts_made, live_lv;
/* The fonts the module makes (tft_digit_font_new) are counted and registered, so tio_lv_free can tell a font from
 * the clock list (tio_lv_malloc); a font freed while a label holds it fails. Their get_glyph_dsc is the host's fmt_txt
 * descriptor reader below, as the firmware's copies carry the built-in font's. */
static const void *font_reg[256];
static int nfont_reg;
static bool host_glyph_dsc(const TFTFont *f, TBGlyphDsc *g, uint32_t cp, uint32_t next);
const TFTFont tio_lv_font_builtin;
static TFTFont *font_copy(const TFTFont *tmpl) {
  TFTFont *f = malloc(sizeof *f);
  memcpy(f, tmpl, sizeof *f);
  f->get_glyph_dsc = (void (*)(void))host_glyph_dsc;
  f->fallback = NULL;
  return f;
}
const TFTFont *tft_clock_font_new(void) { return NULL; }   /* the board asks tft_digit_font_new */
const TFTFont *tft_digit_font_new(unsigned table) {
  static const TFTFont *const tmpl[TFT_DIGITS_COUNT] = {&tft_clk24_font, &tft_clk48_font, &tft_clk72_font, &tft_clk96_font,
    &tft_seg34_font, &tft_seg51_font, &tft_seg68_font, &tft_dot28_font, &tft_dot49_font, &tft_dot63_font};
  if (fail_font || table >= TFT_DIGITS_COUNT) return NULL;
  TFTFont *f = font_copy(tmpl[table]);
  live_fonts++; fonts_made++;
  if (nfont_reg < 256) font_reg[nfont_reg++] = f;
  return f;
}
static int fail_lv;
void *tio_lv_malloc(size_t n) { if (fail_lv) return NULL; live_lv++; return malloc(n); }
/* The 48 px icon font (the edge stop), counted and registered with the clock fonts (it is listed in the root's
 * clock list). */
const TFTFont *tft_icon48_font_new(void) {
  if (fail_font) return NULL;
  TFTFont *f = malloc(sizeof *f);
  memcpy(f, &tft_ico48_font, sizeof *f);
  live_fonts++; fonts_made++;
  if (nfont_reg < 256) font_reg[nfont_reg++] = f;
  return f;
}
/* TMG23: the board's 24 px icon font (one per root, made on its first icon label), counted and registered the same way. */
/* Kept out of live_fonts and fonts_made (the clock and 48 px icon fonts' counts): its own counts and registry; a free while a
 * label still holds it fails as for the others. */
static int icon24_made, live_icon24, fail_icon24;
static const void *icon24_reg[256];
static int nicon24_reg;
const TFTFont *tft_icon24_font_new(void) {
  if (fail_font || fail_icon24) return NULL;
  TFTFont *f = malloc(sizeof *f);
  memcpy(f, &tft_tbi24_font, sizeof *f);
  live_icon24++; icon24_made++;
  if (nicon24_reg < 256) icon24_reg[nicon24_reg++] = f;
  return f;
}
/* TMG23: every text a label gets is checked against its font. A text with a private-use code point (the board's icons
 * and marks) must be in one of the board's own icon fonts (the 24 px icon font or the 48 px one), never in the stock 24 px
 * chain (which holds no icon); a label in the 24 px icon font holds icons and marks only (or nothing). */
static int icon_texts;
static bool is_icon24(const void *f) { for (int i = 0; i < nicon24_reg; i++) if (icon24_reg[i] == f) return true; return false; }
static bool is_icon48(const void *f) {
  for (int i = 0; i < nfont_reg; i++) if (font_reg[i] == f) return ((const TFTFont *)f)->line_height == tft_ico48_font.line_height;
  return false;
}
static bool has_pua(const char *s) {
  for (size_t i = 0; s && s[i];) { uint32_t c = tb_utf8_next(s, &i); if (c >= 0xE000u && c <= 0xF8FFu) return true; }
  return false;
}
static void pua_move_check(const Obj *o, const void *font) {
  if (is_icon24(font) || is_icon48(font)) return;
  for (size_t i = 0; o->text[i];) { uint32_t c = tb_utf8_next(o->text, &i); if (c >= 0xE000u && c <= 0xF8FFu) { pua_font_moves++; return; } }
}
static void icon_font_check(const Obj *o, const char *s) {
  bool pua = false, other = false;
  uint32_t first = 0;
  for (size_t i = 0; s && s[i];) { uint32_t c = tb_utf8_next(s, &i); if (c >= 0xE000u && c <= 0xF8FFu) { if (!pua) first = c; pua = true; } else other = true; }
  if (pua) icon_texts++;
  if (pua && !is_icon24(o->font) && !is_icon48(o->font)) { printf("FAIL: icon text U+%04X in a label outside the board's icon fonts\n", (unsigned)first); fails++; }
  if (other && is_icon24(o->font)) { printf("FAIL: text \"%s\" in the 24 px icon font\n", s); fails++; }
}
/* Stock's brightness getter and setter, the OTA byte and the auto-brightness getter. */
static int bright_level = 6, bright_get_override = -1, bright_sets, bright_gets, bright_last_set = -1, bright_last_trigger = -1;
volatile uint8_t stock_pref_force_sync;
int stock_brightness_get(void) { bright_gets++; return bright_get_override >= 0 ? bright_get_override : bright_level; }
/* Stock's recorder state (0: no service) and unit setting (Celsius), with call counts. */
static int host_recorder, host_recorder_calls, host_unit = 1, host_units_calls, host_unit_reads;
static uint8_t host_units_obj[0x20];
/* TMG23 R6: the registry and its find, modelled: host_registry_absent (no registry), host_service_absent (a miss),
 * host_store_null (the service with a NULL state store). The find checks the name it gets is the long-mode string. */
static bool host_registry_absent, host_service_absent, host_store_null;
static uint8_t host_reg_obj[40], host_service[0x20], host_store[12];
void *stock_service_registry(void) { return host_registry_absent ? NULL : host_reg_obj; }
void *stock_service_find(void *reg, const void *name) {
  const struct { uint32_t cap, size; const char *data; } *s = name;
  CHECK(reg == host_reg_obj && (s->cap & 1u) && s->size == 15u && !memcmp(s->data, "RecorderService", 15));
  host_recorder_calls++;
  if (host_service_absent) return NULL;
  uint8_t *store = host_store_null ? NULL : host_store;
  host_store[8] = (uint8_t)host_recorder;
  memcpy(host_service + 0x14, &store, sizeof store);
  return host_service;
}
void *stock_units_get(void) { host_units_calls++; return host_units_obj; }
int stock_units_temp(void *u) { CHECK(u == host_units_obj); host_unit_reads++; return host_unit; }
static int bright_get_after_set = -1;   /* what the getter returns after the next set (-1: the level) */
void stock_brightness_set(int level, int trigger) {
  bright_sets++; bright_last_set = level; bright_last_trigger = trigger; bright_level = level;
  if (bright_get_after_set >= 0) { bright_get_override = bright_get_after_set; bright_get_after_set = -1; }
}
static bool auto_value = true;
static int auto_calls;
bool stock_auto_brightness(void) { auto_calls++; return auto_value; }
void tio_lv_free(void *p) {
  bool font = false, icon24 = false;
  for (int i = 0; i < nfont_reg; i++) if (font_reg[i] == p) { font = true; font_reg[i] = font_reg[--nfont_reg]; break; }
  for (int i = 0; i < nicon24_reg; i++) if (icon24_reg[i] == p) { icon24 = true; icon24_reg[i] = icon24_reg[--nicon24_reg]; break; }
  if (icon24) {
    for (int i = 0; i < npool; i++)
      if (pool[i].alive && pool[i].font == p) { printf("FAIL: icon24 font freed while a label holds it\n"); fails++; }
    live_icon24--;
  } else if (font) {
    for (int i = 0; i < npool; i++)
      if (pool[i].alive && pool[i].font == p) { printf("FAIL: font freed while a label holds it\n"); fails++; }
    live_fonts--;
  } else live_lv--;
  free(p);
}
/* The stock vector fonts (host stand-ins, never drawn by the firmware tables): regular = the segment tables at 48, 72 and
 * 96 px (their "13:47" is within 10 px of the design's solid sizes), light = the dot-matrix tables; wide_standin makes the
 * regular ones the pixel tables (wider than the design's solid, for the measured step down). light_mode: 0 the light file
 * is missing (stock returns the regular font), 1 present, 2 stock's built-in font; vector_missing: every size is stock's
 * built-in font. */
static TFTFont *vec_reg[3], *vec_light[3], *vec_wide[3];
static int light_mode, vector_missing, wide_standin, app_font_calls;
const TFTFont *app_font_get(int size, int pixel, int kind, int style) {
  static const TFTFont *const reg[3] = {&tft_seg34_font, &tft_seg51_font, &tft_seg68_font};
  static const TFTFont *const light[3] = {&tft_dot28_font, &tft_dot49_font, &tft_dot63_font};
  static const TFTFont *const wide[3] = {&tft_clk48_font, &tft_clk72_font, &tft_clk96_font};
  int i = size == 48 ? 0 : size == 72 ? 1 : size == 96 ? 2 : -1;
  app_font_calls++;
  CHECK(pixel == 0 && kind == 0 && (style == 0 || style == 1) && i >= 0);
  if (i < 0 || vector_missing) return &tio_lv_font_builtin;
  if (!vec_reg[i]) { vec_reg[i] = font_copy(reg[i]); vec_light[i] = font_copy(light[i]); vec_wide[i] = font_copy(wide[i]); }
  if (style == 1) return light_mode == 1 ? vec_light[i] : light_mode == 2 ? &tio_lv_font_builtin : (wide_standin ? vec_wide[i] : vec_reg[i]);
  return wide_standin ? vec_wide[i] : vec_reg[i];
}
static int canvases, invalidations, fail_canvas;
static uint32_t stride_of(uint32_t w) { return (w + 15u) & ~15u; }   /* as LVGL may round a stride: not the face's width */
uint32_t stream_stride(uint32_t w, uint8_t cf) { CHECK(cf == TB_CANVAS_L8); return stride_of(w); }
void *stream_canvas_create(void *p) { if (fail_canvas) return NULL; canvases++; return new_obj(p, K_CANVAS); }
void stream_canvas_set_buffer(void *a, void *b, int32_t w, int32_t h, uint8_t cf) {
  Obj *o = a;
  CHECK(o->kind == K_CANVAS && cf == TB_CANVAS_L8 && ((uintptr_t)b & 63u) == 0);
  o->buf = b; o->cw = w; o->ch = h; o->stride = (int)stride_of((uint32_t)w); o->w = w; o->h = h;
}
void stream_invalidate(void *a) { ((Obj *)a)->inval++; invalidations++; }
/* fmt_txt's glyph descriptor, as stock fills it (adv_w rounded to whole px). */
static bool host_glyph_dsc(const TFTFont *f, TBGlyphDsc *g, uint32_t cp, uint32_t next) {
  (void)next;
  const TFTDsc *d = f->dsc;
  for (unsigned i = 0; i < (d->bits & 0x1ffu); i++) {
    const TFTCmap *c = &d->cmaps[i];
    if (cp < c->range_start || cp >= c->range_start + c->range_length || c->type != TFT_ABI_CMAP_FORMAT0_TINY) continue;
    const uint32_t *w = d->glyph_dsc + 2 * (c->glyph_id_start + cp - c->range_start);
    g->adv_w = (uint16_t)(((w[0] >> 20) + 8u) >> 4);
    g->box_w = (uint16_t)(w[1] & 255u); g->box_h = (uint16_t)(w[1] >> 8 & 255u);
    g->ofs_x = (int8_t)(w[1] >> 16); g->ofs_y = (int8_t)(w[1] >> 24);
    return true;
  }
  return false;
}

/* ---- arena data (libc++ strings, stock vectors, schedule elements) ---- */
static uint32_t heap_at = 20000;
static void put32(uint32_t at, uint32_t v) { memcpy(arena + at, &v, 4); }
static void put_str(uint32_t at, const char *s) {
  size_t n = strlen(s);
  if (n <= 10) { arena[at] = (uint8_t)(n << 1); memcpy(arena + at + 1, s, n + 1); return; }
  put32(at, (uint32_t)((n + 1) | 1u)); put32(at + 4, (uint32_t)n); put32(at + 8, heap_at);
  memcpy(arena + heap_at, s, n + 1);
  heap_at += (uint32_t)n + 8u;
}
/* A to-do vector at vec with elements from base. */
static uint32_t make_todos(uint32_t vec, uint32_t base, const char *const *t, unsigned n) {
  memset(arena + base, 0, (size_t)n * TB_STOCK_TODO_STRIDE);
  for (unsigned i = 0; i < n; i++) put_str(base + i * TB_STOCK_TODO_STRIDE + TB_STOCK_ROW_TITLE, t[i]);
  put32(vec, base); put32(vec + 4, base + n * TB_STOCK_TODO_STRIDE); put32(vec + 8, base + n * TB_STOCK_TODO_STRIDE);
  return vec;
}
typedef struct { const char *title; int64_t local_start, local_end; int32_t offset; uint8_t tomorrow; } Ev;
static uint32_t make_events(uint32_t vec, uint32_t base, const Ev *e, unsigned n) {
  memset(arena + base, 0, (size_t)n * TB_STOCK_SCHEDULE_STRIDE);
  for (unsigned i = 0; i < n; i++) {
    uint32_t at = base + i * TB_STOCK_SCHEDULE_STRIDE;
    put_str(at + TB_STOCK_ROW_TITLE, e[i].title);
    put32(at + TB_STOCK_SCHED_START, (uint32_t)(e[i].local_start - e[i].offset));
    put32(at + TB_STOCK_SCHED_END, (uint32_t)(e[i].local_end - e[i].offset));
    put32(at + TB_STOCK_SCHED_OFFSET, (uint32_t)e[i].offset);
    arena[at + TB_STOCK_SCHED_TOMORROW] = e[i].tomorrow;
  }
  put32(vec, base); put32(vec + 4, base + n * TB_STOCK_SCHEDULE_STRIDE); put32(vec + 8, base + n * TB_STOCK_SCHEDULE_STRIDE);
  return vec;
}
static int64_t local(int y, int mo, int d, int h, int mi) {
  struct tm s = {0};
  s.tm_year = y - 1900; s.tm_mon = mo - 1; s.tm_mday = d; s.tm_hour = h; s.tm_min = mi;
  return (int64_t)timegm(&s);
}
static void set_board_byte(uint8_t *bv, uint32_t off, uint8_t v) { bv[off] = v; }
static void set_root(uint8_t *bv, Obj *root) { void *r = root; memcpy(bv + TB_STOCK_BOARD_ROOT, &r, sizeof r); }
static FakeEvent key_event(void *user, unsigned key) { FakeEvent e = {user, TIO_STOCK_EVENT_KEY, key}; return e; }

/* The design's sample data (make_board_system.py / make_main_and_clock.py), both languages. Main's to-do is the shorter
 * one its picture uses. */
static const char *const todo_en[4] = {"Prepare slides for Monday's design review", "Pick up parcel", "Pay rent", "Call the bank"};
static const char *const todo_zh[4] = {"\xe6\x95\xb4\xe7\x90\x86\xe5\x91\xa8\xe4\xb8\x80\xe6\x96\xb9\xe6\xa1\x88\xe8\xaf\x84\xe5\xae\xa1\xe7\x9a\x84\xe5\xb9\xbb\xe7\x81\xaf\xe7\x89\x87",
                                       "\xe5\x8f\x96\xe5\xbf\xab\xe9\x80\x92", "\xe4\xba\xa4\xe6\x88\xbf\xe7\xa7\x9f",
                                       "\xe7\xbb\x99\xe9\x93\xb6\xe8\xa1\x8c\xe5\x9b\x9e\xe7\x94\xb5\xe8\xaf\x9d"};
static const char *const main_todo_en[1] = {"Prepare slides for Monday's review"};
static const char *const ev_en[3] = {"Design review", "Dentist", "Dinner with Lin"};
static const char *const ev_zh[3] = {"\xe6\x96\xb9\xe6\xa1\x88\xe8\xaf\x84\xe5\xae\xa1", "\xe7\x89\x99\xe5\x8c\xbb\xe5\xa4\x8d\xe8\xaf\x8a",
                                     "\xe5\x92\x8c\xe5\xb0\x8f\xe6\x9e\x97\xe5\x90\x83\xe9\xa5\xad"};
static void sample_data(bool zh, bool main_page) {
  Ev e[3];
  static const int hour[3] = {14, 16, 19}, minute[3] = {30, 0, 0};
  for (int i = 0; i < 3; i++) {
    e[i].title = zh ? ev_zh[i] : ev_en[i];
    e[i].local_start = local(2026, 12, 4, hour[i], minute[i]);
    e[i].local_end = e[i].local_start + 3600;
    e[i].offset = 8 * 3600;
    e[i].tomorrow = 0;
  }
  heap_at = 20000;
  snap_todo = main_page && !zh ? make_todos(1000, 4000, main_todo_en, 1) : make_todos(1000, 4000, zh ? todo_zh : todo_en, 4);
  snap_sched = make_events(1100, 8000, e, 3);
}

/* ---- the host render (item 9) ---- */
static uint8_t frame[TB_H][TB_W];
static const uint32_t *glyph_of(const TFTFont *f, uint32_t cp, const TFTFont **from) {
  for (; f; f = f->fallback) {
    const TFTDsc *d = f->dsc;
    if (!d) continue;
    unsigned nc = d->bits & 0x1ffu;
    for (unsigned i = 0; i < nc; i++) {
      const TFTCmap *c = &d->cmaps[i];
      if (cp < c->range_start || cp >= c->range_start + c->range_length) continue;
      uint32_t ofs = cp - c->range_start, gid = 0;
      if (c->type == TFT_ABI_CMAP_FORMAT0_TINY) gid = c->glyph_id_start + ofs;
      else for (unsigned k = 0; k < c->list_length; k++) if (c->unicode_list[k] == ofs) { gid = c->glyph_id_start + k; break; }
      if (gid) { *from = f; return d->glyph_dsc + 2 * gid; }
    }
  }
  return NULL;
}
static void draw_label(const Obj *o, int ox, int oy) {
  const TFTFont *f = o->font;
  uint8_t g = (uint8_t)(o->color >> 8);
  int pen = ox + o->x, top = oy + o->y;
  for (size_t i = 0; o->text[i];) {
    uint32_t cp = tb_utf8_next(o->text, &i);
    const TFTFont *src = NULL;
    const uint32_t *gd = f ? glyph_of(f, cp, &src) : NULL;
    if (!gd) { printf("render: U+%04X not in the tables (label \"%s\")\n", cp, o->text); fails++; continue; }
    /* The 24 px text fonts use the 12 px tables and draw every measure and pixel twice as large (font-v1's doubling
     * callbacks, tests/font_double_test.c); every other font here is drawn as it is stored. */
    int by = src == &font24[0] || src == &font24[1] ? 2 : 1;
    uint32_t bi = gd[0] & 0xfffffu, adv = (gd[0] >> 20) / 16u * (uint32_t)by;
    int sw = (int)(gd[1] & 255u), bw = sw * by, bh = (int)(gd[1] >> 8 & 255u) * by;
    int gx = (int8_t)(gd[1] >> 16) * by, gy = (int8_t)(gd[1] >> 24) * by;
    const uint8_t *bits = (const uint8_t *)((const TFTDsc *)src->dsc)->glyph_bitmap + bi;
    int y0 = top + (int)(f->line_height - f->base_line) - bh - gy;
    for (int r = 0; r < bh; r++)
      for (int c = 0; c < bw; c++) {
        unsigned k = (unsigned)(r / by * sw + c / by);
        if (!(bits[k / 8] >> (7 - k % 8) & 1u)) continue;
        int px = pen + gx + c, py = y0 + r;
        if (px < ox + o->x || px >= ox + o->x + o->w || py < top || py >= top + o->h) continue;   /* the label clips */
        if (px >= 0 && px < TB_W && py >= 0 && py < TB_H) frame[py][px] = g;
      }
    pen += (int)adv;
  }
}
static void draw_obj(const Obj *o, int ox, int oy) {
  if (!o->alive || (o->flags & TIO_STOCK_OBJ_FLAG_HIDDEN)) return;
  if (o->kind == K_BOX) {
    uint8_t g = (uint8_t)(o->bg >> 8);
    for (int y = o->y; y < o->y + o->h; y++)
      for (int x = o->x; x < o->x + o->w; x++)
        if (x + ox >= 0 && x + ox < TB_W && y + oy >= 0 && y + oy < TB_H) frame[y + oy][x + ox] = g;
  } else if (o->kind == K_CANVAS) {
    for (int y = 0; o->buf && y < o->ch; y++)
      for (int x = 0; x < o->cw; x++) {
        int px = ox + o->x + x, py = oy + o->y + y;
        if (px >= 0 && px < TB_W && py >= 0 && py < TB_H) frame[py][px] = o->buf[y * o->stride + x];   /* L8: gray = level */
      }
  } else draw_label(o, ox, oy);
  for (uint16_t i = 0; i < o->n; i++) draw_obj(o->kids[i], ox + o->x, oy + o->y);
}
static bool write_frame(const char *dir, const char *name) {
  char path[512];
  snprintf(path, sizeof path, "%s/%s.pgm", dir, name);
  FILE *f = fopen(path, "wb");
  if (!f) return false;
  bool ok = fprintf(f, "P5\n%d %d\n255\n", TB_W, TB_H) > 0 && fwrite(frame, 1, sizeof frame, f) == sizeof frame;
  return fclose(f) == 0 && ok;
}
static double render(Obj *root, const char *dir, const char *name) {
  LBMetrics m;
  memset(frame, 0, sizeof frame);
  draw_obj(root, 0, 0);
  int lit_outside = 0;   /* y 0..12 and y 212..220 stay empty */
  for (int x = 0; x < TB_W; x++) for (int y = 0; y < TB_H; y++) if ((y < 12 || y >= TB_GRID_Y_END) && frame[y][x]) lit_outside++;
  CHECK(lit_outside == 0);
  lb_metrics(&frame[0][0], TB_W, TB_H, &m);
  printf("render %-8s peak %.3f at (%d, %d)  lit %.2f %%\n", name, m.peak, m.peak_x, m.peak_y, m.lit_pct);
  if (dir) (void)write_frame(dir, name);
  return m.peak;
}
/* The ink box of a label's glyphs (for the clock check). */
static void ink_box(int *x0, int *y0, int *x1, int *y1) {
  *x0 = *y0 = 9999; *x1 = *y1 = -1;
  for (int y = 0; y < TB_H; y++) for (int x = 0; x < TB_W; x++) if (frame[y][x]) {
    if (x < *x0) *x0 = x;
    if (y < *y0) *y0 = y;
    if (x > *x1) *x1 = x;
    if (y > *y1) *y1 = y;
  }
}

/* The names on the tiles, in both languages: each fits the name's place in a cell of every grid whole, and every character
 * is in the board's own tables, so none is drawn in stock's font. The tile that switches Lifelog has the launcher's word. */
static void tile_names(void) {
  for (unsigned lang = 0; lang < 2; lang++) {
    for (unsigned app = TB_APP_NONE + 1; app < TB_TARGETS; app++) {
      const char *name = tb_target_name(app, lang);
      CHECK(*name);
      for (unsigned grid = 0; grid < TB_GRID_COUNT; grid++) {
        TBRect cell; char label[TB_TXT];
        CHECK(tb_span(grid, 0, 0, 1, 1, &cell));
        TBTileShape s = tb_tile_shape(cell);
        CHECK(!s.named || (tb_fit(name, s.name.w, label, sizeof label) <= s.name.w && !strcmp(label, name)));
      }
      const uint8_t *c = (const uint8_t *)name;
      while (*c) {
        unsigned n = *c < 0x80 ? 1 : *c < 0xe0 ? 2 : *c < 0xf0 ? 3 : 4;
        uint32_t cp = n == 1 ? *c : *c & (0x7fu >> n);
        for (unsigned k = 1; k < n; k++) cp = cp << 6 | (c[k] & 0x3fu);
        const TFTFont *from = NULL;
        CHECK(glyph_of(&font24[0], cp, &from) && (from == &font24[0] || from == &font24[1]));
        c += n;
      }
    }
    CHECK(!strcmp(tb_target_name(TB_APP_MEMORY, lang), tio_text(TT_GRID_5, lang)));
  }
  CHECK(!strcmp(tb_target_name(TB_APP_MEMORY, 0), "Lifelog") && !strcmp(tb_target_name(TB_APP_MEMORY, 1), "\xe5\x85\xa8\xe5\xa4\xa9\xe6\x99\xba\xe8\xae\xb0"));
}
static void readers(void) {
  char rows[TB_ROWS][TB_TXT], out[TB_TXT];
  put_str(100, "buy milk");
  board_copy_string(arena + 100, out, TB_TXT); CHECK(strcmp(out, "buy milk") == 0);
  heap_at = 3000;
  put_str(200, "a title that is longer than the short form holds, and longer than sixty-four bytes of text");
  board_copy_string(arena + 200, out, TB_TXT); CHECK(strlen(out) == TB_TXT - 1 && strncmp(out, "a title that is longer", 22) == 0);
  CHECK(strcmp(out + TB_TXT - 4, TB_ELLIPSIS) == 0);   /* a title cut by the copy ends with "…" */
  char tiny[8]; board_copy_string(arena + 200, tiny, sizeof tiny); CHECK(strlen(tiny) == 7);
  put_str(300, "ab\xe4\xb8\xad\xe6\x96\x87\xe4\xb8\xad\xe6\x96\x87");
  char u[7]; board_copy_string(arena + 300, u, sizeof u); CHECK(strcmp(u, "ab" TB_ELLIPSIS) == 0);
  char u2[9]; board_copy_string(arena + 300, u2, sizeof u2); CHECK(strcmp(u2, "ab\xe4\xb8\xad" TB_ELLIPSIS) == 0);
  char u3[8]; board_copy_string(arena + 300, u3, sizeof u3); CHECK(strcmp(u3, "ab" TB_ELLIPSIS) == 0);   /* never cut inside a sequence */
  char u4[3]; board_copy_string(arena + 300, u4, sizeof u4); CHECK(strcmp(u4, "ab") == 0);   /* no room for the mark */
  put_str(500, "\xe4\xb8\xad\xe6\x96\x87"); board_copy_string(arena + 500, out, TB_TXT); CHECK(strcmp(out, "\xe4\xb8\xad\xe6\x96\x87") == 0);
  put_str(400, "a\tb"); board_copy_string(arena + 400, out, TB_TXT); CHECK(strcmp(out, "a b") == 0);
  board_copy_string(NULL, out, TB_TXT); CHECK(out[0] == 0);
  CHECK(make_todos(1000, 5000, todo_en, 2) == 1000 && board_vec_count(arena + 1000, TB_STOCK_TODO_STRIDE) == 2);
  board_read_rows(arena + 1000, TB_STOCK_TODO_STRIDE, 2, rows);
  CHECK(strncmp(rows[0], "Prepare slides", 14) == 0 && strcmp(rows[1], "Pick up parcel") == 0 && rows[2][0] == 0);
  put32(1100, 0); put32(1104, 0); CHECK(board_vec_count(arena + 1100, TB_STOCK_TODO_STRIDE) == 0);
  put32(1200, 5000); put32(1204, 4000); CHECK(board_vec_count(arena + 1200, TB_STOCK_TODO_STRIDE) == 0);
  put32(1300, 5000); put32(1304, 5000 + 100000); CHECK(board_vec_count(arena + 1300, TB_STOCK_SCHEDULE_STRIDE) == 64);
  CHECK(board_vec_count(NULL, TB_STOCK_TODO_STRIDE) == 0 && board_vec_count(arena + 1000, 0) == 0);
  /* The schedule element: title, start, end, offset (negative too) and the tomorrow byte. */
  Ev e[2] = {{"standup", local(2026, 12, 4, 9, 15), local(2026, 12, 4, 9, 30), -5 * 3600, 0},
             {"Flight to Tokyo and the long title", local(2026, 12, 5, 7, 0), local(2026, 12, 5, 11, 0), 9 * 3600, 1}};
  make_events(1400, 7000, e, 2);
  CHECK(board_vec_count(arena + 1400, TB_STOCK_SCHEDULE_STRIDE) == 2);
  TBEventTime tm[TB_SCHED_MAX];
  char title[TB_TXT];
  memset(tm, 0x55, sizeof tm);
  board_read_times(arena + 1400, 2, tm, TB_SCHED_MAX);
  board_read_title(arena + 1400, 0, title); CHECK(strcmp(title, "standup") == 0);
  board_read_title(arena + 1400, 1, title); CHECK(strcmp(title, "Flight to Tokyo and the long title") == 0);
  CHECK(tm[0].offset == -5 * 3600 && tm[0].tomorrow == 0 && tm[1].tomorrow == 1 && tm[1].offset == 9 * 3600);
  CHECK(tb_local(tm[0].start, tm[0].offset) == local(2026, 12, 4, 9, 15) && tb_local(tm[0].end, tm[0].offset) == local(2026, 12, 4, 9, 30));
  for (unsigned i = 2; i < TB_SCHED_MAX; i++) CHECK(tm[i].start == 0 && tm[i].end == 0 && tm[i].offset == 0 && tm[i].tomorrow == 0);
  board_read_times(NULL, 2, tm, TB_SCHED_MAX); CHECK(tm[0].start == 0);
  board_read_title(NULL, 0, title); CHECK(title[0] == 0);
  /* Title slots: the list's first three, then up to eight candidates, earliest start first among those not ended. */
  {
    TBEventTime ts[12];
    uint8_t of[TB_SCHED_MAX];
    uint32_t slots;
    for (int i = 0; i < 12; i++) {   /* event i runs 08:00 + i hours for 30 min, UTC offset 0; listed in reverse for 6..11 */
      int hour = i < 6 ? 8 + i : 8 + 17 - i;
      ts[i].start = (uint32_t)local(2026, 12, 4, hour, 0); ts[i].end = ts[i].start + 1800; ts[i].offset = 0; ts[i].tomorrow = 0;
    }
    board_pick_titles(ts, 12, local(2026, 12, 4, 10, 45), of, &slots);   /* 08:00, 09:00, 10:00 ended */
    CHECK(slots == 11 && of[0] == 0 && of[1] == 1 && of[2] == 2);
    /* candidates by start: 11:00 (3), 12:00 (4), 13:00 (5), 14:00 (11), 15:00 (10), 16:00 (9), 17:00 (8), 18:00 (7) */
    CHECK(of[3] == 3 && of[4] == 4 && of[5] == 5 && of[11] == 6 && of[10] == 7 && of[9] == 8 && of[8] == 9 && of[7] == 10);
    CHECK(of[6] == TB_NO_TITLE);   /* 19:00, the ninth candidate */
    board_pick_titles(ts, 2, local(2026, 12, 4, 23, 0), of, &slots); CHECK(slots == 2 && of[2] == TB_NO_TITLE);
  }
  TBData d1, d2; memset(&d1, 0, sizeof d1); memset(&d2, 0, sizeof d2);
  CHECK(board_data_sig(&d1) == board_data_sig(&d2));
  strcpy(d2.todo[0], "x"); CHECK(board_data_sig(&d1) != board_data_sig(&d2));
  memset(&d2, 0, sizeof d2); d1.schedN = d2.schedN = 40; d2.times[37].start = 1; CHECK(board_data_sig(&d1) != board_data_sig(&d2));
  memset(&d2, 0, sizeof d2); d2.schedN = 40; d2.times[0].tomorrow = 1; CHECK(board_data_sig(&d1) != board_data_sig(&d2));
}

static TBTail *t;
/* TMG23: a scratch root's own tail, so a block or line drawn alone has the font list its icon labels need
 * (tb_icon_label); scratch_done releases it as root_deleted would (labels moved off the icon font, the font freed). */
static TBTail scratch_tail;
static TBCur scratch_cur(Obj *s) { memset(&scratch_tail, 0, sizeof scratch_tail); scratch_tail.root = s; return (TBCur){s, 0, false, true, &scratch_tail}; }
static void scratch_done(Obj *s) { tb_clocks_release(&scratch_tail); del_obj(s); }
static Obj *view(void) { return t->root; }
static Obj *kid(unsigned i) { return i < view()->n ? view()->kids[i] : NULL; }
static bool label_at(const char *s, int x, int y, uint32_t color) {
  Obj *o = find_text(view(), s);
  if (!o) { printf("  no label \"%s\"\n", s); return false; }
  if (o->x != x || o->y != y || o->color != color) printf("  label \"%s\" at (%d, %d) color %06x\n", s, o->x, o->y, o->color);
  return o->x == x && o->y == y && o->color == color;
}
static bool box_at(Obj *o, int x, int y, int w, int h, uint32_t color) {
  return o && o->kind == K_BOX && o->x == x && o->y == y && o->w == w && o->h == h && o->bg == color && !(o->flags & TIO_STOCK_OBJ_FLAG_HIDDEN);
}

/* ---- stage 2 ---- */
#if TB_CLICK_IN_VM_CHAIN || TB_KEYS_IN_VM_CHAIN
bool native_wake_overlay(void) { return false; }
void *volatile tio_focus_manager;
static int stop_calls;
void nav_stop_event(void *e) { (void)e; stop_calls++; }
#endif
static uint8_t *s2_vm;
static void vm_state(uint32_t st) { memcpy(s2_vm + TIO_STOCK_MANAGER_STATE, &st, 4); }
static uint32_t vm_word(uint32_t off) { uint32_t v; memcpy(&v, s2_vm + off, 4); return v; }
/* A click in board state, through the path the build uses: the setState site (default) or the event chain (fallback). True
 * when the board used it (stock's setState call was not made). */
static bool click(void) {
#if TB_CLICK_IN_VM_CHAIN
  FakeEvent e = key_event(s2_vm, TB_KEY_CLICK);
  if (tb_vm_event(&e)) return true;
  m8_hook_vm_set_state(s2_vm, 1);   /* stock's path, as the vm handler would continue */
  return false;
#else
  int before = set_state_calls;
  m8_hook_vm_set_state(s2_vm, 1);
  return set_state_calls == before;
#endif
}
static bool board_key_event(uint8_t *bv, unsigned k) { FakeEvent e = key_event(s2_vm, k); return m8_hook_board_event(bv, &e); }
static Obj *label_obj(const char *s) { return find_text(view(), s); }
static bool label_color(const char *s, uint32_t c) { Obj *o = label_obj(s); if (o && o->color != c) printf("  \"%s\" colour %06x, want %06x\n", s, o->color, c); return o && o->color == c; }
/* The full-level boxes (caret, bars) under our root, and whether one sits at (x, y, w, h). */
static int full_boxes(void) { int n = 0; for (uint16_t i = 0; i < view()->n; i++) if (view()->kids[i]->kind == K_BOX && view()->kids[i]->bg == TIO_LENS_FULL) n++; return n; }
static bool full_box_at(int x, int y, int w, int h) {
  for (uint16_t i = 0; i < view()->n; i++) if (box_at(view()->kids[i], x, y, w, h, TIO_LENS_FULL)) return true;
  printf("  no full box at (%d, %d, %d, %d)\n", x, y, w, h);
  return false;
}
static void go_page(uint8_t *bv, int page) {
  while (t->page != page) { tick_ms += 1000; CHECK(board_key_event(bv, page > t->page ? TB_KEY_NEXT : TB_KEY_PREV)); }
}
static double s2_peak;
static char s2_peak_name[64];
static void s2_render(const char *dir, const char *name) {
  double p = render(view(), dir, name);
  if (p > s2_peak) { s2_peak = p; snprintf(s2_peak_name, sizeof s2_peak_name, "%s", name); }
}
static void stage2(uint8_t *bv, uint8_t *vm, const char *dir) {
  s2_vm = vm;
  tio_view_manager_global = vm;
  vm_state(0);
  sample_data(false, false);
  m8_hook_board_show(bv);
  go_page(bv, 0);
  CHECK(t->page == 0 && live_timers == 1 && !t->probe);
  int ev, sets, snaps, objects;
  void *old;

  /* Item 3, keys: 0x43, 0x44, 0x3c, 0x49, 0x45, 0x46 are never taken (stock's answer comes back); 0x3b always is while our view
   * exists; on Main it does nothing. */
  static const unsigned never[] = {TB_KEY_HOLD3, TB_KEY_HOLD5, TB_KEY_HOLD8, TB_KEY_RELEASE, TB_KEY_DOUBLE, 0x46};
  for (int pg = 0; pg < 2; pg++) {
    if (pg) go_page(bv, -1);
    for (unsigned i = 0; i < sizeof never / sizeof never[0]; i++) {
      ev = event_calls; event_result = false; old = t->root;
      CHECK(!board_key_event(bv, never[i]) && event_calls == ev + 1 && t->root == old);
      event_result = true;
      CHECK(board_key_event(bv, never[i]) && event_calls == ev + 2 && t->root == old);
      event_result = false;
    }
  }
  go_page(bv, 0);
  ev = event_calls; old = t->root; snaps = snapshot_calls;
  CHECK(board_key_event(bv, TB_KEY_HOLD) && event_calls == ev && t->root == old && t->page == 0 && snapshot_calls == snaps && t->hold_ms);
  /* The release is logged with the time since the last hold (OQ15) and left to stock. */
  int lg = logs; tick_ms += 1200;
  CHECK(!board_key_event(bv, TB_KEY_RELEASE) && logs == lg + (TB_TRACE ? 1 : 0) && event_calls == ev + 1);

  /* Item 4, the click hook. State 0 (a hold in the app list) is always forwarded untouched. */
  vm_state(1); { uint32_t one = 1; memcpy(vm + TIO_STOCK_MANAGER_RETURN_HOME, &one, 4); }
  int sc = set_state_calls; old = t->root;
  m8_hook_vm_set_state(vm, 0);
  CHECK(set_state_calls == sc + 1 && last_state == 0 && last_state_vm == vm && vm_word(TIO_STOCK_MANAGER_RETURN_HOME) == 1 && t->root == old);
  vm_state(0); sc = set_state_calls;
  m8_hook_vm_set_state(vm, 0);
  CHECK(set_state_calls == sc + 1 && last_state == 0 && t->sel_level == 0);
  /* Main: the click is forwarded (stock opens the app list), exactly as before. */
  vm_state(0); sc = set_state_calls;
  CHECK(!click() && set_state_calls == sc + 1 && last_state == 1);
  vm_state(0);
  /* State 1 outside board state is forwarded. */
  go_page(bv, -1);
  vm_state(1); sc = set_state_calls;
  m8_hook_vm_set_state(vm, 1);
  CHECK(set_state_calls == sc + 1 && t->sel_level == 0);
  vm_state(0);
  /* No view: forwarded. */
  {
    uint8_t *b2 = port_allocate_board();
    CHECK(m8_hook_board_ctor(b2, 0, 0, 0, 0) == b2);
    _Alignas(8) uint8_t vm2buf[BV2_VM_BYTES]; memset(vm2buf, 0, sizeof vm2buf);
    uint8_t *vm2 = vm2buf + 4; void *b2p = b2; memcpy(vm2 + TB_STOCK_MANAGER_BOARD, &b2p, sizeof b2p);
    sc = set_state_calls;
    m8_hook_vm_set_state(vm2, 1);
    CHECK(set_state_calls == sc + 1 && last_state == 1 && last_state_vm == vm2);
    free(b2);
  }

  /* Item 2 at module level: a selection walk on Left 1 (by column). Selection steps read no snapshot, are not locked, never
   * change the page, and rebuild from the root's copy with the same tick. */
  void *tick_timer = t->timer;
  snaps = snapshot_calls;
  CHECK(click() && t->page == -1 && t->sel_level == TB_LV_GROUP && t->sel_group == 0);
  CHECK(snapshot_calls == snaps && t->timer == tick_timer && live_timers == 1 && heap_blocks == 1);
  CHECK(label_color("Recorder", TIO_LENS_HIGH) && label_color(TB_ICON_MIC_U8, TIO_LENS_HIGH) && label_color("Focus", TIO_LENS_HIGH) &&
        label_color(TB_ICON_FOCUS_U8, TIO_LENS_HIGH) && label_color("Captions", TIO_LENS_MID) && label_color(TB_ICON_CAPTIONS_U8, TIO_LENS_MID));
  CHECK(full_boxes() == 1 && full_box_at(81, 50, 24, 3));   /* the column's bar over Recorder */
  CHECK(label_at("Tools", 40, 18, TIO_LENS_MID));            /* the status row does not change */
  CHECK(board_key_event(bv, TB_KEY_NEXT) && t->sel_group == 1 && t->page == -1);   /* no lock: right after the click */
  CHECK(board_key_event(bv, TB_KEY_NEXT) && t->sel_group == 2);
  CHECK(full_boxes() == 1 && full_box_at(40 + 236 + 41, 50, 24, 3) && label_color("Assist", TIO_LENS_HIGH) && label_color("Recorder", TIO_LENS_MID));
  CHECK(click() && t->sel_level == TB_LV_ITEM && t->sel_group == 2 && t->sel_item == 0);
  CHECK(label_color("Assist", TIO_LENS_FULL) && label_color(TB_ICON_ASSIST_U8, TIO_LENS_FULL) && label_color("Music", TIO_LENS_HIGH));
  CHECK(full_boxes() == 1 && full_box_at(40 + 236 + 41, 56 + 63, 24, 3));   /* the caret under Assist */
  CHECK(board_key_event(bv, TB_KEY_NEXT) && t->sel_item == 1 && label_color("Music", TIO_LENS_FULL) && full_box_at(40 + 236 + 41, 138 + 63, 24, 3));
  CHECK(board_key_event(bv, TB_KEY_NEXT) && t->sel_level == TB_LV_GROUP && t->sel_group == 2);   /* past the end: back */
  CHECK(snapshot_calls == snaps && t->timer == tick_timer && live_timers == 1 && heap_blocks == 1 && t->page == -1);
  /* Back by hold at each level: ITEM -> GROUP -> PAGE -> Main. */
  CHECK(click() && t->sel_level == TB_LV_ITEM);
  CHECK(board_key_event(bv, TB_KEY_HOLD) && t->sel_level == TB_LV_GROUP && t->page == -1);
  CHECK(board_key_event(bv, TB_KEY_HOLD) && t->sel_level == TB_LV_PAGE && t->page == -1 && full_boxes() == 0);
  CHECK(label_color("Recorder", TIO_LENS_HIGH) && label_color(TB_ICON_MIC_U8, TIO_LENS_MID));   /* rest */
  CHECK(board_key_event(bv, TB_KEY_HOLD) && t->page == 0 && t->sel_level == 0 && snapshot_calls == snaps + 1);
  /* A hold back to Main from a selection: a page step clears it. The hold from GROUP goes to PAGE first, never to Main. */
  go_page(bv, -1);
  tick_timer = t->timer;   /* the page step made a new tick */
  /* No highlight drop: with the screen on, the selection and the page stay through 70 s of
   * ticks without a key, with no rebuild (same tick, the selection still drawn); the screen off below clears it. */
  CHECK(click() && t->sel_level == TB_LV_GROUP);
  CHECK(board_key_event(bv, TB_KEY_NEXT) && t->sel_group == 1);
  for (int i = 0; i < 70; i++) { tick_ms += 1000; run_timer(t->timer); }
  CHECK(t->sel_level == TB_LV_GROUP && t->sel_group == 1 && t->page == -1 && full_boxes() == 1 && t->timer == tick_timer);
  CHECK(board_key_event(bv, TB_KEY_HOLD) && t->sel_level == TB_LV_PAGE && t->page == -1);
  for (int i = 0; i < 60; i++) { tick_ms += 1000; run_timer(t->timer); }
  CHECK(t->page == -1 && live_timers == 1);
  /* A data update keeps the selection; the screen off clears it and lands on Main; a show clears it. */
  CHECK(click() && t->sel_level == TB_LV_GROUP);
  {
    uint8_t rec[12];
    make_todos(1000, 4000, todo_en, 2);
    CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && t->sel_level == TB_LV_GROUP && full_boxes() == 1);
  }
  screen_on = false; run_timer(t->timer); CHECK(t->page == 0 && t->sel_level == 0);
  screen_on = true; run_timer(t->timer);
  go_page(bv, -1);
  CHECK(click() && t->sel_level == TB_LV_GROUP);
#if TB_KEEP_SEL_FOREIGN
  /* A show for anything but the board's own launch keeps the selection; after the board's launch it clears. */
  m8_hook_board_show(bv); CHECK(t->page == -1 && t->sel_level == TB_LV_GROUP && full_boxes() == 1);
  t->opened = 1;
#endif
  m8_hook_board_show(bv); CHECK(t->page == -1 && t->sel_level == 0 && full_boxes() == 0 && !t->opened);

  /* Item 8 at module level: opening a stock entry; the probe. Recorder from Left 1: GROUP(0) -> ITEM(0, 0) -> open. */
  sample_data(false, false);
  int rc = report_calls, oc = open_calls;
  CHECK(click() && click() && t->sel_level == TB_LV_ITEM);
  CHECK(click() && report_calls == rc + 1 && open_calls == oc + 1 && last_open && !strcmp(last_open, "com.rayneo.liteos.recorder"));
  CHECK(t->launch_ms && t->probe && live_timers == 2 && timer_of(t->probe)->period == 250 && t->sel_level == TB_LV_ITEM);
  /* Opened before 1.5 s: the top app changed; the probe stops (and deletes itself). */
  /* Board4(6), emulator finding: the board goes back to the page level while the app is in front (stock's return skips
   * the board show), rebuilt from the copy with the same tick, no snapshot read, the probe gone. */
  top_app = "com.rayneo.liteos.recorder";
  {
    void *before = t->root, *tk = t->timer;
    int sn = snapshot_calls;
    tick_ms += 250; run_timer(t->probe);
    CHECK(!t->probe && !t->launch_ms && !t->msg_ms && live_timers == 1 && label_at("Tools", 40, 18, TIO_LENS_MID));
    CHECK(t->sel_level == TB_LV_PAGE && t->page == -1 && t->root != before && t->timer == tk && snapshot_calls == sn);
    CHECK(full_boxes() == 0 && label_color("Recorder", TIO_LENS_HIGH) && label_color(TB_ICON_MIC_U8, TIO_LENS_MID));   /* rest */
    /* The return (no show): the board is already at the page level; nothing changes at the next ticks. */
    top_app = "com.rayneo.liteos.launcher";
    before = t->root;
    tick_ms += 1000; run_timer(t->timer);
    CHECK(t->root == before && t->sel_level == TB_LV_PAGE);
  }
  top_app = "com.rayneo.liteos.launcher";
  CHECK(click() && click() && t->sel_level == TB_LV_ITEM && t->sel_item == 0);   /* back to Recorder for the next cases */
  /* Not opened at 1.5 s, in board state: "Did not open" replaces the title, high, for 2 s; the selection stays. */
  CHECK(click() && t->probe);
  void *pr = t->probe;
  for (int i = 0; i < 5; i++) { tick_ms += 250; run_timer(pr); CHECK(t->probe == pr && !t->msg_ms); }
  tick_ms += 250; run_timer(pr);
  CHECK(t->msg_ms && t->probe == pr && !t->launch_ms && label_at("Did not open", 40, 18, TIO_LENS_HIGH) && !label_obj("Tools"));
  CHECK(t->sel_level == TB_LV_ITEM && label_color("Recorder", TIO_LENS_FULL) && live_timers == 2);
  s2_render(dir, "s2-l1-msg-en");
  /* A selection step during the message keeps nothing of it (any key clears it early) and is handled normally. */
  CHECK(board_key_event(bv, TB_KEY_NEXT) && !t->msg_ms && !t->probe && live_timers == 1 && t->sel_item == 1 && label_at("Tools", 40, 18, TIO_LENS_MID));
  CHECK(board_key_event(bv, TB_KEY_PREV) && t->sel_item == 0);
  /* The message ends by itself after 2 s. */
  CHECK(click() && t->probe);
  for (int i = 0; i < 6; i++) { tick_ms += 250; run_timer(t->probe); }
  CHECK(t->msg_ms && t->probe);
  tick_ms += 1750; run_timer(t->probe); CHECK(t->msg_ms && t->probe);
  tick_ms += 250; run_timer(t->probe);
  CHECK(!t->msg_ms && !t->probe && live_timers == 1 && label_at("Tools", 40, 18, TIO_LENS_MID) && t->sel_level == TB_LV_ITEM);
  /* Review 4, S2: the open was only slow (the app comes up after the probe's 1.5 s and the message). The next tick sees an
   * app on top with no launch watched and clears the selection behind it, so the board comes back at page level; with
   * the launcher back on top nothing changes. */
  {
    void *before = t->root;
    top_app = "com.rayneo.liteos.recorder"; tick_ms += 1000; run_timer(t->timer);
#if TB_KEEP_SEL_FOREIGN
    /* The message ended with the launcher on top, which ended `opened`: an app that
     * comes up later than the message (3.5 s) counts as one the board did not open, and the selection is kept. An app
     * that comes up while the message shows is the board's (the slow open). */
    CHECK(t->sel_level == TB_LV_ITEM && t->root == before && !t->opened && live_timers == 1 && !t->probe);
    top_app = "com.rayneo.liteos.launcher"; tick_ms += 1000; run_timer(t->timer);
    CHECK(board_key_event(bv, TB_KEY_HOLD) && board_key_event(bv, TB_KEY_HOLD) && t->sel_level == TB_LV_PAGE);
    (void)before;
#else
    CHECK(t->sel_level == TB_LV_PAGE && t->page == -1 && t->root != before && full_boxes() == 0 && live_timers == 1 && !t->probe);
    top_app = "com.rayneo.liteos.launcher"; before = t->root; tick_ms += 1000; run_timer(t->timer);
    CHECK(t->sel_level == TB_LV_PAGE && t->root == before);
#endif
    /* With the launcher on top a selection is never cleared by the tick. */
    CHECK(click() && click() && t->sel_level == TB_LV_ITEM && t->sel_item == 0);
    for (int i = 0; i < 5; i++) { tick_ms += 1000; run_timer(t->timer); }
    CHECK(t->sel_level == TB_LV_ITEM && t->sel_item == 0);
  }
  /* A selection step while a launch is watched keeps the probe across the rebuild. */
  CHECK(click() && t->probe); pr = t->probe;
  CHECK(board_key_event(bv, TB_KEY_NEXT) && t->probe == pr && t->launch_ms && live_timers == 2);
  /* Out of board state at 1.5 s (something else took the view): no message. */
  vm_state(1);
  for (int i = 0; i < 6; i++) { tick_ms += 250; if (t->probe) run_timer(t->probe); }
  CHECK(!t->probe && !t->msg_ms && live_timers == 1);
  vm_state(0);
  /* Cancelled by a show, a page step and a root delete; no timer left behind in any case. */
  CHECK(board_key_event(bv, TB_KEY_PREV) && t->sel_item == 0);
  CHECK(click() && t->probe && live_timers == 2);
  m8_hook_board_show(bv);
  CHECK(!t->probe && !t->launch_ms && live_timers == 1 && t->sel_level == 0);
  go_page(bv, 1);   /* Right 1: two selectable blocks; the first click selects the to-do list, the second opens */
  oc = open_calls;
  CHECK(click() && open_calls == oc && t->sel_level != 0 && full_boxes() == 1);
  CHECK(click() && open_calls == oc + 1 && !strcmp(last_open, "com.rayneo.liteos.todo") && t->sel_level != 0 && full_boxes() == 1 && t->probe);
  {
    /* A data update with a count change rebuilds Right 1 and keeps the probe. */
    uint8_t rec[12];
    pr = t->probe;
    make_todos(1000, 4000, todo_en, 1);
    old = t->root;
    CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && t->root != old && t->probe == pr && live_timers == 2 && heap_blocks == 1);
  }
  tick_ms += 1000;
  CHECK(board_key_event(bv, TB_KEY_HOLD) && t->sel_level == 0 && t->probe);   /* back to the page level first */
  CHECK(board_key_event(bv, TB_KEY_NEXT) && t->page == 2 && !t->probe && live_timers == 1);   /* page step */
  go_page(bv, 1);
  CHECK(click() && click() && t->probe && live_timers == 2);   /* two clicks on Right 1 */
  del_obj(view());                                                 /* root deleted (stock unload) */
  CHECK(!t->probe && !t->launch_ms && live_timers == 0 && heap_blocks == 0);
  m8_hook_board_show(bv);
  CHECK(t->root && live_timers == 1 && t->page == 1);
  /* After the two clicks the to-do list stays selected (its caret), and the probe's "opened" clears it
   * with a rebuild. */
  CHECK(click() && click());
  CHECK(t->probe && t->sel_level != 0 && full_boxes() == 1);
  {
    void *before = t->root;
    top_app = "com.rayneo.liteos.todo"; tick_ms += 250; run_timer(t->probe); top_app = "com.rayneo.liteos.launcher";
    CHECK(!t->probe && t->root != before && t->sel_level == 0 && full_boxes() == 0 && live_timers == 1);
  }

  /* TurboIO pages: Focus from Left 1 (column 0, item 1). Opened: the flag is set and the view manager is in the app list. */
  go_page(bv, -1);
  int bo = board_open_calls;
  CHECK(click() && click() && board_key_event(bv, TB_KEY_NEXT) && t->sel_item == 1);
  CHECK(click() && board_open_calls == bo + 1 && last_board_open == TB_APP_FOCUS && t->from_board && vm_word(TIO_STOCK_MANAGER_STATE) == 1);
  CHECK(!t->probe && live_timers == 1);
  /* Item 9, back to the board: only a consumed hold with the flag set and the app-list state. */
  {
    FakeEvent ce = key_event(vm, TB_KEY_CLICK), he = key_event(vm, TB_KEY_HOLD);
    uint32_t zero = 0; memcpy(vm + TIO_STOCK_MANAGER_RETURN_HOME, &zero, 4);
    sc = set_state_calls;
    tb_page_hold(&ce, true); CHECK(set_state_calls == sc && t->from_board);   /* a click: nothing */
    he.code = TIO_STOCK_EVENT_KEY + 1; tb_page_hold(&he, true); CHECK(set_state_calls == sc && t->from_board);
    he.code = TIO_STOCK_EVENT_KEY;
    vm_state(0); tb_page_hold(&he, true); CHECK(set_state_calls == sc && t->from_board);   /* not in the app list */
    vm_state(1);
    tb_page_hold(NULL, true); CHECK(set_state_calls == sc);
    /* Review fix 1: a hold the page used without closing it (camera wake or countdown cancel, a My apps sub-page) keeps
     * the page, the state, the return word and the flag. */
    tb_page_hold(&he, false); CHECK(set_state_calls == sc && t->from_board == TB_FROM_BOARD_OPEN && vm_word(TIO_STOCK_MANAGER_RETURN_HOME) == 0);
    tb_page_hold(&he, true);
#if TB_BACK_TO_BOARD
    CHECK(set_state_calls == sc + 1 && last_state == 0 && !t->from_board && vm_word(TIO_STOCK_MANAGER_RETURN_HOME) == 1);
    sc = set_state_calls;
    vm_state(1); tb_page_hold(&he, true); CHECK(set_state_calls == sc);   /* the flag is cleared: once only */
#else
    CHECK(set_state_calls == sc && t->from_board);
    t->from_board = 0;
#endif
    vm_state(0);
    /* The flag is cleared by a show. */
    t->from_board = 1; m8_hook_board_show(bv); CHECK(!t->from_board && t->page == -1);
    vm_state(1); sc = set_state_calls; tb_page_hold(&he, true); CHECK(set_state_calls == sc);
    vm_state(0);
    /* Review nit: the stock app-list hold (state 0 through our setState hook) clears a stale flag, so a page opened later
     * from the app list closes into the list. */
    t->from_board = TB_FROM_BOARD_OPEN; vm_state(1); sc = set_state_calls;
    m8_hook_vm_set_state(vm, 0);
    CHECK(set_state_calls == sc + 1 && last_state == 0 && !t->from_board);
    vm_state(1); tb_page_hold(&he, true); CHECK(set_state_calls == sc + 1);
    vm_state(0);
    /* A page of the board that the phone closed leaves the flag behind. The next launch from the app list ends it, so a hold closes that page
     * into the list. A refusal that waits for its show stays; no view manager and an unarmed board are left alone. */
    t->from_board = TB_FROM_BOARD_OPEN; vm_state(1); sc = set_state_calls;
    tb_list_launch(); CHECK(!t->from_board && set_state_calls == sc);
    { uint32_t home = vm_word(TIO_STOCK_MANAGER_RETURN_HOME); tb_page_hold(&he, true); CHECK(set_state_calls == sc && vm_word(TIO_STOCK_MANAGER_RETURN_HOME) == home); }
    t->from_board = TB_FROM_BOARD_REFUSED; tb_list_launch(); CHECK(t->from_board == TB_FROM_BOARD_REFUSED);
    t->from_board = TB_FROM_BOARD_OPEN;
    { void *kept = tio_view_manager_global; tio_view_manager_global = NULL; tb_list_launch(); tio_view_manager_global = kept; CHECK(t->from_board == TB_FROM_BOARD_OPEN); }
    t->from_board = TB_FROM_BOARD_NONE;
    vm_state(0);
    /* Review nit: a show with a dead stock root clears the flag too. */
    t->from_board = TB_FROM_BOARD_OPEN;
    set_board_byte(bv, TB_STOCK_BOARD_DEAD, 1); m8_hook_board_show(bv); set_board_byte(bv, TB_STOCK_BOARD_DEAD, 0);
    CHECK(!t->from_board);
    m8_hook_board_show(bv);
    CHECK(t->root && live_timers == 1);
  }
  /* Review fix 3: an open that left board state and then refused. Stock's return step first (1 in the return word, state 0);
   * "Did not open" is drawn by the show that follows: at once when the show runs inside setState, at the later show when it
   * comes within 2 s, dropped (logged) when it comes later. */
  go_page(bv, -1);
  CHECK(click() && click() && board_key_event(bv, TB_KEY_NEXT) && t->sel_item == 1);   /* Focus */
  {
    uint32_t zero = 0;
    for (int mode = 0; mode < 3; mode++) {
      memcpy(vm + TIO_STOCK_MANAGER_RETURN_HOME, &zero, 4);
      refuse_after_leaving = true; show_in_set_state = mode == 0 ? bv : NULL;
      sc = set_state_calls;
      (void)click();   /* one setState call, the board's return step (0); the click was not forwarded */
      CHECK(set_state_calls == sc + 1 && vm_word(TIO_STOCK_MANAGER_STATE) == 0 && vm_word(TIO_STOCK_MANAGER_RETURN_HOME) == 1 && last_state == 0);
      refuse_after_leaving = false; show_in_set_state = NULL;
      if (mode == 0) {
        CHECK(!t->from_board && t->msg_ms && t->probe && label_at("Did not open", 40, 18, TIO_LENS_HIGH) && t->sel_level == 0);
      } else {
        CHECK(t->from_board == TB_FROM_BOARD_REFUSED && !t->msg_ms && !label_obj("Did not open"));
        tick_ms += mode == 1 ? 500 : 2500;
        run_timer(t->timer);   /* a tick within 2 s keeps the refusal's time; after 2 s it drops it */
        if (mode == 1) CHECK(t->from_board == TB_FROM_BOARD_REFUSED && t->launch_ms);
        else CHECK(t->from_board == TB_FROM_BOARD_NONE && !t->launch_ms);
        m8_hook_board_show(bv);
        CHECK(!t->from_board && (mode == 1) == (t->msg_ms != 0) && (mode == 1) == (label_obj("Did not open") != NULL));
      }
      tick_ms += 2000; if (t->probe) run_timer(t->probe);
      CHECK(!t->probe && !t->msg_ms && live_timers == 1);
      CHECK(click() && click() && board_key_event(bv, TB_KEY_NEXT) && t->sel_item == 1);
    }
    /* Review 2, N1: a pending refusal whose show never comes is dropped by the tick after 2 s, so tile clicks are not
     * eaten as "launch busy" and a later show draws nothing stale. */
    memcpy(vm + TIO_STOCK_MANAGER_RETURN_HOME, &zero, 4);
    refuse_after_leaving = true;
    (void)click();
    refuse_after_leaving = false;
    CHECK(t->from_board == TB_FROM_BOARD_REFUSED && t->launch_ms);
    tick_ms += 1000; run_timer(t->timer); CHECK(t->from_board == TB_FROM_BOARD_REFUSED);
    tick_ms += 1100; run_timer(t->timer); CHECK(t->from_board == TB_FROM_BOARD_NONE && !t->launch_ms && !t->msg_ms);
    int bo2 = board_open_calls;
    CHECK(click() && board_open_calls == bo2 + 1 && t->from_board == TB_FROM_BOARD_OPEN);   /* Focus opens: not eaten */
    vm_state(0);
    m8_hook_board_show(bv);
    CHECK(!t->msg_ms && !label_obj("Did not open") && !t->from_board);
    m8_hook_board_show(bv);
  }
  /* Review 2, N5: screen off with "Did not open" up (a TurboIO refusal in board state) clears it, and the off-to-on edge
   * cancels a probe started while the screen was off. */
  go_page(bv, -1);
  board_open_result = false;
  CHECK(click() && click() && board_key_event(bv, TB_KEY_NEXT) && t->sel_item == 1 && click());   /* Focus refuses */
  CHECK(t->msg_ms && t->probe && label_at("Did not open", 40, 18, TIO_LENS_HIGH) && live_timers == 2);
  board_open_result = true;
  screen_on = false; run_timer(t->timer);
  CHECK(!t->msg_ms && !t->probe && live_timers == 1 && t->page == 0 && t->screen == 0 && !label_obj("Did not open"));
  go_page(bv, -1);
  screen_on = true;
  CHECK(click() && click() && t->sel_level == TB_LV_ITEM && t->sel_item == 0);   /* every build records the live flag */
  t->screen = 0;   /* the window the edge exists for: the last tick saw the screen off, it is on again, nothing rebuilt yet */
  CHECK(click() && t->probe && t->launch_ms);    /* a stock launch in that window (no rebuild) */
  run_timer(t->timer);   /* the off-to-on edge */
  CHECK(!t->probe && !t->launch_ms && live_timers == 1 && t->page == 0 && t->screen == 1 && t->sel_level == 0);
  m8_hook_board_show(bv);
  go_page(bv, -1);
  /* Review fix 4: while a stock launch is watched, a click on a tile is consumed and opens nothing. */
  CHECK(click() && click() && t->sel_level == TB_LV_ITEM && t->sel_item == 0);   /* Recorder */
  oc = open_calls; bo = board_open_calls;
  CHECK(click() && open_calls == oc + 1 && t->launch_ms && t->probe);
  CHECK(click() && open_calls == oc + 1 && t->sel_level == TB_LV_ITEM);           /* the same tile again: consumed */
  CHECK(board_key_event(bv, TB_KEY_NEXT) && click() && open_calls == oc + 1 && board_open_calls == bo);   /* Focus: also consumed */
  top_app = "com.rayneo.liteos.recorder"; tick_ms += 250; run_timer(t->probe); top_app = "com.rayneo.liteos.launcher";
  CHECK(!t->launch_ms && !t->probe && live_timers == 1 && t->sel_level == TB_LV_PAGE);   /* opened: page level */
  /* Wake cancels a watched launch and the message. */
  CHECK(click() && click() && t->sel_level == TB_LV_ITEM && t->sel_item == 0 && click() && t->probe && open_calls == oc + 2);
  screen_on = false; run_timer(t->timer);
  CHECK(!t->probe && !t->launch_ms && !t->msg_ms && live_timers == 1 && t->page == 0);
  screen_on = true; run_timer(t->timer);
  /* Review fix 2: stock's open tearing our root down: no probe is made (nothing would own it). */
  go_page(bv, 1);
  open_kills_root = true;
  oc = open_calls;
  CHECK(click() && click() && open_calls == oc + 1 && !t->root && !t->probe && live_timers == 0 && !t->launch_ms);   /* 4b: Right 1, two clicks */
  open_kills_root = false;
  m8_hook_board_show(bv);
  CHECK(t->root && live_timers == 1 && !t->probe);
  /* A TurboIO page that refuses: "Did not open" at once, for 2 s (Navigate on Right 2, full frame: the tile's own name). */
  board_open_result = false;
  go_page(bv, 2);
  CHECK(click() && t->sel_level == TB_LV_GROUP && t->sel_group == 0);           /* by row */
  CHECK(full_boxes() == 1 && full_box_at(30, 28 + (40 - 24) / 2, 3, 24));        /* the row's bar */
  CHECK(board_key_event(bv, TB_KEY_NEXT) && board_key_event(bv, TB_KEY_NEXT) && t->sel_group == 2);
  CHECK(click() && board_key_event(bv, TB_KEY_NEXT) && t->sel_level == TB_LV_ITEM && t->sel_item == 1);   /* Navigate */
  CHECK(label_at("Navigate", 276 + 34, 124 + 6, TIO_LENS_FULL) && full_box_at(310, 124 + 6 + 26, 24, 3));
  bo = board_open_calls;
  CHECK(click() && board_open_calls == bo + 1 && last_board_open == TB_APP_NAVIGATE && !t->from_board);
  CHECK(t->msg_ms && t->probe && label_at("Did not open", 310, 130, TIO_LENS_HIGH) && !label_obj("Navigate") && live_timers == 2);
  s2_render(dir, "s2-r2-msg-en");
  tick_ms += 2000; run_timer(t->probe);
  CHECK(!t->msg_ms && !t->probe && live_timers == 1 && label_at("Navigate", 310, 130, TIO_LENS_FULL));
  board_open_result = true;
  /* The Apps tile opens the stock app list (Right 3, column 3, item 2); the name row shows the selected item's name. */
  go_page(bv, 3);
  CHECK(label_at("Apps", 40, 14, TIO_LENS_MID) && label_at("13:47", 440, 14, TIO_LENS_MID));
  CHECK(box_at(kid(5), 302, 26, 4, 4, TIO_LENS_HIGH));                           /* the pager under the name row */
#if TB_NAME_ROW_EMPTY
  CHECK(click() && t->sel_level == TB_LV_GROUP && !label_obj("Apps"));   /* the name row is empty at the group level */
#else
  CHECK(click() && t->sel_level == TB_LV_GROUP && label_at("Apps", 40, 14, TIO_LENS_MID));   /* group level: the title stays */
#endif
  CHECK(full_box_at(81, 38, 24, 3));
  for (int i = 0; i < 3; i++) CHECK(board_key_event(bv, TB_KEY_NEXT));
  CHECK(click() && t->sel_level == TB_LV_ITEM && t->sel_group == 3 && label_at("Prompter", 40, 14, TIO_LENS_FULL));
  CHECK(full_box_at(40 + 354 + 41, 44 + 30, 24, 3));
  CHECK(board_key_event(bv, TB_KEY_NEXT) && board_key_event(bv, TB_KEY_NEXT) && label_at("Apps", 40, 14, TIO_LENS_FULL));
  sc = set_state_calls;
  (void)click();   /* the board's own setState 1 (one call: the click was not also forwarded) */
  CHECK(set_state_calls == sc + 1 && last_state == 1 && t->sel_level == TB_LV_ITEM);
  vm_state(0);
  m8_hook_board_show(bv);   /* the hold in the app list returns to the board (stock), on Right 3, at the page level */
  CHECK(t->page == 3 && t->sel_level == 0);

  /* Item 11, brightness: every page in every selection state, both languages, and the message; none over 0.45. */
  static const char *const langs[2] = {"en-US", "zh-CN"};
  for (int L = 0; L < 2; L++) {
    lang_code = langs[L];
    sample_data(L == 1, false);
    run_timer(t->timer);
    for (int p = -2; p <= 3; p++) {
      if (p == 0) continue;
      go_page(bv, p);
      m8_hook_board_show(bv);
      char name[64];
      snprintf(name, sizeof name, "s2-p%+d-rest-%s", p, L ? "zh" : "en");
      s2_render(dir, name);
      const uint8_t *sp = strip_get();
      TBPage pg; TBGroups g; unsigned mode;
      CHECK(side_groups(t, sp, &pg, &g, &mode));
      for (unsigned gi = 0; gi < g.n && g.total > 1; gi++) {
        for (int k = -1; k < (int)tb_group_size(&g, gi); k++) {
          TBSel s = {(uint8_t)(k < 0 ? TB_LV_GROUP : TB_LV_ITEM), (uint8_t)gi, (uint8_t)(k < 0 ? 0 : k)};
          if (k >= 0 && tb_group_size(&g, gi) == 1) continue;
          sel_store(t, &s); rebuild_kept(bv, t);
          snprintf(name, sizeof name, "s2-p%+d-g%u%s%d-%s", p, gi, k < 0 ? "" : "i", k, L ? "zh" : "en");
          s2_render(gi == 0 && k <= 0 ? dir : NULL, name);
          t->msg_ms = tick_ms ? tick_ms : 1; rebuild_kept(bv, t);
          snprintf(name, sizeof name, "s2-p%+d-g%u%s%d-msg-%s", p, gi, k < 0 ? "" : "i", k, L ? "zh" : "en");
          s2_render(gi == 0 && k == 0 ? dir : NULL, name);
          t->msg_ms = 0;
        }
      }
      sel_clear(t); rebuild_kept(bv, t);
    }
    /* The hanzi cap: the selected item's name stays at high in Chinese, its icon goes full. */
    if (L == 1) {
      go_page(bv, -1);
      CHECK(click() && click());
      CHECK(label_color("\xe5\xbd\x95\xe9\x9f\xb3", TIO_LENS_HIGH) && label_color(TB_ICON_MIC_U8, TIO_LENS_FULL));
      go_page(bv, 3);
    }
  }
  lang_code = NULL;
  run_timer(t->timer);
  CHECK(s2_peak <= LB_PEAK_MAX);
  printf("stage 2 brightness: highest peak %.3f (%s), limit %.2f\n", s2_peak, s2_peak_name, LB_PEAK_MAX);

  /* Item 12: the counted heap and timers after the whole walk: one data copy, the tick, no probe. 200 selection steps. */
  go_page(bv, 3);
  m8_hook_board_show(bv);
  objects = npool; (void)objects;
  sets = 0; (void)sets;
  int blocks = heap_blocks;
  void *walk_tick = t->timer;
  int opened = open_calls + board_open_calls, snaps0 = snapshot_calls;
  for (int i = 0; i < 200; i++) {   /* selection steps only: never a page step, never an open */
    if (t->sel_level == TB_LV_PAGE) CHECK(click());
    else if (t->sel_level == TB_LV_GROUP && i % 3 == 0) CHECK(click());
    else if (t->sel_level == TB_LV_ITEM && i % 7 == 0) CHECK(board_key_event(bv, TB_KEY_HOLD));
    else CHECK(board_key_event(bv, i % 5 == 4 ? TB_KEY_PREV : TB_KEY_NEXT));
    CHECK(t->page == 3);
  }
  CHECK(heap_blocks == blocks && live_timers == 1 && t->timer == walk_tick && !t->probe && live_fonts == 0);
  CHECK(open_calls + board_open_calls == opened && snapshot_calls == snaps0);
  /* Back to where the first tests continue: Left 1, English, nothing selected. */
  vm_state(0);
  t->page = -1; t->opened = 1;   /* a show after the board's own launch returns at page level */
  m8_hook_board_show(bv);
  CHECK(t->page == -1 && t->sel_level == 0 && live_timers == 1 && heap_blocks == 1);
}

/* ---- stage 3a ---- */
static Obj *label_text(const char *s) { return find_text(view(), s); }
static bool label_box(const char *s, int x, int y, int w, int h, uint32_t color) {
  Obj *o = label_text(s);
  if (!o) { printf("  no label \"%s\"\n", s); return false; }
  if (o->x != x || o->y != y || o->w != w || o->h != h || o->color != color)
    printf("  label \"%s\" at (%d, %d) %dx%d color %06x\n", s, o->x, o->y, o->w, o->h, o->color);
  return o->x == x && o->y == y && o->w == w && o->h == h && o->color == color;
}
/* A label whose text is exactly s, centred in the core at y. */
static bool centred_at(const char *s, int y, uint32_t color) { return label_at(s, 40 + (460 - tb_text_px(s)) / 2, y, color); }
/* The pager of the six-page strip at y: marks 234, 246, 258 (Main's bar), 278, 290, 302; cur: the page drawn high (or 9:
 * none); the arrow heads at x 220 and 312, y - 3, at their levels. */
static bool pager_ok(int y, int cur, uint32_t left, uint32_t right) {
  static const int xs[6] = {234, 246, 258, 278, 290, 302};
  bool ok = true;
  for (int i = 0; i < 6; i++) ok = ok && box_at(kid((unsigned)i), xs[i], y, i == 2 ? 12 : 4, 4, i - 2 == cur ? TIO_LENS_HIGH : TIO_LENS_TRACK);
  Obj *l = kid(6), *r = kid(7);
  ok = ok && l && l->kind == K_LABEL && !strcmp(l->text, TB_MARK_CHEV_LEFT_U8) && l->x == 220 && l->y == y - 3 && l->w == 6 && l->h == 10 && l->color == left;
  ok = ok && r && r->kind == K_LABEL && !strcmp(r->text, TB_MARK_CHEV_RIGHT_U8) && r->x == 312 && r->y == y - 3 && r->w == 6 && r->h == 10 && r->color == right;
  if (!ok) printf("  pager at y %d is not as expected (cur %d)\n", y, cur);
  return ok;
}
/* The brightness stop drawn for level lv on side (1 left, 2 right), English or Chinese, with or without the hint. */
__attribute__((unused)) static bool bright_stop_ok(unsigned side, int lv, bool zh, bool hint) {
  const char *label = zh ? "\xe4\xba\xae\xe5\xba\xa6" : "Brightness";
  const char *h = side == TB_EDGE_LEFT ? (zh ? "\xe7\xbb\xa7\xe7\xbb\xad\xe8\xbd\xac\xe5\x8a\xa8\xe8\xb0\x83\xe6\x9a\x97" : "Keep turning to dim")
                                       : (zh ? "\xe7\xbb\xa7\xe7\xbb\xad\xe8\xbd\xac\xe5\x8a\xa8\xe8\xb0\x83\xe4\xba\xae" : "Keep turning to brighten");
  char v[8];
  snprintf(v, sizeof v, "%d/17", lv);
  int vx = 212 + tb_text_px(label) + 12, fill = (int)(178.0 * lv / 17 + 0.5);
  bool ok = pager_ok(30, 9, side == TB_EDGE_LEFT ? TIO_LENS_HIGH : TIO_LENS_TRACK, side == TB_EDGE_RIGHT ? TIO_LENS_HIGH : TIO_LENS_TRACK);
  ok = ok && (hint ? centred_at(h, 60, TIO_LENS_HIGH) : !label_text(h));
  ok = ok && label_box(TB_ICON_SUN_U8, 150, 108, 48, 48, TIO_LENS_HIGH) && t->clocks && t->clocks->icon48 &&
       label_text(TB_ICON_SUN_U8)->font == t->clocks->icon48 && t->clocks->icon48_label == label_text(TB_ICON_SUN_U8) &&
       t->clocks->n == 0 && t->font_used == 1;
  ok = ok && label_at(label, 212, 104, TIO_LENS_HIGH) && label_at(v, vx, 104, TIO_LENS_FULL);
  ok = ok && full_box_at(212, 144, fill, 4);
  bool track = false;
  for (uint16_t i = 0; i < view()->n; i++) track = track || box_at(view()->kids[i], 212, 144, 178, 4, TIO_LENS_TRACK);
  ok = ok && track;
  ok = ok && (side == TB_EDGE_LEFT ? label_box(TB_MARK_EDGE_LEFT_U8, 20, 108, 16, 32, TIO_LENS_HIGH)
                                   : label_box(TB_MARK_EDGE_RIGHT_U8, 504, 108, 16, 32, TIO_LENS_HIGH));
  ok = ok && !label_text("13:47") && !label_text("Apps");   /* no status row, no title, no time */
  return ok;
}
static double s3_peak;
static char s3_peak_name[64];
static void s3_render(const char *dir, const char *name) {
  double p = render(view(), dir, name);
  if (p > s3_peak) { s3_peak = p; snprintf(s3_peak_name, sizeof s3_peak_name, "%s", name); }
}
static void stage3a(uint8_t *bv, uint8_t *vm, const char *dir) {
  s2_vm = vm;
  vm_state(0);
  top_app = "com.rayneo.liteos.launcher";
  lang_code = "en-US"; run_timer(t->timer);
  sample_data(false, false);
  go_page(bv, 3);
  int blocks = heap_blocks, fonts = live_fonts;
  CHECK(t->edge == 0 && !t->probe && live_timers == 1);
  /* Item 8: the pager's arrow heads on every page (track at rest, the current mark high), at each frame's pager y. */
  CHECK(pager_ok(26, 3, TIO_LENS_TRACK, TIO_LENS_TRACK));   /* Right 3: name row */
  {
    static const int ys[6] = {30, 30, 30, 30, 16, 26};
    for (int p = 2; p >= -2; p--) { go_page(bv, p); CHECK(pager_ok(ys[p + 2], p, TIO_LENS_TRACK, TIO_LENS_TRACK)); }
    go_page(bv, 3);
  }
#if !TB_TEST_STRIP
  /* ---- item 1: the right edge stop (brightness up), every cell of the A6 table ---- */
  bright_level = 6; bright_sets = bright_gets = 0;
  Obj *page_root = t->root;
  tick_ms += 1000;
  uint32_t t0 = tick_ms;
  CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge == TB_EDGE_RIGHT && t->page == 3 && t->sel_level == 0);
  CHECK(t->root != page_root && t->probe && live_timers == 2 && t->edge_ms == t0 && t->edge_key_ms == t0 && t->edge_level == 6);
  CHECK(bright_sets == 0 && bright_stop_ok(TB_EDGE_RIGHT, 6, false, true) && view()->n == 15 + (TB_BRIGHT_AUTO_HINT ? 2 : 0));
  s3_render(dir, "s3-edge-r-en");
  /* settle lock: a step at +499 ms is dropped (no call), and it restarts the 3 s count */
  tick_ms = t0 + 499;
  Obj *r0 = t->root;
  CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge == TB_EDGE_RIGHT && bright_sets == 0 && t->root == r0 && t->edge_key_ms == t0 + 499);
  /* after it: one level per step, the trigger 2, the level read again and drawn */
  tick_ms = t0 + 500;
  CHECK(board_key_event(bv, TB_KEY_NEXT) && bright_sets == 1 && bright_last_set == 7 && bright_last_trigger == 2 && t->edge_level == 7);
  CHECK(bright_stop_ok(TB_EDGE_RIGHT, 7, false, true) && t->edge == TB_EDGE_RIGHT);
  /* limits: up to 17, then no further call */
  for (int i = 0; i < 13; i++) { tick_ms += 100; CHECK(board_key_event(bv, TB_KEY_NEXT)); }
  CHECK(bright_level == 17 && bright_sets == 11 && t->edge_level == 17 && bright_stop_ok(TB_EDGE_RIGHT, 17, false, true));
  /* a getter that reads 18 is clamped to 17: no call */
  bright_get_override = 18; tick_ms += 100; CHECK(board_key_event(bv, TB_KEY_NEXT) && bright_sets == 11);
  bright_get_override = -1;
  /* the tick and the probe never step */
  int gets = bright_gets;
  for (int i = 0; i < 4; i++) { tick_ms += 250; run_timer(t->probe); }
  run_timer(t->timer);
  CHECK(bright_sets == 11 && bright_gets == gets && t->edge == TB_EDGE_RIGHT);
  /* OTA: no getter call, no setter call, and a rebuild drops the hint (the level and the bar stay) */
  stock_pref_force_sync = 1;
  tick_ms += 100; CHECK(board_key_event(bv, TB_KEY_PREV) && !t->edge);   /* inward: back to the page */
  tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge == TB_EDGE_RIGHT);
  gets = bright_gets;
  bright_level = 9; tick_ms += 600; CHECK(board_key_event(bv, TB_KEY_NEXT) && bright_sets == 11 && bright_gets == gets);
  CHECK(bright_stop_ok(TB_EDGE_RIGHT, 17, false, false));   /* the level read at entering (17) stays drawn */
  s3_render(dir, "s3-edge-r-ota-en");
  stock_pref_force_sync = 0;
  /* the 3 s return: 3.0 to 3.25 s after the last key, on the probe; the probe then deletes itself */
  uint32_t last = t->edge_key_ms;
  tick_ms = last + 2999; run_timer(t->probe); CHECK(t->edge == TB_EDGE_RIGHT);
  tick_ms = last + 3000; run_timer(t->probe); CHECK(!t->edge && !t->probe && t->page == 3 && t->sel_level == 0 && live_timers == 1);
  CHECK(pager_ok(26, 3, TIO_LENS_TRACK, TIO_LENS_TRACK) && label_at("Apps", 40, 14, TIO_LENS_MID));
  CHECK(live_fonts == fonts);   /* the 48 px icon font died with the stop's root */
  /* a click, a hold leave; the 3 s count restarts on every key, dropped ones too */
  tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge == TB_EDGE_RIGHT);
  tick_ms += 100; CHECK(click() && !t->edge && t->sel_level == 0 && t->page == 3);   /* a click at a brightness stop: back */
  tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge == TB_EDGE_RIGHT);
  tick_ms += 100; CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->edge && t->page == 3 && t->sel_level == 0);
  tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge == TB_EDGE_RIGHT);
  tick_ms += 2000; CHECK(board_key_event(bv, TB_KEY_NEXT));   /* within the count: a step (no change at 17) */
  tick_ms += 2000; run_timer(t->probe); CHECK(t->edge == TB_EDGE_RIGHT);   /* 2 s after that key: still there */
  tick_ms += 1000; run_timer(t->probe); CHECK(!t->edge && !t->probe);
  /* the 3, 5, 8 s holds, the release, the double press go to stock at the stop and keep it */
  tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge == TB_EDGE_RIGHT);
  {
    static const unsigned others[5] = {TB_KEY_HOLD3, TB_KEY_HOLD5, TB_KEY_HOLD8, TB_KEY_DOUBLE, TB_KEY_RELEASE};
    for (int i = 0; i < 5; i++) { int ev = event_calls; event_result = false; CHECK(!board_key_event(bv, others[i]) && event_calls == ev + 1 && t->edge == TB_EDGE_RIGHT); }
  }
  /* a data update shows nothing new on the stop (same root), and the page under it gets the data when the stop is left */
  {
    uint8_t rec[12];
    Obj *er = t->root;
    make_todos(1000, 4000, todo_en, 3);
    CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && t->root == er && t->edge && t->data && t->data->todoN == 3);
  }
  /* screen off: Main, the stop gone; wake lands on Main */
  screen_on = false; run_timer(t->timer); CHECK(t->page == 0 && !t->edge && !t->probe && live_timers == 1);
  screen_on = true; run_timer(t->timer); CHECK(t->page == 0 && !t->edge);
  /* a show never lands on the stop */
  go_page(bv, 3); tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge);
  m8_hook_board_show(bv); CHECK(!t->edge && t->page == 3 && !t->probe && live_timers == 1);
  /* the 200 ms page lock applies to the step that enters the stop */
  go_page(bv, 2); tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->page == 3);
  tick_ms += 100; CHECK(board_key_event(bv, TB_KEY_NEXT) && !t->edge);
  tick_ms += 100; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge == TB_EDGE_RIGHT);
  /* an app the board did not open comes up: the stop ends on the probe's next run */
  top_app = "com.rayneo.liteos.navigation"; tick_ms += 250; run_timer(t->probe); CHECK(!t->edge && !t->probe);
  top_app = "com.rayneo.liteos.launcher";
  /* Chinese */
  lang_code = "zh-CN"; run_timer(t->timer);
  bright_level = 6; tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge == TB_EDGE_RIGHT && bright_stop_ok(TB_EDGE_RIGHT, 6, true, true));
  s3_render(dir, "s3-edge-r-zh");
  tick_ms += 100; CHECK(board_key_event(bv, TB_KEY_PREV) && !t->edge);
  /* ---- the left edge stop (brightness down) from Left 2: down to 1, never 0, and a getter that reads 0 ---- */
  go_page(bv, -2);
  bright_level = 2; bright_sets = 0;
  tick_ms += 1000; t0 = tick_ms;
  CHECK(board_key_event(bv, TB_KEY_PREV) && t->edge == TB_EDGE_LEFT && t->page == -2 && bright_stop_ok(TB_EDGE_LEFT, 2, true, true));
  s3_render(dir, "s3-edge-l-zh");
  tick_ms = t0 + 499; CHECK(board_key_event(bv, TB_KEY_PREV) && bright_sets == 0);
  tick_ms = t0 + 500; CHECK(board_key_event(bv, TB_KEY_PREV) && bright_sets == 1 && bright_last_set == 1 && t->edge_level == 1);
  for (int i = 0; i < 3; i++) { tick_ms += 100; CHECK(board_key_event(bv, TB_KEY_PREV)); }
  CHECK(bright_sets == 1 && bright_level == 1 && bright_stop_ok(TB_EDGE_LEFT, 1, true, true));
  bright_get_override = 0; tick_ms += 100; CHECK(board_key_event(bv, TB_KEY_PREV) && bright_sets == 1);   /* 0 reads as 1: no call */
  bright_get_override = -1;
  lang_code = "en-US"; run_timer(t->timer);   /* a language rebuild clears the stop */
  CHECK(!t->edge && t->page == -2);
  tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_PREV) && t->edge == TB_EDGE_LEFT && bright_stop_ok(TB_EDGE_LEFT, 1, false, true));
  s3_render(dir, "s3-edge-l-en");
  /* A getter outside 1..17 is an unknown level: 255 (a failed open or ioctl), 0 and 18
   * make no set call in either direction, at a stop or from a quick action; a stop entered with it draws "--/17" and no
   * fill. */
  tick_ms += 100; CHECK(board_key_event(bv, TB_KEY_NEXT) && !t->edge);
  go_page(bv, 3); bright_sets = 0;
  {
    static const int bad[3] = {255, 0, 18};
    for (int i = 0; i < 3; i++) {
      bright_get_override = bad[i];
      tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge == TB_EDGE_RIGHT && t->edge_level == 0);
      CHECK(label_at("--/17", 344, 104, TIO_LENS_FULL) && !full_box_at(212, 144, 10, 4) && bright_sets == 0);
      if (i == 0) s3_render(dir, "s3-edge-r-unknown-en");
      tick_ms += 600; CHECK(board_key_event(bv, TB_KEY_NEXT) && bright_sets == 0 && t->edge_level == 0);
      tick_ms += 100; CHECK(board_key_event(bv, TB_KEY_PREV) && !t->edge);
      go_page(bv, -2);
      tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_PREV) && t->edge == TB_EDGE_LEFT);
      tick_ms += 600; CHECK(board_key_event(bv, TB_KEY_PREV) && bright_sets == 0 && t->edge_level == 0);
      tick_ms += 100; CHECK(board_key_event(bv, TB_KEY_NEXT) && !t->edge);
      go_page(bv, 3);
    }
  }
  /* the re-read after a set: outside 1..17 the stop shows the level just set (kills an unclamped re-read) */
  bright_get_override = -1; bright_level = 6;
  tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge_level == 6);
  bright_get_after_set = 255;
  tick_ms += 600; CHECK(board_key_event(bv, TB_KEY_NEXT) && bright_sets == 1 && bright_last_set == 7 && t->edge_level == 7);
  CHECK(label_at("7/17", 344, 104, TIO_LENS_FULL));
  bright_get_override = -1; bright_level = 7; bright_get_after_set = 0;
  tick_ms += 100; CHECK(board_key_event(bv, TB_KEY_NEXT) && bright_sets == 2 && bright_last_set == 8 && t->edge_level == 8);
  bright_get_override = -1; bright_level = 8;
  tick_ms += 100; CHECK(board_key_event(bv, TB_KEY_PREV) && !t->edge);
#if TB_BRIGHT_AUTO_HINT
  /* the auto hint: "Auto" 12 px after the level, mid, and the line at y 164; not drawn when auto is off */
  auto_value = true; bright_level = 6; tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && auto_calls > 0);
  CHECK(label_at("Auto", 344 + 48 + 12, 104, TIO_LENS_MID) && centred_at("Holds until the light changes", 164, TIO_LENS_MID));
  s3_render(dir, "s3-edge-r-auto-en");
  lang_code = "zh-CN"; run_timer(t->timer); tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge);
  CHECK(label_at("\xe8\x87\xaa\xe5\x8a\xa8", 272 + 48 + 12, 104, TIO_LENS_MID));
  s3_render(dir, "s3-edge-r-auto-zh");
  lang_code = "en-US"; run_timer(t->timer);
  auto_value = false; tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge && !label_text("Auto"));
  tick_ms += 100; CHECK(board_key_event(bv, TB_KEY_PREV) && !t->edge);
#else
  CHECK(auto_calls == 0);   /* the auto-brightness getter is never called without the switch */
#endif
  /* ---- item 3: the action tiles on Right 3 (column 2: Assist, Music, Maps, Dimmer; column 3 ends with Brighter) ---- */
  if (t->probe) { tick_ms += 250; run_timer(t->probe); }   /* the last stop's probe deletes itself on its next run */
  CHECK(!t->probe && live_timers == 1);
  bright_level = 6; bright_sets = 0;
  CHECK(click() && t->sel_level == TB_LV_GROUP);
  CHECK(board_key_event(bv, TB_KEY_NEXT) && board_key_event(bv, TB_KEY_NEXT) && t->sel_group == 2);
#if TB_NAME_ROW_EMPTY
  CHECK(!label_text("Apps") && full_box_at(40 + 236 + 41, 38, 24, 3));   /* R2: the name row empty, the bar over column 2 */
#endif
  CHECK(click() && t->sel_level == TB_LV_ITEM && t->sel_item == 0 && label_at("Assist", 40, 14, TIO_LENS_FULL));
  for (int i = 0; i < 3; i++) CHECK(board_key_event(bv, TB_KEY_NEXT));
  CHECK(t->sel_item == 3 && label_at("Dimmer", 40, 14, TIO_LENS_FULL) && label_at(TB_ICON_SUN_U8, 40 + 236 + 41, 44 + 3 * 44 + 3, TIO_LENS_FULL));
  s3_render(dir, "s3-apps-dimmer-en");
  int opens = open_calls + board_open_calls, sets = set_state_calls;
  CHECK(click() && bright_sets == 1 && bright_last_set == 5 && t->sel_level == TB_LV_ITEM && t->sel_item == 3);
  CHECK(label_at("Brightness 5/17", 40, 14, TIO_LENS_FULL) && !label_text("Dimmer") && open_calls + board_open_calls == opens && set_state_calls == sets);
  CHECK(click() && bright_sets == 2 && label_at("Brightness 4/17", 40, 14, TIO_LENS_FULL));
  CHECK(!t->probe && live_timers == 1);   /* a quick action makes no timer */
  s3_render(dir, "s3-apps-bright-en");
  /* the selection moves: the tile's name again */
  CHECK(board_key_event(bv, TB_KEY_PREV) && t->sel_item == 2 && label_at("Maps", 40, 14, TIO_LENS_FULL) && !t->edge_level);
  CHECK(board_key_event(bv, TB_KEY_NEXT) && label_at("Dimmer", 40, 14, TIO_LENS_FULL));
  /* down to 1 and no further call; the level is still shown */
  for (int i = 0; i < 5; i++) CHECK(click());
  CHECK(bright_level == 1 && bright_sets == 5 && label_at("Brightness 1/17", 40, 14, TIO_LENS_FULL));
  /* OTA: no call, the level shown */
  stock_pref_force_sync = 1; gets = bright_gets;
  CHECK(board_key_event(bv, TB_KEY_HOLD) && t->sel_level == TB_LV_GROUP);   /* back to the group: the level leaves the row */
  CHECK(board_key_event(bv, TB_KEY_NEXT) && t->sel_group == 3 && click() && t->sel_level == TB_LV_ITEM);
  for (int i = 0; i < 3; i++) CHECK(board_key_event(bv, TB_KEY_NEXT));
  CHECK(label_at("Brighter", 40, 14, TIO_LENS_FULL));
  CHECK(click() && bright_sets == 5 && label_at("Brightness 1/17", 40, 14, TIO_LENS_FULL));
  stock_pref_force_sync = 0;
  CHECK(click() && bright_sets == 6 && bright_last_set == 2 && label_at("Brightness 2/17", 40, 14, TIO_LENS_FULL));
  /* two-digit levels: "Brightness 12" (192 px would pass the 180 px label); Chinese keeps "/17" */
  bright_level = 11;
  CHECK(click() && bright_last_set == 12 && label_at("Brightness 12", 40, 14, TIO_LENS_FULL) && !find_text(view(), "Brightness 1" TB_ELLIPSIS));
  bright_level = 1;
  /* Chinese */
  lang_code = "zh-CN"; run_timer(t->timer);
  CHECK(t->sel_level == 0);   /* a language rebuild clears the selection */
  CHECK(click() && board_key_event(bv, TB_KEY_NEXT) && board_key_event(bv, TB_KEY_NEXT) && board_key_event(bv, TB_KEY_NEXT) && click());
  for (int i = 0; i < 3; i++) CHECK(board_key_event(bv, TB_KEY_NEXT));
  CHECK(label_at("\xe8\xb0\x83\xe4\xba\xae", 40, 14, TIO_LENS_HIGH));   /* "Brighter", hanzi: high */
  CHECK(click() && label_at("\xe4\xba\xae\xe5\xba\xa6 2/17", 40, 14, TIO_LENS_HIGH));
  bright_level = 13;
  CHECK(click() && label_at("\xe4\xba\xae\xe5\xba\xa6 14/17", 40, 14, TIO_LENS_HIGH));
  s3_render(dir, "s3-apps-bright-zh");
  CHECK(board_key_event(bv, TB_KEY_HOLD) && board_key_event(bv, TB_KEY_HOLD) && t->sel_level == 0);
  lang_code = "en-US"; run_timer(t->timer);
  /* ---- item 7: R3, the selection kept for an app the board did not open ---- */
  CHECK(click() && click() && t->sel_level == TB_LV_ITEM && t->sel_group == 0 && t->sel_item == 0);   /* Recorder */
  top_app = "com.rayneo.liteos.navigation";   /* the phone starts stock Navigation */
  tick_ms += 1000; run_timer(t->timer);
#if TB_KEEP_SEL_FOREIGN
  CHECK(t->sel_level == TB_LV_ITEM && !t->opened);
  top_app = "com.rayneo.liteos.launcher"; m8_hook_board_show(bv);   /* its return (if stock ran a show) keeps it too */
  CHECK(t->sel_level == TB_LV_ITEM && label_at("Recorder", 40, 14, TIO_LENS_FULL));
#else
  CHECK(t->sel_level == 0);
  top_app = "com.rayneo.liteos.launcher";
  CHECK(click() && click() && t->sel_level == TB_LV_ITEM);
#endif
  /* the board's own launch: the probe's "opened" clears it and `opened` */
  opens = open_calls;
  CHECK(click() && open_calls == opens + 1 && t->opened == 1 && t->launch_ms && t->probe);
  top_app = "com.rayneo.liteos.recorder"; tick_ms += 250; run_timer(t->probe);
  CHECK(t->sel_level == 0 && !t->opened && !t->probe);
  run_timer(t->timer); CHECK(t->sel_level == 0);
  top_app = "com.rayneo.liteos.launcher";
  /* the slow open: "Did not open" at 1.5 s keeps the selection; the app then comes up; once the probe is gone the tick
   * sees the board's app on top and returns to the page level */
  CHECK(click() && click() && board_key_event(bv, TB_KEY_NEXT) && t->sel_item == 1);   /* Focus? no: Recorder's column, item 1 */
  CHECK(board_key_event(bv, TB_KEY_HOLD) && t->sel_level == TB_LV_GROUP && board_key_event(bv, TB_KEY_NEXT) && t->sel_group == 1);
  CHECK(click() && board_key_event(bv, TB_KEY_NEXT) && board_key_event(bv, TB_KEY_NEXT) && t->sel_item == 2);   /* Lifelog */
  opens = open_calls;
  uint32_t l0 = tick_ms;
  CHECK(click() && open_calls == opens + 1 && !strcmp(last_open, "com.rayneo.liteos.ai_memory") && t->opened);
  for (int i = 0; i < 6; i++) { tick_ms += 250; run_timer(t->probe); }
  CHECK(tick_ms - l0 == 1500 && t->msg_ms && t->sel_level == TB_LV_ITEM && label_at("Did not open", 40, 14, TIO_LENS_HIGH));
  /* The app comes up at +2.0 s while the message still shows; the probe's next run counts it
   * as opened (page level, no message, opened cleared); the user holds out at +2.5 s, before the message would end. */
  tick_ms += 500; top_app = "com.rayneo.liteos.ai_memory";
  run_timer(t->probe);
  CHECK(t->sel_level == 0 && !t->msg_ms && !t->opened);
  tick_ms += 500; top_app = "com.rayneo.liteos.launcher";   /* the hold out of the app: stock runs no show */
  if (t->probe) { tick_ms += 250; run_timer(t->probe); }
  run_timer(t->timer);
  CHECK(t->sel_level == 0 && !t->msg_ms && !t->probe && !label_obj("Did not open") && label_at("Apps", 40, 14, TIO_LENS_MID));
  /* A refusal whose message ends with the launcher on top ends `opened`; a later foreign app
   * keeps a new selection */
  CHECK(click() && click() && board_key_event(bv, TB_KEY_NEXT) && board_key_event(bv, TB_KEY_NEXT) && t->sel_item == 2);   /* Assist? Recorder's column: Maps row */
  opens = open_calls; l0 = tick_ms;
  CHECK(click() && open_calls == opens + 1 && t->opened);
  for (int i = 0; i < 14; i++) { tick_ms += 250; if (t->probe) run_timer(t->probe); }
  CHECK(!t->probe && !t->msg_ms && !t->opened && t->sel_level == TB_LV_ITEM);
  CHECK(board_key_event(bv, TB_KEY_HOLD) && board_key_event(bv, TB_KEY_NEXT) && t->sel_level == TB_LV_GROUP);   /* a new selection */
  top_app = "com.rayneo.liteos.navigation"; tick_ms += 1000; run_timer(t->timer);
#if TB_KEEP_SEL_FOREIGN
  CHECK(t->sel_level == TB_LV_GROUP);
#else
  CHECK(t->sel_level == 0);
#endif
  top_app = "com.rayneo.liteos.launcher";
  CHECK((t->sel_level == 0 || board_key_event(bv, TB_KEY_HOLD)) && t->sel_level == 0);
  /* and a page step ends `opened` too */
  CHECK(click() && click() && t->sel_level == TB_LV_ITEM);
  opens = open_calls;
  CHECK(click() && open_calls == opens + 1 && t->opened);
  tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_HOLD) && board_key_event(bv, TB_KEY_HOLD) && t->sel_level == 0);
  tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_PREV) && t->page == 2 && !t->opened && !t->probe);
  go_page(bv, 3);
  /* "Did not open" cut short by a wheel key, or by a screen-off, ends `opened` too: 10 s later
   * a foreign app keeps the new selection. */
  for (int how = 0; how < 2; how++) {
    CHECK(click() && click() && t->sel_level == TB_LV_ITEM && t->sel_item == 0);   /* Recorder */
    opens = open_calls;
    CHECK(click() && open_calls == opens + 1 && t->opened);
    for (int i = 0; i < 6; i++) { tick_ms += 250; run_timer(t->probe); }
    CHECK(t->msg_ms && t->opened && t->sel_level == TB_LV_ITEM);
    if (how == 0) {
      CHECK(board_key_event(bv, TB_KEY_NEXT) && !t->msg_ms && !t->probe && !t->opened && t->sel_item == 1);   /* a key during the message */
    } else {
      screen_on = false; tick_ms += 1000; run_timer(t->timer);
      CHECK(t->page == 0 && !t->msg_ms && !t->probe && !t->opened);
      screen_on = true; tick_ms += 1000; run_timer(t->timer);
      go_page(bv, 3);
      CHECK(click() && t->sel_level == TB_LV_GROUP);   /* the new selection after wake */
    }
    for (int i = 0; i < 10; i++) { tick_ms += 1000; run_timer(t->timer); }
    uint8_t lv = t->sel_level;
    top_app = "com.rayneo.liteos.navigation"; tick_ms += 1000; run_timer(t->timer);
#if TB_KEEP_SEL_FOREIGN
    CHECK(lv != 0 && t->sel_level == lv);
#else
    CHECK(lv != 0 && t->sel_level == 0);
#endif
    top_app = "com.rayneo.liteos.launcher"; tick_ms += 1000; run_timer(t->timer);
    while (t->sel_level) CHECK(board_key_event(bv, TB_KEY_HOLD));
    CHECK(t->page == 3);
  }
  /* ---- item 12: lifetime and heap over 50 stop rounds and 100 brightness steps ---- */
  {
    int hb = heap_blocks, lt = live_timers, lf = live_fonts, sn = snapshot_calls, ll = live_lv;
    int l3 = t->clocks ? 1 : 0;   /* TMG23: page 3's own list (its icon font), replaced by the stop's */
    bright_level = 1;
    for (int r = 0; r < 50; r++) {
      tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge == TB_EDGE_RIGHT && live_fonts == lf + 1 && live_timers == lt + 1);
      /* Merge of 3a and 3b: the stop's 48 px icon font is listed in the root's clock list (one more LVGL block while the
       * stop shows, no clock in it), and a minute on a stop changes no object and draws no clock. */
      CHECK(live_lv == ll - l3 + 1 && t->clocks && t->clocks->n == 0 && t->clocks->icon48 && t->clocks->icon48_label == t->batt_icon);
      CHECK(t->clocks->icon24 && live_icon24 == 1 && label_text(TB_MARK_EDGE_RIGHT_U8) && label_text(TB_MARK_EDGE_RIGHT_U8)->font == t->clocks->icon24);
      if (r == 0) {   /* no new object, no changed text, box, colour or font, no set call (the digest) */
        int objs = npool, sets = sets_total(view());
        uint64_t sig = tree_sig(view(), 0xcbf29ce484222325ull);
        const void *icon_font = t->clocks->icon48;
        now_value += 60; run_timer(t->timer);
        CHECK(npool == objs && t->edge == TB_EDGE_RIGHT && t->clocks && t->clocks->icon48 == icon_font && !t->clock);
        CHECK(tree_sig(view(), 0xcbf29ce484222325ull) == sig && sets_total(view()) == sets);
      }
      tick_ms += 600;
      for (int k = 0; k < 2; k++) { tick_ms += 50; CHECK(board_key_event(bv, TB_KEY_NEXT)); }
      if (bright_level >= 17) bright_level = 1;
      switch (r % 4) {
        case 0: tick_ms += 50; CHECK(board_key_event(bv, TB_KEY_PREV)); break;
        case 1: tick_ms += 50; CHECK(click()); break;
        case 2: tick_ms += 50; CHECK(board_key_event(bv, TB_KEY_HOLD)); break;
        default: tick_ms += 3000; run_timer(t->probe); break;
      }
      CHECK(!t->edge && t->page == 3);
      if (t->probe) { tick_ms += 250; run_timer(t->probe); }
      CHECK(!t->probe && live_timers == lt && live_fonts == lf && heap_blocks == hb && live_lv == ll);
    }
    CHECK(snapshot_calls == sn);   /* entering, stepping and leaving never read the snapshot */
  }
  /* ---- a stop whose own allocations fail. m 0: the LVGL heap is out for the root's clock list; m 1: the
   * 48 px icon font cannot be made; m 2: the stock 24 px font is missing when the stop's root dies. In 0 and
   * 1 the stop shows without its icon (the page is partial), a step still sets and redraws, and the 3 s return leaves nothing.
   * In 2 the list and the icon font are kept (no label left on a freed font, trace 165) and freed by the next root. ---- */
  {
    int lt = live_timers, lf = live_fonts, ll = live_lv, hb = heap_blocks;
    int l3 = t->clocks ? 1 : 0;   /* TMG23: page 3's own list (its icon font) */
    for (int m = 0; m < 3; m++) {
      bright_level = 8;
      if (m == 0) fail_lv = 1; else if (m == 1) fail_font = 1;
      tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge == TB_EDGE_RIGHT && t->edge_level == 8);
      if (m < 2) {
        CHECK(t->dyn == TB_DYN_PARTIAL && !label_text(TB_ICON_SUN_U8) && live_fonts == lf && !t->font_used);
        CHECK(m == 0 ? !t->clocks && live_lv == ll - l3 : t->clocks && !t->clocks->icon48 && !t->clocks->icon24 && live_lv == ll - l3 + 1);
        CHECK(label_at("Brightness", 212, 104, TIO_LENS_HIGH) && label_text("8/17"));
        int sets = bright_sets;
        tick_ms += 700; CHECK(board_key_event(bv, TB_KEY_NEXT) && bright_sets == sets + 1 && t->edge_level == 9 && label_text("9/17"));
        CHECK(t->dyn == TB_DYN_PARTIAL && !label_text(TB_ICON_SUN_U8));
        fail_lv = fail_font = 0;
        tick_ms += 3000; run_timer(t->probe);
        CHECK(!t->edge && t->page == 3 && t->dyn != TB_DYN_PARTIAL);
      } else {
        CHECK(bright_stop_ok(TB_EDGE_RIGHT, 8, false, true) && live_fonts == lf + 1 && live_lv == ll - l3 + 1);
        host_logged = 0; int k165 = trace165;
        const void *kept = t->clocks;
        fail_font24 = 1;
        tick_ms += 3000; run_timer(t->probe);   /* the stop's root dies with no 24 px font: kept, the page is partial */
        /* TMG23: page 3's first icon label is the kept list's next use, so the new root frees it (with the 48 px font) at
         * once and makes its own list for the icon font; without page icons it is freed by the next root, as before. */
        (void)kept;
        CHECK(!t->edge && t->page == 3 && trace165 == k165 + 1 && t->clocks && !t->clocks->orphan && !t->clocks->icon48);
        CHECK(live_fonts == lf && live_lv == ll && live_icon24 == l3);
        fail_font24 = 0;
        m8_hook_board_show(bv);   /* the next root frees the kept list and its font */
        CHECK(t->page == 3 && t->dyn != TB_DYN_PARTIAL && (!t->clocks || (!t->clocks->orphan && !t->clocks->icon48)) && trace165 == k165 + 1);
      }
      if (t->probe) { tick_ms += 250; run_timer(t->probe); }
      CHECK(!t->probe && live_timers == lt && live_fonts == lf && live_lv == ll && heap_blocks == hb);
    }
  }
#endif
#if TB_TEST_STRIP
  /* ---- item 11 and the test strip's stops: the click-only stop (Recorder) at the left, the open stop (app list) at the right ---- */
  go_page(bv, -2);
  int opens = open_calls;
  tick_ms += 1000; uint32_t t0 = tick_ms;
  CHECK(board_key_event(bv, TB_KEY_PREV) && t->edge == TB_EDGE_LEFT && t->edge_level == 0);
  CHECK(centred_at("Click to start", 60, TIO_LENS_HIGH) && label_box(TB_ICON_MIC_U8, 246, 96, 48, 48, TIO_LENS_HIGH) &&
        centred_at("Recorder", 152, TIO_LENS_FULL) && label_box(TB_MARK_EDGE_LEFT_U8, 20, 108, 16, 32, TIO_LENS_MID));
  CHECK(pager_ok(30, 9, TIO_LENS_HIGH, TIO_LENS_TRACK));
  s3_render(dir, "s3t-edge-click-en");
  tick_ms = t0 + 2000; CHECK(board_key_event(bv, TB_KEY_PREV) && t->edge && open_calls == opens);   /* steps: nothing, always */
  CHECK(click() && !t->edge && open_calls == opens + 1 && !strcmp(last_open, "com.rayneo.liteos.recorder") && t->probe && t->launch_ms);
  top_app = "com.rayneo.liteos.recorder"; tick_ms += 250; run_timer(t->probe); CHECK(!t->probe);
  top_app = "com.rayneo.liteos.launcher";
  lang_code = "zh-CN"; run_timer(t->timer);
  tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_PREV) && t->edge == TB_EDGE_LEFT);
  CHECK(centred_at("\xe5\x8d\x95\xe5\x87\xbb\xe5\xbc\x80\xe5\xa7\x8b", 60, TIO_LENS_HIGH));
  s3_render(dir, "s3t-edge-click-zh");
  tick_ms += 100; CHECK(board_key_event(bv, TB_KEY_NEXT) && !t->edge);
  lang_code = "en-US"; run_timer(t->timer);
  go_page(bv, 3);
  int sc = set_state_calls;
  tick_ms += 1000; t0 = tick_ms;
  CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge == TB_EDGE_RIGHT);
  CHECK(centred_at("Turn again to open", 60, TIO_LENS_HIGH) && label_box(TB_ICON_APPS_U8, 246, 100, 48, 48, TIO_LENS_HIGH) &&
        centred_at("Apps", 160, TIO_LENS_FULL) && label_box(TB_MARK_EDGE_RIGHT_U8, 504, 108, 16, 32, TIO_LENS_HIGH));
  s3_render(dir, "s3t-edge-open-en");
  tick_ms = t0 + 499; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge && set_state_calls == sc);   /* settle: dropped */
  /* A wheel fire is not opened inside the key handler but on the probe's next run */
  tick_ms = t0 + 500; CHECK(board_key_event(bv, TB_KEY_NEXT) && !t->edge && set_state_calls == sc && t->fire == TB_APP_LIST && t->probe);
  tick_ms += 250; run_timer(t->probe);
  CHECK(!t->fire && set_state_calls == sc + 1 && last_state == 1 && t->opened);
  vm_state(0); m8_hook_board_show(bv); CHECK(!t->opened && t->page == 3 && t->sel_level == 0);
  sc = set_state_calls;
  tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge);
  (void)click();   /* the board's own setState(1); stock's call is not made */
  CHECK(!t->edge && set_state_calls == sc + 1 && last_state == 1);   /* a click inside the settle lock fires */
  vm_state(0); m8_hook_board_show(bv);
  /* a deferred fire dies with a show (or any probe cancel) that comes before the probe's run */
  if (t->probe) { tick_ms += 250; run_timer(t->probe); }
  sc = set_state_calls;
  tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge);
  tick_ms += 600; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->fire == TB_APP_LIST);
  m8_hook_board_show(bv); CHECK(!t->fire && !t->probe && set_state_calls == sc && live_timers == 1);
  /* The probe opens a pending fire only if no launch is watched and the view manager is still
   * in board state; otherwise it drops it */
  for (int how = 0; how < 2; how++) {
    tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge);
    tick_ms += 600; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->fire == TB_APP_LIST);
    if (how == 0) vm_state(1); else t->launch_ms = tick_ms;   /* something else opened in the window */
    sc = set_state_calls;
    tick_ms += 250; run_timer(t->probe);
    CHECK(!t->fire && set_state_calls == sc && !t->opened);
    vm_state(0); t->launch_ms = 0;
    if (t->probe) { tick_ms += 250; run_timer(t->probe); }
    CHECK(!t->probe && live_timers == 1);
  }
  lang_code = "zh-CN"; run_timer(t->timer);
  tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->edge && centred_at("\xe5\x86\x8d\xe8\xbd\xac\xe4\xb8\x80\xe4\xb8\x8b\xe6\x89\x93\xe5\xbc\x80", 60, TIO_LENS_HIGH));
  s3_render(dir, "s3t-edge-open-zh");
  tick_ms += 100; CHECK(board_key_event(bv, TB_KEY_PREV) && !t->edge);
  lang_code = "en-US"; run_timer(t->timer);
  /* Missing: stock refuses the unknown name silently; "Did not open" after 1.5 s for 2 s, the selection kept */
  go_page(bv, -2);
  CHECK(click() && t->sel_level == TB_LV_GROUP);
  CHECK(board_key_event(bv, TB_KEY_NEXT) && board_key_event(bv, TB_KEY_NEXT) && t->sel_group == 2 && label_at("Missing", 40 + 34, 56 + 74 + 8 + 23, TIO_LENS_FULL));
  opens = open_calls;
  uint32_t l0 = tick_ms;
  CHECK(click() && open_calls == opens + 1 && !strcmp(last_open, "com.rayneo.liteos.tb_missing") && t->probe);
  for (int i = 0; i < 5; i++) { tick_ms += 250; run_timer(t->probe); CHECK(!t->msg_ms); }
  tick_ms += 250; run_timer(t->probe);
  CHECK(tick_ms - l0 == 1500 && t->msg_ms && t->sel_level == TB_LV_GROUP && t->sel_group == 2 && label_at("Did not open", 40, 18, TIO_LENS_HIGH));
  s3_render(dir, "s3t-missing-en");
  for (int i = 0; i < 8; i++) { tick_ms += 250; if (t->probe) run_timer(t->probe); }
  CHECK(!t->msg_ms && !t->probe && t->sel_level == TB_LV_GROUP && live_timers == 1);
  /* Late: the probe starts at the click, the real open 2 s later from a one-shot timer */
  CHECK(board_key_event(bv, TB_KEY_NEXT) && t->sel_group == 3 && label_at("Late", 40 + 236 + 34, 56 + 74 + 8 + 23, TIO_LENS_FULL));
  opens = open_calls; l0 = tick_ms;
  int nt = ntimers;
  CHECK(click() && open_calls == opens && t->probe && t->opened && live_timers == 3);
  void *late = NULL;
  for (int i = nt; i < ntimers; i++) if (timers[i].alive && timers[i].period == TB_LATE_MS) late = timers[i].buf + 4;
  CHECK(late != NULL);
  for (int i = 0; i < 6; i++) { tick_ms += 250; run_timer(t->probe); }
  CHECK(tick_ms - l0 == 1500 && t->msg_ms && label_at("Did not open", 40, 18, TIO_LENS_HIGH));
  tick_ms += 500; run_timer(late);
  CHECK(open_calls == opens + 1 && !strcmp(last_open, "com.rayneo.liteos.prompter") && live_timers == 2);
  top_app = "com.rayneo.liteos.prompter";
  tick_ms += 250; run_timer(t->probe);   /* the slow open counts as opened at once */
  CHECK(t->sel_level == 0 && !t->opened && !t->msg_ms && !label_obj("Did not open"));
  top_app = "com.rayneo.liteos.launcher";   /* a hold out of Prompter at +2.5 s: page level, no message */
  for (int i = 0; i < 6; i++) { tick_ms += 250; if (t->probe) run_timer(t->probe); }
  run_timer(t->timer);
  CHECK(!t->probe && !t->msg_ms && t->sel_level == 0 && !label_obj("Did not open"));
#else
  CHECK(TB_APPS == TB_APP_LIST + 1);   /* item 11: neither test id exists without the switch */
#endif
  /* The screen goes off right after a tick and on again 300 ms later: only the 250 ms tick
   * (TB_SCREEN_OFF_FAST) runs inside that window and lands on Main; the 1 s tick does not see it (the default). */
  go_page(bv, -1); if (t->probe) { tick_ms += 250; run_timer(t->probe); } run_timer(t->timer);
  screen_on = false;
  for (uint32_t ms = TB_TICK_MS; ms < 300; ms += TB_TICK_MS) { tick_ms += TB_TICK_MS; run_timer(t->timer); }
  screen_on = true; tick_ms += 300; run_timer(t->timer);
  CHECK(TB_SCREEN_OFF_FAST ? t->page == 0 : t->page == -1);
  CHECK(s3_peak <= 0.45);
  printf("stage 3a brightness: highest peak %.3f (%s), limit 0.45\n", s3_peak, s3_peak_name);
  /* Back to where the first tests continue: Left 1, English, nothing selected, the stage's heap and fonts. */
  vm_state(0);
  t->page = -1; t->opened = 1; m8_hook_board_show(bv);
  CHECK(t->page == -1 && t->sel_level == 0 && !t->edge && live_timers == 1 && heap_blocks == blocks && live_fonts == fonts);
}

/* ---- stage 4a ---- */
/* A record copied from the built-in one with bytes changed, its CRC repaired. */
static uint8_t s4_rec[4][TB_REC_MAX];
static size_t s4_len[4];
static void s4_fix(uint8_t *r, size_t n) { uint16_t c = tb_crc16(r, n - 2); r[n - 2] = (uint8_t)c; r[n - 1] = (uint8_t)(c >> 8); }
/* A new record arrives: the getter's serial moves on. */
static void s4_new(int which)
{
  if (which < 0) host_rec = NULL; else { host_rec = s4_rec[which]; host_rec_len = s4_len[which]; }
  host_serial++;
}
static int s4_marks(void)
{
  int n = 0;
  for (uint16_t i = 0; i < view()->n; i++) { Obj *o = view()->kids[i]; if (o->kind == K_BOX && o->h == TB_PAGER_DOT && (o->w == TB_PAGER_DOT || o->w == TB_PAGER_BAR) && o->y <= TB_PAGER_Y) n++; }
  return n;
}
static int s4_heads(void) { return (find_text(view(), TB_MARK_CHEV_LEFT_U8) ? 1 : 0) + (find_text(view(), TB_MARK_CHEV_RIGHT_U8) ? 1 : 0); }
/* The state a new record must leave (the "held" table of A6). */
static bool s4_landed(void)
{
  bool ok = t->page == 0 && t->layer == 0 && t->sel_level == 0 && t->sel_group == 0 && t->sel_item == 0 && !t->edge && !t->edge_level &&
            !t->edge_ms && !t->edge_key_ms && !t->fire && !t->msg_ms && !t->hold && !t->list && !t->stop && t->serial == host_serial && t->root;
  if (!ok) printf("  landed: page %d sel %u/%u/%u edge %u lv %u ms %u/%u fire %u msg %u serial %u/%u root %p\n", t->page, t->sel_level, t->sel_group,
                  t->sel_item, t->edge, t->edge_level, t->edge_ms, t->edge_key_ms, t->fire, t->msg_ms, t->serial, host_serial, t->root);
  return ok;
}
static void stage4a(uint8_t *bv, uint8_t *vm, const char *dir)
{
  (void)dir;
  s2_vm = vm;
  vm_state(0);
  top_app = "com.rayneo.liteos.launcher";
  sample_data(false, false);
  size_t dn;
  const uint8_t *def = tb_strip_default(&dn);
  /* 0: one page a side (Left 1, Right 1 of the default), generation 41 */
  {
    uint8_t *r = s4_rec[0];
    size_t at = TB_REC_HEADER + TB_REC_MAIN, l2 = TB_REC_PAGE + TB_REC_BLOCK * def[at + 1], l1 = TB_REC_PAGE + TB_REC_BLOCK * def[at + l2 + 1];
    size_t r1 = TB_REC_PAGE + TB_REC_BLOCK * def[at + l2 + l1 + 1];
    memcpy(r, def, at); memcpy(r + at, def + at + l2, l1 + r1);
    r[TB_REC_NLEFT] = 1; r[TB_REC_NRIGHT] = 1; r[TB_REC_GENERATION] = 41;
    s4_len[0] = at + l1 + r1 + 2; s4_fix(r, s4_len[0]);
    CHECK(tb_record_check(r, s4_len[0], 0, NULL) == TB_CHK_OK);
  }
  /* 1: the default with generation 42 (the same pages: the record changed, the layout not) */
  memcpy(s4_rec[1], def, dn); s4_len[1] = dn; s4_rec[1][TB_REC_GENERATION] = 42; s4_fix(s4_rec[1], dn);
  /* 2: beyond kind 5 (the dial) on both ends */
  memcpy(s4_rec[2], s4_rec[1], dn); s4_len[2] = dn;
  s4_rec[2][TB_REC_BEYOND_L] = s4_rec[2][TB_REC_BEYOND_R] = TB_BEYOND_DIAL; s4_rec[2][TB_REC_BEYOND_L + 1] = s4_rec[2][TB_REC_BEYOND_R + 1] = 0;
  s4_fix(s4_rec[2], dn);
  CHECK(tb_record_check(s4_rec[2], dn, TB_CHECK_BUILTIN, NULL) == TB_CHK_OK);
  /* 3: Main with the to-do item off and an XL clock */
  memcpy(s4_rec[3], s4_rec[1], dn); s4_len[3] = dn;
  s4_rec[3][TB_REC_MAIN_ITEMS] = TB_ITEM_DATE | TB_ITEM_BATTERY | TB_ITEM_EVENT; s4_rec[3][TB_REC_MAIN_CLOCK_SIZE] = TB_SIZE_XL; s4_fix(s4_rec[3], dn);
  int blocks = heap_blocks, fonts = live_fonts, timers0 = live_timers;
  CHECK(live_timers == 1 && !t->probe);

  /* A6: the same serial twice rebuilds nothing; the getter's serial 0 before any load matches a fresh tail. */
  CHECK(t->serial == host_serial);
  { Obj *r0 = t->root; run_timer(t->timer); run_timer(t->timer); CHECK(t->root == r0); }

  /* The show: prepare (TB_CFG_EARLY_CONTROL), then the sync, then the show goes on (from_board and opened cleared). */
  go_page(bv, -1);
  CHECK(click() && t->sel_level != 0);
  int prep = host_prepares;
  t->opened = 1; t->from_board = TB_FROM_BOARD_OPEN;
  s4_new(0);
  m8_hook_board_show(bv);
  CHECK(host_prepares == prep + (TB_CFG_EARLY_CONTROL ? 1 : 0));
  CHECK(s4_landed() && !t->opened && !t->from_board && s4_marks() == 3 && live_timers == timers0 && heap_blocks == blocks);
  int fonts_main = live_fonts;   /* Main's clock font */
  /* the record's pages: one a side; the wheel stops at Right 1, then its edge stop (brightness up) */
  go_page(bv, 1);
  tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->page == 1 && t->edge == TB_EDGE_RIGHT);
  /* The probe serving the stop finds a new record: the stop ends, Main, the probe stays attached until its next run. */
  {
    void *pr = t->probe, *tk = t->timer;
    Obj *r0 = t->root;
    int sn = snapshot_calls;
    s4_new(1);
    tick_ms += 250; run_timer(pr);
    CHECK(s4_landed() && t->root != r0 && t->timer == tk && t->probe == pr && snapshot_calls == sn + 1 && s4_marks() == 6);
    tick_ms += 250; run_timer(pr);
    CHECK(!t->probe && live_timers == timers0);
  }

  /* The tick: a selection on a side page, then a new record: Main at once, the tick kept, the data read again. */
  go_page(bv, -1);
  CHECK(click() && t->sel_level != 0);
  {
    void *tk = t->timer; Obj *r0 = t->root; int sn = snapshot_calls;
    s4_new(0);
    run_timer(tk);
    CHECK(s4_landed() && t->timer == tk && t->root != r0 && snapshot_calls == sn + 1 && heap_blocks == blocks && s4_marks() == 3);
    r0 = t->root; run_timer(tk); CHECK(t->root == r0);   /* the same serial: nothing */
  }

  /* The keys: a wheel step, a click and a hold that find a new record are consumed and do nothing else. */
  {
    static const unsigned keys[3] = {TB_KEY_NEXT, TB_KEY_CLICK, TB_KEY_HOLD};
    for (unsigned k = 0; k < 3; k++) {
      s4_new(-1);
      run_timer(t->timer);
      go_page(bv, -1);
      CHECK(click() && t->sel_level != 0);
      int oc = open_calls, sc = set_state_calls, ec = event_calls;
      Obj *r0 = t->root;
      s4_new(1);
      tick_ms += 1000;
      if (keys[k] == TB_KEY_CLICK) CHECK(click());
      else CHECK(board_key_event(bv, keys[k]));
      CHECK(s4_landed() && t->root != r0 && open_calls == oc && set_state_calls == sc && event_calls == ec);
    }
    /* a click on Main with a new record: consumed, no app list */
    int sc = set_state_calls;
    s4_new(-1);
    CHECK(click() && set_state_calls == sc && s4_landed());
    CHECK(!click() && set_state_calls == sc + 1);   /* the same record: stock's app list, as before */
    vm_state(0);
  }

  /* A launch being watched is kept: Recorder from Left 1, then a new record. The watch goes on (no message on Main when it
   * fails), a click on Main during it opens nothing; opened is kept. */
  {
    go_page(bv, -1);
    int oc = open_calls;
    CHECK(click() && click() && click() && open_calls == oc + 1 && t->launch_ms && t->probe && t->opened);
    void *pr = t->probe; uint32_t lm = t->launch_ms;
    s4_new(0);
    tick_ms += 250; run_timer(pr);
    CHECK(s4_landed() && t->launch_ms == lm && t->probe == pr && t->opened);
    int sc = set_state_calls;
    CHECK(click() && set_state_calls == sc && open_calls == oc + 1);   /* "launch busy" on Main */
    for (int i = 0; i < 8 && t->probe; i++) { tick_ms += 250; run_timer(pr); }
    CHECK(!t->launch_ms && !t->msg_ms && t->page == 0 && !t->probe);   /* refused: traced, no message */
    CHECK(!t->opened);   /* the launch `opened` belonged to is over */
    tick_ms += 1000; run_timer(t->timer);
    CHECK(live_timers == timers0);
  }
  /* "Did not open" showing on a side page, then a new record: dropped. */
  {
    go_page(bv, -1);
    CHECK(click() && click() && click() && t->probe);
    for (int i = 0; i < 6; i++) { tick_ms += 250; run_timer(t->probe); }
    CHECK(t->msg_ms && label_at("Did not open", 40, 18, TIO_LENS_HIGH) && t->opened && !t->launch_ms);
    void *pr = t->probe;
    s4_new(1);
    tick_ms += 250; run_timer(pr);
    CHECK(s4_landed() && !label_obj("Did not open") && !t->opened);
    tick_ms += 250; run_timer(pr);
    CHECK(!t->probe && live_timers == timers0);
  }
  /* A deferred edge fire waiting for the probe, then a new record: dropped, nothing opens. */
  {
    go_page(bv, -1);
    probe_start(bv, t);
    t->fire = TB_APP_TODO;
    int oc = open_calls, sc = set_state_calls;
    void *pr = t->probe;
    s4_new(0);
    tick_ms += 250; run_timer(pr);
    CHECK(s4_landed() && open_calls == oc && set_state_calls == sc);
    tick_ms += 250; run_timer(pr);
    CHECK(!t->probe && live_timers == timers0);
  }
  /* Behind a stock app: the rebuild happens at once, from the tick, with no show. */
  {
    go_page(bv, -1);
    CHECK(click() && t->sel_level != 0);
    top_app = "com.rayneo.liteos.recorder";
    int shows = show_calls; Obj *r0 = t->root;
    s4_new(1);
    run_timer(t->timer);
    CHECK(s4_landed() && t->root != r0 && show_calls == shows);
    top_app = "com.rayneo.liteos.launcher";
    run_timer(t->timer);
  }
  /* Behind a TurboIO page the board opened (Focus from Left 1): the rebuild at once; from_board and opened are kept, and the
   * show that follows clears them as before. */
  {
    go_page(bv, -1);
    CHECK(click() && t->sel_level != 0);
    launch(bv, t, vm, TB_APP_FOCUS);   /* as a click on the Focus tile does after its selection frame */
    CHECK(t->from_board == TB_FROM_BOARD_OPEN && t->opened && vm_word(TIO_STOCK_MANAGER_STATE) == 1);
    Obj *r0 = t->root; int shows = show_calls;
    s4_new(0);
    run_timer(t->timer);
    CHECK(s4_landed() && t->root != r0 && show_calls == shows && t->from_board == TB_FROM_BOARD_OPEN && t->opened);
    vm_state(0);
    m8_hook_board_show(bv);
    CHECK(!t->from_board && !t->opened && t->page == 0);
  }
  /* The apply hook with new data, with a root and without one: the page built whole on Main, the new copy shown, no leak. */
  {
    static const char *const td_x[2] = {"Record one", "Record two"};
    go_page(bv, 1);
    uint8_t rec[12];
    make_todos(1000, 4000, td_x, 2);
    Obj *r0 = t->root;
    s4_new(1);
    CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && s4_landed() && t->root != r0 && heap_blocks == blocks && t->data && t->data->todoN == 2);
    CHECK(label_at("Record one", 60, 62, TIO_LENS_HIGH));
    del_obj(t->root);   /* our root gone, the stock root the same */
    CHECK(!t->root && live_timers == 0 && heap_blocks == blocks - 1);
    s4_new(0);
    sample_data(false, false);
    CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && s4_landed() && heap_blocks == blocks && live_timers == timers0 && s4_marks() == 3);
  }
  /* The show after the sync with a refusal waiting: handled as before (the message on Main shows nothing). */
  {
    t->from_board = TB_FROM_BOARD_REFUSED; t->launch_ms = stamp(); t->opened = 1;
    s4_new(1);
    m8_hook_board_show(bv);
    CHECK(!t->from_board && !t->opened && t->page == 0 && t->serial == host_serial);
    for (int i = 0; i < 10 && t->probe; i++) { tick_ms += 250; run_timer(t->probe); }
    CHECK(!t->probe && !t->msg_ms && live_timers == timers0);
  }
  /* Beyond kind 5 (the dial) draws both arrow heads, and a step past either end enters
   * a brightness stop. */
  {
    s4_new(2);
    run_timer(t->timer);
    CHECK(s4_landed() && s4_heads() == 2);
    go_page(bv, 3);
    CHECK(s4_heads() == 2);
    tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->page == 3 && t->edge == TB_EDGE_RIGHT && t->probe);
    CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->edge);
    go_page(bv, -2);
    tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_PREV) && t->page == -2 && t->edge == TB_EDGE_LEFT && t->probe);
    CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->edge);
    for (int i = 0; i < 16 && t->probe; i++) { tick_ms += 250; run_timer(t->probe); }
    s4_new(1); run_timer(t->timer);
    CHECK(s4_heads() == 2);
  }
  /* tb_main_lines draws from the record it is given: the to-do item off and an XL clock give one row and no to-do. */
  {
    TBData *dd = data_load();
    TBCtx cx;
    context(t, &cx);
    bool unt = false;
    uint32_t two = tb_main_lines(NULL, s4_rec[1], dd, &cx, &unt), one = tb_main_lines(NULL, s4_rec[3], dd, &cx, &unt);
    CHECK(two != one);
    stream_free(dd);
    s4_new(3);
    run_timer(t->timer);
    CHECK(s4_landed() && label_at("14:30", 40, 62, TIO_LENS_MID) && label_at("Design review", 112, 62, TIO_LENS_HIGH));
    CHECK(!find_text(view(), "Prepare slides for Monday's review") && kid(t->dyn + 4)->text[0] == 0 && kid(t->dyn + 5)->text[0] == 0);
    CHECK(!kid(t->dyn)->alive || native_has_flag(kid(t->dyn), TIO_STOCK_OBJ_FLAG_HIDDEN));   /* the to-do square not shown */
  }
  /* strip_get checks the built-in record (pointer or bytes) with TB_CHECK_BUILTIN, and a stored record not again. */
  {
    static uint8_t copy[TB_REC_MAX];
    memcpy(copy, def, dn);
    host_rec = copy; host_rec_len = dn;
    CHECK(strip_get() == copy);              /* the built-in bytes at another address: checked with the flag, passes */
    copy[TB_REC_MAIN_SOON] = 200;           /* a stored record that would fail: returned as it is (the store checked it) */
    CHECK(!is_builtin(copy, dn) && strip_get() == copy);
    host_rec = NULL;
    CHECK(strip_get() == def);
  }
  /* A sync that cannot rebuild (the view dying) keeps the old serial, so the next reader builds. */
  {
    go_page(bv, -1);
    uint32_t old = t->serial;
    Obj *r0 = t->root;
    s4_new(0);
    ((uint8_t *)bv)[TB_STOCK_BOARD_DEAD] = 1;
    CHECK(record_sync(bv, t, "test", true) && t->serial == old && t->root == r0 && t->page == 0);
    ((uint8_t *)bv)[TB_STOCK_BOARD_DEAD] = 0;
    run_timer(t->timer);
    CHECK(s4_landed() && t->root != r0 && s4_marks() == 3);
  }
  /* 20 record changes on every page with the heap, timers and fonts flat. */
  for (int i = 0; i < 20; i++) {
    go_page(bv, i % 2 ? 1 : -1);
    s4_new(i % 3 == 0 ? -1 : i % 3 == 1 ? 1 : 0);
    if (i % 4 == 0) run_timer(t->timer); else if (i % 4 == 1) CHECK(board_key_event(bv, TB_KEY_NEXT));
    else if (i % 4 == 2) m8_hook_board_show(bv); else { uint8_t rec[12]; (void)m8_hook_board_apply(rec, vm, 0, 0, 2); }
    CHECK(s4_landed() && heap_blocks == blocks && live_timers == timers0 && live_fonts == fonts_main);
  }
  /* Back to the built-in record, Left 1, as the first tests continue. */
  s4_new(-1);
  m8_hook_board_show(bv);
  go_page(bv, -1);
  CHECK(t->page == -1 && t->sel_level == 0 && heap_blocks == blocks && live_timers == timers0 && live_fonts == fonts);
}

#include "board_v2_test_4b.inc"   /* stage 4b */
#include "board_v2_test_4c.inc"   /* stage 4c */
#include "board_v2_test_4m.inc"   /* stage 4b and 4c together */
#include "board_v2_test_tmg23.inc"   /* TMG23: the failure events 161 to 166, once per boot */
#include "board_v2_test_tmg24.inc"   /* TMG24: the day marker before a tomorrow event's title */
#include "board_v2_test_knob.inc"    /* fast knob turns in a long selection and in the schedule list */
#include "board_v2_test_fonts.inc"   /* the module's fonts go in after the page was drawn */
#include "board_v2_test_render.inc"  /* --render-record: the pages of a given record as pictures */

/* ---- stage 3b, in the TB_TEST_CLOCKS builds ---- */
/* The ink of one clock (its objects alone) as x0, y0, x1, y1 (inclusive); false when nothing is lit. */
static bool clock_ink(const TBClockObj *o, int *x0, int *y0, int *x1, int *y1) {
  memset(frame, 0, sizeof frame);
  for (unsigned j = 0; j < o->n; j++) draw_obj(o->obj[j], view()->x, view()->y);
  ink_box(x0, y0, x1, y1);
  return *x1 >= 0;
}
/* Every clock of the page: its kind, objects, level, place and text. r: the blocks' rectangles in clock order (Main: NULL). */
static void clocks_check(const TBRect *rects, unsigned n, const TBClockPick *want, const char *hhmm, const char *name) {
  CHECK(t->clocks && t->clocks->n == n);
  if (!t->clocks) return;
  for (unsigned i = 0; i < t->clocks->n && i < n; i++) {
    const TBClockObj *o = &t->clocks->clk[i];
    TBClockPick p = {o->style, o->size};
    bool ok = o->style == want[i].style && o->size == want[i].size;
    if (!ok) printf("  %s clock %u: style %u size %u, want %u %u\n", name, i, o->style, o->size, want[i].style, want[i].size);
    CHECK(ok);
    uint32_t color = tb_clock_level(p) == TB_CLOCK_LEVEL_FULL ? TIO_LENS_FULL : TIO_LENS_HIGH;
    if (o->style == TB_STYLE_ANALOGUE) {
      Obj *c = o->obj[0];
      CHECK(o->n == 1 && c && c->kind == K_CANVAS && c->buf == o->buf && c->cw == tb_analog_px(o->size) && c->inval > 0);
      CHECK(o->gray == (uint8_t)(color >> 8) && o->stride == stride_of((uint32_t)c->cw));
    } else if (o->style == TB_STYLE_HOLLOW) {
      /* Item 4: nine labels on one spot, eight at the level shifted by the outline width, the black one last. */
      int ow = tb_hollow_width(o->size);
      Obj *b = o->obj[TB_HOLLOW_COPIES - 1];
      CHECK(o->n == TB_HOLLOW_COPIES && b && b->color == 0x000000u);
      int last = -1, black = -1;
      for (uint16_t k = 0; k < view()->n; k++) {
        for (unsigned j = 0; j < o->n; j++) if (view()->kids[k] == o->obj[j]) last = k;
        if (view()->kids[k] == b) black = k;
      }
      CHECK(black == last && black >= 0);
      for (unsigned j = 0; j + 1 < o->n; j++) {
        Obj *l = o->obj[j];
        int dx, dy;
        tb_hollow_shift(j, ow, &dx, &dy);
        CHECK(l->color == color && l->x - b->x == dx && l->y - b->y == dy && l->font == b->font && !strcmp(l->text, hhmm));
      }
    } else {
      Obj *l = o->obj[0];
      CHECK(o->n == 1 && l && l->kind == K_LABEL && l->color == color && !strcmp(l->text, hhmm));
      bool table = o->style == TB_STYLE_PIXEL || o->style == TB_STYLE_SEGMENT || o->style == TB_STYLE_DOTS;
      CHECK(table == (o->own != 0));
      if (table) CHECK(l->font == t->clocks->font[table_id(p)]);
    }
    /* The place: inside its rectangle (blocks), or centred on x 270 with the lowest ink at y 204 (Main). The ink is the
     * time drawn; bx0..bx1 (exclusive) is the box over every digit at each place, the clock's widest time, which placement
     * centres: for a label the font's measured box around the unshifted label, plus the outline (hollow); for a face its
     * ink. */
    int x0, y0, x1, y1, bx0, bx1;
    CHECK(clock_ink(o, &x0, &y0, &x1, &y1));
    if (o->style == TB_STYLE_ANALOGUE) { bx0 = x0; bx1 = x1 + 1; }
    else {
      const Obj *l = o->obj[o->n - 1u];
      TBInk box, sample;
      int grow = o->style == TB_STYLE_HOLLOW ? tb_hollow_width(o->size) : 0;
      CHECK(measure(t->clocks, l->font, &box, &sample));
      bx0 = view()->x + l->x + box.x0 - grow;
      bx1 = view()->x + l->x + box.x1 + grow;
      CHECK(bx0 <= x0 && x1 < bx1);
    }
    if (rects) {
      /* Nothing outside the rectangle, for this time or the widest one (no ink in the 12 px gutter). */
      const TBRect *r = &rects[i];
      bool in = x0 >= r->x && y0 >= r->y && x1 < r->x + r->w && y1 < r->y + r->h && bx0 >= r->x && bx1 <= r->x + r->w;
      if (!in) printf("  %s clock %u ink (%d, %d)-(%d, %d), box x %d..%d, outside (%d, %d, %d, %d)\n", name, i, x0, y0, x1, y1,
                      bx0, bx1, r->x, r->y, r->w, r->h);
      CHECK(in);
    } else {
      /* The box centred on x 270 to the pixel (rounding), the lowest ink on row 203. */
      bool at = y1 == TB_MAIN_CLOCK_BOTTOM - 1 && abs(bx0 + bx1 - 2 * TB_MAIN_CLOCK_CX) <= 1;
      if (!at) printf("  %s Main clock ink (%d, %d)-(%d, %d), box x %d..%d\n", name, x0, y0, x1, y1, bx0, bx1);
      CHECK(at);
    }
  }
}
/* Main: no label of the page but the clock's own has ink that meets the clock's ink box (row B's descenders over an analogue
 * ring, for one). */
static bool clock_clear_of_text(const TBClockObj *o) {
  int cx0, cy0, cx1, cy1;
  if (!clock_ink(o, &cx0, &cy0, &cx1, &cy1)) return false;
  bool clear = true;
  for (uint16_t k = 0; k < view()->n; k++) {
    Obj *l = view()->kids[k];
    bool mine = false;
    for (unsigned j = 0; j < o->n; j++) mine |= l == o->obj[j];
    if (mine || l->kind != K_LABEL || !l->text[0]) continue;
    int x0, y0, x1, y1;
    memset(frame, 0, sizeof frame);
    draw_obj(l, view()->x, view()->y);
    ink_box(&x0, &y0, &x1, &y1);
    if (x1 < 0 || x0 > cx1 || cx0 > x1 || y0 > cy1 || cy0 > y1) continue;
    printf("  label \"%s\" ink (%d, %d)-(%d, %d) meets the clock's (%d, %d)-(%d, %d)\n", l->text, x0, y0, x1, y1, cx0, cy0, cx1, cy1);
    clear = false;
  }
  return clear;
}
/* The clock blocks of side page pos: rectangles and what each draws (tb_clock_fit; the stand-ins' measured "13:47" agrees). */
static unsigned page_clocks(const uint8_t *strip, int pos, TBRect *r, TBClockPick *want) {
  TBPage pg;
  unsigned n = 0;
  if (!tb_strip_side(strip, pos, &pg)) return 0;
  for (unsigned i = 0; i < pg.n; i++) {
    TBBlock b = tb_block(&pg, i);
    if (b.type != TB_BLK_CLOCK || !tb_span(pg.grid, b.row, b.col, b.rows, b.cols, &r[n])) continue;
    want[n] = tb_clock_fit(tb_clock_block_style(b.arg, strip[TB_REC_MAIN_CLOCK]), r[n].w, r[n].h);
    if (want[n].style == TB_STYLE_THIN && light_mode != 1) want[n].style = TB_STYLE_SOLID;   /* item 5 */
    n++;
  }
  return n;
}
static int clocks_main(const char *dir) {
  memcpy(&font24[0], &tft_lat24_font, sizeof font24[0]);
  size_t n;
  const uint8_t *strip = tb_strip_default(&n);
  CHECK(tb_strip_check(strip, n));
  uint8_t *bv = port_allocate_board();
  CHECK(m8_hook_board_ctor(bv, 0, 0, 0, 0) == bv);
  t = tb_tail(bv);
  Obj *page = new_obj(NULL, K_BOX);
  root = new_obj(page, K_BOX);
  set_root(bv, root); set_board_byte(bv, TB_STOCK_BOARD_DEAD, 0);
  _Alignas(8) uint8_t vmbuf[BV2_VM_BYTES]; memset(vmbuf, 0, sizeof vmbuf);
  uint8_t *vm = vmbuf + 4;
  void *bvp = bv; memcpy(vm + TB_STOCK_MANAGER_BOARD, &bvp, sizeof bvp);
  s2_vm = vm;
  now_value = local(2026, 12, 4, 13, 47) + 5;
  sample_data(false, true);
  light_mode = 1;

  /* Item 7: Main from the record. */
  m8_hook_board_show(bv);
  TBClockPick mp = tb_clock_main_pick(strip);
  CHECK(t->root && t->page == 0 && t->clocks && t->clocks->n == 1);
  clocks_check(NULL, 1, &mp, "13:47", "main");
  if (mp.size == TB_SIZE_XL) {
    /* XL: one row. Row A holds the next event (the higher-priority line), row B is drawn empty. */
    CHECK(label_at("14:30", 40, 62, TIO_LENS_MID) && label_at("Design review", 112, 62, TIO_LENS_HIGH));
    CHECK(!find_text(view(), "Prepare slides for Monday's review") && (kid(t->dyn + 3)->flags & TIO_STOCK_OBJ_FLAG_HIDDEN) &&
          kid(t->dyn + 4)->text[0] == 0 && kid(t->dyn + 5)->text[0] == 0);
  } else {
    CHECK(label_at("Prepare slides for Monday's review", 60, 62, TIO_LENS_HIGH) && label_at("Design review", 112, 100, TIO_LENS_HIGH));
  }
  CHECK(t->clock == t->clocks->clk[0].obj[t->clocks->clk[0].n - 1]);
  CHECK(clock_clear_of_text(&t->clocks->clk[0]));
  double worst = 0;
  char worst_name[64] = "";
  {
    double pk = render(view(), dir, TB_TEST_CLOCKS == 1 ? "c1-main" : "c2-main");
    if (pk > worst) { worst = pk; snprintf(worst_name, sizeof worst_name, "main"); }
  }

  /* Every page, two rounds: the clocks, item 8 (brightness), the minute (item 9), then the heap after each round. */
  int lo = -(int)strip[TB_REC_NLEFT], hi = strip[TB_REC_NRIGHT];
  int fonts_round[2] = {0, 0}, lv_round[2] = {0, 0}, heap_round[2] = {0, 0}, timers_round[2] = {0, 0};
  for (int round = 0; round < 2; round++) {
    for (int pos = lo; pos <= hi; pos++) {
      if (pos == 0) continue;
      go_page(bv, pos);
      TBRect r[TB_REC_BLOCKS_MAX];
      TBClockPick want[TB_REC_BLOCKS_MAX];
      unsigned nc = page_clocks(strip, pos, r, want);
      char name[64];
      snprintf(name, sizeof name, "c%d-p%+d", TB_TEST_CLOCKS, pos);
      clocks_check(r, nc, want, now_value / 60 % 60 == 47 ? "13:47" : "13:48", name);
      if (round == 0) {
        double pk = render(view(), dir, name);
        if (pk > worst) { worst = pk; snprintf(worst_name, sizeof worst_name, "%s", name); }
        /* The minute: every clock's text or face, no new object, no heap. */
        int objs = npool, heap = heap_blocks, lv = live_lv, inv = invalidations, made = fonts_made;
        now_value += 60;
        run_timer(t->timer);
        clocks_check(r, nc, want, "13:48", name);
        CHECK(npool == objs && heap_blocks == heap && live_lv == lv && fonts_made == made);
        unsigned faces = 0;
        for (unsigned i = 0; i < t->clocks->n; i++) faces += t->clocks->clk[i].buf != NULL;
        CHECK(invalidations == inv + (int)faces);
        /* An applyDashboardUpdate on a page of clocks only changes nothing (no rebuild). */
        uint8_t rec[12];
        void *before = t->root;
        CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && t->root == before && npool == objs);
        now_value -= 60;
        run_timer(t->timer);
      }
    }
    go_page(bv, 0);
    go_page(bv, lo);
    fonts_round[round] = live_fonts; lv_round[round] = live_lv; heap_round[round] = heap_blocks; timers_round[round] = live_timers;
  }
  /* B7: the second round adds nothing. */
  CHECK(fonts_round[1] == fonts_round[0] && lv_round[1] == lv_round[0] && heap_round[1] == heap_round[0] && timers_round[1] == 1);
  printf("stage 3b TB_TEST_CLOCKS=%d: after round 1 fonts %d, LVGL blocks %d, heap blocks %d; after round 2 the same: %s\n",
         TB_TEST_CLOCKS, fonts_round[0], lv_round[0], heap_round[0], fonts_round[1] == fonts_round[0] && heap_round[1] == heap_round[0] ? "yes" : "NO");

  /* Item 5: thin with the light weight missing (stock returns the regular font of the size, or its built-in font): solid. */
  int thin_pos = TB_TEST_CLOCKS == 1 ? 1 : -2;   /* Right 1: solid, thin (XL); Left 2: thin, segment (L) */
  for (int mode = 0; mode < 3; mode++) {
    light_mode = mode;
    go_page(bv, thin_pos);
    m8_hook_board_show(bv);
    TBRect r[TB_REC_BLOCKS_MAX];
    TBClockPick want[TB_REC_BLOCKS_MAX];
    unsigned nc = page_clocks(strip, thin_pos, r, want);
    clocks_check(r, nc, want, "13:47", "thin");
    unsigned ti = TB_TEST_CLOCKS == 1 ? 1u : 0u;
    Obj *l = t->clocks->clk[ti].obj[0];
    int i = t->clocks->clk[ti].size - TB_SIZE_M;
    CHECK(l->font == (mode == 1 ? vec_light[i] : vec_reg[i]) && t->clocks->clk[ti].style == (mode == 1 ? TB_STYLE_THIN : TB_STYLE_SOLID));
  }
  light_mode = 1;
  /* The measured step down: a solid stand-in wider than the design's (the pixel tables as the regular font) does not fit
   * its block at the design's size and is drawn one size smaller. */
  {
    int pos = 1;   /* test 1 Right 1: solid in 224 x 156 (XL by design, 232 wide measured); test 2 Right 1: solid M */
    wide_standin = 1;
    go_page(bv, pos);
    m8_hook_board_show(bv);
    const TBClockObj *o = &t->clocks->clk[0];
    Obj *l = o->obj[0];
    if (TB_TEST_CLOCKS == 1) CHECK(o->style == TB_STYLE_SOLID && o->size == TB_SIZE_L && l->font == vec_wide[1]);
    else CHECK(o->style == TB_STYLE_SOLID && o->size == TB_SIZE_M && l->font == vec_wide[0]);   /* 144 x 56: 116 x 32 fits */
    wide_standin = 0;
    m8_hook_board_show(bv);
  }
  /* Fallbacks: no vector font at all -> pixel digits of the size; no canvas or no heap for the face -> pixel digits. */
  {
    vector_missing = 1;
    go_page(bv, 1);
    m8_hook_board_show(bv);
    for (unsigned i = 0; i < t->clocks->n; i++)
      if (t->clocks->clk[i].style != TB_STYLE_ANALOGUE) CHECK(!tb_clock_vector(t->clocks->clk[i].style));
    vector_missing = 0;
    int pos = TB_TEST_CLOCKS == 1 ? 3 : 2;   /* the analogue face: test 1 Right 3 (XL), test 2 Right 2 (L) */
    go_page(bv, pos);
    for (int f = 0; f < 2; f++) {
      if (f) fail_heap = 1; else fail_canvas = 1;
      int heap = heap_blocks;
      m8_hook_board_show(bv);
      const TBClockObj *o = &t->clocks->clk[0];
      CHECK(o->style == TB_STYLE_PIXEL && o->n == 1 && !o->buf && heap_blocks <= heap);
      fail_heap = fail_canvas = 0;
    }
    m8_hook_board_show(bv);
    CHECK(t->clocks->clk[0].style == TB_STYLE_ANALOGUE);
  }
  /* The stock 24 px font missing when a root with table fonts dies: the list and fonts are kept (no label left on a freed
   * font), then freed by the next clock. */
  {
    go_page(bv, lo);
    int made = live_fonts;
    CHECK(made > 0);
    fail_font24 = 1;
    host_logged = 0; int k165 = trace165;
    m8_hook_board_show(bv);   /* rebuilds: the old root dies with no 24 px font */
    CHECK(trace165 == k165 + 1);
    fail_font24 = 0;
    m8_hook_board_show(bv);
    CHECK(live_fonts == made && t->clocks && !t->clocks->orphan);
  }
  /* The LVGL heap out for the list: Main draws the fallback clock; a block draws nothing and the page is partial. */
  {
    go_page(bv, 0);
    fail_lv = 1;
    m8_hook_board_show(bv);
    Obj *c = t->clock;
    CHECK(c && c->font == &font48 && t->fallback_clock && !t->clocks);
    go_page(bv, 1);
    CHECK(t->dyn == TB_DYN_PARTIAL && !t->clocks);
    fail_lv = 0;
    m8_hook_board_show(bv);
    CHECK(t->dyn != TB_DYN_PARTIAL && t->clocks);
  }
  /* Main with an analogue face (record copies with Main's clock bytes changed): one text row at L and at XL (the 84 px face
   * would reach into row B's text), row A holding the next event, the face's lowest ink on row 203 and clear of every
   * label; Main's t->clock is NULL (a face has no label) and the minute redraws the face. */
  {
    static uint8_t rec[TB_REC_MAX];
    size_t rn;
    const uint8_t *def = tb_strip_default(&rn);
    memcpy(rec, def, rn);
    go_page(bv, 0);
    for (unsigned size = TB_SIZE_L; size <= TB_SIZE_XL; size++) {
      rec[TB_REC_MAIN_CLOCK] = TB_STYLE_ANALOGUE;
      rec[TB_REC_MAIN_CLOCK_SIZE] = (uint8_t)size;
      uint16_t crc = tb_crc16(rec, rn - TB_REC_CRC);
      rec[rn - 2] = (uint8_t)crc; rec[rn - 1] = (uint8_t)(crc >> 8);
      CHECK(tb_strip_check(rec, rn) && tb_clock_main_one_row(rec));
      host_rec = rec; host_rec_len = rn;
      m8_hook_board_show(bv);
      TBClockPick ap = {TB_STYLE_ANALOGUE, (uint8_t)size};
      CHECK(t->page == 0 && t->clocks && t->clocks->n == 1 && !t->clock && !t->fallback_clock);
      clocks_check(NULL, 1, &ap, "13:47", size == TB_SIZE_L ? "main analogue L" : "main analogue XL");
      CHECK(label_at("14:30", 40, 62, TIO_LENS_MID) && label_at("Design review", 112, 62, TIO_LENS_HIGH));
      CHECK(!find_text(view(), "Prepare slides for Monday's review") && kid(t->dyn + 4)->text[0] == 0 && kid(t->dyn + 5)->text[0] == 0);
      CHECK(clock_clear_of_text(&t->clocks->clk[0]));
      char name[64];
      snprintf(name, sizeof name, "c%d-main-analogue-%s", TB_TEST_CLOCKS, size == TB_SIZE_L ? "L" : "XL");
      double pk = render(view(), dir, name);
      if (pk > worst) { worst = pk; snprintf(worst_name, sizeof worst_name, "%s", name); }
      int objs = npool, inv = invalidations;
      now_value += 60;
      run_timer(t->timer);
      CHECK(npool == objs && invalidations == inv + 1);
      now_value -= 60;
      run_timer(t->timer);
    }
    /* The rows read the checked record, as the clock does: the analogue XL record drops row B (a different row signature
     * from a pixel L record's two rows); the analogue record with a broken CRC is read as no record (pixel L, two rows). */
    TBData *dd = data_load();
    TBCtx cx;
    CHECK(dd != NULL);
    context(t, &cx);
    uint32_t s_one = tb_main_lines(NULL, strip_get(), dd, &cx, NULL), s_two, s_bad;
    rec[TB_REC_MAIN_CLOCK] = TB_STYLE_PIXEL;
    rec[TB_REC_MAIN_CLOCK_SIZE] = TB_SIZE_L;
    uint16_t crc = tb_crc16(rec, rn - TB_REC_CRC);
    rec[rn - 2] = (uint8_t)crc; rec[rn - 1] = (uint8_t)(crc >> 8);
    CHECK(tb_strip_check(rec, rn));
    s_two = tb_main_lines(NULL, strip_get(), dd, &cx, NULL);
    rec[TB_REC_MAIN_CLOCK] = TB_STYLE_ANALOGUE;
    rec[TB_REC_MAIN_CLOCK_SIZE] = TB_SIZE_XL;
    CHECK(!tb_strip_check(rec, rn));   /* the CRC is the pixel L record's */
    s_bad = tb_main_lines(NULL, tb_strip_check(rec, rn) ? rec : NULL, dd, &cx, NULL);
    CHECK(s_one != s_two && s_bad == s_two);
    stream_free(dd);
    host_rec = NULL;
    m8_hook_board_show(bv);
    CHECK(t->clocks && t->clocks->n == 1 && t->clocks->clk[0].style == tb_clock_main_pick(def).style);
  }
  /* The stock root dies: every clock object, font, canvas buffer and the list die with it. */
  del_obj(root);
  CHECK(t->root == NULL && t->clocks == NULL && live_fonts == 0 && live_lv == 0 && heap_blocks == 0 && live_timers == 0);
  CHECK(live_icon24 == 0);
  free(bv);
  for (int i = 0; i < 3; i++) { free(vec_reg[i]); free(vec_light[i]); free(vec_wide[i]); }
  printf("stage 3b brightness (stand-in vector fonts): highest peak %.3f (%s), limit %.2f\n", worst, worst_name, LB_PEAK_MAX);
  if (worst > LB_PEAK_MAX) { printf("FAIL: brightness over the limit\n"); fails++; }
  checks++;
  printf(fails ? "FAILED %d of %d checks\n" : "board_v2_test: all %2$d checks passed\n", fails, checks);
  return fails != 0;
}

int main(int argc, char **argv) {
  const char *dir = argc > 1 ? argv[1] : NULL;
  memcpy(&font24[0], &tft_lat24_font, sizeof font24[0]);
  memcpy(&font24[1], &tft_cjk24_font, sizeof font24[1]);
  font24[0].fallback = &font24[1];
  memset(&font48, 0, sizeof font48);
  font48.line_height = 56;
  if (argc > 1 && !strcmp(argv[1], "--render-record")) {
    if (argc != 5) { fprintf(stderr, "usage: board_v2_test --render-record REC.bin|builtin FACTS.txt OUTDIR\n"); return 2; }
    return render_record(argv[2], argv[3], argv[4]);
  }
  tile_names();
  readers();
  if (TB_TEST_CLOCKS) return clocks_main(dir);   /* the clock test strips (the default strip's tests need it) */

  /* Allocation and constructor check: 0x320 bytes; an overrunning constructor leaves the board unarmed (plain stock). */
  /* The host is 64-bit, so this only checks the names; the tail size proof is board.h's _Static_assert in the 32-bit build. */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
  /* 1.0.7.22: the stock BoardView is 0x2c8 bytes (the allocation edit's stock size), so the same 112-byte tail makes 0x338. */
  CHECK(TB_ALLOC_BYTES == 0x338u && TB_TAIL_BYTES == 112u && TB_ALLOC_BYTES == TB_STOCK_BOARD_BYTES + TB_TAIL_BYTES);
#else
  CHECK(TB_ALLOC_BYTES == 0x330u && TB_TAIL_BYTES == 112u);
#endif
  ctor_bytes = TB_STOCK_BOARD_BYTES + 4;
  uint8_t *bad = port_allocate_board();
  CHECK(bad && last_new == TB_TAIL_END);
  CHECK(m8_hook_board_ctor(bad, 1, 2, 3, 4) == bad && !tb_tail(bad));
  Obj *bad_root = new_obj(NULL, K_BOX); set_root(bad, bad_root);
  int objects = npool;
  m8_hook_board_show(bad); CHECK(show_calls == 1 && npool == objects && live_timers == 0);
  free(bad);
  ctor_bytes = TB_STOCK_BOARD_BYTES;

  int logs0 = logs;
  uint8_t *bv = port_allocate_board();
  CHECK(m8_hook_board_ctor(bv, 11, 22, 33, 44) == bv);
  CHECK(ctor_args[0] == 11 && ctor_args[1] == 22 && ctor_args[2] == 33 && ctor_args[3] == 44);
  t = tb_tail(bv);
#if TIO_EMU_ONLY || TB_TRACE
  CHECK(t && t->root == NULL && t->timer == NULL && t->page == 0 && t->level == -1 && logs > logs0);
#else
  /* A device tree (TMG23): the armed constructor logs nothing (no notice, event 160 is a trace line). */
  CHECK(t && t->root == NULL && t->timer == NULL && t->page == 0 && t->level == -1 && logs == logs0);
#endif
  Obj *page = new_obj(NULL, K_BOX);
  root = new_obj(page, K_BOX);
  Obj *stack = new_obj(root, K_BOX), *indicator = new_obj(root, K_BOX);
  root->flags = TIO_STOCK_OBJ_FLAG_HIDDEN;
  indicator->flags = TIO_STOCK_OBJ_FLAG_HIDDEN;
  set_root(bv, root); set_board_byte(bv, TB_STOCK_BOARD_DEAD, 0);
  _Alignas(8) uint8_t vmbuf[BV2_VM_BYTES]; memset(vmbuf, 0, sizeof vmbuf);
  uint8_t *vm = vmbuf + 4;
  void *bvp = bv; memcpy(vm + TB_STOCK_MANAGER_BOARD, &bvp, sizeof bvp);

  /* applyDashboardUpdate before the first show: stock runs, the record is stock's, no view, no heap kept. */
  uint8_t rec[12], want[12];
  now_value = local(2026, 12, 4, 13, 47) + 5;
  sample_data(false, true);
  objects = npool;
  CHECK(m8_hook_board_apply(rec, vm, 1, 0x7d, 0xff) == rec && rec[0] == 1 && npool == objects && t->root == NULL);
  CHECK(heap_blocks == 0);

  /* ---- Main, English ---- */
  m8_hook_board_show(bv);
  CHECK(t->root && t->parent == root && root->kids[root->n - 1] == t->root && live_timers == 1);
  CHECK((stack->flags & TIO_STOCK_OBJ_FLAG_HIDDEN) && stack->adds == 1 && indicator->adds == 0);
  CHECK(timer_of(t->timer)->period == (TB_SCREEN_OFF_FAST ? 250u : 1000u) && heap_blocks == 1 && t->data && t->lang == TLG_EN);
  /* Six marks (Left 2, Left 1, Main, Right 1 to 3), centred on x 270. */
  CHECK(box_at(kid(0), 234, 30, 4, 4, TIO_LENS_TRACK) && box_at(kid(1), 246, 30, 4, 4, TIO_LENS_TRACK) &&
        box_at(kid(2), 258, 30, 12, 4, TIO_LENS_HIGH) && box_at(kid(3), 278, 30, 4, 4, TIO_LENS_TRACK) &&
        box_at(kid(4), 290, 30, 4, 4, TIO_LENS_TRACK) && box_at(kid(5), 302, 30, 4, 4, TIO_LENS_TRACK));
  CHECK(label_at("Fri 4 Dec", 40, 18, TIO_LENS_MID));
  CHECK(label_at(TB_ICON_BATT_3_U8, 436, 20, TIO_LENS_MID) && label_at("80%", 464, 18, TIO_LENS_MID));
  CHECK(label_at("Prepare slides for Monday's review", 60, 62, TIO_LENS_HIGH));
  CHECK(box_at(kid(t->dyn), 44, 74, 4, 4, TIO_LENS_MID));
  CHECK(label_at("14:30", 40, 100, TIO_LENS_MID) && label_at("Design review", 112, 100, TIO_LENS_HIGH));
  Obj *clk = find_text(view(), "13:47");
  CHECK(clk && clk == t->clock && clk->x == 183 && clk->y == 144 && clk->w == 180 && clk->h == 72 && clk->color == TIO_LENS_HIGH);
  CHECK(clk && clk->font && clk->font->line_height == 72 && t->clocks && t->clocks->font[TFT_DIGITS_PX6] == clk->font && t->font_used && live_fonts == 1);
  CHECK(view()->n == 18);   /* 6 pager marks, 2 arrow heads, date, chip icon and value, 2 x 3 line objects, clock */
  double peak[6];
  peak[0] = render(view(), dir, "main-en");
  {
    /* The clock's digit ink lands at (183, 156), 174 x 48: render the clock label alone. */
    memset(frame, 0, sizeof frame);
    draw_label(clk, 0, 0);
    int x0, y0, x1, y1;
    ink_box(&x0, &y0, &x1, &y1);
    printf("clock ink (%d, %d) to (%d, %d)\n", x0, y0, x1, y1);
    CHECK(x0 == 183 && y0 == 156 && x1 - x0 + 1 == 174 && y1 - y0 + 1 == 48);
  }

  /* The tick: nothing changes within the minute; at the minute only the clock text changes. */
  int s0 = sets_total(view());
  objects = npool;
  int snaps = snapshot_calls;
  now_value += 20; run_timer(t->timer);
  CHECK(sets_total(view()) == s0 && npool == objects);
  now_value = local(2026, 12, 4, 13, 48); run_timer(t->timer);
  CHECK(find_text(view(), "13:48") == clk && sets_total(view()) == s0 + 1 && npool == objects && snapshot_calls == snaps);
  /* The chip: a level change, the low level (high), charging, unknown. */
  batt_value = 79; run_timer(t->timer);
  CHECK(find_text(view(), "79%") && label_at(TB_ICON_BATT_3_U8, 436, 20, TIO_LENS_MID));
  batt_value = 20; run_timer(t->timer);
  CHECK(label_at("20%", 464, 18, TIO_LENS_HIGH) && label_at(TB_ICON_BATT_1_U8, 436, 20, TIO_LENS_HIGH));
  charging_value = true; run_timer(t->timer);
  CHECK(label_at(TB_ICON_BATT_CHARGE_U8, 436, 20, TIO_LENS_HIGH));
  charging_value = false; batt_value = -1; run_timer(t->timer);
  CHECK(label_at("--", 464, 18, TIO_LENS_MID) && label_at(TB_ICON_BATT_0_U8, 436, 20, TIO_LENS_MID));
  /* "100%" (four columns): the chip moves 12 px left and ends at the core edge x 500; back to three columns, back to x 436. */
  batt_value = 100; run_timer(t->timer);
  CHECK(label_at("100%", 452, 18, TIO_LENS_MID) && label_at(TB_ICON_BATT_4_U8, 424, 20, TIO_LENS_MID));
  batt_value = 5; run_timer(t->timer);
  CHECK(label_at("5%", 464, 18, TIO_LENS_HIGH) && label_at(TB_ICON_BATT_0_U8, 436, 20, TIO_LENS_HIGH));
  batt_value = 80; run_timer(t->timer);
  CHECK(label_at("80%", 464, 18, TIO_LENS_MID) && label_at(TB_ICON_BATT_3_U8, 436, 20, TIO_LENS_MID));
  s0 = sets_total(view());
  /* The next event ends: at the next minute the lines move on (from the copy, not the snapshot). */
  now_value = local(2026, 12, 4, 15, 31); run_timer(t->timer);
  CHECK(label_at("16:00", 40, 100, TIO_LENS_MID) && label_at("Dentist", 112, 100, TIO_LENS_HIGH) && snapshot_calls == snaps);
  CHECK(npool == objects);
  /* A new day: the date changes; every event has ended, so the to-do takes row B and row A is empty. */
  now_value = local(2026, 12, 5, 0, 1); run_timer(t->timer);
  CHECK(label_at("Sat 5 Dec", 40, 18, TIO_LENS_MID) && label_at("00:01", 183, 144, TIO_LENS_HIGH));
  CHECK(label_at("Prepare slides for Monday's review", 60, 100, TIO_LENS_HIGH) && box_at(kid(t->dyn + 3), 44, 112, 4, 4, TIO_LENS_MID));
  CHECK((kid(t->dyn)->flags & TIO_STOCK_OBJ_FLAG_HIDDEN) && kid(t->dyn + 2)->text[0] == 0 && !find_text(view(), "14:30"));
  now_value = local(2026, 12, 4, 13, 47) + 5; run_timer(t->timer);

  /* ---- the wheel: Main, right, right (stays), left, left, left (stays), right ---- */
  FakeEvent e = key_event(vm, TB_KEY_NEXT);
  sample_data(false, false);
  tick_ms = 5000;
  void *old_root = t->root;
  CHECK(m8_hook_board_event(bv, &e) && t->page == 1 && t->root != old_root && !((Obj *)old_root)->alive && event_calls == 0);
  CHECK(live_timers == 1 && heap_blocks == 1);
  CHECK(live_fonts == 0 && t->clocks && !t->clocks->n && t->clocks->icon24 && live_lv == 1 && live_icon24 == 1);   /* the clock font died with Main's root, after leaving its label; TMG23: Right 1's list holds only its icon font */
  /* Right 1, English. */
  CHECK(box_at(kid(3), 278, 30, 4, 4, TIO_LENS_HIGH) && box_at(kid(2), 258, 30, 12, 4, TIO_LENS_TRACK));
  CHECK(label_at("Today", 40, 18, TIO_LENS_MID) && label_at("13:47", 440, 18, TIO_LENS_MID) && t->clock == find_text(view(), "13:47"));
  CHECK(label_at("To-do 4", 40, 60, TIO_LENS_MID) && label_at("Schedule 3", 276, 60, TIO_LENS_MID));
  CHECK(label_at("Prepare slides f" TB_ELLIPSIS, 56, 100, TIO_LENS_HIGH) && label_at("Pick up parcel", 56, 136, TIO_LENS_HIGH) &&
        label_at("Pay rent", 56, 172, TIO_LENS_HIGH) && !find_text(view(), "Call the bank"));
  /* 152 px for a schedule title: "Design review" (156) and "Dinner with Lin" (180) are cut to 11 letters and "…". */
  CHECK(label_at("14:30", 276, 100, TIO_LENS_MID) && label_at("Design revi" TB_ELLIPSIS, 348, 100, TIO_LENS_HIGH));
  CHECK(label_at("16:00", 276, 136, TIO_LENS_MID) && label_at("Dentist", 348, 136, TIO_LENS_HIGH));
  CHECK(label_at("19:00", 276, 172, TIO_LENS_MID) && label_at("Dinner with" TB_ELLIPSIS, 348, 172, TIO_LENS_HIGH));
  CHECK(box_at(kid(t->dyn + 1), 42, 112, 4, 4, TIO_LENS_MID));
  peak[1] = render(view(), dir, "r1-en");
  old_root = t->root;
  tick_ms += 50;   /* inside the 200 ms lock: consumed, no step */
  e = key_event(vm, TB_KEY_PREV);
  CHECK(m8_hook_board_event(bv, &e) && t->page == 1 && t->root == old_root);
  /* Right 1 is no longer the end; Right 3 is. */
  tick_ms += 1000;
  e = key_event(vm, TB_KEY_NEXT);
  CHECK(m8_hook_board_event(bv, &e) && t->page == 2);
  tick_ms += 1000;
  CHECK(m8_hook_board_event(bv, &e) && t->page == 3);
  tick_ms += 1000;
  old_root = t->root;
  /* Past the end, the right edge stop (brightness up); a step inward leaves it. */
  CHECK(m8_hook_board_event(bv, &e) && t->page == 3 && t->edge == TB_EDGE_RIGHT && t->root != old_root && event_calls == 0);
  e = key_event(vm, TB_KEY_PREV);
  tick_ms += 1000; CHECK(m8_hook_board_event(bv, &e) && t->page == 3 && !t->edge);
  for (int k = 0; k < 3; k++) { tick_ms += 1000; CHECK(m8_hook_board_event(bv, &e)); }
  CHECK(t->page == 0);
  tick_ms += 1000;
  CHECK(m8_hook_board_event(bv, &e) && t->page == -1);
  /* Left 1, English. */
  CHECK(box_at(kid(1), 246, 30, 4, 4, TIO_LENS_HIGH) && label_at("Tools", 40, 18, TIO_LENS_MID) && label_at("13:47", 440, 18, TIO_LENS_MID));
  {
    static const char *const names[8] = {"Recorder", "Captions", "Assist", "Prompter", "Focus", "Navigate", "Music", "Camera"};
    static const char *const icons[8] = {TB_ICON_MIC_U8, TB_ICON_CAPTIONS_U8, TB_ICON_ASSIST_U8, TB_ICON_PROMPTER_U8,
                                         TB_ICON_FOCUS_U8, TB_ICON_NAVIGATE_U8, TB_ICON_MUSIC_U8, TB_ICON_CAMERA_U8};
    for (int i = 0; i < 8; i++) {
      int x = 40 + 118 * (i % 4), y = 56 + 82 * (i / 4), w = tb_text_px(names[i]);
      CHECK(label_at(icons[i], x + 41, y + 7, TIO_LENS_MID));
      CHECK(label_at(names[i], x + (106 - w) / 2, y + 37, TIO_LENS_HIGH));
    }
  }
  CHECK(view()->n == 26);   /* 6 pager marks, 2 arrow heads, title, time, 8 x 2 tile labels */
  peak[2] = render(view(), dir, "l1-en");
  tick_ms += 1000;
  CHECK(m8_hook_board_event(bv, &e) && t->page == -2);   /* Left 2 */
  tick_ms += 1000;
  old_root = t->root;
  /* Past the end, the left edge stop (brightness down): the page stays, the view is rebuilt, the probe runs. */
  CHECK(m8_hook_board_event(bv, &e) && t->page == -2 && t->edge == TB_EDGE_LEFT && t->root != old_root && t->probe);
  e = key_event(vm, TB_KEY_NEXT);
  tick_ms += 1000;
  CHECK(m8_hook_board_event(bv, &e) && t->page == -2 && !t->edge);   /* inward: back to the page */
  tick_ms += 250; run_timer(t->probe); CHECK(!t->probe && live_timers == 1);
  tick_ms += 1000;
  CHECK(m8_hook_board_event(bv, &e) && t->page == -1);
  tick_ms += 1000;
  CHECK(m8_hook_board_event(bv, &e) && t->page == 0);
  /* Other keys and other event codes go to stock, with stock's answer. */
  e = key_event(vm, TIO_STOCK_KEY_CONFIRM); event_result = true;
  CHECK(m8_hook_board_event(bv, &e) && event_calls == 1);
  e.code = TIO_STOCK_EVENT_KEY + 1; e.key = TB_KEY_NEXT; event_result = false;
  CHECK(!m8_hook_board_event(bv, &e) && event_calls == 2 && t->page == 0);
  CHECK(!m8_hook_board_event(bv, NULL) && event_calls == 3);

  /* ---- applyDashboardUpdate ---- */
  /* Main, same data: cover only. A stock child made during the push is covered. */
  sample_data(false, true);
  tick_ms += 1000;
  e = key_event(vm, TB_KEY_NEXT); CHECK(m8_hook_board_event(bv, &e) && t->page == 1);
  tick_ms += 1000;
  e = key_event(vm, TB_KEY_PREV); CHECK(m8_hook_board_event(bv, &e) && t->page == 0);
  old_root = t->root;
  objects = npool;
  apply_new_child_parent = root;
  CHECK(m8_hook_board_apply(rec, vm, 0, 2, 4) == rec && rec[0] == 1 && t->root == old_root && npool == objects + 1);
  for (uint16_t i = 0; i < root->n; i++) if (root->kids[i] != t->root) CHECK((root->kids[i]->flags & TIO_STOCK_OBJ_FLAG_HIDDEN) != 0);
  CHECK(heap_blocks == 1);
  apply_ok = 0;
  stock_board_apply(want, vm, 1, 2, 4);
  CHECK(m8_hook_board_apply(rec, vm, 1, 2, 4) == rec && memcmp(rec, want, sizeof rec) == 0 && rec[0] == 0);
  apply_ok = 1;
  /* Main, new data: the two lines change in place, nothing is rebuilt. */
  {
    Ev one[1] = {{"Standup moved", local(2026, 12, 4, 15, 0), local(2026, 12, 4, 15, 15), 8 * 3600, 0}};
    static const char *const td[1] = {"Water the plants"};
    make_todos(1000, 4000, td, 1);
    make_events(1100, 8000, one, 1);
    objects = npool;
    CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && t->root == old_root && npool == objects);
    CHECK(label_at("Water the plants", 60, 62, TIO_LENS_HIGH) && label_at("15:00", 40, 100, TIO_LENS_MID) &&
          label_at("Standup moved", 112, 100, TIO_LENS_HIGH) && heap_blocks == 1);
    /* A "tomorrow" event is drawn with its title at mid, after the day marker (TMG24); its time column is unchanged. */
    one[0].local_start = local(2026, 12, 5, 9, 0); one[0].local_end = one[0].local_start + 600; one[0].tomorrow = 1;
    make_events(1100, 8000, one, 1);
    CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && t->root == old_root && label_at("tmrw Standup moved", 112, 100, TIO_LENS_MID) &&
          label_at("09:00", 40, 100, TIO_LENS_MID) && !find_text(view(), "Standup moved"));
    /* An all-day event: empty time column. */
    one[0].local_start = local(2026, 12, 4, 0, 0); one[0].local_end = local(2026, 12, 5, 0, 0); one[0].tomorrow = 0;
    make_events(1100, 8000, one, 1);
    CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && kid(t->dyn + 4)->text[0] == 0 && label_at("Standup moved", 112, 100, TIO_LENS_HIGH));
  }
  /* More than eight events, the first nine of them ended: Main's next event is found among all of
   * them, with its title, and the tick moves on to the following one without the snapshot. */
  {
    static const char *const names[12] = {"e0", "e1", "e2", "e3", "e4", "e5", "e6", "e7", "e8", "Late review", "Night call", "e11"};
    Ev many[12];
    for (int i = 0; i < 12; i++) {
      many[i].title = names[i];
      many[i].local_start = local(2026, 12, 4, 1 + i, 0);      /* 01:00 .. 12:00, 30 min each */
      many[i].local_end = many[i].local_start + 1800;
      many[i].offset = 8 * 3600;
      many[i].tomorrow = 0;
    }
    many[9].local_start = local(2026, 12, 4, 14, 0); many[9].local_end = local(2026, 12, 4, 14, 30);
    many[10].local_start = local(2026, 12, 4, 15, 0); many[10].local_end = local(2026, 12, 4, 15, 30);
    many[11].local_start = local(2026, 12, 4, 16, 0); many[11].local_end = local(2026, 12, 4, 16, 30);
    now_value = local(2026, 12, 4, 13, 40) + 5;   /* e0..e8 have ended (20 min before Late review, no countdown) */
    make_events(1100, 8000, many, 12);
    CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && t->data && t->data->schedN == 12);
    CHECK(label_at("14:00", 40, 100, TIO_LENS_MID) && label_at("Late review", 112, 100, TIO_LENS_HIGH));
    snaps = snapshot_calls;
    now_value = local(2026, 12, 4, 14, 31); run_timer(t->timer);
    CHECK(label_at("15:00", 40, 100, TIO_LENS_MID) && label_at("Night call", 112, 100, TIO_LENS_HIGH) && snapshot_calls == snaps);
    /* A change to the twelfth event's time alone is a data change. */
    many[11].local_start += 60;
    make_events(1100, 8000, many, 12);
    uint32_t sig = t->sig;
    CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && t->sig != sig);
    now_value = local(2026, 12, 4, 13, 47) + 5;
    run_timer(t->timer);
  }
  /* Review 2, finding 1: 14 events, so the copy titles the list's three and the eight next (e3..e10) and not e11..e13.
   * When e10 ends, the minute tick picks e11, whose title was not copied: row B is never a time without a title; the page
   * is built again from the snapshot (one read), which titles e11. No rebuild loop: the next ticks read nothing. */
  {
    static const char *const names[14] = {"e0", "e1", "e2", "e3", "e4", "e5", "e6", "e7", "e8", "e9", "e10", "Eleventh", "e12", "e13"};
    Ev many[14];
    for (int i = 0; i < 14; i++) {
      many[i].title = names[i];
      many[i].local_start = local(2026, 12, 4, 1 + i, 0);      /* 01:00 .. 14:00, 30 min each */
      many[i].local_end = many[i].local_start + 1800;
      many[i].offset = 8 * 3600;
      many[i].tomorrow = 0;
    }
    now_value = local(2026, 12, 4, 0, 30);
    make_events(1100, 8000, many, 14);
    CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && t->data && t->data->schedN == 14);
    CHECK(tb_event_titled(t->data, 10) && !tb_event_titled(t->data, 11) && !tb_event_titled(t->data, 13));
    CHECK(label_at("01:00", 40, 100, TIO_LENS_MID) && label_at("e0", 112, 100, TIO_LENS_HIGH));
    now_value = local(2026, 12, 4, 10, 45); run_timer(t->timer);           /* e10 (11:00) is next, titled */
    CHECK(label_at("11:00", 40, 100, TIO_LENS_MID) && label_at("e10", 112, 100, TIO_LENS_HIGH));
    void *before = t->root, *timer11 = t->timer;
    snaps = snapshot_calls;
    now_value = local(2026, 12, 4, 11, 31); run_timer(t->timer);           /* e11 next: untitled in the copy */
    CHECK(snapshot_calls == snaps + 1 && t->root != before && t->timer == timer11 && live_timers == 1);
    CHECK(label_at("12:00", 40, 100, TIO_LENS_MID) && label_at("Eleventh", 112, 100, TIO_LENS_HIGH) && tb_event_titled(t->data, 11));
    before = t->root;
    now_value += 20; run_timer(t->timer);                                   /* same minute */
    now_value += 60; run_timer(t->timer);                                   /* the next minute */
    CHECK(snapshot_calls == snaps + 1 && t->root == before && heap_blocks == 1);
    /* The rebuild cannot be made (the heap is out): the old copy stays, no snapshot is read, the lines change in place with
     * row A (the to-do) kept and row B empty, and the timer lives on. */
    now_value = local(2026, 12, 4, 0, 30);
    make_events(1100, 8000, many, 13);
    CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && !tb_event_titled(t->data, 11));
    fail_heap = 1;
    snaps = snapshot_calls;
    now_value = local(2026, 12, 4, 11, 31); run_timer(t->timer);
    CHECK(t->data != NULL && heap_blocks == 1 && snapshot_calls == snaps && live_timers == 1);
    CHECK(!find_text(view(), "12:00") && kid(t->dyn + 4)->text[0] == 0 && kid(t->dyn + 5)->text[0] == 0);
    CHECK(t->data->todoN > 0 && kid(t->dyn + 2)->text[0] != 0 && label_at(kid(t->dyn + 2)->text, 60, 62, TIO_LENS_HIGH) &&
          box_at(kid(t->dyn), 44, 74, 4, 4, TIO_LENS_MID));
    before = t->root;
    now_value += 60; run_timer(t->timer);
    CHECK(t->root == before && snapshot_calls == snaps && live_timers == 1 && kid(t->dyn + 2)->text[0] != 0);
    fail_heap = 0;
    /* Drawn directly: a copy whose next event has no title leaves row B empty and reports it. */
    TBData *hand = calloc(1, sizeof *hand);
    TBCtx cx = {TLG_EN, local(2026, 12, 4, 11, 31), {0}, 80, false, NULL, {0, 0, 0}, TB_SEL_COLUMN, false, 0, 0, false, false,
                TB_STYLE_PIXEL, NULL, 0, TB_MSEL_NONE, false, NULL, NULL};   /* layer, msel, more, rec, lay */
    hand->schedN = 1;
    hand->times[0].start = (uint32_t)(local(2026, 12, 4, 12, 0) - 8 * 3600); hand->times[0].end = hand->times[0].start + 1800;
    hand->times[0].offset = 8 * 3600;
    hand->title_of[0] = TB_NO_TITLE;
    bool untitled = false;
    Obj *scratch = new_obj(NULL, K_BOX);
    TBCur hc = scratch_cur(scratch);
    (void)tb_main_lines(&hc, strip_get(), hand, &cx, &untitled);
    CHECK(untitled && hc.ok && scratch->n == 6 && scratch->kids[4]->text[0] == 0 && scratch->kids[5]->text[0] == 0);
    hand->title_of[0] = 0; strcpy(hand->titles[0], "Lunch");
    untitled = true;
    (void)tb_main_lines(NULL, strip_get(), hand, &cx, &untitled);
    CHECK(!untitled);
    free(hand);
    m8_hook_board_show(bv);
    now_value = local(2026, 12, 4, 13, 47) + 5;
    run_timer(t->timer);
  }
  /* Right 1: same counts -> texts in place; a count change -> rebuilt. */
  sample_data(false, false);
  tick_ms += 1000;
  e = key_event(vm, TB_KEY_NEXT); CHECK(m8_hook_board_event(bv, &e) && t->page == 1);
  old_root = t->root;
  {
    static const char *const td[4] = {"New first", "Pick up parcel", "Pay rent", "Call the bank"};
    make_todos(1000, 4000, td, 4);
    objects = npool;
    CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && t->root == old_root && npool == objects && label_at("New first", 56, 100, TIO_LENS_HIGH));
    CHECK(label_at("To-do 4", 40, 60, TIO_LENS_MID) && label_at("Design revi" TB_ELLIPSIS, 348, 100, TIO_LENS_HIGH));
    make_todos(1000, 4000, td, 2);
    CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && t->root != old_root && label_at("To-do 2", 40, 60, TIO_LENS_MID));
    CHECK(!((Obj *)old_root)->alive && live_timers == 1 && heap_blocks == 1);
    /* Stock hands the dashboard at most 18 rows, so from there on the number says that there can be more. */
    {
      const char *many[19];
      for (unsigned i = 0; i < 19; i++) many[i] = td[i % 4];
      for (unsigned rows = 17; rows <= 19; rows++) {
        make_todos(1000, 4000, many, rows);
        CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && t->data->todoN == rows && label_at(rows < 18 ? "To-do 17" : "To-do 18+", 40, 60, TIO_LENS_MID));
      }
    }
    make_todos(1000, 4000, td, 0);
    CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && label_at("To-do 0", 40, 60, TIO_LENS_MID) && label_at("No to-dos", 40, 100, TIO_LENS_MID));
    snap_sched = make_events(1100, 8000, NULL, 0);
    CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && label_at("Schedule 0", 276, 60, TIO_LENS_MID) && label_at("No events", 276, 100, TIO_LENS_MID));
  }
  /* Left 1: new data changes nothing on the lens. */
  sample_data(false, false);
  tick_ms += 1000;
  e = key_event(vm, TB_KEY_PREV); CHECK(m8_hook_board_event(bv, &e) && t->page == 0);
  tick_ms += 1000;
  CHECK(m8_hook_board_event(bv, &e) && t->page == -1);
  old_root = t->root;
  s0 = sets_total(view());
  make_todos(1000, 4000, todo_en, 3);
  CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && t->root == old_root && sets_total(view()) == s0 && t->data->todoN == 3);

  /* Leaving and coming back (the app list and back): the page is kept. */
  root->flags |= TIO_STOCK_OBJ_FLAG_HIDDEN;
  m8_hook_board_show(bv);
  CHECK(t->page == -1 && t->root != old_root && find_text(view(), "Tools") && live_timers == 1 && heap_blocks == 1);

  /* Wake lands on Main: a tick that sees the screen off puts the board on Main (kept timer); on again rebuilds it. */
  void *timer = t->timer;
  screen_on = false; run_timer(timer);
  CHECK(t->page == 0 && t->timer == timer && live_timers == 1 && find_text(view(), "Fri 4 Dec") && heap_blocks == 1);
  old_root = t->root;
  run_timer(timer); CHECK(t->root == old_root);                 /* off, on Main: nothing */
  screen_on = true; run_timer(timer);
  CHECK(t->page == 0 && t->root != old_root && t->timer == timer && live_timers == 1);
  old_root = t->root;
  run_timer(timer); CHECK(t->root == old_root);

  /* ---- Chinese (the glasses' language through the I18nManager) ---- */
  lang_code = "zh-CN";
  sample_data(true, true);
  run_timer(timer);   /* a language change rebuilds from the copy; then a show reads the new sample data */
  CHECK(t->lang == TLG_ZH && t->root != old_root && t->timer == timer);
  m8_hook_board_show(bv);
  CHECK(label_at("12\xe6\x9c\x88" "4\xe6\x97\xa5 \xe5\x91\xa8\xe4\xba\x94", 40, 18, TIO_LENS_MID));
  CHECK(label_at("\xe6\x95\xb4\xe7\x90\x86\xe5\x91\xa8\xe4\xb8\x80\xe6\x96\xb9\xe6\xa1\x88\xe8\xaf\x84\xe5\xae\xa1\xe7\x9a\x84\xe5\xb9\xbb\xe7\x81\xaf\xe7\x89\x87", 60, 62, TIO_LENS_HIGH));
  CHECK(label_at("\xe6\x96\xb9\xe6\xa1\x88\xe8\xaf\x84\xe5\xae\xa1", 112, 100, TIO_LENS_HIGH));
  peak[3] = render(view(), dir, "main-zh");
  sample_data(true, false);
  tick_ms += 1000;
  e = key_event(vm, TB_KEY_NEXT); CHECK(m8_hook_board_event(bv, &e) && t->page == 1);
  CHECK(label_at("\xe4\xbb\x8a\xe5\xa4\xa9", 40, 18, TIO_LENS_MID) && label_at("\xe5\xbe\x85\xe5\x8a\x9e 4", 40, 60, TIO_LENS_MID) &&
        label_at("\xe6\x97\xa5\xe7\xa8\x8b 3", 276, 60, TIO_LENS_MID));
  CHECK(label_at("\xe6\x95\xb4\xe7\x90\x86\xe5\x91\xa8\xe4\xb8\x80\xe6\x96\xb9\xe6\xa1\x88\xe8\xaf\x84\xe5\xae\xa1" TB_ELLIPSIS, 56, 100, TIO_LENS_HIGH));
  peak[4] = render(view(), dir, "r1-zh");
  tick_ms += 1000;
  e = key_event(vm, TB_KEY_PREV); CHECK(m8_hook_board_event(bv, &e) && t->page == 0);
  tick_ms += 1000;
  CHECK(m8_hook_board_event(bv, &e) && t->page == -1);
  CHECK(label_at("\xe5\xb7\xa5\xe5\x85\xb7", 40, 18, TIO_LENS_MID) && label_at("\xe5\xbd\x95\xe9\x9f\xb3", 40 + (106 - 48) / 2, 56 + 37, TIO_LENS_HIGH));
  peak[5] = render(view(), dir, "l1-zh");
  static const char *const names[6] = {"main-en", "r1-en", "l1-en", "main-zh", "r1-zh", "l1-zh"};
  for (int i = 0; i < 6; i++) if (peak[i] > LB_PEAK_MAX) { printf("FAIL: %s peak %.3f > %.2f\n", names[i], peak[i], LB_PEAK_MAX); fails++; }
  checks += 6;
  lang_code = NULL;   /* no code: English */
  run_timer(t->timer);
  CHECK(t->lang == TLG_EN && find_text(view(), "Tools"));
  stage2(bv, vm, dir);
  stage3a(bv, vm, dir);
  stage4a(bv, vm, dir);
  stage4b(bv, vm, dir);
  stage4c(bv, vm, dir);
  stage4m(bv, vm, dir);
  stage_tmg23_events(bv, vm);
  stage_tmg24_tomorrow(bv, vm, dir);
  stage_knob_fast(bv, vm);
  stage_fonts_late(bv, vm);
  CHECK(t->lang == TLG_EN && find_text(view(), "Tools"));

  /* The stock 24 px font missing when Main's root dies: the clock font cannot be detached, so it is kept (not freed under its
   * label); the next root deletion, when that label is long gone, frees it. */
  tick_ms += 1000;
  e = key_event(vm, TB_KEY_NEXT); CHECK(m8_hook_board_event(bv, &e) && t->page == 0 && live_fonts == 1);
  const void *kept = t->clocks;
  int made = fonts_made;
  fail_font24 = 1;
  tick_ms += 1000;
  host_logged = 0; int k165 = trace165;
  /* TMG23: Right 1's first icon label is the kept list's next use: its build frees the list and the clock font at once. */
  (void)kept;
  CHECK(m8_hook_board_event(bv, &e) && t->page == 1 && live_fonts == 0 && t->clocks && !t->clocks->orphan && !t->clocks->n && live_icon24 == 1);
  CHECK(trace165 == k165 + 1);   /* trace 165 on this path */
  fail_font24 = 0;
  tick_ms += 1000;
  e = key_event(vm, TB_KEY_PREV); CHECK(m8_hook_board_event(bv, &e) && t->page == 0 && fonts_made == made + 1 && live_fonts == 1);
  CHECK(t->clock && ((Obj *)t->clock)->font == t->clocks->font[TFT_DIGITS_PX6] && t->font_used && live_lv == 1);
  tick_ms += 1000;
  CHECK(m8_hook_board_event(bv, &e) && t->page == -1 && live_fonts == 0 && (!t->clocks || !t->clocks->n) && live_lv == (t->clocks ? 1 : 0));
  /* A partial page: with the stock 24 px font missing, a build makes the boxes and the clock but no
   * text label, so root's children no longer follow the walk order. An apply or a minute tick on such a page must never
   * walk it by index (that would put label text into a box); it is rebuilt instead. On Main and on Right 1. */
  {
    static const char *const td_a[2] = {"Alpha", "Beta"}, *const td_b[2] = {"Gamma", "Delta"};
    sample_data(false, false);
    make_todos(1000, 4000, td_a, 2);
    fail_font24 = 1;
    tick_ms += 1000;
    e = key_event(vm, TB_KEY_NEXT); CHECK(m8_hook_board_event(bv, &e) && t->page == 0 && !find_text(view(), "Alpha"));
    fail_font24 = 0;
    make_todos(1000, 4000, td_b, 2);
    int wrong = wrong_kind;
    CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && wrong_kind == wrong);
    CHECK(label_at("Gamma", 60, 62, TIO_LENS_HIGH) && find_text(view(), "Fri 4 Dec"));     /* rebuilt whole */
    /* The minute tick on a partial Main whose lines change (the next event ends). */
    make_todos(1000, 4000, td_a, 2);
    fail_font24 = 1;
    m8_hook_board_show(bv);
    CHECK(t->page == 0 && !find_text(view(), "Alpha"));
    fail_font24 = 0;
    now_value = local(2026, 12, 4, 15, 31);
    run_timer(t->timer);
    CHECK(wrong_kind == wrong && label_at("Dentist", 112, 100, TIO_LENS_HIGH) && label_at("Alpha", 60, 62, TIO_LENS_HIGH));
    now_value = local(2026, 12, 4, 13, 47) + 5;
    run_timer(t->timer);
    /* Right 1: a partial page and an apply with the same counts. */
    fail_font24 = 1;
    tick_ms += 1000;
    e = key_event(vm, TB_KEY_NEXT); CHECK(m8_hook_board_event(bv, &e) && t->page == 1 && !find_text(view(), "To-do 2"));
    fail_font24 = 0;
    make_todos(1000, 4000, td_b, 2);
    CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && wrong_kind == wrong);
    CHECK(label_at("To-do 2", 40, 60, TIO_LENS_MID) && label_at("Gamma", 56, 100, TIO_LENS_HIGH));
    tick_ms += 1000;
    e = key_event(vm, TB_KEY_PREV); CHECK(m8_hook_board_event(bv, &e) && t->page == 0);
    tick_ms += 1000;
    CHECK(m8_hook_board_event(bv, &e) && t->page == -1 && live_fonts == 0);
  }
  /* The heap out: empty lists, nothing kept. The 6x font missing: the stock 48 px clock at (219, 170), full. */
  fail_heap = 1;
  tick_ms += 1000;
  e = key_event(vm, TB_KEY_NEXT); CHECK(m8_hook_board_event(bv, &e) && t->page == 0);
  CHECK(t->data == NULL && heap_blocks == 0 && kid(t->dyn + 2)->text[0] == 0 && kid(t->dyn + 5)->text[0] == 0);
  fail_heap = 0;
  {
    uint8_t *b2 = port_allocate_board();
    CHECK(m8_hook_board_ctor(b2, 0, 0, 0, 0) == b2);
    TBTail *t2 = tb_tail(b2);
    Obj *r2 = new_obj(NULL, K_BOX);
    set_root(b2, r2); set_board_byte(b2, TB_STOCK_BOARD_DEAD, 0);
    fail_font = 1;
    m8_hook_board_show(b2);
    Obj *c2 = t2->clock;
    CHECK(c2 && c2->font == &font48 && c2->x == 219 && c2->y == 170 && c2->color == TIO_LENS_FULL && t2->fallback_clock && (!t2->clocks || !t2->clocks->n));
    fail_font = 0;
    del_obj(r2);
    CHECK(t2->root == NULL && t2->data == NULL);
    free(b2);
  }

  /* A failed root or DELETE registration leaves no root, no tick and no heap behind. */
  fail_add_event = 1; m8_hook_board_show(bv); fail_add_event = 0;
  CHECK(t->root == NULL && live_timers == 0 && heap_blocks == 0);
  fail_create = 1; m8_hook_board_show(bv); fail_create = 0;
  CHECK(t->root == NULL && live_timers == 0 && heap_blocks == 0);
  m8_hook_board_show(bv); CHECK(t->root && live_timers == 1 && heap_blocks == 1 && live_fonts == 1);

  /* The stock root dies: our root, the tick and the data copy die with it; a dead board is plain stock from then on. */
  del_obj(root);
  CHECK(t->root == NULL && t->clock == NULL && live_timers == 0 && heap_blocks == 0 && t->data == NULL && live_fonts == 0);
  set_board_byte(bv, TB_STOCK_BOARD_DEAD, 1);
  objects = npool;
  m8_hook_board_show(bv); CHECK(npool == objects && live_timers == 0 && heap_blocks == 0);
  e = key_event(vm, TB_KEY_NEXT); int calls = event_calls;
  CHECK(!m8_hook_board_event(bv, &e) && event_calls == calls + 1);
  CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && npool == objects && heap_blocks == 0);
  e = key_event(vm, TB_KEY_NEXT);
  CHECK(!tb_vm_event(&e));
  free(bv);
  CHECK(live_timers == 0 && heap_blocks == 0 && gmtime_calls > 0 && live_fonts == 0 && fonts_made > 3 && live_lv == 0);
  CHECK(live_icon24 == 0 && icon24_made > 0 && icon_texts > 0);   /* TMG23: every icon font freed; icon texts were checked */
  CHECK(pua_font_moves == 0);   /* no label left an icon font still holding private-use text */
  printf("TMG23 icon fonts: %d made (one per root with icons), %d icon texts set, each in a board icon font\n", icon24_made, icon_texts);
  printf("brightness peaks: main-en %.3f, r1-en %.3f, l1-en %.3f, main-zh %.3f, r1-zh %.3f, l1-zh %.3f (limit %.2f)\n",
         peak[0], peak[1], peak[2], peak[3], peak[4], peak[5], LB_PEAK_MAX);
  /* TMG23: the failure event lines of the whole run, by (event, result); with TB_INJECT=N the runner checks that pair N's
   * line is there (the injected failure reached, the log call made). */
  printf("failure events:");
  for (unsigned e = 1; e < 7; e++) for (unsigned r = 1; r < 8; r++) if (ev_count[e][r]) printf(" %u/%u=%d", 160 + e, r, ev_count[e][r]);
  printf(" (TB_INJECT %d)\n", TB_INJECT);
  printf(fails ? "FAILED %d of %d checks\n" : "board_v2_test: all %2$d checks passed\n", fails, checks);
  return fails != 0;
}
