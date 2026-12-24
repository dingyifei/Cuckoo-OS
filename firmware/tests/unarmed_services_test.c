/* The unarmed-menu path of four module services (app, camera, focus, music), host model.
 *
 * tests/unarmed_services_host_test.py compiles app_service.c, camera_native.c, focus_service.c and music_service.c whole
 * (only their 32-bit timer and pointer-field loads adapted for the host), with their protocol units (app_command.c,
 * camera.c, focus.c, music.c, tio_text.c), against the stubs below, under AddressSanitizer and UBSan.
 *
 * "Unarmed" is menu9.h's m8_tail returning NULL for the launcher's menu. Two shapes are modelled:
 *   FILL     the constructor's check failed (event 141): the tail still holds port_allocate_menu's fill;
 *   SMASHED  the menu was armed and its slots made, then the canary word was overwritten (event 142): the tail still
 *            points at a complete set of module slots from the armed life. A service that read the tail without the
 *            canary check would find them, so a skipped check shows up as a changed outcome, not only as a crash.
 * Both shapes also run with the launcher's manager holding no menu, where a service that asks stock to make one
 * (nav_ensure_menu) gets back a menu that comes out unarmed.
 *   LIVE     SMASHED with the music or the camera page open: the armed life opened it through the service's own open
 *            function, so a live controller (root, power hold, timer) sits in the slot. In SMASHED the slots hold no
 *            controller and a lookup that skipped or weakened the canary check would find nothing to act on; here it
 *            would find the open page, so every tail lookup must leave that controller byte for byte as it was.
 *
 * On an unarmed menu every entry point that stock or the menu hooks can reach must leave the menu object (and the stale
 * slots) byte for byte as they were, take no power hold, change no launcher state, create no widget, and answer a phone
 * message with the refusal the code defines. The app and focus services keep one menu-independent singleton (found
 * through the timer list, not the menu); a phone message creates it whatever the menu's state, and the test pins that
 * exact cost (allocations and one timer) and that it is paid once.
 * Host only: no device, no stock bytes. */
#include "navigation-runtime-v1/menu9.h"
#include "navigation-runtime-v1/nav_service.h"
#include "navigation-runtime-v1/nav_lvgl.h"
#include "app-runtime-v1/app_service.h"
#include "app-runtime-v1/app_command.h"
#include "app-runtime-v1/app_files.h"
#include "app-runtime-v1/app_lvgl.h"
#include "app-runtime-v1/app_shelf.h"
#include "camera-v1/camera_native.h"
#include "camera-v1/camera.h"
#include "focus-v1/focus_service.h"
#include "focus-v1/focus_view.h"
#include "focus-v1/focus.h"
#include "music-runtime-v1/music_service.h"
#include "music-runtime-v1/music.h"
#include "music-runtime-v1/music_layout.h"   /* track_row_case: the track label's box, tn_text_unit */
#include "music-runtime-v1/music_feedback.h" /* feedback_case (TMG25): the glyph tiles and words */
#include "menu8-renderer.h"
#include "common-v1/knob_detent.h"
#include "common-v1/business_idle.h"
#include <assert.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ---- what the services did ----------------------------------------------------------------------------------------- */
typedef struct {
  unsigned allocs,frees,timers,timer_deletes,holds,releases,set_state,screen,force_off,ensure,widgets,activity,stops,
           events_added,fm_syncs,replies,logs,runner_starts,runner_installs,runner_removes,runner_closes,shelf_opens,
           runner_events,enqueues;
} Counts;
static Counts n;

/* ---- the menu, the view manager singleton and the stale slots --------------------------------------------------- */
_Alignas(16) static uint8_t menu[TIO_TAIL_END];
_Alignas(16) static uint8_t manager_bytes[TIO_STOCK_MANAGER_STATE+sizeof(uint32_t)+TIO_STOCK_MANAGER_MENU+sizeof(void *)];
void *volatile tio_view_manager_global;
static int menu_root;   /* stock's root object of the menu: a skipped check would build widgets under it */
static TNNavSlot stale;static TMMusicSlot stale_music;static TFSlot stale_focus;static TCSlot stale_camera;static TAPMenu stale_apps;
static bool manager_empty;   /* the manager holds no menu until nav_ensure_menu makes one */
static void set_manager_menu(void *p){memcpy(manager_bytes+TIO_STOCK_MANAGER_MENU,&p,sizeof p);}
void *nav_ensure_menu(void *vm){assert(vm==manager_bytes);n.ensure++;set_manager_menu(menu);return menu;}

/* ---- heap: every block is tracked so a reset can return it ------------------------------------------------------- */
static void *blocks[64];static size_t block_size[64];
void *stream_memalign(size_t align,size_t size){
  n.allocs++;void *p=NULL;assert(posix_memalign(&p,align<sizeof(void *)?sizeof(void *):align,size)==0);
  for(unsigned i=0;i<64;i++)if(!blocks[i]){blocks[i]=p;block_size[i]=size;return p;}
  abort();
}
void stream_free(void *p){if(!p)return;n.frees++;for(unsigned i=0;i<64;i++)if(blocks[i]==p){blocks[i]=NULL;free(p);return;}abort();}
/* Every live block byte for byte (the services memset what they allocate): a live controller left alone stays equal. */
typedef struct {void *p[64];size_t size[64];uint8_t *copy[64];} Heap;
static void heap_snap(Heap *h){
  for(unsigned i=0;i<64;i++){h->p[i]=blocks[i];h->size[i]=block_size[i];h->copy[i]=NULL;
    if(blocks[i]){h->copy[i]=malloc(block_size[i]);assert(h->copy[i]);memcpy(h->copy[i],blocks[i],block_size[i]);}}
}
static bool heap_same(Heap *h){
  bool ok=true;
  for(unsigned i=0;i<64;i++){
    if(h->p[i]!=blocks[i]||(blocks[i]&&(h->size[i]!=block_size[i]||memcmp(h->copy[i],blocks[i],block_size[i]))))ok=false;
    free(h->copy[i]);}
  return ok;
}

/* ---- timers: the host keeps callback and user apart (the 32-bit target packs them at TIO_STOCK_TIMER_CB/_USER) ---- */
typedef struct {void (*cb)(void *);void *user;uint32_t period;bool live;} HostTimer;
static HostTimer timers[8];
void *stream_timer_create(void (*cb)(void *),uint32_t ms,void *user){
  n.timers++;for(unsigned i=0;i<8;i++)if(!timers[i].live){timers[i]=(HostTimer){cb,user,ms,true};return &timers[i];}
  abort();
}
void stream_timer_delete(void *t){n.timer_deletes++;((HostTimer *)t)->live=false;}
void stream_timer_period(void *t,uint32_t ms){((HostTimer *)t)->period=ms;}
void *stream_timer_next(void *t){
  unsigned i=t?(unsigned)((HostTimer *)t-timers)+1u:0u;
  for(;i<8;i++)if(timers[i].live)return &timers[i];
  return NULL;
}
void *host_timer_user(void *t){return ((HostTimer *)t)->user;}
void (*host_timer_cb(void *t))(void *){return ((HostTimer *)t)->cb;}
static void run_timers(void){for(unsigned i=0;i<8;i++)if(timers[i].live)timers[i].cb(&timers[i]);}

/* ---- events: key events (code, key) and the view manager's events (user = the manager) -------------------------- */
typedef struct {unsigned code,key;void *user;} HostEvent;
unsigned native_event_code(void *e){return ((HostEvent *)e)->code;}
unsigned native_event_key(void *e){return ((HostEvent *)e)->key;}
void *stream_event_user(void *e){return ((HostEvent *)e)->user;}
static void (*page_deleted)(void *);static void *page_user;   /* the delete callback of the page made last */
void *stream_add_event(void *o,void (*cb)(void *),uint32_t code,void *user){(void)o;n.events_added++;if(code==TIO_STOCK_EVENT_DELETE){page_deleted=cb;page_user=user;}return o;}
static void root_deleted(void){void (*cb)(void *)=page_deleted;HostEvent e={TIO_STOCK_EVENT_DELETE,0,page_user};assert(cb);page_deleted=NULL;cb(&e);}   /* LVGL deletes that page's root */
void nav_stop_event(void *e){(void)e;n.stops++;}

/* ---- the environment: home, paired, unfolded, idle, screen on -------------------------------------------------- */
static uint32_t clock_ms=100000;
uint32_t stream_tick(void){return clock_ms;}
static int monitors,link_object,input_object;
void *nav_monitors(void){return &monitors;}
void *nav_link(void *m){assert(m==&monitors);return &link_object;}
void *nav_input(void *m){assert(m==&monitors);return &input_object;}
bool nav_bonded(void *l){assert(l==&link_object);return true;}
static bool link_lost,folded,hold_refused;   /* closed_case */
static bool pin_locked;   /* lock_case */
bool lock_native_locked(void){return pin_locked;}
int nav_connection(unsigned which){(void)which;return link_lost?0:1;}
bool nav_folded(void *i){assert(i==&input_object);return folded;}
static bool screen_on=true;
bool focus_screen_on(void){return screen_on;}
bool tio_business_idle(void){return true;}
bool ce_extension_idle(void){return true;}
const char *nav_top_app(void){return "com.rayneo.liteos.launcher";}
unsigned tio_lang(void){return 0;}
unsigned tio_knob_detent(void){return 400;}
uint32_t tap_random(void){return 0x13572468u;}
uint32_t nav_always_on(const char *who){(void)who;n.holds++;return hold_refused?0:7;}
void nav_release_always_on(const char *who,uint32_t token){(void)who;(void)token;n.releases++;}
void nav_set_state(void *vm,unsigned state){(void)vm;(void)state;n.set_state++;}
void nav_screen_on(bool on){(void)on;n.screen++;}
int nav_force_off(void){n.force_off++;return 0;}
void native_report_activity(void){n.activity++;}
void native_log(unsigned a,unsigned b,unsigned c,unsigned d,const char *f,...){(void)a;(void)b;(void)c;(void)d;(void)f;n.logs++;}
void fm_sync(void *app){(void)app;n.fm_syncs++;}
/* Do Not Disturb's overlay: stock's manager, its view and the view's root. Without a manager there is none. */
static uint8_t dnd_manager[16],dnd_view[16],dnd_root[4];static bool dnd_hidden;
void *volatile tio_focus_manager;
/* The notification card: stock's page object, its shown byte and its root. Without a page object there is none. */
static uint8_t card_page[TIO_STOCK_NOTIF_CARD_REPLY+1],card_root[4];static bool card_hidden;
void *volatile tio_notif_page;
static void card(bool up){const void *r=card_root;memcpy(card_page+TIO_STOCK_NOTIF_CARD_ROOT,&r,sizeof r);card_page[TIO_STOCK_NOTIF_CARD_SHOWN]=up;card_hidden=!up;tio_notif_page=card_page;}
bool native_has_flag(void *o,uint32_t flag){assert((o==dnd_root||o==card_root)&&flag==TIO_STOCK_OBJ_FLAG_HIDDEN);return o==card_root?card_hidden:dnd_hidden;}
bool tn_slot_visible(TNNavSlot *s){(void)s;return false;}bool tu_service_visible(void *p){assert(p==menu);return false;}

/* ---- widgets: any call but the idle query counts ----------------------------------------------------------------- */
static int widget_objects[8];
static bool widgets_busy;   /* camera_shot_case: a picture is being drawn */
static bool w_idle(void *c){(void)c;return !widgets_busy;}
static void *w_make(void *c,void *parent){(void)c;(void)parent;n.widgets++;return &widget_objects[0];}
/* track_row_case: each label its own object, in creation order, and the text last written to each kept. */
static bool label_distinct;static int label_objects[4];static unsigned label_made;static char label_text[4][TM_CUR_CAP];static const void *label_font[4];static int label_box[4][4];   /* the font set last, NULL while the label keeps the one it was made with */
static void *w_label(void *c,void *parent,unsigned px){(void)c;(void)parent;(void)px;n.widgets++;
  if(label_distinct){assert(label_made<4);return &label_objects[label_made++];}return &widget_objects[1];}
