/* Board system, stage 1: the automatic Main (BUILD-STAGE1.md
 * section 6; DESIGN.md section 13 with the default set M1 and the default clock CK1..CK5).
 *
 * Status row: the date at x 40 (at most 190 px), mid; the battery chip packed into the 150 px right zone (64 px: x 436): the
 * battery icon (its 24x24 cell at y 20) and, 4 px after it, the value (x 464), mid, or high at 20 % and under. Two labels,
 * since one label cannot give a 4 px gap (a space is 12 px); the spec allows this. Rows: the top to-do (row A, y 62) and the
 * next event (row B, y 100); with only one, it takes row B. The clock (stage 3b, tb_clock.c): the record's style and size,
 * its ink centred on x 270 with the lowest ink at y 204; the built-in record's pixel L is stage 1's clock, "HH:MM" in the
 * 6x pixel digit table, its ink at (183, 156), level high. The stock 48 px font at (219, 170), level full, when no clock
 * can be made or TB_PIXEL_CLOCK is 0. An XL clock or an analogue face leaves row A only. Fonts, canvases and buffers are made for each Main root
 * and freed when that root is deleted.
 *
 * The two rows are six objects made in a fixed order (per row: the to-do square, the time, the title), so a data update or a
 * minute that changes the next event rewrites them in place from root's child t->dyn on (board.c), and nothing reflows.
 *
 * Stage 4c (BUILD-STAGE4.md Part C): Main is laid out by tb_mainlay.h from the record (item switches, clock position, size
 * and format, two slots, the route rule) and what is relevant now: the date and the battery chip (before t->dyn, with their
 * handles, as built), then from t->dyn the six row objects (the top to-do and the next event in the rectangles the layout
 * gives those two lines), the labels of the other placed lines in priority order (next turn, timer, event countdown, now
 * playing), the chips but the battery chip in priority order (timer, countdown, turn, recording, link lost, weather), then
 * the clock and its 12-hour mark, then the slot blocks. Live items come from fm_board_live (focus_menu_native.c), the
 * recorder from recorder_state (TMG23 R6: the registry find, no allocation; the tick only, while its item is on; a build uses the tick's last reading, the tail's
 * live_set), the temperature unit from stock_units_get / stock_units_temp (a build of Main and the weather copy only).
 * The tail's live_set is the set of placed lines and chips: a change of the objects it implies rebuilds Main; a change of
 * what they show (live_sig, the rows' signature) is a walk in place; the timer's text changes alone (timer_child).
 *
 * Stage 4 combined (board6, C6): the slot blocks are stage 4b's selection stops (tb_auto_stops, grouped by tb_rect_groups in
 * the header's mode). While Main is in selection (tail sel_level or stop) the date in the status row and every chip placed
 * left of the pager are hidden, and the last stop is drawn at x 40 in their place (before t->dyn, so the walk is unchanged);
 * a hidden chip keeps its labels, empty, so the walk from t->dyn finds the same objects. The slot blocks draw stage 4b's
 * kinds too (C6.3), each with its selection state, and the selection marks follow them. Slot blocks are never walked: a
 * change of what a drawn data slot block shows rebuilds Main (the apply hook for to-dos, events and weather; slot_sig in
 * t->lines for the next event's pick, the day and the battery). */
#include "board.h"
#include "tb_icons.h"
#include "tb_clock.h"
#include "tb_live.h"
#include "../common-v1/tio_ui.h"
#include "../common-v1/tio_text.h"
#include "../font-v1/font_test.h"
#if !TIO_BOARD
#error "board-emu-v2 is the board system: firmware_profile.h TIO_BOARD 1 compiles it"
#endif

extern void *native_label_create(void *),*menu_font(int,int);
extern void tio_lv_obj_set_size(void *,int,int),native_align(void *,int,int,int),native_label_text(void *,const char *);
extern void menu_text_font(void *,void *,uint32_t),native_text_color(void *,uint32_t,uint32_t);
extern void dc_text_mode(void *,int),dc_remove_style(void *);
extern uint32_t stream_tick(void);
extern void native_log(unsigned,unsigned,unsigned,unsigned,const char *,...);
/* TMG23 (risk R6): the recorder's state read the way stock's own getter reads it, without its allocation. That getter
 * builds "RecorderService" as a heap std::string (15 characters is past libc++'s short-string limit, so operator new,
 * unchecked); here the same libc++ long-mode string {cap|1, size, data} lives on the stack and points at our rodata.
 * stock_service_find only reads it (its hash makes no call) and returns the service object, or 0 on a miss; the state
 * store is NULL-tested (stock's getter does not test it) before its state byte is read. One exception, as in stock's own
 * getter: stock_service_registry makes the registry on its first call in a boot (a 40-byte operator new, NULL-checked; a
 * failure leaves it NULL, read here as "not recording"). Services register at boot long before the board's first tick, so
 * in practice the registry exists and nothing is allocated here (round 1 N2). */
extern void *stock_service_registry(void);                                  /* link.ld (TMG23 R6): lazily made registry */
extern void *stock_service_find(void *registry,const void *name);           /* link.ld (TMG23 R6): 0 on a miss */
typedef struct { uint32_t cap; uint32_t size; const char *data; } TBStdString;
#if UINTPTR_MAX == 0xffffffffu
_Static_assert(sizeof(TBStdString) == 12u && offsetof(TBStdString, data) == 8u, "libc++ long-mode std::string (32-bit)");
#endif
static int recorder_state(void){
  static const char name[] = "RecorderService";
  const TBStdString s = {16u | 1u, (uint32_t)(sizeof name - 1u), name};   /* as stock's string constructor writes a long one */
  void *reg = stock_service_registry();
  if(!reg) return 0;
  const uint8_t *v = stock_service_find(reg, &s);
  if(!v) return 0;
  const uint8_t *store;
  __builtin_memcpy(&store, v + TIO_STOCK_SERVICE_STORE, sizeof store);   /* one ldr on the target; any host alignment */
  return store ? store[TIO_STOCK_RECORDER_STATE] : 0;
}
extern void *stock_units_get(void);                                         /* link.ld (board6c): SystemUnitsConfig singleton */
extern int stock_units_temp(void *);                                        /* link.ld (board6c): its temperature unit (2 = F) */
#if TB_TRACE
#define MLOG(...) native_log(1,0,0,0,__VA_ARGS__)
#else
#define MLOG(...) do{if(0)native_log(1,0,0,0,__VA_ARGS__);}while(0)   /* compiled out: no call, no string, no argument evaluated */
#endif

