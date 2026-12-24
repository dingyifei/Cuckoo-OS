/* Which font every label of our own pages is drawn in: the real pages (menu, the line in RayNeo's own app list, navigation, Pomodoro, tuner, camera, PIN screen, My Apps, a mini-app,
 * the dashboard card, a card of the phone's editor), the real widgets (nav_lvgl.c, app_lvgl.c, dashboard-v1/native.c,
 * dashboard-editor-v1/editor_native.c) and the real fonts (font_test.c) on stubbed stock.
 * Each page is drawn in its states, in English and Chinese, at both text sizes, with short and long texts. Of every label that shows:
 *   - its font is one of our pixel fonts, or the page and the size are in `smooth` below;
 *   - a pixel font holds every character of the text, so no row mixes two fonts, and the text fits the label's box;
 *   - each label a page makes was seen with a text, but for the ones the page says it never shows. So a new label needs a state here.
 * tests/page_fonts_test.py builds and runs this, and holds the list of the source files that ask for a font.
 * PAGE_SHOT(name) is called for every state that is drawn; a program that includes this file can draw a picture there. */
#include "focus-v1/focus_menu.h"
#include "focus-v1/focus_view.h"
#include "focus-v1/menu_line.h"
#include "focus-v1/tile_state.h"
#include "tuner-v1/tuner_view.h"
#include "lock-v1/lock_view.h"
#include "camera-v1/camera_native.h"
#include "app-runtime-v1/app_shelf.h"
#include "app-runtime-v1/app_lvgl.h"
#include "dashboard-v1/card.h"
#include "dashboard-editor-v1/editor.h"
#include "navigation-runtime-v1/nav_lvgl.h"
#include "menu8-renderer.h"
#include "image-upload-test/render_idle.h"
#include "common-v1/tio_text.h"
#include "font-v1/font_test.h"
#include "font-v1/font_abi.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef PAGE_SHOT
#define PAGE_SHOT(name) ((void)(name))
#endif
/* The labels of 26, 28, 32 and 48 px, each with the width of the longest text that it showed in our enlarged letters (tft_big_font), in English and in
 * Chinese; {0,0}: the label does not ask for them and stays smooth. */
static const struct {const char *page;int size;int width[2];} large[]={
 /* the distance */
 {"navigation",32,{96,96}},
 /* the messages of the PIN page */
 {"lock",32,{288,224}},
 /* the percentages of the Mac card */
 {"card",32,{64,64}},
 /* the time */
 {"pomodoro",48,{144,144}},
 /* the note */
 {"tuner",48,{48,48}},
 /* the zoom */
 {"camera",26,{72,72}},
 /* a text of 28 px */
 {"mini-app",28,{192,144}},
 /* a text of 28 px */
 {"editor-card",28,{0,0}},
};
static int widest[sizeof large/sizeof *large][2];
static unsigned lang;unsigned tio_lang(void){return lang;}

/* ---- stock's font manager: one node per size, its font with Roboto's line, and the punctuation wrapper ---- */
enum {SIZES=8};
static const int px[SIZES]={16,18,20,24,26,28,32,48};
static uint8_t node[SIZES][TIO_STOCK_FONT_NODE_FONT+sizeof(void *)];
static TFTFont stock[SIZES],wrap[SIZES];
static int at(int size){for(int i=0;i<SIZES;i++)if(px[i]==size)return i;assert(!"a size stock does not have");return 0;}
static const TFTFont *node_font(int size){const TFTFont *f;memcpy(&f,node[at(size)]+TIO_STOCK_FONT_NODE_FONT,sizeof f);return f;}
static void glyph_dsc(void){}
static const void *glyph_bitmap(const void *g,uint32_t c,void *b){(void)g;(void)c;return b;}
const TFTFont tio_lv_font_builtin={.get_glyph_dsc=glyph_dsc,.get_glyph_bitmap=(void (*)(void))glyph_bitmap};
void font_preload_reset(void){}
void *font_find_node(int route,int size,int style,void **first){(void)route;(void)style;(void)first;return node[at(size)];}
const TFTFont *app_font_get(int size,int pixel,int kind,int style){assert(!pixel&&!style);return kind?&wrap[at(size)]:node_font(size);}
const TFTFont *stock_punct_font(int size){return &wrap[at(size)];}
void *tio_lv_malloc(size_t n){return malloc(n);}
void tio_lv_free(void *p){free(p);}
/* The size of a stock font, 0 for one of ours. */
static int smooth_size(const TFTFont *f){for(int i=0;i<SIZES;i++)if(f==&stock[i])return px[i];return 0;}
/* A character's record in one of our fonts (its two words) and the table it is in, NULL when none on the chain has it. */
static const uint32_t *glyph_of(const TFTFont *f,uint32_t c,const TFTDsc **in){
 for(;f&&!smooth_size(f);f=f->fallback){const TFTDsc *d=f->dsc;
  for(unsigned i=0;i<(d->bits&(TFT_ABI_FMT_TXT_BITFIELD_BPP1-1u));i++){const TFTCmap *m=&d->cmaps[i];
   if(c<m->range_start||c-m->range_start>=m->range_length)continue;
   if(!m->unicode_list){*in=d;return d->glyph_dsc+2*(m->glyph_id_start+c-m->range_start);}
   for(unsigned k=0;k<m->list_length;k++)if(m->unicode_list[k]==c-m->range_start){*in=d;return d->glyph_dsc+2*(m->glyph_id_start+k);}
   break;}}
 return NULL;
}
static unsigned next_char(const char **s){const uint8_t *p=(const uint8_t *)*s;unsigned n=p[0]<0x80?1:p[0]<0xe0?2:p[0]<0xf0?3:4,c=n==1?p[0]:p[0]&(0x7fu>>n);
 for(unsigned i=1;i<n;i++)c=c<<6|(p[i]&63u);*s+=n;return c;}
