/* Sampling only. No change to the result, no busy response, worker or storage writes. */
#include "observe.h"
#if !defined(TIO_EMU_ONLY) || !TIO_EMU_ONLY || !TD_STOCK_10722
#error The recovery observer is only for emulated 1.0.7.22
#endif
extern int td_gettid(void);
extern uint32_t stream_tick(void),re_idle_read(void);
extern void native_log(unsigned,unsigned,unsigned,unsigned,const char *,...);

static void sample(const char *event){
    const REObservation *o=lock_recovery_head();
    native_log(1,0,0,0,"[BRobs] %s ms=%u tid=%d boot=%d head=%s",
               event,stream_tick(),td_gettid(),o?o->boot_tid:0,o?"seen":"not-seen");
}
void re_observe_boot(REObservation *o){
    int tid=td_gettid();
    uint32_t ms=stream_tick();
    if(o)*o=(REObservation){.boot_tid=tid,.previous_ms=ms};
    native_log(1,0,0,0,"[BRobs] boot ms=%u tid=%d block=%s",ms,tid,o?"made":"unavailable");
}
void re_observe_tick(REObservation *o,bool head){
    if(!o)return;
    uint32_t now=stream_tick();
    if(!o->tick_seen||head!=o->previous_head){
        native_log(1,0,0,0,"[BRobs] timer ms=%u tid=%d boot=%d head=%s prev_ms=%u",
                   now,td_gettid(),o->boot_tid,head?"seen":"not-seen",o->previous_ms);
        o->previous_head=head;
        o->tick_seen=true;
    }
    o->previous_ms=now;
}
/* The two fixed log formats have no conversions. The module log takes
 * unsigned long, int. All three original calls are preserved exactly once. */
void re_init_log(unsigned a,unsigned b,unsigned c,unsigned d,const char *fmt){
    native_log(a,b,c,d,fmt);
    sample("init");
}
void re_confirm_log(unsigned a,unsigned b,unsigned c,unsigned d,const char *fmt){
    native_log(a,b,c,d,fmt);
    sample("confirm");
}
void re_dispatch_log(unsigned a,unsigned b,unsigned c,unsigned d,const char *fmt,
                     unsigned long type,int module){
    native_log(a,b,c,d,fmt,type,module);
    if(module==10)sample("dispatch");
}
uint32_t re_observe_idle(void){
    uint32_t result=re_idle_read();
    sample("idle-read");
    return result;
}
