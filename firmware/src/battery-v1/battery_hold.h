#ifndef TIO_BATTERY_HOLD_H
#define TIO_BATTERY_HOLD_H
/* The charge hold (TMG19, a measurement build: docs/battery-design.md §7). While a hold is on, the gauge keep-alive
 * (stock writes Status := 0xffdf to each MAX17335 every 500 ms while a source is present) is skipped, so a chip in
 * parallel mode blocks its charge FET 1.4 s later. Nothing here writes to a chip: a hold only removes stock's writes,
 * and every way out gives the next tick back to stock.
 *
 * No stock calls: the caller passes the chip index and the tick. Two threads share one TBHold:
 * - The UI thread (the phone's TBQ: HOLD / RELEASE) writes `end` (a whole aligned word) and, at a start, `budget`, the
 *   counters and `reason`.
 * - The gauge work-queue thread (tbh_skip, once per chip per keep-alive) writes last[], skips[] and spent[], and to end a hold it
 *   stores 0 to `end` (and the reason). It never stores anything else to `end`.
 * Neither takes a lock. Each word is read once per call. A store that races another can only end a hold (the work
 * queue writes 0 after the UI started one) or let one more 500 ms skip happen after a phone RELEASE; it can never make
 * a hold longer than its deadline or start one.
 *
 * Three caps, each enough on its own: the deadline (held only while 0 < end - now <= TBH_CAP_PERIODS periods, so any
 * stale or garbage deadline, from a clock that stepped or a state that outlived a restart, ends the hold instead of
 * keeping it), the per-chip budget (a chip is skipped at most `budget` times, budget <= TBH_CAP_PERIODS, so the cap does
 * not rest on the tick length alone) and the total: a HOLD is refused while one runs, and each chip is skipped at most
 * TBH_CAP_PERIODS times per insertion over all holds (spent[], reset only when stock starts feeding after a pause), so a
 * phone that resends or chains holds cannot hold a chip for more than 10 minutes of keep-alives per plug-in.
 *
 * Where it lives: the module has no .data or .bss (link.ld asserts both empty). The TBHold is a field of the PIN lock's
 * heap state (LockCtl, lock-v1/lock_native.c), allocated and memset to 0 by lock_boot once per AP boot and reached from
 * any thread through the lock's interceptor-list anchor; stock's RAM and heap start afresh on every boot, so a new boot
 * has a new, zeroed TBHold. Even so, nothing relies on that alone: a deadline or last-call tick left from an earlier run
 * fails the self-bounding tests above at the first keep-alive and ends the hold (battery_hold_test.c, stale state). */
#include "battery_codec.h"
typedef struct {
 volatile uint32_t end;        /* deadline, low 32 bits of the 100 us tick; 0 = no hold */
 volatile uint32_t last[2];    /* tick of the chip's previous keep-alive call; 0 = none seen */
 volatile uint32_t skips[2];   /* keep-alive calls skipped since the hold started */
 volatile uint32_t spent[2];   /* keep-alive calls skipped since this insertion began, over all holds (work queue only) */
 volatile uint32_t budget;     /* most skips per chip for this hold (its periods); written by the UI thread before `end` */
 volatile uint8_t reason;      /* TBH_END_*: why the last hold ended */
} TBHold;
/* Work-queue thread, once per keep-alive call. chip 0 left, 1 right, anything else a record that is neither (ends the
 * hold). now: the 64-bit tick (0 = no clock: ends the hold). True: skip this keep-alive. */
bool tbh_skip(TBHold *h,int chip,uint64_t now);
/* UI thread. Starts a hold of `periods` (1..TBH_CAP_PERIODS) from now. 0: started. -1: bad arguments or no clock.
 * -2: a hold is already running (it is not extended or replaced: RELEASE first), or a chip has used this insertion's
 * TBH_CAP_PERIODS skips. Nothing changes unless 0. */
int tbh_start(TBHold *h,unsigned periods,uint64_t now);
/* True while a hold runs at `now` (the same self-bounding test the keep-alive uses). */
bool tbh_active(const TBHold *h,uint64_t now);
/* Any thread: ends a running hold with this reason; no change when none is running. */
void tbh_end(TBHold *h,uint8_t reason);
/* Answers one TBQ: HOLD or RELEASE (UI thread). h NULL: the hold state does not exist (BLOCKED). Refused by the gate:
 * any running hold ends (TBH_END_GATE) and the reply is BLOCKED. HOLD while one runs: BLOCKED, the running hold goes
 * on unchanged. A HOLD with bad arguments or no clock: INVALID. */
void tbh_service(const TBQCommand *q,bool allowed,TBHold *h,uint64_t now,TBAReply *r);
#endif
