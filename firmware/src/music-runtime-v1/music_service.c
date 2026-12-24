#include "../common-v1/tio_text.h"
#include "../common-v1/business_idle.h"
#include "../app-runtime-v1/app_service.h"
#include "music_service.h"
#include "music.h"
#include "../navigation-runtime-v1/nav_text.h"
#include "music_input.h"
#include "music_layout.h"
#include "music_feedback.h"
#include "../common-v1/tio_hint.h"
#include "../navigation-runtime-v1/nav_lvgl.h"
#include "../navigation-runtime-v1/menu9.h"
#include <string.h>
#include "../focus-v1/focus_service.h"
#include "../dnd-v1/dnd_up.h"
#include "../notif-v1/notif_card_up.h"
#define TM_MESSAGE 0x544d5531u
/* The page's labels, by index. Never a bare TM_ name: the index TM_NEXT (1) hid music.h's event TM_NEXT (4) from the code below, and a
 * forward wheel step went out as TM_RESUME. */
#define TM_LABEL_CURRENT 0u
#define TM_LABEL_NEXT 1u
#define TM_LABEL_TRACK 2u
#define TM_LABEL_CURRENT16 3u   /* the current lyric's other font: one label per font, only the fitted one is shown */
#define TM_LABELS 4u
typedef struct {
 _Alignas(64) uint8_t pixels[TM_ART*TM_ART];
 char track[184],current[TM_CUR_CAP],next[244];
} Frame;
typedef struct {
 char raw[TM_CUR_RAW];TMMusic music;TNWidgets api;TMMusicSlot *slot;void *app,*timer,*root,*canvas,*labels[TM_LABELS],*bar;
 Frame frames[2];unsigned front;uint32_t token,last_frame,last_check,last_event,last_wheel;
 uint32_t request_id,track_color;TIOHint hint;uint8_t event,event_result,event_tries,shown_slot,rows_px16;bool shown_ok,shown_next,retired,closing,waiting,focus_transition;TMInput input;
 const void *card,*stock16;   /* the page's two 16 px fonts: the card's turbo-px16 (NULL without one, see rows_font) and stock's */
 TMFeedback fb;               /* the glyph and word a command shows for TIO_FEEDBACK_MS (music_feedback.h) */
} Control;
extern void *stream_memalign(size_t,size_t),stream_free(void *),*stream_timer_create(void (*)(void *),uint32_t,void *);
extern void stream_timer_delete(void *),*stream_event_user(void *),*stream_add_event(void *,void (*)(void *),uint32_t,void *);
extern uint32_t stream_tick(void);
extern void *nav_ensure_menu(void *),nav_set_state(void *,unsigned);
extern const char *nav_top_app(void);
extern void *nav_monitors(void),*nav_link(void *),*nav_input(void *);
extern bool nav_bonded(void *),nav_folded(void *),tio_business_idle(void),lock_native_locked(void);
extern int nav_connection(unsigned),nav_force_off(void),tdp_rnlink_send(unsigned,const uint8_t *,unsigned,void *);
extern uint32_t nav_always_on(const char *);
extern void nav_release_always_on(const char *,uint32_t),nav_screen_on(bool);
extern unsigned native_event_code(void *),native_event_key(void *);
extern void nav_stop_event(void *),native_text_color(void *,uint32_t,uint32_t),menu_opa(void *,uint8_t,uint32_t);
/* The next-lyric and track rows draw in the notification card's 16 px font (notif-v1/notif_card.c notif_card_font_guarded), the
 * font, slot and guard the card uses; menu_text_font is the stock text-font setter nav_lvgl.c's labels use. */
