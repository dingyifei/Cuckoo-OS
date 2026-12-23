/* The board's boot guard, the glue. The state machine is pure,
 * in tb_guard.h, host-tested in tests/board_guard_test.c.
 *
 * tb_guard_allow runs from m8_hook_board_ctor, after the fill check and before tail_arm, on the launcher's LVGL thread. It
 * decides once per boot: the first call makes a heap state owned by a 1 s LVGL timer (the module has no RAM of its own), reads
 * the record, writes the mark and returns whether the board may arm. A later call in the same boot (a new BoardView after an
 * init failure) finds that state by walking the LVGL timer list for this file's tick, as remote_native.c finds its control,
 * and returns the same answer with no new count or write. The stored layout's state (tb_guard_layout and the three after it)
 * is read and written on that same state, the copy the tick writes from, so a later clear keeps it. The tick clears the mark
 * once the boot has run TBG_N_MS since the arm (stream_tick, the monotonic clock: compared on every run, so the first run
 * after a wake counts), then slows to 10 min.
 *
 * The files follow lock_files.inc: fopen "wb", fwrite, fflush, fsync, fclose, every result checked; a read tells ENOENT from
 * a failure. The decision and the clear each have one plain line, only with TB_TRACE (0 on the device). */
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include <string.h>
#include "board.h"
#include "tb_guard.h"
#include "../stock_layout.h"

/* Test switches (emulator proof runs only): 1 = a fault (read of address 0x10, a MemManage fault) at the first tick after a
 * board-on decision, i.e. on the LVGL thread right after the first show; 2 = the same fault 20 s after the arm; 3 = a hang of
 * the LVGL thread at the first tick; 4 = the fault of 1, only while a stored layout is in use: a layout that crashes the
 * board. TB_GUARD_TEST_N_MS shortens N (and the off boots' link time to N/5). */
#ifndef TB_GUARD_TEST
#define TB_GUARD_TEST 0
#endif
#if (TB_GUARD_TEST || defined(TB_GUARD_TEST_N_MS)) && !TIO_EMU_ONLY
#error "TB_GUARD_TEST and TB_GUARD_TEST_N_MS are emulator test switches: refused unless the tree is emuOnly"
#endif
#if TB_GUARD_TEST != 0 && TB_GUARD_TEST != 1 && TB_GUARD_TEST != 2 && TB_GUARD_TEST != 3 && TB_GUARD_TEST != 4
#error "TB_GUARD_TEST is 0, 1, 2, 3 or 4"
#endif
#ifdef TB_GUARD_TEST_N_MS
#define TBG_N_MS ((uint32_t)(TB_GUARD_TEST_N_MS))
#define TBG_LINK_MS (TBG_N_MS / 5u)
#else
#define TBG_N_MS TBG_N_MS_RELEASE
#define TBG_LINK_MS TBG_LINK_MS_RELEASE
#endif
#define TBG_MAGIC 0x54424731u        /* "TBG1" */
#define TBG_TICK_MS 1000u
#define TBG_RETRY_MS 60000u
#define TBG_IDLE_MS 600000u

extern void *tap_fs_fopen(const char *, const char *);
extern size_t tap_fs_fread(void *, size_t, size_t, void *), tap_fs_fwrite(const void *, size_t, size_t, void *);
extern int tap_fs_ferror(void *), tap_fs_feof(void *), tap_fs_fflush(void *), tap_fs_fileno(void *), tap_fs_fclose(void *);
extern int tap_fs_fsync(int), *tap_fs_errno(void), tap_fs_statfs(const char *, void *);
extern void *stream_memalign(size_t, size_t);
extern void stream_free(void *);
extern void *stream_timer_create(void (*)(void *), uint32_t, void *), *stream_timer_next(void *);
extern void stream_timer_period(void *, uint32_t);
extern uint32_t stream_tick(void);
extern void native_log(unsigned, unsigned, unsigned, unsigned, const char *, ...);
extern void *nav_monitors(void), *nav_link(void *);
extern bool nav_bonded(void *);
extern int nav_connection(unsigned);

#if TB_TRACE
#define TGLOG(...) native_log(1, 0, 0, 0, __VA_ARGS__)
#else
static inline void tbg_no_log(const char *f, ...) { (void)f; }
#define TGLOG(...) tbg_no_log(__VA_ARGS__)
#endif

typedef struct {
  uint32_t magic;
  void *timer;
  uint8_t decided, load, done, pad;
  uint32_t arm_ms, last_ms, link_ms;
  uint16_t logged, pad2;   /* the board's failure events logged this boot, one bit per pair */
  TBGRecord rec;
  TBGStored st;
} TBGState;