static void w_place(void *c,void *o,int x,int y,int w,int h){(void)c;n.widgets++;
  for(unsigned i=0;i<4;i++)if(label_distinct&&o==&label_objects[i]){const int box[4]={x,y,w,h};memcpy(label_box[i],box,sizeof box);}}
/* feedback_case (TMG25): the art tile the page last handed over, and the colour the track label last got. */
static uint8_t last_tile[TM_ART*TM_ART];static uint32_t track_rgb;
static void w_buffer(void *c,void *o,const uint8_t *b,unsigned w,unsigned h){(void)c;(void)o;n.widgets++;
  if(label_distinct&&w==TM_ART&&h==TM_ART)memcpy(last_tile,b,sizeof last_tile);}
static void w_text(void *c,void *o,const char *s){(void)c;n.widgets++;
  for(unsigned i=0;i<4;i++)if(label_distinct&&o==&label_objects[i]){assert(strlen(s)<sizeof label_text[i]);strcpy(label_text[i],s);}}
static void w_visible(void *c,void *o,bool v){(void)c;(void)o;(void)v;n.widgets++;}
static bool destroy_tells;   /* closed_case: destroying a page calls its delete callback at once, as LVGL does */
static void w_destroy(void *c,void *o){(void)c;(void)o;n.widgets++;if(destroy_tells&&page_deleted)root_deleted();}
static void w_clip(void *c,void *o){(void)c;(void)o;n.widgets++;}
static void w_color(void *c,void *o,uint32_t rgb){(void)c;n.widgets++;if(label_distinct&&o==&label_objects[2])track_rgb=rgb;}
void tn_lvgl_font(void *o,const char *s,unsigned width){assert(o&&s&&width);n.widgets++;}
TNWidgets tn_lvgl_widgets(void){return (TNWidgets){NULL,w_idle,w_make,w_make,w_label,w_place,w_buffer,w_text,w_visible,w_destroy,w_clip,w_color,NULL};}
void dc_text_mode(void *o,int mode){(void)o;(void)mode;n.widgets++;}
static char camera_says[80];   /* camera_shot_case: the state on the camera page, its second label */
void native_label_text(void *o,const char *s){n.widgets++;if(label_distinct&&o==&label_objects[1]){assert(strlen(s)<sizeof camera_says);strcpy(camera_says,s);}}
void native_text_color(void *o,uint32_t a,uint32_t b){(void)o;(void)a;(void)b;n.widgets++;}
/* TMG24: the music page's 16 px rows take the card font (notif-v1 notif_card_font_guarded) through the stock setter: a widget call too. */
struct TFTFont;static const int32_t card_font_stub[9]={0,0,0,18,3};   /* an lv_font_t-sized stand-in: line_height 18 at byte 12 */
static bool no_card_font;
const struct TFTFont *notif_card_font_guarded(void){n.widgets++;return no_card_font?NULL:(const struct TFTFont *)(const void *)card_font_stub;}
static const int32_t stock16_stub[9]={0,0,0,19,4};
const struct TFTFont *tft_stock_font(int px){assert(px==16);n.widgets++;return (const void *)stock16_stub;}
int tft_card16_covers(uint32_t c){return c<128||(c>=0x4e00&&c<0x9fa6);}   /* host stand-in for font-v1's table lookup */
void menu_text_font(void *o,void *f,uint32_t sel){assert(f&&sel==0);n.widgets++;for(unsigned i=0;i<4;i++)if(label_distinct&&o==&label_objects[i])label_font[i]=f;}
static void *r_create(void *parent){(void)parent;n.widgets++;return &widget_objects[2];}
static void r_delete(void *o){(void)o;n.widgets++;}
static void r_hidden(void *o,bool h){(void)o;(void)h;n.widgets++;}
static bool r_configure(void *o,void *parent){(void)o;(void)parent;n.widgets++;return true;}
const M8RenderAPI m8_native_api={.create_root=r_create,.delete_root=r_delete,.hidden=r_hidden,.configure_root=r_configure};
static bool focus_opens;   /* the armed focus cases: the page can come up */
bool tf_view_open(TFView *v,const TNWidgets *api,void *a,void *b){(void)api;(void)a;(void)b;n.widgets++;if(!focus_opens)return false;v->root=&widget_objects[3];v->open=true;return true;}
void tf_view_enter(TFView *v,uint32_t now){(void)v;(void)now;n.widgets++;}
void tf_view_input(TFView *v,uint32_t now){(void)v;(void)now;n.widgets++;}
bool tf_view_hint(const TFView *v,uint32_t now){(void)v;(void)now;return false;}
bool tf_view_due(const TFView *v,uint32_t now,bool compact){(void)v;(void)now;(void)compact;return false;}
static TFocus focus_drawn;   /* what the page last showed */
bool tf_view_draw(TFView *v,const TFocus *s,bool compact,uint32_t now){(void)v;(void)compact;(void)now;n.widgets++;focus_drawn=*s;return focus_opens;}
bool tf_view_close(TFView *v){(void)v;n.widgets++;return true;}

/* ---- the app runtime below the service: one installed app in slot 0 ---------------------------------------------- */
#define APP_ID "demo"
int tap_store_scan(TAPStore *s){memset(s->slots,0,sizeof s->slots);s->slots[0].present=true;s->slots[0].version=1;strcpy(s->slots[0].id,APP_ID);return TAP_STORE_OK;}
bool tap_files_native_bind(TAPFiles *f,TAPStoreIO *io){(void)f;(void)io;return true;}
bool tap_lvgl_bind(TAPLVGL *l,TAPView *v,TAPWidgets *api){(void)l;(void)v;(void)api;return true;}
void tap_runner_init(TAPRunner *r,TAPStore *s,const TAPWidgets *api,void *parent){(void)api;r->store=s;r->parent=parent;r->slot=-1;}
int tap_runner_start(TAPRunner *r,unsigned slot){(void)r;(void)slot;n.runner_starts++;return TAP_STORE_OK;}
bool tap_runner_close(TAPRunner *r){(void)r;n.runner_closes++;return true;}
bool tap_runner_poll(TAPRunner *r){(void)r;return true;}
TAPEvent tap_runner_event(TAPRunner *r,unsigned key,uint32_t now){(void)r;(void)key;(void)now;n.runner_events++;return (TAPEvent){TAP_NO_EVENT,0};}
int tap_runner_install(TAPRunner *r,const char *id,const char *name,uint16_t v,const uint8_t *w,size_t len,unsigned *slot){
  (void)r;(void)id;(void)name;(void)v;(void)w;(void)len;n.runner_installs++;*slot=1;return TAP_STORE_OK;}
int tap_runner_remove(TAPRunner *r,unsigned slot){(void)r;(void)slot;n.runner_removes++;return TAP_STORE_OK;}
bool tap_shelf_open(TAPRunner *r){(void)r;n.shelf_opens++;return true;}

/* ---- the phone link: every reply is kept ------------------------------------------------------------------------- */
static uint8_t reply_wire[1024];static unsigned reply_bytes;static bool send_refused;   /* the link takes nothing */
int tdp_rnlink_send(unsigned business,const uint8_t *p,unsigned bytes,void *ctx){
  assert(business==15&&!ctx&&bytes<=sizeof reply_wire);if(send_refused)return -1;memcpy(reply_wire,p,bytes);reply_bytes=bytes;n.replies++;return 0;}
static unsigned nibble(uint8_t c){assert((c>='0'&&c<='9')||(c>='a'&&c<='f'));return c<='9'?c-'0':c-'a'+10u;}
/* The data bytes of the last JSON reply (app, focus, music): the hex string after "data":" */
static size_t reply_data(uint8_t *out,size_t cap){
  static const char key[]="\"data\":\"";const uint8_t *p=reply_wire,*end=reply_wire+reply_bytes;size_t k=sizeof key-1;
  while(p+k<=end&&memcmp(p,key,k))p++;
  assert(p+k<=end);p+=k;size_t got=0;
  while(p+1<end&&*p!='"'){assert(got<cap);out[got++]=(uint8_t)(16u*nibble(p[0])+nibble(p[1]));p+=2;}
  return got;
}
static TCPacket camera_reply(void){
  static uint8_t raw[TC_RAW_MAX];size_t got=tc_unwrap(reply_wire,reply_bytes,raw,sizeof raw,true);assert(got);
  TCPacket q;assert(tc_decode(raw,got,&q,true));return q;}

/* ---- phone messages, made through each service's own file path (the queue message it posts) ------------------- */
static TIONativeMessage queued;static uint8_t queued_data[TAP_COMMAND_MAX];
static int enqueue(unsigned queue,const TIONativeMessage *m){
  assert(queue==TIO_STOCK_QUEUE_LAUNCHER&&m->bytes<=sizeof queued_data);n.enqueues++;
  queued=*m;memcpy(queued_data,m->data,m->bytes);queued.data=queued_data;return 0;}
static TIONativeMessage via_file(const char *name,const uint8_t *data,size_t bytes,TIOImageResult (*receive)(const TIONativeFile *,TIOCopyEnqueue)){
  static TIONativeFile f;memset(&f,0,sizeof f);f.data=data;f.declared=f.received=(uint32_t)bytes;f.complete=1;strcpy(f.filename,name);
  unsigned before=n.enqueues;assert(receive(&f,enqueue)==TIO_OK&&n.enqueues==before+1);return queued;}
static void w32(uint8_t *p,uint32_t v){for(unsigned i=0;i<4;i++)p[i]=(uint8_t)(v>>(8*i));}
static uint32_t tax_crc(const uint8_t *p,size_t len){uint32_t v=~0u;for(size_t i=0;i<len;i++){v^=i>=20&&i<24?0:p[i];for(unsigned k=0;k<8;k++)v=(v>>1)^(0xedb88320u&-(v&1u));}return ~v;}
static TIONativeMessage app_message(unsigned op,uint32_t request,uint32_t session){
  static uint8_t p[96];memset(p,0,sizeof p);memcpy(p,"TAX1",4);p[4]=(uint8_t)op;size_t len=24;
  const char *name=op==TAP_INSTALL?"Demo":"";unsigned id=op==TAP_QUERY?0u:(unsigned)strlen(APP_ID),nm=(unsigned)strlen(name),wire=op==TAP_INSTALL?4u:0u;
  p[5]=op==TAP_QUERY||op==TAP_INSTALL?255:0;p[6]=(uint8_t)id;p[7]=(uint8_t)nm;w32(p+8,request);w32(p+12,op==TAP_QUERY?0:session);
  p[16]=op==TAP_QUERY?0:1;p[18]=(uint8_t)wire;memcpy(p+len,APP_ID,id);len+=id;memcpy(p+len,name,nm);len+=nm;memset(p+len,0x41,wire);len+=wire;
  w32(p+20,tax_crc(p,len));return via_file("turbo-app.tax",p,len,tap_service_file);}
static TIONativeMessage focus_message(unsigned op,uint32_t sid,uint32_t seq,uint32_t revision){
  static uint8_t p[TF_BYTES];TFCommand c={.op=op,.sid=sid,.seq=seq,.revision=revision,.seconds=op==TF_START?1500u:0u};
  assert(tf_encode(p,sizeof p,&c)==TF_BYTES);return via_file("turbo-focus.tfp",p,sizeof p,tf_file_receive);}
