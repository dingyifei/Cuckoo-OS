/* Executes production controller/file/apply bodies. The runner adapts only
 * the 32-bit LVGL timer field accesses and the event layout assert for a 64-bit host.
 * ARM compilation and pinned stock ABI tests separately enforce target layout.
 * The menu object is TIO_TAIL_END bytes (stock object plus the module's tail at the
 * host's TIO_TAIL_OFFSET), armed with m8_tail_arm as the constructor check would. */
#include <assert.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include <stdbool.h>
static void (*host_timer_callback(void *))(void *);
static void *host_timer_user(void *);
#include "remote_native_host.inc"
typedef struct {void (*callback)(void *);void *user;} HostTimer;
static HostTimer timer,decoy;
static unsigned allocations,frees,reads,writes,snaps,nexts;
static bool fail_alloc,fail_timer,cycle,blocked,render_idle=true,awake=true,detail_open;
static uint32_t now_ms;
_Alignas(16) static uint8_t app[TIO_TAIL_END],keypad[16];
static uint8_t reply_wire[74];
_Alignas(16) static uint8_t encoder[16];
static unsigned raw_callbacks,simulated_steps,intercepts,group_sends;
static int last_sim;
static bool keypad_present,intercept_key=true;
static uint32_t intercepted_code,intercepted_key,sent_key;
/* The event as remote_native.c declares it (same members in the same order), read on the host with host offsets; the
 * target offsets are the ARM compile-time assert in inject(). */
typedef struct {void *current,*original;uint32_t code;void *user,*parameter,*previous;uint32_t flags;} HostEvent;
static unsigned snap_count[4],snap_selected[4];
typedef struct {uint8_t bytes[40];int len;size_t pos;bool writing;} File;
static File files[4][2];static unsigned v3_reads;   /* menu, tiles, language, the version-3 tiles (their reads are counted apart) */
static int file_error,io_fail;static size_t chunk;
enum {FAIL_OPEN=1,FAIL_READ,FAIL_READ_ZERO,FAIL_ERROR,FAIL_CLOSE,FAIL_WRITE,FAIL_WRITE_ZERO,FAIL_FLUSH,FAIL_FILENO,FAIL_SYNC,FAIL_READ_BIG,FAIL_WRITE_BIG};
static void (*host_timer_callback(void *p))(void *){return ((HostTimer *)p)->callback;}
static void *host_timer_user(void *p){return ((HostTimer *)p)->user;}
void *stream_memalign(size_t alignment,size_t n){(void)alignment;allocations++;return fail_alloc?NULL:malloc(n);}
void stream_free(void *p){frees++;free(p);}
void *stream_timer_next(void *previous){nexts++;if(cycle)return &decoy;return !previous&&timer.user?&timer:NULL;}
void *stream_timer_create(void (*cb)(void *),uint32_t period,void *user){assert(period==1000);if(fail_timer)return NULL;assert(!timer.user);timer=(HostTimer){cb,user};return &timer;}
uint32_t stream_tick(void){return now_ms;}
uint32_t tap_random(void){return 77;}
void *nav_monitors(void){return app;}
void *nav_input(void *p){return p;}
void *nav_link(void *p){return p;}
void *fm_system(void *p){return p;}
unsigned tgr_ota_status(void *p){(void)p;return blocked?1:0;}
bool nav_bonded(void *p){return p!=NULL;}
/* PIN lock: locked closes every remote gate; TLK: frames are not this test's concern. */
static bool host_locked;bool lock_native_locked(void){return host_locked;}
/* TMG24: the lock's kept-detent slot (lock_native.c lock_knob_detent_slot); NULL when no lock state exists. */
/* TMG24 F6: lock_on_ui_thread, the inject's thread check before the card predicate; true unless a test says otherwise. */
static bool host_ui_thread=true;bool lock_on_ui_thread(void){return host_ui_thread;}
static uint16_t host_knob_d;static bool host_no_lock;uint16_t *lock_knob_detent_slot(void){return host_no_lock?NULL:&host_knob_d;}
/* The board guard's decision and the font module's text size (font-v1/font_test.c): 0 until its fonts are in. */
static bool host_guard;bool tb_guard_on(void){return host_guard;}
static bool host_fonts;static int text_size=-1;static unsigned text_calls;int tft_text_size(unsigned size){text_calls++;if(!host_fonts)return 0;text_size=(int)size;return 1;}
bool lock_native_message(const uint8_t *d,unsigned n){(void)d;(void)n;return false;}
bool battery_native_message(const uint8_t *d,unsigned n){(void)d;(void)n;return false;}
/* TMG24 music (media-v1): the TMS: family is tested in media_codec_test.c; here it never claims a message. */
void *lock_media_ui(void){return NULL;}
bool dump_native_message(const uint8_t *d,unsigned n){(void)d;(void)n;return false;}
bool shell_native_message(const uint8_t *d,unsigned n){(void)d;(void)n;return false;}   /* TSQ: (shell-v1): tested in shell_native_test.c */
bool media_native_message(void *m,const uint8_t *d,unsigned n,bool allowed){(void)m;(void)d;(void)n;(void)allowed;return false;}
static int host_boots;void lock_boot_early(void){host_boots++;}
/* RayNeo's language for the glasses (common-v1/stock_lang.h): the code its manager gives, NULL while none is set, and a manager that
 * could not be made. A restart starts with none, so every other case here sees our stored value, as before RayNeo set one. */
static const char *host_code;static bool host_no_manager;static char host_manager;
void *i18n_manager(void){return host_no_manager?NULL:&host_manager;}
const char *i18n_current_code(void *m){assert(m==&host_manager);return host_code;}
bool i18n_is_chinese(const char *c){return c&&(!strcmp(c,"zh-CN")||!strcmp(c,"zh-HK")||!strcmp(c,"zh-TW"));}
bool nav_folded(void *p){(void)p;return false;}
bool focus_screen_on(void){return awake;}
bool fm_menu_plain(void *p){return p==app&&awake&&!detail_open;}
int nav_connection(unsigned n){assert(n==0x80);return 1;}
static const char *top_app="com.rayneo.liteos.launcher";
const char *nav_top_app(void){return top_app;}
void nav_screen_on(bool b){(void)b;}
void native_report_activity(void){}
void *tgr_indev_next(void *p){if(!p)return encoder;if(p==encoder&&keypad_present)return keypad;return NULL;}
void *tgr_indev_group(void *p){return p;}
void *tgr_indev_driver(void *p){return p;}
unsigned tgr_indev_type(void *p){assert(p==encoder||p==keypad);return p==encoder?4:2;}
bool tgr_intercept(void *p){const HostEvent *e=p;intercepts++;intercepted_code=e->code;intercepted_key=*(const uint32_t *)e->parameter;return intercept_key;}
unsigned tgr_group_send(void *p,uint32_t key){assert(p==keypad);group_sends++;sent_key=key;return 0;}
/* The knob state a raw step must find: a lease the remote step itself cancelled, or none ever started (the blocks after the lease cases). */
static unsigned expected_knob=TK_CANCELED;
static int32_t last_raw;
void tgr_raw_wheel(const void *p){int32_t delta;memcpy(&delta,p,sizeof delta);last_raw=delta;raw_callbacks++;assert(find()->knob.state==expected_knob&&find()->synthetic_depth);tgr_knob_observe(app,delta,now_ms);}
void tgr_sim_wheel(int delta){assert(delta==1||delta==-1);simulated_steps++;last_sim=delta;}
/* TMG23: the shared card predicate, scripted (its own tests are notif_paging_host_test.py
 * and wheel_hold_host_test.py), and the indev walk of notif-v1/notif_card_up.c (16 steps at most). */
static bool card_held;static unsigned card_up_calls;
bool tio_card_up(void *encoder_dev){assert(encoder_dev==encoder);card_up_calls++;return card_held;}
void *tio_indev_of_type(unsigned type){void *p=NULL;for(unsigned j=0;j<16;j++){p=tgr_indev_next(p);if(!p)return NULL;if(tgr_indev_type(p)==type)return p;}return NULL;}
void fm_language_changed(void){}
void fm_relayout(unsigned rows){assert(rows>=1&&rows<=3);}
void fm_sync(void *p){if(!fm_tiles_busy()&&render_idle&&awake&&!detail_open)(void)fm_tiles_apply(p);}
void native_snap(void *p){assert(p==app);if(snaps<4){snap_count[snaps]=*(uint32_t *)(app+TIO_STOCK_MENU_MOTION+TIO_STOCK_MOTION_COUNT);snap_selected[snaps]=*(uint32_t *)(app+TIO_STOCK_MENU_SELECTED);}snaps++;fm_sync(p);}
#if defined(TD_STOCK_10722) && TD_STOCK_10722
/* 1.0.7.22: fm_tiles_apply asks stock's own rebuild (menu10.c m8_menu_rebuild over an armed menu), and that
 * rebuild runs the records hook, which adopts the stored order (fm_tiles_adopt) and appends the visible module tiles; a
 * failed append un-adopts (fm_tiles_unadopt). The model does the hook's controller calls, in its order, and records the
 * appended count; it writes nothing to the menu object, as stock's rebuild writes no field this test reads. */