struct TFTFont;
extern const struct TFTFont *notif_card_font_guarded(void);
extern int tft_card16_covers(uint32_t);   /* font-v1/font_test.c: turbo-px16's table holds the code point */
extern const struct TFTFont *tft_stock_font(int);   /* font-v1/font_test.h: stock's own font of a size */
extern void native_log(unsigned,unsigned,unsigned,unsigned,const char *,...);
extern void menu_text_font(void *,void *,uint32_t);
static void *ptr(void *p,unsigned off){return p?*(void **)((uint8_t *)p+off):NULL;}
static bool same(const char *a,const char *b){if(!a)return false;for(unsigned i=0;i<96;i++){if(a[i]!=b[i])return false;if(!b[i])return true;}return false;}
static void *manager(void){return tio_view_manager();}
static TNNavSlot *navslot(void *app){M8NativeTail *t=m8_tail(app);return t?t->navigation:NULL;}
static TMMusicSlot *slot_of(void *app){TNNavSlot *n=navslot(app);return n?n->music:NULL;}
static bool paired(void){void *m=nav_monitors(),*l=m?nav_link(m):NULL;return l&&nav_bonded(l)&&nav_connection(TIO_STOCK_LINK_CONNECTED)!=0;}
static bool home(void){void *m=nav_monitors(),*i=m?nav_input(m):NULL;return same(nav_top_app(),"com.rayneo.liteos.launcher")&&i&&!nav_folded(i)&&tio_business_idle();}
static bool owns(Control *c){return !c->retired&&c->slot&&c->app&&ptr(manager(),TIO_STOCK_MANAGER_MENU)==c->app&&home();}
static void release(Control *c){if(c->token){nav_release_always_on("turbo_music_v1",c->token);c->token=0;}}
static bool wake(Control *c){if(!owns(c))return false;if(!c->token)c->token=nav_always_on("turbo_music_v1");if(!c->token)return false;nav_screen_on(true);c->music.awake=true;c->music.wake_tick=stream_tick();return true;}
static void put(uint8_t *p,uint32_t n){for(unsigned i=0;i<4;i++)p[i]=(uint8_t)(n>>(8*i));}
static void emit(Control *c,unsigned event,unsigned result,uint32_t sid,uint32_t gen,uint32_t seq){
 uint8_t raw[32]={ 'T','M','A','1',1,0,0,0 },out[220];raw[5]=event;raw[6]=result;
 if(c){raw[7]=(c->music.active?1:0)|(c->music.awake?2:0)|4;put(raw+20,c->request_id);put(raw+24,tm_position(&c->music,stream_tick()));}
 put(raw+8,sid);put(raw+12,gen);put(raw+16,seq);put(raw+28,tm_crc(raw,28));
 static const char prefix[]="{\"cmd\":\"turbo_music_v1\",\"payload\":{\"data\":\"",suffix[]="\"}}",hex[]="0123456789abcdef";
 unsigned len=sizeof prefix-1+64+sizeof suffix-1,pos=0;out[pos++]=8;out[pos++]=1;out[pos++]=16;out[pos++]=6;out[pos++]=26;if(len>=128){out[pos++]=(len&127)|128;out[pos++]=len>>7;}else out[pos++]=len;
 memcpy(out+pos,prefix,sizeof prefix-1);pos+=sizeof prefix-1;for(unsigned i=0;i<32;i++){out[pos++]=hex[raw[i]>>4];out[pos++]=hex[raw[i]&15];}memcpy(out+pos,suffix,sizeof suffix-1);pos+=sizeof suffix-1;(void)tdp_rnlink_send(TIO_STOCK_RNLINK_BUSINESS,out,pos,NULL);
}
static void request(Control *c,unsigned event){if(!c)return;c->request_id++;if(!c->request_id)c->request_id=1;c->event=event;c->event_result=TM_OK;c->event_tries=0;c->last_event=0;}
/* Feedback (music_feedback.h): armed only on an awake page that is not the waiting card, so it never wakes the display;
 * the page's timer draws it on its next frame. */
static bool feedback_ok(const Control *c){return c&&c->root&&!c->closing&&c->music.awake&&!c->waiting;}
static void feedback(Control *c,unsigned kind){if(feedback_ok(c))tm_fb_show(&c->fb,kind,stream_tick());}
/* Why the page closes, for the phone. TM_VIEW_CLOSED carries TM_OK after the back key, and TM_BUSY when the page went by itself (another app or
 * page, the fold, a lost link): the phone can then tell the wearer's own close from the others. QUIET sends nothing: the phone knows, or there
 * was no session to end. by_itself is asked before close_view, which ends the session. */