/* ---- status row ---- */
static void date_text(char *out,size_t cap,const TBCtx *x){
  const char *wd[7],*mon[12];
  for(unsigned i=0;i<7u;i++)wd[i]=tb_str(TT_BOARD_WD_0+i,x->lang);
  for(unsigned i=0;i<12u;i++)mon[i]=tb_str(TT_BOARD_MON_0+i,x->lang);
  (void)tb_date_text(out,cap,&x->today,tb_str(TT_BOARD_DATE,x->lang),wd,mon);
}
/* The date as drawn (cut to max px) and its width. */
static int date_fit_w(char *fit,size_t cap,const TBCtx *x,int max){
  char s[TB_TXT];
  date_text(s,sizeof s,x);
  return tb_fit(s,max,fit,cap);
}
static int date_fit(char *fit,size_t cap,const TBCtx *x){return date_fit_w(fit,cap,x,TB_DATE_W);}
static uint16_t main_items(const uint8_t *strip){
  return strip?tb_strip_items(strip):(uint16_t)(TB_ITEM_DATE|TB_ITEM_BATTERY|TB_ITEM_EVENT|TB_ITEM_TODO);
}
static bool date_shows(const uint8_t *strip){
  return (main_items(strip)&TB_ITEM_DATE)&&!(strip&&(strip[TB_REC_MAIN_CLOCK+3]&TB_FMT_NO_DATE));
}
/* The top-band clock's width as drawn (the design's S box when none was drawn). */
static int top_clock_w(TBTail *t){
  TBClockPick p;
  int w=0,h=0;
  if(!tb_clock_main_drawn(t,&p,&w,&h)){p=tb_clock_resolve(TB_STYLE_PIXEL,TB_SIZE_S);(void)tb_ml_design_box(NULL,&p,&w,&h);}
  return w;
}
/* Whether the date is in the status row: where this root's build put it (tb_clock_main_date; fix round N1/S2: it also
 * depends on the slots, so it is kept rather than worked out again); with no build known (the clock hidden, no clock list)
 * the status row, where tb_main_layout puts it then. */
static bool date_status(TBTail *t,const uint8_t *strip){
  unsigned at;
  if(!date_shows(strip))return false;
  return tb_clock_main_date(t,&at)?at==TB_ML_DATE_STATUS:true;
}
/* Stage 4 combined (C6.2): Main is in selection (a group or item, or the last stop); the build validated it against the
 * stops it drew (main_sel), so the tick and the walk read it from the tail as the build left it. */
static bool main_insel(const TBTail *t){return t->sel_level!=TB_LV_PAGE||t->stop;}
/* A chip at the left of the pager (C3: hidden while Main is in selection). */
static bool chip_left(int x){return x>=0&&x<TB_W/2;}
/* The battery chip's x: the placed chips (the tail's live_set) packed again with the date's width, as tb_main_layout does
 * (a dropped chip changes no other chip's place, so the placed ones alone give the same places). -1: not placed. */
static int batt_x(TBTail *t,const uint8_t *strip,int date_w){
  int w[TB_CHIPS],right=TB_CORE_X1,budget=TB_ML_CHIP_ZONE,left=TB_CORE_X0+(date_w>0?date_w+TB_ML_CHIP_GAP:0);
  int16_t x[TB_CHIPS];
  for(unsigned c=0;c<TB_CHIPS;c++)w[c]=t->live_set&TB_ML_CHIP_BIT(c)?tb_ml_chip_w(c):0;
  if(!w[TB_CH_BATT])return -1;
  if(strip&&strip[TB_REC_MAIN_CLOCK+2]==TB_POS_TOP&&!(tb_strip_items(strip)&TB_ITEM_CLOCK_HIDDEN)){
    int cw=top_clock_w(t);
    right-=cw+TB_ML_CHIP_GAP;budget-=cw+TB_ML_CHIP_GAP;
  }
  (void)tb_ml_pack(w,TB_CHIPS,right,budget,left,x);
  return x[TB_CH_BATT];
}
/* The value's extra width past three columns ("100%": 12 px): the chip grows into its gap (tb_ml_chip_ext). */
static int chip_ext(const char *v){int c=tb_text_px(v);return c>3*TB_COL_PX?c-3*TB_COL_PX:0;}
static void chip_place_at(TBTail *t,const char *v,int x){
  if(x<0||!t->batt_icon||!t->batt_text)return;
  int cx=tb_ml_chip_ext(x,TB_BATT_CHIP_W,chip_ext(v));
  tb_place_label(t->batt_icon,cx,TB_STATUS_Y+TB_CHIP_ICON_DY,TB_ICON_PX);
  tb_place_label(t->batt_text,cx+TB_ICON_PX+TB_CHIP_ICON_GAP,TB_STATUS_Y,4*TB_COL_PX);
}
static int shown_date_w(TBTail *t,const TBCtx *x){
  char fit[TB_TXT+4];
  return (t->date||main_insel(t))&&date_status(t,x->rec)?date_fit(fit,sizeof fit,x):0;   /* board6: hidden, still packed */
}
/* A new day: the date text, and the chip packed again with its width. */
void tb_main_date(TBTail *t,const TBCtx *x){
  char fit[TB_TXT+4],v[6];
  if(!t->date)return;
  int w=0;
  if(!date_status(t,x->rec)){
    const TBMainLay *L=x->lay;
    w=date_fit_w(fit,sizeof fit,x,TB_ML_DATE_UNDER_W);
    native_label_text(t->date,fit);
    if(L&&L->date_at==TB_ML_DATE_UNDER)tb_place_label(t->date,L->date.x+(TB_ML_DATE_UNDER_W-w)/2,L->date.y,w);
    w=0;
  }else{w=date_fit(fit,sizeof fit,x);native_label_text(t->date,fit);}
  tb_batt_text(v,t->level);
  chip_place_at(t,v,batt_x(t,x->rec,w));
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
  chip_place_at(t,v,batt_x(t,x->rec,shown_date_w(t,x)));
}

