#include "../common-v1/tio_text.h"
#include "../common-v1/business_idle.h"
#include "../camera-v1/camera_native.h"
#include "../app-runtime-v1/app_service.h"
#include "nav_service.h"
#include "nav_runtime.h"
#include "nav_lvgl.h"
#include "nav_live.h"
#include "menu9.h"
#include <string.h>
#include "../focus-v1/focus_service.h"
#include "../dnd-v1/dnd_up.h"
#include "../notif-v1/notif_card_up.h"
#if TIO_MUSIC_RUNTIME
#include "../music-runtime-v1/music_service.h"
#endif
#if TIO_BOARD
#include "../board-emu-v2/board.h"   /* The board: its entry in the view manager event chain */
#endif
#define TN_MESSAGE_ID 0x544e5631u
typedef struct {
 TNRuntime runtime;TNView *view;TNNativePower power;
 TNNavSlot *slot;void *app,*timer;
 uint32_t last_check,waiting_since,last_reply,last_clock;
 bool waiting,retired,pending,sent,cap_reply;
 bool kept_closed;   /* nav(13): the wearer closed the page (the Back key, going home, Do Not Disturb) and hasn't opened it since: a resume START (TN_FLAG_RESUME) starts with it closed. Set by close_page and the Back key, cleared by every page that opens (enter). It outlives the session; it goes with the menu object, as the kept route does (the module has no RAM of its own) */
 bool by_wearer,unfold;uint8_t back;uint32_t back_at;   /* a kept route's page (come_back): the wearer closed it, so it stays closed; opening it again may light the panel; the tries left, and when one last opened it */
 uint32_t covered_at;bool covered;   /* when Do Not Disturb's overlay last closed the page (tick): turning the mode on shows the overlay and then goes home (tn_slot_hidden) */
 TNReply reply;
 int64_t eta_local;
 TNRState *stash;   /* the map's data while the page is closed and the route goes on (non-NULL exactly while runtime.hidden) */
 uint32_t asked_at,seen_at;bool asked,told,again;   /* the map without a route: when the waiting page asked the phone for it, whether it says that none came, when its page opened or was last pressed, and a press on it once its phone had gone */
} Control;
extern void *stream_memalign(size_t,size_t),stream_free(void *),*stream_timer_create(void (*)(void *),uint32_t,void *);
extern void stream_timer_delete(void *),*stream_event_user(void *),*stream_add_event(void *,void (*)(void *),uint32_t,void *);
extern uint32_t stream_tick(void);
extern void stream_timer_period(void *,uint32_t);
extern void *nav_ensure_menu(void *),nav_set_state(void *,unsigned),stock_vm_event(void *);
extern const char *nav_top_app(void);
extern void *nav_monitors(void),*nav_link(void *),*nav_input(void *);
extern bool nav_bonded(void *),nav_folded(void *),tio_business_idle(void);
extern int nav_connection(unsigned);
extern unsigned native_event_code(void *),native_event_key(void *);
extern void nav_stop_event(void *);
extern int tdp_rnlink_send(unsigned,const uint8_t *,unsigned,void *);
extern void *fm_system(void *);
extern int64_t fm_local_time(void *);
extern bool focus_screen_on(void),lock_native_locked(void);
extern void native_log(unsigned,unsigned,unsigned,unsigned,const char *,...);
static void trace(unsigned e,unsigned r){native_log(1,0,0,0,"[TurboMenu8] event=%u result=%u",e,r);}
static int64_t local_time(void){void *m=nav_monitors(),*s=m?fm_system(m):NULL;return s?fm_local_time(s):0;}
static void *ptr(void *p,unsigned off){return p?*(void **)((uint8_t *)p+off):NULL;}
static uint32_t word(void *p,unsigned off){return p?*(uint32_t *)((uint8_t *)p+off):0;}
static bool same(const char *a,const char *b){if(!a)return false;for(unsigned i=0;i<96;i++){if(a[i]!=b[i])return false;if(!b[i])return true;}return false;}
static void *manager(void){return tio_view_manager();}
static TNNavSlot *slot_of(void *app){M8NativeTail *t=m8_tail(app);return t?t->navigation:NULL;}
static bool paired(void){void *m=nav_monitors(),*l=m?nav_link(m):NULL;return l&&nav_bonded(l)&&nav_connection(TIO_STOCK_LINK_CONNECTED)!=0;}
static bool safe_home(void){
 if(!same(nav_top_app(),"com.rayneo.liteos.launcher"))return false;
 void *m=nav_monitors(),*i=m?nav_input(m):NULL;return i&&!nav_folded(i)&&tio_business_idle();
}
/* Stock Navigation on top ends the module's own navigation session (tick). The name is the one
 * remote_native.c's input_allowed admits; tests/remote_app_name_test.py checks this literal against stock's launcher
 * table too, so it must stay the one string literal in this function. Exact compare (same), no prefix match. */
