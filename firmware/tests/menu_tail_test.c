/* Runtime size check and tail canary (menu9.h, menu10.c m8_hook_ctor, port_allocate.c), host model.
 *
 * The whole of menu10.c and port_allocate.c is linked against the stubs below; tests/menu_tail_host_test.py compiles it
 * with the tree's base flags and MENU_TAIL_COUNT_EDIT, the immediate of the carousel count edit in build-inputs.json.
 * port_stock_new mallocs exactly the size it is asked for, so AddressSanitizer catches any access past the module's
 * allocation. The model constructor writes exactly TIO_STOCK_MENU_BYTES bytes (label index -1, motion count
 * max(N,1) as stock's motion init does), and variants of it overrun, move the label index or keep another count, alone or
 * in any combination. Two more variants overrun the whole tail (with the fill minus one, or
 * with zeros), and port_stock_new can hand the same block out again, so a menu can be destroyed and built a second and
 * third time on one address or on another.
 * 1.0.7.22: no count edit exists (the 1.0.6.11 to 1.0.7.22 table retires it: stock resets the
 * count from its own tile list after the build), so the model constructor writes stock's own count,
 * TIO_STOCK_MENU_CTOR_COUNT, and its -1 word at TIO_STOCK_MENU_CTOR_MARK; the variants move the -1 word or write the
 * module's item count instead. The hooks are the 1.0.7.22 set (records, tile, label key, launch by id, knob, rebuild and
 * relabel beside show, hide, destroy, event and message), each checked on an unarmed menu (stock's call only, nothing of
 * the module) and on an armed one.
 * Host only: no device, no stock bytes. */
#include "common-v1/tio_text.h"
#include "music-runtime-v1/menu_tiles.h"
#include "common-v1/menu_wheel.h"
#include "menu-grid-v2/tile_native.h"
#include "diagnostics-v1/runtime_native.h"
#include "menu-grid-v2/menu_config.h"
#include "camera-v1/camera_native.h"
#include "app-runtime-v1/app_service.h"
#include "navigation-runtime-v1/menu9.h"
#include "menu8-renderer.h"
#include "music-runtime-v1/music_service.h"
#include "focus-v1/focus_service.h"
#include "focus-v1/focus_menu.h"
#include "diagnostics-v1/diagnostics_service.h"
#if TIO_DISPLAY_RUNTIME
#include "display-runtime-v1/native_display_file.h"
#endif
#if defined(TD_STOCK_10722) && TD_STOCK_10722
#include "music-runtime-v1/menu_records.h"
#endif
#include <assert.h>
#include <limits.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#if defined(TD_STOCK_10722) && TD_STOCK_10722
#ifdef MENU_TAIL_COUNT_EDIT
#error "1.0.7.22 has no carousel count edit: the constructor check reads stock's own count (menu_tail_host_test.py)"
#endif
_Static_assert(TIO_STOCK_MENU_CTOR_COUNT!=TIO_MENU_ITEMS,"the wrong-count variant (the module's item count) is not stock's count");
#else
#ifndef MENU_TAIL_COUNT_EDIT
#error "compile with -DMENU_TAIL_COUNT_EDIT=<the carousel count edit's movs immediate> (menu_tail_host_test.py)"
#endif
_Static_assert(MENU_TAIL_COUNT_EDIT==TIO_MENU_ITEMS,"the carousel count edit writes the module's item count");
#endif
#if !TIO_DISPLAY_RUNTIME
#error "the firmware build sets TIO_DISPLAY_RUNTIME=1; compile this model the same way"
#endif

/* ---- call counters ---------------------------------------------------------------------------------------------- */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
enum { S_CTOR, S_SHOW, S_HIDE, S_DESTROY, S_EVENT, S_MESSAGE, S_RECORDS, S_TILE, S_LABEL_KEY, S_LAUNCH, S_KNOB, S_REBUILD,
       S_LABELS, S_COUNT };
#else
enum { S_CTOR, S_SHOW, S_HIDE, S_DESTROY, S_WHEEL, S_EVENT, S_NAMES, S_DOTS, S_DELETE_DOTS, S_LOTTIE, S_APP_ID,
       S_REFRESH_LABEL, S_MESSAGE, S_COUNT };
#endif
static unsigned stock_calls[S_COUNT];
#if defined(TD_STOCK_10722) && TD_STOCK_10722
extern bool m8_hook_rebuild_held(void *);
extern void m8_hook_records(M8Records *,void *),m8_hook_tile(void *,int),m8_hook_knob(int32_t,void *),m8_menu_rebuild(void *),m8_menu_relabel(void);
extern const char *m8_hook_label_key(void *,int);
extern bool m8_hook_launch_id(const char *);
static const char *stock_id(int);   /* stock's answer per index (below) */
#endif
static unsigned ui_calls;                /* every LVGL, lottie and menu_* call, and the render API */
static unsigned module_calls;            /* slot creation and teardown, page and service work */
static unsigned trace_event,trace_result,traces;
static unsigned broken_shows;            /* trace lines with event 142: a broken canary seen at a menu show */
static int wheel_delta;
static size_t requested;
static uint8_t *app;
enum { FAIL_FILL=1u, FAIL_LABEL=2u, FAIL_COUNT=4u };   /* the constructor check's failure bits (m8_hook_ctor) */
/* Constructor variants that are not failure bits themselves (both make the fill check fail, bit FAIL_FILL):
 * OVERRUN_TAIL writes every word from the end of the stock object to the end of the allocation with the fill minus one,
 *   as seen in the emulator: the canary word is then neither key, zero nor fill. On the host
 *   the 4-byte FAIL_FILL overrun lands in the alignment gap before the tail, not on the canary; on the 32-bit target
 *   the tail starts right after the stock object, so that overrun reaches the canary, which this variant models.
 * OVERRUN_ZERO writes zero over the same words: a zero canary reads as "disarmed by the destructor". */
enum { OVERRUN_TAIL=8u, OVERRUN_ZERO=16u };
static unsigned ctor_mode;               /* 0 in bounds, or FAIL_* bits: overrun by 4 bytes, label index moved, motion count 13 */
static uint8_t *reuse_block;             /* non-NULL: port_stock_new hands out this block again (the allocator reused the address) */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
#define MT_BYTES TIO_TAIL_END
#else
#define MT_BYTES 0x200
#endif
static uint8_t after_ctor[MT_BYTES];        /* the allocation as stock_ctor left it */
static unsigned destroy_probe;           /* 1: stock_destroy checks the menu reads as unarmed from inside it */
static unsigned page_seen;               /* 1 when tdp_native_dispatch got a NULL page */

static void ui(void){ui_calls++;}
static unsigned stock_total(void){unsigned n=0;for(unsigned i=0;i<S_COUNT;i++)n+=stock_calls[i];return n;}
static uint32_t *word_at(unsigned off){return (uint32_t *)(app+off);}
/* A pointer field of the 32-bit stock layout, written the way the driver's host_ptr reads it (unaligned on a 64-bit host). */
static void put_ptr(unsigned off,void *v){memcpy(app+off,&v,sizeof v);}

/* ---- the allocation and the model constructor ---------------------------------------------------------------- */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
static bool allocating_menu;static unsigned record_blocks,record_frees;   /* construct() sets allocating_menu around port_allocate_menu */
void *port_stock_new(size_t n){if(!allocating_menu){record_blocks++;return malloc(n);}
  requested=n;if(reuse_block){uint8_t *p=reuse_block;reuse_block=NULL;return p;}return malloc(n);}
