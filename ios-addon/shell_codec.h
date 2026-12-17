#ifndef TIO_SHELL_CODEC_H
#define TIO_SHELL_CODEC_H
/* The glasses shell, Tier A: read-only commands over business 15 (docs: the bt-shell plan, SPEC-A). Shared byte-identical
 * with the phone (ios-addon/shell_codec.{c,h}), in the style of dump_codec.{c,h}. Pure C: no stock call, no allocation.
 *
 * Request (phone to glasses), the 74-byte carrier: head 08 01 10 7f 1a 44, tag "TSQ:", 64 lowercase hex digits holding
 * 32 bytes, little-endian: 0 "TSQ1" | 4 version 1 | 5 op | 6 cmd | 7 part | 8 session | 12 sequence (nonzero) | 16 arg |
 * 20..27 data | 28 CRC-32 of 0..27.
 *   OPEN: session 0, cmd 0, part 0, data zero; arg = tier bits (bit 0 = A; any other bit: TIER). The reply has the id.
 *   CLOSE: cmd, part, arg and data zero.
 *   PATH: one piece of a path. part = index<<4 | count, count 1..10, index 0..count-1; data = 8 path bytes, zero-padded
 *         on the last piece; cmd and arg zero. In order, with rising sequence numbers; a new piece 0 discards a half path.
 *   RUN: cmd on the path assembled last (if it takes one); arg = the byte offset of the page wanted (peek32: the address;
 *        log: the bytes wanted from the end, see tsh_log_window). part and data zero.
 * Reply (glasses to phone): {"cmd":"turbo_shell_v1","payload":{"data":"<hex>"}} behind the protobuf head
 * 08 01 10 06 1a <length varint, minimal: one byte below 128>, the diagnostics reply's shape. The hex holds the record: 0 "TSR1" | 4 version 1 |
 * 5 result | 6 op | 7 cmd | 8 session | 12 sequence | 16 offset of this page | 20 total bytes (0xffffffff: unknown) |
 * 24 flags (u16: bit 0 last page, bit 1 truncated at the cap) | 26 payload length (u16, 0..256) | 28 CRC-32 of 0..27
 * and the payload | 32 the payload. A refused reply carries no payload. OPEN's payload: lease seconds, caps (bit 0 A).
 *
 * Paging is stateless: the glasses rebuild the result for every RUN and send the 256 bytes at the offset; the phone asks
 * for offset+256 until the last-page flag. Past a command's cap the glasses stop and set truncated on the last page; log
 * never sets truncated (its window is at most the cap, tsh_log_window, and the reply's total says how much it holds).
 *
 * Paths (tsh_path_rule): the phone refuses first, the glasses again, with these same rules. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
enum {TSH_OP_OPEN=1,TSH_OP_CLOSE,TSH_OP_PATH,TSH_OP_RUN,TSH_OP_LAST=TSH_OP_RUN};
enum {TSH_R_OK=0,
      TSH_R_INVALID,     /* malformed */
      TSH_R_SESSION,     /* not the open session */
      TSH_R_SEQUENCE,    /* not above the last sequence */
      TSH_R_BUSY,        /* a request is being served */
      TSH_R_BLOCKED,     /* not bonded or not connected */
      TSH_R_LOCKED,      /* the PIN lock is closed */
      TSH_R_EARLY,       /* less than 300 s since the start */
      TSH_R_UPDATE,      /* stock's OTA status is not 0 */
      TSH_R_INSTALL,     /* stock's install is busy (br_update_busy), asked only after every other gate check passed */
      TSH_R_REFRESH,     /* the backup refresh worker is there (or, for brstate, running or stalled) */
      TSH_R_COPY,        /* a flash copy session or segment is open */
      TSH_R_PATH,        /* the path is refused by the rules */
      TSH_R_NOTFOUND,
      TSH_R_NOTFILE,     /* not a regular file, or a directory where a file is needed (or the reverse) */
      TSH_R_ADDR,        /* peek32: not the one listed address */
      TSH_R_IO,          /* a read failed */
      TSH_R_TIER,
      TSH_R_CMD,         /* unknown command */
      TSH_R_LONG,        /* a path over 80 bytes, or pieces out of order or missing */
      TSH_R_LAST=TSH_R_LONG};
enum {TSH_CMD_VERSION=1,TSH_CMD_UPTIME,TSH_CMD_FREE,TSH_CMD_DF,TSH_CMD_LS,TSH_CMD_STAT,TSH_CMD_CAT,TSH_CMD_PS,TSH_CMD_LOG,
      TSH_CMD_PEEK32,TSH_CMD_BRSTATE,TSH_CMD_LAST=TSH_CMD_BRSTATE};
