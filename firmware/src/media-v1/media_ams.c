#include "media_ams.h"
#include <string.h>

/* AMS UUIDs as stock bt_uuid_t: type 0x10 at +0, the 128-bit value little-endian at +4. */
const uint8_t tma_ams_uuid[TMA_UUID_BYTES] = {0x10, 0, 0, 0, 0xdc, 0xf8, 0x55, 0xad, 0x02, 0xc5, 0xf4, 0x8e, 0x3a, 0x43, 0x36, 0x0f, 0x2b, 0x50, 0xd3, 0x89};
const uint8_t tma_eu_uuid[TMA_UUID_BYTES] = {0x10, 0, 0, 0, 0x02, 0xc1, 0x96, 0xba, 0x92, 0xbb, 0x0c, 0x9a, 0x1f, 0x41, 0x8d, 0x80, 0xce, 0xab, 0x7c, 0x2f};
static const uint8_t track_attrs[] = {2, 0, 1, 2, 3}, player_attrs[] = {0, 1};
enum { DEADLINE_MS = 5000 };

static bool is_ams(const uint8_t *u) { return u && u[0] == 0x10 && !memcmp(u + 4, tma_ams_uuid + 4, 16); }
static bool is_completion(const uint8_t *u) { return !u || u[0] == 0; }
static bool ours_conn(const TMAState *t, void *conn) { return t->installed && conn && conn == t->conn; }
static void arm(TMAState *t, const TMAStock *s) { uint32_t d = s->now_ms(t->stock_ctx) + DEADLINE_MS; t->deadline = d ? d : 1; }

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
  t->install_done = 1;                                             /* C3: once per boot, set before the first store */
  t->phase = TMA_IDLE; t->ours = TMA_W_ALL; t->conn = NULL; t->eu = 0; t->evidence = t->result_seen = t->search_issued = t->pending = 0;
  t->deadline = 0;
  __atomic_store_n(&t->installed, 1, __ATOMIC_RELEASE);           /* C3: publish before the word stores */
  publish_words(ctx);
  return true;
}
void tma_disable(TMAState *t) { if (t) __atomic_store_n(&t->disabled, 1, __ATOMIC_RELEASE); }
void tma_tick(TMAState *t, uint32_t now) {
  uint32_t d = t ? __atomic_load_n(&t->deadline, __ATOMIC_ACQUIRE) : 0;
  if (d && (uint32_t)(now - d) < 0x80000000u) tma_disable(t);   /* sets the flag only; restores stay on the client thread */
}

/* ---- client thread ---- */

/* Words nothing of ours can still arrive on, once disabled (ruling 1, C2, M9). */
static void settle(TMAState *t, const TMAStock *s) {
  if (!__atomic_load_n(&t->disabled, __ATOMIC_ACQUIRE) || !t->ours) return;
  unsigned mask = 0;
  if (t->pending != TMA_W_WRITE) mask |= TMA_W_WRITE;             /* not by phase: a stop can come while ours is due */
  if (t->pending != TMA_W_SUBSCRIBE) mask |= TMA_W_SUBSCRIBE;
  if (!t->search_issued) mask |= TMA_W_DISCOVER;                  /* issued and unanswered or answered: kept until disconnect */
  if (!t->eu) mask |= TMA_W_NOTIFY;                                /* subscribed: a drop filter until disconnect */
  if (!t->conn) mask |= TMA_W_DISCOVER | TMA_W_NOTIFY;            /* no link of ours: nothing can arrive */
  mask &= t->ours;
  if ((t->ours & ~mask & ~TMA_W_DISCONNECT) == 0) mask |= t->ours & TMA_W_DISCONNECT;
  if (mask) { s->restore(t->stock_ctx, mask); t->ours &= (uint8_t)~mask; }
}

static void fail(TMAState *t) { tma_disable(t); t->deadline = 0; }

static void stop_link(TMAState *t) {
  t->phase = TMA_STOPPED; t->deadline = 0; set_stopped(t, true);
}

