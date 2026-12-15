/* Host test of the notification card's guard over the real board guard (TMG23 tmg23n(9); decomp dirty/emu/tmg23-notif/
 * paging CARD-GUARD.md section 2): the real src/notif-v1/notif_card.c (G = notif_card_on() = tb_guard_on()) over the real
 * src/board-emu-v2/tb_guard.c (included whole, as notif_card_up_guard_test.c does on the paging branch), built by
 * notif_card_guard_host_test.py the way board_guard_glue_test.py builds the glue: tb_guard.c and tb_guard.h copied
 * unchanged beside a host stock_layout.h (the tree's file with the LVGL timer's callback and user offsets doubled for
 * 64-bit pointers) and a small board.h (TB_TRACE 0, a test identity). The guard's stock calls are stubs: the two banks
 * are files in a temporary directory, the LVGL timers a list run by run_for.
 *
 * What it shows, at the card's layout site (notif_card_measure_font: the one place where two outputs, r6 and the labels'
 * font, must agree):
 * - before this boot's decision G is false: stock's font, nothing written, no card font made;
 * - after an "on" decision G is true and the card font is made once; G stays true through the guard's tick in every state
 *   (not due, a failed clear and its retry, cleared, idle) and through a second tb_guard_allow in the same boot;
 * - G cannot go from on to off within a boot, except at the walk's cap: with 511 timers made after the guard's timer it is
 *   still found, with 512 it is not (G false), and the card's layout site then puts the labels back on stock's font, so
 *   measure and draw still agree;
 * - a tripped boot (K unclean boots, then the trip) and a boot whose guard timer could not be made: G false at every
 *   layout, no card font made, nothing written.
 * The static argument (CARD-GUARD.md section 2, read on tb_guard.c): the decision byte `decided` has one store, in
 * tb_guard_allow, reached only when tbg_find found no state; the state block is freed only before it is findable (the
 * timer could not be made); the guard timer is never deleted (tb_guard.c only changes its period); tbg_tick never writes
 * `decided`. So once tb_guard_on() is true it stays true for the boot, up to the walk cap. */
#include <errno.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "stock_layout.h"   /* the host copy notif_card_guard_host_test.py writes */
#include "board-emu-v2/tb_guard.c"   /* the host copy, included whole: its state type and timer callback are the shipped ones */
#include "notif-v1/notif_card.h"
#include "notif-v1/notif_stock.h"
#include "notif-v1/notif_page.h"   /* the card's page fields, per stock base */
#include "font-v1/font_test.h"

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #c); failures++; } } while (0)

