#include "../common-v1/tio_text.h"
#include "menu_tiles.h"
#include "../common-v1/menu_wheel.h"
#include "../menu-grid-v2/tile_native.h"
#include "../diagnostics-v1/runtime_native.h"
#include "../menu-grid-v2/menu_config.h"
#include "../camera-v1/camera_native.h"
#include "../app-runtime-v1/app_service.h"
/* STRIX 1.0.5.5 TMG4. Native carousel has 9..14 visible canonical tiles.
 * The runtime map retains all eight stock targets and mandatory Camera.
 * Native wheel spring, direction, snap and hide/show are retained. All functions
 * run on the existing Launcher/LVGL executor. No new timers or global RAM.
 */
#include "../navigation-runtime-v1/menu9.h"
#include "../menu8-renderer.h"
#include "music_service.h"
#include "../focus-v1/focus_service.h"
#include "../focus-v1/focus_menu.h"
#include "../diagnostics-v1/diagnostics_service.h"
#if TIO_BOARD
#include "../board-emu-v2/tb_select.h"   /* Board stage 4b: tb_note_app (the name map and the setter's guard) */
extern bool tb_guard_on(void);   /* TMG23 (R2): the board is on this boot (board-emu-v2/tb_guard.c) */
#endif
#if TIO_DISPLAY_RUNTIME
#include "../display-runtime-v1/native_display_file.h"
#define m8_page_open tdp_native_open
#define m8_page_retire tdp_native_retire
#define m8_page_knob tdp_native_knob
#else
#define m8_page_open tio_native_page_open
#define m8_page_retire tio_native_page_retire
#define m8_page_knob(page,delta,press) ((void)(page),(void)(delta),(void)(press))
#endif
extern const M8RenderAPI m8_native_api;
extern void *stock_ctor(void *);
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
extern void stock_show(void *),stock_hide(void *),stock_destroy(void *),stock_wheel(void *,int);
extern bool stock_event(void *,void *);
extern void stock_names(void *),stock_dots(void *),stock_delete_dots(void *),stock_lottie(void *);
extern const char *stock_app_id(int);
extern void stock_refresh_label(void *,int);
extern void stock_message(void *,const TIONativeMessage *);
extern void native_unregister_wheel(void *),native_snap(void *),native_report_activity(void);
#else
/* 1.0.7.22 (port-1 step 4b, ruling R6): only the four entry trampolines and the message trampoline stay. The knob
 * listener lives in stock's motion controller, and stock's own hide, event and destroy unregister it; another call is
 * not a no-op there (port-1 menu8-carousel-check F6), so the hooks below make none. */
extern void stock_show(void *),stock_hide(void *),stock_destroy(void *);
extern bool stock_event(void *,void *);
extern void stock_message(void *,const TIONativeMessage *);
extern void native_report_activity(void);
static inline void native_unregister_wheel(void *app){(void)app;}
#endif
extern bool native_wake_overlay(void),native_has_flag(void *,uint32_t);
extern unsigned native_event_code(void *),native_event_key(void *);
extern void *native_label_create(void *);
extern void native_label_text(void *,const char *),native_text_color(void *,uint32_t,uint32_t);
extern void native_align(void *,int,int,int),native_log(unsigned,unsigned,unsigned,unsigned,const char *,...);
extern void *tio_lv_obj_create_ex(void *,uint32_t);
extern void tio_lv_obj_delete(void *),tio_lv_obj_set_size(void *,int,int);
extern void tio_lv_obj_add_flag(void *,uint32_t),tio_lv_obj_remove_flag(void *,uint32_t);
extern void tio_lv_obj_set_style_bg_color(void *,uint32_t,uint32_t);
extern void tio_lv_obj_set_style_bg_opa(void *,uint8_t,uint32_t);
extern void tio_lv_obj_set_style_border_width(void *,int,uint32_t);
extern void tio_lv_obj_set_style_radius(void *,int,uint32_t);
extern void menu_remove_styles(void *),menu_opa(void *,uint8_t,uint32_t);
extern void menu_translate(void *,int,uint32_t),menu_lottie_frame(void *,int);
extern void *menu_font(int,int);
extern void menu_text_font(void *,void *,uint32_t),menu_text_align(void *,int,uint32_t);
extern uint32_t stream_tick(void);
extern int stream_queue_send(unsigned,const TIONativeMessage *);

/* The one way to the module's tail: NULL unless the constructor's check armed this menu (menu9.h). Every caller checks it. */
static M8NativeTail *tail(void *app){return m8_tail(app);}
static TNNavSlot *slot(void *app){M8NativeTail *t=tail(app);return t?t->navigation:NULL;}
static TMMusicSlot *music(void *app){return slot(app)?slot(app)->music:NULL;}
static TFSlot *focus(void *app){return slot(app)?slot(app)->focus:NULL;}
static TCSlot *camera_slot(void *app){return slot(app)?slot(app)->camera:NULL;}
static TAPMenu *apps(void *app){return slot(app)?slot(app)->apps:NULL;}
static void *ptr(void *app,unsigned off){return *(void **)((uint8_t *)app+off);}
static uint32_t *word(void *app,unsigned off){return (uint32_t *)((uint8_t *)app+off);}
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
static bool byte(void *app,unsigned off){return *((uint8_t *)app+off)!=0;}
static int clamp(int v,int lo,int hi){return v<lo?lo:v>hi?hi:v;}
#endif
static void trace(unsigned e,unsigned r){native_log(1,0,0,0,"[TurboMenu8] event=%u result=%u",e,r);}
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
_Static_assert(TIO_STOCK_ITEMS==TIO_STOCK_MENU_TILES,"the module's stock tiles are stock's menu tiles");
_Static_assert(TIO_STOCK_LAST_FRAME==TIO_STOCK_MENU_FIRST_FRAME+TIO_STOCK_MENU_FRAMES_PER_TILE*(TIO_STOCK_MENU_TILES-1),
               "the cross-fade starts at stock's own rest frame for its last tile");
static bool eligible(void *app){
  void *root=ptr(app,TIO_STOCK_MENU_ROOT);
  return root && ptr(app,TIO_STOCK_MENU_LOTTIE) && byte(app,TIO_STOCK_MENU_ACTIVE) && !byte(app,TIO_MENU_EXTERNAL_ACTION_OFFSET) &&
    !native_has_flag(root,TIO_STOCK_OBJ_FLAG_HIDDEN) && !native_wake_overlay();
}
static void hidden(void *obj,bool hide){if(obj)m8_native_api.hidden(obj,hide);}
#endif
static void retire(void *app){
  M8NativeTail *t=tail(app);if(!t)return;
  if(t->page)m8_page_retire(t->page);
  t->page=NULL;
}
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
static void clean_style(void *obj){
  menu_remove_styles(obj);
  tio_lv_obj_remove_flag(obj,2);tio_lv_obj_remove_flag(obj,16);
}
static void *block(void *parent,int w,int h,int x,int y){
  void *o=tio_lv_obj_create_ex(parent,0);if(!o)return NULL;
  clean_style(o);tio_lv_obj_set_size(o,w,h);
  tio_lv_obj_set_style_bg_color(o,0x00ff00,0);
  tio_lv_obj_set_style_bg_opa(o,255,0);native_align(o,1,x,y);return o;
}
/* Assembler entry shims preserve r1-r3: stock callers use whole-unit register
 * knowledge beyond ordinary AAPCS (snap keeps a frame in r2 across this call). */