/* How many times its table's glyphs one of our fonts draws them: the fonts of 20 and 24 px text have the first two of the three bitmap callbacks. */
static int scale_of(const TFTFont *f){
 return f->get_glyph_bitmap==((const TFTFont *)tft_page_font(20))->get_glyph_bitmap?1:f->get_glyph_bitmap==((const TFTFont *)tft_page_font(24))->get_glyph_bitmap?2:4;
}
/* The width of the widest row in our tables, -1 when a character is in none. */
static int pixel_width(const TFTFont *f,const char *s){
 int row=0,most=0,twice=scale_of(f);const TFTDsc *d;
 while(*s){unsigned c=next_char(&s);if(c=='\n'){row=0;continue;}const uint32_t *g=glyph_of(f,c,&d);if(!g)return -1;row+=(int)(g[0]>>24)*twice;if(row>most)most=row;}
 return most;
}
/* The size of the text that one of our enlarged fonts stands for, 0 for any other font. */
static int large_size(const TFTFont *f){for(int i=at(26);i<SIZES;i++)if(f!=&stock[i]&&f==tft_big_font(&stock[i],"0",0))return px[i];return 0;}
/* The first and the last pixel row of the text's ink, from the top of its label. */
static void pixel_ink(const TFTFont *f,const char *s,int *top,int *bottom){
 const int n=scale_of(f);int base=f->line_height-f->base_line;const TFTDsc *d;*top=10000;*bottom=-10000;
 while(*s){const unsigned c=next_char(&s);if(c=='\n'){base+=f->line_height;continue;}
  const uint32_t *g=glyph_of(f,c,&d);if(!g||!(g[1]&255)||!(g[1]>>8&255))continue;
  const int under=base-(int8_t)(g[1]>>24)*n,over=under-(int)(g[1]>>8&255)*n;if(over<*top)*top=over;if(under-1>*bottom)*bottom=under-1;}
}

/* ---- widgets ---- */
typedef struct Obj {struct Obj *parent;int x,y,w,h,align;bool hidden,label,gone;const TFTFont *font;const char *text;char copy[256];uint32_t rgb,fill;bool filled;const uint8_t *pixels;int pw,ph;} Obj;
static Obj objects[256];static unsigned made;
static void *mk(void *parent){assert(parent&&made<sizeof objects/sizeof *objects);Obj *o=&objects[made++];memset(o,0,sizeof *o);o->parent=parent;o->rgb=0x00ff00;return o;}
static void gone(void *o){assert(o);((Obj *)o)->gone=true;}
static void hide(void *o,bool yes){((Obj *)o)->hidden=yes;}
static bool root_set(void *o,void *parent){return o&&parent;}
const M8RenderAPI m8_native_api={.create_root=mk,.delete_root=gone,.hidden=hide,.configure_root=root_set};
void *stream_canvas_create(void *p){return mk(p);}
void *tio_lv_obj_create_ex(void *p,uint32_t f){(void)f;return mk(p);}
void *native_label_create(void *p){Obj *o=mk(p);o->label=true;o->text="";return o;}
void tio_lv_obj_delete(void *o){gone(o);}
void menu_text_font(void *o,void *font,uint32_t part){assert(font&&!part&&((Obj *)o)->label);((Obj *)o)->font=font;}
const void *tio_lv_obj_get_style_prop(void *o,uint32_t part,uint32_t prop){assert(!part&&prop==0x5a);return ((Obj *)o)->font;}
void nav_label_static(void *o,const char *s){((Obj *)o)->text=s;}
void native_label_text(void *o,const char *s){Obj *l=o;assert(strlen(s)<sizeof l->copy);strcpy(l->copy,s);l->text=l->copy;}
void stream_canvas_set_buffer(void *o,void *d,int32_t w,int32_t h,uint8_t cf){(void)cf;Obj *c=o;c->pixels=d;c->pw=w;c->ph=h;}
uint32_t stream_stride(uint32_t w,uint8_t cf){(void)cf;return w;}
void *stream_display_next(void *p){(void)p;return NULL;}
void stream_invalidate(void *o){(void)o;}
void native_align(void *o,int a,int x,int y){assert(a==1);((Obj *)o)->x=x;((Obj *)o)->y=y;}
void tio_lv_obj_set_size(void *o,int w,int h){((Obj *)o)->w=w;((Obj *)o)->h=h;}
void native_text_color(void *o,uint32_t rgb,uint32_t part){(void)part;((Obj *)o)->rgb=rgb;}
void dc_text_mode(void *o,unsigned mode){(void)o;(void)mode;}
void dc_remove_style(void *o){(void)o;}
void tio_lv_obj_remove_flag(void *o,uint32_t f){(void)o;(void)f;}
void tio_lv_obj_set_style_bg_color(void *o,uint32_t rgb,uint32_t part){(void)part;((Obj *)o)->fill=rgb;}
void tio_lv_obj_set_style_bg_opa(void *o,uint8_t a,uint32_t part){(void)part;((Obj *)o)->filled=a!=0;}
void tio_lv_obj_set_style_radius(void *o,int r,uint32_t part){(void)o;(void)r;(void)part;}
void tio_lv_obj_set_style_border_color(void *o,uint32_t c,uint32_t p){(void)o;(void)c;(void)p;}
void tio_lv_obj_set_style_border_width(void *o,int32_t w,uint32_t p){(void)o;(void)w;(void)p;}
void tap_lv_border_opa(void *o,uint8_t a,uint32_t p){(void)o;(void)a;(void)p;}
bool tio_render_graph_idle(TIOReadWord r,TIONextDisplay n){(void)r;(void)n;return true;}
uint32_t nav_always_on(const char *s){(void)s;return 1;}
void nav_release_always_on(const char *s,uint32_t t){(void)s;(void)t;}
void nav_screen_on(bool on){(void)on;}
int nav_force_off(void){return 0;}

