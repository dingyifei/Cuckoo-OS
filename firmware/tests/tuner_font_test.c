/* The tuner page next to the text size of RayNeo's pages: the real page (tuner_view.c), the real widgets (nav_lvgl.c) and the real fonts
 * (font_test.c) on stubbed stock. At Small and at Medium, also after a change while the page is open, the words and the octave have
 * turbo-px16 (line height 18) and the large note has the 12 px table four times (tft_big_font), while the nodes stock's own pages ask do change. The tables hold
 * every word of the page and of its tile, in both languages. Built with the tree's base flags. */
#include "tuner-v1/tuner_view.h"
#include "navigation-runtime-v1/nav_lvgl.h"
#include "menu8-renderer.h"
#include "image-upload-test/render_idle.h"
#include "common-v1/tio_text.h"
#include "font-v1/font_test.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
/* Stock's font manager: one node per size, its font, and the punctuation wrapper. */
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
/* Widgets: only a label's font and text are kept. */
typedef struct {const void *font;const char *text;} Obj;
static Obj objects[16];static unsigned made;
static void *mk(void *parent){assert(parent&&made<16);objects[made]=(Obj){0};return &objects[made++];}
static void gone(void *o){assert(o);}
static void hide(void *o,bool yes){(void)yes;assert(o);}
static bool root_set(void *o,void *parent){return o&&parent;}
const M8RenderAPI m8_native_api={.create_root=mk,.delete_root=gone,.hidden=hide,.configure_root=root_set};
void *stream_canvas_create(void *p){return mk(p);}
void *native_label_create(void *p){return mk(p);}
void menu_text_font(void *o,void *font,uint32_t part){(void)part;((Obj *)o)->font=font;}
const void *tio_lv_obj_get_style_prop(void *o,uint32_t part,uint32_t prop){assert(!part&&prop==0x5a);return ((Obj *)o)->font;}
void nav_label_static(void *o,const char *s){((Obj *)o)->text=s;}
void stream_canvas_set_buffer(void *o,void *d,int32_t w,int32_t h,uint8_t cf){(void)o;(void)d;(void)w;(void)h;(void)cf;}
uint32_t stream_stride(uint32_t w,uint8_t cf){(void)cf;return w;}
void *stream_display_next(void *p){(void)p;return NULL;}
void stream_invalidate(void *o){(void)o;}
void native_align(void *o,int a,int x,int y){(void)o;(void)a;(void)x;(void)y;}
void tio_lv_obj_set_size(void *o,int w,int h){(void)o;(void)w;(void)h;}
void native_text_color(void *o,uint32_t rgb,uint32_t part){(void)o;(void)rgb;(void)part;}
void dc_text_mode(void *o,unsigned mode){(void)o;(void)mode;}
bool tio_render_graph_idle(TIOReadWord r,TIONextDisplay n){(void)r;(void)n;return true;}
uint32_t nav_always_on(const char *s){(void)s;return 1;}
void nav_release_always_on(const char *s,uint32_t t){(void)s;(void)t;}
void nav_screen_on(bool on){(void)on;}
int nav_force_off(void){return 0;}

static TUPage *page;static const TFTFont *body,*hero;
static const Obj *label(unsigned i){return page->labels[i];}
static void own_fonts(void){
 assert(label(TU_L_WORDS)->font==body&&label(TU_L_OCTAVE)->font==body&&body->line_height==18);
 assert(label(TU_L_NOTE)->font==hero&&hero!=&stock[at(48)]&&!strcmp(label(TU_L_NOTE)->text,"F#"));
}
static void open_page(void){
 const TNWidgets w=tn_lvgl_widgets();int parent;made=0;memset(page,0,sizeof *page);assert(tu_page_open(page,&w,&parent));
 const TUView s={.state=TU_SHOW_NOTE,.letter='F',.sharp=true,.octave=2,.tuned=true};
 for(unsigned lang=0;lang<2;lang++)for(unsigned end=TU_END_NONE;end<=TU_END_BROKEN;end++){
  const TUPicture p=tu_picture(&s,(TUEnd)end,0,lang);assert(tu_page_draw(page,&p)&&tft_text_covered(body,label(TU_L_WORDS)->text));}
 const TUPicture p=tu_picture(&s,TU_END_NONE,442,0);assert(tu_page_draw(page,&p)&&!strcmp(label(TU_L_WORDS)->text,"A4 = 442 Hz")&&tft_text_covered(body,label(TU_L_WORDS)->text));
 own_fonts();
}
int main(void){
 assert(!posix_memalign((void **)&page,64,sizeof *page));
 for(int i=0;i<SIZES;i++){const TFTFont *f=&stock[i];memcpy(node[i]+TIO_STOCK_FONT_NODE_FONT,&f,sizeof f);}
 tft_preload_shim();body=tft_page_font(TIO_FONT_BODY);hero=tft_big_font(&stock[at(48)],"F#",0);
 const TFTFont *stocks[2];
 for(unsigned size=0;size<2;size++){
  assert(tft_text_size(size));stocks[size]=node_font(20);
  open_page();assert(tft_text_size(!size));own_fonts();assert(tft_text_size(size)&&tu_page_close(page));
  /* the page's words that the states above don't show, and the tile's name, which stock's own label draws with the node's font */
  for(unsigned lang=0;lang<2;lang++){
   static const uint16_t words[]={TT_TUNER_PLAY,TT_TUNER_LOW,TT_TUNER_HIGH,TT_TUNER_MUTE};
   for(unsigned i=0;i<sizeof words/sizeof *words;i++)assert(tft_text_covered(body,tio_text(words[i],lang)));
   assert(tft_text_covered(node_font(20),tio_text(TT_TILE_TUNER,lang)));
  }
 }
 assert(stocks[TFT_TEXT_SMALL]!=stocks[TFT_TEXT_MEDIUM]&&stocks[TFT_TEXT_MEDIUM]==body&&stocks[TFT_TEXT_SMALL]!=body&&node_font(48)==&stock[at(48)]);
 free(page);puts("PASS tuner fonts: the page has the same fonts at Small and Medium and after a change while it is open, and they hold its words");return 0;
}
