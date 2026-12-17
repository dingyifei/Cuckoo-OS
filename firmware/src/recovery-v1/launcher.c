#include "launcher.h"

/* Pass the unique, outermost worker entry directly. The kernel records this
 * pointer, not a function invoked by a generic trampoline of our own. */
bool rl_start(RLThread *thread,const RLThreadOps *ops,void *ctx,unsigned stack,
              unsigned priority,void *(*entry)(void *),void *arg){
    *thread=(RLThread){0};
    if(ops->init(ctx))return false;
    bool created=!ops->stack(ctx,stack)&&!ops->detach(ctx)&&
                 !ops->explicit_sched(ctx)&&!ops->priority(ctx,priority)&&
                 !ops->create(ctx,entry,arg);
    thread->cleanup_error=ops->destroy(ctx);
    if(created)thread->name_error=ops->name(ctx);
    return created;
}