/* ---- what is relevant now (C4) ---- */
/* No live status: the link up, nothing running (a TSLive of zeros, phone set). */
static void idle_live(TSLive *lv){for(size_t i=0;i<sizeof *lv;i++)((uint8_t *)lv)[i]=0;lv->phone=true;}
/* The event Main's event line or countdown would show (the next event), or -1; items with neither line give -1. */
static int next_event(const uint8_t *strip,const TBData *d,const TBCtx *x){
  uint16_t items=main_items(strip);
  uint32_t count=d->schedN<TB_SCHED_MAX?d->schedN:TB_SCHED_MAX;
  return items&(TB_ITEM_EVENT|TB_ITEM_SOON)?tb_next_event(d->times,count,x->now):-1;
}
static bool event_soon(const uint8_t *strip,const TBData *d,const TBCtx *x,int next){
  if(next<0||!strip||!(main_items(strip)&TB_ITEM_SOON))return false;
  return tb_soon(tb_local(d->times[next].start,d->times[next].offset),x->now,strip[TB_REC_MAIN_SOON]);
}
/* The layout's inputs from the record, the data copy, the live status and the recorder (rec: it shows). */
static void relevant(const uint8_t *strip,const TBData *d,const TBCtx *x,const TSLive *lv,bool rec,TBMLIn *in){
  uint16_t items=main_items(strip);
  int next=next_event(strip,d,x);
  bool soon=event_soon(strip,d,x,next);
  unsigned lines=0,chips=0;
  if((items&TB_ITEM_TURN)&&lv->nav_turn&&lv->nav_active&&!lv->nav_stale)lines|=1u<<TB_LN_TURN;
  if((items&TB_ITEM_TIMER)&&lv->pomodoro)lines|=1u<<TB_LN_TIMER;
  if(soon)lines|=1u<<TB_LN_SOON;                                        /* C-Q6: it replaces the event's line */
  if((items&TB_ITEM_EVENT)&&next>=0&&!soon)lines|=1u<<TB_LN_EVENT;
  if((items&TB_ITEM_TODO)&&d->todoN>0)lines|=1u<<TB_LN_TODO;
  if((items&TB_ITEM_PLAY)&&lv->music_playing&&lv->music_age_ms<30000u)lines|=1u<<TB_LN_PLAY;
  if((items&TB_ITEM_BATTERY)||tb_batt_low(x->level))chips|=1u<<TB_CH_BATT;   /* C-Q4: low battery with the switch off */
  if((items&TB_ITEM_REC)&&rec)chips|=1u<<TB_CH_REC;
  if(!lv->phone)chips|=1u<<TB_CH_LINK;                                  /* its switch is ignored (manager's ruling) */
  if((items&TB_ITEM_WEATHER)&&d->wx_have)chips|=1u<<TB_CH_WEATHER;
  in->lines=(uint8_t)lines;
  in->chips=(uint16_t)chips;
  in->date=date_shows(strip);
  if(in->date){char fit[TB_TXT+4];in->date_w=(int16_t)date_fit(fit,sizeof fit,x);}
  else in->date_w=0;
  int am=tb_text_px(tb_str(TT_BOARD_AM,x->lang)),pm=tb_text_px(tb_str(TT_BOARD_PM,x->lang));
  in->mark_w=(int16_t)(am>pm?am:pm);
  in->pick.style=TB_STYLE_PIXEL;in->pick.size=TB_SIZE_L;in->box_w=in->box_h=0;
}
/* The layout: at a build the clock's box is measured (tb_clock_main_box); elsewhere it is the box Main's clock was drawn
 * with on this root (never measured from the tick), or the design's when none was drawn. */
static void main_layout(TBTail *t,const uint8_t *strip,TBMLIn *in,bool build,TBMainLay *L){
  uint16_t trace=0;
  int w=0,h=0;
  TBClockPick p={TB_STYLE_PIXEL,TB_SIZE_L};
  if(!(main_items(strip)&TB_ITEM_CLOCK_HIDDEN)){
    if(build&&t)p=tb_ml_clock(strip,tb_clock_main_box,t,&w,&h,&trace);
    else if(!t||!tb_clock_main_drawn(t,&p,&w,&h))p=tb_ml_clock(strip,tb_ml_design_box,NULL,&w,&h,&trace);
  }
  in->pick=p;in->box_w=(int16_t)w;in->box_h=(int16_t)h;
  tb_main_layout(strip,in,L);
  L->trace|=trace;
}
/* The objects a layout implies: every placed line and chip but the top to-do and the next event, whose six row objects
 * always exist (a change of those two alone is a walk). */
static uint16_t objects_of(uint16_t set){return (uint16_t)(set&~(TB_ML_LINE_BIT(TB_LN_EVENT)|TB_ML_LINE_BIT(TB_LN_TODO)));}

/* ---- the six row objects (stage 3) ---- */
static uint32_t mix(uint32_t h,const char *s){while(*s)h=h*33u+(uint8_t)*s++;return h*33u+1u;}
static uint32_t mix_rect(uint32_t h,int x,int y,int w){return ((h*31u+(uint32_t)x)*31u+(uint32_t)y)*31u+(uint32_t)w;}
/* One row in rectangle r as kind (none, to-do, event): the square, the time, the title, in that order. c NULL: only the
 * signature. */
static uint32_t row(TBCur *c,TBRect r,unsigned kind,const TBData *d,const char *event_title,bool tomorrow,const char *hhmm,uint32_t h){
  TBRect m={(int16_t)(r.x+TB_TODO_MARK_DX),(int16_t)(r.y+TB_TODO_MARK_DY),TB_TODO_MARK,TB_TODO_MARK};
  TBRect tm={r.x,r.y,TB_TIME_W,TB_TEXT_H};
  int tx=kind==TB_LINE_TODO?TB_MAIN_TODO_X-TB_CORE_X0:TB_MAIN_EVENT_X-TB_CORE_X0;
  TBRect ti={(int16_t)(r.x+tx),r.y,(int16_t)(r.w-tx),TB_TEXT_H};
  const char *title=kind==TB_LINE_TODO?d->todo[0]:kind==TB_LINE_EVENT?event_title:"";
  uint32_t color=kind==TB_LINE_EVENT&&tomorrow?TIO_LENS_MID:TIO_LENS_HIGH;
  h=mix(h*7u+kind+(color==TIO_LENS_MID?3u:0u),title);
  h=mix(h,kind==TB_LINE_EVENT?hhmm:"");
  h=mix_rect(h,r.x,r.y,r.w);
  if(!c)return h;
  (void)tb_box(c,m.x,m.y,m.w,m.h,TIO_LENS_MID,kind==TB_LINE_TODO);
  (void)tb_label(c,tm.x,tm.y,tm.w,TIO_LENS_MID,kind==TB_LINE_EVENT?hhmm:"");
  (void)tb_text_fit(c,ti.x,ti.y,ti.w,color,title);
  return h;
}
/* d is never NULL (board.c passes an empty copy when the heap was out). Stage 4c: the rows sit in the rectangles the layout
 * (x->lay; NULL: laid out here from the data alone, nothing live) gives the top to-do and the next event. Which row object
 * holds which line follows stage 3: with both placed, the one higher on the lens (then further left) in row A; one alone in
 * row A when it sits at y 62 (the bottom band's one row), else in row B; an unused row stays at its own place, empty. */
