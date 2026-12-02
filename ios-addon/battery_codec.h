#ifndef TIO_BATTERY_CODEC_H
#define TIO_BATTERY_CODEC_H
/* TBQ: (phone to glasses, record magic TBQ1) and TBA: (reply, magic TBA1) in the 74-byte business-15 carrier
 * (docs/battery-design.md). The battery readout reads a fixed list of MAX17335 registers from one of the two chips and
 * sends the raw 16-bit words; the phone scales them. The charge hold (TMG19, measurement only) skips the glasses' own
 * charge keep-alive for a bounded time; it writes nothing to the chips. Shared byte-identical with the phone
 * (ios-addon/battery_codec.{c,h}).
 *
 * The carrier holds exactly 32 raw bytes, so one reply carries one page of 8 words: 2 chips x 7 pages per readout
 * (TMG20; TMG19 glasses have pages 0..5 and refuse page 6, TMG18 glasses pages 0..3).
 * Command record (32 bytes, little-endian): 0 "TBQ1" | 4 version 1 | 5 op | 6 chip | 7 page | 8 request (its low 16
 * bits nonzero) | 12 periods (u16, HOLD only, else 0) | 14..27 zero | 28 CRC-32 of 0..27.
 *   op 1 READ_PAGE: chip 0 (left) or 1 (right), page 0..6.
 *   op 2 HOLD: chip 0, page 0, periods 1..TBH_CAP_PERIODS (one period = the keep-alive's 500 ms).
 *   op 3 RELEASE: chip 0, page 0.
 *   op 4 LIMIT (TMG20): chip 0, page 0, byte 12 target (0 = off, else TBL_TARGET_MIN..TBL_TARGET_MAX in steps of
 *     TBL_TARGET_STEP, the displayed percent), byte 13 flags (TBL_F_*; FULL_SET and FULL_CLEAR never both; QUERY
 *     alone, with target 0: the status only, nothing changes).
 * Reply record: 0 "TBA1" | 4 version 1 | 5 result | 6 chip | 7 page | 8 request & 0xffff (u16) | 10 valid (bit i: word
 * i is set) | 11 op of a hold reply (2 or 3), 0 for a page | 12..27 eight u16 words | 28 CRC-32 of 0..27. A word that
 * is not set is 0 with its valid bit clear; a reply that is not OK has no valid bit. A hold reply (HOLD or RELEASE)
 * has chip 0, page 0 and, when OK, the six status words of TBH_W_* with valid 0x3f. A LIMIT reply (TMG20) has chip 0,
 * page 0 and, when OK, the eight status words of TBL_W_* with valid 0xff. Result UNSAFE answers only a HOLD (TMG19) or a
 * LIMIT that arms (TMG20): a chip's Config2 (0xab) shows BlockDis, or could not be read, so nothing starts. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
enum {TBQ_OP_READ_PAGE=1,TBQ_OP_HOLD=2,TBQ_OP_RELEASE=3,TBQ_OP_LIMIT=4};
enum {TBA_R_OK=0,TBA_R_BLOCKED,TBA_R_INVALID,TBA_R_UNSAFE,TBA_R_LAST=TBA_R_UNSAFE};
enum {TBA_CHIPS=2,TBA_PAGES=7,TBA_WORDS=8};
#define TBA_NONE 0xffffu   /* an empty slot: never read */
/* The charge hold. Times are in keep-alive periods: stock's worker re-queues itself every 0x1388 ticks of 100 us. */
#define TBH_PERIOD_TICKS 0x1388u   /* 500 ms */
#define TBH_CAP_PERIODS 1200u      /* 10 min: the longest hold, whatever the phone asks */
#define TBH_GAP_PERIODS 3u         /* a chip not fed for longer than this (1.5 s) was unplugged: the hold ends */
enum {TBH_W_ACTIVE,TBH_W_LEFT_PERIODS,TBH_W_SKIPS_LEFT,TBH_W_SKIPS_RIGHT,TBH_W_REASON,TBH_W_CAP,TBH_WORDS};
#define TBH_VALID ((uint8_t)((1u<<TBH_WORDS)-1u))
/* Why the last hold ended (TBH_W_REASON). */
enum {TBH_END_NONE=0,TBH_END_TIMEOUT,TBH_END_UNPLUG,TBH_END_PHONE,TBH_END_CLOCK,TBH_END_RECORD,TBH_END_GATE,TBH_END_TOTAL,TBH_END_LAST=TBH_END_TOTAL};
/* The charge limit (TMG20; docs/battery-design.md section 9). The target is the displayed level the glasses stop
 * charging at: 0 (off) or 60..95 in steps of 5. The phone's "100 %" is off. Never above 95, so a limit always stops
 * below stock's full charge. */
