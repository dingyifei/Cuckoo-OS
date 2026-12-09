#include "media_uplink.h"
#include <string.h>

void tmu_query(TMUState *u) { if (u) u->query = true; }

static const char *field(const TMPSnapshot *s, unsigned i, uint8_t *len) {
  if (i == 0) { *len = s->title_len; return s->title; }
  if (i == 1) { *len = s->artist_len; return s->artist; }
  *len = s->album_len; return s->album;
}

/* The record at position k of the set for snapshot s: 0 is TRACK, then title, artist and album pages in order.
 * False when k is past the end. */
static bool set_record(const TMPSnapshot *s, unsigned k, TMNRecord *r) {
  memset(r, 0, sizeof *r);
  r->generation = s->track_generation;
  uint8_t pages[3];
  for (unsigned i = 0; i < 3; i++) { uint8_t n; field(s, i, &n); pages[i] = (uint8_t)tmn_pages(n); }
  if (k == 0) {
    r->kind = TMN_TRACK; r->pages = 1; r->duration_ms = s->duration_ms; memcpy(r->text_pages, pages, 3); r->truncated = s->truncated;
    return true;
  }
  k--;
  for (unsigned i = 0; i < 3; i++) {
    if (k < pages[i]) {
      uint8_t n; const char *t = field(s, i, &n);
      r->kind = (uint8_t)(TMN_TITLE + i); r->page = (uint8_t)k; r->pages = pages[i];
      size_t off = (size_t)k * TMN_PAGE_BYTES, take = n - off < TMN_PAGE_BYTES ? n - off : TMN_PAGE_BYTES;
      memcpy(r->text, t + off, take);   /* the rest stays NUL */
      return true;
    }
    k -= pages[i];
  }
  return false;
}

bool tmu_next(TMUState *u, const TMPSnapshot *s, uint32_t now, bool stopped, TMNRecord *out) {
  if (!u || !s || !out) return false;
  if (s->track_generation != u->seen_gen) { u->seen_gen = s->track_generation; u->seen_tick = now; }
  bool settled = (uint32_t)(now - u->seen_tick) >= TMU_SETTLE_MS;
  bool want_set = s->track_generation && ((settled && s->track_generation != u->sent_gen) || u->query);
  if (u->sending && s->track_generation != u->sent_gen) u->sending = 0;   /* the track changed mid-set: start over */
  if (!u->sending && want_set && (settled || u->query)) {
    u->sending = 1; u->next = 0; u->sent_gen = s->track_generation; u->set_done = false;
  }
  if (u->sending) {
    if (set_record(s, u->next, out)) { u->next++; return true; }
    u->sending = 0; u->set_done = true;
    u->have_sent_state = false;           /* follow every set with a state record */
  }
  if (s->track_generation != u->sent_gen) return false;   /* a set is still settling: its state follows it */
  /* No player, and the phone was last told nothing or not playing: nothing to say. A player that went away after a
   * playing state goes out as play 0, also when a set (which clears have_sent_state) went out in between. */
  if (!s->have_state && !stopped && !u->have_sent_state && !u->sent_play) { if (u->query && !u->sending) u->query = false; return false; }
  uint8_t flags = stopped ? TMN_F_STOPPED : 0, play = s->have_state ? s->play : 0;
  int16_t rate = s->have_state ? s->rate100 : 0;
  uint32_t elapsed = tmp_elapsed_at(s, now);
  bool changed = !u->have_sent_state || u->query || play != u->sent_play || rate != u->sent_rate || flags != u->sent_flags;
  if (!changed) {
    uint32_t dt = now - u->sent_tick;
    int64_t expect = (int64_t)u->sent_elapsed + (int64_t)(dt / 100u) * u->sent_rate + (int32_t)(dt % 100u) * u->sent_rate / 100;
    int64_t diff = (int64_t)elapsed - expect;
    if (diff < 0) diff = -diff;
    if (diff <= TMU_DRIFT_MS) return false;
  }
  /* One state record per TMU_STATE_MS, changed or not, except the first after a set and a query's. */
  if (u->have_sent_state && !u->query && (uint32_t)(now - u->last_state_tick) < TMU_STATE_MS) return false;
  memset(out, 0, sizeof *out);
  out->kind = TMN_STATE; out->pages = 1; out->generation = s->track_generation;
  out->elapsed_ms = elapsed; out->rate100 = rate; out->play = play; out->flags = flags;
  u->have_sent_state = true; u->query = false; u->sent_play = play; u->sent_rate = rate; u->sent_flags = flags;
  u->sent_elapsed = elapsed; u->sent_tick = now; u->last_state_tick = now;
  return true;
}
