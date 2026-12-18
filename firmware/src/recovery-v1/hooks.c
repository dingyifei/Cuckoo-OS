/* The backup refresh's hooks on stock 1.0.7.22: see hooks.h for the five sites and the rules they follow.
 * Every start decision runs on the task that bound the block (the app task that runs the update dispatcher and the LVGL
 * timers); a hook on another task, or with no block, does exactly what stock does. The [BRF] lines are the emulator jobs'
 * contract (lane D, lib/brfjudge.py LINES); "us" values have the resolution of stream_tick, whole milliseconds. */
#include "hooks.h"
#include "dispatch.h"
#if defined(TIO_EMU_ONLY) && TIO_EMU_ONLY
#include "fault.h"
#endif
#include "../dump-v1/dump_core.h"
#include "../diagnostics-v1/diagnostics.h"
#include <string.h>
#ifndef TMG4_INPUT_SHA_BYTES
#define TMG4_INPUT_SHA_BYTES {0}
#endif
static const uint8_t build_id[32]=TMG4_INPUT_SHA_BYTES;   /* the running build's identity (build.py stamp_text) */
#define BRF(event,format,...) native_log(1,0,0,0,"[BRF] " event " ms=%u tid=%d " format,stream_tick(),td_gettid(),__VA_ARGS__)
/* The worker's report goes into the status record as it is. */
_Static_assert((int)RW_WRITING==TD_RF_RUNNING&&(int)RW_CURRENT==TD_RF_VERIFIED&&(int)RW_OLDER==TD_RF_OLDER&&
               (int)RW_INCOMPLETE==TD_RF_NOT_COMPLETE&&(int)RW_STALLED==TD_RF_STALLED&&(int)RW_UNKNOWN==TD_RF_NOT_KNOWN,
               "RWReport is TDBackupRefresh 1 to 6");
enum { BR_C_ABSENT=RF_COUNTER_ABSENT, BR_C_BAD=RF_COUNTER_BAD, BR_POLL_MS=1000, BR_SETTLE_MS=2000 };

static BRHooks *hooks_of(const BRTarget *t){return t?t->service:NULL;}
static bool on_app(void *ctx){BRHooks *h=hooks_of(ctx);return h&&td_gettid()==h->app_tid;}
/* Reachable means: the lock's slot holds this very block. A replaced LockCtl has an empty slot, so its block is gone. */
static bool reachable(const BRTarget *t){return t&&lock_refresh_any()==t;}

/* ---------------------------------------------------------------- stock state, app task */
static enum RFRecord record_of(uint32_t state){
 return state==BR_REC_IDLE?RF_IDLE:state==BR_REC_PEND?RF_PEND:state==BR_REC_ADOP?RF_ADOP:RF_UNKNOWN;
}
/* Only a positive read: both words read, the magic present. -1 alone is not idle (stock's own reader returns it also when
 * the magic is missing). */
static enum RFRecord record_now(void){
 uint32_t magic=0,state=0;
 if(!re_word(BR_REC_MAGIC_AT,&magic)||magic!=BR_REC_MAGIC||!re_word(BR_REC_STATE_AT,&state))return RF_UNKNOWN;
 return record_of(state);
}
static bool advertised(void){
 const uint8_t *ready=br_literal(br_ready_ldr);
 return ready&&__atomic_load_n(ready,__ATOMIC_ACQUIRE);
}
static uint32_t field(const uint8_t *ota,uint32_t at,unsigned bytes){
 uint32_t v=0;for(unsigned i=0;i<bytes;i++)v|=(uint32_t)((const volatile uint8_t *)ota)[at+i]<<8*i;
 return v;
}
static const struct {uint32_t at;uint8_t bytes;} ota_busy[RF_BUSY_COUNT]=BR_OTA_BUSY;   /* sample() and the busy getters */
static RFView sample(void *ctx){
 BRHooks *h=hooks_of(ctx);RFView v;memset(&v,0,sizeof v);
 if(!h||!h->ota){v.record=RF_UNKNOWN;return v;}
 v.advertised=advertised();
 if(!v.advertised&&h->flow.init_seen){v.record=RF_UNKNOWN;return v;}   /* the poll's wait for advertising: not available either
                                                                          way, and each record read writes two stock log lines */
 v.record=record_now();
 for(unsigned i=0;i<RF_BUSY_COUNT;i++)v.busy[i]=field(h->ota,ota_busy[i].at,ota_busy[i].bytes)!=0;
 v.pending_reply=field(h->ota,BR_OTA_PENDING_REPLY,4);
 return v;
}
/* Ruling 4: a session or an open segment. The session words are the UI thread's, which is this one. */
static bool copy_active(void *ctx){
 (void)ctx;const TDDState *d=lock_dump_any();
 return d&&(d->session||__atomic_load_n(&d->open,__ATOMIC_ACQUIRE));
}