/* ---- the check ---- */
/* What was seen of each page over all its states: label k is the k-th object that the page makes. */
typedef struct {const char *name;unsigned made;bool label[256],seen[256];} Page;
static Page pages[16];static Page *page_seen;
static unsigned failures,rows;static const char *page;static int screen;   /* screen: the parent every page is made on */
static bool shown(const Obj *o){for(;(const void *)o!=&screen;o=o->parent)if(o->hidden||o->gone)return false;return true;}
static void fail(const Obj *o,const char *why){
 failures++;printf("FAIL %s, %s, label %d \"%s\" (box %d x %d at %d, %d): %s\n",page,lang?"Chinese":"English",(int)(o-objects),o->text,o->w,o->h,o->x,o->y,why);
}
/* One drawn state. smooth_rows: this many of its rows may be in stock's font for their text (a character or a width), whatever the size. */
static void drawn_with(const char *state,unsigned smooth_rows){
 unsigned found=0;
 for(unsigned i=0;i<made;i++){Obj *o=&objects[i];if(!o->label||!shown(o)||!o->text[0])continue;
  page_seen->seen[i]=true;rows++;assert(o->font);
  const int size=smooth_size(o->font);char why[96];
  if(size){bool ok=false;for(unsigned k=0;k<sizeof large/sizeof *large;k++)ok|=large[k].size==size&&!large[k].width[0]&&!strcmp(large[k].page,page);
   if(!ok&&++found>smooth_rows){snprintf(why,sizeof why,"stock's smooth font of %d px",size);fail(o,why);}
   continue;}
  const int width=pixel_width(o->font,o->text);
  if(width<0)fail(o,"a character that our tables lack, so the row mixes two fonts");
  else if(width>o->w+(o->font->line_height==24?4:0)){   /* 24 px letters end in 2 blank px, and navigation takes 2 px of the last one (nav_view.c pick) */
   snprintf(why,sizeof why,"%d px wide, cut off by its box",width);fail(o,why);}
  /* Every row's whole line fits the box; the enlarged letters' line is higher than some boxes, so for them the ink of all rows does. */
  int lines=1;for(const char *c=o->text;*c;c++)lines+=*c=='\n';if(!large_size(o->font)&&o->font->line_height*lines>o->h)fail(o,"higher than its box");
  const int big=large_size(o->font);bool listed=!big;
  for(unsigned k=0;k<sizeof large/sizeof *large;k++)if(big&&large[k].size==big&&large[k].width[0]&&!strcmp(large[k].page,page)){listed=true;if(width>widest[k][lang])widest[k][lang]=width;}
  if(!listed)fail(o,"enlarged letters, but the list has no width for the label");
  int top,bottom;pixel_ink(o->font,o->text,&top,&bottom);if(top<0||bottom>=o->h)fail(o,"ink outside its box");}
 if(smooth_rows&&found<smooth_rows){failures++;printf("FAIL %s, %s: %u rows in stock's font, expected %u\n",page,state,found,smooth_rows);}
 PAGE_SHOT(state);
}
static void drawn(const char *state){drawn_with(state,0);}
/* The page shows this text. */
static void text_shown(const char *text){
 for(unsigned i=0;i<made;i++)if(objects[i].label&&shown(&objects[i])&&!strcmp(objects[i].text,text))return;
 failures++;printf("FAIL %s, %s: no label shows \"%s\"\n",page,lang?"Chinese":"English",text);
}
static void begin(const char *name){
 page=name;made=0;for(page_seen=pages;page_seen->name&&strcmp(page_seen->name,name);)page_seen++;assert(page_seen<pages+sizeof pages/sizeof *pages-1);page_seen->name=name;
}
static void end(void){if(made>page_seen->made)page_seen->made=made;for(unsigned i=0;i<made;i++)page_seen->label[i]=objects[i].label;}
/* Every label that the page made was seen with a text in one of its states, but for `never` labels that it makes and does not show. */
static void all_seen(const char *name,unsigned never){
 unsigned unseen=0;begin(name);for(unsigned i=0;i<page_seen->made;i++)unseen+=page_seen->label[i]&&!page_seen->seen[i];
 if(unseen==never)return;
 failures++;printf("FAIL %s: %u labels were never seen with a text, expected %u; draw a state that shows them:",name,unseen,never);
 for(unsigned i=0;i<page_seen->made;i++)if(page_seen->label[i]&&!page_seen->seen[i])printf(" object %u",i);
 puts("");
}