/* ---- files ---- */
static const char *const tbg_paths[] = {"/mnt/nand_data/turbo_board_guard_v1_0.cfg", "/mnt/nand_data/turbo_board_guard_v1_1.cfg"};
#define TBG_NAND_DATA "/mnt/nand_data"
#define TBG_LFS_MAGIC 0x0a732923u   /* NuttX LITTLEFS_SUPER_MAGIC, statfs f_type (lock_native.c store_mounted) */
static bool tbg_mounted(void) { uint32_t w[16] = {0}; return !tap_fs_statfs(TBG_NAND_DATA, w) && w[0] == TBG_LFS_MAGIC && w[2] && w[4]; }
static int tbg_file_read(void *ctx, unsigned bank, uint8_t *p, size_t cap) {
  (void)ctx;
  if (bank > 1 || cap != TBG_BYTES + 1) return -1;
  void *f = tap_fs_fopen(tbg_paths[bank], "rb");
  if (!f) return *tap_fs_errno() == 2 ? 0 : -1;
  size_t used = 0;
  bool ok = true;
  while (used < cap) {
    size_t n = tap_fs_fread(p + used, 1, cap - used, f);
    if (n > cap - used || tap_fs_ferror(f)) { ok = false; break; }
    used += n;
    if (tap_fs_feof(f)) break;
    if (!n) { ok = false; break; }
  }
  if (tap_fs_fclose(f)) ok = false;
  /* an existing empty file reads as damaged (1 byte of zero length is not a record), not as missing */
  if (ok && !used) { p[0] = 0; return 1; }
  return ok ? (int)used : -1;
}
static bool tbg_file_write(void *ctx, unsigned bank, const uint8_t *p, size_t n) {
  (void)ctx;
  if (bank > 1 || n != TBG_BYTES) return false;
  void *f = tap_fs_fopen(tbg_paths[bank], "wb");
  if (!f) return false;
  size_t used = 0;
  bool ok = true;
  while (used < n) {
    size_t k = tap_fs_fwrite(p + used, 1, n - used, f);
    if (!k || k > n - used || tap_fs_ferror(f)) { ok = false; break; }
    used += k;
  }
  if (ok && tap_fs_fflush(f)) ok = false;
  if (ok) { int fd = tap_fs_fileno(f); if (fd < 0 || tap_fs_fsync(fd)) ok = false; }
  if (tap_fs_fclose(f)) ok = false;
  return ok;
}
static const TBGIO tbg_io = {NULL, tbg_file_read, tbg_file_write};

/* ---- link state: the check battery-v1 and diagnostics-v1 use ---- */
static bool tbg_link_up(void) {
  void *m = nav_monitors(), *l = m ? nav_link(m) : NULL;
  return l && nav_bonded(l) && nav_connection(TIO_STOCK_LINK_CONNECTED) != 0;
}

/* ---- the tick ---- */
static void tbg_tick(void *timer);
static TBGState *tbg_find(void) {
  void *t = NULL;
  for (unsigned j = 0; j < 512; j++) {
    t = stream_timer_next(t);
    if (!t) return NULL;
    if (*(void (**)(void *))((uint8_t *)t + TIO_STOCK_TIMER_CB) == tbg_tick) {
      TBGState *s = *(TBGState **)((uint8_t *)t + TIO_STOCK_TIMER_USER);
      return s && s->magic == TBG_MAGIC && s->timer == t ? s : NULL;
    }
  }
  return NULL;
}
static void tbg_tick(void *timer) {
  TBGState *s;
  memcpy(&s, (uint8_t *)timer + TIO_STOCK_TIMER_USER, sizeof s);
  if (!s || s->magic != TBG_MAGIC || s->done) return;
  uint32_t now = stream_tick(), up = now - s->arm_ms, step = now - s->last_ms;
  s->last_ms = now;
  s->link_ms = tbg_link_add(s->link_ms, step, tbg_link_up());
#if TB_GUARD_TEST == 1 || TB_GUARD_TEST == 2 || TB_GUARD_TEST == 3 || TB_GUARD_TEST == 4
  if (tbg_on(s->decided) && (TB_GUARD_TEST != 2 || up >= 20000u) && (TB_GUARD_TEST != 4 || tb_guard_layout() == TBG_LAY_USED)) {
    native_log(1, 0, 0, 0, "[TurboGuard] test=%u up_ms=%u", (unsigned)TB_GUARD_TEST, (unsigned)up);
#if TB_GUARD_TEST == 3
    for (volatile uint32_t spin = 0;; spin++) {}
#else
    (void)*(volatile uint32_t *)(uintptr_t)0x10u;
#endif
  }
#endif
  int r = tbg_clear(&tbg_io, s->decided, &s->rec, &s->st, up, s->link_ms, TBG_N_MS, TBG_LINK_MS);
  if (!r) return;
  if (r < 0) {
    TGLOG("[TurboGuard] clear=failed up_ms=%u", (unsigned)up);
    stream_timer_period(timer, TBG_RETRY_MS);
    return;
  }
  s->done = 1;
  TGLOG("[TurboGuard] clear=%s up_ms=%u link_ms=%u count=%u off=%u clean_off=%u retries=%u gen=%u", tbg_name(s->decided),
        (unsigned)up, (unsigned)s->link_ms, s->rec.count, s->rec.off, s->rec.clean_off, s->rec.retries, (unsigned)s->st.generation);
  stream_timer_period(timer, TBG_IDLE_MS);   /* kept, slow: it is how a later call in this boot finds the decision */
}

