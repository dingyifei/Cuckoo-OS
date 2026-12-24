/* Host test of the backup refresh's stock side (src/recovery-v1/hooks.c) against stubs of stock 1.0.7.22, the lock's slot
 * and C1's platform calls (target.h). The flow, worker, storage and core are the real ones; the worker thread itself is not
 * run here (the model tests run it): a created worker is an entry in a fake task table, and its end is a stored result
 * plus the entry's removal, as the kernel does it. What is checked: stock's calls run exactly as often as without the
 * refresh (cleanup once per site A, the confirm's result unchanged, a start forwarded unless refused), admission asks the
 * task table only, no block or another task means stock only, and the [BRF] lines of lib/brfjudge.py. */
#include "hooks.h"
#include <assert.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
/* hooks.c reads stock's advertising byte through br_literal, which accepts AP RAM addresses only. */
static uint8_t Ready;
static void *test_literal(const uint8_t *ins){assert(ins==br_ready_ldr);return &Ready;}
#define br_literal test_literal
#include "../../src/recovery-v1/hooks.c"
#undef br_literal
#if defined(TIO_EMU_ONLY) && TIO_EMU_ONLY
#include "../../src/recovery-v1/fault.c"
#include <setjmp.h>
static jmp_buf Stalled;static unsigned Sleeps,SleepLimit;
#endif

/* ---------------------------------------------------------------- log */
static char Log[1<<16];static size_t LogAt;
void native_log(unsigned a,unsigned b,unsigned c,unsigned d,const char *f,...){
 (void)a;(void)b;(void)c;(void)d;va_list v;va_start(v,f);
 int n=vsnprintf(Log+LogAt,sizeof Log-LogAt,f,v);va_end(v);
 assert(n>0&&LogAt+(size_t)n+1<sizeof Log);LogAt+=(size_t)n;Log[LogAt++]='\n';Log[LogAt]=0;
}
static unsigned lines(const char *needle){unsigned n=0;for(const char *p=Log;(p=strstr(p,needle));p++)n++;return n;}
static void log_clear(void){LogAt=0;Log[0]=0;}

/* ---------------------------------------------------------------- stock */
static uint32_t Ms=20000,State=BR_REC_IDLE,Magic=BR_REC_MAGIC;static int Tid=81,ConfirmOk=1,WordFails;static unsigned WordReads,FailAt;   /* FailAt: only that word's read fails */
static unsigned Confirms,Cleanups,Inits,Starts,Locals,Replies,LastReply=9;static bool ConfirmInInit;
static uint8_t Ota[0x22190];
uint32_t stream_tick(void){return Ms;}
int td_gettid(void){return Tid;}
void *stream_memalign(size_t a,size_t n){void *p;assert(!posix_memalign(&p,a<8?8:a,n));return p;}
void stream_free(void *p){free(p);}
const uint8_t br_ready_ldr[4];
int re_word(unsigned at,uint32_t *out){
 WordReads++;if(WordFails||(FailAt&&at==FailAt))return 0;
 assert(at==BR_REC_MAGIC_AT||at==BR_REC_STATE_AT);*out=at==BR_REC_MAGIC_AT?Magic:State;return 1;
}
int re_confirm(void){Confirms++;if(ConfirmOk)State=BR_REC_IDLE;return ConfirmOk;}
static void unstage(void);
void re_cleanup(void){Cleanups++;unstage();}
/* Stock's boot resume: with advertising already up, a PEND record is confirmed inside it (the validation timer arm's
 * "handle immediately"), site A included. */
void re_service_init(void *ota){
 assert(ota==Ota);Inits++;
 if(ConfirmInInit&&(State==BR_REC_PEND||State==BR_REC_ADOP)){uint32_t r5=State;if(br_hook_confirm(r5))br_hook_confirm_cleanup();}
}
void re_start(void *ota,void *m){assert(ota==Ota&&m==&Starts);Starts++;}
void re_local(void *ota){assert(ota==Ota);Locals++;}
int re_reply(void *ota,int ok){assert(ota==Ota);Replies++;LastReply=(unsigned)ok;return 1;}
static void stock_confirm_pass(void){uint32_t r5=State;if(br_hook_confirm(r5))br_hook_confirm_cleanup();}

/* ---------------------------------------------------------------- the lock */
static bool HaveLock=true;static void *Slot;static TDDState Dump;static bool DumpMade;
void **lock_refresh_slot(void){return HaveLock?&Slot:NULL;}
void *lock_refresh_any(void){return HaveLock?Slot:NULL;}
void *lock_dump_any(void){return DumpMade?&Dump:NULL;}

/* ---------------------------------------------------------------- files: a few small ones in memory */
typedef struct {char name[64];uint8_t data[400];int n;bool used;} File;
static File Files[40];static int Fds[8],IoFails;
static File *find(const char *p){for(unsigned i=0;i<40;i++)if(Files[i].used&&!strcmp(Files[i].name,p))return Files+i;return NULL;}
static File *make(const char *p){assert(!find(p));for(unsigned i=0;i<40;i++)if(!Files[i].used){memset(Files+i,0,sizeof *Files);Files[i].used=true;snprintf(Files[i].name,64,"%s",p);return Files+i;}abort();}
static void put(const char *p,const void *d,int n){File *f=find(p);if(!f)f=make(p);memcpy(f->data,d,(size_t)n);f->n=n;}
static void counter_put(int c){if(c<0){File *f=find(rs_path(BR_ATTEMPTS));if(f)f->used=false;return;}uint8_t a[2]={(uint8_t)c,(uint8_t)~c};put(rs_path(BR_ATTEMPTS),a,2);}
static int counter_get(void){File *f=find(rs_path(BR_ATTEMPTS));return f&&f->n==2?f->data[0]:-1;}
static void stage(void){for(unsigned i=0;i<BR_MANIFEST;i++)put(rs_path(RS_STAGE+i),"s",1);}
static void unstage(void){for(unsigned i=0;i<BR_MANIFEST;i++){File *f=find(rs_path(RS_STAGE+i));if(f)f->used=false;}}
static unsigned retained(void){unsigned n=0;for(unsigned i=0;i<BR_MANIFEST;i++)n+=find(rs_path(i))!=NULL;return n;}
static unsigned Mounts;
static int v_mount(void *c,unsigned v,RSVolume *m){(void)c;(void)v;Mounts++;Ms+=40;m->type=RS_LITTLEFS;m->block=131072;m->free=26;return 0;}
static bool CounterFails;
static int v_size(void *c,const char *p){(void)c;if(IoFails||(CounterFails&&!strcmp(p,rs_path(BR_ATTEMPTS))))return -5;File *f=find(p);return f?f->n:BR_ABSENT;}
static int v_read(void *c,const char *p,unsigned off,void *o,unsigned n){(void)c;File *f=find(p);if(!f||off+n>(unsigned)f->n)return -5;memcpy(o,f->data+off,n);return (int)n;}
static char Reading[64];
static int v_open(void *c,const char *p){(void)c;if(!find(p))return -2;snprintf(Reading,64,"%s",p);return 99;}
static int v_fread(void *c,int fd,unsigned off,void *o,unsigned n,bool seek){(void)seek;assert(fd==99);return v_read(c,Reading,off,o,n);}
static int v_create(void *c,const char *p,unsigned fl,unsigned m){(void)c;(void)fl;(void)m;if(find(p))return -17;make(p);for(int i=0;i<8;i++)if(!Fds[i]){Fds[i]=(int)(find(p)-Files)+1;return i+3;}abort();}
static int v_write(void *c,int fd,const void *p,unsigned n){(void)c;File *f=Files+Fds[fd-3]-1;assert(f->n+(int)n<=400);memcpy(f->data+f->n,p,n);f->n+=(int)n;return (int)n;}
static int v_sync(void *c,int fd){(void)c;(void)fd;return 0;}
static int v_close(void *c,int fd){(void)c;if(fd==99){assert(Reading[0]);Reading[0]=0;return 0;}Fds[fd-3]=0;return 0;}
static int v_sync_existing(void *c,const char *p){(void)c;return find(p)?0:-2;}
static int v_unlink(void *c,const char *p){(void)c;File *f=find(p);if(!f)return BR_ABSENT;f->used=false;return 0;}
static int v_rename(void *c,const char *a,const char *b){(void)c;File *f=find(a);if(!f)return BR_ABSENT;if(find(b))return -17;snprintf(f->name,64,"%s",b);return 0;}
static int v_prepare(void *c){(void)c;return 0;}
static const RSVfs Vfs={v_mount,v_size,v_read,v_create,v_write,v_sync,v_close,v_sync_existing,v_unlink,v_rename,v_prepare,v_open,v_fread};

