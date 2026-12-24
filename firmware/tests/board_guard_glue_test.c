/* Host test of the boot guard's glue (src/board-emu-v2/tb_guard.c): the timer walk that finds this
 * boot's state, tb_guard_on and tb_guard_off before and after the decision, a second constructor in the same boot, the K
 * trip, the off boots and probation, a mark that can't be written, flushed or synced, a failed clear and its retry, the clear across a 32-bit
 * tick wrap, the times in minutes and the link they need, the files' names and reads that fail,
 * the stored layout's state (tb_guard_layout, _layout_put, _reset, _report) on every kind of boot and
 * under a later clear, and the failure events' latch. Built by board_guard_glue_test.py, which copies tb_guard.c and
 * tb_guard.h beside a host stock_layout.h (this file's timer layout) and a small board.h, so the glue compiles unchanged.
 * The stock calls are stubs:
 * the two banks are files in a temporary directory, the LVGL timers a list run by run_until. No device I/O. */
#include <errno.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "stock_layout.h"   /* the host copy board_guard_glue_test.py writes */
#include "board-emu-v2/tb_guard.h"
bool tio_board_log_first(unsigned bit);

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #c); failures++; } } while (0)

/* ---- stock stubs ---- */
static char dir[512];
static int fail_write, fail_read;   /* fail_read: a bank mask (bit b fails reads of bank b) */
static int heal_read;               /* a bank mask; a write to a bank in it ends that bank's read failures */
/* 1: statfs fails; 2: another file system is there, as before the mount; 3: statfs fails with its numbers in the buffer, as
 * stock's when its walk over the volume fails. */
static int unmounted;
static int fail_alloc, fail_timer;
static int bad_read;                /* every read of an open file: 1 an error; 2 nothing, and no reason; 3 the bytes, and an error */
static int fail_end;                /* a written file whose bytes all went in fails at 1 the flush, 2 the sync, 3 the close */
static unsigned synced;
static void *written;               /* the file open for writing */
static unsigned bank_of(const char *p) { const char *u = strrchr(p, '_'); return u && u[1] == '1' ? 1u : 0u; }
static unsigned writes, logs;
static const char *mp(const char *p) {   /* the two names are the record of every start so far: other ones would begin afresh */
  CHECK(!strcmp(p, "/mnt/nand_data/turbo_board_guard_v1_0.cfg") || !strcmp(p, "/mnt/nand_data/turbo_board_guard_v1_1.cfg"));
  static char b[1024]; const char *n = strrchr(p, '/'); snprintf(b, sizeof b, "%s%s", dir, n); return b;
}
void *tap_fs_fopen(const char *p, const char *m) {
  unsigned b = bank_of(p);
  if (m[0] == 'w') { writes++; if (fail_write) return NULL; if (heal_read >> b & 1) fail_read &= ~(1 << b); }
  else if (fail_read >> b & 1) { errno = EIO; return NULL; }
  void *f = fopen(mp(p), m);
  if (m[0] == 'w') written = f;
  return f;
}
size_t tap_fs_fread(void *p, size_t a, size_t b, void *f) { return bad_read == 1 || bad_read == 2 ? 0 : fread(p, a, b, f); }
size_t tap_fs_fwrite(const void *p, size_t a, size_t b, void *f) { return fwrite(p, a, b, f); }
int tap_fs_ferror(void *f) { return f != written && (bad_read == 1 || bad_read == 3) ? 1 : ferror(f); }
int tap_fs_feof(void *f) { return feof(f); }
int tap_fs_fflush(void *f) { int r = fflush(f); return f == written && fail_end == 1 ? -1 : r; }
int tap_fs_fileno(void *f) { return fileno(f); }
int tap_fs_fclose(void *f) {
  bool w = f == written;
  int r = fclose(f);
  if (w) written = NULL;
  return w && fail_end == 3 ? -1 : r;
}
int tap_fs_fsync(int fd) { (void)fd; synced++; return fail_end == 2 ? -1 : 0; }
int *tap_fs_errno(void) { return &errno; }
int tap_fs_statfs(const char *p, void *w) {
  CHECK(!strcmp(p, "/mnt/nand_data"));
  uint32_t *x = w;
  if (unmounted == 1) return -1;
  x[0] = unmounted == 2 ? 0x01021994u : 0x0a732923u; x[2] = 4096; x[4] = 100;
  return unmounted == 3 ? -1 : 0;
}
void *stream_memalign(size_t a, size_t n) { (void)a; return fail_alloc ? NULL : malloc(n); }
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
void native_log(unsigned a, unsigned b, unsigned c, unsigned d, const char *f, ...) { (void)a; (void)b; (void)c; (void)d; (void)f; logs++; }
static int link_up, unbonded;
void *nav_monitors(void) { return (void *)1; }
void *nav_link(void *m) { return m; }
bool nav_bonded(void *l) { (void)l; return !unbonded; }
int nav_connection(unsigned k) { CHECK(k == TIO_STOCK_LINK_CONNECTED); return link_up; }

