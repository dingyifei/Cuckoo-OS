/* Music from any app (AMS), the LVGL thread's part. No .data or .bss: the state is
 * the TMedia block behind the lock anchor. Never writes a table word except through tma_install's publish (the first
 * install, once per boot); restores happen on the client thread only (media_ams.c). */
#include "media_native.h"
#include "media_ams.h"
#include "media_codec.h"
#include "media_song.h"
#include "media_store.h"
#include "media_uplink.h"
#include "media_stock.h"
#include <stddef.h>
#include <string.h>
extern void *stream_memalign(size_t, size_t);
extern uint32_t stream_tick(void);
extern bool tb_guard_on(void);
extern void *lock_media_any(void), *lock_media_ui(void);   /* any thread; the LVGL thread */
extern void *nav_monitors(void), *nav_link(void *);
extern bool nav_bonded(void *);
extern int nav_connection(unsigned), tdp_rnlink_send(unsigned, const uint8_t *, unsigned, void *);
extern void native_log(unsigned, unsigned, unsigned, unsigned, const char *, ...);
extern void tm_feedback_remote(unsigned);   /* music-runtime-v1/music_service.h: the Music page's feedback */
extern bool focus_screen_on(void);          /* link.ld: 1 unless stock's screen-off flag is set; the lock tick reads it too */
#include "media_files.inc"

#define MEDIA_MAGIC 0x544d4431u   /* "TMD1" */
struct TMedia {
  uint32_t magic;
  TMAState ams;
  TMUState up;
  TMSStored sw;
  TMAAddr addr;
  uint8_t guard_seen, refused, was_linked;
  TSGSong song;                       /* what media_song answered last, LVGL thread only */
  /* Per-boot counters for the phone's read (TMQ1 op 2, media_codec.h TMC_W_*), LVGL thread only. The client thread's
   * are in ams.cnt; their times are stamped here when this tick first sees them. */
  struct {
    uint8_t install, anchor;
    uint32_t guard_ms, install_ms, ready_ms, fail_ms, seen_ready, sent[5], send_fails, snapshot_busy, reads;
    uint32_t rc_refused;              /* remote commands this thread answered without a post (not ready, unsupported, busy, an older id, a failed post) or took back stale */
    /* The wake-up measurement (TMC_W_UPLINK to TMC_W_DARK_MS): ticks that sent a TMN1 record; of those over BLE (have_up,
     * last_up_ms too) the ones after TMC_LINK_IDLE_MS of quiet and the union of the idle windows after them; and the lock
     * ticks that saw the screen off with the time between them. */
    uint32_t up_ticks, up_wakes, up_fast_ms, last_up_ms, off_ticks, off_ms, last_tick_ms;
    uint8_t have_up, last_off;
  } cnt;
  /* Remote commands (TMQ1 op 3), LVGL thread only: the command in flight (one at a time) and the last reply, which a
   * retry of the same request gets again instead of a second command. late: the last posted command was answered
   * TMR_NO_ANSWER and its outcome is still due as TMR_LATE (rc_late; request, ticket, command and origin stay its own
   * until the next post). posted: the last ids that reached the post (0: none), so an older one that comes again is never
   * written twice (Next, Previous and Toggle are not idempotent). */
  struct {
    uint32_t request, post_ms, last_request, posted[8];
    uint8_t awaiting, ticket, command, origin, have_last, late, posted_at;
    uint8_t last[32];
  } rc;
};

static void rc_poll(TMedia *, uint32_t);   /* below */

TMAState *tmh_state(void) { TMedia *m = lock_media_any(); return m && m->magic == MEDIA_MAGIC ? &m->ams : NULL; }

TMedia *media_boot(void) {
  TMedia *m = stream_memalign(8, sizeof *m);
  if (!m) return NULL;
  memset(m, 0, sizeof *m); m->magic = MEDIA_MAGIC; tma_count_init(&m->ams);
  return m;
}

static bool linked(void) { void *m = nav_monitors(), *l = m ? nav_link(m) : NULL; return l && nav_bonded(l) && nav_connection(TIO_STOCK_LINK_CONNECTED); }

/* The one install path. Only after the guard's decision is on and marked. Music from any app is always
 * on: the stored switch record does not gate it, only the boot guard, the anchor and
 * a failure earlier this boot do. */
