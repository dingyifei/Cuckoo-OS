/* Board system: the clock in seven styles at four sizes,
 * on Main and as a block on side pages. The rules are tb_clock.h.
 *
 * How each style is drawn:
 * - pixel, segment, dot matrix: one label in a 1-bit digit table of font_tables.inc (font-v1 tft_digit_font_new), one font
 *   object per table and root, made when the root first needs it;
 * - solid: one label in the stock vector font, app_font_get(px, 0, 0, 0), at 48, 72 or 96 px;
 * - thin: the stock light weight, app_font_get(px, 0, 0, 1). When that returns the regular font of the size, or stock's
 *   built-in font, the light file is missing: the clock is drawn solid and the trace says so;
 * - hollow: nine labels in the solid font on one spot, eight at the clock's level shifted by the outline width in the eight
 *   directions, then a black one, unshifted, made last so it draws on top;
 * - analogue: an 8-bit canvas of the face's size (format 6, one byte per pixel, as the navigation and camera pages use)
 *   with a heap buffer, drawn by tb_analog_draw at the clock's level as a gray value and invalidated.
 * A style that cannot be drawn (a table font or a vector font that cannot be had, a canvas or its buffer that cannot be
 * made) falls back to pixel digits of the same size; when those cannot be made either, Main uses the fallback clock
 * (the stock 48 px font at (219, 170), level full) and a block draws nothing and marks the page partial.
 *
 * Placement: a clock is placed by its ink, which is measured from the font's own glyph descriptors (the font's
 * get_glyph_dsc callback, the call LVGL's label code makes): the box over every digit at each of the five places of "HH:MM",
 * so a clock does not move when the minute changes. On Main that box is centred on x 270 with its lowest ink at y 204
 * (the pixel L clock's ink at (183, 156), 174 x 48); in a block it is centred in the rectangle. A block's
 * size comes from its rectangle: tb_clock_fit with the design's sizes of "13:47" (8 px to spare each way) and the
 * widest time inside the rectangle; for the vector styles the real "13:47" and box are measured too, logged, and a size
 * whose measured clock does not fit steps down (never up: a step up would make a stock font of a size the block may not
 * use).
 *
 * Lifetime: every clock object of a root is listed in its TBClocks (LVGL heap, the tail's `clocks`): the font objects this root
 * made, each clock's labels or canvas, the canvas buffers, and an edge stop's 48 px icon font with its label.
 * The minute tick changes every clock's text or redraws every face. When the root is deleted (its DELETE event comes
 * before LVGL deletes the children), every label that uses one of our fonts is moved to the stock 24 px font first, then
 * the fonts, the buffers and the list are freed. The root's 24 px icon font (tb_icon_label) is listed here too,
 * with its labels by child index. If the 24 px font cannot be had at release, or an icon label could not be tracked and
 * still holds the icon font, the list is kept (orphan) and freed at the next clocks_of() call (the next
 * clock or icon font) or the next root deletion, when its labels are gone. Stock's vector fonts belong to stock's font
 * manager and are never freed here.
 *
 * Main's clock goes where the layout (tb_mainlay.h) puts its box, at the size the layout's
 * fallbacks chose (tb_clock_main_box measures the box the layout needs; the drawn pick and box are kept with the root for
 * the tick's layout, which never measures). 12-hour (format bit 0): the hour 1 to 12 with no leading zero; a one-digit hour
 * is drawn one digit's advance to the right, so the minutes do not move; Main's "AM" / "PM" mark is one 24 px label at the
 * layout's place, changed by the minute tick. A clock block follows Main's format and has no mark. */
#include "tb_live.h"
#include "board.h"
#include "tb_clock.h"
#include "../common-v1/tio_ui.h"
#include "../common-v1/tio_text.h"
#include "../font-v1/font_test.h"
#if !TIO_BOARD
#error "board-emu-v2 is the board system: firmware_profile.h TIO_BOARD 1 compiles it"
#endif

extern void *native_label_create(void *),*menu_font(int,int),*tft_page_font(int),*stream_canvas_create(void *),*stream_memalign(size_t,size_t);
extern void tio_lv_obj_set_size(void *,int,int),native_align(void *,int,int,int),native_label_text(void *,const char *);
extern void menu_text_font(void *,void *,uint32_t),native_text_color(void *,uint32_t,uint32_t);
extern void dc_text_mode(void *,int),dc_remove_style(void *),tio_lv_obj_remove_flag(void *,uint32_t);
extern void stream_canvas_set_buffer(void *,void *,int32_t,int32_t,uint8_t),stream_invalidate(void *),stream_free(void *);
extern uint32_t stream_stride(uint32_t,uint8_t);
extern void tio_lv_free(void *);
extern void native_log(unsigned,unsigned,unsigned,unsigned,const char *,...);
#if TB_TRACE
#define CLOG(...) native_log(1,0,0,0,__VA_ARGS__)
#else
#define CLOG(...) do{if(0)native_log(1,0,0,0,__VA_ARGS__);}while(0)   /* compiled out: no call, no string, no argument evaluated */
#endif

