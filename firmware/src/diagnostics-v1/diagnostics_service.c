#include "diagnostics_service.h"
#include "command.h"
#include "native_light.h"
#include "runtime_native.h"
#if TD_STOCK_10611
#include "../btc-fallback-v1/btc_fallback.h"
#endif
#include "backup_probe.h"
#include "wear_probe.h"
#include "../recovery-v1/refresh.h"
#include "../navigation-runtime-v1/menu9.h"
#include <string.h>
#define TD_MESSAGE 0x54444731u
#ifndef TMG4_INPUT_SHA_BYTES
#define TMG4_INPUT_SHA_BYTES {0}
#endif
static const uint8_t build_sha[32]=TMG4_INPUT_SHA_BYTES;
/* Build identity across stock bases. The status record stays TDG1 v2 with build TD_BUILD_TMG6 ("TMG6") on every base:
 * a phone refuses any other build value, any caps bit it does not know and a nonzero byte in 232..251 without bit 17
 * (C38 and older know TMG24's bits; C39 and later know TD_BITS_KNOWN), so the record carries no base field. The base is told apart by
 * build_sha (the build identity, which hashes stockBase, stockZIP and stockAP) and by stock's own SW_VER/BUILD_VER,
 * which our image does not change. TD_CAPS_BUILT is the caps this image really has: TD_CAPS_SENT by default, a subset
 * on a port image whose feature lanes are not all ported (-DTD_CAPS_BUILT=...). A subset is accepted by every
 * phone that knows TD_CAPS_SENT; a superset could never be, which the assertion keeps out. State bits (TD_STATE_*) are
 * set after the mask. */