static bool stock_navigation(void){return same(nav_top_app(),"com.rayneo.liteos.navigation");}
static bool owns(Control *c){return !c->retired&&c->slot&&c->app&&ptr(manager(),TIO_STOCK_MANAGER_MENU)==c->app&&word(manager(),TIO_STOCK_MANAGER_STATE)==1&&same(nav_top_app(),"com.rayneo.liteos.launcher");}
static bool taken(Control *c){return !owns(c)||!safe_home();}   /* another page, a fold or the assistant is in the way of the open page */
static bool available(void *ctx){Control *c=ctx;
#if TIO_MUSIC_RUNTIME
 if(tap_service_visible(c->app))return false;
 if(c->slot&&(tm_slot_visible(c->slot->music)||tf_slot_visible(c->slot->focus)))return false;
#endif
 return !c->retired&&paired()&&safe_home()&&c->slot&&!m8_tail_busy(c->app)&&(!c->view||c->view->open);}
static void deleted(void *e){Control *c=stream_event_user(e);if(!c||!c->view)return;
 c->view->root=c->view->icon=c->view->map=NULL;c->view->open=false;c->view->retiring=true;
 (void)tn_native_power(&c->power,TN_POWER_RELEASE,false);c->waiting=false;
 if(c->runtime.hidden)return;   /* our own close of a kept route's page: its data session goes on */
 c->runtime.active=false;c->runtime.last_sid=c->runtime.sid;
}
static bool open_page(void *ctx,const TNScene *s){
 Control *c=ctx;if(!c->slot||!safe_home())return false;
 if(s->nearby&&s->remaining_m&&!c->waiting&&!c->runtime.active)return false;   /* the phone's answer to a waiting page the wearer has closed since */
 void *vm=manager();if(!vm||ptr(vm,TIO_STOCK_MANAGER_MENU)!=c->app)return false;
 /* Use native focus/visibility transition, never just unhide a hidden root. */
 nav_set_state(vm,TIO_STOCK_MANAGER_MENU_OPEN);if(!owns(c))return false;
 if(c->view){if(!c->view->open||!c->view->api.idle(c->view->api.ctx))return false;c->waiting=false;
  /* A START that took an open page over: the old route's map goes, or the new one's first scene (its generations start again after the app
   * restarts) would be refused as old. A waiting page has none. It goes before the update (nav(11)), so the new trip's first frame doesn't
   * draw the old map, its passing names and its scale; a busy display refuses the START first, with the old map kept. */
  if(c->view->map_state.valid||c->view->map_state.pending)(void)tn_view_map(c->view,TNR_CLEAR,NULL,0,stream_tick());
  return tn_view_update(c->view,s,false);}
 TNWidgets a=tn_lvgl_widgets();if(!a.idle(a.ctx))return false;
 TNView *v=stream_memalign(64,sizeof *v);if(!v)return false;memset(v,0,sizeof *v);
 if(!tn_view_open(v,&a,ptr(c->app,TIO_STOCK_MENU_ROOT),s)){stream_free(v);return false;}
 c->view=v;c->waiting=false;
 if(!stream_add_event(v->root,deleted,TIO_STOCK_EVENT_DELETE,c)){(void)tn_view_close(v);c->view=NULL;stream_free(v);return false;}
 return true;
}
static bool enter(void *ctx,const TNScene *s){if(!open_page(ctx,s))return false;((Control *)ctx)->kept_closed=false;return true;}
static bool render(void *ctx,const TNScene *s,bool stale){Control *c=ctx;return owns(c)&&c->view&&tn_view_update(c->view,s,stale);}
/* Not dark under a notification card: nav_force_off stops at no hold, the card's own included. The page's hold is given back before this, so a card that
 * stays up is stock's to darken; tn_tick asks again at every tick, and the first one after the card turns the panel off. */