static uint32_t lines_at(TBCur *c,const uint8_t *strip,const TBData *d,const TBCtx *x,const TBMainLay *L,bool *untitled){
  const TBEventTime *times=d->times;
  int next=next_event(strip,d,x);
  bool tomorrow=false;
  char hhmm[6]="";
  bool no_title=next>=0&&!tb_event_titled(d,(uint32_t)next);
  if(untitled)*untitled=no_title;
  TBRect rect[2]={tb_ml_half_rect(0,TB_ML_FULL),tb_ml_half_rect(1,TB_ML_FULL)};
  uint8_t kind[2]={TB_LINE_NONE,TB_LINE_NONE};
  TBRect ev=L->line[TB_LN_EVENT],td=L->line[TB_LN_TODO];
  if(ev.w&&td.w){
    bool ev_first=ev.y<td.y||(ev.y==td.y&&ev.x<td.x);
    kind[0]=ev_first?TB_LINE_EVENT:TB_LINE_TODO;rect[0]=ev_first?ev:td;
    kind[1]=ev_first?TB_LINE_TODO:TB_LINE_EVENT;rect[1]=ev_first?td:ev;
  }else if(ev.w||td.w){
    TBRect r=ev.w?ev:td;
    unsigned k=r.y==TB_MAIN_ROW_A?0u:1u;
    kind[k]=ev.w?TB_LINE_EVENT:TB_LINE_TODO;rect[k]=r;
  }
  /* Never a time without its title: the event keeps its row (so the to-do stays in row A) but the row is drawn empty. */
  if(no_title){
    for(unsigned r=0;r<2u;r++)if(kind[r]==TB_LINE_EVENT)kind[r]=TB_LINE_NONE;
  }
  if(next>=0&&!no_title){
    TBTm st;
    tb_gmtime(tb_local(times[next].start,times[next].offset),&st);
    tb_event_time_text(hhmm,&times[next],&st);
    tomorrow=tb_tomorrow(&times[next],&st,&x->today);
  }
  char t[TB_TXT+TB_DAY_MARK_MAX];
  /* TMG24: a "tomorrow" event's title carries the language's day marker (tb_day_title); the time column is unchanged. */
  const char *e=next>=0&&!no_title?tb_day_title(t,sizeof t,tb_event_title(d,(uint32_t)next),tomorrow,tb_str(TT_NAV_TOMORROW,x->lang)):"";
  uint32_t h=5381u;
  for(unsigned r=0;r<2u;r++)h=row(c,rect[r],kind[r],d,e,tomorrow,hhmm,h);
  return h;
}
/* No layout given: laid out here from the data alone, nothing live (its own frame, so the callers that pass a layout do
 * not carry one more on the stack). */
static __attribute__((noinline)) uint32_t lines_idle(TBCur *c,const uint8_t *strip,const TBData *d,const TBCtx *x,bool *untitled){
  TBMainLay own;
  TBMLIn in;
  TSLive lv;
  idle_live(&lv);
  relevant(strip,d,x,&lv,false,&in);
  main_layout(NULL,strip,&in,false,&own);
  return lines_at(c,strip,d,x,&own,untitled);
}
uint32_t tb_main_lines(TBCur *c,const uint8_t *strip,const TBData *d,const TBCtx *x,bool *untitled){
  return x->lay?lines_at(c,strip,d,x,x->lay,untitled):lines_idle(c,strip,d,x,untitled);
}
/* The next event Main would show has no title (the tick reloads the copy then); no layout needed. */
bool tb_main_untitled(const uint8_t *strip,const TBData *d,const TBCtx *x){
  int next=next_event(strip,d,x);
  return next>=0&&!tb_event_titled(d,(uint32_t)next);
}

/* ---- the other lines and the chips (C3, C4) ---- */
#define TB_LINE_TEXT_DX (TB_ICON_PX+8)   /* a line's text after its icon (design draw_line: x + 32) */
static uint32_t level_of(const char *s){return tb_has_hanzi(s)?TIO_LENS_HIGH:TIO_LENS_FULL;}   /* full, or high for hanzi */
/* One label: made or walked (c), and hashed unless it is the timer's running text (hash false). */
static uint32_t text(TBCur *c,uint32_t h,int x,int y,int w,uint32_t color,const char *s,bool fit,bool hash){
  h=mix_rect(h*7u+color,x,y,w);
  if(hash)h=mix(h,s);
  if(c){if(fit)(void)tb_text_fit(c,x,y,w,color,s);else (void)tb_label(c,x,y,w,color,s);}
  return h;
}
/* TMG23 (R1): an icon label (or an empty icon slot), hashed as text() hashes it, in the board's icon font. */
static uint32_t icon(TBCur *c,uint32_t h,int x,int y,int w,uint32_t color,const char *s){
  h=mix_rect(h*7u+color,x,y,w);
  h=mix(h,s);
  if(c)(void)tb_icon_label(c,x,y,w,TB_TEXT_H,color,s);
  return h;
}
static const char *turn_icon(unsigned icon){
  static const char *const by[]={TB_ICON_NAVIGATE_U8,TB_ICON_STRAIGHT_U8,TB_ICON_TURN_LEFT_U8,TB_ICON_TURN_RIGHT_U8,
    TB_ICON_SLIGHT_LEFT_U8,TB_ICON_SLIGHT_RIGHT_U8,TB_ICON_SHARP_LEFT_U8,TB_ICON_SHARP_RIGHT_U8,TB_ICON_UTURN_U8,
    TB_ICON_ROUNDABOUT_U8,TB_ICON_ARRIVE_U8};   /* nav_runtime.h TNIcon order (tests/board_v2_test_4c.inc checks it) */
  return icon<sizeof by/sizeof by[0]?by[icon]:TB_ICON_NAVIGATE_U8;
}
/* The play title, bounded (the TSLive pointer is NUL-terminated within 96 bytes), never cut inside a sequence. */
static void play_title(char *out,size_t cap,const TSLive *lv){
  size_t k=0;
  const char *s=lv->music_title;
  while(s&&k+1<cap&&k<96u&&s[k]){out[k]=s[k];k++;}
  while(k&&s&&s[k]&&((uint8_t)s[k]&0xc0u)==0x80u)k--;
  out[k]=0;
}
/* The live part from t->dyn on, after the six row objects: the other placed lines in priority order, then the chips but the
 * battery chip in priority order. c NULL: only the signature (live_sig). At a build it records t->timer_child. */