/* ---------------------------------------------------------------- the counter, for the log only */
/* The attempt counter as the store will read it, through the same file calls but without the store, so this read can
 * neither set the store's first error nor change a file. BR_C_BAD: malformed, or any read error. */
static int counter(BRTarget *t){
 BRHooks *h=hooks_of(t);const char *path=rs_path(BR_ATTEMPTS);uint8_t a[2];
 int n=h->vfs.size(t,path);
 if(n==BR_ABSENT)return BR_C_ABSENT;
 if(n!=2||h->vfs.read_at(t,path,0,a,2)!=2||a[0]>3||(a[0]^a[1])!=255)return BR_C_BAD;
 return a[0];
}
static const char *counter_text(int c){
 static const char *const text[]={"bad","absent","0","1","2","3"};   /* BR_C_BAD, BR_C_ABSENT, 0..3 */
 return c==BR_C_BAD?text[0]:c==BR_C_ABSENT?text[1]:text[2+c];
}

/* ---------------------------------------------------------------- the file calls the store uses */
/* App thread (the retention and the attempt counter) and worker thread (the rest), never both at once: the app thread's last
 * file call comes before the worker is created. The lines name what the store did; the store checks the result itself. */
static bool is(const char *path,unsigned id){return !strcmp(path,rs_path(id));}
static int file_rename(void *ctx,const char *from,const char *to){
 BRHooks *h=hooks_of(ctx);int rc=h->rename(ctx,from,to);
 if(!rc)for(unsigned i=0;i<BR_MANIFEST;i++)if(is(from,RS_STAGE+i)){h->moved++;break;}
 if(is(to,BR_RECORD)||is(to,BR_RECORD+1))BRF("record","which=%s rc=%d",is(to,BR_RECORD)?"data":"ota",rc);
 else if(is(to,BR_DEST+BR_MANIFEST))BRF("manifest","op=publish rc=%d",rc);
 else if(is(to,BR_PUBLISHED))BRF("receipt","op=publish rc=%d",rc);
 return rc;
}
/* A statfs walks the whole volume; every one is logged with its time, the one on the app task at a reservation too. */
static int file_mount(void *ctx,unsigned vol,RSVolume *v){
 uint32_t from=stream_tick();int rc=hooks_of(ctx)->mount(ctx,vol,v);
 BRF("statfs","vol=%s rc=%d us=%u",vol==RS_OTA?"ota":"data",rc,(stream_tick()-from)*1000u);
 return rc;
}
static int file_unlink(void *ctx,const char *path){
 int rc=hooks_of(ctx)->unlink(ctx,path);
 if(is(path,BR_DEST+BR_MANIFEST))BRF("manifest","op=remove rc=%d",rc);   /* -2: there was none */
 if(is(path,BR_PUBLISHED))BRF("receipt","op=remove rc=%d",rc);
 return rc;
}

/* ---------------------------------------------------------------- the worker's platform half (RWOps) */
static bool app_ready(void *ctx){
 return on_app(ctx)&&reachable(ctx)&&!copy_active(ctx)&&rf_available(sample(ctx));
}
/* Worker thread: a veto only, from plain reads of stock's busy words. Admission is closed while the worker runs, so
 * stock's mode byte or a pending reply here means something went past it. */
static bool should_stop(void *ctx){
 BRHooks *h=hooks_of(ctx);
 return !h||!h->ota||field(h->ota,4,1)||field(h->ota,BR_OTA_PENDING_REPLY,4);
}
static const RWOps br_ops={BRT_RWOPS_PLATFORM,.app_ready=app_ready,.should_stop=should_stop,.on_app=on_app,
 .ordinary_ready=NULL};