static TIONativeMessage music_message(unsigned op,uint32_t seq){
  static uint8_t p[32+TM_STATE_BYTES];static const uint8_t state[TM_STATE_BYTES];
  size_t len=tm_encode(p,sizeof p,op,0,9,1,seq,0,op==TM_OPEN||op==TM_CLOCK?state:NULL,op==TM_OPEN||op==TM_CLOCK?sizeof state:0);
  assert(len);return via_file("turbo-music.tmu",p,len,tm_file_receive);}
static TIONativeMessage camera_message(unsigned op,uint32_t sid,uint32_t seq,uint32_t a){
  static uint8_t raw[TC_RAW_MAX],wire[TC_WIRE_MAX];TCPacket q={.op=(uint8_t)op,.sid=sid,.seq=seq,.a=a};
  size_t len=tc_packet(raw,sizeof raw,&q,false);assert(len);len=tc_wrap(wire,sizeof wire,raw,len,false);assert(len);
  return (TIONativeMessage){.id=TIO_STOCK_MESSAGE_RNLINK,.data=wire,.bytes=(uint32_t)len};}

/* ---- the unarmed menus ------------------------------------------------------------------------------------------- */
/* LIVE_MUSIC and LIVE_CAMERA are SMASHED with that service's page open: the armed life opened it through the service's
 * own open function (and, for the camera, a phone session), so its controller is live in the slot, with a root, a power
 * hold and a timer, when the canary is overwritten. */
enum Shape {FILL,SMASHED,LIVE_MUSIC,LIVE_CAMERA};
static void open_music_page(void),open_camera_page(void);
static void reset(enum Shape shape,bool empty){
  for(unsigned i=0;i<64;i++)if(blocks[i]){free(blocks[i]);blocks[i]=NULL;}
  memset(timers,0,sizeof timers);memset(&n,0,sizeof n);clock_ms+=100000;screen_on=true;reply_bytes=0;
  memset(menu,0x11,sizeof menu);
  {void *root=&menu_root;memcpy(menu+TIO_STOCK_MENU_ROOT,&root,sizeof root);}
  memset(manager_bytes,0,sizeof manager_bytes);tio_view_manager_global=manager_bytes;
  set_manager_menu(menu);   /* the armed life's menu is the manager's */
  if(shape==FILL)m8_tail_fill(menu);
  else{
    stale_music=(TMMusicSlot){.app=menu};stale_focus=(TFSlot){.app=menu};stale_camera=(TCSlot){.app=menu};stale_apps=(TAPMenu){.app=menu};
    stale=(TNNavSlot){.app=menu,.music=&stale_music,.focus=&stale_focus,.camera=&stale_camera,.apps=&stale_apps};
    m8_tail_arm(menu);m8_tail(menu)->navigation=&stale;
    if(shape==LIVE_MUSIC)open_music_page();
    if(shape==LIVE_CAMERA)open_camera_page();
    m8_tail_at(menu)->canary^=1u;
  }
  assert(!m8_tail(menu));
  assert(!empty||shape==FILL||shape==SMASHED);
  manager_empty=empty;set_manager_menu(empty?NULL:menu);
  memset(&n,0,sizeof n);reply_bytes=0;   /* only what happens on the unarmed menu is counted */
}
/* The menu and the stale slots, byte for byte. */
typedef struct {uint8_t menu[TIO_TAIL_END];TNNavSlot nav;TMMusicSlot music;TFSlot focus;TCSlot camera;TAPMenu apps;} Snapshot;
static void snap(Snapshot *s){memcpy(s->menu,menu,sizeof menu);s->nav=stale;s->music=stale_music;s->focus=stale_focus;s->camera=stale_camera;s->apps=stale_apps;}
static bool same(const Snapshot *s){
  return !memcmp(s->menu,menu,sizeof menu)&&!memcmp(&s->nav,&stale,sizeof stale)&&!memcmp(&s->music,&stale_music,sizeof stale_music)&&
         !memcmp(&s->focus,&stale_focus,sizeof stale_focus)&&!memcmp(&s->camera,&stale_camera,sizeof stale_camera)&&!memcmp(&s->apps,&stale_apps,sizeof stale_apps);}
/* The call leaves the menu and the stale slots as they were and does nothing a service does only for an armed menu:
 * no power hold, no launcher state change, no screen wake, no widget, no activity report, no tile resync, no runner
 * start or shelf. allocs/timers: what the call may add (only the app and focus singletons, once). */
#define UNARMED(allocs_added,timers_added,call) do{Snapshot s_;snap(&s_);Counts c_=n;call;assert(same(&s_));\
  assert(n.holds==c_.holds&&n.set_state==c_.set_state&&n.screen==c_.screen&&n.force_off==c_.force_off&&n.widgets==c_.widgets);\
  assert(n.activity==c_.activity&&n.fm_syncs==c_.fm_syncs&&n.runner_starts==c_.runner_starts&&n.shelf_opens==c_.shelf_opens&&n.events_added==c_.events_added);\
  assert(n.allocs==c_.allocs+(allocs_added)&&n.timers==c_.timers+(timers_added)&&n.timer_deletes==c_.timer_deletes);}while(0)

static HostEvent key(unsigned k){return (HostEvent){TIO_STOCK_EVENT_KEY,k,manager_bytes};}
static void keys(void){
  const unsigned ks[]={TIO_STOCK_KEY_CONFIRM,TIO_STOCK_KEY_BACK};
  for(unsigned i=0;i<2;i++){HostEvent e=key(ks[i]);
    UNARMED(0,0,assert(!tc_native_event(&e)));UNARMED(0,0,assert(!tap_service_event(&e)));
    UNARMED(0,0,assert(!tf_handle_event(&e)));UNARMED(0,0,assert(!tm_handle_event(&e)));}
  assert(n.stops==0);
}

/* ---- app ---------------------------------------------------------------------------------------------------------- */
static void app_case(enum Shape shape,bool empty){
  reset(shape,empty);
  /* the hooks' entry points (reached only for an armed menu; driven here on the unarmed one all the same) */
  UNARMED(0,0,assert(!tap_service_visible(menu)));UNARMED(0,0,tap_service_hidden(menu));UNARMED(0,0,tap_service_destroy(menu));
  UNARMED(0,0,tap_service_wheel(menu,400));UNARMED(0,0,tap_menu_destroy(NULL));
  keys();
  /* a query creates the singleton (control, store, runner and one timer, as with any menu) and is answered */
  UNARMED(0,0,tap_service_message(&(TIONativeMessage){0}));assert(n.replies==0);   /* not ours: nothing at all */
  TIONativeMessage m=app_message(TAP_QUERY,1,0);
  UNARMED(3,1,tap_service_message(&m));
  uint8_t r[TAP_REPLY_BYTES];assert(n.replies==1&&reply_data(r,sizeof r)==TAP_REPLY_BYTES&&!memcmp(r,"TAR1",4)&&r[4]==TAP_STORE_OK);
  uint32_t nonce=(uint32_t)r[12]|(uint32_t)r[13]<<8|(uint32_t)r[14]<<16|(uint32_t)r[15]<<24;assert(nonce==tap_random());
  /* launch with a fresh request on the current session: refused with TAP_DENIED, before any launcher state change;
   * with no menu, stock is asked for one once and the menu it makes is refused the same way */
  m=app_message(TAP_LAUNCH,2,nonce);
  UNARMED(0,0,tap_service_message(&m));
  assert(n.replies==2&&reply_data(r,sizeof r)==TAP_REPLY_BYTES&&r[4]==TAP_DENIED&&n.ensure==(empty?1u:0u)&&n.runner_starts==0);
  /* install is not tied to the menu: with no armed menu there is no module page to protect, so it is permitted */
  m=app_message(TAP_INSTALL,3,nonce);
  UNARMED(0,0,tap_service_message(&m));
  assert(n.replies==3&&reply_data(r,sizeof r)==TAP_REPLY_BYTES&&r[4]==TAP_STORE_OK&&n.runner_installs==1);
  /* stop needs no menu either; there is no view to close */
  m=app_message(TAP_STOP,4,nonce);
  UNARMED(0,0,tap_service_message(&m));assert(n.replies==4&&reply_data(r,sizeof r)==TAP_REPLY_BYTES&&r[4]==TAP_STORE_OK);
  /* remove takes install's permission */
  m=app_message(TAP_REMOVE,5,nonce);
  UNARMED(0,0,tap_service_message(&m));assert(n.replies==5&&reply_data(r,sizeof r)==TAP_REPLY_BYTES&&r[4]==TAP_STORE_OK&&n.runner_removes==1);
  /* the singleton now exists: every entry point again, then its timer */
  UNARMED(0,0,assert(!tap_service_visible(menu)));UNARMED(0,0,tap_service_hidden(menu));UNARMED(0,0,tap_service_destroy(menu));
  UNARMED(0,0,tap_service_wheel(menu,-400));keys();
  UNARMED(0,0,run_timers());clock_ms+=31000;UNARMED(0,0,run_timers());
  /* open is reached only from an armed menu's confirm; on an unarmed one it refuses (the singleton already exists) */
  UNARMED(0,0,assert(!tap_service_open(menu)));
  assert(n.runner_events==0&&n.allocs==3&&n.timers==1);
}

/* ---- focus -------------------------------------------------------------------------------------------------------- */
static void focus_case(enum Shape shape,bool empty){
  reset(shape,empty);
  TFSlot *none=NULL;   /* focus(app) for an unarmed menu */
  UNARMED(0,0,assert(!tf_slot_visible(none)));UNARMED(0,0,tf_slot_hidden(none));UNARMED(0,0,tf_slot_wheel(none,400));UNARMED(0,0,tf_slot_destroy(none));
  {TSLive live;memset(&live,0,sizeof live);UNARMED(0,0,tf_live(clock_ms,&live));assert(!live.pomodoro);}
  keys();
  /* a start creates the singleton (one block, one timer: the focus timer runs whichever page is up) and is accepted;
   * the page is not entered: no hold, no state change, no view. With no menu, stock is asked for one once. */
  TIONativeMessage m=focus_message(TF_START,5,1,0);
  UNARMED(1,1,tf_message_dispatch(&m));
  uint8_t r[TF_BYTES];assert(n.replies==1&&reply_data(r,sizeof r)==TF_BYTES&&!memcmp(r,"TFA1",4)&&r[5]==TF_OK&&r[6]==TF_RUNNING&&n.ensure==(empty?1u:0u));
  /* a peek asks for the page explicitly: accepted, still no page */
  m=focus_message(TF_PEEK,5,2,1);
  UNARMED(0,0,tf_message_dispatch(&m));assert(n.replies==2&&reply_data(r,sizeof r)==TF_BYTES&&r[5]==TF_OK);
  m=focus_message(TF_QUERY,5,3,0);
  UNARMED(0,0,tf_message_dispatch(&m));assert(n.replies==3&&reply_data(r,sizeof r)==TF_BYTES&&r[5]==TF_OK);
  {TSLive live;memset(&live,0,sizeof live);UNARMED(0,0,tf_live(clock_ms,&live));assert(live.pomodoro);}
  /* the timer: a screen that comes back on while running, then the end of the period (a due reminder asks for the page) */
  UNARMED(0,0,run_timers());screen_on=false;UNARMED(0,0,run_timers());screen_on=true;UNARMED(0,0,run_timers());
  clock_ms+=1500u*1000u+1000u;UNARMED(0,0,run_timers());clock_ms+=6000;UNARMED(0,0,run_timers());
  assert(n.replies>=4);   /* the running and pending state is still reported to the phone every 5 s */
  UNARMED(0,0,assert(!tf_slot_visible(none)));UNARMED(0,0,tf_slot_hidden(none));UNARMED(0,0,tf_slot_wheel(none,-400));keys();
  /* open is reached only from an armed menu's confirm (with that menu's slot); with no slot it refuses */
  UNARMED(0,0,assert(!tf_slot_open(none)));
  m=focus_message(TF_STOP,5,4,2);
  UNARMED(0,0,tf_message_dispatch(&m));assert(reply_data(r,sizeof r)==TF_BYTES&&r[5]==TF_OK);UNARMED(0,0,run_timers());
  assert(n.allocs==1&&n.timers==1);
}

