/* TMG23 device tree: global-remote-v1/remote_native.c compiled with TIO_BOARD 1 and TIO_BOARD_STORE 0 (firmware_profile.h
 * without TIO_EMU_ONLY), its 32-bit timer field reads adapted by tests/board_store_native_host_test.py (the same shim as
 * native_host_test.py). It checks what is left of the board's record system in a device tree:
 *   - the getter gives the built-in record (tb_strip_default) with serial 0, with or without a controller;
 *   - the show's prepare makes the controller and nothing else (one allocation, no file opened);
 *   - the last-app memory: find() only, nothing without a controller, the rememberable filter, 0 clears;
 *   - a TBS: message (every op of the stored-record family, as the phone would send it) gets no answer, opens no file
 *     and makes no controller, through the remote family's handler, which is what m8_hook_message calls after the camera
 *     in a device tree (menu10.c calls tb_cfg_message only with TIO_BOARD_STORE).
 * The frames are built with tb_cfg.h's codec, which the test includes for itself; remote_native.c does not.
 * Host only; no device, no stock bytes. */
#include <assert.h>
#include <stdarg.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include <stdbool.h>
static void (*host_timer_callback(void *))(void *);
static void *host_timer_user(void *);
#include "remote_native_host.inc"
#if !TIO_BOARD || TIO_BOARD_STORE
#error "this test builds remote_native.c as a device tree: TIO_BOARD 1, TIO_BOARD_STORE 0"
#endif
#include "../board-emu-v2/tb_cfg.h"   /* the test's own frame builder only */
static int fails, checks;
#define CHECK(c) do { checks++; if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

typedef struct {void (*callback)(void *);void *user;} HostTimer;
static HostTimer timer;
static unsigned allocations, live_blocks, opens, sends, logs;
static uint32_t now_ms = 100;
_Alignas(16) static uint8_t app[TIO_TAIL_END];
void native_log(unsigned a, unsigned b, unsigned c, unsigned d, const char *f, ...) { (void)a; (void)b; (void)c; (void)d; (void)f; logs++; }
int td_gettid(void) { return 3; }
static void (*host_timer_callback(void *p))(void *) { return ((HostTimer *)p)->callback; }
static void *host_timer_user(void *p) { return ((HostTimer *)p)->user; }
void *stream_memalign(size_t al, size_t n) { (void)al; allocations++; live_blocks++; return malloc(n); }
void stream_free(void *p) { live_blocks--; free(p); }
void *stream_timer_next(void *previous) { return !previous && timer.user ? &timer : NULL; }
void *stream_timer_create(void (*cb)(void *), uint32_t period, void *user) { assert(period == 1000 && !timer.user); timer = (HostTimer){cb, user}; return &timer; }
uint32_t stream_tick(void) { return now_ms; }
uint32_t tap_random(void) { return 77; }
void *nav_monitors(void) { return app; }
void *nav_input(void *p) { return p; }
void *nav_link(void *p) { return p; }
void *fm_system(void *p) { return p; }
unsigned tgr_ota_status(void *p) { (void)p; return 0; }
bool nav_bonded(void *p) { return p != NULL; }
bool lock_native_locked(void) { return false; }
uint16_t *lock_knob_detent_slot(void) { return NULL; }   /* TMG24: no lock state, the detent is read from the files */
bool lock_on_ui_thread(void) { return true; }   /* TMG24 F6: the inject's thread check */
bool tb_guard_on(void){return false;}   /* the text size waits for it (native_remote_test.c) */
int tft_text_size(unsigned size){(void)size;assert(!"no text size in this test");return 0;}
bool lock_native_message(const uint8_t *d, unsigned n) { (void)d; (void)n; return false; }
bool battery_native_message(const uint8_t *d, unsigned n) { (void)d; (void)n; return false; }
void lock_boot_early(void) {}
bool nav_folded(void *p) { (void)p; return false; }
bool focus_screen_on(void) { return true; }
bool fm_menu_plain(void *p) { return p == app; }
int nav_connection(unsigned n) { (void)n; return 1; }
const char *nav_top_app(void) { return "com.rayneo.liteos.launcher"; }
void nav_screen_on(bool b) { (void)b; }
void native_report_activity(void) {}
void *tgr_indev_next(void *p) { (void)p; return NULL; }
void *tgr_indev_group(void *p) { return p; }
void *tgr_indev_driver(void *p) { return p; }
unsigned tgr_indev_type(void *p) { (void)p; return 0; }
bool tgr_intercept(void *p) { (void)p; return true; }
/* The card predicate and the shared indev walk (notif-v1/notif_card_up.c; tmg23n(8) made inject() call them): the walk as
   native_remote_test.c's, over this test's tgr_indev_next (NULL, so inject returns before the predicate). */