static void next_op(TMAState *t, const TMAStock *s, unsigned phase) {
  if (__atomic_load_n(&t->disabled, __ATOMIC_ACQUIRE)) { stop_link(t); return; }
  int r = -1;
  if (phase == TMA_SUBSCRIBE) {
    uint16_t h = 0;
    if (!s->find_char(t->stock_ctx, t->conn, t->start, t->end, tma_eu_uuid, &h) && h) { t->eu = h; r = s->subscribe(t->stock_ctx, t->conn, h, 1); }
  } else if (phase == TMA_WRITE_TRACK) r = s->write(t->stock_ctx, t->conn, t->eu, track_attrs, sizeof track_attrs);
  else if (phase == TMA_WRITE_PLAYER) r = s->write(t->stock_ctx, t->conn, t->eu, player_attrs, sizeof player_attrs);
  else if (phase == TMA_READY) { t->phase = TMA_READY; t->deadline = 0; set_stopped(t, false); return; }
  if (r) { fail(t); stop_link(t); return; }
  t->pending = phase == TMA_SUBSCRIBE ? TMA_W_SUBSCRIBE : TMA_W_WRITE;
  t->phase = (uint8_t)phase; arm(t, s);
}

void tma_on_disconnect(TMAState *t, const TMAStock *s, void *conn) {
  if (!t->installed || !conn) return;
  if (conn == t->conn || !t->conn) {
    t->conn = NULL; t->generation++; t->phase = TMA_IDLE; t->eu = 0; t->evidence = 0; t->result_seen = 0; t->search_issued = 0;
    t->pending = 0; t->deadline = 0; set_stopped(t, true);
    snap_begin(t); t->snap.have_state = false; snap_end(t);         /* the player state was the old link's; the track stays */
    settle(t, s);                                                 /* disabled: every word goes back here (N5) */
  }
}

int tma_on_discover(TMAState *t, const TMAStock *s, void *conn, uint8_t status, const uint8_t *uuid, uint16_t start, uint16_t end) {
  int busy = s->ancs_busy(t->stock_ctx, conn);
  t->ancs_was_busy = (uint8_t)(busy == 1);
  if (!ours_conn(t, conn)) return TMA_PASS;
  if (!is_completion(uuid)) {
    if (!is_ams(uuid)) return TMA_PASS;                           /* ANCS never searches the AMS service */
    if (t->phase == TMA_SEARCH && !t->result_seen && !status) { t->start = start; t->end = end; }
    t->result_seen = 1; t->claimed++;
    return TMA_CLAIM;
  }
  if (!t->result_seen) return TMA_PASS;                           /* claim-by-position: only right after our AMS result */
  t->result_seen = 0; t->claimed++;
  if (t->phase != TMA_SEARCH) return TMA_CLAIM;                   /* late, after a stop: absorbed */
  t->deadline = 0;
  if (status || !t->start || t->end < t->start) { fail(t); stop_link(t); }
  else next_op(t, s, TMA_SUBSCRIBE);
  settle(t, s);
  return TMA_CLAIM;
}

static int own_completion(TMAState *t, const TMAStock *s, unsigned expect, unsigned then, uint8_t status) {
  t->claimed++; t->pending = 0;
  if (t->phase == TMA_STOPPED) { settle(t, s); return TMA_CLAIM; } /* absorbed after a stop (P4, disabled) */
  if (t->phase != expect) { fail(t); stop_link(t); settle(t, s); return TMA_CLAIM; }   /* unexpected for our handle */
  t->deadline = 0;
  if (status) { fail(t); stop_link(t); }                          /* never passed on: status 3/4 would start pairing */
  else next_op(t, s, then);
  settle(t, s);
  return TMA_CLAIM;
}

int tma_on_subscribe(TMAState *t, const TMAStock *s, void *conn, uint8_t status, uint16_t handle, bool enable) {
  t->ancs_was_busy = (uint8_t)(s->ancs_busy(t->stock_ctx, conn) == 1);
  (void)enable;
  if (!ours_conn(t, conn) || !t->eu || handle != t->eu) return TMA_PASS;
  return own_completion(t, s, TMA_SUBSCRIBE, TMA_WRITE_TRACK, status);
}