#define TB_CANVAS_L8 6u                  /* lv_canvas_set_buffer colour format: one byte per pixel (nav_lvgl.c, app_lvgl.c) */
#define TB_CANVAS_ALIGN 64u              /* every buffer handed to the stock drawing code is 64-byte aligned */
#define TB_OBJ_UNCLICKABLE 18u           /* the flags app_lvgl.c clears on its canvas (and box_new on a box: 2 | 16) */
#define TB_CLOCKS_MAX TB_REC_BLOCKS_MAX  /* a page has at most 16 blocks; Main one clock */
#define TB_MEASURED 6u                   /* fonts whose measurements a root keeps */
#define TB_MAIN_CLOCK_CX 270             /* Main: the clock's ink centred on x 270 ... */
#define TB_MAIN_CLOCK_BOTTOM (TB_CLOCK_INK_Y+TB_CLOCK_DIGIT_H)   /* ... with its lowest ink at y 204 */
#define TB_BLACK 0x000000u

/* LVGL 9's glyph descriptor as the font callbacks fill it: the stock fmt_txt callback stores adv_w (whole px), box_w,
 * box_h, ofs_x and ofs_y as halfwords at these places (read on 1.0.6.11; it is the struct LVGL's label code passes every
 * font's callback). The tail is room for the fields after them, which the board never reads. */
typedef struct {
  const void *resolved;
  uint16_t adv_w, box_w, box_h;
  int16_t ofs_x, ofs_y;
  uint8_t format, flags;
  uint32_t rest[12];
} TBGlyphDsc;
#define TB_GLYPH_ADV_W 4u
#define TB_GLYPH_BOX_W 6u
#define TB_GLYPH_BOX_H 8u
#define TB_GLYPH_OFS_X 10u
#define TB_GLYPH_OFS_Y 12u
#if UINTPTR_MAX==0xffffffffu
_Static_assert(offsetof(TBGlyphDsc,adv_w)==TB_GLYPH_ADV_W&&offsetof(TBGlyphDsc,box_w)==TB_GLYPH_BOX_W&&
               offsetof(TBGlyphDsc,box_h)==TB_GLYPH_BOX_H&&offsetof(TBGlyphDsc,ofs_x)==TB_GLYPH_OFS_X&&
               offsetof(TBGlyphDsc,ofs_y)==TB_GLYPH_OFS_Y,"32-bit target: the glyph descriptor fields the board reads");
#endif
typedef bool (*TBGetGlyphDsc)(const TFTFont *,TBGlyphDsc *,uint32_t,uint32_t);

/* An ink box relative to a label's top-left, the label's advance and its font's line height. */
typedef struct { int x0, x1, y0, y1, adv, line; } TBInk;
typedef struct {
  void *obj[TB_HOLLOW_COPIES];   /* the labels (1, or 9 for hollow with the black one last), or the canvas (obj[0]) */
  uint8_t *buf;                  /* the analogue face (heap), or NULL */
  uint16_t stride;
  uint8_t n, style, size, gray;
  uint8_t own;                   /* 1: the labels use one of this root's table fonts */
  /* 12-hour text; where the labels go (copy 0's place without a hollow shift) and the one-digit shift */
  uint8_t h12, one, adv1, ow;
  int16_t lx, ly;
} TBClockObj;
struct TBClocks {
  const TFTFont *font[TFT_DIGITS_COUNT];   /* the table fonts this root made (LVGL heap) */
  const TFTFont *icon48;                   /* an edge stop's 48 px icon font (LVGL heap, tft_icon48_font_new) */
  void *icon48_label;                      /* the label that uses it (the stop's icon, t->batt_icon), or NULL */
  const TFTFont *icon24;                   /* The root's 24 px icon and mark font (tft_icon24_font_new), or NULL */
  uint32_t icon24_kids[8];                 /* bit i: root's child i is a label in icon24 (a child index fits uint8_t: dyn) */
  TBClockObj clk[TB_CLOCKS_MAX];
  struct { const TFTFont *f; TBInk box, sample; } m[TB_MEASURED];
  uint8_t n, nm;
  uint8_t orphan;                /* 1: kept past its root (no 24 px font to move the labels to, or keep below); freed at the
                                    next clocks_of() or root deletion */
  uint8_t keep;                  /* a label that could not be tracked still holds icon24: keep past the root */
  /* Main's clock as drawn on this root (the tick's layout reads it, never measuring), and its 12-hour mark */
  uint8_t main_set, mark_pm;
  uint8_t main_date;             /* where the build put the date (tb_mainlay.h TB_ML_DATE_*), for the tick's chips */
  TBClockPick main_pick;
  int16_t main_w, main_h;
  TBRect main_mark;              /* where the build's layout put the 12-hour mark (w 0: none) */
  void *mark;                    /* the "AM" / "PM" label (stock 24 px font, not ours), or NULL */
};

