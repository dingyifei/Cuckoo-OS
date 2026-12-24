/* Production diagnostics dispatch with only fixed 32-bit object/timer pointer
 * loads adapted for the host. Probes remain injected; target ABI is ARM-built.
 * The menu tail is reached through menu9.h's real accessors: the menu buffer is
 * TIO_TAIL_END bytes, aligned, and armed with m8_tail_arm (or left unarmed). */
#include <assert.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include "../src/diagnostics-v1/diagnostics_service.h"
#include "../src/diagnostics-v1/knob_calibration.h"
#include "../src/diagnostics-v1/backup_word.h"
#include "../src/diagnostics-v1/wear_word.h"
static void *host_ptr(void *,unsigned),*host_timer_user(void *);
#define TMG4_INPUT_SHA_BYTES {0x44}
#include "diagnostics_service_host.inc"
typedef struct {void (*callback)(void *);void *user;} HostTimer;
static HostTimer timer;
static TNNavSlot slot;
#if defined(TD_STOCK_10722) && TD_STOCK_10722
static uint8_t vm[TIO_STOCK_MANAGER_MENU+sizeof(void *)];   /* the ViewManager model: 1.0.7.22 keeps the menu word at +0x20 */
#else
static uint8_t vm[32];
#endif
_Alignas(16) static uint8_t app[TIO_TAIL_END];
_Static_assert(TIO_STOCK_MANAGER_MENU+sizeof(void *)<=sizeof vm,"");
/* The stock ViewManager singleton (firmware_profile.h's tio_view_manager()); reset() points it at vm. */
void *volatile tio_view_manager_global;
static unsigned allocations,frees,probes,statfs_calls,ensures,emits,enqueues;
static bool connected=true,home=true,idle=true,runtime_allowed=true,fail_heap,fail_timer,bad_nand;
static const char *other_app; /* the top app when home is false; NULL means a stock prompter page */
static int tid=7;static uint32_t now_ms=100,probe_delay;
static TKState knob;
static TDSample last;
static void *host_ptr(void *p,unsigned offset){void *out=NULL;if(p)memcpy(&out,(uint8_t *)p+offset,sizeof out);return out;}
static void *host_timer_user(void *p){return ((HostTimer *)p)->user;}
static void set_app(void *p){memcpy(vm+TIO_STOCK_MANAGER_MENU,&p,sizeof p);}
/* The backup word's scratch is counted on its own (bk_*), so the dispatcher's own allocation counts stay as they were. */
static unsigned bk_allocs,bk_frees,ota_statfs,stat_calls,open_calls,open_writes;static void *bk_scratch;static uint32_t snapshot_caps=TD_CAPS_TMG9;
void *stream_memalign(size_t align,size_t n){assert(align==8);if(n==TD_BK_SCRATCH){bk_allocs++;assert(!bk_scratch);bk_scratch=fail_heap?NULL:malloc(n);return bk_scratch;}assert(n<=4096);allocations++;return fail_heap?NULL:malloc(n);}
void stream_free(void *p){if(p&&p==bk_scratch){bk_frees++;bk_scratch=NULL;free(p);return;}frees++;free(p);}
/* A fake /mnt/nand_ota behind the stock calls: stat's size at TIO_STOCK_STAT_BYTES (64-bit), fopen read-only, errno 2 for no file. */
typedef struct {const char *path;uint64_t size;const uint8_t *data;size_t len;} HostFile;
static HostFile files[12];static unsigned nfiles;static int host_errno;
static HostFile *host_find(const char *path){for(unsigned i=0;i<nfiles;i++)if(!strcmp(files[i].path,path))return &files[i];return NULL;}
int *tap_fs_errno(void){return &host_errno;}
static uint32_t stat_ms;
int stock_stat(const char *path,void *out){stat_calls++;now_ms+=stat_ms;HostFile *f=host_find(path);if(!f){host_errno=2;return -1;}memset(out,0xee,0x68);memcpy((uint8_t *)out+TIO_STOCK_STAT_BYTES,&f->size,8);return 0;}
typedef struct {HostFile *f;size_t at;} HostStream;static HostStream stream;
void *tap_fs_fopen(const char *path,const char *mode){open_calls++;if(strcmp(mode,"rb"))open_writes++;HostFile *f=host_find(path);if(!f){host_errno=2;return NULL;}assert(!stream.f);stream=(HostStream){f,0};return &stream;}
size_t tap_fs_fread(void *buf,size_t one,size_t n,void *h){assert(h==&stream&&one==1);size_t k=stream.f->len-stream.at<n?stream.f->len-stream.at:n;memcpy(buf,stream.f->data+stream.at,k);stream.at+=k;return k;}
int tap_fs_ferror(void *h){assert(h==&stream);return 0;}
int tap_fs_feof(void *h){assert(h==&stream);return stream.at>=stream.f->len;}
int tap_fs_fclose(void *h){assert(h==&stream);stream=(HostStream){0};return 0;}
void *stream_timer_create(void (*cb)(void *),uint32_t ms,void *user){assert(ms==1000);if(fail_timer)return NULL;assert(!timer.user);timer=(HostTimer){cb,user};return &timer;}
void stream_timer_delete(void *p){assert(p==&timer);timer=(HostTimer){0};}
void *nav_monitors(void){return vm;}
void *nav_link(void *p){return p;}
bool nav_bonded(void *p){(void)p;return connected;}
int nav_connection(unsigned n){assert(n==0x80);return connected?1:0;}
bool nav_business_idle(void){return idle;}
int td_gettid(void){return tid;}
uint32_t stream_tick(void){return now_ms;}
const char *nav_top_app(void){return home?"com.rayneo.liteos.launcher":other_app?other_app:"com.rayneo.liteos.prompter";}
void *nav_ensure_menu(void *p){assert(p==vm);ensures++;set_app(app);return app;}
void td_stock_light(void *p,TDDiagnostics *d){TDLightOwner *owner=p;assert(owner&&owner->owner_tid==tid);probes++;now_ms+=probe_delay;td_metric(d,TD_LV_TOTAL,0,false);td_metric(d,TD_LV_USED,1024,true);td_metric(d,TD_LV_PEAK,2048,true);}
int tap_fs_statfs(const char *path,void *out){if(!strcmp(path,"/mnt/nand_ota")){ota_statfs++;uint32_t *s=out;s[2]=131072;s[4]=144;s[6]=40;s[8]=40;return 0;}assert(!strcmp(path,"/mnt/nand_data"));statfs_calls++;uint32_t *s=out;s[2]=131072;s[4]=100;s[6]=80;s[8]=70;if(bad_nand)s[9]=1;return 0;}
bool tgr_runtime_allowed(void){return runtime_allowed;}
unsigned tgr_knob_command(void *p,const TDCommand *q,uint32_t now){assert(p==app);return q->op==TDQ_KNOB_START?tk_start(&knob,q->session,q->sequence,q->lease_ms,now,true):tk_stop(&knob,q->session,q->sequence,now,true);}
void tgr_runtime_snapshot(TDSample *s){s->caps=snapshot_caps;s->detent=TK_DETENT_DEFAULT;tk_poll(&knob,now_ms,runtime_allowed);if(knob.window){s->extension_valid|=TD_EXT_CALIBRATION;s->calibration_state=knob.state;s->calibration_window=knob.window;s->calibration_elapsed=knob.elapsed;s->calibration_samples=knob.samples;s->calibration_net=knob.net;s->calibration_absolute=knob.absolute;s->calibration_sequence=knob.sequence;}}
/* Only a 1.0.6.11 image carries the controller file, so only it may set bit 18 (btc-fallback-v1); on any other base the bit stays clear. */
#define OWN_BTC_SENT (TD_STOCK_10611?TD_STATE_OWN_BTC:0)
static bool own_btc;
bool btcfb_in_use(void){return own_btc;}
/* The board guard's decision (board-emu-v2/tb_guard.c): none in the first 30 s of a start, and then neither answer is true. */
static enum {GUARD_NONE,GUARD_ON,GUARD_OFF} guard=GUARD_ON;
bool tb_guard_on(void){return guard==GUARD_ON;}
bool tb_guard_off(void){return guard==GUARD_OFF;}
/* The wear-chip probe (wear_probe.c, tested on fake buses in wear_probe_test.c): here only whether the dispatcher asks for
 * its word and where the word goes. */
