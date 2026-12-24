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
 * The thread that receives frames only copies a request into a job (dump_native.c).
 *
 * The screenshot (TDD_OP_SHOT, dump_shot.c) uses the same slot, `open`, and the same way out. The control thread takes the
 * memory (DUMP_JOB_SHOT) and sets `ready`; from then until the UI thread posts DUMP_JOB_TAKEN or DUMP_JOB_STOP the buffer
 * is the UI thread's, which copies the picture into it. Then the control thread answers and serves it like a segment.
 * It reads the display's memory and no flash, and has its own gate, dump_io_shot_gate. */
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
#define TDD_SHOT_WAIT_MS 2000u    /* the control thread must have the screenshot's memory by then */
enum {DUMP_JOB_BEGIN=1,DUMP_JOB_STEP,DUMP_JOB_CHUNK,DUMP_JOB_STATE,DUMP_JOB_CHECK,DUMP_JOB_CANCEL,DUMP_JOB_STOP,DUMP_JOB_SHOT,DUMP_JOB_TAKEN};
/* A job's argument: BEGIN the segment; CHUNK and STATE the request's uuid and range; STOP the reason in `region`; SHOT the
 * session, the sequence and the eye in `region`; TAKEN the tries in `id`. Heap, freed by the queue's thread. */
typedef struct {uint32_t session,sequence,offset,length,id;char uuid[TDP_UUID_BYTES];uint8_t region;} TDDJob;
enum {TDD_IDLE=0,TDD_LIST,TDD_HASH,TDD_SERVE,TDD_PICTURE};   /* PICTURE: the UI thread has the screenshot's buffer */
typedef struct {
 uint8_t phase;bool held;         /* held: stock's "a file is being sent" byte is ours */
 TDPSegment s;                    /* s.length: for the inventory, the text's length once it is built */
 uint32_t pos,began;              /* HASH: bytes hashed; LIST: the writer's step */
 uint32_t text,cursor;            /* LIST: bytes written; the next line to look at */
 uint8_t *chunk,*page,*list;      /* TDP_CHUNK_HEAD + TDD_CHUNK_MAX; one NAND page; the inventory or the screenshot's file */
 uint8_t eye;bool answered;       /* the screenshot: its eye, and whether its SHOT has had its answer */
 void *nand;
 TDDHash hash;char uuid[TDP_UUID_BYTES];
 uint32_t sent,sent_ms;           /* SERVE: the last piece's bytes, and when it was handed over */
} TDDSegment;
enum {TDD_SHOT_NONE=0,TDD_SHOT_TAKING,TDD_SHOT_HANDED};
typedef struct {
 uint32_t session,sequence,command_ms,poke_ms,temp_ms;   /* UI thread; temp_ms: the gate last passed in full */
 volatile uint32_t open,active_ms;               /* both threads, see above; active_ms: the last step or request served */
 /* The screenshot, UI thread: what `open` stands for (NONE: a flash segment; TAKING: the tries run; HANDED: the control
  * thread has it), its eye, the tries so far, its session, when it was asked. ready: both threads, see above. */
 uint8_t shot,shot_eye,shot_tries;uint32_t shot_session,shot_ms;volatile uint32_t ready;
 TDDSegment x;                                   /* control thread, as the next line */
 uint32_t piece,piece_session;                   /* the largest piece to send, and the session it was measured in */
} TDDState;
/* UI thread. True: the reply is filled in and the caller sends it. False: a SHOT was accepted, and its answer comes from the
 * control thread. *state: the place where dump_job's caller finds the state, NULL until HELLO or SHOT make it. */
static inline void dump_publish(TDDState **state,TDDState *made){__atomic_store_n(state,made,__ATOMIC_RELEASE);}   /* before any post: the control thread may run the job at once. Made once, never freed */
bool dump_command(TDDState **state,const TDDCommand *,TDDReply *);
void dump_tick(TDDState *);
/* Control thread. */
void dump_job(TDDState *,uint8_t code,const TDDJob *);
/* dump_list.c, control thread: one step of the inventory. True while there is more to do. */
bool dump_list_step(TDDSegment *);
/* dump_shot.c, UI thread. The command: OK (the tries begin with the next tick) or why not. One try, from dump_tick. */
unsigned dump_shot_command(TDDState **state,const TDDCommand *);
void dump_shot_tick(TDDState *);
/* What stock's display controller sends to the panels, and what says whether it is changing. main, left and right are the
 * scan buffers; the rest are stock's own words (stock_layout.h TIO_STOCK_LCD_*). */
typedef struct {
 const uint8_t *main,*left,*right;
 uint16_t margin,stride;          /* a row of a buffer, stride bytes: a margin, TDD_SHOT_ROW bytes of picture, a margin */
 uint32_t waiting,refresh,busy;   /* frames handed over and not yet sent; a whole redraw owed; the controller is sending */
 uint32_t compose;                /* the fast clock at the start of the last compose */
 uint32_t frame,last;             /* the number of the frame in the first slot (with nothing waiting: the one composed last), and
                                     of the one handed over last; 0: none since stock last cleared its slots */
 bool first;                      /* `frame` was drawn into the first of LVGL's two memories */
 uint8_t panel,selector,eyes;int8_t shift_left,shift_right,panel_row;
} TDDScreen;
/* ---- what dump_native.c provides ---- */
uint32_t dump_io_ms(void);
uint32_t dump_io_random(void);
void *dump_io_alloc(size_t align,size_t bytes);           /* the main heap */
void dump_io_free(void *);
void *dump_io_big(size_t bytes);                          /* rnlink's own pool, as stock's sender takes its buffers */
void dump_io_big_free(void *);
unsigned dump_io_gate(void);                              /* UI thread. TDD_R_OK, or why not */
unsigned dump_io_shot_gate(void);                         /* the same for a screenshot: no uptime, battery or temperature */
bool dump_io_screen(TDDScreen *);                         /* UI thread. Reads only. False: stock's display was not found */
bool dump_io_uncovered(void);                             /* UI thread. No lock screen is drawn, and none can still be in the display's memory */
void dump_io_build(char out[8]);                          /* the first 8 characters of the running build's code */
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