/* ---------------------------------------------------------------- the dispatcher's stock half (RFOps), app task */
static void reserve_line(BRTarget *t){
 BRHooks *h=hooks_of(t);
 if(h->reserve_logged||!t->store.attempted||!(t->store.reserved||t->task.core.reserved))return;
 h->reserve_logged=true;int after=counter(t);
 BRF("reserve","attempts=%s->%s volatile=%u",counter_text(h->before),counter_text(after),(unsigned)(after==h->before));
}
static void stock_cleanup(void *ctx){
 BRTarget *t=ctx;BRHooks *h=hooks_of(t);
 BRF("retain","moved=%u/7 rc=%d",h->moved,h->moved==BR_MANIFEST?0:t->store.first_error?-(int)t->store.first_error:-1);
 reserve_line(t);
 re_cleanup();
}
/* The backup's files may change from here on, or have changed: what the status probe found so far is about other files. */
static void light_drop(BRTarget *t){
 BRHooks *h=hooks_of(t);
 __atomic_store_n(&h->stale,false,__ATOMIC_RELEASE);
 if(h->pass.scratch)stream_free(h->pass.scratch);
 memset(&h->pass,0,sizeof h->pass);
}
/* From stock's calls, whatever task they come on: the pass itself belongs to the app task. */
static void light_stale(void){
 BRTarget *t=lock_refresh_any();if(!t)return;
 if(on_app(t))light_drop(t);else __atomic_store_n(&hooks_of(t)->stale,true,__ATOMIC_RELEASE);
}
static bool launch(void *ctx){
 BRTarget *t=ctx;reserve_line(t);light_drop(t);
 BRF("walk","at=launch present=%u",(unsigned)brt_worker_present());
 bool created=rw_launch(&t->task);
 hooks_of(t)->present=created;   /* so the poll asks the table at least once more, also after a worker that has ended by then */
 return created;
}
static bool reserve_ready(void *ctx){
 BRTarget *t=ctx;BRHooks *h=hooks_of(t);
 if(!on_app(t)||!reachable(t))return false;
 bool present=brt_worker_present();
 BRF("walk","at=reserve present=%u",(unsigned)present);
 h->before=counter(t);
 return !present;
}
/* This build's own receipt on the backup volume: one size and one read, no statfs. Anything else, a read error too, is "no". */
static bool receipt(BRTarget *t,BRPackage *p){
 BRHooks *h=hooks_of(t);const char *path=rs_path(BR_PUBLISHED);uint8_t raw[BR_RECEIPT_BYTES];
 return h->vfs.size(t,path)==(int)sizeof raw&&h->vfs.read_at(t,path,0,raw,sizeof raw)==(int)sizeof raw&&
        br_receipt_fits(raw,sizeof raw,build_id,p);
}
/* And no attempt that began and didn't end well: the counter, as the init has just read it (h->before), is 0, or there is
 * none because the user data was reset. A cut inside the counter's own replacement leaves it absent too, with the count in
 * the temporary file: not settled. */
static bool settled(void *ctx){
 BRTarget *t=ctx;BRHooks *h=hooks_of(t);
 if(!rf_counter_settled(h->before,h->before!=BR_C_ABSENT||h->vfs.size(t,rs_path(BR_ATTEMPTS_TMP))==BR_ABSENT))return false;   /* the temporary is looked at only for an absent counter */
 return receipt(t,&h->receipt);
}
static const RFOps flow_ops={.sample=sample,.stock_cleanup=stock_cleanup,.launch_reserved=launch,
 .reserve_ready=reserve_ready,.copy_active=copy_active,.settled=settled};

/* One flow step: the startup check's time when this step decided the boot (a reservation, or none). */
static void decided(BRHooks *h,bool was,uint32_t from){
 if(h->checked||was||!(h->flow.consumed||h->flow.blocked))return;
 h->checked=true;BRF("check","us=%u",(stream_tick()-from)*1000u);
}
static bool undecided(const BRHooks *h){return !h->flow.consumed&&!h->flow.blocked;}

