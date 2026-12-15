#ifndef TIO_DUMP_CORE_H
#define TIO_DUMP_CORE_H
/* The flash dump's rules and its one open segment (docs/flash-dump-design.md). No stock calls: everything outside comes
 * through the dump_io_* functions below, which dump_native.c defines on the glasses and the host tests fake. They are
 * plain calls, not a table of pointers, so the built module's call targets can be listed (tests/dump_readonly_test.py).
 *
 * Read only: the only flash access here is dump_io_nand_page and dump_io_nor. Both take a place that dump_read worked
 * out from tdd_regions and a range tdd_range accepted; no number from the phone reaches them in any other way.
 *
 * Two threads, no lock:
 * - the UI thread takes the commands (dump_command) and the clock (dump_tick). It owns the session words. It may open a
 *   segment only while `open` is 0, sets it to 1 and posts DUMP_JOB_BEGIN.
 * - rnlink's control thread runs every job (dump_job). It owns the segment (TDDSegment): it reads the flash, sends, frees,
 *   and sets `open` back to 0 as its last step.
 * The thread that receives frames only copies a request into a job (dump_native.c). */
#include "dump_codec.h"
#include "dump_md5.h"
#include "dump_proto.h"
#define TDD_IDLE_MS 30000u        /* no chunk request for this long ends the segment (stock's own sender: the same) */
#define TDD_SESSION_MS 120000u    /* no command and no open segment for this long ends the session */
#define TDD_UPTIME_MS 300000u     /* not in the first minutes after a start: an update may still be settling */
#define TDD_BATTERY_MIN 20
#define TDD_TEMP_MIN (-40*256)    /* colder than any battery that still works: not a reading */
#define TDD_TEMP_MAX (40*256)     /* the gauge's Temp register: 1/256 C */
#define TDD_TEMP_GRACE_MS 5000u   /* an open segment outlives unreadable temperatures this long after the last good pair */
/* Stock's rnlink drops a message that is not out within 3 seconds, whole, and tells nobody (its scheduler arms one timer
 * per message). So a piece must fit well inside that time on the link there is: the first pieces of a session are small,
 * later ones are sized from how long the last one took. The receiver takes a shorter piece than it asked for and asks for
 * that size next, so a piece never grows inside a file. */
#define TDD_PIECE_MIN 4096u
#define TDD_PIECE_MS 1000u        /* what a piece should take, from handing it over to the next request */
#define TDD_POKE_MS 1000u         /* the clock asks the control thread at most this often */
enum {DUMP_JOB_BEGIN=1,DUMP_JOB_STEP,DUMP_JOB_CHUNK,DUMP_JOB_STATE,DUMP_JOB_CHECK,DUMP_JOB_CANCEL,DUMP_JOB_STOP};
/* A job's argument: BEGIN the segment; CHUNK and STATE the request's uuid and range; STOP the reason in `region`. Heap, freed by the queue's thread. */
typedef struct {uint32_t session,sequence,offset,length,id;char uuid[TDP_UUID_BYTES];uint8_t region;} TDDJob;
enum {TDD_IDLE=0,TDD_LIST,TDD_HASH,TDD_SERVE};
typedef struct {
 uint8_t phase;bool held;         /* held: stock's "a file is being sent" byte is ours */
 TDPSegment s;                    /* s.length: for the inventory, the text's length once it is built */
 uint32_t pos,began;              /* HASH: bytes hashed; LIST: the writer's step */
 uint32_t text,cursor;            /* LIST: bytes written; the next line to look at */
 uint8_t *chunk,*page,*list;      /* TDP_CHUNK_HEAD + TDD_CHUNK_MAX; one NAND page; the inventory */
 void *nand;
 TDDHash hash;char uuid[TDP_UUID_BYTES];
 uint32_t sent,sent_ms;           /* SERVE: the last piece's bytes, and when it was handed over */
} TDDSegment;
typedef struct {
 uint32_t session,sequence,command_ms,poke_ms,temp_ms;   /* UI thread; temp_ms: the gate last passed in full */
 volatile uint32_t open,active_ms;               /* both threads, see above; active_ms: the last step or request served */
 TDDSegment x;                                   /* control thread, as the next line */
 uint32_t piece,piece_session;                   /* the largest piece to send, and the session it was measured in */
} TDDState;
/* UI thread. The reply is always filled in and always sent by the caller. *made: in, the state or NULL; HELLO makes it. */
void dump_command(TDDState **state,const TDDCommand *,TDDReply *);
void dump_tick(TDDState *);
/* Control thread. */
void dump_job(TDDState *,uint8_t code,const TDDJob *);
/* dump_list.c, control thread: one step of the inventory. True while there is more to do. */
bool dump_list_step(TDDSegment *);
/* ---- what dump_native.c provides ---- */
uint32_t dump_io_ms(void);
uint32_t dump_io_random(void);
void *dump_io_alloc(size_t align,size_t bytes);           /* the main heap */
void dump_io_free(void *);
void *dump_io_big(size_t bytes);                          /* rnlink's own pool, as stock's sender takes its buffers */
void dump_io_big_free(void *);
unsigned dump_io_gate(void);                              /* UI thread. TDD_R_OK, or why not */
bool dump_io_post(uint8_t code,const TDDJob *);           /* any thread; copies the job */
bool dump_io_hold(bool take);                             /* stock's sender byte: take it (false: busy) or give it back */
void dump_io_fast(bool on);                               /* the short connection interval stock's sender asks for */
bool dump_io_send(const uint8_t *,size_t);                /* business 0x11; the bytes are copied */
void dump_io_reply(const TDDReply *);                     /* business 15 */
void *dump_io_nand(void);                                 /* the NAND device, NULL unless it has the geometry of dump_codec.h */
enum {DUMP_PAGE_OK=0,DUMP_PAGE_CORRECTED,DUMP_PAGE_LOST};
/* One whole page, TDD_PAGE bytes, into a buffer aligned to 32. logical: through stock's bad-block map. */
unsigned dump_io_nand_page(void *nand,unsigned block,unsigned page,bool logical,uint8_t *out);
bool dump_io_nand_bad(void *nand,unsigned block);
unsigned dump_io_nand_map(void *nand,unsigned block);     /* the physical block, 0xffff for none */
bool dump_io_nor(uint32_t offset,void *out,size_t);       /* at most 4096 bytes, offset inside the NOR */
bool dump_io_volume(const char *path,uint32_t out[4]);    /* block bytes, blocks, free, available */
void *dump_io_dir(const char *path);
const char *dump_io_dir_next(void *,bool *directory);
void dump_io_dir_end(void *);
bool dump_io_file_bytes(const char *path,uint32_t *);
void dump_io_note(const char *what,const TDDSegment *,unsigned value);
#endif
