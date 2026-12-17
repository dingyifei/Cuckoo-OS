/* Q3 worker over RWOps (on the target: target_launch.c, target_io.c and task_walk.c). Only the dispatcher launches and admits; workers do
 * not post a message, touch the UI or rely on a reset notification. */
#include "worker.h"
#include <string.h>

enum RWResult rw_result(const RWTask *w){
    return __atomic_load_n(&w->phase,__ATOMIC_ACQUIRE);
}
static void finish(RWTask *w,enum RWResult result){
    __atomic_store_n(&w->phase,result,__ATOMIC_RELEASE);
}
void rw_cancel(RWTask *w){__atomic_store_n(&w->cancel,1,__ATOMIC_RELEASE);}
static uint32_t clock_of(void *ctx){RWTask *w=ctx;return w->ops->ms(w->ctx);}
static uint32_t limit(const RWTask *w){return __atomic_load_n(&w->exposed,__ATOMIC_ACQUIRE)?RW_CEILING_MS:RW_LIMIT_MS;}
static bool permitted(RWTask *w){
    if(w->failure)return false;
    if(__atomic_load_n(&w->cancel,__ATOMIC_ACQUIRE))w->failure=RW_CANCELLED;
    else if((uint32_t)(w->ops->ms(w->ctx)-w->start)>=limit(w))w->failure=RW_EXPIRED;
    else if(w->store->first_error||w->ops->should_stop(w->ctx))w->failure=RW_FAILED;
    return !w->failure;
}
static bool checkpoint(void *ctx,unsigned bytes){
    RWTask *w=ctx;
    if(!permitted(w))return false;
    bool yield=w->slice+bytes>RW_SLICE;
    if(yield){
        uint32_t from=w->ops->ms(w->ctx);
        w->ops->sleep_ms(w->ctx,1);
        w->slept_ms+=w->ops->ms(w->ctx)-from;   /* a 1 ms sleep may last a scheduler tick */
        w->slice=0;
        if(!permitted(w))return false;
    }
    uint32_t now=w->ops->ms(w->ctx);
    if(!w->held||yield||(uint32_t)(now-w->last_vote)>=RW_WAKE_MS/2){
        if(!w->ops->vote(w->ctx,RW_WAKE_ID,RW_WAKE_LEVEL,RW_WAKE_MS)){
            w->failure=RW_FAILED;
            return false;
        }
        w->held=true;w->last_vote=now;
    }
    w->slice+=bytes;
    return true;
}
static bool ready(void *ctx){return permitted(ctx);}
static bool no_confirm(void *ctx){(void)ctx;return false;} /* consumed by the dispatcher's reservation */
static int size_of(void *ctx,unsigned i){
    RWTask *w=ctx;
    if(i==BR_LIVE)return permitted(w)?(int)w->io.table->ap_bytes:-1;
    return rs_size(w->store,i);
}
static int read_at(void *ctx,unsigned i,uint32_t off,void *dst,unsigned n){
    RWTask *w=ctx;
    if(i!=BR_LIVE)return rs_get(w->store,i,off,dst,n);
    unsigned end=w->io.table->ap_bytes;
    if(n>BR_CHUNK||off>end||n>end-off||!checkpoint(w,n))return -1;
    return w->ops->live_read(w->ctx,off,dst,n)?(int)n:-1;
}
static uint32_t since(const RWTask *w){return w->ops->ms(w->ctx)-w->start;}
static int put(void *ctx,unsigned i,uint32_t off,const void *p,unsigned n){
    RWTask *w=ctx;
    if(i==BR_TEMP&&!off)w->copied_ms=since(w);
    /* p722(80) br_refresh only writes a counter through this worker after
     * publish() and the final ready check succeed. Never clear a reservation
     * before retiring verified payloads. Use a named before-clear callback
     * when this draft is integrated with the core. */
    if(i==BR_ATTEMPTS_TMP){
        const uint8_t *pair=p;
        if(off||n!=2||pair[0]!=0||pair[1]!=255||w->core.copies!=3||
           !permitted(w)||!rs_retire(w->store))return -1;
    }
    return rs_put(w->store,i,off,p,n);
}
static bool sync_file(void *ctx,unsigned i){
    RWTask *w=ctx;
    bool written=w->store->fd>=0&&i>=BR_DEST&&i<BR_DEST+BR_MANIFEST; /* else an unchanged member is synced again */
    if(!rs_sync(w->store,i))return false;
    w->copied+=written;
    return true;
}
static bool erase(void *ctx,unsigned i){
    RWTask *w=ctx;
    return rs_erase(w->store,i);
}
static bool replace(void *ctx,unsigned a,unsigned b){
    RWTask *w=ctx;
    if(!rs_replace(w->store,a,b))return false;
    if(a==BR_TEMP)w->published_ms=since(w);
    return true;
}
static bool hash(void *ctx,unsigned i,const uint8_t *memory,unsigned bytes,uint8_t sha[32],uint8_t *md5){
    RWTask *w=ctx;
    if(!permitted(w)||!w->ops->hash_init(w->ctx,md5!=NULL))return false;
    for(unsigned at=0;at<bytes;){
        unsigned n=bytes-at<BR_CHUNK?bytes-at:BR_CHUNK;
        const uint8_t *block=w->block;
        if(memory){
            if(!checkpoint(w,n))return false;
            block=memory+at;
        }else{
            if(read_at(ctx,i,at,w->block,n)!=(int)n)return false;
            if(i==BR_LIVE&&!at){
                uint32_t word;
                if(n<sizeof word)return false;
                memcpy(&word,w->block,sizeof word);
                if(word!=0xbe57ec1cu)return false;
                memset(w->block,255,sizeof word); /* normalize only the scratch copy */
            }
        }
        if(!w->ops->hash_update(w->ctx,block,n))return false;
        at+=n;
    }
    return permitted(w)&&w->ops->hash_final(w->ctx,sha,md5);
}
static bool file_hash(void *ctx,unsigned i,uint8_t sha[32]){
    int n=size_of(ctx,i);
    if(n>0&&hash(ctx,i,NULL,(unsigned)n,sha,NULL))return true;
    /* The core's false "matches" also represents a legitimate mismatch.
     * Failed hashing must poison this attempt, not select another source. */
    RWTask *w=ctx;
    if(!w->failure)w->failure=RW_FAILED;
    return false;
}
static bool memory_hash(void *ctx,const void *p,unsigned n,uint8_t sha[32]){
    return p&&hash(ctx,0,p,n,sha,NULL);
}
static bool live_hash(void *ctx,unsigned n,uint8_t sha[32],uint8_t md5[16]){
    RWTask *w=ctx;
    uint32_t from=w->ops->ms(w->ctx);
    bool ok=n==w->io.table->ap_bytes&&hash(ctx,BR_LIVE,NULL,n,sha,md5);
    w->live_ms+=w->ops->ms(w->ctx)-from;
    return ok;
}
/* Will the rest be done in time? The rest: every replaced member read and written, then the whole set read back, and the
 * mount checks still to come. The file time per KiB comes from the file work so far, without the NOR pass and the mount
 * checks (a statfs walks a whole volume: its time says nothing about reading files); a mount check to come costs what one
 * has cost so far. All of it must fit one and a half times. KiB, and 1/64 ms. */
