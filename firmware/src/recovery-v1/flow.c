#include "flow.h"

/* Host event boundary only. No target bindings. */
void rf_new_boot(RFState *s,const RFOps *ops,void *ctx,RSStore *store){
    *s=(RFState){.ops=ops,.ctx=ctx,.store=store};
}
bool rf_available(RFView view){
    if(view.record!=RF_IDLE||!view.advertised||view.pending_reply)return false;
    for(unsigned i=0;i<RF_BUSY_COUNT;i++)if(view.busy[i])return false;
    return true;
}
int rf_observe_confirm(RFState *s,enum RFRecord previous,int stock_result){
    /* First successful PEND transition, even if a later cache-marker retry
     * re-enters confirm with idle. No I/O, no validation decision here. */
    /* ADOP: left by an older firmware's adopt (stock 1.0.7.22 writes no ADOP: its AP writes RBK! and idle, its installer
     * PEND). Nothing automatic follows it, whatever the counter says. */
    if(previous==RF_ADOP)s->adopted=true;
    if(previous==RF_PEND&&stock_result&&!s->observed){
        s->observed=true;
        s->fresh=true;
    }
    return stock_result;
}
static void block(RFState *s){
    s->store->reserved=false; /* a failed handoff cannot authorize another launch */
    s->waiting=false;
    s->blocked=true;
}
static void launch_reserved(RFState *s){
    /* A poll after confirm uses the existing attempt, not another reservation. */
    if(s->ops->copy_active(s->ctx)){s->waiting=true;return;}
    s->waiting=false;
    if(!rf_available(s->ops->sample(s->ctx))||!s->ops->launch_reserved(s->ctx))block(s);
}
static void attempt(RFState *s,bool confirm,bool eligible){
    if(s->consumed||s->blocked){
        if(confirm)s->ops->stock_cleanup(s->ctx);
        return;
    }
    s->consumed=true;
    s->waiting=false;
    if(s->adopted){
        if(confirm)s->ops->stock_cleanup(s->ctx);
        return;
    }
    bool fresh=s->fresh;s->fresh=false;
    bool ok=rf_available(s->ops->sample(s->ctx))&&s->ops->reserve_ready(s->ctx)&&
            rs_reserve(s->store,fresh);
    if(ok&&confirm&&fresh&&eligible)ok=rs_retain(s->store);
    /* Site A never asks about a copy until after retention and stock cleanup. */
    if(confirm)s->ops->stock_cleanup(s->ctx);
    if(!ok)block(s);
    else launch_reserved(s);
}
void rf_confirm_site(RFState *s,bool eligible){
    /* Site A: stock is about to clean up. Never call at marker retry (B). */
    if(s->confirm_seen)return;
    s->confirm_seen=true;
    attempt(s,true,eligible);
}
void rf_poll(RFState *s){
    if(!s->waiting||s->blocked)return;
    if(s->consumed){
        launch_reserved(s);
        return;
    }
    /* Ordinary idle boot: no attempt spent while a copy is active. */
    if(!s->ops->sample(s->ctx).advertised||s->ops->copy_active(s->ctx))return;
    attempt(s,false,false);
}
void rf_idle_site(RFState *s){
    /* Stock first, with no readiness test or retention. */
    s->ops->stock_cleanup(s->ctx);
    rf_after_idle_init(s);
}
void rf_after_idle_init(RFState *s){
    if(s->init_seen||s->confirm_seen||s->observed)return;
    if(s->ops->sample(s->ctx).record!=RF_IDLE)return;
    s->init_seen=true;
    if(s->ops->settled(s->ctx)){s->settled=s->consumed=true;return;}
    s->waiting=true;
    /* Only verification waits for readiness, never stock cleanup. */
    rf_poll(s);
}