/* ---- the pages ---- */
/* Stock's items take their names from stock's list, in the glasses' language: here also a long one and one our tables don't hold. */
static const char *const stock_names[2][6]={{"Recorder","Live Captions","Live Answers","To-do","Teleprompter","Do Not Disturb"},{"录音","实时字幕","有问必答","待办","提词器","勿扰模式"}};
static const char *odd_name;
static const char *grid_label(void *menu,unsigned i){(void)menu;return i==1&&odd_name?odd_name:stock_names[lang][i%6];}
static const void *grid_source(void *menu,unsigned i){(void)menu;(void)i;return NULL;}
static void *grid_image(void *parent,unsigned flags){(void)flags;return mk(parent);}
static void grid_set(void *o,const void *s){(void)o;(void)s;}
static bool grid_grey(const void *s,unsigned size,uint8_t *l){(void)s;(void)size;(void)l;return false;}
static bool grid_fit(void *o,const void *s,unsigned size,unsigned gain,unsigned *w,unsigned *h){(void)o;(void)s;(void)size;(void)gain;(void)w;(void)h;return false;}
static const FMGridOps grid={grid_label,grid_source,grid_image,grid_set,grid_grey,grid_fit};
static bool attach(void *o,void *owner){return o&&owner;}
static void menu(void){
 static FMView v;begin("menu");const TNWidgets w=tn_lvgl_widgets();assert(fm_view_open(&v,&w,&screen,attach,&v,&grid,&v));
 FMList l={.count=6+FM_ITEMS,.records=6+FM_ITEMS};for(unsigned i=0;i<l.count;i++)l.id[i]=(uint8_t)(i<6?FM_LIST_STOCK:i-6);
 uint32_t now=1000;
 for(unsigned r=2;r<=3;r++){assert(fm_view_rows(&v,r)&&fm_view_list(&v,&l));
  for(int s=0;s<l.count;s++){now+=1000;assert(fm_view_update(&v,s,946684800+10*3600+8*60,s?82:100,now));(void)fm_view_step(&v,now+500);
   char name[24];snprintf(name,sizeof name,"menu-%u-%02d",r,s);drawn(name);}}
 TSLive live={.phone=true,.nav_active=true,.nav_turn=true,.nav_turn_m=800,.nav_icon=TN_RIGHT};strcpy(live.nav_road,lang?"延安西路":"Market St");
 NTTitle t;nt_title(&live,&t);now+=5000;assert(fm_view_rows(&v,2)&&fm_view_update(&v,7,946684800,82,now)&&fm_view_title(&v,&t,now)&&fm_view_step(&v,now+500));drawn("menu-trip");
 strcpy(live.nav_road,lang?"上海市浦东新区世纪大道辅路延长线高架":"Little Lilli Hill Illinois Trail");nt_title(&live,&t);now+=5000;assert(fm_view_title(&v,&t,now)&&fm_view_step(&v,now+500));drawn("menu-trip-long");
 strcpy(live.nav_road,"忠孝東路");nt_title(&live,&t);now+=5000;assert(fm_view_title(&v,&t,now)&&fm_view_step(&v,now+500));drawn_with("menu-trip-traditional",1);
 t.on=false;now+=5000;assert(fm_view_title(&v,&t,now));
 /* A name that is too wide for its cell in pixel letters, and one with characters that our tables lack: that name alone is in stock's font. */
 static const char *const odd[]={"Sottotitoli in tempo reale","實時字幕"};
 for(unsigned k=0;k<2;k++){odd_name=odd[k];now+=5000;assert(fm_view_update(&v,0,946684800,82,now)&&fm_view_step(&v,now+500));fm_view_suspend(&v);now+=5000;assert(fm_view_update(&v,2,946684800,82,now));drawn_with("menu-odd-name",1);}
 now+=5000;assert(fm_view_update(&v,1,946684800,82,now)&&fm_view_step(&v,now+500));drawn_with("menu-odd-chosen",1);
 odd_name=NULL;fm_view_suspend(&v);now+=5000;assert(fm_view_update(&v,2,946684800,82,now));drawn("menu-again");
 assert(fm_view_close(&v));end();
}
/* The line under the app in stock's own list (menu_line.h), with the name as stock draws it: 20 px, in the font at stock's node, which follows the text
 * size. The ink of the name, of the line and stock's position bar don't touch. A text of characters that our tables lack is in stock's font. */
