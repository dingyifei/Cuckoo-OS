#ifndef TIO_SHELL_CORE_H
#define TIO_SHELL_CORE_H
/* The glasses shell's rules and commands, Tier A (SPEC-A sections 2 to 6). No stock calls: everything outside comes through
 * the shell_io_* functions below, which shell_native.c defines on the glasses and the host tests fake. They are plain calls,
 * not a table of pointers, so the built module's call targets can be listed (tests/shell_image_test.py).
 *
 * Read only: files are opened read-only (shell_io_open), folders listed, sizes and modes asked; one fixed word is loaded
 * (shell_io_chip_id). Nothing is written, removed, renamed, made, synced, mounted or sent an ioctl.
 *
 * Two threads, no lock:
 * - the UI thread takes every request (shell_request) and the lock's 1 s tick (shell_tick). It owns the session words and
 *   the path. It checks the session, the sequence and the gate, and for a RUN posts one job and sets `busy`.
 * - rnlink's control thread runs the job (shell_job): it reads, builds the page, sends the reply and logs, and clears `busy`
 *   as its last step. It owns the work buffers while `busy` is set.
 * The state is one heap block, made at the first OPEN of a start and never freed (rnlink's thread finds it through the
 * lock's anchor); a session that ends only clears its words.
 * A job lost for TSH_BUSY_MS (30 s) frees the buffers for the next one: that is safe only because stock's control thread
 * runs its jobs one at a time, so a late job and a new one never overlap. Stock AP 1.0.7.22 (idx.py, SEEN; the instruction
 * addresses: the bt-shell fw HANDOFF, Round 3 item 3): rnlink_ctl_thread_init FUN_106aa074 sets a 16 KiB stack (mov.w
 * r1,#0x4000 into pthread_attr_setstacksize) and starts "rayneo_link_ctl_thread" with pthread_create, entry FUN_106aa6d0.
 * That entry is one loop: receive one 16-byte message (FUN_106aa698, mq_receive), call its callback (blx r3), free the
 * message (FUN_106aa6b8), repeat. stock_ctl_post (FUN_106aa9c4) sends on "/rnlink_ctl_mq", the name the loop's queue is
 * opened by (FUN_106aa61c); that they are the same kernel queue is INFERRED from the name. Our worst chain on that thread is
 * 488 bytes of static frames (shell_job 136 + br_receipt_fits 352, -fstack-usage), well inside 16 KiB.
 *
 * Races, all reads only: the backup refresh does not yield to a shell job (it yields to the flash copy; hooks.c is frozen),
 * so a worker, an OTA start or a PIN lock can begin while a posted job runs. The job still finishes and sends its one page
 * (a brstate page can then be torn: some files read before the worker wrote them, some after); the tick ends the session
 * within a second, and brstate itself is refused while the worker runs or stalls. */
#include "shell_codec.h"
#include "../recovery-v1/backup_refresh.h"   /* BRPackage: the receipt check's out-parameter, kept in the state */
#define TSH_EARLY_MS 300000u      /* no session in the first five minutes after a start (the dump's TDD_UPTIME_MS) */
#define TSH_LEASE_MS (TSH_LEASE_S*1000u)
#define TSH_CHECK_MS 1000u        /* the lock ticks every 250 ms; the session is checked once a second (the gate walks the task table) */
/* log: stock's ring is 0xffff8 bytes (its device state +4, read by idx.py; the bt-shell fw HANDOFF, section 6). A pass that
 * reads this much has not found the end: the ring is not the one known here, or it is filling faster than it is read; the
 * request fails. */
#define TSH_LOG_READ_MAX 0x140000u
#define TSH_WORK 1024u            /* the job's line and file buffer, and the log's read size (stock copies it under BASEPRI 0x80) */
#define TSH_BUSY_MS 30000u        /* a job that has not answered after this long is taken as lost (rnlink's control thread runs
                                     its jobs one after another, so a late one never shares the buffers with the next) */