/* ---- music -------------------------------------------------------------------------------------------------------- */
static void music_case(enum Shape shape,bool empty){
  reset(shape,empty);
  TMMusicSlot *none=NULL;   /* music(app) for an unarmed menu */
  UNARMED(0,0,assert(!tm_slot_visible(none)));UNARMED(0,0,tm_slot_hidden(none));UNARMED(0,0,tm_slot_wheel(none,400));
  UNARMED(0,0,assert(!tm_slot_open(none)));UNARMED(0,0,tm_slot_destroy(none));
  for(unsigned k=0;k<5;k++)UNARMED(0,0,tm_feedback_remote(k));   /* TMG25: a remote command's feedback reaches the slot through the tail */
  keys();
  /* every phone message is refused with TM_BUSY and creates nothing: the controller lives in the menu's slot */
  static const unsigned ops[]={TM_OPEN,TM_CLOCK,TM_QUERY,TM_CLOSE};
  for(unsigned i=0;i<4;i++){TIONativeMessage m=music_message(ops[i],i+1);unsigned e=n.ensure;
    UNARMED(0,0,tm_message_dispatch(&m));
    uint8_t r[32];assert(n.replies==i+1&&reply_data(r,sizeof r)==32&&!memcmp(r,"TMA1",4)&&r[5]==TM_ACK&&r[6]==TM_BUSY&&r[7]==0);
    assert(n.ensure==e+(empty&&i==0?1u:0u));}   /* with no menu, only the first message finds none: stock makes one */
  UNARMED(0,0,run_timers());
  assert(n.allocs==0&&n.timers==0);
}

/* ---- camera ------------------------------------------------------------------------------------------------------- */
static void camera_case(enum Shape shape,bool empty){
  reset(shape,empty);
  TCSlot *none=NULL;   /* camera_slot(app) for an unarmed menu */
  UNARMED(0,0,assert(!tc_native_visible(menu)));UNARMED(0,0,tc_slot_hidden(none));UNARMED(0,0,tc_native_wheel(menu,400));
  UNARMED(0,0,assert(!tc_slot_open(none)));UNARMED(0,0,tc_slot_destroy(none));
  {TSLive live;memset(&live,0,sizeof live);UNARMED(0,0,tc_slot_live(none,&live));assert(!live.camera);}
  keys();
  /* hello is answered with the frame size whatever the menu; open is refused with TC_BUSY (with no menu, after stock
   * made one); every session message is refused with TC_SESSION */
  TIONativeMessage m=camera_message(TC_HELLO,0,1,0);
  UNARMED(0,0,tc_native_message(&m));
  {TCPacket q=camera_reply();assert(n.replies==1&&q.op==TC_HELLO&&q.result==TC_OK&&q.a==TC_WIDTH&&q.b==TC_HEIGHT);}
  m=camera_message(TC_OPEN,3,2,clock_ms);
  UNARMED(0,0,tc_native_message(&m));
  {TCPacket q=camera_reply();assert(n.replies==2&&q.op==TC_OPEN&&q.result==TC_BUSY&&q.sid==3&&n.ensure==(empty?1u:0u));}
  static const unsigned ops[]={TC_STATE,TC_PING,TC_CLOSE,TC_BEGIN,TC_CHUNK,TC_COMMIT,TC_ABORT};
  for(unsigned i=0;i<sizeof ops/sizeof *ops;i++){m=camera_message(ops[i],3,3+i,0);
    UNARMED(0,0,tc_native_message(&m));TCPacket q=camera_reply();assert(n.replies==3+i&&q.op==ops[i]&&q.result==TC_SESSION);}
  m=camera_message(TC_OPEN,0,20,clock_ms);
  UNARMED(0,0,tc_native_message(&m));{TCPacket q=camera_reply();assert(q.op==TC_OPEN&&q.result==TC_SESSION);}
  UNARMED(0,0,run_timers());
  assert(n.allocs==0&&n.timers==0);
}

/* ---- a live page when the canary is overwritten ------------------------------------------------------------------ */
/* Opened on the armed menu, the way the menu's confirm and the phone open it. Each page also answers its input while
 * the menu is armed, so the same input on the smashed menu below is known to reach a controller that would act. */
static void open_music_page(void){
  assert(tm_slot_open(&stale_music)&&tm_slot_visible(&stale_music));
  HostEvent e=key(TIO_STOCK_KEY_CONFIRM);unsigned stops=n.stops;assert(tm_handle_event(&e)&&n.stops==stops+1);
}
static void open_camera_page(void){
  assert(tc_slot_open(&stale_camera)&&tc_native_visible(menu));
  TIONativeMessage m=camera_message(TC_OPEN,3,1,clock_ms);tc_native_message(&m);
  {TCPacket q=camera_reply();assert(q.op==TC_OPEN&&q.result==TC_OK);}
  TSLive live;memset(&live,0,sizeof live);tc_slot_live(&stale_camera,&live);assert(live.camera);
  unsigned replies=n.replies;tc_native_wheel(menu,400);assert(n.replies==replies+1);   /* a zoom event to the phone */
}
/* The call leaves every live block (the controller and what it owns) as it was, besides all that UNARMED checks. */
#define LIVE(call) do{Heap h_;heap_snap(&h_);UNARMED(0,0,call);assert(heap_same(&h_));}while(0)
static void live_case(enum Shape shape){
  reset(shape,false);
  assert(shape==LIVE_MUSIC?stale_music.control&&!stale_camera.control:stale_camera.control&&!stale_music.control);
  /* the entry points that reach a slot through the menu's tail: key events, the camera's visible and wheel, the app's
   * hooks, and every phone message that looks the slot up */
  const unsigned ks[]={TIO_STOCK_KEY_CONFIRM,TIO_STOCK_KEY_BACK};
  for(unsigned i=0;i<2;i++){HostEvent e=key(ks[i]);
    LIVE(assert(!tm_handle_event(&e)));LIVE(assert(!tc_native_event(&e)));LIVE(assert(!tap_service_event(&e)));LIVE(assert(!tf_handle_event(&e)));}
  LIVE(assert(!tc_native_visible(menu)));LIVE(tc_native_wheel(menu,400));LIVE(tc_native_wheel(menu,-400));
  LIVE(assert(!tap_service_visible(menu)));LIVE(tap_service_wheel(menu,400));LIVE(tap_service_hidden(menu));LIVE(tap_service_destroy(menu));
  static const unsigned music_ops[]={TM_OPEN,TM_CLOCK,TM_QUERY,TM_CLOSE};
  for(unsigned i=0;i<4;i++){TIONativeMessage m=music_message(music_ops[i],100+i);
    LIVE(tm_message_dispatch(&m));uint8_t r[32];assert(reply_data(r,sizeof r)==32&&r[5]==TM_ACK&&r[6]==TM_BUSY);}
  TIONativeMessage m=camera_message(TC_HELLO,0,50,0);
  LIVE(tc_native_message(&m));{TCPacket q=camera_reply();assert(q.op==TC_HELLO&&q.result==TC_OK);}
  m=camera_message(TC_OPEN,3,51,clock_ms);
  LIVE(tc_native_message(&m));{TCPacket q=camera_reply();assert(q.op==TC_OPEN&&q.result==TC_BUSY);}
  static const unsigned camera_ops[]={TC_STATE,TC_PING,TC_CLOSE,TC_BEGIN,TC_CHUNK,TC_COMMIT,TC_ABORT};
  for(unsigned i=0;i<sizeof camera_ops/sizeof *camera_ops;i++){m=camera_message(camera_ops[i],3,52+i,0);
    LIVE(tc_native_message(&m));TCPacket q=camera_reply();assert(q.op==camera_ops[i]&&q.result==TC_SESSION);}
  assert(n.stops==0&&n.holds==0&&n.releases==0&&n.allocs==0&&n.timers==0);
  /* The page's own timer reads no tail and is not a menu entry point: it may act on its own page, but it leaves the menu
   * and the slots as they were and allocates nothing. */
  {Snapshot s;snap(&s);unsigned allocs=n.allocs,timers_made=n.timers;run_timers();assert(same(&s)&&n.allocs==allocs&&n.timers==timers_made);}
}

/* ---- the armed music page's track row (TMG24) ----------------------------------------------------------------------- */
/* render draws the track row (title, " · ", artist) as one line of its 412 px label, which would cut a longer one off
 * without a sign. Opened by the phone on an armed menu with a 31 hanzi title and a 20 hanzi artist (157 bytes,
 * about 800 px), drawn again by the page's timer once the control hint has gone; the text the track label (the third label
 * enter makes, TM_LABEL_TRACK) last got must be one row that fits at turbo-px16's real widths (ASCII 8, other 16) and ends in the
 * ellipsis. */
static void track_row_case(void){
  reset(SMASHED,false);m8_tail_at(menu)->canary^=1u;assert(m8_tail(menu));   /* armed again: the armed life */
  label_distinct=true;label_made=0;memset(label_text,0,sizeof label_text);
  static uint8_t state[TM_STATE_BYTES],p[32+TM_STATE_BYTES];memset(state,0,sizeof state);state[8]=1;   /* playing */
  for(unsigned i=0;i<31;i++)memcpy(state+16+3*i,"\xe5\x9f\x8e",3);                                  /* 城 x 31 */
  for(unsigned i=0;i<20;i++)memcpy(state+112+3*i,"\xe5\xb8\x82",3);                                 /* 市 x 20 */
  size_t len=tm_encode(p,sizeof p,TM_OPEN,0,9,1,1,0,state,sizeof state);assert(len);
  TIONativeMessage m=via_file("turbo-music.tmu",p,len,tm_file_receive);tm_message_dispatch(&m);
  {uint8_t r[32];assert(reply_data(r,sizeof r)==32&&r[5]==TM_ACK&&r[6]==TM_OK);}
  assert(tm_slot_visible(&stale_music)&&label_made==4);
  clock_ms+=TIO_HINT_MS+100;run_timers();   /* the hint is gone: the row holds the track */
  const char *t=label_text[2];unsigned px=0;
  assert(t[0]&&!strchr(t,'\n')&&strstr(t,"\xe2\x80\xa6")&&!memcmp(t,"\xe5\x9f\x8e",3));
  for(size_t i=0,k=strlen(t);i<k;){uint32_t c;unsigned u=tn_text_unit(t+i,k-i,&c);assert(u);px+=c<128?8u:16u;i+=u;}
  assert(px<=(unsigned)tm_track_rect().w);
  label_distinct=false;tm_slot_destroy(NULL);
}

/* ---- the fonts of the armed music page's 16 px rows -------------------------------------------------------------------- */
/* The next lyric, the track and a long current lyric (labels 1, 2 and 3): each is in the card's turbo-px16 when that holds its whole text and
 * else in stock's 16 px font, each row by itself, and the current lyric's block ends on band B's bottom edge at the line height of the font it
 * is in. Without the card's font the page sets none, so the rows keep the font that their label was made with (nav_lvgl.c). */