bool tio_card_up(void *e) { (void)e; return false; }
void *tio_indev_of_type(unsigned type) { void *p = NULL; for (unsigned j = 0; j < 16; j++) { p = tgr_indev_next(p); if (!p) return NULL; if (tgr_indev_type(p) == type) return p; } return NULL; }
/* TMG24 music (media-v1): the TMS: family is tested in media_codec_test.c; here it never claims a message. */
void *lock_media_ui(void) { return NULL; }
/* No RayNeo language in this test (common-v1/stock_lang.h). */
void *i18n_manager(void) { return NULL; }
const char *i18n_current_code(void *m) { (void)m; return NULL; }
bool i18n_is_chinese(const char *c) { (void)c; return false; }
bool dump_native_message(const uint8_t *d, unsigned n) { (void)d; (void)n; return false; }
bool shell_native_message(const uint8_t *d, unsigned n) { (void)d; (void)n; return false; }
bool media_native_message(void *m, const uint8_t *d, unsigned n, bool allowed) { (void)m; (void)d; (void)n; (void)allowed; return false; }
unsigned tgr_group_send(void *p, uint32_t key) { (void)p; (void)key; return 0; }
void tgr_raw_wheel(const void *p) { (void)p; }
void tgr_sim_wheel(int d) { (void)d; }
void fm_language_changed(void) {}
void fm_relayout(unsigned rows) { (void)rows; }
void fm_sync(void *p) { (void)p; }
void native_snap(void *p) { (void)p; }
#if defined(TD_STOCK_10722) && TD_STOCK_10722
/* 1.0.7.22: remote_native.c reaches stock's rebuild and relabel through menu10.c (fm_tiles_apply, an accepted language
 * change). Neither is on a path of this test (fm_sync is the stub above and no TLG: message is sent): a call fails. */
void m8_menu_rebuild(void *p) { (void)p; fprintf(stderr, "FAIL: %s rebuilt the menu\n", "the device tree's board"); abort(); }
void m8_menu_relabel(void) { fprintf(stderr, "FAIL: %s relabelled the menu\n", "the device tree's board"); abort(); }
#endif
int tdp_rnlink_send(unsigned business, const uint8_t *p, unsigned n, void *ctx) { (void)business; (void)p; (void)n; (void)ctx; sends++; return 0; }
/* No file exists: every open fails with ENOENT and is counted (the menu, tile and language loaders would read here; a
 * board bank never may). */
static int file_error;
static unsigned board_opens;
void *tap_fs_fopen(const char *path, const char *mode) { (void)mode; opens++; if (strstr(path, "turbo_board")) board_opens++; file_error = 2; return NULL; }
size_t tap_fs_fread(void *out, size_t size, size_t n, void *h) { (void)out; (void)size; (void)n; (void)h; return 0; }
size_t tap_fs_fwrite(const void *in, size_t size, size_t n, void *h) { (void)in; (void)size; (void)n; (void)h; return 0; }
int tap_fs_ferror(void *p) { (void)p; return 1; }
int tap_fs_feof(void *p) { (void)p; return 1; }
int tap_fs_fflush(void *p) { (void)p; return 0; }
int tap_fs_fileno(void *p) { (void)p; return 5; }
int tap_fs_fsync(int fd) { (void)fd; return 0; }
int tap_fs_fclose(void *p) { (void)p; return 0; }
int *tap_fs_errno(void) { return &file_error; }