static void list_line(void){
 begin("list");const TNWidgets w=tn_lvgl_widgets();Obj *name=native_label_create(&screen);name->font=node_font(20);name->x=215;name->y=ML_NAME_Y;name->w=110;name->h=26;
 Obj *line=ml_label(&w,&screen);assert(line&&line->hidden&&line->rgb==TIO_LENS_HIGH&&line->x==TIO_CORE_X0&&line->w==TIO_CORE_W);line->hidden=false;
 static const char *const titles[2][3]={{"Blinding Lights","Somewhere Over the Rainbow / What a Wonderful World (Live)","Älgen på gården"},{"晴天","上海市浦东新区世纪大道辅路延长线高架桥下的一首很长很长的歌","稻香"}};
 TSLive live={.phone=true,.pomodoro=true,.pomodoro_ms=1122000,.music_playing=true,.nav_active=true,.nav_remaining_m=1200};
 static const struct {unsigned tile,text;} tiles[]={{TIO_TILE_MUSIC,TT_TILE_MUSIC},{TIO_TILE_FOCUS,TT_TILE_FOCUS},{TIO_TILE_NAVIGATION,TT_TILE_NAVIGATION},{TIO_TILE_CAMERA,TT_TILE_CAMERA}};
 for(unsigned k=0;k<4;k++)for(unsigned t=0;t<(k?3:6);t++){
  live.phone=t<3;live.nav_remaining_m=t==1?640:1200;live.camera=k==3;live.music_title=titles[lang][t%3];
  TSState st;ts_state(tiles[k].tile,&live,lang,&st);assert(st.line[0]);tn_lvgl_font(line,st.line,TIO_CORE_W);native_label_text(line,st.line);
  name->text=tio_text(tiles[k].text,lang);char state[24];snprintf(state,sizeof state,"list-%u-%u",k,t);drawn(state);
  int name_top,name_end,top,end;pixel_ink(name->font,name->text,&name_top,&name_end);pixel_ink(line->font,line->text,&top,&end);
  if(ML_NAME_Y+name_end+2>line->y+top)fail(line,"less than 2 px under the name");
  if(line->y+end+2>=ML_BAR_Y)fail(line,"less than 2 px over the position bar");}
 live.phone=true;live.music_title="สวัสดี";TSState st;ts_state(TIO_TILE_MUSIC,&live,lang,&st);tn_lvgl_font(line,st.line,TIO_CORE_W);native_label_text(line,st.line);drawn_with("list-odd",1);end();
}
static TNScene scene(const char *turn,const char *road){
 TNScene s={.icon=TN_RIGHT,.distance_m=650,.remaining_m=3400,.remaining_s=720,.point_count=3,.position={512,512},.heading=90};
 strcpy(s.turn,turn);strcpy(s.road,road);s.points[0]=(TNPoint){512,1023};s.points[1]=(TNPoint){512,512};s.points[2]=(TNPoint){1023,512};return s;
}
static void navigation(void){
 static TNView *v;if(!v)assert(!posix_memalign((void **)&v,64,sizeof *v));memset(v,0,sizeof *v);
 begin("navigation");const TNWidgets w=tn_lvgl_widgets();
 static const char *const turns[2][15]={{"Turn right","Take the exit","Take exit 432B","Follow the route","Keep left","Off route","Take the ramp","Rerouting…","Enter roundabout","Sharp left","Slight right","Continue straight","Make a U-turn","Arrive","No GPS"},
  {"右转","从出口驶出","从 432B 出口驶出","沿路线前进","靠左行驶","已偏离路线","进入匝道","正在重新规划…","进入环岛","向左急转","向右前方","直行","掉头","到达","No GPS"}};
 const char *road=lang?"延安西路":"Market St";TNScene s=scene(turns[lang][0],road);
 assert(tn_view_open(v,&w,&screen,&s)&&tn_view_clock(v,946684800+14*3600,946684800+14*3600+720,false));drawn("navigation-0");
 v->map_state.valid=true;v->map_state.scenes[v->map_state.bank].range=300;
 static const char *const passing[2][3]={{"Passing Main St","Passing Martin Luther King Jr Boulevard","Passing Little Lilli Hill Illinois Trail and the old mill on the river"},
  {"经过 南京东路","经过 上海市浦东新区世纪大道","经过 上海市浦东新区世纪大道辅路延长线高架桥下的老街和市场"}};
 for(unsigned i=0;i<3;i++){strcpy(v->map_state.passing,passing[lang][i]);memset(v->map_state.passing_breaks,0,sizeof v->map_state.passing_breaks);
  for(unsigned k=1;passing[lang][i][k];k++)if((passing[lang][i][k]&0xc0)!=0x80&&(lang||passing[lang][i][k]==' '))v->map_state.passing_breaks[k/8]|=(uint8_t)(1u<<k%8);
 
  assert(tn_view_update(v,&s,false));char name[40];snprintf(name,sizeof name,"navigation-passing-%u",i);drawn(name);}
 v->map_state.passing[0]=0;
 for(unsigned i=1;i<15;i++){s=scene(turns[lang][i],road);assert(tn_view_update(v,&s,false));char name[32];snprintf(name,sizeof name,"navigation-%u",i);drawn(name);}
 s=scene(turns[lang][0],lang?"上海市浦东新区世纪大道辅路延长":"Martin Luther King Jr Boulevard");s.remaining_s=100*3600+59*60;s.remaining_m=1234500;
 assert(tn_view_update(v,&s,false)&&tn_view_clock(v,946684800+14*3600,946684800+4*86400,false));drawn("navigation-long");
 assert(tn_view_update(v,&s,true)&&tn_view_clock(v,946684800,946684800,true));drawn("navigation-stale");
 /* A name wider than its row ends in "…" in pixel letters; one that our tables don't hold is in stock's font, that row alone. */
 s=scene(turns[lang][0],lang?"沿人民南路高架路向西北方向行驶进入中山北路辅路":"Martin Luther King Jr Boulevard North");assert(tn_view_update(v,&s,false)&&tn_view_clock(v,946684800,946684800+60,false));drawn("navigation-wide-road");text_shown(lang?"沿人民南路高架路向西北方向行驶进…":"Martin Luther King Jr Boulevard…");
 s=scene(turns[lang][0],"忠孝東路");assert(tn_view_update(v,&s,false));drawn_with("navigation-traditional",1);
 /* A turn that fills its slot at 16 px, and ones that are too wide for it there, in two rows; with characters that our tables lack both rows are in stock's font. */
 s=scene("Continue straight 1",road);assert(tn_view_update(v,&s,false));drawn("navigation-full-turn");text_shown("Continue straight 1");
 s=scene(lang?"进入匝道右转上人民路":"Turn right onto Main St",road);assert(tn_view_update(v,&s,false));drawn("navigation-wide-turn");text_shown(lang?"进入匝道右转上\n人民路":"Turn right onto\nMain St");
 s=scene("Turn right onto Little Lilli Hill St",road);assert(tn_view_update(v,&s,false));drawn("navigation-wide-turn-cut");text_shown("Turn right onto\nLittle Lilli Hill…");
 s=scene("進入匝道右轉上忠孝東路",road);assert(tn_view_update(v,&s,false));drawn_with("navigation-wide-turn-traditional",1);
 s=scene(turns[lang][0],road);assert(tn_view_update(v,&s,false));drawn("navigation-again");
 /* Every length of the distance, up to the most that a scene may carry: at most six letters, so the turn beside it stands clear. */
 static const uint32_t metres[]={0,7,80,999,1000,9949,9999,10000,45400,99949,99999,999400,999999,1000000};
 for(unsigned i=0;i<sizeof metres/sizeof *metres;i++){s.distance_m=metres[i];assert(tn_view_update(v,&s,false));char name[32];snprintf(name,sizeof name,"navigation-%um",(unsigned)metres[i]);drawn(name);}
 assert(tn_view_close(v));
 /* Without a route: the street met beside the number, or under it when it is too wide, the phone's line, and one line for the whole width. */
 const char *line=lang?"然后 淮海中路 · 120 m":"then Little Hill St · 120 m";
 static const char *const streets[2][3]={{"Little Hill St","Little Lilli Hill St","Martin Luther King Jr Blvd"},{"延安西路","上海市浦东新区世纪大道","进入匝道延安高架路西段"}};
 for(unsigned i=0;i<3;i++){s=scene(streets[lang][i],line);s.nearby=1;s.distance_m=120;s.remaining_m=0;s.remaining_s=0x1011;
  if(!i)assert(tn_view_open(v,&w,&screen,&s)&&tn_view_clock(v,0,0,false));else assert(tn_view_update(v,&s,false));char name[32];snprintf(name,sizeof name,"navigation-near-%u",i);drawn(name);}
 static const char *const whole[2][3]={{"No street near","No map here yet","Walk a few steps for the direction"},{"附近没有街道","此处还没有地图","走几步即可判断方向"}};
 for(unsigned i=0;i<3;i++){s=scene(whole[lang][i],line);s.nearby=1;s.distance_m=0;s.remaining_m=0;s.remaining_s=0;assert(tn_view_update(v,&s,false));char name[32];snprintf(name,sizeof name,"navigation-whole-%u",i);drawn(name);}
 /* The phone's line in 47 letters: 376 px in 324. */
 s=scene(streets[lang][0],"then Little Lilli Hill Illinois Trail \xc2\xb7 12000 m");s.nearby=1;s.distance_m=120;s.remaining_m=0;s.remaining_s=0x1011;assert(tn_view_update(v,&s,false));drawn_with("navigation-near-wide-line",1);
 assert(tn_view_close(v));end();
}
/* What the focus page says for each phase: a break is not called focusing, and a finished break does not ask for another break. */
static void pomodoro_says(const TFView *v,unsigned label,unsigned key){
 const char *text=((const Obj *)v->labels[label])->text;if(!strcmp(text,tio_text(key,lang)))return;
 failures++;printf("FAIL %s, %s: \"%s\", expected \"%s\"\n",page,lang?"Chinese":"English",text,tio_text(key,lang));
}
static void pomodoro(void){
 static const unsigned titles[3]={TT_FOCUS_T_FOCUS,TT_FOCUS_T_SHORT,TT_FOCUS_T_LONG};
 static TFView *v;if(!v)assert(!posix_memalign((void **)&v,64,sizeof *v));begin("pomodoro");const TNWidgets w=tn_lvgl_widgets();assert(tf_view_open(v,&w,NULL,&screen));
 for(unsigned phase=0;phase<3;phase++)for(unsigned status=TF_IDLE;status<=TF_DONE;status++)for(unsigned hint=0;hint<2;hint++){
  const TFocus s={.phase=phase,.status=(uint8_t)status,.duration_s=1500,.remaining_ms=1500000,.completed=phase==2?4:phase};
  if(hint)tf_view_enter(v,100000);
  assert(tf_view_draw(v,&s,false,hint?100100:200000));char name[32];snprintf(name,sizeof name,"pomodoro-%u%u%s",phase,status,hint?"-hint":"");drawn(name);
  if(!hint)pomodoro_says(v,TF_L_TITLE,titles[phase]);
  if(status==TF_DONE)pomodoro_says(v,TF_L_STATUS,phase?TT_FOCUS_READY:TT_FOCUS_DONE);
  assert(tf_view_draw(v,&s,true,200000));pomodoro_says(v,TF_L_TITLE,phase?titles[phase]:TT_FOCUS_RUNNING);
  assert(tf_view_draw(v,&s,true,200000));drawn("pomodoro-small");}
 /* The longest session, and the last second of one. */
 for(unsigned i=0;i<2;i++){const TFocus s={.status=TF_RUNNING,.duration_s=TF_MAX_SECONDS,.remaining_ms=i?1000:TF_MAX_SECONDS*1000u};assert(tf_view_draw(v,&s,false,200000));drawn(i?"pomodoro-last":"pomodoro-longest");}
 assert(tf_view_close(v));end();
}
static void tuner(void){
 static TUPage *v;if(!v)assert(!posix_memalign((void **)&v,64,sizeof *v));begin("tuner");const TNWidgets w=tn_lvgl_widgets();assert(tu_page_open(v,&w,&screen));
 for(unsigned e=TU_END_NONE;e<=TU_END_BROKEN;e++)for(unsigned state=0;state<=TU_SHOW_HELD;state++)for(int way=-1;way<=1;way++){
  const TUView s={.state=(uint8_t)state,.letter='F',.sharp=true,.octave=2,.tuned=!way,.way=(int8_t)way,.dot_x=200};const TUPicture p=tu_picture(&s,(TUEnd)e,e||way?0:442,lang);assert(tu_page_draw(v,&p));
  char name[32];snprintf(name,sizeof name,"tuner-%u%u%d",e,state,way+1);drawn(name);}
 /* Every note's letter, with and without its sharp. The octave beside it stands clear of it. */
 for(char letter='A';letter<='G';letter++)for(int sharp=0;sharp<2;sharp++){
  const TUView s={.state=TU_SHOW_NOTE,.letter=letter,.sharp=sharp,.octave=4,.tuned=true};const TUPicture p=tu_picture(&s,TU_END_NONE,0,lang);assert(tu_page_draw(v,&p));
  char name[32];snprintf(name,sizeof name,"tuner-%c%s",letter,sharp?"-sharp":"");drawn(name);
  const Obj *note=v->labels[TU_L_NOTE],*octave=v->labels[TU_L_OCTAVE];assert(note->x+(note->w+pixel_width(note->font,note->text))/2<=octave->x);}
 assert(tu_page_close(v));end();
}
void camera_page(void *parent,void (*each)(const char *));   /* tests/page_fonts_camera.c */
static void camera(void){begin("camera");camera_page(&screen,drawn);end();}
static void lock(void){
 static TLKView *v;if(!v)assert(!posix_memalign((void **)&v,64,sizeof *v));begin("lock");const TNWidgets w=tn_lvgl_widgets();assert(tlv_open(v,&w,NULL,&screen));
 static const struct {TLKState state;uint32_t left,now;const char *name;} states[]={{TLK_ENTRY,0,1000,"lock-hint"},{TLK_ENTRY,0,9000,"lock-pin"},{TLK_WRONG,0,9100,"lock-wrong"},{TLK_WAITING,28,9200,"lock-waiting"},
  {TLK_WAITING,UINT32_MAX,9300,"lock-no-clock"},{TLK_USE_PHONE,0,9400,"lock-phone"},{TLK_UNLOCKED_MSG,0,9500,"lock-unlocked"},{TLK_NOTICE,0,9600,"lock-notice"},
  {TLK_WAITING,900,9700,"lock-waiting-longest"},{TLK_NOTICE,1,9800,"lock-notice-one"},{TLK_NOTICE,255,9900,"lock-notice-most"}};   /* for a notice, left is its count */
 for(unsigned i=0;i<sizeof states/sizeof *states;i++){
  const TLVScene s={.state=states[i].state,.slot=1,.digit=5,.notice=(uint8_t)(states[i].state==TLK_NOTICE&&states[i].left?states[i].left:3),.wrong=5,.delay_left=states[i].left,.now_ms=states[i].now,.local=946684800+10*3600,.battery=82};assert(tlv_draw(v,&s,lang));drawn(states[i].name);}
 tlv_close(v);end();
}
static void apps(void){
 static TAPRunner r;static TAPStore store;static TAPLVGL l;memset(&r,0,sizeof r);memset(&store,0,sizeof store);memset(&l,0,sizeof l);TAPWidgets w;
 begin("my-apps");assert(tap_lvgl_bind(&l,&r.view,&w));tap_runner_init(&r,&store,&w,&screen);
 store.slots[0]=(TAPSlot){.present=true,.name="Shopping list"};store.slots[2]=(TAPSlot){.present=true,.name="番茄食谱"};
 assert(tap_shelf_open(&r));drawn("my-apps");assert(tap_view_close(&r.view));
 /* Names too long for their column of 222 px end in "…". */
 store.slots[1]=(TAPSlot){.present=true,.name="A page with a rather long name for the shelf"};store.slots[2]=(TAPSlot){.present=true,.name="名字相当长的一个小应用放在架子上"};
 made=0;memset(&l,0,sizeof l);assert(tap_lvgl_bind(&l,&r.view,&w));tap_runner_init(&r,&store,&w,&screen);assert(tap_shelf_open(&r));drawn("my-apps-long");text_shown("A page with a rather long…");text_shown("名字相当长的一个小应用放在…");end();assert(tap_view_close(&r.view));
 /* A mini-app with a text and a button of every size the format has. 14 px is drawn at 16. */
 static const uint8_t sizes[]={14,16,18,20,24,28};static uint8_t wire[2048];static TAPDocument d;
 static const char *const texts[2]={"Next train 14:05","下一班 14:05"};size_t n=16;memset(wire,0,sizeof wire);memcpy(wire,"TAP1",4);wire[4]=1;wire[6]=12;wire[14]=12;
 for(unsigned i=0;i<12;i++){uint8_t *q=wire+n;const unsigned f=sizes[i/2],b=i%2,x=b?280:20,y=6+i/2*28,wd=230,h=f+4,len=(unsigned)strlen(texts[lang]);
  q[0]=(uint8_t)(1+b);q[1]=(uint8_t)f;q[2]=b?2:0;q[4]=(uint8_t)x;q[5]=(uint8_t)(x>>8);q[6]=(uint8_t)y;q[8]=(uint8_t)wd;q[10]=(uint8_t)h;q[14]=(uint8_t)len;memcpy(q+16,texts[lang],len);n+=16+len;}
 for(unsigned i=0;i<4;i++)wire[8+i]=(uint8_t)(n>>(8*i));
 begin("mini-app");assert(tap_parse(wire,n,&d)&&tap_lvgl_bind(&l,&r.view,&w));assert(tap_view_open(&r.view,&w,&screen,&d,0));drawn("mini-app");assert(tap_view_close(&r.view));
 /* Texts of 16 and 28 px, two with characters that our tables lack and two too wide for a box of 100 (15 letters, 120 px, and 9, 108 px): each is
  * wholly in stock's font. */
 static const char *const odd[4]={"實時字幕","Next train 14:0","實時","Train 14:"};n=16;wire[14]=4;
 for(unsigned i=0;i<4;i++){uint8_t *q=wire+n;const unsigned len=(unsigned)strlen(odd[i]);memset(q,0,16);q[0]=1;q[1]=i<2?16:28;q[4]=20;q[6]=(uint8_t)(6+40*i);q[8]=100;q[10]=(uint8_t)(q[1]+4);q[14]=(uint8_t)len;memcpy(q+16,odd[i],len);n+=16+len;}
 wire[6]=4;for(unsigned i=0;i<4;i++)wire[8+i]=(uint8_t)(n>>(8*i));
 made=0;assert(tap_parse(wire,n,&d)&&tap_lvgl_bind(&l,&r.view,&w)&&tap_view_open(&r.view,&w,&screen,&d,0));drawn_with("mini-app-odd",4);end();assert(tap_view_close(&r.view));
}
int m8_hook_dc_text(void *);
int stock_dc_text(void *p){(void)p;return -1;}
static char card_text[TCE_MAX_TEXT+6];   /* the text of the card that is drawn */
int dc_resolve(void *a,void *b,void *c,const char *key,char *out,size_t n){(void)a;(void)b;(void)c;assert(!strcmp(key,"text")&&n>strlen(card_text));strcpy(out,card_text);return 0;}
void dc_hints(void *a,void *b){(void)a;(void)b;}
void dc_weight(void *a,void *b){(void)a;(void)b;}
void ce_cache_drop(const void *i){(void)i;}
void ce_header_drop(const void *i){(void)i;}
void ce_text_align(void *o,int a,uint32_t part){assert(o&&a>=1&&a<=3&&!part);}
void *tio_lv_image_create_ex(void *p,uint32_t f){(void)f;return mk(p);}
void tio_lv_image_set_src(void *o,const void *s){assert(o&&s);}
static _Alignas(16) uint8_t surface[0x1700],component[256];   /* a text component of stock's cards; editor_native.c passes surface+0x1658 on */
static void card(void){
 strcpy((char *)&surface[4],DC_SURFACE);strcpy((char *)&component[4],DC_COMPONENT);strcpy(card_text,"TDC1;100;100;100;99999;99999;99999;99999;0;0;0");
 begin("card");void *ctx[4]={surface,component,NULL,&screen};assert(!m8_hook_dc_text(ctx));drawn("card");end();
}
/* A card of the phone's editor (TCE1) with these texts under each other, each in a box of 230 px. */
typedef struct {uint8_t size;const char *text;} Line;
static void editor_draw(const Line *line,unsigned count){
 static const char code[]="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";uint8_t b[512]={'T','C','E','1',(uint8_t)count};size_t n=8;unsigned y=6;
 for(unsigned i=0;i<count;i++){const size_t len=strlen(line[i].text);const uint8_t h=(uint8_t)(line[i].size+4);const uint8_t head[10]={TCE_TEXT,10,(uint8_t)y,230,h,line[i].size,(uint8_t)(i%3),0,(uint8_t)len,0};
  assert(n+10+len<=sizeof b-3);memcpy(b+n,head,10);memcpy(b+n+10,line[i].text,len);n+=10+len;y+=h+2;}
 b[6]=(uint8_t)n;b[7]=(uint8_t)(n>>8);strcpy(card_text,"TCE1:");char *out=card_text+5;
 for(size_t i=0;i<n;i+=3){const uint32_t v=(uint32_t)b[i]<<16|(uint32_t)b[i+1]<<8|b[i+2];for(unsigned k=0;k<4;k++)*out++=i+k>n?'=':code[v>>(18-6*k)&63];}
 *out=0;strcpy((char *)&surface[4],"turbo_ui_card_1");strcpy((char *)&component[4],"root");made=0;
 void *ctx[4]={surface,component,NULL,&screen};assert(!m8_hook_dc_text(ctx));void *root;memcpy(&root,component+0xa8,sizeof root);assert(root==&objects[0]&&made==count+1);
}
static void editor_card(void){
 begin("editor-card");const char *s=lang?"下一班 14:05":"Next train 14:05";
 const Line plain[]={{16,s},{18,s},{20,s},{24,s},{28,s}},odd[]={{16,"實時字幕"},{16,"Next train 14:05, platform 12"},{18,"實時字幕"},{24,"Next train 14:05, two"}};   /* 29 letters are 232 px at 16 px, 21 are 252 at 24 px */
 editor_draw(plain,5);drawn("editor-card");editor_draw(odd,4);drawn_with("editor-card-odd",4);end();
}

