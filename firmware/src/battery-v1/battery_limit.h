#ifndef TIO_BATTERY_LIMIT_H
#define TIO_BATTERY_LIMIT_H
/* The automatic charge limit (TMG20; docs/battery-design.md section 9, decomp batt/CHARGE-LIMIT-PROPOSAL.md). Built on
 * the TMG19 charge hold: when a chip's level reaches the target, its keep-alive is skipped, so the chip blocks its own
 * charge FET 1.4 s later, exactly as in a manual hold. Nothing here writes to a chip; the limit only removes stock's
 * keep-alive writes, and every way out gives the next keep-alive back to stock.
 *
 * Per chip, every keep-alive call (gauge work-queue thread, tbl_keepalive). A gap of more than TBH_GAP_PERIODS since the
 * chip's previous call (an unplug, or the work queue stalled that long) is a new insertion: it clears the held state and
 * ends a full charge that this insertion started.
 * - Off (target 0 or not valid) or a full charge asked for: not held. The charger type (USB, or BOX for the case and
 *   the TypeC clip alike, decomp batt CHARGE-LIMIT-RE-ANSWERS.md R8) is recorded and never decides anything.
 * - Config2, the level (RepSOC) and VCell are read together, at most every TBL_READ_PERIODS calls (5 s; at once at an
 *   insertion). Config2 BlockDis set: not held until the next insertion. A failed read, a level above 100 % or one older
 *   than TBL_STALE_PERIODS: not held. After a failed read no read is made for TBL_RETRY_PERIODS worth of ticks (30 s),
 *   and that back-off survives a new insertion, so the pause the failed read itself causes cannot cut it short. Reads go
 *   through the stock read primitive on the gauge work queue, before that call's keep-alive (decomp batt
 *   CHARGE-LIMIT-RE-ANSWERS.md R1: no lock or bus semaphore held there), and the last-call tick of each chip fed within
 *   the gap is moved to when they ended (TMG24 N2: the other chip's too, which waits behind the read on the same work
 *   queue), so a slow read does not count as a gap in feeding on either chip.
 * - VCell under the floor at the last read: a held side is released and a side at the stop threshold does not start a
 *   hold, until a read shows VCell at or above the floor again (a gauge reporting a high level for a low cell). After a
 *   release by the floor (TMG24 N1), that side starts no new hold in this insertion until a read shows VCell at the floor
 *   + 100 mV or more, so a cell that rests under the floor once held does not alternate held / low_vcell at each read.
 *   It never turns the limit off for the rest of an insertion: plugged in low, a side charges to the target and is held
 *   there.
 * - Otherwise held while the level is at or above the stop threshold, and, once held, until it falls below the resume
 *   threshold (5 displayed points lower). A new insertion clears the held state and judges against the stop threshold
 *   again.
 * The thresholds come from stock's displayed level, 1 + 99 x avg / 0x5f00 (decomp CHARGE-LIMIT-SURVEY.md 2.7): the stop
 * threshold of target T is the lowest raw RepSOC the glasses show as T.
 *
 * The limit is in RAM only (TBLimit inside TBHold, zeroed at every boot): after a restart it is off until the phone
 * arms it again. There is no time cap; the level is re-read from the chip all the time instead.
 *
 * The report: tbl_report gives the level byte of the charger's status reply (the opcode-1 Batt Report, R5): 100 while
 * both chips are held by the limit (and the report is on, no full charge asked for, each held flag confirmed by a
 * keep-alive within TBH_GAP_PERIODS), else the real level. It records when it was asked and what it answered, so the
 * phone can show whether the source asks at all. Stock's case stops feeding when the glasses say 100 with the lid closed
 * and the case on battery. */
#include "battery_hold.h"
#include "battery_service.h"
#define TBL_READ_PERIODS 10u       /* a level read every 10 keep-alives (5 s) per chip */
#define TBL_STALE_PERIODS 20u      /* a level older than 10 s is no level */
#define TBL_RETRY_PERIODS 60u      /* after a failed read, the next one 30 s of ticks later: a failing bus (about 1 s per
                                      failed read, decomp batt CHARGE-LIMIT-RE-ANSWERS.md R1 2e) stalls the gauge work
                                      queue at most once per 30 s per chip (battery_limit_test.c: 1.0 s and 1.2 s reads) */
#define TBL_VCELL_FLOOR_RAW 49280u /* 3850 mV in VCell's 78.125 uV */
#define TBL_VCELL_HYST_RAW 1280u   /* TMG24 N1: 100 mV in VCell's 78.125 uV, the floor's hysteresis after a floor release */
#define TBL_REG_REPSOC 0x006u
#define TBL_REG_VCELL 0x01au
/* Raw RepSOC thresholds of a valid nonzero target. stop: the glasses show the target from here up; resume: they show
 * target - 5 from here up, and a held chip below it charges again. */
uint16_t tbl_stop_raw(unsigned target);
uint16_t tbl_resume_raw(unsigned target);
/* Work-queue thread, once per keep-alive call: the TMG19 manual hold and then the limit. source: TBL_SOURCE_* as stock
 * knows it now; read: the stock read path (only ever reads); clock: the tick again after reads (NULL: not moved). True:
 * skip this keep-alive. */
bool tbl_keepalive(TBHold *h,int chip,uint64_t now,unsigned source,TBARead read,void *ctx,uint64_t (*clock)(void));
/* The limit's own decision for one chip (tbl_keepalive calls it after the manual hold's step). */
bool tbl_step(TBHold *h,int chip,uint64_t now,bool fresh,unsigned source,TBARead read,void *ctx);
/* The level byte for the charger's status reply (any thread; reads only). real: the displayed level stock would send. */
uint8_t tbl_report_level(const TBHold *h,uint64_t now,uint8_t real);
/* The charger link's RX thread, once per status reply: tbl_report_level, and records the time and the byte answered
 * (report_at, report_byte: its own two words). h NULL: real, nothing recorded. */
uint8_t tbl_report(TBHold *h,uint64_t now,uint8_t real);
/* Any thread: turns the limit off (target 0). */
void tbl_disarm(TBHold *h);
/* Answers one TBQ: LIMIT (UI thread). h NULL: BLOCKED. Refused by the gate: the limit is turned off and the reply is
 * BLOCKED. QUERY: the status only. A target other than 0 when `safe` is false (a chip's Config2 shows BlockDis or was not
 * read): UNSAFE, nothing changes. Otherwise the target and the report flag are set, a full charge is asked for or
 * cancelled, and the reply carries the TBL_W_* status. */
void tbl_service(const TBQCommand *q,bool allowed,bool safe,TBHold *h,uint64_t now,TBAReply *r);
#endif
