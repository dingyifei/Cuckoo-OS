#ifndef TIO_RECOVERY_DISPATCH_H
#define TIO_RECOVERY_DISPATCH_H
#include "worker.h"

/* Call only at a new ordinary-transfer decision, never for completion,
 * progress, retry cleanup or a generic dispatcher message. A false result
 * hands control back to stock; it is NOT authorization. */
typedef struct {
    RWTask *(*ui)(void);
    RWTask *(*head)(void);
    void (*miss)(int);
    void (*busy)(void *);
} REDispatch;
static inline bool re_transfer_busy(const REDispatch *ops,int tid,int lvgl_tid,void *msg){
    bool ui=tid>0&&tid==lvgl_tid;
    RWTask *task=ui?ops->ui():ops->head();
    if(!ui&&!task)ops->miss(tid);
    else if(!task||rw_result(task)!=RW_RUNNING)return false;
    ops->busy(msg);
    return true;
}
#endif