enum {CLOSE_QUIET,CLOSE_BACK,CLOSE_ITSELF};
static unsigned by_itself(const Control *c){return c->music.active?CLOSE_ITSELF:CLOSE_QUIET;}
static void close_view(Control *c,unsigned why){if(!c)return;release(c);c->music.active=c->music.awake=false;c->waiting=false;if(c->root)c->closing=true;
 if(why!=CLOSE_QUIET){request(c,TM_VIEW_CLOSED);if(why==CLOSE_ITSELF)c->event_result=TM_BUSY;}}
static void deleted(void *e){Control *c=stream_event_user(e);if(!c)return;c->root=NULL;c->canvas=NULL;for(unsigned i=0;i<TM_LABELS;i++)c->labels[i]=NULL;close_view(c,by_itself(c));c->closing=false;}
static void copy_text(char *out,size_t cap,const char *text){size_t n=strlen(text);if(n>=cap)n=cap-1;memcpy(out,text,n);out[n]=0;}
/* The page's 16 px rows (band M's next lyric, band T's track and hint, and the current lyric's last fit step, TM_LABEL_CURRENT16) are made at
 * TIO_FONT_MIN, turbo-px16 with the line height of stock's 16 px font. On a boot whose board guard is on the page gets the card's turbo-px16
 * instead, made here when no card has made it yet this boot (LVGL thread, after the guard's decision, never at boot) and kept for the rest of
 * the boot, so the labels never point at freed memory. Guard off, tripped or not decided yet, or no card font (no lock state, heap out): the
 * rows keep the font they were made with. The card font is read once per page; whether a row draws in turbo-px16 or in stock's 16 px font is
 * decided per row and per text, here with the card's font (render) and by the widgets without it (nav_lvgl.c row). */
#define TM_ROW_NEXT 1u
#define TM_ROW_TRACK 2u
#define TM_ROW_CUR16 4u
static void *row_label(Control *c,unsigned row){return c->labels[row==TM_ROW_NEXT?TM_LABEL_NEXT:row==TM_ROW_TRACK?TM_LABEL_TRACK:TM_LABEL_CURRENT16];}
/* A row's font is written only when its choice changes (rows_px16 holds the choice of the three rows), never on a frame that keeps it. */
static void row_font(Control *c,unsigned row,bool px16){
 if(((c->rows_px16&row)!=0)==px16)return;
 const void *f=px16?c->card:c->stock16;if(!f)return;
 menu_text_font(row_label(c,row),(void *)f,0);c->rows_px16=(uint8_t)(px16?c->rows_px16|row:c->rows_px16&~row);
 native_log(1,0,0,0,"[TurboMusic] row %u font %s",row,px16?"px16":"stock16");
}
static void rows_font(Control *c){
 const struct TFTFont *f=notif_card_font_guarded();c->card=f;c->stock16=tft_stock_font(TIO_FONT_MIN);c->rows_px16=0;
 if(!f)return;
 row_font(c,TM_ROW_NEXT,true);row_font(c,TM_ROW_TRACK,true);row_font(c,TM_ROW_CUR16,true);
}
/* The line height of the font the 16 px current-lyric row draws in (lv_font_t line_height, TIO_STOCK_LV_FONT_LINE_HEIGHT; font-v1/font_abi.h
 * TFTFont): turbo-px16 18, stock's 16 px font its own (19 on the 1.0.6.11 emulator). A value outside 12..20 falls back to TIO_LINE(16). */
static int font_line(const void *f){if(!f)return TIO_LINE(TIO_FONT_MIN);int32_t h=*(const int32_t *)(const void *)((const uint8_t *)f+TIO_STOCK_LV_FONT_LINE_HEIGHT);return h>=12&&h<=TIO_LINE(TIO_FONT_MIN)?(int)h:TIO_LINE(TIO_FONT_MIN);}
static int cur16_line(const Control *c){return font_line((c->rows_px16&TM_ROW_CUR16)&&c->card?c->card:c->stock16);}
/* A row whose text holds a code point turbo-px16's table lacks (a traditional hanzi, an emoji) draws the whole row in stock's
 * 16 px font, which has a glyph of 16 px or less for each; a row whose text the table holds wholly draws in turbo-px16. ASCII is always in
 * the table. The fit measures both alike (tm_advance_lyric), which errs wide for either font. */
