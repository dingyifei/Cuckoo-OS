#ifndef RECOVERY_DRAFT_LAUNCHER_H
#define RECOVERY_DRAFT_LAUNCHER_H
#include <stdbool.h>
/* The platform context owns native attributes and the thread id. These
 * callbacks normalize the creation sequence, not the opaque NuttX layout. */
typedef struct {
    int (*init)(void *);
    int (*stack)(void *,unsigned);
    int (*detach)(void *);
    int (*explicit_sched)(void *);
    int (*priority)(void *,unsigned);
    int (*create)(void *,void *(*)(void *),void *);
    int (*destroy)(void *);
    int (*name)(void *);
} RLThreadOps;
typedef struct {
    void (*entry)(void *);
    void *arg;
    int cleanup_error,name_error;
} RLThread;
bool rl_start(RLThread *,const RLThreadOps *,void *,unsigned,unsigned,void (*)(void *),void *);
#endif