void port_stock_delete(void *p){record_frees++;free(p);}
#else
void *port_stock_new(size_t n){requested=n;if(reuse_block){uint8_t *p=reuse_block;reuse_block=NULL;return p;}return malloc(n);}
#endif
void *stock_ctor(void *p){
  stock_calls[S_CTOR]++;assert(p==app);
  unsigned bytes=TIO_STOCK_MENU_BYTES+(ctor_mode&FAIL_FILL?4u:0u);
  memset(p,0x11,bytes);
  if(ctor_mode&(OVERRUN_TAIL|OVERRUN_ZERO))
    for(uint32_t off=TIO_STOCK_MENU_BYTES;off+4u<=requested;off+=4u)*word_at(off)=ctor_mode&OVERRUN_TAIL?TIO_TAIL_FILL-1u:0u;
#if defined(TD_STOCK_10722) && TD_STOCK_10722
  *word_at(TIO_STOCK_MENU_CTOR_MARK)=ctor_mode&FAIL_LABEL?0u:UINT32_MAX;   /* FAIL_LABEL: the -1 word is not where stock_layout.h says */
  *word_at(TIO_STOCK_MENU_MOTION+TIO_STOCK_MOTION_COUNT)=ctor_mode&FAIL_COUNT?(uint32_t)TIO_MENU_ITEMS:(uint32_t)TIO_STOCK_MENU_CTOR_COUNT;
#else
  *word_at(TIO_STOCK_MENU_LABEL_INDEX)=ctor_mode&FAIL_LABEL?0u:UINT32_MAX;
  unsigned n=ctor_mode&FAIL_COUNT?13u:(unsigned)MENU_TAIL_COUNT_EDIT;*word_at(TIO_STOCK_MENU_MOTION+TIO_STOCK_MOTION_COUNT)=n?n:1u;
#endif
  assert(requested<=sizeof after_ctor);memcpy(after_ctor,p,requested);
  return p;
}

/* ---- stock trampolines ------------------------------------------------------------------------------------------- */
void stock_show(void *p){assert(p==app);stock_calls[S_SHOW]++;}
void stock_hide(void *p){assert(p==app);stock_calls[S_HIDE]++;}
void stock_destroy(void *p){
  assert(p==app);stock_calls[S_DESTROY]++;
  if(destroy_probe){   /* a hook stock's destructor reaches sees an unarmed menu and touches nothing */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
    assert(!m8_tail(app));uint8_t before[MT_BYTES];memcpy(before,app,requested);unsigned u=ui_calls,r=stock_calls[S_REBUILD];
    m8_hook_tile(app,0);assert(m8_hook_label_key(app,0)==stock_id(0));m8_menu_rebuild(app);
    assert(!memcmp(before,app,requested)&&ui_calls==u&&stock_calls[S_REBUILD]==r);
#else
    assert(!m8_tail(app));uint8_t before[MT_BYTES];memcpy(before,app,requested);unsigned u=ui_calls;
    assert(!m8_hook_frame(app,100));m8_hook_label_frame(app,100);m8_hook_indicator(app,100,0);
    assert(!memcmp(before,app,requested)&&ui_calls==u);
#endif
  }
}
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
void stock_wheel(void *p,int delta){assert(p==app);stock_calls[S_WHEEL]++;wheel_delta=delta;}
#endif
bool stock_event(void *p,void *e){assert(p==app);(void)e;stock_calls[S_EVENT]++;return true;}
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
void stock_names(void *p){assert(p==app);stock_calls[S_NAMES]++;}
void stock_dots(void *p){assert(p==app);stock_calls[S_DOTS]++;}
void stock_delete_dots(void *p){assert(p==app);stock_calls[S_DELETE_DOTS]++;}
void stock_lottie(void *p){assert(p==app);stock_calls[S_LOTTIE]++;}
#endif
/* Stock's lookup bounds the index itself and answers for any int; each index here gets its own answer, so a test can
 * tell which index stock was asked about. */
static const char stock_ids[TIO_MENU_ITEMS+2][3];static int stock_id_asked;
static const char *stock_id(int i){return i>=0&&i<TIO_MENU_ITEMS+2?stock_ids[i]:"stock";}
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
const char *stock_app_id(int i){stock_calls[S_APP_ID]++;stock_id_asked=i;return stock_id(i);}
void stock_refresh_label(void *p,int i){assert(p==app&&i>=0&&i<(int)TIO_STOCK_MENU_TILES);stock_calls[S_REFRESH_LABEL]++;}
#endif
void stock_message(void *h,const TIONativeMessage *m){(void)h;(void)m;stock_calls[S_MESSAGE]++;}
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
extern int m8_impl_frame_start(int),m8_impl_frame_index(int);
int m8_hook_frame_start(int index){return m8_impl_frame_start(index);}   /* the assembler shims of trampolines.S */
int m8_hook_frame_index(int frame){return m8_impl_frame_index(frame);}
#endif

#if defined(TD_STOCK_10722) && TD_STOCK_10722
/* 1.0.7.22: stock's record builder gives a list of STOCK_RECORDS records with synthetic ids ("s0", "s1", ...) in one
 * malloc block, as the builder's own allocation (the records hook releases it through port_stock_delete). */
enum { STOCK_RECORDS=3 };
void stock_records(M8Records *out){stock_calls[S_RECORDS]++;uint8_t *b=calloc(STOCK_RECORDS,M8_RECORD_BYTES);assert(b);
  for(unsigned i=0;i<STOCK_RECORDS;i++){uint8_t *r=b+(size_t)i*M8_RECORD_BYTES;r[0]=2u<<1;r[1]='s';r[2]=(uint8_t)('0'+i);}
  *out=(M8Records){b,b+STOCK_RECORDS*M8_RECORD_BYTES,b+STOCK_RECORDS*M8_RECORD_BYTES};}
static int tile_asked;
void stock_tile(void *p,int i){assert(p==app);stock_calls[S_TILE]++;tile_asked=i;}
const char *stock_label_key(void *p,int i){assert(p==app);stock_calls[S_LABEL_KEY]++;stock_id_asked=i;return stock_id(i);}
static const char *launched;
bool stock_launch_id(const char *id){stock_calls[S_LAUNCH]++;launched=id;return true;}
static int32_t knob_delta;static void *knob_motion;
void stock_knob(int32_t d,void *motion){stock_calls[S_KNOB]++;knob_delta=d;knob_motion=motion;}
/* The fast-turn extra (global-remote-v1/remote_native.c), scripted; the rule itself is knob_fast_test.c's. */
static int32_t knob_more;static unsigned knob_asks;static int knob_index,knob_count;
int32_t tio_knob_counts(int32_t d,int index,int count,uint32_t now){(void)d;(void)now;knob_asks++;knob_index=index;knob_count=count;return knob_more;}
/* Going on over an end (tmg9_wheel_hook_test.c has it): the stock_knob above leaves the running sum alone, so neither may be reached. */
bool tio_knob_wrap(void){fprintf(stderr,"FAIL: a wrap was asked for\n");abort();}
void stock_motion_jump(void *motion,int i){(void)motion;fprintf(stderr,"FAIL: the list jumped to %d\n",i);abort();}
void stock_rebuild(void *p){assert(p==app);stock_calls[S_REBUILD]++;}
static uint8_t chooser[16];void *stock_chooser(void){return chooser;}   /* stock's shortcut chooser, never up here */
void *volatile tio_notif_page;   /* no notification card either */
void stock_labels(void *p){assert(p==app);stock_calls[S_LABELS]++;}
#endif