/* ---------------------------------------------------------------- C1's platform half (target.h), faked */
static RWEntry Table[64];static unsigned Spawns,Walks;static bool SpawnFails,NoHeap;
BRTarget *brt_alloc(void){if(NoHeap)return NULL;BRTarget *t=stream_memalign(8,sizeof *t);memset(t,0,sizeof *t);return t;}
const RSVfs *brt_vfs(void){return &Vfs;}
uint32_t brt_ms(void *c){(void)c;return Ms;}
void brt_sleep_ms(void *c,unsigned ms){
 (void)c;Ms+=ms;
#if defined(TIO_EMU_ONLY) && TIO_EMU_ONLY
 if(SleepLimit&&++Sleeps>=SleepLimit)longjmp(Stalled,1);   /* the only way out of a stall */
#endif
}
bool brt_vote(void *c,unsigned k,unsigned l,unsigned ms){(void)c;(void)k;(void)l;(void)ms;return true;}
bool brt_release(void *c,unsigned k){(void)c;(void)k;return true;}
bool brt_spawn(void *c,unsigned stack,unsigned prio,RWEntry e,void *arg){
 assert(stack==RW_STACK&&prio==RW_PRIORITY&&e==rw_worker_entry&&arg==&((BRTarget *)c)->task);
 Spawns++;if(SpawnFails)return false;Table[9]=e;return true;
}
/* A stand-in: the real one is target_test.c's. */
void brt_sha256_start(BRSha256 *s){memset(s,0,sizeof *s);}
void brt_sha256_add(BRSha256 *s,const void *p,size_t n){const uint8_t *b=p;while(n--){s->h[s->bytes%8]=s->h[s->bytes%8]*31u+*b++;s->bytes++;}}
void brt_sha256_end(BRSha256 *s,uint8_t out[32]){memcpy(out,s->h,32);}
void brt_started(void *c){(void)c;}
void brt_ended(void *c,const RWEnd *e){(void)c;(void)e;}
void brt_entering(void *c,const RWEnter *e){(void)c;(void)e;}
bool brt_live_read(void *c,unsigned o,void *p,unsigned n){(void)c;(void)o;(void)p;(void)n;return false;}
bool brt_hash_init(void *c,bool m){(void)c;(void)m;return false;}
bool brt_hash_update(void *c,const void *p,unsigned n){(void)c;(void)p;(void)n;return false;}
bool brt_hash_final(void *c,uint8_t s[32],uint8_t *m){(void)c;(void)s;(void)m;return false;}
static void *other(void *a){return a;}
void brt_walk(void *c,RWVisit visit,void *arg){(void)c;Walks++;for(unsigned i=0;i<64;i++)if(Table[i])visit(Table[i],arg);}
bool brt_worker_present(void){return rw_present(brt_walk,NULL);}
const BRTable br_image_table;

/* ---------------------------------------------------------------- helpers */
static BRTarget *block(void){return Slot;}
static void worker_ends(enum RWResult r){__atomic_store_n(&block()->task.phase,r,__ATOMIC_RELEASE);Table[9]=NULL;}
static void boot(uint32_t state,bool ready){
 memset(Files,0,sizeof Files);memset(Fds,0,sizeof Fds);memset(Table,0,sizeof Table);Table[3]=other;
 memset(Ota,0,sizeof Ota);memset(&Dump,0,sizeof Dump);
 Slot=NULL;HaveLock=true;DumpMade=false;State=state;Magic=BR_REC_MAGIC;Ready=ready;Tid=81;ConfirmOk=1;WordFails=IoFails=0;FailAt=0;
 Confirms=Cleanups=Inits=Starts=Locals=Replies=Spawns=0;LastReply=9;SpawnFails=NoHeap=ConfirmInInit=false;Ms+=100000;
 log_clear();
}
static void ticks(unsigned n){for(unsigned i=0;i<n;i++){Ms+=BR_POLL_MS;br_hook_tick(Slot);}}
static void remote(void){br_hook_remote_start(Ota,&Starts);}

