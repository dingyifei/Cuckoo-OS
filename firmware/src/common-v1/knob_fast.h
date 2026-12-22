#ifndef TIO_KNOB_FAST_H
#define TIO_KNOB_FAST_H
/* Fast knob turns in long lists (owner's to-do of 2026-12-04, "knob acceleration"). One pure rule, header-only and host-tested
 * (tests/knob_fast_test.c): integers only, no timer, no allocation, no stock call. A slow turn is untouched; a turn that is kept up
 * fast moves two items where it moved one, with the Strong setting three.
 *
 * Who may use it: the app list (menu10.c m8_hook_knob, 1.0.7.22) and the board's selections and schedule list (board-emu-v2/board.c).
 * Never: PIN entry, music, confirmations, page steps, the brightness stops and any list shorter than TKF_LONG
 * (tests/knob_fast_scope_test.py keeps the list of callers).
 *
 * Two callers, two kinds of input, one state:
 *   tkf_counts  raw knob counts, for a list that moves by counts. Returns the extra counts to add, with the sign of delta.
 *   tkf_steps   ready-made steps (stock's 0x13 / 0x14 keys, one per 375 counts and at most one per 120 ms). Returns how many
 *               items this step moves: 1, 2 or 3. The caller stops at the end of its list.
 *
 * What holds for both:
 *   - The start of a turn is exact: no extra before the list has moved TKF_EXACT items (counts), or before the third step (steps).
 *     Stock's app list takes about 294 counts for an item, 588 for the second item of a turn (half rate, so that a flick does not run
 *     on), and drops what was turned past an item when it takes the next. So a quick flick of 1300 counts moves three items. The
 *     extra waits for the fourth, which is about 1700 counts in one motion. The rule counts items as stock does, and starts over
 *     after the same rest.
 *   - A turn the other way, or a pause, starts over: the first event after it is exact.
 *   - The extra never crosses the end of the list (tkf_counts bounds it by the items left; a caller of tkf_steps clamps, and
 *     tkf_was_fast tells it that the turn is one that must not leave the list, also in its slower last steps).
 *   - A list whose ends are joined (the app list on 1.0.7.22) also asks tkf_end_held: a turn that came to the end fast stays there,
 *     at every setting; a slow turn, a new turn and a step of the phone remote go on at the other end.
 *   - Level TKF_OFF, a short list and a NULL state give exactly the old behaviour.
 *
 * The speed is the counts of about the last TKF_WINDOW_MS ms, kept as a leaking sum, so it needs the time of each event and nothing
 * else. 160 counts in 64 ms are 2500 counts a second, a little over one turn a second (a turn is about 2000 counts by the estimate in tokens.json). The
 * thresholds are a first guess; the owner's glasses decide. */
#include <stdbool.h>
#include <stdint.h>
enum {TKF_OFF,TKF_NORMAL,TKF_STRONG,TKF_LEVELS};   /* the setting: off, at most 2 items for 1, at most 3 for 1 */
#define TKF_LEVEL_DEFAULT TKF_NORMAL
#define TKF_LONG 8              /* a list with fewer stops is never accelerated */
#define TKF_EXACT 4             /* counts: the items a turn moves at stock's own rate before anything is added */
#define TKF_NOISE 8             /* |delta| up to this is touch jitter, as in wheel_input.h and menu_wheel.h */
#define TKF_PAUSE_MS 99u        /* counts: a longer gap ends the turn; a 100 ms timer ends stock's, and ours must not last longer */
#define TKF_STEP_PAUSE_MS 420u  /* steps: a longer gap ends the turn (a step takes 120 ms and 375 counts) */
#define TKF_WINDOW_MS 64        /* a power of two: the leak is a shift */
#define TKF_WINDOW_SHIFT 6
#define TKF_UP2 160             /* speed that starts two for one; it ends under three quarters of that */
#define TKF_UP3 300             /* speed that starts three for one (4700 counts a second) */
#define TKF_SPEED_MAX 4000
#define TKF_COUNT_MAX 4096      /* a larger single delta is no knob turn: passed on as it is */
#define TKF_TILE_COUNTS 588     /* stock 1.0.7.22's app list: 0.0017 tiles a count by default; half of this brings the next item */
#define TKF_STEP_COUNTS 375     /* stock's wheel reader: counts for one step, */
#define TKF_STEP_REST_MS 120u   /* and the time after a step in which it drops counts */
_Static_assert(TKF_WINDOW_MS==1<<TKF_WINDOW_SHIFT,"the leak shifts by the window");
_Static_assert(TKF_COUNT_MAX*TKF_WINDOW_MS<INT32_MAX&&TKF_SPEED_MAX*TKF_WINDOW_MS<INT32_MAX,"no product overflows");

