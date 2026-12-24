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
 * the glasses' own: a = offset, b = length. A refused reply carries zeros.
 *
 * The screenshot is one more operation and no region: the phone compares the region table with its own and stops the flash
 * copy and the installer check when a row or the count differs. Operations 1 to 5 and the table are as they were before it.
 *   SHOT: session 0; region is the eye (TDD_EYE_LEFT, TDD_EYE_RIGHT); flags, offset and length 0. It needs no HELLO. The
 *   answer comes when the picture is taken, usually within 2 seconds and within 4 at most: OK with a session of its own,
 *   a = the file's length (TDD_SHOT_FILE_BYTES), b = the tries it took, c = 0; or the reason, with zeros. After OK the file follows, and an
 *   END names TDD_SHOT_REGION. CANCEL with the answer's session ends it. The last three results come only with a SHOT or
 *   with such an END, so a phone build that never sends a SHOT never sees them. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
enum {TDD_OP_HELLO=1,TDD_OP_REGION,TDD_OP_SEGMENT,TDD_OP_CANCEL,TDD_OP_END,TDD_OP_SHOT};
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
      TDD_R_SCREEN_OFF,   /* SHOT: the display is dark; what its memory holds is an old picture */
      TDD_R_SCREEN_BUSY,  /* SHOT: the page kept drawing in all tries */
      TDD_R_OFF,          /* SHOT: the boot guard has switched our features off for this start */
      TDD_R_LAST=TDD_R_OFF};
#define TDD_F_CONFIRM 1u          /* command flag: the user confirmed a region with personal data */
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
/* The screenshot's file: a head of 64 bytes, then 220 rows of 270 bytes: 540 pixels of 4 bits, 0 black to 15 brightest, the
 * left one of two in the high half of the byte. Its transfer id and its name have the flash copy's form (dump_proto.h),
 * with TDD_SHOT_REGION, which the table never uses, as the region, offset 0 and TDD_SHOT_FILE_BYTES as the length.
 * Head, little-endian: 0 "TSC1" | 4 version 1 | 5 bits per pixel 4 | 6 head length 64 (16 bits) | 8 width 540 (16) |
 * 10 height 220 (16) | 12 row bytes 270 (16) | 14 eye | 15 selector | 16 eye-buffer flag | 17 shift left | 18 shift right
 * (signed, 1 = 2 pixels to the right) | 19 the panel's row of the first row | 20 tries | 21..23 zero | 24 start tick of
 * the compose (32) | 28 glasses uptime in ms (32) | 32..39 the first 8 characters of the build code | 40..63 zero. */
#define TDD_SHOT_REGION 99u
#define TDD_SHOT_WIDTH 540u
#define TDD_SHOT_HEIGHT 220u
#define TDD_SHOT_ROW 270u
#define TDD_SHOT_HEAD 64u
#define TDD_SHOT_FILE_BYTES (TDD_SHOT_HEAD+TDD_SHOT_ROW*TDD_SHOT_HEIGHT)   /* 59,464 */
#define TDD_SHOT_TRIES 8u
enum {TDD_EYE_LEFT=0,TDD_EYE_RIGHT};
typedef struct {uint32_t compose,uptime;uint8_t eye,selector,eyes,panel_row,tries;int8_t shift_left,shift_right;char build[8];} TDDShotHead;
typedef struct {uint32_t session,sequence,offset,length;uint8_t op,region,flags;} TDDCommand;
typedef struct {uint32_t session,sequence,a,b,c;uint8_t result,op,region;} TDDReply;
/* The one range rule, the same on both sides: OK, RANGE or CONFIRM. The inventory is asked for whole: offset 0, length
 * TDD_INVENTORY_MAX; the file it comes as is as long as the text. */
unsigned tdd_range(unsigned region,uint32_t offset,uint32_t length,unsigned flags);
void tdq_encode(uint8_t *,const TDDCommand *);
bool tdq_decode(const uint8_t *,size_t,TDDCommand *);
void tdr_encode(uint8_t *,const TDDReply *);
bool tdr_decode(const uint8_t *,size_t,TDDReply *);
void tsc_encode(uint8_t *,const TDDShotHead *);              /* TDD_SHOT_HEAD bytes */
bool tsc_decode(const uint8_t *,size_t,TDDShotHead *);       /* the whole file and its length; false: not a screenshot of this form */
size_t tdd_carrier(uint8_t *,const uint8_t *,bool reply);
bool tdd_uncarrier(const uint8_t *,size_t,uint8_t *,bool reply);
#endif
