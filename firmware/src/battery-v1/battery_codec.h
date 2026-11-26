#ifndef TIO_BATTERY_CODEC_H
#define TIO_BATTERY_CODEC_H
/* TBQ: (phone to glasses, record magic TBQ1) and TBA: (reply, magic TBA1) in the 74-byte business-15 carrier
 * (docs/battery-design.md). Read-only battery readout: the glasses read a fixed list of MAX17335 registers from one of
 * the two chips and send the raw 16-bit words; the phone scales them. Shared byte-identical with the phone
 * (ios-addon/battery_codec.{c,h}).
 *
 * The carrier holds exactly 32 raw bytes, so one reply carries one page of 8 words: 2 chips x 4 pages per readout.
 * Command record (32 bytes, little-endian): 0 "TBQ1" | 4 version 1 | 5 op (1 READ_PAGE) | 6 chip (0 left, 1 right) |
 * 7 page (0..3) | 8 request (its low 16 bits nonzero) | 12..27 zero | 28 CRC-32 of 0..27.
 * Reply record: 0 "TBA1" | 4 version 1 | 5 result | 6 chip | 7 page | 8 request & 0xffff (u16) | 10 valid (bit i: word
 * i was read) | 11 zero | 12..27 eight u16 words | 28 CRC-32 of 0..27. A word that was not read is 0 with its valid bit
 * clear; a reply that is not OK has no valid bit. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
enum {TBQ_OP_READ_PAGE=1};
enum {TBA_R_OK=0,TBA_R_BLOCKED,TBA_R_INVALID,TBA_R_LAST=TBA_R_INVALID};
enum {TBA_CHIPS=2,TBA_PAGES=4,TBA_WORDS=8};
#define TBA_NONE 0xffffu   /* an empty slot: never read */
/* The registers, by page and slot (MAX17335 datasheet register numbers; 0x1xx registers sit at the chip's second
 * address, which the stock read primitive selects itself). The only list of registers the glasses ever read. */
extern const uint16_t tba_regs[TBA_PAGES][TBA_WORDS];
typedef struct {uint32_t request;uint8_t op,chip,page;} TBQCommand;
typedef struct {uint16_t request,words[TBA_WORDS];uint8_t result,chip,page,valid;} TBAReply;
uint32_t tba_crc(const uint8_t *,size_t);
uint8_t tba_slots(unsigned page);   /* bit i set: slot i of the page names a register */
void tbq_encode(uint8_t *,const TBQCommand *);
bool tbq_decode(const uint8_t *,size_t,TBQCommand *);
void tba_encode(uint8_t *,const TBAReply *);
bool tba_decode(const uint8_t *,size_t,TBAReply *);
size_t tba_carrier(uint8_t *,const uint8_t *,bool reply);
bool tba_uncarrier(const uint8_t *,size_t,uint8_t *,bool reply);
#endif