static void music_rows(uint32_t song,const char *title,const char *lyric,const char *next){
  static uint8_t state[TM_STATE_BYTES],p[32+TM_STATE_BYTES],words[600];memset(state,0,sizeof state);w32(state+4,600000);state[8]=1;assert(strlen(title)<96);memcpy(state+16,title,strlen(title));
  size_t len=tm_encode(p,sizeof p,TM_OPEN,0,9,song,1,0,state,sizeof state),k=0;assert(len);
  memset(label_font,0,sizeof label_font);label_made=0;
  {TIONativeMessage m=via_file("turbo-music.tmu",p,len,tm_file_receive);tm_message_dispatch(&m);uint8_t r[32];assert(reply_data(r,sizeof r)==32&&r[5]==TM_ACK&&r[6]==TM_OK);}
  for(unsigned i=0;i<2;i++){const char *line=i?next:lyric;const size_t bytes=strlen(line);w32(words+k,i?500000:0);words[k+4]=(uint8_t)bytes;words[k+5]=0;memcpy(words+k+6,line,bytes);k+=6+bytes;}
  static uint8_t q[32+sizeof words];len=tm_encode(q,sizeof q,TM_LYRICS,1,9,song,2,0,words,k);assert(len);
  {TIONativeMessage m=via_file("turbo-music.tmu",q,len,tm_file_receive);tm_message_dispatch(&m);uint8_t r[32];assert(reply_data(r,sizeof r)==32&&r[5]==TM_ACK&&r[6]==TM_OK);}
  clock_ms+=TIO_HINT_MS+100;run_timers();   /* the hint is gone: the row holds the track */
  assert(tm_slot_visible(&stale_music)&&label_made==4&&!strcmp(label_text[2],title));}
static void music_font_case(void){
  const void *const px16=card_font_stub,*const smooth=stock16_stub;
  static char lyric[180],odd[180];for(unsigned i=0;i<179;i++)lyric[i]=i%6==5?' ':'a';   /* 179 letters: too many for four rows of 24 px */
  strcpy(odd,lyric);memcpy(odd,"\xc3\xa9",2);                                            /* tft_card16_covers above has no e with an acute */
  for(unsigned card=0;card<2;card++)for(unsigned odds=0;odds<8;odds++){
    reset(SMASHED,false);m8_tail_at(menu)->canary^=1u;assert(m8_tail(menu));   /* armed again: the armed life */
    label_distinct=true;memset(label_text,0,sizeof label_text);no_card_font=!card;
    const char *title=odds&1?"Caf\xc3\xa9":"Cafe",*next=odds&2?"Th\xc3\xa9":"The",*now=odds&4?odd:lyric;
    #define FONT(bit) (!card?NULL:odds&(bit)?smooth:px16)
    music_rows(1,title,"La la",next);assert(!strcmp(label_text[1],next)&&!strcmp(label_text[0],"La la")&&!label_font[0]);
    assert(label_font[2]==FONT(1)&&label_font[1]==FONT(2));
    tm_slot_destroy(NULL);reset(SMASHED,false);m8_tail_at(menu)->canary^=1u;assert(m8_tail(menu));
    music_rows(1,title,now,next);assert(label_text[3][0]&&!label_text[0][0]&&!label_font[0]);
    assert(label_font[2]==FONT(1)&&label_font[3]==FONT(4));
    int rows=1;for(const char *c=label_text[3];*c;c++)rows+=*c=='\n';
    const int line=card&&!(odds&4)?card_font_stub[3]:stock16_stub[3];
    assert(rows>=4&&label_box[3][3]==rows*line&&label_box[3][1]+label_box[3][3]==TIO_PAGE_B1&&line==(FONT(4)==px16?18:19));
    #undef FONT
  }
  no_card_font=label_distinct=false;tm_slot_destroy(NULL);
}
/* ---- the armed music page's feedback (TMG25, music_feedback.h) --------------------------------------------------------- */
/* Through the real service: the page's timer draws each frame, and the tile and track text it hands over are read back. */
static TIONativeMessage music_song(unsigned op,uint32_t song,uint32_t seq,bool playing){
  static uint8_t state[TM_STATE_BYTES],p[32+TM_STATE_BYTES];memset(state,0,sizeof state);state[8]=playing?1:0;
  memcpy(state+16,"Song",4);memcpy(state+112,"Band",4);
  size_t len=tm_encode(p,sizeof p,op,0,9,song,seq,0,state,sizeof state);assert(len);return via_file("turbo-music.tmu",p,len,tm_file_receive);}
static TIONativeMessage music_state(unsigned op,uint32_t seq,bool playing){return music_song(op,1,seq,playing);}
static void dispatch_ok(TIONativeMessage m){tm_message_dispatch(&m);uint8_t r[32];assert(reply_data(r,sizeof r)==32&&r[5]==TM_ACK&&r[6]==TM_OK);}
static void frame_at(uint32_t t){assert((int32_t)(t-clock_ms)>=0);clock_ms=t;run_timers();}   /* the page's timer at t: a frame when 33 ms have passed */
/* The feedback kind the last frame shows: the word in the track row at lens-high and the glyph in the tile, always together;
 * 0 when neither, and then the tile is no glyph tile. The lyric rows never carry it. */
static unsigned shown(void){
  uint8_t g[TM_ART*TM_ART];
  for(unsigned k=1;k<TM_FB_KINDS;k++){tm_feedback_tile(k,g);const bool word=!strcmp(label_text[2],tio_text(tm_fb_text(k),0)),tile=!memcmp(last_tile,g,sizeof g);
    assert(word==tile);if(word){assert(track_rgb==TIO_LENS_HIGH&&!strcmp(label_text[0],tio_text(TT_MUSIC_LYRICS,0)));return k;}}
  return 0;}
static void feedback_case(void){
  reset(SMASHED,false);m8_tail_at(menu)->canary^=1u;assert(m8_tail(menu));   /* armed again: the armed life */
  label_distinct=true;label_made=0;memset(label_text,0,sizeof label_text);
  uint32_t seq=1;dispatch_ok(music_state(TM_OPEN,seq++,true));assert(tm_slot_visible(&stale_music)&&label_made==4);
  frame_at(clock_ms+TIO_HINT_MS+100);assert(!shown()&&!strcmp(label_text[2],"Song \xc2\xb7 Band")&&track_rgb==TIO_LENS_MID);   /* the track */
  const unsigned screen=n.screen,holds=n.holds;
  // 1. A lens press on a playing song: Paused at once, from the press, for TIO_FEEDBACK_MS; its CLOCK 300 ms later is the
  //    echo and is not shown again, so the second ends where the press's ends; then the hint the press re-armed returns.
  uint32_t p=clock_ms+50;clock_ms=p;{HostEvent e=key(TIO_STOCK_KEY_CONFIRM);assert(tm_handle_event(&e));}
  frame_at(p+40);assert(shown()==TM_FB_PAUSED);
  clock_ms=p+300;dispatch_ok(music_state(TM_CLOCK,seq++,false));
  frame_at(p+990);assert(shown()==TM_FB_PAUSED);
  frame_at(p+1040);assert(!shown()&&!strcmp(label_text[2],tio_text(TT_MUSIC_CONTROLS_PLAY,0))&&track_rgb==TIO_LENS_HIGH);
  // 2. A flip made elsewhere (playing again): shown, while awake.
  clock_ms=p+1500;dispatch_ok(music_state(TM_CLOCK,seq++,true));frame_at(p+1540);assert(shown()==TM_FB_PLAYING);
  // 3. The wheel: Next at once, then Previous (after the music lockout) replaces it for its own second.
  tm_slot_wheel(&stale_music,400);frame_at(p+1600);assert(shown()==TM_FB_NEXT);
  clock_ms=p+2200;tm_slot_wheel(&stale_music,-400);frame_at(p+2240);assert(shown()==TM_FB_PREVIOUS);
  frame_at(p+3240);assert(!shown());
  // 4. A phone button's command the iPhone accepted (media_native.c): Pause shows Paused; a command with no glyph shows nothing.
  clock_ms=p+3300;tm_feedback_remote(1);frame_at(p+3340);assert(shown()==TM_FB_PAUSED);
  frame_at(p+4400);tm_feedback_remote(7);frame_at(p+4440);assert(!shown());
  assert(n.screen==screen&&n.holds==holds);   /* none of it woke the display or took a power hold */
  // 5. Asleep (no contact for 30 s): a phone command, a CLOCK flip and a wheel step arm nothing and wake nothing; the wake press
  //    (TM_RESUME) that follows within the second shows nothing either.
  frame_at(p+40000);const unsigned off=n.force_off,screen2=n.screen,holds2=n.holds;assert(off>0);
  clock_ms=p+40100;tm_feedback_remote(0);dispatch_ok(music_state(TM_CLOCK,seq++,false));tm_slot_wheel(&stale_music,400);
  run_timers();assert(n.screen==screen2&&n.holds==holds2);
  clock_ms=p+40600;{HostEvent e=key(TIO_STOCK_KEY_CONFIRM);assert(tm_handle_event(&e));}assert(n.screen==screen2+1);   /* the press (past the wheel's lockout) wakes */
  {uint8_t r[32];frame_at(p+40640);assert(!shown()&&reply_data(r,sizeof r)==32&&r[5]==TM_RESUME);}   /* it was the wake press */
  // 6. Back closes the page with no feedback; reopened with no song, the waiting card: a press, a wheel step and a phone
  //    command show nothing.
  clock_ms=p+41400;{HostEvent e=key(TIO_STOCK_KEY_BACK);assert(tm_handle_event(&e));}frame_at(p+41500);assert(!tm_slot_visible(&stale_music));
  label_made=0;memset(label_text,0,sizeof label_text);   /* the reopened page makes its four labels again */
  assert(tm_slot_open(&stale_music)&&label_made==4);frame_at(p+42700);   /* back ended the session (close_view): the page opens as the waiting card */
  assert(!shown()&&!strcmp(label_text[2],tio_text(TT_MUSIC_CONTROLS_PLAY,0)));   /* the waiting card's entry hint */
  clock_ms=p+46000;{HostEvent e=key(TIO_STOCK_KEY_CONFIRM);assert(tm_handle_event(&e));}tm_feedback_remote(0);
  frame_at(p+46040);assert(!shown());
  clock_ms=p+46700;tm_slot_wheel(&stale_music,400);frame_at(p+46740);assert(!shown());
  // ... and nothing armed there shows when the song arrives within the second (an OPEN turns the waiting card into the song).
  clock_ms=p+46800;dispatch_ok(music_state(TM_OPEN,seq++,true));frame_at(p+46840);assert(!shown()&&!strcmp(label_text[0],tio_text(TT_MUSIC_LYRICS,0)));
  // 7. A command between a press and its CLOCK: the echo is still not shown, and the newer command keeps its second. A lens
  //    Pause then a wheel Next; then, after a play made elsewhere, a phone button's Pause then a wheel Previous.
  uint32_t q=clock_ms+2000;clock_ms=q;{HostEvent e=key(TIO_STOCK_KEY_CONFIRM);assert(tm_handle_event(&e));}frame_at(q+40);assert(shown()==TM_FB_PAUSED);
  clock_ms=q+600;tm_slot_wheel(&stale_music,400);frame_at(q+640);assert(shown()==TM_FB_NEXT);
  clock_ms=q+900;dispatch_ok(music_state(TM_CLOCK,seq++,false));frame_at(q+940);assert(shown()==TM_FB_NEXT);
  frame_at(q+1640);assert(!shown());
  clock_ms=q+4000;dispatch_ok(music_state(TM_CLOCK,seq++,true));frame_at(q+4040);assert(shown()==TM_FB_PLAYING);
  clock_ms=q+6000;tm_feedback_remote(1);frame_at(q+6040);assert(shown()==TM_FB_PAUSED);
  clock_ms=q+6300;tm_slot_wheel(&stale_music,-400);frame_at(q+6340);assert(shown()==TM_FB_PREVIOUS);
  clock_ms=q+6800;dispatch_ok(music_state(TM_CLOCK,seq++,false));frame_at(q+6840);assert(shown()==TM_FB_PREVIOUS);
  // 8. Feedback armed just before the page sleeps (30 s with no contact) is gone: the wake press 0.6 s after it shows nothing.
  q+=6800;clock_ms=q+29700;tm_feedback_remote(0);frame_at(q+29740);assert(shown()==TM_FB_PLAYING);
  const unsigned off3=n.force_off;frame_at(q+30040);assert(n.force_off==off3+1);
  clock_ms=q+30300;{HostEvent e=key(TIO_STOCK_KEY_CONFIRM);assert(tm_handle_event(&e));}dispatch_ok(music_state(TM_CLOCK,seq++,false));
  frame_at(q+30340);assert(!shown());
  // 9. A Pause just before the page sleeps, a wake press before its CLOCK, then that CLOCK: still the echo, no second Paused.
  q+=40000;clock_ms=q;dispatch_ok(music_state(TM_OPEN,seq++,true));frame_at(q+40);
  clock_ms=q+29700;{HostEvent e=key(TIO_STOCK_KEY_CONFIRM);assert(tm_handle_event(&e));}frame_at(q+29740);assert(shown()==TM_FB_PAUSED);
  const unsigned off4=n.force_off,screen4=n.screen;frame_at(q+30040);assert(n.force_off==off4+1);
  clock_ms=q+30300;{HostEvent e=key(TIO_STOCK_KEY_CONFIRM);assert(tm_handle_event(&e));}assert(n.screen==screen4+1);
  dispatch_ok(music_state(TM_CLOCK,seq++,true));frame_at(q+30340);assert(!shown());   /* the phone answers the wake, still playing */
  clock_ms=q+30600;dispatch_ok(music_state(TM_CLOCK,seq++,false));frame_at(q+30640);assert(n.force_off==off4+1&&!shown());
  label_distinct=false;tm_slot_destroy(NULL);
}