int m8_impl_frame_start(int index){return tio_frame_start(index);}
int m8_impl_frame_index(int frame){return tio_frame_index(frame);}
/* The seven replacement hooks (frame_start, frame_index, label_frame, label_index, indicator, frame, render_slide) have
 * no stock body to fall back to: on an unarmed menu the five that touch the object return at once and read or write
 * no stock field. Stock's own frame function is what sets the carousel's lottie frame, its label and its dots, so on an
 * unarmed menu those three stop updating: the wheel still moves the selection, but the carousel does not animate. */
void m8_hook_render_slide(void *app){
 if(!tail(app))return;
 float value=*(float *)((uint8_t *)app+TIO_MENU_SCROLL_POSITION_OFFSET);
 (void)m8_hook_frame(app,tio_slide_frame(value,fm_tile_count()));
}
#endif
/* The launcher's current menu: launcher -> manager -> menu. NULL when any link is missing. */
static void *manager_menu(void){
 void *manager=tio_view_manager();
 return manager?ptr(manager,TIO_STOCK_MANAGER_MENU):NULL;
}
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
/* Stock asks for the id of the manager's menu's selected item, and passes only the index. The hook finds that menu the
 * same way. When it finds a menu and that menu is unarmed, stock's own lookup answers, with no tile map applied. When
 * the chain names no menu, the module answers as it always has, so an armed menu never depends on the chain. */
