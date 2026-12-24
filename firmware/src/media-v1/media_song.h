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
#include "../navigation-runtime-v1/nav_text.h"

enum { TSG_PAUSE_MS = 3000, TSG_STOP_MS = 15000 };
typedef struct {
  uint32_t gen, seen;                  /* the track the title is of; the ms tick of the last call that saw it play */
  bool on;
  char title[TMN_TITLE_BYTES + 1];     /* a title may fill all its bytes: one more for the end */
} TSGSong;

/* The title as one row, in place, and its new length: 0 when nothing in it can be seen. A label breaks its row at a line feed. A run of
 * control bytes and spaces becomes one space, at the start nothing; what tn_text_unit refuses (zero-width and direction marks) and
 * U+FEFF go. Whole characters only, and never longer than before. */
static inline uint8_t tsg_clean(char *s, size_t n) {
  size_t o = 0;
  for (size_t i = 0; i < n;) {
    const uint8_t b = (uint8_t)s[i]; uint32_t c; const unsigned k = tn_text_unit(s + i, n - i, &c);
    if (b <= ' ' || b == 0x7f) { if (o && s[o - 1] != ' ') s[o++] = ' '; i++; continue; }
    if (k && c != 0xfeffu) { for (unsigned j = 0; j < k; j++) s[o + j] = s[i + j]; o += k; }   /* o <= i; link.ld has no memmove */
    i += k ? k : 1;
  }
  return (uint8_t)o;
}

/* s: the caller's own copy, whose title is cleaned here. NULL: the snapshot was being written; the last answer stands. */
static inline void tsg_step(TSGSong *g, TMPSnapshot *s, bool stopped, uint32_t now) {
  if (!s) return;
  s->title_len = tsg_clean(s->title, s->title_len);
  if (stopped && !s->have_state) { g->on = false; return; }        /* the link went */
  if (!stopped && s->have_state && s->play != TMN_PLAY_PAUSED && s->title_len) {   /* rewind and fast forward count as playing */
    if (!g->on || g->gen != s->track_generation) { memcpy(g->title, s->title, s->title_len); g->title[s->title_len] = 0; g->gen = s->track_generation; }
    g->on = true; g->seen = now; return;
  }
  if (g->on && now - g->seen >= (stopped ? TSG_STOP_MS : TSG_PAUSE_MS)) g->on = false;
}
#endif