/* ---- stock natives, LVGL, lottie and menu_* ----------------------------------------------------------------------- */
void native_unregister_wheel(void *p){(void)p;module_calls++;}
void native_snap(void *p){(void)p;ui();}
void native_report_activity(void){module_calls++;}
bool native_wake_overlay(void){return false;}
bool native_has_flag(void *p,uint32_t f){(void)p;(void)f;return false;}
static unsigned event_code=TIO_STOCK_EVENT_KEY,event_key=TIO_STOCK_KEY_CONFIRM;
unsigned native_event_code(void *e){(void)e;return event_code;}
unsigned native_event_key(void *e){(void)e;return event_key;}
static int objects[64];static unsigned next_object;
static void *object(void){ui();return &objects[next_object++%64];}
void *native_label_create(void *p){(void)p;return object();}
void native_label_text(void *o,const char *s){(void)o;(void)s;ui();}
void native_text_color(void *o,uint32_t a,uint32_t b){(void)o;(void)a;(void)b;ui();}
void native_align(void *o,int a,int x,int y){(void)o;(void)a;(void)x;(void)y;ui();}
void native_log(unsigned a,unsigned b,unsigned c,unsigned d,const char *f,...){
  (void)a;(void)b;(void)c;(void)d;assert(!strcmp(f,"[TurboMenu8] event=%u result=%u"));
  va_list v;va_start(v,f);trace_event=va_arg(v,unsigned);trace_result=va_arg(v,unsigned);va_end(v);traces++;
  if(trace_event==142){assert(trace_result==0);broken_shows++;}
}
void *tio_lv_obj_create_ex(void *p,uint32_t f){(void)p;(void)f;return object();}
void tio_lv_obj_delete(void *o){(void)o;ui();}
void tio_lv_obj_set_size(void *o,int w,int h){(void)o;(void)w;(void)h;ui();}
void tio_lv_obj_add_flag(void *o,uint32_t f){(void)o;(void)f;ui();}
void tio_lv_obj_remove_flag(void *o,uint32_t f){(void)o;(void)f;ui();}
void tio_lv_obj_set_style_bg_color(void *o,uint32_t c,uint32_t s){(void)o;(void)c;(void)s;ui();}
void tio_lv_obj_set_style_bg_opa(void *o,uint8_t a,uint32_t s){(void)o;(void)a;(void)s;ui();}
void tio_lv_image_set_src(void *o,const void *source){(void)o;(void)source;ui();}
unsigned fm_icon_row(unsigned id){return id;}
void menu_remove_styles(void *o){(void)o;ui();}
void menu_opa(void *o,uint8_t a,uint32_t s){(void)o;(void)a;(void)s;ui();}
void menu_translate(void *o,int x,uint32_t s){(void)o;(void)x;(void)s;ui();}
void menu_lottie_frame(void *o,int f){(void)o;(void)f;ui();}
void *menu_font(int a,int b){(void)a;(void)b;ui();return NULL;}
void menu_text_font(void *o,void *f,uint32_t s){(void)o;(void)f;(void)s;ui();}
void menu_text_align(void *o,int a,uint32_t s){(void)o;(void)a;(void)s;ui();}
static void api_hidden(void *o,bool h){(void)o;(void)h;ui();}
const M8RenderAPI m8_native_api={.hidden=api_hidden};
static uint32_t clock_ms=1000;
uint32_t stream_tick(void){return clock_ms;}
int stream_queue_send(unsigned q,const TIONativeMessage *m){(void)q;(void)m;return 0;}
static unsigned lang_now,text_lang;   /* the language now, and the one the last text was asked in */
unsigned tio_lang(void){return lang_now;}
const char *tio_text(unsigned key,unsigned lang){(void)key;text_lang=lang;return "x";}
/* The chain the message hook follows to find the menu: the ViewManager singleton -> manager -> menu. */
_Alignas(16) static uint8_t manager_bytes[TIO_STOCK_MANAGER_MENU+sizeof(void *)];
void *volatile tio_view_manager_global;

/* ---- module services: slots, pages, files and messages ------------------------------------------------------------ */
static TNNavSlot *made_slot;
TNNavSlot *tn_slot_create(void *p){assert(p==app);module_calls++;made_slot=calloc(1,sizeof *made_slot);return made_slot;}
void tn_slot_destroy(TNNavSlot *s){module_calls++;if(s){assert(s==made_slot);free(s);made_slot=NULL;}}
void tn_slot_hidden(TNNavSlot *s){(void)s;module_calls++;}
bool tn_slot_visible(TNNavSlot *s){(void)s;return false;}
bool tn_slot_open(TNNavSlot *s){(void)s;module_calls++;return true;}
static TMMusicSlot music_slot;static TFSlot focus_slot;static TAPMenu apps_menu;static TCSlot camera;
TMMusicSlot *tm_slot_create(void *p){(void)p;module_calls++;return &music_slot;}
void tm_slot_destroy(TMMusicSlot *s){(void)s;module_calls++;}
void tm_slot_hidden(TMMusicSlot *s){(void)s;module_calls++;}
void tm_slot_wheel(TMMusicSlot *s,int d){(void)s;(void)d;module_calls++;}
bool tm_slot_visible(TMMusicSlot *s){(void)s;return false;}
bool tm_slot_open(TMMusicSlot *s){(void)s;module_calls++;return true;}
TFSlot *tf_slot_create(void *p){(void)p;module_calls++;return &focus_slot;}
void tf_slot_destroy(TFSlot *s){(void)s;module_calls++;}
void tf_slot_hidden(TFSlot *s){(void)s;module_calls++;}
void tf_slot_wheel(TFSlot *s,int d){(void)s;(void)d;module_calls++;}
bool tf_slot_visible(TFSlot *s){(void)s;return false;}
bool tf_slot_open(TFSlot *s){(void)s;module_calls++;return true;}
TAPMenu *tap_menu_create(void *p){(void)p;module_calls++;return &apps_menu;}
void tap_menu_destroy(TAPMenu *m){(void)m;module_calls++;}
void tap_service_hidden(void *p){(void)p;module_calls++;}
bool tap_service_visible(void *p){(void)p;return false;}
void tap_service_wheel(void *p,int d){(void)p;(void)d;module_calls++;}
bool tap_service_open(void *p){(void)p;module_calls++;return true;}
#if TIO_TUNER
void tu_service_hidden(void *p){(void)p;module_calls++;}
bool tu_service_visible(void *p){(void)p;return false;}
void tu_service_wheel(void *p,int d){(void)p;(void)d;module_calls++;}
bool tu_service_open(void *p){(void)p;module_calls++;return true;}
#endif
TCSlot *tc_slot_create(void *p){(void)p;module_calls++;return &camera;}
void tc_slot_destroy(TCSlot *s){(void)s;module_calls++;}
void tc_slot_hidden(TCSlot *s){(void)s;module_calls++;}
bool tc_slot_open(TCSlot *s){(void)s;module_calls++;return true;}
bool tc_native_visible(void *p){(void)p;return false;}
void tc_native_wheel(void *p,int d){(void)p;(void)d;module_calls++;}
void td_slot_destroy(TNNavSlot *s){(void)s;module_calls++;}
void tgr_knob_cancel(void *p,uint32_t now){(void)p;(void)now;}
void tgr_knob_observe(void *p,int32_t d,uint32_t now){(void)p;(void)d;(void)now;}
void fm_show(void *p){(void)p;module_calls++;}
void fm_hide(void *p){(void)p;module_calls++;}
void fm_sync(void *p){(void)p;module_calls++;}
void fm_destroy(void *p){(void)p;module_calls++;}
unsigned fm_menu_rows(void){return 1;}
unsigned fm_tile_count(void){return TIO_MENU_ITEMS;}
static bool remapped;   /* a non-default active tile map: rank r shows tile TIO_MENU_LAST-r */
unsigned fm_tile_id(unsigned rank){return remapped&&rank<TIO_MENU_ITEMS?TIO_MENU_LAST-rank:rank;}
unsigned fm_tile_rank(unsigned id){return id<TIO_MENU_ITEMS?id:255u;}
static unsigned forgets;
void fm_tiles_forget(void *p){assert(p==app);forgets++;}
int fm_wheel_step(void *p,int index,int count,int delta,uint32_t now){(void)p;(void)index;(void)count;(void)delta;(void)now;module_calls++;return FM_STEP_NO_CONTROL;}
#if defined(TD_STOCK_10722) && TD_STOCK_10722
/* 1.0.7.22: the controller calls of the records hook and the show (remote_native.c and focus-v1 in the firmware). The
 * adopted order is the default one, or with `remapped` the reverse. No append fails here (stock's allocator never does). */
