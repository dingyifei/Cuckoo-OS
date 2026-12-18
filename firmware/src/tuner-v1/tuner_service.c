/* The tuner page: its timer, its keys and its life (tuner_service.h). Found through LVGL's timer list like the other pages'
 * services, so it needs no writable global. The microphone's side is tuner_session.c, the drawing tuner_view.c. */
#include "tuner_service.h"
#include "tuner_stock.h"
#include "tuner_view.h"
#include "../common-v1/tio_text.h"
#include "../common-v1/wheel_input.h"
#include "../navigation-runtime-v1/nav_lvgl.h"
#include "../navigation-runtime-v1/menu9.h"
#include "../music-runtime-v1/music_service.h"
#include "../focus-v1/focus_service.h"
#include "../focus-v1/focus_menu.h"
#include "../app-runtime-v1/app_service.h"
#include "../camera-v1/camera_native.h"
#include "../common-v1/business_idle.h"
#include <string.h>
#define TU_MAGIC 0x54554e31u
enum {
 TU_TICK_MS=30,            /* one reading is 30 ms, so each is seen */
 TU_AWAKE_MS=30000,        /* the panel stays on this long after the last string heard; then stock's own timeout runs */
 TU_A4_MS=3000,TU_A4=440,TU_A4_MIN=430,TU_A4_MAX=450
};
typedef struct {
 uint32_t magic;void *timer,*app;
 bool up;                  /* the page is on the lens */
 bool listening;           /* the session is not over: its memory must stay */
 uint32_t token,heard,number,turned;bool a4_on;unsigned a4;
 WRInput input;TUShow show;TUSession session;
 TUPage page;
} TUControl;
extern void *stream_memalign(size_t,size_t),stream_free(void *),*stream_timer_create(void (*)(void *),uint32_t,void *),stream_timer_delete(void *),*stream_timer_next(void *);
extern void *stream_event_user(void *),*stream_add_event(void *,void (*)(void *),uint32_t,void *);
extern uint32_t stream_tick(void);
extern void *nav_monitors(void),*nav_input(void *);
extern const char *nav_top_app(void);
extern bool nav_folded(void *),focus_screen_on(void);
extern void nav_set_state(void *,unsigned),nav_screen_on(bool),nav_stop_event(void *),native_report_activity(void);
extern uint32_t nav_always_on(const char *);
extern void nav_release_always_on(const char *,uint32_t),menu_text_align(void *,int,uint32_t);
extern unsigned native_event_code(void *),native_event_key(void *);
static void tick(void *);
static void *ptr(void *p,unsigned o){return p?*(void **)((uint8_t *)p+o):NULL;}
static TNNavSlot *navslot(void *app){M8NativeTail *t=m8_tail(app);return t?t->navigation:NULL;}
static bool home(void){const char *s=nav_top_app();if(!s||strcmp(s,"com.rayneo.liteos.launcher"))return false;void *m=nav_monitors(),*i=m?nav_input(m):NULL;return i&&!nav_folded(i)&&tio_business_idle();}
static bool owns(void *app){return app&&ptr(tio_view_manager(),TIO_STOCK_MANAGER_MENU)==app&&home();}
static bool free_for_us(void *app){TNNavSlot *n=navslot(app);return n&&!tap_service_visible(app)&&!tn_slot_visible(n)&&!tm_slot_visible(n->music)&&!tf_slot_visible(n->focus)&&!m8_tail_busy(app);}
static TUControl *control(void){
 void *t=NULL;for(unsigned i=0;i<512;i++){t=stream_timer_next(t);if(!t)return NULL;
  if(*(void (**)(void *))((uint8_t *)t+TIO_STOCK_TIMER_CB)==tick){TUControl *c=ptr(t,TIO_STOCK_TIMER_USER);return c&&c->magic==TU_MAGIC&&c->timer==t?c:NULL;}}
 return NULL;
}
static void sleep_again(TUControl *c){if(c->token){nav_release_always_on("turbo_tuner_v1",c->token);c->token=0;}}
/* The page leaves the lens now; the microphone is asked back now; the timer clears up when both are done. */
static void down(TUControl *c,uint32_t now){
 if(!c->up)return;
 c->up=false;sleep_again(c);if(c->listening)tu_session_close(&c->session,TU_END_PAGE,now);
 if(c->page.root)c->page.api.visible(c->page.api.ctx,c->page.root,false);
}
static void deleted(void *e){TUControl *c=stream_event_user(e);if(c){c->page.root=NULL;c->page.open=false;down(c,stream_tick());}}
/* The page is down: the menu comes back at once; the memory goes when stock has let go of it, which can take seconds. */
static void clear(TUControl *c){
 if(c->page.root){if(!tu_page_close(&c->page))return;fm_sync(c->app);}
 if(c->listening)return;
 c->magic=0;stream_timer_delete(c->timer);stream_free(c);
}
static void tick(void *t){
 TUControl *c=ptr(t,TIO_STOCK_TIMER_USER);if(!c||c->magic!=TU_MAGIC)return;
 const uint32_t now=stream_tick();
 if(c->up&&(!owns(c->app)||!focus_screen_on()))down(c,now);
 if(c->listening){
  TUReading r;if(tu_session_reading(&c->session,&c->number,&r)&&tu_show_reading(&c->show,&r,c->a4*10,now)){tu_session_played(&c->session,now);c->heard=now;}
  if(c->show.state==TU_SHOW_TWO)c->heard=now;   /* strings without a name: somebody is tuning */
  if(tu_session_poll(&c->session,now))c->listening=false;
 }
 if(c->up&&c->session.end==TU_END_IDLE)down(c,now);
 if(!c->up){clear(c);return;}
 if((uint32_t)(now-c->heard)>=TU_AWAKE_MS)sleep_again(c);else if(!c->token)c->token=nav_always_on("turbo_tuner_v1");
 if(c->a4_on&&(uint32_t)(now-c->turned)>=TU_A4_MS)c->a4_on=false;
 TUView s;tu_show_view(&c->show,now,&s);
 const TUPicture p=tu_picture(&s,(TUEnd)c->session.end,c->a4_on?c->a4:0,tio_lang());(void)tu_page_draw(&c->page,&p);
}
bool tu_service_open(void *app){
 if(control())return false;              /* the last one still gives the microphone back */
 TNWidgets api=tn_lvgl_widgets();if(!owns(app)||!free_for_us(app)||!focus_screen_on()||!api.idle(api.ctx))return false;
 nav_set_state(tio_view_manager(),TIO_STOCK_MANAGER_MENU_OPEN);if(!owns(app))return false;
 TUControl *c=stream_memalign(64,sizeof *c);if(!c)return false;memset(c,0,sizeof *c);
 c->magic=TU_MAGIC;c->app=app;c->a4=TU_A4;
 if(!tu_page_open(&c->page,&api,ptr(app,TIO_STOCK_MENU_ROOT))){stream_free(c);return false;}
 c->timer=stream_timer_create(tick,TU_TICK_MS,c);
 if(!c->timer||!stream_add_event(c->page.root,deleted,TIO_STOCK_EVENT_DELETE,c)){if(c->timer)stream_timer_delete(c->timer);api.destroy(api.ctx,c->page.root);stream_free(c);return false;}
 for(unsigned i=TU_L_WORDS;i<=TU_L_NOTE;i++)menu_text_align(c->page.labels[i],2,0);   /* centred */
 const uint32_t now=stream_tick();tu_show_init(&c->show);c->heard=now;c->up=true;
 c->listening=tu_session_open(&c->session,&tu_stock,now);
 native_report_activity();nav_screen_on(true);tick(c->timer);return true;
}
bool tu_service_visible(void *app){TUControl *c=control();return c&&c->app==app&&(c->up||c->page.root);}
void tu_service_hidden(void *app){TUControl *c=control();if(c&&c->app==app)down(c,stream_tick());}
void tu_service_wheel(void *app,int delta){
 TUControl *c=control();if(!c||c->app!=app||!c->up)return;
 const uint32_t now=stream_tick();const int step=wr_input_wheel(&c->input,delta,now);if(!step)return;
 native_report_activity();
 if(step>0?c->a4<TU_A4_MAX:c->a4>TU_A4_MIN)c->a4+=(unsigned)step;
 c->a4_on=true;c->turned=now;
}
bool tu_service_event(void *e){
 TUControl *c=control();if(!c||!c->up||!owns(c->app)||native_event_code(e)!=TIO_STOCK_EVENT_KEY)return false;
 const unsigned key=native_event_key(e);const uint32_t now=stream_tick();
 if(key!=TIO_STOCK_KEY_BACK&&key!=TIO_STOCK_KEY_CONFIRM)return false;
 nav_stop_event(e);native_report_activity();
 if(key==TIO_STOCK_KEY_CONFIRM&&!wr_input_press(&c->input,now))return true;   /* a press while the knob turns */
 TNNavSlot *n=navslot(c->app);if(n)n->back_until=now+700;                        /* this press does not open a tile */
 down(c,now);return true;
}
