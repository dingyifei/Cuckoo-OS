#ifndef TIO_RECOVERY_TARGET_H
#define TIO_RECOVERY_TARGET_H
/* The backup refresh on stock 1.0.7.22: the platform side of the storage and worker model (storage.h, worker.h).
 * target_io.c binds RSVfs to stock's VFS calls and gives the worker SHA-256, MD5 and the live AP read;
 * target_launch.c binds the clock, the sleep, the timed wake vote and the pthread creation sequence;
 * task_walk.c asks stock's task walker whether the worker's entry is in the task table.
 * Every stock address is a link.ld row with a newOnly row in build-inputs.json and a ledger row in
 * firmware-research/recovery-10722/abi.json. Nothing here decides admission: the dispatcher (C2) does, on the app task.
 * The module has no writable data or BSS: all state lives in one heap block, BRTarget. */
#include "worker.h"
#include "launcher.h"
#include "../dump-v1/dump_md5.h"
#include <stddef.h>

/* The running AP in stock's uncached NOR view (dump-v1 NOR_WINDOW + 0x190000). The installer writes nuttx_ap.bin to
 * one fixed slot, unlike the installer copy that ota_info+4 selects: measured in emulator job 30-lane-d
 * (result.txt S8 "nuttx_ap.bin mod=39 start=0x30190000", N-AP equal except the stamp word). */
#define BRT_AP_NOR 0x30190000u
/* nuttx_ap.bin's installer module window (.22 installer module table, DESIGN.md "Flat, exact names"). */
#define BRT_AP_WINDOW 0x9f0000u
/* One stock NOR copy holds BASEPRI raised for its length; dump-v1 keeps it to 4096 bytes, so do we. */
#define BRT_NOR_CHUNK 4096u

typedef struct { uint32_t h[8]; uint64_t bytes; uint8_t tail[64]; } BRSha256;
void brt_sha256_start(BRSha256 *);
void brt_sha256_add(BRSha256 *,const void *,size_t);
void brt_sha256_end(BRSha256 *,uint8_t out[32]);

/* One block per service binding, from stream_memalign, zeroed by brt_alloc. Never freed while a worker may hold it:
 * a stalled worker keeps using task, store and the hash state until it returns. */
typedef struct BRTarget {
    RWTask task;          /* rw_service_init's block; its ctx is this BRTarget */
    RSStore store;        /* rs_init once per boot with brt_vfs() and this BRTarget */
    BRSha256 sha;         /* worker only, through brt_hash_* */
    TDDHash md5;
    bool with_md5,hashing;
    uint32_t attr[4];     /* stock pthread_attr_t: 12 bytes (stock default attribute block, re-gaps Q3.md), rounded up */
    uintptr_t stack_mark; /* worker only: a frame address at its start */
    int tid;              /* pthread_t; not used after creation, never a test for admission */
    RLThread thread;      /* rl_start's result: cleanup and name errors after a successful create */
    void *service;        /* the dispatcher's own state; never read by target code */
} BRTarget;

/* stream_memalign(8, sizeof) and zero; NULL when the heap refuses. No free function: see above. */
BRTarget *brt_alloc(void);

/* RSVfs over stock open/read/write/fsync/close/lstat/unlink/rename/mkdir/statfs. -1 + errno becomes -errno at once,
 * so a missing file is BR_ABSENT (-2, ENOENT). The ctx is the BRTarget (unused today). */
const RSVfs *brt_vfs(void);

/* RWOps members the platform owns. The dispatcher supplies app_ready, should_stop, on_app and ordinary_ready,
 * and puts these in with BRT_RWOPS_PLATFORM:
 *   static const RWOps ops={BRT_RWOPS_PLATFORM,.app_ready=...,.on_app=...};
 * ctx is always the BRTarget. */
uint32_t brt_ms(void *);                                         /* stream_tick(): ms, wraps */
void brt_sleep_ms(void *,unsigned ms);                           /* usleep(ms*1000) */
bool brt_vote(void *,unsigned key,unsigned level,unsigned ms);   /* timed wake vote, ms > 0; true on stock's 0 */
bool brt_release(void *,unsigned key);                           /* true on 0 (released, or no vote held) */
/* rl_start with stock's attribute sequence (init, stack, detached, explicit, priority by pointer, create, destroy).
 * Refuses any entry other than rw_worker_entry, so the task-table identity is always the one rw_present compares.
 * No thread name is set (pthread_setname_np is not bound). */
bool brt_spawn(void *,unsigned stack,unsigned priority,RWEntry,void *);
bool brt_live_read(void *,unsigned offset,void *,unsigned bytes); /* BRT_AP_NOR + offset, inside the AP window */
bool brt_hash_init(void *,bool with_md5);
bool brt_hash_update(void *,const void *,unsigned bytes);
bool brt_hash_final(void *,uint8_t sha[32],uint8_t *optional_md5);
/* Stock's task walker (sched lock, BASEPRI 0x80, every slot). The masked handler only compares each task's pthread
 * entry word (TCB +0x3c) with rw_worker_entry and sets a flag; visit runs once afterwards, unmasked, with
 * rw_worker_entry when it was found. ctx is ignored (may be NULL). Normal task context only, never an interrupt. */
void brt_walk(void *,RWVisit,void *);
/* The worker's "[BRF] worker" log lines (phase=start, phase=end), the decision before the old manifest goes ("[BRF] enter"); brt_spawn logs "[BRF] launch rc=". */
void brt_started(void *);
void brt_ended(void *,const RWEnd *);
void brt_entering(void *,const RWEnter *);
/* Stock fills a new stack with BRT_STACK_FILL. Bytes used, from the first changed word of the BRT_STACK_SCAN bytes
 * below mark, plus BRT_STACK_ABOVE for the frames above it. With no fill it reads as more than the 0x6000 limit. */
#define BRT_STACK_FILL 0xdeadbeefu
enum { BRT_STACK_SCAN=0x6800, BRT_STACK_ABOVE=256 };
unsigned brt_stack_peak(uintptr_t mark);
#define BRT_RWOPS_PLATFORM .ms=brt_ms,.sleep_ms=brt_sleep_ms,.vote=brt_vote,.release=brt_release,.spawn=brt_spawn, \
    .live_read=brt_live_read,.hash_init=brt_hash_init,.hash_update=brt_hash_update,.hash_final=brt_hash_final, \
    .walk=brt_walk,.started=brt_started,.ended=brt_ended,\
    .entering=brt_entering

/* The admission question for new starts, refusals and the flash-copy gate: rw_present(brt_walk, NULL). It is a
 * snapshot, not a claim. Ask it on the same serialized app task that creates the worker. */
bool brt_worker_present(void);

/* The build's companion table (build.py recovery_object, symbol br_image_table): the BRTable for rw_service_init. */
extern const BRTable br_image_table;
#endif