const char *m8_hook_app_id(int index){
 void *menu=manager_menu();
 if(menu&&!tail(menu))return stock_app_id(index);
 if(index<0)return "";index=(int)fm_tile_id((unsigned)index);
 static const char *const ids[]={"TurboDisplay","TurboNavigation","TurboMusic","TurboFocus","TurboApps","TurboCamera"};
 if(index>=TIO_STOCK_ITEMS&&index<TIO_MENU_ITEMS)return ids[index-TIO_STOCK_ITEMS];
 return index>=0&&index<TIO_STOCK_ITEMS?stock_app_id(index):"";
}
void m8_hook_names(void *app){unsigned lang=tio_lang();if(!tail(app)){stock_names(app);return;}
  {TCSlot *e=camera_slot(app);if(e&&!e->row&&ptr(app,TIO_STOCK_MENU_ROOT)){e->row=tio_lv_obj_create_ex(ptr(app,TIO_STOCK_MENU_ROOT),0);if(e->row){clean_style(e->row);tio_lv_obj_set_size(e->row,260,26);native_align(e->row,5,0,-60);hidden(e->row,true);e->label=native_label_create(e->row);if(e->label){clean_style(e->label);native_label_text(e->label,tio_text(TT_TILE_CAMERA,lang));void *f=menu_font(20,0);if(f)menu_text_font(e->label,f,0);native_text_color(e->label,0x00ff00,0);menu_text_align(e->label,2,0);tio_lv_obj_set_size(e->label,260,26);native_align(e->label,9,0,0);}}}}
  TAPMenu *a=apps(app);if(a&&!a->row&&ptr(app,TIO_STOCK_MENU_ROOT)){a->row=tio_lv_obj_create_ex(ptr(app,TIO_STOCK_MENU_ROOT),0);if(a->row){clean_style(a->row);tio_lv_obj_set_size(a->row,260,26);native_align(a->row,5,0,-60);hidden(a->row,true);a->label=native_label_create(a->row);if(a->label){clean_style(a->label);native_label_text(a->label,tio_text(TT_TILE_APPS,lang));void *f=menu_font(20,0);if(f)menu_text_font(a->label,f,0);native_text_color(a->label,0x00ff00,0);menu_text_align(a->label,2,0);tio_lv_obj_set_size(a->label,260,26);native_align(a->label,9,0,0);}}}
  stock_names(app);M8NativeTail *t=tail(app);
  if(!t || t->row || !ptr(app,TIO_STOCK_MENU_ROOT))return;
  void *row=tio_lv_obj_create_ex(ptr(app,TIO_STOCK_MENU_ROOT),0);if(!row){t->errors|=1;return;}
  clean_style(row);tio_lv_obj_set_size(row,260,26);native_align(row,5,0,-60);
  hidden(row,true);
  void *label=native_label_create(row);
  if(!label){tio_lv_obj_delete(row);t->errors|=1;return;}
  clean_style(label);native_label_text(label,tio_text(TT_TILE_DISPLAY,lang));
  void *font=menu_font(20,0);if(font)menu_text_font(label,font,0);
  native_text_color(label,0x00ff00,0);menu_text_align(label,2,0);
  tio_lv_obj_set_size(label,260,26);native_align(label,9,0,0);
  t->row=row;t->label=label;trace(30,8);
  TNNavSlot *s=slot(app);if(!s)return;
  s->row=tio_lv_obj_create_ex(ptr(app,TIO_STOCK_MENU_ROOT),0);if(!s->row)return;
  clean_style(s->row);tio_lv_obj_set_size(s->row,260,26);native_align(s->row,5,0,-60);hidden(s->row,true);
  s->label=native_label_create(s->row);if(!s->label)return;
  clean_style(s->label);native_label_text(s->label,tio_text(TT_TILE_NAVIGATION,lang));
  if(font)menu_text_font(s->label,font,0);native_text_color(s->label,0x00ff00,0);menu_text_align(s->label,2,0);
  tio_lv_obj_set_size(s->label,260,26);native_align(s->label,9,0,0);
  TMMusicSlot *m=music(app);if(!m)return;
  m->row=tio_lv_obj_create_ex(ptr(app,TIO_STOCK_MENU_ROOT),0);if(!m->row)return;
  clean_style(m->row);tio_lv_obj_set_size(m->row,260,26);native_align(m->row,5,0,-60);hidden(m->row,true);
  m->label=native_label_create(m->row);if(!m->label)return;
  clean_style(m->label);native_label_text(m->label,tio_text(TT_TILE_MUSIC,lang));
  if(font)menu_text_font(m->label,font,0);native_text_color(m->label,0x00ff00,0);menu_text_align(m->label,2,0);
  tio_lv_obj_set_size(m->label,260,26);native_align(m->label,9,0,0);
  TFSlot *f=focus(app);if(!f)return;f->row=tio_lv_obj_create_ex(ptr(app,TIO_STOCK_MENU_ROOT),0);if(!f->row)return;
  clean_style(f->row);tio_lv_obj_set_size(f->row,260,26);native_align(f->row,5,0,-60);hidden(f->row,true);
  f->label=native_label_create(f->row);if(!f->label)return;clean_style(f->label);native_label_text(f->label,tio_text(TT_TILE_FOCUS,lang));
  if(font)menu_text_font(f->label,font,0);native_text_color(f->label,0x00ff00,0);menu_text_align(f->label,2,0);tio_lv_obj_set_size(f->label,260,26);native_align(f->label,9,0,0);
}
#endif
void m8_refresh_tile_label(void *app,int index){unsigned lang=tio_lang();
  if(index==TIO_TILE_CAMERA){if(camera_slot(app)&&camera_slot(app)->label)native_label_text(camera_slot(app)->label,tio_text(TT_TILE_CAMERA,lang));return;}
  if(index==TIO_TILE_APPS){if(apps(app)&&apps(app)->label)native_label_text(apps(app)->label,tio_text(TT_TILE_APPS,lang));return;}
  if(index==TIO_TILE_FOCUS){if(focus(app)&&focus(app)->label)native_label_text(focus(app)->label,tio_text(TT_TILE_FOCUS,lang));return;}
  if(index==TIO_TILE_MUSIC){if(music(app)&&music(app)->label)native_label_text(music(app)->label,tio_text(TT_TILE_MUSIC,lang));return;}
  if(index==TIO_TILE_NAVIGATION){if(slot(app)&&slot(app)->label)native_label_text(slot(app)->label,tio_text(TT_TILE_NAVIGATION,lang));return;}
  if(index==TIO_TILE_DISPLAY){M8NativeTail *t=tail(app);if(t&&t->label)native_label_text(t->label,tio_text(TT_TILE_DISPLAY,lang));return;}
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
  if(index>=0 && index<TIO_STOCK_ITEMS)stock_refresh_label(app,index);
#endif
}
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
void m8_hook_refresh_label(void *app,int rank){
  if(rank<0)return;
  if(!tail(app)){if(rank<(int)TIO_STOCK_MENU_TILES)stock_refresh_label(app,rank);return;}
  m8_refresh_tile_label(app,(int)fm_tile_id((unsigned)rank));
}
void m8_hook_delete_dots(void *app){
  /* Stock deletes the common parent, including the module's dots. */
  M8NativeTail *t=tail(app);if(!t){stock_delete_dots(app);return;}
  if(camera_slot(app))camera_slot(app)->dot=NULL;
  t->dot=NULL;if(slot(app))slot(app)->dot=NULL;if(music(app))music(app)->dot=NULL;if(focus(app))focus(app)->dot=NULL;if(apps(app))apps(app)->dot=NULL;stock_delete_dots(app);
}
void m8_hook_dots(void *app){
 stock_dots(app);M8NativeTail *t=tail(app);if(!t)return;void *parent=ptr(app,TIO_STOCK_MENU_DOTS_PARENT);if(!parent)return;
 TNNavSlot *n=slot(app);TMMusicSlot *m=music(app);TFSlot *f=focus(app);TAPMenu *a=apps(app);TCSlot *c=camera_slot(app);
 void **dots[]={&t->dot,n?&n->dot:NULL,m?&m->dot:NULL,f?&f->dot:NULL,a?&a->dot:NULL,c?&c->dot:NULL};
 for(unsigned k=0;k<6;k++)if(dots[k]&&!*dots[k]){
   *dots[k]=block(parent,4,4,0,0);if(!*dots[k]){t->errors|=2;continue;}
   native_align(*dots[k],0,0,0);tio_lv_obj_set_style_bg_opa(*dots[k],127,0);
 }
}
void m8_hook_lottie(void *app){
  if(!tail(app)){stock_lottie(app);return;}
  {TCSlot *e=camera_slot(app);if(e&&!e->icon&&ptr(app,TIO_STOCK_MENU_ROOT)){e->icon=tio_lv_obj_create_ex(ptr(app,TIO_STOCK_MENU_ROOT),0);if(e->icon){clean_style(e->icon);tio_lv_obj_set_size(e->icon,65,65);native_align(e->icon,2,0,52);hidden(e->icon,true);const int lines[][4]={{48,3,8,18},{48,3,8,50},{3,35,8,18},{3,35,53,18},{25,3,20,10},{3,10,20,10},{3,10,43,10},{20,3,23,27},{20,3,23,42},{3,18,23,27},{3,18,40,27}};for(unsigned i=0;i<sizeof lines/sizeof *lines;i++)if(!block(e->icon,lines[i][0],lines[i][1],lines[i][2],lines[i][3])){tio_lv_obj_delete(e->icon);e->icon=NULL;break;}}}}
  TAPMenu *a=apps(app);if(a&&!a->icon&&ptr(app,TIO_STOCK_MENU_ROOT)){a->icon=tio_lv_obj_create_ex(ptr(app,TIO_STOCK_MENU_ROOT),0);if(a->icon){clean_style(a->icon);tio_lv_obj_set_size(a->icon,65,65);native_align(a->icon,2,0,52);hidden(a->icon,true);for(unsigned i=0;i<4;i++)if(!block(a->icon,18,18,10+25*(i%2),10+25*(i/2))){tio_lv_obj_delete(a->icon);a->icon=NULL;break;}}}
  stock_lottie(app);M8NativeTail *t=tail(app);
  if(!t || t->icon || !ptr(app,TIO_STOCK_MENU_ROOT))return;
  void *icon=tio_lv_obj_create_ex(ptr(app,TIO_STOCK_MENU_ROOT),0);if(!icon){t->errors|=4;return;}
  clean_style(icon);tio_lv_obj_set_size(icon,65,65);native_align(icon,2,0,52);
  hidden(icon,true);
  /* Small native LVGL picture-frame glyph; no PNG decode buffer or asset-pack
   * mutation. All children are owned and destroyed with icon. */
  const int rects[][4]={{55,3,5,8},{55,3,5,54},{3,49,5,8},{3,49,57,8},
    {8,8,42,17},{5,6,13,43},{5,12,18,37},{5,19,23,30},{5,12,28,37},
    {5,7,33,42},{5,13,38,36},{5,7,43,42},{6,4,48,45}};
  for(unsigned i=0;i<sizeof rects/sizeof *rects;i++){
    if(!block(icon,rects[i][0],rects[i][1],rects[i][2],rects[i][3])){
      tio_lv_obj_delete(icon);t->errors|=4;return;
    }
  }
  t->icon=icon;
  TNNavSlot *s=slot(app);if(!s||s->icon)return;
  s->icon=tio_lv_obj_create_ex(ptr(app,TIO_STOCK_MENU_ROOT),0);if(!s->icon)return;
  clean_style(s->icon);tio_lv_obj_set_size(s->icon,65,65);native_align(s->icon,2,0,52);hidden(s->icon,true);
  /* Built-in upward navigation arrow, no shared animation/resource mutation. */
  const int arrow[][4]={{7,43,29,18},{9,7,25,12},{9,7,20,17},{9,7,15,22},{9,7,34,17},{9,7,39,22}};
  for(unsigned i=0;i<sizeof arrow/sizeof *arrow;i++)if(!block(s->icon,arrow[i][0],arrow[i][1],arrow[i][2],arrow[i][3])){tio_lv_obj_delete(s->icon);s->icon=NULL;break;}
  TMMusicSlot *m=music(app);if(!m)return;m->icon=tio_lv_obj_create_ex(ptr(app,TIO_STOCK_MENU_ROOT),0);if(!m->icon)return;
  clean_style(m->icon);tio_lv_obj_set_size(m->icon,65,65);native_align(m->icon,2,0,52);hidden(m->icon,true);
  const int notes[][4]={{5,40,20,10},{5,34,48,6},{29,5,20,6},{12,8,12,46},{12,8,40,36}};
  for(unsigned i=0;i<sizeof notes/sizeof *notes;i++)if(!block(m->icon,notes[i][0],notes[i][1],notes[i][2],notes[i][3])){tio_lv_obj_delete(m->icon);m->icon=NULL;break;}
  TFSlot *f=focus(app);if(!f)return;f->icon=tio_lv_obj_create_ex(ptr(app,TIO_STOCK_MENU_ROOT),0);if(!f->icon)return;clean_style(f->icon);tio_lv_obj_set_size(f->icon,65,65);native_align(f->icon,2,0,52);hidden(f->icon,true);
  const int tomato[][4]={{34,3,15,15},{44,3,10,20},{3,28,8,23},{3,28,54,23},{44,3,10,51},{34,3,15,56},{3,18,31,25},{14,3,31,40},{4,10,30,5},{13,3,22,10},{13,3,32,8}};
  for(unsigned i=0;i<sizeof tomato/sizeof *tomato;i++)if(!block(f->icon,tomato[i][0],tomato[i][1],tomato[i][2],tomato[i][3])){tio_lv_obj_delete(f->icon);f->icon=NULL;break;}
}
static void *turbo_row(void *app,unsigned i){
 if(i==TIO_TILE_DISPLAY)return tail(app)?tail(app)->row:NULL;
 if(i==TIO_TILE_NAVIGATION)return slot(app)?slot(app)->row:NULL;
 if(i==TIO_TILE_MUSIC)return music(app)?music(app)->row:NULL;
 if(i==TIO_TILE_FOCUS)return focus(app)?focus(app)->row:NULL;
 if(i==TIO_TILE_APPS)return apps(app)?apps(app)->row:NULL;
 if(i==TIO_TILE_CAMERA)return camera_slot(app)?camera_slot(app)->row:NULL;
 return i<TIO_STOCK_ITEMS?ptr(app,TIO_STOCK_MENU_ROWS+sizeof(uint32_t)*i):NULL;
}
static void *turbo_dot(void *app,unsigned i){
 if(i==TIO_TILE_DISPLAY)return tail(app)?tail(app)->dot:NULL;
 if(i==TIO_TILE_NAVIGATION)return slot(app)?slot(app)->dot:NULL;
 if(i==TIO_TILE_MUSIC)return music(app)?music(app)->dot:NULL;
 if(i==TIO_TILE_FOCUS)return focus(app)?focus(app)->dot:NULL;
 if(i==TIO_TILE_APPS)return apps(app)?apps(app)->dot:NULL;
 if(i==TIO_TILE_CAMERA)return camera_slot(app)?camera_slot(app)->dot:NULL;
 return i<TIO_STOCK_ITEMS?ptr(app,TIO_STOCK_MENU_DOTS+sizeof(uint32_t)*i):NULL;
}
static void *turbo_icon(void *app,unsigned k){
 M8NativeTail *t=tail(app);
 void *icons[]={t?t->icon:NULL,slot(app)?slot(app)->icon:NULL,music(app)?music(app)->icon:NULL,
   focus(app)?focus(app)->icon:NULL,apps(app)?apps(app)->icon:NULL,camera_slot(app)?camera_slot(app)->icon:NULL};
 return k<6?icons[k]:NULL;
}
void m8_hook_label_frame(void *app,int frame){
  if(!tail(app))return;
  frame=clamp(frame,0,30*(int)fm_tile_count()-1);
  for(unsigned i=0;i<TIO_MENU_ITEMS;i++){
    void *row=turbo_row(app,i);
    if(!row)continue;
    unsigned rank=fm_tile_rank(i);if(rank==255){hidden(row,true);continue;}
    int d=frame-m8_hook_frame_start((int)rank),distance=d<0?-d:d;
    if(distance>=30){hidden(row,true);continue;}
    hidden(row,false);menu_opa(row,(uint8_t)(255*(30-distance)/30),0);
    menu_translate(row,-55*d/30,0);
  }
  *word(app,TIO_STOCK_MENU_LABEL_INDEX)=(uint32_t)m8_hook_frame_index(frame);fm_sync(app);
}
void m8_hook_label_index(void *app,int index){if(!tail(app))return;m8_hook_label_frame(app,m8_hook_frame_start(index));}
void m8_hook_indicator(void *app,int frame,int previous){
  (void)previous;if(!tail(app)||!ptr(app,TIO_STOCK_MENU_DOTS_PARENT))return;
  frame=clamp(frame,15,30*(int)fm_tile_count()-15);
  for(unsigned i=0;i<TIO_MENU_ITEMS;i++){
    void *dot=turbo_dot(app,i);if(!dot)continue;hidden(dot,i>=fm_tile_count());if(i>=fm_tile_count())continue;
    int d=frame-m8_hook_frame_start((int)i);if(d<0)d=-d;
    int weight=30-clamp(d,0,30);
    tio_lv_obj_set_size(dot,4+(8*weight+15)/30,4);
    tio_lv_obj_set_style_bg_opa(dot,(uint8_t)(127+(128*weight+15)/30),0);
  }
}
bool m8_hook_frame(void *app,int frame){
  if(!tail(app))return false;
  void *lottie=ptr(app,TIO_STOCK_MENU_LOTTIE);if(!lottie || frame<0 || frame>30*(int)fm_tile_count()-1)return false;
  int previous=(int)*word(app,TIO_STOCK_MENU_FRAME);
  if(previous==frame)return false;
  *word(app,TIO_STOCK_MENU_FRAME)=(uint32_t)frame;
  /* Native resource contains only eight icons. Never feed it a ninth frame
   * segment: cross-fade its final stable frame with our LVGL glyph. */
  int mix=clamp(frame-TIO_STOCK_LAST_FRAME,0,30);
  menu_lottie_frame(lottie,frame<=TIO_STOCK_LAST_FRAME?frame:TIO_STOCK_LAST_FRAME);
  menu_opa(lottie,(uint8_t)(255*(30-mix)/30),0);
  for(unsigned k=0;k<6;k++){
    void *icon=turbo_icon(app,k);unsigned rank=fm_tile_rank(k+TIO_TILE_DISPLAY);int part=rank==255?0:tio_tile_mix(frame,rank-TIO_STOCK_ITEMS);
    int weight=rank==255?0:rank+1==fm_tile_count()?part:tio_tile_weight(frame,rank-TIO_STOCK_ITEMS);
    if(icon){hidden(icon,weight==0);menu_opa(icon,(uint8_t)(255*weight/30),0);menu_translate(icon,55*(30-part)/30,0);}
  }
  m8_hook_indicator(app,frame,previous);fm_sync(app);return true;
}
#endif
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
/* Size check and arming, right after the real constructor on the block port_allocate_menu pre-filled:
 * (a) every word past the stock object still holds the fill, so the constructor wrote nothing there;
 * (b) the constructor's -1 label index is where stock_layout.h says;
 * (c) the motion count holds the module's item count, so the carousel count edit ran and the motion state is where
 *     stock_layout.h says.
 * All three: arm the tail and create the module slots. Any check failed: the menu stays unarmed. If (c) passed, the
 * count it read proves where the motion count is, so give stock's motion its own item count back, whatever (a) and (b)
 * say, and write nothing else. If (c) failed, write nothing at all.
 * An unarmed menu is not plain stock: the stock-backed hooks below call stock, but the seven replacement hooks have no
 * stock body, so the carousel's lottie, label and dots do not update (see the note above m8_hook_render_slide). */