/* ---- what the armed music page tells the phone -------------------------------------------------------------------------- */
/* Each gesture's record is read as the phone gets it: the 32 bytes of TMA1, byte 5 the event. The numbers are the wire's
 * (music.h TMEvent, ios-addon/music.h), written out so that no name in the service can stand for another value here: a label
 * macro called TM_NEXT (1) once hid the event of that name (4), and a forward wheel step went out as 1, "resume". The lens
 * showed Next, which is all feedback_case looks at, and the song stayed. */
static unsigned events_wrong;static uint32_t event_request;
static uint32_t record(uint8_t r[32],unsigned result){   /* the page's timer sends one record with this result: its request id */
  const unsigned replies=n.replies;run_timers();
  assert(n.replies==replies+1&&reply_data(r,32)==32&&!memcmp(r,"TMA1",4)&&r[4]==1&&r[6]==result);
  return r[20]|(uint32_t)r[21]<<8|(uint32_t)r[22]<<16|(uint32_t)r[23]<<24;}
static void sends(const char *gesture,unsigned want){
  uint8_t r[32];const uint32_t request=record(r,TM_OK);assert(request!=event_request);event_request=request;   /* a new request, not the last one again */
  if(r[5]!=want){events_wrong++;fprintf(stderr,"music event: %s sent %u, want %u\n",gesture,r[5],want);}
}
static void event_case(void){
  reset(SMASHED,false);m8_tail_at(menu)->canary^=1u;assert(m8_tail(menu));   /* armed again: the armed life */
  uint32_t seq=1;events_wrong=0;event_request=0;HostEvent press=key(TIO_STOCK_KEY_CONFIRM);
  assert(tm_slot_open(&stale_music));sends("opening the page from the menu",1);
  clock_ms+=1000;dispatch_ok(music_state(TM_OPEN,seq++,true));
  tm_slot_wheel(&stale_music,400);sends("a forward wheel step",4);
  clock_ms+=1000;{uint8_t r[32];assert(record(r,TM_OK)==event_request);}   /* not acknowledged: sent again as the same request, which the phone drops */
  clock_ms+=1000;tm_slot_wheel(&stale_music,-400);sends("a backward wheel step",5);
  clock_ms+=1000;assert(tm_handle_event(&press));sends("a press while the song plays",3);
  clock_ms+=1000;dispatch_ok(music_state(TM_CLOCK,seq++,false));assert(tm_handle_event(&press));sends("a press while the song is paused",2);
  const unsigned off=n.force_off;clock_ms+=30100;run_timers();assert(n.force_off==off+1);   /* no contact for 30 s: asleep */
  clock_ms+=1000;assert(tm_handle_event(&press));sends("the press that wakes the page",1);
  assert(!events_wrong);
}

/* ---- how the armed music page tells the phone that it closed --------------------------------------------------------------- */
/* Event 6. Result 0 (TM_OK) after the back key, 3 (TM_BUSY) when the page went by itself; the session's numbers, because the phone
 * drops an event with others (ios-addon/MusicBridge.m consume); three copies, because a closed page gets no CLOCK that could acknowledge one. */
static void armed(void){reset(SMASHED,false);m8_tail_at(menu)->canary^=1u;assert(m8_tail(menu));}
static uint32_t word_at(const uint8_t *p){return p[0]|(uint32_t)p[1]<<8|(uint32_t)p[2]<<16|(uint32_t)p[3]<<24;}
static unsigned closed_copies(unsigned result,uint32_t song){   /* 12 s of the page's timer: how many copies of event 6 go out */
  unsigned copies=0;
  for(unsigned i=0;i<120;i++,clock_ms+=100){const unsigned replies=n.replies;run_timers();if(n.replies==replies)continue;
    uint8_t r[32];assert(n.replies==replies+1&&reply_data(r,sizeof r)==32);
    if(r[5]==6){assert(r[6]==result&&!(r[7]&3)&&word_at(r+8)==9&&word_at(r+12)==song);copies++;}}
  return copies;}
/* The ways a page goes without the back key: stock hides the menu, the glasses are folded, stock's menu object goes, LVGL deletes the root. */
enum {WAY_HIDDEN,WAY_FOLDED,WAY_DESTROYED,WAY_DELETED,WAYS};
static void goes(unsigned way){
  if(way==WAY_HIDDEN)tm_slot_hidden(stale.music);
  if(way==WAY_FOLDED)folded=true;
  if(way==WAY_DESTROYED){tm_slot_destroy(stale.music);stale.music=NULL;}
  if(way==WAY_DELETED)root_deleted();}
static void press_back(void){HostEvent e=key(TIO_STOCK_KEY_BACK);assert(tm_handle_event(&e));}
static void closed_case(void){
  uint8_t r[32];
  for(unsigned way=0;way<WAYS;way++)for(int song=0;song<2;song++){
    armed();stale.music=tm_slot_create(menu);   /* a slot of its own: the menu's end frees it */
    if(song)dispatch_ok(music_state(TM_OPEN,1,true));else assert(tm_slot_open(stale.music));   /* a song, or the waiting card */
    assert(tm_slot_visible(stale.music));goes(way);
    const unsigned copies=closed_copies(TM_BUSY,1);folded=false;
    assert(!tm_slot_visible(stale.music));
    /* A song's page says so, the waiting card has no session to end. The record of a menu that goes is sent once, then its controller is freed. */
    assert(copies==(!song?0u:way==WAY_DESTROYED?1u:3u));}
  armed();dispatch_ok(music_state(TM_OPEN,1,true));press_back();tm_slot_hidden(&stale_music);   /* the hide after it does not make it a close by itself */
  assert(closed_copies(TM_OK,1)==3);
  armed();dispatch_ok(music_state(TM_OPEN,1,true));dispatch_ok(music_message(TM_CLOSE,2));assert(!closed_copies(TM_BUSY,1)&&!tm_slot_visible(&stale_music));   /* the phone's own CLOSE */
  // Closed by a hide and opened again from the menu: the phone gets the resume, and no more copies of the close.
  armed();dispatch_ok(music_state(TM_OPEN,1,true));tm_slot_hidden(&stale_music);(void)record(r,TM_BUSY);assert(r[5]==6);
  clock_ms+=100;assert(tm_slot_open(&stale_music));(void)record(r,TM_OK);assert(r[5]==1&&!closed_copies(TM_BUSY,1));
  // The link goes for a second and the page with it. After the reconnect the phone opens the page for its next song, with or without a
  // copy of the close before that OPEN: no copy may follow it, it would carry the new song's number and close the page for the phone.
  for(int copy=0;copy<2;copy++){
    armed();dispatch_ok(music_state(TM_OPEN,1,true));link_lost=true;clock_ms+=1000;const unsigned replies=n.replies;run_timers();
    assert(n.replies==replies&&!tm_slot_visible(&stale_music));link_lost=false;clock_ms+=1000;
    if(copy){(void)record(r,TM_BUSY);assert(r[5]==6&&word_at(r+12)==1);clock_ms+=100;}
    dispatch_ok(music_song(TM_OPEN,2,2,true));assert(!closed_copies(TM_BUSY,2)&&tm_slot_visible(&stale_music));}
  // The same for the back key while the next song's OPEN is on its way.
  armed();dispatch_ok(music_state(TM_OPEN,1,true));press_back();(void)record(r,TM_OK);assert(r[5]==6);
  clock_ms+=100;dispatch_ok(music_song(TM_OPEN,2,2,true));assert(!closed_copies(TM_OK,2)&&tm_slot_visible(&stale_music));
  // The back key after that OPEN, then the same OPEN once more (the link repeats it): it opens nothing, and the close still goes out.
  armed();dispatch_ok(music_state(TM_OPEN,1,true));dispatch_ok(music_song(TM_OPEN,2,2,true));press_back();(void)record(r,TM_OK);assert(r[5]==6);
  clock_ms+=100;dispatch_ok(music_song(TM_OPEN,2,2,true));assert(!tm_slot_visible(&stale_music)&&closed_copies(TM_OK,2)==2);
  // An OPEN whose page cannot come up (no power hold): BUSY is the whole answer, also when taking the half-made page down calls its delete callback.
  armed();destroy_tells=hold_refused=true;{TIONativeMessage m=music_state(TM_OPEN,1,true);tm_message_dispatch(&m);}
  assert(reply_data(r,sizeof r)==32&&r[5]==TM_ACK&&r[6]==TM_BUSY&&!page_deleted&&!tm_slot_visible(&stale_music));
  destroy_tells=hold_refused=false;assert(!closed_copies(TM_BUSY,1));
}

/* ---- the music page and Do Not Disturb ---------------------------------------------------------------------------------------- */
/* Stock hides the menu, and the page with it, when Do Not Disturb comes up. The phone's next song must not open the page under the overlay: BUSY, no
 * hold, no lit panel, no change of the launcher. Once the overlay is hidden the next OPEN opens it. */
static void overlay(bool up){
  void *p=dnd_view;memcpy(dnd_manager+TIO_STOCK_FOCUS_MGR_OVERLAY,&p,sizeof p);p=dnd_root;memcpy(dnd_view+TIO_STOCK_FOCUS_OVERLAY_ROOT,&p,sizeof p);
  tio_focus_manager=dnd_manager;dnd_hidden=!up;}
