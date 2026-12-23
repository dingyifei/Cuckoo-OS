#include "media_ams.h"
#include "media_codec.h"
#include "../notif-v1/notif_gone.h"
#include <string.h>

/* AMS UUIDs as stock bt_uuid_t: type 0x10 at +0, the 128-bit value little-endian at +4. */
const uint8_t tma_ams_uuid[TMA_UUID_BYTES] = {0x10, 0, 0, 0, 0xdc, 0xf8, 0x55, 0xad, 0x02, 0xc5, 0xf4, 0x8e, 0x3a, 0x43, 0x36, 0x0f, 0x2b, 0x50, 0xd3, 0x89};
const uint8_t tma_eu_uuid[TMA_UUID_BYTES] = {0x10, 0, 0, 0, 0x02, 0xc1, 0x96, 0xba, 0x92, 0xbb, 0x0c, 0x9a, 0x1f, 0x41, 0x8d, 0x80, 0xce, 0xab, 0x7c, 0x2f};
const uint8_t tma_rc_uuid[TMA_UUID_BYTES] = {0x10, 0, 0, 0, 0xc2, 0x51, 0xca, 0xf7, 0x56, 0x0e, 0xdf, 0xb8, 0x8a, 0x4a, 0xb1, 0x57, 0xd8, 0x81, 0x3c, 0x9b};
static const uint8_t track_attrs[] = {2, 0, 1, 2, 3}, player_attrs[] = {0, 1};
/* Per step, re-armed by each step. A late step is only marked overdue, never stopped:
 * stock answers our subscribe and writes in one ATT queue behind ANCS's attribute fetches at connect, so a late
 * completion is normal, and a step that never completes waits until disconnect, which settles it. */
enum { DEADLINE_MS = 30000 };
/* Bounds of the resume after a Service Changed pause: resumes on one link without a READY in between; resumes this boot that did not reach
 * READY (a cap on failures only: the glasses stay up for days and may see a Service Changed on every unfold); the spacing
 * between two resumes on one link. Chosen values, not measurements. */
enum { RESUME_RUN_MAX = 3, RESUME_UNREADY_CAP = 32, RESUME_SPACING_MS = 5000 };

static bool is_ams(const uint8_t *u) { return u && u[0] == 0x10 && !memcmp(u + 4, tma_ams_uuid + 4, 16); }
static bool is_completion(const uint8_t *u) { return !u || u[0] == 0; }
static bool ours_conn(const TMAState *t, void *conn) { return t->installed && conn && conn == t->conn; }
static void arm(TMAState *t, const TMAStock *s) { uint32_t d = s->now_ms(t->stock_ctx) + DEADLINE_MS; __atomic_store_n(&t->deadline, d ? d : 1u, __ATOMIC_RELEASE); }

/* ---- snapshot (client thread is the only writer) ---- */
static void snap_begin(TMAState *t) { __atomic_store_n(&t->seq, t->seq + 1, __ATOMIC_RELAXED); __atomic_thread_fence(__ATOMIC_RELEASE); }
static void snap_end(TMAState *t) { __atomic_store_n(&t->seq, t->seq + 1, __ATOMIC_RELEASE); }
static void set_stopped(TMAState *t, bool stopped) { __atomic_store_n(&t->stopped_flag, (uint8_t)stopped, __ATOMIC_RELEASE); }

bool tma_read(const TMAState *t, TMPSnapshot *out, bool *stopped) {
  uint32_t a = __atomic_load_n(&t->seq, __ATOMIC_ACQUIRE);
  if (a & 1u) return false;                                        /* a write is in progress: try next tick, never spin */
  memcpy(out, (const void *)&t->snap, sizeof *out);
  __atomic_thread_fence(__ATOMIC_ACQUIRE);
  if (__atomic_load_n(&t->seq, __ATOMIC_RELAXED) != a) return false;
  if (out->title_len > TMN_TITLE_BYTES) out->title_len = TMN_TITLE_BYTES;   /* clamp after the copy */
  if (out->artist_len > TMN_ARTIST_BYTES) out->artist_len = TMN_ARTIST_BYTES;
  if (out->album_len > TMN_ALBUM_BYTES) out->album_len = TMN_ALBUM_BYTES;
  if (out->play > TMN_PLAY_FORWARD) out->play = 0;
  if (stopped) *stopped = __atomic_load_n(&t->disabled, __ATOMIC_ACQUIRE) || __atomic_load_n(&t->stopped_flag, __ATOMIC_ACQUIRE);
  return true;
}

/* ---- LVGL thread ---- */
bool tma_install(TMAState *t, void (*publish_words)(void *), void *ctx) {
  if (!t || !publish_words || t->install_done) return false;
  t->install_done = 1;                                             /* once per boot, set before the first store */
  t->phase = TMA_IDLE; t->ours = TMA_W_ALL; t->conn = NULL; t->eu = 0; t->evidence = t->result_seen = t->pre_seen = t->pre_passed = t->search_issued = t->pending = 0;
  t->rc = 0; t->rc_sub = 0;
  t->deadline = 0;
  __atomic_store_n(&t->installed, 1, __ATOMIC_RELEASE);           /* publish before the word stores */
  publish_words(ctx);
  notif_gone_link_down();                                          /* the disconnects are seen from here on */
  return true;
}
/* Sequentially consistent: with settle()'s load of disabled and then rc_pending, and the control thread's store of rc_pending
 * and then load of disabled, either the client keeps the write word or the control thread does not write. */
