/* The tuner page's life (tuner_service.c) with its real drawing, page logic, session and detector, and the two hooks' answers
 * (tuner_stock.c), against a model of LVGL, the launcher and stock's algo record session. tests/tuner_service_host_test.py
 * adapts the 32-bit reads for the host. The address sanitizer watches the memory that stock still holds after the page. */
#include "navigation-runtime-v1/menu9.h"
#include "navigation-runtime-v1/nav_service.h"
#include "tuner-v1/tuner_service.h"
#include "tuner-v1/tuner_stock.h"
#include "tuner-v1/tuner_view.h"
#include "common-v1/knob_detent.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
_Alignas(16) static uint8_t menu[TIO_TAIL_END],manager[256];void *volatile tio_view_manager_global;static int menu_root;static TNNavSlot slot;
static uint32_t now=1000;static bool folded,screen=true,business=true,idle_now=true,other_page;static const char *top;
static unsigned syncs,hold,holds,lang;static int frees_wanted;
/* ---- memory, timer, stock's small natives ---- */
static void *block;
void *stream_memalign(size_t a,size_t n){if(frees_wanted<0)return NULL;assert(!block&&!posix_memalign(&block,a,n));return block;}
void stream_free(void *p){assert(p==block);free(p);block=NULL;}
static struct {void (*cb)(void *);void *user;} timer;static int other_timer;
void *stream_timer_create(void (*cb)(void *),uint32_t ms,void *user){assert(ms==30&&!timer.cb);timer.cb=cb;timer.user=user;return &timer;}
void stream_timer_delete(void *t){assert(t==&timer);timer.cb=NULL;}
void *stream_timer_next(void *t){return !t?(void *)&other_timer:t==&other_timer&&timer.cb?(void *)&timer:NULL;}
void (*host_timer_cb(void *t))(void *){return t==&timer?timer.cb:NULL;}
void *host_timer_user(void *t){return t==&timer?timer.user:NULL;}
static void (*on_delete)(void *);static void *delete_user;
void *stream_add_event(void *o,void (*cb)(void *),uint32_t code,void *user){assert(o&&code==TIO_STOCK_EVENT_DELETE);on_delete=cb;delete_user=user;return o;}
void *stream_event_user(void *e){(void)e;return delete_user;}
uint32_t stream_tick(void){return now;}
void *nav_monitors(void){return manager;}void *nav_input(void *m){return m;}bool nav_folded(void *i){(void)i;return folded;}
const char *nav_top_app(void){return top;}bool focus_screen_on(void){return screen;}bool tio_business_idle(void){return business;}
void nav_set_state(void *m,unsigned s){assert(m==manager&&s==TIO_STOCK_MANAGER_MENU_OPEN);}
void nav_screen_on(bool on){assert(on);}void native_report_activity(void){}
uint32_t nav_always_on(const char *n){assert(!strcmp(n,"turbo_tuner_v1")&&!hold);holds++;return hold=77;}
void nav_release_always_on(const char *n,uint32_t t){assert(!strcmp(n,"turbo_tuner_v1")&&t==hold);hold=0;}
void menu_text_align(void *o,int a,uint32_t s){assert(o&&a==2&&!s);}
unsigned tio_lang(void){return lang;}unsigned tio_knob_detent(void){return 400;}
bool tap_service_visible(void *a){assert(a==menu);return other_page;}bool tn_slot_visible(TNNavSlot *s){return s!=&slot;}
bool tm_slot_visible(void *s){return s!=NULL;}bool tf_slot_visible(void *s){return s!=NULL;}
void fm_sync(void *a){assert(a==menu);syncs++;}
typedef struct {unsigned code,key;bool stopped;} Event;
unsigned native_event_code(void *e){return ((Event *)e)->code;}unsigned native_event_key(void *e){return ((Event *)e)->key;}void nav_stop_event(void *e){((Event *)e)->stopped=true;}
/* ---- widgets ---- */
typedef struct {int kind;const char *text;bool shown;} Obj;static Obj obj[16];static int made,live;
static bool w_idle(void *c){(void)c;return idle_now;}
static void *mk(int k){assert(made<16);obj[made]=(Obj){k,NULL,true};return &obj[made++];}
static void *w_root(void *c,void *p){(void)c;assert(p==&menu_root);live++;made=0;return mk(0);}
static void *w_canvas(void *c,void *p){(void)c;(void)p;return mk(1);}static void *w_label(void *c,void *p,unsigned f){(void)c;(void)p;(void)f;return mk(2);}
static void w_place(void *c,void *o,int x,int y,int w,int h){(void)c;(void)o;(void)x;(void)y;(void)w;(void)h;}
static void w_buffer(void *c,void *o,const uint8_t *d,unsigned w,unsigned h){(void)c;(void)o;(void)d;(void)w;(void)h;}
static void w_text(void *c,void *o,const char *s){(void)c;((Obj *)o)->text=s;}static void w_visible(void *c,void *o,bool v){(void)c;((Obj *)o)->shown=v;}
static void w_destroy(void *c,void *o){(void)c;assert(o==&obj[0]);live--;if(on_delete){void (*f)(void *)=on_delete;on_delete=NULL;f(NULL);}}
TNWidgets tn_lvgl_widgets(void){return (TNWidgets){.idle=w_idle,.root=w_root,.canvas=w_canvas,.label=w_label,.place=w_place,.buffer=w_buffer,.text_static=w_text,.visible=w_visible,.destroy=w_destroy};}
static const char *label(int n){for(int i=0;i<made;i++)if(obj[i].kind==2&&!n--)return obj[i].shown?obj[i].text:"";return "";}
/* ---- stock's algo record session: one at a time, its focus thread runs when the test says so ---- */
static struct {bool active,closing,reading,mic,busy;TUEventFn event;TUSoundFn sound;void *ctx;unsigned opens,closes;} k={.mic=true};
int stock_algo_open(unsigned mode,TUEventFn e,TUSoundFn s,void *ctx){k.opens++;if(mode>8||mode==7)return -22;if(k.active)return -16;k.active=true;k.closing=false;k.event=e;k.sound=s;k.ctx=ctx;return 0;}
int stock_algo_close(void){k.closes++;k.closing=true;return 0;}
int stock_mic_on(void){return k.mic;}
bool stock_algo_stopped(void){return k.closing;}
void *host_event(void){return (void *)k.event;}void *host_ctx(void){return k.ctx;}
static void last(int why){TUEventFn e=k.event;void *c=k.ctx;k.reading=k.active=k.closing=false;k.event=NULL;k.ctx=NULL;e(c,why,0);}
static void focus(void){   /* stock's focus thread catches up */
 if(!k.active)return;
 if(k.closing)last(TU_EV_CLOSED);else if(k.busy)last(TU_EV_REFUSED);else if(!k.reading){k.reading=true;k.event(k.ctx,TU_EV_STARTED,0);}
}
static uint32_t phase,phase2;static double hertz,hertz2;static unsigned reads;
int stock_capture_read(void *rec,void *to,size_t n){assert(rec==&k&&n==480);if(!reads--){k.closing=true;reads=0;}int16_t *b=to;for(unsigned i=0;i<240;i++){phase+=(uint32_t)(hertz*4294967296.0/TU_RATE);b[i]=(int16_t)(3000*sin(phase*6.283185307179586/4294967296.0));}return (int)n;}
/* ---- driving it ---- */
static void tick(void){now+=30;if(timer.cb){if(k.reading){int16_t b[240];for(int j=0;j<2;j++){for(unsigned i=0;i<240;i++){phase+=(uint32_t)(hertz*4294967296.0/TU_RATE);b[i]=hertz>0?(int16_t)(3000*sin(phase*6.283185307179586/4294967296.0)):0;if(hertz2>0){phase2+=(uint32_t)(hertz2*4294967296.0/TU_RATE);b[i]+=(int16_t)(3000*sin(phase2*6.283185307179586/4294967296.0));}}k.sound(k.ctx,b,sizeof b);}}timer.cb(&timer);}}
static void run(unsigned ms){for(unsigned t=0;t<ms;t+=30)tick();}
static void put(uint8_t *at,void *p){memcpy(at,&p,sizeof p);}
static void fresh(void){
 memset(menu,0,sizeof menu);memset(manager,0,sizeof manager);put(menu+TIO_STOCK_MENU_ROOT,&menu_root);m8_tail_arm(menu);m8_tail(menu)->navigation=&slot;slot=(TNNavSlot){0};
 tio_view_manager_global=manager;put(manager+TIO_STOCK_MANAGER_MENU,menu);top="com.rayneo.liteos.launcher";
 folded=other_page=false;screen=business=idle_now=true;hertz=hertz2=0;k=(typeof(k)){.mic=true};syncs=0;
}
static void listening(void){assert(tu_service_open(menu)&&tu_service_visible(menu)&&live==1&&hold);focus();run(60);assert(k.reading&&!strcmp(label(0),"Play a string")&&m8_tail_busy(menu));}   /* busy: no other page opens over it */
static void over(void){focus();run(60);assert(!timer.cb&&!block&&!live&&!hold&&!tu_service_visible(menu)&&(!m8_tail(menu)||!m8_tail_busy(menu))&&!k.active);}
static Event key(unsigned code){Event e={TIO_STOCK_EVENT_KEY,code,false};return e;}
static void foreign_event(void *c,int e,int r){(void)c;(void)e;(void)r;}static void foreign_sound(void *c,const void *b,size_t n){(void)c;(void)b;(void)n;}
int main(void){
 /* a string is played: the note on the lens; the panel stays on; a press closes, opens nothing else, and the menu is back
  * before stock has let go of the memory */
 fresh();listening();hertz=110;run(300);assert(!strcmp(label(0),"In tune")&&!strcmp(label(1),"A")&&!strcmp(label(2),"2"));
 {Event e=key(0x41);assert(!tu_service_event(&e)&&!e.stopped);}
 {Event e=key(TIO_STOCK_KEY_CONFIRM);assert(tu_service_event(&e)&&e.stopped&&tf_back_blocked(&slot,now)&&!hold&&!obj[0].shown);}
 hertz=0;tick();assert(!live&&syncs==1&&!tu_service_visible(menu)&&block&&timer.cb);
 run(400);assert(block&&!tu_service_open(menu)&&k.opens==1);   /* stock still has it: not a second one, nothing freed */
 over();assert(syncs==1);
 /* back does the same; another page or a renderer at work keeps it shut */
 listening();{Event e=key(TIO_STOCK_KEY_BACK);assert(tu_service_event(&e));}over();
 other_page=true;assert(!tu_service_open(menu));other_page=false;idle_now=false;assert(!tu_service_open(menu));idle_now=true;business=false;assert(!tu_service_open(menu));business=true;
 frees_wanted=-1;assert(!tu_service_open(menu)&&!live&&!timer.cb);frees_wanted=0;
 /* every way the page can go: fold, screen off, another app, the menu hidden, the menu destroyed */
 for(int i=0;i<5;i++){
  fresh();listening();
  if(i==0)folded=true;
  if(i==1)screen=false;
  if(i==2)top="com.rayneo.liteos.navigation";
  if(i==3)tu_service_hidden(menu);
  if(i==4){tu_service_hidden(menu);memset(menu,0xdd,sizeof menu);w_destroy(NULL,&obj[0]);}
  tick();assert(!hold&&!live&&k.closes==1&&syncs==(i!=4));over();
 }
 /* the microphone is off, at the start and later; in use; taken away: the sentence stays until a press */
 fresh();k.mic=false;assert(tu_service_open(menu));run(90);assert(!k.opens&&!strcmp(label(0),"The microphone is switched off")&&!*label(1));
 {Event e=key(TIO_STOCK_KEY_CONFIRM);assert(tu_service_event(&e));}over();
 fresh();listening();k.mic=false;run(60);focus();run(60);assert(!strcmp(label(0),"The microphone is switched off")&&!k.active);tu_service_hidden(menu);over();
 fresh();k.busy=true;assert(tu_service_open(menu));focus();run(60);assert(!strcmp(label(0),"The microphone is in use"));tu_service_hidden(menu);over();
 fresh();lang=1;assert(tu_service_open(menu));focus();last(TU_EV_TAKEN);run(60);assert(!strcmp(label(0),"麦克风正在使用"));tu_service_hidden(menu);over();lang=0;
 /* the panel: held while a string sounds and 30 s after, then stock's own timeout runs; a new note holds it again */
 fresh();listening();run(29000);assert(hold);run(1500);assert(!hold&&tu_service_visible(menu));hertz=110;run(300);assert(hold);
 hertz=0;run(181000);focus();run(60);assert(!timer.cb&&!block&&!hold);   /* three minutes without a note: it ends by itself */
 /* two strings, D and G, for longer than 30 s: no note has a name, but somebody is tuning, so the panel stays on; when they
  * stop it is let go as after a note. Three minutes without a name end the page here too */
 fresh();listening();hertz=146.83;hertz2=196;run(600);for(int i=0;i<1400;i++){tick();assert(!strcmp(label(0),"Mute the other strings")&&hold);}
 hertz=hertz2=0;run(29000);assert(hold);run(4000);assert(!hold&&tu_service_visible(menu));tu_service_hidden(menu);over();
 fresh();listening();hertz=146.83;hertz2=196;run(179000);assert(hold&&tu_service_visible(menu));run(1500);focus();run(60);assert(!timer.cb&&!block&&!hold);
 /* the knob: A4 for three seconds, from 430 to 450, and the note is judged by it */
 fresh();listening();tu_service_wheel(menu,400);tick();assert(!strcmp(label(0),"A4 = 441 Hz"));run(3060);assert(!strcmp(label(0),"Play a string"));
 for(int i=0;i<30;i++){tu_service_wheel(menu,400);run(300);}
 assert(!strcmp(label(0),"A4 = 450 Hz"));for(int i=0;i<40;i++){tu_service_wheel(menu,-400);run(300);}assert(!strcmp(label(0),"A4 = 430 Hz"));
 hertz=110;run(3300);assert(!strcmp(label(0),"Too high")&&!strcmp(label(1),"A"));tu_service_hidden(menu);over();
 /* the hooks: the tuner's session gets plain samples and its own reader, which ends with stock's answer */
 uint8_t mode=TU_MODE;assert(!tuner_options(&mode)&&mode==TU_MODE&&tuner_reader(&k)==TU_NOT_OURS);   /* no session */
 fresh();listening();{const char *t=tuner_options(&mode);assert(mode==9&&t&&strstr(t,"rate=#16000,ch=#1,bits=#16")&&strstr(t,"keys=pcm")&&strstr(t,"imin=#480"));}
 hertz=110;reads=20;assert(!tuner_reader(&k));hertz=0;tu_service_hidden(menu);over();
 /* any other session: stock's text, stock's mode, stock's reader, and not one read */
 fresh();assert(!stock_algo_open(3,foreign_event,foreign_sound,&k));reads=5;mode=3;assert(!tuner_options(&mode)&&mode==3&&tuner_reader(&k)==TU_NOT_OURS&&reads==5);
 printf("PASS tuner service: open, every end, the microphone's sentences, knob, panel, both hooks (%u holds)\n",holds);return 0;
}