void *m8_hook_ctor(void *app){
  stock_ctor(app);
  unsigned failed=(m8_tail_fill_intact(app)?0u:1u)|(*word(app,TIO_STOCK_MENU_LABEL_INDEX)==UINT32_MAX?0u:2u)|
    (*word(app,TIO_STOCK_MENU_MOTION+TIO_STOCK_MOTION_COUNT)==TIO_MENU_ITEMS?0u:4u);
  if(failed){
    if(!(failed&4u))*word(app,TIO_STOCK_MENU_MOTION+TIO_STOCK_MOTION_COUNT)=TIO_STOCK_MENU_TILES;
    trace(141,failed);return app;
  }
  m8_tail_arm(app);M8NativeTail *t=tail(app);
  t->navigation=tn_slot_create(app);
  if(slot(app)){slot(app)->music=tm_slot_create(app);slot(app)->focus=tf_slot_create(app);slot(app)->apps=tap_menu_create(app);slot(app)->camera=tc_slot_create(app);}
  trace(140,0);
  return app;
}
#else
/* 1.0.7.22 (port-1 step 4b, ruling R5). Size check and arming, right after the real constructor on the block
 * port_allocate_menu pre-filled:
 * (a) every word past the stock object still holds the fill, so the constructor wrote nothing there;
 * (b) the word the constructor leaves at -1 is -1 where stock_layout.h says (TIO_STOCK_MENU_CTOR_MARK);
 * (c) the motion state's item count is the constructor's own (TIO_STOCK_MENU_CTOR_COUNT), so the motion state is where
 *     stock_layout.h says. There is no count edit on 1.0.7.22: stock sets the count from its own tile list later.
 * All three: arm the tail and create the module slots. Any check failed: write nothing, and the menu stays stock's
 * alone (no hook below touches an unarmed menu beyond calling stock). */
