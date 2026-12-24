/* The board's stored layout: global-remote-v1/remote_native.c compiled for the host, its 32-bit timer field reads adapted by
 * tests/board_store_native_host_test.py (the same shim as native_host_test.py), against a fake tap_fs_* file layer. The
 * runner builds it twice: in the device's form, where not one line may be logged, and in the emulator's, whose trace lines are
 * checked too. It checks the two exports (the getter never allocates and never loads; the default with serial 0 without a
 * controller, a block or a load; prepare makes the controller, the block and the first load), tb_cfg_message end to end with
 * wire messages (the reply sent through tdp_rnlink_send, built in the block's area; the gate, also when it closes in the
 * middle of a transfer; the OTA byte; the token), the real file calls (the 1,041-byte read, a short or oversize file, a
 * failed write and the magic zeroed with "r+b", a failed kill, a read that fails after the open), a volume that is not mounted yet, the controller timer's
 * 10 s retry and the token's expiry, the last-app memory, and that other families' messages pass untouched. The boot guard is the real tb_guard.c on its own two files: a stored layout is checked and drawn only while its
 * record has it in use. Host only; no device, no stock bytes. */
#include <assert.h>
#include <stdarg.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include <stdbool.h>
static void (*host_timer_callback(void *))(void *);
static void *host_timer_user(void *);
/* Every call of the record checker in tb_cfg.h goes through here, so the test can count the records checked. */
#include "board-emu-v2/tb_check.h"
static unsigned records_checked;
static unsigned counted_check(const uint8_t *p, size_t n, unsigned flags, size_t *offset) { records_checked++; return tb_record_check(p, n, flags, offset); }
#define tb_record_check counted_check
#include "remote_native_host.inc"
#undef tb_record_check
#if !TIO_BOARD_STORE
#error "this test needs the stored layout in remote_native.c: TIO_BOARD_STORE 1"
#endif
static int fails, checks;
#define CHECK(c) do { checks++; if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

typedef struct {uint8_t pad[16];void (*callback)(void *);void *user;uint32_t period;} HostTimer;   /* the two pointers where tb_guard.c's host layout has them */
static HostTimer timer, guard_timer;   /* the controller's and the boot guard's */
static unsigned allocations, frees, live_blocks;
static bool fail_alloc_at_size;
static size_t fail_size;
static uint32_t now_ms = 100;
_Alignas(16) static uint8_t app[TIO_TAIL_END];
static bool blocked, host_locked, host_unbonded, host_unconnected, host_folded;
static const char *host_top = "com.rayneo.liteos.launcher";
static int host_boots;
static bool gate_asked, lock_late;   /* in this message: the gate was asked; it was asked before the PIN lock ran */
volatile uint8_t stock_pref_force_sync;
static char log_text[64][200];
static int log_n;
static bool echo_log;   /* --replay: every line to stdout as well */
void native_log(unsigned a, unsigned b, unsigned c, unsigned d, const char *f, ...)
{
  (void)a; (void)b; (void)c; (void)d;
  va_list ap; va_start(ap, f);
  vsnprintf(log_text[log_n % 64], sizeof log_text[0], f, ap);
  va_end(ap);
  if (echo_log) printf("%s\n", log_text[log_n % 64]);
  log_n++;
}
static bool logged(const char *s) { for (int i = 0; i < 64 && i < log_n; i++) if (strstr(log_text[i], s)) return true; return false; }
/* A trace line that must be there, or must not. Without the trace (TB_TRACE 0) no line of any kind may be: reset() looks too,
 * and main() ends with one. */
#define LOG(s) (TB_TRACE ? logged(s) : log_n == 0)
#define NOLOG(s) (TB_TRACE ? !logged(s) : log_n == 0)
int td_gettid(void) { return 3; }
static void (*host_timer_callback(void *p))(void *) { return ((HostTimer *)p)->callback; }
static void *host_timer_user(void *p) { return ((HostTimer *)p)->user; }
void *stream_memalign(size_t al, size_t n) { (void)al; if (fail_alloc_at_size && n == fail_size) return NULL; allocations++; live_blocks++; return malloc(n); }
void stream_free(void *p) { frees++; live_blocks--; free(p); }
void *stream_timer_next(void *previous) { return !previous && timer.user ? &timer : previous != &guard_timer && guard_timer.user ? &guard_timer : NULL; }
void *stream_timer_create(void (*cb)(void *), uint32_t period, void *user)
{
  HostTimer *t = cb == tick ? &timer : &guard_timer;
  assert(period == 1000 && !t->user);
  *t = (HostTimer){.callback = cb, .user = user, .period = period};
  return t;
}
void stream_timer_period(void *t, uint32_t period) { ((HostTimer *)t)->period = period; }
uint32_t stream_tick(void) { return now_ms; }
static uint32_t host_random = 77;
uint32_t tap_random(void) { return host_random; }
void *nav_monitors(void) { return app; }
void *nav_input(void *p) { return p; }
void *nav_link(void *p) { return p; }
void *fm_system(void *p) { return p; }
static unsigned host_ota;   /* another OTA status than 1: 2 is what a cancelled update leaves */
unsigned tgr_ota_status(void *p) { (void)p; gate_asked = true; return host_ota ? host_ota : blocked ? 1 : 0; }
bool nav_bonded(void *p) { return p != NULL && !host_unbonded; }
bool lock_native_locked(void) { return host_locked; }
uint16_t *lock_knob_detent_slot(void) { return NULL; }   /* TMG24: no lock state, the detent is read from the files */
bool lock_on_ui_thread(void) { return true; }   /* TMG24 F6: the inject's thread check */
int tft_text_size(unsigned size){(void)size;return 1;}
bool lock_native_message(const uint8_t *d, unsigned n) { (void)d; (void)n; return false; }
bool battery_native_message(const uint8_t *d, unsigned n) { (void)d; (void)n; return false; }
void lock_boot_early(void) { host_boots++; if (gate_asked) lock_late = true; }
bool nav_folded(void *p) { (void)p; return host_folded; }
bool focus_screen_on(void) { return true; }
bool fm_menu_plain(void *p) { return p == app; }
int nav_connection(unsigned n) { (void)n; return !host_unconnected; }
const char *nav_top_app(void) { return host_top; }
void nav_screen_on(bool b) { (void)b; }
void native_report_activity(void) {}
void *tgr_indev_next(void *p) { (void)p; return NULL; }
void *tgr_indev_group(void *p) { return p; }
void *tgr_indev_driver(void *p) { return p; }
unsigned tgr_indev_type(void *p) { (void)p; return 0; }
bool tgr_intercept(void *p) { (void)p; return true; }
/* The card predicate and the shared indev walk (notif-v1/notif_card_up.c; inject() calls them): the walk as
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
void m8_menu_rebuild(void *p) { (void)p; fprintf(stderr, "FAIL: %s rebuilt the menu\n", "the board store"); abort(); }
void m8_menu_relabel(void) { fprintf(stderr, "FAIL: %s relabelled the menu\n", "the board store"); abort(); }
#endif
/* The reply: kept whole (up to 491 bytes), with the address it was sent from. */
static uint8_t reply_wire[TB_CFG_WIRE_MAX];
static unsigned reply_n, sends;
static const uint8_t *reply_from;
int tdp_rnlink_send(unsigned business, const uint8_t *p, unsigned n, void *ctx)
{
  assert(business == 15 && n <= TB_CFG_WIRE_MAX && !ctx);
  memcpy(reply_wire, p, n); reply_n = n; reply_from = p; sends++;
  return 0;
}