/* Zeroed is "no turn under way". moved: how many items the list moved in this turn, at most TKF_EXACT (counts), or the most items one
 * step of it moved, from the third step on (steps). way: which way the list moved for a positive delta (+1 the index grew, -1 it
 * shrank, 0 not seen yet), learned from the list itself, because stock can reverse the knob. */
typedef struct {uint32_t at;int32_t seen;uint16_t speed;uint8_t gear,steps,moved;int8_t turn,way;bool on;} TKFast;

static inline void tkf_start(TKFast *s,int turn,uint32_t now,int index){
 *s=(TKFast){.at=now,.seen=index,.gear=1,.steps=1,.turn=(int8_t)turn,.on=true};
}
/* The end of a turn: a press, or the list went away. */
static inline void tkf_stop(TKFast *s){if(s)s->on=false;}
/* The counts of about the last TKF_WINDOW_MS ms after an event of `size` counts, `gap` ms after the one before. */
static inline int tkf_speed(int speed,int size,uint32_t gap){
 return gap>=TKF_WINDOW_MS?size*TKF_WINDOW_MS/(int)gap:speed-(speed*(int)gap>>TKF_WINDOW_SHIFT)+size;
}
/* The gear rises by at most one per event and falls at once. */
static inline void tkf_gear(TKFast *s,int speed,unsigned level){
 s->speed=(uint16_t)(speed>TKF_SPEED_MAX?TKF_SPEED_MAX:speed);
 unsigned want=s->speed>=(s->gear>2?TKF_UP3*3/4:TKF_UP3)?3u:s->speed>=(s->gear>1?TKF_UP2*3/4:TKF_UP2)?2u:1u;
 if(want>level+1u)want=level+1u;
 s->gear=(uint8_t)(want>s->gear?s->gear+1u:want);
}
/* One event of raw counts over a list: index the item in focus before it, count the items, level the setting. Returns the extra
 * counts (0 while the turn is slow or new), never so many that the list would pass its last item. */