static bool power(void *ctx,enum TNPower a){Control *c=ctx;if(a==TN_POWER_SLEEP&&tio_card_on_screen())return false;return tn_native_power(&c->power,a,owns(c));}
static void leave(void *ctx){Control *c=ctx;c->waiting=false;if(c->view)(void)tn_view_close(c->view);}
static void drop_stash(Control *c){if(c&&c->stash){stream_free(c->stash);c->stash=NULL;}}
/* The runtime asks only with no route page open, and any page that opened (enter) cleared the choice. Not under stock Navigation:
 * there the route would end at once (tick); the START gets BUSY. */
static bool keep_closed(void *ctx){return ((Control *)ctx)->kept_closed&&!stock_navigation();}
/* The resumed trip is kept as after the Back key: a fresh copy for its map, closed by the wearer (come_back leaves it), no tries. The tile opens it. */
static bool start_closed(void *ctx,const TNScene *s){
 Control *c=ctx;(void)s;TNRState *map=stream_memalign(8,sizeof *map);if(!map)return false;memset(map,0,sizeof *map);
 drop_stash(c);c->stash=map;c->waiting=false;c->by_wearer=true;c->back=0;c->unfold=false;return true;
}
static TNUI api(Control *c){return (TNUI){c,available,enter,render,power,leave,keep_closed,start_closed};}
static void emit_caps(TNReply reply,bool capabilities){
 uint8_t raw[32],out[180];if(!tn_reply_encode(raw,sizeof raw,reply))return;
 if(capabilities&&reply.result==TN_OK){raw[24]=15|TN_CAP_RESUME;uint32_t crc=tn_crc(raw,28);for(unsigned i=0;i<4;i++)raw[28+i]=(uint8_t)(crc>>(8*i));}
 static const char prefix[]="{\"cmd\":\"turbo_nav_v1\",\"payload\":{\"value\":0,\"mode\":0,\"data\":\"",suffix[]="\"}}",hex[]="0123456789abcdef";
 enum{len=sizeof prefix-1+64+sizeof suffix-1};_Static_assert(len<128,"PB length width");
 const uint8_t head[]={8,1,16,6,26,len};memcpy(out,head,sizeof head);memcpy(out+sizeof head,prefix,sizeof prefix-1);
 unsigned pos=sizeof head+sizeof prefix-1;for(unsigned i=0;i<32;i++){out[pos++]=hex[raw[i]>>4];out[pos++]=hex[raw[i]&15];}
 memcpy(out+pos,suffix,sizeof suffix-1);(void)tdp_rnlink_send(TIO_STOCK_RNLINK_BUSINESS,out,pos+sizeof suffix-1,NULL);
}
static void emit(TNReply reply){emit_caps(reply,false);}
static void flush(Control *c){uint32_t now=stream_tick();if(!c->pending||(c->sent&&(uint32_t)(now-c->last_reply)<100))return;
 c->pending=false;c->sent=true;c->last_reply=now;emit_caps(c->reply,c->cap_reply);
}
/* Ends everything: the session (if any), the power hold, the page. Used when the owner goes away or nothing can be kept. */
static void retire(Control *c){if(!c)return;TNUI u=api(c);tn_local_exit(&c->runtime,&u);c->waiting=false;(void)tn_native_power(&c->power,TN_POWER_RELEASE,false);if(c->view)(void)tn_view_close(c->view);drop_stash(c);}
static bool folded(void){void *m=nav_monitors(),*i=m?nav_input(m):NULL;return i&&nav_folded(i);}
#define COME_BACK_TRIES 3u
/* Another app, a fold or the assistant is there now, and will pass: never out of tries for that. */
static void one_more(Control *c){if(!c->back&&!safe_home())c->back=1;}
/* The page closes (long press, the launcher hiding, the page lost to another owner). A live phone route is not ended with it: its data goes
 * on hidden, the power hold is released as always, and no widget, display wake or timer is added. If the map's data cannot be kept (no memory) or
 * there is no live route, it ends exactly as before. A page the wearer closed (the Back key) stays closed; any other comes back (come_back). */