#ifndef TD_CAPS_BUILT
#define TD_CAPS_BUILT TD_CAPS_SENT
#endif
_Static_assert((TD_CAPS_BUILT&~TD_CAPS_SENT)==0,"TD_CAPS_BUILT must be a subset of what the phone that goes on first accepts");
typedef struct {TDDiagnostics d;TDLightOwner owner;TNNavSlot *slot;void *timer;uint32_t command_seq;uint64_t nand_total,nand_available;bool nand_valid;} Control;
extern void *stream_memalign(size_t,size_t),stream_free(void *),*stream_timer_create(void (*)(void *),uint32_t,void *);
extern void stream_timer_delete(void *),*nav_monitors(void),*nav_link(void *);
extern uint32_t stream_tick(void);
extern bool nav_bonded(void *),nav_business_idle(void);
extern int nav_connection(unsigned),td_gettid(void),tdp_rnlink_send(unsigned,const uint8_t *,unsigned,void *),tap_fs_statfs(const char *,void *);
extern void *nav_ensure_menu(void *);
/* The backup status word's file calls, all read only: stat, fopen "rb", fread, ferror, feof, fclose, statfs and errno. */
extern int stock_stat(const char *,void *),*tap_fs_errno(void),tap_fs_ferror(void *),tap_fs_feof(void *),tap_fs_fclose(void *);
extern void *tap_fs_fopen(const char *,const char *);
extern size_t tap_fs_fread(void *,size_t,size_t,void *);
extern const char *nav_top_app(void);
#if TIO_BOARD
extern bool tb_guard_off(void);   /* board-emu-v2/tb_guard.c: this boot's guard decision exists and is off */
#endif
static void *ptr(void *p,unsigned off){return p?*(void **)((uint8_t *)p+off):NULL;}
static void *manager(void){return tio_view_manager();}
static bool paired(void){void *m=nav_monitors(),*l=m?nav_link(m):NULL;return l&&nav_bonded(l)&&nav_connection(TIO_STOCK_LINK_CONNECTED)!=0;}
static bool launcher(void){const char *s=nav_top_app();const char *n="com.rayneo.liteos.launcher";if(!s)return false;for(unsigned i=0;i<32;i++){if(s[i]!=n[i])return false;if(!n[i])return true;}return false;}
static void emit(const TDSample *sample){
 uint8_t raw[TD_WIRE_BYTES],out[640];if(!td_encode(sample,raw,sizeof raw))return;
 static const char prefix[]="{\"cmd\":\"turbo_diagnostics_v1\",\"payload\":{\"data\":\"",suffix[]="\"}}",hex[]="0123456789abcdef";
 enum{len=sizeof prefix-1+2*TD_WIRE_BYTES+sizeof suffix-1};_Static_assert(len==564&&len+7==571&&len+7<sizeof out,"bounded TMG4 reply");
 unsigned pos=0;out[pos++]=8;out[pos++]=1;out[pos++]=16;out[pos++]=6;out[pos++]=26;out[pos++]=(len&127)|128;out[pos++]=len>>7;
 memcpy(out+pos,prefix,sizeof prefix-1);pos+=sizeof prefix-1;for(unsigned i=0;i<TD_WIRE_BYTES;i++){out[pos++]=hex[raw[i]>>4];out[pos++]=hex[raw[i]&15];}memcpy(out+pos,suffix,sizeof suffix-1);pos+=sizeof suffix-1;(void)tdp_rnlink_send(TIO_STOCK_RNLINK_BUSINESS,out,pos,NULL);
}
static uint32_t clock_ms(void *unused){(void)unused;return stream_tick();}
static bool nand(uint64_t *total,uint64_t *available){uint32_t words[16]={0};return !tap_fs_statfs("/mnt/nand_data",words)&&td_nand_metrics(words,sizeof words,total,available);}
/* ---- the backup status word (backup_probe.c): the stock file calls behind its I/O table ---- */
#define STAT_WORDS 40u   /* more than stock's struct stat (0x68 bytes) */
static int bk_stat(void *ctx,const char *path,uint64_t *bytes){
 (void)ctx;uint32_t w[STAT_WORDS]={0};if(stock_stat(path,w))return *tap_fs_errno()==2?TD_BK_ABSENT:-1;
 memcpy(bytes,(const uint8_t *)w+TIO_STOCK_STAT_BYTES,sizeof *bytes);return 0;
}
static int bk_read(void *ctx,const char *path,uint8_t *buf,size_t cap,size_t *got){
 (void)ctx;*got=0;void *f=tap_fs_fopen(path,"rb");if(!f)return *tap_fs_errno()==2?TD_BK_ABSENT:-1;
 bool ok=true;while(*got<cap){size_t n=tap_fs_fread(buf+*got,1,cap-*got,f);if(n>cap-*got||tap_fs_ferror(f)){ok=false;break;}*got+=n;if(!n||tap_fs_feof(f))break;}
 if(tap_fs_fclose(f))ok=false;return ok?0:-1;
}
typedef struct {bool valid;uint64_t total,available;} BkData;   /* ctx: /mnt/nand_data as this query has just read it, so it is not walked twice */
static bool bk_volume(void *ctx,const char *path,uint64_t *total,uint64_t *available){
 const BkData *data=ctx;if(path[sizeof "/mnt/nand_"-1]=='d'){if(!data->valid)return false;*total=data->total;*available=data->available;return true;}
 uint32_t w[16]={0};return !tap_fs_statfs(path,w)&&td_nand_metrics(w,sizeof w,total,available);
}
static uint32_t bk_clock(void *ctx){(void)ctx;return stream_tick();}
/* Only inside an explicit status query whose gate passed (tgr_runtime_allowed: no OTA running, bonded, connected), on the
 * launcher's executor. The pass is the backup refresh's (recovery-v1/hooks.c), which drops it when the files may have changed;
 * its heap scratch lives until the pass is done. Without one: this call only. A failed allocation reports UNSURE, reads
 * nothing. Returns the state for the word. */
