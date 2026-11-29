#ifndef TIO_BATTERY_CODEC_H
#define TIO_BATTERY_CODEC_H
/* TBQ: (phone to glasses, record magic TBQ1) and TBA: (reply, magic TBA1) in the 74-byte business-15 carrier
 * (docs/battery-design.md). The battery readout reads a fixed list of MAX17335 registers from one of the two chips and
 * sends the raw 16-bit words; the phone scales them. The charge hold (TMG19, measurement only) skips the glasses' own
 * charge keep-alive for a bounded time; it writes nothing to the chips. Shared byte-identical with the phone
 * (ios-addon/battery_codec.{c,h}).
 *
 * The carrier holds exactly 32 raw bytes, so one reply carries one page of 8 words: 2 chips x 6 pages per readout.
 * Command record (32 bytes, little-endian): 0 "TBQ1" | 4 version 1 | 5 op | 6 chip | 7 page | 8 request (its low 16
 * bits nonzero) | 12 periods (u16, HOLD only, else 0) | 14..27 zero | 28 CRC-32 of 0..27.
 *   op 1 READ_PAGE: chip 0 (left) or 1 (right), page 0..5.
 *   op 2 HOLD: chip 0, page 0, periods 1..TBH_CAP_PERIODS (one period = the keep-alive's 500 ms).
 *   op 3 RELEASE: chip 0, page 0.
 * Reply record: 0 "TBA1" | 4 version 1 | 5 result | 6 chip | 7 page | 8 request & 0xffff (u16) | 10 valid (bit i: word
 * i is set) | 11 op of a hold reply (2 or 3), 0 for a page | 12..27 eight u16 words | 28 CRC-32 of 0..27. A word that
 * is not set is 0 with its valid bit clear; a reply that is not OK has no valid bit. A hold reply (HOLD or RELEASE)
 * has chip 0, page 0 and, when OK, the six status words of TBH_W_* with valid 0x3f. Result UNSAFE (TMG19) answers only
 * a HOLD: a chip's Config2 (0xab) shows BlockDis, or could not be read, so no hold starts. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
enum {TBQ_OP_READ_PAGE=1,TBQ_OP_HOLD=2,TBQ_OP_RELEASE=3};
enum {TBA_R_OK=0,TBA_R_BLOCKED,TBA_R_INVALID,TBA_R_UNSAFE,TBA_R_LAST=TBA_R_UNSAFE};
enum {TBA_CHIPS=2,TBA_PAGES=6,TBA_WORDS=8};
#define TBA_NONE 0xffffu   /* an empty slot: never read */
/* The charge hold. Times are in keep-alive periods: stock's worker re-queues itself every 0x1388 ticks of 100 us. */
#define TBH_PERIOD_TICKS 0x1388u   /* 500 ms */
#define TBH_CAP_PERIODS 1200u      /* 10 min: the longest hold, whatever the phone asks */
#define TBH_GAP_PERIODS 3u         /* a chip not fed for longer than this (1.5 s) was unplugged: the hold ends */
enum {TBH_W_ACTIVE,TBH_W_LEFT_PERIODS,TBH_W_SKIPS_LEFT,TBH_W_SKIPS_RIGHT,TBH_W_REASON,TBH_W_CAP,TBH_WORDS};
#define TBH_VALID ((uint8_t)((1u<<TBH_WORDS)-1u))
/* Why the last hold ended (TBH_W_REASON). */
enum {TBH_END_NONE=0,TBH_END_TIMEOUT,TBH_END_UNPLUG,TBH_END_PHONE,TBH_END_CLOCK,TBH_END_RECORD,TBH_END_GATE,TBH_END_TOTAL,TBH_END_LAST=TBH_END_TOTAL};
/* The registers, by page and slot (MAX17335 datasheet register numbers; 0x1xx registers sit at the chip's second
 * address, which the stock read primitive selects itself). The only list of registers the glasses ever read. */
extern const uint16_t tba_regs[TBA_PAGES][TBA_WORDS];
typedef struct {uint32_t request;uint16_t periods;uint8_t op,chip,page;} TBQCommand;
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