static void no_block(void){
 /* No lock yet: stock only, everywhere; the table still refuses starts. */
 boot(BR_REC_PEND,true);HaveLock=false;stage();
 br_hook_service_init(Ota);assert(Inits==1&&!Slot);
 stock_confirm_pass();assert(Confirms==1&&Cleanups==1&&retained()==0&&!Spawns);
 ConfirmOk=0;assert(br_hook_confirm(BR_REC_PEND)==0);ConfirmOk=7;assert(br_hook_confirm(BR_REC_PEND)==7);
 br_hook_confirm_cleanup();assert(Cleanups==2);
 br_hook_tick(NULL);remote();br_hook_local_start(Ota);assert(Starts==1&&Locals==1&&!Replies);
 assert(br_refresh_status()==RW_UNKNOWN);
 Table[20]=rw_worker_entry;   /* a worker of an earlier binding: running, and starts are refused */
 assert(br_refresh_status()==RW_WRITING);
 remote();br_hook_local_start(Ota);assert(Starts==1&&Locals==1&&Replies==1&&LastReply==0);
 assert(lines("[BRF] admit ms=")==4&&lines("kind=remote present=1 verdict=refuse")==1&&lines("kind=local present=1 verdict=refuse")==1);
 assert(!lines("[BRF] boot")&&!lines("[BRF] retain"));
 /* A lock without a heap block for us: nothing. */
 boot(BR_REC_IDLE,true);NoHeap=true;br_hook_service_init(Ota);assert(Inits==1&&!Slot&&!Spawns);
 puts("PASS no block: stock only at every site, the table alone refuses starts, status running or not known");
}

static void fresh_confirm(bool inside){
 /* A PEND start: stock confirms at the first advertising (or inside the init when it is up already). */
 boot(BR_REC_PEND,inside);stage();ConfirmInInit=inside;
 br_hook_service_init(Ota);
 BRTarget *t=block();assert(t&&Inits==1&&hooks_of(t)->ota==Ota&&hooks_of(t)->app_tid==81);
 if(!inside){
  assert(!Confirms&&!lines("[BRF] boot")&&!Spawns);
  ticks(3);assert(!Spawns&&!lines("[BRF] status"));   /* PEND: nothing to decide before the confirm */
  Ready=1;stock_confirm_pass();
 }
 assert(Confirms==1&&Cleanups==1&&hooks_of(t)->flow.observed);
 assert(retained()==BR_MANIFEST&&counter_get()==1&&Spawns==1&&Table[9]==rw_worker_entry);
 assert(rw_result(&t->task)==RW_RUNNING&&t->task.core.reserved&&!t->store.reserved);
 assert(lines("[BRF] boot ms=")==1&&lines("grant=fresh attempts=absent")==1);
 assert(lines("[BRF] retain ms=")==1&&lines("moved=7/7 rc=0")==1);
 assert(lines("[BRF] reserve ms=")==1&&lines("attempts=absent->1 volatile=0")==1);
 assert(lines("[BRF] statfs ms=")==1&&lines("vol=data rc=0 us=40000")==1);   /* the app task asks one volume, once */
 assert(lines("walk ms=")==2&&lines("at=reserve present=0")==1&&lines("at=launch present=0")==1);
 assert(lines("[BRF] check ms=")==1&&lines("hold ms=")>=1&&lines("site=A us=")==1);
 /* While it runs: every new start refused before stock, by the table; continuations are not ours to see. */
 log_clear();remote();br_hook_local_start(Ota);
 assert(!Starts&&!Locals&&Replies==1&&LastReply==0&&lines("verdict=refuse")==2);
 ticks(1);assert(lines("at=tick present=1")==1&&lines("[BRF] status ms=")==1&&lines("value=1")==1);
 ticks(1);assert(lines("at=tick present=1")==2&&lines("[BRF] status")==1);   /* logged on change only */
 /* A second site A in this boot (or a marker retry): stock's cleanup only. */
 stage();br_hook_confirm_cleanup();assert(Cleanups==2&&Spawns==1&&lines("[BRF] retain")==0);
 assert(br_refresh_status()==RW_WRITING);
 worker_ends(RW_VERIFIED);
 log_clear();ticks(1);assert(lines("at=tick present=0")==1&&lines("value=2")==1);
 ticks(3);assert(!lines("present=1")&&lines("[BRF] walk")==1&&lines("[BRF] status")==1);   /* no more walks after a no */
 assert(br_refresh_status()==RW_UNKNOWN);   /* no longer in the table: the light check answers */
 remote();br_hook_local_start(Ota);assert(Starts==1&&Locals==1&&Replies==1);
 /* A repeated service init keeps the block, its result and its spent attempt. */
 br_hook_service_init(Ota);assert(block()==t&&Inits==2&&Spawns==1&&rw_result(&t->task)==RW_VERIFIED);
 printf("PASS fresh confirm (%s): grant fresh, seven retained, one counted attempt, one worker; starts refused while it is in the table, then stock's\n",
        inside?"inside the init":"at the first advertising");
}

static void published(const uint8_t build[32]);
static void confirm_rules(void){
 /* The confirm's result comes back unchanged; only a PEND -> idle success is a fresh grant. */
 boot(BR_REC_PEND,true);br_hook_service_init(Ota);BRHooks *h=hooks_of(block());
 ConfirmOk=0;assert(br_hook_confirm(BR_REC_PEND)==0&&!h->flow.observed);
 ConfirmOk=5;assert(br_hook_confirm(BR_REC_ADOP)==5&&!h->flow.observed);
 assert(br_hook_confirm(BR_REC_IDLE)==5&&!h->flow.observed);
 Tid=90;assert(br_hook_confirm(BR_REC_PEND)==5&&!h->flow.observed);   /* another task: stock only */
 stage();br_hook_confirm_cleanup();assert(Cleanups==1&&retained()==0&&!h->flow.confirm_seen);
 Tid=81;assert(br_hook_confirm(BR_REC_PEND)==5&&h->flow.observed);
 /* ADOP confirm, no counter: no reservation, no move, stock's cleanup once. */
 boot(BR_REC_ADOP,true);stage();br_hook_service_init(Ota);
 assert(br_hook_confirm(BR_REC_ADOP)==1);br_hook_confirm_cleanup();
 assert(Cleanups==1&&retained()==0&&!Spawns&&lines("grant=pend")==1&&lines("moved=0/7 rc=-1")==1);
 ticks(1);assert(!lines("[BRF] status"));   /* no worker in this start: the light check answers the phone */
 /* ADOP confirm with any counter and with this build's receipt: no worker, no counter write, stock's cleanup once. Advertising
  * already up (inside the init) or later. */
 for(int count=0;count<=3;count++)for(unsigned inside=0;inside<2;inside++){
  boot(BR_REC_ADOP,inside);stage();counter_put(count);published(build_id);ConfirmInInit=inside;br_hook_service_init(Ota);
  if(!inside){Ready=1;assert(br_hook_confirm(BR_REC_ADOP)==1);br_hook_confirm_cleanup();}
  ticks(3);remote();
  assert(Confirms==1&&Cleanups==1&&!Spawns&&counter_get()==count&&retained()==0&&hooks_of(block())->flow.adopted&&Starts==1&&!Replies);
 }
 /* A fresh confirm with a capped counter: the volatile grant, the counter untouched. */
 boot(BR_REC_PEND,true);stage();counter_put(3);br_hook_service_init(Ota);stock_confirm_pass();
 assert(Spawns==1&&counter_get()==3&&lines("attempts=3->3 volatile=1")==1);
 /* Retention stops at a taken name it cannot clear: reported, stock's cleanup still once, no worker. */
 boot(BR_REC_PEND,true);stage();IoFails=0;br_hook_service_init(Ota);
 put(rs_path(BR_VAD),"o",1);File *f=find(rs_path(RS_STAGE+BR_VAD));f->used=false;   /* the last stage member lost */
 stock_confirm_pass();assert(Cleanups==1&&!Spawns&&retained()==1&&lines("moved=0/7 rc=-1")==1);
 /* A failed creation: no worker in the table, admission stays stock's. */
 boot(BR_REC_PEND,true);stage();SpawnFails=true;br_hook_service_init(Ota);stock_confirm_pass();
 assert(Spawns==1&&Cleanups==1&&rw_result(&block()->task)==RW_FAILED);
 remote();assert(Starts==1&&!Replies);
 puts("PASS confirm: result unchanged, fresh only for PEND -> idle on the app task, ADOP, capped volatile grant, lost member, failed creation");
}