static void close_page(Control *c,bool wearer){
 if(!c)return;if(wearer&&c->view&&c->view->open)c->kept_closed=true;   /* nav(13): also with no route, but not when the launcher hides again with no page up */
 if(c->runtime.hidden)return;   /* already closed: a hidden route is not touched when the launcher hides again */
 if(c->runtime.active&&!c->runtime.hidden&&c->runtime.connected&&!c->runtime.stale&&c->view&&c->view->open){
  TNRState *map=stream_memalign(8,sizeof *map);
  if(map&&tn_view_map_save(c->view,map)){
   TNUI u=api(c);
   if(tn_detach(&c->runtime,&u)){drop_stash(c);c->stash=map;c->waiting=false;(void)tn_native_power(&c->power,TN_POWER_RELEASE,false);
    if(!c->back_at||(uint32_t)(stream_tick()-c->back_at)>=10000)c->back=COME_BACK_TRIES;   /* closed again within 10 s of coming back: the same tries go on */
    c->by_wearer=wearer;c->unfold=folded();one_more(c);return;}
  }
  if(map)stream_free(map);
 }
 retire(c);
}
/* The map without a route (a scene with nearby 1). It is there because the wearer opened it, so only the wearer opens it again: with its page closed, by
 * the Back key, after two minutes, by going home, for another app or for the lock, the kept session just waits for the tile. It ends as a kept route
 * does: under stock Navigation, with the phone's link, or on the phone's silence (tn_tick). */
static bool nearby_kept(const Control *c){return c->runtime.active&&c->runtime.hidden&&c->runtime.scene.nearby;}
static void nearby_kept_check(Control *c){if(stock_navigation()){retire(c);trace(42,1);}else if(!paired()){TNUI u=api(c);tn_disconnect(&c->runtime,&u);}}
/* Every tick. The waiting page asks the phone for the map once when the tile opened it, and once for each press on it (both hold the panel; its minute
 * without a press does not). The question is a reply to no packet: session and sequence 0, which a phone that doesn't know it drops. And the open page
 * closes two minutes after it opened or was last pressed, as a route's page closes: the session stays for the tile. */
/* Five seconds without the phone's map, or without a phone: what is missing, and what helps. */
static void no_position(Control *c,uint32_t now){
 if(!c->waiting){c->told=false;return;}if(c->told||(uint32_t)(now-c->waiting_since)<5000)return;
 TNScene s;memset(&s,0,sizeof s);s.nearby=1;const char *what=tio_text(TT_NAV_NO_POSITION,tio_lang()),*how=tio_text(TT_NAV_OPEN_PHONE,tio_lang());
 memcpy(s.road,what,strlen(what));memcpy(s.turn,how,strlen(how));   /* both fit in both languages: tests/tio_text_test.c */
 c->told=render(c,&s,false);   /* a busy renderer: the next tick */
}
/* What the waiting page says until the phone's map comes (tn_slot_open fills its own the same way). */
static TNScene waiting_scene(void){
 TNScene s;memset(&s,0,sizeof s);const char *label=tio_text(TT_NAV_START,tio_lang());size_t n=strlen(label);if(n>TN_TURN_MAX)n=TN_TURN_MAX;memcpy(s.turn,label,n);return s;
}
/* Pressed while the open map says its data is old: the phone's session is over or lost, and nothing starts it but the wearer. With the phone there again the
 * session ends here, and the same page, still lit, becomes the waiting page, which asks for the map. A busy renderer, or no phone yet: the next tick. */
