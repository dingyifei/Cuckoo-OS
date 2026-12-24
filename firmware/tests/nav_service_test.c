/* Executes the production navigation service (navigation-runtime-v1/nav_service.c) on the host, with the real
 * nav_runtime.c (and the nav_map.c it includes), nav_view.c, nav_visual.c and nav_lvgl.c. Only stock functions, the
 * other services' visibility and event hooks, and tio_lang are stubbed. The runner (nav_service_host_test.py) adapts
 * the two pinned 32-bit pointer reads for a 64-bit host and passes the app names it reads from remote_native.c (the
 * Navigation name is input_allowed's literal, which tests/remote_app_name_test.py checks against the stock image).
 * The menu object is TIO_TAIL_END bytes, armed with m8_tail_arm as the constructor check would.
 *
 * Stock Navigation on top ends the module's own route at the service's one-second check (event 42,
 * result 1 for a kept route, 2 for a visible one). Every case checks the state after the tick, the replies the phone
 * gets, the trace lines, allocations and frees, and the power hold; each case ends with the slot destroyed and no
 * block, hold or timer left.
 *
 * The board (case 9): built with -DTIO_BOARD=1 added to
 * the runner's compile line (against the nav_service_host.inc it writes with --out), the module handlers are driven and
 * the "page closed" input nav_service.c passes to the board's tb_page_hold is checked. The runner itself (and the gate)
 * builds without it, so the release behaviour is what it checks. */
#include <assert.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stdbool.h>
#include "host_card_layout.h"
static void *host_ptr(void *,unsigned),*host_timer_user(void *);
#include "nav_service_host.inc"
#include "menu8-renderer.h"
#include "image-upload-test/render_idle.h"
static const char *const apps[]={TN_TEST_APPS};   /* remote_native.c's list: the launcher first, then other stock apps */
#define LAUNCHER (apps[0])
#define NAVIGATION TN_TEST_NAVIGATION
_Static_assert(sizeof apps/sizeof *apps>=6,"the remote's app list has the launcher and at least five other apps");

/* ---- stock and runtime stubs ---------------------------------------------------------------------------------- */
typedef struct {void (*callback)(void *);void *user;uint32_t period;} HostTimer;
typedef struct {void *user;} HostEvent;
static HostTimer timer;
static uint32_t now_ms;
static const char *top;
static bool linked,render_idle;
static unsigned stock_events,stops,holds,releases,sleeps,timers_created,timers_deleted;
static uint32_t held_token,token_seq,event_code,event_key;
void *volatile tio_view_manager_global;
_Alignas(16) static uint8_t app[TIO_TAIL_END],vm[64],monitors[16],menu_root[16];
_Static_assert(TIO_STOCK_MANAGER_MENU+sizeof(void *)<=sizeof vm&&TIO_STOCK_MANAGER_STATE+sizeof(uint32_t)<=sizeof vm,"view manager model");
static void *host_ptr(void *p,unsigned off){void *v=NULL;if(p)memcpy(&v,(uint8_t *)p+off,sizeof v);return v;}
static void *host_timer_user(void *p){return ((HostTimer *)p)->user;}
static void put_ptr(uint8_t *at,void *p){memcpy(at,&p,sizeof p);}
static void put_word(uint8_t *at,uint32_t v){memcpy(at,&v,sizeof v);}
static uint32_t get_word(const uint8_t *at){uint32_t v;memcpy(&v,at,sizeof v);return v;}
/* nav(11): does a frame's map canvas show the old map? Every inked pixel of old in the canvas middle (columns 48..143 and rows 0..99: inside the
 * visible window, nav_view.c's columns 24..171, and above the scale rows 117..141, so the hand-off's blanking and the scale's move leave
 * it as drawn) is there with the same value. A frame drawn from the scene alone has different ink there. */
static bool old_ink(const uint8_t *frame,const uint8_t *old){bool any=false;
 for(unsigned y=0;y<100;y++)for(unsigned x=48;x<144;x++){unsigned i=y*TN_MAP_W+x;if(old[i]){any=true;if(frame[i]!=old[i])return false;}}
 return any;}

/* Heap: every live block is listed, so a leak, a double free or a free of a foreign pointer fails. */
#define BLOCKS 64
static void *live[BLOCKS];static size_t live_size[BLOCKS];
static unsigned allocations,frees;
void *stream_memalign(size_t alignment,size_t n){
 allocations++;void *p=NULL;assert(!posix_memalign(&p,alignment<sizeof(void *)?sizeof(void *):alignment,n)&&p);
 for(unsigned i=0;i<BLOCKS;i++)if(!live[i]){live[i]=p;live_size[i]=n;return p;}
 assert(!"block table full");return NULL;
}
void stream_free(void *p){assert(p);frees++;for(unsigned i=0;i<BLOCKS;i++)if(live[i]==p){live[i]=NULL;free(p);return;}assert(!"free of a block that is not live");}
static bool is_live(const void *p){for(unsigned i=0;i<BLOCKS;i++)if(p&&live[i]==p)return true;return false;}
static unsigned live_count(void){unsigned n=0;for(unsigned i=0;i<BLOCKS;i++)n+=live[i]!=NULL;return n;}
static size_t size_of(const void *p){for(unsigned i=0;i<BLOCKS;i++)if(p&&live[i]==p)return live_size[i];return 0;}
void *stream_timer_create(void (*cb)(void *),uint32_t period,void *user){assert(!timer.callback&&cb&&user);timer=(HostTimer){cb,user,period};timers_created++;return &timer;}
void stream_timer_delete(void *p){assert(p==&timer);timer=(HostTimer){0};timers_deleted++;}
void stream_timer_period(void *p,uint32_t ms){assert(p==&timer);timer.period=ms;}
uint32_t stream_tick(void){return now_ms;}
void *stream_event_user(void *e){return ((HostEvent *)e)->user;}

/* Widgets through the real nav_lvgl.c: each object records its delete callback; deleting a root fires it at once, as
 * the stock delete event would (nav_runtime.c sets hidden before leave for that reason). */