static uint32_t main_extra(TBTail *t,TBCur *c,const uint8_t *strip,const TBData *d,const TBCtx *x,const TSLive *lv){
  const TBMainLay *L=x->lay;
  uint32_t h=7u;
  char s[TB_TXT+12];
  bool paused=lv->pomodoro_paused;
  const char *fm=tb_str(TT_BOARD_METRES,x->lang),*fkm=tb_str(TT_BOARD_KM,x->lang);
  if(L->line[TB_LN_TURN].w){
    TBRect r=L->line[TB_LN_TURN];
    char road[TS_ROAD_MAX+1];
    size_t n=0;
    while(n<TS_ROAD_MAX&&lv->nav_road[n]){road[n]=lv->nav_road[n];n++;}
    road[n]=0;
    (void)tb_turn_text(s,sizeof s,lv->nav_turn_m,road,fm,fkm);
    h=icon(c,h,r.x,r.y+TB_CHIP_ICON_DY,TB_ICON_PX,TIO_LENS_FULL,turn_icon(lv->nav_icon));
    h=text(c,h,r.x+TB_LINE_TEXT_DX,r.y,r.w-TB_LINE_TEXT_DX,level_of(s),s,true,true);
  }
  if(L->line[TB_LN_TIMER].w){
    TBRect r=L->line[TB_LN_TIMER];
    uint32_t col=paused?TIO_LENS_HIGH:TIO_LENS_FULL;
    const char *word=tb_str(TT_BOARD_APP_FOCUS,x->lang);
    h=icon(c,h,r.x,r.y+TB_CHIP_ICON_DY,TB_ICON_PX,col,TB_ICON_FOCUS_U8);
    if(c&&!c->update)t->timer_child=(uint8_t)c->k;
    tb_timer_text(s,lv->pomodoro_ms);
    h=text(c,h,r.x+TB_LINE_TEXT_DX,r.y,TB_TIME_W,col,s,false,false);
    int wx=TB_LINE_TEXT_DX+TB_TIME_W+TB_EDGE_GAP;
    h=text(c,h,r.x+wx,r.y,r.w-wx,paused?TIO_LENS_HIGH:level_of(word),word,true,true);
  }
  if(L->line[TB_LN_SOON].w){
    TBRect r=L->line[TB_LN_SOON];
    int next=next_event(strip,d,x);
    uint32_t m=next>=0?tb_soon_minutes(tb_local(d->times[next].start,d->times[next].offset),x->now):0u;
    char fit[TB_TXT+4];
    (void)tb_fmt_n(s,sizeof s,tb_str(TT_BOARD_SOON,x->lang),m);
    int n=tb_fit(s,r.w,fit,sizeof fit);
    h=text(c,h,r.x,r.y,n,level_of(fit),fit,false,true);
    int tx=n+TB_EDGE_GAP;
    h=text(c,h,r.x+tx,r.y,r.w-tx>0?r.w-tx:0,TIO_LENS_HIGH,next>=0?tb_event_title(d,(uint32_t)next):"",true,true);
  }
  if(L->line[TB_LN_PLAY].w){
    TBRect r=L->line[TB_LN_PLAY];
    play_title(s,sizeof s,lv);
    h=icon(c,h,r.x,r.y+TB_CHIP_ICON_DY,TB_ICON_PX,TIO_LENS_MID,TB_ICON_MUSIC_U8);
    h=text(c,h,r.x+TB_LINE_TEXT_DX,r.y,r.w-TB_LINE_TEXT_DX,TIO_LENS_HIGH,s,true,true);
  }
  bool insel=main_insel(t);
  for(unsigned k=0;k<TB_CHIPS;k++){
    int cx=L->chip_x[k];
    if(cx<0||k==TB_CH_BATT)continue;
    int vx=cx+TB_ICON_PX+TB_CHIP_ICON_GAP,iy=TB_STATUS_Y+TB_CHIP_ICON_DY;
    if(insel&&chip_left(cx)){
      /* Stage 4 combined (C3, C6.2): a left chip while Main is in selection: the same labels, empty (the walk is unchanged;
       * the timer's own label is recorded so timer_set knows it and leaves it empty). */
      unsigned labels=k==TB_CH_REC||k==TB_CH_LINK?1u:2u;
      h=icon(c,h,cx,iy,TB_ICON_PX,TIO_LENS_MID,"");
      if(k==TB_CH_TIMER&&c&&!c->update)t->timer_child=(uint8_t)c->k;
      if(labels==2u)h=text(c,h,vx,TB_STATUS_Y,TB_TIME_W,TIO_LENS_MID,"",false,true);
      h=h*5u+k;
      continue;
    }
    switch(k){
      case TB_CH_TIMER:
        h=icon(c,h,cx,iy,TB_ICON_PX,TIO_LENS_HIGH,TB_ICON_FOCUS_U8);
        if(c&&!c->update)t->timer_child=(uint8_t)c->k;
        tb_timer_text(s,lv->pomodoro_ms);
        h=text(c,h,vx,TB_STATUS_Y,TB_TIME_W,TIO_LENS_HIGH,s,false,false);
        h=h*3u+(paused?1u:0u);
        break;
      case TB_CH_SOON:{
        int next=next_event(strip,d,x);
        uint32_t m=next>=0?tb_soon_minutes(tb_local(d->times[next].start,d->times[next].offset),x->now):0u;
        (void)tb_put_uint(s,0,sizeof s,m);
        h=icon(c,h,cx,iy,TB_ICON_PX,TIO_LENS_HIGH,TB_ICON_CALENDAR_U8);
        h=text(c,h,vx,TB_STATUS_Y,3*TB_COL_PX,TIO_LENS_HIGH,s,true,true);
        break;
      }
      case TB_CH_TURN:
        (void)tb_turn_value(s,sizeof s,lv->nav_turn_m,fm,fkm);
        h=icon(c,h,cx,iy,TB_ICON_PX,TIO_LENS_HIGH,turn_icon(lv->nav_icon));
        h=text(c,h,vx,TB_STATUS_Y,tb_ml_chip_w(TB_CH_TURN)-TB_ICON_PX-TB_CHIP_ICON_GAP,TIO_LENS_HIGH,s,true,true);
        break;
      case TB_CH_REC: h=icon(c,h,cx,iy,TB_ICON_PX,TIO_LENS_HIGH,TB_ICON_MIC_U8); break;
      case TB_CH_LINK: h=icon(c,h,cx,iy,TB_ICON_PX,TIO_LENS_HIGH,TB_ICON_LINK_LOST_U8); break;
      case TB_CH_WEATHER:{
        char v[24],fit[24];
        tb_wx_text(v,sizeof v,tb_wx_temp(d->wx_temp,d->wx_unit));
        (void)tb_fit(v,4*TB_COL_PX,fit,sizeof fit);   /* at most three columns (tb_wx_text, S3): it never grows */
        h=icon(c,h,cx,iy,TB_ICON_PX,TIO_LENS_MID,tb_wx_icon(d->wx_icon));
        h=text(c,h,vx,TB_STATUS_Y,4*TB_COL_PX,TIO_LENS_MID,fit,false,true);
        break;
      }
      default: break;   /* notification count, phone battery, do-not-disturb: no source (stage 6), never placed */
    }
  }
  return h;
}
/* The timer's running text alone (C4: once a second, one label), at t->timer_child. */
static void timer_set(TBTail *t,const TBMainLay *L,const TSLive *lv){
  if(t->timer_child==TB_TIMER_CHILD_NONE||t->dyn==TB_DYN_PARTIAL||!lv->pomodoro||lv->pomodoro_paused)return;
  char s[6];
  tb_timer_text(s,lv->pomodoro_ms);
  TBCur c={t->root,t->timer_child,true,true,t};
  if(L->line[TB_LN_TIMER].w){TBRect r=L->line[TB_LN_TIMER];(void)tb_label(&c,r.x+TB_LINE_TEXT_DX,r.y,TB_TIME_W,TIO_LENS_FULL,s);}
  else if(L->chip_x[TB_CH_TIMER]>=0&&!(main_insel(t)&&chip_left(L->chip_x[TB_CH_TIMER])))   /* board6: hidden in selection */
    (void)tb_label(&c,L->chip_x[TB_CH_TIMER]+TB_ICON_PX+TB_CHIP_ICON_GAP,TB_STATUS_Y,TB_TIME_W,TIO_LENS_HIGH,s);
  if(!c.ok)t->dyn=TB_DYN_PARTIAL;
}