static void nearby_again(Control *c,uint32_t now){
 TNRuntime *r=&c->runtime;if(!r->active||r->hidden||!r->scene.nearby||(r->connected&&!r->stale)){c->again=false;return;}
 TNWidgets a=tn_lvgl_widgets();if(!c->again||!c->power.token||!paired()||!owns(c)||!a.idle(a.ctx))return;
 TNScene s=waiting_scene();r->active=r->connected=r->held=r->awake=r->stale=false;r->last_sid=r->sid;
 (void)tn_view_map(c->view,TNR_CLEAR,NULL,0,now);(void)tn_view_clock(c->view,0,0,false);(void)render(c,&s,false);
 c->again=c->asked=false;c->waiting=true;c->waiting_since=now;
}
static void nearby_tick(Control *c,uint32_t now){
 nearby_again(c,now);no_position(c,now);
 if(!c->waiting)c->asked=false;
 else if(c->power.token&&(!c->asked||c->asked_at!=c->waiting_since)&&paired()){c->asked=true;c->asked_at=c->waiting_since;emit((TNReply){.result=TN_OK,.awake=true});}
 const TNRuntime *r=&c->runtime;
 if(!r->active||r->hidden||!r->scene.nearby){c->seen_at=now;return;}
 if(r->button_valid&&(int32_t)(r->last_button-c->seen_at)>0)c->seen_at=r->last_button;
 if((uint32_t)(now-c->seen_at)>=TN_NEARBY_MS)tn_slot_hidden(c->slot);
}
/* Frees a closed page's widgets once the renderer is idle; a busy renderer is retried on the next tick. */
static void reap(Control *c){
 if(c->view&&!c->view->open){TNWidgets a=tn_lvgl_widgets();if(a.idle(a.ctx)&&tn_view_close(c->view)){TNView *v=c->view;c->view=NULL;stream_free(v);}}
}
/* Opening Navigation again with a route kept in the background: the page returns from the kept scene and the map from the kept data, with no new handshake. */
static bool resume(Control *c){
 reap(c);if(c->view)return false;   /* the last page is still being removed: try again */
 TNUI u=api(c);bool ok=tn_attach(&c->runtime,&u,stream_tick());
 if(ok&&c->stash&&c->view&&c->view->open)(void)tn_view_map_restore(c->view,c->stash);
 if(!c->runtime.hidden)drop_stash(c);
 return ok;
}
/* Once a second while a route is kept without its page: after a call, an assistant answer, another app or folding, the page opens again by itself.
 * It waits for what a phone START waits for (available: the launcher on top, unfolded, the assistant idle, none of our pages up), for the PIN, for
 * Do Not Disturb's overlay to go (it takes every key, and the page's hold would keep the panel lit under it), and for a lit panel. It lights the panel itself only after an unfold, never one that went dark for another reason. A try that fails may leave the app
 * list up, and something may close the page at once for no reason seen here, so there are three; waiting is no try. After an interruption that is
 * seen there is always one more (one_more). The last one waits until 10 s after the page last came back, so it can't flash on and off all trip. */
static void come_back(Control *c){
 if(c->by_wearer)return;one_more(c);
 if(folded())c->unfold=true;else if(focus_screen_on())c->unfold=false;
 if(!c->back||(c->back==1&&c->back_at&&(uint32_t)(stream_tick()-c->back_at)<10000))return;
 if(c->view||!available(c)||lock_native_locked()||dnd_overlay_up()||!(c->unfold||focus_screen_on()))return;
 TNWidgets a=tn_lvgl_widgets();if(!a.idle(a.ctx))return;
 c->back--;if(resume(c))c->back_at=stream_tick();
}
static void tick(void *timer){
 Control *c=*(Control **)((uint8_t *)timer+TIO_STOCK_TIMER_USER);if(!c)return;TNUI u=api(c);uint32_t now=stream_tick();
 if((c->runtime.active||c->waiting)&&(uint32_t)(now-c->last_check)>=1000){c->last_check=now;
  if(nearby_kept(c))nearby_kept_check(c);
  else
  /* A kept or visible route ends (retire: route, hold, page, map copy) when stock Navigation is the
   * top page at this check; trace event 42, result 1 for a kept route, 2 for a visible one. The phone learns of it from
   * the existing NO_SESSION reply to its next packet. Limits: the end comes at the next one-second check, so a look at
   * stock Navigation shorter than about a second can be missed; a route started from the launcher while stock Navigation
   * is not the top page (still running behind it, say) is not ended; other stock apps on top do not end a kept route.
   * While a route is active this reads the top page once a second. A waiting page keeps the path below. */
  if(c->runtime.active&&stock_navigation()){bool kept=c->runtime.hidden;retire(c);trace(42,kept?1:2);}
  else if(c->runtime.hidden){if(!paired())tn_disconnect(&c->runtime,&u);else come_back(c);}   /* a background route has no page to own; it ends with its phone link */
  else if(taken(c))close_page(c,false);
  /* Do Not Disturb's overlay covers the page and takes its keys, and the page's hold would keep the panel lit under it (stock leaves the launcher on top). The
   * route goes on without its page, which comes back once the overlay is gone (come_back). */
  else if(dnd_overlay_up()){close_page(c,false);c->covered=true;c->covered_at=now;}
  else if(!paired())tn_disconnect(&c->runtime,&u);
 }
 if(c->runtime.active)tn_tick(&c->runtime,&u,now);
 if(!c->runtime.hidden)drop_stash(c);
 /* Text-only clock repaint: never sends packets, wakes the panel, refreshes
  * last_update, or redraws the icon/map buffers. Busy renderer is retried. */
 if(c->runtime.active&&c->view&&owns(c)&&(uint32_t)(now-c->last_clock)>=1000&&focus_screen_on())
  if(tn_view_clock(c->view,local_time(),c->eta_local,c->runtime.stale||!c->runtime.connected))c->last_clock=now;
 if(c->runtime.active&&c->view&&owns(c)&&focus_screen_on())(void)tn_view_map_tick(c->view,now);
 stream_timer_period(timer,c->runtime.active&&c->view&&owns(c)&&focus_screen_on()?33:250);
 nearby_tick(c,now);
 if(c->waiting&&(uint32_t)(now-c->waiting_since)>=60000){(void)power(c,TN_POWER_RELEASE);if(!tio_card_on_screen()){(void)power(c,TN_POWER_SLEEP);c->waiting_since=now;}}   /* under a card: the next tick */
 flush(c);
 reap(c);
 if(c->retired&&!c->view&&!c->pending){stream_timer_delete(timer);drop_stash(c);stream_free(c);}
}
static Control *control(TNNavSlot *s){
 if(!s||!s->app)return NULL;if(s->control)return s->control;
 Control *c=stream_memalign(8,sizeof *c);if(!c)return NULL;memset(c,0,sizeof *c);c->slot=s;c->app=s->app;
 c->timer=stream_timer_create(tick,100,c);if(!c->timer){stream_free(c);return NULL;}s->control=c;return c;
}
TNNavSlot *tn_slot_create(void *app){TNNavSlot *s=stream_memalign(8,sizeof *s);if(s){memset(s,0,sizeof *s);s->app=app;}return s;}
/* The menu is hidden and the launcher shows its board (stock writes the state first; another app coming leaves it at the list), with the panel lit and
 * nothing in the way: the wearer went home (the double press set to Home) or turned Do Not Disturb on, which goes home too and then takes the Back key.
 * That closes the page as the Back key does. Not just after it came back: the app that ended then may still be sending the launcher home. */