static void dnd_case(void){
  overlay(false);tio_focus_manager=NULL;
  armed();dispatch_ok(music_state(TM_OPEN,1,true));tm_slot_hidden(&stale_music);(void)closed_copies(TM_BUSY,1);assert(!tm_slot_visible(&stale_music));
  tio_focus_manager=dnd_manager;dnd_hidden=false;const Counts c=n;
  {TIONativeMessage m=music_song(TM_OPEN,2,2,true);tm_message_dispatch(&m);uint8_t r[32];assert(reply_data(r,sizeof r)==32&&r[5]==TM_ACK&&r[6]==TM_BUSY);}
  for(unsigned i=0;i<30;i++){clock_ms+=100;run_timers();}
  assert(!tm_slot_visible(&stale_music)&&n.holds==c.holds&&n.screen==c.screen&&n.set_state==c.set_state&&n.widgets==c.widgets);
  dnd_hidden=true;dispatch_ok(music_song(TM_OPEN,2,3,true));assert(tm_slot_visible(&stale_music)&&n.holds==c.holds+1);
  /* With the overlay away (the panel was dark) the page is open; a key brings the overlay up over it: the page goes by itself and lets the panel go. */
  clock_ms+=5000;run_timers();assert(tm_slot_visible(&stale_music)&&n.releases==c.releases);
  dnd_hidden=false;clock_ms+=1000;run_timers();assert(!tm_slot_visible(&stale_music)&&n.releases==c.releases+1);
  assert(closed_copies(TM_BUSY,2)&&n.holds==c.holds+1);tio_focus_manager=NULL;
}

/* ---- the music page and the PIN lock ------------------------------------------------------------------------------------------------- */
/* Behind the lock the launcher is still on top. A new song opens no page there: BUSY, no hold, no lit panel. A page that is up when the glasses lock
 * goes within a second, tells the phone, and never turns the PIN screen dark. */
static void lock_case(void){
  armed();pin_locked=true;const Counts c=n;
  {TIONativeMessage m=music_song(TM_OPEN,1,1,true);tm_message_dispatch(&m);uint8_t r[32];assert(reply_data(r,sizeof r)==32&&r[5]==TM_ACK&&r[6]==TM_BUSY);}
  for(unsigned i=0;i<30;i++){clock_ms+=100;run_timers();}
  assert(!tm_slot_visible(&stale_music)&&n.holds==c.holds&&n.screen==c.screen&&n.set_state==c.set_state&&n.widgets==c.widgets);
  pin_locked=false;dispatch_ok(music_song(TM_OPEN,2,2,true));assert(tm_slot_visible(&stale_music)&&n.holds==c.holds+1);clock_ms+=5000;run_timers();assert(tm_slot_visible(&stale_music));
  pin_locked=true;clock_ms+=1000;run_timers();assert(!tm_slot_visible(&stale_music)&&n.releases==c.releases+1);
  assert(closed_copies(TM_BUSY,2));clock_ms+=60000;run_timers();assert(n.force_off==c.force_off&&n.holds==c.holds+1);pin_locked=false;
}

/* ---- the music page and a notification card ------------------------------------------------------------------------------------------- */
/* The page's time runs out under a card: it gives its own hold back at once, so a card that never goes is left to stock's hold and timeout, but
 * the panel goes dark only on the first tick after the card. The three ways the time runs out: no news from the phone, the 30 s of the setting,
 * the waiting card's 30 s. */
static TIONativeMessage music_mode(unsigned op,uint32_t seq,unsigned mode){
  static uint8_t p[32+TM_STATE_BYTES];uint8_t state[TM_STATE_BYTES]={0};state[8]=1;state[9]=(uint8_t)mode;
  const size_t len=tm_encode(p,sizeof p,op,0,9,1,seq,0,state,sizeof state);assert(len);return via_file("turbo-music.tmu",p,len,tm_file_receive);}
static void card_case(void){
  for(unsigned way=0;way<3;way++){
    armed();tio_notif_page=NULL;uint32_t seq=1;
    if(way==2)assert(tm_slot_open(&stale_music));else dispatch_ok(music_mode(TM_OPEN,seq++,way));
    clock_ms+=22000;run_timers();if(way==1)dispatch_ok(music_mode(TM_CLOCK,seq++,1));
    card(true);const Counts c=n;clock_ms+=7900;run_timers();assert(n.releases==c.releases&&n.force_off==c.force_off);
    for(unsigned i=0;i<100;i++){clock_ms+=100;run_timers();if(way==1&&i%50==0)dispatch_ok(music_mode(TM_CLOCK,seq++,1));}
    assert(n.force_off==c.force_off&&n.releases==c.releases+1&&n.holds==c.holds&&tm_slot_visible(&stale_music));
    if(way==1){card_page[TIO_STOCK_NOTIF_CARD_SHOWN]=1;card_hidden=true;}else card(false);   /* also with the shown byte left set over a hidden root */
    clock_ms+=33;run_timers();assert(n.force_off==c.force_off+1&&n.releases==c.releases+1);
    clock_ms+=5000;run_timers();assert(n.force_off==c.force_off+1&&n.holds==c.holds);}
  /* The phone's news comes back while the card is up: the page has not gone dark, so it takes its hold again and stays lit after the card. */
  armed();dispatch_ok(music_mode(TM_OPEN,1,0));card(true);clock_ms+=30100;run_timers();const Counts c=n;assert(c.releases==1&&!c.force_off);
  dispatch_ok(music_mode(TM_CLOCK,2,0));clock_ms+=33;run_timers();assert(n.holds==c.holds+1);card(false);
  clock_ms+=20000;run_timers();assert(!n.force_off&&n.holds==c.holds+1&&n.releases==c.releases&&tm_slot_visible(&stale_music));
  clock_ms+=10100;run_timers();assert(n.force_off==1&&n.releases==c.releases+1);
  /* The glasses lock under a card: the page goes as without one. */
  armed();dispatch_ok(music_mode(TM_OPEN,1,1));card(true);pin_locked=true;clock_ms+=1000;run_timers();
  assert(!tm_slot_visible(&stale_music)&&n.releases==1&&!n.force_off);pin_locked=false;tio_notif_page=NULL;
}

/* ---- the camera page and Do Not Disturb ---------------------------------------------------------------------------------------------- */
/* The phone's OPEN gets BUSY under the overlay, which takes the shutter and Back. A session that runs stays when the overlay comes up: holding the crown
 * ends Do Not Disturb, and the viewfinder is there again. */
static uint8_t camera_open(uint32_t sid,uint32_t seq){TIONativeMessage m=camera_message(TC_OPEN,sid,seq,clock_ms);tc_native_message(&m);TCPacket q=camera_reply();assert(q.op==TC_OPEN&&q.sid==sid);return q.result;}
static void camera_dnd_case(void){
  armed();overlay(true);const Counts c=n;
  assert(camera_open(3,1)==TC_BUSY&&!tc_native_visible(menu)&&n.holds==c.holds&&n.screen==c.screen&&n.set_state==c.set_state&&n.widgets==c.widgets);
  overlay(false);assert(camera_open(3,2)==TC_OK&&tc_native_visible(menu)&&n.holds==c.holds+1);
  overlay(true);for(unsigned i=0;i<30;i++){clock_ms+=100;run_timers();}
  assert(tc_native_visible(menu)&&n.releases==c.releases&&camera_open(3,3)==TC_OK);tio_focus_manager=NULL;
}

/* A press sends the shutter and shows "Taking"; the phone's next STATE says what became of it. */
static bool camera_shows(unsigned what){return !strcmp(camera_says,tio_text(what,0));}
static void camera_state(uint32_t seq,unsigned phase){
  static uint8_t raw[TC_RAW_MAX],wire[TC_WIRE_MAX];const TCPacket q={.op=TC_STATE,.sid=3,.seq=seq,.a=phase,.b=100};
  size_t len=tc_packet(raw,sizeof raw,&q,false);assert(len);len=tc_wrap(wire,sizeof wire,raw,len,false);assert(len);
  const TIONativeMessage m={.id=TIO_STOCK_MESSAGE_RNLINK,.data=wire,.bytes=(uint32_t)len};tc_native_message(&m);
  const TCPacket a=camera_reply();assert(a.op==TC_STATE&&a.result==TC_OK);}
static void camera_wait(unsigned ms){for(;ms;ms-=100){clock_ms+=100;run_timers();}}
static bool camera_press(void){   /* a press: whether the shutter went out */
  const unsigned replies=n.replies;HostEvent e=key(TIO_STOCK_KEY_CONFIRM);assert(tc_native_event(&e));
  if(n.replies==replies)return false;
  const TCPacket q=camera_reply();assert(n.replies==replies+1&&q.op==TC_SHUTTER&&q.sid==3);return true;}
static void camera_page(void){armed();label_distinct=true;label_made=0;assert(camera_open(3,1)==TC_OK&&camera_shows(TT_CAM_LIVE));camera_wait(1000);}
static void camera_shot_case(void){
  /* No answer: "Taking" for 5 s, then the page is live again and the next press sends. Not while a picture is being drawn. */
  camera_page();assert(camera_press()&&camera_shows(TT_CAM_TAKING));
  camera_wait(4900);assert(camera_shows(TT_CAM_TAKING)&&!camera_press());
  camera_wait(100);assert(camera_shows(TT_CAM_LIVE));
  camera_wait(500);assert(camera_press()&&camera_shows(TT_CAM_TAKING));
  widgets_busy=true;camera_wait(6000);assert(camera_shows(TT_CAM_TAKING));widgets_busy=false;camera_wait(100);assert(camera_shows(TT_CAM_LIVE));
  /* The phone is taking it: that lasts until the phone says otherwise. */
  camera_page();assert(camera_press());camera_wait(100);camera_state(2,TC_CAPTURING);
  camera_wait(10000);assert(camera_shows(TT_CAM_TAKING)&&!camera_press());camera_state(3,TC_SAVED);assert(camera_shows(TT_CAM_SAVED));
  /* A shutter that the link does not take: the page stays as it was, live or saved, and the next press sends. */
  for(int saved=0;saved<2;saved++){
    camera_page();if(saved)camera_state(2,TC_SAVED);const unsigned was=saved?TT_CAM_SAVED:TT_CAM_LIVE;
    send_refused=true;assert(!camera_press()&&camera_shows(was));camera_wait(6000);assert(camera_shows(was));
    send_refused=false;assert(camera_press()&&camera_shows(TT_CAM_TAKING));}
  /* The wait of a page that closed is not the next session's. */
  camera_page();assert(camera_press());camera_wait(1000);tc_slot_hidden(&stale_camera);camera_wait(1000);assert(!tc_native_visible(menu));
  label_made=0;assert(camera_open(3,1)==TC_OK);camera_state(2,TC_CAPTURING);camera_wait(8000);assert(camera_shows(TT_CAM_TAKING));
  label_distinct=false;
}

/* ---- the armed focus page ------------------------------------------------------------------------------------------------------ */
/* `seconds` of the focus timer's tick, one a second; returns how many records went to the phone. */
static unsigned focus_seconds(unsigned seconds){const unsigned replies=n.replies;for(unsigned i=0;i<seconds;i++){clock_ms+=1000;run_timers();}return n.replies-replies;}
static void focus_start(uint32_t sid,uint32_t revision){
  uint8_t r[TF_BYTES];TIONativeMessage m=focus_message(TF_START,sid,1,revision);tf_message_dispatch(&m);assert(reply_data(r,sizeof r)==TF_BYTES&&r[5]==TF_OK&&r[6]==TF_RUNNING);}
/* A round that ended and that nobody answers: the phone hears of it every 5 s for the five minutes in which the reminder can still come, then no
 * more, whether the page was left alone or closed. */
static void focus_done_case(void){
  focus_opens=true;
  for(int closed=0;closed<2;closed++){
    armed();focus_start(5,0);assert(tf_slot_visible(&stale_focus));(void)focus_seconds(1500);
    uint8_t r[TF_BYTES];(void)focus_seconds(10);assert(reply_data(r,sizeof r)==TF_BYTES&&r[6]==TF_DONE&&(r[7]&1));
    if(closed){tf_slot_hidden(&stale_focus);(void)focus_seconds(2);assert(!tf_slot_visible(&stale_focus));}
    assert(focus_seconds(270)>=50);(void)focus_seconds(30);assert(!focus_seconds(600));}
  focus_opens=false;
}
/* Under Do Not Disturb's overlay the page would only keep the panel lit: the timer runs, but no page comes, at the start, at a wake or at the end. The
 * reminder is not used up: it comes once the overlay is gone, within its five minutes. */