/* ---------------------------------------------------------------- binding, at the update service's init */
static BRTarget *bind(void *ota){
 BRHooks *h=stream_memalign(8,sizeof *h);if(!h)return NULL;
 BRTarget *t=brt_alloc();if(!t){stream_free(h);return NULL;}
 memset(h,0,sizeof *h);t->service=h;h->ota=ota;h->app_tid=td_gettid();h->before=BR_C_BAD;
 h->vfs=*brt_vfs();h->rename=h->vfs.rename;h->vfs.rename=file_rename;h->unlink=h->vfs.unlink;h->vfs.unlink=file_unlink;
 h->mount=h->vfs.mount;h->vfs.mount=file_mount;
#if defined(TIO_EMU_ONLY) && TIO_EMU_ONLY
 h->write=h->vfs.write;h->vfs.write=br_fault_write;
#endif
 rs_init(&t->store,&h->vfs,t);
 RWTask *none=NULL;
 if(!rw_service_init(&none,&t->task,&t->store,&br_ops,t,&br_image_table,build_id))return NULL;   /* not reached: none is empty */
 rf_new_boot(&h->flow,&flow_ops,t,&t->store);
 return t;
}
/* The boot line, once per block, where this boot's grant is decided: after stock's init for an idle (or unreadable) record,
 * at site A for a record that was PEND or ADOP at the init, so a confirming start reads "fresh" (and "pend" when its
 * confirm was not a PEND -> idle one). A start that never reaches site A prints none. */
static void boot_line(BRHooks *h,const char *grant,int attempts){
 if(h->booted)return;
 h->booted=true;BRF("boot","grant=%s attempts=%s",grant,counter_text(attempts));
}
/* Bind before stock's init: with advertising already up, the init confirms and reaches site A inside itself. A later init
 * keeps the block it finds (its attempt flag and result); an empty slot gets a new one. A slot that cannot be reached
 * (no lock yet, or a displaced anchor) means no refresh in this boot: stock only. */
void br_hook_service_init(void *ota){
 uint32_t from=stream_tick();
 void **slot=lock_refresh_slot();
 BRTarget *t=slot?__atomic_load_n((BRTarget **)slot,__ATOMIC_ACQUIRE):NULL;
 if(slot&&!t&&(t=bind(ota))!=NULL)__atomic_store_n((BRTarget **)slot,t,__ATOMIC_RELEASE);
 uint32_t ours=stream_tick()-from;
 re_service_init(ota);
 BRHooks *h=hooks_of(t);
 if(!h||!on_app(t))return;
 from=stream_tick();bool was=!undecided(h);
 enum RFRecord record=RF_UNKNOWN;int before=BR_C_BAD;
 if(!h->booted){record=record_now();h->before=before=counter(t);}   /* before rf_after_idle_init can reserve */
 rf_after_idle_init(&h->flow);
 if(record!=RF_PEND&&record!=RF_ADOP)boot_line(h,h->flow.settled?"settled":h->flow.init_seen?"idle":"none",before);   /* PEND, ADOP: at site A */
 decided(h,was,from);
 BRF("hold","site=init us=%u",(ours+stream_tick()-from)*1000u);
}

/* ---------------------------------------------------------------- the confirm and site A */
int br_hook_confirm(uint32_t previous_state){
 int ok=re_confirm();
 BRTarget *t=lock_refresh_any();BRHooks *h=hooks_of(t);
 light_stale();
 if(h&&on_app(t)){
  bool was=h->flow.observed;(void)rf_observe_confirm(&h->flow,record_of(previous_state),ok);
  if(!was&&h->flow.observed)h->confirm_ms=stream_tick();   /* this boot's PEND -> idle: br_update_busy's settle window */
 }
 return ok;
}
void br_hook_confirm_cleanup(void){
 BRTarget *t=lock_refresh_any();BRHooks *h=hooks_of(t);
 if(!h||!on_app(t)||h->flow.confirm_seen){re_cleanup();return;}   /* stock's cleanup, also on a second pass */
 uint32_t from=stream_tick();bool was=!undecided(h);
 if(!h->booted)boot_line(h,h->flow.observed?"fresh":"pend",counter(t));
 h->moved=0;
 rf_confirm_site(&h->flow,true);   /* calls stock_cleanup above exactly once, on every path */
 decided(h,was,from);
 BRF("hold","site=A us=%u",(stream_tick()-from)*1000u);
}

/* ---------------------------------------------------------------- new starts: the task table only */
static void refuse_remote(void *ota){(void)re_reply(ota,0);}   /* stock's negative type 4 reply, no cleanup */
static void refuse_local(void *ota){(void)ota;}                /* stock drops a duplicate the same way: log, return */
void br_hook_remote_start(void *ota,void *message){
 uint32_t from=stream_tick();
 bool refused=re_transfer_busy(brt_walk,NULL,refuse_remote,ota);
 BRF("walk","at=start present=%u",(unsigned)refused);
 BRF("admit","kind=remote present=%u verdict=%s",(unsigned)refused,refused?"refuse":"stock");
 BRF("hold","site=start us=%u",(stream_tick()-from)*1000u);
 if(!refused){light_stale();re_start(ota,message);}
}
void br_hook_local_start(void *ota){
 uint32_t from=stream_tick();
 bool refused=re_transfer_busy(brt_walk,NULL,refuse_local,ota);
 BRF("walk","at=start present=%u",(unsigned)refused);
 BRF("admit","kind=local present=%u verdict=%s",(unsigned)refused,refused?"refuse":"stock");
 BRF("hold","site=start us=%u",(stream_tick()-from)*1000u);
 if(!refused){light_stale();re_local(ota);}
}