void *m8_hook_ctor(void *app){
  stock_ctor(app);
  unsigned failed=(m8_tail_fill_intact(app)?0u:1u)|(*word(app,TIO_STOCK_MENU_CTOR_MARK)==UINT32_MAX?0u:2u)|
    (*word(app,TIO_STOCK_MENU_MOTION+TIO_STOCK_MOTION_COUNT)==TIO_STOCK_MENU_CTOR_COUNT?0u:4u);
  if(failed){trace(141,failed);return app;}
  m8_tail_arm(app);M8NativeTail *t=tail(app);
  t->navigation=tn_slot_create(app);
  if(slot(app)){slot(app)->music=tm_slot_create(app);slot(app)->focus=tf_slot_create(app);slot(app)->apps=tap_menu_create(app);slot(app)->camera=tc_slot_create(app);}
  trace(140,0);
  return app;
}
#endif
/* An unarmed menu whose canary is broken (overwritten after arming, or by an overrun) logs event 142 once per show,
 * with no state kept; a never-armed menu with its fill intact and a destroyed one log nothing. */
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
void m8_hook_show(void *app){if(!tail(app)){if(m8_tail_canary_broken(app))trace(142,0);stock_show(app);return;}retire(app);stock_show(app);(void)fm_menu_rows();for(int i=TIO_STOCK_ITEMS;i<TIO_MENU_ITEMS;i++)m8_refresh_tile_label(app,i);m8_hook_label_index(app,(int)*word(app,TIO_STOCK_MENU_SELECTED));fm_show(app);}
#else
void m8_hook_show(void *app){if(!tail(app)){if(m8_tail_canary_broken(app))trace(142,0);stock_show(app);return;}retire(app);stock_show(app);(void)fm_menu_rows();fm_tiles_retry(app);(void)fm_tiles_apply(app);fm_show(app);}
#endif
#if defined(TD_STOCK_10722) && TD_STOCK_10722
/* ---- 1.0.7.22, port-1 step 4c (decision D22 (b)): the module tiles live in stock's own app list ----
 * records: every list stock builds (menu build and rebuild, the only two calls of its builder) gets the visible module
 *   tiles appended after stock's records, in the stored order (menu_records.h); an unarmed menu gets stock's list only.
 * rebuild: stock rebuilds its list at every connect and disconnect, when the phone's list arrives and when an app is added
 *   or removed. That deletes every child of the list's root, the open module page too, so with a page up it waits.
 * tile:    after stock draws a module record's tile (its placeholder image), the module's glyph replaces the image.
 * label:   stock asks for each record's label key; a module record answers with its name in the module's language, which
 *   stock's text lookup does not know and so shows as given.
 * launch:  stock's launch by id; a module id opens the module page, any other id goes to stock (after the board note).
 * knob:    stock's knob listener; with a module page up the page takes the knob, otherwise stock moves its list, and past either
 *   end the list goes on at the other. While stock's shortcut chooser covers the page, the page gets nothing.
 * Every hook does stock's work only for an unarmed menu. */
#include "menu_records.h"
#include "../menu-grid-v2/tile_config.h"
#include "../common-v1/knob_fast.h"
_Static_assert(TIO_MENU_ITEMS==M8_RECORD_TILES&&TIO_STOCK_RECORD_BYTES==M8_RECORD_BYTES&&TIO_STOCK_STRING_SHORT_MAX==M8_SHORT_MAX,
               "one record id per module tile; the record and string layout of stock_layout.h");
extern void stock_records(M8Records *),stock_tile(void *,int),stock_knob(int32_t,void *),stock_rebuild(void *),stock_labels(void *),stock_motion_jump(void *,int);
extern const char *stock_label_key(void *,int);
extern bool stock_launch_id(const char *);
extern void *port_stock_new(size_t);
extern void port_stock_delete(void *);
extern void *stock_chooser(void);   /* stock's shortcut chooser, a static object; LVGL thread, as its show and close */
void m8_hook_wheel(void *,int);   /* defined below; no parameter names, so the host drivers' text slices stay put */
static const unsigned m8_tile_text[M8_RECORD_TILES]={TT_TILE_DISPLAY,TT_TILE_NAVIGATION,TT_TILE_MUSIC,TT_TILE_FOCUS,TT_TILE_TUNER,TT_TILE_APPS,TT_TILE_CAMERA};
static M8Records *records(void *app){return (M8Records *)((uint8_t *)app+TIO_STOCK_MENU_RECORDS);}
/* The module tile id of record i of an armed menu, or -1. */
static int tile_of(void *app,int i){
  if(!tail(app)||i<0)return -1;int n=m8_records_count(records(app));
  return i<n?m8_record_tile(records(app)->begin+(size_t)i*TIO_STOCK_RECORD_BYTES):-1;
}
/* True while a module page is up over the armed menu (the page routing of m8_hook_wheel takes the knob then). */
void m8_grid_parent_refused(void){trace(160,0);}
bool m8_page_up(void *app){M8NativeTail *t=tail(app);
  return t&&(tc_native_visible(app)||tap_service_visible(app)||tu_service_visible(app)||tf_slot_visible(focus(app))||tm_slot_visible(music(app))||t->page||tn_slot_visible(slot(app)));}