/* Pages that open before the start has put our fonts in, as the PIN page can: stock's letters, and ours with the next text. */
static __attribute__((unused)) void is_large(const void *o,int size,bool ours){const TFTFont *f=((const Obj *)o)->font;assert(((const Obj *)o)->text[0]&&(ours?large_size(f)==size:f==&stock[at(size)]));}
static void late(void){
 lang=1;made=0;const TNWidgets w=tn_lvgl_widgets();(void)w;
 /* navigation */
 static TNView *nav;TNScene trip=scene("右转","延安西路");assert(!posix_memalign((void **)&nav,64,sizeof *nav));memset(nav,0,sizeof *nav);
 assert(tn_view_open(nav,&w,&screen,&trip));is_large(nav->distance,32,false);
 /* the PIN page */
 static TLKView *pin;TLVScene wrong={.state=TLK_WRONG,.digit=5,.now_ms=1000,.battery=82};assert(!posix_memalign((void **)&pin,64,sizeof *pin));
 assert(tlv_open(pin,&w,NULL,&screen)&&tlv_draw(pin,&wrong,1));is_large(pin->labels[TLV_B],32,false);
 /* Pomodoro */
 static TFView *focus;const TFocus idle={.status=TF_IDLE,.duration_s=1500,.remaining_ms=1500000};assert(!posix_memalign((void **)&focus,64,sizeof *focus));
 assert(tf_view_open(focus,&w,NULL,&screen)&&tf_view_draw(focus,&idle,false,200000));is_large(focus->labels[TF_L_TIME],48,false);
 /* the tuner */
 static TUPage *tune;TUView heard={.state=TU_SHOW_NOTE,.letter='E',.octave=2,.tuned=true};TUPicture seen=tu_picture(&heard,TU_END_NONE,0,1);assert(!posix_memalign((void **)&tune,64,sizeof *tune));
 assert(tu_page_open(tune,&w,&screen)&&tu_page_draw(tune,&seen));is_large(tune->labels[TU_L_NOTE],48,false);
 tft_preload_shim();
 /* navigation: its next text */
 assert(tn_view_update(nav,&trip,false));is_large(nav->distance,32,true);assert(tn_view_close(nav));
 /* the PIN page: its next text */
 wrong.state=TLK_USE_PHONE;assert(tlv_draw(pin,&wrong,1));is_large(pin->labels[TLV_B],32,true);tlv_close(pin);
 /* Pomodoro: its next text */
 assert(tf_view_draw(focus,&idle,false,200000));is_large(focus->labels[TF_L_TIME],48,true);assert(tf_view_close(focus));
 /* the tuner: its next text */
 heard.letter='A';seen=tu_picture(&heard,TU_END_NONE,0,1);assert(tu_page_draw(tune,&seen));is_large(tune->labels[TU_L_NOTE],48,true);assert(tu_page_close(tune));
}