static bool text_px16(const char *s){return tm_text_px16(s,tft_card16_covers);}
static bool render(Control *c,uint32_t now){unsigned lang=tio_lang();if(!c->root||c->closing||!c->api.idle(NULL))return false;
 Frame *f=&c->frames[1-c->front];
 /* LensMusic: current line (band B) and the line after it (band M); the previous line is dropped.
  * The artwork tile, label pointers and colours switch together only while DMA is idle. */
 char *cur=c->raw;char next[244]={0};cur[0]=0;
 if(c->waiting){copy_text(cur,TM_CUR_RAW,tio_text(TT_MUSIC_PICK,lang));}
 else {int line=tm_line(&c->music,now);tm_text(&c->music,line,cur,TM_CUR_RAW);tm_text(&c->music,line+1,next,sizeof next);
  if(!c->music.lyrics_ready)copy_text(cur,TM_CUR_RAW,tio_text(TT_MUSIC_LYRICS,lang));}
 tm_clean(cur);tm_clean(next);
 TMFit fit=tm_fit_current(cur,f->current,sizeof f->current);tm_one_line(next,TIO_CORE_W,TM_NEXT_FONT,f->next,sizeof f->next);
 /* Band T: a command's feedback word (lens-high) for TIO_FEEDBACK_MS, else the control hint (lens-high, fading) for
  * TIO_HINT_MS after entry and every input, else the track in lens-mid. */
 const unsigned fb=c->waiting?TM_FB_NONE:tm_fb_now(&c->fb,now);
 bool hint=tio_hint_visible(&c->hint,now);uint32_t color=fb?TIO_LENS_HIGH:hint?tio_hint_color(&c->hint,now):TIO_LENS_MID;
 /* The row's text is put together in `next` (free once f->next is cut), within the track's own size, then cut to one line into f->track. */
 char *t=next;_Static_assert(sizeof next>=sizeof f->track,"the track's text fits the scratch row");
 if(fb)copy_text(t,sizeof f->track,tio_text(tm_fb_text(fb),lang));
 else if(hint)copy_text(t,sizeof f->track,tio_text(c->music.playing?TT_MUSIC_CONTROLS_PAUSE:TT_MUSIC_CONTROLS_PLAY,lang));
 else {const char *title=c->waiting?tio_text(TT_MUSIC_TITLE,lang):c->music.title;size_t n=0;while(n<sizeof f->track-1&&title[n]&&n<95){t[n]=title[n];n++;}
  if(!c->waiting&&c->music.artist[0]&&n+8<sizeof f->track){t[n++]=' ';t[n++]=(char)0xc2;t[n++]=(char)0xb7;t[n++]=' ';for(unsigned k=0;k<80&&c->music.artist[k]&&n<sizeof f->track-1;k++)t[n++]=c->music.artist[k];}
  t[n]=0;}
 tm_track_line(t,f->track,sizeof f->track);
 if(fb)tm_feedback_tile(fb,f->pixels);else tm_art_tile(c->music.cover_ready?c->music.cover:NULL,f->pixels);   /* the glyph instead of the cover */
 c->api.buffer(NULL,c->canvas,f->pixels,TM_ART,TM_ART);
 /* Each 16 px row's font for its text (option b, text_px16); row_font writes only a change. A hidden row keeps its last choice. */
 if(c->card){row_font(c,TM_ROW_TRACK,text_px16(f->track));if(fit.next)row_font(c,TM_ROW_NEXT,text_px16(f->next));
  if(fit.font==TIO_FONT_MIN)row_font(c,TM_ROW_CUR16,text_px16(f->current));}
 /* The current lyric is never truncated (LyricStack): the label of the fitted font takes the box, bottom-aligned on band B, growing up into
  * band M past two lines; the others are hidden and emptied. The next lyric's row is hidden whenever the lyric needs more than two lines. */
 {static const unsigned cur_label[TM_CUR_SLOTS]={TM_LABEL_CURRENT,TM_LABEL_CURRENT16};const unsigned on=tm_cur_slot(fit.font);
  const TIORect r=fit.font==TIO_FONT_MIN?tm_cur_rect_lines(fit.lines,cur16_line(c)):tm_cur_rect_for(&fit);   /* the 16 px step at its font's real line height */
  /* Visibility is only written when the fit changes (this runs every 33 ms); hidden labels get an empty text so they never point at a retired frame. */
  if(!c->shown_ok||c->shown_slot!=on||c->shown_next!=fit.next){
   for(unsigned i=0;i<TM_CUR_SLOTS;i++){void *l=c->labels[cur_label[i]];if(i!=on)c->api.text_static(NULL,l,"");c->api.visible(NULL,l,i==on);}
   if(!fit.next)c->api.text_static(NULL,c->labels[TM_LABEL_NEXT],"");c->api.visible(NULL,c->labels[TM_LABEL_NEXT],fit.next);
   c->shown_slot=(uint8_t)on;c->shown_next=fit.next;c->shown_ok=true;}
  c->api.place(NULL,c->labels[cur_label[on]],r.x,r.y,r.w,r.h);c->api.text_static(NULL,c->labels[cur_label[on]],f->current);}
 if(fit.next)c->api.text_static(NULL,c->labels[TM_LABEL_NEXT],f->next);c->api.text_static(NULL,c->labels[TM_LABEL_TRACK],f->track);
 if(c->api.color&&color!=c->track_color){c->api.color(NULL,c->labels[TM_LABEL_TRACK],color);c->track_color=color;}
 c->front=1-c->front;c->last_frame=now;return true;
}
static bool enter(Control *c){if(!owns(c)||!paired()||c->closing)return false;
 if(c->root)return wake(c);TNNavSlot *n=navslot(c->app);if(!n||tap_service_visible(c->app)||tf_slot_visible(n->focus)||tn_slot_visible(n)||m8_tail_busy(c->app))return false;
 /* setState synchronously hides the previous launcher/menu view. At this
  * point we own no music widgets yet: that hide is not a user music exit.
  * Keep the just-accepted OPEN state through this one focus transition;
  * all later hide/destroy/button events still retire the session normally. */
 c->focus_transition=true;nav_set_state(manager(),TIO_STOCK_MANAGER_MENU_OPEN);c->focus_transition=false;
 if(!owns(c)||c->closing||!paired()||!c->api.idle(NULL))return false;c->root=c->api.root(NULL,ptr(c->app,TIO_STOCK_MENU_ROOT));if(!c->root)return false;
 c->api.place(NULL,c->root,0,0,540,180);c->canvas=c->api.canvas(NULL,c->root);if(!c->canvas)goto fail;
 {TIORect a=tm_art_rect();c->api.place(NULL,c->canvas,a.x,a.y,a.w,a.h);}
 {const unsigned fonts[TM_LABELS]={TM_CUR_FONT,TM_NEXT_FONT,TM_TRACK_FONT,TIO_FONT_MIN};
  const TIORect rects[TM_LABELS]={tm_cur_rect(0),tm_next_rect(),tm_track_rect(),tm_cur_rect(1)};
  const uint32_t colors[TM_LABELS]={TIO_LENS_FULL,TIO_LENS_HIGH,TIO_LENS_MID,TIO_LENS_FULL};
  for(unsigned i=0;i<TM_LABELS;i++){c->labels[i]=c->api.label(NULL,c->root,fonts[i]);if(!c->labels[i])goto fail;
   c->api.place(NULL,c->labels[i],rects[i].x,rects[i].y,rects[i].w,rects[i].h);if(c->api.clip_text)c->api.clip_text(NULL,c->labels[i]);
   if(c->api.color)c->api.color(NULL,c->labels[i],colors[i]);}}
 rows_font(c);
 c->shown_ok=false;c->track_color=TIO_LENS_MID;tio_hint_init(&c->hint);tio_hint_enter(&c->hint,stream_tick());tm_fb_clear(&c->fb);
 if(!stream_add_event(c->root,deleted,TIO_STOCK_EVENT_DELETE,c))goto fail;
 if(!render(c,stream_tick()))goto fail;c->api.visible(NULL,c->root,true);if(!wake(c))goto fail;return true;
 fail:c->api.destroy(NULL,c->root);c->root=NULL;release(c);return false;
}
/* The page also goes when Do Not Disturb's overlay comes up over it: stock shows the overlay at a key and leaves the menu as it is. The page's hold
 * would refuse stock's screen-off after the overlay, and the overlay takes the keys that could close the page. And it goes when the glasses lock, which
 * leaves the launcher on top as well: behind the lock it would draw on unseen, and its own timeout would turn the PIN screen dark.
 * nav_force_off stops at no hold, so when the page's time runs out under a notification card the page only gives its own hold back: stock's card has
 * one of its own, and a card that stays up is stock's to darken. The panel goes dark on the first tick after the card. The phone's news in between
 * ends the wait, and the page, still lit, takes its hold again. */