static void reset(void)
{
  if (timer.user) stream_free(timer.user);
  timer = (HostTimer){0};
  memset(app, 0, sizeof app);
  m8_tail_arm(app);
  allocations = live_blocks = opens = board_opens = sends = logs = 0;
}
/* One TBS: request as the phone sends it (tb_cfg.h's packet and wire wrap), through the remote family's handler. */
static void tbs(unsigned op, uint32_t sid, uint32_t a, uint32_t b, uint32_t c, const uint8_t *data, size_t n, size_t *wire_len)
{
  static uint32_t seq = 1;
  TBCfgPacket q = {(uint8_t)op, 0, sid, seq++, a, b, c, data, n};
  uint8_t raw[TB_CFG_RAW_MAX], wire[TB_CFG_WIRE_MAX];
  size_t k = tb_cfg_packet(raw, sizeof raw, &q, false), w = tb_cfg_wrap(wire, sizeof wire, raw, k, false);
  assert(k && w);
  *wire_len = w;
  TIONativeMessage m = {.id = TIO_STOCK_MESSAGE_RNLINK, .bytes = (unsigned)w, .data = wire};
  tgr_native_message(&m);
}

/* --payloads DIR: every payload of DIR/payloads.bin at the offsets and lengths of DIR/frames.tsv (tools/board_record.py
 * frames), through the remote family's handler, with a controller made as the board's show makes it. Prints one line per
 * payload and exits 1 if any was answered, opened a board file or allocated. */
static int payloads(const char *dir)
{
  char path[1024]; static uint8_t buf[1 << 16]; size_t pn = 0; int bad = 0, n = 0;
  snprintf(path, sizeof path, "%s/payloads.bin", dir);
  FILE *f = fopen(path, "rb"); if (!f) { printf("no %s\n", path); return 2; }
  pn = fread(buf, 1, sizeof buf, f); fclose(f);
  snprintf(path, sizeof path, "%s/frames.tsv", dir);
  f = fopen(path, "r"); if (!f) { printf("no %s\n", path); return 2; }
  reset(); tio_board_record_prepare();
  char line[2048];
  while (fgets(line, sizeof line, f)) {
    if (!strncmp(line, "index", 5)) continue;
    char *col[20]; int nc = 0; char *s = line;
    while (nc < 20 && (col[nc] = strsep(&s, "\t"))) nc++;
    if (nc < 13) continue;
    size_t len = (size_t)strtoul(col[11], NULL, 10), off = (size_t)strtoul(col[12], NULL, 10);
    if (off + len > pn) { printf("payload %s outside payloads.bin\n", col[0]); bad = 1; continue; }
    unsigned s0 = sends, o0 = board_opens, a0 = allocations;
    TIONativeMessage m = {.id = TIO_STOCK_MESSAGE_RNLINK, .bytes = (unsigned)len, .data = buf + off};
    tgr_native_message(&m);
    bool quiet = sends == s0 && board_opens == o0 && allocations == a0;
    printf("payload %s %s (%zu bytes): %s\n", col[0], col[3], len, quiet ? "no answer, no board file, no allocation" : "ANSWERED OR TOUCHED");
    bad |= !quiet; n++;
  }
  fclose(f); reset();
  printf("board_device_native_test --payloads: %d payloads, %s\n", n, bad ? "FAILED" : "none answered");
  return bad || !n;
}

