#ifndef TIO_DUMP_CODEC_H
#define TIO_DUMP_CODEC_H
/* The flash dump's records and its fixed region table (docs/flash-dump-design.md). TDQ: (phone to glasses, record magic
 * TDQ1) and TDR: (reply, magic TDR1) travel in the 74-byte business-15 carrier the lock, battery and music families use.
 * The data itself does not: one segment goes out as one stock "file share" file on business 0x11 (dump_core.h). Shared
 * byte-identical with the phone (ios-addon/dump_codec.{c,h}).
 *
 * Command record (32 bytes, little-endian): 0 "TDQ1" | 4 version 1 | 5 op | 6 region | 7 flags | 8 session | 12 sequence
 * (nonzero) | 16 offset | 20 length | 24..27 zero | 28 CRC-32 of 0..27.
 *   HELLO: session 0; region, flags, offset and length 0. Starts a session; the reply carries its id.
 *   REGION: region is a table index; the rest 0. The reply carries the table row, so the phone can compare its own copy.
 *   SEGMENT: dd's skip (offset) and count (length) in bytes inside one region. Never an address.
 *   CANCEL: region, flags, offset and length 0. Ends the session and any open segment.
 * Reply record: 0 "TDR1" | 4 version 1 | 5 result | 6 op | 7 region | 8 session | 12 sequence | 16 a | 20 b | 24 c | 28
 * CRC-32 of 0..27. HELLO: a = region count, b = the longest segment, c = 0. REGION: a = bytes, b = alignment, c = flags.
 * SEGMENT: a = offset, b = length (accepted: the file follows). END, sent unasked when a segment ended for a reason of
 * the glasses' own: a = offset, b = length. A refused reply carries zeros. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
enum {TDD_OP_HELLO=1,TDD_OP_REGION,TDD_OP_SEGMENT,TDD_OP_CANCEL,TDD_OP_END};
enum {TDD_R_OK=0,
      TDD_R_INVALID,      /* a malformed command */
      TDD_R_BLOCKED,      /* not paired or not connected, or an update is running */
      TDD_R_LOCKED,       /* the PIN lock is not open */
      TDD_R_EARLY,        /* too soon after the glasses started */
      TDD_R_BATTERY,      /* low battery and no charger */
      TDD_R_HOT,          /* a battery is too warm */
      TDD_R_SESSION,      /* not the open session */
      TDD_R_SEQUENCE,     /* not above the last sequence */
      TDD_R_RANGE,        /* no such region, or the range is misaligned, empty, too long or outside it */
      TDD_R_CONFIRM,      /* a region with personal data without the confirm flag */
      TDD_R_BUSY,         /* a segment of this dump is open */
      TDD_R_STOCK_BUSY,   /* stock's own file sender is busy */
      TDD_R_MEMORY,
      TDD_R_STORAGE,      /* the flash is not the one this table was made for */
      TDD_R_TIMEOUT,      /* the phone stopped asking */
      TDD_R_CANCELLED,
      TDD_R_SEND,         /* the offer or a chunk could not be sent */
      TDD_R_NO_TEMP,      /* a battery's temperature cannot be read: refused as well, under its own name */
      TDD_R_LAST=TDD_R_NO_TEMP};
#define TDD_F_CONFIRM 1u          /* command flag: the owner confirmed a region with personal data */
#define TDD_SEGMENT_MAX 0x200000u /* 2 MiB */
#define TDD_CHUNK_MAX 40960u      /* what the stock iOS receiver asks for; a longer request is cut */
#define TDD_INVENTORY_MAX 65536u
/* Region kinds: how the glasses read it. */
enum {TDD_K_INVENTORY=0,TDD_K_NAND_LOGICAL,TDD_K_NAND_PHYSICAL,TDD_K_NOR};
#define TDD_RF_PRIVATE 1u         /* personal data or keys: needs TDD_F_CONFIRM */
#define TDD_RF_EXTRA 2u           /* not part of the standard set (the phone offers it separately) */
#define TDD_PAGE 2048u            /* NAND page */
#define TDD_BLOCK_PAGES 64u
#define TDD_NAND_BLOCKS 1024u
#define TDD_NAND_BYTES 0x8000000u
#define TDD_NOR_BYTES 0x1000000u
enum {TDD_REGION_INVENTORY=0,TDD_REGION_NAND_MAP,TDD_REGION_FONT,TDD_REGION_RESOURCE_A,TDD_REGION_RESOURCE_B,TDD_REGION_DATA,
      TDD_REGION_OTA,TDD_REGION_NOR,TDD_REGION_SPARE,TDD_REGION_NAND,TDD_REGIONS};
/* first: the first NAND block; 0 for the NOR and the inventory. bytes: the region's size (the inventory's limit). */
typedef struct {uint32_t bytes,align;uint16_t first;uint8_t kind,flags;} TDDRegion;
extern const TDDRegion tdd_regions[TDD_REGIONS];
typedef struct {uint32_t session,sequence,offset,length;uint8_t op,region,flags;} TDDCommand;
typedef struct {uint32_t session,sequence,a,b,c;uint8_t result,op,region;} TDDReply;
/* The one range rule, the same on both sides: OK, RANGE or CONFIRM. The inventory is asked for whole: offset 0, length
 * TDD_INVENTORY_MAX; the file it comes as is as long as the text. */
unsigned tdd_range(unsigned region,uint32_t offset,uint32_t length,unsigned flags);
void tdq_encode(uint8_t *,const TDDCommand *);
bool tdq_decode(const uint8_t *,size_t,TDDCommand *);
void tdr_encode(uint8_t *,const TDDReply *);
bool tdr_decode(const uint8_t *,size_t,TDDReply *);
size_t tdd_carrier(uint8_t *,const uint8_t *,bool reply);
bool tdd_uncarrier(const uint8_t *,size_t,uint8_t *,bool reply);
#endif