#define TBL_TARGET_MIN 60u
#define TBL_TARGET_MAX 95u
#define TBL_TARGET_STEP 5u
bool tbl_target_valid(unsigned target);   /* 0, or TBL_TARGET_MIN..TBL_TARGET_MAX in steps of TBL_TARGET_STEP */
/* Command flags: TBL_F_REPORT tell the charger (case or clip) "100" in the status reply while both sides are held;
 * TBL_F_FULL_SET asks for one full charge (this insertion, or the next one when unplugged); TBL_F_FULL_CLEAR cancels
 * that request; TBL_F_QUERY (alone, target 0) asks for the status words and changes nothing. */
enum {TBL_F_REPORT=1,TBL_F_FULL_SET=2,TBL_F_FULL_CLEAR=4,TBL_F_QUERY=8,TBL_F_ALL=15};
/* Reply words. FLAGS: bit 0 the report is on, bit 1 a full charge is asked for or under way. HELD: bit 0 left held,
 * bit 1 right held (each only while that chip is being fed), bit 2 a status request now would be answered 100; bits
 * 8..15 the seconds since the charger last asked for the status (TBL_ASKED_NEVER: not since the glasses started;
 * TBL_ASKED_LONG: that long or longer). LEVEL_*: the chip's raw RepSOC (1/256 %) as the limit last read it,
 * TBL_LEVEL_NONE before a read. WHY_*: TBL_WHY_* for that side. SOURCE: bits 0..1 TBL_SOURCE_* while a chip is being fed
 * (else NONE); bits 8..15 the level byte last answered to a status request, TBL_ANSWER_NONE before the first. */
enum {TBL_W_TARGET,TBL_W_FLAGS,TBL_W_HELD,TBL_W_LEVEL_LEFT,TBL_W_LEVEL_RIGHT,TBL_W_WHY_LEFT,TBL_W_WHY_RIGHT,TBL_W_SOURCE,TBL_WORDS};
#define TBL_VALID ((uint8_t)((1u<<TBL_WORDS)-1u))
#define TBL_LEVEL_NONE 0xffffu
#define TBL_LEVEL_MAX 0x6400u   /* 100 % in RepSOC's 1/256 % */
#define TBL_ASKED_NEVER 0xffu
#define TBL_ASKED_LONG 0xfeu
#define TBL_ANSWER_NONE 0xffu
enum {TBL_WHY_OFF=0,       /* no target */
      TBL_WHY_CHARGING,    /* below the target (or fell below resume): stock charges */
      TBL_WHY_HELD,        /* at or above the target: the keep-alive is skipped */
      TBL_WHY_FULL_ONCE,   /* a full charge was asked for */
      TBL_WHY_NO_LEVEL,    /* the level could not be read, or read out of range */
      TBL_WHY_LOW_VCELL,   /* the cell voltage is under the floor: no hold until the next insertion */
      TBL_WHY_UNSAFE,      /* Config2 BlockDis set or not read: no hold until the next insertion */
      TBL_WHY_NO_SOURCE,   /* the chip is not being fed (unplugged) */
      TBL_WHY_LAST=TBL_WHY_NO_SOURCE};
/* Stock's charger type (R8): USB until the first link frame, BOX once the case or the TypeC clip has spoken. It tells
 * no case from clip, so the limit never acts on it; it is reported for the device check only. */
enum {TBL_SOURCE_NONE=0,TBL_SOURCE_USB=1,TBL_SOURCE_BOX=2};
/* The registers, by page and slot (MAX17335 datasheet register numbers; 0x1xx registers sit at the chip's second
 * address, which the stock read primitive selects itself). The only list of registers the glasses ever read. */
extern const uint16_t tba_regs[TBA_PAGES][TBA_WORDS];
typedef struct {uint32_t request;uint16_t periods;uint8_t op,chip,page,target,flags;} TBQCommand;   /* target, flags: LIMIT only */
typedef struct {uint16_t request,words[TBA_WORDS];uint8_t result,chip,page,valid,op;} TBAReply;   /* op: 0 for a page */
uint32_t tba_crc(const uint8_t *,size_t);
uint8_t tba_slots(unsigned page);   /* bit i set: slot i of the page names a register */
void tbq_encode(uint8_t *,const TBQCommand *);
bool tbq_decode(const uint8_t *,size_t,TBQCommand *);
void tba_encode(uint8_t *,const TBAReply *);
bool tba_decode(const uint8_t *,size_t,TBAReply *);
size_t tba_carrier(uint8_t *,const uint8_t *,bool reply);
bool tba_uncarrier(const uint8_t *,size_t,uint8_t *,bool reply);
#endif
