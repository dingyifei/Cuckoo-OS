#ifndef TIO_RECOVERY_HOOKS_H
#define TIO_RECOVERY_HOOKS_H
/* The backup refresh's hooks on stock 1.0.7.22 (DESIGN.md "Launch and admission on the app task", rulings 2 to 4).
 *
 * Five call sites are retargeted (build-inputs.json edits, each also a newOnly row with its stock context):
 *   service init   the update service's boot resume, its one call in the service's init: bind this boot's block, then
 *                  stock, then the idle path's decision (flow.c rf_after_idle_init). Stock's idle cleanup inside it stays
 *                  stock's (ruling a).
 *   confirm        the validation confirm, its one call (trampolines.S br_confirm_shim passes the caller's r5, the record
 *                  state read before it): stock, then the PEND -> idle observation (rf_observe_confirm). Result unchanged.
 *   confirm cleanup site A: reservation and retention of the seven staged files, then stock's cleanup, exactly once
 *                  (rf_confirm_site). Stock's cleanup always runs, also with no block, on another task or a second time.
 *   remote start   a new type 4 start: refused with stock's negative reply while the worker is in the task table, before
 *                  stock changes anything; else stock's.
 *   local start    a new local ZIP install (ID 13): logged and dropped while the worker is in the task table, as stock
 *                  drops a duplicate; else stock's.
 * Admission asks the task table only (brt_worker_present), never this block, the lock, a clock or a task ID. The block is
 * for reporting and for the start decision on the app task. The poll runs on the lock's LVGL timer (refresh.h).
 *
 * The stock calls are link.ld rows, each a newOnly row in build-inputs.json and a row in
 * firmware-research/recovery-10722/abi.json (the confirm, cleanup, service init, starts, reply and record read), read in
 * the stock 1.0.7.22 AP: CHECK-Q2 Q2-05, Q2-08, Q2-12, Q2-20; LEDGER.md "Ordinary transfer routes". */
#include "target.h"
#include "flow.h"
#include "refresh.h"
#include <stdint.h>
#if !TD_STOCK_10722
#error The backup refresh hooks are bound to stock 1.0.7.22 only
#endif

/* Stock 1.0.7.22 (link.ld). */
extern int re_confirm(void);                       /* writes the record's magic and idle state, reads both back: nonzero = confirmed */
extern void re_cleanup(void);                      /* empties /mnt/nand_data/ota but OtaRuntimeInfo.json; reads no argument */
extern void re_service_init(void *ota);            /* the update service's boot resume (record read, timer arm, idle cleanup) */
extern void re_start(void *ota,void *message);     /* remote type 4: a new transfer (mode, flags, then the start) */
extern void re_local(void *ota);                   /* local ID 13: a new install of a received ZIP */
extern int re_reply(void *ota,int ok);             /* type 4's reply {...: ok}, sent; stock's own negative answer is ok = 0 */
extern int re_word(unsigned offset,uint32_t *out); /* the boot record's word at offset: nonzero = read, then *out is set */
extern const uint8_t br_ready_ldr[];               /* data, never called: the 16-bit LDR (literal) in the health-ready sender
                                                      that loads the address of stock's "advertising started" byte */
extern void native_log(unsigned,unsigned,unsigned,unsigned,const char *,...);
extern uint32_t stream_tick(void);
extern int td_gettid(void);
extern void *stream_memalign(size_t,size_t);
extern void stream_free(void *);
extern void *lock_dump_any(void);                  /* lock-v1/lock_native.c: the flash copy's state (TDDState), any thread */

/* The boot record (re_word offsets and values, CHECK-Q2 Q2-05; LEDGER.md "Checked reads"). */
#define BR_REC_MAGIC_AT 0x20u
#define BR_REC_STATE_AT 0x24u
#define BR_REC_MAGIC 0x4f544156u
#define BR_REC_IDLE 0xffffffffu
#define BR_REC_PEND 0x50454e44u
#define BR_REC_ADOP 0x41444f50u
/* The update service object (the getter's object, passed to the init, the starts and the reply): the busy fields a new
 * refresh needs all zero (LEDGER.md "Veto starting a refresh", FINDINGS.md section 2) and the pending reply word. Widths as
 * stock stores them: +0x21cb2 is a halfword (strh in the type 4 start), the others bytes. */
#define BR_OTA_PENDING_REPLY 0x22184u
#define BR_OTA_BUSY {{4,1},{0x21cb0,1},{0x21cb2,2},{0x21cb4,1},{0x21cc4,1},{0x21cc5,1},{0x21cc6,1},{0x21cc7,1}, \
                     {0x21cf8,1},{0x21cfb,1},{0x21cfc,1},{0x21cfd,1}}   /* in RFGuard order (flow.h) */

/* The 16-bit LDR (literal) at ins: the word it loads when that is an AP RAM address, else NULL (dump-v1/dump_stock.h
 * dump_literal's rule; the row's byte pin fixes the instruction). */
static inline void *br_literal(const uint8_t *ins_thumb){
 uintptr_t pc=(uintptr_t)ins_thumb&~(uintptr_t)1;uint16_t ins=*(const volatile uint16_t *)pc;
 if((ins&0xf800u)!=0x4800u)return NULL;
 uintptr_t at=((pc+4)&~(uintptr_t)3)+(uintptr_t)(ins&0xffu)*4;uint32_t v=*(const volatile uint32_t *)at;
 return v>>24>=0x18u&&v>>24<=0x1fu?(void *)(uintptr_t)v:NULL;
}

/* BRTarget.service: this feature's half of the block, made with it at the binding and never freed. */
typedef struct {
 RFState flow;          /* the dispatcher (flow.c); app task only */
 RSVfs vfs;             /* brt_vfs() with rename and unlink logged (and stage moves counted); the store's ops */
 int (*rename)(void *,const char *,const char *);
 int (*unlink)(void *,const char *);
 int (*mount)(void *,unsigned,RSVolume *);
#if defined(TIO_EMU_ONLY) && TIO_EMU_ONLY
 int (*write)(void *,int,const void *,unsigned);   /* the fault knob (fault.c): the real write, and what its file says */
 uint8_t fault;
 bool fired;
#endif
 void *ota;             /* stock's update service object, from the init call */
 int app_tid;           /* the task that bound the block: every start decision must run on it */
 unsigned moved;        /* stage -> retained renames that returned 0, counted for the retain line */
 int before;            /* the counter before this boot's reservation (counter()), read at the init and again at the reservation */
 uint32_t poll_ms;
 uint8_t status;        /* the last status value logged */
 uint32_t query;        /* the last query line's state and counts, packed (br_query_log) */
 uint8_t query_same;    /* queries since then with the same */
 TDBackupPass pass;     /* the status probe's pass (refresh.h); app task only */
 bool stale;            /* atomic: another task saw a reason to drop the pass */
 BRPackage receipt;     /* for the pass: the set that this build's receipt names; before any pass, the init's check uses it */
 uint32_t confirm_ms;   /* stream_tick right after this boot's PEND -> idle confirm, valid once flow.observed is set;
                           written only in br_hook_confirm, read only by br_update_busy (refresh.h) */
 bool polled,booted,reserve_logged,checked,status_logged,present;
} BRHooks;

/* The five retargeted calls (build-inputs.json edits). The confirm's is reached through trampolines.S br_confirm_shim,
 * which passes the caller's r5. */
void br_hook_service_init(void *ota);
int br_hook_confirm(uint32_t previous_state);
void br_hook_confirm_cleanup(void);
void br_hook_remote_start(void *ota,void *message);
void br_hook_local_start(void *ota);
#endif
