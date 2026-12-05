/* EMU-ONLY board system, stage 1 (emulator only, never a release, never a device): the automatic Main (BUILD-STAGE1.md
 * section 6; DESIGN.md section 13 with the default set M1 and the default clock CK1..CK5).
 *
 * Status row: the date at x 40 (at most 190 px), mid; the battery chip packed into the 150 px right zone (64 px: x 436): the
 * battery icon (its 24x24 cell at y 20) and, 4 px after it, the value (x 464), mid, or high at 20 % and under. Two labels,
 * since one label cannot give a 4 px gap (a space is 12 px); the spec allows this. Rows: the top to-do (row A, y 62) and the
 * next event (row B, y 100); with only one, it takes row B. The clock: "HH:MM" in the 6x pixel digit table, its ink at
 * (183, 156), level high; or the stock 48 px font at (219, 170), level full, when the 6x font cannot be made or
 * TB_PIXEL_CLOCK is 0. The 6x font is made for each Main root and freed when that root is deleted (board.c).
 *
 * The two rows are six objects made in a fixed order (per row: the to-do square, the time, the title), so a data update or a
 * minute that changes the next event rewrites them in place from root's child t->dyn on (board.c), and nothing reflows. */
#include "board.h"
#include "tb_icons.h"
#include "../common-v1/tio_ui.h"
#include "../common-v1/tio_text.h"
#include "../font-v1/font_test.h"
#if !TIO_EMU_ONLY
#error "board-emu-v2 is EMU-ONLY: build.py defines TIO_EMU_ONLY=1 only for an emuOnly tree; a release tree must not compile it"
#endif

extern void *native_label_create(void *),*menu_font(int,int);
extern void tio_lv_obj_set_size(void *,int,int),native_align(void *,int,int,int),native_label_text(void *,const char *);
extern void menu_text_font(void *,void *,uint32_t),native_text_color(void *,uint32_t,uint32_t);
extern void dc_text_mode(void *,int),dc_remove_style(void *);

/* ---- status row ---- */
static void date_text(char *out,size_t cap,const TBCtx *x){
  const char *wd[7],*mon[12];
  for(unsigned i=0;i<7u;i++)wd[i]=tb_str(TT_BOARD_WD_0+i,x->lang);
  for(unsigned i=0;i<12u;i++)mon[i]=tb_str(TT_BOARD_MON_0+i,x->lang);
  (void)tb_date_text(out,cap,&x->today,tb_str(TT_BOARD_DATE,x->lang),wd,mon);
}
/* The date as drawn (cut to 190 px) and its width. */
static int date_fit(char *fit,size_t cap,const TBCtx *x){
  char s[TB_TXT];
  date_text(s,sizeof s,x);
  return tb_fit(s,TB_DATE_W,fit,cap);
}
/* The battery chip's width for its value: the spec's 64 px (icon, 4 px, three columns: "80%" at x 464) for any value of up
 * to three columns, so the icon stays at x 436; a four-column "100%" makes it 76 px, so it moves 12 px left and still ends
 * at x 500 (the core edge) instead of x 512. */
static int chip_w(const char *v){
  int c=tb_text_px(v);
  return c>3*TB_COL_PX?TB_ICON_PX+TB_CHIP_ICON_GAP+c:TB_BATT_CHIP_W;
}
/* Packs the chip for value v with the date's width (the chip goes after the date only if it no longer fits the right zone,
 * which the stage 1 chip never does); its left x, or -1 when dropped. */
