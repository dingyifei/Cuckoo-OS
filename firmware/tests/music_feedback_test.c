// TMG25 lens feedback on the Music page (src/music-runtime-v1/music_feedback.h, music_layout.h tm_feedback_tile): the glyph
// tiles, the timing, the echo rule, the remote-command mapping and the words. Pure: the service's triggers (lens keys, the
// wake press, the waiting card, an asleep page, a CLOCK flip, a phone-button command) are driven through the real
// music_service.c in tests/unarmed_services_test.c feedback_case. Host only.
#include "music-runtime-v1/music_feedback.h"
#include "lens_brightness.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static uint8_t tile[TM_FB_KINDS][TM_ART * TM_ART];
static unsigned px(unsigned k, int x, int y) { return tile[k][y * TM_ART + x]; }
static bool frame(int x, int y) { return x < TM_ART_FRAME || y < TM_ART_FRAME || x >= TM_ART - TM_ART_FRAME || y >= TM_ART - TM_ART_FRAME; }
static bool column_full(unsigned k, int x, int y0, int y1) { for (int y = y0; y <= y1; y++) if (px(k, x, y) != TM_FB_LEVEL) return false; return true; }
static bool column_empty(unsigned k, int x) { for (int y = 0; y < TM_ART; y++) if (!frame(x, y) && px(k, x, y)) return false; return true; }