enum { RW_LATER_MOUNTS=5 };   /* the publication's, the retirement's two and the worker end's two */
static bool in_time(const RWTask *w,const RWEnter *e){
    uint32_t rest=e->rest_kb,elapsed=e->at_ms,done=e->moved_kb,other=w->live_ms+w->store->mount_ms;
    if(!done||elapsed>=RW_LIMIT_MS)return false;
    uint32_t files=elapsed>other?elapsed-other:0;
    uint32_t each=(files*64+done-1)/done;   /* under 2^24: elapsed is under the limit */
    uint32_t spare=(RW_LIMIT_MS-elapsed)/3*2;
    uint32_t mounts=w->store->mounts?w->store->mount_ms/w->store->mounts*RW_LATER_MOUNTS:0;
    if(mounts>=spare)return false;
    return !each||rest<=(spare-mounts)*64/each;
}
/* The last point where the old backup is still whole. Without a published manifest there is none to protect: an earlier
 * run was cut off in the window, and this one goes on under the ceiling. */
static bool enter(void *ctx,const BRPackage *p,unsigned replaced){
    RWTask *w=ctx;
    RWEnter e;memset(&e,0,sizeof e);
    e.room=rs_room(w->store,p,replaced);e.free_blocks=w->store->backup.free;
    int manifest=e.room?rs_size(w->store,BR_DEST+BR_MANIFEST):BR_ABSENT;
    if(w->store->first_error)return false;
    for(unsigned i=0;i<BR_MANIFEST;i++)e.rest_kb+=(p->member[i].bytes>>10)*(replaced&1u<<i?3:1)+3;
    e.whole=manifest!=BR_ABSENT;e.at_ms=since(w);e.moved_kb=w->store->moved>>10;e.live_ms=w->live_ms;
    e.ok=e.room&&(!e.whole||in_time(w,&e))&&permitted(w);
    if(w->ops->entering)w->ops->entering(w->ctx,&e);
    if(!e.ok)return false;
    w->enter_ms=e.at_ms;
    __atomic_store_n(&w->exposed,1,__ATOMIC_RELEASE);
    return true;
}
bool rw_service_init(RWTask **slot,RWTask *w,RSStore *s,const RWOps *ops,void *ctx,
                     const BRTable *table,const uint8_t build[32]){
    if(!slot||*slot||!w)return false;
    memset(w,0,sizeof *w);w->ops=ops;w->ctx=ctx;w->store=s;
    w->io=(BRIO){.ctx=w,.size=size_of,.get=read_at,.put=put,.sync=sync_file,.erase=erase,
        .replace=replace,.digest=file_hash,.idle=ready,.advertising=ready,
        .take_confirm=no_confirm,.sha256=memory_hash,.table=table,.live_hashes=live_hash,.enter=enter};
    br_init(&w->core,&w->io,build);
    *slot=w;
    return true;
}
/* The host walker supplies the outer entry of each live task. It owns the
 * iteration and scheduling exclusion. Do not retain the task or stop early. */