int tma_on_write(TMAState *t, const TMAStock *s, void *conn, uint8_t status, uint16_t handle) {
  t->ancs_was_busy = (uint8_t)(s->ancs_busy(t->stock_ctx, conn) == 1);
  if (!ours_conn(t, conn) || !t->eu || handle != t->eu) return TMA_PASS;
  if (t->phase == TMA_WRITE_TRACK) return own_completion(t, s, TMA_WRITE_TRACK, TMA_WRITE_PLAYER, status);
  return own_completion(t, s, TMA_WRITE_PLAYER, TMA_READY, status);
}

/* No GATT call, no allocation, no lock, no LVGL call on this path (M10). */
int tma_on_notify(TMAState *t, const TMAStock *s, void *conn, uint16_t handle, const uint8_t *data, uint16_t len) {
  (void)s;
  if (!ours_conn(t, conn) || !t->eu || handle != t->eu) return TMA_PASS;
  t->claimed++;
  if (t->phase == TMA_STOPPED || __atomic_load_n(&t->disabled, __ATOMIC_ACQUIRE) || !data) return TMA_CLAIM;   /* drop filter */
  TMPSnapshot next = t->snap;
  unsigned r = tmp_apply(&next, data, len, s->now_ms(t->stock_ctx));
  if (r == TMP_BAD) { t->parse_errors++; return TMA_CLAIM; }
  if (r == TMP_IGNORED) return TMA_CLAIM;
  snap_begin(t); t->snap = next; snap_end(t);
  return TMA_CLAIM;
}

void tma_after(TMAState *t, const TMAStock *s, void *conn, unsigned kind, uint8_t status, bool was_completion) {
  if (!t->installed || !conn) return;
  int busy = s->ancs_busy(t->stock_ctx, conn);
  if (!t->conn) {                                                 /* adopt ANCS's connection at its first event */
    if (busy < 0 || __atomic_load_n(&t->disabled, __ATOMIC_ACQUIRE)) { settle(t, s); return; }
    t->conn = conn; t->generation++; t->phase = TMA_IDLE; t->eu = 0; t->evidence = 0; t->pending = 0;   /* stopped until READY */
  }
  if (conn != t->conn) { settle(t, s); return; }
  /* C1 evidence: events the AP service delivers only for a discovered link. */
  if ((kind == TMA_W_SUBSCRIBE && status == 0) || kind == TMA_W_NOTIFY ||
      (kind == TMA_W_DISCOVER && was_completion && t->ancs_was_busy && busy == 0)) t->evidence = 1;
  /* ANCS restarted discovery (Service Changed): AMS stops on this link; the EU stays a drop filter (P4). */
  if (busy == 1 && t->phase != TMA_IDLE && t->phase != TMA_STOPPED) {
    if (t->phase == TMA_SEARCH) { /* our answer may still come: the claim rules absorb it; no next op */ }
    stop_link(t);
  }
  /* The start check (M5, C1): only after an ANCS write or subscribe completion with status 0. */
  if ((kind == TMA_W_WRITE || kind == TMA_W_SUBSCRIBE) && status == 0 && t->phase == TMA_IDLE && t->evidence && busy == 0 &&
      !__atomic_load_n(&t->disabled, __ATOMIC_ACQUIRE)) {
    t->search_issued = 1; t->result_seen = 0; t->start = t->end = 0; t->phase = TMA_SEARCH; arm(t, s);
    if (s->discover(t->stock_ctx, conn, tma_ams_uuid)) { fail(t); stop_link(t); }
  }
  if (__atomic_load_n(&t->disabled, __ATOMIC_ACQUIRE) && t->phase != TMA_STOPPED &&
      t->phase != TMA_SEARCH && t->phase != TMA_SUBSCRIBE && t->phase != TMA_WRITE_TRACK && t->phase != TMA_WRITE_PLAYER) stop_link(t);
  settle(t, s);
}