static int chip_x(const char *v,int date_w){
  int w=chip_w(v),cx=-1;
  (void)tb_chips_pack(&w,1,date_w,&cx);
  return cx;
}
static void chip_place(TBTail *t,const char *v,int date_w){
  int cx=chip_x(v,date_w);
  if(cx<0||!t->batt_icon||!t->batt_text)return;
  tb_place_label(t->batt_icon,cx,TB_STATUS_Y+TB_CHIP_ICON_DY,TB_ICON_PX);
  tb_place_label(t->batt_text,cx+TB_ICON_PX+TB_CHIP_ICON_GAP,TB_STATUS_Y,4*TB_COL_PX);
}
static int shown_date_w(TBTail *t,const TBCtx *x){
  char fit[TB_TXT+4];
  return t->date?date_fit(fit,sizeof fit,x):0;
}
/* A new day: the date text, and the chip packed again with its width. */
void tb_main_date(TBTail *t,const TBCtx *x){
  char fit[TB_TXT+4],v[6];
  if(!t->date)return;
  int w=date_fit(fit,sizeof fit,x);
  native_label_text(t->date,fit);
  tb_batt_text(v,t->level);
  chip_place(t,v,w);
}
static const char *batt_icon(unsigned i){
  static const char *const icon[TB_BATT_CHARGE+1]={TB_ICON_BATT_0_U8,TB_ICON_BATT_1_U8,TB_ICON_BATT_2_U8,TB_ICON_BATT_3_U8,
                                                  TB_ICON_BATT_4_U8,TB_ICON_BATT_CHARGE_U8};
  return icon[i<=TB_BATT_CHARGE?i:TB_BATT_0];
}
void tb_main_batt(TBTail *t,const TBCtx *x){
  char v[6];
  uint32_t color=tb_batt_low(x->level)?TIO_LENS_HIGH:TIO_LENS_MID;
  tb_batt_text(v,x->level);
  if(t->batt_icon){native_label_text(t->batt_icon,batt_icon(tb_batt_icon(x->level,x->charging)));native_text_color(t->batt_icon,color,0);}
  if(t->batt_text){native_label_text(t->batt_text,v);native_text_color(t->batt_text,color,0);}
  chip_place(t,v,shown_date_w(t,x));
}

/* ---- the two lines ---- */
static uint32_t mix(uint32_t h,const char *s){while(*s)h=h*33u+(uint8_t)*s++;return h*33u+1u;}
/* One row at y as kind (none, to-do, event): the square, the time, the title, in that order. c NULL: only the signature. */
static uint32_t row(TBCur *c,int y,unsigned kind,const TBData *d,const char *event_title,bool tomorrow,const char *hhmm,uint32_t h){
  TBRect m=tb_main_mark(y),tm=tb_main_time(y),ti=kind==TB_LINE_TODO?tb_main_todo(y):tb_main_event(y);
  const char *title=kind==TB_LINE_TODO?d->todo[0]:kind==TB_LINE_EVENT?event_title:"";
  uint32_t color=kind==TB_LINE_EVENT&&tomorrow?TIO_LENS_MID:TIO_LENS_HIGH;
  h=mix(h*7u+kind+(color==TIO_LENS_MID?3u:0u),title);
  h=mix(h,kind==TB_LINE_EVENT?hhmm:"");
  if(!c)return h;
  (void)tb_box(c,m.x,m.y,m.w,m.h,TIO_LENS_MID,kind==TB_LINE_TODO);
  (void)tb_label(c,tm.x,tm.y,tm.w,TIO_LENS_MID,kind==TB_LINE_EVENT?hhmm:"");
  (void)tb_text_fit(c,ti.x,ti.y,ti.w,color,title);
  return h;
}
/* d is never NULL (board.c passes an empty copy when the heap was out). */
uint32_t tb_main_lines(TBCur *c,const TBData *d,const TBCtx *x,bool *untitled){
  const uint8_t *strip;
  size_t n;
  uint16_t items;
  const TBEventTime *times=d->times;
  uint32_t count=d->schedN<TB_SCHED_MAX?d->schedN:TB_SCHED_MAX;
  uint8_t kind[2];
  int next=-1;
  bool tomorrow=false;
  char hhmm[6]="";
  strip=tb_strip_default(&n);
  items=tb_strip_items(strip);
  if(items&TB_ITEM_EVENT)next=tb_next_event(times,count,x->now);
  bool no_title=next>=0&&!tb_event_titled(d,(uint32_t)next);
  if(untitled)*untitled=no_title;
  /* Never a time without its title: the event keeps its row (so the to-do stays in row A) but the row is drawn empty. */
  tb_main_rows((items&TB_ITEM_TODO)&&d->todoN>0,next>=0,kind);
  if(no_title){
    for(unsigned r=0;r<2u;r++)if(kind[r]==TB_LINE_EVENT)kind[r]=TB_LINE_NONE;
    next=-1;
  }
  if(next>=0){
    TBTm st;
    tb_gmtime(tb_local(times[next].start,times[next].offset),&st);
    tb_event_time_text(hhmm,&times[next],&st);
    tomorrow=tb_tomorrow(&times[next],&st,&x->today);
  }
  const char *e=next>=0?tb_event_title(d,(uint32_t)next):"";
  uint32_t h=5381u;
  for(unsigned r=0;r<2u;r++)h=row(c,tb_main_row_y(r),kind[r],d,e,tomorrow,hhmm,h);
  return h;
}