/* Call sites of stock's record builder (menu build and rebuild), through an asm shim that passes the menu (r4 at both). */
void m8_hook_records(M8Records *out,void *app){
  stock_records(out);if(!tail(app))return;
  fm_list_changing(app);
  (void)fm_menu_rows();TTVisible v;fm_tile_snapshot(&v);(void)fm_tiles_adopt(app,&v);   /* the stored order and hide mask */
  int r=m8_records_append(out,v.ids,v.count,port_stock_new,port_stock_delete);
  if(r<0){tail(app)->errors|=8u;fm_tiles_unadopt(app);}trace(150,r<0?255u:(unsigned)r);
}
/* Asked first at the rebuild's call site (trampolines.S m8_rebuild_shim): true leaves stock's rebuild undone for now. Several
 * rebuilds asked for while a page is up become the one that fm_tiles_apply runs after it, and that one reads the newest
 * list. fm_tiles_apply's own rebuild comes through here too, with no page up. */
bool m8_hook_rebuild_held(void *app){
  if(!tail(app)||!fm_tiles_hold(app,m8_page_up(app)))return false;
  trace(151,0);return true;
}
/* A plain child object, as the 1.0.6.11 carousel made them: no theme style, not clickable, not scrollable. */
static void *plain(void *parent,int w,int h){
  void *o=tio_lv_obj_create_ex(parent,0);if(!o)return NULL;
  menu_remove_styles(o);tio_lv_obj_remove_flag(o,2);tio_lv_obj_remove_flag(o,16);tio_lv_obj_set_size(o,w,h);return o;
}
/* One rect of a glyph: a green block. */
static bool rect(void *parent,int w,int h,int x,int y){
  void *o=plain(parent,w,h);if(!o)return false;
  tio_lv_obj_set_style_bg_color(o,0x00ff00,0);tio_lv_obj_set_style_bg_opa(o,255,0);native_align(o,1,x,y);return true;
}
/* The 1.0.6.11 carousel glyphs (65 x 65), by module tile id. */
static void glyph(void *parent,int k){
  static const int8_t art[][14][4]={
    {{55,3,5,8},{55,3,5,54},{3,49,5,8},{3,49,57,8},{8,8,42,17},{5,6,13,43},{5,12,18,37},{5,19,23,30},{5,12,28,37},{5,7,33,42},{5,13,38,36},{5,7,43,42},{6,4,48,45}},
    {{7,43,29,18},{9,7,25,12},{9,7,20,17},{9,7,15,22},{9,7,34,17},{9,7,39,22}},
    {{5,40,20,10},{5,34,48,6},{29,5,20,6},{12,8,12,46},{12,8,40,36}},
    {{34,3,15,15},{44,3,10,20},{3,28,8,23},{3,28,54,23},{44,3,10,51},{34,3,15,56},{3,18,31,25},{14,3,31,40},{4,10,30,5},{13,3,22,10},{13,3,32,8}},
    {{5,30,18,5},{5,30,42,5},{29,5,18,33},{5,23,30,37},{3,14,9,12},{3,14,53,12}},   /* the tuner: a tuning fork */
    {{18,18,10,10},{18,18,35,10},{18,18,10,35},{18,18,35,35}},
    {{48,3,8,18},{48,3,8,50},{3,35,8,18},{3,35,53,18},{25,3,20,10},{3,10,20,10},{3,10,43,10},{20,3,23,27},{20,3,23,42},{3,18,23,27},{3,18,40,27}}};
  void *g=plain(parent,65,65);if(!g)return;
  native_align(g,2,0,2);
  for(unsigned i=0;i<14&&art[k][i][0];i++)if(!rect(g,art[k][i][0],art[k][i][1],art[k][i][2],art[k][i][3])){tio_lv_obj_delete(g);return;}
}
/* Call site of stock's per-tile builder (r0 = menu, r1 = index, as stock passes them). */
void m8_hook_tile(void *app,int i){
  stock_tile(app,i);int k=tile_of(app,i);if(k<0)return;
  uint8_t *tile=(uint8_t *)ptr(app,TIO_STOCK_MENU_TILE_BEGIN)+(size_t)i*TIO_STOCK_MENU_TILE_BYTES;
  void *obj=ptr(tile,TIO_STOCK_MENU_TILE_OBJ),*image=ptr(tile,TIO_STOCK_MENU_TILE_IMAGE);if(!obj)return;
  if(image)tio_lv_obj_add_flag(image,TIO_STOCK_OBJ_FLAG_HIDDEN);
  glyph(obj,k);   /* a child of stock's tile object: stock deletes it with the tile */
}
/* Entry of stock's label key for record i: a module record's name, in the module's language. */
const char *m8_hook_label_key(void *app,int i){int k=tile_of(app,i);return k<0?stock_label_key(app,i):tio_text(m8_tile_text[k],tio_lang());}
/* Call site of stock's launch by id, after stock's type gate. this is not in a register there: the menu is the view
 * manager's, and a module id must be the text of one of its own records. */
bool m8_hook_launch_id(const char *id){
  void *app=manager_menu();M8NativeTail *t=tail(app);int k=-1;
  if(t&&id){M8Records *v=records(app);int n=m8_records_count(v);const uint8_t *r=(const uint8_t *)id-1;
    if(n>0&&r>=v->begin&&r<v->end&&(size_t)(r-v->begin)%TIO_STOCK_RECORD_BYTES==0)k=m8_record_tile(r);}
#if TIO_BOARD
  if(t&&tb_guard_on()){   /* the board's last app, as on 1.0.6.11 (TMG23 R2: board on only) */
    static const char *const board[M8_RECORD_TILES]={"TurboDisplay","TurboNavigation","TurboMusic","TurboFocus","TurboTuner","TurboApps","TurboCamera"};
    (void)tb_note_app(k>=0?board[k]:id);}
#endif
  if(k<0)return stock_launch_id(id);
  tgr_knob_cancel(app,stream_tick());
  if(k==TIO_TILE_CAMERA){trace(120,tc_slot_open(camera_slot(app)));fm_sync(app);return true;}
  if(k==TIO_TILE_APPS){trace(90,tap_service_open(app));fm_sync(app);return true;}
  if(k==TIO_TILE_FOCUS){trace(70,tf_slot_open(focus(app)));fm_sync(app);return true;}
  if(k==TIO_TILE_TUNER){trace(170,tu_service_open(app));fm_sync(app);return true;}
  if(k==TIO_TILE_MUSIC){trace(50,tm_slot_open(music(app)));fm_sync(app);return true;}
  if(k==TIO_TILE_NAVIGATION){trace(40,tn_slot_open(slot(app)));fm_sync(app);return true;}
  uint32_t sid=stream_tick();if(sid<=t->last_session)sid=t->last_session+1u;if(!sid){trace(38,0);return true;}
  t->last_session=sid;bool ok=m8_page_open(ptr(app,TIO_STOCK_MENU_ROOT),sid,&t->page)!=NULL;native_report_activity();trace(31,ok);fm_sync(app);
  return true;
}
/* Entry of stock's knob listener (r0 = the raw count, r1 = the menu's motion state, its user word the menu). Stock moves the list, by the raw
 * count while the turn is slow; a fast turn over a long list gets extra counts on top (knob_fast.h through remote_native.c), in one call, so
 * stock's own motion and selection stay the only ones. Stock stops at both ends; past them the list goes on here. */
