/* Host test for the TMG23 wheel hold (decomp dirty/emu/tmg23-notif/paging DESIGN-R2.md rev 2.3.2, sections 4, 5.6, 7.1 and
 * 10): the real wheel_read_open / wheel_read_held / lock_hook_wheel_read of src/lock-v1/lock_native.c. As
 * tests/notif_held_slot_test.c does, this file includes tests/lock_native_test.c whole (its main renamed and never run), so
 * the hook, the lock state it finds and the lock's own paths are the shipped code; only the stock calls below them are
 * stubbed, as there. Built by tests/wheel_hold_host_test.py in two forms:
 *
 *   plain                 tio_card_up scripted (lock_native_test.c's stub): every section 10 lock_native_test case of the
 *                         held read (reads, malformed reads, the detent cap with INT32_MAX/INT32_MIN x 32, the kept
 *                         remainder and its 250 ms, reversal, the step record, a remote step during a drain, the
 *                         calibration cancel's one call), the locked states, and the "no store" rules on a read-only page;
 *   HOLD_REAL_PREDICATE   the real src/notif-v1/notif_card_up.c over the real src/board-emu-v2/tb_guard.c, with the host
 *                         stock_layout.h (pointer offsets doubled, as notif_paging_host_test.py builds it): section 7.1
 *                         case 6, the guard off with a card shown (no guard timer before the decision, and each off
 *                         decision) in TLK_OFF and TLK_UNLOCKED gives stock, once, and none of our reads, ticks, the
 *                         calibration call or the activity call; the guard on is the positive control. With -DTIO_BOARD=0
 *                         (R3 i): the hold is stock and the guard walk never runs. */
#include <sys/mman.h>
int getpagesize(void);   /* not <unistd.h>: its sync() would collide with the lock's own static sync() */
#define main lock_native_test_main
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wreturn-type"   /* its main relies on main's implicit return 0; renamed, it is never called */
#include "lock_native_test.c"
#pragma clang diagnostic pop
#undef main

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #c); failures++; } } while (0)

/* The LockCtl on its own pages, so a test can make it read-only around a call: a store into it then faults (the "no store"
 * rules: card_step and card_acc are only written when they are nonzero). */