/* ---- the clock ---- */
/* The minute: Main's clock label or a side page's time (t->clock), then every other clock of the root (tb_clock.c). Stage
 * 4c: a clock's own label gets its text (12-hour or not) from tb_clocks_minute; only a side page's time is set here. */
void tb_clock_set(TBTail *t,int64_t now){
  char s[6];
  bool own=t->clock&&tb_clock_owns(t,t->clock);
  if(t->clock&&!own){
    tb_clock_text(s,now);
    native_label_text(t->clock,s);
  }
  tb_clocks_minute(t,now,own?NULL:t->clock);
}

/* ---- Main ---- */
static unsigned units_now(void){void *u=stock_units_get();return u?(unsigned)stock_units_temp(u):0u;}
static void trace_layout(const TBMainLay *L,const char *by){
  MLOG("[TurboBoard] main lay by=%s pos=%u hidden=%u style=%u size=%u box=%dx%d at=%d,%d set=%04x trace=%04x date=%u route=%u",
       by,L->pos,L->hidden?1u:0u,L->pick.style,L->pick.size,L->clock.w,L->clock.h,L->clock.x,L->clock.y,L->live_set,L->trace,
       L->date_at,L->route?1u:0u);
  for(unsigned i=0;i<TB_ML_SLOTS;i++)
    if(L->slot[i].id)MLOG("[TurboBoard] main slot=%u id=%u kind=%u state=%u region=%d,%d,%d,%d tiles=%u",i,L->slot[i].id,
                          L->slot[i].kind,L->slot[i].state,L->slot[i].r.x,L->slot[i].r.y,L->slot[i].r.w,L->slot[i].r.h,L->slot[i].n);
}
/* ---- stage 4 combined (board6, C6): the slot blocks as stage 4b's stops ---- */
/* The stops of a layout grouped in the header's selection mode (C6.2: the grid exceptions never apply; 0 is column), with
 * each stop's target. Its own frame (the stop rectangles), released before anything is drawn. */
static __attribute__((noinline)) void main_groups(const uint8_t *strip,const TBMainLay *L,TBGroups *g,uint8_t *target){
  TBRect rect[TB_ML_STOPS_MAX];
  unsigned n=tb_auto_stops(strip,L,rect,target);
  tb_rect_groups(rect,n,strip?strip[TB_REC_FLAGS]&TB_FLAG_MODE_MASK:0u,g);
}
/* The selection the build draws with (board.c page_ctx's rules for a page drawn from rectangles): the tail's selection,
 * dropped when it no longer exists among these stops (a record change, the route rule hiding the blocks), the last stop
 * dropped with no stop at all; x gets the groups, the mode and Main's selection state (B5). */
static void main_sel(TBTail *t,TBCtx *x,const uint8_t *strip,const TBGroups *g){
  TBSel sel={t->sel_level,t->sel_group,t->sel_item};
  if(!tb_sel_valid(&sel,g)){t->sel_level=t->sel_group=t->sel_item=0;sel.level=sel.group=sel.item=0;}
  if(t->stop&&!g->total)t->stop=0;
  x->grp=g;
  x->sel=sel;
  x->mode=(uint8_t)(strip&&(strip[TB_REC_FLAGS]&TB_FLAG_MODE_MASK)?strip[TB_REC_FLAGS]&TB_FLAG_MODE_MASK:TB_SEL_COLUMN);
  x->msel=t->stop?TB_MSEL_LAST:sel.level!=TB_LV_PAGE?TB_MSEL_ON:TB_MSEL_NONE;
}
static inline __attribute__((always_inline)) void slot_draw(TBCur *c,const TBBlock *b,const TBRect *r,unsigned stop,const TBData *d,const TBCtx *x);
static void slot_mark(TBCur *c,const TBBlock *b,const TBRect *r,unsigned stop,const TBCtx *x);
/* Each drawn slot block (and each tile of a tile row) in tb_auto_stops' order, with its stop index (0xff: not a stop): drawn
 * with its selection state, or (marks) given its selection mark. Direct calls, inlined (slot_mark is not: it runs after the
 * blocks), so the walk and the draw add no frame of their own on the build's deepest chain. */
static inline __attribute__((always_inline)) void slot_walk(TBCur *c,const TBMainLay *L,const TBData *d,const TBCtx *x,bool marks){
  unsigned n=0;
  for(unsigned i=0;i<TB_ML_SLOTS;i++){
    const TBMLSlot *s=&L->slot[i];
    if(s->state!=TB_SLOT_DRAWN)continue;
    if(s->kind==TB_SLOT_TILE_ROW){
      for(unsigned k=0;k<s->n;k++){
        TBBlock b={TB_BLK_SHORTCUT,0,0,1,1,s->arg[k]};
        bool stop=tb_block_app(&b)!=TB_APP_NONE&&n<TB_ML_STOPS_MAX;
        if(marks)slot_mark(c,&b,&s->tile[k],stop?n:0xffu,x);else slot_draw(c,&b,&s->tile[k],stop?n:0xffu,d,x);
        if(stop)n++;
      }
      continue;
    }
    TBBlock b={s->kind,0,0,1,1,s->arg[0]};
    bool stop=tb_block_app(&b)!=TB_APP_NONE&&n<TB_ML_STOPS_MAX;
    if(marks)slot_mark(c,&b,&s->r,stop?n:0xffu,x);else slot_draw(c,&b,&s->r,stop?n:0xffu,d,x);
    if(stop)n++;
  }
}
/* One slot block with its selection state: every block dim while the last stop is selected; a block that is no stop dim
 * while Main is in selection (tb_block_state, as a side page's unselectable blocks). */