static void idle_boot(void){
 /* An idle record: wait for advertising, then reserve 0 -> 1 and launch from the LVGL timer. */
 boot(BR_REC_IDLE,false);counter_put(0);br_hook_service_init(Ota);
 assert(!Spawns&&lines("grant=idle attempts=0")==1&&!Cleanups);
 WordReads=0;ticks(2);assert(!Spawns&&!WordReads);   /* no record read (each one logs) while not advertised */
 Ready=1;ticks(1);assert(Spawns==1&&counter_get()==1&&lines("attempts=0->1 volatile=0")==1&&lines("site=tick")==1);
 /* Polled at most once a second. */
 unsigned w=Walks;Ms+=10;br_hook_tick(Slot);assert(Walks==w);
 /* A copy session open: the attempt is not spent while it lasts. */
 boot(BR_REC_IDLE,true);counter_put(1);DumpMade=true;Dump.session=5;br_hook_service_init(Ota);
 ticks(3);assert(!Spawns&&counter_get()==1&&!lines("[BRF] reserve"));
 Dump.session=0;Dump.open=1;ticks(1);assert(!Spawns);
 Dump.open=0;ticks(1);assert(Spawns==1&&counter_get()==2);
 /* A busy stock field or a pending reply: no attempt; the boot is decided and reports not complete. */
 for(unsigned i=0;i<RF_BUSY_COUNT+1;i++){
  static const uint32_t at[]={4,0x21cb0,0x21cb3,0x21cb4,0x21cc4,0x21cc5,0x21cc6,0x21cc7,0x21cf8,0x21cfb,0x21cfc,0x21cfd,BR_OTA_PENDING_REPLY+3};
  boot(BR_REC_IDLE,true);counter_put(0);Ota[at[i]]=1;br_hook_service_init(Ota);ticks(2);
  assert(!Spawns&&counter_get()==0&&!lines("[BRF] status"));
 }
 /* An unreadable record, or one without its magic, is not idle. */
 boot(BR_REC_IDLE,true);WordFails=1;counter_put(0);br_hook_service_init(Ota);ticks(2);assert(!Spawns&&lines("grant=none")==1);
 boot(BR_REC_IDLE,true);Magic=0;counter_put(0);br_hook_service_init(Ota);ticks(2);assert(!Spawns&&lines("grant=none")==1);
 /* A tick on another task, and a block the slot no longer holds (a replaced lock), do nothing. */
 boot(BR_REC_IDLE,true);counter_put(0);Ready=0;br_hook_service_init(Ota);Ready=1;
 Tid=7;ticks(2);assert(!Spawns);Tid=81;void *t=Slot;Slot=NULL;br_hook_tick(t);assert(!Spawns);Slot=t;ticks(1);assert(Spawns==1);
 puts("PASS idle boot: waits for advertising, a copy, busy stock fields and a positive record read; one poll a second on the app task");
}

static void settled_boot(void){
 /* An ordinary start with this build's receipt: no attempt, no write, no worker, no closed admission, also later. */
 struct {uint32_t tag;BRPackage p;uint32_t crc;} r;
 for(unsigned kind=0;kind<6;kind++){
  memset(&r,0,sizeof r);r.tag=0x42520200u+BR_PUBLISHED;
  if(kind==1)r.p.build[3]=1;   /* another build's */
  uint32_t c=~0u;const uint8_t *b=(const uint8_t *)&r;
  for(unsigned i=0;i<sizeof r-4;i++){c^=b[i];for(int j=0;j<8;j++)c=(c>>1)^((0u-(c&1u))&0xedb88320u);}
  r.crc=~c;if(kind==2)r.crc^=1;
  boot(kind==5?BR_REC_PEND:BR_REC_IDLE,kind!=4);counter_put(0);stage();
  put(rs_path(BR_PUBLISHED),&r,kind==3?(int)sizeof r-1:(int)sizeof r);
  br_hook_service_init(Ota);
  if(kind==5){stock_confirm_pass();assert(Spawns==1&&lines("grant=fresh")==1);continue;}   /* a new install asks for a full run */
  if(kind==4){assert(hooks_of(block())->flow.settled);Ready=1;}
  ticks(3);
  if(!kind||kind==4){
   assert(!Spawns&&counter_get()==0&&!Fds[0]&&lines("grant=settled attempts=0")==1&&!lines("[BRF] reserve")&&!lines("[BRF] status")&&!lines("[BRF] walk"));
   remote();assert(Starts==1&&!Replies);
  }else assert(Spawns==1&&counter_get()==1&&lines("grant=idle")==1);
 }
 puts("PASS settled start: this build's receipt means no attempt, no write and no worker; another build's, a damaged or a cut one doesn't");
}

/* The light check behind the status query: the probe's pass (tested in backup_probe_test.c) with this feature's `known` and
 * state, and every event that drops it. */