typedef struct {void (*on_delete)(void *);void *user;void *font;int w;bool root,deleted;} Obj;
static Obj objects[640];static unsigned object_count,roots_created,roots_deleted;
static Obj *new_object(void *parent,bool root){assert(parent);assert(object_count<sizeof objects/sizeof *objects);Obj *o=&objects[object_count++];*o=(Obj){0};o->root=root;roots_created+=root;return o;}
static void *create_root(void *parent){return new_object(parent,true);}
static void delete_root(void *p){Obj *o=p;assert(o&&o->root&&!o->deleted);o->deleted=true;roots_deleted++;if(o->on_delete){HostEvent e={o->user};o->on_delete(&e);}}
static void hidden(void *p,bool yes){(void)yes;assert(p);}
static bool configure_root(void *p,void *parent){return p&&parent;}
const M8RenderAPI m8_native_api={.create_root=create_root,.delete_root=delete_root,.hidden=hidden,.configure_root=configure_root};
void *stream_add_event(void *obj,void (*cb)(void *),uint32_t code,void *user){(void)code;Obj *o=obj;assert(o&&o->root&&cb&&!o->on_delete);o->on_delete=cb;o->user=user;return o;}
void *stream_canvas_create(void *parent){return new_object(parent,false);}
void *native_label_create(void *parent){return new_object(parent,false);}
void *tft_page_font(int size){static uint8_t font[4];assert(size>0);return font;}
void stream_canvas_set_buffer(void *o,void *data,int32_t w,int32_t h,uint8_t cf){(void)cf;assert(o&&data&&w>0&&h>0);}
uint32_t stream_stride(uint32_t w,uint8_t cf){(void)cf;return w;}
void *stream_display_next(void *p){(void)p;return NULL;}
void stream_invalidate(void *o){assert(o);}
void native_align(void *o,int a,int x,int y){(void)a;(void)x;(void)y;assert(o);}
void tio_lv_obj_set_size(void *o,int w,int h){assert(o&&w>0&&h>0);((Obj *)o)->w=w;}
void native_text_color(void *o,uint32_t rgb,uint32_t part){(void)rgb;(void)part;assert(o);}
void menu_text_font(void *o,void *font,uint32_t part){assert(o&&font&&!part);((Obj *)o)->font=font;}
/* A row's font (nav_lvgl.c row): asked with the label's own font, and with the width of its box or 0. */
static Obj *row_label;
const void *tio_lv_obj_get_style_prop(void *o,uint32_t part,uint32_t prop){assert(o&&!part&&prop==0x5a);row_label=o;return row_label->font;}
const struct TFTFont *tft_row_font(const struct TFTFont *now,const char *s,unsigned width){assert(s&&row_label&&now&&(const void *)now==row_label->font&&(!width||width==(unsigned)row_label->w));return now;}
const struct TFTFont *tft_big_font(const struct TFTFont *now,const char *s,unsigned width){return tft_row_font(now,s,width);}
void nav_label_static(void *o,const char *s){assert(o&&s&&o==row_label);row_label=NULL;}
void dc_text_mode(void *o,unsigned mode){(void)mode;assert(o);}
bool tio_render_graph_idle(TIOReadWord read,TIONextDisplay next){assert(read&&next);return render_idle;}
uint32_t nav_always_on(const char *owner){assert(!strcmp(owner,"turbo_nav_v1")&&!held_token);holds++;held_token=++token_seq;return held_token;}
void nav_release_always_on(const char *owner,uint32_t token){assert(!strcmp(owner,"turbo_nav_v1")&&token&&token==held_token);releases++;held_token=0;}
void nav_screen_on(bool on){(void)on;}
int nav_force_off(void){sleeps++;return 0;}

/* Launcher, phone link and input. */
void *nav_ensure_menu(void *p){assert(p==vm);put_ptr(vm+TIO_STOCK_MANAGER_MENU,app);return app;}
static unsigned states_set;static bool state_stuck;   /* state_stuck: stock doesn't take the state, so no page can open */
void nav_set_state(void *p,unsigned state){assert(p==vm);states_set++;if(!state_stuck)put_word(vm+TIO_STOCK_MANAGER_STATE,state);}
void stock_vm_event(void *e){assert(e);stock_events++;}
const char *nav_top_app(void){return top;}
void *nav_monitors(void){return monitors;}
void *nav_link(void *m){return linked?m:NULL;}
void *nav_input(void *m){return m;}
bool nav_bonded(void *l){return l!=NULL;}
static bool is_folded,talking,dark,pin;   /* folded; the assistant answers; the panel is off; the PIN lock is on */
bool nav_folded(void *i){(void)i;return is_folded;}
bool tio_business_idle(void){return !talking;}
bool lock_native_locked(void){return pin;}
/* Do Not Disturb's overlay: stock's manager, its view and the view's root. Without a manager there is none. */
static uint8_t dnd_manager[16],dnd_view[16],dnd_root[4];static bool dnd_hidden;
void *volatile tio_focus_manager;
/* The notification card: stock's page object, its shown byte and its root. Without a page object there is none. */
static uint8_t card_page[TIO_STOCK_NOTIF_CARD_REPLY+1],card_root[4];static bool card_hidden;
void *volatile tio_notif_page;
static void card(bool up){put_ptr(card_page+TIO_STOCK_NOTIF_CARD_ROOT,card_root);card_page[TIO_STOCK_NOTIF_CARD_SHOWN]=up;card_hidden=!up;tio_notif_page=card_page;}
bool native_has_flag(void *o,uint32_t flag){assert((o==dnd_root||o==card_root)&&flag==TIO_STOCK_OBJ_FLAG_HIDDEN);return o==card_root?card_hidden:dnd_hidden;}
static void dnd(bool up){dnd_hidden=!up;tio_focus_manager=dnd_manager;put_ptr(dnd_manager+TIO_STOCK_FOCUS_MGR_OVERLAY,dnd_view);put_ptr(dnd_view+TIO_STOCK_FOCUS_OVERLAY_ROOT,dnd_root);}
int nav_connection(unsigned which){(void)which;return linked?1:0;}
unsigned native_event_code(void *e){(void)e;return event_code;}
unsigned native_event_key(void *e){(void)e;return event_key;}
void nav_stop_event(void *e){assert(e);stops++;}
void *fm_system(void *m){(void)m;return NULL;}
int64_t fm_local_time(void *s){(void)s;return 0;}
bool focus_screen_on(void){return !dark;}
unsigned tio_lang(void){return 0;}
/* The other services (music, focus, apps, camera): never visible, never take an event. */
bool tap_service_visible(void *p){(void)p;return false;}
static bool tuner_up;bool tu_service_visible(void *p){(void)p;return tuner_up;}
static unsigned tuner_keys;static bool tuner_takes;bool tu_service_event(void *e){(void)e;tuner_keys++;return tuner_takes;}
bool tm_slot_visible(TMMusicSlot *s){(void)s;return false;}
bool tf_slot_visible(TFSlot *s){(void)s;return false;}
#if TIO_BOARD
/* The board: the module handlers are driven by the case below, so the "page closed"
 * decision nav_service.c makes for the board's back-to-board step (which handler took the hold, the camera's and My
 * apps' page state before and after it) is checked here. Built only by hand, with -DTIO_BOARD=1 (see main). */
static unsigned emu_by,emu_page_holds;static bool emu_cam_open,emu_apps_open,emu_closes,emu_last_closed;
bool tc_native_visible(void *a){return a==app&&emu_cam_open;}
bool tap_service_page_open(void *a){return a==app&&emu_apps_open;}
bool tc_native_event(void *e){(void)e;if(emu_by!=TB_HOLD_CAMERA)return false;if(emu_closes)emu_cam_open=false;return true;}
bool tap_service_event(void *e){(void)e;if(emu_by!=TB_HOLD_APPS)return false;if(emu_closes)emu_apps_open=false;return true;}
bool tf_handle_event(void *e){(void)e;return emu_by==TB_HOLD_FOCUS;}
bool tm_handle_event(void *e){(void)e;return emu_by==TB_HOLD_MUSIC;}
static bool emu_guard_on=true,emu_vm_called;   /* TMG23: the guard's predicate, and whether tb_vm_event was asked */
bool tb_guard_on(void){return emu_guard_on;}
bool tb_vm_event(void *e){(void)e;emu_vm_called=true;return false;}
void tb_page_hold(void *e,bool closed){assert(e);emu_page_holds++;emu_last_closed=closed;}
bool tf_slot_open(TFSlot *x){(void)x;return false;}
bool tm_slot_open(TMMusicSlot *x){(void)x;return false;}
bool tc_slot_open(TCSlot *x){(void)x;return false;}
bool tap_service_open(void *a){(void)a;return false;}
#else
bool tc_native_event(void *e){(void)e;return false;}
bool tap_service_event(void *e){(void)e;return false;}
bool tf_handle_event(void *e){(void)e;return false;}
bool tm_handle_event(void *e){(void)e;return false;}
#endif