static inline int32_t tkf_counts(TKFast *s,int32_t delta,uint32_t now,unsigned level,int index,int count){
 if(!s)return 0;
 if(!level||level>=TKF_LEVELS||count<TKF_LONG||index<0||index>=count||delta>TKF_COUNT_MAX||delta<-TKF_COUNT_MAX){s->on=false;return 0;}
 const int size=delta<0?-delta:delta,turn=delta<0?-1:1;
 if(size<=TKF_NOISE)return 0;
 const uint32_t gap=now-s->at;
 if(!s->on||turn!=s->turn||gap>TKF_PAUSE_MS){tkf_start(s,turn,now,index);return 0;}
 s->at=now;
 if(index!=s->seen){
  const int far=index>s->seen?index-s->seen:s->seen-index;
  s->way=(int8_t)((index>s->seen)==(turn>0)?1:-1);s->moved=(uint8_t)(far<TKF_EXACT-s->moved?s->moved+far:TKF_EXACT);s->seen=index;
 }
 tkf_gear(s,tkf_speed(s->speed,size,gap),level);
 if(s->moved<TKF_EXACT||s->gear<2)return 0;
 int left=turn==s->way?count-1-index:index;               /* items to the end the turn goes to */
 if(left>TKF_COUNT_MAX)left=TKF_COUNT_MAX;                /* a list longer than any real one: no overflow below */
 const int room=left*TKF_TILE_COUNTS-TKF_TILE_COUNTS/2-size;   /* the focus can be half an item ahead of its index */
 if(room<=0)return 0;
 const int more=(s->gear-1)*size;
 return turn*(more<room?more:room);
}
/* One ready-made step over a list with `stops` positions: how many items it moves. */
static inline unsigned tkf_steps(TKFast *s,bool forward,uint32_t now,unsigned level,unsigned stops){
 if(!s)return 1;
 if(!level||level>=TKF_LEVELS||stops<TKF_LONG){s->on=false;return 1;}
 const int turn=forward?1:-1;const uint32_t gap=now-s->at;
 if(!s->on||turn!=s->turn||gap>TKF_STEP_PAUSE_MS){tkf_start(s,turn,now,0);return 1;}
 s->at=now;
 if(s->steps<3)s->steps++;
 const int moving=gap>TKF_STEP_REST_MS?(int)(gap-TKF_STEP_REST_MS):1;   /* the time the 375 counts took */
 if(s->steps<3)return 1;
 tkf_gear(s,TKF_STEP_COUNTS*TKF_WINDOW_MS/moving,level);
 if(s->gear>s->moved)s->moved=s->gear;
 return s->gear;
}
/* After tkf_steps: true once a step of this turn moved more than one item, until the turn ends. A hand slows down before it stops,
 * so the last steps of a fast turn are single ones; a caller whose list can be left at its end holds these too. */
static inline bool tkf_was_fast(const TKFast *s){return s&&s->on&&s->moved>1;}

/* ---- a list with joined ends (the app list, raw counts) ----
 * A turn of its own beside TKFast, because it must also run with the setting off and TKFast's size is part of the board's block.
 * Zeroed is "no turn under way". moved: the list moved in this turn; fast: the turn was fast at some time. */
typedef struct {uint32_t at;int32_t seen;uint16_t speed;int8_t turn;bool on,moved,fast;} TKFEnd;
static inline void tkf_end_stop(TKFEnd *s){if(s)s->on=false;}
/* One event of raw counts, before the list takes it; index the item in focus. A count of 1 is dropped, as stock drops it. Small counts
 * keep the turn alive, as they keep stock's rest timer from firing, but do not turn it round. A gap over TKF_PAUSE_MS is a rest, unless
 * the event is fast even over that gap: then the screen stood still and the waiting samples came as one sum, in the same turn. */
static inline void tkf_end_turn(TKFEnd *s,int32_t delta,uint32_t now,int index){
 if(!s||(delta>=-1&&delta<=1))return;
 const bool big=delta>TKF_COUNT_MAX||delta<-TKF_COUNT_MAX;
 const int size=big?TKF_COUNT_MAX:delta<0?-delta:delta,turn=delta<0?-1:1;const uint32_t gap=now-s->at;
 const bool rest=gap>TKF_PAUSE_MS&&(uint32_t)size*TKF_WINDOW_MS/gap<TKF_UP2;
 if(!s->on||big||rest||(turn!=s->turn&&size>TKF_NOISE)){*s=(TKFEnd){.at=now,.seen=index,.turn=(int8_t)turn,.on=true};return;}
 s->at=now;
 if(index!=s->seen){s->moved=true;s->seen=index;}
 const int speed=tkf_speed(s->speed,size,gap);s->speed=(uint16_t)(speed>TKF_SPEED_MAX?TKF_SPEED_MAX:speed);
 if(s->speed>=TKF_UP2)s->fast=true;
}
/* The turn brought the list here fast: it stays at the end until a new turn. */
static inline bool tkf_end_held(const TKFEnd *s){return s&&s->on&&s->moved&&s->fast;}
#endif