extern int32_t tio_knob_counts(int32_t delta,int index,int count,uint32_t now);
extern bool tio_knob_wrap(void);
/* Where stock's running sum of the turn stands: 1 half a tile or more past the last tile, -1 past the first, else 0. Half a tile is what stock
 * takes for any next tile. An event that stock drops (input blocked) leaves the sum as it was. */
static int past_end(void *motion){
  const float at=*(const float *)((const uint8_t *)motion+TIO_STOCK_MOTION_ACCUMULATOR);const int count=(int)*word(motion,TIO_STOCK_MOTION_COUNT);
  return at>=(float)count-.5f?1:at<=-.5f?-1:0;
}
void m8_hook_knob(int32_t delta,void *motion){
  void *app=(uint8_t *)motion-TIO_STOCK_MENU_MOTION;
  if(ptr(motion,TIO_STOCK_MOTION_USER)!=app||!tail(app)){stock_knob(delta,motion);return;}
  m8_hook_wheel(app,(int)delta);                     /* calibration observer and page routing (step 4b) */
  if(!m8_page_up(app)){
    const int count=(int)*word(motion,TIO_STOCK_MOTION_COUNT),was=past_end(motion);
    const int32_t more=tio_knob_counts(delta,(int)*word(app,TIO_STOCK_MENU_SELECTED),count,stream_tick());
    stock_knob(delta+more,motion);
    const int past=past_end(motion);
    if(past&&past!=was&&count>1&&tio_knob_wrap()){
      /* Rest on the tile next to the other end, then let stock take the step onto it: its selection, feedback, step rate and rest timer are
       * those of any other tile. The step goes against the turn, so the row is then put half a tile outside the new end, as far as stock's
       * own spring lets it go, and the tile slides in the way the wheel turns. */
      stock_motion_jump(motion,past>0?1:count-2);
      stock_knob(delta<0?TKF_TILE_COUNTS:-TKF_TILE_COUNTS,motion);
      *(float *)((uint8_t *)motion+TIO_STOCK_MOTION_POSITION)=past>0?-.5f:(float)count-.5f;
    }
    fm_sync(app);}
}
/* Stock's own rebuild of an armed menu's list (a stored tile order or hide mask changed), and its relabel (the module's
 * language changed). Both are stock functions the menu already runs on its own events. */