/* ---- the fake file layer: the menu, tile and language families' files, the two board banks and the boot guard's two ---- */
typedef struct { uint8_t bytes[1200]; int len; size_t pos; bool writing; } File;
static File files[5][2];
static int file_error, open_fail_board, write_fail_board /* 1: half the bytes; 2: the file can't be opened for writing */;
static int kill_fail;        /* the zeros over a bank's magic: 1 the file can't be opened, 2 it takes no byte */
static int read_fail_board;  /* every read of an open board bank: 1 an error; 2 nothing, and no reason; 3 the bytes, and an error */
static bool is_board(const void *h) { return h == &files[3][0] || h == &files[3][1]; }
static size_t chunk;
static unsigned board_reads /* opens for reading: two for a bank that has no file */, board_writes, board_kills, guard_writes;
/* The volume. mounted: every file is there, stock's lstat gives the root as a directory of mode 0777 and statfs says littlefs.
 * Not mounted: every path is "no such file", lstat gives the bare mount directory, mode 0444, and statfs another file system.
 * lstat_fail and statfs_fail: that call answers -1, statfs with its numbers in the buffer, as stock's when the walk over the
 * volume fails. */
static bool mounted = true, lstat_fail, statfs_fail;
static int mount_finishes;   /* 1: the mount finishes between two calls, and the next look at the volume finds it there; 2: with its banks unreadable */
static unsigned lstats, statfss;
int re_lstat(const char *path, void *out)
{
  uint32_t st[40] = {0};
  assert(!strcmp(path, "/mnt/nand_data"));
  lstats++;
  if (mount_finishes) mounted = true;
  if (mount_finishes == 2) open_fail_board = 3;
  if (lstat_fail) { file_error = 5; return -1; }
  st[2] = 0x4000u | (mounted ? 0777u : 0444u);
  memcpy(out, st, sizeof st);
  return 0;
}
int tap_fs_statfs(const char *path, void *out)
{
  uint32_t w[16] = {0};
  assert(!strcmp(path, "/mnt/nand_data"));
  statfss++;
  w[0] = mounted ? 0x0a732923u : 0x01021994u; w[2] = 4096; w[4] = 100;
  memcpy(out, w, sizeof w);
  if (statfs_fail) { file_error = 5; return -1; }
  return 0;
}
void *tap_fs_fopen(const char *path, const char *mode)
{
  unsigned family = strstr(path, "turbo_board_guard_v1_") ? 4 : strstr(path, "turbo_board_v1_") ? 3 : strstr(path, "turbo_tiles_") ? 1 : strstr(path, "turbo_lang_") ? 2 : 0;
  size_t n = strlen(path);
  unsigned bank = (unsigned)(path[n - 5] - '0');
  assert(bank < 2);
  if (family == 3) {
    assert(!strncmp(path, "/mnt/nand_data/turbo_board_v1_", 30));
    if (open_fail_board & (1 << bank)) { file_error = 5; return NULL; }
  }
  if (!mounted) { if (family == 3 && strcmp(mode, "rb")) board_writes++; file_error = 2; return NULL; }
  File *f = &files[family][bank];
  f->pos = 0;
  if (mode[0] == 'w' && family == 3 && write_fail_board == 2) { board_writes++; write_fail_board = 0; file_error = 5; return NULL; }
  if (mode[0] == 'w') { f->writing = true; f->len = 0; if (family == 3) board_writes++; if (family == 4) guard_writes++; }
  else if (!strcmp(mode, "r+b")) {
    if (family == 3) board_kills++;
    if (f->len < 0) { file_error = 2; return NULL; }
    if (kill_fail == 1) { file_error = 5; return NULL; }
    f->writing = true;
  } else {
    assert(!strcmp(mode, "rb"));
    f->writing = false;
    if (family == 3) board_reads++;
    if (f->len < 0) { file_error = 2; return NULL; }
  }
  return f;
}
size_t tap_fs_fread(void *out, size_t size, size_t n, void *h)
{
  File *f = h; assert(size == 1 && !f->writing);
  if (is_board(h) && (read_fail_board == 1 || read_fail_board == 2)) return 0;
  size_t left = (size_t)f->len - f->pos;
  if (n > left) n = left;
  if (chunk && n > chunk) n = chunk;
  memcpy(out, f->bytes + f->pos, n); f->pos += n;
  return n;
}
size_t tap_fs_fwrite(const void *in, size_t size, size_t n, void *h)
{
  File *f = h; assert(size == 1 && f->writing);
  if (write_fail_board && f >= &files[3][0] && f <= &files[3][1]) {   /* a board bank: half written, then the error */
    size_t k = n / 2; memcpy(f->bytes + f->pos, in, k); f->pos += k; if ((int)f->pos > f->len) f->len = (int)f->pos; write_fail_board = 0; return 0;
  }
  if (kill_fail == 2 && n == 4 && is_board(h)) return 0;
  if (chunk && n > chunk) n = chunk;
  assert(f->pos + n <= sizeof f->bytes);
  memcpy(f->bytes + f->pos, in, n); f->pos += n;
  if ((int)f->pos > f->len) f->len = (int)f->pos;
  return n;
}
int tap_fs_ferror(void *p) { return is_board(p) && !((File *)p)->writing && (read_fail_board == 1 || read_fail_board == 3); }
int tap_fs_feof(void *p) { File *f = p; return f->pos == (size_t)f->len; }
/* The end of a board bank that was written: its bytes are in, then the flush (1), the sync (2) or the close (3) fails. */
static int fail_end;
static File *ending;
static int end_of(void *p, int step)
{
  ending = p;
  return fail_end == step && ending->writing && ending >= &files[3][0] && ending <= &files[3][1] ? -1 : 0;
}
int tap_fs_fflush(void *p) { return end_of(p, 1); }
int tap_fs_fileno(void *p) { ending = p; return 5; }
int tap_fs_fsync(int fd) { assert(fd == 5 && ending); return end_of(ending, 2); }
int tap_fs_fclose(void *p) { return end_of(p, 3); }
int *tap_fs_errno(void) { return &file_error; }

/* The boot guard's record of this build (board_guard_glue_test.py's test identity) in one bank, the other absent. */
static void seed_guard(unsigned count, unsigned off, unsigned clean_off, unsigned retries, unsigned layout)
{
  const TBGRecord r = {{1, 2, 3, 4, 5, 6, 7}, (uint8_t)layout, (uint8_t)count, (uint8_t)off, (uint8_t)clean_off, (uint8_t)retries};
  tbg_encode(files[4][0].bytes, &r, 7);
  files[4][0].len = TBG_BYTES; files[4][1].len = -1;
}
static TBGRecord guard_file(void)   /* the record the next start will read */
{
  uint32_t gen[2] = {0, 0}; TBGRecord r[2]; bool ok[2];
  for (unsigned b = 0; b < 2; b++) ok[b] = tbg_decode(files[4][b].bytes, files[4][b].len, &r[b], &gen[b]);
  assert(ok[0] || ok[1]);
  return r[!ok[0] || (ok[1] && gen[1] > gen[0])];
}
static void power_off(void)   /* the memory is gone, the files stay */
{
  if (timer.user) { Control *c = timer.user; if (c->board) stream_free(c->board); stream_free(c); }
  if (guard_timer.user) stream_free(guard_timer.user);
  timer = guard_timer = (HostTimer){0};
}
static void zero_counts(void)
{
  allocations = frees = live_blocks = 0; board_reads = board_writes = board_kills = guard_writes = 0; sends = 0; lstats = statfss = 0;
  records_checked = 0;
}
/* The start's decision, as the board's constructor asks for it. What the guard itself did isn't counted. */
static bool decide(void) { bool on = tb_guard_allow(); zero_counts(); return on; }

