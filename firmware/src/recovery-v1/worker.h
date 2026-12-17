#ifndef RECOVERY_DRAFT_WORKER_H
#define RECOVERY_DRAFT_WORKER_H
#include "storage.h"

enum { RW_STACK=32768, RW_PRIORITY=80, RW_WAKE_ID=0x1776, RW_WAKE_LEVEL=3,
       RW_WAKE_MS=1000, RW_SLICE=32768, RW_LIMIT_MS=180000 };
/* Local outcomes only. The coordinated phone codec is not part of this model. */
enum RWReport { RW_WRITING=1, RW_CURRENT=2, RW_OLDER=3, RW_INCOMPLETE=4, RW_STALLED=5, RW_UNKNOWN=6 };
typedef void *(*RWEntry)(void *);
typedef void (*RWVisit)(RWEntry,void *);
typedef void (*RWWalk)(void *,RWVisit,void *);
enum RWResult { RW_WAIT, RW_RUNNING, RW_VERIFIED, RW_CANCELLED, RW_EXPIRED, RW_FAILED };
/* report: the RWReport of this end (current, older or not complete). copied: backup members written and synced. */
typedef struct { enum RWReport report; uint32_t run_ms; unsigned copied; } RWEnd;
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
     * independently establish stock and phone eligibility for ordinary input.
     * A prior descriptor, if supplied, must be trusted independently of NAND. */
    bool (*on_app)(void *);
    bool (*ordinary_ready)(void *);
    const BRPackage *(*previous)(void *);
    RWWalk walk;
    /* Optional, on the worker's own thread: before any storage call, and after the result is stored. ended gets
     * values only; it must not read or write the task. */
    void (*started)(void *);
    void (*ended)(void *,const RWEnd *);
} RWOps;
typedef struct {
    BRWorker core;
    BRIO io;
    RSStore *store;
    const RWOps *ops;
    void *ctx;
    unsigned phase,cancel,entered;
    uint32_t start,last_vote;
    unsigned slice,copied;
    bool held,previous_intact;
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