static int l_stat(void *c,const char *p,uint64_t *b){(void)c;File *f=find(p);if(!f)return TD_BK_ABSENT;*b=(uint64_t)f->n;return 0;}
static int l_read(void *c,const char *p,uint8_t *b,size_t cap,size_t *got){(void)c;File *f=find(p);if(!f)return TD_BK_ABSENT;*got=(size_t)f->n<cap?(size_t)f->n:cap;memcpy(b,f->data,*got);return 0;}
static bool l_volume(void *c,const char *p,uint64_t *t,uint64_t *a){(void)c;(void)p;*t=1<<24;*a=1<<20;return true;}
static uint32_t LightCost;static uint32_t l_clock(void *c){(void)c;return Ms+=LightCost;}
static unsigned light(TDBackupWord *w){
 unsigned busy=br_refresh_status();if(busy!=RW_UNKNOWN)return busy;
 TDBackupPass *p=br_light_pass();const TDBackupIO io={l_stat,l_read,l_volume,l_clock,br_light_known,NULL};if(!p)return RW_UNKNOWN;
 if(!td_backup_kept(&io,p,w)){if(!p->scratch)p->scratch=stream_memalign(8,TD_BK_SCRATCH);td_backup_step(&io,p,w);if(p->stage!=TD_BK_OPEN){stream_free(p->scratch);p->scratch=NULL;}}
 unsigned v=br_light_state(p,w);td_backup_refresh_put(w,v);br_query_log(w,7);return v;
}
static void published(const uint8_t build[32]){
 static const char man[]="[{\"Name\":\"nuttx_ap.bin\",\"BurnMode\":1},{\"Name\":\"nuttx_apc1.bin\",\"BurnMode\":1},{\"Name\":\"nuttx_audio.bin\",\"BurnMode\":1},"
  "{\"Name\":\"nuttx_bth.bin\",\"BurnMode\":1},{\"Name\":\"nuttx_ota.bin\",\"BurnMode\":1},{\"Name\":\"smf.json\",\"BurnMode\":2},{\"Name\":\"pil_algo_vad_demo.dll\",\"BurnMode\":2}]";
 static uint8_t erased[64];memset(erased,0xff,sizeof erased);
 struct {uint32_t tag;BRPackage p;uint32_t crc;} r;memset(&r,0,sizeof r);r.tag=0x42520200u+BR_PUBLISHED;memcpy(r.p.build,build,32);
 for(unsigned i=0;i<BR_MANIFEST;i++){r.p.member[i].bytes=20+i;put(rs_path(BR_DEST+i),erased,(int)(20+i));}
 put(rs_path(BR_DEST+BR_MANIFEST),man,(int)sizeof man-1);r.p.member[BR_MANIFEST].bytes=sizeof man-1;
 BRSha256 s;brt_sha256_start(&s);brt_sha256_add(&s,man,sizeof man-1);brt_sha256_end(&s,r.p.member[BR_MANIFEST].sha);
 uint32_t c=~0u;const uint8_t *b=(const uint8_t *)&r;for(unsigned i=0;i<sizeof r-4;i++){c^=b[i];for(int j=0;j<8;j++)c=(c>>1)^((0u-(c&1u))&0xedb88320u);}
 r.crc=~c;put(rs_path(BR_PUBLISHED),&r,(int)sizeof r);
}
static void light_tests(void){
 TDBackupWord w;uint8_t other_build[32];memcpy(other_build,build_id,32);other_build[0]^=1;
 boot(BR_REC_IDLE,true);counter_put(0);published(build_id);br_hook_service_init(Ota);BRHooks *h=hooks_of(block());
 assert(!Spawns&&h->flow.settled&&light(&w)==RW_CURRENT&&w.present==7&&h->pass.stage==TD_BK_DONE);
 assert(lines("[BRF] query ms=")==1&&lines("state=2 members=7 present=7 missing=0 failed=0 time=0 us=7000 prep_ms=0")==1);
 for(unsigned i=1;i<=30;i++){assert(light(&w)==RW_CURRENT&&lines("[BRF] query")==1+i/10);}   /* unchanged: every tenth */
 Tid=82;assert(!br_light_pass()&&light(&w)==RW_UNKNOWN);Tid=81;   /* another task: nothing of ours is touched */
 /* Unfinished: not known; every event drops it, done or not. */
 for(unsigned half=0;half<2;half++)for(unsigned why=0;why<4;why++){
  LightCost=half?300:0;(void)light(&w);assert(h->pass.stage==(half?TD_BK_OPEN:TD_BK_DONE)&&(h->pass.scratch!=NULL)==(half!=0));
  if(half)assert(br_light_state(&h->pass,&w)==RW_UNKNOWN&&(w.flags&TD_BK_TIME));
  if(why==0)remote();
  if(why==1)br_hook_local_start(Ota);
  if(why==2)(void)br_hook_confirm(BR_REC_IDLE);
  if(why==3){h->present=true;ticks(1);}                                           /* the worker has left the table */
  assert(!h->pass.stage&&!h->pass.scratch&&!h->pass.word.present);
 }
 LightCost=0;
 /* The same events on another task: that task leaves the pass alone, and the next query drops it. */
 for(unsigned why=0;why<3;why++){
  (void)light(&w);Tid=82;if(why==0)remote();if(why==1)br_hook_local_start(Ota);if(why==2)(void)br_hook_confirm(BR_REC_IDLE);
  assert(h->pass.stage==TD_BK_DONE&&h->stale);Tid=81;assert(br_light_pass()==&h->pass&&!h->pass.stage&&!h->stale);
 }
 /* A refused start changes nothing, so it keeps the result; a worker in the table is the answer itself. */
 (void)light(&w);Table[9]=rw_worker_entry;remote();assert(h->pass.stage==TD_BK_DONE&&light(&w)==RW_WRITING);Table[9]=NULL;
 /* Not this build's set: a size, the manifest, a file gone, another build's receipt, none. */
 for(unsigned why=0;why<5;why++){
  published(build_id);light_drop(block());
  if(why==0)find(rs_path(BR_DEST+BR_AUDIO))->n++;
  if(why==1){char *m=strstr((char *)find(rs_path(BR_DEST+BR_MANIFEST))->data,"audio.bin\",\"BurnMode\":1");assert(m);m[sizeof "audio.bin\",\"BurnMode\":"-1]='2';}   /* the same size, still a list of seven */
  if(why==2)find(rs_path(BR_DEST+BR_VAD))->used=false;
  if(why==3)published(other_build);
  if(why==4)find(rs_path(BR_PUBLISHED))->used=false;
  unsigned v=light(&w);assert(v==RW_INCOMPLETE);
 }
 /* Before the confirm of a new install nothing is said; its launch drops the pass. */
 boot(BR_REC_PEND,false);published(other_build);stage();br_hook_service_init(Ota);h=hooks_of(block());assert(light(&w)==RW_UNKNOWN&&w.present==7&&h->pass.stage==TD_BK_DONE);
 Ready=1;stock_confirm_pass();assert(Spawns==1&&!h->pass.stage&&light(&w)==RW_WRITING);
 /* A repeated install of this build: its receipt and all sizes fit, but the worker ended otherwise. That stands for the whole
  * start; a verified end leaves the answer to the light check again. */
 for(unsigned result=RW_VERIFIED;result<=RW_FAILED;result++){
  boot(BR_REC_PEND,true);published(build_id);stage();br_hook_service_init(Ota);stock_confirm_pass();assert(Spawns==1);
  worker_ends((enum RWResult)result);
  LightCost=300;assert(light(&w)==(result==RW_VERIFIED?RW_UNKNOWN:RW_INCOMPLETE));LightCost=0;   /* at once, before any pass is done */
  for(unsigned i=0;i<3;i++){if(i)ticks(2);assert(light(&w)==(result==RW_VERIFIED?RW_CURRENT:RW_INCOMPLETE));}
 }
 /* This build's receipt and every size fit; what the last attempt left in the counter decides. */
 static const struct {int count,tmp;bool fails;unsigned spawns;bool settled;} left[]={
  {0,-1,false,0,true},{-1,-1,false,0,true},                        /* a whole run; user data reset */
  {1,-1,false,1,false},{2,-1,false,1,false},{3,-1,false,0,false},  /* an attempt failed or was cut: again, until the cap */
  {-1,0,false,1,false},{-1,1,false,1,false},{-1,2,false,1,false},{-1,3,false,0,false},   /* cut inside the counter's replacement */
  {-2,-1,false,0,false},{1,-1,true,0,false}};                      /* malformed; unreadable */
 for(unsigned i=0;i<sizeof left/sizeof *left;i++){
  boot(BR_REC_IDLE,false);published(build_id);CounterFails=left[i].fails;
  if(left[i].count==-2)put(rs_path(BR_ATTEMPTS),"\1\1",2);else counter_put(left[i].count);
  if(left[i].tmp>=0)put(rs_path(BR_ATTEMPTS_TMP),(uint8_t[]){(uint8_t)left[i].tmp,(uint8_t)~left[i].tmp},2);
  br_hook_service_init(Ota);h=hooks_of(block());assert(h->flow.settled==left[i].settled);
  assert(light(&w)==(left[i].settled?RW_CURRENT:RW_UNKNOWN));      /* before advertising: the refresh may still come */
  Ready=1;ticks(2);assert(Spawns==left[i].spawns);
  if(Spawns)assert(!h->pass.stage&&!h->pass.scratch);   /* the pass of the query above is gone with the launch */
  if(Spawns){assert(light(&w)==RW_WRITING);worker_ends(RW_FAILED);ticks(1);}
  assert(light(&w)==(left[i].settled?RW_CURRENT:RW_INCOMPLETE)&&w.present==7);CounterFails=false;
 }
 puts("PASS light check: verified only for this build's receipt, manifest and sizes; dropped at a transfer, the confirm, the worker's start and end");
}

