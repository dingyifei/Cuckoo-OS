#include "../camera-v1/camera_native.h"
#include "../app-runtime-v1/app_service.h"
/* UI-thread-only launcher decoration. Allocation failure retains native menu.
 * Detach before app destruction, retire after renderer idle, no flash writes. */
#include "focus_menu.h"
#include "../menu-grid-v2/menu_config.h"
#include "../menu-grid-v2/tile_native.h"
#include "focus_service.h"
#include "tile_state.h"
#include "tile_picture.h"
#include "nav_title.h"
#include "../navigation-runtime-v1/nav_lvgl.h"
#include "../navigation-runtime-v1/menu9.h"
#include "../music-runtime-v1/music_service.h"
#include "../media-v1/media_native.h"
#include "../menu8-renderer.h"
#include "../common-v1/menu_wheel.h"
#if defined(TD_STOCK_10722) && TD_STOCK_10722
#include "menu_line.h"
extern void native_label_text(void *,const char *);
#endif
#include <string.h>
extern const M8RenderAPI m8_native_api;
extern void *stream_memalign(size_t,size_t),stream_free(void *);
extern void *stream_timer_create(void (*)(void *),uint32_t,void *),stream_timer_delete(void *);
extern void *stream_timer_next(void *);
extern void *stream_event_user(void *),*stream_add_event(void *,void (*)(void *),uint32_t,void *);
extern uint32_t stream_tick(void);
extern void stream_timer_period(void *,uint32_t),menu_text_align(void *,int,uint32_t);
extern bool focus_screen_on(void);
extern bool native_has_flag(void *,uint32_t);
extern void *nav_monitors(void),*fm_system(void *),*fm_battery_monitor(void *),*nav_link(void *);
extern bool nav_bonded(void *);
extern int nav_connection(unsigned);
extern int64_t fm_local_time(void *);
extern int fm_battery_level(void *);
typedef struct {FMView view;void *app,*timer;uint32_t refreshed;int selection;unsigned desired_rows;bool enabled,closing,relabel;TIOMenuStep step;} FMControl;
_Static_assert(TS_LINE_MAX==FM_LINE_MAX,"the tile status line fits the view line buffer");
_Static_assert(sizeof(FMControl)<=40960,"menu retained storage (nine grid cells or six carousel slots, two banks) capped at 40 KiB");
_Static_assert(offsetof(FMControl,view)==0,"the 64 byte aligned canvas banks start at the stream_memalign(64) block");   /* bank padding: tio_bank.h */
_Static_assert(offsetof(TNNavSlot,quad)==44,"never overlap existing slot fields");
_Static_assert(sizeof(TNNavSlot)==68,"quad extends only separately allocated slot");
static void *ptr(void *p,unsigned o){return p?*(void **)((uint8_t *)p+o):NULL;}
/* The one way to the module's tail, as in menu10.c: NULL unless the menu is armed (menu9.h). An unarmed menu has no slot,
 * counts as busy, and the module view does nothing for it. */
static M8NativeTail *tail(void *app){return m8_tail(app);}
static TNNavSlot *slot(void *a){M8NativeTail *t=tail(a);return t?t->navigation:NULL;}
static bool detail(void *app){M8NativeTail *t=tail(app);if(!t)return true;TNNavSlot *s=slot(app);return tc_native_visible(app)||tu_service_visible(app)||tap_service_visible(app)||t->page||(s&&(tn_slot_visible(s)||tm_slot_visible(s->music)||tf_slot_visible(s->focus)));}
bool fm_menu_plain(void *app){void *parent=ptr(app,TIO_STOCK_MENU_ROOT);return app&&parent&&!native_has_flag(parent,TIO_STOCK_OBJ_FLAG_HIDDEN)&&!detail(app)&&focus_screen_on();}
#if defined(TD_STOCK_10722) && TD_STOCK_10722
extern const char *tio_lv_label_get_text(void *);
extern void *tio_lv_image_create_ex(void *,unsigned);
extern const void *tio_lv_image_get_src(void *);
extern void tio_lv_image_set_src(void *,const void *),tio_lv_image_set_scale(void *,unsigned),tio_lv_image_set_pivot(void *,int,int);
extern int tio_lv_image_decoder_get_info(const void *,void *);
extern int32_t tio_lv_obj_get_width(void *),tio_lv_obj_get_height(void *);
extern void menu_opa(void *,uint8_t,uint32_t),m8_grid_parent_refused(void);
static const FMListLayout layout={TIO_STOCK_MENU_RECORDS,TIO_STOCK_MENU_PLUGINS,TIO_STOCK_MENU_PLUGINS_END,TIO_STOCK_PLUGIN_BYTES,
 TIO_STOCK_MENU_TILE_BEGIN,TIO_STOCK_MENU_TILE_END,TIO_STOCK_MENU_TILE_BYTES,TIO_STOCK_MENU_TILE_OBJ,TIO_STOCK_MENU_TILE_LABEL};
