#ifndef RECOVERY_DRAFT_FLOW_H
#define RECOVERY_DRAFT_FLOW_H
#include "storage.h"

/* Only the serialized service dispatcher calls these functions. A platform
 * binding must supply a validated record state, not map a read error to idle. */
enum RFRecord { RF_UNKNOWN,RF_IDLE,RF_PEND,RF_ADOP };
enum RFGuard {
    RF_MODE, RF_ACTIVE, RF_TRANSFER_A, RF_TRANSFER_B, RF_REBOOT, RF_ROLLBACK,
    RF_PREPARING, RF_RECOVERING, RF_BLOCKED, RF_LOCAL_FLOW, RF_LOCAL_PAGE,
    RF_ZIP_WORKER, RF_BUSY_COUNT
};
typedef struct {
    enum RFRecord record;
    bool advertised; /* at least one successful start this boot, not current link state */
    uint8_t busy[RF_BUSY_COUNT];
    uint32_t pending_reply;
} RFView;
typedef struct {
    RFView (*sample)(void *);
    void (*stock_cleanup)(void *);
    bool (*launch_reserved)(void *);
    bool (*reserve_ready)(void *); /* same owner and no worker in the table */
    bool (*copy_active)(void *); /* session or open segment */
    bool (*settled)(void *); /* an ordinary start with this build's receipt: nothing to do (RULING-2 amendment 3) */
} RFOps;
typedef struct {
    const RFOps *ops;
    void *ctx;
    RSStore *store;
    bool observed, fresh, init_seen, confirm_seen;
    bool waiting, consumed, blocked;
    bool settled; /* no attempt, no counter write and no worker in this start */
    bool adopted; /* a confirm from ADOP: no automatic work in this start (DESIGN.md, Dec 15 ruling 1) */
} RFState;
/* Initialize only alongside a newly allocated service block. A repeated
 * init with the same block preserves this state and its consumed flag. */
/* The attempt counter's part of "settled" (amendment 3.3, the counter rule): the last attempt ended well. counter: 0 to 3, or
 * RF_COUNTER_ABSENT, or RF_COUNTER_BAD (malformed, unreadable, or a volume that isn't mounted). temporary_absent matters
 * only for an absent counter: a cut inside the counter's replacement leaves the count in the temporary file. The receipt's
 * part is br_receipt_fits. One copy for hooks.c and the model test. */
enum { RF_COUNTER_ABSENT=-2, RF_COUNTER_BAD=-1 };
static inline bool rf_counter_settled(int counter,bool temporary_absent){
    return counter==0||(counter==RF_COUNTER_ABSENT&&temporary_absent);
}
void rf_new_boot(RFState *,const RFOps *,void *,RSStore *);
bool rf_available(RFView);
int rf_observe_confirm(RFState *,enum RFRecord previous,int stock_result);
void rf_confirm_site(RFState *,bool eligible);
/* The cleanup site always passes through. A boot that skips the site calls
 * rf_after_idle_init directly, without synthesizing a cleanup. */
void rf_idle_site(RFState *);
void rf_after_idle_init(RFState *);
void rf_poll(RFState *);
#endif