/* Trace lines: the format must be the module's existing one. */
typedef struct {unsigned event,result;} Trace;
static Trace traces[16];static unsigned trace_count;
void native_log(unsigned a,unsigned b,unsigned c,unsigned d,const char *format,...){
 assert(a==1&&!b&&!c&&!d&&format&&!strcmp(format,"[TurboMenu8] event=%u result=%u"));
 va_list v;va_start(v,format);unsigned e=va_arg(v,unsigned),r=va_arg(v,unsigned);va_end(v);
 assert(trace_count<sizeof traces/sizeof *traces);traces[trace_count++]=(Trace){e,r};
}
static unsigned events_42(unsigned result){unsigned n=0;for(unsigned i=0;i<trace_count;i++)n+=traces[i].event==42&&traces[i].result==result;return n;}

/* Replies: the TNA1 record decoded from the JSON command the service sends on channel 15. */
typedef struct {unsigned result;bool active,awake;uint32_t sid,seq;} Reply;
static Reply last;static unsigned replies;static uint32_t last_caps;   /* nav(12): the reply's word at byte 24 (the QUERY reply's caps) */
static unsigned nibble(uint8_t ch){assert((ch>='0'&&ch<='9')||(ch>='a'&&ch<='f'));return ch<='9'?ch-'0':ch-'a'+10u;}
static uint32_t le32(const uint8_t *p){return p[0]|((uint32_t)p[1]<<8)|((uint32_t)p[2]<<16)|((uint32_t)p[3]<<24);}
int tdp_rnlink_send(unsigned business,const uint8_t *p,unsigned n,void *ctx){
 static const char key[]="\"data\":\"";const size_t k=sizeof key-1;size_t at=0;bool found=false;
 assert(business==15&&p&&!ctx);
 for(size_t i=0;i+k<=n;i++)if(!memcmp(p+i,key,k)){at=i+k;found=true;break;}
 assert(found&&at+64<=n);uint8_t raw[32];
 for(unsigned i=0;i<32;i++)raw[i]=(uint8_t)(16*nibble(p[at+2*i])+nibble(p[at+2*i+1]));
 assert(!memcmp(raw,"TNA1",4)&&tn_crc(raw,28)==le32(raw+28));
 last=(Reply){raw[5],(raw[6]&1)!=0,(raw[6]&2)!=0,le32(raw+8),le32(raw+12)};last_caps=le32(raw+24);replies++;return 0;
}

/* ---- harness -------------------------------------------------------------------------------------------------- */
static TNNavSlot *slot;
static Control *ctl(void){return slot?slot->control:NULL;}
static void reset(void){
 assert(!slot&&!timer.callback&&live_count()==0);
 now_ms=5000;top=LAUNCHER;linked=render_idle=true;stock_events=stops=holds=releases=sleeps=timers_created=timers_deleted=0;
 held_token=0;event_code=TIO_STOCK_EVENT_KEY;event_key=TIO_STOCK_KEY_BACK;object_count=roots_created=roots_deleted=0;trace_count=0;replies=0;
 memset(&last,0,sizeof last);memset(vm,0,sizeof vm);memset(app,0,sizeof app);
 put_ptr(app+TIO_STOCK_MENU_ROOT,menu_root);m8_tail_arm(app);
 tio_view_manager_global=vm;
 put_ptr(vm+TIO_STOCK_MANAGER_MENU,app);put_word(vm+TIO_STOCK_MANAGER_STATE,1);
 slot=tn_slot_create(app);assert(slot);m8_tail(app)->navigation=slot;allocations=frees=0;
}
/* The slot destroyed as the menu's destructor does; the service's timer then frees the controller and any page. */
static void finish(void){
 render_idle=true;tn_slot_destroy(slot);slot=NULL;
 for(unsigned i=0;i<4&&timer.callback;i++){now_ms+=250;timer.callback(&timer);}
 assert(!timer.callback&&live_count()==0&&held_token==0&&roots_deleted==roots_created);
}
static void run_tick(void){assert(timer.callback);timer.callback(&timer);}
/* A tick at which the one-second ownership check is due (exactly 1000 ms after the last one, or later). */
static void run_check(void){Control *c=ctl();assert(c);uint32_t due=c->last_check+1000;if((int32_t)(now_ms-due)<0)now_ms=due;run_tick();}
static TNScene scene(uint32_t metres){
 TNScene s;memset(&s,0,sizeof s);s.icon=TN_RIGHT;s.distance_m=metres;s.remaining_m=1200;s.remaining_s=480;s.point_count=2;s.position=(TNPoint){500,500};
 s.points[0]=(TNPoint){500,1000};s.points[1]=(TNPoint){500,500};strcpy(s.road,"Market St");strcpy(s.turn,"Turn right");return s;
}
/* One phone message, at least 100 ms after the last (dispatch drops a message while a reply is pending), and exactly
 * one reply for it. TNR_CLEAR stands for every map message (it is the one with an empty body). */
static Reply send(unsigned op,uint32_t sid,uint32_t seq){
 uint8_t b[512];size_t n;
 if(op==TNR_CLEAR)n=tnr_wrap(b,sizeof b,op,sid,seq,NULL,0);else{TNScene s=scene(100+seq);n=tn_encode(b,sizeof b,(enum TNOp)op,sid,seq,&s);}
 assert(n);now_ms+=150;TIONativeMessage m={.id=TN_MESSAGE_ID,.data=b,.bytes=(uint32_t)n};
 unsigned before=replies;tn_message_dispatch(&m);assert(replies==before+1&&last.sid==sid&&last.seq==seq);return last;
}
/* A one-road map with its position (TNR_SCENE2), as the phone's road map sends it. */
static Reply send_map(uint32_t sid,uint32_t seq,uint32_t generation){
 uint8_t body[44]={0},b[512];const int16_t road[4]={0,0,2000,0};put_word(body,generation);body[4]=320&255;body[5]=320>>8;body[6]=1;body[8]=2;
 body[16]=2;body[18]=6;memcpy(body+24,road,sizeof road);put_word(body+32,generation);body[40]=90;
 size_t n=tnr_wrap(b,sizeof b,TNR_SCENE2,sid,seq,body,sizeof body);assert(n);now_ms+=150;TIONativeMessage m={.id=TN_MESSAGE_ID,.data=b,.bytes=(uint32_t)n};
 unsigned before=replies;tn_message_dispatch(&m);assert(replies==before+1&&last.sid==sid&&last.seq==seq);return last;
}
static void back_key(void){HostEvent e={vm};m8_hook_vm_event(&e);}
/* A START with TN_FLAG_RESUME (the phone goes on a trip the glasses took), and a header byte set by hand with the CRC made right. */
static Reply send_resume(uint32_t sid,uint32_t seq){
 uint8_t b[512];TNScene s=scene(100+seq);size_t n=tn_encode_start(b,sizeof b,sid,seq,&s,true);assert(n&&b[6]==TN_FLAG_RESUME);
 now_ms+=150;TIONativeMessage m={.id=TN_MESSAGE_ID,.data=b,.bytes=(uint32_t)n};unsigned before=replies;tn_message_dispatch(&m);assert(replies==before+1&&last.sid==sid&&last.seq==seq);return last;
}
static void reheader(uint8_t *b,size_t n,unsigned at,uint8_t v){uint8_t c[512];assert(n<=sizeof c);b[at]=v;memcpy(c,b,n);memset(c+20,0,4);uint32_t x=tn_crc(c,n);for(unsigned i=0;i<4;i++)b[20+i]=(uint8_t)(x>>(8*i));}
/* A visible route: START accepted, the page open and owned, the hold taken. */
static void start_visible(uint32_t sid){
 Reply r=send(TN_START,sid,1);Control *c=ctl();
 assert(r.result==TN_OK&&r.active&&c&&c->runtime.active&&!c->runtime.hidden&&c->view&&c->view->open&&held_token);
 assert(send(TN_UPDATE,sid,2).result==TN_OK);
}
/* A kept route: the page closed by the Back key with the route live (TMG8); the map copy made, the hold released. */
static void keep_by_back(void){
 Control *c=ctl();unsigned s=stops;back_key();
 assert(stops==s+1&&c->runtime.active&&c->runtime.hidden&&c->stash&&is_live(c->stash)&&size_of(c->stash)==sizeof(TNRState)&&!held_token);
 run_tick();assert(!c->view&&c->runtime.hidden);   /* the closed page is reaped by the idle renderer */
}

