#include "focus-v1/focus_menu.h"
#include "focus-v1/tile_state.h"
#include "common-v1/tio_text.h"
#include "navigation-runtime-v1/menu9.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
/* Stand-ins for the module slots: hide_legacy reads only their row and icon. */
typedef struct {void *row,*label,*icon,*dot;} SlotObjects;
typedef SlotObjects TMMusicSlot;typedef SlotObjects TFSlot;typedef SlotObjects TCSlot;typedef SlotObjects TAPMenu;
typedef struct {void *quad;TMMusicSlot *music;TFSlot *focus;TCSlot *camera;void *row,*icon;TAPMenu *apps;} TNNavSlot;
static TNNavSlot nav;
/* the stock menu object plus the module tail, as port_allocate_menu allocates it */
_Alignas(16) static uint8_t app[TIO_TAIL_END];
static int root;
/* hide_legacy (sliced from focus_menu_native.c) reaches the module objects through tail() and slot(); stock's rows, lottie and dots
 * parent through ptr(). Every object it may hide is a distinct address here, and m8_native_api.hidden counts the hides. */
static M8NativeTail tail_storage;static bool unarmed;
static M8NativeTail *tail(void *p){assert(p==app);return unarmed?NULL:&tail_storage;}
static int rows[TIO_STOCK_MENU_TILES+1],lottie,dots_parent,module_objects[12];
static unsigned row_hides[TIO_STOCK_MENU_TILES+1],module_hides[12],lottie_hides,hidden_calls;static bool dots_hidden;
static uint32_t now=1000;
static TTVisible active,desired;
static bool pending;
static unsigned made;
static const char *texts[64];
static bool shown[64];
static bool busy;   /* the renderer refuses every draw while set */
/* fm_show tests: the timer period, and the period when fm_sync first asks the renderer (0 until then). */
static bool showing;static uint32_t period,seen;
static bool idle(void *p){(void)p;if(showing&&!seen)seen=period;return !busy;}
static void *create(void *p,void *parent){(void)p;(void)parent;return (void *)(uintptr_t)++made;}
static void *label(void *p,void *parent,unsigned font){assert(font==16||font==18||font==24);return create(p,parent);   /* TMG7 menu: names 16, status 18, focused name 24 */}
static void place(void *p,void *o,int x,int y,int w,int h){(void)p;(void)o;assert(x>=0&&y>=0&&x+w<=540&&y+h<=220);}
#endif
/* TMG9: the stock draw buffer rounds the pointer up to 64 (align_pointer_cb at 0x104a81b1), so a canvas buffer that is not 64 byte aligned is drawn from the next boundary. */
static const uint8_t *canvas_px[4096];   /* the buffer each canvas shows */
static void buffer(void *p,void *o,const uint8_t *b,unsigned w,unsigned h){(void)p;assert(b&&w&&h&&(uintptr_t)o<4096);canvas_px[(uintptr_t)o]=b;if(((uintptr_t)b&63)!=0){fprintf(stderr,"UNALIGNED canvas buffer w=%u h=%u mod64=%u\n",w,h,(unsigned)((uintptr_t)b&63));abort();}}
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
static void text(void *p,void *o,const char *s){(void)p;texts[(uintptr_t)o]=s;}
static void visible(void *p,void *o,bool b){(void)p;shown[(uintptr_t)o]=b;}
static void destroy(void *p,void *o){(void)p;(void)o;}
static bool attach(void *p,void *owner){return p&&owner;}
static void hidden(void *p,bool b){hidden_calls++;
 for(unsigned i=0;i<=TIO_STOCK_MENU_TILES;i++)if(p==&rows[i]&&b)row_hides[i]++;
 for(unsigned i=0;i<12;i++)if(p==&module_objects[i]&&b)module_hides[i]++;
 if(p==&lottie&&b)lottie_hides++;if(p==&dots_parent)dots_hidden=b;}
static const struct {void(*hidden)(void *,bool);} m8_native_api={hidden};
static TNWidgets widgets={NULL,idle,create,create,label,place,buffer,text,visible,destroy,NULL,NULL,NULL};
/* slot(), detail() and fm_menu_plain() are the production bodies (sliced); they see the services through these. */
static bool camera_up,apps_up,nav_up,music_up,focus_up;
static bool tc_native_visible(void *p){assert(p==app);return camera_up;}
static bool tap_service_visible(void *p){assert(p==app);return apps_up;}
static bool tn_slot_visible(TNNavSlot *s){assert(s==&nav);return nav_up;}
static bool tm_slot_visible(TMMusicSlot *s){(void)s;return music_up;}
static bool tf_slot_visible(TFSlot *s){(void)s;return focus_up;}
static void *ptr(void *p,unsigned off){assert(p==app);
 if(off==TIO_STOCK_MENU_ROOT)return &root;if(off==TIO_STOCK_MENU_LOTTIE)return &lottie;if(off==TIO_STOCK_MENU_DOTS_PARENT)return &dots_parent;
 for(unsigned i=0;i<=TIO_STOCK_MENU_TILES;i++)if(off==TIO_STOCK_MENU_ROWS+sizeof(uint32_t)*i)return &rows[i];   /* one past stock's rows too: never hidden */
 return NULL;}