static uint32_t clock_color(TBClockPick p){return tb_clock_level(p)==TB_CLOCK_LEVEL_FULL?TIO_LENS_FULL:TIO_LENS_HIGH;}
static uint8_t clock_gray(TBClockPick p){return (uint8_t)(clock_color(p)>>8);}   /* the green channel: 255 full, 176 high */

/* ---- the list ---- */
static void clocks_free(TBTail *t){
  TBClocks *k=t->clocks;
  if(!k)return;
  for(unsigned i=0;i<TFT_DIGITS_COUNT;i++)if(k->font[i])tio_lv_free((void *)k->font[i]);
  if(k->icon48)tio_lv_free((void *)k->icon48);
  if(k->icon24)tio_lv_free((void *)k->icon24);
  for(unsigned i=0;i<k->n;i++)if(k->clk[i].buf)stream_free(k->clk[i].buf);
  tio_lv_free(k);
  t->clocks=NULL;
  t->font_used=0;
}
void tb_clocks_release(TBTail *t){
  TBClocks *k=t->clocks;
  if(!k)return;
  if(!k->orphan&&k->keep){   /* an untracked label still holds icon24, so the fonts are kept as below */
    k->orphan=1;t->font_used=0;tb_fail_event(165u,1u);
    CLOG("[TurboBoard] clock fonts kept=untracked_icon");return;
  }
  if(!k->orphan){
    bool own=k->icon48&&k->icon48_label,icons=false;
    for(unsigned i=0;i<k->n;i++)own|=k->clk[i].own!=0;
    if(k->icon24)for(unsigned i=0;i<8;i++)icons|=k->icon24_kids[i]!=0;
    own|=icons;
    if(own){
      void *f=TB_INJ(12)?NULL:tft_page_font(TB_TEXT_SIZE);
      if(!f){   /* kept: event 165 (always on) and the clock's trace line */
        k->orphan=1;t->font_used=0;tb_fail_event(165u,1u);
        CLOG("[TurboBoard] clock fonts kept=no_font24");return;
      }
      for(unsigned i=0;i<k->n;i++)
        if(k->clk[i].own)for(unsigned j=0;j<k->clk[i].n;j++)if(k->clk[i].obj[j])menu_text_font(k->clk[i].obj[j],f,0);
      /* An icon label's private-use text is cleared before it moves to the stock 24 px font, so LVGL's
       * re-measure walks no private-use code point down the stock chain (which holds no icons). The label dies
       * with its root right after. */
      if(k->icon48&&k->icon48_label){native_label_text(k->icon48_label,"");menu_text_font(k->icon48_label,f,0);}
      /* the icon labels (root's children, still attached: root's DELETE event comes first) */
      if(icons&&t->root)for(uint32_t i=0;i<256u;i++)if(k->icon24_kids[i>>5]>>(i&31u)&1u){
        void *o=tb_child_at(t->root,i);
        if(o){native_label_text(o,"");menu_text_font(o,f,0);}
      }
    }
  }
  clocks_free(t);
}
static TBClocks *clocks_of(TBTail *t){
  if(t->clocks&&t->clocks->orphan)clocks_free(t);   /* its labels died with the old root */
  if(!t->clocks){
    TBClocks *k=tio_lv_malloc(sizeof *k);   /* LVGL heap, like the fonts it lists (LVGL thread) */
    if(!k)return NULL;
    for(size_t i=0;i<sizeof *k;i++)((volatile uint8_t *)k)[i]=0;
    t->clocks=k;
  }
  return t->clocks;
}
/* The edge stop: its 48 px icon font is listed here too, so a root's own fonts are all in one list and
 * freed together. A stop's root holds no clock, so the list then holds only this font and its label. */
const void *tb_icon48_font(TBTail *t){
  TBClocks *k=clocks_of(t);
  if(!k)return NULL;
  if(!k->icon48)k->icon48=tft_icon48_font_new();
  return k->icon48;
}
void tb_icon48_used(TBTail *t,void *label){
  if(!t->clocks||!t->clocks->icon48||!label)return;
  t->clocks->icon48_label=label;
  t->font_used=1;
}
/* An icon or mark label in the root's own 24 px icon font. The font is made here, on a build's first
 * icon label, so nothing of it exists before the board builds a view (after its guard armed it) and no default-chain font
 * ever holds the icons. Each such label is recorded by its child index, so tb_clocks_release moves it off the font. */
