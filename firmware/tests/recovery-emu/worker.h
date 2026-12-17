#ifndef RECOVERY_DRAFT_WORKER_H
#define RECOVERY_DRAFT_WORKER_H
#include "storage.h"

enum { RW_STACK=32768, RW_PRIORITY=80, RW_WAKE_ID=0x1776, RW_WAKE_LEVEL=3,
       RW_WAKE_MS=1000, RW_SLICE=32768, RW_LIMIT_MS=180000 };
enum RWReport { RW_INCOMPLETE, RW_OLDER, RW_CURRENT, RW_WRITING, RW_STALLED };
enum RWResult { RW_WAIT, RW_RUNNING, RW_VERIFIED, RW_CANCELLED, RW_EXPIRED, RW_FAILED };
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
    bool (*spawn)(void *,unsigned stack,unsigned priority,void (*entry)(void *),void *);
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
} RWOps;
typedef struct {
    BRWorker core;
    BRIO io;
    RSStore *store;
    const RWOps *ops;
    void *ctx;
    unsigned phase,cancel,entered;
    uint32_t start,last_vote;
    unsigned slice;
    bool held,previous_intact;
    enum RWResult failure;
    uint8_t block[BR_CHUNK];
} RWTask;
void rw_init(RWTask *,RSStore *,const RWOps *,void *,const BRTable *,const uint8_t build[32]);
bool rw_launch(RWTask *);
void rw_cancel(RWTask *);
enum RWResult rw_result(const RWTask *);
/* Report and ordinary transfer transitions belong to the app dispatcher. */
enum RWReport rw_report(RWTask *);
bool rw_admit(RWTask *);
bool rw_end_update(RWTask *);
#endif