static void *tile_field(void *app,unsigned i,unsigned off){return ptr((uint8_t *)ptr(app,TIO_STOCK_MENU_TILE_BEGIN)+i*TIO_STOCK_MENU_TILE_BYTES,off);}
static const char *item_label(void *app,unsigned i){return tio_lv_label_get_text(tile_field(app,i,TIO_STOCK_MENU_TILE_LABEL));}
static const void *item_src(void *app,unsigned i){void *im=tile_field(app,i,TIO_STOCK_MENU_TILE_IMAGE);return im?tio_lv_image_get_src(im):NULL;}
/* A picture that tile_picture.h doesn't take (a plug-in's icon, which is a file): the image cell shows stock's own source, scaled. */
static bool fit_image(void *im,const void *src,unsigned side,unsigned gain,unsigned *w,unsigned *h){
 _Alignas(4) uint8_t header[TIO_STOCK_IMAGE_INFO_BYTES]={0};if(tio_lv_image_decoder_get_info(src,header)!=1)return false;
 uint16_t width,height;memcpy(&width,header+TIO_STOCK_IMAGE_INFO_W,2);memcpy(&height,header+TIO_STOCK_IMAGE_INFO_H,2);
 if(!width||!height)return false;*w=width;*h=height;tio_lv_image_set_pivot(im,0,0);
 tio_lv_image_set_scale(im,side*256/(width>height?width:height));menu_opa(im,(uint8_t)gain,0);return true;
}
static const FMGridOps grid_ops={item_label,item_src,tio_lv_image_create_ex,tio_lv_image_set_src,fm_tile_picture,fit_image};
void fm_list_changing(void *app){TNNavSlot *s=slot(app);FMControl *c=s?s->quad:NULL;if(c){fm_view_detach(&c->view);c->selection=-1;}}
#else
/* 1.0.6.11, unchanged: every tile has a fixed row and is matched by construction. */
#define stock_matches(app) true
/* Hides stock's TIO_STOCK_MENU_TILES rows, the lottie and the module's own rows and icons while the module view is up;
 * fm_sync hides the stock dots parent. */
_Static_assert(TIO_STOCK_ITEMS==TIO_STOCK_MENU_TILES,"one stock row per stock tile");
static void hide_legacy(void *app){
 M8NativeTail *t=tail(app);if(!t)return;TNNavSlot *s=slot(app);TMMusicSlot *music=s?s->music:NULL;TFSlot *focus=s?s->focus:NULL;
 TCSlot *camera=s?s->camera:NULL;
 void *old[]={camera?camera->row:NULL,camera?camera->icon:NULL,ptr(app,TIO_STOCK_MENU_LOTTIE),t->row,t->icon,s?s->row:NULL,s?s->icon:NULL,music?music->row:NULL,music?music->icon:NULL,focus?focus->row:NULL,focus?focus->icon:NULL,s&&s->apps?((TAPMenu *)s->apps)->row:NULL,s&&s->apps?((TAPMenu *)s->apps)->icon:NULL};
 for(unsigned i=0;i<TIO_STOCK_MENU_TILES;i++){void *row=ptr(app,TIO_STOCK_MENU_ROWS+sizeof(uint32_t)*i);if(row)m8_native_api.hidden(row,true);}
 for(unsigned i=0;i<sizeof old/sizeof *old;i++)if(old[i])m8_native_api.hidden(old[i],true);
}
#endif
static void deleted(void *e){FMControl *c=stream_event_user(e);if(c){TNNavSlot *s=slot(c->app);if(s&&s->quad==c)s->quad=NULL;c->app=NULL;c->view.root=NULL;c->closing=true;}}
static bool attach_deleted(void *root,void *owner){return stream_add_event(root,deleted,TIO_STOCK_EVENT_DELETE,owner)!=NULL;}
static bool dispose(FMControl *c){if(!c->view.api.idle(c->view.api.ctx)||!fm_view_close(&c->view))return false;stream_timer_delete(c->timer);stream_free(c);return true;}
static void tick(void *t){FMControl *c=ptr(t,TIO_STOCK_TIMER_USER);if(!c)return;
 if(c->closing||!c->app){(void)dispose(c);return;}
#if defined(TD_STOCK_10722) && TD_STOCK_10722
 fm_sync(c->app);stream_timer_period(c->timer,c->enabled&&focus_screen_on()?(c->view.moving?16:100):1000);
#else
 fm_sync(c->app);stream_timer_period(c->timer,c->enabled&&!detail(c->app)&&focus_screen_on()?(c->view.moving?16:100):1000);
#endif
}
/* At most one menu controller, including deferred retirees. A new native menu
 * cannot accumulate another frame buffer before the previous one is safe. */