void *volatile tio_view_manager_global;   /* read by fm_board_live through firmware_profile.h's tio_view_manager(); only the 1.0.7.22 test calls that */
static TNWidgets tn_lvgl_widgets(void){return widgets;}
static bool native_has_flag(void *p,uint32_t flags){(void)p;(void)flags;return false;}
static bool focus_screen_on(void){return true;}
static bool fm_tiles_busy(void){return false;}
static unsigned applies;
static bool fm_tiles_apply(void *p){assert(p==app);applies++;if(!pending)return false;active=desired;pending=false;*(uint32_t *)(app+TIO_STOCK_MENU_MOTION+TIO_STOCK_MOTION_COUNT)=active.count;return true;}
static void fm_tile_snapshot(TTVisible *out){*out=active;}
static unsigned fm_tile_count(void){return active.count;}
static void m8_refresh_tile_label(void *p,int id){(void)p;(void)id;}
static uint32_t stream_tick(void){return now;}
/* TMG8 live tile state: the services are stubbed with one fixture; the phone link goes through the same nav_* calls as the production code. */
static bool link_up;static unsigned lang_now;static TSLive fixture;static int monitor;static TMMusicSlot music_slot;static TCSlot camera_slot;static TFSlot focus_slot;static TAPMenu apps_menu;
static void *nav_monitors(void){return &monitor;}
static void *nav_link(void *m){return m;}
static bool nav_bonded(void *l){(void)l;return link_up;}
static int nav_connection(unsigned which){assert(which==0x80);return link_up?1:0;}
static void tf_live(uint32_t t,TSLive *o){(void)t;o->pomodoro=fixture.pomodoro;o->pomodoro_ms=fixture.pomodoro_ms;}
static unsigned song_asks;const char *media_song(void){song_asks++;return fixture.music_title;}   /* media-v1: the title of the song that plays, or NULL */
static void tn_slot_live(TNNavSlot *s,TSLive *o){assert(s==&nav);o->nav_active=fixture.nav_active;o->nav_stale=fixture.nav_stale;o->nav_remaining_m=fixture.nav_remaining_m;o->nav_turn=fixture.nav_turn;o->nav_icon=fixture.nav_icon;o->nav_turn_m=fixture.nav_turn_m;memcpy(o->nav_road,fixture.nav_road,sizeof o->nav_road);}
static void tc_slot_live(void *s,TSLive *o){assert(s==&camera_slot);o->camera=fixture.camera;}
static void *fm_system(void *p){return p;}
static void *fm_battery_monitor(void *p){return p;}
static int64_t fm_local_time(void *p){(void)p;return 0;}
static int fm_battery_level(void *p){(void)p;return -1;}
/* fm_sync only ever speeds the timer up to 16 ms; fm_show puts it back to the active rate. */
static int timer_token;
static void stream_timer_period(void *p,uint32_t ms){assert(ms==16||(showing&&ms==100));if(p==&timer_token)period=ms;}
/* fm_show creates a controller only when it has none; the cases below always give it one, so these are never reached. */
static bool room(void){abort();}
static void *stream_memalign(size_t a,size_t n){(void)a;(void)n;abort();}
static void stream_free(void *p){(void)p;abort();}
static void *stream_timer_create(void (*f)(void *),uint32_t ms,void *u){(void)f;(void)ms;(void)u;abort();}
static unsigned fm_menu_rows(void){abort();}
static void menu_text_align(void *o,int a,uint32_t st){(void)o;(void)a;(void)st;abort();}
static bool attach_deleted(void *root,void *owner){(void)root;(void)owner;abort();}
static void tick(void *t){(void)t;abort();}
unsigned tio_lang(void){return lang_now;}
#include "focus_native_sync.inc"
static FMControl control;
int main(void){
 nav.music=&music_slot;nav.camera=&camera_slot;nav.focus=&focus_slot;nav.apps=&apps_menu;
 void **objects[12]={&camera_slot.row,&camera_slot.icon,&tail_storage.row,&tail_storage.icon,&nav.row,&nav.icon,&music_slot.row,&music_slot.icon,&focus_slot.row,&focus_slot.icon,&apps_menu.row,&apps_menu.icon};
 for(unsigned i=0;i<12;i++)*objects[i]=&module_objects[i];
 tail_storage.navigation=&nav;
 /* An unarmed menu counts as busy, so it is never plain: the remote's knob grants and accepts nothing for it. */
 unarmed=true;assert(!slot(app)&&detail(app)&&!fm_menu_plain(app));unarmed=false;
 /* Armed with nothing open: plain. Any open module page, service or tail page makes it busy. */
 assert(slot(app)==&nav&&!detail(app)&&fm_menu_plain(app));
 {bool *open[]={&camera_up,&apps_up,&nav_up,&music_up,&focus_up};
  for(unsigned i=0;i<sizeof open/sizeof *open;i++){*open[i]=true;assert(detail(app)&&!fm_menu_plain(app));*open[i]=false;}
  static _Alignas(16) uint8_t page[64];tail_storage.page=(M8Page *)page;   /* detail() only tests the pointer */assert(detail(app)&&!fm_menu_plain(app));tail_storage.page=NULL;assert(fm_menu_plain(app));}
 /* An unarmed menu: fm_sync does nothing at all (no hide, no tile apply, no view change). */
 {TTConfig d;tt_default(&d);assert(tt_compact(&d,&active));unarmed=true;pending=true;fm_sync(app);assert(hidden_calls==0&&applies==0&&pending);unarmed=false;pending=false;}
 TTConfig c;tt_default(&c);assert(tt_compact(&c,&active));assert(fm_view_open(&control.view,&widgets,&root,attach,&control));control.app=app;control.enabled=true;control.desired_rows=3;control.selection=-1;nav.quad=&control;*(uint32_t *)(app+TIO_STOCK_MENU_SELECTED)=TIO_TILE_DISPLAY;
 fm_sync(app);assert(control.selection==TIO_TILE_DISPLAY&&control.view.selected==TIO_TILE_DISPLAY&&!strcmp(texts[(uintptr_t)control.view.labels[TIO_TILE_DISPLAY]],tio_text(TT_GRID_DISPLAY,0)));
 assert(!strcmp(texts[(uintptr_t)control.view.labels[4]],tio_text(TT_GRID_NAVIGATION,0)));   /* stock Navigation at id 4 on 1.0.6.11 */
 /* The module view is up: hide_legacy hid each of stock's TIO_STOCK_MENU_TILES rows once (and no row past them), the lottie and every module
  * row and icon; fm_sync hid the stock dots parent. */
 for(unsigned i=0;i<TIO_STOCK_MENU_TILES;i++)assert(row_hides[i]==1);assert(row_hides[TIO_STOCK_MENU_TILES]==0&&lottie_hides==1&&dots_hidden);
 for(unsigned i=0;i<12;i++)assert(module_hides[i]==1);
 assert(tt_unrank(719,TT_HIDEABLE,&c)&&tt_compact(&c,&desired));pending=true;now++;fm_sync(app);
 assert(active.count==TT_MIN_VISIBLE&&control.view.selected==TIO_TILE_DISPLAY&&control.selection==TIO_TILE_DISPLAY);assert(!strcmp(texts[(uintptr_t)control.view.labels[TIO_TILE_DISPLAY]],tio_text(TT_TILE_CAMERA,0)));assert(!shown[(uintptr_t)control.view.labels[TIO_TILE_DISPLAY]]);
 control.desired_rows=FM_CAROUSEL;now+=1000;fm_sync(app);assert(control.view.rows==FM_CAROUSEL&&control.view.selected==TIO_TILE_DISPLAY&&control.selection==TIO_TILE_DISPLAY&&!shown[(uintptr_t)control.view.page]);   /* a stored layout 1 reaches the view */
 control.desired_rows=2;now+=1000;fm_sync(app);assert(control.view.rows==2&&shown[(uintptr_t)control.view.page]);

 /* TMG8 live tile state through the production fm_sync, with stubbed services: carousel status line for the focused tile, grid state dots. */
 {static const char song[]="Blinding Lights";
  tt_default(&c);assert(tt_compact(&c,&desired));pending=true;now+=1000;control.desired_rows=FM_CAROUSEL;fm_sync(app);assert(active.count==TT_ITEMS);
  unsigned rank[TT_ITEMS];for(unsigned r=0;r<TT_ITEMS;r++)rank[active.ids[r]]=r;
  const uintptr_t line=(uintptr_t)control.view.line;
  #define GO(tile) do{*(uint32_t *)(app+TIO_STOCK_MENU_SELECTED)=rank[tile];now+=1100;fm_sync(app);(void)fm_view_step(&control.view,now+400);assert(control.view.selected==(int)rank[tile]);}while(0)
  #define LINE(want) do{if(*(want)){assert(shown[line]&&!strcmp(texts[line],want));}else assert(!shown[line]||!*texts[line]);}while(0)
  /* the board's "something running": navigation 1.2 km, music playing, pomodoro 18:42 */
  link_up=true;fixture=(TSLive){.pomodoro=true,.pomodoro_ms=18*60000+42000,.music_title=song,.nav_active=true,.nav_remaining_m=1200};
  GO(TIO_TILE_NAVIGATION);LINE("1.2 km to go");GO(TIO_TILE_MUSIC);LINE("Playing \xc2\xb7 Blinding Lights");GO(TIO_TILE_FOCUS);LINE("18:42 left");
  GO(TIO_TILE_CAMERA);LINE("");GO(TIO_TILE_APPS);LINE("");GO(TIO_TILE_DISPLAY);LINE("");GO(0);LINE("");
  /* updates while the focus stays: the 1 Hz refresh rewrites the line, an unchanged line is not rewritten */
  GO(TIO_TILE_FOCUS);fixture.pomodoro_ms=18*60000+41000;now+=1100;fm_sync(app);LINE("18:41 left");
  {const char *kept=texts[line];now+=1100;fm_sync(app);assert(texts[line]==kept);}
  /* Chinese follows the language switch on the next refresh */
  lang_now=1;control.relabel=true;now+=1100;fm_sync(app);LINE("\xe5\x89\xa9\xe4\xbd\x99 18:41");GO(TIO_TILE_MUSIC);LINE("\xe6\xad\xa3\xe5\x9c\xa8\xe6\x92\xad\xe6\x94\xbe \xc2\xb7 Blinding Lights");lang_now=0;control.relabel=true;now+=1100;fm_sync(app);LINE("Playing \xc2\xb7 Blinding Lights");
  /* nothing running */
  fixture=(TSLive){0};GO(TIO_TILE_NAVIGATION);LINE("");GO(TIO_TILE_MUSIC);LINE("");GO(TIO_TILE_FOCUS);LINE("");
  /* phone not connected: navigation and music say so, the pomodoro keeps counting */
  link_up=false;fixture=(TSLive){.pomodoro=true,.pomodoro_ms=18*60000+42000};
  GO(TIO_TILE_NAVIGATION);LINE("Phone not connected");GO(TIO_TILE_MUSIC);LINE("Phone not connected");GO(TIO_TILE_FOCUS);LINE("18:42 left");GO(TIO_TILE_CAMERA);LINE("");GO(TIO_TILE_APPS);LINE("");
  /* the grid: a dot on the tiles with a running state, none for "Phone not connected" and none for stock apps */
  #define DOTS() ({unsigned m=0;for(unsigned i=0;i<9;i++)if(shown[(uintptr_t)control.view.dots[i]]){unsigned at=(unsigned)control.view.selected/6*6+i;assert(at<TT_ITEMS);m|=1u<<active.ids[at];}m;})
  control.desired_rows=2;link_up=true;fixture=(TSLive){.pomodoro=true,.pomodoro_ms=60000,.music_title=song,.nav_active=true,.nav_remaining_m=300,.camera=true};
  GO(TIO_TILE_FOCUS);assert(control.view.rows==2&&control.view.live_mask==((1u<<TIO_TILE_NAVIGATION)|(1u<<TIO_TILE_MUSIC)|(1u<<TIO_TILE_FOCUS)|(1u<<TIO_TILE_CAMERA)));
  GO(TIO_TILE_NAVIGATION);assert(DOTS()==((1u<<TIO_TILE_NAVIGATION)|(1u<<TIO_TILE_MUSIC)|(1u<<TIO_TILE_FOCUS)));   /* page 2 of 3: navigation, music, pomodoro; camera is on the next page */
  GO(TIO_TILE_CAMERA);assert(DOTS()==((1u<<TIO_TILE_CAMERA)));
  link_up=false;fixture.camera=false;fixture.nav_active=false;GO(TIO_TILE_NAVIGATION);assert(control.view.live_mask==(1u<<TIO_TILE_FOCUS));assert(DOTS()==(1u<<TIO_TILE_FOCUS));
  fixture=(TSLive){0};link_up=true;GO(TIO_TILE_NAVIGATION);assert(control.view.live_mask==0&&DOTS()==0);
  /* TMG8 navigation title (OptionANavTitle): the production live_sync turns the stubbed nav_service turn into the band T title and the carousel route flag. */
  {const uintptr_t tt=(uintptr_t)control.view.title_text,ta=(uintptr_t)control.view.title_arrow,pg=(uintptr_t)control.view.page;
   #define TITLE(want) do{if(*(want)){assert(control.view.title_on&&shown[tt]&&shown[ta]&&!strcmp(texts[tt],want));}else assert(!control.view.title_on&&!shown[tt]&&!shown[ta]);}while(0)
   link_up=true;fixture=(TSLive){.nav_active=true,.nav_turn=true,.nav_icon=TN_LEFT,.nav_turn_m=200};strcpy(fixture.nav_road,"Market St");
   control.desired_rows=FM_CAROUSEL;GO(TIO_TILE_MUSIC);TITLE("200 m \xc2\xb7 Market St");assert(control.view.route);   /* shown on any tile, the row makes room */
   fixture.nav_turn_m=150;GO(TIO_TILE_MUSIC);TITLE("150 m \xc2\xb7 Market St");                                      /* the next 1 Hz refresh rewrites it */
   {const char *kept=texts[tt];fixture.nav_turn_m=149;now+=300;fm_sync(app);assert(texts[tt]==kept);now+=1000;fm_sync(app);assert(texts[tt]==kept&&!strcmp(kept,"150 m \xc2\xb7 Market St"));}   /* 149 m rounds to 150 m: unchanged, never rewritten */
   fixture.nav_turn_m=1500;strcpy(fixture.nav_road,"Martin Luther King Jr. Boulevard South Extension");GO(TIO_TILE_FOCUS);assert(control.view.title_on&&control.view.title_w<=NT_TEXT_W&&strstr(texts[tt],"1.5 km")&&strstr(texts[tt],"\xe2\x80\xa6"));
   fixture.nav_turn_m=200;strcpy(fixture.nav_road,"Market St");GO(TIO_TILE_NAVIGATION);TITLE("200 m \xc2\xb7 Market St");
   /* the grid shows it too and gives up the page dots */
   control.desired_rows=2;GO(TIO_TILE_NAVIGATION);TITLE("200 m \xc2\xb7 Market St");assert(control.view.rows==2&&!shown[pg]);
   /* stale, no route, no phone: hidden at once and the carousel row returns */
   fixture.nav_stale=true;GO(TIO_TILE_NAVIGATION);TITLE("");assert(shown[pg]);fixture.nav_stale=false;GO(TIO_TILE_NAVIGATION);TITLE("200 m \xc2\xb7 Market St");
   fixture.nav_turn=false;GO(TIO_TILE_NAVIGATION);TITLE("");
   fixture.nav_turn=true;now+=1100;GO(TIO_TILE_NAVIGATION);TITLE("200 m \xc2\xb7 Market St");link_up=false;GO(TIO_TILE_NAVIGATION);TITLE("");
   link_up=true;fixture.nav_active=false;GO(TIO_TILE_NAVIGATION);TITLE("");
   control.desired_rows=FM_CAROUSEL;fixture.nav_active=true;GO(TIO_TILE_NAVIGATION);TITLE("200 m \xc2\xb7 Market St");assert(control.view.route);fixture.nav_active=false;GO(TIO_TILE_NAVIGATION);TITLE("");assert(!control.view.route);
   fixture=(TSLive){0};
  }
  /* a renderer that is busy leaves everything as it was and retries */
  fixture.pomodoro=true;fixture.pomodoro_ms=5000;control.desired_rows=FM_CAROUSEL;GO(TIO_TILE_FOCUS);
 }
 /* Show after hide with a busy renderer: while hidden the controller's timer ran at 1000 ms. fm_show puts it back to the
  * active rate before its first draw, so when that draw is refused the retry comes 100 ms later, not up to a second. */
 control.timer=&timer_token;control.enabled=false;control.selection=-1;period=1000;control.view.moving=false;
 busy=true;showing=true;seen=0;fm_show(app);showing=false;
 assert(control.enabled&&control.selection==-1&&period==100&&seen==100);   /* the draw was refused; the retry runs at the active rate, set before the draw */
 busy=false;now+=100;fm_sync(app);assert(control.selection>=0);   /* the next tick's fm_sync draws */
 /* The same with the view still moving when it was hidden: fm_show picks the moving rate, 16 ms, as tick() does. */
 control.enabled=false;control.selection=-1;period=1000;control.view.moving=true;
 busy=true;showing=true;seen=0;fm_show(app);showing=false;
 assert(control.enabled&&control.selection==-1&&period==16&&seen==16);
 busy=false;control.view.moving=false;
 puts("PASS native fm_sync: unchanged selected rank immediately redraws changed canonical tiles before dispatch");
}
#else
/* ---- 1.0.7.22: the Focus grid overlay over stock's own list --------------
 * native_ui_host_test.py slices focus_menu_native.c from slot() to fm_destroy, unchanged: the 1.0.7.22 block (the list layout from
 * stock_layout.h names, the item callbacks over stock's tiles, fm_list_changing) and the controller (deleted, dispose, tick, room,
 * live_sync, fm_relayout, fm_sync, fm_show, fm_hide, fm_destroy). They run here against stand-ins of stock (the menu object with its
 * records, plug-ins and tiles, the view manager, LVGL timers, labels and images) and of the services; focus_menu.c, tio_text.c and
 * tile_config.c are the real objects. stock_words_host.h widens every target word of those stock objects to a host word. */