static void try_install(TMedia *m, bool anchor_present) {
  if (!m->guard_seen || !anchor_present || m->ams.install_done || m->ams.disabled) return;
  bool literals = tma_stock_literals(&m->addr);
  if (!literals || !tma_words_stock(&m->addr)) {
    m->cnt.install = literals ? TMC_INSTALL_REFUSED_WORDS : TMC_INSTALL_REFUSED_LITERALS;
    m->refused = 1; m->ams.install_done = 1; native_log(1, 0, 0, 0, "[TurboMedia] refused: stock literals or table words differ"); return;
  }
  m->ams.stock_ctx = &m->addr;
  bool ok = tma_install(&m->ams, tma_words_publish, &m->addr);
  if (ok) { m->cnt.install = TMC_INSTALL_DONE; m->cnt.install_ms = stream_tick(); }
  native_log(1, 0, 0, 0, "[TurboMedia] install=%u ms=%u", ok, stream_tick());
}

/* The wake-up measurement: a tick that sent at least one TMN1 record. A send TMC_LINK_IDLE_MS or more after the previous one
 * (or the first) opens a whole window; a closer one extends the open window by the gap. Their sum is the windows' union.
 * With iAP2 up stock has sent it over Bluetooth Classic, and the BLE link's idle timer did not restart: a tick, no window. */
static void uplink_burst(TMedia *m, uint32_t now) {
  m->cnt.up_ticks++;
  if (nav_connection(TIO_STOCK_LINK_IAP2)) return;
  uint32_t gap = now - m->cnt.last_up_ms;
  if (!m->cnt.have_up || gap >= TMC_LINK_IDLE_MS) { m->cnt.up_wakes++; m->cnt.up_fast_ms += TMC_LINK_IDLE_MS; }
  else m->cnt.up_fast_ms += gap;
  m->cnt.have_up = 1; m->cnt.last_up_ms = now;
}

void media_tick(TMedia *m, bool anchor_present) {
  if (!m || m->magic != MEDIA_MAGIC) return;
  uint32_t now = stream_tick();
  /* The wake-up measurement, before any return: does the lock tick keep running while the screen is off, and how often. */
  { bool off = !focus_screen_on();
    if (off) { m->cnt.off_ticks++; if (m->cnt.last_off) m->cnt.off_ms += now - m->cnt.last_tick_ms; }
    m->cnt.last_off = off; m->cnt.last_tick_ms = now; }
  m->cnt.anchor = anchor_present;                     /* before any return: a displaced anchor that holds back install shows */
  if (!m->guard_seen) {
    if (!tb_guard_on()) return;                       /* LVGL thread only; true only after the mark is written */
    m->guard_seen = 1; m->cnt.guard_ms = now; m->sw = tms_load(&tms_io);   /* read for the counters only */
    native_log(1, 0, 0, 0, "[TurboMedia] switch on=%u readable=%u gen=%u", m->sw.on, m->sw.readable, m->sw.generation);
    try_install(m, anchor_present);
  }
  if (!m->ams.installed) {                            /* a tick skipped for a displaced anchor tries again; latched once done */
    try_install(m, anchor_present);
    if (!m->ams.installed) return;
  }
  if (!anchor_present) tma_disable_why(&m->ams, TMC_OFF_ANCHOR, now);   /* displaced anchor: the wrappers may not find the state */
  tma_tick(&m->ams, now);
  if (m->ams.cnt.ready != m->cnt.seen_ready) { m->cnt.seen_ready = m->ams.cnt.ready; m->cnt.ready_ms = now; }   /* client-thread events, stamped here */
  if (m->ams.cnt.fail_site && !m->cnt.fail_ms) m->cnt.fail_ms = now;
  rc_poll(m, now);                                    /* the reply of a remote command in flight */
  bool up = linked();
  if (up && !m->was_linked) { m->up.sending = 0; tmu_query(&m->up); }   /* a new link: the phone cleared its feed, so send the whole set again, from its first record */
  m->was_linked = up;
  if (!up) return;
  bool burst = false;
  for (unsigned k = 0; k < TMU_PER_TICK; k++) {
    TMPSnapshot snap; bool stopped; TMNRecord r; uint8_t raw[32], pb[128];
    if (!tma_read(&m->ams, &snap, &stopped)) { m->cnt.snapshot_busy++; return; }   /* a write in progress: next tick */
    const TMUState before = m->up;
    if (!tmu_next(&m->up, &snap, now, stopped, &r) || !tmn_encode(raw, &r)) return;
    size_t n = tmn_uplink(pb, sizeof pb, raw);
    if (n) {
      /* Stock returns the u16 sequence id (0 included) on success and a negative errno on failure. */
      if (tdp_rnlink_send(TIO_STOCK_RNLINK_BUSINESS, pb, (unsigned)n, NULL) < 0) { m->cnt.send_fails++; m->up = before; return; }   /* not sent: the same record again at the next tick */
      else {
        if (!burst) { burst = true; uplink_burst(m, now); }      /* once per tick: the records of one tick go out together */
        if (r.kind >= TMN_STATE && r.kind <= TMN_TRACK) m->cnt.sent[r.kind - TMN_STATE]++;
      }
    }
  }
}