void m8_menu_rebuild(void *app){if(tail(app))stock_rebuild(app);}
void m8_menu_relabel(void){void *app=manager_menu();if(tail(app))stock_labels(app);}
#endif
void m8_hook_hide(void *app){tgr_knob_cancel(app,stream_tick());if(!tail(app)){stock_hide(app);return;}tc_slot_hidden(camera_slot(app));tap_service_hidden(app);tu_service_hidden(app);fm_hide(app);native_unregister_wheel(app);retire(app);tf_slot_hidden(focus(app));tm_slot_hidden(music(app));tn_slot_hidden(slot(app));stock_hide(app);}
void m8_hook_destroy(void *app){tgr_knob_cancel(app,stream_tick());M8NativeTail *t=tail(app);
  if(t){   /* armed: tear the module down, then disarm, so a hook stock_destroy reaches sees an unarmed menu */
  tu_service_hidden(app);
  tc_slot_destroy(camera_slot(app));if(slot(app))slot(app)->camera=NULL;fm_destroy(app);
  native_unregister_wheel(app);retire(app);
  tap_menu_destroy(apps(app));if(slot(app))slot(app)->apps=NULL;

  tf_slot_destroy(focus(app));if(slot(app))slot(app)->focus=NULL;

  tm_slot_destroy(music(app));if(slot(app))slot(app)->music=NULL;
  td_slot_destroy(slot(app));
  tn_slot_destroy(slot(app));t->navigation=NULL;
  /* Only the stock parent destructor owns row/icon/dot. Do not double-delete. */
  t->row=t->label=t->icon=t->dot=NULL;
  t->canary=0;
  }
  fm_tiles_forget(app);stock_destroy(app);
}
void m8_hook_wheel(void *app,int delta){
  tgr_knob_observe(app,delta,stream_tick());
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
  M8NativeTail *t=tail(app);int target=FM_STEP_NO_CONTROL;   /* an unarmed menu: stock steps it */
#else
  M8NativeTail *t=tail(app);   /* 1.0.7.22 (ruling R6): the page routing only. No edit calls this until step 4c's knob
                                 * wrapper; with no page open the knob stays stock's. */
#endif
  if(t){
#if defined(TD_STOCK_10722) && TD_STOCK_10722
  /* Stock's shortcut chooser can come up over an open page (a double press). It has the key focus, so its own knob steps
   * and its press reach it as keys; the raw counts come here without a look at the focus. The page below must not move. */
  if(m8_page_up(app)&&ptr(stock_chooser(),TIO_STOCK_CHOOSER_COVER))return;
#endif
  if(tc_native_visible(app)){tc_native_wheel(app,delta);return;}
  if(tap_service_visible(app)){tap_service_wheel(app,delta);return;}
  if(tu_service_visible(app)){tu_service_wheel(app,delta);return;}
  if(tf_slot_visible(focus(app))){tf_slot_wheel(focus(app),delta);return;}
  if(tm_slot_visible(music(app))){tm_slot_wheel(music(app),delta);return;}
  if(t->page){m8_page_knob(t->page,delta,false);return;} /* only the open Display Test page sees it; no other page changes */
  if(tn_slot_visible(slot(app)))return;
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
  /* Hook-owned stepping (menu_wheel.h): one item per D raw counts, D the live detent, in every layout, and a step past either end is the wrap.
   * Stock never sees the delta (no 2x, no rounding): eligible() is the same gate stock_wheel applies first, so a delta it would drop is dropped here
   * before it can build a remainder. Same path as remote_native.c: stock native_snap re-seats the carousel from the selected index (TIO_STOCK_MENU_SELECTED), so that
   * is what must change, and TIO_STOCK_MENU_FRAME (the shown frame) is invalidated so the snap reruns the frame and label hooks itself. */
  if(!eligible(app))return;
  target=fm_wheel_step(app,(int)*word(app,TIO_STOCK_MENU_SELECTED),(int)fm_tile_count(),delta,stream_tick());
  if(target>=0){*word(app,TIO_STOCK_MENU_SELECTED)=(uint32_t)target;*word(app,TIO_STOCK_MENU_FRAME)=UINT32_MAX;native_snap(app);return;}
#endif
  }
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
  if(target==FM_STEP_NO_CONTROL)stock_wheel(app,delta); /* no controller to step with (no nav slot, closing, or fm_show made none: allocation failed, renderer busy, no room): the stock menu keeps its own rate, 600 counts per item */
#endif
}
bool m8_hook_event(void *app,void *event){
  M8NativeTail *t=tail(app);
#if defined(TD_STOCK_10722) && TD_STOCK_10722
  /* 1.0.7.22 (port-1 step 4c): while a module page is up, stock's list handler gets no key but confirm (the page checks
   * below) and back, so a knob step key cannot move its selection under the page. */
  if(t&&native_event_code(event)==TIO_STOCK_EVENT_KEY&&native_event_key(event)!=TIO_STOCK_KEY_CONFIRM&&native_event_key(event)!=TIO_STOCK_KEY_BACK&&m8_page_up(app))return true;
#endif
  if(!t || native_event_code(event)!=TIO_STOCK_EVENT_KEY || native_event_key(event)!=TIO_STOCK_KEY_CONFIRM)return stock_event(app,event);
  tgr_knob_cancel(app,stream_tick());
  if(tc_native_visible(app))return true;
  if(tf_back_blocked(slot(app),stream_tick()))return true;
  if(tap_service_visible(app)||tu_service_visible(app))return true;
  if(t->page){m8_page_knob(t->page,0,true);return true;} /* swallowed as before; the open page also counts it */
  if(tm_slot_visible(music(app)))return true;
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
  /* Preserve native eight-item eligibility and keyboard behavior exactly. */
#if TIO_BOARD
  /* Board stage 4b (BUILD-STAGE4.md B6): a launch from the app list is remembered for the board's hold: the row's
   * id (m8_hook_app_id: a stock row's package name, or a module tile's id) mapped to a board app id. Stock rows here, the
   * module's tiles after the snap below. */
  if(tb_guard_on()&&*word(app,TIO_STOCK_MENU_SELECTED)<TIO_STOCK_MENU_TILES)(void)tb_note_app(m8_hook_app_id((int)*word(app,TIO_STOCK_MENU_SELECTED)));   /* TMG23 (R2): board on only */
#endif
  if(*word(app,TIO_STOCK_MENU_SELECTED)<TIO_STOCK_MENU_TILES)return stock_event(app,event);
  if(!eligible(app))return false;
  native_snap(app); /* Same stock snap BEFORE deciding which item to launch. */
  unsigned index=*word(app,TIO_STOCK_MENU_SELECTED);
  if(index<TIO_STOCK_ITEMS)return stock_event(app,event);
  if(index>=fm_tile_count()){trace(39,index);return true;}
#if TIO_BOARD
  if(tb_guard_on())(void)tb_note_app(m8_hook_app_id((int)index));   /* stage 4b (B6): a module tile from the list; TMG23 (R2): board on only */
#endif
  index=fm_tile_id(index);
  if(index==TIO_TILE_CAMERA){trace(120,tc_slot_open(camera_slot(app)));return true;}
  if(index==TIO_TILE_APPS){trace(90,tap_service_open(app));return true;}
  if(index==TIO_TILE_FOCUS){trace(70,tf_slot_open(focus(app)));return true;}
  if(index==TIO_TILE_MUSIC){trace(50,tm_slot_open(music(app)));return true;}
  if(index==TIO_TILE_NAVIGATION){trace(40,tn_slot_open(slot(app)));return true;}
  if(index!=TIO_TILE_DISPLAY){trace(39,index);return true;}
  uint32_t sid=stream_tick();
  if(sid<=t->last_session)sid=t->last_session+1u;
  if(!sid){trace(38,0);return true;}
  t->last_session=sid;
  bool ok=m8_page_open(ptr(app,TIO_STOCK_MENU_ROOT),sid,&t->page)!=NULL;
  native_report_activity();trace(31,ok);
  return true; /* Failure NEVER launches item 7 (Do Not Disturb). */
#else
  /* 1.0.7.22 (port-1 step 4b, ruling R6): stock launches every tile in its list; the module tiles' launch by id is
   * step 4c's records and launch hooks. */
  return stock_event(app,event);
#endif
}
void tio_hook_file(const TIONativeFile *file){
  TIOImageResult apps=tap_service_file(file,stream_queue_send);if(apps!=TIO_FOREIGN)return;
  TIOImageResult focus=tf_file_receive(file,stream_queue_send);if(focus!=TIO_FOREIGN)return;
  TIOImageResult diag=td_file_receive(file,stream_queue_send);if(diag!=TIO_FOREIGN)return;
  TIOImageResult mus=tm_file_receive(file,stream_queue_send);if(mus!=TIO_FOREIGN){trace(51,mus);return;}
  TIOImageResult nav=tn_file_receive(file,stream_queue_send);if(nav!=TIO_FOREIGN){trace(41,nav);return;}
#if TIO_DISPLAY_RUNTIME
  TIOImageResult r=tdp_native_file_receive(file,stream_queue_send);
#else
  TIOImageResult r=tio_native_file_receive(file,stream_queue_send);
#endif
  if(r!=TIO_FOREIGN)trace(20,(unsigned)r);
}
extern void tgr_native_message(const TIONativeMessage *);
#if TIO_BOARD_STORE
extern void tb_cfg_message(const TIONativeMessage *);   /* EMU-ONLY board stage 4a: TBS: (global-remote-v1/remote_native.c) */
#endif
void m8_hook_message(void *handler,const TIONativeMessage *message){
  tc_native_message(message);
#if TIO_BOARD_STORE
  tb_cfg_message(message);   /* stage 4a (BUILD-STAGE4.md A7): returns at once on anything that is not its tag */
#endif
  tgr_native_message(message); /* borrowed bytes; the queue consumer frees them after this hook returns */
  if(tap_service_ours(message)){tap_service_message(message);return;}
  if(tf_message_is_ours(message)){tf_message_dispatch(message);return;}
  if(td_message_is_ours(message)){td_message_dispatch(message);return;}
  if(tm_message_is_ours(message)){tm_message_dispatch(message);return;}
  if(tn_message_is_ours(message)){tn_message_dispatch(message);return;}
#if TIO_DISPLAY_RUNTIME
  if(!tdp_native_message_is_ours(message)){stock_message(handler,message);return;}
#else
  if(!tio_native_message_is_ours(message)){stock_message(handler,message);return;}
#endif
  M8NativeTail *t=tail(manager_menu());   /* NULL for no menu or an unarmed one: no page */
#if TIO_DISPLAY_RUNTIME
  trace(21,(unsigned)tdp_native_dispatch(t?t->page:NULL,message));
#else
  trace(21,(unsigned)tio_native_page_message(t?t->page:NULL,message));
#endif
}
