#include "launcher.h"

static void *thread_main(void *arg){
    RLThread *thread=arg;
    thread->entry(thread->arg);
    return 0;
}

/* A successful create owns the single attempt even if startup reporting
 * subsequently fails. The thread may finish before create returns. */
bool rl_start(RLThread *thread,const RLThreadOps *ops,void *ctx,unsigned stack,
              unsigned priority,void (*entry)(void *),void *arg){
    *thread=(RLThread){.entry=entry,.arg=arg};
    if(ops->init(ctx))return false;
    bool created=!ops->stack(ctx,stack)&&!ops->detach(ctx)&&
                 !ops->explicit_sched(ctx)&&!ops->priority(ctx,priority)&&
                 !ops->create(ctx,thread_main,thread);
    thread->cleanup_error=ops->destroy(ctx);
    if(created)thread->name_error=ops->name(ctx);
    return created;
}