static inline __attribute__((always_inline)) void slot_draw(TBCur *c,const TBBlock *b,const TBRect *r,unsigned stop,const TBData *d,const TBCtx *x){
  unsigned st=x->msel==TB_MSEL_LAST?TB_ST_DIM:tb_block_state(&x->sel,x->grp,stop);
  tb_block_draw(c,b,r,d,x,st);
}
/* The marks after the slot blocks (tb_blocks.c marks' rules on rectangles): the caret under the selected stop, else the
 * bar of a selected group of two or more (column mode: over its top stop; row mode: at x 30 beside its first stop). */
static void slot_mark(TBCur *c,const TBBlock *b,const TBRect *r,unsigned stop,const TBCtx *x){
  if(stop==0xffu||!x->grp)return;
  int item=tb_sel_item_pos(&x->sel,x->grp);
  if(item>=0){if(x->grp->block[item]==stop)tb_sel_caret(c,b,r);return;}
  if(!tb_sel_group_mark(&x->sel,x->grp)||x->grp->block[x->grp->start[x->sel.group]]!=stop)return;
  TBRect k=x->mode==TB_SEL_ROW?tb_row_bar(*r):tb_column_bar(*r);
  (void)tb_box(c,k.x,k.y,k.w,k.h,TIO_LENS_FULL,true);
}
/* What the drawn data slot blocks show that changes with time, not with a data copy (C6.3): the next event's pick (and its
 * tomorrow form, by the day), the date block's day, the battery block's level and charging. Folded into t->lines, so a
 * change rebuilds Main (main_check). *any: such a block is drawn. */
static uint32_t slot_sig(const TBMainLay *L,const TBData *d,const TBCtx *x,bool *any){
  uint32_t h=0;
  bool a=false;
  uint32_t day=(uint32_t)(x->today.year*400+x->today.yday);
  for(unsigned i=0;i<TB_ML_SLOTS;i++){
    const TBMLSlot *s=&L->slot[i];
    if(s->state!=TB_SLOT_DRAWN)continue;
    if(s->kind==TB_BLK_EVENT){a=true;h=h*31u+(uint32_t)(tb_event_pick(d,x->now,NULL)+1)*977u+day;}
    else if(s->kind==TB_BLK_DATE){a=true;h=h*31u+day;}
    else if(s->kind==TB_BLK_BATTERY){a=true;h=h*31u+(uint32_t)(x->level+1)*2u+(x->charging?1u:0u);}
  }
  if(any)*any=a;
  return h;
}
/* The lines' signature with the slots' (t->lines on Main). */
static uint32_t main_lines_sig(TBCur *c,const uint8_t *strip,const TBData *d,const TBCtx *x,bool *slots){
  uint32_t ls=tb_main_lines(c,strip,d,x,NULL);
  return ls+slot_sig(x->lay,d,x,slots);
}
/* Main, built in this order: status row (date, battery chip; stage 4 combined: in selection the last stop in place of the
 * date and the left chips), the six row objects (from t->dyn), the other lines and the chips, the clock and its mark, the
 * slot blocks, the selection marks. */
void tb_main_page(TBTail *t,TBCur *c,const uint8_t *strip,const TBData *d,const TBCtx *x0){
  TBCtx x=*x0;
  TSLive lv;
  TBMLIn in;
  TBMainLay L;
  uint16_t items=main_items(strip);
  (void)fm_board_live(stream_tick(),&lv);
  if(t->data&&(items&TB_ITEM_WEATHER)&&t->data->wx_have)t->data->wx_unit=(uint8_t)units_now();   /* C4: at every build */
  relevant(strip,d,&x,&lv,(t->live_set&TB_ML_CHIP_BIT(TB_CH_REC))!=0,&in);
  main_layout(t,strip,&in,true,&L);
  x.lay=&L;
  TBGroups g;
  uint8_t target[TB_ML_STOPS_MAX];
  main_groups(strip,&L,&g,target);
  main_sel(t,&x,strip,&g);
  bool insel=x.msel!=TB_MSEL_NONE;
  t->date=NULL;
  if(insel)tb_last_stop_status(c,&x);   /* board6 (B5's first row, C6.2) */
  if(L.date_at==TB_ML_DATE_UNDER||(L.date_at&&!insel)){
    char fit[TB_TXT+4];
    if(L.date_at==TB_ML_DATE_UNDER){
      int w=date_fit_w(fit,sizeof fit,&x,TB_ML_DATE_UNDER_W);
      t->date=tb_label(c,L.date.x+(TB_ML_DATE_UNDER_W-w)/2,L.date.y,w,TIO_LENS_MID,fit);
    }else{
      (void)date_fit(fit,sizeof fit,&x);
      t->date=tb_label(c,TB_CORE_X0,TB_STATUS_Y,TB_DATE_W,TIO_LENS_MID,fit);
    }
  }
  if(L.chip_x[TB_CH_BATT]>=0&&!(insel&&chip_left(L.chip_x[TB_CH_BATT]))){   /* board6: a left battery chip hides in selection */
    char v[6];
    uint32_t color=tb_batt_low(x.level)?TIO_LENS_HIGH:TIO_LENS_MID;
    tb_batt_text(v,x.level);
    int cx=tb_ml_chip_ext(L.chip_x[TB_CH_BATT],TB_BATT_CHIP_W,chip_ext(v));
    t->batt_icon=tb_icon_label(c,cx,TB_STATUS_Y+TB_CHIP_ICON_DY,TB_ICON_PX,TB_TEXT_H,color,batt_icon(tb_batt_icon(x.level,x.charging)));
    t->batt_text=tb_label(c,cx+TB_ICON_PX+TB_CHIP_ICON_GAP,TB_STATUS_Y,4*TB_COL_PX,color,v);
  }
  t->dyn=(uint8_t)c->k;
  t->lines=main_lines_sig(c,strip,d,&x,NULL);
  t->timer_child=TB_TIMER_CHILD_NONE;
  t->live_sig=main_extra(t,c,strip,d,&x,&lv);
  t->live_set=L.live_set;
  t->clock=tb_clock_main(t,c,strip,&x);   /* stage 3b: the record's style and size (tb_clock.c); 4c: the layout's place */
  slot_walk(c,&L,d,&x,false);
  if(insel)slot_walk(c,&L,d,&x,true);
  trace_layout(&L,"build");
}
/* A running timer that is placed (a line or its chip). */
static bool timer_runs(const TBMainLay *L,const TSLive *lv){
  return lv->pomodoro&&!lv->pomodoro_paused&&(L->line[TB_LN_TIMER].w||L->chip_x[TB_CH_TIMER]>=0);
}
/* The live status, the layout and what changed; shared by the tick and the data update. */
static unsigned main_check(TBTail *t,const uint8_t *strip,const TBData *d,const TBCtx *x0,bool rec,bool new_day,const char *by){
  TBCtx x=*x0;
  TSLive lv;
  TBMLIn in;
  TBMainLay L;
  (void)fm_board_live(stream_tick(),&lv);
  relevant(strip,d,&x,&lv,rec,&in);
  main_layout(t,strip,&in,false,&L);
  x.lay=&L;
  unsigned at;
  bool date_moved=tb_clock_main_date(t,&at)&&at!=L.date_at;   /* the date's place is a build's (never seen with one record) */
  if(new_day&&!date_moved)tb_main_date(t,&x);
  if(objects_of(L.live_set)!=objects_of(t->live_set)||date_moved){
    MLOG("[TurboBoard] main relayout by=%s set=%04x was=%04x",by,L.live_set,t->live_set);
    t->live_set=L.live_set;   /* the build reads the recorder's last reading from it (tb_main_page) */
    return TB_MAIN_REBUILD;
  }
  bool slots=false;
  uint32_t ls=main_lines_sig(NULL,strip,d,&x,&slots),ss=main_extra(t,NULL,strip,d,&x,&lv);
  /* Stage 4 combined: a drawn data slot block is never walked; what it shows changed (slot_sig) rebuilds Main. */
  if(slots&&ls!=t->lines){MLOG("[TurboBoard] main rebuild by=%s slots",by);return TB_MAIN_REBUILD;}
  bool left_chips=false;
  for(unsigned k=0;k<TB_CHIPS;k++)if(k!=TB_CH_BATT&&L.chip_x[k]>=0&&L.chip_x[k]<TB_W/2)left_chips=true;
  if(L.live_set!=t->live_set||ls!=t->lines||ss!=t->live_sig||(new_day&&left_chips)){
    if(t->dyn==TB_DYN_PARTIAL)return TB_MAIN_REBUILD;   /* never walk a partial page by index */
    TBCur c={t->root,t->dyn,true,true,t};
    t->lines=main_lines_sig(&c,strip,d,&x,NULL);
    t->live_sig=main_extra(t,&c,strip,d,&x,&lv);
    t->live_set=L.live_set;
    if(!c.ok||TB_INJ(11)){t->dyn=TB_DYN_PARTIAL;tb_fail_event(164u,3u);}
  }
  /* A partial page is never walked, so its running timer would stand still (fix round, N2): rebuild it. */
  if(t->dyn==TB_DYN_PARTIAL&&timer_runs(&L,&lv))return TB_MAIN_REBUILD;
  timer_set(t,&L,&lv);
  return TB_MAIN_KEEP;
}
/* The tick (board.c), every TB_TICK_MS on Main: the recorder (only while its item is on, and at most once a second: C4; with
 * the 250 ms tick of TB_SCREEN_OFF_FAST the other ticks of the second use the last reading, the tail's live_set, as a build
 * does), the live status, the layout. */