void *tb_icon_label(TBCur *c,int x,int y,int w,int h,uint32_t color,const char *s){
  if(c->update)return tb_label_in(c,x,y,w,h,color,s,NULL);   /* the label built here keeps its font; only its text changes */
  TBClocks *k=c->t&&c->root==c->t->root&&c->k<256u?clocks_of(c->t):NULL;   /* indices of the root release walks */
  if(k&&!k->icon24)k->icon24=tft_icon24_font_new();
  if(!k||!k->icon24){c->ok=false;return NULL;}
  uint32_t i=c->k;
  void *o=tb_label_in(c,x,y,w,h,color,s,(void *)k->icon24);
  if(!o)return NULL;
  /* c->k is the child index (the walks depend on it); should root hold the label elsewhere, it is found there. */
  if(tb_child_at(c->root,i)!=o)for(i=0;i<256u&&tb_child_at(c->root,i)!=o;i++){}
  if(i<256u){k->icon24_kids[i>>5]|=1u<<(i&31u);c->t->font_used=1;}
  else{   /* cannot be tracked, so release could not move it off icon24. The page is partial either way (c->ok false). */
    void *f=tft_page_font(TB_TEXT_SIZE);
    c->ok=false;
    if(f){
      /* Off our font, its private-use text cleared first (as in tb_clocks_release). No label
       * is returned, so no caller keeps a handle (t->batt_icon) to write icon text into a stock-font label later. */
      native_label_text(o,"");menu_text_font(o,f,0);
      return NULL;
    }
    k->keep=1;c->t->font_used=1;   /* it stays in icon24 with its text, so the fonts outlive the root (kept) */
  }
  return o;
}
static const TFTFont *table_font(TBClocks *k,unsigned id){
  if(id>=TFT_DIGITS_COUNT)return NULL;
  if(!k->font[id])k->font[id]=tft_digit_font_new(id);
  return k->font[id];
}
/* The table of a pixel, segment or dot-matrix pair. */
static unsigned table_id(TBClockPick p){
  static const uint8_t px[4]={TFT_DIGITS_PX2,TFT_DIGITS_PX4,TFT_DIGITS_PX6,TFT_DIGITS_PX8};
  unsigned s=p.size>TB_SIZE_XL?TB_SIZE_XL:p.size;
  if(p.style==TB_STYLE_SEGMENT&&s>=TB_SIZE_M)return TFT_DIGITS_SEG_M+s-TB_SIZE_M;
  if(p.style==TB_STYLE_DOTS&&s>=TB_SIZE_M)return TFT_DIGITS_DOT_M+s-TB_SIZE_M;
  return px[s];
}

/* ---- measuring ---- */
static bool glyph(const TFTFont *f,uint32_t cp,TBGlyphDsc *g){
  for(unsigned depth=0;f&&depth<4u;f=f->fallback,depth++){
    if(!f->get_glyph_dsc)continue;
    for(size_t i=0;i<sizeof *g;i++)((volatile uint8_t *)g)[i]=0;
    if(((TBGetGlyphDsc)f->get_glyph_dsc)(f,g,cp,0))return true;
  }
  return false;
}
/* The ink of "13:47" (box false), or the box over every digit at each place of "HH:MM" (box true), in f. */
static bool measure_ink(const TFTFont *f,bool box,TBInk *k){
  static const char sample[]="13:47";
  int pen=0,asc=(int)(f->line_height-f->base_line);
  k->x0=k->y0=1<<20;k->x1=k->y1=-(1<<20);
  for(unsigned i=0;i<5u;i++){
    const char *set=!box?&sample[i]:i==2u?":":"0123456789";
    unsigned n=!box?1u:i==2u?1u:10u;
    int adv=0;
    for(unsigned j=0;j<n;j++){
      TBGlyphDsc g;
      if(!glyph(f,(uint8_t)set[j],&g))return false;
      if(g.box_w&&g.box_h){
        int top=asc-g.box_h-g.ofs_y;
        if(pen+g.ofs_x<k->x0)k->x0=pen+g.ofs_x;
        if(pen+g.ofs_x+g.box_w>k->x1)k->x1=pen+g.ofs_x+g.box_w;
        if(top<k->y0)k->y0=top;
        if(top+g.box_h>k->y1)k->y1=top+g.box_h;
      }
      if(g.adv_w>adv)adv=g.adv_w;
    }
    pen+=adv;
  }
  k->adv=pen;
  k->line=(int)f->line_height;
  return k->x1>k->x0&&k->y1>k->y0;
}
/* The widest digit's advance in f (a one-digit 12-hour hour is drawn this much to the right). */
static int digit_adv(const TFTFont *f){
  int adv=0;
  for(char ch='0';ch<='9';ch++){TBGlyphDsc g;if(glyph(f,(uint8_t)ch,&g)&&g.adv_w>adv)adv=g.adv_w;}
  return adv;
}
/* Both measurements of f, kept per root. */
static bool measure(TBClocks *k,const TFTFont *f,TBInk *box,TBInk *sample){
  for(unsigned i=0;i<k->nm;i++)if(k->m[i].f==f){*box=k->m[i].box;*sample=k->m[i].sample;return true;}
  if(!measure_ink(f,true,box)||!measure_ink(f,false,sample))return false;
  if(k->nm<TB_MEASURED){k->m[k->nm].f=f;k->m[k->nm].box=*box;k->m[k->nm].sample=*sample;k->nm++;}
  return true;
}