/* One read of the snapshot per call, as media_tick makes it, and the state is brought up to date here and not in media_tick:
 * after a stall of the loop the board's tick can run before the lock's, and would show the song from before the stall.
 * The app's link (linked()) is not asked: AMS needs only the iPhone's Bluetooth link, whose loss clears the state.
 * noinline keeps the snapshot out of the callers' frames. The title is never logged. */
__attribute__((noinline)) const char *media_song(void) {
  TMedia *m = lock_media_ui(); TMPSnapshot s; bool stopped = false;
  if (!m || m->magic != MEDIA_MAGIC) return NULL;
  const bool ok = tma_read(&m->ams, &s, &stopped);
  tsg_step(&m->song, ok ? &s : NULL, stopped, stream_tick());
  return m->song.on ? m->song.title : NULL;
}

/* Never TMR_LIVE_OFF (always on); TMG24 and older still answer it. */
static uint8_t live(const TMedia *m) {
  if (m->refused) return TMR_LIVE_REFUSED;
  if (m->ams.disabled) return TMR_LIVE_RESTART;                  /* disabled this boot (installed or not): next boot */
  if (!m->guard_seen || !m->ams.installed) return TMR_LIVE_WAITING;
  return m->ams.phase == TMA_READY ? TMR_LIVE_RUNNING : TMR_LIVE_INSTALLED;
}