unsigned tb_main_tick(TBTail *t,const uint8_t *strip,const TBData *d,const TBCtx *x,bool minute,bool new_day){
  bool rec=false;
  (void)minute;
  if(main_items(strip)&TB_ITEM_REC){
    uint8_t s=(uint8_t)x->now;
    /* TMG23 (risk R6): no allocation (recorder_state above), and still not while the screen is off (the chip is not seen
     * then; the last reading stands, and the first tick after the wake reads it again). */
    if(s!=t->rec_s&&t->screen){t->rec_s=s;rec=tb_rec_shows(recorder_state());}
    else rec=(t->live_set&TB_ML_CHIP_BIT(TB_CH_REC))!=0;
  }
  return main_check(t,strip,d,x,rec,new_day,"tick");
}
/* A data update on Main (board.c update_data, the apply hook): t->data is the new copy. A slot block that shows data (a
 * list) is never walked: Main is rebuilt. The unit is read with the weather copy (board.c load_into). */
/* A drawn slot block that shows data (a list): its own frame, released before main_check runs. Laid out with the live status
 * as it is now (fix round, N3: a list the route rule hides is not drawn, so a data push does not rebuild for it). */
static __attribute__((noinline)) bool data_slot_drawn(TBTail *t,const uint8_t *strip,const TBData *d,const TBCtx *x){
  for(unsigned i=0;strip&&i<TB_ML_SLOTS;i++){
    const uint8_t *s=strip+TB_REC_MAIN_SLOTS+TB_REC_SLOT_BYTES*i;
    /* board6 (C6.3): stage 4b's data blocks too (the next event, the top to-do, the weather) */
    if(s[0]&&(s[1]==TB_BLK_TODO_LIST||s[1]==TB_BLK_SCHED_LIST||s[1]==TB_BLK_EVENT||s[1]==TB_BLK_TODO1||s[1]==TB_BLK_WEATHER)){
      TBMLIn in;
      TSLive lv;
      TBMainLay L;
      (void)fm_board_live(stream_tick(),&lv);
      relevant(strip,d,x,&lv,(t->live_set&TB_ML_CHIP_BIT(TB_CH_REC))!=0,&in);
      main_layout(t,strip,&in,false,&L);
      if(L.slot[i].state==TB_SLOT_DRAWN){MLOG("[TurboBoard] main rebuild by=data slot=%u",i);return true;}
    }
  }
  return false;
}
unsigned tb_main_data(TBTail *t,const uint8_t *strip,const TBData *d,const TBCtx *x){
  if(data_slot_drawn(t,strip,d,x))return TB_MAIN_REBUILD;
  return main_check(t,strip,d,x,(t->live_set&TB_ML_CHIP_BIT(TB_CH_REC))!=0,false,"data");
}
/* Stage 4 combined (C6.1, C6.2): Main's stops for stage 4b's key code (board.c board_key): laid out as the tick lays Main
 * out (the live status now, the clock box drawn on this root), grouped in the header's mode; target[i] is stop i's target.
 * Returns the number of stops: 0 = C6.1's "no selectable block" (the click goes to the second layer or the app list). Its
 * own frame, so the key path does not carry a layout. */
__attribute__((noinline)) unsigned tb_main_stops(TBTail *t,const uint8_t *strip,const TBData *d,const TBCtx *x,TBGroups *g,uint8_t *target){
  TSLive lv;
  TBMLIn in;
  TBMainLay L;
  (void)fm_board_live(stream_tick(),&lv);
  relevant(strip,d,x,&lv,(t->live_set&TB_ML_CHIP_BIT(TB_CH_REC))!=0,&in);
  main_layout(t,strip,&in,false,&L);
  main_groups(strip,&L,g,target);
  return g->total;
}