static unsigned rebuilds,adopted,relabels,rebuild_count[8];static bool rebuild_fail;
static void list_built(void *p){(void)fm_menu_rows();TTVisible v;fm_tile_snapshot(&v);if(fm_tiles_adopt(p,&v))adopted++;
 if(rebuilds<8)rebuild_count[rebuilds]=v.count;rebuilds++;if(rebuild_fail)fm_tiles_unadopt(p);}
/* The shim at the rebuild's records call (trampolines.S m8_rebuild_shim) asks fm_tiles_hold first, for a rebuild of ours and
 * for one stock starts itself (stock_asks: a connect, a disconnect, the phone's list, an app added or removed). */
void m8_menu_rebuild(void *p){assert(p==app&&m8_tail(p)&&fm_tiles_busy()&&!fm_tiles_hold(p,detail_open));list_built(p);}
static bool stock_asks(void){if(fm_tiles_hold(app,detail_open))return true;list_built(app);return false;}
/* The controller's and the grid's timers, long enough for every wait to end. */
static void ticks(void){for(int i=0;i<5;i++){timer.callback(&timer);fm_sync(app);}}
void m8_menu_relabel(void){relabels++;}
#endif
int tdp_rnlink_send(unsigned business,const uint8_t *p,unsigned n,void *ctx){assert(business==15&&n==74&&!ctx);memcpy(reply_wire,p,n);return 0;}
void *tap_fs_fopen(const char *path,const char *mode){
 if(io_fail==FAIL_OPEN){file_error=5;return NULL;}unsigned family=strstr(path,"turbo_tiles_v3_")?3:strstr(path,"turbo_tiles_")?1:strstr(path,"turbo_lang_")?2:0;size_t n=strlen(path);unsigned bank=(unsigned)(path[n-5]-'0');assert(bank<2);File *f=&files[family][bank];f->writing=mode[0]=='w';f->pos=0;
 if(f->writing){assert(family!=3);writes++;f->len=0;}else{if(family==3)v3_reads++;else reads++;if(f->len<0){file_error=2;return NULL;}}return f;
}
size_t tap_fs_fread(void *out,size_t size,size_t n,void *handle){File *f=handle;assert(size==1&&!f->writing);if(io_fail==FAIL_READ||io_fail==FAIL_READ_ZERO)return 0;if(io_fail==FAIL_READ_BIG)return n+1;size_t left=(size_t)f->len-f->pos;if(n>left)n=left;if(chunk&&n>chunk)n=chunk;memcpy(out,f->bytes+f->pos,n);f->pos+=n;return n;}
size_t tap_fs_fwrite(const void *in,size_t size,size_t n,void *handle){File *f=handle;assert(size==1&&f->writing);if(io_fail==FAIL_WRITE||io_fail==FAIL_WRITE_ZERO)return 0;if(io_fail==FAIL_WRITE_BIG)return n+1;if(chunk&&n>chunk)n=chunk;assert(f->pos+n<=40);memcpy(f->bytes+f->pos,in,n);f->pos+=n;f->len=(int)f->pos;return n;}
int tap_fs_ferror(void *p){(void)p;return io_fail==FAIL_ERROR||io_fail==FAIL_READ||io_fail==FAIL_WRITE;}
int tap_fs_feof(void *p){File *f=p;return io_fail==FAIL_READ_ZERO?0:f->pos==(size_t)f->len;}
int tap_fs_fflush(void *p){(void)p;return io_fail==FAIL_FLUSH?-1:0;}
int tap_fs_fileno(void *p){(void)p;return io_fail==FAIL_FILENO?-1:5;}
int tap_fs_fsync(int fd){assert(fd==5);return io_fail==FAIL_SYNC?-1:0;}
int tap_fs_fclose(void *p){(void)p;return io_fail==FAIL_CLOSE?-1:0;}
int *tap_fs_errno(void){return &file_error;}
/* The board's stored layout is in remote_native.c too (board_store_native_test.c). This test sends no board message and shows no
 * board, so there is no block, and neither the storage nor the boot guard is ever asked about it. */