/* nr(1): a page the wearer didn't close comes back by itself. away() passes n one-second checks, with the phone's UPDATE every ten. */
static uint32_t seq_next;
static void begin(uint32_t sid){is_folded=talking=dark=pin=state_stuck=false;reset();start_visible(sid);seq_next=3;states_set=0;}
static void away(unsigned n){for(unsigned i=0;i<n;i++){if(i%10==0)assert(send(TN_UPDATE,ctl()->runtime.sid,seq_next++).result==TN_OK&&last.active);run_check();}}
static bool kept(void){Control *c=ctl();return c->runtime.active&&c->runtime.hidden&&c->stash&&!held_token;}
static bool shown(void){Control *c=ctl();return c->runtime.active&&!c->runtime.hidden&&c->view&&c->view->open&&!c->stash&&held_token;}
/* The launcher shows its board, as stock does it: the state first, then the menu hides. */
static void to_board(void){put_word(vm+TIO_STOCK_MANAGER_STATE,0);tn_slot_hidden(slot);}
static void page_comes_back(void){
 /* Another page on top for ten minutes (a call, captions, the teleprompter), then the assistant: nothing happens while either is there. Then the same session is on the lens again. */
 begin(201);unsigned h=holds;top=apps[1];run_check();assert(kept());away(600);assert(kept()&&holds==h&&!states_set);
 top=LAUNCHER;talking=true;away(5);assert(kept()&&holds==h);talking=false;away(1);assert(shown()&&holds==h+1&&ctl()->runtime.sid==201);
 away(30);assert(shown()&&holds==h+1);
 /* Closed with the Back key it stays closed, also after a call, after the menu hides and after a fold; opened again by hand and covered by a call it comes back. */
 keep_by_back();h=holds;away(5);assert(kept());top=apps[1];tn_slot_hidden(slot);away(5);top=LAUNCHER;away(5);is_folded=dark=true;away(3);is_folded=dark=false;away(5);
 assert(kept()&&holds==h);assert(tn_slot_open(slot)&&shown());tn_slot_hidden(slot);top=apps[1];away(3);assert(kept());top=LAUNCHER;away(1);assert(shown());finish();
 /* The panel went dark meanwhile: it isn't lit for the page, which comes once the wearer lights it. */
 begin(202);top=apps[1];run_check();h=holds;dark=true;top=LAUNCHER;away(30);assert(kept()&&holds==h);dark=false;away(1);assert(shown());away(11);
 /* Folded: dark and closed. Unfolded: the page is back and lights the panel. */
 is_folded=dark=true;run_check();assert(kept());h=holds;away(30);assert(kept()&&holds==h);is_folded=false;away(1);assert(shown()&&holds==h+1);dark=false;away(11);
 /* The fold came while another page had closed ours: the same. With the PIN lock on at the unfold: not before the PIN, also with the PIN screen lit. */
 top=apps[1];run_check();assert(kept());is_folded=dark=true;away(3);top=LAUNCHER;is_folded=false;away(1);assert(shown());dark=false;away(11);
 top=apps[1];run_check();assert(kept());is_folded=dark=true;away(3);top=LAUNCHER;pin=true;is_folded=false;h=holds;away(5);dark=false;away(5);assert(kept()&&holds==h);
 pin=false;away(1);assert(shown());finish();
 /* It can't open: three tries, not one a second for the rest of the trip. A busy renderer is waited for and is no try. */
 begin(203);put_word(vm+TIO_STOCK_MANAGER_STATE,0);run_check();assert(kept());render_idle=false;away(10);assert(!states_set);
 state_stuck=render_idle=true;away(60);assert(kept()&&states_set==3);state_stuck=false;away(5);assert(kept());assert(tn_slot_open(slot)&&shown());finish();
 /* It opens, and something closes it at once, each time: three times too. One that stayed up for a while starts the count again. */
 begin(206);h=holds;tn_slot_hidden(slot);for(unsigned i=0;i<60;i++){away(1);if(shown())tn_slot_hidden(slot);}assert(holds==h+3);away(1);assert(kept());
 assert(tn_slot_open(slot));for(unsigned i=0;i<5;i++){away(11);tn_slot_hidden(slot);away(2);assert(shown());}finish();
 /* Unfolded with the panel lit but the assistant busy; the panel goes dark before the assistant ends: that dark panel isn't lit either. */
 begin(207);is_folded=dark=true;away(3);is_folded=dark=false;talking=true;away(3);dark=true;away(3);talking=false;h=holds;away(5);assert(kept()&&holds==h);dark=false;away(1);assert(shown());finish();
 /* The trip ended, or the link went, while the page was away: there is nothing to come back. */
 begin(204);top=apps[1];run_check();assert(send(TN_STOP,204,seq_next).result==TN_OK);top=LAUNCHER;for(unsigned i=0;i<5;i++)run_check();assert(!ctl()->runtime.active&&!ctl()->view&&!held_token);finish();
 begin(205);top=apps[1];run_check();assert(kept());linked=false;run_check();linked=true;top=LAUNCHER;for(unsigned i=0;i<5;i++)run_check();assert(!ctl()->runtime.active&&!ctl()->view&&!held_token);finish();
 /* The phone sends about a file a second, and one may land before the check that closes the page: the route takes it all the same (no session would make the phone give it up for the trip). */
 for(unsigned i=0;i<3;i++){begin(208+i);if(i==0)talking=true;else if(i==1)is_folded=true;else top=apps[1];
  assert(send(TNR_CLEAR,208+i,seq_next++).result==TN_OK&&last.active&&kept());assert(send(TN_UPDATE,208+i,seq_next++).result==TN_OK&&kept());
  talking=is_folded=false;top=LAUNCHER;away(2);assert(shown());
  if(i==2){top=apps[1];assert(send(TN_UPDATE,210,seq_next++).result==TN_OK&&kept());}finish();}
 /* Under stock Navigation it isn't taken: the route ends there (O6), as a visible one. */
 begin(214);top=NAVIGATION;assert(send(TNR_CLEAR,214,seq_next).result==TN_NO_SESSION);run_check();assert(!ctl()->runtime.active&&events_42(2)==1);finish();
 /* Short questions to the assistant, each 6 s after the page came back, then another app that hides the menu first: the page comes back every time. */
 begin(211);for(unsigned i=0;i<6;i++){talking=true;run_check();assert(kept());away(5);talking=false;away(1);assert(shown());away(6);}
 for(unsigned i=0;i<6;i++){tn_slot_hidden(slot);top=apps[1];away(5);assert(kept());top=LAUNCHER;away(1);assert(shown());away(6);}
 /* The assistant on and off every other second for minutes: the page doesn't flash each time, about once in 10 s; once it is quiet the page is back. */
 h=holds;uint32_t t=now_ms;for(unsigned i=0;i<60;i++){talking=true;away(2);talking=false;away(2);}assert(holds-h>=10&&holds-h<=3+(now_ms-t)/10000);away(11);assert(shown());finish();
 /* Also when the last interruption is over within a second, before the next check. A fold that short still lets the page light the panel. */
 begin(213);for(unsigned i=0;i<6;i++){talking=true;run_check();assert(kept());talking=false;for(unsigned k=0;k<12&&!shown();k++)away(1);assert(shown());}away(11);
 is_folded=dark=true;run_check();is_folded=false;away(11);assert(shown());finish();
 /* The wearer opens Navigation again, by hand, after the tries are used up or after the Back key: the count starts again. */
 begin(212);h=holds;tn_slot_hidden(slot);for(unsigned i=0;i<60&&holds<h+3;i++){away(1);if(shown())tn_slot_hidden(slot);}assert(kept());
 assert(tn_slot_open(slot));tn_slot_hidden(slot);away(2);assert(shown());keep_by_back();assert(tn_slot_open(slot));top=apps[1];run_check();assert(kept());away(3);top=LAUNCHER;away(1);assert(shown());finish();
 /* The wearer goes home, or turns Do Not Disturb on: closed as with the Back key, also after a call. Opened by hand and covered by a call it comes back. */
 begin(215);away(12);h=holds;to_board();assert(kept());away(15);top=apps[1];away(3);top=LAUNCHER;away(15);assert(kept()&&holds==h);
 assert(tn_slot_open(slot)&&shown());top=apps[1];run_check();assert(kept());away(3);top=LAUNCHER;away(1);assert(shown());
 /* Not the wearer: the app that ended sends the launcher home right after the page came back; the assistant starts; the panel went off. */
 to_board();away(2);assert(shown());away(12);talking=true;to_board();away(3);talking=false;away(1);assert(shown());away(12);
 dark=true;to_board();away(20);assert(kept());dark=false;away(1);assert(shown());finish();
 /* A page marked old after 30 s of silence, and an UPDATE just after the assistant starts: the route goes on. */
 begin(216);now_ms+=31000;run_check();assert(ctl()->runtime.active&&ctl()->runtime.stale);talking=true;assert(send(TN_UPDATE,216,seq_next++).result==TN_OK&&last.active);
 away(2);assert(kept());talking=false;away(1);assert(shown());
 /* The Back key while the page is still closing for the assistant: it stays closed. */
 talking=true;render_idle=false;assert(send(TNR_CLEAR,216,seq_next++).result==TN_OK&&kept()&&ctl()->view);back_key();render_idle=true;talking=false;h=holds;away(15);assert(kept()&&holds==h);finish();
 /* Do Not Disturb turned on while the page is away (by voice, so the page is closed for the assistant): the page doesn't come back under its overlay, on a lit
  * panel or after an unfold, and takes no hold. Once the overlay is hidden it comes back; a call that ends after that changes nothing. */
 begin(217);away(12);h=holds;talking=true;run_check();assert(kept());dnd(true);talking=false;away(30);assert(kept()&&holds==h&&!states_set);
 is_folded=dark=true;away(5);is_folded=false;away(5);assert(kept()&&holds==h&&!states_set);dark=false;away(1);assert(kept());
 dnd(false);away(1);assert(shown());away(12);top=apps[1];run_check();assert(kept());away(3);top=LAUNCHER;away(1);assert(shown());finish();tio_focus_manager=NULL;
 /* The tuner opened while the page is away: the page waits until the tuner is gone, and no try is used up. */
 begin(218);away(12);h=holds;talking=true;run_check();assert(kept());tuner_up=true;talking=false;away(30);assert(kept()&&holds==h&&!states_set);
 tuner_up=false;away(1);assert(shown());finish();
 /* A trip started while Do Not Disturb's overlay is up: the glasses take it, but the page under the overlay closes at the next check and lets the panel go. Once the
  * overlay is gone the page comes. The same when a key brings the overlay up over the open page. */
 is_folded=talking=dark=pin=state_stuck=false;reset();dnd(true);start_visible(219);seq_next=3;run_check();assert(kept()&&!ctl()->view);h=holds;away(30);assert(kept()&&holds==h);
 dnd(false);away(1);assert(shown()&&holds==h+1);away(12);dnd(true);run_check();assert(kept());away(30);assert(kept()&&holds==h+1);dark=true;away(5);dnd(false);away(5);assert(kept());
 dark=false;away(1);assert(shown());finish();
 /* Do Not Disturb turned on over the open page, with a check between the overlay and the way home: still the wearer's close, also for a resume START. */
 begin(220);away(12);dnd(true);run_check();assert(kept()&&!ctl()->by_wearer);to_board();dnd(false);h=holds;away(15);assert(kept()&&ctl()->by_wearer&&holds==h);
 linked=false;run_check();linked=true;assert(send_resume(221,1).result==TN_OK&&!last.awake&&kept()&&holds==h);assert(tn_slot_open(slot)&&shown());finish();
 /* Home long after the overlay closed the page says nothing about the page. */
 begin(222);away(12);dnd(true);run_check();away(5);to_board();dnd(false);away(1);assert(shown());finish();tio_focus_manager=NULL;
 printf("PASS nav_service page: back by itself after another page, the assistant, a fold and the PIN, not after the Back key, not on a dark panel, not under Do Not Disturb, not over the tuner, three tries\n");
}

