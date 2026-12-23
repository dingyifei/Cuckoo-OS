#ifndef TIO_MEDIA_SONG_H
#define TIO_MEDIA_SONG_H
/* Which song the dashboard shows: the title of what plays on the iPhone, for as long as it plays. Pure: no stock call, no .data
 * or .bss. Asked with a fresh copy of the snapshot whenever a caller wants the answer (media_native.c media_song).
 *
 * No age limit: the iPhone sends the values once and then only what changes, so silence is normal during a song. A pause ends the
 * line TSG_PAUSE_MS after the last call that saw the song play, so a short gap between two songs doesn't show. A pause of the
 * feed ("stopped", with the player's state kept) says nothing about the song: the line stays TSG_STOP_MS for the feed to come
 * back. When the link goes the state goes too (tma_on_disconnect), and the line with it, at once. */
#include <stdbool.h>
#include <stdint.h>
#include <string.h>
#include "media_parse.h"

enum { TSG_PAUSE_MS = 3000, TSG_STOP_MS = 15000 };
typedef struct {
  uint32_t gen, seen;                  /* the track the title is of; the ms tick of the last call that saw it play */
  bool on;
  char title[TMN_TITLE_BYTES + 1];     /* a title may fill all its bytes: one more for the end */
} TSGSong;

/* s NULL: the snapshot was being written; the last answer stands. */
static inline void tsg_step(TSGSong *g, const TMPSnapshot *s, bool stopped, uint32_t now) {
  if (!s) return;
  if (stopped && !s->have_state) { g->on = false; return; }        /* the link went */
  if (!stopped && s->have_state && s->play != TMN_PLAY_PAUSED && s->title_len) {   /* rewind and fast forward count as playing */
    if (!g->on || g->gen != s->track_generation) { memcpy(g->title, s->title, s->title_len); g->title[s->title_len] = 0; g->gen = s->track_generation; }
    g->on = true; g->seen = now; return;
  }
  if (g->on && now - g->seen >= (stopped ? TSG_STOP_MS : TSG_PAUSE_MS)) g->on = false;
}
#endif