static size_t page_bytes(void) { return (size_t)getpagesize(); }
static size_t ctl_bytes(void) { return (sizeof(LockCtl) + page_bytes() - 1) / page_bytes() * page_bytes(); }
static void *ctl_page;
static void *ctl_memalign(size_t a, size_t n)
{
  (void)a;
  if (n != sizeof(LockCtl)) { void *p = NULL; return posix_memalign(&p, 64, n) ? NULL : p; }
  void *p = mmap(NULL, ctl_bytes(), PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
  if (p == MAP_FAILED) return NULL;
  ctl_page = p;
  return p;
}
static bool ctl_free(void *p) { if (p != ctl_page || !p) return false; munmap(p, ctl_bytes()); ctl_page = NULL; return true; }
static void ro(bool on) { CHECK(ctl_page && !mprotect(ctl_page, ctl_bytes(), on ? PROT_READ : PROT_READ | PROT_WRITE)); }

static uint8_t encoder_obj[16];   /* the encoder indev the hook is called with (the stubs only compare it) */
static uint8_t poll_data[0x14];
enum { PAT = 0xa5 };
/* One encoder poll: LVGL hands the read callback a data block; here every byte but enc_diff carries a pattern, so a
 * store elsewhere shows. Returns enc_diff. */
static int16_t poll_once(void)
{
  memset(poll_data, PAT, sizeof poll_data);
  memset(poll_data + TIO_STOCK_INDEV_DATA_ENC_DIFF, 0, 2);
  lock_hook_wheel_read(encoder_obj, poll_data);
  int16_t d;
  memcpy(&d, poll_data + TIO_STOCK_INDEV_DATA_ENC_DIFF, 2);
  for (unsigned i = 0; i < sizeof poll_data; i++)
    if (i != TIO_STOCK_INDEV_DATA_ENC_DIFF && i != TIO_STOCK_INDEV_DATA_ENC_DIFF + 1u) CHECK(poll_data[i] == PAT);
  return d;
}
static void queue(int32_t x, unsigned n) { for (unsigned i = 0; i < n; i++) { assert(topic_n < 32); topic[topic_n++] = x; } }
static int16_t ctx_step(void) { int16_t s; memcpy(&s, wheel_ctx + TIO_STOCK_ENCODER_STEP, 2); return s; }
static void set_ctx_step(int16_t s) { memcpy(wheel_ctx + TIO_STOCK_ENCODER_STEP, &s, 2); }

/* The remote's inject() busy test and its one store (remote_native.c: only ctx+6 is read; tgr_sim_wheel writes ctx+6). */
enum { FAKE_OK = 0, FAKE_BUSY = 1 };
static unsigned fake_inject(int step)
{
  if (ctx_step()) return FAKE_BUSY;
  set_ctx_step((int16_t)step);
  return FAKE_OK;
}

static int sc_reads, stock0, act0, knob0, tick0, reads0;
static void mark(void) { stock0 = stock_wheel_calls; act0 = activity_calls; knob0 = knob_held_calls; tick0 = tick_calls; reads0 = topic_reads; }

#ifndef HOLD_REAL_PREDICATE
/* ------------------------------------------------------------------ plain form: the predicate scripted */
static int step_at_predicate = -1;   /* card_step as the predicate saw it at its last call */
static LockCtl *hold_ctl;
static void spy(void) { step_at_predicate = hold_ctl ? hold_ctl->card_step : -1; }

static LockCtl *fresh(void)
{
  memalign_hook = ctl_memalign;
  free_hook = ctl_free;
  reset_world(false);
  if (ctl_page) { munmap(ctl_page, ctl_bytes()); ctl_page = NULL; }
  LockCtl *c = boot();
  CHECK((void *)c == ctl_page && c->svc.lock.state == TLK_OFF);
  card_up = true;
  card_up_spy = spy;
  held_detent = 400;
  topic_script = NULL;
  ctx_null = false;
  hold_ctl = c;
  return c;
}

/* Scripted topic reads: the n-th read returns script_n[k] bytes of 16-byte records with x = script_x each. */
static int script_len[8], script_k, script_count;
static int32_t script_x;
static int scripted(int fd, void *buf, size_t len)
{
  CHECK(fd == 7 && len == 128);
  sc_reads++;
  int n = script_k < script_count ? script_len[script_k] : 0;
  script_k++;
  if (n > 0) {
    uint8_t *p = buf;
    for (int i = 0; i + 16 <= n && i + 16 <= (int)len; i += 16) { memset(p + i, 0, 16); memcpy(p + i + 8, &script_x, 4); }
  }
  return n;
}
static void script(int32_t x, int count, const int *lens)
{
  script_x = x; script_k = 0; script_count = count; sc_reads = 0;
  for (int i = 0; i < count; i++) script_len[i] = lens[i];
  topic_script = scripted;
}
/* A queue that never runs dry (1,000 samples and more): every read is full, 8 records of x = 50. */
static int always_full(int fd, void *buf, size_t len)
{
  CHECK(fd == 7 && len == 128);
  uint8_t *p = buf;
  const int32_t x = 50;
  for (size_t i = 0; i + 16 <= len; i += 16) { memset(p + i, 0, 16); memcpy(p + i + 8, &x, 4); }
  return (int)(len / 16 * 16);
}

static void t_predicate_false(void)
{
  LockCtl *c = fresh();
  card_up = false;
  /* TLK_OFF, no remainder, no record: stock once, and not one store into the lock state (read-only page). */
  queue(400, 3);
  next_diff = -1;
  mark();
  ro(true);
  int16_t d = poll_once();
  ro(false);
  CHECK(d == -1 && stock_wheel_calls == stock0 + 1 && topic_reads == reads0 && activity_calls == act0 && knob_held_calls == knob0);
  CHECK(c->card_acc == 0 && c->card_step == 0);
  /* A remainder left by a hold: cleared on the first stock poll (one store), then no store again. */
  c->card_acc = 800; c->card_d = 400; c->card_ms = ms;
  mark();
  d = poll_once();
  CHECK(d == 0 && stock_wheel_calls == stock0 + 1 && c->card_acc == 0);
  mark();
  ro(true);
  d = poll_once();
  ro(false);
  CHECK(stock_wheel_calls == stock0 + 1);
  /* An unconsumed step record: cleared at the top of the next open poll (one store), stock runs. */
  c->card_step = 1;
  mark();
  d = poll_once();
  CHECK(c->card_step == 0 && stock_wheel_calls == stock0 + 1);
}

static void t_reads(void)
{
  LockCtl *c = fresh();
  /* n = -1 or 0 in round 1: no stock call, no held step, the ctx+6 path (nothing pending: diff 0, no record). */
  const int m1[] = {-1}, z[] = {0};
  for (int k = 0; k < 2; k++) {
    script(400, 1, k ? z : m1);
    mark();
    int16_t d = poll_once();
    CHECK(d == 0 && stock_wheel_calls == stock0 && sc_reads == 1 && knob_held_calls == knob0 && c->card_step == 0);
    /* with a pending ctx+6 step (the remote's): the no-sample path takes it, clears ctx+6 and sets the record */
    set_ctx_step(1);
    script(400, 1, k ? z : m1);
    d = poll_once();
    CHECK(d == 1 && ctx_step() == 0 && c->card_step == 1 && stock_wheel_calls == stock0 && activity_calls == act0);
  }
  /* n = -1 in round 3: the samples of rounds 1-2 count (16 x 100 = 1,600 = 4 detents: one step now, 3 D kept). */
  const int r3[] = {128, 128, -1};
  script(100, 3, r3);
  mark();
  int16_t d = poll_once();
  CHECK(sc_reads == 3 && d == -1 && c->card_acc == 1200 && stock_wheel_calls == stock0 && knob_held_calls == knob0 + 1);
  /* malformed in round 1 (17 bytes; 129 bytes): stock once, the remainder cleared, no held step. Malformed in round 3
   * (TMG24 F5): the 32 samples of rounds 1 and 2 are held (800 kept + 3200, capped at 4 detents: one step, 1200 kept), the
   * malformed read ends the reads, and stock does not run */
  const int bad1[] = {17}, bad1b[] = {129}, bad3[] = {128, 128, 17}, bad3b[] = {128, 128, 129};
  const int *bads[] = {bad1, bad1b, bad3, bad3b};
  const int counts[] = {1, 1, 3, 3};
  for (int k = 0; k < 4; k++) {
    fresh();
    c = hold_ctl;
    c->card_acc = 800; c->card_d = 400; c->card_ms = ms;
    script(100, counts[k], bads[k]);
    next_diff = 1;
    mark();
    d = poll_once();
    if (k < 2) {
      CHECK(sc_reads == counts[k] && stock_wheel_calls == stock0 + 1 && d == 1 && c->card_acc == 0 && c->card_step == 0);
      CHECK(activity_calls == act0);
    } else {
      CHECK(sc_reads == 3 && stock_wheel_calls == stock0 && d == -1 && c->card_acc == 1200 && c->card_step == 1);
      CHECK(activity_calls == act0 + 1 && knob_held_calls == knob0 + 1);
    }
  }
  /* ctx NULL, and fd < 0: stock, the remainder cleared */
  fresh();
  c = hold_ctl;
  c->card_acc = 800; c->card_d = 400; c->card_ms = ms;
  ctx_null = true;
  queue(400, 1);
  mark();
  d = poll_once();
  ctx_null = false;
  CHECK(stock_wheel_calls == stock0 + 1 && topic_reads == reads0 && c->card_acc == 0);
  c->card_acc = 800;
  int bad = -1;
  memcpy(wheel_ctx + TIO_STOCK_WHEEL_FD, &bad, 4);
  queue(400, 1);
  mark();
  d = poll_once();
  CHECK(stock_wheel_calls == stock0 + 1 && topic_reads == reads0 && c->card_acc == 0);
  /* 1,000 queued samples: exactly 4 reads, one tgr_knob_held, one step */
  fresh();
  c = hold_ctl;
  topic_script = always_full;
  mark();
  d = poll_once();
  CHECK(topic_reads == reads0 + 4 && knob_held_calls == knob0 + 1 && activity_calls == act0 + 1 && (d == 1 || d == -1));
}

/* Drives calls with no samples until no step comes; returns the steps made; every call at most one step and one activity. */
static int drain_steps(int16_t *last)
{
  int steps = 0;
  for (int i = 0; i < 10; i++) {
    mark();
    int16_t d = poll_once();
    CHECK(d >= -1 && d <= 1 && activity_calls - act0 <= 1 && activity_calls - act0 == (d != 0));
    CHECK(stock_wheel_calls == stock0);
    if (!d) break;
    if (last) *last = d;
    steps++;
  }
  return steps;
}

static void t_cap(void)
{
  /* M2: 32 samples of INT32_MAX (and of INT32_MIN): one step, one activity call, card_acc = 3 D after; then exactly 3
   * more steps on the next 3 calls and none on the 4th. */
  const int32_t xs[] = {INT32_MAX, INT32_MIN};
  for (int k = 0; k < 2; k++) {
    LockCtl *c = fresh();
    queue(xs[k], 32);
    mark();
    int16_t d = poll_once();
    CHECK(topic_reads == reads0 + 4 && activity_calls == act0 + 1 && knob_held_calls == knob0 + 1);
    CHECK(d == (k ? 1 : -1) && c->card_acc == (k ? -1200 : 1200) && c->card_step == 1);
    int16_t last = 0;
    CHECK(drain_steps(&last) == 3 && last == d && c->card_acc == 0);
  }
  /* alternating INT32_MAX / INT32_MIN: the sum is -16 (T1): no step, card_acc = -16, one tgr_knob_held */
  LockCtl *c = fresh();
  for (int i = 0; i < 32; i++) queue(i & 1 ? INT32_MIN : INT32_MAX, 1);
  mark();
  int16_t d = poll_once();
  CHECK(d == 0 && c->card_acc == -16 && knob_held_calls == knob0 + 1 && activity_calls == act0 && c->card_step == 0);
  /* INT32_MAX / -INT32_MAX: a true 0: nothing kept */
  c = fresh();
  for (int i = 0; i < 32; i++) queue(i & 1 ? -INT32_MAX : INT32_MAX, 1);
  mark();
  d = poll_once();
  CHECK(d == 0 && c->card_acc == 0 && knob_held_calls == knob0 + 1);
  /* 3 detents in one call: steps on 3 consecutive calls, none on the 4th; 10 detents: 4 steps in all (the cap) */
  c = fresh();
  queue(400, 3);
  mark();
  d = poll_once();
  CHECK(d == -1 && c->card_acc == 800);
  CHECK(drain_steps(NULL) == 2);
  c = fresh();
  queue(400, 10);
  mark();
  d = poll_once();
  CHECK(d == -1 && c->card_acc == 1200);
  CHECK(drain_steps(NULL) == 3);
  /* the detent the remote returns is the one counted: D = 600 */
  c = fresh();
  held_detent = 600;
  queue(400, 3);
  mark();
  d = poll_once();
  CHECK(d == -1 && c->card_acc == 600 && c->card_d == 600);
}

static void t_remainder(void)
{
  /* reversal with a remainder: the old direction is dropped before the new sum is added */
  LockCtl *c = fresh();
  queue(400, 3);
  CHECK(poll_once() == -1 && c->card_acc == 800);
  queue(-500, 1);
  int16_t d = poll_once();
  CHECK(d == 1 && c->card_acc == -100);
  /* 251 ms after the last sample: dropped; 250 ms: still kept */
  c = fresh();
  queue(400, 3);
  CHECK(poll_once() == -1);
  ms += 250;
  CHECK(poll_once() == -1 && c->card_acc == 400);
  ms += 1;   /* 251 ms after the last sample */
  mark();
  d = poll_once();
  CHECK(d == 0 && c->card_acc == 0 && activity_calls == act0);
  /* the predicate false for one call between held calls: no remainder step afterwards */
  c = fresh();
  queue(400, 3);
  CHECK(poll_once() == -1 && c->card_acc == 800);
  card_up = false;
  mark();
  (void)poll_once();
  CHECK(stock_wheel_calls == stock0 + 1 && c->card_acc == 0);
  card_up = true;
  CHECK(poll_once() == 0);
  /* |sum| <= 8 with samples: no step, one tgr_knob_held; no samples: no tgr_knob_held */
  c = fresh();
  queue(8, 1);
  mark();
  CHECK(poll_once() == 0 && knob_held_calls == knob0 + 1 && c->card_acc == 0);
  queue(-4, 2);
  mark();
  CHECK(poll_once() == 0 && knob_held_calls == knob0 + 1 && c->card_acc == 0);
  mark();
  CHECK(poll_once() == 0 && knob_held_calls == knob0 && tick_calls == tick0 + 1);
  /* ctx+6 is taken only with no samples and no remainder step */
  c = fresh();
  queue(400, 2);
  CHECK(poll_once() == -1 && c->card_acc == 400);
  set_ctx_step(1);
  CHECK(poll_once() == -1 && ctx_step() == 1);      /* the remainder step goes first */
  queue(4, 1);
  CHECK(poll_once() == 0 && ctx_step() == 1);       /* samples (under the noise floor): ctx+6 stays pending */
  CHECK(poll_once() == 1 && ctx_step() == 0);       /* no samples, no remainder: the pending step */
  /* both reverse values: stock's direction rule */
  for (int r = 0; r < 2; r++) {
    c = fresh();
    wheel_ctx[TIO_STOCK_ENCODER_REVERSE] = (uint8_t)r;
    queue(400, 1);
    CHECK(poll_once() == (r ? 1 : -1));
    queue(-400, 1);
    CHECK(poll_once() == (r ? -1 : 1));
  }
  /* ctx+4 and data+0x12 (poll_once checks every data byte but enc_diff) untouched */
  c = fresh();
  wheel_ctx[4] = 0x5a; wheel_ctx[5] = 0xc3;
  queue(400, 5);
  for (int i = 0; i < 4; i++) (void)poll_once();
  CHECK(wheel_ctx[4] == 0x5a && wheel_ctx[5] == 0xc3);
}

static void t_step_record(void)
{
  /* P3: a held call that outputs a nonzero diff sets card_step (a remainder step; separately the ctx+6 path, t_reads);
   * diff 0 leaves it 0; the next open poll clears it before the predicate, whether the predicate is then true or false;
   * a stock poll never sets it. */
  LockCtl *c = fresh();
  queue(400, 2);
  CHECK(poll_once() == -1 && c->card_step == 1);
  CHECK(poll_once() == -1 && c->card_step == 2);   /* set again by this poll's own step: the remainder alone (TMG24 F4: 2) */
  CHECK(poll_once() == 0 && c->card_step == 0);    /* cleared at the top, no step */
  queue(400, 1);
  CHECK(poll_once() == -1 && c->card_step == 1);
  card_up = false;
  next_diff = 1;
  mark();
  CHECK(poll_once() == 1 && stock_wheel_calls == stock0 + 1 && c->card_step == 0);   /* stock's step carries no record */
  /* the record is cleared before the predicate runs (the predicate stub reads it at its call), with the predicate then true
   * and then false */
  card_up = true;
  queue(400, 2);
  CHECK(poll_once() == -1 && c->card_step == 1);
  step_at_predicate = -1;
  CHECK(poll_once() == -1 && step_at_predicate == 0 && c->card_step == 2);
  card_up = false;
  step_at_predicate = -1;
  mark();
  CHECK(poll_once() == 0 && step_at_predicate == 0 && c->card_step == 0 && stock_wheel_calls == stock0 + 1);
  /* TMG24 F4: the slot tells the paging callback which kind of step it is: a poll that read samples (1, fresh), a step of
   * the kept remainder alone (2), the remote's pending step on a poll with no sample (1); the slot consumes the record */
  card_up = true;
  queue(400, 2);
  bool rem = true;
  CHECK(poll_once() == -1 && lock_notif_held_slot(&rem) == &c->notif_ctl && !rem && c->card_step == 0);
  CHECK(poll_once() == -1 && c->card_step == 2 && lock_notif_held_slot(&rem) == &c->notif_ctl && rem && c->card_step == 0);
  CHECK(poll_once() == 0 && lock_notif_held_slot(&rem) == NULL);
  CHECK(fake_inject(1) == FAKE_OK);
  rem = true;
  CHECK(poll_once() != 0 && c->card_step == 1 && lock_notif_held_slot(&rem) == &c->notif_ctl && !rem);
  /* TMG24 (P7 review, F4 noise gap): a poll that reads only noise (one sample of x = 3, within +-8) feeds nothing into
   * card_acc, so its step comes from the kept remainder alone and is recorded as 2, as on a poll with no sample (the
   * review's case: a fast 4 x 400 turn, one step and 1200 kept, then a noise poll: one step, 800 kept, record 2) */
  (void)lock_notif_held_slot(NULL);
  c->card_acc = 0;
  queue(400, 4);
  CHECK(poll_once() == -1 && c->card_step == 1 && c->card_acc == 1200);
  queue(3, 1);
  rem = false;
  CHECK(poll_once() == -1 && c->card_acc == 800 && c->card_step == 2 && lock_notif_held_slot(&rem) == &c->notif_ctl && rem);
}

static void t_remote_during_drain(void)
{
  /* P5: a burst leaves 3 D; a remote step returns OK and writes ctx+6; the next 3 held calls step from the remainder and
   * leave ctx+6 pending; the 4th (no samples, no remainder) outputs the remote step and sets the record. A second remote
   * step before that is BUSY. */
  LockCtl *c = fresh();
  queue(400, 4);
  CHECK(poll_once() == -1 && c->card_acc == 1200);
  CHECK(fake_inject(1) == FAKE_OK && ctx_step() == 1);
  CHECK(fake_inject(-1) == FAKE_BUSY);
  for (int i = 0; i < 3; i++) { CHECK(poll_once() == -1 && ctx_step() == 1); }
  CHECK(fake_inject(1) == FAKE_BUSY);
  c->card_step = 0;
  CHECK(poll_once() == 1 && ctx_step() == 0 && c->card_step == 1);
  CHECK(fake_inject(-1) == FAKE_OK);
  /* the predicate false on the 4th call instead: the remainder cleared, stock called, its no-sample path delivers ctx+6,
   * and the record stays 0 */
  c = fresh();
  queue(400, 4);
  CHECK(poll_once() == -1);
  CHECK(fake_inject(1) == FAKE_OK);
  CHECK(poll_once() == -1 && poll_once() == -1);
  card_up = false;
  mark();
  int16_t d = poll_once();
  CHECK(stock_wheel_calls == stock0 + 1 && c->card_acc == 0 && d == 1 && ctx_step() == 0 && c->card_step == 0);
}

static void t_locked_and_unlocked(void)
{
  /* A PIN set and locked: the predicate is never called; the lock's drain, unchanged. */
  LockCtl *c = fresh();
  folded = true;
  TLKCommand pin = {.pin = {2, 0, 0, 5}};
  TLKReply r = op(TLK_OP_SET_PIN, &pin);
  folded = false;
  CHECK(r.result == TLK_R_OK);
  reset_world(true);
  if (ctl_page) { munmap(ctl_page, ctl_bytes()); ctl_page = NULL; }
  c = boot();
  CHECK(c->svc.lock.state == TLK_DARK && c->locked);
  card_up = true;
  int calls = card_up_calls;
  queue(400, 4);
  mark();
  CHECK(poll_once() == 0 && card_up_calls == calls && stock_wheel_calls == stock0 && knob_held_calls == knob0 && activity_calls == act0);
  CHECK(c->card_acc == 0 && c->card_step == 0);
  /* unlocked from the phone: the hold runs as in TLK_OFF */
  r = unlock();
  CHECK(r.result == TLK_R_OK && c->svc.lock.state == TLK_UNLOCKED);
  queue(400, 2);
  mark();
  CHECK(poll_once() == -1 && card_up_calls > calls && stock_wheel_calls == stock0 && c->card_step == 1 && c->card_acc == 400);
  card_up = false;
  next_diff = 1;
  mark();
  CHECK(poll_once() == 1 && stock_wheel_calls == stock0 + 1 && c->card_acc == 0 && c->card_step == 0);
  /* TMG24 F3: a held poll in TLK_UNLOCKED whose step finds the idle time passed with the screen off: tlk_input locks and
   * the step is zeroed, and the step record goes with it, so no KEY can page the card on it while locked */
  card_up = true;
  screen = false;
  pmu += 300;
  queue(400, 2);
  mark();
  CHECK(poll_once() == 0 && tlk_locked(&c->svc.lock) && stock_wheel_calls == stock0 && c->card_step == 0);
  CHECK(lock_notif_held_slot(NULL) == NULL);
  screen = true;
}

static void *no_alloc(size_t a, size_t n) { (void)a; (void)n; return NULL; }
static void t_first_branch(void)
{
  /* first branch: no lock state (its allocation fails): stock, the predicate never called */
  reset_world(false);
  if (ctl_page) { munmap(ctl_page, ctl_bytes()); ctl_page = NULL; }
  memalign_hook = no_alloc;
  card_up = true;
  int calls = card_up_calls;
  queue(400, 3);
  next_diff = -1;
  mark();
  CHECK(poll_once() == -1 && stock_wheel_calls == stock0 + 1 && card_up_calls == calls && topic_reads == reads0);
  memalign_hook = ctl_memalign;
}

static void t_calibration_once(void)
{
  /* a held call with samples calls tgr_knob_held exactly once, however many reads it makes */
  LockCtl *c = fresh();
  queue(100, 32);
  mark();
  (void)poll_once();
  CHECK(knob_held_calls == knob0 + 1 && topic_reads == reads0 + 4);
  (void)c;
}

/* TMG24 F6: the held read records the LVGL thread's id (td_gettid, 7 in this model) once, and lock_on_ui_thread is true
 * only for that id: no lock state, no held read yet, or another id give false; a stock poll records nothing; the record is
 * stored only on a change (a second held read with the same id stores nothing into a read-only page). */
bool lock_on_ui_thread(void);
static void t_ui_thread(void)
{
  LockCtl *c = fresh();
  CHECK(c->ui_tid == 0 && !lock_on_ui_thread());
  card_up = false;
  next_diff = 1;
  (void)poll_once();
  CHECK(c->ui_tid == 0 && !lock_on_ui_thread());   /* a stock poll: nothing recorded */
  card_up = true;
  queue(400, 1);
  (void)poll_once();
  CHECK(c->ui_tid == 7 && lock_on_ui_thread());
  c->card_acc = 0;
  c->card_step = 0;
  ro(true);
  (void)poll_once();                                /* the same id: no store */
  ro(false);
  c->ui_tid = 8;                                    /* a caller on another task */
  CHECK(!lock_on_ui_thread());
  card_up = false;
}

int main(void)
{
  t_predicate_false();
  t_reads();
  t_cap();
  t_remainder();
  t_step_record();
  t_remote_during_drain();
  t_locked_and_unlocked();
  t_first_branch();
  t_calibration_once();
  t_ui_thread();
  if (failures) { printf("wheel_hold_test: %d failures\n", failures); return 1; }
  printf("wheel_hold_test: PASS (plain: reads, malformed reads, the detent cap, the kept remainder, reversal, 250 ms, the step "
         "record, a remote step during a drain, the calibration call, locked and unlocked, no lock state; no store on a "
         "read-only lock state; the LVGL thread's id recorded by the held read)\n");
  return 0;
}
#else
/* ------------------------------------------------------------------ HOLD_REAL_PREDICATE: the real predicate and guard */
#include "board-emu-v2/tb_guard.c"
void stream_timer_period(void *t, uint32_t p) { (void)t; (void)p; printf("FAIL stream_timer_period called\n"); abort(); }
void *volatile tio_notif_page;
static uint8_t page[0x800], svc[0x400], disp_timer[16], group[16];
static int root_obj, card_obj, n_stage3;
void *tgr_indev_group(void *indev) { n_stage3++; return indev == encoder_obj ? group : NULL; }
void *tgr_indev_next(void *indev) { n_stage3++; return indev ? NULL : encoder_obj; }
unsigned tgr_indev_type(void *indev) { n_stage3++; return indev == encoder_obj ? 4u : 0u; }
bool native_has_flag(void *obj, uint32_t flag) { n_stage3++; (void)obj; (void)flag; return false; }
bool native_wake_overlay(void) { n_stage3++; return false; }
void *tio_lv_group_get_focused(void *g) { n_stage3++; return g == group ? &card_obj : NULL; }
bool tio_lv_group_get_editing(void *g) { n_stage3++; return g == group; }
static void put(uint8_t *base, uint32_t off, const void *p) { memcpy(base + off, &p, sizeof p); }
static void card_world(void)
{
  memset(page, 0, sizeof page);
  memset(svc, 0, sizeof svc);
  put(page, TIO_STOCK_NOTIF_CARD_ROOT, &root_obj);
  page[TIO_STOCK_NOTIF_CARD_SHOWN] = 1;
  put(page, TIO_STOCK_NOTIF_CARD_SERVICE, svc);
  put(page, TIO_STOCK_NOTIF_CARD_OBJ, &card_obj);
  page[TIO_STOCK_NOTIF_CARD_VALID] = 1;
  page[TIO_STOCK_NOTIF_CARD_KIND] = 1;
  put(svc, TIO_STOCK_NOTIF_SVC_DISPLAY_TIMER, disp_timer);
  tio_notif_page = page;
}
/* The host LVGL timer list (callback and user at the host's doubled offsets), as notif_card_up_guard_test.c. */
typedef struct T { uint8_t pad[16]; void (*cb)(void *); void *user; struct T *next; } T;
_Static_assert(offsetof(T, cb) == TIO_STOCK_TIMER_CB && offsetof(T, user) == TIO_STOCK_TIMER_USER, "the host timer layout");
static T nodes[40];
static T *head;
static int n_timer_next;
static void other_tick(void *t) { (void)t; }
static void *walk(void *t) { n_timer_next++; return t ? ((T *)t)->next : head; }
static TBGState guard_block;
static void list_of(unsigned n)
{
  memset(nodes, 0, sizeof nodes);
  for (unsigned i = 0; i < n; i++) { nodes[i].cb = other_tick; nodes[i].next = i + 1 < n ? &nodes[i + 1] : NULL; }
  head = n ? &nodes[0] : NULL;
}
static void guard_at(unsigned i, unsigned decided)
{
  memset(&guard_block, 0, sizeof guard_block);
  guard_block.magic = TBG_MAGIC;
  guard_block.timer = &nodes[i];
  guard_block.decided = (uint8_t)decided;
  nodes[i].cb = tbg_tick;
  nodes[i].user = &guard_block;
}
static LockCtl *fresh(void)
{
  memalign_hook = ctl_memalign;
  free_hook = ctl_free;
  timer_list = NULL;
  reset_world(false);
  if (ctl_page) { munmap(ctl_page, ctl_bytes()); ctl_page = NULL; }
  LockCtl *c = boot();
  CHECK(c->svc.lock.state == TLK_OFF);
  card_world();
  timer_list = walk;
  return c;
}
static LockCtl *unlocked(void)
{
  LockCtl *c = fresh();
  timer_list = NULL;
  folded = true;
  TLKCommand pin = {.pin = {2, 0, 0, 5}};
  TLKReply r = op(TLK_OP_SET_PIN, &pin);
  folded = false;
  CHECK(r.result == TLK_R_OK);
  r = unlock();
  CHECK(r.result == TLK_R_OK && c->svc.lock.state == TLK_UNLOCKED);
  timer_list = walk;
  return c;
}
/* Three detents queued and the guard as set: the poll must be stock's, once, with nothing of ours after the predicate.
 * idle_ticks: TLK_UNLOCKED's idle check on stock's nonzero enc_diff reads the clock once (the lock's own, counted apart). */
static void off_case(LockCtl *c, const char *what, int idle_ticks)
{
  queue(400, 3);
  next_diff = -1;
  mark();
  int st = n_stage3;
  int16_t d = poll_once();
  bool ok = d == -1 && stock_wheel_calls == stock0 + 1 && topic_reads == reads0 && tick_calls == tick0 + idle_ticks &&
            knob_held_calls == knob0 && activity_calls == act0 && c->card_acc == 0 && c->card_step == 0 && n_stage3 == st;
  if (!ok) printf("FAIL guard off (%s): d=%d stock=%d reads=%d ticks=%d knob=%d act=%d acc=%d step=%u stage3=%d\n", what, d,
                  stock_wheel_calls - stock0, topic_reads - reads0, tick_calls - tick0, knob_held_calls - knob0,
                  activity_calls - act0, c->card_acc, c->card_step, n_stage3 - st);
  failures += !ok;
}
static void on_case(LockCtl *c, const char *what)
{
  queue(400, 3);
  mark();
  int16_t d = poll_once();
  bool ok = d == -1 && stock_wheel_calls == stock0 && topic_reads == reads0 + 1 && knob_held_calls == knob0 + 1 &&
            activity_calls == act0 + 1 && c->card_acc == 800 && c->card_step == 1;
  if (!ok) printf("FAIL guard on (%s): d=%d stock=%d acc=%d step=%u\n", what, d, stock_wheel_calls - stock0, c->card_acc, c->card_step);
  failures += !ok;
}
int main(void)
{
  const unsigned off[] = {TBG_OFF_TRIPPED, TBG_OFF_STAYS, TBG_OFF_WRITE, TBG_OFF_READ, TBG_OFF_UNMOUNTED, TBG_OFF_NOTIMER, 8u};
  for (int u = 0; u < 2; u++) {
    const char *where = u ? "TLK_UNLOCKED" : "TLK_OFF";
    /* before the decision: no guard timer in the list (G walks all of it, then false) */
    LockCtl *c = u ? unlocked() : fresh();
    list_of(40);
    n_timer_next = 0;
    off_case(c, where, u);
#if TIO_BOARD
    CHECK(n_timer_next == 41);   /* the guard's full walk, and nothing after it */
#else
    CHECK(n_timer_next == 0);    /* R3 (i): no guard in this tree, no walk */
#endif
    for (unsigned k = 0; k < sizeof off / sizeof *off; k++) {
      c = u ? unlocked() : fresh();
      list_of(40);
      guard_at(17, off[k]);
      off_case(c, where, u);
    }
    /* the positive control: the guard on (and on probation) engages the hold */
    const unsigned on[] = {TBG_ON, TBG_ON_PROBATION};
    for (unsigned k = 0; k < 2; k++) {
      c = u ? unlocked() : fresh();
      list_of(40);
      guard_at(17, on[k]);
#if TIO_BOARD
      on_case(c, where);
#else
      off_case(c, where, u);   /* R3 (i): without the board the guard is never asked, so the hold stays stock */
#endif
    }
    /* stage 1 false (no card): not even the guard walk */
    c = u ? unlocked() : fresh();
    list_of(40);
    guard_at(17, TBG_ON);
    page[TIO_STOCK_NOTIF_CARD_SHOWN] = 0;
    n_timer_next = 0;
    off_case(c, where, u);
    CHECK(n_timer_next == 0);
  }
  if (failures) { printf("wheel_hold_test (real predicate, TIO_BOARD=%d): %d failures\n", TIO_BOARD, failures); return 1; }
  printf("wheel_hold_test: PASS (real predicate and guard, TIO_BOARD=%d: the guard off with a card shown in TLK_OFF and "
         "TLK_UNLOCKED is stock, once, with no read, tick, calibration or activity call of ours; %s)\n", TIO_BOARD, TIO_BOARD ? "the guard on holds" : "no guard walk, the hold always stock");
  return 0;
}
#endif