/* ---- the harness ---- */
static void run_for(uint32_t ms) {
  for (uint32_t i = 0; i < ms / 100u; i++) {
    now_ms += 100u;
    for (T *x = head; x; x = x->next) if (now_ms - x->last >= x->period) { x->last = now_ms; x->cb(x); }
  }
}
static void new_boot(uint32_t start) {   /* RAM is gone: the timers and the state block with them */
  for (T *x = head; x;) { T *n = x->next; free(x->user); free(x); x = n; }
  head = NULL; now_ms = start; link_up = 0;
}
static int file_read(void *ctx, unsigned b, uint8_t *p, size_t cap) {
  (void)ctx; char path[600]; snprintf(path, sizeof path, "%s/turbo_board_guard_v1_%u.cfg", dir, b);
  FILE *f = fopen(path, "rb"); if (!f) return 0;
  size_t n = fread(p, 1, cap, f); fclose(f); return n ? (int)n : 1;
}
static TBGRecord stored(void) {   /* the newest good bank, as the guard reads it */
  TBGIO io = {NULL, file_read, NULL}; TBGRecord r; TBGStored s; memset(&r, 0, sizeof r);
  CHECK(tbg_load(&io, &r, &s) == TBG_LOAD_GOOD);
  return r;
}
#define N_MS TBG_N_MS_RELEASE
/* This build's record in bank 0, no other bank (the identity is board_guard_glue_test.py's). */
static void seed(unsigned count, unsigned off, unsigned clean_off, unsigned retries, unsigned layout) {
  const TBGRecord r = {{1, 2, 3, 4, 5, 6, 7}, (uint8_t)layout, (uint8_t)count, (uint8_t)off, (uint8_t)clean_off, (uint8_t)retries};
  uint8_t p[TBG_BYTES]; char path[600];
  tbg_encode(p, &r, 7);
  snprintf(path, sizeof path, "%s/turbo_board_guard_v1_1.cfg", dir); unlink(path);
  snprintf(path, sizeof path, "%s/turbo_board_guard_v1_0.cfg", dir);
  FILE *f = fopen(path, "wb"); CHECK(f && fwrite(p, 1, sizeof p, f) == sizeof p && !fclose(f));
}
static bool stored_is(unsigned count, unsigned off, unsigned clean_off, unsigned retries, unsigned layout) {
  const TBGRecord r = stored();
  return r.count == count && r.off == off && r.clean_off == clean_off && r.retries == retries && r.layout == layout;
}
/* No boot's record to work on: the stored layout isn't used, the phone hears "not known", nothing is written. */
static bool layout_unknown(void) {
  unsigned w = writes;
  return tb_guard_layout() == TBG_LAY_SUSPENDED && !tb_guard_layout_put(TBG_LAY_USED) && !tb_guard_layout_put(TBG_LAY_NONE) &&
         !tb_guard_reset() && tb_guard_report() == 0x60000u && writes == w;
}
/* The storage takes the bytes and then fails: the mark of this start is not known to be stored, so the board stays off. */
static void storage_cases(void) {
  for (fail_end = 1; fail_end <= 3; fail_end++) {
    seed(0, 0, 0, 0, TBG_LAY_NONE);
    new_boot(28000);
    CHECK(!tb_guard_allow() && !tb_guard_on() && tb_guard_off());
  }
  fail_end = 0; synced = 0;
  seed(0, 0, 0, 0, TBG_LAY_NONE);
  new_boot(28000);
  CHECK(tb_guard_allow() && synced == 1);   /* a good mark is synced, once */
  /* Two empty files (the power went between the open and the sync) are damaged, not missing: one start, no fresh count. */
  for (unsigned b = 0; b < 2; b++) {
    char path[600]; snprintf(path, sizeof path, "%s/turbo_board_guard_v1_%u.cfg", dir, b);
    FILE *f = fopen(path, "wb"); CHECK(f && !fclose(f));
  }
  new_boot(28000);
  CHECK(tb_guard_allow() && stored().count == TBG_K);
  /* A clear that fails is tried again once a minute, not every second. */
  seed(0, 0, 0, 0, TBG_LAY_NONE);
  new_boot(28000);
  CHECK(tb_guard_allow());
  fail_write = 1;
  unsigned w = writes;
  run_for(N_MS + 120000u);
  CHECK(writes > w && writes - w <= 4);
  fail_write = 0;
  /* A file that opens and then can't be read is unreadable, not damaged: a damaged one would leave the other bank in charge,
   * which may be a start behind, and two of them would give the board one more start. */
  for (bad_read = 1; bad_read <= 3; bad_read++) {
    seed(1, 0, 0, 0, TBG_LAY_NONE);
    new_boot(28000); w = writes;
    CHECK(!tb_guard_allow() && writes == w && tb_guard_report() == 0x60000u);
  }
  bad_read = 0;
  CHECK(stored_is(1, 0, 0, 0, TBG_LAY_NONE));
}
/* The times as the wearer gets them, in numbers of their own: a start counts as good after 15 minutes, and a start with the
 * board off after 15 minutes with the paired phone connected for 3 of them. */