int main(void) {
  assert(TIO_FEEDBACK_MS == 1000u && TM_FB_ECHO_MS == 3000u && TM_FB_LEVEL == 0xb0u && TM_FB_LEVEL == ((TIO_LENS_HIGH >> 8) & 0xffu));
  assert(TM_FB_LEVEL > TM_ART_LEVEL && TM_FB_LEVEL < ((TIO_LENS_FULL >> 8) & 0xffu));   /* lens-high: above the tile's lens-mid, below full */

  // ---- the tiles ----
  uint8_t blank[TM_ART * TM_ART]; tm_art_tile(NULL, blank);
  for (unsigned k = 0; k < TM_FB_KINDS; k++) {
    memset(tile[k], 0x5a, sizeof tile[k]); tm_feedback_tile(k, tile[k]);
    if (k == TM_FB_NONE) { assert(!memcmp(tile[k], blank, sizeof blank)); continue; }   /* no kind: the frame alone */
    int x0 = TM_ART, y0 = TM_ART, x1 = -1, y1 = -1;
    for (int y = 0; y < TM_ART; y++) for (int x = 0; x < TM_ART; x++) {
      unsigned v = px(k, x, y);
      if (frame(x, y)) { assert(v == TM_ART_LEVEL); continue; }                        /* the frame is untouched */
      assert(v == 0 || v == TM_FB_LEVEL);                                                /* one ink, no fill level, no cover */
      if (v) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; }
    }
    assert(y0 == 4 && y1 == 30 && y1 - y0 + 1 >= (int)TIO_GLYPH_MIN && y1 - y0 + 1 <= 28);   /* 27 px tall: about 24-28 inside the frame */
    assert(x0 >= TM_ART_FRAME + 1 && x1 <= TM_ART - TM_ART_FRAME - 2);                   /* a pixel of black inside the frame */
    assert(x0 + x1 == TM_ART - 1);                                                         /* centred on the tile */
    for (unsigned j = 0; j < k; j++) assert(memcmp(tile[j], tile[k], sizeof tile[k]));    /* every kind its own */
    LBMetrics m; lb_metrics(tile[k], TM_ART, TM_ART, &m); assert(m.peak <= LB_PEAK_MAX);  /* the 1 degree peak (also in the layout gate) */
  }
  // Pause: two 3 px bars, black between them.
  assert(column_full(TM_FB_PAUSED, 10, 4, 30) && column_full(TM_FB_PAUSED, 12, 4, 30) && column_full(TM_FB_PAUSED, 23, 4, 30) && column_full(TM_FB_PAUSED, 25, 4, 30));
  for (int x = 13; x <= 22; x++) assert(column_empty(TM_FB_PAUSED, x));
  // Play: an outlined triangle, its base a full column, its inside black, its tip at the right.
  assert(column_full(TM_FB_PLAYING, 7, 4, 30) && column_full(TM_FB_PLAYING, 9, 4, 30) && !px(TM_FB_PLAYING, 14, 17) && !px(TM_FB_PLAYING, 18, 17) && px(TM_FB_PLAYING, 28, 17));
  // Next: an outlined triangle, black, then a bar at the right; previous is next mirrored.
  assert(column_full(TM_FB_NEXT, 27, 4, 30) && column_full(TM_FB_NEXT, 29, 4, 30) && column_full(TM_FB_NEXT, 6, 4, 30) && !px(TM_FB_NEXT, 12, 17));
  assert(column_empty(TM_FB_NEXT, 25) && column_empty(TM_FB_NEXT, 26));
  for (int y = 0; y < TM_ART; y++) for (int x = 0; x < TM_ART; x++) assert(px(TM_FB_PREVIOUS, x, y) == px(TM_FB_NEXT, TM_ART - 1 - x, y));
  puts("glyph tiles: PASS");

  // ---- timing: shown for TIO_FEEDBACK_MS from the arming, wrap-safe ----
  TMFeedback f; tm_fb_clear(&f); assert(tm_fb_now(&f, 0) == TM_FB_NONE && tm_fb_now(&f, 500) == TM_FB_NONE);
  tm_fb_show(&f, TM_FB_PAUSED, 1000);
  assert(tm_fb_now(&f, 1000) == TM_FB_PAUSED && tm_fb_now(&f, 1999) == TM_FB_PAUSED && tm_fb_now(&f, 2000) == TM_FB_NONE);
  { TMFeedback g = f; tm_fb_show(&f, TM_FB_NONE, 1500); tm_fb_show(&f, TM_FB_KINDS, 1500); assert(!memcmp(&g, &f, sizeof f)); }   /* no such kind: unchanged */
  tm_fb_show(&f, TM_FB_NEXT, 0xffffff00u);
  assert(tm_fb_now(&f, 0xffffff00u + 999u) == TM_FB_NEXT && tm_fb_now(&f, 0xffffff00u + 1000u) == TM_FB_NONE);   /* across the wrap */
  // A newer arming replaces the older one and starts its own second.
  tm_fb_show(&f, TM_FB_NEXT, 5000); tm_fb_show(&f, TM_FB_PREVIOUS, 5600);
  assert(tm_fb_now(&f, 6000) == TM_FB_PREVIOUS && tm_fb_now(&f, 6599) == TM_FB_PREVIOUS && tm_fb_now(&f, 6600) == TM_FB_NONE);
  puts("timing: PASS");

  // ---- the echo rule for a CLOCK flip ----
  tm_fb_clear(&f); tm_fb_show(&f, TM_FB_PAUSED, 10000);                      /* a lens press: Paused */
  assert(!tm_fb_flip(&f, false, 10300) && f.at == 10000);                    /* its CLOCK: the echo, not shown again */
  assert(tm_fb_now(&f, 11000) == TM_FB_NONE);                                /* so the second ends where the press's ends */
  assert(!tm_fb_flip(&f, false, 12999) && tm_fb_flip(&f, false, 13000));     /* the echo window is TM_FB_ECHO_MS */
  assert(tm_fb_now(&f, 13000) == TM_FB_PAUSED);
  assert(tm_fb_flip(&f, true, 13200) && tm_fb_now(&f, 13200) == TM_FB_PLAYING);   /* the other way at once: a new change, shown */
  tm_fb_show(&f, TM_FB_NEXT, 20000); assert(tm_fb_flip(&f, true, 20100) && tm_fb_now(&f, 20100) == TM_FB_PLAYING);   /* a skip alone makes no flip an echo */
  tm_fb_show(&f, TM_FB_PAUSED, 30000); tm_fb_show(&f, TM_FB_NEXT, 30600);       /* Paused, then a skip before the Paused's CLOCK */
  assert(!tm_fb_flip(&f, false, 30900) && tm_fb_now(&f, 31599) == TM_FB_NEXT);  /* still the echo: the skip's second runs on */
  assert(!tm_fb_flip(&f, false, 32999) && tm_fb_flip(&f, false, 33000));        /* counted from the Paused, not from the skip */
  tm_fb_show(&f, TM_FB_PAUSED, 40000); tm_fb_show(&f, TM_FB_PREVIOUS, 40600); assert(tm_fb_flip(&f, true, 40900) && tm_fb_now(&f, 40900) == TM_FB_PLAYING);   /* the other way: shown */
  tm_fb_clear(&f); assert(tm_fb_flip(&f, false, 0) && tm_fb_now(&f, 0) == TM_FB_PAUSED);   /* nothing shown before: shown */
  puts("echo rule: PASS");

  // ---- remote commands (RemoteCommandID) ----
  assert(tm_fb_for_remote(0, false) == TM_FB_PLAYING && tm_fb_for_remote(0, true) == TM_FB_PLAYING);
  assert(tm_fb_for_remote(1, false) == TM_FB_PAUSED && tm_fb_for_remote(1, true) == TM_FB_PAUSED);
  assert(tm_fb_for_remote(2, true) == TM_FB_PAUSED && tm_fb_for_remote(2, false) == TM_FB_PLAYING);
  assert(tm_fb_for_remote(3, true) == TM_FB_NEXT && tm_fb_for_remote(4, false) == TM_FB_PREVIOUS);
  for (unsigned c = 5; c < 256; c++) assert(tm_fb_for_remote(c, true) == TM_FB_NONE && tm_fb_for_remote(c, false) == TM_FB_NONE);
  puts("remote commands: PASS");

  // ---- the words (the owner's decision 3) and their row ----
  static const char *const want[2][TM_FB_KINDS] = {{NULL, "Paused", "Playing", "Next", "Previous"},
                                                   {NULL, "\xe5\xb7\xb2\xe6\x9a\x82\xe5\x81\x9c", "\xe6\x92\xad\xe6\x94\xbe\xe4\xb8\xad",
                                                    "\xe4\xb8\x8b\xe4\xb8\x80\xe9\xa6\x96", "\xe4\xb8\x8a\xe4\xb8\x80\xe9\xa6\x96"}};   /* 已暂停 播放中 下一首 上一首 */
  assert(tm_fb_text(TM_FB_NONE) == TT_COUNT && tm_fb_text(TM_FB_KINDS) == TT_COUNT);
  for (unsigned lang = 0; lang < 2; lang++) for (unsigned k = 1; k < TM_FB_KINDS; k++) {
    const char *w = tio_text(tm_fb_text(k), lang); assert(w && !strcmp(w, want[lang][k]));
    assert(tm_width(w, strlen(w), TM_TRACK_FONT) <= (unsigned)tm_track_rect().w);      /* one line of the track row */
  }
  puts("words: PASS");
  puts("PASS music_feedback: glyph tiles (one lens-high ink inside the untouched frame, 27 px tall, centred, outlines, previous mirrors next, "
       "1 degree peak within lens-peak-max), 1000 ms timing across the wrap, the CLOCK echo rule, remote command kinds, EN and ZH words");
  return 0;
}