static void stall(void){
 /* The reader computes stalled from the launch time and never stops the worker; the table still refuses. */
 boot(BR_REC_IDLE,true);counter_put(0);br_hook_service_init(Ota);ticks(1);assert(Spawns==1);
 BRTarget *t=block();log_clear();
 Ms+=RW_LIMIT_MS;ticks(1);assert(lines("value=5")==1&&!t->task.cancel);
 remote();assert(!Starts&&Replies==1);assert(br_refresh_status()==RW_STALLED);
 /* Lost block (a replaced lock), worker still in the table: running. Worker gone: not known. */
 Slot=NULL;assert(br_refresh_status()==RW_WRITING);Table[9]=NULL;assert(br_refresh_status()==RW_UNKNOWN);
 /* The worker's own veto: stock's mode byte or a pending reply, each alone, and nothing else. */
 assert(!should_stop(t));Ota[4]=1;assert(should_stop(t));Ota[4]=0;
 for(unsigned k=0;k<4;k++){Ota[0x22184+k]=1;assert(should_stop(t));Ota[0x22184+k]=0;}
 Ota[0x21cb0]=1;assert(!should_stop(t));Ota[0x21cb0]=0;
 puts("PASS stall: stalled after the limit, only a report, refused until the worker leaves the table, running or not known without the block");
}

static void store_lines(void){
 /* The store's own calls through the block's table: each record and the manifest are named with the call's result. */
 boot(BR_REC_IDLE,false);br_hook_service_init(Ota);BRTarget *t=block();const RSVfs *v=t->store.ops;log_clear();
 put(rs_path(BR_RECORD_TMP),"r",1);put(rs_path(BR_RECORD_TMP+1),"r",1);put(rs_path(BR_TEMP),"m",1);
 assert(v->unlink(t,rs_path(BR_DEST+BR_MANIFEST))==BR_ABSENT&&lines("[BRF] manifest ms=")==1&&lines("op=remove rc=-2")==1);
 assert(!v->rename(t,rs_path(BR_RECORD_TMP),rs_path(BR_RECORD))&&lines("[BRF] record ms=")==1&&lines("which=data rc=0")==1);
 assert(!v->rename(t,rs_path(BR_RECORD_TMP+1),rs_path(BR_RECORD+1))&&lines("which=ota rc=0")==1);
 assert(!v->rename(t,rs_path(BR_TEMP),rs_path(BR_DEST+BR_MANIFEST))&&lines("op=publish rc=0")==1);
 assert(!v->unlink(t,rs_path(BR_DEST+BR_MANIFEST))&&lines("op=remove rc=0")==1&&!find(rs_path(BR_DEST+BR_MANIFEST)));
 assert(v->rename(t,rs_path(BR_TEMP),rs_path(BR_DEST+BR_MANIFEST))==BR_ABSENT&&lines("op=publish rc=-2")==1&&!hooks_of(t)->moved);
 put(rs_path(BR_PUBLISH_TMP),"p",1);assert(v->unlink(t,rs_path(BR_PUBLISHED))==BR_ABSENT&&lines("[BRF] receipt ms=")==1);
 assert(!v->rename(t,rs_path(BR_PUBLISH_TMP),rs_path(BR_PUBLISHED))&&!v->unlink(t,rs_path(BR_PUBLISHED))&&lines("[BRF] receipt ms=")==3);
 puts("PASS store lines: each record, the manifest's and the receipt's removal and publication, with the call's own result");
}

static void short_worker(void){
 /* A worker that ends before the first poll: the table is still asked once after its end. */
 boot(BR_REC_IDLE,true);counter_put(0);br_hook_service_init(Ota);assert(Spawns==1);worker_ends(RW_VERIFIED);
 log_clear();ticks(3);assert(lines("[BRF] walk")==1&&lines("at=tick present=0")==1&&lines("value=2")==1);
 puts("PASS short worker: the table is asked once after its end");
}