void tma_disable(TMAState *t) { if (t) __atomic_store_n(&t->disabled, 1, __ATOMIC_SEQ_CST); }
void tma_count_init(TMAState *t) {
  t->cnt.find_status = t->cnt.subscribe_call = t->cnt.subscribe_status = 0xff;
  t->rcnt.find = t->rcnt.sub_status = t->rcnt.last_status = 0xff;
  t->cnt.track_call = t->cnt.track_status = t->cnt.player_call = t->cnt.player_status = t->cnt.fail_status = t->cnt.pre_status = 0xff;
}
void tma_disable_why(TMAState *t, unsigned reason, uint32_t now) {
  if (!t) return;
  if (!t->cnt.off_reason && !__atomic_load_n(&t->disabled, __ATOMIC_ACQUIRE)) {   /* the first cause, before the flag */
    t->cnt.off_phase = t->phase; t->cnt.off_ms = now; t->cnt.off_reason = (uint8_t)reason;
  }
  tma_disable(t);
}
/* The overdue mark: counted once per step (the CAS fails when the client thread completed or re-armed first, or when this
 * step was already marked), with its tick and phase. It never touches disabled, phase or stopped: the step keeps waiting
 * and its completion, whenever it comes, is handled as on time. */
#ifdef TMA_HOST
void tma_host_after_cas(TMAState *);   /* the host test runs a completion here, as if it preempted the tick */
#define AFTER_CAS(t) tma_host_after_cas(t)
void tma_host_after_pending(TMAState *);   /* the same for the client thread, in tma_rc_run between its rc_pending store and its re-check */
#define AFTER_PENDING(t) tma_host_after_pending(t)
#else
#define AFTER_CAS(t) ((void)0)
#define AFTER_PENDING(t) ((void)0)
#endif
void tma_tick(TMAState *t, uint32_t now) {
  uint32_t d = t ? __atomic_load_n(&t->deadline, __ATOMIC_ACQUIRE) : 0;
  if (!d || (uint32_t)(now - d) >= 0x80000000u) return;
  /* The phase is read before the CAS: a CAS that succeeds found this step's deadline, and the client thread clears the
   * deadline before it moves the phase on, so this is the overdue step's phase even if its completion preempts us after
   * the CAS. */
  uint8_t ph = __atomic_load_n(&t->phase, __ATOMIC_RELAXED);
  if (!__atomic_compare_exchange_n(&t->deadline, &d, 0u, false, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) return;
  AFTER_CAS(t);
  t->cnt.overdue_phase = ph; t->cnt.overdue_ms = now; t->cnt.overdue++;
}

/* ---- client thread ---- */

/* Words nothing of ours can still arrive on, once disabled. */
static void settle(TMAState *t, const TMAStock *s) {
  if (!__atomic_load_n(&t->disabled, __ATOMIC_SEQ_CST) || !t->ours) return;
  unsigned mask = 0;
  /* Not by phase: a stop can come while ours is due. A Remote Command write in flight (rc_pending, loaded after disabled:
   * tma_disable) or our Remote Command subscribe keeps its word too. */
  if (t->pending != TMA_W_WRITE && !__atomic_load_n(&t->rc_pending, __ATOMIC_SEQ_CST)) mask |= TMA_W_WRITE;
  if (t->pending != TMA_W_SUBSCRIBE && t->rc_sub != 1) mask |= TMA_W_SUBSCRIBE;
  if (!t->search_issued) mask |= TMA_W_DISCOVER;                  /* issued and unanswered or answered: kept until disconnect */
  if (!t->eu) mask |= TMA_W_NOTIFY;                                /* subscribed: a drop filter until disconnect */
  if (!t->conn) mask |= TMA_W_DISCOVER | TMA_W_NOTIFY;            /* no link of ours: nothing can arrive */
  mask &= t->ours;
  if ((t->ours & ~mask & ~TMA_W_DISCONNECT) == 0) mask |= t->ours & TMA_W_DISCONNECT;
  if (mask & TMA_W_SUBSCRIBE) notif_gone_link_unseen();           /* it never goes back after the disconnect word, often long before it */
  if (mask) { s->restore(t->stock_ctx, mask); t->ours &= (uint8_t)~mask; }
}

/* Off for the boot, on every link: only for TMC_FAIL_UNEXPECTED, a completion no step of ours waits for, which means that our
 * own bookkeeping is wrong. What the iPhone or the link refuses ends the link only (link_fail). The first failure's reason
 * is stored before the flag; plain stores only (no call on this thread: the LVGL tick stamps the time when it first sees it). */
static void fail(TMAState *t, unsigned site, unsigned status) {
  if (!t->cnt.fail_site && !__atomic_load_n(&t->disabled, __ATOMIC_ACQUIRE)) {
    t->cnt.fail_phase = t->phase; t->cnt.fail_status = (uint8_t)status; t->cnt.fail_site = (uint8_t)site;
  }
  tma_disable(t); t->deadline = 0;
}

/* Stop on this link only. A search that ended without a usable AMS service, or that stock refused, and a setup step that was
 * refused or failed (link_fail) end here without fail(): it is the iPhone's answer or the link's state, not a fault of ours.
 * STOPPED blocks the start check and, with no pause_from, the resume; the disconnect goes back to IDLE, and the next link
 * searches again. No fail_site then: it means off for the boot, to the phone too. The counts are ams_absent (with
 * pre_status), discover_fails and link_fails. */
static void stop_link(TMAState *t) {
  t->phase = TMA_STOPPED; t->deadline = 0; set_stopped(t, true);
}
/* A setup step was refused at once or ended with a status. site: TMC_FAIL_*, status: the GATT status or the low byte of the
 * call's return (0xff none). Nothing is tried again on this link (pause_from 0); the next one starts afresh. No cap over
 * links: a link that drops during the start looks the same as a refusal, and must not turn the feature off. */
static void link_fail(TMAState *t, unsigned site, unsigned status) {
  t->cnt.link_site = (uint8_t)site; t->cnt.link_phase = t->phase; t->cnt.link_status = (uint8_t)status;
  if (t->cnt.link_fails < 255) t->cnt.link_fails++;
  t->pause_from = 0;
  stop_link(t);
}

/* The Remote Command characteristic, looked up in the AMS range right after the Entity Update one (the first start
 * only: a resume keeps both handles). A miss leaves rc 0: the feed runs as before, and a remote command answers not ready.
 * rcnt.find is the call's return (0 found, 0 with rc 0: no such characteristic). */
static void rc_find(TMAState *t, const TMAStock *s) {
  uint16_t h = 0; int f = s->find_char(t->stock_ctx, t->conn, t->start, t->end, tma_rc_uuid, &h);
  t->rcnt.find = (uint8_t)f; t->rc = !f && h && h != t->eu ? h : 0;
}
/* Subscribe once per link to the Remote Command notifications, which carry the iPhone's list of the commands the
 * playing app supports. At the first READY, so the feed never waits for it; its completion is claimed by handle and never
 * stops AMS, whatever its status. */
static void rc_subscribe(TMAState *t, const TMAStock *s) {
  if (!t->rc || t->rc_sub || __atomic_load_n(&t->disabled, __ATOMIC_ACQUIRE)) return;
  int r = s->subscribe(t->stock_ctx, t->conn, t->rc, 1);
  t->rc_sub = r ? 2 : 1;                                           /* refused at once: no completion is due */
  if (r) { uint8_t low = (uint8_t)r; t->rcnt.sub_status = low && low != 0xff ? low : 0xfe; }   /* so the counter read shows it: never 0 (subscribed) or 0xff (not yet) */
}

/* Each op stores pending, phase and the deadline after its synchronous stock call returns. Its completion is dispatched only
 * after that because the client callbacks and our call run on stock's single uv worker (pool size 1,
 * the uv_queue_work pool setup). With a larger pool the completion could race these stores. */
static void next_op(TMAState *t, const TMAStock *s, unsigned phase) {
  if (__atomic_load_n(&t->disabled, __ATOMIC_ACQUIRE)) { stop_link(t); return; }
  int r = -1; unsigned site = TMC_FAIL_SUBSCRIBE_CALL;
  if (phase == TMA_SUBSCRIBE) {
    /* A resume after a SUBSCRIBE-phase pause subscribes on the kept EU: no lookup, and the first start's lookup counters
     * stay. The first start always comes here with eu 0 (adoption and disconnect clear it). */
    uint16_t h = t->eu; int f = 0;
    if (!h) { f = s->find_char(t->stock_ctx, t->conn, t->start, t->end, tma_eu_uuid, &h); t->cnt.find_status = (uint8_t)f; t->cnt.eu_found = f == 0 && h;
      if (!f && h) { t->eu = h; rc_find(t, s); } }               /* Remote Command, on the first start only */
    if (!f && h) { t->eu = h; r = s->subscribe(t->stock_ctx, t->conn, h, 1); t->cnt.subscribe_call = (uint8_t)r;
      t->cnt.subscribe_ms = s->now_ms(t->stock_ctx); t->cnt.subscribe_done_ms = t->cnt.track_done_ms = t->cnt.player_done_ms = 0; }
    else { site = TMC_FAIL_EU_FIND; r = f ? f : -1; }   /* the lookup's own failure and status (0xff: it returned 0 with handle 0) */
    /* The failure status byte is the low byte of r, read together with find_status (TMC_W_SUBSCRIBE byte 0) as (find, status):
     * a 0 return with handle 0 is (0, 0xff); a nonzero return whose low byte is 0 (e.g. 0x100) is (0, 0); any other return f is
     * (f & 0xff, f & 0xff). So -1, 0xff and 0x1ff all read (0xff, 0xff) and are not told apart; the rest are. A wider field is
     * not worth a codec change for a diagnostic (media_ams_test.c S5b). */
  } else if (phase == TMA_WRITE_TRACK) { r = s->write(t->stock_ctx, t->conn, t->eu, track_attrs, sizeof track_attrs); t->cnt.track_call = (uint8_t)r; site = TMC_FAIL_TRACK_CALL; }
  else if (phase == TMA_WRITE_PLAYER) { r = s->write(t->stock_ctx, t->conn, t->eu, player_attrs, sizeof player_attrs); t->cnt.player_call = (uint8_t)r; site = TMC_FAIL_PLAYER_CALL; }
  else if (phase == TMA_READY) {
    t->phase = TMA_READY; t->deadline = 0; set_stopped(t, false); t->cnt.ready++;
    /* READY credits the whole chain: every resume since the last READY on this link (resumes_run counts only those), so a
     * chain that needed a second Service Changed counts nothing toward the cap. resumed_ready never passes resumes: each
     * credited resume was counted there when it fired. A chain cut by a disconnect is never credited (a failed resume). */
    if (t->resuming) { t->resuming = 0; t->cnt.resumed_ready += t->resumes_run; }
    t->resumes_run = 0;
    rc_subscribe(t, s);
    return;
  }
  if (r) { link_fail(t, site, (unsigned)r & 0xffu); return; }
  t->pending = phase == TMA_SUBSCRIBE ? TMA_W_SUBSCRIBE : TMA_W_WRITE;
  t->phase = (uint8_t)phase; arm(t, s);
}

void tma_on_disconnect(TMAState *t, const TMAStock *s, void *conn) {
  if (!t->installed || !conn) return;
  if (conn == t->conn || !t->conn) {
    __atomic_store_n(&t->conn, NULL, __ATOMIC_SEQ_CST);           /* before rc_pending: see tma_rc_run's re-check */
    t->generation++; t->phase = TMA_IDLE; t->eu = 0; t->evidence = 0; t->result_seen = t->pre_seen = t->pre_passed = 0; t->search_issued = 0;
    t->pending = 0; t->deadline = 0; set_stopped(t, true);
    t->rc = 0; t->rc_sub = 0; __atomic_store_n(&t->rc_list, 0u, __ATOMIC_RELEASE);
    t->rcnt.find = t->rcnt.sub_status = 0xff;                      /* not yet, on the next link (TMC_W_RC) */
    __atomic_store_n(&t->rc_pending, 0, __ATOMIC_SEQ_CST);         /* the dispatcher drops the old link's completions */
    t->pause_from = t->resumes_run = t->resuming = t->link_resumed = 0; t->link_resume_ms = 0;   /* per link; the boot counters stay */
    snap_begin(t); t->snap.have_state = false; snap_end(t);         /* the player state was the old link's; the track stays */
    settle(t, s);                                                 /* disabled: every word goes back here */
  }
}

/* Stock delivers a search as its completion first (type-0 uuid, status), then one result per service group, FIFO on this
 * word (the SAL posts the completion before the results). So:
 * - the AMS result itself ends our search: with status 0, start != 0 and end >= start we go on to SUBSCRIBE at once;
 * - the one completion before it is ours and is claimed (counted), while ANCS's byte +5 is 0 (ANCS then ignores every
 *   discover event, so nothing it acts on is taken). With +5 == 1 and status 0 it is passed, and tma_after's busy rule
 *   stops AMS on this link. A non-zero status fails the search at once, on this link only (stop_link), and is claimed
 *   whatever +5 and the phase are, because a busy ANCS would act on it. Test for non-zero, never for one code: 1.0.7.22
 *   maps APC1's status in the AP, so "not found" (APC1's 0x0a) is 1;
 * - no completion after our result is ever claimed: it belongs to ANCS (a Service Changed rediscovery), which would
 *   otherwise wait for it until the link drops. */
static int discover(TMAState *t, const TMAStock *s, void *conn, uint8_t status, const uint8_t *uuid, uint16_t start, uint16_t end) {
  int busy = s->ancs_busy(t->stock_ctx, conn);
  t->ancs_was_busy = (uint8_t)(busy == 1);
  if (!ours_conn(t, conn)) return TMA_PASS;
  if (!is_completion(uuid)) {
    if (!is_ams(uuid)) return TMA_PASS;                           /* ANCS never searches the AMS service */
    t->claimed++; t->cnt.ams_results++;
    if (t->phase != TMA_SEARCH || t->result_seen) return TMA_CLAIM;   /* a second AMS group, or late after a stop: absorbed */
    t->result_seen = 1; t->deadline = 0; t->cnt.result_ms = s->now_ms(t->stock_ctx);
    if (status || !start || end < start) { t->cnt.ams_absent++; stop_link(t); }
    else { t->start = start; t->end = end; next_op(t, s, TMA_SUBSCRIBE); }
    settle(t, s);
    return TMA_CLAIM;
  }
  /* Our search's completion is still to come. Searches finish in the order they were asked for and ours goes out with +5 at 0,
   * so the first completion after it is ours, also when a Service Changed has started ANCS's search (+5 at 1) and stopped
   * AMS (STOPPED) in between: the realistic order. */
  const bool owed = t->search_issued && !t->result_seen && !t->pre_seen && !t->pre_passed;
  /* Failed: claimed in every phase. Passed to a busy ANCS it would set dev+6, and ANCS would ignore its
   * own answers until its 5 s timer starts its search again. Were it ANCS's own after all, claiming
   * it costs the same: the timer starts the same retry whether dev+6 is set or not.
   * Status 0: a busy ANCS then goes on only if its own range is there already, else it keeps waiting,
   * so it is passed as before and counted once in cnt.pre_busy. busy is read in this callback, the one that decides; ANCS cannot
   * change +5 before its own check in the same call. */
  if (!owed || !status) {
    if (owed && busy == 1) { t->pre_passed = 1; t->cnt.pre_busy++; }
    if (t->phase != TMA_SEARCH || t->result_seen || t->pre_seen || busy != 0) return TMA_PASS;
  }
  /* Claiming it leaves nothing of ours in flight below the AP: APC1 sends one search_cmpl event per search, carrying the whole
   * array, only after the procedure has ended (the cache answer or discover_end, which sets the link's state 2), and the AP
   * posts this completion from that one event. A status-0 completion with no result after it is that event with no AMS
   * group in it (APC1's lookup or malloc failed: count 0) or the AP's results malloc failing. So the search that then waits
   * overdue until disconnect holds no APC1 procedure that ANCS's Service Changed rediscovery could queue
   * behind.
   * A service missing from APC1's cache: 1.0.6.11 gave no callback at all and the search went overdue; 1.0.7.22 searches
   * over the air (APC1 0x10cf1ed0) and ends with that search's status (0x10cf20aa), non-zero when the iPhone lists none. */
  t->pre_seen = 1; t->claimed++; t->cnt.pre_completions++; t->cnt.pre_status = status;   /* result_seen stays 0: status 0 is only counted */
  if (status) { t->cnt.ams_absent++; stop_link(t); settle(t, s); }   /* no result follows a failed search */
  return TMA_CLAIM;
}

/* A passed event never changes the phase, so SEARCH here is the phase it arrived in. */
int tma_on_discover(TMAState *t, const TMAStock *s, void *conn, uint8_t status, const uint8_t *uuid, uint16_t start, uint16_t end) {
  int r = discover(t, s, conn, status, uuid, start, end);
  if (r == TMA_PASS && ours_conn(t, conn) && t->phase == TMA_SEARCH) t->cnt.search_passed++;
  return r;
}

static int own_completion(TMAState *t, const TMAStock *s, unsigned expect, unsigned then, uint8_t status) {
  t->claimed++; t->pending = 0;
  if (t->phase == TMA_STOPPED) { settle(t, s); return TMA_CLAIM; } /* absorbed after a Service Changed pause or a disable */
  if (t->phase != expect) { fail(t, TMC_FAIL_UNEXPECTED, status); stop_link(t); settle(t, s); return TMA_CLAIM; }   /* unexpected for our handle */
  t->deadline = 0;
  { uint32_t now = s->now_ms(t->stock_ctx);   /* the step's completion tick, late or not (TMC_W_DONE_DELTAS) */
    if (expect == TMA_SUBSCRIBE) t->cnt.subscribe_done_ms = now; else if (expect == TMA_WRITE_TRACK) t->cnt.track_done_ms = now; else t->cnt.player_done_ms = now; }
  unsigned site = expect == TMA_SUBSCRIBE ? TMC_FAIL_SUBSCRIBE_DONE : expect == TMA_WRITE_TRACK ? TMC_FAIL_TRACK_DONE : TMC_FAIL_PLAYER_DONE;
  if (expect == TMA_SUBSCRIBE) t->cnt.subscribe_status = status; else if (expect == TMA_WRITE_TRACK) t->cnt.track_status = status; else t->cnt.player_status = status;
  if (status) link_fail(t, site, status);                       /* never passed on: status 3/4 would start pairing */
  else next_op(t, s, then);
  settle(t, s);
  return TMA_CLAIM;
}

/* Every event on our link's Remote Command handle is ours, pending or not, whatever the phase: stock ANCS never
 * uses that handle, and a completion it got would act (status 3/4 starts pairing, media_ams.c own_completion). On the live
 * link only: after tma_on_disconnect nothing is ours here, and stock's dispatcher drops the deleted conn's events. */
static bool rc_ours(const TMAState *t, void *conn, uint16_t handle) { return ours_conn(t, conn) && t->rc && handle == t->rc; }
/* A Remote Command write's completion: claimed, never a failure of AMS whatever its status (an app may refuse a command).
 * The write in flight (rc_pending) gets its status in rc_done for the LVGL tick's reply. Pairing: at most one write is
 * ever outstanding (rc_pending refuses a second until this completion or a disconnect), so the completion that clears it
 * is that write's, and the record carries its ticket. The record goes out before rc_pending clears: LVGL, once it reads
 * rc_pending 0, finds it (media_native.c rc_late). */
static int rc_written(TMAState *t, const TMAStock *s, uint8_t status) {
  t->claimed++; t->rcnt.completions++; t->rcnt.last_status = status; t->rcnt.done_ms = s->now_ms(t->stock_ctx);
  if (status) t->rcnt.errors++;
  uint8_t ticket = t->rc_ticket;                                   /* stored before rc_pending was set */
  if (__atomic_load_n(&t->rc_pending, __ATOMIC_SEQ_CST)) __atomic_store_n(&t->rc_done, TMA_RC_RECORD(ticket, status, 0), __ATOMIC_RELEASE);
  if (!__atomic_exchange_n(&t->rc_pending, 0, __ATOMIC_SEQ_CST)) t->rcnt.unasked++;   /* nothing in flight: claimed all the same */
  settle(t, s);
  return TMA_CLAIM;
}

int tma_on_subscribe(TMAState *t, const TMAStock *s, void *conn, uint8_t status, uint16_t handle, bool enable) {
  t->ancs_was_busy = (uint8_t)(s->ancs_busy(t->stock_ctx, conn) == 1);
  (void)enable;
  if (rc_ours(t, conn, handle)) {                                  /* our Remote Command subscribe: recorded, never a failure */
    t->claimed++; t->rcnt.sub_status = status; if (t->rc_sub == 1) t->rc_sub = 2;
    settle(t, s);
    return TMA_CLAIM;
  }
  if (!ours_conn(t, conn) || !t->eu || handle != t->eu) return TMA_PASS;
  return own_completion(t, s, TMA_SUBSCRIBE, TMA_WRITE_TRACK, status);
}

int tma_on_write(TMAState *t, const TMAStock *s, void *conn, uint8_t status, uint16_t handle) {
  t->ancs_was_busy = (uint8_t)(s->ancs_busy(t->stock_ctx, conn) == 1);
  if (rc_ours(t, conn, handle)) return rc_written(t, s, status);  /* before the Entity Update test */
  if (!ours_conn(t, conn) || !t->eu || handle != t->eu) return TMA_PASS;
  if (t->phase == TMA_WRITE_TRACK) return own_completion(t, s, TMA_WRITE_TRACK, TMA_WRITE_PLAYER, status);
  return own_completion(t, s, TMA_WRITE_PLAYER, TMA_READY, status);
}

/* The wake-up measurement: an AMS notification on our link TMC_GROUP_MS or more after the previous one starts a group. */
static void notify_group(TMAState *t, const TMAStock *s) {
  uint32_t now = s->now_ms(t->stock_ctx);
  if (!t->cnt.have_notify || now - t->cnt.last_notify_ms >= TMC_GROUP_MS) t->cnt.eu_groups++;
  t->cnt.last_notify_ms = now; t->cnt.have_notify = 1;
}

/* No GATT call, no allocation, no lock, no LVGL call on this path. */
int tma_on_notify(TMAState *t, const TMAStock *s, void *conn, uint16_t handle, const uint8_t *data, uint16_t len) {
  if (rc_ours(t, conn, handle)) {                                  /* the supported-command list: one RemoteCommandID per byte */
    t->claimed++; t->rcnt.notifies++; notify_group(t, s);
    if (data && !__atomic_load_n(&t->disabled, __ATOMIC_ACQUIRE)) {
      uint32_t mask = TMA_RC_KNOWN;
      for (uint16_t i = 0; i < len; i++) if (data[i] <= TMQ_RC_LAST) mask |= 1u << data[i];   /* reserved IDs are ignored */
      __atomic_store_n(&t->rc_list, mask, __ATOMIC_RELEASE);
    }
    return TMA_CLAIM;
  }
  if (!ours_conn(t, conn) || !t->eu || handle != t->eu) return TMA_PASS;
  t->claimed++; t->cnt.notifies++; notify_group(t, s);
  /* By the raw EntityID and AttributeID, before the drop filter, so the kinds add up to at most TMC_W_NOTIFIES. */
  bool track = data && len >= 2 && data[0] == 2, player = data && len >= 2 && data[0] == 0 && data[1] == 1;
  if (track) t->cnt.eu_track++; else if (player) t->cnt.eu_player++;
  if (t->phase == TMA_STOPPED || __atomic_load_n(&t->disabled, __ATOMIC_ACQUIRE) || !data) { t->cnt.notify_dropped++; return TMA_CLAIM; }   /* drop filter */
  TMPSnapshot next = t->snap;
  uint32_t now=s->now_ms(t->stock_ctx);
  unsigned r = tmp_apply(&next, data, len, now);
  /* Applied and nothing a phone would show changed: the same track, or the same state, rate and player (only elapsed moved). */
  if (r == TMP_TRACK && next.track_generation == t->snap.track_generation) t->cnt.eu_track_same++;
  if (r == TMP_STATE && next.have_state == t->snap.have_state && next.play == t->snap.play && next.rate100 == t->snap.rate100) t->cnt.eu_player_same++;
  if (r == TMP_BAD) {
    t->parse_errors++;
    t->cnt.bad_last=tmp_reject_code(data,len);
    if (!t->cnt.bad_first) t->cnt.bad_first=t->cnt.bad_last;
    t->cnt.bad_last_ms=now;
    return TMA_CLAIM;
  }
  if (r == TMP_IGNORED) { t->cnt.ignored++; return TMA_CLAIM; }
  snap_begin(t); t->snap = next; snap_end(t); t->cnt.applied++;
  return TMA_CLAIM;
}

/* The resume check: after an ANCS write or subscribe completion was passed to the
 * original, on a link paused by a Service Changed. It writes the attribute lists again on the kept EU (after a SUBSCRIBE-phase
 * pause it subscribes first), through the ordinary steps with their deadlines; READY clears the stopped flag. No search, no
 * lookup. Writes are claimed by handle and our pending write, so this needs no discovery claim. */
static void resume(TMAState *t, const TMAStock *s, uint8_t status, int busy) {
  uint32_t now = s->now_ms(t->stock_ctx);
  unsigned b = (status ? TMC_RB_STATUS : 0u) | (busy != 0 ? TMC_RB_BUSY : 0u) | (t->pending ? TMC_RB_PENDING : 0u) |
               (t->link_resumed && now - t->link_resume_ms < RESUME_SPACING_MS ? TMC_RB_SPACING : 0u) |
               (t->resumes_run >= RESUME_RUN_MAX ? TMC_RB_BOUND : 0u) |
               (t->cnt.resumes - t->cnt.resumed_ready >= RESUME_UNREADY_CAP ? TMC_RB_CAP : 0u) |
               (t->pause_from < TMA_SUBSCRIBE || !t->eu ? TMC_RB_NO_EU : 0u) |
               (__atomic_load_n(&t->disabled, __ATOMIC_ACQUIRE) ? TMC_RB_DISABLED : 0u);
  if (b) {                                                         /* counted when the reason changes, not on every completion */
    if (b != t->cnt.resume_blocked) t->cnt.resume_refusals++;
    t->cnt.resume_blocked = (uint8_t)b; return;
  }
  t->cnt.resume_blocked = 0;
  unsigned from = t->pause_from == TMA_SUBSCRIBE ? TMA_SUBSCRIBE : TMA_WRITE_TRACK;
  t->pause_from = 0; t->resumes_run++; t->resuming = 1; t->link_resumed = 1; t->link_resume_ms = now;
  t->cnt.resumes++; t->cnt.resume_ms = now;
  /* The step ticks describe this resume (TMC_W_DONE_DELTAS): a write-phase resume skips the subscribe, so its subscribe step
   * reads 0 ms at the resume's tick; a SUBSCRIBE-phase resume sets them in next_op's subscribe, as the first start does. */
  if (from == TMA_WRITE_TRACK) { t->cnt.subscribe_ms = t->cnt.subscribe_done_ms = now; t->cnt.track_done_ms = t->cnt.player_done_ms = 0; }
  next_op(t, s, from);                                             /* a refused call ends this link, as on the first start */
}

void tma_after(TMAState *t, const TMAStock *s, void *conn, unsigned kind, uint8_t status, bool was_completion) {
  if (!t->installed || !conn) return;
  int busy = s->ancs_busy(t->stock_ctx, conn);
  if (!t->conn) {                                                 /* adopt ANCS's connection at its first event */
    if (busy < 0 || __atomic_load_n(&t->disabled, __ATOMIC_ACQUIRE)) { settle(t, s); return; }
    t->conn = conn; t->generation++; t->phase = TMA_IDLE; t->eu = 0; t->evidence = 0; t->pending = 0;   /* stopped until READY */
    t->cnt.adoptions++;
  }
  if (conn != t->conn) { settle(t, s); return; }
  if (kind == TMA_W_NOTIFY) t->cnt.ancs_notifies++; else if (kind == TMA_W_WRITE) t->cnt.ancs_writes++;   /* the wake-up measurement */
  /* Evidence of discovery: events the AP service delivers only for a discovered link. */
  if (((kind == TMA_W_SUBSCRIBE && status == 0) || kind == TMA_W_NOTIFY ||
       (kind == TMA_W_DISCOVER && was_completion && t->ancs_was_busy && busy == 0)) && !t->evidence) {
    t->evidence = 1; t->cnt.evidence++; t->cnt.evidence_kind = (uint8_t)kind;
  }
  /* ANCS restarted discovery (Service Changed): AMS pauses on this link; the EU stays a drop filter until a resume.
   * A SEARCH-phase pause has no EU and is not resumed (TMC_RB_NO_EU). Bookkeeping only: no GATT call on any path here. */
  if (busy == 1 && t->phase != TMA_IDLE && t->phase != TMA_STOPPED) {
    if (t->phase == TMA_SEARCH) { /* our answer may still come: the claim rules absorb it; no next op */ }
    t->pause_from = t->phase; t->cnt.pause_phase = t->phase; t->cnt.pause_ms = s->now_ms(t->stock_ctx);
    stop_link(t); t->cnt.stops++;
  }
  /* The start check: only after an ANCS write or subscribe completion with status 0. */
  if (kind == TMA_W_WRITE || kind == TMA_W_SUBSCRIBE) {
    unsigned blocked = (status ? TMC_BLOCK_STATUS : 0u) | (t->phase != TMA_IDLE ? TMC_BLOCK_PHASE : 0u) | (!t->evidence ? TMC_BLOCK_EVIDENCE : 0u) |
                       (busy != 0 ? TMC_BLOCK_BUSY : 0u) | (__atomic_load_n(&t->disabled, __ATOMIC_ACQUIRE) ? TMC_BLOCK_DISABLED : 0u);
    if (blocked) {
      t->cnt.start_blocked++; t->cnt.blocked_bits = (uint8_t)blocked;
      if (t->phase == TMA_STOPPED && t->pause_from) resume(t, s, status, busy);
    } else {
      t->cnt.start_fires++; t->cnt.searches++;
      t->search_issued = 1; t->result_seen = t->pre_seen = t->pre_passed = 0; t->start = t->end = 0; t->phase = TMA_SEARCH; arm(t, s);
      int r = s->discover(t->stock_ctx, conn, tma_ams_uuid);
      /* Refused: no completion follows, so none is owed (search_issued 0). On 1.0.7.22 also when the link has just gone
       * (APC1 0x10cf1e92 has no record of it, and the AP passes that on); 1.0.6.11 hid that. */
      if (r) { t->cnt.discover_fails++; t->search_issued = 0; stop_link(t); }
    }
  }
  if (__atomic_load_n(&t->disabled, __ATOMIC_ACQUIRE) && t->phase != TMA_STOPPED &&
      t->phase != TMA_SEARCH && t->phase != TMA_SUBSCRIBE && t->phase != TMA_WRITE_TRACK && t->phase != TMA_WRITE_PLAYER) stop_link(t);
  settle(t, s);
}

/* ---- control thread (remote commands) ----
 * A write the iPhone never answers needs no limit of ours: the Bluetooth core ends it 30 s after it went out, with a completion
 * (on stock 1.0.7.22), and until then it sends nothing else on the link. */

static void rc_record(TMAState *t, uint8_t ticket, unsigned result, unsigned status) {
  if (result != TMA_RC_SENT) t->xcnt.refused++;
  __atomic_store_n(&t->rc_ctl, TMA_RC_RECORD(ticket, result, status), __ATOMIC_RELEASE);
}
/* Why AMS cannot take a Remote Command now (TMR_WHY_*; 0 ready). conn: the link's conn, read once. Called with ANCS's mutex
 * held: stock's disconnect frees a conn under that mutex, so a conn found in ANCS's slots here stays valid until unlock. */
static unsigned rc_why(const TMAState *t, const TMAStock *s, uint8_t gen, void **conn) {
  unsigned why = 0;
  if (!__atomic_load_n(&t->installed, __ATOMIC_ACQUIRE)) why |= TMR_WHY_INSTALL;
  if (__atomic_load_n(&t->disabled, __ATOMIC_SEQ_CST)) why |= TMR_WHY_DISABLED;
  if (__atomic_load_n(&t->phase, __ATOMIC_RELAXED) != TMA_READY) why |= TMR_WHY_PHASE;
  if (!__atomic_load_n(&t->rc, __ATOMIC_RELAXED)) why |= TMR_WHY_NO_RC;
  *conn = __atomic_load_n(&t->conn, __ATOMIC_SEQ_CST);
  if (!*conn || (__atomic_load_n(&t->generation, __ATOMIC_RELAXED) & 0xfu) != gen || s->ancs_busy(t->stock_ctx, *conn) != 0) why |= TMR_WHY_LINK;
  return why;
}
void tma_rc_run(TMAState *t, const TMAStock *s) {
  uint32_t box = t ? __atomic_exchange_n(&t->rc_box, 0u, __ATOMIC_ACQ_REL) : 0;
  if (!t) return;
  t->xcnt.runs++;
  if (!box) { t->xcnt.empty++; return; }                          /* LVGL took it back, or an earlier run took a newer one */
  uint8_t ticket = TMA_RC_TICKET(box), cmd = TMA_BOX_CMD(box);
  const uint32_t t0 = s->now_ms(t->stock_ctx);
  uint16_t age = (uint16_t)(t0 - TMA_BOX_MS(box));
  t->xcnt.handoff_ms = age;
  if (age > TMR_RC_STALE_MS) { rc_record(t, ticket, TMR_STALE, 0xff); return; }   /* this thread was held up */
  if (!s->lock || s->lock(t->stock_ctx)) { rc_record(t, ticket, TMR_NOT_READY, TMR_WHY_LOCK); return; }
  void *conn = NULL; unsigned why;
  /* Waited for the mutex: age + the wait, in 32 bits (the box's 16-bit tick alone wraps after 65 s; age is within the bound here). */
  if (s->now_ms(t->stock_ctx) - t0 > (uint32_t)TMR_RC_STALE_MS - age) rc_record(t, ticket, TMR_STALE, 0xff);
  else if ((why = rc_why(t, s, TMA_BOX_GEN(box), &conn))) rc_record(t, ticket, TMR_NOT_READY, why);
  else if (__atomic_load_n(&t->rc_pending, __ATOMIC_SEQ_CST)) rc_record(t, ticket, TMR_BUSY, 0xff);   /* one write at a time */
  else {
    uint16_t rc = t->rc;
    t->rc_ticket = ticket;                                        /* before rc_pending: its completion may come before the call returns */
    __atomic_store_n(&t->rc_pending, 1, __ATOMIC_SEQ_CST);
    AFTER_PENDING(t);
    /* Re-read after rc_pending (sequentially consistent, against tma_disable + settle and tma_on_disconnect): either the
     * client thread sees rc_pending and keeps the write word, or this sees the disable or the cleared conn and stops. */
    const bool off = __atomic_load_n(&t->disabled, __ATOMIC_SEQ_CST), moved = __atomic_load_n(&t->conn, __ATOMIC_SEQ_CST) != conn;
    if (off || moved) {
      __atomic_store_n(&t->rc_pending, 0, __ATOMIC_SEQ_CST);        /* the disconnect may have cleared it already: recorded all the same, nothing was written */
      rc_record(t, ticket, TMR_NOT_READY, (off ? TMR_WHY_DISABLED : 0u) | (moved ? TMR_WHY_LINK : 0u));
    } else {
      uint8_t byte = cmd;
      t->xcnt.writes++; t->xcnt.write_ms = s->now_ms(t->stock_ctx);
      int r = s->write(t->stock_ctx, conn, rc, &byte, 1);           /* a write request: the iPhone answers it */
      if (!r) rc_record(t, ticket, TMA_RC_SENT, 0xff);
      else if (__atomic_exchange_n(&t->rc_pending, 0, __ATOMIC_SEQ_CST)) rc_record(t, ticket, TMR_WRITE_FAILED, (unsigned)r & 0xffu);
    }
  }
  s->unlock(t->stock_ctx);
}