static bool room(void){void *t=NULL;for(unsigned i=0;i<512;i++){t=stream_timer_next(t);if(!t)return true;void (*cb)(void *)=*(void (**)(void *))((uint8_t *)t+TIO_STOCK_TIMER_CB);if(cb==tick){FMControl *c=ptr(t,TIO_STOCK_TIMER_USER);return c&&c->timer==t&&c->closing&&!c->app&&dispose(c);}}return false;}
/* Live tile state (read only). One snapshot of what the services already keep, then the text for the focused tile (carousel line) and the
 * mask of tiles with a running state (grid dots). Runs on the 1 Hz refresh and whenever the focus moves, never per frame. */
static bool phone_linked(void){void *m=nav_monitors(),*l=m?nav_link(m):NULL;return l&&nav_bonded(l)&&nav_connection(TIO_STOCK_LINK_CONNECTED)!=0;}
/* What needs no menu object: the phone link, the focus timer and the song that plays on the iPhone. The song comes over the iPhone's
 * Bluetooth link (media-v1), so it needs neither the Music page's session nor RayNeo's app link. */
static void live_base(uint32_t now,TSLive *live){
 memset(live,0,sizeof *live);live->phone=phone_linked();tf_live(now,live);live->music_title=media_song();live->music_playing=live->music_title!=NULL;
}
static void tile_live(void *app,uint32_t now,TSLive *live){
 live_base(now,live);
 TNNavSlot *s=slot(app);if(!s)return;
 tn_slot_live(s,live);tc_slot_live(s->camera,live);
}
#if TIO_BOARD
/* The live status for the board's automatic Main, read only. With the menu
 * object (the launcher view manager's menu) it is tile_live; without one only the phone link, the focus timer
 * and the song (live_base). The board calls it from its tick and its build, on the launcher's loop. */
bool fm_board_live(uint32_t now,TSLive *out){
 void *app=ptr(tio_view_manager(),TIO_STOCK_MANAGER_MENU);
 if(app){tile_live(app,now,out);return true;}
 live_base(now,out);return false;
}
#endif
static bool live_sync(FMControl *c,void *app,int index,uint32_t now){
 if(index<0||(unsigned)index>=c->view.tiles.count)return false;
 TSLive live;TSState st;NTTitle title;tile_live(app,now,&live);const unsigned lang=tio_lang();unsigned mask=0;
 nt_title(&live,&title);(void)fm_view_route(&c->view,title.on,now);   /* the carousel makes room in band T for the next turn */
 if(!fm_view_title(&c->view,&title,now))return false;
#if defined(TD_STOCK_10722) && TD_STOCK_10722
 for(unsigned i=0;i<TT_ITEMS;i++){ts_state(i,&live,lang,&st);if(st.active)mask|=1u<<i;}
 return fm_view_active(&c->view,mask);
#else
 for(unsigned r=0;r<c->view.tiles.count;r++){unsigned id=c->view.tiles.ids[r];ts_state(id,&live,lang,&st);if(st.active)mask|=1u<<id;}
 (void)fm_view_active(&c->view,mask);
 ts_state(c->view.tiles.ids[index],&live,lang,&st);return fm_view_line(&c->view,st.line);
#endif
}
#if defined(TD_STOCK_10722) && TD_STOCK_10722
/* The line under the app in stock's own list (menu_line.h). The slot holds our label and our timer while the list is the layout and shows. */
static void line_deleted(void *e){TNNavSlot *s=stream_event_user(e);s->line_label=NULL;}
static void line_close(TNNavSlot *s){
 void *label=s->line_label,*timer=s->line_timer;s->line_label=s->line_timer=NULL;
 if(label)m8_native_api.delete_root(label);if(timer)stream_timer_delete(timer);
}
static void line_sync(void *app){
 TNNavSlot *s=slot(app);if(!s||!s->line_timer||!focus_screen_on())return;   /* never repaint a sleeping panel */
 TSState st;st.line[0]=0;const int tile=fm_menu_plain(app)?ml_tile(app):-1;
 if(tile>=0){TSLive live;tile_live(app,stream_tick(),&live);ts_state((unsigned)tile,&live,tio_lang(),&st);}
 if(!st.line[0]){if(s->line_label&&!native_has_flag(s->line_label,TIO_STOCK_OBJ_FLAG_HIDDEN))m8_native_api.hidden(s->line_label,true);return;}
 const TNWidgets w=tn_lvgl_widgets();if(!w.idle(w.ctx))return;
 if(!s->line_label){
  void *o=ml_label(&w,ptr(app,TIO_STOCK_MENU_ROOT));if(!o)return;
  if(!stream_add_event(o,line_deleted,TIO_STOCK_EVENT_DELETE,s)){m8_native_api.delete_root(o);return;}   /* its pointer could outlive it */
  menu_text_align(o,2,0);s->line_label=o;
 }
 /* The label keeps a copy of its text. The same text is not set again and a label that shows is not shown again: both would draw. */
 if(strcmp(tio_lv_label_get_text(s->line_label),st.line)){tn_lvgl_font(s->line_label,st.line,TIO_CORE_W);native_label_text(s->line_label,st.line);}
 if(native_has_flag(s->line_label,TIO_STOCK_OBJ_FLAG_HIDDEN))m8_native_api.hidden(s->line_label,false);
}
/* The slot is the timer's own as long as it lives: line_close ends the timer before the slot is freed. A slot that is no longer the one of the view
 * manager's menu (its tail was overwritten, so nothing was closed) ends it here, without a look at the old menu. */