/* nav(13): a resume START (TN_FLAG_RESUME) never opens a page the wearer closed (Back, home, Do Not Disturb), and come_back doesn't either.
 * The trip is taken with its page closed: no state change, no hold; the tile shows it, its map goes into the kept copy, and a tile press
 * opens the page with that map. A START without the flag opens, and so does a resume after another app closed the page. */
static void link_drop(void){linked=false;run_check();assert(!ctl()->runtime.active&&!ctl()->stash);linked=true;}
static bool closed_start(uint32_t sid,unsigned h,unsigned st){
 Reply r=send_resume(sid,1);Control *c=ctl();TSLive live;memset(&live,0,sizeof live);tn_slot_live(slot,&live);
 return r.result==TN_OK&&r.active&&!r.awake&&kept()&&c->runtime.sid==sid&&c->by_wearer&&!c->back&&!c->stash->valid&&holds==h&&states_set==st&&!held_token&&live.nav_active&&live.nav_turn;}
static void resume_closed(void){
 /* (f) Back, the link drops (the kept route ends), the phone resumes: launcher stays, tile live, map into the copy, the tile press opens it with its map. */
 begin(301);assert(send_map(301,seq_next++,7).result==TN_OK&&ctl()->view->map_state.valid);keep_by_back();link_drop();unsigned h=holds;
 assert(closed_start(302,h,0)&&!ctl()->view);
 assert(send_map(302,2,1).result==TN_OK&&ctl()->stash->valid&&kept());seq_next=3;
 away(30);assert(kept()&&holds==h&&!states_set);   /* (j) come_back leaves it (Q10b), */
 top=apps[1];away(3);top=LAUNCHER;away(3);is_folded=dark=true;away(3);is_folded=dark=false;away(3);assert(kept()&&holds==h&&!states_set);   /* also after another app and a fold, which give any other page one more try */
 link_drop();assert(closed_start(303,h,0));assert(send_map(303,2,1).result==TN_OK);   /* the choice outlives the session: again after another drop */
 assert(tn_slot_open(slot)&&shown()&&ctl()->view->map_state.valid&&states_set==1&&holds==h+1&&ctl()->runtime.sid==303);finish();
 /* (g) Going home, and Do Not Disturb (which goes home too): the same. */
 for(unsigned i=0;i<2;i++){begin(310+10*i);away(12);if(i)dnd(true);to_board();assert(kept());link_drop();h=holds;
  assert(closed_start(311+10*i,h,0));away(15);assert(kept()&&holds==h&&!states_set);
  if(i)dnd(false);assert(tn_slot_open(slot)&&shown());finish();}
 tio_focus_manager=NULL;
 /* (h) After the Back key a START without the flag (a new trip) opens the page. */
 begin(330);keep_by_back();link_drop();h=holds;assert(send(TN_START,331,1).result==TN_OK&&last.awake&&shown()&&states_set==1&&holds==h+1);finish();
 /* (i) Another app closed the page (not the wearer): a resume opens it as today. */
 begin(340);top=apps[1];run_check();assert(kept()&&!ctl()->by_wearer);link_drop();top=LAUNCHER;
 assert(send_resume(341,1).result==TN_OK&&last.awake&&shown()&&states_set==1);finish();
 /* Going home with no page up is no choice about the page: another app closed it, then the launcher shows its board (stock sends it home when
  * an app ends); or the page was old and ended for the other app. A resume opens it. The Back key on a page still closing for another app does count. */
 begin(343);top=apps[1];run_check();assert(kept()&&!ctl()->view);top=LAUNCHER;to_board();assert(kept()&&!ctl()->by_wearer);link_drop();
 assert(send_resume(344,1).result==TN_OK&&last.awake&&shown()&&states_set==1);finish();
 begin(345);linked=false;run_check();assert(ctl()->runtime.active&&ctl()->runtime.stale);top=apps[1];run_check();assert(!ctl()->runtime.active&&!ctl()->view);
 top=LAUNCHER;linked=true;to_board();assert(send_resume(346,1).result==TN_OK&&last.awake&&shown());finish();
 begin(347);tn_slot_hidden(slot);assert(kept()&&ctl()->view&&!ctl()->view->open&&!ctl()->by_wearer);back_key();assert(ctl()->by_wearer);run_tick();link_drop();h=holds;
 assert(closed_start(348,h,0));finish();
 /* (j) Cleared whenever the page opens: Back, the tile opens the page, another app closes it, the link drops: a resume opens it. */
 begin(350);keep_by_back();assert(tn_slot_open(slot)&&shown());top=apps[1];run_check();assert(kept());link_drop();top=LAUNCHER;
 assert(send_resume(351,1).result==TN_OK&&shown());finish();
 /* Reconnect glasses (Q10a: STOP, then a resume): stays closed. */
 begin(355);keep_by_back();assert(send(TN_STOP,355,seq_next++).result==TN_OK&&!ctl()->runtime.active);h=holds;assert(closed_start(356,h,0));finish();
 /* The waiting page (no trip) left by the Back key counts too; under stock Navigation the resume gets BUSY, and is taken closed after. */
 is_folded=talking=dark=pin=state_stuck=false;reset();assert(tn_slot_open(slot));back_key();run_tick();assert(!ctl()->view);states_set=0;h=holds;
 top=NAVIGATION;assert(send_resume(360,1).result==TN_BUSY&&!ctl()->runtime.active&&!states_set);top=LAUNCHER;
 assert(closed_start(361,h,0));assert(tn_slot_open(slot)&&shown());finish();
 printf("PASS nav_service resume (nav(13)): a resume START keeps a page the wearer closed closed (Back, home, Do Not Disturb, Reconnect, no trip), tile and map kept, the tile opens it; no flag or another app: it opens\n");
}