/* ---------------------------------------------------------------- report */
/* Ruling 3 point 6: the block's own report when it is reachable (stalled computed by the reader, for the limit
 * that holds then: rw_report), "running" for a worker in the table without one, else "not known". present: the task
 * table's answer just taken. The RWReport values are the TDBackupRefresh values 1 to 6. */
static unsigned report(BRTarget *t,bool present){
 if(t&&rw_result(&t->task)==RW_RUNNING)return rw_report(&t->task);
 if(present)return RW_WRITING;
 return t&&rw_result(&t->task)!=RW_WAIT?rw_report(&t->task):RW_UNKNOWN;   /* no worker in this start: nothing known from one */
}
unsigned br_refresh_status(void){
 BRTarget *t=lock_refresh_any();bool present=brt_worker_present();
 /* A worker of this start that has ended in anything but a verified set has the last word in it: it hashed, the light check
  * only looks at sizes. */
 return present||(t&&rw_result(&t->task)!=RW_VERIFIED)?report(t,present):RW_UNKNOWN;
}
TDBackupPass *br_light_pass(void){
 BRTarget *t=lock_refresh_any();if(!on_app(t))return NULL;
 if(__atomic_load_n(&hooks_of(t)->stale,__ATOMIC_ACQUIRE))light_drop(t);
 return &hooks_of(t)->pass;
}
/* By name, as the manifest lists them. */
static unsigned member_of(const char *name,size_t n){
 for(unsigned i=0;i<BR_MANIFEST;i++){
  const char *path=rs_path(BR_DEST+i)+sizeof "/mnt/nand_ota/"-1;size_t k=0;
  while(k<n&&path[k]&&path[k]==name[k])k++;
  if(k==n&&!path[k])return i;
 }
 return BR_MANIFEST;
}
bool br_light_known(void *ctx,const char *name,size_t n,const uint8_t *data,uint64_t bytes){
 (void)ctx;BRTarget *t=lock_refresh_any();if(!on_app(t))return false;
 BRPackage *p=&hooks_of(t)->receipt;
 if(name){unsigned i=member_of(name,n);return i<BR_MANIFEST&&p->member[i].bytes==bytes;}
 if(!receipt(t,p)||p->member[BR_MANIFEST].bytes!=bytes)return false;
 BRSha256 s;uint8_t sha[32];brt_sha256_start(&s);brt_sha256_add(&s,data,(size_t)bytes);brt_sha256_end(&s,sha);
 return !memcmp(sha,p->member[BR_MANIFEST].sha,sizeof sha);
}
unsigned br_light_state(const TDBackupPass *pass,const TDBackupWord *word){
 if(!pass||word->flags&(TD_BK_TIME|TD_BK_UNSURE|TD_BK_ADOPT_OWED|TD_BK_ADOPTING|TD_BK_TOO_BIG))return TD_RF_NOT_KNOWN;
 BRHooks *h=hooks_of(lock_refresh_any());
 BRTarget *t=lock_refresh_any();
 if(!h||undecided(h))return TD_RF_NOT_KNOWN;   /* this start's refresh may still come */
 /* Names and sizes alone never say "verified": the last attempt must have ended well, in this start or before it. */
 unsigned value=pass->match&&(h->flow.settled||rw_result(&t->task)==RW_VERIFIED)?TD_RF_VERIFIED:TD_RF_NOT_COMPLETE;
 return value;
}
void br_query_log(const TDBackupWord *w,uint32_t ms){
 BRTarget *t=lock_refresh_any();if(!on_app(t))return;
 BRHooks *h=hooks_of(t);unsigned state=td_backup_refresh(w),time=(w->flags&TD_BK_TIME)!=0;
 /* At most 32 members (TD_BK_MEMBERS_MAX): 6 bits each. Bit 31: there was a line. */
 uint32_t now=1u<<31|state<<28|time<<27|(uint32_t)w->members<<18|(uint32_t)w->present<<12|(uint32_t)w->missing<<6|w->failed;
 if(now==h->query&&++h->query_same<10)return;
 h->query=now;h->query_same=0;
 BRF("query","state=%u members=%u present=%u missing=%u failed=%u time=%u us=%u prep_ms=%u",state,(unsigned)w->members,
     (unsigned)w->present,(unsigned)w->missing,(unsigned)w->failed,time,(unsigned)ms*1000u,(unsigned)h->pass.prep);
}
bool br_copy_question(void){
 bool present=brt_worker_present();
 if(present)BRF("walk","at=copy present=%u",1u);   /* asked at every command and each second of a long copy: only a yes is logged */
 return present;
}