/* The one predicate every board entry point outside the BoardView hooks checks (nav_service.c's key chain,
 * menu10.c's list launches). True only once this boot's decision exists and is "on"; before the first BoardView
 * construction, and on a tripped or failed boot, false. It reads the decision tb_guard_allow made (the guard timer's
 * state): no file, no allocation. */
bool tb_guard_on(void) {
  TBGState *s = tbg_find();
  return s && tbg_on(s->decided);
}
/* This boot's decision exists and is off. Not the opposite of tb_guard_on: before the decision both are false. */
bool tb_guard_off(void) {
  TBGState *s = tbg_find();
  return s && !tbg_on(s->decided);
}
/* The stored layout's state in this boot's record, for the LVGL thread only (tb_guard.h). They use the block's own record and
 * bank, never the files again: the clear writes from the same copy. */
unsigned tb_guard_layout(void) {
  TBGState *s = tbg_find();
  return s && tbg_on(s->decided) ? s->rec.layout : TBG_LAY_SUSPENDED;
}
bool tb_guard_layout_put(unsigned lay) {
  TBGState *s = tbg_find();
  return s && tbg_layout_put(&tbg_io, s->decided, &s->rec, &s->st, lay);
}
bool tb_guard_reset(void) {
  TBGState *s = tbg_find();
  return s && tbg_reset(&tbg_io, s->decided, &s->rec, &s->st);
}
uint32_t tb_guard_report(void) {
  TBGState *s = tbg_find();
  return s ? tbg_report(s->decided, &s->rec) : TBG_REP_NOT_ON | TBG_REP_UNKNOWN;
}
/* The failure events' per-boot latch (board.c tb_fail_event). The mask lives in this boot's
 * guard block, which exists from the guard's decision on, so the latch holds whether or not the remote controller exists.
 * Before the decision there is no block, and the only failure event that can happen there is 161 result 1 (the
 * constructor's fill check, which runs before tb_guard_allow, once per stock BoardView construction): it is logged, and
 * every other bit is not. True the first time a bit (taken mod 16) is asked for with the block, else false. */
bool tio_board_log_first(unsigned bit) {
  TBGState *s = tbg_find();
  return tbg_latch(s ? &s->logged : NULL, bit);
}
/* ---- the decision ---- */
bool tb_guard_allow(void) {
  TBGState *s = tbg_find();
  if (s) {
    TGLOG("[TurboGuard] again decision=%s", tbg_name(s->decided));
    return tbg_on(s->decided);
  }
  s = stream_memalign(8, sizeof *s);
  if (!s) { TGLOG("[TurboGuard] decision=off-notimer why=alloc"); return false; }
  memset(s, 0, sizeof *s);
  s->magic = TBG_MAGIC;
  s->timer = stream_timer_create(tbg_tick, TBG_TICK_MS, s);
  if (!s->timer) { s->magic = 0; stream_free(s); TGLOG("[TurboGuard] decision=off-notimer why=timer"); return false; }
  static const uint8_t id[32] = TMG4_INPUT_SHA_BYTES;
  unsigned load = 0;
  bool mounted = tbg_mounted();
  s->decided = (uint8_t)tbg_boot(&tbg_io, mounted, id, &s->rec, &s->st, &load);
  s->load = (uint8_t)load;
  s->arm_ms = s->last_ms = stream_tick();
  if (!tbg_on(s->decided) && s->decided != TBG_OFF_TRIPPED && s->decided != TBG_OFF_STAYS) {
    s->done = 1;   /* an ERROR boot counts nothing later */
    stream_timer_period(s->timer, TBG_IDLE_MS);
  }
  TGLOG("[TurboGuard] decision=%s mounted=%u load=%u count=%u off=%u clean_off=%u retries=%u gen=%u ms=%u", tbg_name(s->decided),
        mounted ? 1u : 0u, load, s->rec.count, s->rec.off, s->rec.clean_off, s->rec.retries, (unsigned)s->st.generation,
        (unsigned)s->arm_ms);
  return tbg_on(s->decided);
}
