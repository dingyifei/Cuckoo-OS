// Ownership oracle for the AMS wrappers. Host only, no device.
// A scripted dispatcher delivers events to ANCS's five table words. Each event is tagged at creation as ours (from an
// AMS operation) or stock's. The real wrapper layer (media_hooks.c, TMA_HOST) and core (media_ams.c) run in between.
// The oracle: the fake ANCS receives exactly the stock events, in order, with identical arguments, and never one of ours.
#include "../src/media-v1/media_ams.h"
#include "../src/media-v1/media_hooks.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

enum { EV_DISCONNECT, EV_DISCOVER, EV_WRITE, EV_SUBSCRIBE, EV_NOTIFY };
typedef struct { int kind; void *conn; uint8_t status; uint8_t uuid[TMA_UUID_BYTES]; bool has_uuid; uint16_t start, end, handle; bool enable;
  uint8_t data[64]; uint16_t len; bool ours; } Ev;

static Ev queue[256]; static unsigned qh, qt;
static Ev ancs_log[256]; static unsigned nlog;
static unsigned table;                 /* words currently ours (TMA_W_*) */
static TMAState st; static bool anchor = true;
static int busy = 0;                   /* ANCS's byte +5 */
static bool ams_present = true; static uint8_t our_status[8]; static unsigned our_ops;
static unsigned ams_groups = 1;        /* AMS service groups in one search's answer */
static uint8_t search_status;          /* the status of our search's completion (stock posts no result after a non-zero one) */
static int discover_ret;               /* the search call's own return (non-zero: refused, no completion) */
static uint32_t clock_ms;
static void *deleted;                  /* the dispatcher drops events for a deleted conn (N5) */
static unsigned gatt_calls, queued_search;
enum { AMS_START = 0x40, AMS_END = 0x4f, EU = 0x45, RC = 0x42, ANCS_NS = 0x21, ANCS_CP = 0x24, ANCS_DS = 0x27, SC = 0x0c };
static int conn_a, conn_b;

static void push(Ev e) { assert(qt < 256); queue[qt++] = e; }
static Ev ev(int kind, void *conn) { Ev e; memset(&e, 0, sizeof e); e.kind = kind; e.conn = conn; return e; }
static Ev disc_result(void *c, const uint8_t *u, uint16_t s, uint16_t e2, bool ours) { Ev e = ev(EV_DISCOVER, c); memcpy(e.uuid, u, 20); e.has_uuid = true; e.start = s; e.end = e2; e.ours = ours; return e; }
static Ev disc_done(void *c, bool ours) { Ev e = ev(EV_DISCOVER, c); e.has_uuid = true; e.ours = ours; return e; }   /* type-0 uuid */
static Ev disc_done_status(void *c, uint8_t s, bool ours) { Ev e = disc_done(c, ours); e.status = s; return e; }
static Ev disc_result_status(void *c, uint8_t s) { Ev e = disc_result(c, tma_ams_uuid, AMS_START, AMS_END, true); e.status = s; return e; }
static Ev sub_done(void *c, uint16_t h, uint8_t s, bool ours) { Ev e = ev(EV_SUBSCRIBE, c); e.handle = h; e.status = s; e.enable = true; e.ours = ours; return e; }
static Ev wr_done(void *c, uint16_t h, uint8_t s, bool ours) { Ev e = ev(EV_WRITE, c); e.handle = h; e.status = s; e.ours = ours; return e; }
static Ev note(void *c, uint16_t h, const char *d, uint16_t n, bool ours) { Ev e = ev(EV_NOTIFY, c); e.handle = h; memcpy(e.data, d, n); e.len = n; e.ours = ours; return e; }

/* ---- fake stock behind the core ---- */
static uint8_t next_status(void) { return our_ops < 8 ? our_status[our_ops++] : 0; }
static int f_discover(void *ctx, void *conn, const uint8_t *u) { (void)ctx; gatt_calls++; assert(!memcmp(u, tma_ams_uuid, 20));
  if (discover_ret) return discover_ret;
  if (busy) queued_search++;                               /* would queue behind ANCS: C1 must make this impossible */
  /* Stock order: the search's completion first, then one result per service group. Not found:
     no callback at all on 1.0.6.11 (ams_present false), a completion with a status on 1.0.7.22 (search_status). */
  if (ams_present) { push(disc_done_status(conn, search_status, true));
    if (!search_status) for (unsigned g = 0; g < ams_groups; g++) push(disc_result(conn, tma_ams_uuid, (uint16_t)(AMS_START + 0x10 * g), (uint16_t)(AMS_END + 0x10 * g), true)); }
  return 0; }
static int find_ret; static uint16_t find_handle = EU;   /* the Entity Update lookup's answer */
static int rc_find_ret; static uint16_t rc_find_handle = RC; static unsigned rc_finds;   /* TMG25: the Remote Command lookup's answer */
static int f_find(void *ctx, void *conn, uint16_t s, uint16_t e, const uint8_t *u, uint16_t *h) { (void)ctx; (void)conn; gatt_calls++;
  assert(s == AMS_START && e == AMS_END);
  if (!memcmp(u, tma_rc_uuid, 20)) { rc_finds++; *h = rc_find_handle; return rc_find_ret; }
  assert(!memcmp(u, tma_eu_uuid, 20)); *h = find_handle; return find_ret; }
/* hold: our next subscribe or write completion is kept back in `held` (late, or never) instead of queued. */
static bool hold; static Ev held; static bool have_held;
static void answer(Ev e) { if (hold) { assert(!have_held); held = e; have_held = true; hold = false; } else push(e); }
/* TMG25: our Remote Command subscribe and writes answer apart from the Entity Update steps (their own status, never `hold`);
 * rc_hold keeps the next one back in rc_held. rc_sub_ret / rc_write_ret: the call's own return (non-zero: no answer). */
static uint8_t rc_sub_status, rc_write_status; static int rc_sub_ret, rc_write_ret; static unsigned rc_subs, rc_writes; static uint8_t rc_last_cmd;
static bool rc_hold, rc_have_held; static Ev rc_held;
static void rc_answer(Ev e) { if (rc_hold) { assert(!rc_have_held); rc_held = e; rc_have_held = true; rc_hold = false; } else push(e); }
/* The Entity Update steps' own returns (non-zero: refused at once, no completion). */
static int sub_ret, track_ret, player_ret;
static int f_sub(void *ctx, void *conn, uint16_t h, uint8_t ccc) { (void)ctx; gatt_calls++; assert(ccc == 1);
  if (h == RC) { rc_subs++; if (!rc_sub_ret) rc_answer(sub_done(conn, h, rc_sub_status, true)); return rc_sub_ret; }
  assert(h == EU); if (sub_ret) return sub_ret;
  answer(sub_done(conn, h, next_status(), true)); return 0; }
static int f_write(void *ctx, void *conn, uint16_t h, const uint8_t *d, uint16_t n) { (void)ctx; gatt_calls++;
  if (h == RC) { assert(n == 1); rc_writes++; rc_last_cmd = d[0]; if (!rc_write_ret) rc_answer(wr_done(conn, h, rc_write_status, true)); return rc_write_ret; }
  assert(h == EU && n && (d[0] == 2 || d[0] == 0)); const int refused = d[0] == 2 ? track_ret : player_ret; if (refused) return refused;   /* the track or the player list */
  answer(wr_done(conn, h, next_status(), true)); return 0; }
static void (*busy_hook)(void), (*pending_hook)(void);   /* run once: in the next busy read (rc_why's last call), or after tma_rc_run's rc_pending store */
static void fire(void (**hook)(void)) { void (*h)(void) = *hook; *hook = NULL; if (h) h(); }
static int f_busy(void *ctx, void *conn) { (void)ctx; fire(&busy_hook); return conn == deleted ? -1 : busy; }
void tma_host_after_pending(TMAState *t) { (void)t; fire(&pending_hook); }
static void f_restore(void *ctx, unsigned mask) { (void)ctx; assert((table & mask) == mask); table &= ~mask; }
static uint32_t f_now(void *ctx) { (void)ctx; return clock_ms; }
static int f_lock(void *ctx) { (void)ctx; return 0; }
static void f_unlock(void *ctx) { (void)ctx; }
static const TMAStock stock = {NULL, f_discover, f_find, f_sub, f_write, f_busy, f_restore, f_now, f_lock, f_unlock};
TMAState *tmh_state(void) { return anchor ? &st : NULL; }
const TMAStock *tmh_stock(void) { return &stock; }

/* ---- fake ANCS originals: log what they get ---- */
static Ev cur;                         /* the event being dispatched */
static void logit(void) { assert(nlog < 256); ancs_log[nlog++] = cur; }
static unsigned link_downs;   /* notif-v1/notif_gone.c: told of every disconnect and of every subscribe completion that goes to stock */
static bool link_seen;        /* and whether both are seen at all: exactly while the subscribe word is ours, the disconnect word goes back later (step, S1) */
void notif_gone_link_down(void) { link_downs++; link_seen = true; }
void notif_gone_link_unseen(void) { link_seen = false; }
void tmh_orig_disconnect(void *c, const void *a) { (void)a; assert(c == cur.conn); logit(); }
void tmh_orig_discover(void *c, uint8_t s, const uint8_t *u, uint16_t a, uint16_t b) {
  assert(c == cur.conn && s == cur.status && a == cur.start && b == cur.end && (u ? !memcmp(u, cur.uuid, 20) : !cur.has_uuid)); logit(); }
void tmh_orig_write(void *c, uint8_t s, uint16_t h) { assert(c == cur.conn && s == cur.status && h == cur.handle); logit(); }
void tmh_orig_subscribe(void *c, uint8_t s, uint16_t h, bool e) { assert(c == cur.conn && s == cur.status && h == cur.handle && e == cur.enable); logit(); }
void tmh_orig_notify(void *c, uint16_t h, const uint8_t *d, uint16_t n) { assert(c == cur.conn && h == cur.handle && n == cur.len && !memcmp(d, cur.data, n)); logit(); }

/* The dispatcher: one table load per event; ours words go to the wrappers, others straight to the original. */
static void step(void);
static void run(void) { while (qh < qt) step(); }
/* The tick's seam after its CAS (TMA_HOST): with `preempt` set, the held completion runs there once, as a client-thread
 * completion preempting the LVGL tick would. */
static bool preempt;
void tma_host_after_cas(TMAState *t) { (void)t; if (!preempt) return; preempt = false; assert(have_held); push(held); have_held = false; run(); }
/* Put e next in line, in front of events already queued (an event that overtakes ours). */
static void push_next(Ev e) { assert(qt < 256); memmove(&queue[qh + 1], &queue[qh], (qt - qh) * sizeof(Ev)); queue[qh] = e; qt++; }
static void step(void) {
  {
    cur = queue[qh++];
    if (cur.conn && cur.conn == deleted) return;
    const uint8_t *u = cur.has_uuid ? cur.uuid : NULL;
    switch (cur.kind) {
    case EV_DISCONNECT: if (table & TMA_W_DISCONNECT) { unsigned n = link_downs, seen = anchor && (table & TMA_W_SUBSCRIBE); tmh_disconnect(cur.conn, NULL); assert(link_downs == n + seen); } else tmh_orig_disconnect(cur.conn, NULL); break;
    case EV_DISCOVER: if (table & TMA_W_DISCOVER) tmh_discover(cur.conn, cur.status, u, cur.start, cur.end); else tmh_orig_discover(cur.conn, cur.status, u, cur.start, cur.end); break;
    case EV_WRITE: if (table & TMA_W_WRITE) tmh_write(cur.conn, cur.status, cur.handle); else tmh_orig_write(cur.conn, cur.status, cur.handle); break;
    case EV_SUBSCRIBE: if (table & TMA_W_SUBSCRIBE) { unsigned n = link_downs, l = nlog; tmh_subscribe(cur.conn, cur.status, cur.handle, cur.enable); assert(!anchor || link_downs - n == nlog - l); } else tmh_orig_subscribe(cur.conn, cur.status, cur.handle, cur.enable); break;
    case EV_NOTIFY: if (table & TMA_W_NOTIFY) tmh_notify(cur.conn, cur.handle, cur.data, cur.len); else tmh_orig_notify(cur.conn, cur.handle, cur.data, cur.len); break;
    }
    assert(link_seen == !!(table & TMA_W_SUBSCRIBE));
  }
}