int main(void){
 for(int i=0;i<SIZES;i++){const TFTFont *f=&stock[i];memcpy(node[i]+TIO_STOCK_FONT_NODE_FONT,&f,sizeof f);
  stock[i].line_height=(px[i]*2400+1024)/2048; /* as FreeType rounds Roboto Condensed's 2400 of 2048 units */ stock[i].base_line=(px[i]*244+999)/1000;}
 late();
 for(unsigned size=0;size<2;size++)for(lang=0;lang<2;lang++){
  assert(tft_text_size(size?TFT_TEXT_SMALL:TFT_TEXT_MEDIUM));
  menu();list_line();navigation();pomodoro();tuner();camera();lock();apps();card();editor_card();
 }
 all_seen("menu",4);         /* the names of the third row, which has icons only, and the carousel's status line, which this base has not */
 all_seen("list",0);
 all_seen("navigation",6);   /* with a route the two lines for the whole width; without one the passing street, and the smallest step and the two rows of the turn, whose text goes under the number */
 all_seen("pomodoro",0);all_seen("tuner",0);all_seen("camera",0);all_seen("lock",0);all_seen("my-apps",0);all_seen("mini-app",0);all_seen("card",0);all_seen("editor-card",0);
 for(unsigned k=0;k<sizeof large/sizeof *large;k++)for(unsigned l=0;l<2;l++)if(widest[k][l]!=large[k].width[l]){
  failures++;printf("FAIL %s: the longest %s text of %d px is %d px wide, expected %d\n",large[k].page,l?"Chinese":"English",large[k].size,widest[k][l],large[k].width[l]);}
 if(failures){printf("page fonts: %u failures\n",failures);return 1;}
 unsigned still=0;for(unsigned k=0;k<sizeof large/sizeof *large;k++)still+=!large[k].width[0];
 printf("PASS page fonts: %u rows on 11 pages in English and Chinese, at both text sizes: pixel letters but for %u large labels, no row mixes two fonts, none is cut off\n",rows,still);
 return 0;
}