static void tick(void *timer){Control *c=*(Control **)((uint8_t *)timer+TIO_STOCK_TIMER_USER);if(!c)return;uint32_t now=stream_tick();
 if(c->root&&!c->closing&&(uint32_t)(now-c->last_check)>=1000){c->last_check=now;if(!owns(c)||!paired()||dnd_overlay_up()||lock_native_locked())close_view(c,by_itself(c));}
 if(c->root&&!c->closing){if(c->music.awake&&((c->waiting&&(uint32_t)(now-c->music.wake_tick)>30000)||(!c->waiting&&tm_expired(&c->music,now)))){release(c);
   if(!tio_card_on_screen()){if(owns(c))(void)nav_force_off();c->music.awake=false;tm_fb_hide(&c->fb);}}   /* asleep: no feedback left for the wake press */
  else if(c->music.awake&&!c->token)c->token=nav_always_on("turbo_music_v1");
  if(c->music.awake&&(uint32_t)(now-c->last_frame)>=33)(void)render(c,now);
 }
 if(c->closing&&c->api.idle(NULL)){if(c->root)c->api.destroy(NULL,c->root);c->root=NULL;c->closing=false;}
 if(c->event&&c->music.event_ack==c->request_id)c->event=0;
 /* A closed page gets no CLOCK, so nothing ever acknowledges TM_VIEW_CLOSED: three copies, then it rests. */
 if(c->event&&c->event_tries<(c->event==TM_VIEW_CLOSED?3:10)&&(!c->last_event||(uint32_t)(now-c->last_event)>=1000)&&paired()){emit(c,c->event,c->event_result,c->music.sid,c->music.generation,c->music.sequence);c->last_event=now;c->event_tries++;}
 if(c->retired&&!c->root&&c->api.idle(NULL)){stream_timer_delete(timer);stream_free(c);}
}
static Control *control(TMMusicSlot *s){if(!s||!s->app)return NULL;if(s->control)return s->control;Control *c=stream_memalign(64,sizeof *c);if(!c)return NULL;memset(c,0,sizeof *c);c->api=tn_lvgl_widgets();c->app=s->app;c->slot=s;c->request_id=stream_tick();c->timer=stream_timer_create(tick,33,c);if(!c->timer){stream_free(c);return NULL;}s->control=c;return c;}
TMMusicSlot *tm_slot_create(void *app){TMMusicSlot *s=stream_memalign(8,sizeof *s);if(s){memset(s,0,sizeof *s);s->app=app;}return s;}
void tm_slot_hidden(TMMusicSlot *s){if(s&&s->control){Control *c=s->control;if(c->focus_transition&&!c->root&&!c->retired)return;close_view(c,by_itself(c));}}
void tm_slot_destroy(TMMusicSlot *s){if(!s)return;Control *c=s->control;if(c){close_view(c,by_itself(c));c->retired=true;c->slot=NULL;c->app=NULL;}stream_free(s);}
bool tm_slot_visible(TMMusicSlot *s){Control *c=s?s->control:NULL;return c&&c->root;}
bool tm_slot_open(TMMusicSlot *s){Control *c=control(s);if(!c)return false;c->waiting=!c->music.active;if(!enter(c))return false;request(c,TM_RESUME);return true;}
void tm_slot_wheel(TMMusicSlot *s,int delta){Control *c=s?s->control:NULL;if(!c||!c->root||c->closing)return;tio_hint_input(&c->hint,stream_tick());int step=tm_input_wheel(&c->input,delta,stream_tick());if(step){request(c,step>0?TM_NEXT:TM_PREV);feedback(c,step>0?TM_FB_NEXT:TM_FB_PREVIOUS);}}
bool tm_handle_event(void *e){void *vm=stream_event_user(e);TMMusicSlot *s=slot_of(ptr(vm,TIO_STOCK_MANAGER_MENU));Control *c=s?s->control:NULL;if(!c||!c->root||!owns(c)||native_event_code(e)!=TIO_STOCK_EVENT_KEY)return false;unsigned key=native_event_key(e);
 if(key==TIO_STOCK_KEY_BACK)close_view(c,CLOSE_BACK);else if(key==TIO_STOCK_KEY_CONFIRM){tio_hint_input(&c->hint,stream_tick());if(tm_input_press(&c->input,stream_tick())){if(!c->music.awake){(void)wake(c);request(c,TM_RESUME);}   /* the wake press: no feedback */
  else{const bool pause=c->music.playing;request(c,pause?TM_PAUSE:TM_PLAY);feedback(c,pause?TM_FB_PAUSED:TM_FB_PLAYING);}}}else return false;nav_stop_event(e);return true;}