/* ---------------------------------------------------------------- is an update under way? (refresh.h), app task only */
/* Plain reads of stock's busy words, as sample() takes them: the mode byte, the eleven other busy fields, the pending reply. */
static bool ota_fields_busy(const uint8_t *ota){
 for(unsigned i=0;i<RF_BUSY_COUNT;i++)if(field(ota,ota_busy[i].at,ota_busy[i].bytes))return true;
 return field(ota,BR_OTA_PENDING_REPLY,4)!=0;
}
/* This boot's block, when the caller is on the task that bound it; else NULL, and both getters answer busy. */
static BRHooks *busy_block(void){
 BRTarget *t=lock_refresh_any();BRHooks *h=hooks_of(t);
 return h&&h->ota&&on_app(t)?h:NULL;
}
bool br_update_busy_cheap(void){
 BRHooks *h=busy_block();
 return !h||ota_fields_busy(h->ota);
}
/* The record, last: the only reads that write stock log lines (one [ota_validation] read_word line set per word). Idle is
 * record_now()'s positive idle (magic OTAV, state idle) or a fully erased record (both words read, both 0xffffffff): a record
 * stock never wrote, which stock's own reader calls idle ("get_state end magic=0xffffffff state=idle reason=no_magic", SEEN in
 * the emulator, job 14-sha1-emu4's ring). Busy: a failed read of either word, OTAV with PEND, ADOP or any other state, any other
 * magic, an erased magic with a state that isn't erased. 0x20 is read first, 0x24 only for OTAV or an erased magic: an idle or
 * erased record costs two reads, another magic or a failed first read one. record_now() and the refresh keep the strict reading:
 * for them an erased record is not idle. */
bool br_update_busy(void){
 BRHooks *h=busy_block();
 if(!h||ota_fields_busy(h->ota))return true;
 if(h->flow.observed&&(uint32_t)(stream_tick()-h->confirm_ms)<BR_SETTLE_MS)return true;   /* stock's cleanup after the confirm */
 uint32_t magic=0,state=0;
 if(!re_word(BR_REC_MAGIC_AT,&magic)||(magic!=BR_REC_MAGIC&&magic!=0xffffffffu))return true;
 if(!re_word(BR_REC_STATE_AT,&state))return true;   /* a failed read is not idle */
 return magic==BR_REC_MAGIC?record_of(state)!=RF_IDLE:state!=0xffffffffu;
}

/* ---------------------------------------------------------------- the poll, on the lock's LVGL timer */
void br_hook_tick(void *state){
 BRTarget *t=state;BRHooks *h=hooks_of(t);
 if(!h||!on_app(t)||!reachable(t))return;
 uint32_t now=stream_tick();
 if(h->polled&&(uint32_t)(now-h->poll_ms)<BR_POLL_MS)return;
 h->polled=true;h->poll_ms=now;
 bool was=!undecided(h);
 rf_poll(&h->flow);
 if(!was&&!undecided(h)){decided(h,was,now);BRF("hold","site=tick us=%u",(stream_tick()-now)*1000u);}
 /* The table is asked while the worker may be in it, until it answers no once after the end. */
 bool running=rw_result(&t->task)==RW_RUNNING,present=false;
 if(running||h->present){
  present=brt_worker_present();h->present=present;
  if(!present)light_drop(t);   /* it has ended */
  BRF("walk","at=tick present=%u",(unsigned)present);
 }
 if(rw_result(&t->task)==RW_WAIT&&!present)return;   /* no worker in this start (yet): the light check answers the phone's question */
 unsigned value=report(t,present);
 if(!h->status_logged||value!=h->status){h->status_logged=true;h->status=(uint8_t)value;BRF("status","value=%u",value);}
}
