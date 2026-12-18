/* Clock, sleep, wake vote and worker creation for the backup refresh on stock 1.0.7.22 (target.h).
 * Creation follows stock's own updater sequence (re-gaps Q3.md and CHECK-Q3 Q3-01..Q3-07, read): attribute init,
 * stack size, detached (1), explicit scheduling (1), priority by pointer (the low byte of the first word), create,
 * destroy. The function passed to create is rw_worker_entry itself: create stores that exact pointer, Thumb bit
 * included, at TCB +0x3c (TASK-TABLE.md), and task_walk.c compares that word. No wrapper of ours sits in between.
 * Timed vote (id, level, ms): ms must be > 0; 0 is success, a negative value failure. Release (id): 0 when released
 * or when no vote is held, negative on a bad id or a failed clock vote. Both read in the .22 AP (CHECK-Q3 Q3-20 and
 * this lane's reread of both bodies). The vote's expiry runs on an LVGL timer, so it is bounded only while LVGL runs. */
#include "target.h"

extern uint32_t stream_tick(void);
extern int re_sleep(unsigned us);
extern int td_gettid(void);
extern void native_log(unsigned,unsigned,unsigned,unsigned,const char *,...);
#define BRF(event,format,...) native_log(1,0,0,0,"[BRF] " event " ms=%u tid=%d " format,(unsigned)stream_tick(),td_gettid(),__VA_ARGS__)
extern int re_vote(unsigned id,unsigned level,int ms),re_release(unsigned id);
extern int re_attr_init(void *),re_attr_stack(void *,unsigned),re_attr_detach(void *,int),re_attr_sched(void *,int),
           re_attr_priority(void *,const int *),re_create(int *,const void *,void *(*)(void *),void *),
           re_attr_destroy(void *);

uint32_t brt_ms(void *ctx){(void)ctx;return stream_tick();}
void brt_sleep_ms(void *ctx,unsigned ms){(void)ctx;(void)re_sleep(ms>4000000u?4000000000u:ms*1000u);}
bool brt_vote(void *ctx,unsigned key,unsigned level,unsigned ms){
    (void)ctx;
    return ms&&ms<=0x7fffffffu&&re_vote(key,level,(int)ms)==0;
}
bool brt_release(void *ctx,unsigned key){(void)ctx;return re_release(key)==0;}

/* RLThreadOps over the attribute block in the BRTarget. */
static int a_init(void *ctx){BRTarget *t=ctx;return re_attr_init(t->attr);}
static int a_stack(void *ctx,unsigned bytes){BRTarget *t=ctx;return re_attr_stack(t->attr,bytes);}
static int a_detach(void *ctx){BRTarget *t=ctx;return re_attr_detach(t->attr,1);}
static int a_sched(void *ctx){BRTarget *t=ctx;return re_attr_sched(t->attr,1);}
static int a_priority(void *ctx,unsigned priority){
    BRTarget *t=ctx;
    int param[2]={(int)priority,0};   /* struct sched_param: stock reads its first word */
    return priority>255?-1:re_attr_priority(t->attr,param);
}
static int a_create(void *ctx,void *(*entry)(void *),void *arg){
    BRTarget *t=ctx;
    int rc=re_create(&t->tid,t->attr,entry,arg);
    BRF("launch","rc=%d",rc);
    return rc;
}
static int a_destroy(void *ctx){BRTarget *t=ctx;return re_attr_destroy(t->attr);}
static int a_name(void *ctx){(void)ctx;return 0;}   /* no name: pthread_setname_np is not bound */
static const RLThreadOps thread_ops={.init=a_init,.stack=a_stack,.detach=a_detach,.explicit_sched=a_sched,
    .priority=a_priority,.create=a_create,.destroy=a_destroy,.name=a_name};

bool brt_spawn(void *ctx,unsigned stack,unsigned priority,RWEntry entry,void *arg){
    BRTarget *t=ctx;
    if(!t||entry!=rw_worker_entry||arg!=&t->task)return false;
    return rl_start(&t->thread,&thread_ops,t,stack,priority,entry,arg);
}

/* Stock fills a new thread's whole stack with the pattern before the thread runs, then takes 64 bytes at its low end for
 * thread-local data; the startup frames above our entry push 24 bytes (read in the .22 AP: the stack_* and
 * thread_start* witnesses of firmware-research/recovery-10722). The scan stays inside RW_STACK. */
_Static_assert(BRT_STACK_SCAN+4096<=RW_STACK&&BRT_STACK_SCAN>0x6000,"the stack scan leaves the stack or hides the limit");
unsigned brt_stack_peak(uintptr_t mark){
    mark&=~(uintptr_t)3;
    unsigned left=BRT_STACK_SCAN;
    if(mark>BRT_STACK_SCAN)
        while(left&&*(const volatile uint32_t *)(mark-left)==BRT_STACK_FILL)left-=4;
    return left+BRT_STACK_ABOVE;
}
void brt_started(void *ctx){
    BRTarget *t=ctx;
    t->stack_mark=(uintptr_t)__builtin_frame_address(0);
    BRF("worker","phase=%s","start");
}
void brt_ended(void *ctx,const RWEnd *end){
    BRTarget *t=ctx;
    unsigned peak=brt_stack_peak(t->stack_mark);
    /* Three lines of at most 200 characters (brf_width_check.py), joined by part=: the fields in their old order. */
    BRF("worker","phase=end part=1 result=%u run_ms=%u stack_peak=%u copied=%u why=%u",
        (unsigned)end->report,(unsigned)end->run_ms,peak,end->copied,end->result);
    BRF("worker","phase=end part=2 err=%u nor_ms=%u moved_kb=%u enter_ms=%u copied_ms=%u",
        end->error,end->live_ms,end->moved_kb,end->enter_ms,end->copied_ms);
    BRF("worker","phase=end part=3 published_ms=%u read_kb=%u statfs=%u statfs_ms=%u sleep_ms=%u",
        end->published_ms,end->read_kb,end->statfs,end->statfs_ms,end->sleep_ms);
}
void brt_entering(void *ctx,const RWEnter *e){
    (void)ctx;
    BRF("enter","ok=%u room=%u old=%u at_ms=%u moved_kb=%u rest_kb=%u free=%u nor_ms=%u",(unsigned)e->ok,(unsigned)e->room,(unsigned)e->whole,
        (unsigned)e->at_ms,(unsigned)e->moved_kb,(unsigned)e->rest_kb,e->free_blocks,e->live_ms);
}