/* One counter word (media_codec.h TMC_W_*). Reads only. */
static uint32_t b4(unsigned a, unsigned b, unsigned c, unsigned d) { return (a & 255u) | (b & 255u) << 8 | (c & 255u) << 16 | (d & 255u) << 24; }
/* b - a in ms for two step ticks, saturating at 0xffff, which also means "not yet" (either tick 0, or b before a). */
static uint32_t sat16(uint32_t n) { return n > 0xffffu ? 0xffffu : n; }
static uint32_t sat8(uint32_t n) { return n > 255u ? 255u : n; }
static uint32_t delta16(uint32_t a, uint32_t b) { uint32_t d = b - a; return a && b && d < 0xffffu ? d : 0xffffu; }
static uint32_t counter(const TMedia *m, unsigned w) {
  const TMAState *a = &m->ams;
  switch (w) {
  case TMC_W_INSTALL: return b4(m->cnt.install, m->guard_seen, m->cnt.anchor, m->sw.on);
  case TMC_W_STATE: return b4(live(m), a->installed, a->disabled, a->phase);
  case TMC_W_GUARD_MS: return m->cnt.guard_ms;
  case TMC_W_INSTALL_MS: return m->cnt.install_ms;
  case TMC_W_ADOPTIONS: return a->cnt.adoptions;
  case TMC_W_EVIDENCE: return a->cnt.evidence;
  case TMC_W_EVIDENCE_KIND: return b4(a->cnt.evidence_kind, a->cnt.blocked_bits, a->eu & 255u, a->eu >> 8);
  case TMC_W_START_FIRES: return a->cnt.start_fires;
  case TMC_W_START_BLOCKED: return a->cnt.start_blocked;
  case TMC_W_SEARCHES: return a->cnt.searches;
  case TMC_W_DISCOVER_FAILS: return a->cnt.discover_fails;
  case TMC_W_AMS_RESULTS: return a->cnt.ams_results;
  case TMC_W_COMPLETIONS: return a->cnt.pre_completions;
  case TMC_W_AMS_ABSENT: return a->cnt.ams_absent;
  case TMC_W_SUBSCRIBE: return b4(a->cnt.find_status, a->cnt.subscribe_call, a->cnt.subscribe_status, a->cnt.eu_found);
  case TMC_W_WRITES: return b4(a->cnt.track_call, a->cnt.track_status, a->cnt.player_call, a->cnt.player_status);
  case TMC_W_READY: return a->cnt.ready;
  case TMC_W_READY_MS: return m->cnt.ready_ms;
  case TMC_W_FAIL: return b4(a->cnt.fail_site, a->cnt.fail_phase, a->cnt.fail_status, a->cnt.off_reason);
  case TMC_W_FAIL_MS: return m->cnt.fail_ms;
  case TMC_W_OFF_MS: return a->cnt.off_ms;
  case TMC_W_OFF_PHASE: return a->cnt.off_phase | (a->cnt.stops << 8);
  case TMC_W_NOTIFIES: return a->cnt.notifies;
  case TMC_W_NOTIFY_DROPPED: return a->cnt.notify_dropped;
  case TMC_W_BAD_FIRST: return a->cnt.bad_first;
  case TMC_W_BAD_LAST: return a->cnt.bad_last;
  case TMC_W_BAD_LAST_MS: return a->cnt.bad_last_ms;
  case TMC_W_LINK_FAIL: return b4(a->cnt.link_site, a->cnt.link_phase, a->cnt.link_status, a->cnt.link_fails);
  case TMC_W_RESUMES: return sat16(a->cnt.resumes) | sat16(a->cnt.resumed_ready) << 16;
  case TMC_W_RESUME_MS: return a->cnt.resume_ms;
  case TMC_W_PAUSE_MS: return a->cnt.pause_ms;
  case TMC_W_RESUME_BLOCKED: return b4(a->cnt.resume_blocked, a->cnt.resume_refusals > 255u ? 255u : a->cnt.resume_refusals, a->cnt.pause_phase, a->resumes_run);
  case TMC_W_PARSE_ERRORS: return a->parse_errors;
  case TMC_W_IGNORED: return a->cnt.ignored;
  case TMC_W_APPLIED: return a->cnt.applied;
  case TMC_W_SENT_STATE: case TMC_W_SENT_TITLE: case TMC_W_SENT_ARTIST: case TMC_W_SENT_ALBUM: case TMC_W_SENT_TRACK: return m->cnt.sent[w - TMC_W_SENT_STATE];
  case TMC_W_SEND_FAILS: return m->cnt.send_fails;
  case TMC_W_SNAPSHOT_BUSY: return m->cnt.snapshot_busy;
  case TMC_W_READS: return m->cnt.reads;
  case TMC_W_NOW_MS: return stream_tick();
  case TMC_W_CLAIMED: return a->claimed;
  case TMC_W_SWITCH_GEN: return m->sw.generation;
  case TMC_W_RESULT_MS: return a->cnt.result_ms;
  case TMC_W_SUBSCRIBE_MS: return a->cnt.subscribe_ms;
  case TMC_W_DONE_DELTAS: return delta16(a->cnt.subscribe_ms, a->cnt.subscribe_done_ms) | delta16(a->cnt.subscribe_done_ms, a->cnt.track_done_ms) << 16;
  case TMC_W_PLAYER_OVERDUE: return delta16(a->cnt.track_done_ms, a->cnt.player_done_ms) | (a->cnt.overdue > 255u ? 255u : a->cnt.overdue) << 16 | (uint32_t)a->cnt.overdue_phase << 24;
  case TMC_W_OVERDUE_MS: return a->cnt.overdue_ms;
  case TMC_W_RC: return (uint32_t)a->rc | (uint32_t)a->rcnt.find << 16 | (uint32_t)a->rcnt.sub_status << 24;
  case TMC_W_RC_LIST: { uint32_t l = __atomic_load_n(&a->rc_list, __ATOMIC_ACQUIRE); return (l & 0xffffu) | (l >> 31) << 16 | sat8(a->rcnt.notifies) << 24; }
  case TMC_W_RC_COUNTS: return b4(sat8(a->xcnt.writes), sat8(a->rcnt.completions), sat8(a->xcnt.refused + m->cnt.rc_refused), sat8(a->rcnt.errors));
  case TMC_W_RC_LAST: return b4(a->rcnt.last_status, sat8(a->xcnt.handoff_ms), 0, 0) | delta16(a->xcnt.write_ms, a->rcnt.done_ms) << 16;
  case TMC_W_EU_KINDS: return sat16(a->cnt.eu_track) | sat16(a->cnt.eu_player) << 16;
  case TMC_W_EU_SAME: return sat16(a->cnt.eu_track_same) | sat16(a->cnt.eu_player_same) << 16;
  case TMC_W_EU_GROUPS: return a->cnt.eu_groups;
  case TMC_W_ANCS_EVENTS: return sat16(a->cnt.ancs_notifies) | sat16(a->cnt.ancs_writes) << 16;
  case TMC_W_UPLINK: return sat16(m->cnt.up_ticks) | sat16(m->cnt.up_wakes) << 16;
  case TMC_W_UPLINK_FAST_MS: return m->cnt.up_fast_ms;
  case TMC_W_DARK_TICKS: return m->cnt.off_ticks;
  case TMC_W_DARK_MS: return m->cnt.off_ms;
  case TMC_W_SEARCH_PASSED: return b4(a->cnt.search_passed > 0xffffu ? 0xffu : a->cnt.search_passed, a->cnt.search_passed > 0xffffu ? 0xffu : a->cnt.search_passed >> 8,
                                         a->cnt.pre_busy > 255u ? 255u : a->cnt.pre_busy, a->cnt.pre_status);   /* 16 | 8 | 8, counts saturate */
  default: return 0;
  }
}