static unsigned changing,adopts;
void fm_list_changing(void *p){assert(p==app);module_calls++;changing++;}
void fm_tile_snapshot(TTVisible *out){memset(out,0,sizeof *out);memset(out->rank,255,sizeof out->rank);
  for(unsigned k=0;k<TIO_MENU_ITEMS;k++){unsigned id=remapped?TIO_MENU_LAST-k:k;out->ids[k]=(uint8_t)id;out->rank[id]=(uint8_t)k;}out->count=TIO_MENU_ITEMS;}
bool fm_tiles_adopt(void *p,TTVisible *out){assert(p==app&&m8_tail(p));module_calls++;adopts++;fm_tile_snapshot(out);return true;}
void fm_tiles_unadopt(void *p){(void)p;fprintf(stderr,"FAIL: the records append failed\n");abort();}
void fm_tiles_retry(void *p){(void)p;module_calls++;}
bool fm_tiles_apply(void *p){(void)p;module_calls++;return false;}
static unsigned holds;   /* the answer is the controller's with loaded settings: held exactly while a page is up */
bool fm_tiles_hold(void *p,bool page_up){assert(p==app&&m8_tail(p));module_calls++;holds++;return page_up;}
#endif
TDPNativePage *tdp_native_open(void *parent,uint32_t sid,TDPNativePage **owner){(void)parent;(void)sid;(void)owner;module_calls++;return NULL;}
void tdp_native_retire(TDPNativePage *p){(void)p;module_calls++;}
void tdp_native_knob(TDPNativePage *p,int32_t d,bool press){(void)p;(void)d;(void)press;module_calls++;}
static bool display_ours;
bool tdp_native_message_is_ours(const TIONativeMessage *m){(void)m;return display_ours;}
TDPResult tdp_native_dispatch(TDPNativePage *p,const TIONativeMessage *m){(void)m;page_seen=p==NULL;return (TDPResult)0;}
TIOImageResult tdp_native_file_receive(const TIONativeFile *f,TIOCopyEnqueue q){(void)f;(void)q;return TIO_FOREIGN;}
TIOImageResult tap_service_file(const TIONativeFile *f,TIOCopyEnqueue q){(void)f;(void)q;return TIO_FOREIGN;}
TIOImageResult tf_file_receive(const TIONativeFile *f,TIOCopyEnqueue q){(void)f;(void)q;return TIO_FOREIGN;}
TIOImageResult td_file_receive(const TIONativeFile *f,TIOCopyEnqueue q){(void)f;(void)q;return TIO_FOREIGN;}
TIOImageResult tm_file_receive(const TIONativeFile *f,TIOCopyEnqueue q){(void)f;(void)q;return TIO_FOREIGN;}
TIOImageResult tn_file_receive(const TIONativeFile *f,TIOCopyEnqueue q){(void)f;(void)q;return TIO_FOREIGN;}
/* The families that see every message, in their order: the camera, the board's stored layout, the remote. */
static const TIONativeMessage *message_seen;static unsigned turn_camera,turn_board,turn_remote,turns;
void tc_native_message(const TIONativeMessage *m){assert(m==message_seen);turn_camera=++turns;}
#if TIO_BOARD
void tb_cfg_message(const TIONativeMessage *m){assert(m==message_seen);turn_board=++turns;}
#endif
void tgr_native_message(const TIONativeMessage *m){assert(m==message_seen);turn_remote=++turns;}
bool tap_service_ours(const TIONativeMessage *m){(void)m;return false;}
void tap_service_message(const TIONativeMessage *m){(void)m;module_calls++;}
bool tf_message_is_ours(const TIONativeMessage *m){(void)m;return false;}
void tf_message_dispatch(const TIONativeMessage *m){(void)m;module_calls++;}
bool td_message_is_ours(const TIONativeMessage *m){(void)m;return false;}
void td_message_dispatch(const TIONativeMessage *m){(void)m;module_calls++;}
bool tm_message_is_ours(const TIONativeMessage *m){(void)m;return false;}
void tm_message_dispatch(const TIONativeMessage *m){(void)m;module_calls++;}
bool tn_message_is_ours(const TIONativeMessage *m){(void)m;return false;}
void tn_message_dispatch(const TIONativeMessage *m){(void)m;module_calls++;}

extern void *port_allocate_menu(void);
extern void *m8_hook_ctor(void *);
extern void m8_hook_show(void *),m8_hook_hide(void *),m8_hook_destroy(void *),m8_hook_wheel(void *,int);
extern bool m8_hook_event(void *,void *);
extern void m8_hook_render_slide(void *);
extern void m8_hook_message(void *,const TIONativeMessage *);

/* ---- helpers ------------------------------------------------------------------------------------------------------ */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
/* A short-form record's text (menu_records.h: the length << 1 in byte 0, then the text and its NUL). */
typedef struct {uint8_t length;char text[M8_RECORD_BYTES-1];} ShortRecord;
static const char *record_text(const uint8_t *r){return ((const ShortRecord *)(const void *)r)->text;}
#endif
static void reset_counts(void){memset(stock_calls,0,sizeof stock_calls);ui_calls=module_calls=traces=forgets=0;wheel_delta=0;page_seen=0;}
/* A new menu the way stock makes one: the allocation edit (port_allocate_menu), then the constructor edit. */
static void construct(unsigned mode){
#if defined(TD_STOCK_10722) && TD_STOCK_10722
  ctor_mode=mode;reset_counts();allocating_menu=true;app=port_allocate_menu();allocating_menu=false;assert(app);assert(requested==TIO_TAIL_END);
#else
  ctor_mode=mode;reset_counts();app=port_allocate_menu();assert(app);assert(requested==TIO_TAIL_END);
#endif
  /* the pre-fill covers every word from the end of the stock object to the end of the allocation */
  for(uint32_t off=TIO_STOCK_MENU_BYTES;off+4u<=TIO_TAIL_END;off+=4u)assert(*word_at(off)==TIO_TAIL_FILL);
  assert(m8_hook_ctor(app)==app&&stock_calls[S_CTOR]==1&&traces==1);
}
static void dispose(void){
  if(made_slot){free(made_slot);made_slot=NULL;}free(app);app=NULL;
  void *none=NULL;memcpy(manager_bytes+TIO_STOCK_MANAGER_MENU,&none,sizeof none);   /* the manager holds no freed menu */
}
/* Point the singleton at the manager, and the manager at menu. */
static void manager_holds(void *menu){
  tio_view_manager_global=manager_bytes;memcpy(manager_bytes+TIO_STOCK_MANAGER_MENU,&menu,sizeof menu);
}
/* Case 6: on an unarmed menu every stock-backed hook calls its stub exactly once (and nothing of the module), and every
 * replacement hook leaves the whole allocation byte-identical and calls no LVGL, lottie or menu_* function.
 * broken: the canary word was overwritten, so the one show prints event 142 once (and no other line); no other hook
 * prints event 142. */