volatile uint8_t stock_pref_force_sync;
int re_lstat(const char *path,void *out){(void)path;(void)out;assert(!"no stored layout in this test");return -1;}
int tap_fs_statfs(const char *path,void *out){(void)path;(void)out;assert(!"no stored layout in this test");return -1;}
unsigned tb_guard_layout(void){assert(!"no stored layout in this test");return TBG_LAY_SUSPENDED;}
bool tb_guard_layout_put(unsigned lay){(void)lay;assert(!"no stored layout in this test");return false;}
bool tb_guard_reset(void){assert(!"no stored layout in this test");return false;}
uint32_t tb_guard_report(void){assert(!"no stored layout in this test");return 0;}
static void reset(void){if(timer.user)free(timer.user);timer=(HostTimer){0};memset(app,0,sizeof app);*(uint32_t *)(app+TIO_STOCK_MENU_MOTION+TIO_STOCK_MOTION_COUNT)=TT_ITEMS;m8_tail_arm(app);for(unsigned a=0;a<4;a++)for(unsigned b=0;b<2;b++)files[a][b]=(File){.len=-1};v3_reads=allocations=frees=reads=writes=snaps=nexts=raw_callbacks=simulated_steps=intercepts=group_sends=0;last_sim=0;memset(encoder,0,sizeof encoder);keypad_present=false;intercept_key=true;intercepted_code=intercepted_key=sent_key=0;fail_alloc=fail_timer=cycle=blocked=detail_open=false;render_idle=awake=true;io_fail=0;chunk=0;now_ms=100;host_knob_d=0;host_no_lock=false;host_ui_thread=true;host_code=NULL;host_no_manager=false;} /* a reboot: the lock's heap state, and so the kept detent, starts zeroed */
static TTReply request(TTCommand q){uint8_t raw[32],wire[74];tt_encode(raw,&q);tt_carrier(wire,raw,false);TIONativeMessage m={.id=1,.bytes=74,.data=wire};memset(reply_wire,0,74);tgr_native_message(&m);TTReply r;assert(tt_uncarrier(reply_wire,74,raw,true)&&tt_reply_decode(raw,32,&r));return r;}
static bool layout_request(TMLCommand q,uint8_t reply[32]){uint8_t raw[32],wire[74];tml_encode(raw,&q);tml_carrier(wire,raw,false);TIONativeMessage m={.id=1,.bytes=74,.data=wire};memset(reply_wire,0,74);tgr_native_message(&m);return tml_uncarrier(reply_wire,74,reply,true);}
#if defined(TD_STOCK_10722) && TD_STOCK_10722
/* A turn of its own over a list of 14, `size` counts every 16 ms: from item 5 to the last one, three events an item. Returns the extra counts. */
static int32_t turn_to_end(int32_t size){now_ms+=200;int32_t more=0;for(int k=0;k<30;k++){now_ms+=16;more+=tio_knob_counts(size,k<24?5+k/3:13,14,now_ms);}return more;}
#endif
static unsigned remote_request(TGRCommand q){uint8_t raw[32],wire[74];tgr_encode(raw,&q);tgr_carrier(wire,raw,false);TIONativeMessage m={.id=TIO_STOCK_MESSAGE_RNLINK,.bytes=74,.data=wire};memset(reply_wire,0,74);tgr_native_message(&m);assert(tgr_uncarrier(reply_wire,74,raw,true)&&!memcmp(raw,"TGA1",4));return raw[5];}
static TLGReply language_request(TLGCommand q){uint8_t raw[32],wire[74];tlg_encode(raw,&q);tlg_carrier(wire,raw,false);TIONativeMessage m={.id=1,.bytes=74,.data=wire};memset(reply_wire,0,74);tgr_native_message(&m);TLGReply r;assert(tlg_uncarrier(reply_wire,74,raw,true)&&tlg_reply_decode(raw,32,&r));return r;}
/* The language of our pages: RayNeo's for the glasses, and our stored value only while RayNeo has none. */
static void store_language(unsigned lang){TLSStored s=tls_load(&tls_io);assert(tls_store(&tls_io,&s,lang));}
static TDSample status(void){
 TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=1,.sequence=1};tgr_runtime_snapshot(&s);
 uint8_t wire[TD_WIRE_BYTES];TDSample d;assert(td_encode(&s,wire,sizeof wire)&&td_decode(wire,sizeof wire,&d)&&d.language==s.language&&d.language_source==s.language_source);   /* a phone takes it */
 return s;
}
static void test_language(void){
 static const struct {const char *code;unsigned lang;} codes[]={{"en-US",TLG_EN},{"fr-FR",TLG_EN},{"zh-CN",TLG_ZH},{"zh-HK",TLG_ZH},{"zh-TW",TLG_ZH}};
 /* RayNeo's language wins over the opposite stored one, before the menu has loaded the settings and after. */
 for(unsigned i=0;i<sizeof codes/sizeof *codes;i++){
  reset();store_language(!codes[i].lang);host_code=codes[i].code;
  for(unsigned loaded=0;loaded<2;loaded++){
   if(loaded)assert(fm_menu_rows()==3&&find()->language.lang==!codes[i].lang);
   assert(tio_lang()==codes[i].lang&&tio_lang_stored()==codes[i].lang);}}
 /* No RayNeo language (no code, an empty one, no manager): our stored value, and English when nothing is stored. */
 for(unsigned way=0;way<3;way++)for(unsigned stored=0;stored<2;stored++){
  reset();if(stored)store_language(TLG_ZH);host_code=way==1?"":NULL;host_no_manager=way==2;
  assert(tio_lang_stored()==stored&&tio_lang()==TLG_EN&&!find());   /* tio_lang reads no file: English until the menu has loaded */
  assert(fm_menu_rows()==3&&tio_lang()==stored&&tio_lang_stored()==stored);}
 /* The PIN screen of a start, before the menu exists: with RayNeo's language no file is read; without it the files are. Nothing is made or written. */
 {reset();store_language(TLG_ZH);const unsigned w=writes,r=reads;host_code="en-US";
  assert(tio_lang_stored()==TLG_EN&&reads==r&&writes==w&&!allocations&&!find());
  host_code=NULL;assert(tio_lang_stored()==TLG_ZH&&reads>r&&writes==w&&!allocations&&!find());}
 /* The status answer: source 1 with RayNeo's language, with no control state, with one that has loaded nothing, and once loaded (English
  * stored, and the bit that says the stored record is readable); also while locked. */
 for(unsigned locked=0;locked<2;locked++){uint8_t rep[32];
  reset();store_language(TLG_EN);host_code="zh-CN";
  for(unsigned step=0;step<3;step++){
   if(step==1)assert(layout_request((TMLCommand){.op=TML_QUERY,.request=80,.client=9},rep)&&find()&&!find()->settings_loaded);
   if(step==2)assert(fm_menu_rows()==3&&find()->settings_loaded&&find()->language.lang==TLG_EN);
   host_locked=locked;const TDSample s=status();host_locked=false;
   assert((s.extension_valid&TD_EXT_LANGUAGE)&&s.language==TLG_ZH&&s.language_source==TLG_SOURCE_GLASSES&&!!(s.settings_flags&2u)==(step==2)&&!!(s.extension_valid&TD_EXT_TILES)==(step==2));}
  host_code="en-US";const TDSample s=status();assert(s.language==TLG_EN&&s.language_source==TLG_SOURCE_GLASSES);}
 /* None known: the values of the older firmware. */
 for(unsigned stored=0;stored<2;stored++){uint8_t rep[32];
  reset();if(stored)store_language(TLG_ZH);
  TDSample s=status();assert(!(s.extension_valid&TD_EXT_LANGUAGE)&&!s.language&&!s.language_source&&!s.settings_flags);
  assert(layout_request((TMLCommand){.op=TML_QUERY,.request=81,.client=9},rep)&&find()&&!find()->settings_loaded);
  s=status();assert(!(s.extension_valid&TD_EXT_LANGUAGE)&&!s.language&&!s.language_source&&!s.settings_flags);
  assert(fm_menu_rows()==3);s=status();
  assert((s.extension_valid&TD_EXT_LANGUAGE)&&s.language==stored&&s.language_source==(stored?TLG_SOURCE_PERSISTED:TLG_SOURCE_DEFAULT)&&(s.settings_flags&2u));}
 /* The language message of an older phone: it stores and answers with the stored value and source 2, never 1, and the pages stay with RayNeo's
  * language. Once RayNeo has none, they show the stored one. */
 {reset();assert(fm_menu_rows()==3);host_code="en-US";
#if defined(TD_STOCK_10722) && TD_STOCK_10722
  const unsigned asked=relabels;
#endif
  TLGReply r=language_request((TLGCommand){90,TLG_SET,TLG_ZH});assert(r.result==TLG_OK&&r.lang==TLG_ZH&&r.source==TLG_SOURCE_PERSISTED);
#if defined(TD_STOCK_10722) && TD_STOCK_10722
  assert(relabels==asked+1);
#endif
  r=language_request((TLGCommand){91,TLG_QUERY,TLG_EN});assert(r.result==TLG_OK&&r.lang==TLG_ZH&&r.source==TLG_SOURCE_PERSISTED);
  assert(tio_lang()==TLG_EN&&tio_lang_stored()==TLG_EN);host_code=NULL;assert(tio_lang()==TLG_ZH&&tio_lang_stored()==TLG_ZH);}
}
int main(void){
 reset();tgr_knob_cancel(app,now_ms);assert(allocations==0&&reads==0);TTVisible map;fm_tile_snapshot(&map);assert(map.count==TT_ITEMS&&reads==0&&allocations==0);assert(control()&&reads==0&&allocations==1);timer.callback(&timer);assert(reads==0);TTReply r=request((TTCommand){.op=TT_QUERY,.request=1,.client=2});assert(r.result==TT_UNAVAILABLE&&reads==0&&writes==0);
 TLGReply lr=language_request((TLGCommand){10,TLG_SET,TLG_ZH});assert(lr.result==TLG_UNAVAILABLE&&lr.source==0&&reads==0&&writes==0&&tio_lang()==TLG_EN);
#if defined(TD_STOCK_10722) && TD_STOCK_10722
 /* 1.0.7.22: the same requests and gates. An apply is one stock rebuild of a plain armed menu, and the records hook in it
  * adopts the stored order: not one byte of the menu object changes, and stock's selected index stays stock's. */
 assert(fm_menu_rows()==3&&reads==6);unsigned before=reads;assert(fm_menu_rows()==3&&reads==before);*(uint32_t *)(app+TIO_STOCK_MENU_SELECTED)=TT_CAMERA;
 {static uint8_t was[sizeof app];memcpy(was,app,sizeof app);assert(fm_tiles_apply(app)&&rebuilds==1&&adopted==1&&rebuild_count[0]==TT_ITEMS&&!memcmp(was,app,sizeof app));}assert(!fm_tiles_apply(app)&&rebuilds==1);
 r=request((TTCommand){.op=TT_QUERY,.request=2,.client=2});assert(r.result==TT_OK&&r.token==77&&reads==before+2);detail_open=true;
 r=request((TTCommand){.op=TT_SET,.request=3,.client=2,.token=r.token,.generation=r.generation,.rank=TT_ORDERS-1,.hide=TT_HIDEABLE});assert(r.result==TT_OK&&writes==1&&fm_tile_count()==TT_ITEMS&&rebuilds==1);detail_open=false;render_idle=false;fm_sync(app);assert(fm_tile_count()==TT_ITEMS&&rebuilds==1);render_idle=true;awake=false;fm_sync(app);assert(fm_tile_count()==TT_ITEMS&&rebuilds==1);awake=true;
 {static uint8_t was[sizeof app];memcpy(was,app,sizeof app);fm_sync(app);assert(rebuilds==2&&adopted==2&&!memcmp(was,app,sizeof app));}
 /* Every module tile but the camera hidden: the camera alone, at rank TT_STOCK; the records hook appended exactly it. */
 assert(fm_tile_count()==TT_MIN_VISIBLE&&fm_tile_id(TT_STOCK)==TT_CAMERA&&fm_tile_rank(TT_CAMERA)==TT_STOCK&&rebuild_count[1]==TT_MIN_VISIBLE&&*(uint32_t *)(app+TIO_STOCK_MENU_SELECTED)==TT_CAMERA);
 fm_tiles_forget(app);assert(fm_tile_count()==TT_ITEMS);assert(fm_tiles_apply(app)&&fm_tile_count()==TT_MIN_VISIBLE&&rebuilds==3);before=reads;fm_tile_snapshot(&map);assert(reads==before&&map.count==TT_MIN_VISIBLE);
 /* An unarmed menu (failed constructor check, smashed canary, destroy started) is stock's: no apply, no rebuild, not one byte written. */
 {static uint8_t held[sizeof app];fm_tiles_forget(app);m8_tail_at(app)->canary=0;memcpy(held,app,sizeof app);unsigned held_rebuilds=rebuilds;
  assert(!fm_tiles_apply(app)&&!memcmp(held,app,sizeof app)&&rebuilds==held_rebuilds&&fm_tile_count()==TT_ITEMS);fm_sync(app);assert(!memcmp(held,app,sizeof app)&&rebuilds==held_rebuilds);
  m8_tail_arm(app);assert(fm_tiles_apply(app)&&fm_tile_count()==TT_MIN_VISIBLE&&rebuilds==held_rebuilds+1);}
 /* A failed append (the records hook un-adopts): no rebuild on a later apply or sync until the next plain show's fm_tiles_retry. */
 {fm_tiles_forget(app);unsigned rb=rebuilds;rebuild_fail=true;assert(fm_tiles_apply(app)&&rebuilds==rb+1);rebuild_fail=false;
  assert(!fm_tiles_apply(app)&&rebuilds==rb+1);fm_sync(app);assert(rebuilds==rb+1);fm_tiles_retry(app+4);assert(!fm_tiles_apply(app)&&rebuilds==rb+1);
  fm_tiles_retry(app);assert(fm_tiles_apply(app)&&rebuilds==rb+2&&fm_tile_count()==TT_MIN_VISIBLE);assert(!fm_tiles_apply(app)&&rebuilds==rb+2);}
 /* Stock's own rebuild. No page up: it runs at once and nothing is left over. */
 {unsigned rb=rebuilds;assert(!stock_asks()&&rebuilds==rb+1);ticks();assert(rebuilds==rb+1);
  /* A page up: a drop, a return and the phone's list all wait, also over the timers, and the phone sees no pending order. */
  detail_open=true;assert(stock_asks()&&stock_asks());ticks();assert(stock_asks()&&rebuilds==rb+1&&find()->held);
  {TDSample s={0};tgr_runtime_snapshot(&s);assert(!(s.settings_flags&4u));}
  /* The page closes with the screen off (a lock), then the screen comes on: once, from the controller's timer alone. */
  awake=false;detail_open=false;ticks();assert(rebuilds==rb+1);awake=true;render_idle=false;ticks();assert(rebuilds==rb+1);render_idle=true;
  timer.callback(&timer);assert(rebuilds==rb+2&&!find()->held);ticks();assert(rebuilds==rb+2);
  /* The next show or sync runs it as well, once. */
  detail_open=true;assert(stock_asks());detail_open=false;fm_tiles_retry(app);assert(fm_tiles_apply(app)&&rebuilds==rb+3);ticks();assert(rebuilds==rb+3);
  /* Another page opens before the list is plain: it waits on. Stock asks again after the close: that one runs, none follows. */
  detail_open=true;assert(stock_asks());awake=false;detail_open=false;ticks();detail_open=true;awake=true;ticks();assert(rebuilds==rb+3);
  detail_open=false;assert(!stock_asks()&&rebuilds==rb+4);ticks();assert(rebuilds==rb+4);
  /* A stored order waits with it: one rebuild for both. */
  find()->pending=true;detail_open=true;assert(stock_asks());ticks();detail_open=false;ticks();assert(rebuilds==rb+5&&!find()->pending);
  /* It does not wait for a show after a failed append, and a second failure does not repeat it. */
  rebuild_fail=true;assert(!stock_asks()&&rebuilds==rb+6&&find()->failed);ticks();assert(rebuilds==rb+6);
  detail_open=true;assert(stock_asks());detail_open=false;ticks();assert(rebuilds==rb+7&&find()->failed&&!find()->held);rebuild_fail=false;
  fm_tiles_retry(app);assert(fm_tiles_apply(app)&&rebuilds==rb+8);
  /* The menu goes while one waits: the next menu is built from the newest list, so nothing is kept. Not armed: never held. */
  detail_open=true;assert(stock_asks());fm_tiles_forget(app);assert(!find()->held);
  m8_tail_at(app)->canary=0;assert(!fm_tiles_hold(app,true)&&!find()->held);m8_tail_arm(app);
  detail_open=false;assert(fm_tiles_apply(app)&&rebuilds==rb+9);ticks();assert(rebuilds==rb+9);}
#else
 assert(fm_menu_rows()==3&&reads==6);unsigned before=reads;assert(fm_menu_rows()==3&&reads==before);*(uint32_t *)(app+TIO_STOCK_MENU_SELECTED)=TT_CAMERA;assert(fm_tiles_apply(app)&&snaps==2&&snap_count[0]==TT_ITEMS&&snap_count[1]==TT_ITEMS);assert(!fm_tiles_apply(app));
 r=request((TTCommand){.op=TT_QUERY,.request=2,.client=2});assert(r.result==TT_OK&&r.token==77&&reads==before+2);snaps=0;detail_open=true;
 r=request((TTCommand){.op=TT_SET,.request=3,.client=2,.token=r.token,.generation=r.generation,.rank=719,.hide=TT_HIDEABLE});assert(r.result==TT_OK&&writes==1&&fm_tile_count()==TT_ITEMS&&snaps==0);detail_open=false;render_idle=false;fm_sync(app);assert(fm_tile_count()==TT_ITEMS);render_idle=true;awake=false;fm_sync(app);assert(fm_tile_count()==TT_ITEMS);awake=true;fm_sync(app);
 /* Every module tile but the camera hidden: 8 stock tiles and the camera, which lands at rank TT_STOCK. The count, selected index and shown frame
  * stores land in stock's fields (R20). */
 assert(fm_tile_count()==TT_MIN_VISIBLE&&fm_tile_id(TT_STOCK)==TT_CAMERA&&fm_tile_rank(TT_CAMERA)==TT_STOCK&&*(uint32_t *)(app+TIO_STOCK_MENU_MOTION+TIO_STOCK_MOTION_COUNT)==TT_MIN_VISIBLE&&*(uint32_t *)(app+TIO_STOCK_MENU_SELECTED)==TT_STOCK&&*(uint32_t *)(app+TIO_STOCK_MENU_FRAME)==UINT32_MAX&&snaps==2&&snap_count[0]==TT_ITEMS&&snap_count[1]==TT_MIN_VISIBLE);
 fm_tiles_forget(app);assert(fm_tile_count()==TT_ITEMS);assert(fm_tiles_apply(app)&&fm_tile_count()==TT_MIN_VISIBLE);before=reads;fm_tile_snapshot(&map);assert(reads==before&&map.count==TT_MIN_VISIBLE);
 /* An unarmed menu (failed constructor check, smashed canary, destroy started) is stock's: no apply, not one byte written, no snap. */
 {static uint8_t held[sizeof app];fm_tiles_forget(app);m8_tail_at(app)->canary=0;memcpy(held,app,sizeof app);unsigned held_snaps=snaps;
  assert(!fm_tiles_apply(app)&&!memcmp(held,app,sizeof app)&&snaps==held_snaps&&fm_tile_count()==TT_ITEMS);fm_sync(app);assert(!memcmp(held,app,sizeof app)&&snaps==held_snaps);
  m8_tail_arm(app);assert(fm_tiles_apply(app)&&fm_tile_count()==TT_MIN_VISIBLE);}
#endif
 blocked=true;before=reads;r=request((TTCommand){.op=TT_QUERY,.request=4,.client=2});assert(r.result==TT_BLOCKED&&reads==before);blocked=false;
 // Existing file adapter handles progress and every durability failure.
 before=reads;unsigned allocated=allocations;TDCommand lifecycle={TDQ_KNOB_START,100,1,30000};
 assert(tgr_knob_command(app,&lifecycle,now_ms)==TK_OK);tgr_knob_observe(app,600,now_ms);
 tgr_knob_cancel(app+4,now_ms);assert(find()->knob.state==TK_ACTIVE);
 tgr_knob_cancel(app,now_ms);assert(find()->knob.state==TK_CANCELED&&find()->knob.net==600&&reads==before&&allocations==allocated);
 tgr_knob_observe(app,600,now_ms);assert(find()->knob.net==600);
 TDCommand kq={TDQ_KNOB_START,101,1,30000};assert(tgr_knob_command(app,&kq,now_ms)==TK_OK);now_ms+=100;tgr_knob_observe(app,1200,now_ms);assert(find()->knob.net==1200&&find()->knob.samples==1);
 assert(inject(TGR_NEXT)==TGR_OK&&raw_callbacks==1&&simulated_steps==1&&find()->knob.state==TK_CANCELED&&find()->knob.net==1200&&find()->synthetic_depth==0);
 /* One remote step is D counts in the launcher (400 until the phone changes it; the hook and the pages step once per D) and the stock 600 in every other allowed app, either direction. */
 {const char *const apps[]={"com.rayneo.liteos.launcher","com.rayneo.liteos.recorder","com.rayneo.liteos.prompter","com.rayneo.liteos.aiSubtitle","com.rayneo.liteos.conversationAssist","com.rayneo.liteos.assistant","com.rayneo.liteos.todo","com.rayneo.liteos.notification","com.rayneo.liteos.navigation"};
  for(unsigned a=0;a<sizeof apps/sizeof *apps;a++){top_app=apps[a];const int want=a==0?(int)tio_knob_detent():600;
   unsigned seen=raw_callbacks;assert(inject(TGR_PREVIOUS)==TGR_OK&&raw_callbacks==seen+1);const int32_t back=last_raw;
   assert(inject(TGR_NEXT)==TGR_OK&&raw_callbacks==seen+2&&last_raw==-back&&(last_raw==want||last_raw==-want));}   /* equal magnitude, opposite direction */
  /* Do Not Disturb (and every other app off both lists) gets no input. */
  top_app="com.rayneo.liteos.focusmode";{unsigned seen=raw_callbacks,steps=simulated_steps;assert(inject(TGR_NEXT)==TGR_BLOCKED&&inject(TGR_PRESS)==TGR_BLOCKED&&raw_callbacks==seen&&simulated_steps==steps&&intercepts==0);}
  top_app="com.rayneo.liteos.launcher";}
 assert(tio_knob_detent()==400); /* the default: nothing stored */
 kq=(TDCommand){TDQ_KNOB_START,102,1,30000};assert(tgr_knob_command(app,&kq,now_ms)==TK_OK);now_ms+=100;tgr_knob_observe(app,4800,now_ms);kq=(TDCommand){TDQ_KNOB_STOP,102,2,0};assert(tgr_knob_command(app,&kq,now_ms)==TK_OK&&find()->knob.net==4800&&find()->knob.samples==1&&reads==before);
 TDSample snapshot={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=1,.sequence=1};tgr_runtime_snapshot(&snapshot);assert(snapshot.caps==TD_CAPS_SENT&&snapshot.detent==TK_DETENT_DEFAULT);uint8_t status_raw[TD_WIRE_BYTES];assert(td_encode(&snapshot,status_raw,sizeof status_raw)&&snapshot.calibration_window==102&&snapshot.calibration_net==4800&&snapshot.tile_generation==1&&reads==before);
 kq=(TDCommand){TDQ_KNOB_START,103,1,30000};assert(tgr_knob_command(app,&kq,now_ms)==TK_OK);blocked=true;timer.callback(&timer);assert(find()->knob.state==TK_CANCELED&&reads==before);blocked=false;kq.session=104;assert(tgr_knob_command(app,&kq,now_ms)==TK_OK);detail_open=true;tgr_knob_observe(app,600,now_ms);assert(find()->knob.state==TK_CANCELED&&find()->knob.samples==0);detail_open=false;
 uint8_t raw[32];TTConfig c;tt_default(&c);tt_file_encode(raw,&c,9);chunk=3;assert(tt_file_write(NULL,0,raw,32));uint8_t reread[33];assert(tt_file_read(NULL,0,reread,33)==32&&!memcmp(raw,reread,32));chunk=0;
 const int write_failures[]={FAIL_OPEN,FAIL_ERROR,FAIL_CLOSE,FAIL_WRITE,FAIL_WRITE_ZERO,FAIL_FLUSH,FAIL_FILENO,FAIL_SYNC,FAIL_WRITE_BIG};
 for(unsigned i=0;i<sizeof write_failures/sizeof *write_failures;i++){io_fail=write_failures[i];assert(!tt_file_write(NULL,1,raw,32));}
 io_fail=0;assert(tt_file_write(NULL,0,raw,32));const int read_failures[]={FAIL_OPEN,FAIL_READ,FAIL_READ_ZERO,FAIL_ERROR,FAIL_CLOSE,FAIL_READ_BIG};for(unsigned i=0;i<sizeof read_failures/sizeof *read_failures;i++){io_fail=read_failures[i];assert(tt_file_read(NULL,0,reread,33)==-1);}io_fail=0;
 // Run the same durability/progress cases through the language adapter.
 uint8_t lang_raw[20],lang_back[21];tls_file_encode(lang_raw,TLG_ZH,11);chunk=3;assert(tls_file_write(NULL,0,lang_raw,20)&&tls_file_read(NULL,0,lang_back,21)==20&&!memcmp(lang_raw,lang_back,20));chunk=0;
 for(unsigned i=0;i<sizeof write_failures/sizeof *write_failures;i++){io_fail=write_failures[i];assert(!tls_file_write(NULL,1,lang_raw,20));}io_fail=0;assert(tls_file_write(NULL,0,lang_raw,20));for(unsigned i=0;i<sizeof read_failures/sizeof *read_failures;i++){io_fail=read_failures[i];assert(tls_file_read(NULL,0,lang_back,21)==-1);}io_fail=0;
 // A real TLG1 handler query reads cached state; reboot loading is lazy.
 before=reads;lr=language_request((TLGCommand){11,TLG_QUERY,TLG_EN});assert(lr.result==TLG_OK&&reads==before);lr=language_request((TLGCommand){12,TLG_SET,TLG_ZH});assert(lr.result==TLG_OK&&lr.source==2&&tio_lang()==TLG_ZH);
#if defined(TD_STOCK_10722) && TD_STOCK_10722
 assert(relabels==1);   /* 1.0.7.22: an accepted language change relabels stock's module tiles, once; the refused SET before the load did not */
#endif
 /* TMG9 detent through the real handler: a TMG9 peer persists D, status reports it live, a reboot reads it back; anything else is dropped. */
 {uint8_t rep[32];TDSample st={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=1,.sequence=1};tgr_runtime_snapshot(&st);assert(st.caps==TD_CAPS_SENT&&st.detent==400);
  assert(layout_request((TMLCommand){.op=TML_QUERY,.request=30,.client=9},rep)&&rep[7]==TML_OK&&u32(rep+12)==77);const uint32_t gen=u32(rep+16);
  TMLCommand base={.op=TML_SET,.request=31,.client=9,.token=77,.generation=gen,.rows=3,.detent=500};unsigned w=writes;
  assert(!layout_request(base,rep));                                                                    /* D without the TMG9 peer byte: no reply, no write */
  base.caps=TML_PEER_TMG8;assert(!layout_request(base,rep));base.caps=TML_PEER_TMG9;base.detent=450+1;assert(!layout_request(base,rep));base.detent=650;assert(!layout_request(base,rep));
  tgr_runtime_snapshot(&st);assert(writes==w&&st.detent==400);
  base.detent=500;assert(layout_request(base,rep)&&rep[7]==TML_OK&&rep[6]==3&&writes==w+1);
  tgr_runtime_snapshot(&st);assert(st.detent==500&&st.caps==TD_CAPS_SENT);{uint8_t wire[TD_WIRE_BYTES];TDSample d;assert(td_encode(&st,wire,sizeof wire)&&td_decode(wire,sizeof wire,&d)&&d.detent==500);}
  {unsigned seen=raw_callbacks;top_app="com.rayneo.liteos.launcher";assert(tio_knob_detent()==500&&inject(TGR_NEXT)==TGR_OK&&raw_callbacks==seen+1&&(last_raw==500||last_raw==-500)); /* a remote step is the live D in the launcher, 600 elsewhere */
   top_app="com.rayneo.liteos.recorder";assert(inject(TGR_NEXT)==TGR_OK&&(last_raw==600||last_raw==-600));top_app="com.rayneo.liteos.launcher";}
  free(timer.user);timer=(HostTimer){0};assert(fm_menu_rows()==3);tgr_runtime_snapshot(&st);assert(st.detent==500); /* reboot: the next menu show loads it */
  assert(layout_request((TMLCommand){.op=TML_QUERY,.request=32,.client=9},rep)&&u32(rep+12)==77);
  assert(layout_request((TMLCommand){.op=TML_SET,.request=33,.client=9,.token=77,.generation=u32(rep+16),.rows=2},rep)&&rep[7]==TML_OK&&rep[6]==2);tgr_runtime_snapshot(&st);assert(st.detent==500); /* a layout SET without D keeps it */
  assert(layout_request((TMLCommand){.op=TML_QUERY,.request=34,.client=9},rep)&&layout_request((TMLCommand){.op=TML_SET,.request=35,.client=9,.token=77,.generation=u32(rep+16),.rows=3,.caps=TML_PEER_TMG9,.detent=400},rep)&&rep[7]==TML_OK&&rep[6]==3);tgr_runtime_snapshot(&st);assert(st.detent==400); /* back to the default, rows 3 */
 }
 free(timer.user);timer=(HostTimer){0};before=reads;assert(tio_lang()==TLG_EN&&reads==before);assert(fm_menu_rows()==3&&tio_lang()==TLG_ZH&&find()->language.source==2&&reads==before+6);before=reads;lr=language_request((TLGCommand){13,TLG_QUERY,TLG_EN});assert(lr.source==2&&lr.lang==TLG_ZH&&reads==before);
 /* TMG9: the persisted D with no control state at all (the glasses just booted and the menu has not been shown): the status and the wheel/remote accessor
  * read the stored record through the menu's own loader, so the phone's knob screen never reads back a reverted value. Nothing stored: 400. Read only: no
  * controller is created, nothing is written or kept. */
 {reset();TDSample st={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=1,.sequence=1};uint8_t rep[32];
  assert(!timer.user&&!find());
  tgr_runtime_snapshot(&st);assert(st.detent==400&&st.caps==TD_CAPS_SENT&&tio_knob_detent()==400&&!timer.user&&allocations==0&&writes==0);   /* nothing stored: the default */
  TMLStored stored=tml_load(&tml_io);assert(stored.readable&&tml_store(&tml_io,&stored,3,500)&&writes==1);                                    /* D = 500 persisted by an earlier boot's SET */
  unsigned w=writes;before=reads;
  tgr_runtime_snapshot(&st);assert(st.detent==500&&st.caps==TD_CAPS_SENT&&tio_knob_detent()==500&&reads>before);
  assert(!timer.user&&!find()&&allocations==0&&writes==w);                                                                                    /* read only: no controller, no write */
  {uint8_t wire[TD_WIRE_BYTES];TDSample d;assert(td_encode(&st,wire,sizeof wire)&&td_decode(wire,sizeof wire,&d)&&d.detent==500&&d.caps==TD_CAPS_SENT);}
  /* A control state that exists but has not loaded the settings (a layout query creates one) answers the same. */
  assert(layout_request((TMLCommand){.op=TML_QUERY,.request=40,.client=9},rep)&&find()&&!find()->settings_loaded);
  tgr_runtime_snapshot(&st);assert(st.detent==500&&tio_knob_detent()==500&&!find()->settings_loaded);
  /* The first menu show loads the same record, and from then on the answer comes from the control state without another read. */
  assert(fm_menu_rows()==3&&find()->settings_loaded);before=reads;tgr_runtime_snapshot(&st);assert(st.detent==500&&tio_knob_detent()==500&&reads==before);
  /* Nothing stored again, menu uninitialised: 400. A stored default (D = 400) reads as 400 as well. */
  reset();tgr_runtime_snapshot(&st);assert(st.detent==400&&tio_knob_detent()==400);
  stored=tml_load(&tml_io);assert(tml_store(&tml_io,&stored,2,0)&&tml_store(&tml_io,&stored,2,500)&&tml_store(&tml_io,&stored,2,400));tgr_runtime_snapshot(&st);assert(st.detent==400&&tio_knob_detent()==400&&!find());
  stored=tml_load(&tml_io);assert(tml_store(&tml_io,&stored,2,300));tgr_runtime_snapshot(&st);assert(st.detent==300&&tio_knob_detent()==300&&!find());  /* the lowest D */
  stored=tml_load(&tml_io);assert(tml_store(&tml_io,&stored,2,600));tgr_runtime_snapshot(&st);assert(st.detent==600&&tio_knob_detent()==600&&!find());  /* the highest D */
  /* A record that cannot be read (I/O error) falls back to 400, never to garbage, and reads again once the error is gone. TMG24: after a
   * readable load the D is kept and no file is read, so the error case starts from a fresh boot (reset) with D = 600 stored. */
  reset();stored=tml_load(&tml_io);assert(tml_store(&tml_io,&stored,2,600));
  io_fail=FAIL_READ;tgr_runtime_snapshot(&st);assert(st.detent==400&&tio_knob_detent()==400&&!find());io_fail=0;tgr_runtime_snapshot(&st);assert(st.detent==600);
 }
 /* TMG24 held-read cost: before the first menu show, the first readable load is kept, so a repeated read (the held knob path,
  * tgr_knob_held, on every held wheel read) reads no file. A write through tml_io (a layout SET) drops it and the next read
  * loads the new D; a load with a read error is not kept. */
 {reset();TMLStored stored=tml_load(&tml_io);assert(tml_store(&tml_io,&stored,3,450));
  unsigned before=reads;assert(tio_knob_detent()==450&&reads>before);before=reads;
  for(unsigned k=0;k<5;k++)assert(tio_knob_detent()==450&&tgr_knob_held(now_ms)==450);
  assert(reads==before&&!find()&&allocations==0);
  stored=tml_load(&tml_io);assert(tml_store(&tml_io,&stored,3,550));before=reads;assert(tio_knob_detent()==550&&reads>before);
  before=reads;assert(tio_knob_detent()==550&&reads==before);
  /* the phone's SET through the message path also drops it (a control state that has not loaded the settings) */
  reset();assert(tio_knob_detent()==400);before=reads;assert(tio_knob_detent()==400&&reads==before);   /* nothing stored, kept */
  uint8_t rep[32];assert(layout_request((TMLCommand){.op=TML_QUERY,.request=50,.client=9},rep)&&find()&&!find()->settings_loaded);
  assert(layout_request((TMLCommand){.op=TML_SET,.request=51,.client=9,.token=77,.generation=u32(rep+16),.rows=3,.caps=TML_PEER_TMG9,.detent=350},rep)&&rep[7]==TML_OK);
  assert(!find()->settings_loaded&&tio_knob_detent()==350);
  /* a read error is not kept: the next read loads again */
  reset();stored=tml_load(&tml_io);assert(tml_store(&tml_io,&stored,3,500));
  io_fail=FAIL_READ;assert(tio_knob_detent()==400);io_fail=0;before=reads;assert(tio_knob_detent()==500&&reads>before);before=reads;assert(tio_knob_detent()==500&&reads==before);
  /* no lock state: nothing is kept and every read loads, as before TMG24 */
  host_no_lock=true;before=reads;assert(tio_knob_detent()==500&&reads>before);before=reads;assert(tio_knob_detent()==500&&reads>before);host_no_lock=false;
  /* the settings loaded: the control state's record answers and the slot is not consulted */
  assert(fm_menu_rows()==3&&find()->settings_loaded);host_knob_d=350;assert(tio_knob_detent()==500);
 }
 /* Stock Navigation: the input gate admits the remote's knob and crown, while the settings, diagnostics and knob-lease gate stays shut there.
  * An OTA in progress shuts both, inside stock Navigation too. */
 expected_knob=TK_ABSENT;
 /* The fast-turn level (common-v1/knob_fast.h): stored beside D, kept with it in the lock's slot, set and read by a phone that uses the
  * newer peer byte, and off while a remote step is on its way. */
 {reset();assert(tio_knob_fast(now_ms)==TKF_LEVEL_DEFAULT&&!find()&&allocations==0&&writes==0);
  {TDSample st={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=1,.sequence=1};tgr_runtime_snapshot(&st);assert(st.caps&TD_CAP_KNOB_FAST);}   /* the phone asks only when the glasses say so */
  reset();TMLStored stored=tml_load(&tml_io);assert(tml_store_knob(&tml_io,&stored,3,450,TML_FAST_STRONG+1));
  before=reads;assert(tio_knob_fast(now_ms)==TKF_STRONG&&reads>before);before=reads;
  assert(tio_knob_fast(now_ms)==TKF_STRONG&&tio_knob_detent()==450&&tgr_knob_held(now_ms)==450&&reads==before&&!find()&&allocations==0);
  uint8_t rep[32];assert(layout_request((TMLCommand){.op=TML_QUERY,.request=60,.client=9},rep)&&rep[27]==0);                  /* an older phone's reply keeps its bytes */
  assert(layout_request((TMLCommand){.op=TML_QUERY,.request=61,.client=9,.caps=TML_PEER_FAST},rep)&&rep[7]==TML_OK&&rep[27]==TML_FAST_STRONG+1);
  assert(layout_request((TMLCommand){.op=TML_SET,.request=62,.client=9,.token=77,.generation=u32(rep+16),.rows=3,.caps=TML_PEER_FAST,.fast=TML_FAST_OFF+1},rep)&&rep[7]==TML_OK&&rep[27]==TML_FAST_OFF+1);
  assert(!find()->settings_loaded&&tio_knob_fast(now_ms)==TKF_OFF&&tio_knob_detent()==450);
  assert(fm_menu_rows()==3&&layout_request((TMLCommand){.op=TML_QUERY,.request=63,.client=9,.caps=TML_PEER_FAST},rep));
  assert(layout_request((TMLCommand){.op=TML_SET,.request=64,.client=9,.token=77,.generation=u32(rep+16),.rows=3,.caps=TML_PEER_FAST,.fast=TML_FAST_NORMAL+1},rep)&&rep[27]==TML_FAST_NORMAL+1);
  before=reads;assert(tio_knob_fast(now_ms)==TKF_NORMAL&&reads==before);                                                      /* loaded: from the control state */
  assert(inject(TGR_NEXT)==TGR_OK&&tio_knob_fast(now_ms)==TKF_OFF&&tio_knob_fast(now_ms+REMOTE_STEP_MS-1)==TKF_OFF&&tio_knob_fast(now_ms+REMOTE_STEP_MS)==TKF_NORMAL&&tio_knob_fast(now_ms)==TKF_NORMAL);
#if defined(TD_STOCK_10722) && TD_STOCK_10722
  /* the app list's counts: a fast turn gets extra counts once the list has moved TKF_EXACT tiles, a short list and a list without a control state never */
  {int32_t more=0;for(int k=0;k<24;k++){now_ms+=16;const int32_t m=tio_knob_counts(90,5+(k<12?k/3:TKF_EXACT),20,now_ms);if(k<12)assert(!m);more+=m;}assert(more>=90*8&&more<=90*12);
   now_ms+=16;assert(tio_knob_counts(-90,5+TKF_EXACT,20,now_ms)==0);
   for(int k=0;k<24;k++){now_ms+=16;assert(!tio_knob_counts(90,2+(k<12?k/3:TKF_EXACT),TKF_LONG-1,now_ms));}
   /* its joined ends: a fast turn is held at the end; a new turn goes on, and starts over there; a slow turn and a remote step go on too */
   assert(turn_to_end(90)>0&&!tio_knob_wrap());now_ms+=100;assert(!tio_knob_counts(90,13,14,now_ms)&&tio_knob_wrap());
   for(int k=0;k<12;k++){now_ms+=16;assert(!tio_knob_counts(90,k/3,14,now_ms));}   /* its first TKF_EXACT items there are exact */
   assert(!turn_to_end(30)&&tio_knob_wrap());
   /* going on ends the turn for the hold too: one turn, fast over the end and then slow all the way round, goes on again */
   now_ms+=200;for(int k=0;k<12;k++){now_ms+=16;(void)tio_knob_counts(90,13,14,now_ms);}assert(tio_knob_wrap());
   for(int k=0;k<56;k++){now_ms+=16;(void)tio_knob_counts(30,k/4,14,now_ms);}assert(tio_knob_wrap());
   assert(turn_to_end(90)>0&&inject(TGR_NEXT)==TGR_OK&&!tio_knob_counts(450,13,14,now_ms)&&tio_knob_wrap());
   /* held with Fast turns off as well, where no turn gets extra counts */
   assert(layout_request((TMLCommand){.op=TML_QUERY,.request=65,.client=9,.caps=TML_PEER_FAST},rep));
   assert(layout_request((TMLCommand){.op=TML_SET,.request=66,.client=9,.token=77,.generation=u32(rep+16),.rows=3,.caps=TML_PEER_FAST,.fast=TML_FAST_OFF+1},rep)&&rep[7]==TML_OK&&rep[27]==TML_FAST_OFF+1);
   assert(!turn_to_end(90)&&!tio_knob_wrap());
   /* without a control state nothing is added and nothing goes on, and none is made */
   reset();for(int k=0;k<24;k++){now_ms+=16;assert(!tio_knob_counts(90,5+(k<12?k/3:TKF_EXACT),20,now_ms));}assert(!tio_knob_wrap()&&!find()&&allocations==0);}
#endif
 }
 {reset();top_app="com.rayneo.liteos.navigation";assert(!tgr_runtime_allowed());
  assert(remote_request((TGRCommand){.op=TGR_HELLO,.request=1,.client=5})==TGR_OK&&find());
  unsigned seen=raw_callbacks;assert(remote_request((TGRCommand){.op=TGR_NEXT,.request=2,.session=77,.sequence=1,.tick=now_ms,.client=5})==TGR_OK&&raw_callbacks==seen+1&&(last_raw==600||last_raw==-600)&&last_sim==1);
  assert(request((TTCommand){.op=TT_QUERY,.request=3,.client=2}).result==TT_BLOCKED);
  uint8_t rep[32];assert(layout_request((TMLCommand){.op=TML_QUERY,.request=4,.client=9},rep)&&rep[7]==TML_BLOCKED);
  TDCommand lease={TDQ_KNOB_START,200,1,30000};assert(tgr_knob_command(app,&lease,now_ms)==TK_BLOCKED);
  blocked=true;seen=raw_callbacks;assert(!tgr_runtime_allowed()&&inject(TGR_NEXT)==TGR_BLOCKED&&raw_callbacks==seen);
  assert(remote_request((TGRCommand){.op=TGR_HELLO,.request=5,.client=5})==TGR_BLOCKED);blocked=false;
  /* The timer tick keeps the remote session inside stock Navigation and drops it when the top app is off both lists. */
  assert(remote_request((TGRCommand){.op=TGR_HELLO,.request=6,.client=5})==TGR_OK&&find()->gate.session);timer.callback(&timer);assert(find()->gate.session);
  top_app="com.rayneo.liteos.focusmode";timer.callback(&timer);assert(!find()->gate.session);
  top_app="com.rayneo.liteos.launcher";}
 /* Both encoder directions: stock steps by driver[TIO_STOCK_ENCODER_REVERSE] ? sign(x) : -sign(x), and that gives back the remote's step. */
 {reset();assert(control());for(unsigned rev=0;rev<2;rev++){encoder[TIO_STOCK_ENCODER_REVERSE]=(uint8_t)rev;
   for(int want=-1;want<=1;want+=2){unsigned seen=raw_callbacks;assert(inject(want>0?TGR_NEXT:TGR_PREVIOUS)==TGR_OK&&raw_callbacks==seen+1&&last_raw!=0);
    const int stock=rev?(last_raw>0)-(last_raw<0):(last_raw<0)-(last_raw>0);assert(stock==want&&last_sim==want);}}
  encoder[TIO_STOCK_ENCODER_REVERSE]=0;
  /* A pending simulated step is never overwritten. */
  {int16_t pending=1;memcpy(encoder+TIO_STOCK_ENCODER_STEP,&pending,sizeof pending);unsigned seen=raw_callbacks,steps=simulated_steps;
   assert(inject(TGR_NEXT)==TGR_BUSY&&inject(TGR_PREVIOUS)==TGR_BUSY&&raw_callbacks==seen&&simulated_steps==steps);pending=0;memcpy(encoder+TIO_STOCK_ENCODER_STEP,&pending,sizeof pending);
   assert(inject(TGR_NEXT)==TGR_OK&&raw_callbacks==seen+1);}
 }
 /* The crown: a keypad device (type 2) gets the key event with the confirm and back keys, and an event nobody intercepts goes to the keypad's group. */
 {reset();assert(control());assert(inject(TGR_PRESS)==TGR_UNAVAILABLE&&intercepts==0);keypad_present=true;
  assert(inject(TGR_PRESS)==TGR_OK&&intercepts==1&&intercepted_code==TIO_STOCK_EVENT_KEY&&intercepted_key==TIO_STOCK_KEY_CONFIRM&&group_sends==0);
  assert(inject(TGR_BACK)==TGR_OK&&intercepts==2&&intercepted_code==TIO_STOCK_EVENT_KEY&&intercepted_key==TIO_STOCK_KEY_BACK&&group_sends==0);
  intercept_key=false;assert(inject(TGR_PRESS)==TGR_OK&&intercepts==3&&group_sends==1&&sent_key==TIO_STOCK_KEY_CONFIRM);
  assert(inject(TGR_BACK)==TGR_OK&&intercepts==4&&group_sends==2&&sent_key==TIO_STOCK_KEY_BACK);
  top_app="com.rayneo.liteos.navigation";assert(inject(TGR_BACK)==TGR_OK&&intercepts==5&&group_sends==3&&sent_key==TIO_STOCK_KEY_BACK);top_app="com.rayneo.liteos.launcher";}
 /* TMG23 card hold, the remote's raw-skip: over a card that owns the knob (tio_card_up true) a remote
  * step skips the raw broadcast and keeps the LVGL step (the card pages); with the predicate false (the guard off, no card,
  * a reply bar) both run once, as before. The predicate is asked only for a knob step with the screen on and no step
  * pending. */
 {reset();assert(control());unsigned seen=raw_callbacks,steps=simulated_steps,ups=card_up_calls;card_held=true;
  assert(inject(TGR_NEXT)==TGR_OK&&raw_callbacks==seen&&simulated_steps==steps+1&&last_sim==1&&card_up_calls==ups+1&&find()->synthetic_depth==0);
  assert(inject(TGR_PREVIOUS)==TGR_OK&&raw_callbacks==seen&&simulated_steps==steps+2&&last_sim==-1&&card_up_calls==ups+2);
  card_held=false;assert(inject(TGR_NEXT)==TGR_OK&&raw_callbacks==seen+1&&simulated_steps==steps+3&&card_up_calls==ups+3);
  card_held=true;awake=false;ups=card_up_calls;steps=simulated_steps;assert(inject(TGR_NEXT)==TGR_WAKE_ONLY&&card_up_calls==ups&&simulated_steps==steps);awake=true;
  {int16_t pending=1;memcpy(encoder+TIO_STOCK_ENCODER_STEP,&pending,sizeof pending);assert(inject(TGR_NEXT)==TGR_BUSY&&card_up_calls==ups);pending=0;memcpy(encoder+TIO_STOCK_ENCODER_STEP,&pending,sizeof pending);}
  keypad_present=true;ups=card_up_calls;assert(inject(TGR_PRESS)==TGR_OK&&card_up_calls==ups);   /* the crown: not a knob step */
  /* TMG24 F6: off the LVGL thread (or before a held wheel read recorded it) the card counts as not up: the raw sample goes
   * out as on TMG22, and the predicate, and so G, is not read at all */
  host_ui_thread=false;ups=card_up_calls;seen=raw_callbacks;steps=simulated_steps;
  assert(inject(TGR_NEXT)==TGR_OK&&raw_callbacks==seen+1&&simulated_steps==steps+1&&card_up_calls==ups);
  host_ui_thread=true;
  card_held=false;}
 /* TMG23 card hold, the calibration cancel: tgr_knob_held cancels an ACTIVE phone-started session
  * (samples and net kept, as a cancel keeps them) and returns the live detent exactly as tio_knob_detent() does; the phone's
  * STOP then answers OK with the session still CANCELED and no estimate. With no session it changes nothing, and with no
  * control state it creates none. */
 {reset();assert(fm_menu_rows()==3);*(uint32_t *)(app+TIO_STOCK_MENU_SELECTED)=TT_CAMERA;assert(fm_tiles_apply(app));
  TDCommand kq={TDQ_KNOB_START,300,1,30000};assert(tgr_knob_command(app,&kq,now_ms)==TK_OK&&find()->knob.state==TK_ACTIVE);
  now_ms+=100;tgr_knob_observe(app,800,now_ms);assert(find()->knob.samples==1&&find()->knob.net==800);
  unsigned allocated=allocations,before_reads=reads;now_ms+=50;
  const unsigned d=tgr_knob_held(now_ms);
  assert(find()->knob.state==TK_CANCELED&&find()->knob.samples==1&&find()->knob.net==800&&d==tio_knob_detent()&&d==400&&allocations==allocated&&reads==before_reads);
  kq=(TDCommand){TDQ_KNOB_STOP,300,2,0};assert(tgr_knob_command(app,&kq,now_ms)==TK_OK&&find()->knob.state==TK_CANCELED);
  uint64_t per=0;assert(!tk_estimate(&find()->knob,&per));
  TKState held=find()->knob;assert(tgr_knob_held(now_ms+10)==400&&!memcmp(&held,&find()->knob,sizeof held));   /* no ACTIVE session: unchanged */
  reset();TKState none;memset(&none,0,sizeof none);
  {TMLStored stored=tml_load(&tml_io);assert(tml_store(&tml_io,&stored,3,500));}
  assert(control()&&find()->knob.state==TK_ABSENT);held=find()->knob;assert(tgr_knob_held(now_ms)==500&&tio_knob_detent()==500&&!memcmp(&held,&find()->knob,sizeof held));
  reset();assert(tgr_knob_held(now_ms)==400&&!timer.user&&!find()&&allocations==0&&writes==0);   /* no control state: none made */
 }
 expected_knob=TK_CANCELED;
#if defined(TD_STOCK_10722) && TD_STOCK_10722
 /* Nothing to remember it by (no controller, or its settings not loaded yet): stock's rebuild runs, page or not. */
 reset();assert(!fm_tiles_hold(app,true)&&!find()&&allocations==0);assert(control()&&!fm_tiles_hold(app,true)&&!find()->held);
#endif
 /* The text size: a size stored by an earlier boot reaches the fonts from the timer, not from the load, after the guard has said
  * on and the fonts are in, once. A SET is read back, kept and shown at the next tick; a SET of an older phone keeps it.
  * The fast-turn level in the same record stays as it was through all of them. */
 {reset();uint8_t rep[32];TMLStored stored=tml_load(&tml_io);assert(tml_store_text(&tml_io,&stored,3,0,1+TML_TEXT_SMALL)&&tml_store_knob(&tml_io,&stored,3,0,1+TML_FAST_STRONG));
  TDSample st={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=1,.sequence=1};tgr_runtime_snapshot(&st);assert(st.caps&TD_CAP_TEXT_SIZE);   /* the bit that makes the phone ask */
  host_guard=host_fonts=false;text_size=-1;text_calls=0;
  assert(fm_menu_rows()==3&&!text_calls);
  for(int i=0;i<30;i++)timer.callback(&timer);assert(!text_calls);                       /* the start: the guard has not decided */
  host_guard=true;timer.callback(&timer);assert(text_calls==1&&text_size==-1);           /* the fonts are not in yet: asked again */
  host_fonts=true;timer.callback(&timer);assert(text_calls==2&&text_size==TML_TEXT_SMALL);
  for(int i=0;i<30;i++)timer.callback(&timer);assert(text_calls==2);
  assert(layout_request((TMLCommand){.op=TML_QUERY,.request=60,.client=9,.caps=TML_PEER_TEXT},rep)&&rep[7]==TML_OK&&rep[27]==((1+TML_TEXT_SMALL)<<TML_TEXT_SHIFT|(1+TML_FAST_STRONG)));
  assert(layout_request((TMLCommand){.op=TML_SET,.request=61,.client=9,.token=77,.generation=u32(rep+16),.rows=3,.caps=TML_PEER_TEXT,.text=1+TML_TEXT_MEDIUM},rep)&&rep[7]==TML_OK&&rep[27]==((1+TML_TEXT_MEDIUM)<<TML_TEXT_SHIFT|(1+TML_FAST_STRONG)));
  assert(text_size==TML_TEXT_SMALL);timer.callback(&timer);assert(text_size==TML_TEXT_MEDIUM);
  assert(layout_request((TMLCommand){.op=TML_QUERY,.request=62,.client=9,.caps=TML_PEER_TEXT},rep)&&layout_request((TMLCommand){.op=TML_SET,.request=63,.client=9,.token=77,.generation=u32(rep+16),.rows=3,.caps=TML_PEER_TEXT,.text=1+TML_TEXT_SMALL},rep)&&rep[7]==TML_OK);
  timer.callback(&timer);assert(text_size==TML_TEXT_SMALL);
  assert(layout_request((TMLCommand){.op=TML_QUERY,.request=64,.client=9},rep)&&!rep[27]&&layout_request((TMLCommand){.op=TML_SET,.request=65,.client=9,.token=77,.generation=u32(rep+16),.rows=2},rep)&&rep[7]==TML_OK&&!rep[27]);
  timer.callback(&timer);assert(text_size==TML_TEXT_SMALL);
  free(timer.user);timer=(HostTimer){0};text_size=-1;assert(fm_menu_rows()==2);timer.callback(&timer);assert(text_size==TML_TEXT_SMALL&&tio_knob_fast(now_ms)==TKF_STRONG);   /* a restart */
  /* A restart after which nobody opens the menu: the timer reads the record itself, once and not before the guard says on. */
  free(timer.user);timer=(HostTimer){0};text_size=-1;text_calls=0;host_guard=host_fonts=false;assert(control());{unsigned r=reads;
   for(int i=0;i<30;i++)timer.callback(&timer);assert(reads==r&&!text_calls);
   host_guard=true;for(int i=0;i<3;i++)timer.callback(&timer);assert(reads==r+2&&text_calls==3&&text_size==-1);
   host_fonts=true;for(int i=0;i<3;i++)timer.callback(&timer);assert(reads==r+2&&text_calls==4&&text_size==TML_TEXT_SMALL&&!find()->settings_loaded);
   assert(fm_menu_rows()==2&&find()->settings_loaded);}
  reset();text_size=-1;assert(fm_menu_rows()==3);timer.callback(&timer);assert(text_size==TML_TEXT_DEFAULT);                              /* nothing stored */
  reset();text_size=-1;assert(control());timer.callback(&timer);assert(text_size==TML_TEXT_DEFAULT);
 }
#ifdef TT_TUNER_TILE
 /* The order of a build without the tuner: Camera, Focus, Display (0), Music, My Apps (4), Navigation, with Navigation and My Apps hidden. */
 {const uint8_t was[6]={5,3,0,2,4,1},is[TT_ITEMS]={6,3,0,2,5,1,4};uint8_t v3[32]={'T','T','C','1',3,6,1u<<1|1u<<4};v3[8]=7;memcpy(v3+12,was,6);w32(v3+28,tt_crc(v3,28));
  reset();memcpy(files[3][1].bytes,v3,32);files[3][1].len=32;assert(fm_menu_rows()==3);TTStored *s=&find()->tiles.stored;
  assert(s->readable&&s->generation==7&&s->bank==1&&!memcmp(s->config.order,is,TT_ITEMS)&&s->config.hide==(1u<<1|1u<<5)&&!writes);
  TTVisible v;assert(fm_tiles_adopt(app,&v)&&v.count==5&&v.ids[0]==TT_CAMERA&&v.ids[4]==4);
  /* The phone moves the tuner to the front: version 4 in the other bank, the version-3 file stays. The next change fills the second bank. */
  TTConfig c=s->config;memmove(c.order+1,c.order,TT_ITEMS-1);c.order[0]=4;uint16_t rank;assert(tt_rank(&c,&rank));
  TTReply q=request((TTCommand){.op=TT_QUERY,.request=70,.client=2});assert(q.result==TT_OK&&q.generation==7);
  assert(request((TTCommand){.op=TT_SET,.request=71,.client=2,.token=q.token,.generation=7,.rank=rank,.hide=0}).result==TT_OK);
  assert(writes==1&&files[1][0].len==32&&files[1][0].bytes[4]==TT_VERSION&&files[1][1].len==-1&&!memcmp(files[3][1].bytes,v3,32));
  free(timer.user);timer=(HostTimer){0};assert(fm_menu_rows()==3);s=&find()->tiles.stored;assert(s->generation==8&&s->bank==0&&s->config.order[0]==4&&!s->config.hide);
  c.hide=1;assert(tt_store(&tt_io,s,&c)&&files[1][1].len==32&&s->generation==9&&!memcmp(files[3][1].bytes,v3,32));
  unsigned r3=v3_reads;s->generation=0;assert(tt_load(&tt_io).generation==9&&v3_reads==r3);                      /* both version-4 files: the old ones are not looked at */
  /* Damaged, cut short, of version 2 or with a tile twice: the standard order, and it can be changed. */
  TTConfig standard;tt_default(&standard);
  for(unsigned k=0;k<4;k++){reset();memcpy(files[3][1].bytes,v3,32);files[3][1].len=k==1?31:32;if(k==0)files[3][1].bytes[6]^=4;if(k==2){files[3][1].bytes[4]=2;w32(files[3][1].bytes+28,tt_crc(files[3][1].bytes,28));}
   if(k==3){memset(files[3][1].bytes+12,3,6);w32(files[3][1].bytes+28,tt_crc(files[3][1].bytes,28));}
   assert(fm_menu_rows()==3);s=&find()->tiles.stored;assert(s->readable&&!s->generation&&!memcmp(s->config.order,standard.order,TT_ITEMS)&&!s->config.hide&&tt_store(&tt_io,s,&c));}
 }
#endif
 test_language();
 reset();fail_alloc=true;assert(fm_menu_rows()==3&&!timer.user&&reads==0&&fm_tile_count()==TT_ITEMS);reset();fail_timer=true;assert(fm_menu_rows()==3&&!timer.user&&allocations==1&&frees==1&&reads==0);reset();cycle=true;assert(!control()&&nexts==512&&allocations==0);cycle=false;
 {bool was=tgr_runtime_allowed();host_locked=true;assert(!tgr_runtime_allowed());host_locked=false;assert(tgr_runtime_allowed()==was);}   /* locked: no remote, lease or settings family */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
 reset();puts("PASS native remote: production lazy load, bounded lookup, grant/write/readback, the active map through stock's rebuild (no menu write, failed-append retry), stock's own rebuild held while a module page is up and then run once, the relabel on a language change and native IO fault/progress handling; 7 module items (stock builds its own list), stock Navigation input allowed and Do Not Disturb refused, both encoder directions, busy encoder, keypad confirm/back, no rebuild of an unarmed menu; TMG23: no raw step over a held card (the LVGL step kept), both as before when the predicate is false, the calibration cancel of tgr_knob_held; RayNeo's language before our stored one, in the pages, for the PIN screen and in the status");return 0;
#else
 reset();puts("PASS native remote: production lazy load, bounded lookup, grant/write/readback, safe active-map switch and native IO fault/progress handling; 14 items (8 stock + 6 module), stock Navigation input allowed and Do Not Disturb refused, both encoder directions, busy encoder, keypad confirm/back, no write to an unarmed menu; TMG23: no raw step over a held card (the LVGL step kept), both as before when the predicate is false, the calibration cancel of tgr_knob_held; RayNeo's language before our stored one, in the pages, for the PIN screen and in the status");return 0;
#endif
}