static void time_cases(void) {
  const uint32_t minute = 60000u;
  seed(0, 0, 0, 0, TBG_LAY_NONE);
  new_boot(28000);
  CHECK(tb_guard_allow());
  run_for(15u * minute - 2000u);
  CHECK(stored().count == 1);
  run_for(4000u);
  CHECK(stored().count == 0);
  for (unsigned k = 0; k < 2; k++) {   /* the phone away, then a link that is not the paired phone's */
    seed(TBG_K, TBG_OFF_CRASH, 0, 0, TBG_LAY_NONE);
    new_boot(28000); link_up = unbonded = k;
    CHECK(!tb_guard_allow());
    run_for(20u * minute);
    CHECK(stored().clean_off == 0);
    link_up = 1; unbonded = 0;
    run_for(3u * minute - 4000u);
    CHECK(stored().clean_off == 0);
    run_for(8000u);
    CHECK(stored().clean_off == 1);
  }
  seed(TBG_K, TBG_OFF_CRASH, 0, 0, TBG_LAY_NONE);   /* the phone there all along: 15 minutes, not 3 */
  new_boot(28000); link_up = 1;
  CHECK(!tb_guard_allow());
  run_for(15u * minute - 2000u);
  CHECK(stored().clean_off == 0);
  run_for(4000u);
  CHECK(stored().clean_off == 1);
}
static void layout_cases(void) {
  /* Before the decision; then a boot without a layout, on which the phone stores one: one write, and none for a second one.
   * The clear 15 min later writes from the same copy: the layout stays in use. */
  seed(0, 0, 0, 0, TBG_LAY_NONE);
  new_boot(28000);
  CHECK(layout_unknown());
  CHECK(tb_guard_allow() && tb_guard_layout() == TBG_LAY_NONE && tb_guard_report() == 1u << 26);
  unsigned w = writes;
  CHECK(tb_guard_layout_put(TBG_LAY_USED) && writes == w + 1 && tb_guard_layout() == TBG_LAY_USED && stored_is(1, 0, 0, 0, TBG_LAY_USED));
  CHECK(tb_guard_layout_put(TBG_LAY_USED) && writes == w + 1);
  run_for(N_MS + 2000u);
  CHECK(stored_is(0, 0, 0, 0, TBG_LAY_USED) && tb_guard_layout() == TBG_LAY_USED && tb_guard_report() == 0);
  /* A write that fails: the state stays, in memory too. */
  fail_write = 1;
  CHECK(!tb_guard_reset() && tb_guard_layout() == TBG_LAY_USED);
  fail_write = 0;
  /* The load finds no layout stored any more; then the phone resets with none in use: nothing to write. */
  CHECK(tb_guard_layout_put(TBG_LAY_NONE) && stored_is(0, 0, 0, 0, TBG_LAY_NONE));
  w = writes;
  CHECK(tb_guard_reset() && writes == w);

  /* The start after three crashes: the board runs, the layout is set aside, and the clear keeps that. */
  seed(TBG_K, 0, 0, 0, TBG_LAY_USED);
  new_boot(28000); w = writes;
  CHECK(tb_guard_allow() && writes == w + 1 && tb_guard_on() && !tb_guard_off());
  CHECK(tb_guard_layout() == TBG_LAY_SUSPENDED && tb_guard_report() == 0x0c010000u && stored_is(TBG_K, 0, 0, 0, TBG_LAY_SUSPENDED));
  CHECK(tb_guard_allow() && writes == w + 1);   /* a second constructor: the same answer */
  run_for(N_MS + 2000u);
  CHECK(stored_is(0, 0, 0, 0, TBG_LAY_SUSPENDED) && !tb_guard_layout_put(TBG_LAY_NONE));
  CHECK(tb_guard_reset() && tb_guard_layout() == TBG_LAY_NONE && stored_is(0, 0, 0, 0, TBG_LAY_NONE));

  /* An off boot: the stored layout isn't used and none is taken. A RESET makes the next boot the one try, and the tick
   * counts no clean off boot into that record. */
  seed(TBG_K, TBG_OFF_CRASH, 1, 1, TBG_LAY_SUSPENDED);
  new_boot(28000); link_up = 1;
  CHECK(!tb_guard_allow() && tb_guard_report() == 0x5d030000u && !tb_guard_layout_put(TBG_LAY_USED));
  CHECK(tb_guard_reset() && tb_guard_off() && tb_guard_layout() == TBG_LAY_SUSPENDED && tb_guard_report() == 0x48020000u);
  w = writes; run_for(N_MS + 120000u);
  CHECK(writes == w && stored_is(TBG_K - 1, 0, 0, 1, TBG_LAY_NONE));
  new_boot(28000);
  CHECK(tb_guard_allow() && stored_is(TBG_K, 0, 0, 1, TBG_LAY_NONE));
  /* A boot off after a storage error has the layout still in use in its record; it isn't drawn on this boot. */
  seed(0, TBG_OFF_ERROR, 0, 0, TBG_LAY_USED);
  new_boot(28000);
  CHECK(!tb_guard_allow() && tb_guard_layout() == TBG_LAY_SUSPENDED && tb_guard_report() == 0x02020000u);

  /* The boots that know no record: the mark refused, both banks unreadable, no timer. */
  seed(0, 0, 0, 0, TBG_LAY_USED);
  new_boot(28000); fail_write = 1;
  CHECK(!tb_guard_allow());
  fail_write = 0;
  CHECK(layout_unknown() && stored_is(0, 0, 0, 0, TBG_LAY_USED));
  new_boot(28000); fail_read = 3;
  CHECK(!tb_guard_allow());
  fail_read = 0;
  CHECK(layout_unknown() && stored_is(0, 0, 0, 0, TBG_LAY_USED));
  new_boot(28000); fail_timer = 1;
  CHECK(!tb_guard_allow() && layout_unknown());
  fail_timer = 0;
}