#define TSH_TIER_A 1u
#define TSH_CAPS (TSH_TIER_A)     /* what OPEN's reply says this side can do */
#define TSH_LEASE_S 600u          /* the session ends this long after its last request */
#define TSH_PAGE 256u             /* payload bytes per reply */
#define TSH_PIECE 8u              /* path bytes per PATH piece */
#define TSH_PIECES 10u
#define TSH_PATH_MAX (TSH_PIECE*TSH_PIECES)   /* 80 */
#define TSH_LOG_DEFAULT 4096u     /* log with arg 0 */
#define TSH_PEEK_CHIP_ID 0x40080000u   /* the only address peek32 reads (AON CMU CHIP_ID) */
#define TSH_TOTAL_UNKNOWN 0xffffffffu
#define TSH_F_LAST 1u
#define TSH_F_TRUNCATED 2u
#define TSH_RAW 32u                       /* request record and reply header */
#define TSH_REPLY_MAX (TSH_RAW+TSH_PAGE)  /* 288 */
#define TSH_CARRIER 74u
#define TSH_JSON_FIXED 46u                /* the reply's JSON without its hex */
/* A reply message of an n-byte record: 08 01 10 06 1a, the JSON's length as a minimal varint (one byte below 128), the JSON. */
#define TSH_ENVELOPE_SIZE(n) (5u+(TSH_JSON_FIXED+2u*(n)<128u?1u:2u)+TSH_JSON_FIXED+2u*(n))
#define TSH_WIRE_MAX 640u                 /* the largest reply message: TSH_ENVELOPE_SIZE(288) = 629 */
typedef struct {uint32_t session,sequence,arg;uint8_t op,cmd,part,data[TSH_PIECE];} TSHRequest;
typedef struct {uint32_t session,sequence,offset,total;uint16_t flags,length;uint8_t result,op,cmd,payload[TSH_PAGE];} TSHReply;
/* A path being put together from PATH pieces. */
typedef struct {char text[TSH_PATH_MAX+1];uint8_t count,next;bool done;} TSHPath;

uint32_t tsh_crc(const uint8_t *,size_t);   /* CRC-32 (reflected, 0xedb88320), the dump codec's */
/* Command facts, the same on both sides: the output cap in bytes (0: unknown command) and whether it takes a path. */
uint32_t tsh_cap(unsigned cmd);
bool tsh_takes_path(unsigned cmd);

void tsq_encode(uint8_t out[TSH_RAW],const TSHRequest *);
/* The record's frame: size, magic, version and CRC. The fields are judged by tsq_rule. */
bool tsq_decode(const uint8_t *,size_t,TSHRequest *);
/* OK, or why the request is refused before any session check: INVALID (zero sequence, unknown op, a field that must be
 * zero is not, OPEN with a session or another op without one, a piece count of 0), TIER (OPEN: no bit A, or any other
 * bit), LONG (PATH: count over 10, index not below count), CMD (RUN: unknown command). */
unsigned tsq_rule(const TSHRequest *);
/* The reply record into out (TSH_REPLY_MAX bytes): its size, 32 + length. A refused reply's payload is not sent. */
size_t tsr_encode(uint8_t *out,const TSHReply *);
bool tsr_decode(const uint8_t *,size_t,TSHReply *);

size_t tsq_carrier(uint8_t out[TSH_CARRIER],const uint8_t raw[TSH_RAW]);
bool tsq_uncarrier(const uint8_t *,size_t,uint8_t raw[TSH_RAW]);
/* The reply message: the protobuf head and the JSON with the record in hex. out holds TSH_WIRE_MAX bytes; 0: n too big. */
size_t tsr_envelope(uint8_t *out,const uint8_t *record,size_t n);
/* The record out of a reply message (into TSH_REPLY_MAX bytes); false unless the message is exactly that shape. */
bool tsr_unenvelope(const uint8_t *,size_t,uint8_t *record,size_t *n);

void tsh_path_reset(TSHPath *);
/* One PATH piece (tsq_rule passed). OK, LONG (out of order: a piece that is not the next one of the path being built,
 * or of another count; the half path is dropped) or PATH (a zero byte inside the path, or bytes after the end). */
unsigned tsh_path_piece(TSHPath *,const TSHRequest *);
const char *tsh_path_get(const TSHPath *);   /* the whole path, or NULL while none is complete */
/* The pieces of a path for the phone: the count (1..10), or 0 when it is empty or longer than 80 bytes. */
unsigned tsh_path_count(const char *path);
void tsh_path_split(const char *path,unsigned index,uint8_t data[TSH_PIECE]);

/* The path rules (SPEC-A 5). out (TSH_PATH_MAX+1 bytes) gets the normalised path: repeated '/' collapsed, no trailing
 * '/'. OK, LONG (over 80 bytes), or PATH: not starting with '/', a byte outside printable ASCII, a "." or ".." element,
 * anything under /dev, the recordings folder or the lock record, outside the command's roots, or (cat) a sound file.
 * Commands without a path: OK for any path. */
unsigned tsh_path_rule(const char *path,unsigned cmd,char *out);
/* log: n = min(wanted, ring, cap), wanted 0 meaning TSH_LOG_DEFAULT; the page is the first min(256, n) bytes of the last
 * n bytes of the ring; the phone asks for wanted-256 next. Returns n. */
uint32_t tsh_log_window(uint32_t wanted,uint32_t ring);
#endif