TIOImageResult tm_file_receive(const TIONativeFile *f,TIOCopyEnqueue enqueue){static const char name[]="turbo-music.tmu";if(!f||memcmp(f->filename,name,sizeof name))return TIO_FOREIGN;TMPacket p;if(f->complete!=1||f->received!=f->declared||!tm_decode(f->data,f->received,&p))return TIO_BAD_SIZE;if(!enqueue)return TIO_UI_FAILED;TIONativeMessage m={.id=TM_MESSAGE,.data=f->data,.bytes=f->received,.release=NULL};return enqueue(TIO_STOCK_QUEUE_LAUNCHER,&m)==0?TIO_OK:TIO_BUSY;}
bool tm_message_is_ours(const TIONativeMessage *m){return m&&m->id==TM_MESSAGE;}
void tm_message_dispatch(const TIONativeMessage *m){TMPacket q;if(!tm_message_is_ours(m)||m->release||m->reserved||m->context||!paired()||!tm_decode(m->data,m->bytes,&q))return;
 void *vm=manager(),*app=ptr(vm,TIO_STOCK_MANAGER_MENU);if(!app&&home())app=nav_ensure_menu(vm);Control *c=control(slot_of(app));if(!c){emit(NULL,TM_ACK,TM_BUSY,q.sid,q.generation,q.sequence);return;}
 /* Not under Do Not Disturb's overlay and not behind the PIN lock (see tick): the launcher is on top there too. */
 enum TMResult r=TM_OK;if(q.op==TM_OPEN&&(!home()||dnd_overlay_up()||lock_native_locked()||c->closing||tn_slot_visible(navslot(app))||m8_tail_busy(app)))r=TM_BUSY;
 bool duplicate=q.sid==c->music.sid&&q.sequence==c->music.sequence&&q.crc==c->music.last_crc,was_playing=c->music.playing;
 if(r==TM_OK){r=tm_receive(&c->music,&q,stream_tick());if(r==TM_OK&&!duplicate){if(q.op==TM_OPEN){c->waiting=false;if(!enter(c)){close_view(c,CLOSE_QUIET);r=TM_BUSY;}
    /* The answer to this OPEN says how the page is now. A "closed" still waiting is older, but would go out under the new song's number. */
    if(c->event==TM_VIEW_CLOSED)c->event=0;}
   else if(q.op==TM_CLOSE)close_view(c,CLOSE_QUIET);
   /* A play/pause flip made anywhere else shows its feedback, unless it echoes the last play or pause shown (music_feedback.h). */
   else if(q.op==TM_CLOCK&&c->music.playing!=was_playing&&feedback_ok(c))(void)tm_fb_flip(&c->fb,c->music.playing,stream_tick());}}
 emit(c,TM_ACK,r,q.sid,q.generation,q.sequence);
}
/* LVGL thread (media-v1/media_native.c): a phone-button remote command (a RemoteCommandID) the iPhone accepted. The page
 * shows its feedback only while it is awake on the menu it owns, and not on the waiting card; nothing else changes. */
void tm_feedback_remote(unsigned command){void *app=ptr(manager(),TIO_STOCK_MANAGER_MENU);TMMusicSlot *s=app?slot_of(app):NULL;Control *c=s?s->control:NULL;
 if(c&&owns(c))feedback(c,tm_fb_for_remote(command,c->music.playing));}
