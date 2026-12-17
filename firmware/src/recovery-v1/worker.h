#ifndef RECOVERY_DRAFT_WORKER_H
#define RECOVERY_DRAFT_WORKER_H
#include "storage.h"

enum { RW_STACK=32768, RW_PRIORITY=80, RW_WAKE_ID=0x1776, RW_WAKE_LEVEL=3,
       RW_WAKE_MS=1000, RW_SLICE=32768, RW_LIMIT_MS=180000, RW_CEILING_MS=360000 };
/* Local outcomes only. The coordinated phone codec is not part of this model. */
/* RW_OLDER is reserved: the phone decodes it, and nothing here reports it. */
enum RWReport { RW_WRITING=1, RW_CURRENT=2, RW_OLDER=3, RW_INCOMPLETE=4, RW_STALLED=5, RW_UNKNOWN=6 };
/* Time limits from the worker's start. RW_LIMIT_MS stops a run while the old backup is whole, and a run that would
 * probably not be done by then never removes the old manifest (worker.c, enter). Once the manifest is gone only an error, a
 * cancel, the stock veto or RW_CEILING_MS stop it. At its limit a worker takes no new chunk; a call that is still out then
 * makes the report "stalled" until it returns or the glasses restart. */
typedef void *(*RWEntry)(void *);
typedef void (*RWVisit)(RWEntry,void *);
typedef void (*RWWalk)(void *,RWVisit,void *);
enum RWResult { RW_WAIT, RW_RUNNING, RW_VERIFIED, RW_CANCELLED, RW_EXPIRED, RW_FAILED };
/* report: the RWReport of this end (current or not complete). copied: backup members written and synced. */
/* result, error: the RWResult and the store's first error. live_ms: the one pass over the running AP. moved_kb: file bytes
 * read and written; read_kb: read only (1,024 bytes). The *_ms are ms from the start to: the old manifest's removal, the last member copied, the new
 * manifest in place; 0 when the run didn't get there. */
typedef struct {
    enum RWReport report; uint32_t run_ms; unsigned copied;
    unsigned result,error,live_ms,moved_kb,enter_ms,copied_ms,published_ms,read_kb;
    unsigned statfs_ms,statfs,sleep_ms;   /* all mount checks of the run and their time; the time in its yields */
} RWEnd;
/* The decision right before the old manifest's removal (worker.c, enter). */
typedef struct { bool ok,room,whole; uint32_t at_ms,moved_kb,rest_kb; unsigned free_blocks,live_ms; } RWEnter;
typedef struct {
    uint32_t (*ms)(void *);
    /* Positive decisions require the app thread AND a current service check.
     * Workers get only a thread-safe veto; it cannot issue a grant. */
    bool (*app_ready)(void *);
    bool (*should_stop)(void *);
    void (*sleep_ms)(void *,unsigned);
    bool (*vote)(void *,unsigned key,unsigned level,unsigned ms);
    bool (*release)(void *,unsigned key);
    /* Detached, explicit scheduling. False means no thread was created.
     * Failure to set a diagnostic name AFTER creation is not a spawn failure. */
    bool (*spawn)(void *,unsigned stack,unsigned priority,RWEntry entry,void *);
    bool (*live_read)(void *,unsigned offset,void *,unsigned bytes);
    bool (*hash_init)(void *,bool with_md5);
    bool (*hash_update)(void *,const void *,unsigned bytes);
    bool (*hash_final)(void *,uint8_t sha[32],uint8_t *optional_md5);
    /* The recovery model never authorizes a package. The dispatcher must
     * independently establish stock and phone eligibility for ordinary input. */
    bool (*on_app)(void *);
    bool (*ordinary_ready)(void *);
    RWWalk walk;
    /* Optional, on the worker's own thread: before any storage call, and after the result is stored. ended gets
     * values only; it must not read or write the task. */
    void (*started)(void *);
    void (*ended)(void *,const RWEnd *);
    void (*entering)(void *,const RWEnter *);
} RWOps;
typedef struct {
    BRWorker core;
    BRIO io;
    RSStore *store;
    const RWOps *ops;
    void *ctx;
    unsigned phase,cancel,entered;
    uint32_t start,last_vote,live_ms; /* live_ms: spent on the running AP in NOR, not a measure of the files' speed */
    unsigned exposed; /* no whole old backup any more: the ceiling applies */
    unsigned slice,copied,enter_ms,copied_ms,published_ms,slept_ms;
    bool held;
    enum RWResult failure;
    uint8_t block[BR_CHUNK];
} RWTask;
bool rw_service_init(RWTask **slot,RWTask *,RSStore *,const RWOps *,void *,const BRTable *,const uint8_t build[32]);
void *rw_worker_entry(void *);
bool rw_present(RWWalk,void *);
bool rw_launch(RWTask *);
void rw_cancel(RWTask *);
enum RWResult rw_result(const RWTask *);
/* Report and ordinary transfer transitions belong to the app dispatcher. */
enum RWReport rw_report(RWTask *);
enum RWReport rw_status(RWTask *visible,RWWalk,void *);
bool rw_admit(RSStore *,const RWOps *,void *);
bool rw_end_update(RSStore *,const RWOps *,void *);
#endif