#include "menu-grid-v2/menu_config.h"
#include "stock_words_host.h"
#include "menu8-renderer.h"
typedef struct {void *quad,*music,*focus,*camera,*line_label,*line_timer;} TNNavSlot;
static TNNavSlot nav;static int music_slot,focus_slot,camera_slot;
enum {MAX_TILES=72,IDS=4096};
_Alignas(16) static uint8_t app[TIO_HOST_MENU_BYTES],other_menu[TIO_HOST_MENU_BYTES];   /* the stock menu object (host words); a second menu */
_Alignas(16) static uint8_t vm[TIO_HOST_MANAGER_MENU+sizeof(void *)];int menu_root,vm_parent;   /* the view manager: its parent object and its menu */
void *volatile tio_view_manager_global;   /* firmware_profile.h's tio_view_manager() reads it */
static M8NativeTail tail_storage;static bool unarmed;
static M8NativeTail *tail(void *p){return p==app&&!unarmed?&tail_storage:NULL;}
static void *ptr(void *p,unsigned off){void *v=NULL;if(p)memcpy(&v,(uint8_t *)p+off,sizeof v);return v;}
static void put(void *base,unsigned off,const void *v){memcpy((uint8_t *)base+off,&v,sizeof v);}
static void put32(void *base,unsigned off,uint32_t v){memcpy((uint8_t *)base+off,&v,sizeof v);}
/* ---- stock's list: records (stock's, then the module's in the adopted order), plug-ins, and one tile per item ---- */
typedef struct {const char *text;} Label;typedef struct {const void *src;} StockImage;
_Alignas(16) static uint8_t tile_mem[MAX_TILES*TIO_HOST_MENU_TILE_BYTES];_Alignas(16) static uint8_t plug_mem[MAX_TILES*TIO_HOST_PLUGIN_BYTES];
static Label stock_labels[MAX_TILES];static StockImage stock_images[MAX_TILES];static int stock_objects[MAX_TILES];static M8Image sources[MAX_TILES];   /* a stock record's picture, or a plug-in's file name (its first byte) */
static uint8_t picture[16*4+34*68];   /* I4, 68 x 68, every pixel colour 1: full green, opaque */
static char label_text[MAX_TILES][64];
static unsigned src_w[MAX_TILES],src_h[MAX_TILES];   /* the decoder's header of each source; 0 x 0: no header */
static unsigned tile_count,plug_count;
static M8Records *records(void){return (M8Records *)(void *)(app+TIO_STOCK_MENU_RECORDS);}
static uint8_t *tile_at(unsigned i){return tile_mem+(size_t)i*TIO_STOCK_MENU_TILE_BYTES;}
static void build(unsigned stock,const uint8_t *ids,unsigned count,unsigned plugs){
 M8Records *v=records();free(v->begin);memset(v,0,sizeof *v);
 if(stock){v->begin=calloc(stock,M8_RECORD_BYTES);assert(v->begin);v->end=v->cap=v->begin+stock*M8_RECORD_BYTES;
  for(unsigned i=0;i<stock;i++){char id[8];snprintf(id,sizeof id,"fx%u",i);size_t n=strlen(id);uint8_t *r=v->begin+i*M8_RECORD_BYTES;r[0]=(uint8_t)(2*n);memcpy(r+1,id,n+1);}}
 if(count)assert(m8_records_append(v,ids,count,malloc,free)==(int)count);
 plug_count=plugs;put(app,TIO_STOCK_MENU_PLUGINS,plugs?plug_mem:NULL);put(app,TIO_STOCK_MENU_PLUGINS_END,plugs?plug_mem+plugs*TIO_STOCK_PLUGIN_BYTES:NULL);
 tile_count=stock+count+plugs;assert(tile_count<=MAX_TILES);memset(tile_mem,0,sizeof tile_mem);
 for(unsigned i=0;i<tile_count;i++){snprintf(label_text[i],64,"Fixture %u",i);stock_labels[i].text=label_text[i];stock_images[i].src=&sources[i];src_w[i]=68-(i%3)*8;src_h[i]=68-(i%2)*20;
  sources[i]=i<stock?(M8Image){.magic=0x19,.cf=9,.width=68,.height=68,.stride=34,.bytes=sizeof picture,.data=picture}:(M8Image){.magic='/'};
  put(tile_at(i),TIO_STOCK_MENU_TILE_OBJ,&stock_objects[i]);put(tile_at(i),TIO_STOCK_MENU_TILE_IMAGE,&stock_images[i]);put(tile_at(i),TIO_STOCK_MENU_TILE_LABEL,&stock_labels[i]);}
 put(app,TIO_STOCK_MENU_TILE_BEGIN,tile_count?tile_mem:NULL);put(app,TIO_STOCK_MENU_TILE_END,tile_count?tile_at(tile_count):NULL);
}
static void select_item(int i){put32(app,TIO_STOCK_MENU_SELECTED,(uint32_t)i);}
/* ---- the renderer: one id space for every object we create (widgets and image cells) ---- */
static unsigned made,destroyed_n,text_calls;static const char *texts[IDS];static bool shown[IDS];static void *parent_of[IDS];static int px[IDS],py[IDS],pw[IDS],ph[IDS];
static bool busy;static char order_log[256];static unsigned log_n;
static void note(char c){if(log_n<sizeof order_log-1)order_log[log_n++]=c;}
static bool idle(void *p){(void)p;return !busy;}
static void *create(void *p,void *parent){(void)p;assert(made<IDS-1);parent_of[++made]=parent;return (void *)(uintptr_t)made;}
static void *label(void *p,void *parent,unsigned font){assert(font==16||font==18||font==24);return create(p,parent);}
static void place(void *p,void *o,int x,int y,int w,int h){(void)p;assert(x>=0&&y>=0&&x+w<=540&&y+h<=220);uintptr_t k=(uintptr_t)o;px[k]=x;py[k]=y;pw[k]=w;ph[k]=h;}
static void text(void *p,void *o,const char *s){(void)p;texts[(uintptr_t)o]=s;text_calls++;}
static void visible(void *p,void *o,bool b){(void)p;shown[(uintptr_t)o]=b;}
static void destroy(void *p,void *o){(void)p;(void)o;destroyed_n++;note('D');}
static TNWidgets widgets={NULL,idle,create,create,label,place,buffer,text,visible,destroy,NULL,NULL,NULL};
static TNWidgets tn_lvgl_widgets(void){return widgets;}
/* ---- stock LVGL rows the 1.0.7.22 block calls (link.ld names) ---- */
static unsigned label_reads,src_reads,set_srcs,src_clears,image_creates,refusals;static const void *cell_src[IDS];static unsigned cell_scale[IDS],cell_pivots[IDS],cell_opa[IDS],scales;
static int32_t parent_w=540,parent_h=220;
static char line_copy[IDS][TS_LINE_MAX+8];static unsigned line_sets,line_shows,line_hides,line_fonts;   /* our label in stock's list keeps a copy of its text; a new one says "Text" */
const char *tio_lv_label_get_text(void *o){if((uintptr_t)o<IDS){assert(o==nav.line_label);return line_copy[(uintptr_t)o][0]?line_copy[(uintptr_t)o]:"Text";}
 Label *l=o;assert(l>=stock_labels&&l<stock_labels+MAX_TILES);label_reads++;return l->text;}