static void reset_undecided(void)
{
  CHECK(TB_TRACE || log_n == 0);
  power_off();
  memset(app, 0, sizeof app);
  m8_tail_arm(app);
  for (unsigned a = 0; a < 5; a++) for (unsigned b = 0; b < 2; b++) files[a][b] = (File){.len = -1};
  blocked = host_locked = host_unbonded = host_unconnected = host_folded = false; host_top = "com.rayneo.liteos.launcher"; stock_pref_force_sync = 0; host_ota = 0; host_random = 77; open_fail_board = write_fail_board = kill_fail = read_fail_board = 0; chunk = 0; now_ms = 100;
  mounted = true; lstat_fail = statfs_fail = false; mount_finishes = 0;
  fail_alloc_at_size = false; log_n = 0; host_boots = 0;
  zero_counts();
}
/* A start on which the board runs with the stored layout in use, the state of every test that is not about the guard. */
static void reset(void) { reset_undecided(); seed_guard(0, 0, 0, 0, TBG_LAY_USED); CHECK(decide()); }
static void seed(unsigned bank, const uint8_t *rec, size_t n, uint32_t gen)
{
  File *f = &files[3][bank];
  if (n) memcpy(f->bytes + TB_FILE_HEAD, rec, n);
  f->len = (int)tb_file_seal(f->bytes, gen, n);
}
/* A valid record of 46 + 4k bytes (k <= 17: one right page of k - 1 tiles). */
static size_t make(uint8_t *r, unsigned k, unsigned style)
{
  size_t dn; const uint8_t *d = tb_strip_default(&dn);
  memcpy(r, d, 44);
  r[TB_REC_NLEFT] = 0; r[TB_REC_NRIGHT] = k ? 1 : 0; r[TB_REC_MAIN_CLOCK] = (uint8_t)style;
  size_t n = 44;
  if (k) { r[n++] = TB_GRID_4X4; r[n++] = (uint8_t)(k - 1); r[n++] = TB_TITLE_APPS; r[n++] = TB_STATUS_TIME;
    for (unsigned i = 0; i + 1 < k; i++) { r[n++] = TB_BLK_SHORTCUT; r[n++] = (uint8_t)((i / 4) << 4 | (i % 4)); r[n++] = 0x11; r[n++] = (uint8_t)(1 + i % 13); } }
  uint16_t c = tb_crc16(r, n); r[n++] = (uint8_t)c; r[n++] = (uint8_t)(c >> 8);
  assert(!tb_record_check(r, n, 0, NULL));
  return n;
}
static uint32_t seqn = 1;
/* The token QUERY issues for client 9: tap_random's 77, or the test token (TB_CFG_TEST_TOKEN 1). */
#if TB_CFG_TEST_TOKEN
#define TOK tb_cfg_test_token(9)
#else
#define TOK 77u
#endif
/* The gate's answer for a refused op: BLOCKED, or (TB_CFG_GATE 0, no gate) what the op itself answers. */
#define GATED(r) (TB_CFG_GATE ? TB_R_BLOCKED : (r))
/* One request through tb_cfg_message; the decoded reply in *a (false when no reply was sent). */
static bool send(unsigned op, uint32_t sid, uint32_t a, uint32_t b, uint32_t c, const uint8_t *data, size_t n, TBCfgPacket *out)
{
  TBCfgPacket q = {(uint8_t)op, 0, sid, seqn++, a, b, c, data, n};
  uint8_t raw[TB_CFG_RAW_MAX], wire[TB_CFG_WIRE_MAX];
  size_t k = tb_cfg_packet(raw, sizeof raw, &q, false), w = tb_cfg_wrap(wire, sizeof wire, raw, k, false);
  assert(k && w);
  TIONativeMessage m = {.id = TIO_STOCK_MESSAGE_RNLINK, .bytes = (unsigned)w, .data = wire};
  unsigned before = sends;
  gate_asked = lock_late = false;
  tb_cfg_message(&m);
  CHECK(gate_asked == TB_CFG_GATE && !lock_late);   /* without its state the PIN lock says "not locked", so it runs first */
  if (sends == before) return false;
  static uint8_t rr[TB_CFG_RAW_MAX];
  size_t rk = tb_cfg_unwrap(reply_wire, reply_n, rr, sizeof rr, true);
  return rk && tb_cfg_decode(rr, rk, out, true) && out->seq == q.seq && out->op == op;
}
static const uint8_t *getrec(size_t *n, uint32_t *s) { return tio_board_record(n, s); }

/* Starts of the glasses, one after the other, with the real guard and the real store on the same files. A start whose board has
 * the fault ends right after the show; any other runs for 16 minutes with the phone connected and is then switched off.
 * One letter a start: S the stored layout, B the built-in one, - no board of ours; small when the start ended early. */
enum { NO_FAULT, LAYOUT_DRAWN, LAYOUT_CHECKED, BOARD };
static char one_start(unsigned fault)
{
  size_t n, dn; uint32_t s;
  power_off();
  now_ms = 28000;
  bool on = decide(), stored = false, early = false;
  if (on) {
    tio_board_record_prepare();
    stored = getrec(&n, &s) != tb_strip_default(&dn);
    early = fault == BOARD || (fault == LAYOUT_DRAWN && stored) || (fault == LAYOUT_CHECKED && records_checked);
  }
  if (!early)
    for (int i = 0; i < 16 * 60; i++) {
      now_ms += 1000;
      if (timer.user) timer.callback(&timer);
      if (guard_timer.user) guard_timer.callback(&guard_timer);
    }
  return !on ? '-' : stored ? early ? 's' : 'S' : early ? 'b' : 'B';
}
static bool starts_are(unsigned fault, const char *want)
{
  char got[32] = "";
  for (unsigned i = 0; want[i]; i++) got[i] = one_start(fault);
  if (strcmp(got, want)) printf("  starts %s, expected %s\n", got, want);
  return !strcmp(got, want);
}
/* A whole send of a record of at most 208 bytes; COMMIT's reply in *a. */
static bool send_layout(const uint8_t *r, size_t n, TBCfgPacket *a)
{
  uint32_t crc = tb_cfg_crc32(r, n);
  if (!send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, a) || a->result != TB_R_OK) return false;
  uint32_t gen = a->a;
  return send(TB_OP_BEGIN, TOK, (uint32_t)n, crc, gen, NULL, 0, a) && a->result == TB_R_OK &&
         send(TB_OP_CHUNK, TOK, 0, 0, 0, r, n, a) && a->result == TB_R_OK && send(TB_OP_COMMIT, TOK, (uint32_t)n, crc, 0, NULL, 0, a);
}