/* ---- the guard's stock (as tests/board_guard_glue_test.c) ---- */
static char dir[512];
static int fail_write, fail_timer;
static const char *mp(const char *p) { static char b[1024]; const char *n = strrchr(p, '/'); snprintf(b, sizeof b, "%s%s", dir, n); return b; }
void *tap_fs_fopen(const char *p, const char *m) { if (m[0] == 'w' && fail_write) return NULL; return fopen(mp(p), m); }
size_t tap_fs_fread(void *p, size_t a, size_t b, void *f) { return fread(p, a, b, f); }
size_t tap_fs_fwrite(const void *p, size_t a, size_t b, void *f) { return fwrite(p, a, b, f); }
int tap_fs_ferror(void *f) { return ferror(f); }
int tap_fs_feof(void *f) { return feof(f); }
int tap_fs_fflush(void *f) { return fflush(f); }
int tap_fs_fileno(void *f) { return fileno(f); }
int tap_fs_fclose(void *f) { return fclose(f); }
int tap_fs_fsync(int fd) { return fsync(fd); }
int *tap_fs_errno(void) { return &errno; }
int tap_fs_statfs(const char *p, void *w) { (void)p; uint32_t *x = w; x[0] = 0x0a732923u; x[2] = 4096; x[4] = 100; return 0; }
void *stream_memalign(size_t a, size_t n) { (void)a; return malloc(n); }
void stream_free(void *p) { free(p); }
typedef struct T { uint8_t pad[16]; void (*cb)(void *); void *user; uint32_t period, last; struct T *next; } T;
_Static_assert(offsetof(T, cb) == TIO_STOCK_TIMER_CB && offsetof(T, user) == TIO_STOCK_TIMER_USER, "the host timer layout");
static T *head;
static uint32_t now_ms;
void *stream_timer_create(void (*cb)(void *), uint32_t per, void *u) {
  if (fail_timer) return NULL;
  T *t = calloc(1, sizeof *t); t->cb = cb; t->user = u; t->period = per; t->last = now_ms; t->next = head; head = t; return t;
}
void *stream_timer_next(void *t) { return t ? ((T *)t)->next : head; }
void stream_timer_period(void *t, uint32_t p) { ((T *)t)->period = p; }
uint32_t stream_tick(void) { return now_ms; }
void native_log(unsigned a, unsigned b, unsigned c, unsigned d, const char *f, ...) { (void)a; (void)b; (void)c; (void)d; (void)f; }
static int link_up;
void *nav_monitors(void) { return (void *)1; }
void *nav_link(void *m) { return m; }
bool nav_bonded(void *l) { (void)l; return true; }
int nav_connection(unsigned k) { (void)k; return link_up; }
static void run_for(uint32_t ms) {
  for (uint32_t i = 0; i < ms / 100u; i++) {
    now_ms += 100u;
    for (T *x = head; x; x = x->next) if (now_ms - x->last >= x->period) { x->last = now_ms; x->cb(x); }
  }
}
static void other_tick(void *t) { (void)t; }
static void new_boot(void) {   /* RAM is gone: the timers, the guard's block and the card font with them */
  for (T *x = head; x;) { T *n = x->next; if (x->cb != other_tick) free(x->user); free(x); x = n; }
  head = NULL; now_ms = 28000; link_up = 0; fail_write = fail_timer = 0;
}
static TBGState *guard_state(void) {
  for (T *x = head; x; x = x->next) if (x->user && ((TBGState *)x->user)->magic == TBG_MAGIC) return x->user;
  return NULL;
}

/* ---- the card's stock (labels as 32-bit handles in the page) ---- */
static const void *slot_val;
const void **lock_card_font_slot(void) { return &slot_val; }
static TFTFont stock20, f16;
#define STOCK20 ((const TFTFont *)&stock20)
#define F16 ((const TFTFont *)&f16)
static int new_calls, writes;
const TFTFont *tft_card16_font_new(void) { new_calls++; return F16; }
static const uint32_t label_off[4] = {NOTIF_PAGE_APPNAME, NOTIF_PAGE_TITLE, NOTIF_PAGE_SUBTITLE, NOTIF_PAGE_BODY};
static _Alignas(8) uint8_t page[0x300];
_Static_assert(NOTIF_PAGE_REPLY + 4 <= sizeof page, "the model page holds every card field of this base (notif_page.h)");
static const void *font_of[4];
enum { HANDLE_BASE = 0x1000, HANDLE_STEP = 0x10 };
static void *handle(int i)
{
  uintptr_t v = HANDLE_BASE + HANDLE_STEP * (uintptr_t)i;
  return (void *)v;
}
static int label(const void *h) { for (int i = 0; i < 4; i++) if (h == handle(i)) return i; return -1; }
void menu_text_font(void *h, void *font, uint32_t s) { int i = label(h); if (i < 0 || s) abort(); font_of[i] = font; writes++; }
void tio_lv_label_set_long_mode(void *h, uint32_t m) { (void)h; (void)m; abort(); }
const void *tio_lv_obj_get_style_prop(void *h, uint32_t part, uint32_t prop) { (void)part; (void)prop; int i = label(h); if (i < 0) abort(); return font_of[i]; }
static void card_build(void) {
  for (int i = 0; i < 4; i++) {
    uint32_t v = (uint32_t)(uintptr_t)handle(i);
    memcpy(page + label_off[i], &v, sizeof v);
    font_of[i] = STOCK20;   /* the label style function's own font */
  }
  slot_val = NULL; new_calls = writes = 0;
}
/* the card layout's site: r6 = notif_card_measure_font(page, r6); every label holds r6 after it */
static const TFTFont *layout(void) {
  const TFTFont *r6 = notif_card_measure_font(page, STOCK20);
  for (int i = 0; i < 4; i++) CHECK(font_of[i] == r6);
  return r6;
}