const void *tio_lv_image_get_src(void *o){StockImage *im=o;assert(im>=stock_images&&im<stock_images+MAX_TILES);src_reads++;return im->src;}
void *tio_lv_image_create_ex(void *parent,unsigned flags){assert(flags==0&&parent);image_creates++;return create(NULL,parent);}
void tio_lv_image_set_src(void *o,const void *src){assert((uintptr_t)o<IDS);cell_src[(uintptr_t)o]=src;set_srcs++;if(!src){src_clears++;note('S');}}
void tio_lv_image_set_scale(void *o,unsigned s){cell_scale[(uintptr_t)o]=s;scales++;}
void tio_lv_image_set_pivot(void *o,int x,int y){assert(x==0&&y==0);cell_pivots[(uintptr_t)o]++;}
int tio_lv_image_decoder_get_info(const void *src,void *header){
 const M8Image *s=src;assert(s>=sources&&s<sources+MAX_TILES);unsigned i=(unsigned)(s-sources);if(!src_w[i]&&!src_h[i])return 0;
 uint16_t w=(uint16_t)src_w[i],h=(uint16_t)src_h[i];memcpy((uint8_t *)header+TIO_STOCK_IMAGE_INFO_W,&w,sizeof w);memcpy((uint8_t *)header+TIO_STOCK_IMAGE_INFO_H,&h,sizeof h);return 1;
}
int32_t tio_lv_obj_get_width(void *o){assert(o==&vm_parent);return parent_w;}
int32_t tio_lv_obj_get_height(void *o){assert(o==&vm_parent);return parent_h;}
void menu_opa(void *o,uint8_t opa,uint32_t selector){assert(selector==0);cell_opa[(uintptr_t)o]=opa;}
void m8_grid_parent_refused(void){refusals++;}
/* ---- the services: slot(), detail() and fm_menu_plain() are the production bodies; they see the services through these ---- */
static bool camera_up,apps_up,nav_up,music_up,focus_up,tuner_up,parent_hidden,screen_on=true;
static bool tc_native_visible(void *p){assert(p==app);return camera_up;}
static bool tap_service_visible(void *p){assert(p==app);return apps_up;}
bool tu_service_visible(void *p){assert(p==app);return tuner_up;}
static bool tn_slot_visible(TNNavSlot *s){assert(s==&nav);return nav_up;}
static bool tm_slot_visible(void *s){assert(s==&music_slot);return music_up;}
static bool tf_slot_visible(void *s){assert(s==&focus_slot);return focus_up;}
static bool native_has_flag(void *p,uint32_t flags){if((uintptr_t)p<IDS){assert(p==nav.line_label&&flags==TIO_STOCK_OBJ_FLAG_HIDDEN);return !shown[(uintptr_t)p];}
 assert(flags==TIO_STOCK_OBJ_FLAG_HIDDEN&&(p==&menu_root||p==&vm_parent));return p==&menu_root&&parent_hidden;}