static void unarmed_hooks(bool destroyed,bool broken){
  assert(!m8_tail(app));
  unsigned lines=traces,b=broken_shows;
  manager_holds(app);   /* the menu stock's app id caller and the message hook find */
  uint8_t before[MT_BYTES];
  #define SAME(call) do{memcpy(before,app,requested);unsigned u=ui_calls,s=stock_total(),mc=module_calls;call;\
    assert(!memcmp(before,app,requested)&&ui_calls==u&&stock_total()==s&&module_calls==mc);}while(0)
  #define ONCE(which,call) do{unsigned s=stock_total(),mc=module_calls,u=ui_calls;unsigned w=stock_calls[which];call;\
    assert(stock_calls[which]==w+1&&stock_total()==s+1&&module_calls==mc&&ui_calls==u);}while(0)
#if defined(TD_STOCK_10722) && TD_STOCK_10722
  /* 1.0.7.22: show, event and hide call stock once; the wheel hook (the page routing) calls nothing of stock's */
  ONCE(S_SHOW,m8_hook_show(app));assert(broken_shows==b+broken&&traces==lines+broken);
  ONCE(S_EVENT,assert(m8_hook_event(app,NULL)));
  ONCE(S_HIDE,m8_hook_hide(app));
  SAME(m8_hook_wheel(app,-37));
  /* records: stock's list only (no module record, no block of ours, no trace line) */
  {M8Records out={0};unsigned rb=record_blocks,rf=record_frees,l=traces,c=changing,d=adopts;
   ONCE(S_RECORDS,m8_hook_records(&out,app));
   assert(m8_records_count(&out)==STOCK_RECORDS&&record_blocks==rb&&record_frees==rf&&traces==l&&changing==c&&adopts==d);
   for(unsigned i=0;i<STOCK_RECORDS;i++)assert(m8_record_tile(out.begin+(size_t)i*M8_RECORD_BYTES)<0);
   free(out.begin);}
  /* tile and label key: stock's for every index, past both ends too */
  for(int i=-1;i<=(int)(STOCK_RECORDS+TIO_MENU_ITEMS);i++){
    ONCE(S_TILE,m8_hook_tile(app,i));assert(tile_asked==i);
    ONCE(S_LABEL_KEY,assert(m8_hook_label_key(app,i)==stock_id(i)&&stock_id_asked==i));
  }
  /* launch by id: stock's for every id, a module record's id text included (no armed menu owns a record) */
  for(unsigned k=0;k<M8_RECORD_TILES;k++){launched=NULL;ONCE(S_LAUNCH,assert(m8_hook_launch_id(m8_record_ids[k])&&launched==m8_record_ids[k]));}
  launched=NULL;ONCE(S_LAUNCH,assert(m8_hook_launch_id(stock_id(0))&&launched==stock_id(0)));
  /* the knob: stock's listener gets the raw count, unscaled, whether or not the motion state's user word names the menu */
  {uint8_t *motion=app+TIO_STOCK_MENU_MOTION;void *was,*me=app;memcpy(&was,motion+TIO_STOCK_MOTION_USER,sizeof was);const unsigned asks=knob_asks;knob_more=-37;
   memcpy(motion+TIO_STOCK_MOTION_USER,&me,sizeof me);knob_delta=0;ONCE(S_KNOB,m8_hook_knob(-37,motion));assert(knob_delta==-37&&knob_motion==motion);
   memcpy(motion+TIO_STOCK_MOTION_USER,&was,sizeof was);knob_delta=0;ONCE(S_KNOB,m8_hook_knob(41,motion));assert(knob_delta==41&&knob_motion==motion&&knob_asks==asks);knob_more=0;}
  /* a rebuild stock starts itself is never held for an unarmed menu */
  SAME(assert(!m8_hook_rebuild_held(app)));
  /* stock's rebuild and relabel are not run for an unarmed menu */
  SAME(m8_menu_rebuild(app));SAME(m8_menu_relabel());
#else
  for(int f=-5;f<=30*TIO_MENU_ITEMS+5;f+=37){
    SAME(m8_hook_label_frame(app,f));SAME(m8_hook_indicator(app,f,f-30));SAME(assert(!m8_hook_frame(app,f)));
  }
  for(int i=-1;i<=TIO_MENU_ITEMS;i++)SAME(m8_hook_label_index(app,i));
  *(float *)(app+TIO_MENU_SCROLL_POSITION_OFFSET)=3.5f;memcpy(before,app,requested);
  SAME(m8_hook_render_slide(app));
  for(int i=0;i<(int)TIO_STOCK_MENU_TILES;i++)assert(m8_hook_frame_start(i)==(int)(TIO_STOCK_MENU_FIRST_FRAME+TIO_STOCK_MENU_FRAMES_PER_TILE*(unsigned)i)&&m8_hook_frame_index(m8_hook_frame_start(i))==i);
  ONCE(S_SHOW,m8_hook_show(app));assert(broken_shows==b+broken&&traces==lines+broken);
  ONCE(S_NAMES,m8_hook_names(app));ONCE(S_DOTS,m8_hook_dots(app));
  ONCE(S_DELETE_DOTS,m8_hook_delete_dots(app));ONCE(S_LOTTIE,m8_hook_lottie(app));
  ONCE(S_EVENT,assert(m8_hook_event(app,NULL)));
  for(int r=0;r<(int)TIO_STOCK_MENU_TILES;r++)ONCE(S_REFRESH_LABEL,m8_hook_refresh_label(app,r));
  SAME(m8_hook_refresh_label(app,TIO_STOCK_MENU_TILES));SAME(m8_hook_refresh_label(app,TIO_MENU_LAST));SAME(m8_hook_refresh_label(app,-1));
  ONCE(S_HIDE,m8_hook_hide(app));
  ONCE(S_WHEEL,m8_hook_wheel(app,-37));assert(wheel_delta==-37);   /* the unscaled delta */
  /* app id: stock's own answer for every index, with no tile map applied, even while a non-default map is active.
   * A negative index goes to stock too: stock's lookup bounds it and gives its default id, never the module's "". */
  static const int negative[]={-1,-2,INT_MIN};
  for(int r=0;r<2;r++){remapped=r;
    for(int i=0;i<(int)TIO_MENU_ITEMS;i++)ONCE(S_APP_ID,assert(m8_hook_app_id(i)==stock_id(i)&&stock_id_asked==i));
    for(unsigned n=0;n<sizeof negative/sizeof *negative;n++){int i=negative[n];stock_id_asked=0;
      ONCE(S_APP_ID,assert(m8_hook_app_id(i)==stock_id(i)&&stock_id_asked==i));}
  }
  remapped=false;