/* ---- fonts ---- */
static const TFTFont *stock_font(int px,int style){
  const TFTFont *f=app_font_get(px,0,0,style);
  return f==&tio_lv_font_builtin?NULL:f;   /* stock hands out its built-in font when a size cannot be made */
}
/* The stock font of a vector pair; thin becomes solid (p->style changes) when the light weight is missing. NULL: none. */
static const TFTFont *vector_font(TBClockPick *p){
  int px=tb_clock_font_px(p->size);
  const TFTFont *reg=px?stock_font(px,0):NULL;
  if(!reg){CLOG("[TurboBoard] clock vector px=%d missing",px);return NULL;}
  if(p->style!=TB_STYLE_THIN)return reg;
  const TFTFont *light=stock_font(px,1);
  bool ok=light&&light!=reg;
  CLOG("[TurboBoard] clock thin px=%d light=%u",px,ok?1u:0u);
  if(!ok){p->style=TB_STYLE_SOLID;return reg;}
  return light;
}

/* ---- objects ---- */
static void *label_new(TBCur *c,const TFTFont *f,uint32_t color,const char *s,int x,int y,int w,int h){
  void *o=native_label_create(c->root);
  if(!o){c->ok=false;return NULL;}
  c->k++;
  dc_remove_style(o);
  menu_text_font(o,(void *)f,0);
  native_text_color(o,color,0);
  dc_text_mode(o,4); /* clip, never scroll */
  native_label_text(o,s);
  tio_lv_obj_set_size(o,w,h);
  native_align(o,1,x,y);
  return o;
}
/* The face for the minute of now (one copy of the drawing code for the build and the tick). */
__attribute__((noinline)) static void face_draw(TBClockObj *o,int64_t now){
  uint32_t m=tb_minute_of(now);
  tb_analog_draw(o->buf,o->stride,tb_analog_px(o->size),m/60u%24u,m%60u,o->gray);
}
/* Where a clock goes: Main (r NULL: ink centred on x 270, lowest ink at y 204) or a block's rectangle (centred). w x h is
 * the ink box, ink_x0 / ink_y0 its offset inside the object, grow the outline drawn around it (hollow). The analogue face's
 * ink is its d - 2 px middle (TB_AN_INSET), so on Main its ring's lowest row is y 203, like every other clock's. */