static void copy_gate(void){
 boot(BR_REC_IDLE,true);unsigned w=Walks;assert(!br_copy_question()&&Walks==w+1&&!lines("at=copy"));   /* a no isn't logged */
 Table[30]=rw_worker_entry;assert(br_copy_question()&&lines("at=copy present=1")==1);
 puts("PASS copy gate question: the task table, a yes logged");
}

/* The update-busy getters (refresh.h): a truth table over stock's busy words and the boot record, the settle window after a
 * PEND -> idle confirm, and proof that a call changes nothing: the block, the store, the files, the service object, the log,
 * the task table and stock's counters are the same before and after, and the record is read exactly as often as stated. */
typedef struct {BRHooks h;BRTarget t;File f[40];uint8_t ota[sizeof Ota];RWEntry table[64];size_t log;unsigned walks,mounts,spawns,calls[6];} Snap;
static Snap *snap(Snap *s){
 memset(s,0,sizeof *s);BRTarget *t=block();
 if(t){memcpy(&s->t,t,sizeof *t);memcpy(&s->h,hooks_of(t),sizeof s->h);}
 memcpy(s->f,Files,sizeof Files);memcpy(s->ota,Ota,sizeof Ota);memcpy(s->table,Table,sizeof Table);s->log=LogAt;s->walks=Walks;s->mounts=Mounts;s->spawns=Spawns;
 unsigned c[6]={Confirms,Cleanups,Inits,Starts,Locals,Replies};memcpy(s->calls,c,sizeof c);
 return s;
}
static bool (*const Getter[2])(void)={br_update_busy_cheap,br_update_busy};
/* One call of getter g (0 cheap, 1 full): its answer, with nothing changed and reads record reads made. */
static bool ask(unsigned g,unsigned reads){
 static Snap a,b;snap(&a);unsigned r=WordReads;
 bool busy=Getter[g]();
 snap(&b);assert(!memcmp(&a,&b,sizeof a)&&WordReads==r+reads);
 return busy;
}
/* Both getters: cheap answers want_cheap with no record read; full answers want_full with full_reads record reads. */
static void both(bool want_cheap,bool want_full,unsigned full_reads){
 assert(ask(0,0)==want_cheap);assert(ask(1,full_reads)==want_full);
}
static void busy_getters(void){
 static const struct {uint32_t at;uint8_t bytes;} f[RF_BUSY_COUNT]=BR_OTA_BUSY;
 /* No block, or another task: busy, nothing read. */
 boot(BR_REC_IDLE,true);HaveLock=false;br_hook_service_init(Ota);assert(!Slot);both(true,true,0);
 boot(BR_REC_IDLE,true);NoHeap=true;br_hook_service_init(Ota);assert(!Slot);both(true,true,0);
 boot(BR_REC_IDLE,false);br_hook_service_init(Ota);assert(Slot);
 Tid=82;both(true,true,0);Tid=81;
 hooks_of(block())->ota=NULL;both(true,true,0);hooks_of(block())->ota=Ota;   /* no service object */
 /* All clear and an idle record: not busy; the full one reads both record words. */
 both(false,false,2);
 /* Each busy field alone, each of its bytes, nonzero: both busy, no record read. The pending reply word's four bytes too. */
 for(unsigned i=0;i<RF_BUSY_COUNT;i++)for(unsigned k=0;k<f[i].bytes;k++)for(unsigned v=1;v<256;v+=254){
  Ota[f[i].at+k]=(uint8_t)v;both(true,true,0);Ota[f[i].at+k]=0;
 }
 assert(f[0].at==4&&f[0].bytes==1&&f[2].at==0x21cb2&&f[2].bytes==2);   /* RF_MODE first; the halfword covered byte by byte */
 for(unsigned k=0;k<4;k++){Ota[BR_OTA_PENDING_REPLY+k]=1;both(true,true,0);Ota[BR_OTA_PENDING_REPLY+k]=0;}
 /* Bytes beside the fields mean nothing to either. */
 Ota[3]=Ota[5]=Ota[0x21cb1]=Ota[0x21cb5]=Ota[BR_OTA_PENDING_REPLY+4]=0xff;both(false,false,2);
 Ota[3]=Ota[5]=Ota[0x21cb1]=Ota[0x21cb5]=Ota[BR_OTA_PENDING_REPLY+4]=0;
 /* A record that isn't positively idle: cheap doesn't see it, full does. Bad magic stops after the first word. */
 State=BR_REC_PEND;both(false,true,2);
 State=BR_REC_ADOP;both(false,true,2);
 State=0x12345678;both(false,true,2);
 State=BR_REC_IDLE;Magic=0;both(false,true,1);Magic=BR_REC_MAGIC;
 WordFails=1;both(false,true,1);WordFails=0;
 FailAt=BR_REC_MAGIC_AT;both(false,true,1);FailAt=BR_REC_STATE_AT;both(false,true,2);FailAt=0;   /* each word's read failing alone */
 both(false,false,2);
 /* sha(22): an erased record (never written; stock's reader calls it idle) is idle for full, after two reads. An erased magic
  * with any other state, or with a failed state read, stays busy; so does any magic but OTAV and erased. */
 Magic=0xffffffffu;State=0xffffffffu;both(false,false,2);
 State=BR_REC_PEND;both(false,true,2);State=BR_REC_ADOP;both(false,true,2);State=0;both(false,true,2);State=0x12345678;both(false,true,2);
 State=0xffffffffu;FailAt=BR_REC_STATE_AT;both(false,true,2);FailAt=BR_REC_MAGIC_AT;both(false,true,1);FailAt=0;
 Magic=0xfffffffeu;both(false,true,1);Magic=0x5641544fu;both(false,true,1);   /* one bit off erased; OTAV's bytes the other way round */
 Magic=BR_REC_MAGIC;State=BR_REC_IDLE;
 /* The erased record behind each earlier busy reason: still busy, nothing read beyond what that reason reads. */
 Magic=State=0xffffffffu;Ota[4]=2;both(true,true,0);Ota[4]=0;Tid=82;both(true,true,0);Tid=81;
 hooks_of(block())->ota=NULL;both(true,true,0);hooks_of(block())->ota=Ota;Magic=BR_REC_MAGIC;State=BR_REC_IDLE;
 /* A busy field with a bad record: busy, and the record isn't read. */
 State=BR_REC_PEND;Ota[4]=2;both(true,true,0);Ota[4]=0;State=BR_REC_IDLE;
 assert(!lines("[BRF] walk at=copy"));
 puts("PASS update busy truth table: each busy byte and the pending reply busy for both; PEND, ADOP, other, bad magic, failed read (either word) busy for full only; an erased record (both words 0xffffffff) idle for full, erased magic with any other state or a failed state read busy; no block, no service object or another task busy with no read");

 /* The settle window: a PEND start confirmed (with site A's own work after it, statfs time included). */
 boot(BR_REC_PEND,false);stage();br_hook_service_init(Ota);BRHooks *h=hooks_of(block());
 both(false,true,2);assert(!h->flow.observed);   /* the new image before its confirm: the record alone */
 Ready=1;uint32_t at=Ms;stock_confirm_pass();assert(Confirms==1&&h->flow.observed&&h->confirm_ms==at&&Ms>at);
 Ms=at+BR_SETTLE_MS-1;both(false,true,0);   /* 1999 ms: busy, no record read */
 Ms=at+BR_SETTLE_MS;both(false,false,2);    /* 2000 ms: the record decides, and it is idle */
 Ms=at+BR_SETTLE_MS+60000;both(false,false,2);
 /* A cache-marker retry re-entering the confirm with idle moves no time. */
 Ms+=5;assert(br_hook_confirm(BR_REC_IDLE)==1&&h->confirm_ms==at);both(false,false,2);
 /* The window over the clock's wrap. */
 boot(BR_REC_PEND,true);Ms=0xffffffffu-500;stage();br_hook_service_init(Ota);h=hooks_of(block());
 at=Ms;stock_confirm_pass();assert(h->flow.observed&&h->confirm_ms==at);
 Ms=at+BR_SETTLE_MS-1;assert(Ms<at);both(false,true,0);Ms=at+BR_SETTLE_MS;both(false,false,2);
 Ms=20000;
 /* No window: a failed confirm (the record stays PEND), an ADOP confirm, a confirm on another task. */
 boot(BR_REC_PEND,true);br_hook_service_init(Ota);h=hooks_of(block());ConfirmOk=0;
 assert(br_hook_confirm(BR_REC_PEND)==0&&!h->flow.observed&&!h->confirm_ms);both(false,true,2);
 boot(BR_REC_ADOP,true);br_hook_service_init(Ota);h=hooks_of(block());
 assert(br_hook_confirm(BR_REC_ADOP)==1&&!h->flow.observed&&!h->confirm_ms);both(false,false,2);
 boot(BR_REC_PEND,true);br_hook_service_init(Ota);h=hooks_of(block());Tid=82;
 assert(br_hook_confirm(BR_REC_PEND)==1);Tid=81;assert(!h->flow.observed&&!h->confirm_ms);both(false,false,2);
 puts("PASS update busy window: 1999 ms after this boot's PEND -> idle confirm busy, 2000 ms not, also over the clock's wrap; none after a failed, ADOP or other-task confirm; no call changes anything");
}