/* --replay FRAMES [SEED] [--ota-from N] [--then FRAMES2 ...]: the harness's expected trace. Boots with SEED's bank files
 * (none: a fresh partition), makes the controller as the first board show does (TB_CFG_EARLY_CONTROL 1; with 0 the first
 * message makes it), then feeds every payload of FRAMES/payloads.bin through tb_cfg_message at its t_rel_s (frames.tsv),
 * running the controller's 1 s tick in between. Each --then frame set follows in the same boot, 1 s after the set before
 * it, its times counted from there (two frame files replayed one after the other, as a harness does). Every native_log
 * line of remote_native.c goes to stdout as the firmware prints it (td_gettid() is 3 here; the firmware prints its own
 * thread id). --ota-from N sets the OTA byte before packet N of the first set. */
static int replay(int argc, char **argv)
{
  const char *dirs[8] = {argv[2]}, *seed = NULL;
  int nd = 1, ota_from = -1;
  for (int i = 3; i < argc; i++) {
    if (!strcmp(argv[i], "--ota-from") && i + 1 < argc) ota_from = atoi(argv[++i]);
    else if (!strcmp(argv[i], "--then") && i + 1 < argc && nd < 8) dirs[nd++] = argv[++i];
    else seed = argv[i];
  }
  reset();
  echo_log = true;
  char path[1024];
  for (unsigned b = 0; seed && b < 2; b++) {
    snprintf(path, sizeof path, "%s/turbo_board_v1_%u.cfg", seed, b);
    FILE *f = fopen(path, "rb");
    if (!f) continue;
    files[3][b].len = (int)fread(files[3][b].bytes, 1, sizeof files[3][b].bytes, f);
    if (fgetc(f) != EOF) printf("# seed %s truncated to %zu bytes\n", path, sizeof files[3][b].bytes);
    fclose(f);
  }
  printf("# boot seed=%s\n", seed ? "given" : "fresh");
  if (TB_CFG_EARLY_CONTROL) tio_board_record_prepare();
  static uint8_t payloads[1 << 16];
  uint32_t t0 = now_ms, next_tick = now_ms + 1000, last = now_ms;
  int k = 0;
  for (int d = 0; d < nd; d++) {
    size_t pn = 0;
    snprintf(path, sizeof path, "%s/payloads.bin", dirs[d]);
    FILE *pf = fopen(path, "rb");
    if (pf) { pn = fread(payloads, 1, sizeof payloads, pf); fclose(pf); }
    snprintf(path, sizeof path, "%s/frames.tsv", dirs[d]);
    FILE *tf = fopen(path, "r");
    char line[1024];
    if (d) { t0 = last + 1000; printf("# then set %d\n", d); }
    int kd = 0;
    while (tf && fgets(line, sizeof line, tf)) {
      if (!strncmp(line, "index", 5)) continue;
      char *col[20]; int nc = 0;
      for (char *t = strtok(line, "\t\n"); t && nc < 20; t = strtok(NULL, "\t\n")) col[nc++] = t;
      if (nc < 13) continue;
      uint32_t at = t0 + (uint32_t)(atof(col[1]) * 1000.0 + 0.5);
      size_t len = (size_t)atol(col[11]), off = (size_t)atol(col[12]);
      if (off + len > pn) { printf("# frame %d: payload outside payloads.bin\n", k); return 2; }
      while (next_tick <= at) { now_ms = next_tick; if (timer.callback) timer.callback(&timer); next_tick += 1000; }
      now_ms = last = at;
      if (d == 0 && ota_from >= 0 && kd == ota_from) { stock_pref_force_sync = 1; printf("# OTA byte set\n"); }
      printf("# packet %d %s seq=%s t=%s\n", k, col[3], col[5], col[1]);
      TIONativeMessage m = {.id = TIO_STOCK_MESSAGE_RNLINK, .bytes = (unsigned)len, .data = payloads + off};
      tb_cfg_message(&m);
      k++; kd++;
    }
    if (tf) fclose(tf);
  }
  printf("# end packets=%d\n", k);
  return 0;
}