/* ---- remote commands (TMQ1 op 3), LVGL thread ----
 * A command is posted to rnlink's control thread (tma_ctl_post, the one context that may make the GATT client
 * call) through the one-slot mailbox, and answered exactly once: at once when it cannot be posted, else from
 * media_tick when the iPhone's answer (rc_done), the control thread's refusal (rc_ctl) or TMR_RC_REPLY_MS comes. The gate is
 * AMS's own (installed, not off this boot, READY with a Remote Command handle, linked), never the remote's allowed(): a lens
 * key arrives with the glasses folded or an unlisted app on top as well. */
static void rc_out(const uint8_t raw[32]) { uint8_t out[74]; tms_carrier(out, raw, true); (void)tdp_rnlink_send(TIO_STOCK_RNLINK_BUSINESS, out, sizeof out, NULL); }
static void rc_send(TMedia *m, const TMRReply *r) {
  uint8_t raw[32]; tmr_encode(raw, r);
  /* The newest request's reply is the one a retry gets: a TMR_LATE replaces it only while its request is still the newest
   * answered one (a BUSY answered after the NO_ANSWER keeps its own). */
  if (r->result != TMR_LATE || (m->rc.have_last && m->rc.last_request == r->request)) {
    memcpy(m->rc.last, raw, sizeof raw); m->rc.last_request = r->request; m->rc.have_last = 1;
  }
  rc_out(raw);
}
static TMRReply rc_reply_for(const TMedia *m, uint32_t request, uint8_t command, uint8_t origin) {
  const TMAState *a = &m->ams; uint32_t list = __atomic_load_n(&a->rc_list, __ATOMIC_ACQUIRE);
  bool found = a->installed && __atomic_load_n(&a->rc, __ATOMIC_RELAXED) && __atomic_load_n(&a->phase, __ATOMIC_RELAXED) == TMA_READY;
  return (TMRReply){.request = request, .op = TMQ_REMOTE, .live = live(m), .command = command, .origin = origin, .status = 0xff,
                    .flags = (uint8_t)((found ? TMR_RC_FOUND : 0u) | (list & TMA_RC_KNOWN ? TMR_RC_LIST : 0u)),
                    .supported = list & TMA_RC_KNOWN ? (uint16_t)(list & ((1u << (TMQ_RC_LAST + 1)) - 1u)) : 0};
}
static unsigned rc_gate(const TMedia *m) {
  const TMAState *a = &m->ams; unsigned why = 0;
  if (!a->installed) why |= TMR_WHY_INSTALL;
  if (__atomic_load_n(&a->disabled, __ATOMIC_ACQUIRE)) why |= TMR_WHY_DISABLED;
  if (__atomic_load_n(&a->phase, __ATOMIC_RELAXED) != TMA_READY) why |= TMR_WHY_PHASE;
  if (!__atomic_load_n(&a->rc, __ATOMIC_RELAXED)) why |= TMR_WHY_NO_RC;
  if (!linked()) why |= TMR_WHY_LINK;
  return why;
}
static void rc_refuse(TMedia *m, TMRReply *r, uint8_t result, uint8_t status) { r->result = result; r->status = status; m->cnt.rc_refused++; rc_send(m, r); }
/* The outcome of the command answered TMR_NO_ANSWER, sent once as TMR_LATE when the glasses learn it: the
 * iPhone's answer (rc_done: 0 accepted, else the write status, media_codec.h), or the control thread's later refusal (0xff) or refused call
 * (its return). Nothing when the write was cleared with no answer (a disconnect: rc_pending 0, the control thread's record
 * SENT, no rc_done for it); the next post ends the wait too (rc_command). rc_pending is read before rc_done: the client
 * thread records the completion before it clears rc_pending (media_ams.c rc_written). Never asks the page for feedback:
 * a play or pause accepted late shows through the CLOCK flip, as one made anywhere else. */