#if defined(TIO_EMU_ONLY) && TIO_EMU_ONLY
static void knob(void){
 /* One worker-thread write through the block's table, with each knob file. The app task's counter write never meets it. */
 static const struct {const char *text;int want;} k[]={{NULL,1},{"stall\n",0},{"stall",0},{"error\n",-RS_IO},{"error",-RS_IO},{"erro",1},{"other\n",1},{"errors\n",1},{"hangw",1},{"failw\n",1}};
 for(unsigned i=0;i<sizeof k/sizeof *k;i++){
  boot(BR_REC_IDLE,true);counter_put(1);if(k[i].text)put(BR_FAULT_PATH,k[i].text,(int)strlen(k[i].text));
  br_hook_service_init(Ota);ticks(1);assert(Spawns==1&&counter_get()==2&&!lines("[BRF] fault"));   /* the reservation was written */
  BRTarget *t=block();const RSVfs *v=t->store.ops;int fd=v->create(t,"/w",14,0644);assert(fd>=0);
  Tid=82;Sleeps=0;SleepLimit=400;volatile bool stalled=false;int got=99;
  if(!setjmp(Stalled))got=v->write(t,fd,"x",1);else stalled=true;
  SleepLimit=0;
  if(!k[i].want){
   assert(stalled&&find("/w")->n==0&&lines("[BRF] fault ms=")==1&&lines("tid=82 knob=stall")==1);
   Tid=81;ticks(1);assert(lines("value=5")==1&&!t->task.cancel);remote();assert(!Starts&&Replies==1);   /* 400 s later: stalled, starts refused */
  }else{
   assert(!stalled&&got==k[i].want&&find("/w")->n==(got==1)&&lines("knob=error")==(got<0)&&!t->task.exposed);   /* hangw and failw: not yet */
   assert(v->write(t,fd,"y",1)==k[i].want&&lines("[BRF] fault")==(got<0));   /* every later write too, one line */
  }
  assert(!k[i].text||find(BR_FAULT_PATH));   /* the file stays for the next boot */
 }
 /* hangw, failw: from the first member write after the old manifest's removal on. */
 for(unsigned fails=0;fails<2;fails++){
  boot(BR_REC_IDLE,true);counter_put(1);put(BR_FAULT_PATH,fails?"failw":"hangw\n",fails?5:6);br_hook_service_init(Ota);ticks(1);
  BRTarget *t=block();const RSVfs *v=t->store.ops;int fd=v->create(t,"/w",14,0644);assert(fd>=0);Tid=82;
  t->store.file=BR_RECORD_TMP;assert(v->write(t,fd,"a",1)==1);
  t->store.file=BR_DEST;assert(v->write(t,fd,"b",1)==1);              /* a member, but the manifest is still there */
  t->task.exposed=1;t->store.file=BR_TEMP;assert(v->write(t,fd,"c",1)==1&&!lines("[BRF] fault"));
  t->store.file=BR_DEST+BR_AUDIO;Sleeps=0;SleepLimit=400;volatile bool stalled=false;
  if(!setjmp(Stalled))assert(v->write(t,fd,"d",1)==-RS_IO);else stalled=true;
  SleepLimit=0;assert(stalled==!fails&&find("/w")->n==3&&lines("[BRF] fault ms=")==1&&lines(fails?"knob=failw":"knob=hangw")==1);
  if(fails){t->store.file=BR_TEMP;assert(v->write(t,fd,"e",1)==-RS_IO&&lines("[BRF] fault")==1);}   /* and every one after it */
  Tid=81;
 }
 puts("PASS knob: the worker's first write stalls for ever or fails, by the file, read once; the app task's writes don't meet it");
}
#endif

int main(void){
 no_block();
 fresh_confirm(false);
 fresh_confirm(true);
 confirm_rules();
 idle_boot();
 settled_boot();
 light_tests();
 stall();
 store_lines();
 short_worker();
 copy_gate();
 busy_getters();
#if defined(TIO_EMU_ONLY) && TIO_EMU_ONLY
 knob();
#endif
 return 0;
}