static void line_tick(void *t){
 TNNavSlot *s=ptr(t,TIO_STOCK_TIMER_USER);void *app=ptr(tio_view_manager(),TIO_STOCK_MANAGER_MENU);
 if(slot(app)!=s){line_close(s);return;}
 line_sync(app);stream_timer_period(t,focus_screen_on()?ML_MS:1000);
}
static void line_open(void *app){
 TNNavSlot *s=slot(app);if(!s||ptr(tio_view_manager(),TIO_STOCK_MANAGER_MENU)!=app)return;
 if(!s->line_timer)s->line_timer=stream_timer_create(line_tick,ML_MS,s);else stream_timer_period(s->line_timer,ML_MS);
 line_sync(app);
}
/* The phone chose a layout. RayNeo's own list gets its line at once unless it is hidden: line_sync draws nothing under a page of ours or on a dark
 * panel, and the timer goes on when the page closes or the panel wakes. The grid is built only over a plain menu. */
static void relayout_show(void *app,unsigned rows){
 void *root=ptr(app,TIO_STOCK_MENU_ROOT);if(!root)return;
 if(rows==TML_CAROUSEL?!native_has_flag(root,TIO_STOCK_OBJ_FLAG_HIDDEN):fm_menu_plain(app))fm_show(app);
}
#endif
void fm_relayout(unsigned rows){
 if(rows<1||rows>3)return;   /* 1 carousel, 2 or 3 grid rows */void *t=NULL;
#if defined(TD_STOCK_10722) && TD_STOCK_10722
 for(unsigned i=0;i<512;i++){t=stream_timer_next(t);if(!t)break;if(*(void (**)(void *))((uint8_t *)t+TIO_STOCK_TIMER_CB)==tick){
  FMControl *c=ptr(t,TIO_STOCK_TIMER_USER);if(c&&!c->closing&&c->timer==t){
   c->desired_rows=rows;void *app=c->app;if(rows==TML_CAROUSEL)fm_destroy(app);relayout_show(app,rows);return;}}}
 void *app=ptr(tio_view_manager(),TIO_STOCK_MANAGER_MENU);if(tail(app))relayout_show(app,rows);
#else
 for(unsigned i=0;i<512;i++){t=stream_timer_next(t);if(!t)return;if(*(void (**)(void *))((uint8_t *)t+TIO_STOCK_TIMER_CB)==tick){FMControl *c=ptr(t,TIO_STOCK_TIMER_USER);if(c&&c->timer==t&&!c->closing)c->desired_rows=rows;return;}}
#endif
 /* No active launcher: the persisted value is loaded when it next opens. */
}
extern void m8_refresh_tile_label(void *,int);
void fm_language_changed(void){
 void *t=NULL;for(unsigned i=0;i<512;i++){t=stream_timer_next(t);if(!t)return;
  if(*(void(**)(void*))((uint8_t*)t+TIO_STOCK_TIMER_CB)==tick){FMControl *c=ptr(t,TIO_STOCK_TIMER_USER);if(c&&c->timer==t&&!c->closing)c->relabel=true;return;}}
}
void fm_sync(void *app){if(!tail(app)||fm_tiles_busy())return;   /* an unarmed menu is stock's alone */
 TNNavSlot *s=slot(app);FMControl *c=s?s->quad:NULL;bool inside=detail(app);
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
 void *dots=ptr(app,TIO_STOCK_MENU_DOTS_PARENT);
 if(dots)m8_native_api.hidden(dots,inside||(c&&c->view.root&&!c->closing));
#endif   /* 1.0.7.22: the page indicator is a controller inside the menu object; it is not hidden here */
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
 if(c&&c->view.root&&!c->closing&&stock_matches(app))hide_legacy(app);
#endif
 void *visible_parent=ptr(app,TIO_STOCK_MENU_ROOT);TNWidgets widgets=tn_lvgl_widgets();
 bool safe=visible_parent&&!native_has_flag(visible_parent,TIO_STOCK_OBJ_FLAG_HIDDEN)&&!inside&&focus_screen_on()&&widgets.idle(widgets.ctx);
#if defined(TD_STOCK_10722) && TD_STOCK_10722
 if(safe)(void)fm_tiles_apply(app);
 line_sync(app);
 if(!c||c->closing||!c->view.root)return;
 TTVisible active;fm_tile_snapshot(&active);FMList list;memset(&list,0,sizeof list);
 int index=(int)*(uint32_t *)((uint8_t *)app+TIO_STOCK_MENU_SELECTED);
 if(!fm_list_read(app,&layout,active.ids,active.count,&list)||index<0||index>=list.count||!c->enabled||inside||
    c->desired_rows==TML_CAROUSEL||!visible_parent||native_has_flag(visible_parent,TIO_STOCK_OBJ_FLAG_HIDDEN)){
  (void)fm_view_list(&c->view,NULL);c->selection=-1;return;}
 if(!fm_view_list(&c->view,&list))return;
 if(c->relabel||c->view.selected<0){c->relabel=false;c->selection=-1;}
 if(!widgets.idle(widgets.ctx))return;
#else
 if(safe){(void)fm_tiles_apply(app);if(c&&!c->closing&&c->view.root){TTVisible active;fm_tile_snapshot(&active);if(!fm_view_tiles(&c->view,&active))return;if(c->view.selected<0)c->selection=-1;}}
 if(!c||c->closing||!c->view.root)return;
 if(c->relabel){c->relabel=false;c->selection=-1;fm_view_suspend(&c->view);for(int i=TIO_STOCK_ITEMS;i<TIO_MENU_ITEMS;i++)m8_refresh_tile_label(app,i);}
 void *parent=ptr(app,TIO_STOCK_MENU_ROOT);bool show=c->enabled&&parent&&!native_has_flag(parent,TIO_STOCK_OBJ_FLAG_HIDDEN)&&!inside&&stock_matches(app);
 if(!show){c->view.api.visible(c->view.api.ctx,c->view.root,false);c->selection=-1;fm_view_suspend(&c->view);return;}
#endif
 if(!focus_screen_on())return; /* Never repaint or wake a sleeping panel. */
 if(c->view.rows!=c->desired_rows){if(!fm_view_rows(&c->view,c->desired_rows))return;c->selection=-1;}
#if defined(TD_STOCK_10722) && TD_STOCK_10722
 uint32_t now=stream_tick();if((uint32_t)(now-c->refreshed)>=1000)c->view.dirty=true;
#else
 int index=(int)*(uint32_t *)((uint8_t *)app+TIO_STOCK_MENU_SELECTED);if(index<0||index>=(int)fm_tile_count())return;uint32_t now=stream_tick();
#endif
 if(index==c->selection&&(uint32_t)(now-c->refreshed)<1000){(void)fm_view_step(&c->view,now);return;}
 void *mon=nav_monitors(),*sys=mon?fm_system(mon):NULL,*battery=mon?fm_battery_monitor(mon):NULL;
 int64_t local=sys?fm_local_time(sys):0;int level=battery?fm_battery_level(battery):-1;
 if(!live_sync(c,app,index,now))return;   /* before the redraw, so the line and the focus change in one frame */
 if(fm_view_update(&c->view,index,local,level,now)){c->selection=index;c->refreshed=now;if(c->view.moving)stream_timer_period(c->timer,16);}
}
void fm_show(void *app){TNNavSlot *s=slot(app);if(!s)return;FMControl *c=s->quad;
#if defined(TD_STOCK_10722) && TD_STOCK_10722
 unsigned rows=fm_menu_rows();if(rows==TML_CAROUSEL){if(c)fm_destroy(app);line_open(app);return;}
 line_close(s);
 void *vm=tio_view_manager(),*parent=ptr(vm,TIO_STOCK_MANAGER_ROOT);
 if(ptr(vm,TIO_STOCK_MANAGER_MENU)!=app||!parent||tio_lv_obj_get_width(parent)<540||tio_lv_obj_get_height(parent)<220){
  fm_hide(app);m8_grid_parent_refused();return;}
#endif
 if(!c){TNWidgets api=tn_lvgl_widgets();if(!api.idle(NULL)||!room())return;c=stream_memalign(64,sizeof *c);if(!c)return;memset(c,0,sizeof *c);c->app=app;c->selection=-1;
#if defined(TD_STOCK_10722) && TD_STOCK_10722
  if(!fm_view_open(&c->view,&api,parent,attach_deleted,c,&grid_ops,app)){stream_free(c);return;}
  c->desired_rows=rows;
#else
  if(!fm_view_open(&c->view,&api,ptr(app,TIO_STOCK_MENU_ROOT),attach_deleted,c)){stream_free(c);return;}
  c->desired_rows=fm_menu_rows();TTVisible active;fm_tile_snapshot(&active);(void)fm_view_tiles(&c->view,&active);
#endif
  for(unsigned i=0;i<FM_CELLS;i++)menu_text_align(c->view.labels[i],2,0);
  menu_text_align(c->view.line,2,0);menu_text_align(c->view.battery,3,0);menu_text_align(c->view.name,2,0); /* battery right-aligned to the core edge, focused name centred in band B */
  c->timer=stream_timer_create(tick,100,c);if(!c->timer){fm_view_close(&c->view);stream_free(c);return;}
  s->quad=c;
 }
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
 /* Back to tick()'s active rate: while hidden the timer ran at 1000 ms, so a refused first draw would otherwise
  * wait for that slow tick before its retry. This does not repeat tick()'s page-open and screen-off test; in those
  * cases fm_sync draws nothing and the next tick() sets 1000 ms again. */
#endif
#if defined(TD_STOCK_10722) && TD_STOCK_10722
 /* Resume the active rate; while enabled and awake even an open page is checked within 100 ms. */
 c->desired_rows=rows;
#endif
 c->enabled=true;stream_timer_period(c->timer,c->view.moving?16:100);fm_sync(app);
}
void fm_hide(void *app){TNNavSlot *s=slot(app);FMControl *c=s?s->quad:NULL;
#if defined(TD_STOCK_10722) && TD_STOCK_10722
 if(s)line_close(s);
#endif
 if(c){c->enabled=false;c->selection=-1;fm_view_suspend(&c->view);if(c->view.root)c->view.api.visible(c->view.api.ctx,c->view.root,false);}}
#if defined(TD_STOCK_10722) && TD_STOCK_10722
void fm_destroy(void *app){TNNavSlot *s=slot(app);if(s)line_close(s);FMControl *c=s?s->quad:NULL;if(!c)return;fm_view_detach(&c->view);
 s->quad=NULL;c->app=NULL;c->closing=true;c->enabled=false;(void)dispose(c);}
#else
void fm_destroy(void *app){TNNavSlot *s=slot(app);FMControl *c=s?s->quad:NULL;if(!c)return;s->quad=NULL;c->app=NULL;c->closing=true;c->enabled=false;(void)dispose(c);/* idle: remove our child now; busy: parent callback + deferred retirement */}
#endif
/* Knob step state (the int32 remainder of the gesture) lives in the heap controller next to the view (the owner tail and .bss are fixed). No controller, no state. */
int fm_wheel_step(void *app,int index,int count,int delta,uint32_t now){TNNavSlot *s=slot(app);FMControl *c=s?s->quad:NULL;return c&&!c->closing?tio_menu_wheel_step(&c->step,index,count,delta,now,tio_knob_detent()):FM_STEP_NO_CONTROL;}