/* ---- the clock ---- */
void tb_clock_set(TBTail *t,int64_t now){
  char s[6];
  if(!t->clock)return;
  tb_clock_text(s,now);
  native_label_text(t->clock,s);
}
static void *clock_label(TBTail *t,TBCur *c,int64_t now){
  char s[6];
  void *f=NULL,*o;
  int x,y,w,h;
  uint32_t color;
  tb_clock_text(s,now);
  t->fallback_clock=0;
#if TB_PIXEL_CLOCK
  if(!t->font)t->font=tft_clock_font_new();   /* freed with this root (board.c font_release) */
  if(!t->font)t->fallback_clock=1;
#else
  t->fallback_clock=1;
#endif
  if(t->font&&!t->fallback_clock){
    const TFTFont *ff=t->font;
    f=(void *)t->font;
    x=TB_CLOCK_INK_X;
    y=TB_CLOCK_INK_Y-(int)(ff->line_height-ff->base_line-TB_CLOCK_DIGIT_H);   /* digits sit on the base line, ofs_y 0 */
    w=TB_CLOCK_W;
    h=(int)ff->line_height;
    color=TIO_LENS_HIGH;
  }else{
    f=menu_font(TB_CLOCK_FB_SIZE,0);
    x=TB_CLOCK_FB_X;y=TB_CLOCK_FB_Y;w=TB_CLOCK_FB_W;h=TB_CLOCK_FB_H;
    color=TIO_LENS_FULL;
  }
  o=f?native_label_create(c->root):NULL;
  if(!o){c->ok=false;return NULL;}
  c->k++;
  dc_remove_style(o);
  menu_text_font(o,f,0);
  if(f==t->font)t->font_used=1;
  native_text_color(o,color,0);
  dc_text_mode(o,4);
  native_label_text(o,s);
  tio_lv_obj_set_size(o,w,h);
  native_align(o,1,x,y);
  return o;
}

/* Main, built in this order: status row (date, battery chip), the two rows (from t->dyn), the clock. */
void tb_main_page(TBTail *t,TBCur *c,const uint8_t *strip,const TBData *d,const TBCtx *x){
  uint16_t items=tb_strip_items(strip);
  int date_w=0;
  if(items&TB_ITEM_DATE){
    char fit[TB_TXT+4];
    date_w=date_fit(fit,sizeof fit,x);
    t->date=tb_label(c,TB_CORE_X0,TB_STATUS_Y,TB_DATE_W,TIO_LENS_MID,fit);
  }
  if(items&TB_ITEM_BATTERY){
    char v[6];
    uint32_t color=tb_batt_low(x->level)?TIO_LENS_HIGH:TIO_LENS_MID;
    tb_batt_text(v,x->level);
    int cx=chip_x(v,date_w);
    if(cx>=0){
      t->batt_icon=tb_label(c,cx,TB_STATUS_Y+TB_CHIP_ICON_DY,TB_ICON_PX,color,batt_icon(tb_batt_icon(x->level,x->charging)));
      t->batt_text=tb_label(c,cx+TB_ICON_PX+TB_CHIP_ICON_GAP,TB_STATUS_Y,4*TB_COL_PX,color,v);
    }
  }
  t->dyn=(uint8_t)c->k;
  t->lines=tb_main_lines(c,d,x,NULL);
  t->clock=clock_label(t,c,x->now);
}