static void rc_late(TMedia *m) {
  if (!m->rc.late) return;
  const uint8_t pending = __atomic_load_n(&m->ams.rc_pending, __ATOMIC_SEQ_CST);
  const uint32_t done = __atomic_load_n(&m->ams.rc_done, __ATOMIC_ACQUIRE), ctl = __atomic_load_n(&m->ams.rc_ctl, __ATOMIC_ACQUIRE);
  const bool ctl_mine = (ctl >> 31) && TMA_RC_TICKET(ctl) == m->rc.ticket;
  TMRReply r = rc_reply_for(m, m->rc.request, m->rc.command, m->rc.origin); r.result = TMR_LATE;
  if ((done >> 31) && TMA_RC_TICKET(done) == m->rc.ticket) r.status = TMA_RC_A(done);   /* the iPhone answered at last */
  else if (ctl_mine && TMA_RC_A(ctl) != TMA_RC_SENT) r.status = TMA_RC_A(ctl) == TMR_WRITE_FAILED ? TMA_RC_B(ctl) : 0xff;   /* never written */
  else { if (!pending && ctl_mine) m->rc.late = 0; return; }        /* still due; or cleared by a disconnect: nothing to say */
  m->rc.late = 0; rc_send(m, &r);
}
static void rc_command(TMedia *m, const TMQCommand *q) {
  rc_late(m);                                                         /* an outcome that came since the last tick goes first */
  if (m->rc.awaiting && q->request == m->rc.request) return;          /* a retry of the command in flight: its one reply comes */
  if (m->rc.have_last && q->request == m->rc.last_request) { rc_out(m->rc.last); return; }   /* a retry of an answered one: the same reply, nothing done twice */
  TMRReply r = rc_reply_for(m, q->request, q->command, q->origin);
  for (unsigned i = 0; i < sizeof m->rc.posted / sizeof *m->rc.posted; i++) if (m->rc.posted[i] == q->request) {
    uint8_t raw[32]; r.result = TMR_STALE; r.status = TMR_STALE_OLDER;   /* an older id, posted before: never again. Not through rc_send: the newest reply stays a retry's */
    m->cnt.rc_refused++; tmr_encode(raw, &r); rc_out(raw); return;
  }
  if (q->command == TMQ_RC_PROBE) { r.result = TMR_OK; rc_send(m, &r); return; }   /* answered, never acted on */
  unsigned why = rc_gate(m);
  if (why) { rc_refuse(m, &r, TMR_NOT_READY, (uint8_t)why); return; }
  /* Refused here only when the iPhone's list is known and names some command but not this one: an empty list says nothing. */
  if ((r.flags & TMR_RC_LIST) && r.supported && !(r.supported & (1u << q->command))) { rc_refuse(m, &r, TMR_UNSUPPORTED, 0xff); return; }
  if (m->rc.awaiting || __atomic_load_n(&m->ams.rc_pending, __ATOMIC_ACQUIRE)) { rc_refuse(m, &r, TMR_BUSY, 0xff); return; }
  rc_late(m);   /* again: the old write may have completed since the flush above. rc_pending read 0 here, and the client thread records before it clears it */
  m->rc.late = 0;                                                     /* a new post: an outcome not seen by now is not reported */
  uint8_t ticket = (uint8_t)(m->rc.ticket % 0x7fu + 1u);               /* 1..127, never 0 */
  uint32_t now = stream_tick();
  __atomic_store_n(&m->ams.rc_ctl, 0u, __ATOMIC_RELAXED); __atomic_store_n(&m->ams.rc_done, 0u, __ATOMIC_RELAXED);   /* no record of an old ticket matches */
  __atomic_store_n(&m->ams.rc_box, TMA_BOX(ticket, __atomic_load_n(&m->ams.generation, __ATOMIC_RELAXED), q->command, now), __ATOMIC_RELEASE);
  m->rc.ticket = ticket;
  if (tma_ctl_post(ticket) && __atomic_exchange_n(&m->ams.rc_box, 0u, __ATOMIC_ACQ_REL)) {   /* refused, and no earlier post took it */
    rc_refuse(m, &r, TMR_NOT_READY, TMR_WHY_POST); return;
  }
  m->rc.posted[m->rc.posted_at++ % (sizeof m->rc.posted / sizeof *m->rc.posted)] = q->request;
  m->rc.awaiting = 1; m->rc.request = q->request; m->rc.command = q->command; m->rc.origin = q->origin; m->rc.post_ms = now;
}
/* media_tick: the reply of the command in flight, once its answer, a refusal or TMR_RC_REPLY_MS comes. */
static void rc_poll(TMedia *m, uint32_t now) {
  rc_late(m);
  if (!m->rc.awaiting) return;
  TMRReply r = rc_reply_for(m, m->rc.request, m->rc.command, m->rc.origin);
  uint32_t done = __atomic_load_n(&m->ams.rc_done, __ATOMIC_ACQUIRE), ctl = __atomic_load_n(&m->ams.rc_ctl, __ATOMIC_ACQUIRE);
  if ((done >> 31) && TMA_RC_TICKET(done) == m->rc.ticket) {          /* the iPhone answered the write */
    r.status = TMA_RC_A(done); r.result = r.status ? TMR_WRITE_FAILED : TMR_OK;
  } else if ((ctl >> 31) && TMA_RC_TICKET(ctl) == m->rc.ticket && TMA_RC_A(ctl) != TMA_RC_SENT) {   /* refused on the control thread */
    r.result = TMA_RC_A(ctl); r.status = TMA_RC_B(ctl);
  } else if (now - m->rc.post_ms >= TMR_RC_REPLY_MS) {
    if (__atomic_exchange_n(&m->ams.rc_box, 0u, __ATOMIC_ACQ_REL)) { r.result = TMR_STALE; m->cnt.rc_refused++; }   /* never taken: it will not be written */
    else { r.result = TMR_NO_ANSWER; m->rc.late = 1; }                  /* taken: written or being written, no answer yet */
  } else return;
  m->rc.awaiting = 0; rc_send(m, &r);
  /* A phone button's command the iPhone accepted shows on the lens (an awake Music page only); a lens key's press already did. */
  if (r.result == TMR_OK && m->rc.origin == TMQ_FROM_PHONE) tm_feedback_remote(m->rc.command);
}