/* Oracle: ancs_log equals the stock events of queue[0..qt) in order (minus deleted-conn drops). */
static unsigned leaks;
static void oracle(bool allow_leak) {
  unsigned j = 0; leaks = 0;
  for (unsigned i = 0; i < qt; i++) {
    if (queue[i].conn && queue[i].conn == deleted && i >= 0) { /* may or may not have been dropped; skip both sides */ }
    if (queue[i].ours) { if (j < nlog && !memcmp(&ancs_log[j], &queue[i], sizeof(Ev))) { leaks++; j++; } continue; }
    if (j < nlog && !memcmp(&ancs_log[j], &queue[i], sizeof(Ev))) { j++; continue; }
    assert(queue[i].conn == deleted);   /* a stock event may only be missing when the dispatcher dropped it */
  }
  assert(j == nlog);
  if (!allow_leak) assert(leaks == 0);
}

static void publish(void *ctx) { (void)ctx; table = TMA_W_ALL; }
/* A long case outgrows the queue: check the oracle so far, then start the queue and the log again (nothing queued). */
static void flush(void) { assert(qh == qt); oracle(false); qh = qt = nlog = 0; }
static void reset(void) {
  memset(&st, 0, sizeof st); qh = qt = nlog = 0; table = 0; link_seen = false; anchor = true; busy = 0; ams_present = true; memset(our_status, 0, sizeof our_status);
  our_ops = 0; clock_ms = 1000; deleted = NULL; gatt_calls = queued_search = 0; find_ret = 0; find_handle = EU; ams_groups = 1; search_status = 0; discover_ret = 0; hold = have_held = preempt = false;
  rc_find_ret = 0; rc_find_handle = RC; rc_finds = 0; rc_sub_status = rc_write_status = 0; rc_sub_ret = rc_write_ret = 0; rc_subs = rc_writes = 0; rc_last_cmd = 0xee;
  rc_hold = rc_have_held = false; busy_hook = pending_hook = NULL; sub_ret = track_ret = player_ret = 0;
}
/* ANCS's own connect sequence on c: discovery phase 1 (0x1801) and 2 (ANCS), then its three subscribes. */
static const uint8_t u1801[TMA_UUID_BYTES] = {2, 0, 0, 0, 0x01, 0x18}, uancs[TMA_UUID_BYTES] = {0x10, 0, 0, 0, 0xd0, 0x00, 0x2d, 0x12};
static void ancs_connect(void *c) {
  busy = 1; push(disc_result(c, u1801, 1, 9, false)); push(disc_done(c, false)); push(disc_result(c, uancs, 0x20, 0x2f, false));
  run(); busy = 0; push(disc_done(c, false)); run();      /* ANCS clears +5 at its phase-2 end */
  push(sub_done(c, SC, 0, false)); push(sub_done(c, ANCS_NS, 0, false)); push(sub_done(c, ANCS_DS, 0, false)); run();
}
static void track(void *c, int attr, const char *v) { char b[64]; b[0] = 2; b[1] = (char)attr; b[2] = 0; size_t n = strlen(v); memcpy(b + 3, v, n); push(note(c, EU, b, (uint16_t)(n + 3), true)); }

/* What the other threads do while the control thread is inside tma_rc_run (RC12). */
static void disable_and_settle(void) { tma_disable(&st); push(wr_done(&conn_a, ANCS_CP, 0, false)); run(); }   /* LVGL disables; an ANCS write completion settles the words on the client thread */
static void disconnect_now(void) { push(ev(EV_DISCONNECT, &conn_a)); run(); }
static void disable_now(void) { tma_disable(&st); }

/* After a search or a setup step that failed on A: the link stays stopped with the feature on and every word ours, more ANCS completions on
 * it start no search and no resume, and the next link searches again and reaches READY. */
static void only_this_link(void) {
  TMPSnapshot snap; bool stopped; unsigned calls = gatt_calls;
  assert(!st.disabled && st.phase == TMA_STOPPED && !st.deadline && !st.cnt.fail_site && !st.cnt.off_reason && table == TMA_W_ALL);
  clock_ms += 60000; tma_tick(&st, clock_ms); push(sub_done(&conn_a, ANCS_NS, 0, false)); push(wr_done(&conn_a, ANCS_CP, 0, false)); run();
  assert(gatt_calls == calls && st.phase == TMA_STOPPED && !st.cnt.resumes && !st.cnt.overdue && tma_read(&st, &snap, &stopped) && stopped);
  push(ev(EV_DISCONNECT, &conn_a)); run(); assert(table == TMA_W_ALL && st.phase == TMA_IDLE);
  search_status = 0; discover_ret = 0; ams_present = true; sub_ret = track_ret = player_ret = find_ret = 0; find_handle = EU; memset(our_status, 0, sizeof our_status); ancs_connect(&conn_b);
  assert(st.conn == &conn_b && st.phase == TMA_READY && st.cnt.searches == 2 && st.cnt.ready == 1 && !st.disabled);
  assert(tma_read(&st, &snap, &stopped) && !stopped);
}