int main(int argc, char **argv) {
  if (argc != 2) return 2;
  snprintf(dir, sizeof dir, "%s", argv[1]);
  unsigned w;
  /* Boot 1: nothing decided before the first constructor; the latch then lets only 161/1 through. */
  new_boot(28000);
  CHECK(!tb_guard_on() && !tb_guard_off());   /* no decision yet: neither on nor off */
  CHECK(tio_board_log_first(0) && tio_board_log_first(0) && !tio_board_log_first(3) && !tio_board_log_first(3));
  w = writes;
  CHECK(tb_guard_allow() && writes == w + 1 && tb_guard_on() && !tb_guard_off() && stored().count == 1);
  /* A second constructor in the same boot finds the state through the timer walk: the same decision, no write. */
  w = writes;
  CHECK(tb_guard_allow() && writes == w && tb_guard_on() && !tb_guard_off());
  /* The latch now lives in this boot's block: one true per bit, a 4 Hz storm included. */
  unsigned trues = 0;
  for (int i = 0; i < 40; i++) for (unsigned b = 0; b < 16; b++) trues += tio_board_log_first(b);
  CHECK(trues == 16);
  /* The clear after N (link up for the link condition): the count goes to 0. */
  link_up = 1; run_for(N_MS + 2000u);
  CHECK(stored().count == 0);
  /* Boots 2 to 4 end before N (a crash): counts 1, 2, 3; boot 5 trips and stays off. A new boot resets the latch. */
  for (unsigned k = 1; k <= TBG_K; k++) {
    new_boot(28000);
    CHECK(tb_guard_allow() && stored().count == k);
    CHECK(tio_board_log_first(5) && !tio_board_log_first(5));
    run_for(10000);
  }
  new_boot(28000);
  CHECK(!tb_guard_off());   /* the last boots crashed, but this one has not decided yet */
  CHECK(!tb_guard_allow() && !tb_guard_on() && tb_guard_off() && stored().off == 1);
  w = writes;
  CHECK(!tb_guard_allow() && writes == w && !tb_guard_on() && tb_guard_off());   /* and off for a second constructor too */
  CHECK(tio_board_log_first(7) && !tio_board_log_first(7));   /* a tripped boot still has its block */
  /* Off boots with the link up count clean_off; after TBG_CLEAN_OFF of them the next boot is a probation boot. */
  for (unsigned k = 1; k <= TBG_CLEAN_OFF; k++) {
    new_boot(28000); link_up = 1;
    CHECK(!tb_guard_allow() && tb_guard_off());
    run_for(N_MS + 2000u);
    CHECK(tb_guard_off());   /* still off once the clean start is counted */
    CHECK(stored().off == 1 && stored().clean_off == k);
  }
  new_boot(28000);
  CHECK(tb_guard_allow() && !tb_guard_off() && stored().off == 0 && stored().retries == 1 && stored().count == TBG_K);
  /* The clear fails once (storage refusing writes): retried later, and then cleared. */
  link_up = 1; fail_write = 1; run_for(N_MS + 2000u);
  CHECK(stored().count == TBG_K);
  fail_write = 0; run_for(2u * 60000u);
  CHECK(stored().count == 0);
  /* An arm 5 min before the 32-bit tick wraps clears after N measured across the wrap, not before. */
  new_boot(0xffffffffu - 5u * 60000u + 1u);
  CHECK(tb_guard_allow() && stored().count == 1);
  link_up = 1; run_for(N_MS - 2000u);
  CHECK(stored().count == 1);
  run_for(4000u);
  CHECK(stored().count == 0);
  /* The mark can't be written: off for this start, and the record stays as it was. */
  new_boot(28000); fail_write = 1; w = writes;
  CHECK(!tb_guard_allow() && writes > w && !tb_guard_on() && tb_guard_off() && stored().off == 0 && stored().count == 0);
  fail_write = 0;
  /* Both banks unreadable: off this boot with no write; the latch still holds in this boot's block. */
  new_boot(28000); fail_read = 3; w = writes;
  CHECK(!tb_guard_allow() && writes == w && !tb_guard_on() && tb_guard_off());
  CHECK(tio_board_log_first(3) && !tio_board_log_first(3) && tio_board_log_first(0) && !tio_board_log_first(0));
  fail_read = 0;
  /* One bank unreadable, the other good. The newest bank is the one written last; make it unreadable.
   * Not repaired by the rewrite: off (OFF_READ) with one write attempt and nothing more this boot. */
  new_boot(28000);
  CHECK(tb_guard_allow());   /* a normal boot: count 1, the newest bank now known */
  {
    TBGIO io = {NULL, file_read, NULL}; TBGRecord r; TBGStored s;
    CHECK(tbg_load(&io, &r, &s) == TBG_LOAD_GOOD);
    unsigned newest = s.bank;
    new_boot(28000); fail_read = 1 << newest; w = writes;
    CHECK(!tb_guard_allow() && writes == w + 1 && !tb_guard_on() && tb_guard_off());
    link_up = 1; run_for(N_MS + 120000u);
    CHECK(writes == w + 1);   /* an OFF_READ boot writes nothing more, no clear and no retry */
    /* Repaired by the rewrite: the trip is written this boot, and then the trip stands. */
    new_boot(28000); heal_read = 1 << newest; w = writes;
    CHECK(!tb_guard_allow() && writes >= w + 1 && fail_read == 0 && stored().off == TBG_OFF_ERROR && stored().clean_off == 0);
    heal_read = 0;
  }
  /* Storage not shown mounted and no bank file: off with no write. */
  {
    char p[600];
    for (int b = 0; b < 2; b++) { snprintf(p, sizeof p, "%s/turbo_board_guard_v1_%d.cfg", dir, b); unlink(p); }
  }
  for (unmounted = 1; unmounted <= 3; unmounted++) {
    new_boot(28000); w = writes;
    CHECK(!tb_guard_allow() && writes == w && !tb_guard_on() && tb_guard_off());
  }
  unmounted = 0;
  /* No guard timer (or no state block): off-notimer, no write and no block; a later constructor in the same boot decides
   * afresh, and writes once. */
  new_boot(28000); fail_timer = 1; w = writes;
  CHECK(!tb_guard_allow() && writes == w && !tb_guard_on() && !tb_guard_off());   /* no block keeps the decision */
  CHECK(tio_board_log_first(0) && !tio_board_log_first(3));   /* no block: only 161/1 */
  fail_timer = 0; fail_alloc = 1;
  CHECK(!tb_guard_allow() && writes == w && !tb_guard_on());
  fail_alloc = 0;
  CHECK(tb_guard_allow() && writes == w + 1 && tb_guard_on() && stored().count == 1);
  storage_cases();
  time_cases();
  layout_cases();
  (void)logs;
  if (failures) { printf("%d failures\n", failures); return 1; }
  printf("PASS board_guard_glue_test: no decision before the first constructor; one write, and none at a second "
         "constructor, on or off; counts 1..%u then a trip; %u clean off boots then probation; a failed clear retried once a minute; the clear across "
         "a tick wrap; both banks unreadable: off with no write and the latch in its block; one bank unreadable: a trip "
         "written to it (repaired: the trip stands; not: off with one attempt and no more writes); unmounted with no bank: "
         "off with no write; tb_guard_off true on every off boot that has a block, false before the decision; no timer or no "
         "block: off-notimer, then a later constructor decides afresh; 15 minutes to a clear, and 3 of them with the paired "
         "phone to count an off boot; a file that can't be read: off; a mark whose flush, sync or close fails: off; two empty "
         "files: one start; the stored layout's "
         "state read, written and reported on every kind of boot, kept by the clear; the failure-event "
         "latch only 161/1 before the decision, then one line per pair per boot\n", TBG_K, TBG_CLEAN_OFF);
  return 0;
}