static bool went_home(Control *c){return word(manager(),TIO_STOCK_MANAGER_STATE)==0&&safe_home()&&focus_screen_on()&&!(c->back_at&&(uint32_t)(stream_tick()-c->back_at)<2000);}
/* When the one-second check ran between the overlay and the way home, the overlay has closed the page already: it is the wearer's close all the same. */
void tn_slot_hidden(TNNavSlot *s){Control *c=s?s->control:NULL;if(!c)return;const bool home=went_home(c);close_page(c,home);
 if(home&&c->covered&&(uint32_t)(stream_tick()-c->covered_at)<1000)c->kept_closed=c->by_wearer=true;
}
void tn_slot_destroy(TNNavSlot *s){if(!s)return;Control *c=s->control;if(c){retire(c);c->retired=true;c->slot=NULL;c->app=NULL;}stream_free(s);}
bool tn_slot_visible(TNNavSlot *s){Control *c=s?s->control:NULL;return c&&c->view;}
/* Tile state and the menu's navigation title (nav_live.h): read only, plain state, valid with the page closed. */
void tn_slot_live(TNNavSlot *s,TSLive *out){Control *c=s?s->control:NULL;if(!c||!out)return;tn_live_fill(&c->runtime,stream_tick(),out);}
bool tn_slot_open(TNNavSlot *s){Control *c=control(s);if(!c||!safe_home())return false;
 if(c->runtime.active){c->back_at=0;return c->runtime.hidden&&resume(c);}   /* a route kept in the background reopens its page, with all its tries again; a visible session has nothing to open */
 TNScene empty;memset(&empty,0,sizeof empty);{const char *label=tio_text(TT_NAV_START,tio_lang());size_t n=strlen(label);if(n>TN_TURN_MAX)n=TN_TURN_MAX;memcpy(empty.turn,label,n);empty.turn[n]=0;};
 if(!enter(c,&empty))return false;c->waiting=true;c->waiting_since=stream_tick();
 if(!power(c,TN_POWER_WAKE_HOLD)){retire(c);return false;}return true;
}
static uint32_t u32(const uint8_t *p){return p[0]|((uint32_t)p[1]<<8)|((uint32_t)p[2]<<16)|((uint32_t)p[3]<<24);}
static bool envelope(const uint8_t *p,size_t n){return p&&n>=32&&n<=TN_PACKET_MAX&&!memcmp(p,"TNV1",4)&&p[4]==1&&p[5]>=TN_START&&p[5]<=TNR_PASSING&&tn_flags_ok(p)&&u32(p+16)==n-32&&!u32(p+24)&&!u32(p+28)&&u32(p+8)&&u32(p+12);}
TIOImageResult tn_file_receive(const TIONativeFile *f,TIOCopyEnqueue enqueue){
 static const char name[]="turbo-navigation.tnv";if(!f||memcmp(f->filename,name,sizeof name))return TIO_FOREIGN;
 if(f->complete!=1||f->declared!=f->received||!envelope(f->data,f->received))return TIO_BAD_SIZE;
 if(!enqueue)return TIO_UI_FAILED;TIONativeMessage m={.id=TN_MESSAGE_ID,.data=f->data,.bytes=f->received,.release=NULL};return enqueue(TIO_STOCK_QUEUE_LAUNCHER,&m)==0?TIO_OK:TIO_BUSY;
}
bool tn_message_is_ours(const TIONativeMessage *m){return m&&m->id==TN_MESSAGE_ID;}
/* A map message goes to the open page, or, with the page closed and the route kept, into the kept copy (data only, no drawing). */
static bool map_apply(Control *c,unsigned op,const uint8_t *body,size_t n){
 if(c->runtime.hidden){if(!c->stash)return false;c->stash->smooth=true;return tnr_receive(c->stash,op,body,n,stream_tick());}
 return tn_view_map(c->view,op,body,n,stream_tick());
}
void tn_message_dispatch(const TIONativeMessage *m){
 if(!tn_message_is_ours(m)||m->release||m->reserved||m->context||!envelope(m->data,m->bytes)||!paired())return;
 void *vm=manager();if(!vm)return;void *app=ptr(vm,TIO_STOCK_MANAGER_MENU);
 if(!app&&safe_home())app=nav_ensure_menu(vm);
 Control *c=control(slot_of(app));if(!c){emit((TNReply){.result=TN_BUSY,.sid=u32(m->data+8),.sequence=u32(m->data+12)});return;}
 flush(c);if(c->pending)return;
 if(c->runtime.active&&!c->runtime.stale&&!stock_navigation()&&taken(c))close_page(c,false);   /* as the next one-second check would: the kept route takes this file; "no session" would make the phone give it up for the trip. A page marked old can't be kept: its UPDATE revives it first, then the check keeps it */
 TNUI u=api(c);uint32_t previous=c->runtime.sequence,previous_sid=c->runtime.sid;
 const uint8_t *raw=m->data;uint32_t sid=u32(raw+8),seq=u32(raw+12),digest=u32(raw+20);
 if(raw[5]>=TNR_SCENE){
  enum TNResult result=TN_OK;
  if(!tn_packet_valid(raw,m->bytes))result=TN_BAD_PACKET;
  else if(!c->runtime.active||sid!=c->runtime.sid||(!c->runtime.hidden&&(!owns(c)||!safe_home()||!c->view)))result=TN_NO_SESSION;
  else if(seq==c->runtime.sequence&&digest==c->runtime.digest)result=(enum TNResult)c->runtime.last_result;
  else if(seq<=c->runtime.sequence)result=TN_STALE;
  else if(!map_apply(c,raw[5],raw+32,m->bytes-32))result=TN_BAD_PACKET;
  else {c->runtime.sequence=seq;c->runtime.digest=digest;c->runtime.last_result=TN_OK;c->runtime.last_link=stream_tick();}
  c->reply=(TNReply){result,sid,seq,c->runtime.active,c->runtime.awake,c->runtime.stale,c->runtime.scene.mode};
 }else c->reply=tn_receive(&c->runtime,&u,m->data,m->bytes,stream_tick(),true);
 const uint8_t *packet=m->data;
 if(c->reply.result==TN_OK&&(c->runtime.sid!=previous_sid||c->runtime.sequence!=previous)&&(packet[5]==TN_START||packet[5]==TN_UPDATE)){
  int64_t local=local_time();c->eta_local=local>=946684800&&local<=4102444800LL?local+c->runtime.scene.remaining_s:0;
 }
 c->cap_reply=raw[5]==TN_QUERY;c->pending=true;flush(c);
}
void m8_hook_vm_event(void *event){
#if TIO_MUSIC_RUNTIME
 if(tu_service_event(event))return;   /* the board never opens the tuner, so it keeps no hold of it */
#if TIO_BOARD
 /* Only while the board is on this boot (tb_guard_on: the guard's one decision, made at the first
  * BoardView construction; false before it and on a tripped boot). Otherwise the chain below, without the board. */
 if(tb_guard_on()){
  /* The board: the same handler chain, noting which handler consumed the key and, for the camera and My apps,
   * whether their page was up (and not closing) before and after it; tb_page_hold returns to the board only for a hold
   * that closed a page the board opened (tb_hold_closed). */
  void *menu=ptr(manager(),TIO_STOCK_MANAGER_MENU);
  bool cam=tc_native_visible(menu),apps=tap_service_page_open(menu);
  unsigned by=tc_native_event(event)?TB_HOLD_CAMERA:tap_service_event(event)?TB_HOLD_APPS:tf_handle_event(event)?TB_HOLD_FOCUS:
              tm_handle_event(event)?TB_HOLD_MUSIC:TB_HOLD_NONE;
  if(by!=TB_HOLD_NONE){
   bool after=by==TB_HOLD_CAMERA?tc_native_visible(menu):by==TB_HOLD_APPS?tap_service_page_open(menu):false;
   tb_page_hold(event,tb_hold_closed(by,by==TB_HOLD_CAMERA?cam:apps,after));
   return;
  }
 }else
#endif
 if(tc_native_event(event)||tap_service_event(event)||tf_handle_event(event)||tm_handle_event(event))return;
#endif
#if TIO_BOARD
 /* Board (board-emu-v2): after the module pages, which keep their keys; it takes the board's keys here only when
  * built with TB_KEYS_IN_VM_CHAIN or TB_CLICK_IN_VM_CHAIN (the click fallback), otherwise it
  * returns false and they reach the board key hook and the board's setState hook. */
 if(tb_guard_on()&&tb_vm_event(event))return;   /* only while the board is on */
#endif
 void *vm=stream_event_user(event),*app=ptr(vm,TIO_STOCK_MANAGER_MENU);TNNavSlot *s=slot_of(app);Control *c=s?s->control:NULL;
 if(c&&c->view&&owns(c)&&native_event_code(event)==TIO_STOCK_EVENT_KEY){
  unsigned key=native_event_key(event);
  if(key==TIO_STOCK_KEY_BACK){close_page(c,true);c->by_wearer=c->kept_closed=true;nav_stop_event(event);   /* also while the page is still closing for something else */
#if TIO_BOARD
   if(tb_guard_on())tb_page_hold(event,tb_hold_closed(TB_HOLD_NAV,true,false));   /* close_page always closes it; board on only */
#endif
   return;}
  if(key==TIO_STOCK_KEY_CONFIRM){TNUI u=api(c);if(c->runtime.active){(void)tn_button_wake(&c->runtime,&u,stream_tick());c->again=true;}
   else if(c->waiting){c->waiting_since=stream_tick();(void)power(c,TN_POWER_WAKE_HOLD);}nav_stop_event(event);return;}
 }
 stock_vm_event(event);
}
#if TIO_BOARD
/* The board (board-emu-v2 board.h): open a TurboIO page from the board, the way phone messages reach these
 * pages: the menu object is made first when the view manager has none, then the page's own open function with its slot from
 * the menu tail. Each open function switches the view manager to the app-list state itself and returns false when it
 * cannot open (not at home, folded, busy, Navigate with no phone). */
bool tn_board_open(void *vm,unsigned which){
 if(!vm)return false;
 void *app=ptr(vm,TIO_STOCK_MANAGER_MENU);
 if(!app&&safe_home())app=nav_ensure_menu(vm);   /* as the phone path does: the menu is made only at home */
 TNNavSlot *s=slot_of(app);
 if(!s)return false;
 switch(which){
  case TB_APP_NAVIGATE: return tn_slot_open(s);
  case TB_APP_CAMERA: return tc_slot_open(s->camera);
  case TB_APP_MYAPPS: return tap_service_open(app);
#if TIO_MUSIC_RUNTIME
  case TB_APP_MUSIC: return tm_slot_open(s->music);
#if TD_DIAGNOSTICS_RUNTIME
  case TB_APP_FOCUS: return tf_slot_open(s->focus);
#endif
#endif
  default: return false;
 }
}
#endif
