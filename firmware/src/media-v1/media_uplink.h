#ifndef TIO_MEDIA_UPLINK_H
#define TIO_MEDIA_UPLINK_H
/* Which TMN1 record to send next (DESIGN-v2.1.md §6, M7). Pure; called from the LVGL tick with a snapshot copy.
 * - Track set (TRACK, then every text page): when the track generation changed and has been stable for TMU_SETTLE_MS
 *   (AMS sends artist, album, title and duration as separate updates), or on a phone query.
 * - State: when play state, rate or the stopped flag changed, or elapsed is more than TMU_DRIFT_MS off the extrapolation
 *   of the last state sent; at most one per TMU_STATE_MS, except right after a track set or on a query.
 * - The caller sends at most TMU_PER_TICK records per 100 ms tick. */
#include "media_parse.h"
/* TMU_DRIFT_MS: lyrics a third of a second off show. 400 and not 300, so that a correction that passes here is also over the 300 ms the
 * phone compares with (MusicClock.h, from C41 on); a position sent again was up to 50 ms off. A song at a steady rate sends nothing until new
 * playback info comes. Info with rounded or late positions can cause up to one record per TMU_STATE_MS, and so does a rewind that stands at 0. */
enum { TMU_SETTLE_MS = 250, TMU_STATE_MS = 1000, TMU_DRIFT_MS = 400, TMU_PER_TICK = 4 };
typedef struct {
  uint32_t sent_gen, seen_gen, seen_tick, last_state_tick, sent_elapsed, sent_tick;
  uint8_t sending, next, sent_play, sent_flags; int16_t sent_rate;
  bool query, have_sent_state, set_done;   /* set_done: the last track set completed for sent_gen */
} TMUState;
void tmu_query(TMUState *);   /* the phone asked: resend the whole track set and the state */
/* Next record to send now; false when nothing is due. stopped sets TMN_F_STOPPED on the state record. */
bool tmu_next(TMUState *, const TMPSnapshot *, uint32_t now_ms, bool stopped, TMNRecord *out);
#endif