int main(int argc, char **argv)
{
  if (argc == 3 && !strcmp(argv[1], "--payloads")) return payloads(argv[2]);
  size_t dn; const uint8_t *def = tb_strip_default(&dn);
  /* The getter: built-in record, serial 0, no controller made, nothing read. */
  reset();
  size_t n = 1; uint32_t serial = 99;
  const uint8_t *p = tio_board_record(&n, &serial);
  CHECK(p == def && n == dn && serial == 0 && !timer.user && allocations == 0 && opens == 0);
  /* The last-app memory without a controller: 0, and the setter does nothing (no controller made). */
  CHECK(tio_board_last_app() == 0);
  tio_board_last_app_set(TB_APP_CAMERA);
  CHECK(!timer.user && allocations == 0 && tio_board_last_app() == 0);
  /* prepare: the controller and nothing else (one allocation, no board bank opened), once. */
  tio_board_record_prepare();
  CHECK(timer.user && allocations == 1 && live_blocks == 1 && board_opens == 0 && sends == 0);
  tio_board_record_prepare();
  CHECK(allocations == 1 && live_blocks == 1);
  p = tio_board_record(&n, &serial);
  CHECK(p == def && n == dn && serial == 0);
  /* The last-app memory with a controller: set, refused names leave it, 0 clears. */
  CHECK(tb_app_rememberable(TB_APP_CAMERA) && tb_app_rememberable(TB_APP_NONE));
  tio_board_last_app_set(TB_APP_CAMERA);
  CHECK(tio_board_last_app() == TB_APP_CAMERA);
  unsigned refused = 0;
  for (unsigned a = 1; a < 256; a++) if (!tb_app_rememberable(a)) { refused = a; break; }
  CHECK(refused != 0);
  if (refused) { tio_board_last_app_set(refused); CHECK(tio_board_last_app() == TB_APP_CAMERA); }
  tio_board_last_app_set(TB_APP_NONE);
  CHECK(tio_board_last_app() == 0);
  /* The failure events' latch moved to the guard's per-boot block (tb_guard.c; the rule tbg_latch is tested in
   * board_guard_test.c test_latch, the glue in board_guard_glue_test.c): the remote controller has none since acceptance
   * finding 1. */
  /* The controller's tick runs with no board work. */
  timer.callback(&timer); now_ms += 10000; timer.callback(&timer);
  CHECK(board_opens == 0 && sends == 0 && logs == 0);
  /* TBS: requests, every op, with and without a controller: no answer, no board bank opened, no controller made. */
  static const uint8_t chunk[16] = {1, 2, 3};
  for (int with = 0; with < 2; with++) {
    reset();
    if (with) tio_board_record_prepare();
    unsigned alloc0 = allocations;
    size_t w, wmin = 9999, wmax = 0;
    tbs(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &w); wmin = w < wmin ? w : wmin; wmax = w > wmax ? w : wmax;
    tbs(TB_OP_BEGIN, 77, 46, 0, 0, NULL, 0, &w); wmin = w < wmin ? w : wmin; wmax = w > wmax ? w : wmax;
    tbs(TB_OP_CHUNK, 77, 0, 0, 0, chunk, sizeof chunk, &w); wmin = w < wmin ? w : wmin; wmax = w > wmax ? w : wmax;
    tbs(TB_OP_COMMIT, 77, 0, 0, 0, NULL, 0, &w); wmin = w < wmin ? w : wmin; wmax = w > wmax ? w : wmax;
    tbs(TB_OP_ABORT, 77, 0, 0, 0, NULL, 0, &w); wmin = w < wmin ? w : wmin; wmax = w > wmax ? w : wmax;
    tbs(TB_OP_GET, 77, 0, 64, 0, NULL, 0, &w); wmin = w < wmin ? w : wmin; wmax = w > wmax ? w : wmax;
    tbs(TB_OP_RESET, 77, 0, 0, 0, NULL, 0, &w); wmin = w < wmin ? w : wmin; wmax = w > wmax ? w : wmax;
    CHECK(wmin == TB_CFG_WIRE_MIN && wmax > TB_CFG_WIRE_MIN);   /* the 74-byte frames reach the remote's parsers too */
    CHECK(sends == 0 && board_opens == 0 && allocations == alloc0 && logs == 0);
    printf("TBS: every op %s a controller: no answer, no board file, no allocation (wire %zu..%zu bytes)\n",
           with ? "with" : "without", wmin, wmax);
  }
  reset();
  printf("board_device_native_test: %d checks, %d failed\n", checks, fails);
  return fails ? 1 : 0;
}