int main(int argc, char **argv) {
  if (argc != 2) return 2;
  snprintf(dir, sizeof dir, "%s", argv[1]);
  /* Boot 1: before the decision G is false: stock, nothing written, no font. */
  new_boot();
  card_build();
  CHECK(!notif_card_on() && layout() == STOCK20 && writes == 0 && new_calls == 0);
  /* The decision: on. The card font is made at the first layout and kept. */
  CHECK(tb_guard_allow() && notif_card_on());
  CHECK(layout() == F16 && new_calls == 1 && slot_val == F16 && notif_card_font_on(page));
  /* The tick in every state: not due, cleared (count 0 written), idle; then a second constructor: G stays true. */
  run_for(10000u);
  CHECK(notif_card_on() && layout() == F16 && !guard_state()->done);
  link_up = 1;
  run_for(TBG_N_MS_RELEASE + 2000u);
  CHECK(guard_state()->done && notif_card_on() && layout() == F16);   /* cleared; the timer is kept, slowed */
  run_for(5u * 60000u);
  CHECK(notif_card_on() && layout() == F16);                          /* idle */
  CHECK(tb_guard_allow() && notif_card_on() && layout() == F16 && new_calls == 1);
  /* The cap: 511 timers made after the guard's timer (each new timer goes to the list head): still found. */
  for (int i = 0; i < 511; i++) stream_timer_create(other_tick, 0xffffffffu, NULL);
  CHECK(notif_card_on() && layout() == F16);
  /* 512: the walk stops before the guard's timer: G reads false, and the layout puts the labels back on stock's font
     (the card font exists), so the measure and the draw still agree. */
  stream_timer_create(other_tick, 0xffffffffu, NULL);
  writes = 0;
  CHECK(!notif_card_on() && layout() == STOCK20 && writes == 4 && new_calls == 1 && !notif_card_font_on(page));
  /* Boot 2: a failed clear and its retry: G true throughout. */
  new_boot();
  card_build();
  CHECK(tb_guard_allow() && layout() == F16);
  link_up = 1; fail_write = 1;
  run_for(TBG_N_MS_RELEASE + 2000u);
  CHECK(!guard_state()->done && notif_card_on() && layout() == F16);   /* the clear failed: retry period */
  fail_write = 0;
  run_for(2u * 60000u);
  CHECK(guard_state()->done && notif_card_on() && layout() == F16 && new_calls == 1);
  /* Boots 3 to 3 + K: unclean boots (no clear) count up, then the trip: G false at every layout of the tripped boot, no
     font, nothing written. */
  for (unsigned k = 1; k <= TBG_K; k++) {
    new_boot();
    CHECK(tb_guard_allow());
    run_for(10000u);
  }
  new_boot();
  card_build();
  CHECK(!tb_guard_allow() && !notif_card_on());
  for (int i = 0; i < 3; i++) CHECK(layout() == STOCK20);
  run_for(TBG_N_MS_RELEASE + 2000u);
  CHECK(!notif_card_on() && layout() == STOCK20 && writes == 0 && new_calls == 0 && slot_val == NULL);
  /* A boot whose guard timer cannot be made: off-notimer, G false, stock. */
  new_boot();
  card_build();
  fail_timer = 1;
  CHECK(!tb_guard_allow() && !notif_card_on() && layout() == STOCK20 && writes == 0 && new_calls == 0);
  new_boot();
  if (failures) { printf("%d failures\n", failures); return 1; }
  printf("PASS notif_card_guard_real_test: over the real tb_guard.c, G is false before the decision (stock, nothing "
         "written, no font), true after an on decision through the tick (not due, failed clear and retry, cleared, idle) "
         "and a second allow; 511 later timers keep it, 512 (the cap) read off and the layout puts the labels back on "
         "stock; a tripped boot and an off-notimer boot draw stock with no font made\n");
  return 0;
}