/* A page whose time runs out under a notification card gives its hold back at once and turns the panel dark on the first tick after the card. */
static void under_a_card(void){
 /* a route without news: old after a minute */
 {reset();start_visible(611);Control *c=ctl();card(true);for(unsigned i=0;i<59;i++)run_check();assert(held_token&&!sleeps);
  for(unsigned i=0;i<30;i++)run_check();assert(!held_token&&releases==1&&!sleeps&&c->runtime.active&&c->runtime.awake&&c->view&&c->view->open);
  /* news while the card is up: lit and held as before, also after the card, for its own minute */
  linked=true;assert(send(TN_UPDATE,611,3).result==TN_OK&&held_token);card(false);for(unsigned i=0;i<50;i++)run_check();assert(held_token&&!sleeps);
  card(true);for(unsigned i=0;i<30;i++)run_check();assert(!held_token&&!sleeps);
  card_hidden=true;run_tick();assert(sleeps==1&&!c->runtime.awake);   /* the root hidden is enough, the shown byte may stay set */
  for(unsigned i=0;i<9;i++)run_check();assert(sleeps==1&&!held_token);finish();}
 /* the waiting page's minute; a press under way begins a new one */
 {reset();assert(tn_slot_open(slot));Control *c=ctl();card(true);for(unsigned i=0;i<70;i++)run_check();assert(c->waiting&&!held_token&&releases==1&&!sleeps);
  card(false);run_tick();assert(sleeps==1&&c->waiting);for(unsigned i=0;i<50;i++)run_check();assert(sleeps==1);
  event_key=TIO_STOCK_KEY_CONFIRM;back_key();assert(held_token);event_key=TIO_STOCK_KEY_BACK;for(unsigned i=0;i<61;i++)run_check();assert(sleeps==2&&!held_token);finish();}
 tio_notif_page=NULL;
}
int main(void){
 const char *other1=apps[1],*other2=apps[5];
 assert(strcmp(other1,NAVIGATION)&&strcmp(other2,NAVIGATION)&&strcmp(other1,LAUNCHER)&&strcmp(other2,LAUNCHER)&&strcmp(other1,other2));
 page_comes_back();
 resume_closed();
 under_a_card();

 /* 1. A kept route, then stock Navigation on top: ended at the one-second check, event 42 result 1 once; later route
  * messages get NO_SESSION, a START is BUSY while stock Navigation is on top and accepted (newer sid) after. */
 {reset();start_visible(11);assert(send(TNR_CLEAR,11,3).result==TN_OK);keep_by_back();Control *c=ctl();
  assert(send(TN_UPDATE,11,4).result==TN_OK&&last.active);run_check();assert(c->runtime.hidden&&trace_count==0);
  TNRState *stash=c->stash;unsigned f=frees,h=holds;top=NAVIGATION;run_check();
  assert(!c->runtime.active&&!c->runtime.hidden&&!c->stash&&!is_live(stash)&&frees==f+1&&!held_token&&holds==h);
  assert(trace_count==1&&events_42(1)==1);
  for(unsigned i=0;i<5;i++)run_check();assert(trace_count==1);
  Reply r=send(TN_UPDATE,11,5);assert(r.result==TN_NO_SESSION&&!r.active);
  r=send(TNR_CLEAR,11,6);assert(r.result==TN_NO_SESSION&&!r.active&&!c->stash);
  r=send(TN_STOP,11,7);assert(r.result==TN_NO_SESSION&&!r.active);
  r=send(TN_START,12,1);assert(r.result==TN_BUSY&&!r.active&&!c->runtime.active&&!c->view);
  run_check();assert(trace_count==1&&live_count()==2&&is_live(slot)&&is_live(c));   /* only the slot and the controller are left */
  top=LAUNCHER;r=send(TN_START,13,1);assert(r.result==TN_OK&&r.active&&c->runtime.active&&c->view&&c->view->open&&held_token);
  assert(trace_count==1);finish();}

 /* 2. A kept route under other stock apps: kept through many checks with fresh UPDATEs, no event 42; back at the
  * launcher the tile reopens the route from the kept data. */
 {reset();start_visible(21);keep_by_back();Control *c=ctl();TNRState *stash=c->stash;uint32_t seq=3;
  for(unsigned i=0;i<60;i++){top=i<30?other1:other2;if(i%5==0)assert(send(TN_UPDATE,21,seq++).result==TN_OK&&last.active);run_check();
   assert(c->runtime.active&&c->runtime.hidden&&c->stash==stash&&is_live(stash));}
  assert(trace_count==0);top=LAUNCHER;unsigned f=frees;
  assert(tn_slot_open(slot)&&c->runtime.active&&!c->runtime.hidden&&c->view&&c->view->open&&c->view->map_state.dirty&&held_token);
  assert(!c->stash&&!is_live(stash)&&frees==f+1&&trace_count==0);
  assert(send(TN_UPDATE,21,seq++).result==TN_OK&&last.active);finish();}

 /* 3. A visible page, stock Navigation on top with no hide call: ended, hold released, page closed and reaped, event 42
  * result 2. */
 {reset();start_visible(31);Control *c=ctl();TNView *view=c->view;unsigned r0=releases;top=NAVIGATION;run_check();
  assert(!c->runtime.active&&!c->runtime.hidden&&!c->stash&&!held_token&&releases==r0+1&&roots_deleted==1&&!c->view&&!is_live(view));
  assert(trace_count==1&&events_42(2)==1);
  Reply r=send(TN_UPDATE,31,3);assert(r.result==TN_NO_SESSION&&!r.active);finish();}
 /* 3b. The launcher hides first while it is still the top app (the route is kept), then stock Navigation: result 1. */
 {reset();start_visible(32);Control *c=ctl();tn_slot_hidden(slot);assert(c->runtime.hidden&&c->stash&&!held_token);run_tick();
  TNRState *stash=c->stash;unsigned f=frees,h=holds,r0=releases;assert(!c->view&&roots_deleted==1);top=NAVIGATION;run_check();
  assert(!c->runtime.active&&!c->runtime.hidden&&!c->stash&&!is_live(stash)&&frees==f+1&&!held_token&&holds==h&&releases==r0);
  assert(trace_count==1&&events_42(1)==1);finish();}
 /* 3c. The renderer is busy at the check: the session ends, but the page is not freed while busy; it is reaped once idle. */
 {reset();start_visible(33);Control *c=ctl();TNView *view=c->view;render_idle=false;top=NAVIGATION;run_check();
  assert(!c->runtime.active&&!held_token&&c->view==view&&is_live(view)&&!view->open&&roots_deleted==0&&trace_count==1&&events_42(2)==1);
  run_check();assert(c->view==view&&roots_deleted==0);
  render_idle=true;run_tick();assert(!c->view&&!is_live(view)&&roots_deleted==1&&trace_count==1);finish();}

 /* 4. A waiting page (no route) and stock Navigation: today's path (page closed, hold released), no event 42. */
 {reset();assert(tn_slot_open(slot));Control *c=ctl();assert(c->waiting&&c->view&&held_token&&!c->runtime.active);
  top=NAVIGATION;run_check();assert(!c->waiting&&!held_token&&roots_deleted==1&&!c->view&&trace_count==0);finish();}

 /* 5. A controller with no session (the waiting page left by the Back key): stock Navigation changes nothing. */
 {reset();assert(tn_slot_open(slot));Control *c=ctl();back_key();run_tick();assert(!c->waiting&&!c->view&&!held_token);
  unsigned a=allocations,f=frees,h=holds,r=releases;top=NAVIGATION;
  for(unsigned i=0;i<8;i++){now_ms+=1000;run_tick();}
  assert(!c->runtime.active&&!c->waiting&&allocations==a&&frees==f&&holds==h&&releases==r&&trace_count==0&&timer.period==250);finish();}

 /* 6. An unarmed menu (canary overwritten, a stale slot pointer left in the tail): no controller, no timer, no
  * allocation; a phone START gets the code's refusal (BUSY, not active); the Back key goes to stock; the menu
  * object is not written. */
 {reset();m8_tail_at(app)->canary^=1u;assert(!m8_tail(app));static uint8_t held[sizeof app];memcpy(held,app,sizeof app);
  Reply r=send(TN_START,61,1);assert(r.result==TN_BUSY&&!r.active&&!slot->control&&!timer.callback&&allocations==0);
  back_key();assert(stock_events==1&&stops==0&&!slot->control);
  top=NAVIGATION;r=send(TN_START,62,1);assert(r.result==TN_BUSY&&!slot->control&&allocations==0&&trace_count==0);
  assert(!memcmp(held,app,sizeof app)&&get_word(vm+TIO_STOCK_MANAGER_STATE)==1);finish();}

 /* 7. Near-miss names (one character added, one dropped), no top app and an empty page stack: the route is kept. */
 {char plus[96],minus[96];snprintf(plus,sizeof plus,"%sx",NAVIGATION);snprintf(minus,sizeof minus,"%s",NAVIGATION);minus[strlen(minus)-1]=0;
  const char *const near[]={plus,minus,NULL,"EMPTY_PAGE",""};
  reset();start_visible(71);keep_by_back();Control *c=ctl();uint32_t seq=3;
  for(unsigned i=0;i<sizeof near/sizeof *near;i++){top=near[i];assert(send(TN_UPDATE,71,seq++).result==TN_OK&&last.active);run_check();run_check();
   assert(c->runtime.active&&c->runtime.hidden&&c->stash&&trace_count==0);}
  top=NAVIGATION;run_check();assert(!c->runtime.active&&events_42(1)==1);finish();}

 /* 10. The link drops with the page open and the phone starts again with a newer session: the same page takes it, the hold is kept, the old map
  * goes (the phone's map generations start again after a restart of the app), and the old session's packets find nothing. */
 {reset();start_visible(101);Control *c=ctl();assert(send_map(101,3,7).result==TN_OK&&c->view->map_state.valid);
  linked=false;run_check();assert(c->runtime.active&&!c->runtime.hidden&&c->runtime.stale&&!c->runtime.connected);linked=true;
  TNView *view=c->view;unsigned h=holds,r0=releases;
  /* nav(11): this is what the old map draws; the takeover's first frame must be drawn after the map is cleared, so it is not this */
  static uint8_t old_map[TN_MAP_W*TN_MAP_H];tnr_draw(&view->map_state,view->map_now,old_map);assert(old_ink(old_map,old_map));
  unsigned frame=view->active;Reply r=send(TN_START,102,1);
  assert(r.result==TN_OK&&r.active&&!c->runtime.stale&&c->runtime.connected&&c->runtime.sid==102&&c->view==view&&view->open&&roots_created==1&&roots_deleted==0);
  assert(held_token&&holds==h&&releases==r0&&!view->map_state.valid&&!view->map_state.pending&&trace_count==0);
  assert(view->active!=frame&&!old_ink(view->frames[view->active].map,old_map));   /* the new trip's first frame: its own scene, not the old map */
  assert(send_map(102,2,1).result==TN_OK&&view->map_state.valid);
  r=send(TN_UPDATE,101,4);assert(r.result==TN_NO_SESSION);r=send(TN_START,101,5);assert(r.result==TN_BUSY&&c->runtime.sid==102);
  assert(send(TN_UPDATE,102,3).result==TN_OK&&last.active);finish();}

 /* nav(12) (k): the QUERY reply's caps carry TN_CAP_RESUME, 15 then 31 (one byte of the reply's word at 24; other replies keep it 0). The
  * service's own envelope takes the flag on a START only: an UPDATE, a map message or a START with another value, each with a right CRC, gets
  * no reply at all, as any packet the envelope refuses; the flagged START is taken (here the open page's takeover). */
 {reset();start_visible(121);assert(last_caps==0);assert(send(TN_QUERY,121,3).result==TN_OK&&last_caps==31u&&(last_caps&TN_CAP_RESUME));
  assert(send(TN_UPDATE,121,4).result==TN_OK&&last_caps==0);
  const struct {unsigned op;uint8_t v;} bad[]={{TN_UPDATE,TN_FLAG_RESUME},{TN_HEARTBEAT,TN_FLAG_RESUME},{TNR_CLEAR,TN_FLAG_RESUME},{TN_START,2}};
  for(unsigned i=0;i<sizeof bad/sizeof *bad;i++){uint8_t b[512];TNScene s=scene(90);
   size_t n=bad[i].op==TNR_CLEAR?tnr_wrap(b,sizeof b,TNR_CLEAR,121,5,NULL,0):tn_encode(b,sizeof b,(enum TNOp)(bad[i].op==TN_START?TN_START:bad[i].op),bad[i].op==TN_START?122:121,5,&s);
   assert(n);reheader(b,n,6,bad[i].v);now_ms+=150;TIONativeMessage m={.id=TN_MESSAGE_ID,.data=b,.bytes=(uint32_t)n};unsigned before=replies;tn_message_dispatch(&m);
   assert(replies==before&&ctl()->runtime.sid==121&&ctl()->runtime.sequence==4);}
  Reply r=send_resume(122,1);assert(r.result==TN_OK&&r.active&&ctl()->runtime.sid==122&&!ctl()->runtime.hidden&&held_token);finish();}

 /* 8. The gate: 999 ms after the previous check nothing ends; at 1000 ms it ends. */
 {reset();start_visible(81);keep_by_back();Control *c=ctl();run_check();uint32_t at=c->last_check;
  assert(send(TN_UPDATE,81,3).result==TN_OK);top=NAVIGATION;
  now_ms=at+999;run_tick();assert(c->runtime.active&&c->runtime.hidden&&c->last_check==at&&trace_count==0);
  now_ms=at+1000;run_tick();assert(!c->runtime.active&&c->last_check==at+1000&&trace_count==1&&events_42(1)==1);finish();}

 /* A key the tuner's page took goes nowhere else; any other goes on as before. */
 {reset();const unsigned st=stock_events,asked=tuner_keys;tuner_takes=true;back_key();assert(tuner_keys==asked+1&&stock_events==st);tuner_takes=false;back_key();assert(tuner_keys==asked+2&&stock_events==st+1);finish();}

#if TIO_BOARD
 /* 9. Board: the "page closed" input of tb_page_hold. Camera: a hold that leaves the page up (the
  * countdown cancel, the screen-off wake) is not closed, one that closes it is. My apps: a sub-page back is not closed, the
  * exit is. Focus and Music: closed. The navigation branch's close: closed. No handler: no call, stock handles the key. */
 {struct {unsigned by;bool cam,apps,closes,want;} k[]={
   {TB_HOLD_CAMERA,true,false,false,false},{TB_HOLD_CAMERA,true,false,true,true},
   {TB_HOLD_APPS,false,true,false,false},{TB_HOLD_APPS,false,true,true,true},
   {TB_HOLD_FOCUS,false,false,false,true},{TB_HOLD_MUSIC,false,false,false,true}};
  for(unsigned i=0;i<sizeof k/sizeof *k;i++){
   reset();emu_by=k[i].by;emu_cam_open=k[i].cam;emu_apps_open=k[i].apps;emu_closes=k[i].closes;emu_page_holds=0;
   unsigned st=stock_events;back_key();
   assert(emu_page_holds==1&&emu_last_closed==k[i].want&&stock_events==st);finish();}
  reset();emu_by=TB_HOLD_NONE;emu_page_holds=0;unsigned st=stock_events;back_key();assert(emu_page_holds==0&&stock_events==st+1);finish();
  reset();start_visible(91);emu_page_holds=0;back_key();assert(emu_page_holds==1&&emu_last_closed);finish();
  /* TMG23: with the board off this boot (tb_guard_on false) the chain is TMG22's: a handler that takes the key ends
   * it with no tb_page_hold, tb_vm_event is never asked, and the navigation branch's close makes no board call. */
  emu_guard_on=false;
  for(unsigned i=0;i<sizeof k/sizeof *k;i++){
   reset();emu_by=k[i].by;emu_cam_open=k[i].cam;emu_apps_open=k[i].apps;emu_closes=k[i].closes;emu_page_holds=0;emu_vm_called=false;
   unsigned st=stock_events;back_key();
   assert(emu_page_holds==0&&!emu_vm_called&&stock_events==st);finish();}
  reset();emu_by=TB_HOLD_NONE;emu_vm_called=false;st=stock_events;back_key();assert(!emu_vm_called&&stock_events==st+1);finish();
  reset();start_visible(91);emu_page_holds=0;back_key();assert(emu_page_holds==0);finish();
  emu_guard_on=true;
  printf("PASS nav_service host, board (TIO_BOARD): the back-to-board 'page closed' decision (camera, My apps, Focus, Music, navigation, none); board off: TMG22's chain\n");}
#endif

 printf("PASS nav_service host (O6: kept and visible routes end under stock Navigation, event 42 results 1 and 2; other apps, "
        "near-miss names, waiting page, no session and unarmed menu unchanged; 1000 ms gate; no page darkens a notification card; a newer START takes over an open page; no leak)\n");
 return 0;
}