static void compare_entry(RWEntry entry,void *out){
    if(entry==rw_worker_entry)*(bool *)out=true;
}
bool rw_present(RWWalk walk,void *ctx){
    bool found=false;
    walk(ctx,compare_entry,&found);
    return found;
}
void *rw_worker_entry(void *ctx){
    RWTask *w=ctx;
    if(__atomic_exchange_n(&w->entered,1,__ATOMIC_ACQ_REL))return NULL;
    if(w->ops->started)w->ops->started(w->ctx);
    w->store->checkpoint=checkpoint;w->store->checkpoint_ctx=w;w->store->clock=clock_of;
    bool ok=checkpoint(w,0);
    if(ok)ok=rs_mounted(w->store);
    if(ok)ok=permitted(w)&&br_refresh(&w->core,true,NULL);
    if(!rs_finish_io(w->store))ok=false;
    if(ok&&!rs_mounted(w->store))ok=false;
    if(w->held&&!w->ops->release(w->ctx,RW_WAKE_ID))ok=false;
    w->held=false;
    w->store->checkpoint=NULL;w->store->clock=NULL;
    w->store->checkpoint_ctx=NULL;
    if(!permitted(w))ok=false;
    const RWOps *ops=w->ops;void *platform=w->ctx;
    unsigned result=ok?RW_VERIFIED:(w->failure?w->failure:RW_FAILED);
    RWEnd end={ok?RW_CURRENT:RW_INCOMPLETE,since(w),w->copied,result,w->store->first_error,w->live_ms,
               w->store->moved>>10,w->enter_ms,w->copied_ms,w->published_ms,w->store->got>>10,
               w->store->mount_ms,w->store->mounts,w->slept_ms};
    /* Last access to the task: the dispatcher can observe this even with no queue space. */
    finish(w,result);
    if(ops->ended)ops->ended(platform,&end);
    return NULL;
}
bool rw_launch(RWTask *w){
    if(rw_result(w)!=RW_WAIT||!w->ops->on_app(w->ctx)||!w->ops->app_ready(w->ctx)||
       w->store->transfer||!w->store->reserved||
       !w->io.table||w->store->first_error||rw_present(w->ops->walk,w->ctx))return false;
    w->start=w->ops->ms(w->ctx);
    unsigned expected=RW_WAIT;
    if(!__atomic_compare_exchange_n(&w->phase,&expected,RW_RUNNING,false,__ATOMIC_ACQ_REL,__ATOMIC_ACQUIRE))
        return false;
    w->store->reserved=false;
    w->core.reserved=true; /* transfer the durable attempt; do not increment twice */
    if(!w->ops->spawn(w->ctx,RW_STACK,RW_PRIORITY,rw_worker_entry,w)){
        finish(w,RW_FAILED);return false;
    }
    return true;
}
enum RWReport rw_report(RWTask *w){
    enum RWResult phase=rw_result(w);
    if(phase==RW_RUNNING){
        /* Only a report: the worker keeps its own limit, and a cancel from here could hit it just after it passed `enter`.
         * Admission stays closed until its thread is gone. */
        return (uint32_t)(w->ops->ms(w->ctx)-w->start)<limit(w)?RW_WRITING:RW_STALLED;
    }
    return phase==RW_VERIFIED?RW_CURRENT:RW_INCOMPLETE;
}
enum RWReport rw_status(RWTask *visible,RWWalk walk,void *ctx){
    if(visible&&rw_result(visible)==RW_RUNNING)return rw_report(visible);
    /* A replacement can be visible while the original worker is not. */
    if(rw_present(walk,ctx))return RW_WRITING;
    return visible?rw_report(visible):RW_UNKNOWN;
}
bool rw_admit(RSStore *store,const RWOps *ops,void *ctx){
    /* Stock eligibility and transfer ownership are separate from the
     * recovery veto. No pointer to a reporting block is needed. */
    if(!ops->on_app(ctx)||!ops->ordinary_ready||!ops->ordinary_ready(ctx)||
       store->transfer||rw_present(ops->walk,ctx))return false;
    store->transfer=true;
    return true;
}
bool rw_end_update(RSStore *store,const RWOps *ops,void *ctx){
    if(!ops->on_app(ctx)||!store->transfer)return false;
    store->transfer=false;
    return true;
}