/* At (r NULL) is Main's box from the layout, the outline included: the ink's top-left goes to its top-left. */
static void spot(const TBRect *r,const TBRect *at,int w,int h,int ink_x0,int ink_y0,int grow,int *x,int *y){
  if(r){*x=r->x+(r->w-w)/2-ink_x0;*y=r->y+(r->h-h)/2-ink_y0;}
  else if(at){*x=at->x+grow-ink_x0;*y=at->y+grow-ink_y0;}
  else{*x=TB_MAIN_CLOCK_CX-w/2-ink_x0;*y=TB_MAIN_CLOCK_BOTTOM-grow-h-ink_y0;}
}
/* An analogue face for p (L or XL). False when the canvas or its buffer cannot be made (nothing is left behind). */
static bool analog(TBCur *c,TBClockObj *o,TBClockPick p,const TBRect *r,const TBRect *at,int64_t now){
  int d=tb_analog_px(p.size),x,y;
  uint32_t stride=d>0?stream_stride((uint32_t)d,TB_CANVAS_L8):0u;
  if(d<=0||stride<(uint32_t)d||stride>4u*(uint32_t)d)return false;
  uint8_t *buf=stream_memalign(TB_CANVAS_ALIGN,(size_t)stride*(size_t)d);
  if(!buf)return false;
  void *cv=stream_canvas_create(c->root);
  if(!cv){stream_free(buf);return false;}
  c->k++;
  dc_remove_style(cv);
  tio_lv_obj_remove_flag(cv,TB_OBJ_UNCLICKABLE);
  o->obj[0]=cv;o->n=1;o->buf=buf;o->stride=(uint16_t)stride;o->size=p.size;o->gray=clock_gray(p);
  face_draw(o,now);
  stream_canvas_set_buffer(cv,buf,d,d,TB_CANVAS_L8);
  spot(r,at,d-2*TB_AN_INSET,d-2*TB_AN_INSET,TB_AN_INSET,TB_AN_INSET,0,&x,&y);
  native_align(cv,1,x,y);
  stream_invalidate(cv);
  return true;
}
/* The digits of p in font f as labels (nine for hollow). */
static bool digits(TBCur *c,TBClocks *k,TBClockObj *o,const TFTFont *f,TBClockPick p,const TBRect *r,const TBRect *at,int64_t now,
                   bool h12,uint32_t color){
  TBInk box,sample;
  char s[6];
  bool one=false;
  int x,y,o_w=p.style==TB_STYLE_HOLLOW?tb_hollow_width(p.size):0;
  if(!measure(k,f,&box,&sample))return false;
  spot(r,at,box.x1-box.x0,box.y1-box.y0,box.x0,box.y0,o_w,&x,&y);
  int w=box.adv>box.x1?box.adv:box.x1,h=box.line>box.y1?box.line:box.y1;
  unsigned n=p.style==TB_STYLE_HOLLOW?TB_HOLLOW_COPIES:1u;
  tb_clock_text_fmt(s,now,h12,&one);
  o->h12=h12?1u:0u;o->one=one?1u:0u;o->ow=(uint8_t)o_w;o->lx=(int16_t)x;o->ly=(int16_t)y;
  o->adv1=(uint8_t)(h12?digit_adv(f):0);
  int sx=one?o->adv1:0;
  for(unsigned i=0;i<n;i++){
    int dx=0,dy=0;
    if(n>1u)tb_hollow_shift(i,o_w,&dx,&dy);
    void *l=label_new(c,f,n>1u&&i==n-1u?TB_BLACK:color,s,x+sx+dx,y+dy,w,h);
    if(!l)return o->n>0;   /* a partial hollow clock stays listed, so its labels get the minute and the release */
    o->obj[o->n++]=l;
  }
  return true;
}
/* One clock: p (resolved) at Main (r NULL) or in a block. f: the measured vector font of a vector pair, or NULL. Returns
 * the clock's record, or NULL when nothing could be drawn. */
static TBClockObj *clock_draw(TBTail *t,TBCur *c,TBClockPick p,const TFTFont *f,const TBRect *r,const TBRect *at,int64_t now,
                              bool h12,bool level_high){
  TBClocks *k=clocks_of(t);
  if(!k||k->n>=TB_CLOCKS_MAX){CLOG("[TurboBoard] clock none=list");return NULL;}
  TBClockObj *o=&k->clk[k->n];
  for(size_t i=0;i<sizeof *o;i++)((volatile uint8_t *)o)[i]=0;
  bool done=false,ok0=c->ok;
  if(p.style==TB_STYLE_ANALOGUE){
    done=analog(c,o,p,r,at,now);
    if(!done){CLOG("[TurboBoard] clock analogue size=%u fallback=pixel",p.size);p=tb_clock_resolve(TB_STYLE_PIXEL,p.size);}
  }else if(tb_clock_vector(p.style)){
    if(!f)f=vector_font(&p);
    done=f&&digits(c,k,o,f,p,r,at,now,h12,level_high?TIO_LENS_HIGH:clock_color(p));
    if(!done){
      CLOG("[TurboBoard] clock vector style=%u size=%u fallback=pixel",p.style,p.size);
      p=tb_clock_resolve(TB_STYLE_PIXEL,p.size);
      c->ok=ok0;   /* a vector label that could not be made is not a partial page when the pixel digits draw */
    }
  }
  if(!done){
    const TFTFont *tf=table_font(k,table_id(p));
    if(tf&&digits(c,k,o,tf,p,r,at,now,h12,level_high?TIO_LENS_HIGH:clock_color(p)))o->own=1;
    else if(!o->n){CLOG("[TurboBoard] clock table=%u none",table_id(p));return NULL;}
  }
  o->style=p.style;o->size=p.size;
  if(o->own)t->font_used=1;
  k->n++;
  CLOG("[TurboBoard] clock drawn style=%u size=%u objects=%u",o->style,o->size,o->n);
  return o;
}

/* ---- Main and the block ---- */
/* Main's clock (the label t->clock, its font, the fallback). Returns the label the minute tick sets first
 * (the last label made; NULL for a face). */
