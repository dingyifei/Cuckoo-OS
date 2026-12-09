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
 * TBH_CAP_PERIODS times per uninterrupted run of keep-alives over all holds (spent[], reset when the hook sees no
 * keep-alive for that chip for more than TBH_GAP_PERIODS: a plug-out, but also a stalled work queue, a displaced lock
 * anchor or a tick that reads 0), so a phone that resends or chains holds cannot hold a chip for more than 10 minutes
 * of keep-alives without stock feeding it in between. Any such reset also ends a running hold (the call is fresh).
 * A start sets the deadline at most TBH_CAP_PERIODS - 1 periods ahead (the budget stays `periods`), so the work queue,
 * which reads its tick before it loads `end`, never sees a just-started deadline beyond the cap.
 *
 * One more refusal, before any start: a HOLD needs both chips' Config2 (0xab) read and BlockDis (bit 0) clear. With
 * BlockDis set the keep-alive also governs the discharge block, so skipping it could touch a protection; the glasses
 * then answer UNSAFE and nothing starts (battery_native.c reads the two words, tbh_config2_safe decides).
 *
 * Where it lives: the module has no .data or .bss (link.ld asserts both empty). The TBHold is a field of the PIN lock's
 * heap state (LockCtl, lock-v1/lock_native.c), allocated and memset to 0 by lock_boot once per AP boot and reached from
 * any thread through the lock's interceptor-list anchor; stock's RAM and heap start afresh on every boot, so a new boot
 * has a new, zeroed TBHold. Even so, nothing relies on that alone: a deadline or last-call tick left from an earlier run
 * fails the self-bounding tests above at the first keep-alive and ends the hold (battery_hold_test.c, stale state). */
#include "battery_codec.h"
/* The charge limit's state (TMG20, battery_limit.h), kept inside the TBHold so it shares its home and its zeroing at
 * every boot. The UI thread writes target, report_on and fo_req (whole aligned words); the charger link's RX thread
 * writes report_at and report_byte (tbl_report); every other field belongs to the work-queue thread (battery_limit.c
 * tbl_step), which only reads the UI's three. Each field has one writer; readers take whole aligned words. */
typedef struct {
 volatile uint32_t target;       /* UI: 0 (off) or a valid displayed target; anything else is read as off */
 volatile uint32_t report_on;    /* UI: nonzero = answer 100 to the charger's status request while both sides are held */
 volatile uint32_t fo_req;       /* UI: changes at every full-charge request (odd) or cancel (even); 0 = none ever */
 volatile uint32_t fo_seen[2];   /* the fo_req value each chip last took up */
 volatile uint32_t level_at[2];  /* tick of the chip's last good level read */
 volatile uint32_t next_read[2]; /* tick the next level read is due; 0 = at once (an insertion) */
 volatile uint16_t level[2];     /* raw RepSOC (1/256 %) of that read */
 volatile uint16_t vcell[2];     /* raw VCell (78.125 uV) of that read */
 volatile uint8_t level_ok[2];   /* the last read succeeded and was in range */
 volatile uint8_t held[2];       /* this chip's keep-alive is skipped by the limit */
 volatile uint8_t why[2];        /* TBL_WHY_* of the last decision */
 volatile uint32_t retry_at[2];  /* tick before which no read is made after a failed one; 0 = none. Kept across a
                                    new insertion, so a failed read's own stall cannot undo its back-off */
 volatile uint32_t reads;        /* reads made, all chips (wraps); tbl_keepalive compares it around a step */
 volatile uint8_t sticky[2];     /* TBL_WHY_UNSAFE (Config2 BlockDis seen) until the next insertion; 0 = none */
 volatile uint8_t fo_active[2];  /* a full charge is in force for this chip */
 volatile uint8_t fo_ran[2];     /* ... and this insertion has started with it in force */
 volatile uint8_t source;        /* TBL_SOURCE_* as the work queue last saw it */
 volatile uint8_t floor_wait[2]; /* TMG24 N1: the VCell floor released this chip's hold in this insertion; no new hold until a
                                    read shows VCell at the floor + TBL_VCELL_HYST_RAW, or the next insertion */
 volatile uint32_t report_at;    /* RX thread: tick of the last status request answered; 0 = none since boot */
 volatile uint32_t report_byte;  /* RX thread: the level byte answered then */
} TBLimit;
typedef struct {
 volatile uint32_t end;        /* deadline, low 32 bits of the 100 us tick; 0 = no hold */
 volatile uint32_t last[2];    /* tick of the chip's previous keep-alive call; 0 = none seen */
 volatile uint32_t skips[2];   /* keep-alive calls skipped since the hold started */
 volatile uint32_t spent[2];   /* keep-alive calls skipped in this run of keep-alives, over all holds (work queue only) */
 volatile uint32_t budget;     /* most skips per chip for this hold (its periods); written by the UI thread before `end` */
 volatile uint8_t reason;      /* TBH_END_*: why the last hold ended */
 TBLimit limit;                /* TMG20 charge limit */
} TBHold;
/* Work-queue thread, once per keep-alive call. chip 0 left, 1 right, anything else a record that is neither (ends the
 * hold). now: the 64-bit tick (0 = no clock: ends the hold). True: skip this keep-alive. */
bool tbh_skip(TBHold *h,int chip,uint64_t now);
/* The same, also telling whether this call starts a new run of keep-alives for the chip (no call for more than
 * TBH_GAP_PERIODS before it: an insertion, or a stalled queue). *fresh is true for an unknown record and a 0 clock. */
bool tbh_step(TBHold *h,int chip,uint64_t now,bool *fresh);
/* UI thread. Starts a hold of `periods` (1..TBH_CAP_PERIODS) from now. 0: started. -1: bad arguments or no clock.
 * -2: a hold is already running (it is not extended or replaced: RELEASE first), or a chip has used this run's
 * TBH_CAP_PERIODS skips. Nothing changes unless 0. */
int tbh_start(TBHold *h,unsigned periods,uint64_t now);
/* True while a hold runs at `now` (the same self-bounding test the keep-alive uses). */
bool tbh_active(const TBHold *h,uint64_t now);
/* Any thread: ends a running hold with this reason; no change when none is running. */
void tbh_end(TBHold *h,uint8_t reason);
#define TBH_CONFIG2 0xabu          /* MAX17335 Config2 */
#define TBH_BLOCKDIS_BIT 0u        /* Config2.BlockDis */
/* One chip's Config2 read: rc is the read's return (0 = read), v the word. True only when it was read and BlockDis is 0. */
bool tbh_config2_safe(int rc,uint16_t v);
/* Answers one TBQ: HOLD or RELEASE (UI thread). h NULL: the hold state does not exist (BLOCKED). Refused by the gate:
 * any running hold ends (TBH_END_GATE) and the reply is BLOCKED. A HOLD when `safe` is false (a chip's Config2 shows
 * BlockDis or was not read): UNSAFE, nothing changes. HOLD while one runs: BLOCKED, the running hold goes on unchanged.
 * A HOLD with bad arguments or no clock: INVALID. `safe` is ignored for RELEASE. */
void tbh_service(const TBQCommand *q,bool allowed,bool safe,TBHold *h,uint64_t now,TBAReply *r);
#endif
