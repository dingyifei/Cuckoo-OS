#ifndef TIO_RECOVERY_DISPATCH_H
#define TIO_RECOVERY_DISPATCH_H
#include "worker.h"

/* New starts only, on the same serialized task as creation. A false result
 * leaves stock's checks in place. Continuations never enter this gate. */
static inline bool re_transfer_busy(RWWalk walk,void *ctx,void (*busy)(void *),void *msg){
    if(!rw_present(walk,ctx))return false;
    busy(msg);
    return true;
}
#endif