/* With a layout (x->lay) the clock is the layout's pick at the layout's box, 12-hour by the record, lens-high in the
 * top band, and the mark label follows it; the clock hidden draws nothing and makes no font. Without one, a
 * plain Main (the record's pick at the bottom band). The drawn pick and box are kept for the tick's layout. */
static const char *mark_text(unsigned lang,bool pm){return tb_str(pm?TT_BOARD_PM:TT_BOARD_AM,lang);}
void *tb_clock_main(TBTail *t,TBCur *c,const uint8_t *strip,const TBCtx *x){
  const TBMainLay *L=x->lay;
  TBClockPick p=L?L->pick:tb_clock_main_pick(strip);
  TBClockObj *o=NULL;
  t->fallback_clock=0;
  if(L&&L->hidden)return NULL;
#if TB_PIXEL_CLOCK
  o=clock_draw(t,c,p,NULL,NULL,L?&L->clock:NULL,x->now,L&&L->h12,L&&L->pos==TB_POS_TOP);
#else
  (void)p;
#endif
  /* The layout's pick and box are kept whatever was drawn (after a fallback the tick still lays Main out as
   * this build did), with where the date went. */
  if(L&&t->clocks){
    TBClocks *k=t->clocks;
    k->main_set=1;k->main_pick=L->pick;k->main_w=L->clock.w;k->main_h=L->clock.h;k->main_date=L->date_at;k->main_mark=L->mark;
  }
  if(o&&L&&t->clocks){
    TBClocks *k=t->clocks;
    if(o->style!=p.style||o->size!=p.size)CLOG("[TurboBoard] main clock drawn style=%u size=%u asked style=%u size=%u",o->style,o->size,p.style,p.size);
    if(L->mark.w){
      bool pm=tb_clock_pm(x->now);
      void *f=tft_page_font(TB_TEXT_SIZE);
      k->mark=f?label_new(c,f,TIO_LENS_MID,mark_text(x->lang,pm),L->mark.x,L->mark.y,L->mark.w,TB_TEXT_H):NULL;
      k->mark_pm=pm?1u:0u;
      if(!k->mark)c->ok=false;
    }
  }
  if(o)return o->style==TB_STYLE_ANALOGUE?NULL:o->obj[o->n-1u];
  /* The fallback: the stock 48 px font at (219, 170), level full. */
  char s[6];
  void *f=menu_font(TB_CLOCK_FB_SIZE,0);
  t->fallback_clock=1;
  if(!f){c->ok=false;return NULL;}
  tb_clock_text(s,x->now);
  return label_new(c,f,TIO_LENS_FULL,s,TB_CLOCK_FB_X,TB_CLOCK_FB_Y,TB_CLOCK_FB_W,TB_CLOCK_FB_H);
}
/* A clock block: style from the block (0: Main's), size from the rectangle. Pages with clocks are rebuilt, never
 * walked, on a data update (board.c), so an update walk here marks the page partial. */