static unsigned wear_calls;static bool wear_have;static TDWearWord wear_word;
bool tw_status(TDWearWord *out){wear_calls++;if(wear_have)*out=wear_word;return wear_have;}
/* The backup refresh (recovery-v1/hooks.c, tested in recovery-emu/hooks_test.c): its state goes into flag bits 10 to 12. */
static unsigned refresh_state=TD_RF_NOT_KNOWN,refresh_calls;unsigned br_refresh_status(void){refresh_calls++;return refresh_state;}
/* The light check's half there (NULL: no block, so every query is on its own). */
static TDBackupPass light,*light_at;static unsigned light_state;
TDBackupPass *br_light_pass(void){return light_at;}
bool br_light_known(void *ctx,const char *name,size_t n,const uint8_t *data,uint64_t bytes){(void)ctx;(void)name;(void)n;(void)data;(void)bytes;return true;}
static unsigned query_lines;static TDBackupWord query_word;void br_query_log(const TDBackupWord *w,uint32_t ms){(void)ms;query_lines++;query_word=*w;}
unsigned br_light_state(const TDBackupPass *p,const TDBackupWord *w){assert(p==light_at);return w->flags&TD_BK_TIME?TD_RF_NOT_KNOWN:light_state;}
static unsigned nibble(uint8_t c){assert((c>='0'&&c<='9')||(c>='a'&&c<='f'));return c<='9'?c-'0':c-'a'+10;}
int tdp_rnlink_send(unsigned business,const uint8_t *p,unsigned n,void *ctx){assert(business==15&&n==571&&!ctx&&!memcmp(p,(uint8_t[]){8,1,16,6,26,0xb4,4},7));uint8_t raw[256];for(unsigned i=0;i<256;i++)raw[i]=(uint8_t)(16*nibble(p[56+2*i])+nibble(p[57+2*i]));assert(td_decode(raw,sizeof raw,&last));emits++;return 0;}
static int enqueue(unsigned channel,const TIONativeMessage *m){assert(channel==1&&m->id==TD_MESSAGE&&m->bytes==24);enqueues++;return 0;}
static void release_refused(void *p){(void)p;abort();} /* a dispatcher must refuse a message carrying it, never call it */
static void send(TDCommand q){uint8_t raw[24];assert(td_command_encode(q,raw,24));TIONativeMessage m={.id=TD_MESSAGE,.data=raw,.bytes=24};td_message_dispatch(&m);}
static void reset(void){if(slot.diagnostics)td_slot_destroy(&slot);timer=(HostTimer){0};slot=(TNNavSlot){0};memset(vm,0,sizeof vm);tio_view_manager_global=vm;knob=(TKState){0};bk_allocs=bk_frees=ota_statfs=stat_calls=open_calls=open_writes=0;nfiles=0;snapshot_caps=TD_CAPS_TMG9;wear_calls=0;wear_have=false;allocations=frees=probes=statfs_calls=ensures=emits=enqueues=0;connected=home=idle=runtime_allowed=true;fail_heap=fail_timer=bad_nand=false;other_app=NULL;memset(app,0,sizeof app);m8_tail_arm(app);m8_tail(app)->navigation=&slot;tid=7;now_ms=100;probe_delay=0;}
int main(void){
 reset();home=false;send((TDCommand){TDQ_STATUS,91,1,0});assert(last.calibration_result==TK_OK&&probes==1&&statfs_calls==1&&ensures==0);

 reset();assert(!td_message_is_ours(NULL)&&allocations==0&&statfs_calls==0);send((TDCommand){TDQ_STATUS,1,1,0});assert(emits==1&&last.kind==TD_STATUS&&last.session==1&&last.sequence==1&&last.build_sha[0]==0x44&&last.extension_valid==TD_EXT_NAND&&last.nand_available==9175040&&last.values[TD_LV_USED]==1024&&!(last.valid&(1u<<TD_SYS_FREE)));assert(ensures==0&&!timer.user&&allocations==1&&frees==1&&statfs_calls==1);
 reset();idle=false;send((TDCommand){TDQ_STATUS,92,1,0});assert(last.calibration_result==TK_OK&&probes==1&&statfs_calls==1&&ensures==0);
 for(unsigned gate=0;gate<2;gate++){reset();if(gate==0)runtime_allowed=false;if(gate==1)tid=-1;send((TDCommand){TDQ_STATUS,2,1,0});assert(emits==1&&last.calibration_result==TK_BLOCKED&&probes==0&&statfs_calls==0&&ensures==0&&allocations==0);}
 for(unsigned gate=0;gate<2;gate++){reset();set_app(app);if(gate==0)home=false;else idle=false;send((TDCommand){TDQ_KNOB_START,93,1,30000});assert(last.calibration_result==TK_BLOCKED&&probes==0&&statfs_calls==0);}
 reset();connected=false;send((TDCommand){TDQ_STATUS,3,1,0});assert(emits==0&&statfs_calls==0);
 reset();fail_heap=true;send((TDCommand){TDQ_STATUS,4,1,0});assert(last.calibration_result==TK_UNAVAILABLE&&last.valid==0&&ensures==0&&!timer.user);
 reset();set_app(app);send((TDCommand){TDQ_KNOB_START,5,1,30000});assert(last.kind==TD_CALIBRATION&&last.calibration_state==TK_ACTIVE&&statfs_calls==0&&probes==0&&allocations==0);tk_observe(&knob,4800,now_ms+1000,true,false);now_ms+=2000;send((TDCommand){TDQ_KNOB_STOP,5,2,0});assert(last.calibration_state==TK_FINISHED&&last.calibration_net==4800&&last.sequence==2&&statfs_calls==0);
 reset();send((TDCommand){TDQ_START,6,1,600000});assert(ensures==1&&slot.diagnostics&&timer.user&&last.kind==TD_SAMPLE&&statfs_calls==1&&probes==1);now_ms+=1000;timer.callback(&timer);assert(statfs_calls==1&&probes==2);
 unsigned before=probes;tid=8;now_ms+=1000;timer.callback(&timer);assert(probes==before&&statfs_calls==1);send((TDCommand){TDQ_STATUS,7,1,0});assert(last.kind==TD_STATUS&&last.calibration_result==TK_BLOCKED&&probes==before&&statfs_calls==1);tid=7;
 bad_nand=true;send((TDCommand){TDQ_STATUS,8,1,0});assert(!(last.extension_valid&TD_EXT_NAND));now_ms+=1000;timer.callback(&timer);assert(!(last.extension_valid&TD_EXT_NAND)); // failed explicit refresh invalidates the session cache
 bad_nand=false;send((TDCommand){TDQ_STATUS,18,1,0});assert(last.extension_valid&TD_EXT_NAND);now_ms+=1000;timer.callback(&timer);assert((last.extension_valid&TD_EXT_NAND)&&statfs_calls==3);
 send((TDCommand){TDQ_STOP,6,2,0});assert(!slot.diagnostics&&!timer.user);
 reset();fail_timer=true;send((TDCommand){TDQ_START,9,1,600000});assert(!slot.diagnostics&&!timer.user&&allocations==1&&frees==1);
 reset();probe_delay=11;send((TDCommand){TDQ_START,19,1,600000});assert(last.kind==TD_SAMPLE&&last.flags==1&&!slot.diagnostics&&!timer.user);
 reset();uint8_t raw[24];assert(td_command_encode((TDCommand){TDQ_STATUS,10,1,0},raw,24));TIONativeFile f={.data=raw,.declared=24,.received=24,.complete=1};strcpy(f.filename,"turbo-diagnostics.tdg");assert(td_file_receive(&f,enqueue)==TIO_OK&&enqueues==1&&statfs_calls==0);f.received--;assert(td_file_receive(&f,enqueue)==TIO_BAD_SIZE&&enqueues==1);f.received++;strcpy(f.filename,"turbo-diagnostics.tdg-extra");assert(td_file_receive(&f,enqueue)==TIO_FOREIGN&&enqueues==1);
 // An unarmed menu (failed size check or overwritten canary, with a stale slot pointer left in the tail): a start
 // request is discarded with no reply, no slot, no timer and no allocation; a status query is still answered, since
 // status never depends on the menu (the first case above answers one with no launcher on top).
 reset();set_app(app);m8_tail_at(app)->canary^=1u;assert(!m8_tail(app));send((TDCommand){TDQ_START,20,1,600000});assert(emits==0&&!slot.diagnostics&&!timer.user&&allocations==0&&ensures==0&&probes==0&&statfs_calls==0);
 send((TDCommand){TDQ_STATUS,21,1,0});assert(emits==1&&last.kind==TD_STATUS&&last.session==21&&!slot.diagnostics&&!timer.user);
 // An unarmed menu whose stale slot still holds a live session (started by tid 7 while the menu was armed): the owner
 // gate of a status query must not see that session, so tid 8 is answered TK_OK. A tail read that skipped the canary
 // would find tid 7's session and answer TK_BLOCKED. reset() then discards the session through the slot.
 reset();send((TDCommand){TDQ_START,24,1,600000});assert(slot.diagnostics&&timer.user);m8_tail_at(app)->canary^=1u;assert(!m8_tail(app));tid=8;unsigned replies=emits;send((TDCommand){TDQ_STATUS,25,1,0});assert(emits==replies+1&&last.kind==TD_STATUS&&last.session==25&&last.calibration_result==TK_OK);tid=7;
 // Malformed module messages: a set release word, a nonzero reserved word or a set context is refused before any
 // probe, statfs or reply; the same message with all three clear is answered.
 for(unsigned bad=0;bad<3;bad++){reset();uint8_t q[24];assert(td_command_encode((TDCommand){TDQ_STATUS,26,1,0},q,24));TIONativeMessage m={.id=TD_MESSAGE,.data=q,.bytes=24,.release=NULL};if(bad==0)m.release=release_refused;else if(bad==1)m.reserved=1;else m.context=q;td_message_dispatch(&m);assert(emits==0&&probes==0&&statfs_calls==0&&allocations==0);m.release=NULL;m.reserved=0;m.context=NULL;td_message_dispatch(&m);assert(emits==1&&last.session==26&&probes==1&&statfs_calls==1);}
 // Stock Navigation on top: an open request is discarded and creates nothing, and a running session closes on its own tick.
 reset();set_app(app);home=false;other_app="com.rayneo.liteos.navigation";send((TDCommand){TDQ_START,22,1,600000});assert(emits==0&&!slot.diagnostics&&!timer.user&&allocations==0&&ensures==0);
 reset();send((TDCommand){TDQ_START,23,1,600000});assert(slot.diagnostics&&timer.user);unsigned samples=emits;home=false;other_app="com.rayneo.liteos.navigation";now_ms+=1000;timer.callback(&timer);assert(!slot.diagnostics&&!timer.user&&emits==samples&&frees==allocations);
 // The embedded controller file in use: bit 18 in status replies and in samples, and nothing else of the word changes; clear again when it is not.
 for(unsigned on=0;on<3;on++){reset();own_btc=on==1;uint32_t want=TD_CAPS_TMG9|(on==1?OWN_BTC_SENT:0);send((TDCommand){TDQ_STATUS,30,1,0});assert(emits==1&&last.caps==want);runtime_allowed=false;send((TDCommand){TDQ_STATUS,31,1,0});assert(emits==2&&last.caps==want&&last.calibration_result==TK_BLOCKED);runtime_allowed=true;send((TDCommand){TDQ_START,32,1,600000});assert(emits==3&&last.kind==TD_SAMPLE&&last.caps==want);}own_btc=false;
 // The backup word: only on a gated status query, only with caps bit 17, read only, scratch freed; never on a periodic sample or a knob reply.
 {static const char man[]="[{\"Name\":\"nuttx_ota.bin\",\"BurnMode\":1},{\"Name\":\"nuttx_ap.bin\",\"BurnMode\":1},{\"Name\":\"images.bin\",\"BurnMode\":3}]";
  static const uint8_t erased[4]={0xff,0xff,0xff,0xff};
  reset();snapshot_caps=TD_CAPS_SENT;send((TDCommand){TDQ_STATUS,40,1,0});
  assert(emits==1&&(last.extension_valid&TD_EXT_BACKUP)&&last.backup.flags==TD_BK_VOLUME&&last.backup.total_kib==18432&&last.backup.free_kib==5120&&bk_allocs==1&&bk_frees==1&&ota_statfs==1&&!open_calls);
  assert(td_backup_verdict(&last,NULL)==TD_BACKUP_MISSING);
  files[nfiles++]=(HostFile){"/mnt/nand_ota/OtaFileInfo.json",sizeof man-1,(const uint8_t *)man,sizeof man-1};
  files[nfiles++]=(HostFile){"/mnt/nand_ota/nuttx_ota.bin",536384,erased,4};files[nfiles++]=(HostFile){"/mnt/nand_ota/nuttx_ap.bin",0x100000000ull+7967244,erased,4};
  send((TDCommand){TDQ_STATUS,41,1,0});enum TDBackupReason why;
  assert(last.backup.items==3&&last.backup.members==2&&last.backup.present==2&&last.backup.failed==1&&td_backup_verdict(&last,&why)==TD_BACKUP_INCOMPLETE&&why==TD_BKR_MEMBER_FAILS);   /* the 64-bit size is read whole */
  files[2].size=7967244;send((TDCommand){TDQ_STATUS,42,1,0});assert(last.backup.bytes==536384u+7967244u&&td_backup_verdict(&last,NULL)==TD_BACKUP_COMPLETE&&open_calls==3&&!open_writes&&bk_allocs==bk_frees);
  {unsigned before=statfs_calls;bad_nand=true;send((TDCommand){TDQ_STATUS,48,1,0});assert(statfs_calls==before+1&&!(last.extension_valid&TD_EXT_NAND)&&(last.backup.flags&TD_BK_UNSURE)&&td_backup_verdict(&last,NULL)==TD_BACKUP_CANNOT_TELL);bad_nand=false;}   /* /mnt/nand_data does not answer: an adopt could be owed; asked once per query */
  /* The refresh's state beside the probe's word: every state as it is, "verified" only beside a whole seven-member list, else not known. */
  {send((TDCommand){TDQ_STATUS,59,1,0});uint32_t word=last.backup.flags;assert(word);for(unsigned st=TD_RF_OLD_STYLE;st<=TD_RF_REFUSED;st++){refresh_state=st==TD_RF_RUNNING||st==TD_RF_STALLED?st:TD_RF_NOT_KNOWN;light_state=st;unsigned asked=refresh_calls,stats=stat_calls;send((TDCommand){TDQ_STATUS,60+st,1,0});
    unsigned want=st==TD_RF_VERIFIED||st==TD_RF_REFUSED?TD_RF_NOT_KNOWN:st;assert(refresh_calls==asked+1&&td_backup_refresh(&last.backup)==want);
    if(refresh_state!=TD_RF_NOT_KNOWN)assert(stat_calls==stats&&(last.backup.flags&~(uint32_t)TD_BK_REFRESH)==TD_BK_TIME&&!last.backup.members);   /* the worker's files aren't touched */
    else assert((last.backup.flags&~(uint32_t)TD_BK_REFRESH)==word);}
   static const char seven[]="[{\"Name\":\"nuttx_audio.bin\",\"BurnMode\":1},{\"Name\":\"nuttx_ap.bin\",\"BurnMode\":1},{\"Name\":\"nuttx_bth.bin\",\"BurnMode\":1},{\"Name\":\"nuttx_apc1.bin\",\"BurnMode\":1},{\"Name\":\"nuttx_ota.bin\",\"BurnMode\":1},{\"Name\":\"smf.json\",\"BurnMode\":2},{\"Name\":\"pil_algo_vad_demo.dll\",\"BurnMode\":2}]";
   static const char *const name[7]={"/mnt/nand_ota/nuttx_audio.bin","/mnt/nand_ota/nuttx_ap.bin","/mnt/nand_ota/nuttx_bth.bin","/mnt/nand_ota/nuttx_apc1.bin","/mnt/nand_ota/nuttx_ota.bin","/mnt/nand_ota/smf.json","/mnt/nand_ota/pil_algo_vad_demo.dll"};
   HostFile keep[3];memcpy(keep,files,sizeof keep);unsigned kept=nfiles;nfiles=0;
   files[nfiles++]=(HostFile){"/mnt/nand_ota/OtaFileInfo.json",sizeof seven-1,(const uint8_t *)seven,sizeof seven-1};for(unsigned i=0;i<7;i++)files[nfiles++]=(HostFile){name[i],4096,erased,4};
   refresh_state=TD_RF_NOT_KNOWN;light_state=TD_RF_VERIFIED;send((TDCommand){TDQ_STATUS,70,1,0});assert(last.backup.present==7&&td_backup_refresh(&last.backup)==TD_RF_VERIFIED&&td_backup_verdict(&last,NULL)==TD_BACKUP_COMPLETE);
   /* Over several queries on the kept pass: the scratch stays until it is done, the files are closed between queries. */
   light_at=&light;stat_ms=200;unsigned allocs0=bk_allocs,n=0,done=0,queries=query_lines;
   do{send((TDCommand){TDQ_STATUS,71+n,1,0});n++;unsigned now=last.backup.present;assert(now>done&&!stream.f&&n<8);done=now;
    assert(query_lines==queries+n&&!memcmp(&query_word,&last.backup,sizeof query_word));assert(td_backup_refresh(&last.backup)==(done<7?TD_RF_NOT_KNOWN:TD_RF_VERIFIED)&&!(last.backup.flags&TD_BK_TIME)==(done==7)&&(bk_scratch!=NULL)==(done<7));
   }while(done<7);
   assert(n>1&&bk_allocs==allocs0+1&&bk_allocs==bk_frees);unsigned stats=stat_calls,opens=open_calls;send((TDCommand){TDQ_STATUS,80,1,0});
   assert(stat_calls==stats+1&&open_calls==opens&&td_backup_refresh(&last.backup)==TD_RF_VERIFIED&&bk_allocs==allocs0+1);
   refresh_state=TD_RF_NOT_COMPLETE;send((TDCommand){TDQ_STATUS,81,1,0});assert(last.backup.present==7&&td_backup_refresh(&last.backup)==TD_RF_NOT_COMPLETE);   /* a failed worker's word stands over a light "verified" */
   light_at=NULL;stat_ms=0;light_state=0;
   nfiles=kept;memcpy(files,keep,sizeof keep);refresh_state=TD_RF_NOT_KNOWN;}
  files[nfiles++]=(HostFile){"/mnt/nand_data/ota/OtaFileInfo.json",10,NULL,0};files[nfiles++]=(HostFile){"/mnt/nand_data/ota/OtaValidationConfirmed",10,NULL,0};
  send((TDCommand){TDQ_STATUS,43,1,0});assert(td_backup_verdict(&last,&why)==TD_BACKUP_CANNOT_TELL&&why==TD_BKR_ADOPT);
  unsigned stats=stat_calls,asked=refresh_calls;runtime_allowed=false;send((TDCommand){TDQ_STATUS,44,1,0});assert(last.calibration_result==TK_BLOCKED&&!(last.extension_valid&TD_EXT_BACKUP)&&stat_calls==stats&&refresh_calls==asked);runtime_allowed=true;   /* no word while the gate is shut (OTA running) */
  snapshot_caps=TD_CAPS_TMG9;send((TDCommand){TDQ_STATUS,45,1,0});assert(emits>0&&last.sequence==1&&last.session==45&&!(last.extension_valid&TD_EXT_BACKUP));   /* no bit 17: no word */
  snapshot_caps=TD_CAPS_SENT;fail_heap=true;send((TDCommand){TDQ_STATUS,46,1,0});assert(last.backup.flags==TD_BK_UNSURE&&td_backup_verdict(&last,NULL)==TD_BACKUP_CANNOT_TELL);fail_heap=false;
  stats=stat_calls;send((TDCommand){TDQ_START,47,1,600000});assert(slot.diagnostics&&last.kind==TD_SAMPLE&&!(last.extension_valid&TD_EXT_BACKUP));now_ms+=1000;timer.callback(&timer);assert(last.kind==TD_SAMPLE&&!(last.extension_valid&TD_EXT_BACKUP)&&stat_calls==stats);
 }
 // Both at once: a start on the embedded controller file answers a status query with the word, bit 17 and bit 18; a blocked query and a sample carry bit 18 without the word.
 reset();own_btc=true;snapshot_caps=TD_CAPS_SENT;send((TDCommand){TDQ_STATUS,50,1,0});
 assert(emits==1&&last.caps==(TD_CAPS_SENT|OWN_BTC_SENT)&&(last.extension_valid&TD_EXT_BACKUP)&&td_backup_verdict(&last,NULL)==TD_BACKUP_MISSING);
 runtime_allowed=false;send((TDCommand){TDQ_STATUS,51,1,0});assert(emits==2&&last.caps==(TD_CAPS_SENT|OWN_BTC_SENT)&&!(last.extension_valid&TD_EXT_BACKUP));runtime_allowed=true;
 send((TDCommand){TDQ_START,52,1,600000});assert(emits==3&&last.kind==TD_SAMPLE&&last.caps==(TD_CAPS_SENT|OWN_BTC_SENT)&&!(last.extension_valid&TD_EXT_BACKUP));own_btc=false;
 // The wear word: only in an explicit status reply whose gate passed, only with caps bit 21; a status before the probe ran has none.
 reset();snapshot_caps=TD_CAPS_SENT;wear_have=true;wear_word=(TDWearWord){1u|1u<<5|4u<<7|TW_W_WHO_OK|0x20u<<16,TW_S_AFTER|TW_S_CONTROLS|TW_S_BUSES};
 send((TDCommand){TDQ_STATUS,60,1,0});assert(emits==1&&wear_calls==1&&(last.extension_valid&TD_EXT_WEAR)&&(last.extension_valid&TD_EXT_BACKUP)&&last.wear.word==wear_word.word&&last.wear.status==wear_word.status&&td_wear_verdict(&last,NULL)==TD_WEAR_FOUND);
 runtime_allowed=false;send((TDCommand){TDQ_STATUS,61,1,0});assert(emits==2&&wear_calls==1&&!(last.extension_valid&TD_EXT_WEAR));runtime_allowed=true;   /* gate shut (OTA running): no pass, no word */
 wear_have=false;send((TDCommand){TDQ_STATUS,62,1,0});{enum TDWearReason r;assert(emits==3&&wear_calls==2&&!(last.extension_valid&TD_EXT_WEAR)&&td_wear_verdict(&last,&r)==TD_WEAR_NOT_REPORTED&&r==TD_WR_PENDING);}
 snapshot_caps=TD_CAPS_TMG9;wear_have=true;send((TDCommand){TDQ_STATUS,63,1,0});assert(emits==4&&!(last.extension_valid&TD_EXT_WEAR)&&!last.wear.word&&!last.wear.status);   /* no bit 21: no word */
 snapshot_caps=TD_CAPS_SENT;unsigned calls=wear_calls;send((TDCommand){TDQ_START,64,1,600000});assert(last.kind==TD_SAMPLE&&!(last.extension_valid&TD_EXT_WEAR)&&wear_calls==calls);   /* periodic samples never carry it */
 // The two bits of the board and the screenshot's, in a status reply, in one whose gate is shut and in a sample: "takes a layout" always, "the board
 // is there" and "gives a screenshot" unless this start's guard decision is off. No decision yet is not off. No other bit changes with the guard.
 {const uint32_t both=TD_CAP_BOARD|TD_CAP_BOARD_STORE|TD_CAP_SCREENSHOT;assert(both==(7u<<23)&&(TD_CAPS_SENT&both)==both);
  for(unsigned g=GUARD_NONE;g<=GUARD_OFF;g++){reset();snapshot_caps=TD_CAPS_SENT;guard=g;const uint32_t want=TD_CAPS_SENT&~(g==GUARD_OFF?TD_CAP_BOARD|TD_CAP_SCREENSHOT:0u);
   send((TDCommand){TDQ_STATUS,70,1,0});assert(emits==1&&last.caps==want);
   runtime_allowed=false;send((TDCommand){TDQ_STATUS,71,1,0});assert(emits==2&&last.calibration_result==TK_BLOCKED&&last.caps==want);runtime_allowed=true;
   send((TDCommand){TDQ_START,72,1,600000});assert(emits==3&&last.kind==TD_SAMPLE&&last.caps==want);
   guard=GUARD_OFF;now_ms+=1000;timer.callback(&timer);assert(emits==4&&last.kind==TD_SAMPLE&&last.caps==(TD_CAPS_SENT&~(TD_CAP_BOARD|TD_CAP_SCREENSHOT)));}   /* the decision can come while a session runs */
  guard=GUARD_ON;}
 reset();puts("PASS native status: exact carrier, request-only statfs/probes, gate/owner failures, no status menu/timer creation, calibration and periodic-kind/cache isolation, the board's two bits and the screenshot's against the guard");return 0;
}