bool media_native_message(TMedia *m, const uint8_t *data, unsigned bytes, bool allowed) {
  uint8_t raw[32]; TMQCommand q;
  if (!tms_uncarrier(data, bytes, raw, false)) return false;
  if (!tmq_decode(raw, sizeof raw, &q) || !m || m->magic != MEDIA_MAGIC) return true;   /* ours, dropped */
  if (q.op == TMQ_REMOTE) { rc_command(m, &q); return true; }   /* remote commands: answered once, never gated by allowed */
  if (q.op == TMQ_COUNTERS) {                          /* read-only: one page per request; nothing else changes */
    m->cnt.reads++;
    TMCPage c = {.request = q.request, .page = q.on, .pages = TMC_PAGES};
    for (unsigned i = 0; i < TMC_WORDS_PER_PAGE; i++) c.words[i] = counter(m, q.on * TMC_WORDS_PER_PAGE + i);
    uint8_t out[74]; tmc_encode(raw, &c); tms_carrier(out, raw, true);
    (void)tdp_rnlink_send(TIO_STOCK_RNLINK_BUSINESS, out, sizeof out, NULL);
    return true;
  }
  /* Music from any app is always on, and the phone never sends a SET. A query reads the
   * stored record before the guard, for the counters only, and asks the uplink for the whole set again; a SET, on or off,
   * whatever allowed says, is accepted and changes nothing: no write, no disable, no install. Both answer on. */
  TMRReply r = {.request = q.request, .op = q.op, .result = TMR_OK};
  (void)allowed;
  if (q.op == TMQ_QUERY) {
    if (!m->guard_seen) m->sw = tms_load(&tms_io);
    tmu_query(&m->up);
  }
  r.on = 1; r.live = live(m);
  uint8_t out[74]; tmr_encode(raw, &r); tms_carrier(out, raw, true);
  (void)tdp_rnlink_send(TIO_STOCK_RNLINK_BUSINESS, out, sizeof out, NULL);
  return true;
}