int main(int argc, char **argv)
{
  if (argc >= 3 && !strcmp(argv[1], "--replay")) return replay(argc, argv);
  uint8_t r1[TB_REC_MAX], r2[TB_REC_MAX];
  size_t n1 = make(r1, 17, TB_STYLE_SEGMENT), n2 = make(r2, 5, TB_STYLE_DOTS), dn, n;
  const uint8_t *def = tb_strip_default(&dn);
  uint32_t s;
  TBCfgPacket a;

  /* The getter with no controller: the default, serial 0, nothing allocated, nothing read. */
  reset();
  CHECK(getrec(&n, &s) == def && n == dn && s == 0 && allocations == 0 && board_reads == 0);
  /* A controller made by another path (a settings family): no block, the default with serial 0, the trace says "other". */
  CHECK(control() && allocations == 1 && LOG("control made by=other"));
  CHECK(getrec(&n, &s) == def && s == 0 && board_reads == 0 && allocations == 1 && !find()->board);
  timer.callback(&timer);   /* the controller's tick with no block: nothing */
  CHECK(board_reads == 0 && allocations == 1);
  /* prepare: the block and the first load (both banks), serial 1, the default (nothing stored) */
  tio_board_record_prepare();
  CHECK(find()->board && allocations == 3 && frees == 1 && board_reads == 4 && live_blocks == 2);   /* the controller, the block, a scratch made and freed */
  CHECK(getrec(&n, &s) == def && s == 1 && LOG("store load by=prepare bank0=0 bank1=0 ready=1"));
  tio_board_record_prepare();   /* once only */
  CHECK(board_reads == 4 && live_blocks == 2);

  /* prepare from the board with nothing made yet: "control made by=board"; a stored record is served at once */
  reset(); seed(1, r1, n1, 4);
  tio_board_record_prepare();
  CHECK(LOG("control made by=board") && NOLOG("control made by=other"));
  const uint8_t *p = getrec(&n, &s);
  CHECK(n == n1 && !memcmp(p, r1, n1) && s == 1 && p == find()->board->slot[1] + TB_FILE_HEAD);
  CHECK(LOG("record serial=1 len=") && LOG("fgen=4"));

  /* A transfer through tb_cfg_message (test token off: tap_random 77), the reply built in the block's area. */
  CHECK(send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && a.result == TB_R_OK && a.sid == TOK && a.a == 4 && a.b == (n1 | TB_CFG_SONG));
  CHECK(a.c == (1024u | 2u << 16 | 1u << 26));   /* the most a record may have, the record version, and the guard's count: this start's mark */
  CHECK(reply_from == find()->board->reply + TB_CFG_RAW_MAX && host_boots == 1);
  uint32_t crc = tb_cfg_crc32(r2, n2);
  CHECK(send(TB_OP_BEGIN, TOK, (uint32_t)n2, crc, 4, NULL, 0, &a) && a.result == TB_R_OK);
  CHECK(send(TB_OP_CHUNK, TOK, 0, 0, 0, r2, n2, &a) && a.result == TB_R_OK && a.a == n2);
  CHECK(getrec(&n, &s) && n == n1 && s == 1);                 /* still r1 while staged */
  CHECK(send(TB_OP_COMMIT, TOK, (uint32_t)n2, crc, 0, NULL, 0, &a) && a.result == TB_R_OK && a.a == 5);
  p = getrec(&n, &s);
  CHECK(n == n2 && !memcmp(p, r2, n2) && s == 2 && find()->board->active == 0);
  CHECK(files[3][0].len == (int)(n2 + 16) && !memcmp(files[3][0].bytes + 12, r2, n2) && files[3][1].len == (int)(n1 + 16));
  CHECK(LOG("record serial=2") && LOG("by=message"));
  /* GET: the bytes in the reply and in the trace */
  CHECK(send(TB_OP_GET, TOK, 0, 0, 0, NULL, 0, &a) && a.result == TB_R_OK && a.b == n2 && a.length == n2 && !memcmp(a.data, r2, n2));
  CHECK(LOG("cfg get off=0 data="));
  /* the OTA byte: BEGIN, COMMIT and RESET BLOCKED */
  stock_pref_force_sync = 1;
  CHECK(send(TB_OP_BEGIN, TOK, (uint32_t)n1, 0, 5, NULL, 0, &a) && a.result == TB_R_BLOCKED);
  CHECK(send(TB_OP_RESET, TOK, 0, 0, 5, NULL, 0, &a) && a.result == TB_R_BLOCKED);
  stock_pref_force_sync = 0;
  /* the gate shut (an OTA status, the PIN lock): BLOCKED, nothing allocated */
  blocked = true;
  unsigned al = allocations;
  CHECK(send(TB_OP_GET, TOK, 0, 0, 0, NULL, 0, &a) && a.result == GATED(TB_R_OK) && allocations == al && reply_from == find()->board->reply + TB_CFG_RAW_MAX);
  blocked = false; host_locked = true;
  CHECK(send(TB_OP_GET, TOK, 0, 0, 0, NULL, 0, &a) && a.result == GATED(TB_R_OK));
  host_locked = false;
  /* The gate's trace line names the first failing condition, in gate_top()'s order (harness request; TB_TRACE). */
#if TB_CFG_GATE && TB_TRACE
  {
    static const char *const want[] = {"refused=ota gate_ota=1 ota_byte=0 top=- op=5", "refused=bonded", "refused=connection", "refused=folded", "refused=pin",
                                       "refused=top gate_ota=0 ota_byte=0 top=com.rayneo.liteos.ota op=5",
                                       "refused=top gate_ota=0 ota_byte=0 top=- op=5"};
    for (unsigned k = 0; k < 7; k++) {
      blocked = k == 0; host_unbonded = k <= 1; host_unconnected = k <= 2; host_folded = k <= 3; host_locked = k <= 4;
      host_top = k == 5 ? "com.rayneo.liteos.ota" : k == 6 ? NULL : "com.rayneo.liteos.launcher";
      log_n = 0;
      CHECK(send(TB_OP_GET, TOK, 0, 0, 0, NULL, 0, &a) && a.result == TB_R_BLOCKED && LOG(want[k]) && LOG("tid=3"));
    }
    blocked = true; stock_pref_force_sync = 1; log_n = 0;   /* both OTA readings, told apart */
    CHECK(send(TB_OP_GET, TOK, 0, 0, 0, NULL, 0, &a) && a.result == TB_R_BLOCKED && LOG("refused=ota gate_ota=1 ota_byte=1"));
    stock_pref_force_sync = 0;
    blocked = host_unbonded = host_unconnected = host_folded = host_locked = false; host_top = "com.rayneo.liteos.launcher";
    log_n = 0;
    CHECK(send(TB_OP_GET, TOK, 0, 0, 0, NULL, 0, &a) && a.result == TB_R_OK && NOLOG("cfg gate"));
  }
#endif
  /* RESET: the default with the block's serial */
  CHECK(send(TB_OP_RESET, TOK, 0, 0, 5, NULL, 0, &a) && a.result == TB_R_OK && a.a == 6);
  CHECK(getrec(&n, &s) == def && s == 3 && files[3][1].len == 16);
  /* the token expires on the controller's tick */
  now_ms += TB_CFG_TOKEN_MS; timer.callback(&timer);
  CHECK(find()->board->session.token == 0);
  CHECK(send(TB_OP_GET, TOK, 0, 0, 0, NULL, 0, &a) && a.result == TB_R_SESSION);

  /* A failed write: the bank's magic zeroed through "r+b"; the record stays. */
  reset(); seed(0, r1, n1, 3); tio_board_record_prepare();
  CHECK(send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && a.a == 3);
  write_fail_board = 1;
  crc = tb_cfg_crc32(r2, n2);
  CHECK(send(TB_OP_BEGIN, TOK, (uint32_t)n2, crc, 3, NULL, 0, &a) && send(TB_OP_CHUNK, TOK, 0, 0, 0, r2, n2, &a));
  CHECK(send(TB_OP_COMMIT, TOK, (uint32_t)n2, crc, 0, NULL, 0, &a) && a.result == TB_R_STORAGE && a.b == 0);
  CHECK(board_kills == 1 && !memcmp(files[3][1].bytes, "\0\0\0\0", 4));
  p = getrec(&n, &s); CHECK(n == n1 && !memcmp(p, r1, n1));
  /* the file can't be made and there is none: nothing to zero, so nothing is stored, and that is known */
  files[3][1].len = -1; write_fail_board = 2;
  CHECK(send(TB_OP_BEGIN, TOK, (uint32_t)n2, crc, 3, NULL, 0, &a) && send(TB_OP_CHUNK, TOK, 0, 0, 0, r2, n2, &a));
  CHECK(send(TB_OP_COMMIT, TOK, (uint32_t)n2, crc, 0, NULL, 0, &a) && a.result == TB_R_STORAGE && a.b == 0 && find()->board->ready);
  /* the kill fails too, at the open or at the write: b = 1, not ready, the next QUERY reloads */
  for (int how = 1; how <= 2; how++) {
    write_fail_board = 1; kill_fail = how;
    CHECK(send(TB_OP_BEGIN, TOK, (uint32_t)n2, crc, 3, NULL, 0, &a) && send(TB_OP_CHUNK, TOK, 0, 0, 0, r2, n2, &a));
    CHECK(send(TB_OP_COMMIT, TOK, (uint32_t)n2, crc, 0, NULL, 0, &a) && a.result == TB_R_STORAGE && a.b == 1 && !find()->board->ready);
    kill_fail = 0;
    unsigned before = board_reads;
    CHECK(send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && a.result == TB_R_OK && board_reads == before + 2 && find()->board->ready);
    p = getrec(&n, &s); CHECK(n == n1 && !memcmp(p, r1, n1));
  }
  /* The bytes go in, then the flush, the sync or the close fails, for the layout and for the zeros over its magic: not
   * stored, and not known to be gone either. */
  for (fail_end = 1; fail_end <= 3; fail_end++) {
    CHECK(send(TB_OP_BEGIN, TOK, (uint32_t)n2, crc, 3, NULL, 0, &a) && send(TB_OP_CHUNK, TOK, 0, 0, 0, r2, n2, &a) && a.result == TB_R_OK);
    CHECK(send(TB_OP_COMMIT, TOK, (uint32_t)n2, crc, 0, NULL, 0, &a) && a.result == TB_R_STORAGE && a.b == 1 && !find()->board->ready);
    CHECK(send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && a.result == TB_R_OK && a.a == 3);
    p = getrec(&n, &s); CHECK(n == n1 && !memcmp(p, r1, n1));
  }
  fail_end = 0;

  /* The real read: an oversize file (1,041 bytes) is bad; reads in small pieces; an unreadable bank and the 10 s retry. */
  reset(); seed(0, r1, n1, 3); seed(1, r2, n2, 9);
  files[3][1].len = 1041; memset(files[3][1].bytes + n2 + 16, 0, 1041 - (n2 + 16));
  chunk = 7;
  tio_board_record_prepare();
  p = getrec(&n, &s); CHECK(n == n1 && !memcmp(p, r1, n1) && find()->board->file_gen == 3 && LOG("bank0=3 bank1=2"));
  reset(); seed(0, r1, n1, 3); seed(1, r2, n2, 9); open_fail_board = 2;
  tio_board_record_prepare();
  CHECK(!find()->board->ready && LOG("bank1=1"));
  p = getrec(&n, &s); CHECK(n == n1 && !memcmp(p, r1, n1) && s == 1);   /* what it has */
  CHECK(send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && a.result == TB_R_STORAGE);
  open_fail_board = 0;
  unsigned rd = board_reads;
  for (int i = 0; i < 9; i++) timer.callback(&timer);
  CHECK(board_reads == rd && !find()->board->ready);
  timer.callback(&timer);
  CHECK(board_reads == rd + 2 && find()->board->ready && LOG("store load by=retry"));
  p = getrec(&n, &s); CHECK(n == n2 && !memcmp(p, r2, n2) && s == 2);   /* the retry swapped to the newer bank */

  /* Files that open and then can't be read are unreadable, not damaged: damaged ones would mean that no layout is stored, and
   * the guard's record would lose the one in use. Once they can be read, it is there. */
  for (int how = 1; how <= 3; how++) {
    reset(); seed(0, r1, n1, 3); seed(1, r2, n2, 9); read_fail_board = how;
    tio_board_record_prepare();
    CHECK(!find()->board->ready && LOG("bank0=1 bank1=1 ready=0") && getrec(&n, &s) == def);
    CHECK(guard_writes == 0 && guard_file().layout == TBG_LAY_USED);
    read_fail_board = 0;
    for (int i = 0; i < 10; i++) timer.callback(&timer);
    p = getrec(&n, &s); CHECK(find()->board->ready && n == n2 && !memcmp(p, r2, n2));
  }

  /* Storage that is not mounted yet is not "nothing stored": the built-in layout is drawn, no op is accepted and nothing is
   * written, by either way to a first load. The timer finds the volume later, and the newest stored layout goes in. */
  for (int by_message = 0; by_message < 2; by_message++) {
    reset(); mounted = false; seed(0, r1, n1, 6); seed(1, r2, n2, 7);
    if (!by_message) tio_board_record_prepare();
    CHECK(send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && a.result == TB_R_STORAGE && a.sid == 0);
    CHECK(send(TB_OP_BEGIN, TOK, (uint32_t)n1, tb_cfg_crc32(r1, n1), 0, NULL, 0, &a) && a.result == TB_R_SESSION);
    CHECK(send(TB_OP_RESET, TOK, 0, 0, 0, NULL, 0, &a) && a.result == TB_R_SESSION);
    CHECK(!find()->board->ready && board_writes == 0 && board_kills == 0 && LOG("bank0=1 bank1=1 ready=0"));
    CHECK(getrec(&n, &s) == def && n == dn && s == 1);
    mounted = true;
    for (int i = 0; i < 9; i++) timer.callback(&timer);
    CHECK(!find()->board->ready);
    timer.callback(&timer);
    p = getrec(&n, &s); CHECK(find()->board->ready && n == n2 && !memcmp(p, r2, n2) && s == 2);
    CHECK(send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && a.result == TB_R_OK && a.a == 7 && a.b == (n2 | TB_CFG_SONG));
  }
  /* The mount finishes right after the open that found no file: the stored layout is read, not taken for "nothing stored". */
  for (unsigned bank = 0; bank < 2; bank++) {
    reset(); mounted = false; mount_finishes = 1; seed(bank, r1, n1, 6);
    tio_board_record_prepare();
    p = getrec(&n, &s); CHECK(mounted && find()->board->ready && n == n1 && !memcmp(p, r1, n1) && s == 1);
    CHECK(send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && a.result == TB_R_OK && a.a == 6 && a.b == (n1 | TB_CFG_SONG));
  }
  reset(); mounted = false; mount_finishes = 2; seed(0, r1, n1, 6);   /* and one that can't be read then is not "nothing stored" */
  tio_board_record_prepare();
  CHECK(mounted && !find()->board->ready && getrec(&n, &s) == def && LOG("bank0=1 bank1=1 ready=0"));
  /* Mounted with nothing stored: ready, generation 0. lstat alone answers; statfs, a walk over the volume, is not asked, so one
   * that fails changes nothing. Only when lstat has no answer does statfs decide. */
  for (int k = 0; k < 4; k++) {
    reset(); statfs_fail = k == 1 || k == 3; lstat_fail = k >= 2;
    tio_board_record_prepare();
    CHECK(find()->board->ready == (k < 3) && lstats == 2 && statfss == (k < 2 ? 0u : 2u));
    CHECK(send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && a.result == (k < 3 ? TB_R_OK : TB_R_STORAGE) && a.a == 0 && a.b == (k < 3 ? TB_CFG_SONG : 0u));
    CHECK(getrec(&n, &s) == def && s == 1 && board_writes == 0);
  }

#if !TB_CFG_TEST_TOKEN
  /* A random number 0 gives token 1, and it is accepted: 0 would be "no token". */
  reset(); host_random = 0;
  CHECK(send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && a.result == TB_R_OK && a.sid == 1);
  CHECK(a.a == 0 && a.b == TB_CFG_SONG && a.c == (1024u | 2u << 16 | 1u << 26));
  CHECK(send(TB_OP_GET, 1, 0, 0, 0, NULL, 0, &a) && a.result == TB_R_OK && a.b == 0);
  CHECK(send(TB_OP_GET, 0, 0, 0, 0, NULL, 0, &a) && a.result == TB_R_SESSION);
#endif

  /* The first start of a build: the guard's record knows of no layout. With nothing stored the two files are looked for once
   * and nothing is written; the board sees serial 0. */
  reset_undecided(); seed_guard(0, 0, 0, 0, TBG_LAY_NONE); CHECK(decide());
  tio_board_record_prepare(); tio_board_record_prepare();
  CHECK(board_reads == 4 && guard_writes == 0 && records_checked == 0 && guard_file().layout == TBG_LAY_NONE);
  CHECK(getrec(&n, &s) == def && s == 0);
  /* With a layout stored, the record says that it is in use before it is checked and drawn. */
  reset_undecided(); seed_guard(0, 0, 0, 0, TBG_LAY_NONE); seed(1, r1, n1, 4); CHECK(decide());
  tio_board_record_prepare();
  CHECK(board_reads == 6 && guard_writes == 1 && records_checked == 1 && guard_file().layout == TBG_LAY_USED && guard_file().count == 1);
  p = getrec(&n, &s); CHECK(n == n1 && !memcmp(p, r1, n1) && s != 0);
  tio_board_record_prepare();
  CHECK(board_reads == 6 && guard_writes == 1);

  /* The layout is set aside: the show opens no layout file and asks nothing about the volume, now and at a later show; the
   * controller's timer neither. The block is there, so the last app is remembered. */
  reset_undecided(); seed_guard(1, 0, 0, 0, TBG_LAY_SUSPENDED); seed(0, r1, n1, 3); CHECK(decide());
  tio_board_record_prepare(); tio_board_record_prepare();
  for (int i = 0; i < 20; i++) timer.callback(&timer);
  CHECK(find()->board && !find()->board->loaded && board_reads == 0 && lstats == 0 && statfss == 0);
  tio_board_last_app_set(TB_APP_CAMERA);
  CHECK(tio_board_last_app() == TB_APP_CAMERA && getrec(&n, &s) == def && s == 0);
  /* The phone can read it. It is not checked then either, and the board sees no change. */
  CHECK(send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && a.result == TB_R_OK && a.a == 3 && (a.b & 0xffffu) == n1 && board_reads == 3);
  CHECK(send(TB_OP_GET, TOK, 0, 0, 0, NULL, 0, &a) && a.result == TB_R_OK && a.length == n1 && !memcmp(a.data, r1, n1));
  tio_board_record_prepare();
  CHECK(board_reads == 3 && records_checked == 0 && guard_writes == 0 && getrec(&n, &s) == def && s == 0 && tio_board_last_app() == TB_APP_CAMERA);

  /* A message before the guard's decision reads the files, unchecked. The board's show comes after the decision: with the
   * layout in use it loads again, with the check; with the layout set aside it doesn't. */
  for (int aside = 0; aside < 2; aside++) {
    reset_undecided(); seed_guard(0, 0, 0, 0, aside ? TBG_LAY_SUSPENDED : TBG_LAY_USED); seed(0, r1, n1, 3);
    CHECK(send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && a.result == TB_R_OK && (a.b & 0xffffu) == n1);
    CHECK(board_reads == 3 && records_checked == 0 && getrec(&n, &s) == def && s == 0);
    /* The guard's record is not known yet, so a RESET is refused before it writes anything. */
    CHECK(send(TB_OP_RESET, TOK, 0, 0, 3, NULL, 0, &a) && a.result == TB_R_STORAGE && a.b == 0 && board_writes == 0 && board_kills == 0 && guard_writes == 0);
    CHECK(decide());
    tio_board_record_prepare();
    p = getrec(&n, &s);
    CHECK(board_reads == (aside ? 0u : 3u) && records_checked == (aside ? 0u : 1u) && (aside ? p == def && s == 0 : n == n1 && !memcmp(p, r1, n1) && s != 0));
  }

  /* The boot guard has the board off: the layout that may have switched it off can be read and removed, and no other is taken.
   * Nothing is checked on such a start, and a RESET gives the board one try at the next one. */
  reset_undecided(); seed_guard(TBG_K, TBG_OFF_CRASH, 0, 0, TBG_LAY_SUSPENDED); seed(0, r1, n1, 3); CHECK(!decide());
  crc = tb_cfg_crc32(r2, n2);
  CHECK(send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && a.result == TB_R_OK && a.a == 3);
  CHECK(a.b == (n1 | 1u << 16 | 1u << 17 | TB_CFG_SONG) && a.c == (1024u | 2u << 16 | 1u << 24 | 3u << 26));   /* set aside, not on; off after crashes, count 3 */
  CHECK(send(TB_OP_BEGIN, TOK, (uint32_t)n2, crc, 3, NULL, 0, &a) && a.result == TB_R_BLOCKED && a.a == 1);
  CHECK(send(TB_OP_CHUNK, TOK, 0, 0, 0, r2, n2, &a) && a.result == TB_R_ORDER);
  CHECK(send(TB_OP_COMMIT, TOK, (uint32_t)n2, crc, 0, NULL, 0, &a) && a.result == TB_R_BLOCKED && a.a == 1);
  CHECK(send(TB_OP_GET, TOK, 0, 0, 0, NULL, 0, &a) && a.result == TB_R_OK && a.length == n1 && !memcmp(a.data, r1, n1));
  CHECK(board_writes == 0 && guard_writes == 0);
  CHECK(send(TB_OP_RESET, TOK, 0, 0, 3, NULL, 0, &a) && a.result == TB_R_OK && a.a == 4);
  CHECK(board_writes == 1 && guard_writes == 1 && board_kills == 1 && memcmp(files[3][0].bytes, "TBF1", 4));
  CHECK(records_checked == 0 && getrec(&n, &s) == def && s == 0);
  CHECK(send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && a.b == (1u << 17 | TB_CFG_SONG) && a.c == (1024u | 2u << 16 | 2u << 26));   /* back at the next start */
  CHECK(starts_are(NO_FAULT, "BB"));

  /* Without anyone at the phone. A layout that ends each start it is drawn or checked on: three starts, then the built-in layout
   * for good, and never without the board. The layout stays in its file. */
  for (unsigned fault = LAYOUT_DRAWN; fault <= LAYOUT_CHECKED; fault++) {
    reset_undecided(); seed_guard(0, 0, 0, 0, TBG_LAY_NONE); seed(0, r1, n1, 3);
    CHECK(starts_are(fault, "sssBBBBBBBBBBBBBBBBB"));
    TBGRecord g = guard_file();
    CHECK(g.layout == TBG_LAY_SUSPENDED && g.count == 0 && !g.off && files[3][0].len == (int)(n1 + 16) && !memcmp(files[3][0].bytes + 12, r1, n1));
    /* The phone hears it, sends another layout, and that one is in use from now on. The bad one is not even checked again. */
    CHECK(one_start(fault) == 'B' && send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && a.b == (n1 | 1u << 16 | TB_CFG_SONG) && getrec(&n, &s) == def);
    CHECK(send_layout(r2, n2, &a) && a.result == TB_R_OK && a.a == 4);
    p = getrec(&n, &s); CHECK(n == n2 && !memcmp(p, r2, n2) && s != 0);
    CHECK(memcmp(files[3][0].bytes, "TBF1", 4) && starts_are(NO_FAULT, "SSS") && records_checked == 1);
    /* Sent again, the bad one gets three starts, as the first time, and a RESET ends it for good. */
    CHECK(send_layout(r1, n1, &a) && a.result == TB_R_OK && starts_are(fault, "sssB"));
    CHECK(send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && send(TB_OP_RESET, TOK, 0, 0, a.a, NULL, 0, &a) && a.result == TB_R_OK);
    CHECK(getrec(&n, &s) == def && starts_are(fault, "BBBB") && guard_file().layout == TBG_LAY_NONE);
  }
  /* A board that fails with any layout: four starts with a layout stored and three without, then RayNeo's dashboard, with the
   * guard's two tries after three clean starts each. */
  reset_undecided(); seed_guard(0, 0, 0, 0, TBG_LAY_NONE); seed(0, r1, n1, 3);
  CHECK(starts_are(BOARD, "sssb---b---b--------"));
  reset_undecided(); seed_guard(0, 0, 0, 0, TBG_LAY_NONE);
  CHECK(starts_are(BOARD, "bbb---b---b---------"));
  /* A layout that works stays, and so does the built-in one. The guard's record is written twice a start, mark and clear. */
  reset_undecided(); seed_guard(0, 0, 0, 0, TBG_LAY_USED); seed(0, r1, n1, 3);
  CHECK(starts_are(NO_FAULT, "SSSSSSSSSS") && guard_writes == 1 && board_writes == 0);   /* the clear; the mark came before the count */
  reset_undecided(); seed_guard(0, 0, 0, 0, TBG_LAY_NONE);
  CHECK(starts_are(NO_FAULT, "BBBBBBBBBB") && guard_writes == 1 && board_writes == 0);

  /* The gate closes in the middle of a transfer: the PIN lock, then the OTA status a cancelled update leaves, with the OTA byte
   * already clear. Nothing goes on while it is closed, and nothing is lost: open again before the token's 120 s, the transfer
   * ends as usual. Later than that it is gone. */
  for (int late = 0; late < 2; late++) {
    reset(); seed(0, r1, n1, 3); tio_board_record_prepare();
    size_t half = n2 / 2;
    CHECK(send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && a.result == TB_R_OK);
    CHECK(send(TB_OP_BEGIN, TOK, (uint32_t)n2, crc, 3, NULL, 0, &a) && send(TB_OP_CHUNK, TOK, 0, 0, 0, r2, half, &a) && a.a == half);
    now_ms += 1000; timer.callback(&timer);
#if TB_CFG_GATE
    for (int why = 0; why < 2; why++) {
      host_locked = !why; host_ota = why ? 2 : 0;
      CHECK(send(TB_OP_CHUNK, TOK, (uint32_t)half, 0, 0, r2 + half, n2 - half, &a) && a.result == TB_R_BLOCKED);
      CHECK(send(TB_OP_COMMIT, TOK, (uint32_t)n2, crc, 0, NULL, 0, &a) && a.result == TB_R_BLOCKED && board_writes == 0);
      timer.callback(&timer);
    }
    host_ota = 0;
#endif
    now_ms += late ? TB_CFG_TOKEN_MS - 1000 : TB_CFG_TOKEN_MS - 1001;
    CHECK(send(TB_OP_CHUNK, TOK, (uint32_t)half, 0, 0, r2 + half, n2 - half, &a) && a.result == (late ? TB_R_SESSION : TB_R_OK));
    CHECK(send(TB_OP_COMMIT, TOK, (uint32_t)n2, crc, 0, NULL, 0, &a) && a.result == (late ? TB_R_SESSION : TB_R_OK));
    p = getrec(&n, &s);
    CHECK(late ? n == n1 && !memcmp(p, r1, n1) && board_writes == 0 : n == n2 && !memcmp(p, r2, n2));
  }

  /* The last-app memory: a byte in the block. Without a controller or a block it is 0, and setting it makes neither. */
  reset();
  CHECK(tio_board_last_app() == 0);
  tio_board_last_app_set(TB_APP_CAMERA);
  CHECK(!timer.user && allocations == 0 && tio_board_last_app() == 0);
  CHECK(control() && !find()->board);
  tio_board_last_app_set(TB_APP_CAMERA);
  CHECK(allocations == 1 && !find()->board && tio_board_last_app() == 0);
  tio_board_record_prepare();
  CHECK(tio_board_last_app() == 0 && tb_app_rememberable(TB_APP_CAMERA) && tb_app_rememberable(TB_APP_NONE));
  tio_board_last_app_set(TB_APP_CAMERA);
  CHECK(tio_board_last_app() == TB_APP_CAMERA);
  unsigned refused = 0;   /* a name it must not remember leaves it; 0 clears it */
  for (unsigned id = 1; id < 256 && !refused; id++) if (!tb_app_rememberable(id)) refused = id;
  CHECK(refused != 0);
  tio_board_last_app_set(refused);
  CHECK(tio_board_last_app() == TB_APP_CAMERA);
  tio_board_last_app_set(TB_APP_NONE);
  CHECK(tio_board_last_app() == 0);

  /* No heap for the block: no block, STORAGE on the stack; the getter still serves the default. */
  reset(); fail_alloc_at_size = true; fail_size = sizeof(TBCfgBlock);
  CHECK(send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && a.result == TB_R_STORAGE && find() && !find()->board && LOG("store block none=heap"));
  CHECK(getrec(&n, &s) == def && s == 0);
  /* The gate shut before any block exists: BLOCKED from the stack, nothing made (no gate: the controller, the block, OK). */
  reset(); blocked = true;
#if TB_CFG_GATE
  CHECK(send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && a.result == TB_R_BLOCKED && allocations == 0 && !find());
#else
  CHECK(send(TB_OP_QUERY, 0, 0, 0, 9, NULL, 0, &a) && a.result == TB_R_OK && find() && find()->board);
#endif
  blocked = false;

  /* The message goes on to the remote's families after tb_cfg_message (menu10.c m8_hook_message): they leave every board op
   * alone, one of 74 bytes, the size of their own messages, included. No second reply, nothing made. */
  reset();
  for (unsigned op = 0; op < TB_OPS; op++) {
    uint8_t wire[TB_CFG_WIRE_MAX], raw[TB_CFG_RAW_MAX];
    TBCfgPacket q = {(uint8_t)op, 0, op == TB_OP_QUERY ? 0u : TOK, 1, 0, 0, 0, op == TB_OP_CHUNK ? r2 : NULL, op == TB_OP_CHUNK ? 16 : 0};
    size_t k = tb_cfg_packet(raw, sizeof raw, &q, false), w = tb_cfg_wrap(wire, sizeof wire, raw, k, false);
    CHECK(op == TB_OP_CHUNK ? w > TB_CFG_WIRE_MIN : w == TB_CFG_WIRE_MIN);
    TIONativeMessage m = {.id = TIO_STOCK_MESSAGE_RNLINK, .bytes = (unsigned)w, .data = wire};
    tgr_native_message(&m);
    CHECK(sends == 0 && allocations == 0 && board_reads == 0);
  }
  /* Other families' messages pass untouched: no lock call, nothing made, no reply. A bad board packet: traced, no reply. */
  reset();
  {
    uint8_t wire[TB_CFG_WIRE_MAX], raw[TB_CFG_RAW_MAX];
    TBCfgPacket q = {TB_OP_QUERY, 0, 0, 1, 0, 0, 1, NULL, 0};
    size_t k = tb_cfg_packet(raw, sizeof raw, &q, false), w = tb_cfg_wrap(wire, sizeof wire, raw, k, false);
    memcpy(wire + 6, "TCM:", 4);
    TIONativeMessage m = {.id = TIO_STOCK_MESSAGE_RNLINK, .bytes = (unsigned)w, .data = wire};
    tb_cfg_message(&m);
    CHECK(host_boots == 0 && allocations == 0 && sends == 0);
    memcpy(wire + 6, "TBS:", 4); m.id = 2; tb_cfg_message(&m);
    CHECK(host_boots == 0 && sends == 0);
    m.id = TIO_STOCK_MESSAGE_RNLINK; wire[20] ^= 1;   /* a hex digit changed: the CRC fails after the tag matched */
    if (wire[20] < '0' || (wire[20] > '9' && wire[20] < 'a') || wire[20] > 'f') wire[20] = '0';
    tb_cfg_message(&m);
    CHECK(host_boots == 1 && sends == 0 && allocations == 0 && LOG("cfg refused=codec"));
  }
  reset();
  CHECK(live_blocks == 0);
  if (fails) { printf("board_store_native_test: %d of %d checks FAILED\n", fails, checks); return 1; }
  printf("board_store_native_test: all %d checks passed\n", checks);
  return 0;
}