void tb_clock_block(TBCur *c,const TBBlock *b,const TBRect *r,const TBCtx *x){
  TBTail *t=x->tail;
  if(c->update||!t){c->ok=false;return;}
  unsigned style=tb_clock_block_style(b->arg,x->main_style);
  TBClockPick p=tb_clock_fit(style,r->w,r->h);
  const TFTFont *f=NULL;
  while(tb_clock_vector(p.style)){
    TBClocks *k=clocks_of(t);
    TBInk box,sample;
    int dw=0,dh=0,o=p.style==TB_STYLE_HOLLOW?tb_hollow_width(p.size):0;
    unsigned asked=p.style;
    f=k?vector_font(&p):NULL;
    if(!f||!measure(k,f,&box,&sample)){f=NULL;p=tb_clock_resolve(TB_STYLE_PIXEL,p.size);break;}
    int w=sample.x1-sample.x0+2*o,h=sample.y1-sample.y0+2*o,bw=box.x1-box.x0+2*o,bh=box.y1-box.y0+2*o;
    TBClockPick dp={(uint8_t)asked,p.size};
    (void)tb_clock_dims(dp,&dw,&dh);
    CLOG("[TurboBoard] clock measure style=%u size=%u px=%d w=%d h=%d box=%dx%d design=%dx%d rect=%dx%d",asked,p.size,
         tb_clock_font_px(p.size),w,h,bw,bh,dw,dh,r->w,r->h);
    if(tb_clock_fits(w,h,r->w,r->h)&&tb_clock_box_fits(bw,bh,r->w,r->h))break;
    f=NULL;
    p=p.size>TB_SIZE_M?tb_clock_fit_from(style,r->w,r->h,p.size-1u):tb_clock_resolve(TB_STYLE_PIXEL,TB_SIZE_S);
  }
  bool h12=x->rec&&(x->rec[TB_REC_MAIN_CLOCK+3]&TB_FMT_12H);   /* a block follows Main's format, no mark */
  if(!clock_draw(t,c,p,f,r,NULL,x->now,h12,false))c->ok=false;
}
/* The minute tick: every clock of the root but `skip` (the label tb_clock_set already changed). */
void tb_clocks_minute(TBTail *t,int64_t now,void *skip){
  TBClocks *k=t->clocks;
  char s[6],s12[6];
  bool one=false;
  if(!k||k->orphan)return;
  tb_clock_text(s,now);
  tb_clock_text_fmt(s12,now,true,&one);
  for(unsigned i=0;i<k->n;i++){
    TBClockObj *o=&k->clk[i];
    if(o->buf){
      face_draw(o,now);
      if(o->obj[0])stream_invalidate(o->obj[0]);
      continue;
    }
    /* A 12-hour clock whose hour changes between one and two digits moves by one digit's advance. */
    bool move=o->h12&&(one?1u:0u)!=o->one;
    if(o->h12)o->one=one?1u:0u;
    for(unsigned j=0;j<o->n;j++){
      if(!o->obj[j]||o->obj[j]==skip)continue;
      native_label_text(o->obj[j],o->h12?s12:s);
      if(move){
        int dx=0,dy=0;
        if(o->n>1u)tb_hollow_shift(j,o->ow,&dx,&dy);
        native_align(o->obj[j],1,o->lx+(one?o->adv1:0)+dx,o->ly+dy);
      }
    }
  }
  if(k->mark){
    bool pm=tb_clock_pm(now);
    if((pm?1u:0u)!=k->mark_pm){k->mark_pm=pm?1u:0u;native_label_text(k->mark,mark_text(t->lang,pm));}
  }
}
/* Main's clock box for the layout (tb_mainlay.h TBMLBox, ctx = the tail). Measured as the clock is drawn: a table
 * font's box, a vector font's box (thin becomes solid without the light weight) with a hollow clock's outline, a face's ink.
 * A pair that cannot be drawn becomes pixel of the size; false only when not even that can be measured. */
bool tb_clock_main_box(void *tail,TBClockPick *p,int *w,int *h){
  TBTail *t=tail;
  TBClocks *k=clocks_of(t);
  TBInk box,sample;
  if(p->style==TB_STYLE_ANALOGUE){int d=tb_analog_px(p->size);if(d<=0)return false;*w=*h=d-2*TB_AN_INSET;return true;}
  if(!k)return false;
  if(tb_clock_vector(p->style)){
    TBClockPick q=*p;
    const TFTFont *f=vector_font(&q);
    if(f&&measure(k,f,&box,&sample)){
      int o=q.style==TB_STYLE_HOLLOW?tb_hollow_width(q.size):0;
      *p=q;*w=box.x1-box.x0+2*o;*h=box.y1-box.y0+2*o;
      return true;
    }
    *p=tb_clock_resolve(TB_STYLE_PIXEL,p->size);
  }
  const TFTFont *tf=table_font(k,table_id(*p));
  if(!tf||!measure(k,tf,&box,&sample))return false;
  *w=box.x1-box.x0;*h=box.y1-box.y0;
  return true;
}
/* Main's clock as this root's build laid it out (the tick's layout; the layout's pick and box, also when a fallback was
 * drawn); false when none was (a hidden clock, no clock list). */
bool tb_clock_main_drawn(TBTail *t,TBClockPick *p,int *w,int *h){
  TBClocks *k=t->clocks;
  if(!k||k->orphan||!k->main_set)return false;
  *p=k->main_pick;*w=k->main_w;*h=k->main_h;
  return true;
}
/* Where this root's build put the date (TB_ML_DATE_*); false when unknown (as tb_clock_main_drawn). */
bool tb_clock_main_date(TBTail *t,unsigned *at){
  TBClocks *k=t->clocks;
  if(!k||k->orphan||!k->main_set)return false;
  *at=k->main_date;
  return true;
}
/* Whether a layout puts the 12-hour mark elsewhere than this root's build did (false when unknown): the mark is made only in
 * a build, and its place depends on Main's lines. */
bool tb_clock_mark_moved(TBTail *t,const TBRect *mark){
  TBClocks *k=t->clocks;
  return k&&!k->orphan&&k->main_set&&(k->main_mark.x!=mark->x||k->main_mark.y!=mark->y||k->main_mark.w!=mark->w);
}
bool tb_clock_owns(TBTail *t,const void *label){
  TBClocks *k=t->clocks;
  if(!k||k->orphan||!label)return false;
  for(unsigned i=0;i<k->n;i++)for(unsigned j=0;j<k->clk[i].n;j++)if(k->clk[i].obj[j]==label&&!k->clk[i].buf)return true;
  return false;
}