static void focus_dnd_case(void){
  focus_opens=true;armed();overlay(true);const Counts c=n;focus_start(5,0);
  screen_on=false;(void)focus_seconds(3);screen_on=true;(void)focus_seconds(3);screen_on=false;(void)focus_seconds(1500);
  assert(!tf_slot_visible(&stale_focus)&&n.holds==c.holds&&n.screen==c.screen&&n.set_state==c.set_state);
  uint8_t r[TF_BYTES];assert(reply_data(r,sizeof r)==TF_BYTES&&r[6]==TF_DONE&&(r[7]&1));   /* the phone knows */
  overlay(false);(void)focus_seconds(1);assert(tf_slot_visible(&stale_focus)&&n.holds==c.holds+1&&n.screen==c.screen+1);
  tf_slot_hidden(&stale_focus);screen_on=true;(void)focus_seconds(3);assert(!tf_slot_visible(&stale_focus)&&n.holds==c.holds+1);   /* once */
  tio_focus_manager=NULL;focus_opens=false;
}
/* A reminder that had to wait comes up to five minutes after the end of the round: still at 4 min 50 s, no more at 5 min. */
static void focus_late_case(void){
  focus_opens=true;
  for(int late=0;late<2;late++){
    armed();overlay(true);focus_start(5,0);(void)focus_seconds(1500);uint8_t r[TF_BYTES];
    (void)focus_seconds(late?299:289);assert(reply_data(r,sizeof r)==TF_BYTES&&r[6]==TF_DONE&&!tf_slot_visible(&stale_focus));
    overlay(false);(void)focus_seconds(1);assert(tf_slot_visible(&stale_focus)==!late);
    (void)focus_seconds(60);assert(tf_slot_visible(&stale_focus)==!late);}
  tio_focus_manager=NULL;focus_opens=false;
}
/* What the running round may cost. The page holds the panel for ten seconds, not for the round; the phone hears of the round every 5 s, not at every tick;
 * a START that comes twice is one press; and the page never comes up over another page of ours. The due reminder does come over an open menu, a wake doesn't. */
static void focus_limits_case(void){
  focus_opens=true;armed();const Counts c=n;focus_start(5,0);assert(n.holds==c.holds+1);
  (void)focus_seconds(8);assert(n.releases==c.releases);(void)focus_seconds(3);assert(n.releases==c.releases+1&&tf_slot_visible(&stale_focus));
  assert(focus_seconds(20)==4&&n.holds==c.holds+1);
  tf_slot_hidden(&stale_focus);(void)focus_seconds(2);assert(!tf_slot_visible(&stale_focus));
  {TIONativeMessage m=focus_message(TF_START,5,1,0);const unsigned replies=n.replies;tf_message_dispatch(&m);assert(n.replies==replies+1);}   /* the same one again */
  assert(!tf_slot_visible(&stale_focus)&&n.holds==c.holds+1);
  const uint32_t closed=0,open=4;uint8_t *state=manager_bytes+TIO_STOCK_MANAGER_STATE;memcpy(state,&open,sizeof open);
  screen_on=false;(void)focus_seconds(2);screen_on=true;(void)focus_seconds(2);assert(!tf_slot_visible(&stale_focus));
  (void)focus_seconds(1500);assert(tf_slot_visible(&stale_focus)&&n.holds==c.holds+2&&focus_drawn.status==TF_DONE);
  memcpy(state,&closed,sizeof closed);
  armed();dispatch_ok(music_state(TM_OPEN,1,true));assert(tm_slot_visible(&stale_music));
  const Counts m=n;focus_start(5,0);(void)focus_seconds(3);assert(!tf_slot_visible(&stale_focus)&&tm_slot_visible(&stale_music)&&n.set_state==m.set_state);
  focus_opens=false;
}
/* The length on the page that is ready is the one a press starts, and it starts a focus round: after a stopped round, a stopped break and a turn of the knob
 * on a finished round. A press on a finished round starts what comes next, as before. */
static void focus_press(unsigned key_code){clock_ms+=1000;HostEvent e=key(key_code);assert(tf_handle_event(&e));clock_ms+=1000;run_timers();}
static void focus_turn(int delta){clock_ms+=1000;tf_slot_wheel(&stale_focus,delta);clock_ms+=1000;run_timers();}
static void focus_ready(unsigned seconds){   /* ready with this length, and the phone hears the same */
  assert(tf_slot_open(&stale_focus)&&focus_drawn.status==TF_STOPPED&&!focus_drawn.phase&&focus_drawn.duration_s==seconds&&focus_drawn.remaining_ms==seconds*1000);
  const unsigned done=focus_drawn.completed;focus_press(TIO_STOCK_KEY_CONFIRM);uint8_t r[TF_BYTES];assert(reply_data(r,sizeof r)==TF_BYTES&&r[6]==TF_RUNNING&&word_at(r+24)==seconds&&!word_at(r+28));
  assert(focus_drawn.status==TF_RUNNING&&!focus_drawn.phase&&focus_drawn.duration_s==seconds&&focus_drawn.completed==done);}
static void focus_stop(void){focus_press(TIO_STOCK_KEY_BACK);uint8_t r[TF_BYTES];assert(reply_data(r,sizeof r)==TF_BYTES&&r[6]==TF_STOPPED&&word_at(r+20)==word_at(r+24)*1000&&!word_at(r+28)&&!tf_slot_visible(&stale_focus));}
static void focus_length_case(void){
  focus_opens=true;uint8_t r[TF_BYTES];
  armed();focus_start(5,0);(void)focus_seconds(700);assert(tf_slot_open(&stale_focus));focus_stop();focus_ready(1500);   /* a round stopped half way */
  (void)focus_seconds(1500);assert(focus_drawn.status==TF_DONE&&!focus_drawn.phase);
  focus_press(TIO_STOCK_KEY_CONFIRM);assert(focus_drawn.status==TF_RUNNING&&focus_drawn.phase==1&&focus_drawn.duration_s==300);   /* the break after it */
  (void)focus_seconds(60);assert(tf_slot_open(&stale_focus));focus_stop();focus_ready(1500);                                /* stopped */
  (void)focus_seconds(1500);focus_turn(400);                                                                              /* the knob on the finished round */
  assert(focus_drawn.status==TF_STOPPED&&focus_drawn.duration_s==2700&&reply_data(r,sizeof r)==TF_BYTES&&r[6]==TF_STOPPED&&word_at(r+24)==2700);focus_ready(2700);
  (void)focus_seconds(2700);focus_press(TIO_STOCK_KEY_CONFIRM);(void)focus_seconds(300);assert(focus_drawn.status==TF_DONE&&focus_drawn.phase==1);
  focus_turn(-400);focus_ready(900);                                                                                      /* and on the finished break */
  {TIONativeMessage m=focus_message(TF_STOP,word_at((reply_data(r,sizeof r),r+8)),9,word_at(r+16));tf_message_dispatch(&m);}   /* the phone's stop */
  assert(reply_data(r,sizeof r)==TF_BYTES&&r[5]==TF_OK&&r[6]==TF_STOPPED&&word_at(r+20)==900000);clock_ms+=1000;run_timers();focus_ready(900);
  focus_opens=false;
}
/* A turn of the knob shows what the press does, so the press after it does it, however long the page was open before: it starts the chosen length, and
 * on a running round it pauses. With no turn the first press after 10 s only shows the page again. */
static void focus_turn_press_case(void){
  focus_opens=true;armed();assert(tf_slot_open(&stale_focus)&&focus_drawn.status==TF_IDLE);
  (void)focus_seconds(20);focus_turn(400);focus_press(TIO_STOCK_KEY_CONFIRM);assert(focus_drawn.status==TF_RUNNING&&focus_drawn.duration_s==2700);
  (void)focus_seconds(20);focus_turn(400);focus_press(TIO_STOCK_KEY_CONFIRM);assert(focus_drawn.status==TF_PAUSED);
  (void)focus_seconds(20);focus_press(TIO_STOCK_KEY_CONFIRM);assert(focus_drawn.status==TF_PAUSED);focus_press(TIO_STOCK_KEY_CONFIRM);assert(focus_drawn.status==TF_RUNNING);
  focus_opens=false;
}

int main(void){
  unsigned runs=0;
  /* SMASHED first: there a skipped canary check finds live slots and fails an assertion; in FILL it would follow the fill
   * word as a pointer and fault (ASan reports it, which fails the run as well). */
  static const enum Shape shapes[]={SMASHED,FILL};
  for(unsigned k=0;k<2;k++)for(int empty=0;empty<2;empty++){
    enum Shape shape=shapes[k];
    app_case(shape,empty);focus_case(shape,empty);music_case(shape,empty);camera_case(shape,empty);runs++;
  }
  live_case(LIVE_MUSIC);live_case(LIVE_CAMERA);runs+=2;
  track_row_case();
  music_font_case();
  feedback_case();
  event_case();
  closed_case();
  dnd_case();
  lock_case();
  card_case();
  camera_dnd_case();
  camera_shot_case();
  focus_done_case();
  focus_dnd_case();
  focus_late_case();
  focus_length_case();
  focus_turn_press_case();
  focus_limits_case();
  reset(FILL,false);
  printf("PASS unarmed services: app, camera, focus and music on %u unarmed menus (fill intact or canary smashed with stale slots, "
         "menu held or made by stock, and canary smashed under an open music or camera page): menu and stale slots byte-identical, "
         "a live page controller untouched by every tail lookup, no power hold, launcher state, screen wake, widget or tile resync; "
         "app launch TAP_DENIED (query, install, remove and stop answered), music every op TM_BUSY, camera open TC_BUSY and session ops TC_SESSION (hello answered), "
         "focus start/peek accepted with no page; only the app and focus singletons allocate, once; "
         "the armed music page draws a wrapping track as one row that fits its label; "
         "each of its 16 px rows is in turbo-px16 or, for a character that lacks, in stock's font; "
         "TMG25 feedback on the armed page: a lens press, a wheel step, a phone command and a CLOCK flip show their glyph and word for 1000 ms, "
         "the press's own CLOCK is not shown again, also after a skip in between, nothing when asleep, on the wake press (nor what showed at the sleep), on back or on the waiting card, never a wake; "
         "the armed music page sends the phone event 4 for a forward wheel step, 5 for a backward one, 3 or 2 for a press, 1 for opening and for the wake press; "
         "a page that goes without the back key sends event 6 with result 3, the back key with 0, at most three times, and none follows an OPEN; an OPEN under Do Not Disturb's overlay is BUSY and lights nothing, and an open page goes when the overlay comes up; "
         "under a notification card its time runs out without darkening the card, and the panel goes off right after it; "
         "behind the PIN lock an OPEN is BUSY too and an open page goes; the camera's OPEN is BUSY under the overlay, and a running session stays; "
         "a shutter press without an answer leaves \"Taking\" after 5 s, one that the phone confirms stays, and one that the link refuses changes nothing; "
         "under the overlay the focus timer brings no page, and its reminder waits, up to five minutes; a focus round nobody answers is told to the phone for five minutes, and after a stop or a turn on a finished round the length shown is the one that starts; "
         "a press after a turn of the knob starts or pauses at once, however long the focus page was open; "
         "a focus page lets the panel go after 10 s, tells the phone every 5 s, opens once for a repeated start and not over the music page, and its reminder comes over an open menu\n",runs);
  return 0;
}