static bool focus_screen_on(void){return screen_on;}
static bool fm_tiles_busy(void){return false;}
static TTVisible adopted;static unsigned applies;
static bool fm_tiles_apply(void *p){assert(p==app);applies++;return false;}
static void fm_tile_snapshot(TTVisible *out){*out=adopted;}
static unsigned stored_rows=3;unsigned fm_menu_rows(void){return stored_rows;}
static uint32_t now=1000;static uint32_t stream_tick(void){return now;}
static bool link_up;static unsigned lang_now;static TSLive fixture;static int monitor;
static void *nav_monitors(void){return &monitor;}
static void *nav_link(void *m){return m;}
static bool nav_bonded(void *l){(void)l;return link_up;}
static int nav_connection(unsigned which){assert(which==TIO_STOCK_LINK_CONNECTED);return link_up?1:0;}
static void tf_live(uint32_t t,TSLive *o){(void)t;o->pomodoro=fixture.pomodoro;o->pomodoro_ms=fixture.pomodoro_ms;}
static unsigned song_asks;const char *media_song(void){song_asks++;return fixture.music_title;}   /* media-v1: the title of the song that plays, or NULL */
static void tn_slot_live(TNNavSlot *s,TSLive *o){assert(s==&nav);o->nav_active=fixture.nav_active;o->nav_remaining_m=fixture.nav_remaining_m;}
static void tc_slot_live(void *s,TSLive *o){assert(s==&camera_slot);o->camera=fixture.camera;}
static void *fm_system(void *p){return p;}
static void *fm_battery_monitor(void *p){return p;}
static int64_t fm_local_time(void *p){(void)p;return 1704067200;}
static int fm_battery_level(void *p){(void)p;return 75;}
unsigned tio_lang(void){return lang_now;}
static unsigned aligns;static void menu_text_align(void *o,int a,uint32_t st){(void)o;(void)a;assert(st==0);aligns++;}
/* ---- LVGL timers and events, heap ---- */
typedef struct {_Alignas(16) uint8_t bytes[TIO_HOST_TIMER_USER+TIO_HOST_TIMER_CB+2*sizeof(void *)];bool live;uint32_t period;} Timer;
static Timer timers[8];static unsigned timer_creates,timer_deletes,allocs,frees;static bool fail_alloc;
static void *stream_timer_create(void (*f)(void *),uint32_t ms,void *u){
 for(unsigned i=0;i<8;i++)if(!timers[i].live){Timer *t=&timers[i];memset(t,0,sizeof *t);memcpy(t->bytes+TIO_STOCK_TIMER_CB,&f,sizeof f);put(t->bytes,TIO_STOCK_TIMER_USER,u);t->live=true;t->period=ms;timer_creates++;return t;}
 return NULL;
}
static Timer *timer_of(void *t){Timer *x=t;assert(x>=timers&&x<timers+8);return x;}
static void stream_timer_delete(void *t){Timer *x=timer_of(t);assert(x->live);x->live=false;timer_deletes++;note('T');}
static void *stream_timer_next(void *t){unsigned i=t?(unsigned)(timer_of(t)-timers)+1:0;for(;i<8;i++)if(timers[i].live)return &timers[i];return NULL;}
static void stream_timer_period(void *t,uint32_t ms){assert(ms==16||ms==100||ms==200||ms==1000);timer_of(t)->period=ms;}
static void run_timer(Timer *t){void (*f)(void *);memcpy(&f,t->bytes+TIO_STOCK_TIMER_CB,sizeof f);f(t);}
static void foreign_cb(void *t){(void)t;}
static void *stream_memalign(size_t a,size_t n){assert(a==64);if(fail_alloc)return NULL;void *p=NULL;assert(!posix_memalign(&p,64,n));allocs++;return p;}
static void stream_free(void *p){frees++;note('F');free(p);}
static void (*delete_cb)(void *);static void *delete_obj,*delete_owner;static unsigned delete_regs;
static bool fail_event;static void (*cb_of[IDS])(void *);static void *owner_of[IDS];
static void *stream_add_event(void *obj,void (*cb)(void *),uint32_t code,void *owner){assert(code==TIO_STOCK_EVENT_DELETE&&(uintptr_t)obj<IDS);if(fail_event)return NULL;cb_of[(uintptr_t)obj]=cb;owner_of[(uintptr_t)obj]=owner;delete_cb=cb;delete_obj=obj;delete_owner=owner;delete_regs++;return &delete_cb;}
static void *stream_event_user(void *e){assert(e==&delete_cb);return delete_owner;}
/* LVGL deletes an object: its DELETE event, then it is gone. Stock's clean of the menu root does that to our label. */
static bool dead[IDS];
static void lv_gone(void *o){const uintptr_t k=(uintptr_t)o;assert(k&&k<IDS&&!dead[k]);if(cb_of[k]){void *was=delete_owner;delete_owner=owner_of[k];cb_of[k](&delete_cb);delete_owner=was;}dead[k]=true;shown[k]=false;}
static void line_hidden(void *o,bool h){assert(o&&!dead[(uintptr_t)o]);shown[(uintptr_t)o]=!h;if(h)line_hides++;else line_shows++;}
static const M8RenderAPI m8_native_api={.delete_root=lv_gone,.hidden=line_hidden};
static void tn_lvgl_font(void *o,const char *s,unsigned width){assert(o==nav.line_label&&s[0]&&width==TIO_CORE_W);line_fonts++;}
static void native_label_text(void *o,const char *s){assert(o==nav.line_label&&!dead[(uintptr_t)o]&&!busy&&strlen(s)<sizeof line_copy[0]);strcpy(line_copy[(uintptr_t)o],s);line_sets++;}
#include "focus_native_sync.inc"
/* ---- checks ---- */
static FMControl *ctl(void){return nav.quad;}
/* ---- the line under the app in stock's own list: one large app at a time ---- */
static void place_at(float drawn,float sum){memcpy(app+TIO_STOCK_MENU_MOTION+TIO_STOCK_MOTION_POSITION,&drawn,4);memcpy(app+TIO_STOCK_MENU_MOTION+TIO_STOCK_MOTION_ACCUMULATOR,&sum,4);}
static void rest_at(int i){select_item(i);place_at((float)i,(float)i);}
static int item_of(unsigned tile){const M8Records *v=records();for(int i=0;i<m8_records_count(v);i++)if(m8_record_tile(v->begin+i*M8_RECORD_BYTES)==(int)tile)return i;assert(!"tile in the list");return -1;}
static unsigned live_timers(void){unsigned n=0;for(unsigned i=0;i<8;i++)n+=timers[i].live;return n;}
static const char *line_now(void){return nav.line_label&&shown[(uintptr_t)nav.line_label]?line_copy[(uintptr_t)nav.line_label]:"";}
static void line_is(const char *want_text){if(strcmp(line_now(),want_text)){fprintf(stderr,"line '%s', want '%s'\n",line_now(),want_text);abort();}}
static void line_at(unsigned tile,const char *en,const char *zh){for(lang_now=0;lang_now<2;lang_now++){rest_at(item_of(tile));run_timer(timer_of(nav.line_timer));line_is(lang_now?zh:en);}lang_now=0;}
static void line_checks(void){
 static const uint8_t ids[]={5,3,0,2,4,1};const int music_i=9+3,pomodoro_i=9+1;
 build(9,ids,6,2);stored_rows=TML_CAROUSEL;link_up=true;fixture=(TSLive){0};nav.line_label=nav.line_timer=NULL;
 for(unsigned i=0;i<8;i++)if(timers[i].live)timers[i].live=false;
 assert(item_of(TIO_TILE_MUSIC)==music_i&&item_of(TIO_TILE_FOCUS)==pomodoro_i);
 /* Nothing to say: a timer, and no object on RayNeo's list. */
 rest_at(music_i);unsigned objects_made=made,creates=timer_creates;fm_show(app);assert(!ctl()&&nav.line_timer&&live_timers()==1&&timer_creates==creates+1&&timer_of(nav.line_timer)->period==200&&made==objects_made);
 fm_show(app);assert(live_timers()==1&&timer_creates==creates+1);   /* shown again: the same timer */
 for(int i=0;i<17;i++){rest_at(i);run_timer(timer_of(nav.line_timer));}assert(made==objects_made&&!nav.line_label);
 /* Every tile's line, in both languages; RayNeo's own entries, plug-ins and our other tiles have none. */
 fixture=(TSLive){.pomodoro=true,.pomodoro_ms=18*60000+42000,.music_title="Blinding Lights",.nav_active=true,.nav_remaining_m=1200};
 line_at(TIO_TILE_MUSIC,"Playing \xc2\xb7 Blinding Lights","正在播放 \xc2\xb7 Blinding Lights");
 void *label_was=nav.line_label;const uintptr_t k=(uintptr_t)label_was;assert(made==objects_made+1&&parent_of[k]==&menu_root&&px[k]==40&&py[k]==149&&pw[k]==460&&ph[k]==20&&cb_of[k]&&owner_of[k]==&nav);
 line_at(TIO_TILE_FOCUS,"18:42 left","剩余 18:42");line_at(TIO_TILE_NAVIGATION,"1.2 km to go","剩余 1.2 公里");
 fixture.nav_remaining_m=640;line_at(TIO_TILE_NAVIGATION,"640 m to go","剩余 640 米");
 for(int i=0;i<17;i++)if(i<9||i>=15){rest_at(i);run_timer(timer_of(nav.line_timer));line_is("");}
 line_at(TIO_TILE_APPS,"","");line_at(TIO_TILE_DISPLAY,"","");line_at(TIO_TILE_TUNER,"","");
 link_up=false;line_at(TIO_TILE_MUSIC,"Phone not connected","手机未连接");line_at(TIO_TILE_NAVIGATION,"Phone not connected","手机未连接");line_at(TIO_TILE_FOCUS,"18:42 left","剩余 18:42");link_up=true;
 /* A title that is too long: 57 letters of 8 px, the last an ellipsis; a title that fills the row to the last letter stays whole. */
 fixture.music_title="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";rest_at(music_i);run_timer(timer_of(nav.line_timer));
 {const char *l=line_now();size_t n=strlen(l);assert(tio_cells(l,n,TIO_CELL)==57*8&&!strcmp(l+n-3,"\xe2\x80\xa6"));}
 fixture.music_title="WMWMWMWMWMWMWMWMWMWMWMWMWMWMWMWMWMWMWMWMWMWMWMW";run_timer(timer_of(nav.line_timer));{const char *l=line_now();assert(tio_cells(l,strlen(l),TIO_CELL)==57*8&&!strstr(l,"\xe2\x80\xa6"));}
 fixture.music_title="Blinding Lights";run_timer(timer_of(nav.line_timer));line_is("Playing \xc2\xb7 Blinding Lights");
 /* The same line again draws nothing: no text set, no font chosen, no flag changed. */
 {unsigned a=line_sets,b=line_shows,c=line_hides,f=line_fonts;for(unsigned i=0;i<5;i++)run_timer(timer_of(nav.line_timer));assert(line_sets==a&&line_shows==b&&line_hides==c&&line_fonts==f);}
 /* The turn. The first counts of the knob move only its sum: the line goes with that very count (m8_hook_knob ends in fm_sync), stays away while
  * the row slides, also when the next app is chosen already, and comes back with the text of the app the list rests on. */
 place_at((float)music_i,(float)music_i-.3f);fm_sync(app);line_is("");
 place_at((float)music_i-.2f,(float)music_i-.4f);run_timer(timer_of(nav.line_timer));line_is("");
 select_item(pomodoro_i);place_at((float)music_i-.6f,(float)pomodoro_i);run_timer(timer_of(nav.line_timer));line_is("");
 {unsigned h=line_hides;place_at((float)pomodoro_i+.3f,(float)pomodoro_i);run_timer(timer_of(nav.line_timer));assert(line_hides==h);}   /* hidden once */
 place_at((float)pomodoro_i,(float)pomodoro_i);run_timer(timer_of(nav.line_timer));line_is("18:42 left");
 /* Past the last entry stock's list goes on at the first, from half a tile outside it. */
 select_item(0);place_at(-.5f,0);fm_sync(app);line_is("");rest_at(music_i);run_timer(timer_of(nav.line_timer));line_is("Playing \xc2\xb7 Blinding Lights");
 /* An index outside the list, and a list that is not whole. */
 select_item(15);place_at(15,15);run_timer(timer_of(nav.line_timer));line_is("");select_item(-1);place_at(-1,-1);run_timer(timer_of(nav.line_timer));line_is("");
 {M8Records *v=records();uint8_t *end=v->end;rest_at(music_i);v->end-=3;run_timer(timer_of(nav.line_timer));line_is("");v->end=end;run_timer(timer_of(nav.line_timer));assert(line_now()[0]);}
 {M8Records *v=records();M8Records keep=*v;v->end=v->begin+music_i*M8_RECORD_BYTES;run_timer(timer_of(nav.line_timer));line_is("");*v=keep;run_timer(timer_of(nav.line_timer));assert(line_now()[0]);}   /* fewer records than the index */
 /* A page of ours over the list, a hidden list; a sleeping panel is not touched and asked for once a second. */
 {bool *over[]={&camera_up,&apps_up,&nav_up,&music_up,&focus_up,&tuner_up,&parent_hidden};for(unsigned i=0;i<7;i++){*over[i]=true;fm_sync(app);line_is("");*over[i]=false;run_timer(timer_of(nav.line_timer));assert(line_now()[0]);}}
 {unsigned a=line_sets,b=line_hides;screen_on=false;fixture.music_title="Next";run_timer(timer_of(nav.line_timer));assert(line_sets==a&&line_hides==b&&timer_of(nav.line_timer)->period==1000);
  screen_on=true;run_timer(timer_of(nav.line_timer));line_is("Playing \xc2\xb7 Next");assert(timer_of(nav.line_timer)->period==200);}
 /* The renderer draws: the text waits, but a line that must go goes. */
 busy=true;fixture.music_title="Later";run_timer(timer_of(nav.line_timer));line_is("Playing \xc2\xb7 Next");music_up=true;run_timer(timer_of(nav.line_timer));line_is("");music_up=false;busy=false;
 run_timer(timer_of(nav.line_timer));line_is("Playing \xc2\xb7 Later");
 /* The song ends: no line. */
 fixture.music_title=NULL;run_timer(timer_of(nav.line_timer));line_is("");fixture.music_title="Later";run_timer(timer_of(nav.line_timer));assert(nav.line_label==label_was&&line_now()[0]);
 /* Stock rebuilds its list: it deletes every child of the root, our label too. Our pointer goes with it and the next turn of the timer makes another. */
 lv_gone(nav.line_label);assert(!nav.line_label&&nav.line_timer);build(9,ids,6,2);rest_at(music_i);run_timer(timer_of(nav.line_timer));assert(nav.line_label&&nav.line_label!=label_was);line_is("Playing \xc2\xb7 Later");
 /* No event for its end: no label is kept, so none can outlive its object. */
 lv_gone(nav.line_label);fail_event=true;run_timer(timer_of(nav.line_timer));assert(!nav.line_label&&dead[made]);fail_event=false;run_timer(timer_of(nav.line_timer));assert(line_now()[0]);
 /* The list hides: label and timer go; it shows: they come. */
 {void *o=nav.line_label;fm_hide(app);assert(!nav.line_label&&!nav.line_timer&&dead[(uintptr_t)o]&&live_timers()==0);fm_sync(app);assert(!nav.line_label);fm_show(app);assert(nav.line_timer&&line_now()[0]);}
 /* The grid takes the place of the list, and back, by the phone's setting and by a show. */
 {void *o=nav.line_label;stored_rows=3;fm_relayout(3);assert(ctl()&&!nav.line_label&&!nav.line_timer&&dead[(uintptr_t)o]&&live_timers()==1);
  stored_rows=TML_CAROUSEL;fm_relayout(TML_CAROUSEL);assert(!ctl()&&nav.line_timer&&line_now()[0]&&live_timers()==1);
  stored_rows=3;fm_show(app);assert(ctl()&&!nav.line_timer);stored_rows=TML_CAROUSEL;fm_show(app);assert(!ctl()&&nav.line_timer&&line_now()[0]&&live_timers()==1);}
 /* The same choice of one large app at a time while a page of ours is over the list (0), while the panel is dark (1), and when the grid had no controller
  * (2, 3): the line is made as soon as the page closes or the panel wakes, without another show. A list that is hidden gets no timer (4). */
 for(unsigned way=0;way<5;way++){const bool page=way==0||way==2,dark=way==1||way==3;
  stored_rows=3;fm_show(app);assert(ctl()&&!nav.line_timer);if(way==2||way==3)fm_destroy(app);
  music_up=page;screen_on=!dark;parent_hidden=way==4;stored_rows=TML_CAROUSEL;const unsigned objects=made,sets=line_sets;fm_relayout(TML_CAROUSEL);
  assert(!ctl()&&!nav.line_label&&made==objects&&line_sets==sets);
  music_up=parent_hidden=false;screen_on=true;
  if(way==4){assert(!nav.line_timer&&live_timers()==0);fm_show(app);assert(line_now()[0]);continue;}
  if(!nav.line_timer){fprintf(stderr,"no line after the change from the grid, way %u\n",way);abort();}
  assert(live_timers()==1);run_timer(timer_of(nav.line_timer));line_is("Playing \xc2\xb7 Later");}
 /* The menu goes (m8_hook_destroy calls fm_destroy before it frees the slot). */
 {void *o=nav.line_label;fm_destroy(app);assert(!nav.line_label&&!nav.line_timer&&dead[(uintptr_t)o]&&live_timers()==0);}
 /* Not for a menu that is not the view manager's, nor for an unarmed one. */
 put(vm,TIO_STOCK_MANAGER_MENU,other_menu);fm_show(app);assert(!nav.line_timer);put(vm,TIO_STOCK_MANAGER_MENU,app);unarmed=true;fm_show(app);unarmed=false;assert(!nav.line_timer);
 /* A menu that goes without fm_destroy (its tail was overwritten): stock deletes the root's children, and the timer ends itself without a look at the
  * old menu, whose memory may be another's by then. */
 fm_show(app);assert(line_now()[0]);lv_gone(nav.line_label);{Timer *t=timer_of(nav.line_timer);put(vm,TIO_STOCK_MANAGER_MENU,NULL);run_timer(t);assert(!t->live&&!nav.line_timer);put(vm,TIO_STOCK_MANAGER_MENU,app);}
 puts("PASS the line under the app in stock's own list: Music, Pomodoro and Cuckoo Nav in English and Chinese, none for the others, none while the list turns, cut with an ellipsis, gone with the list, the root's children, a page and the grid");
}
static unsigned size_of(unsigned rows){return rows==3?28:32;}
static int cell_cx(unsigned cell){return 92+178*(int)(cell%3);}
static int cell_top(unsigned rows,unsigned cell){return TIO_MENU_T1+2+(int)(cell/3)*(rows==3?36:58);}
static const unsigned module_text[]={TT_GRID_DISPLAY,TT_TILE_NAVIGATION,TT_TILE_MUSIC,TT_TILE_FOCUS,TT_TILE_TUNER,TT_TILE_APPS,TT_TILE_CAMERA};
static FMList want;   /* the list as the model reads it: the item kinds the overlay must show */
static void expect_list(void){assert(fm_list_read(app,&layout,adopted.ids,adopted.count,&want));}
/* A drawn frame at `sel`: every cell of its page against stock's tiles. A stock record: the picture that
 * stock's tile image has (tio_lv_image_get_src of [tile+image]), shrunk into the icon canvas at the focus gain, one black pixel on each side, its image cell empty. A
 * plug-in: its image cell shows that source, pivot 0,0, scaled by stock's own rule to the icon box and centred on it, dimmed to the
 * focus gain with menu_opa. Both: the name is a copy of stock's label text ([tile+label]). A module record: its art and
 * name, no image. */