static unsigned backup_word(TDBackupWord *out,BkData *data){
 TDBackupPass once,*pass=br_light_pass();bool kept=pass!=NULL;if(!kept){memset(&once,0,sizeof once);pass=&once;}
 const TDBackupIO io={bk_stat,bk_read,bk_volume,bk_clock,kept?br_light_known:NULL,data};
 if(!td_backup_kept(&io,pass,out)){
  if(!pass->scratch)pass->scratch=stream_memalign(8,TD_BK_SCRATCH);
  td_backup_step(&io,pass,out);
  if((!kept||pass->stage!=TD_BK_OPEN)&&pass->scratch){stream_free(pass->scratch);pass->scratch=NULL;}
 }
 return br_light_state(kept?pass:NULL,out);
}
static void enrich(TDSample *s,const Control *c){
 memcpy(s->build_sha,build_sha,32);tgr_runtime_snapshot(s);
 /* Drop caps this image does not carry; the detent then follows the caps the way td_decode checks it. */
 s->caps&=TD_CAPS_BUILT;if(!(s->caps&TD_CAP_KNOB_DETENT))s->detent=(s->caps&TD_CAP_MENU_CAROUSEL)?TK_DETENT_RAW:TK_DETENT_LEGACY;
#if TIO_BOARD
 if(tb_guard_off())s->caps&=~(TD_CAP_BOARD|TD_CAP_SCREENSHOT);   /* not !tb_guard_on(): before the decision both count as there */
#endif
#if TD_STOCK_10611
 if(btcfb_in_use())s->caps|=TD_STATE_OWN_BTC;
#endif
 if(c&&c->nand_valid){s->extension_valid|=TD_EXT_NAND;s->nand_total=c->nand_total;s->nand_available=c->nand_available;}
}
static void discard(Control *c){if(!c)return;if(c->slot)c->slot->diagnostics=NULL;if(c->timer)stream_timer_delete(c->timer);stream_free(c);}
static void tick(void *timer){
 Control *c=*(Control **)((uint8_t *)timer+TIO_STOCK_TIMER_USER);if(!c)return;if(td_gettid()!=c->owner.owner_tid)return;
 uint32_t now=stream_tick();if(!paired()||!launcher()||!nav_business_idle()||!td_active(&c->d,now)){discard(c);return;}
 TDSample s;if(td_sample(&c->d,now,true,td_stock_light,clock_ms,&c->owner,&s)){enrich(&s,c);emit(&s);}if(!c->d.enabled)discard(c);
}
void td_slot_destroy(TNNavSlot *slot){if(slot&&slot->diagnostics)discard(slot->diagnostics);}
TIOImageResult td_file_receive(const TIONativeFile *f,TIOCopyEnqueue enqueue){
 static const char name[]="turbo-diagnostics.tdg";if(!f||memcmp(f->filename,name,sizeof name))return TIO_FOREIGN;TDCommand q;if(f->complete!=1||f->received!=f->declared||!td_command_decode(f->data,f->received,&q))return TIO_BAD_SIZE;
 if(!enqueue)return TIO_UI_FAILED;TIONativeMessage m={.id=TD_MESSAGE,.data=f->data,.bytes=f->received,.release=NULL};return enqueue(TIO_STOCK_QUEUE_LAUNCHER,&m)==0?TIO_OK:TIO_BUSY;
}
bool td_message_is_ours(const TIONativeMessage *m){return m&&m->id==TD_MESSAGE;}
static void reply_query(void *app,Control *c,TDCommand q,bool gate){
 TDSample s;memset(&s,0,sizeof s);s.build=TD_BUILD_TMG6;s.session=q.session;s.sequence=q.sequence;s.tick_ms=stream_tick();s.kind=q.op==TDQ_STATUS?TD_STATUS:TD_CALIBRATION;s.caps=TD_CAPS_SENT;s.detent=TK_DETENT_DEFAULT;s.calibration_result=gate?TK_OK:TK_BLOCKED;
 TDBackupWord backup;bool have_backup=false;TDWearWord wear;bool have_wear=false;
 if(gate&&q.op==TDQ_STATUS){
  if(c){c->nand_valid=false;c->nand_total=c->nand_available=0;}
  /* One-shot RAM scratch is fixed-size heap state, not a new timer/controller. */
  TDDiagnostics *d=stream_memalign(8,sizeof *d);if(!d)s.calibration_result=TK_UNAVAILABLE;else{
   td_init(d,TD_BUILD_TMG6);TDLightOwner owner={td_gettid()};uint32_t began=stream_tick();td_stock_light(&owner,d);s.probe_ms=stream_tick()-began;s.valid=d->valid;memcpy(s.values,d->values,sizeof s.values);stream_free(d);if(s.probe_ms>10)s.flags=1;
  }
  uint64_t total,available;BkData data;data.valid=nand(&total,&available);   /* no "={0}": it becomes a call to __aeabi_memclr8, which the module does not have */
  if(data.valid){data.total=total;data.available=available;s.extension_valid|=TD_EXT_NAND;s.nand_total=total;s.nand_available=available;if(c){c->nand_total=total;c->nand_available=available;c->nand_valid=true;}}
  unsigned refresh=br_refresh_status();
  /* While the worker is there the files are its own: not looked at, and nothing said about them. */
  if(refresh==TD_RF_RUNNING||refresh==TD_RF_STALLED){memset(&backup,0,sizeof backup);backup.flags=TD_BK_TIME;}
  else{unsigned light=backup_word(&backup,&data);if(refresh==TD_RF_NOT_KNOWN)refresh=light;}   /* never over what the worker found */
  td_backup_refresh_put(&backup,refresh);have_backup=true;
  br_query_log(&backup,stream_tick()-s.tick_ms);
  have_wear=tw_status(&wear);   /* the wear-chip probe: its pass runs once per boot, at the first such query from TW_SETTLE_MS on */
 }else if(gate)s.calibration_result=(uint8_t)tgr_knob_command(app,&q,stream_tick());
 enrich(&s,NULL);if(have_backup&&(s.caps&TD_CAP_BACKUP_STATUS)){s.extension_valid|=TD_EXT_BACKUP;s.backup=backup;}
 if(have_wear&&(s.caps&TD_CAP_WEAR_PROBE)){s.extension_valid|=TD_EXT_WEAR;s.wear=wear;}emit(&s);   /* the word only with the caps bit that lets a phone decode it */
}
void td_message_dispatch(const TIONativeMessage *m){
 TDCommand q;if(!td_message_is_ours(m)||m->release||m->reserved||m->context||!td_command_decode(m->data,m->bytes,&q)||!paired())return;
 bool home=launcher();void *vm=home?manager():NULL,*app=ptr(vm,TIO_STOCK_MANAGER_MENU);M8NativeTail *t=m8_tail(app);TNNavSlot *s=t?t->navigation:NULL;Control *c=s?s->diagnostics:NULL;
 if(q.op>=TDQ_STATUS){int tid=td_gettid();bool gate=tgr_runtime_allowed()&&tid>=0&&(!c||c->owner.owner_tid==tid)&&(q.op==TDQ_STATUS||(home&&nav_business_idle()));reply_query(app,c,q,gate);return;}
 if(!home||!vm)return;if(!app&&q.op==TDQ_START&&nav_business_idle())app=nav_ensure_menu(vm);
 t=m8_tail(app);s=t?t->navigation:NULL;if(!s)return;c=s->diagnostics;
 if(q.op==TDQ_STOP){if(c&&c->d.session==q.session&&q.sequence>c->command_seq)discard(c);return;}if(c)return;
 if(!nav_business_idle())return;int tid=td_gettid();if(tid<0)return;c=stream_memalign(8,sizeof *c);if(!c)return;memset(c,0,sizeof *c);c->slot=s;c->owner.owner_tid=tid;c->command_seq=q.sequence;
 td_init(&c->d,TD_BUILD_TMG6);if(!td_start(&c->d,q.session,stream_tick(),q.lease_ms)){stream_free(c);return;}if(tgr_runtime_allowed())c->nand_valid=nand(&c->nand_total,&c->nand_available);
 td_allocation(&c->d,stream_tick(),sizeof *c,true);c->timer=stream_timer_create(tick,1000,c);if(!c->timer){stream_free(c);return;}s->diagnostics=c;tick(c->timer);
}