#endif
  /* message: dispatched as today; the module's page lookup finds no armed menu */
  TIONativeMessage m;memset(&m,0,sizeof m);
  message_seen=&m;turns=0;display_ours=false;ONCE(S_MESSAGE,m8_hook_message(NULL,&m));
#if TIO_BOARD
  assert(turn_camera==1&&turn_board==2&&turn_remote==3&&turns==3);   /* the stored layout's turn; stock still gets the message */
#endif
  display_ours=true;page_seen=0;SAME(m8_hook_message(NULL,&m));assert(page_seen==1);display_ours=false;
  if(!destroyed){   /* destroy last: the module teardown does not run, stock's destructor does, once */
    unsigned f=forgets;ONCE(S_DESTROY,m8_hook_destroy(app));assert(forgets==f+1);
  }
  assert(broken_shows==b+broken);   /* only the show printed event 142, and only when broken (the message hook's event 21 is its own) */
  #undef SAME
  #undef ONCE
}

#if TIO_BOARD
/* The board's last-app memory (global-remote-v1/remote_native.c): menu10.c's list launches note the app here (tb_note_app,
 * TIO_BOARD 1 through firmware_profile.h, as in the device build). */
static unsigned board_last_app_calls;
void tio_board_last_app_set(unsigned app){(void)app;board_last_app_calls++;}
void tb_list_launch(void){}   /* the board's part is in board_v2_test.c */
bool tb_guard_on(void){return true;}   /* TMG23: the board on, as after the guard's "on" decision */
#endif
int main(void){
  /* 7. port_allocate.c and menu10.c agree on the tail through menu9.h: the request is the tail's end, and the armed
   *    tail ends inside it (the malloc is exact, so ASan sees any access past it). */
  _Static_assert(TIO_TAIL_OFFSET>=TIO_STOCK_MENU_BYTES&&TIO_TAIL_OFFSET%_Alignof(M8NativeTail)==0,"host tail aligned after the object");

  /* 1. normal: armed, slots created, trace 140/0, and the hooks work */
  construct(0);
  assert(m8_tail(app)==m8_tail_at(app)&&m8_tail(app)->navigation==made_slot&&made_slot&&made_slot->music==&music_slot&&made_slot->camera==&camera);
  assert(trace_event==140&&trace_result==0);
  assert((uint8_t *)m8_tail(app)+sizeof(M8NativeTail)<=app+requested);
#if defined(TD_STOCK_10722) && TD_STOCK_10722
  /* records on the armed menu: stock's list first, byte for byte and in stock's order, then one record per module tile
   * in the adopted order (here the reverse one), in one new block from stock's allocator; stock's block released once;
   * the grid told first (fm_list_changing); trace 150 with the module record count */
  manager_holds(app);reset_counts();
  M8Records list={0};
  {unsigned rb=record_blocks,rf=record_frees,c=changing,d=adopts;remapped=true;m8_hook_records(&list,app);remapped=false;
   assert(stock_calls[S_RECORDS]==1&&stock_total()==1&&changing==c+1&&adopts==d+1&&trace_event==150&&trace_result==TIO_MENU_ITEMS);
   assert(m8_records_count(&list)==(int)(STOCK_RECORDS+TIO_MENU_ITEMS)&&record_blocks==rb+1&&record_frees==rf+1);
   for(unsigned i=0;i<STOCK_RECORDS;i++){const uint8_t *r=list.begin+(size_t)i*M8_RECORD_BYTES;
     assert(m8_record_tile(r)<0&&r[0]==4u&&r[1]=='s'&&r[2]==(uint8_t)('0'+i));for(unsigned j=3;j<M8_RECORD_BYTES;j++)assert(!r[j]);}
   for(unsigned k=0;k<TIO_MENU_ITEMS;k++)assert(m8_record_tile(list.begin+(size_t)(STOCK_RECORDS+k)*M8_RECORD_BYTES)==(int)(TIO_MENU_LAST-k));}
  /* stock keeps the builder's result as the menu's list; the tile, label and launch hooks read it there */
  memcpy(app+TIO_STOCK_MENU_RECORDS,&list,sizeof list);
  /* label key: a module record's name in the language of the moment, asked again after a change; every other record's key is stock's */
  for(unsigned turn=0;turn<3;turn++){lang_now=turn&1;
   for(int i=0;i<(int)(STOCK_RECORDS+TIO_MENU_ITEMS)+1;i++){unsigned s=stock_calls[S_LABEL_KEY];text_lang=9;const char *key=m8_hook_label_key(app,i);
    bool module=i>=(int)STOCK_RECORDS&&i<(int)(STOCK_RECORDS+TIO_MENU_ITEMS);
    assert(module?(!strcmp(key,"x")&&text_lang==lang_now&&stock_calls[S_LABEL_KEY]==s):(key==stock_id(i)&&text_lang==9&&stock_calls[S_LABEL_KEY]==s+1));}}
  /* tile: stock draws every tile; a module record's tile without its picture gets none of ours */
  {static uint8_t tiles[(STOCK_RECORDS+TIO_MENU_ITEMS)*TIO_STOCK_MENU_TILE_BYTES];put_ptr(TIO_STOCK_MENU_TILE_BEGIN,tiles);unsigned u=ui_calls;
   for(int i=0;i<(int)(STOCK_RECORDS+TIO_MENU_ITEMS);i++){unsigned s=stock_calls[S_TILE];m8_hook_tile(app,i);assert(stock_calls[S_TILE]==s+1&&tile_asked==i);}
   assert(ui_calls==u);}
  /* launch by id: a module record's own text opens that module's page (its trace line, no stock launch); the same id
   * text anywhere else, and a stock record's text, go to stock */
  for(unsigned k=0;k<TIO_MENU_ITEMS;k++){unsigned id=TIO_MENU_LAST-k,s=stock_calls[S_LAUNCH],mc=module_calls;
    const char *text=record_text(list.begin+(STOCK_RECORDS+k)*M8_RECORD_BYTES);assert(!strcmp(text,m8_record_ids[id]));
    assert(m8_hook_launch_id(text)&&stock_calls[S_LAUNCH]==s&&module_calls>mc);
    static const unsigned want[TIO_MENU_ITEMS]={[TIO_TILE_DISPLAY]=31,[TIO_TILE_NAVIGATION]=40,[TIO_TILE_MUSIC]=50,[TIO_TILE_FOCUS]=70,[TIO_TILE_TUNER]=170,[TIO_TILE_APPS]=90,[TIO_TILE_CAMERA]=120};
    assert(trace_event==want[id]);
    launched=NULL;assert(m8_hook_launch_id(m8_record_ids[id])&&stock_calls[S_LAUNCH]==s+1&&launched==m8_record_ids[id]);}
  {unsigned s=stock_calls[S_LAUNCH];const char *text=record_text(list.begin);assert(m8_hook_launch_id(text)&&stock_calls[S_LAUNCH]==s+1&&launched==text);}
  /* the knob with no module page up: the routing, then stock's listener with the raw count, then the grid's sync */
  {uint8_t *motion=app+TIO_STOCK_MENU_MOTION;void *me=app;memcpy(motion+TIO_STOCK_MOTION_USER,&me,sizeof me);unsigned s=stock_calls[S_KNOB],mc=module_calls;
   m8_hook_knob(-37,motion);assert(stock_calls[S_KNOB]==s+1&&knob_delta==-37&&knob_motion==motion&&module_calls==mc+1);
   /* a fast turn's extra rides in the same call, asked with stock's selected index and count */
   knob_more=-74;m8_hook_knob(-37,motion);assert(stock_calls[S_KNOB]==s+2&&knob_delta==-111&&module_calls==mc+2);knob_more=0;
   assert(knob_index==(int)*word_at(TIO_STOCK_MENU_SELECTED)&&knob_count==(int)*word_at(TIO_STOCK_MENU_MOTION+TIO_STOCK_MOTION_COUNT));}
  /* a rebuild stock starts itself: it runs with no module page up (no line), and is held (trace 151) while one is */
  {unsigned h=holds,l=traces;assert(!m8_hook_rebuild_held(app)&&holds==h+1&&traces==l);
   m8_tail(app)->page=(M8Page *)(void *)&list;assert(m8_hook_rebuild_held(app)&&holds==h+2&&traces==l+1&&trace_event==151&&trace_result==0);
   m8_tail(app)->page=NULL;assert(!m8_hook_rebuild_held(app)&&holds==h+3&&traces==l+1);}
  /* stock's rebuild of the armed menu, and its relabel of the menu the manager holds (none when it holds none) */
  {unsigned r=stock_calls[S_REBUILD],l=stock_calls[S_LABELS];m8_menu_rebuild(app);m8_menu_relabel();assert(stock_calls[S_REBUILD]==r+1&&stock_calls[S_LABELS]==l+1);
   manager_holds(NULL);m8_menu_relabel();assert(stock_calls[S_LABELS]==l+1);manager_holds(app);}
#else
  {static int lottie;put_ptr(TIO_STOCK_MENU_LOTTIE,&lottie);*word_at(TIO_STOCK_MENU_FRAME)=0;unsigned u=ui_calls;
   assert(m8_hook_frame(app,100)&&*word_at(TIO_STOCK_MENU_FRAME)==100&&ui_calls>u);
   m8_hook_label_frame(app,100);assert(*word_at(TIO_STOCK_MENU_LABEL_INDEX)==3);}
  /* app id on the armed menu the manager holds: the module's ids past stock's tiles, through the active tile map */
  manager_holds(app);reset_counts();
  for(int i=0;i<(int)TIO_STOCK_ITEMS;i++)assert(m8_hook_app_id(i)==stock_id(i)&&stock_id_asked==i);
  assert(!strcmp(m8_hook_app_id(TIO_TILE_DISPLAY),"TurboDisplay")&&!strcmp(m8_hook_app_id(TIO_TILE_CAMERA),"TurboCamera"));
  remapped=true;assert(!strcmp(m8_hook_app_id(0),"TurboCamera")&&m8_hook_app_id(TIO_MENU_LAST)==stock_id(0));remapped=false;
  assert(stock_calls[S_APP_ID]==TIO_STOCK_ITEMS+1);
  /* the same armed menu, but the chain names no menu: the module still answers, map and all, as it did before the
   * unarmed check existed (an armed menu must not depend on the chain) */
  manager_holds(NULL);reset_counts();
  for(int i=0;i<(int)TIO_STOCK_ITEMS;i++)assert(m8_hook_app_id(i)==stock_id(i)&&stock_id_asked==i);
  assert(!strcmp(m8_hook_app_id(TIO_TILE_DISPLAY),"TurboDisplay")&&!strcmp(m8_hook_app_id(TIO_TILE_CAMERA),"TurboCamera"));
  remapped=true;assert(!strcmp(m8_hook_app_id(0),"TurboCamera")&&m8_hook_app_id(TIO_MENU_LAST)==stock_id(0));remapped=false;
  assert(stock_calls[S_APP_ID]==TIO_STOCK_ITEMS+1);
  manager_holds(app);
#endif
  /* an armed show prints no line */
  {unsigned lines=traces,b=broken_shows;m8_hook_show(app);assert(m8_tail(app)&&broken_shows==b&&traces==lines);}
  /* 5. destroy tears the module down, clears the canary, and a hook reached from inside stock_destroy sees an unarmed menu */
  reset_counts();destroy_probe=1;m8_hook_destroy(app);destroy_probe=0;
  assert(stock_calls[S_DESTROY]==1&&forgets==1&&!made_slot&&module_calls>0&&!m8_tail(app)&&m8_tail_at(app)->canary==0);
#if defined(TD_STOCK_10722) && TD_STOCK_10722
  unarmed_hooks(true,false);free(list.begin);dispose();
#else
  unarmed_hooks(true,false);dispose();
#endif

  /* 2, 3. every failing combination of the three checks (an overrun past the stock object, a moved label index, a motion
   *    count of 13): not armed, trace 141 with the failed bits, and the one write is stock's own motion count, made only
   *    when the motion-count check passed (its count proves where the count is), whatever the other two checks say. */
  for(unsigned mode=1;mode<8;mode++){
    construct(mode);assert(!m8_tail(app)&&!made_slot&&trace_event==141&&trace_result==mode);
    uint32_t count;memcpy(&count,app+TIO_STOCK_MENU_MOTION+TIO_STOCK_MOTION_COUNT,4);
#if defined(TD_STOCK_10722) && TD_STOCK_10722
    assert(count==(mode&FAIL_COUNT?(uint32_t)TIO_MENU_ITEMS:(uint32_t)TIO_STOCK_MENU_CTOR_COUNT));   /* 1.0.7.22: nothing written back */
#else
    assert(count==(mode&FAIL_COUNT?13u:(uint32_t)TIO_STOCK_MENU_TILES));
    if(!(mode&FAIL_COUNT)){uint32_t want=TIO_STOCK_MENU_TILES;memcpy(after_ctor+TIO_STOCK_MENU_MOTION+TIO_STOCK_MOTION_COUNT,&want,4);}
#endif
    assert(!memcmp(after_ctor,app,requested));
    unarmed_hooks(false,false);assert(!m8_tail(app));dispose();
  }

  /* 4. canary smashed after arming: unarmed from then on (the slots it made stay allocated: a leak, never a write) */
  construct(0);assert(m8_tail(app));m8_tail_at(app)->canary^=1u;assert(!m8_tail(app));
  /* each show of it prints one event 142 (no "reported once" state), and writes nothing to the menu */
  for(int n=0;n<2;n++){uint8_t before[MT_BYTES];memcpy(before,app,requested);unsigned lines=traces,b=broken_shows,s=stock_calls[S_SHOW];
    m8_hook_show(app);assert(broken_shows==b+1&&traces==lines+1&&stock_calls[S_SHOW]==s+1&&!memcmp(before,app,requested));}
  unarmed_hooks(false,true);dispose();

  /* 8. An overrun that reaches the canary: event 141 with the fill bit, then event 142 at
   *    every later show and at no hide, with nothing written to the menu; alone and together with the label-index and
   *    count bits. With the fill intact (only the label-index bit, the count bit, or both) the 141 line carries those
   *    bits and no show ever prints 142. An overrun of zeros fails the fill check too, but a zero canary reads as
   *    "disarmed by the destructor", so it prints no 142 (menu9.h, m8_tail_canary_broken). */
  for(unsigned extra=0;extra<8;extra+=FAIL_LABEL){
    construct(OVERRUN_TAIL|extra);
    assert(!m8_tail(app)&&!made_slot&&trace_event==141&&trace_result==(FAIL_FILL|extra)&&m8_tail_canary_broken(app));
    for(int n=0;n<3;n++){uint8_t before[MT_BYTES];memcpy(before,app,requested);unsigned lines=traces,b=broken_shows;
      m8_hook_show(app);assert(broken_shows==b+1&&traces==lines+1&&trace_event==142&&!memcmp(before,app,requested));
      m8_hook_hide(app);assert(broken_shows==b+1&&traces==lines+1&&!memcmp(before,app,requested));}
    unarmed_hooks(false,true);dispose();
  }
  for(unsigned mode=FAIL_LABEL;mode<8;mode+=FAIL_LABEL){
    construct(mode);assert(!m8_tail(app)&&trace_event==141&&trace_result==mode&&!(trace_result&FAIL_FILL)&&!m8_tail_canary_broken(app));
    for(int n=0;n<3;n++){unsigned lines=traces,b=broken_shows;m8_hook_show(app);m8_hook_hide(app);assert(traces==lines&&broken_shows==b);}
    dispose();
  }
  construct(OVERRUN_ZERO);assert(!m8_tail(app)&&trace_event==141&&trace_result==FAIL_FILL&&!m8_tail_canary_broken(app));
  for(int n=0;n<3;n++){unsigned lines=traces,b=broken_shows;m8_hook_show(app);m8_hook_hide(app);assert(traces==lines&&broken_shows==b);}
  dispose();

  /* 9. A repeated lifecycle (the launcher torn down and rebuilt, so destroy, allocate and construct run
   *    again). Each later life prints event 140 or 141 exactly as a first construction does, arms with the key of its own
   *    address, and reaches no module state of an earlier life. */
  {
    construct(0);uint8_t *a=app;const uint32_t key_a=m8_tail_key(a);assert(m8_tail(a)&&m8_tail_at(a)->canary==key_a);
    {static int first_life;M8NativeTail *t=m8_tail(a);t->row=t->label=t->icon=t->dot=&first_life;t->last_session=77u;t->errors=5u;}
    m8_hook_destroy(a);assert(!m8_tail(a)&&m8_tail_at(a)->canary==0u&&!made_slot);
    /* the same block again (the allocator hands the freed address out once more): the fill replaces the zero canary, the
     * check passes, and the tail is armed with the same address's key and holds nothing of the first life */
    reuse_block=a;construct(0);assert(app==a&&trace_event==140&&trace_result==0);
    {M8NativeTail *t=m8_tail(a);assert(t&&t->canary==key_a&&made_slot&&t->navigation==made_slot&&made_slot->music==&music_slot&&made_slot->camera==&camera);
     assert(!t->row&&!t->label&&!t->icon&&!t->dot&&!t->page&&t->last_session==0u&&t->errors==0u);}
    /* a later life whose check fails prints 141 with its bits, once, and stays unarmed; the life after it arms again */
    m8_hook_destroy(a);reuse_block=a;construct(FAIL_LABEL);assert(app==a&&trace_event==141&&trace_result==FAIL_LABEL&&!m8_tail(a)&&!made_slot);
    m8_hook_destroy(a);assert(m8_tail_at(a)->canary==TIO_TAIL_FILL);   /* an unarmed destroy leaves the tail alone */
    reuse_block=a;construct(0);assert(app==a&&trace_event==140&&m8_tail(a)==m8_tail_at(a));
    /* a life at another address B while A's bytes stay readable (a stale pointer to the old menu) */
    m8_hook_destroy(a);construct(0);uint8_t *b=app;const uint32_t key_b=m8_tail_key(b);
    assert(b!=a&&trace_event==140&&key_b!=key_a&&m8_tail(b)&&m8_tail_at(b)->canary==key_b&&m8_tail(b)->navigation==made_slot);
    assert(!m8_tail(a)&&m8_tail_at(a)->canary==0u);   /* nothing is armed at the old address */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
    {uint8_t before[MT_BYTES];memcpy(before,a,requested);unsigned r=stock_calls[S_REBUILD],rb=record_blocks;M8Records out={0};
     m8_menu_rebuild(a);m8_hook_records(&out,a);assert(m8_records_count(&out)==STOCK_RECORDS&&record_blocks==rb);free(out.begin);
     assert(!memcmp(before,a,requested)&&stock_calls[S_REBUILD]==r);}
#else
    {uint8_t before[MT_BYTES];memcpy(before,a,requested);assert(!m8_hook_frame(a,100));m8_hook_label_frame(a,100);assert(!memcmp(before,a,requested));}
#endif
    /* the old key does not arm the new menu: B holding A's key is unarmed, and its show reports a broken canary */
    m8_tail_at(b)->canary=key_a;assert(!m8_tail(b)&&m8_tail_canary_broken(b));
    {unsigned b142=broken_shows;m8_hook_show(b);assert(broken_shows==b142+1);}
    m8_tail_at(b)->canary=key_b;assert(m8_tail(b));
    m8_hook_destroy(b);assert(!made_slot);free(a);dispose();
  }

#if defined(TD_STOCK_10722) && TD_STOCK_10722
  printf("PASS menu tail (1.0.7.22): host model tail %zu bytes at 0x%zx (the 32-bit target's 36 bytes at 0x2bc, allocation 0x2e0, are menu9.h's compile-time assert), "
         "no count edit: stock's own constructor count %u and -1 word checked; armed after an in-bounds constructor; refused for all 7 combinations of an overrun, "
         "a moved -1 word and the module's count %d (nothing written back), a smashed canary (event 142 once per show, from no other hook) and after destroy; "
         "on an unarmed menu show, hide, event, records, tile, label key, launch by id, knob and message call stock once and nothing of the module, wheel, rebuild and relabel nothing; "
         "armed: records append the seven module records after stock's in the adopted order (150/6), stock's own rebuild is held while a module page is up (151), label keys and launch by id read the menu's own list; "
         "an overrun over the canary gives 141 with the fill bit and 142 at every show; "
         "a second and third lifecycle on the same block and on another address print 140/141 as a first one, arm with their own address's key and reach nothing of an earlier life\n",
         sizeof(M8NativeTail),(size_t)TIO_TAIL_OFFSET,(unsigned)TIO_STOCK_MENU_CTOR_COUNT,(int)TIO_MENU_ITEMS);
#else
  printf("PASS menu tail: host model tail %zu bytes at 0x%zx (the 32-bit target's 36 bytes at 0x10c, allocation 0x130, are menu9.h's compile-time assert), "
         "count edit movs r1,#%d equals the module's %d items; armed after an in-bounds constructor; refused for all 7 combinations of an overrun, "
         "a moved label index and a wrong motion count (stock's count restored only when the count check passed), a smashed canary (event 142 once per show, from no other hook) and after destroy (no 142, nor when refused or armed); "
         "stock-backed hooks call their stub once, replacement hooks touch nothing and the app id is stock's for every index on an unarmed menu; "
         "an overrun over the canary gives 141 with the fill bit and 142 at every show (label or count bit alone, or a zero overrun: no 142); "
         "a second and third lifecycle on the same block and on another address print 140/141 as a first one, arm with their own address's key and reach nothing of an earlier life\n",
         sizeof(M8NativeTail),(size_t)TIO_TAIL_OFFSET,MENU_TAIL_COUNT_EDIT,(int)TIO_MENU_ITEMS);
#endif
  return 0;
}