static void drawn(unsigned sel){
 FMControl *c=ctl();assert(c&&c->view.root&&shown[(uintptr_t)c->view.root]&&c->view.selected==(int)sel&&c->selection==(int)sel);
 assert(c->view.tiles.count==want.count&&c->view.tiles.records==want.records&&!memcmp(c->view.tiles.id,want.id,want.count));
 const unsigned rows=c->view.rows,per=rows*3,size=size_of(rows),cell=sel%per;
 const char *focused=want.id[sel]==FM_LIST_STOCK?label_text[sel]:tio_text(module_text[want.id[sel]],lang_now);
 assert(!strcmp(texts[(uintptr_t)c->view.name],focused)&&texts[(uintptr_t)c->view.name]!=label_text[sel]);
 for(unsigned i=0;i<FM_CELLS;i++){
  const unsigned at=sel/per*per+i;const bool show=i<per&&at<want.count;const bool module=show&&want.id[at]!=FM_LIST_STOCK;const uintptr_t im=(uintptr_t)c->view.images[i],ic=(uintptr_t)c->view.icons[i];
  const M8Image *src=show&&!module?stock_images[at].src:NULL;const bool grey=src&&src->magic==0x19&&src->cf==9;
  assert(parent_of[im]==c->view.root&&shown[ic]==(module||grey));assert(cell_src[im]==(grey?NULL:(const void *)src));
  if(grey){const uint8_t *q=canvas_px[ic];assert(pw[ic]==(int)size&&ph[ic]==(int)size&&px[ic]==cell_cx(i)-(int)size/2&&py[ic]==cell_top(rows,i));
   for(unsigned k=0;k<size*size;k++){const unsigned x=k%size,y=k/size;const bool edge=!x||!y||x==size-1||y==size-1;assert(q[k]==(edge?0u:i==cell?255u:0x77u));}}
  const bool pictured=src&&!grey&&(src_w[at]||src_h[at])&&src_w[at]&&src_h[at];assert(shown[im]==pictured);
  if(show)assert(!strcmp(texts[(uintptr_t)c->view.labels[i]],module?tio_text(module_text[want.id[at]],lang_now):label_text[at]));
  if(pictured){const unsigned w=src_w[at],h=src_h[at],scale=size*256/(w>h?w:h);
   assert(cell_scale[im]==scale&&cell_pivots[im]>0&&cell_opa[im]==(i==cell?255u:0x77u)&&pw[im]==(int)w&&ph[im]==(int)h);
   assert(px[im]==cell_cx(i)-(int)(w*scale/256)/2&&py[im]==cell_top(rows,i)+((int)size-(int)(h*scale/256))/2);}
 }
}
/* The overlay stood down: hidden, nothing selected, no list held; the stock list shows. */
static void stood_down(void){FMControl *c=ctl();assert(c&&c->view.root&&!shown[(uintptr_t)c->view.root]&&c->selection==-1&&c->view.selected==-1&&c->view.tiles.count==0);}
static void sync_at(int sel){select_item(sel);now+=1100;fm_sync(app);if(ctl())(void)fm_view_step(&ctl()->view,now+400);}
static void good(unsigned sel){expect_list();sync_at((int)sel);drawn(sel);}
int main(void){
 static const uint8_t ids[]={5,3,0,2,4,1};picture[5]=picture[7]=255;memset(picture+16*4,0x11,sizeof picture-16*4);
 adopted.count=6;memset(adopted.rank,255,sizeof adopted.rank);for(unsigned r=0;r<6;r++){adopted.ids[r]=ids[r];adopted.rank[ids[r]]=(uint8_t)r;}
 nav.music=&music_slot;nav.focus=&focus_slot;nav.camera=&camera_slot;tail_storage.navigation=&nav;
 tio_view_manager_global=vm;put(vm,TIO_STOCK_MANAGER_ROOT,&vm_parent);put(vm,TIO_STOCK_MANAGER_MENU,app);put(app,TIO_STOCK_MENU_ROOT,&menu_root);
 /* slot(), detail(), fm_menu_plain() as on 1.0.6.11: unarmed is busy and never plain; any open module page, service or tail page is busy. */
 unarmed=true;assert(!slot(app)&&detail(app)&&!fm_menu_plain(app));unarmed=false;assert(slot(app)==&nav&&!detail(app)&&fm_menu_plain(app));
 {bool *open[]={&camera_up,&apps_up,&nav_up,&music_up,&focus_up,&tuner_up};for(unsigned i=0;i<6;i++){*open[i]=true;assert(detail(app)&&!fm_menu_plain(app));*open[i]=false;}}
 /* The tail page (Display Test) needs no slot block: a menu whose slot block could not be allocated is busy under it as well. */
 {static _Alignas(16) uint8_t page[64];tail_storage.page=(M8Page *)page;   /* detail() only tests the pointer */assert(detail(app)&&!fm_menu_plain(app));
  tail_storage.navigation=NULL;assert(!slot(app)&&detail(app)&&!fm_menu_plain(app));
  tail_storage.page=NULL;assert(!detail(app)&&fm_menu_plain(app));tail_storage.navigation=&nav;}
 build(9,ids,6,2);select_item(0);
 /* The grid's parent is the view manager's root, only for the manager's own menu, and only at least 540 x 220. Every other
  * case shows no overlay (trace 160), allocates nothing and leaves the stock list. The carousel layout (1) is stock's list: no controller. */
 put(vm,TIO_STOCK_MANAGER_MENU,other_menu);fm_show(app);assert(!ctl()&&allocs==0&&refusals==1);put(vm,TIO_STOCK_MANAGER_MENU,app);
 put(vm,TIO_STOCK_MANAGER_ROOT,NULL);fm_show(app);assert(!ctl()&&allocs==0&&refusals==2);put(vm,TIO_STOCK_MANAGER_ROOT,&vm_parent);
 parent_w=539;fm_show(app);assert(!ctl()&&refusals==3);parent_w=540;parent_h=219;fm_show(app);assert(!ctl()&&refusals==4);parent_h=180;fm_show(app);assert(!ctl()&&refusals==5);parent_h=220;
 stored_rows=TML_CAROUSEL;fm_show(app);assert(!ctl()&&allocs==0&&refusals==5);stored_rows=3;
 fail_alloc=true;fm_show(app);assert(!ctl()&&allocs==0);fail_alloc=false;
 busy=true;fm_show(app);assert(!ctl()&&allocs==0);busy=false;
 unarmed=true;fm_show(app);assert(!ctl()&&allocs==0);unarmed=false;
 /* A good show: one controller, its root on the view manager's parent (not the menu root), deleted-event registered on it, nine image
  * cells on the root, the 100 ms timer, layout 3, and the first sync draws stock's list as the grid. */
 fm_show(app);FMControl *c=ctl();assert(c&&allocs==1&&c->app==app&&c->enabled&&c->desired_rows==3&&c->view.rows==3);
 assert(parent_of[(uintptr_t)c->view.root]==&vm_parent&&delete_obj==c->view.root&&delete_owner==c&&image_creates==FM_CELLS&&live_timers()==1&&timer_of(c->timer)->period==100&&aligns==FM_CELLS+3);
 expect_list();assert(want.count==17&&want.records==15);for(unsigned i=0;i<17;i++)assert(want.id[i]==(i>=9&&i<15?ids[i-9]:FM_LIST_STOCK));
 drawn(0);
 /* RD3 and the item callbacks: every item in both grid layouts, read from stock's tiles at each draw. */
 for(unsigned rows=3;rows>=2;rows--){c->desired_rows=rows;for(unsigned sel=0;sel<17;sel++){good(sel);assert(c->view.rows==rows);}}
 /* The page of nine stock records draws nothing scaled. */
 c->desired_rows=3;good(16);{unsigned n=scales;good(8);good(0);assert(scales==n);}c->desired_rows=2;good(0);
 /* A tile without an image object, a source without a header, a zero-width header: that item shows its name only. A stock record whose
  * picture has another format keeps the scaled image cell. */
 {uint8_t keep[sizeof(void *)];memcpy(keep,tile_at(1)+TIO_STOCK_MENU_TILE_IMAGE,sizeof keep);put(tile_at(1),TIO_STOCK_MENU_TILE_IMAGE,NULL);stock_images[1].src=NULL;
  unsigned reads=src_reads;good(2);assert(!shown[(uintptr_t)c->view.images[1]]&&!cell_src[(uintptr_t)c->view.images[1]]&&src_reads>reads);
  memcpy(tile_at(1)+TIO_STOCK_MENU_TILE_IMAGE,keep,sizeof keep);stock_images[1].src=&sources[1];}
 src_w[15]=src_h[15]=0;good(16);assert(!shown[(uintptr_t)c->view.images[3]]);src_w[15]=68;src_h[15]=48;
 src_w[16]=0;good(16);src_w[16]=60;good(16);
 {static const M8Image argb={.magic=0x19,.cf=16};M8Image keep=sources[3];sources[3]=argb;good(8);good(4);assert(shown[(uintptr_t)c->view.images[3]]&&!shown[(uintptr_t)c->view.icons[3]]);sources[3]=keep;good(8);good(4);}
 /* The labels are read again at each full refresh (stock's relabel changes the text only). */
 snprintf(label_text[0],64,"Renamed");good(1);snprintf(label_text[0],64,"Fixture 0");
 /* The list rule at every sync: any of these stands the overlay down, and the next good list brings it back. */
 #define DOWN(change,undo) do{change;sync_at(5);stood_down();undo;good(5);}while(0)
 DOWN((adopted.ids[0]=3,adopted.ids[1]=5),(adopted.ids[0]=5,adopted.ids[1]=3));                                        /* module order differs from the model */
 DOWN(adopted.count=5,adopted.count=6);                                                                                    /* module count differs */
 DOWN(put(app,TIO_STOCK_MENU_TILE_END,tile_at(tile_count-1)),put(app,TIO_STOCK_MENU_TILE_END,tile_at(tile_count)));     /* tiles != records + plug-ins */
 DOWN(put(app,TIO_STOCK_MENU_TILE_END,tile_at(tile_count)-sizeof(uint32_t)),put(app,TIO_STOCK_MENU_TILE_END,tile_at(tile_count)));   /* a partial tile vector */
 DOWN(put(tile_at(7),TIO_STOCK_MENU_TILE_LABEL,NULL),put(tile_at(7),TIO_STOCK_MENU_TILE_LABEL,&stock_labels[7]));       /* a tile without its label */
 DOWN(put(tile_at(16),TIO_STOCK_MENU_TILE_OBJ,NULL),put(tile_at(16),TIO_STOCK_MENU_TILE_OBJ,&stock_objects[16]));       /* a tile without its object */
 DOWN(put(app,TIO_STOCK_MENU_PLUGINS_END,plug_mem+TIO_STOCK_PLUGIN_BYTES),put(app,TIO_STOCK_MENU_PLUGINS_END,plug_mem+plug_count*TIO_STOCK_PLUGIN_BYTES));   /* plug-ins and tiles disagree */
 DOWN(build(9,NULL,0,2),build(9,ids,6,2));                                                                               /* the records hook did not run */
 DOWN(build(58,ids,6,1),build(9,ids,6,2));                                                                               /* 65 tiles: over 64 */
 {M8Records *v=records();uint8_t r[M8_RECORD_BYTES];memcpy(r,v->begin,sizeof r);memcpy(v->begin,v->begin+9*M8_RECORD_BYTES,sizeof r);memcpy(v->begin+9*M8_RECORD_BYTES,r,sizeof r);
  sync_at(5);stood_down();build(9,ids,6,2);good(5);}                                                                     /* a module record before a stock record */
 /* fm_sync's index check against the list count, and the other stand-down reasons of fm_sync. */
 sync_at(17);stood_down();good(16);sync_at(-1);stood_down();good(16);
 DOWN(c->desired_rows=TML_CAROUSEL,c->desired_rows=2);DOWN(nav_up=true,nav_up=false);DOWN(parent_hidden=true,parent_hidden=false);DOWN(c->enabled=false,c->enabled=true);
 /* Another good list (three module records, plug-ins after them): read at run time, never assumed. */
 {static const uint8_t three[]={5,0,3};adopted.count=3;memcpy(adopted.ids,three,3);build(9,three,3,2);good(11);assert(want.count==14&&want.records==12&&want.id[9]==5&&want.id[12]==FM_LIST_STOCK);
  adopted.count=6;memcpy(adopted.ids,ids,6);build(9,ids,6,2);good(11);}
 /* Live state (read only): dots on module items with a running state, never on stock's items. */
 c->desired_rows=2;link_up=true;fixture=(TSLive){.pomodoro=true,.pomodoro_ms=60000,.music_title="x",.nav_active=true,.nav_remaining_m=300,.camera=true};
 for(unsigned sel=0;sel<17;sel+=6){good(sel);assert(c->view.live_mask==((1u<<TIO_TILE_NAVIGATION)|(1u<<TIO_TILE_MUSIC)|(1u<<TIO_TILE_FOCUS)|(1u<<TIO_TILE_CAMERA)));
  for(unsigned i=0;i<6;i++){unsigned at=sel/6*6+i;bool dot=at<17&&want.id[at]!=FM_LIST_STOCK&&(c->view.live_mask>>want.id[at]&1);assert(shown[(uintptr_t)c->view.dots[i]]==dot);}}
 fixture=(TSLive){0};good(0);assert(c->view.live_mask==0);
 /* The dashboard's live status (fm_board_live) and the menu's have the song from media_song, asked once at each call and never kept: on a page
  * without the Music page's session, in a menu object without its slot block, and without a menu object, where only the link, the timer and
  * the song are known. It doesn't need RayNeo's app link either. */
 {TSLive l;static const struct {bool menu,slot;} way[]={{true,true},{true,false},{false,true}};void *music=nav.music;nav.music=NULL;
  for(unsigned w=0;w<3;w++)for(unsigned linked=0;linked<2;linked++){const bool all=way[w].menu&&way[w].slot;link_up=linked;
   put(vm,TIO_STOCK_MANAGER_MENU,way[w].menu?app:NULL);tail_storage.navigation=way[w].slot?&nav:NULL;
   fixture=(TSLive){.pomodoro=true,.pomodoro_ms=60000,.music_title="Blue in Green",.nav_active=true,.camera=true};
   memset(&l,0x5a,sizeof l);unsigned asks=song_asks;assert(fm_board_live(now,&l)==way[w].menu&&song_asks==asks+1);
   assert(l.music_playing&&!strcmp(l.music_title,"Blue in Green")&&l.phone==linked&&l.pomodoro&&l.pomodoro_ms==60000&&l.nav_active==all&&l.camera==all);
   now+=60000;fixture.music_title="So What";   /* the timers stood still for a minute: the first call after it has the present song */
   assert(fm_board_live(now,&l)==way[w].menu&&song_asks==asks+2&&l.music_playing&&!strcmp(l.music_title,"So What"));
   fixture.music_title=NULL;assert(fm_board_live(now,&l)==way[w].menu&&song_asks==asks+3&&!l.music_playing&&!l.music_title);}
  nav.music=music;put(vm,TIO_STOCK_MANAGER_MENU,app);tail_storage.navigation=&nav;link_up=true;fixture=(TSLive){0};good(0);}
 /* Language: the relabel flag redraws; module names follow the module language, stock's names stay stock's text. */
 lang_now=1;c->relabel=true;good(9);assert(!c->relabel);lang_now=0;c->relabel=true;good(9);
 /* fm_list_changing (the records hook, before stock's rebuild cleans its tiles): every cell's source to NULL, the view suspended and
  * hidden, before stock releases anything; the next sync reads the new list and binds again. */
 good(3);{unsigned cl=src_clears;fm_list_changing(app);assert(src_clears-cl==FM_CELLS&&!shown[(uintptr_t)c->view.root]&&c->selection==-1&&c->view.tiles.count==0);
  for(unsigned i=0;i<FM_CELLS;i++)assert(!cell_src[(uintptr_t)c->view.images[i]]);}
 good(3);unarmed=true;fm_list_changing(app);unarmed=false;assert(shown[(uintptr_t)c->view.root]);   /* an unarmed menu has no controller to suspend */
 /* tick(): the active rate while enabled and awake, 1000 ms hidden; fm_show puts it back. */
 run_timer(timer_of(c->timer));assert(timer_of(c->timer)->period==100);
 fm_hide(app);assert(!c->enabled&&!shown[(uintptr_t)c->view.root]&&c->selection==-1);run_timer(timer_of(c->timer));assert(timer_of(c->timer)->period==1000);
 fm_show(app);assert(ctl()==c&&c->enabled&&allocs==1&&timer_of(c->timer)->period==100);good(3);
 /* A layout switch applies at once. To 2: the controller re-lays; to 1: the controller goes, detached first (every cell's source
  * NULL before the root is deleted and the block freed); back to 3 with no controller: fm_show of the manager's menu at once. */
 stored_rows=2;fm_relayout(2);assert(ctl()==c&&c->desired_rows==2);good(3);assert(c->view.rows==2);   /* the layout is stored first, then applied */
 fm_relayout(0);fm_relayout(4);assert(ctl()==c&&c->desired_rows==2);
 log_n=0;memset(order_log,0,sizeof order_log);stored_rows=TML_CAROUSEL;fm_relayout(TML_CAROUSEL);
 assert(!ctl()&&frees==1&&!strncmp(order_log,"SSSSSSSSS",FM_CELLS)&&strchr(order_log,'D')&&strchr(order_log,'F')&&strchr(order_log,'D')>order_log+FM_CELLS-1);
 assert(live_timers()==1&&nav.line_timer);   /* the grid's timer is gone; the line's runs over stock's list */
 fm_relayout(TML_CAROUSEL);assert(!ctl()&&allocs==1&&live_timers()==1);
 stored_rows=3;nav_up=true;fm_relayout(3);assert(!ctl());nav_up=false;            /* not plain: no overlay */
 put(vm,TIO_STOCK_MANAGER_MENU,NULL);fm_relayout(3);assert(!ctl());put(vm,TIO_STOCK_MANAGER_MENU,app);
 unarmed=true;fm_relayout(3);assert(!ctl());unarmed=false;
 fm_relayout(3);c=ctl();assert(!nav.line_timer&&c&&allocs==2&&c->desired_rows==3);good(8);
 /* fm_show while the stored layout is the carousel: the controller goes. */
 stored_rows=TML_CAROUSEL;fm_show(app);assert(!ctl()&&frees==2);stored_rows=3;fm_show(app);c=ctl();assert(c&&allocs==3);good(0);
 /* To layout 1 while a module page is open (the menu is not plain): the controller still goes at once. */
 nav_up=true;stored_rows=TML_CAROUSEL;fm_relayout(TML_CAROUSEL);assert(!ctl()&&frees==3);nav_up=false;stored_rows=3;fm_show(app);c=ctl();assert(c&&allocs==4);good(0);
 /* fm_destroy with a busy renderer: detached and unlinked at once, the block retires at the next tick when the renderer is idle. */
 {Timer *t=timer_of(c->timer);busy=true;unsigned cl=src_clears;fm_destroy(app);busy=false;assert(!ctl()&&src_clears-cl==FM_CELLS&&t->live&&frees==3&&!shown[(uintptr_t)c->view.root]);
  /* room(): one controller at most; the retiree goes first, then a new one is made */
  unsigned td=timer_deletes;fm_show(app);assert(frees==4&&timer_deletes==td+1&&ctl()&&ctl()!=c&&allocs==5);c=ctl();good(1);}
 /* Another menu's live controller holds the room: no second controller. */
 {FMControl *mine=c;nav.quad=NULL;fm_show(app);assert(!ctl()&&allocs==5);nav.quad=mine;}
 /* A foreign timer in stock's list is skipped by room() and fm_relayout. */
 {Timer *f=stream_timer_create(foreign_cb,500,NULL);stored_rows=2;fm_relayout(2);assert(ctl()==c&&c->desired_rows==2);stream_timer_delete(f);}
 /* stock deletes the root (the menu goes): the deleted event unlinks the controller, the next tick frees it. */
 {Timer *t=timer_of(c->timer);delete_cb(&delete_cb);assert(!ctl()&&c->closing&&!c->app&&!c->view.root);run_timer(t);assert(!t->live&&frees==5);}
 assert(allocs==frees);line_checks();assert(allocs==frees);free(records()->begin);
 puts("PASS native fm_sync 1.0.7.22: the grid over stock's own list through the stock offsets: P2 parent (manager menu, 540x220, trace 160), no controller in the carousel layout, stock names copied, stock pictures shrunk into the canvas and plug-in icons bound, fitted and dimmed per item, the strict list rule and the index check stand down and recover, fm_list_changing and fm_destroy detach first, layout switches at once, one controller, deferred retirement; the dashboard has the song with and without a menu object");
}
#endif