int main(void) {
  void *A = &conn_a, *B = &conn_b; TMPSnapshot snap; bool stopped;

  // S1: install, ANCS connects, AMS starts after cache-checked evidence, a title arrives.
  reset(); assert(tma_install(&st, publish, NULL) && table == TMA_W_ALL && link_seen);
  ancs_connect(A); assert(st.phase == TMA_READY && st.eu == EU && !queued_search);
  track(A, 2, "Hello"); push(note(A, ANCS_NS, "n", 1, false)); run(); oracle(false);
  assert(tma_read(&st, &snap, &stopped) && snap.title_len == 5 && !memcmp(snap.title, "Hello", 5) && !stopped);
  assert(!tma_install(&st, publish, NULL));                                            /* C3 latch */
  // Its counters (TMC_W_*): one adoption, evidence, one start, one search answered, EU found, every status 0, READY once.
  assert(st.cnt.adoptions == 1 && st.cnt.evidence == 1 && st.cnt.start_fires == 1 && st.cnt.searches == 1 && !st.cnt.discover_fails);
  assert(st.cnt.ams_results == 1 && st.cnt.pre_completions == 1 && !st.cnt.ams_absent && st.cnt.eu_found == 1 && st.cnt.find_status == 0);
  assert(st.start == AMS_START && st.end == AMS_END);
  assert(st.cnt.subscribe_call == 0 && st.cnt.subscribe_status == 0 && st.cnt.track_call == 0 && st.cnt.track_status == 0);
  assert(st.cnt.player_call == 0 && st.cnt.player_status == 0 && st.cnt.ready == 1 && !st.cnt.fail_site && !st.cnt.off_reason);
  assert(st.cnt.notifies == 1 && st.cnt.applied == 1 && !st.cnt.notify_dropped);
  assert(st.cnt.start_blocked == 2 && st.cnt.blocked_bits == TMC_BLOCK_PHASE);   /* ANCS's first subscribe started ours; its next two found our search running */

  // The late install: ANCS connected and subscribed before install, so nothing of ours ran: the
  // counters show no adoption and no start. ANCS's next Control Point write (after a notification) starts it.
  reset(); tma_count_init(&st); ancs_connect(A); assert(tma_install(&st, publish, NULL)); run();
  assert(!st.cnt.adoptions && !st.cnt.start_fires && !st.cnt.start_blocked && st.phase == TMA_IDLE && !st.conn);
  assert(st.cnt.find_status == 0xff && st.cnt.subscribe_status == 0xff && st.cnt.player_status == 0xff && st.cnt.fail_status == 0xff);
  push(note(A, ANCS_NS, "n", 1, false)); push(wr_done(A, ANCS_CP, 0, false)); run();
  assert(st.cnt.adoptions == 1 && st.cnt.evidence_kind == TMA_W_NOTIFY && st.cnt.start_fires == 1 && st.phase == TMA_READY); oracle(false);

  // S2: Service Changed arrives between our search and its answer; ANCS's rediscovery runs; P4 afterwards.
  reset(); tma_install(&st, publish, NULL); busy = 0;
  push(note(A, ANCS_NS, "x", 1, false)); push(wr_done(A, ANCS_CP, 0, false)); /* evidence (notify), then the start trigger */
  ams_present = false; qh = 0; run(); assert(st.phase == TMA_SEARCH && gatt_calls == 1);
  ams_present = true; push(note(A, SC, "sc", 2, false));                               /* ANCS sets +5 in its notify callback */
  busy = 1; run();
  /* our late answer, first in line, in stock order. Its completion arrives while ANCS's +5 is 1: ambiguous, so it is passed
     (a known limit); the AMS result after it is absorbed. */
  push(disc_done(A, true)); push(disc_result(A, tma_ams_uuid, AMS_START, AMS_END, true));
  push(disc_done(A, false)); push(disc_result(A, u1801, 1, 9, false)); run(); busy = 0; push(disc_done(A, false)); run();
  oracle(true); assert(leaks == 1 && st.phase == TMA_STOPPED && !st.cnt.pre_completions && st.cnt.ams_results == 1);
  assert(st.cnt.pre_busy == 1 && st.pre_passed);   /* the leak is counted although AMS was already STOPPED (the realistic order) */
  busy = 1; push(disc_done(A, false)); run(); busy = 0; oracle(true); assert(leaks == 1 && st.cnt.pre_busy == 1);   /* ANCS's own next completion: not counted again */

  // S2b: the same order, and our search failed. The completion is claimed although ANCS is busy and AMS already stopped: ANCS
  // would take it for its own and ignore its real answers for up to 5 s. Only that one: ANCS's own failed completion, next in
  // line, passes. Then the next link works.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "x", 1, false)); run();
  ams_present = false; push(wr_done(A, ANCS_CP, 0, false)); run(); assert(st.phase == TMA_SEARCH);
  busy = 1; push(note(A, SC, "sc", 2, false)); run(); assert(st.phase == TMA_STOPPED && st.cnt.stops == 1);
  push(disc_done_status(A, 1, true)); run(); oracle(false);
  assert(st.cnt.pre_completions == 1 && st.cnt.pre_status == 1 && st.cnt.ams_absent == 1 && !st.cnt.pre_busy && st.phase == TMA_STOPPED && !st.disabled);
  { unsigned n = nlog; push(disc_done_status(A, 1, false)); push(disc_result(A, u1801, 1, 9, false)); run(); busy = 0; oracle(false);
    assert(nlog == n + 2 && st.cnt.pre_completions == 1); }
  only_this_link(); oracle(false);

  // S3: ANCS re-subscribe crossing our subscribe; S4: ANCS Control Point write with status 3 while ours is pending.
  reset(); tma_install(&st, publish, NULL); ancs_connect(A);
  push(sub_done(A, ANCS_NS, 0, false)); push(wr_done(A, ANCS_CP, 3, false)); run(); oracle(false); assert(st.phase == TMA_READY);

  // S5: our write completes with status 3: absorbed, never reaches ANCS; the feature stops on this link only.
  reset(); tma_install(&st, publish, NULL); our_status[1] = 3; ancs_connect(A); oracle(false);
  assert(st.cnt.link_site == TMC_FAIL_TRACK_DONE && st.cnt.link_phase == TMA_WRITE_TRACK && st.cnt.link_status == 3 && st.cnt.link_fails == 1 && st.cnt.track_status == 3 && !st.cnt.ready);
  only_this_link(); oracle(false);

  // S5b: the Entity Update lookup misses (0x33) or answers 0 with handle 0. The failure is the lookup's (TMC_FAIL_EU_FIND, with
  // the lookup's status, 0xff when it returned 0), not a subscribe call's: subscribe is never called.
  // Read as (find status, failure status), the forms below differ; nonzero returns with the same low byte do not (-1, 0xff
  // and 0x1ff all read (0xff, 0xff): media_ams.c next_op).
  static const struct { int ret; uint16_t handle; uint8_t find, status; } miss[] = {{0x33, EU, 0x33, 0x33}, {0, 0, 0, 0xff}, {-1, EU, 0xff, 0xff}, {0x100, EU, 0, 0}};
  for (unsigned k = 0; k < sizeof miss / sizeof *miss; k++) {
    for (unsigned j = 0; j < k; j++) assert(miss[j].find != miss[k].find || miss[j].status != miss[k].status);
    reset(); tma_count_init(&st); find_ret = miss[k].ret; find_handle = miss[k].handle; tma_install(&st, publish, NULL); ancs_connect(A); oracle(false);
    assert(!st.eu && !st.cnt.eu_found && st.cnt.find_status == miss[k].find && st.cnt.subscribe_call == 0xff);
    assert(st.cnt.link_site == TMC_FAIL_EU_FIND && st.cnt.link_phase == TMA_SEARCH && st.cnt.link_status == miss[k].status && st.cnt.link_fails == 1 && !st.cnt.ready);
    only_this_link(); oracle(false);
  }

  // LF1: a setup step that is refused at once or ends with a status, each with the returns and statuses of 1.0.7.22: AMS ends
  // on this link only. Every word stays ours (so does the news of cards gone), no completion reaches ANCS, where status 3 and 4
  // would start pairing, and the next link searches again and reaches READY.
  { enum { SUB = 1, TRACK, PLAYER, FIND }; static const struct { uint8_t at, site, phase; int ret; uint8_t status; } bad[] = {
      {SUB, TMC_FAIL_SUBSCRIBE_CALL, TMA_SEARCH, 1, 0}, {SUB, TMC_FAIL_SUBSCRIBE_CALL, TMA_SEARCH, 0x30, 0}, {FIND, TMC_FAIL_EU_FIND, TMA_SEARCH, 0x33, 0},
      {TRACK, TMC_FAIL_TRACK_CALL, TMA_SUBSCRIBE, 1, 0}, {TRACK, TMC_FAIL_TRACK_CALL, TMA_SUBSCRIBE, 7, 0}, {PLAYER, TMC_FAIL_PLAYER_CALL, TMA_WRITE_TRACK, 7, 0},
      {SUB, TMC_FAIL_SUBSCRIBE_DONE, TMA_SUBSCRIBE, 0, 1}, {SUB, TMC_FAIL_SUBSCRIBE_DONE, TMA_SUBSCRIBE, 0, 2}, {SUB, TMC_FAIL_SUBSCRIBE_DONE, TMA_SUBSCRIBE, 0, 3}, {SUB, TMC_FAIL_SUBSCRIBE_DONE, TMA_SUBSCRIBE, 0, 4},
      {TRACK, TMC_FAIL_TRACK_DONE, TMA_WRITE_TRACK, 0, 1}, {TRACK, TMC_FAIL_TRACK_DONE, TMA_WRITE_TRACK, 0, 2}, {TRACK, TMC_FAIL_TRACK_DONE, TMA_WRITE_TRACK, 0, 3}, {TRACK, TMC_FAIL_TRACK_DONE, TMA_WRITE_TRACK, 0, 4},
      {PLAYER, TMC_FAIL_PLAYER_DONE, TMA_WRITE_PLAYER, 0, 1}, {PLAYER, TMC_FAIL_PLAYER_DONE, TMA_WRITE_PLAYER, 0, 2}, {PLAYER, TMC_FAIL_PLAYER_DONE, TMA_WRITE_PLAYER, 0, 3}, {PLAYER, TMC_FAIL_PLAYER_DONE, TMA_WRITE_PLAYER, 0, 4}};
    for (unsigned k = 0; k < sizeof bad / sizeof *bad; k++) {
      reset(); tma_count_init(&st); tma_install(&st, publish, NULL);
      if (bad[k].at == FIND) find_ret = bad[k].ret; else if (!bad[k].ret) our_status[bad[k].at - SUB] = bad[k].status;
      else *(bad[k].at == SUB ? &sub_ret : bad[k].at == TRACK ? &track_ret : &player_ret) = bad[k].ret;
      ancs_connect(A); oracle(false);
      assert(st.cnt.link_fails == 1 && st.cnt.link_site == bad[k].site && st.cnt.link_phase == bad[k].phase && st.cnt.link_status == (bad[k].ret ? bad[k].ret : bad[k].status));
      assert(!st.pending && !st.pause_from && link_seen && !st.cnt.ready);
      /* What the iPhone still sends on the Entity Update handle stays ours, and is dropped: ANCS never sees it. */
      if (bad[k].at != FIND) { track(A, 2, "late"); run(); oracle(false); assert(st.eu == EU && st.cnt.notify_dropped == 1 && !st.cnt.applied); }
      /* The rest of this link: ANCS's good completions, a Service Changed and its good completions start nothing. A chosen
       * limit of this release: a later one may start again after a Service Changed that comes after the failure. */
      const unsigned refused_calls = gatt_calls;
      for (unsigned j = 0; j < 40; j++) {
        if (j == 20) { busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0; }
        clock_ms += 60000; push(j & 1 ? wr_done(A, ANCS_CP, 0, false) : sub_done(A, ANCS_NS, 0, false)); run();
      }
      assert(gatt_calls == refused_calls && !st.cnt.stops && st.phase == TMA_STOPPED);
      only_this_link(); oracle(false); assert(st.cnt.link_fails == 1); } }

  // LF2: the likely cause, a link that drops during the start: our waiting subscribe ends with status 0 (stock loses its
  // status), the track write is refused because the link has gone, then the disconnect. The next link reaches READY.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "l", 1, false)); run();
  hold = true; push(wr_done(A, ANCS_CP, 0, false)); run(); assert(st.phase == TMA_SUBSCRIBE && have_held);
  track_ret = 1; push(held); have_held = false; run(); assert(st.cnt.subscribe_status == 0 && st.cnt.track_call == 1 && !st.disabled);
  push(ev(EV_DISCONNECT, A)); run(); track_ret = 0; ancs_connect(B); oracle(false);
  assert(st.conn == B && st.phase == TMA_READY && st.cnt.link_fails == 1 && st.cnt.link_site == TMC_FAIL_TRACK_CALL && table == TMA_W_ALL && link_seen);

  // LF3: no number of bad links turns the feature off: 20 in a row, in turn a track write that ends with 1, one refused with 1
  // or 7, and a drop while the subscribe waits. Link 21 reaches READY.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL);
  for (unsigned k = 0; k < 20; k++) {
    our_ops = 0; memset(our_status, 0, sizeof our_status); our_status[1] = k % 4 == 0; track_ret = k % 4 == 1 ? 1 : k % 4 == 2 ? 7 : 0;
    if (k % 4 == 3) hold = true;
    ancs_connect(A); assert(k % 4 == 3 ? st.phase == TMA_SUBSCRIBE && have_held : st.phase == TMA_STOPPED);
    push(ev(EV_DISCONNECT, A)); run(); have_held = false; flush();
    assert(!st.disabled && !st.cnt.fail_site && table == TMA_W_ALL && link_seen && st.phase == TMA_IDLE && st.cnt.searches == k + 1);
  }
  assert(st.cnt.link_fails == 15 && !st.cnt.ready); memset(our_status, 0, sizeof our_status); track_ret = 0;
  ancs_connect(B); oracle(false); assert(st.phase == TMA_READY && st.cnt.ready == 1 && st.cnt.searches == 21);
  // ... and the count stops at 255.
  st.cnt.link_fails = 254;
  for (unsigned k = 0; k < 2; k++) { push(ev(EV_DISCONNECT, B)); run(); track_ret = 1; ancs_connect(B); flush(); assert(st.cnt.link_fails == 255 && st.phase == TMA_STOPPED); }

  // LF4: a second link while the first is stopped: its events all pass to ANCS and start nothing until the first link has
  // gone; then the second one is served.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); track_ret = 7; ancs_connect(A); assert(st.phase == TMA_STOPPED && st.conn == A);
  track_ret = 0; { const unsigned n = gatt_calls; ancs_connect(B); push(note(B, ANCS_NS, "2", 1, false)); push(wr_done(B, ANCS_CP, 0, false)); run(); oracle(false);
    assert(gatt_calls == n && st.conn == A && st.cnt.searches == 1); }
  push(ev(EV_DISCONNECT, A)); run(); push(note(B, ANCS_NS, "2", 1, false)); push(wr_done(B, ANCS_CP, 0, false)); run(); oracle(false);
  assert(st.conn == B && st.phase == TMA_READY && st.cnt.searches == 2);

  // LF5: a step that waits when a Service Changed pauses AMS, and then ends with 1, 3 or 4: absorbed (ANCS would start pairing
  // on 3 and 4), no failure of the link, and the pause still resumes.
  static const uint8_t late[] = {1, 3, 4};
  for (unsigned k = 0; k < sizeof late; k++) {
    reset(); tma_count_init(&st); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "b", 1, false)); run();
    our_status[0] = late[k]; hold = true; push(wr_done(A, ANCS_CP, 0, false)); run(); assert(st.phase == TMA_SUBSCRIBE && have_held);
    busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0; push(held); have_held = false; run();
    oracle(false); assert(!st.cnt.link_fails && st.phase == TMA_STOPPED && st.pause_from == TMA_SUBSCRIBE);
    push(wr_done(A, ANCS_CP, 0, false)); run(); oracle(false); assert(st.phase == TMA_READY && st.cnt.resumes == 1 && st.cnt.resumed_ready == 1 && !st.cnt.link_fails);
  }

  // LF6: a completion on our handle that no step waits for is our own bookkeeping gone wrong: still off for the boot.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); ancs_connect(A); assert(st.phase == TMA_READY);
  push(wr_done(A, EU, 0, true)); run(); oracle(false); assert(st.disabled && st.cnt.fail_site == TMC_FAIL_UNEXPECTED && !st.cnt.link_fails);

  // S6: disconnect with an operation pending, then a new link on the same object address.
  reset(); tma_install(&st, publish, NULL); ams_present = false; busy = 0;
  push(sub_done(A, ANCS_DS, 0, false)); run(); assert(st.phase == TMA_SEARCH);
  push(ev(EV_DISCONNECT, A)); run(); deleted = A; push(disc_result(A, tma_ams_uuid, 1, 2, true)); run(); deleted = NULL;
  assert(st.phase == TMA_IDLE && !st.conn);
  unsigned blocked = st.cnt.start_blocked;
  push(wr_done(A, ANCS_CP, 0, false)); run(); assert(st.phase == TMA_IDLE);             // S7: fresh link, no C1 evidence: no search
  assert(st.cnt.start_blocked == blocked + 1 && (st.cnt.blocked_bits & TMC_BLOCK_EVIDENCE) && st.cnt.adoptions == 2);
  oracle(false);

  // S8: AMS absent (no callback at all). Past 30 s the search is only marked overdue: still SEARCH, not
  // disabled, nothing restored. A switch-off then disables at once with its own reason, first cause and time; the discover
  // word stays until disconnect and passes ANCS's own events.
  reset(); tma_install(&st, publish, NULL); ams_present = false; busy = 0;
  push(sub_done(A, ANCS_DS, 0, false)); run(); assert(st.phase == TMA_SEARCH);
  clock_ms += 29999; tma_tick(&st, clock_ms); assert(!st.cnt.overdue); clock_ms += 2; tma_tick(&st, clock_ms);
  assert(st.cnt.overdue == 1 && st.cnt.overdue_phase == TMA_SEARCH && st.cnt.overdue_ms == clock_ms && !st.disabled && st.phase == TMA_SEARCH);
  assert(!st.cnt.off_reason && !st.cnt.off_ms && !st.cnt.fail_site && table == TMA_W_ALL);
  tma_disable_why(&st, TMC_OFF_SWITCH, clock_ms + 9); assert(st.disabled && st.cnt.off_reason == TMC_OFF_SWITCH && st.cnt.off_ms == clock_ms + 9 && st.cnt.off_phase == TMA_SEARCH);
  push(note(A, ANCS_NS, "y", 1, false)); run(); assert(table & TMA_W_DISCOVER);
  busy = 1; push(disc_result(A, u1801, 1, 9, false)); push(disc_done(A, false)); run(); busy = 0;
  assert(table & TMA_W_DISCOVER); push(ev(EV_DISCONNECT, A)); run(); assert(table == 0); oracle(false);

  // S9: disabled (switch off) while our subscribe is pending: its completion is absorbed, then the word goes back.
  reset(); tma_install(&st, publish, NULL);
  push(note(A, ANCS_NS, "z", 1, false)); push(wr_done(A, ANCS_CP, 0, false)); qh = 0;
  run();                                                                               /* search answered at once: phase SUBSCRIBE */
  assert(st.phase == TMA_SUBSCRIBE || st.phase == TMA_WRITE_TRACK || st.phase == TMA_READY);
  reset(); tma_install(&st, publish, NULL);
  push(note(A, ANCS_NS, "z", 1, false)); run();
  push(wr_done(A, ANCS_CP, 0, false));
  cur = queue[qh++]; tmh_write(cur.conn, cur.status, cur.handle);                      /* start: search queued */
  cur = queue[qh++]; tmh_discover(cur.conn, cur.status, cur.uuid, cur.start, cur.end);
  cur = queue[qh++]; tmh_discover(cur.conn, cur.status, cur.uuid, cur.start, cur.end); /* subscribe now pending */
  assert(st.phase == TMA_SUBSCRIBE); tma_disable(&st);
  push(wr_done(A, ANCS_CP, 0, false)); run(); oracle(false);
  assert(st.phase == TMA_STOPPED && !(table & TMA_W_SUBSCRIBE) && !(table & TMA_W_WRITE) && (table & TMA_W_NOTIFY));

  // S10: the anchor is missing: pure pass-through; an operation of ours then leaks (the stated residual).
  reset(); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "w", 1, false)); push(wr_done(A, ANCS_CP, 0, false)); qh = 0;
  cur = queue[qh++]; tmh_notify(cur.conn, cur.handle, cur.data, cur.len);
  cur = queue[qh++]; tmh_write(cur.conn, cur.status, cur.handle);
  anchor = false; run(); oracle(true); assert(leaks == 2);

  // S12: the HAL-malloc case: our completion and no AMS result after it. The completion is claimed (ANCS idle), nothing
  // advances; past 30 s the search is marked overdue and keeps waiting (not disabled) until the link drops.
  reset(); tma_install(&st, publish, NULL); ams_present = false; push(sub_done(A, ANCS_DS, 0, false)); run();
  push(disc_done(A, true)); run(); oracle(false); assert(st.phase == TMA_SEARCH && st.cnt.pre_completions == 1 && !st.disabled);
  clock_ms += 30001; tma_tick(&st, clock_ms); assert(!st.disabled && st.cnt.overdue == 1 && st.phase == TMA_SEARCH && !st.cnt.off_reason);

  // R1, a late subscribe completion, as the glasses have it. The subscribe call returns, its completion is late:
  // the old 5 s deadline passes, then 30 s, with LVGL ticks in between; then the completion comes with status 0. The step
  // was only marked overdue (once), so the completion continues to the track write and the link reaches READY.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "r", 1, false)); run();
  hold = true; push(wr_done(A, ANCS_CP, 0, false)); run(); assert(st.phase == TMA_SUBSCRIBE && have_held && st.pending == TMA_W_SUBSCRIBE);
  uint32_t armed = clock_ms;
  for (unsigned k = 0; k < 40; k++) { clock_ms += 1000; tma_tick(&st, clock_ms); push(wr_done(A, ANCS_CP, 0, false)); run(); }   /* ANCS's burst goes on */
  assert(clock_ms - armed == 40000 && !st.disabled && st.phase == TMA_SUBSCRIBE && st.cnt.overdue == 1 && st.cnt.overdue_phase == TMA_SUBSCRIBE);
  assert(st.cnt.overdue_ms == armed + 30000 && !st.cnt.off_reason && table == TMA_W_ALL && st.cnt.track_call == 0xff);
  assert(st.cnt.subscribe_ms == armed && !st.cnt.subscribe_done_ms);   /* TMG24 (102): the call's tick; no completion yet */
  push(held); have_held = false; clock_ms += 7; run(); oracle(false);
  assert(st.phase == TMA_READY && st.cnt.subscribe_status == 0 && st.cnt.track_call == 0 && st.cnt.player_status == 0 && st.cnt.ready == 1 && !st.disabled);
  assert(st.cnt.subscribe_done_ms == armed + 40007 && st.cnt.track_done_ms == armed + 40007 && st.cnt.player_done_ms == armed + 40007);   /* the fake answers the writes at once */
  // R2: each step overdue in turn (subscribe, track write, player write): each is marked once, with its phase, and its late
  // status-0 completion continues; the link reaches READY with three overdue marks.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "r", 1, false)); run();
  { static const uint8_t steps[3] = {TMA_SUBSCRIBE, TMA_WRITE_TRACK, TMA_WRITE_PLAYER};
    hold = true; push(wr_done(A, ANCS_CP, 0, false)); run();
    for (unsigned k = 0; k < 3; k++) {
      assert(st.phase == steps[k] && have_held);
      clock_ms += 30000; tma_tick(&st, clock_ms); tma_tick(&st, clock_ms + 1); clock_ms += 5000; tma_tick(&st, clock_ms);   /* once per step */
      assert(st.cnt.overdue == k + 1 && st.cnt.overdue_phase == steps[k] && !st.disabled && st.phase == steps[k]);
      if (k < 2) hold = true; push(held); have_held = false; run();
      /* The ticks, one per step at its own time: the track and player done ticks differ. */
      if (k == 0) assert(st.cnt.subscribe_done_ms == clock_ms && !st.cnt.track_done_ms && !st.cnt.player_done_ms);
      if (k == 1) assert(st.cnt.track_done_ms == clock_ms && st.cnt.subscribe_done_ms == clock_ms - 35000 && !st.cnt.player_done_ms);
      if (k == 2) assert(st.cnt.player_done_ms == clock_ms && st.cnt.track_done_ms == clock_ms - 35000); }
    oracle(false); assert(st.phase == TMA_READY && st.cnt.overdue == 3 && st.cnt.ready == 1 && !st.disabled); }
  // R3: a completion that arrives while overdue with a non-zero status ends AMS on this link, as on time (never passed on).
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "r", 1, false)); run();
  our_status[0] = 3; hold = true; push(wr_done(A, ANCS_CP, 0, false)); run(); assert(st.phase == TMA_SUBSCRIBE);
  clock_ms += 30001; tma_tick(&st, clock_ms); push(held); have_held = false; run(); oracle(false);
  assert(!st.disabled && st.phase == TMA_STOPPED && !st.cnt.fail_site && st.cnt.link_site == TMC_FAIL_SUBSCRIBE_DONE && st.cnt.link_status == 3 && st.cnt.overdue == 1);
  // R4: a subscribe that never completes (stock's silent returns) waits in SUBSCRIBE, not disabled, every word hooked and
  // passing ANCS's events, past any number of ticks; the disconnect settles it, and the next link starts fresh and runs.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "r", 1, false)); run();
  hold = true; push(wr_done(A, ANCS_CP, 0, false)); run(); assert(st.phase == TMA_SUBSCRIBE);
  for (unsigned k = 0; k < 10; k++) { clock_ms += 60000; tma_tick(&st, clock_ms); push(note(A, ANCS_NS, "q", 1, false)); push(wr_done(A, ANCS_CP, 0, false)); run(); }
  oracle(false); assert(st.phase == TMA_SUBSCRIBE && !st.disabled && st.cnt.overdue == 1 && table == TMA_W_ALL && st.cnt.searches == 1);
  push(ev(EV_DISCONNECT, A)); run(); assert(st.phase == TMA_IDLE && !st.conn && !st.pending && !st.deadline && !st.disabled);
  have_held = false; ancs_connect(B); oracle(false);
  assert(st.conn == B && st.phase == TMA_READY && st.cnt.searches == 2 && st.cnt.ready == 1 && st.cnt.overdue == 1);
  // TMG24 (102): a new subscribe call clears the last link's completion ticks, so a link that never completes shows no latency.
  assert(st.cnt.subscribe_done_ms && st.cnt.track_done_ms && st.cnt.player_done_ms);
  push(ev(EV_DISCONNECT, B)); run(); push(note(A, ANCS_NS, "n", 1, false)); run(); hold = true; push(wr_done(A, ANCS_CP, 0, false)); run();
  assert(st.phase == TMA_SUBSCRIBE && st.cnt.subscribe_ms == clock_ms && !st.cnt.subscribe_done_ms && !st.cnt.track_done_ms && !st.cnt.player_done_ms);
  // R5: switch-off while a step waits disables at once (reason SWITCH); its late completion is then absorbed, the word
  // goes back, and nothing more is issued.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "r", 1, false)); run();
  hold = true; push(wr_done(A, ANCS_CP, 0, false)); run(); clock_ms += 30001; tma_tick(&st, clock_ms); assert(st.phase == TMA_SUBSCRIBE && st.cnt.overdue == 1);
  tma_disable_why(&st, TMC_OFF_SWITCH, clock_ms); assert(st.disabled && st.cnt.off_reason == TMC_OFF_SWITCH);
  { unsigned calls = gatt_calls; push(held); have_held = false; run(); oracle(false);
    assert(st.phase == TMA_STOPPED && gatt_calls == calls && !(table & TMA_W_SUBSCRIBE) && !(table & TMA_W_WRITE) && st.cnt.track_call == 0xff); }
  // R6: Service Changed while a step waits stops it as today (STOPPED, stops 1); the late completion is absorbed, not passed.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "r", 1, false)); run();
  hold = true; push(wr_done(A, ANCS_CP, 0, false)); run(); clock_ms += 30001; tma_tick(&st, clock_ms);
  busy = 1; push(note(A, SC, "sc", 2, false)); run(); assert(st.phase == TMA_STOPPED && st.cnt.stops == 1 && !st.disabled);
  { unsigned calls = gatt_calls; push(held); have_held = false; run(); busy = 0; oracle(false); assert(st.phase == TMA_STOPPED && gatt_calls == calls && !st.pending); }

  // R7: the SEARCH step too, as every step. Its deadline only marks it overdue: SEARCH, not disabled,
  // off_reason and off_ms untouched (they mean off for the boot). Its late completion and AMS result, 45 s on, still
  // continue through subscribe and the writes to READY.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "s", 1, false)); run();
  ams_present = false; push(wr_done(A, ANCS_CP, 0, false)); run(); assert(st.phase == TMA_SEARCH && st.search_issued);
  for (unsigned k = 0; k < 45; k++) { clock_ms += 1000; tma_tick(&st, clock_ms); }
  assert(st.phase == TMA_SEARCH && !st.disabled && st.cnt.overdue == 1 && st.cnt.overdue_phase == TMA_SEARCH && !st.cnt.off_reason && !st.cnt.off_ms && table == TMA_W_ALL);
  push(disc_done(A, true)); push(disc_result(A, tma_ams_uuid, AMS_START, AMS_END, true)); run(); oracle(false);
  assert(st.phase == TMA_READY && st.cnt.ready == 1 && st.cnt.ams_results == 1 && st.cnt.overdue == 1 && !st.disabled && !st.cnt.off_reason && !st.cnt.fail_site);

  // R8: the late completion preempts the tick right after its CAS and moves the phase on (to READY here,
  // the fake answering both writes at once). The mark still names the overdue step: SUBSCRIBE.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "p", 1, false)); run();
  hold = true; push(wr_done(A, ANCS_CP, 0, false)); run(); assert(st.phase == TMA_SUBSCRIBE && have_held);
  clock_ms += 30001; preempt = true; tma_tick(&st, clock_ms); assert(!preempt && st.phase == TMA_READY);
  assert(st.cnt.overdue == 1 && st.cnt.overdue_phase == TMA_SUBSCRIBE && st.cnt.overdue_ms == clock_ms); oracle(false);
  // R9: a link that drops 1 s after a step was armed leaves no deadline: ticks long past it, with no
  // link up and then with link B idle (no evidence yet), mark nothing.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "q", 1, false)); run();
  hold = true; push(wr_done(A, ANCS_CP, 0, false)); run(); assert(st.phase == TMA_SUBSCRIBE && st.deadline);
  clock_ms += 1000; push(ev(EV_DISCONNECT, A)); run(); have_held = false; assert(st.phase == TMA_IDLE && !st.deadline);
  clock_ms += 30000; tma_tick(&st, clock_ms); push(wr_done(B, ANCS_CP, 0, false)); run(); assert(st.phase == TMA_IDLE);
  clock_ms += 30000; tma_tick(&st, clock_ms); assert(!st.cnt.overdue && !st.cnt.overdue_ms); oracle(false);

  // D1: the order on the glasses, completion then result, reaches SUBSCRIBE on the result itself, with no wait.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "d", 1, false)); run();
  push(wr_done(A, ANCS_CP, 0, false)); step(); assert(st.phase == TMA_SEARCH && qt - qh == 2);       /* start: completion, result queued */
  step(); assert(st.phase == TMA_SEARCH && st.cnt.pre_completions == 1 && st.pre_seen && !st.result_seen);
  assert(st.deadline && !st.disabled && !st.cnt.fail_site);   /* status 0: only counted; the result or the deadline decides */
  clock_ms = 1234; step(); assert(st.phase == TMA_SUBSCRIBE && st.start == AMS_START && st.end == AMS_END && st.cnt.ams_results == 1);
  run(); oracle(false); assert(st.phase == TMA_READY);
  assert(st.cnt.result_ms == 1234 && st.cnt.pre_status == 0 && !st.cnt.search_passed);   /* TMG24 (94) counters */
  // D2: a type-0 completion after our result is never claimed: it goes to ANCS (the old result-then-completion order; on
  // the device, ANCS's next rediscovery). Right after the result, at READY, and a second one.
  reset(); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "d", 1, false)); run();
  push(wr_done(A, ANCS_CP, 0, false)); step(); step(); step(); assert(st.phase == TMA_SUBSCRIBE);
  push_next(disc_done(A, false)); step(); assert(nlog && ancs_log[nlog - 1].kind == EV_DISCOVER);
  run(); assert(st.phase == TMA_READY); push(disc_done(A, false)); push(disc_done(A, false)); run(); oracle(false);
  assert(st.cnt.pre_completions == 1 && !st.cnt.search_passed);   /* passed after SEARCH: not counted as passed in SEARCH */
  // The same with the old fake order: result, then a completion. The result advances; the completion is ANCS's.
  reset(); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "d", 1, false)); run(); ams_present = false;
  push(wr_done(A, ANCS_CP, 0, false)); run(); assert(st.phase == TMA_SEARCH);
  push(disc_result(A, tma_ams_uuid, AMS_START, AMS_END, true)); push(disc_done(A, false)); run(); oracle(false);
  assert(st.phase == TMA_READY && !st.cnt.pre_completions);
  busy = 1; push(note(A, SC, "sc", 2, false)); push(disc_done(A, false)); run(); busy = 0; oracle(false);   /* after our result: ANCS's own */
  assert(st.phase == TMA_STOPPED && !st.cnt.pre_busy);
  // D3: the leading completion with status 0 while ANCS's +5 is 1: passed, and AMS stops on this link (busy rule).
  reset(); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "d", 1, false)); run(); ams_present = false;
  push(wr_done(A, ANCS_CP, 0, false)); run(); assert(st.phase == TMA_SEARCH);
  busy = 1; push(disc_done(A, true)); run(); busy = 0; oracle(true);
  assert(leaks == 1 && st.phase == TMA_STOPPED && !st.cnt.pre_completions && st.cnt.stops == 1 && st.cnt.search_passed == 1);
  assert(st.cnt.pre_busy == 1 && !st.pre_seen && !st.cnt.fail_site);   /* recorded apart: a device read shows it */
  push(disc_result(A, tma_ams_uuid, AMS_START, AMS_END, true)); run(); oracle(true); assert(leaks == 1 && st.phase == TMA_STOPPED);   /* late result absorbed */
  // The same with status 0x85: claimed, not counted as passed, and AMS stops on this link because the search failed.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "d", 1, false)); run(); ams_present = false;
  push(wr_done(A, ANCS_CP, 0, false)); run(); assert(st.phase == TMA_SEARCH);
  busy = 1; push(disc_done_status(A, 0x85, true)); run(); busy = 0; oracle(false);
  assert(st.phase == TMA_STOPPED && !st.cnt.pre_busy && !st.cnt.search_passed && st.cnt.pre_completions == 1 && st.cnt.pre_status == 0x85 && st.cnt.ams_absent == 1);
  only_this_link(); oracle(false);
  // Not in ANCS's slots (+5 read as -1): passed, and not a busy pass.
  reset(); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "d", 1, false)); run(); ams_present = false;
  push(wr_done(A, ANCS_CP, 0, false)); run(); busy = -1; push(disc_done(A, false)); run(); busy = 0; oracle(false);
  assert(!st.cnt.pre_busy && !st.cnt.pre_completions && st.cnt.search_passed == 1);
  // D4: the leading completion with a non-zero status fails the search at once, on this link only. 1 is
  // what the AP of 1.0.7.22 makes of "not found"; 0x85 stands for any other status.
  { static const uint8_t sts[2] = {1, 0x85};
    for (unsigned k = 0; k < 2; k++) {
      reset(); tma_count_init(&st); tma_install(&st, publish, NULL); search_status = sts[k]; ancs_connect(A); oracle(false);
      assert(st.cnt.ams_absent == 1 && st.cnt.pre_completions == 1 && st.cnt.pre_status == sts[k] && !st.cnt.ams_results && st.cnt.find_status == 0xff && !st.cnt.result_ms);
      only_this_link(); oracle(false); } }
  // Switched off while the search is out: the failed completion gives back at once every word nothing of ours can still arrive
  // on: only discover (our search was issued) and disconnect stay ours, without waiting for the next passed event.
  reset(); tma_install(&st, publish, NULL); search_status = 0x85; push(note(A, ANCS_NS, "d", 1, false)); run();
  push(wr_done(A, ANCS_CP, 0, false)); step(); assert(st.phase == TMA_SEARCH && table == TMA_W_ALL); tma_disable(&st);
  step(); assert(table == (TMA_W_DISCOVER | TMA_W_DISCONNECT)); run(); oracle(false);
  // D4b: the search call refused at once: the same, and no completion of ours is owed. ANCS's own next search, failed, is its own.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); discover_ret = 1; ancs_connect(A); oracle(false);
  assert(st.cnt.discover_fails == 1 && !st.search_issued && !st.cnt.ams_absent && !st.cnt.pre_completions);
  busy = 1; push(disc_done_status(A, 1, false)); run(); busy = 0; oracle(false); assert(!st.cnt.pre_busy && !st.cnt.stops && !st.claimed);
  only_this_link(); oracle(false);
  // D5: two AMS groups in one answer: advance on the first, absorb the second.
  reset(); tma_install(&st, publish, NULL); ams_groups = 2; ancs_connect(A); oracle(false);
  assert(st.phase == TMA_READY && st.start == AMS_START && st.end == AMS_END && st.cnt.ams_results == 2 && st.cnt.pre_completions == 1);
  // D6: only one completion is claimed per search: a second leading one (none is expected) goes to ANCS.
  reset(); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "d", 1, false)); run(); ams_present = false;
  push(wr_done(A, ANCS_CP, 0, false)); run(); push(disc_done(A, true)); push(disc_done(A, false)); run(); oracle(false);
  assert(st.cnt.pre_completions == 1 && st.phase == TMA_SEARCH && st.cnt.search_passed == 1);
  // D7: an AMS result with an empty or reversed range is a failed search (ams_absent, this link only), never a lookup.
  for (int k = 0; k < 2; k++) {
    reset(); tma_count_init(&st); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "d", 1, false)); run(); ams_present = false;
    push(wr_done(A, ANCS_CP, 0, false)); run(); push(disc_done(A, true));
    push(disc_result(A, tma_ams_uuid, k ? AMS_END : 0, k ? AMS_START : 0, true)); run(); oracle(false);
    assert(st.cnt.ams_absent == 1 && st.cnt.find_status == 0xff); only_this_link(); oracle(false);
  }
  // An AMS result with a non-zero status (stock forwards results with 0; defensive) is a failed search too.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "d", 1, false)); run(); ams_present = false;
  push(wr_done(A, ANCS_CP, 0, false)); run(); push(disc_done(A, true)); push(disc_result_status(A, 0x0a)); run(); oracle(false);
  assert(st.cnt.ams_absent == 1 && st.cnt.find_status == 0xff); only_this_link(); oracle(false);
  // D8: a second search after a reconnect claims its own leading completion (pre_seen goes back to 0 at the disconnect).
  reset(); tma_install(&st, publish, NULL); ancs_connect(A); assert(st.phase == TMA_READY && st.cnt.pre_completions == 1);
  push(ev(EV_DISCONNECT, A)); run(); ancs_connect(A); oracle(false);
  assert(st.phase == TMA_READY && st.cnt.searches == 2 && st.cnt.pre_completions == 2 && st.cnt.adoptions == 2);
  // D10: a busy completion before any search of ours is ANCS's: not counted. Then two searches on two links, each with
  // its leading completion passed to a busy ANCS: counted once per search (the owed-completion flag is reset per search).
  reset(); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "d", 1, false)); run(); assert(st.phase == TMA_IDLE && !st.search_issued);
  busy = 1; push(disc_done(A, false)); run(); busy = 0; assert(!st.cnt.pre_busy);
  ams_present = false; push(wr_done(A, ANCS_CP, 0, false)); run(); busy = 1; push(disc_done(A, true)); run(); busy = 0; assert(st.cnt.pre_busy == 1);
  push(ev(EV_DISCONNECT, A)); run(); push(note(A, ANCS_NS, "e", 1, false)); push(wr_done(A, ANCS_CP, 0, false)); run(); assert(st.phase == TMA_SEARCH);
  busy = 1; push(disc_done(A, true)); run(); busy = 0; oracle(true); assert(leaks == 2 && st.cnt.pre_busy == 2);
  // D9: events on another link while ours is searching are not ours and are not counted as passed while searching.
  reset(); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "d", 1, false)); run(); ams_present = false;
  push(wr_done(A, ANCS_CP, 0, false)); run(); assert(st.phase == TMA_SEARCH);
  push(disc_done(B, false)); push(disc_result(B, u1801, 1, 9, false)); run(); oracle(false); assert(!st.cnt.search_passed && st.phase == TMA_SEARCH);

  // S13: Service Changed after READY pauses AMS on the link (STOPPED, the EU a drop filter, the
  // stopped flag); while ANCS rediscovers (+5 == 1) nothing resumes. ANCS's first status-0 completion with +5 back at 0 resumes
  // with exactly the two attribute writes on the kept EU (no search, no lookup, no subscribe); READY clears the stopped flag,
  // and EU updates are applied again.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); ancs_connect(A); assert(st.phase == TMA_READY);
  unsigned calls = gatt_calls; clock_ms = 70000; push(note(A, SC, "sc", 2, false)); busy = 1; run();
  assert(st.phase == TMA_STOPPED && st.pause_from == TMA_READY && st.cnt.stops == 1 && st.cnt.pause_ms == 70000 && st.cnt.pause_phase == TMA_READY);
  track(A, 2, "Later"); push(sub_done(A, ANCS_NS, 0, false)); run();
  assert(st.cnt.notify_dropped == 1 && st.cnt.resume_blocked == TMC_RB_BUSY && !st.cnt.resumes && gatt_calls == calls);
  assert(tma_read(&st, &snap, &stopped) && stopped);
  busy = 0; clock_ms = 70700; push(sub_done(A, ANCS_DS, 0, false)); run();
  assert(gatt_calls == calls + 2 && st.phase == TMA_READY && st.cnt.ready == 2 && st.cnt.resumes == 1 && st.cnt.resumed_ready == 1);
  assert(st.cnt.resume_ms == 70700 && !st.resumes_run && !st.pause_from && !st.cnt.resume_blocked && st.cnt.searches == 1 && !st.disabled);
  track(A, 2, "Again"); run(); oracle(false);
  assert(tma_read(&st, &snap, &stopped) && !stopped && snap.title_len == 5 && !memcmp(snap.title, "Again", 5));

  // SR1: a Service Changed in each phase. SEARCH: no EU, so it stays stopped for the link (NO_EU), with no GATT call.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "a", 1, false)); run();
  ams_present = false; push(wr_done(A, ANCS_CP, 0, false)); run(); assert(st.phase == TMA_SEARCH);
  busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0; assert(st.phase == TMA_STOPPED && st.pause_from == TMA_SEARCH);
  calls = gatt_calls; clock_ms += 60000; push(sub_done(A, ANCS_NS, 0, false)); push(wr_done(A, ANCS_CP, 0, false)); run(); oracle(false);
  assert(st.cnt.resume_blocked == TMC_RB_NO_EU && st.cnt.resume_refusals == 1 && !st.cnt.resumes && gatt_calls == calls && st.phase == TMA_STOPPED);
  // SUBSCRIBE, WRITE_TRACK, WRITE_PLAYER: our step's late completion is owed (PENDING) until it is absorbed, never passed;
  // then the resume subscribes again on the kept EU without a lookup (3 calls) after a SUBSCRIBE-phase pause, or writes from
  // the track list (2 calls) after a write-phase pause.
  { static const uint8_t ph[3] = {TMA_SUBSCRIBE, TMA_WRITE_TRACK, TMA_WRITE_PLAYER};
    for (unsigned k = 0; k < 3; k++) {
      reset(); tma_count_init(&st); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "b", 1, false)); run();
      hold = true; push(wr_done(A, ANCS_CP, 0, false)); run();
      for (unsigned j = 0; j < k; j++) { hold = true; push(held); have_held = false; run(); }
      assert(st.phase == ph[k] && have_held && st.pending);
      busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0; assert(st.phase == TMA_STOPPED && st.pause_from == ph[k]);
      calls = gatt_calls; push(wr_done(A, ANCS_CP, 0, false)); run(); assert(st.cnt.resume_blocked == TMC_RB_PENDING && gatt_calls == calls);
      push(held); have_held = false; run(); assert(!st.pending && st.phase == TMA_STOPPED && gatt_calls == calls);   /* absorbed */
      uint8_t find = st.cnt.find_status;
      push(wr_done(A, ANCS_CP, 0, false)); run(); oracle(false);
      /* + 1: this link's first READY also subscribes to Remote Command (TMG25) */
      assert(gatt_calls == calls + (k ? 2u : 3u) + 1u && rc_subs == 1 && st.rc_sub == 2 && st.phase == TMA_READY && st.cnt.resumes == 1 && st.cnt.resumed_ready == 1);
      assert(st.cnt.find_status == find && st.cnt.searches == 1 && st.cnt.ready == 1 && !st.disabled);
    } }

  // SR2 (A2): 5 s between two resumes on one link. The first resume after a pause is not delayed.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); ancs_connect(A); clock_ms = 100000;
  busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0; push(sub_done(A, ANCS_NS, 0, false)); run();
  assert(st.cnt.resumes == 1 && st.phase == TMA_READY && st.cnt.resume_ms == 100000);
  clock_ms = 101000; busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0;
  calls = gatt_calls; clock_ms = 104999; push(sub_done(A, ANCS_NS, 0, false)); run();
  assert(st.cnt.resume_blocked == TMC_RB_SPACING && gatt_calls == calls && st.phase == TMA_STOPPED);
  clock_ms = 105000; push(wr_done(A, ANCS_CP, 0, false)); run(); oracle(false);
  assert(st.cnt.resumes == 2 && st.phase == TMA_READY && gatt_calls == calls + 2 && st.cnt.resume_ms == 105000);
  // The step ticks describe the resume: subscribe skipped (0 ms at the resume), the track write's own delta.
  clock_ms = 111000; busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0; hold = true; push(wr_done(A, ANCS_CP, 0, false)); run();
  assert(st.phase == TMA_WRITE_TRACK && st.cnt.subscribe_ms == 111000 && st.cnt.subscribe_done_ms == 111000 && !st.cnt.track_done_ms && !st.cnt.player_done_ms);
  clock_ms = 111250; push(held); have_held = false; run(); oracle(false);
  assert(st.phase == TMA_READY && st.cnt.track_done_ms == 111250 && st.cnt.player_done_ms == 111250 && st.cnt.subscribe_ms == 111000);

  // SR3: the per-link bound. Three resumes each cut by a second Service Changed during the writes (each pauses again with a
  // write owed, which is absorbed; each resume starts again at the track write); the fourth check is BOUND and the link stays
  // stopped until disconnect. The next link starts fresh with the ordinary search, and its resumes work.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); ancs_connect(A);
  busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0;
  for (unsigned k = 0; k < 3; k++) {
    clock_ms += 5000; hold = true; push(wr_done(A, ANCS_CP, 0, false)); run();
    assert(st.resumes_run == k + 1 && st.phase == TMA_WRITE_TRACK && have_held && st.resuming);
    busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0; assert(st.phase == TMA_STOPPED && st.pause_from == TMA_WRITE_TRACK);
    push(held); have_held = false; run(); assert(!st.pending);
  }
  clock_ms += 5000; calls = gatt_calls; push(wr_done(A, ANCS_CP, 0, false)); clock_ms += 60000; push(sub_done(A, ANCS_NS, 0, false)); run(); oracle(false);
  assert(st.cnt.resume_blocked == TMC_RB_BOUND && gatt_calls == calls && st.cnt.resumes == 3 && !st.cnt.resumed_ready && st.cnt.stops == 4);
  push(ev(EV_DISCONNECT, A)); run(); assert(!st.resumes_run && !st.resuming && !st.pause_from && !st.link_resumed);
  ancs_connect(A); assert(st.phase == TMA_READY && st.cnt.searches == 2);
  busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0; push(sub_done(A, ANCS_NS, 0, false)); run(); oracle(false);
  assert(st.phase == TMA_READY && st.cnt.resumes == 4 && st.cnt.resumed_ready == 1);
  // ... and READY resets the bound: four Service Changed cycles that each reach READY all resume.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); ancs_connect(A);
  for (unsigned k = 0; k < 4; k++) { clock_ms += 5000; busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0; push(wr_done(A, ANCS_CP, 0, false)); run();
    assert(st.phase == TMA_READY && !st.resumes_run && st.cnt.resumes == k + 1); }
  oracle(false);

  // SR4: the boot cap counts resumes that did not reach READY. 32 of them, over links (at most 3 per link): the 33rd check,
  // on a fresh link, is CAP.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL);
  while (st.cnt.resumes < 32) {
    ancs_connect(A); busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0;
    for (unsigned k = 0; k < 3 && st.cnt.resumes < 32; k++) {
      clock_ms += 5000; hold = true; push(wr_done(A, ANCS_CP, 0, false)); run(); assert(have_held);
      busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0; push(held); have_held = false; run();
    }
    push(ev(EV_DISCONNECT, A)); run(); flush();
  }
  ancs_connect(A); busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0;
  clock_ms += 5000; calls = gatt_calls; push(wr_done(A, ANCS_CP, 0, false)); run(); oracle(false);
  assert(st.cnt.resume_blocked == TMC_RB_CAP && gatt_calls == calls && st.cnt.resumes == 32 && !st.cnt.resumed_ready && st.phase == TMA_STOPPED);
  // 40 cycles that each reach READY on one link: the 41st still resumes (successes never use up the cap).
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); ancs_connect(A); flush();
  for (unsigned k = 0; k < 41; k++) {
    clock_ms += 5000; busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0; push(wr_done(A, ANCS_CP, 0, false)); run();
    assert(st.phase == TMA_READY && st.cnt.resumes == k + 1 && st.cnt.resumed_ready == k + 1); flush();
  }
  assert(st.cnt.ready == 42 && !st.cnt.resume_blocked);
  // SR4(c): 34 chains of two resumes each (a second Service Changed cuts the first resume's writes),
  // each ending in READY: READY credits the whole chain, so none of them counts toward the cap, and the next resume fires.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); ancs_connect(A); flush();
  for (unsigned k = 0; k < 34; k++) {
    clock_ms += 5000; busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0;
    hold = true; push(wr_done(A, ANCS_CP, 0, false)); run(); assert(have_held && st.resumes_run == 1);
    busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0; push(held); have_held = false; run();
    clock_ms += 5000; push(wr_done(A, ANCS_CP, 0, false)); run();
    assert(st.phase == TMA_READY && st.cnt.resumes == 2 * (k + 1) && st.cnt.resumed_ready == 2 * (k + 1) && !st.resumes_run); flush();
  }
  clock_ms += 5000; busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0; push(wr_done(A, ANCS_CP, 0, false)); run(); flush();
  assert(st.phase == TMA_READY && st.cnt.resumes == 69 && st.cnt.resumed_ready == 69 && !st.cnt.resume_blocked);

  // SR5: a disconnect during a resume with our write owed: the per-link fields go, the late completion is dropped (N5), and the
  // next link adopts, gets C1 evidence and runs the ordinary search.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); ancs_connect(A);
  busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0; hold = true; push(wr_done(A, ANCS_CP, 0, false)); run();
  assert(st.phase == TMA_WRITE_TRACK && st.resuming && st.pending == TMA_W_WRITE);
  push(ev(EV_DISCONNECT, A)); run(); assert(!st.conn && !st.pending && !st.resuming && !st.resumes_run && st.phase == TMA_IDLE);
  deleted = A; push(held); have_held = false; run(); deleted = NULL;
  ancs_connect(B); oracle(false); assert(st.conn == B && st.phase == TMA_READY && st.cnt.searches == 2 && st.cnt.resumes == 1 && !st.cnt.resumed_ready);

  // SR6: refusals. A non-zero-status ANCS completion is STATUS; disabled while paused is DISABLED, and the words nothing of ours
  // can arrive on go back (the EU keeps its drop filter until disconnect).
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); ancs_connect(A);
  busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0; calls = gatt_calls;
  push(wr_done(A, ANCS_CP, 3, false)); run(); assert(st.cnt.resume_blocked == TMC_RB_STATUS && gatt_calls == calls && st.cnt.resume_refusals == 1);
  // The refusal count moves when the reason changes, not on each completion.
  push(wr_done(A, ANCS_CP, 3, false)); run(); assert(st.cnt.resume_refusals == 1);
  busy = 1; push(wr_done(A, ANCS_CP, 0, false)); push(wr_done(A, ANCS_CP, 0, false)); run(); busy = 0;
  assert(st.cnt.resume_blocked == TMC_RB_BUSY && st.cnt.resume_refusals == 2 && gatt_calls == calls);
  tma_disable(&st); push(wr_done(A, ANCS_CP, 0, false)); run(); oracle(false);
  assert(st.cnt.resume_blocked == TMC_RB_DISABLED && gatt_calls == calls && !(table & (TMA_W_WRITE | TMA_W_SUBSCRIBE)) && (table & TMA_W_NOTIFY));
  push(ev(EV_DISCONNECT, A)); run(); assert(table == 0); oracle(false);

  // SR7: a resume write that fails with status 3 is absorbed, never passed to ANCS, and ends AMS on this link (as on the first
  // start). Ops: the first start's subscribe, track and player, then the resume's track write.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); our_status[3] = 3; ancs_connect(A);
  busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0; push(wr_done(A, ANCS_CP, 0, false)); run(); oracle(false);
  assert(!st.disabled && st.phase == TMA_STOPPED && !st.pause_from && !st.cnt.fail_site && table == TMA_W_ALL);
  assert(st.cnt.link_site == TMC_FAIL_TRACK_DONE && st.cnt.link_status == 3 && st.cnt.link_fails == 1 && st.cnt.resumes == 1 && !st.cnt.resumed_ready);
  calls = gatt_calls; clock_ms += 60000; push(wr_done(A, ANCS_CP, 0, false)); run(); assert(gatt_calls == calls && st.cnt.resumes == 1);   /* no second resume on this link */
  push(ev(EV_DISCONNECT, A)); run(); ancs_connect(B); oracle(false); assert(st.phase == TMA_READY && st.cnt.ready == 2 && !st.disabled);

  // SR7b: 32 links on which the resume's write fails: then only the resumes stop (the cap); a fresh link still reaches READY.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL);
  for (unsigned k = 0; k < 33; k++) {
    track_ret = 0; ancs_connect(A); assert(st.phase == TMA_READY && st.cnt.ready == k + 1);
    busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0; clock_ms += 5000; track_ret = 1; push(wr_done(A, ANCS_CP, 0, false)); run();
    assert(st.phase == TMA_STOPPED && !st.disabled && table == TMA_W_ALL && st.cnt.resumes == (k < 32 ? k + 1 : 32) && st.cnt.link_fails == st.cnt.resumes);
    assert(st.cnt.resume_blocked == (k < 32 ? 0 : TMC_RB_CAP));
    push(ev(EV_DISCONNECT, A)); run(); flush();
  }

  // SR8: notify-path purity while paused: EU and ANCS notifications, +5 toggling, make no GATT call and no resume; the pause
  // is not counted again.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); ancs_connect(A);
  busy = 1; push(note(A, SC, "sc", 2, false)); run(); uint32_t paused_at = st.cnt.pause_ms; calls = gatt_calls;
  for (unsigned k = 0; k < 20; k++) { busy = (int)(k & 1); clock_ms += 3000; track(A, 2, "x"); push(note(A, ANCS_NS, "n", 1, false)); run(); }
  busy = 0; oracle(false);
  assert(gatt_calls == calls && !st.cnt.resumes && !st.cnt.resume_refusals && st.cnt.stops == 1 && st.cnt.pause_ms == paused_at && st.phase == TMA_STOPPED);

  // S14: Service Changed while our write is due, then a disable: the write word stays ours until that completion, which
  // is absorbed (with the phase alone the word would go back and the completion would reach ANCS).
  reset(); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "v", 1, false)); run();
  push(wr_done(A, ANCS_CP, 0, false)); step(); step(); step();                     /* start, AMS result, its completion */
  assert(st.phase == TMA_SUBSCRIBE); step(); assert(st.phase == TMA_WRITE_TRACK && st.pending == TMA_W_WRITE && qh + 1 == qt);
  busy = 1; push_next(note(A, SC, "sc", 2, false)); step(); assert(st.phase == TMA_STOPPED && st.pending == TMA_W_WRITE);
  tma_disable(&st); push_next(note(A, ANCS_NS, "u", 1, false)); step(); assert(table & TMA_W_WRITE);
  run(); busy = 0; oracle(false); assert(!st.pending && !(table & TMA_W_WRITE) && !(table & TMA_W_SUBSCRIBE));
  // A disconnect while our write is due ends it: nothing pending, and the late completion never arrives (N5 drop).
  reset(); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "s", 1, false)); run();
  push(wr_done(A, ANCS_CP, 0, false)); step(); step(); step(); step(); assert(st.phase == TMA_WRITE_TRACK && st.pending == TMA_W_WRITE);
  push_next(ev(EV_DISCONNECT, A)); step(); assert(!st.pending && st.phase == TMA_IDLE && !st.conn);
  deleted = A; run(); deleted = NULL; oracle(false);
  // A disconnect ends the old link's player state; the next link stays stopped until AMS is ready again (finding 4).
  reset(); tma_install(&st, publish, NULL); ancs_connect(A); push(note(A, EU, "\x00\x01\x00" "1,1.0,5", 10, true)); run();
  assert(tma_read(&st, &snap, &stopped) && snap.have_state && !stopped);
  push(ev(EV_DISCONNECT, A)); run(); assert(tma_read(&st, &snap, &stopped) && !snap.have_state && stopped);
  push(note(A, ANCS_NS, "t", 1, false)); run(); assert(st.conn == A && tma_read(&st, &snap, &stopped) && stopped);
  oracle(false);

  // A second ANCS link (another device) is never adopted while one is ours, and gets nothing claimed.
  reset(); tma_install(&st, publish, NULL); ancs_connect(A); ancs_connect(B); push(note(B, EU, "\x02\x02\x00x", 4, false)); run(); oracle(false);

  // ---- TMG25: AMS Remote Command (the client-thread side; the control thread's write is tested elsewhere) --------------------
  // RC1: the first start looks Remote Command up right after the Entity Update (one more find), and the first READY
  // subscribes to it once; that completion is claimed, never reaches ANCS, and does not hold READY back.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); ancs_connect(A); oracle(false);
  assert(st.phase == TMA_READY && st.rc == RC && st.rcnt.find == 0 && rc_finds == 1 && rc_subs == 1 && st.rc_sub == 2 && st.rcnt.sub_status == 0);
  assert(st.cnt.ready == 1 && !st.disabled && !__atomic_load_n(&st.rc_list, __ATOMIC_RELAXED));
  // RC2: its notifications carry the supported list, one RemoteCommandID per byte (reserved IDs ignored); claimed, never passed.
  { const char list[] = {0, 1, 3, 4, 20}; push(note(A, RC, list, sizeof list, true)); run(); oracle(false);
    assert(st.rc_list == (TMA_RC_KNOWN | 0x1bu) && st.rcnt.notifies == 1);
    push(note(A, RC, "", 0, true)); run(); oracle(false); assert(st.rc_list == TMA_RC_KNOWN && st.rcnt.notifies == 2); }   /* an empty list is known */
  // RC3: a Remote Command write's completion with status 3 is claimed and never passed (stock ANCS would start
  // pairing): the write in flight (as the control thread leaves it) gets its status, AMS stays READY and on.
  st.rc_ticket = 5; __atomic_store_n(&st.rc_pending, 1, __ATOMIC_SEQ_CST);
  { unsigned before = st.claimed; push(wr_done(A, RC, 3, true)); run(); oracle(false);
    assert(!st.rc_pending && st.rc_done == TMA_RC_RECORD(5, 3, 0) && st.claimed == before + 1 && st.rcnt.completions == 1 && st.rcnt.errors == 1);
    assert(st.rcnt.last_status == 3 && st.phase == TMA_READY && !st.disabled && table == TMA_W_ALL); }
  // ... and a status-0 completion records 0 for its ticket.
  st.rc_ticket = 6; __atomic_store_n(&st.rc_pending, 1, __ATOMIC_SEQ_CST); clock_ms = 2345; push(wr_done(A, RC, 0, true)); run(); oracle(false);
  assert(st.rc_done == TMA_RC_RECORD(6, 0, 0) && st.rcnt.done_ms == 2345 && st.rcnt.errors == 1);
  // RC4: a completion with nothing in flight (a late one) is claimed all the same and changes no record.
  push(wr_done(A, RC, 0x0e, true)); run(); oracle(false); assert(st.rc_done == TMA_RC_RECORD(6, 0, 0) && st.rcnt.unasked == 1);
  // RC5: disabled while a Remote Command write is in flight: settle keeps the write word (ANCS's own events
  // still pass through it), the completion is claimed, and only then the word goes back.
  st.rc_ticket = 7; __atomic_store_n(&st.rc_pending, 1, __ATOMIC_SEQ_CST); tma_disable(&st);
  push(note(A, ANCS_NS, "k", 1, false)); push(wr_done(A, ANCS_CP, 0, false)); run();
  assert((table & TMA_W_WRITE) && !(table & TMA_W_SUBSCRIBE));      /* subscribe went back; write is kept for our completion */
  push(wr_done(A, RC, 3, true)); run(); oracle(false);
  assert(!(table & TMA_W_WRITE) && st.rc_done == TMA_RC_RECORD(7, 3, 0) && !st.rc_pending);
  push(ev(EV_DISCONNECT, A)); run(); assert(table == 0); oracle(false);
  // RC6: our Remote Command subscribe is due when Service Changed pauses AMS and then a disable comes: the subscribe word is
  // kept until its completion, which is claimed (and its status 3 is no AMS failure).
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); rc_hold = true; rc_sub_status = 3; ancs_connect(A);
  assert(st.phase == TMA_READY && st.rc_sub == 1 && rc_have_held);
  busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0; assert(st.phase == TMA_STOPPED);
  tma_disable(&st); push(wr_done(A, ANCS_CP, 0, false)); run(); assert(table & TMA_W_SUBSCRIBE);
  push(rc_held); rc_have_held = false; run(); oracle(false);
  assert(st.rc_sub == 2 && st.rcnt.sub_status == 3 && !(table & TMA_W_SUBSCRIBE) && !st.cnt.fail_site);
  // RC7: a disconnect forgets the handle, the subscribe state, the list and a write in flight; the next link looks Remote
  // Command up and subscribes again.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); ancs_connect(A);
  { const char list[] = {2}; push(note(A, RC, list, 1, true)); run(); }
  st.rc_ticket = 9; __atomic_store_n(&st.rc_pending, 1, __ATOMIC_SEQ_CST);
  push(ev(EV_DISCONNECT, A)); run(); assert(!st.rc && !st.rc_sub && !st.rc_list && !st.rc_pending && !st.conn);
  assert(st.rcnt.find == 0xff && st.rcnt.sub_status == 0xff);        /* the old link's statuses are not the next one's */
  ancs_connect(B); oracle(false); assert(st.conn == B && st.rc == RC && rc_finds == 2 && rc_subs == 2 && st.rc_sub == 2);
  // RC8: no Remote Command (the lookup misses, answers handle 0, or answers the Entity Update handle): the feed reaches READY
  // as before, nothing is subscribed, and that handle is not ours.
  { static const struct { int ret; uint16_t handle; } miss[] = {{0x0a, RC}, {0, 0}, {0, EU}};
    for (unsigned k = 0; k < 3; k++) {
      reset(); tma_count_init(&st); tma_install(&st, publish, NULL); rc_find_ret = miss[k].ret; rc_find_handle = miss[k].handle; ancs_connect(A); oracle(false);
      assert(st.phase == TMA_READY && !st.rc && !rc_subs && st.rc_sub == 0 && st.rcnt.find == (uint8_t)miss[k].ret && !st.disabled);
      push(wr_done(A, RC, 3, false)); run(); oracle(false); } }   /* passed: not a handle of ours */
  // RC9: the subscribe call refused at once: no completion is due (rc_sub 2), AMS unaffected, and its return is the subscribe
  // status the counter read shows, never as 0 (subscribed) or 0xff (not yet). Refused on a second link too, after a good first one.
  { static const struct { int ret; uint8_t shown; } no[] = {{0x11, 0x11}, {0x100, 0xfe}, {-1, 0xfe}};
    for (unsigned k = 0; k < 3; k++) {
      reset(); tma_count_init(&st); tma_install(&st, publish, NULL); ancs_connect(A); assert(st.rcnt.sub_status == 0); push(ev(EV_DISCONNECT, A)); run();
      rc_sub_ret = no[k].ret; ancs_connect(B); oracle(false);
      assert(st.phase == TMA_READY && st.rc_sub == 2 && st.rcnt.find == 0 && st.rcnt.sub_status == no[k].shown && !st.disabled); } }
  // RC10: a resume after a write-phase pause keeps the Remote Command handle (no second lookup) and subscribes at its READY.
  reset(); tma_count_init(&st); tma_install(&st, publish, NULL); push(note(A, ANCS_NS, "b", 1, false)); run();
  hold = true; push(wr_done(A, ANCS_CP, 0, false)); run();
  for (unsigned j = 0; j < 2; j++) { hold = true; push(held); have_held = false; run(); }
  assert(st.phase == TMA_WRITE_PLAYER && have_held && st.rc == RC && rc_finds == 1 && !rc_subs);
  busy = 1; push(note(A, SC, "sc", 2, false)); run(); busy = 0; push(held); have_held = false; run();
  push(wr_done(A, ANCS_CP, 0, false)); run(); oracle(false);
  assert(st.phase == TMA_READY && st.cnt.resumes == 1 && rc_finds == 1 && rc_subs == 1 && st.rc == RC);
  // RC11: a second ANCS link's events on the same handle number are not ours.
  reset(); tma_install(&st, publish, NULL); ancs_connect(A); ancs_connect(B); push(wr_done(B, RC, 3, false)); push(note(B, RC, "x", 1, false)); run(); oracle(false);

  // RC12: the link or the switch goes while the control thread is in tma_rc_run, after rc_why's last read (busy_hook) or right
  // after its rc_pending store (pending_hook). Its re-check stops it: no write, nothing of ours reaches ANCS, and the record is
  // NOT_READY with the bit of what happened, also when the disconnect has cleared rc_pending already.
  { static const struct { void (*hook)(void); bool pending; uint8_t why; } cases[] = {
      {disable_and_settle, false, TMR_WHY_DISABLED}, {disconnect_now, false, TMR_WHY_LINK}, {disable_now, true, TMR_WHY_DISABLED}, {disconnect_now, true, TMR_WHY_LINK}};
    for (unsigned k = 0; k < 4; k++) {
      reset(); tma_count_init(&st); tma_install(&st, publish, NULL); ancs_connect(A); assert(st.phase == TMA_READY && st.rc == RC);
      st.rc_box = TMA_BOX(3, st.generation, TMQ_RC_PAUSE, clock_ms); *(cases[k].pending ? &pending_hook : &busy_hook) = cases[k].hook;
      tma_rc_run(&st, &stock); run(); oracle(false);
      assert(!busy_hook && !pending_hook && !rc_writes && !st.rc_pending && st.rc_ctl == TMA_RC_RECORD(3, TMR_NOT_READY, cases[k].why)); } }

  // Off with the subscribe word still ours, and the next event is the disconnect: every word goes back in that call, and the
  // waiting cards' numbers (notif-v1) are not known from then on.
  reset(); assert(tma_install(&st, publish, NULL)); ancs_connect(A); run(); assert(st.phase == TMA_READY && link_seen && (table & TMA_W_SUBSCRIBE));
  tma_disable(&st); push(ev(EV_DISCONNECT, A)); run(); assert(!table && !link_seen);

  // Nothing is ever claimed before install.
  reset(); table = TMA_W_ALL; link_seen = true; ancs_connect(A); track(A, 2, "x"); queue[qt - 1].ours = false; run(); oracle(false); assert(!gatt_calls);

  // W1, the wake-up measurement (TMC_W_EU_KINDS to TMC_W_ANCS_EVENTS): Entity Update notifications by their raw kind, those
  // applied with no change, groups TMC_GROUP_MS apart (Remote Command notifications included), and ANCS's own notifications
  // and write completions on our link only. Counting changes no ownership: the oracle holds.
  { reset(); tma_count_init(&st); tma_install(&st, publish, NULL); ancs_connect(A); assert(st.phase == TMA_READY && st.rc == RC);
    uint32_t n0 = st.cnt.notifies, g0 = st.cnt.eu_groups, an0 = st.cnt.ancs_notifies, aw0 = st.cnt.ancs_writes;
    assert(!st.cnt.eu_track && !st.cnt.eu_player && !st.cnt.eu_track_same && !st.cnt.eu_player_same && !g0 && !st.cnt.have_notify);
    static const char play1[] = {0, 1, 0, '1', ',', '1', '.', '0', ',', '1', '2', '.', '5'}, play2[] = {0, 1, 0, '1', ',', '1', '.', '0', ',', '1', '4'},
                      pause[] = {0, 1, 0, '0', ',', '2', '.', '0', ',', '1', '4'}, gone[] = {0, 1, 0}, queue_attr[] = {1, 0, 0, '3'}, shortf[] = {2}, list[] = {0, 1, 3};
    clock_ms = 10000; track(A, 2, "Song"); track(A, 0, "Band"); run();                   /* one group: the first ever, then 0 ms */
    assert(st.cnt.eu_track == 2 && !st.cnt.eu_track_same && st.cnt.eu_groups == g0 + 1 && st.cnt.last_notify_ms == 10000);
    clock_ms = 10999; track(A, 2, "Song"); run();                                         /* the same title, 999 ms later: same group */
    assert(st.cnt.eu_track == 3 && st.cnt.eu_track_same == 1 && st.cnt.eu_groups == g0 + 1);
    clock_ms = 11999; push(note(A, EU, play1, sizeof play1, true)); run();                /* 1000 ms after the last: a new group */
    assert(st.cnt.eu_player == 1 && !st.cnt.eu_player_same && st.cnt.eu_groups == g0 + 2);
    clock_ms = 14000; push(note(A, EU, play2, sizeof play2, true)); run();                /* only elapsed moved */
    assert(st.cnt.eu_player == 2 && st.cnt.eu_player_same == 1 && st.cnt.eu_groups == g0 + 3);
    static const char faster[] = {0, 1, 0, '1', ',', '2', '.', '0', ',', '1', '4'};   /* the same state at another rate: a change */
    clock_ms = 14050; push(note(A, EU, faster, sizeof faster, true)); run(); assert(st.cnt.eu_player == 3 && st.cnt.eu_player_same == 1);
    clock_ms = 14100; push(note(A, EU, pause, sizeof pause, true)); push(note(A, EU, queue_attr, sizeof queue_attr, true));
    push(note(A, EU, shortf, sizeof shortf, true)); run();                                 /* a pause at the same rate: a change; a Queue attribute and a short frame: neither kind */
    assert(st.cnt.eu_player == 4 && st.cnt.eu_player_same == 1 && st.cnt.eu_track == 3 && st.cnt.eu_groups == g0 + 3);
    assert(st.cnt.notifies == n0 + 9 && st.cnt.eu_track + st.cnt.eu_player == st.cnt.notifies - n0 - 2 && st.parse_errors == 1);
    clock_ms = 14700; push(note(A, EU, gone, sizeof gone, true)); run();                  /* the player went away, state and rate stay as they were: a change */
    assert(st.cnt.eu_player == 5 && st.cnt.eu_player_same == 1 && !st.snap.have_state);
    clock_ms = 15300; track(A, 2, "Song"); run();                                         /* 600 ms after the last, 1300 after the group's first: the same group */
    assert(st.cnt.eu_track == 4 && st.cnt.eu_track_same == 2 && st.cnt.eu_groups == g0 + 3);
    clock_ms = 20000; push(note(A, RC, list, sizeof list, true)); run();                  /* a Remote Command list starts a group too */
    assert(st.cnt.eu_groups == g0 + 4 && st.rcnt.notifies == 1 && st.cnt.notifies == n0 + 11);
    // ANCS's own events: two notifications and one Control Point write completion on our link count, a subscribe completion
    // is neither; the same on another link do not.
    push(note(A, ANCS_NS, "n", 1, false)); push(note(A, ANCS_DS, "d", 1, false)); push(wr_done(A, ANCS_CP, 0, false)); push(sub_done(A, ANCS_NS, 0, false)); push(note(B, ANCS_NS, "m", 1, false)); push(wr_done(B, ANCS_CP, 0, false)); run();
    assert(st.cnt.ancs_notifies == an0 + 2 && st.cnt.ancs_writes == aw0 + 1);
    // Dropped while stopped: counted by kind, never as applied or unchanged.
    st.phase = TMA_STOPPED; clock_ms = 20500; track(A, 2, "Song"); run(); st.phase = TMA_READY;
    assert(st.cnt.eu_track == 5 && st.cnt.eu_track_same == 2 && st.cnt.notify_dropped == 1 && st.cnt.eu_groups == g0 + 4);
    oracle(false);
    puts("W1 wake-up counters: PASS"); }

  puts("PASS media_ams: ownership oracle over S1-S13 (Service Changed, crossing operations, status 3, disconnect, C1 evidence, AMS absent, "
       "disable with a pending op, missing anchor, malloc residual, P4-resume, second link, not installed; SR1-SR8 the Service Changed resume in each phase, spacing, bound, boot cap on unready resumes, disconnect, refusals, a failed resume write, notify purity; S14 stop then disable with a write due, "
       "stopped across a reconnect; R1-R9 a late step, the search included, only marked overdue; D1-D10 stock's completion-first search order: advance on the result, one leading "
       "completion claimed, a busy one with status 0 passed and counted once per search, a failed one never passed, failed, refused and bad searches stop this link only (LF1-LF6 a refused or failed setup step too), two groups, reconnect, another link; "
       "RC1-RC12 TMG25 Remote Command: looked up on the first start, subscribed once per link at READY, its list, write and subscribe completions "
       "claimed whatever their status and never passed, the write word kept while a write is in flight, misses, a refused subscribe, resume, disconnect, a disable or disconnect inside the control thread's run)");
  return 0;
}