/* What the UI thread hands the job. Heap, copied by the queue, freed by its thread. */
struct TSHState;
typedef struct {
 struct TSHState *state;                /* the block, never freed: the job does not look for it again */
 uint32_t session,sequence,arg,ui_ms;   /* ui_ms: how long the UI thread held this request, for the log line */
 uint32_t refresh;                      /* brstate: br_refresh_status() as the UI thread read it */
 uint32_t lv_used,lv_peak;              /* free: the LVGL heap words, read on the UI thread; lv_valid 0: not readable */
 uint8_t cmd,lv_valid;
 char path[TSH_PATH_MAX+1];             /* the normalised path, for ls, stat and cat */
} TSHJob;
typedef struct TSHState {
 uint32_t session,sequence,last_ms,check_ms;   /* UI thread; session 0: none open; check_ms: the tick's last gate check */
 volatile uint32_t busy;                /* both threads, see above */
 uint32_t busy_ms;                      /* UI thread: when the job was posted */
 TSHPath path;                          /* UI thread */
 uint8_t record[TSH_REPLY_MAX],wire[TSH_WIRE_MAX];   /* job thread: its reply (the UI thread's own are small, on its stack) */
 char work[TSH_WORK],name[TSH_WORK];    /* job thread */
 TSHReply reply;                        /* job thread: shell_job's reply, here and not on the control thread's stack */
 BRPackage package;                     /* job thread: br_receipt_fits' out-parameter (shell_io_receipt), likewise */
} TSHState;
/* UI thread: one request off the wire (already uncarried). *state: in, the state or NULL; OPEN makes it. Replies to every
 * request but a RUN that was posted, whose reply the job sends. Returns false when the request was not even a record. */
bool shell_request(TSHState **state,const uint8_t raw[TSH_RAW]);
/* UI thread, from the lock's tick: ends the session after the lease, and on any gate failure (a disconnect included). */
void shell_tick(TSHState *);
/* Control thread. */
void shell_job(TSHState *,const TSHJob *);

/* ---- what shell_native.c provides ---- */
uint32_t shell_io_ms(void);
uint32_t shell_io_random(void);
void *shell_io_alloc(size_t bytes);                         /* the main heap, aligned to 8; never freed (the state) */
/* UI thread. The gate: BLOCKED, UPDATE, LOCKED, EARLY, REFRESH, COPY, or OK; the tick asks only this. OPEN and RUN then ask
 * shell_io_install_busy (INSTALL) last, once per request (shell_core.c admit). */
unsigned shell_io_gate(void);
bool shell_io_install_busy(void);                           /* UI thread: br_update_busy(); asked once per OPEN or RUN */
uint32_t shell_io_refresh(void);                            /* UI thread: br_refresh_status() */
bool shell_io_lvgl(uint32_t *used,uint32_t *peak);          /* UI thread: the LVGL heap words, as the status reads them */
bool shell_io_post(const TSHJob *);                         /* UI thread; copies the job */
void shell_io_send(const uint8_t *,size_t);                 /* business 15 */
void shell_io_note(unsigned op,unsigned cmd,unsigned result,uint32_t us,unsigned bytes);   /* the one [TSH] line */
/* Control thread, read only. */
int shell_io_open(const char *path);                        /* read-only; a descriptor, or -1 */
int shell_io_read(int fd,void *,unsigned);                  /* bytes, 0 at the end, -1 */
bool shell_io_seek(int fd,uint32_t offset);                 /* from the start; false: not there (read on instead) */
void shell_io_close(int fd);
/* lstat: 0 and the mode and size, or -2 for a name that is not there, or -1. A link is reported, never followed. */
int shell_io_lstat(const char *path,uint32_t *mode,uint32_t *bytes);
void *shell_io_dir(const char *path);
const char *shell_io_dir_next(void *);                      /* the next name, NULL at the end */
void shell_io_dir_end(void *);
bool shell_io_volume(const char *path,uint32_t out[3]);     /* block bytes, blocks, free blocks */
uint32_t shell_io_chip_id(void);                            /* the word at TSH_PEEK_CHIP_ID, a fixed load */
uint32_t shell_io_epoch(void);                              /* wall clock seconds, 0 when not set */
const uint8_t *shell_io_build(void);                        /* the build identity, 32 bytes */
const char *shell_io_stock(void);                           /* the stock version */
const char *shell_io_label(void);                           /* the release label */
bool shell_io_receipt(const uint8_t *data,unsigned bytes,BRPackage *out);   /* br_receipt_fits for this build; out: the state's */
#endif
