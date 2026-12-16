/* Board system, stage 1. Private spec: dirty/emu/dashboard-redesign-1/
 * BUILD-STAGE1.md revision 3 (its section numbers are quoted below); the reference is src/board-emu-v1 (BOARD2).
 *
 * Kept from v1, unchanged in kind: the five patch sites and their hooks, the pre-filled and armed tail behind the stock
 * BoardView, the root-delete callback that owns the timer, the cover step (every stock child of the BoardView root hidden,
 * our one 540x220 child shown, so the stock board keeps running underneath), the build guard (TIO_BOARD) and, in an emuOnly tree, the notice string,
 * and the readers of the stock DashboardManager snapshot. Replaced: v1's three fixed pages and its 100 ms tick.
 *
 * Stage 1 drew a strip of three pages from the compiled-in version 2 record (tb_strip.h): Left 1 (2x4 tools), Main (the
 * automatic page: date, battery chip, top to-do, next event, the 6x pixel clock) and Right 1 (1x2 to-do and schedule lists);
 * stage 2's strip has six (Left 2 to Right 3). The wheel steps the pages, one step per page, no wrap, 200 ms lock after a
 * step (section 7). The tick runs once a second and redraws only what changed: the clock or time label once a minute,
 * the battery chip on a change of level or charging, the date on a change of day (section 4). Data (section 8) is read from
 * the stock snapshot only in applyDashboardUpdate and at a build, into a heap copy (TBData) that the root owns; the tick
 * never walks the snapshot. The date and the event times come from stock gmtime_r on full 64-bit values; the language from
 * stock's I18nManager (TLG_EN or TLG_ZH for tio_text); the charging state from stock's battery monitor getter. Wake lands on
 * Main (section 7): the tick watches focus_screen_on().
 *
 * Stage 2 (BUILD-STAGE2.md): six compiled-in pages; the 1 s hold (0x3b) is taken at the board key hook, the click (0x3a) at
 * the retargeted stock setState call in the view manager's key handler (m8_hook_vm_set_state; state 0, a hold in the app
 * list, always passes through untouched). On a side page a click selects by column, row or item (tb_select.h) and opens the
 * selected tile: a stock list entry by name (then a 250 ms probe watches for the app; "Did not open" after 1.5 s), a TurboIO
 * page through its own open function (nav_service.c tn_board_open; a page that opened is closed back to the board by a hold,
 * tb_page_hold), or the stock app list. A selection change rebuilds the page from the root's data copy, never the snapshot.
 * The release event (0x49) is only logged. Trace lines: TB_TRACE.
 *
 * Stage 3a (BUILD-STAGE3.md Part A): one wheel step past the last page of a side whose beyond action is not "none" shows
 * that side's edge stop (tail edge; the page stays on its last page): brightness down or up (one level per further step
 * after the 500 ms settle lock, through tb_brightness_step: stock's getter and setter, never during an OTA), an open
 * (a further step or a click fires) or a click-only open (Recorder, Live captions). The probe timer runs while the stop
 * shows and returns to the page 3 s after its last key. Quick-action tiles (Dimmer, Brighter) step the level from a
 * click. The rulings R1 to R4 are switches (tb_switches.h); R3: only the board's own launch (tail opened) returns the
 * board to the page level. The test strip (TB_TEST_STRIP) adds the Missing and Late tiles.
 *
 * Stage 3b (BUILD-STAGE3.md Part B): the clock in seven styles at four sizes, on Main (the record's style and size) and as a
 * block on side pages (tb_clock.c, tb_clock.h); the clock test strips behind TB_TEST_CLOCKS (tb_switches.h, tb_strip.h).
 *
 * Stage 4b (BUILD-STAGE4.md Part B): the second layer (tail layer 1, page 1..n_layer2) with its own pager and edge stop; the
 * click on Main (its selectable blocks, else the second layer, else the stock app list); the hand-made Main (Main mode 1,
 * drawn and selected as a side page, with the last stop: tail stop); the hold setting with the last-app memory (tail hold,
 * remote_native.c tio_board_last_app); the schedule's own list (tail list, its title copy in TBData list); the dial (beyond
 * kind 5) as a brightness stop; and the side-page blocks date, battery, next event, top to-do, weather and count.
 *
 * Stage 4c (BUILD-STAGE4.md Part C): the automatic Main from the record and the live items (tb_main.c, tb_mainlay.h,
 * tb_live.h). Here: the weather copy and the unit with every data copy (load_into), the tick's Main work (tb_main_tick:
 * the live status, the recorder, the layout, the walk, the timer), the data update on Main (tb_main_data), and the 8 tail
 * bytes (board.h). A click on Main while a launch is watched is consumed (4a, kept for the automatic Main with slot
 * blocks).
 *
 * Stage 4 combined (board6: 4b with 4c replayed on it, C6): the automatic Main's drawn slot blocks are stage 4b's stops
 * (tb_main_stops: tb_auto_stops grouped by tb_rect_groups in the header's mode), so B5's click rule 1 holds for it (in 4c
 * alone the click opened the app list), with the last stop in its status row (tb_main.c); 4b's slot block kinds draw in
 * Main's slots and 4b's weather block reads 4c's weather copy (tb_blocks.c).
 *
 * Module files: this one (hooks, tail, tick, keys, page build and teardown, stock data, opening), tb_blocks.c (the pager, a
 * side page's status row, blocks and selection marks), tb_main.c (the automatic Main), tb_clock.c (the clocks),
 * tb_layout.h / tb_text.h / tb_strip.h / tb_select.h / tb_clock.h (pure, host-tested). */
#include "board.h"
#include "tb_icons.h"
#include "tb_live.h"
#include "tb_guard.h"
#include "../common-v1/tio_ui.h"
#include "../common-v1/knob_detent.h"
#include "../common-v1/tio_text.h"
#include "../global-remote-v1/lang_flag.h"
#include "../font-v1/font_test.h"
#if !TIO_BOARD
#error "board-emu-v2 is the board system: firmware_profile.h TIO_BOARD 1 compiles it"
#endif
#if TIO_EMU_ONLY && !defined(TIO_RELEASE_LABEL)
#error "build.py defines TIO_RELEASE_LABEL (the EMU-ONLY-<NAME> label of RELEASE) for an emuOnly tree"
#endif
#ifndef BOARD_PTR /* the host test maps 32-bit guest words into an arena */
#define BOARD_PTR(x) ((const uint8_t *)(uintptr_t)(x))
#endif
#if TIO_EMU_ONLY
/* The build identity in the image itself: an emuOnly module carries this text, so the AP says what it is. A device tree
 * has no notice: its label is the release's, in the build identity. */
__attribute__((used)) static const char tb_notice[]="TurboIO " TIO_RELEASE_LABEL " board system stages 2, 3a, 3b, 4a, 4b and 4c: EMULATOR ONLY - NOT FOR DEVICE";
#endif

extern void *port_stock_new(size_t);
extern void stock_board_ctor(void *,uint32_t,uint32_t,uint32_t,uint32_t);   /* link.ld: the stock BoardView constructor */
extern void stock_board_show(void *);                                       /* link.ld: the stock BoardView::show entry (TMG23: its caller's BL is retargeted) */
extern bool stock_board_event(void *,void *);
extern void *stock_board_apply(void *,void *,uint32_t,uint32_t,uint32_t);
extern void *tio_lv_obj_create_ex(void *,uint32_t),*native_label_create(void *),*menu_font(int,int);
extern void tio_lv_obj_delete(void *),tio_lv_obj_remove_flag(void *,uint32_t),tio_lv_obj_add_flag(void *,uint32_t);
extern void tio_lv_obj_set_size(void *,int,int),native_align(void *,int,int,int),native_label_text(void *,const char *);
extern void menu_text_font(void *,void *,uint32_t),native_text_color(void *,uint32_t,uint32_t);
extern void dc_text_mode(void *,int),dc_remove_style(void *);
extern void tio_lv_obj_set_style_bg_color(void *,uint32_t,uint32_t),tio_lv_obj_set_style_bg_opa(void *,uint8_t,uint32_t);
extern void tio_lv_obj_set_style_radius(void *,int,uint32_t);
extern bool native_has_flag(void *,uint32_t);
extern unsigned native_event_code(void *),native_event_key(void *);
extern void *stream_timer_create(void (*)(void *),uint32_t,void *);
extern void stream_timer_delete(void *);
extern void *stream_add_event(void *,void (*)(void *),uint32_t,void *),*stream_event_user(void *);
extern void *stream_memalign(size_t,size_t);
extern void tio_lv_free(void *);                                            /* link.ld (board3): LVGL's free, for tft_clock_font_new's font */
extern void stream_free(void *);
extern uint32_t stream_tick(void);
extern void *nav_monitors(void),*fm_system(void *),*fm_battery_monitor(void *);
extern int64_t fm_local_time(void *);
extern int fm_battery_level(void *);
extern bool fm_battery_charging(void *);                                    /* link.ld (board3): BatteryMonitor isCharging, byte +0xd */
extern bool focus_screen_on(void);                                          /* link.ld: 1 unless stock's screen-off flag is set */
extern void *gmtime_r(const int64_t *,void *);                              /* link.ld (board3): stock gmtime_r, 64-bit time_t */
extern void *i18n_manager(void);                                            /* link.ld (board3): I18nManager singleton (made on first call) */
extern const char *i18n_current_code(void *);                               /* link.ld (board3): its current code ("zh-CN", ...), or NULL */
extern bool i18n_is_chinese(const char *);                                  /* link.ld (board3): true for zh-CN, zh-HK, zh-TW */
extern void *dashboard_manager(void);                                       /* link.ld: DashboardManager singleton getter */
extern int dashboard_snapshot(void *,void *);                               /* link.ld: getSnapshot(manager, buffer) */
extern void native_log(unsigned,unsigned,unsigned,unsigned,const char *,...);
extern int td_gettid(void);                                                 /* link.ld: the calling thread's id (stage 4a, A11.3) */
/* stage 2 */
extern void nav_set_state(void *,unsigned);                                 /* link.ld: the stock view manager setState */
extern const char *nav_top_app(void);                                       /* link.ld: the package name of the top app */
extern void native_report_activity(void);                                   /* link.ld: stock's activity report (the list click makes it) */
extern int stock_app_open(const char *);                                    /* link.ld (board4): stock open-by-name of the app list */
/* stage 3a (BUILD-STAGE3.md A9) */
extern void stock_brightness_set(int,int);                                  /* link.ld (board5a): (level, trigger); the wrapper sets manual = 1 */
extern int stock_brightness_get(void);                                      /* link.ld (board5a): the backlight level (1..17 inferred) */
extern volatile uint8_t stock_pref_force_sync;                              /* link.ld (board5a): RAM byte, nonzero while an OTA runs */
#if TB_BRIGHT_AUTO_HINT
extern bool stock_auto_brightness(void);                                    /* link.ld (board5a): DisplayMonitor auto-brightness getter */
#endif
#if TB_KEYS_IN_VM_CHAIN||TB_CLICK_IN_VM_CHAIN
extern void nav_stop_event(void *);
extern bool native_wake_overlay(void);
extern void *volatile tio_focus_manager;
#endif
_Static_assert(TB_STOCK_SNAPSHOT_BYTES%4u==0u,"the snapshot buffer is whole words");
_Static_assert(TIO_LENS_MID==0x007700u&&TIO_LENS_HIGH==0x00b000u&&TIO_LENS_FULL==0x00ff00u&&TIO_LENS_TRACK==0x003800u,
               "the lens levels of section 4");

/* The failure events 161 to 166, logged in every build: each (event, result) pair at most once per boot (the latch is a
 * mask in the guard's per-boot block, tio_board_log_first in tb_guard.c; the module has no RAM of its own). So a failure
 * that recurs on every tick (a partial page rebuilt each second while the heap is out) or on every data push logs one
 * line, never a storm, with or without the remote controller. Before the guard's decision (no block) only event 161
 * result 1, the constructor's fill check, can happen, and it is logged: that path runs once per stock BoardView
 * construction. */
static unsigned tb_fail_bit(unsigned e,unsigned r){
  static const uint8_t first[6]={0,1,6,8,11,12},results[6]={1,5,2,3,1,1};   /* bit of (e, 1) and the results of each event */
  if(e<161u||e>166u||r<1u||r>results[e-161u])return 15u;
  return first[e-161u]+r-1u;
}
void tb_fail_event(unsigned e,unsigned r){
  if(tio_board_log_first(tb_fail_bit(e,r)))native_log(1,0,0,0,"[TurboBoard] event=%u result=%u",e,r);
}
#define trace(e,r) tb_fail_event(e,r)
/* Stage 2 trace lines: one native_log call each, only with TB_TRACE. */
#if TB_TRACE
#define TLOG(...) native_log(1,0,0,0,__VA_ARGS__)
#else
#define TLOG(...) do{if(0)native_log(1,0,0,0,__VA_ARGS__);}while(0)   /* compiled out: no call, no string, no argument evaluated */
#endif
static void *ptr(void *p,unsigned off){return p?*(void **)((uint8_t *)p+off):NULL;}
static uint32_t word(void *p,unsigned off){return p?*(volatile uint32_t *)((uint8_t *)p+off):0u;}
static uint32_t stamp(void){uint32_t n=stream_tick();return n?n:1u;}   /* a nonzero stream_tick(): 0 means "none" in the tail */
static void *stock_root(void *bv){return ptr(bv,TB_STOCK_BOARD_ROOT);}
/* The stock board has a live root: not being destroyed, root not deleted (both set TB_STOCK_BOARD_DEAD), root present. */
static bool alive(void *bv){return bv&&!*(volatile uint8_t *)((uint8_t *)bv+TB_STOCK_BOARD_DEAD)&&stock_root(bv);}

/* ---- the tail (v1) ---- */
static TBTail *tail_at(void *bv){return (TBTail *)((uint8_t *)bv+TB_TAIL_OFFSET);}
static uint32_t tail_key(void *bv){return TB_TAIL_MAGIC^(uint32_t)(uintptr_t)bv;}
/* The armed tail, or NULL: for a NULL board, before the constructor's check armed it, and after a failed check. */
static TBTail *tb_tail(void *bv){if(!bv)return NULL;TBTail *t=tail_at(bv);return t->canary==tail_key(bv)?t:NULL;}
static void tail_fill(void *bv){
  for(uint32_t off=TB_STOCK_BOARD_BYTES;off+4u<=TB_TAIL_END;off+=4u)*(volatile uint32_t *)((uint8_t *)bv+off)=TB_TAIL_FILL;
}
static bool tail_fill_intact(void *bv){
  for(uint32_t off=TB_STOCK_BOARD_BYTES;off+4u<=TB_TAIL_END;off+=4u)if(*(volatile uint32_t *)((uint8_t *)bv+off)!=TB_TAIL_FILL)return false;
  return true;
}
static void tail_arm(void *bv){
  TBTail *t=tail_at(bv);
  for(unsigned i=0;i<sizeof *t;i++)((volatile uint8_t *)t)[i]=0;
  t->level=-1;
  t->screen=1;
  t->timer_child=TB_TIMER_CHILD_NONE;   /* stage 4c */
  t->canary=tail_key(bv);
}

/* ---- drawing primitives (shared with tb_blocks.c and tb_main.c through board.h) ---- */
static void place(void *o,int x,int y,int w,int h){tio_lv_obj_set_size(o,w,h);native_align(o,1,x,y);}
void tb_place_label(void *o,int x,int y,int w){if(o)place(o,x,y,w,TB_TEXT_H);}
/* Root's child i, or NULL (LVGL 9 child list: stock_layout.h TIO_STOCK_OBJ_SPEC_ATTR and the two TIO_STOCK_SPEC_* fields). */
static void *child_at(void *root,uint32_t i){
  uint8_t *sa=ptr(root,TIO_STOCK_OBJ_SPEC_ATTR);
  if(!sa||i>=*(volatile uint16_t *)(sa+TIO_STOCK_SPEC_CHILD_CNT))return NULL;
  void **kids=ptr(sa,TIO_STOCK_SPEC_CHILDREN);
  return kids?kids[i]:NULL;
}
void *tb_child_at(void *root,uint32_t i){return child_at(root,i);}   /* TMG23: tb_clock.c moves the icon labels off their font */
static void *box_new(void *parent,int x,int y,int w,int h,uint32_t color){
  void *o=tio_lv_obj_create_ex(parent,0);
  if(!o)return NULL;
  dc_remove_style(o);
  tio_lv_obj_remove_flag(o,2|16);
  place(o,x,y,w,h);
  tio_lv_obj_set_style_bg_color(o,color,0);
  tio_lv_obj_set_style_bg_opa(o,255,0);
  tio_lv_obj_set_style_radius(o,0,0);
  return o;
}
static void shown(void *o,bool on){
  if(!o)return;
  bool hidden=native_has_flag(o,TIO_STOCK_OBJ_FLAG_HIDDEN);
  if(on&&hidden)tio_lv_obj_remove_flag(o,TIO_STOCK_OBJ_FLAG_HIDDEN);
  else if(!on&&!hidden)tio_lv_obj_add_flag(o,TIO_STOCK_OBJ_FLAG_HIDDEN);
}
/* A label in the 24 px pixel table (menu_font(24,0): the TMG22 lat24/cjk24 tables ahead of stock Roboto), left-aligned at
 * (x, y), w wide, 28 high, clipped (never scrolled). Every position is computed here, so no LVGL alignment is involved. */
void *tb_label(TBCur *c,int x,int y,int w,uint32_t color,const char *s){
  void *o;
  if(c->update){
    o=child_at(c->root,c->k++);
    if(!o){c->ok=false;return NULL;}
    native_label_text(o,s);
    native_text_color(o,color,0);
    place(o,x,y,w,TB_TEXT_H);
    return o;
  }
  void *f=menu_font(TB_TEXT_SIZE,0);
  o=f?native_label_create(c->root):NULL;
  if(!o){c->ok=false;return NULL;}
  c->k++;
  dc_remove_style(o);
  menu_text_font(o,f,0);
  native_text_color(o,color,0);
  dc_text_mode(o,4); /* clip, never scroll */
  native_label_text(o,s);
  place(o,x,y,w,TB_TEXT_H);
  return o;
}
/* Stage 3a: a label h px high in font f (NULL: the 24 px pixel table), for the marks and the edge stop's 48 px icon (a
 * 16x32 arrow head or a 48x48 icon does not fit the 28 px text box). Build mode only. */
void *tb_label_in(TBCur *c,int x,int y,int w,int h,uint32_t color,const char *s,void *f){
  void *o;
  if(c->update){o=child_at(c->root,c->k++);if(!o){c->ok=false;return NULL;}native_label_text(o,s);native_text_color(o,color,0);place(o,x,y,w,h);return o;}
  if(!f)f=menu_font(TB_TEXT_SIZE,0);
  o=f?native_label_create(c->root):NULL;
  if(!o){c->ok=false;return NULL;}
  c->k++;
  dc_remove_style(o);
  menu_text_font(o,f,0);
  native_text_color(o,color,0);
  dc_text_mode(o,4);
  native_label_text(o,s);
  place(o,x,y,w,h);
  return o;
}
/* Stage 3a: a filled box with rounded corners (the edge stop's brightness bar). */
void *tb_bar(TBCur *c,int x,int y,int w,int h,int radius,uint32_t color){
  void *o=tb_box(c,x,y,w,h,color,true);
  if(o&&!c->update)tio_lv_obj_set_style_radius(o,radius,0);
  return o;
}
void *tb_text_fit(TBCur *c,int x,int y,int w,uint32_t color,const char *s){
  char buf[TB_TXT+TB_DAY_MARK_MAX+4];      /* TMG24: room for a day marker before a stored title (tb_day_title) */
  (void)tb_fit(s,w,buf,sizeof buf);
  return tb_label(c,x,y,w,color,buf);
}
void *tb_box(TBCur *c,int x,int y,int w,int h,uint32_t color,bool on){
  void *o;
  if(c->update){
    o=child_at(c->root,c->k++);
    if(!o){c->ok=false;return NULL;}
    place(o,x,y,w,h);
    tio_lv_obj_set_style_bg_color(o,color,0);
  }else{
    o=box_new(c->root,x,y,w,h,color);
    if(!o){c->ok=false;return NULL;}
    c->k++;
  }
  shown(o,on);
  return o;
}

/* ---- stock data (section 8) ---- */
const char *tb_str(unsigned key,unsigned lang){return tio_text(key,lang==TLG_ZH?TLG_ZH:TLG_EN);}
/* Stock gmtime_r on the full 64-bit value (never reduced modulo a day first). A failed call reads as 1970-01-01. */
void tb_gmtime(int64_t t,TBTm *out){
  TBStockTm s;
  for(unsigned i=0;i<sizeof s;i++)((volatile uint8_t *)&s)[i]=0;
  if(!gmtime_r(&t,&s)){s.mday=1;s.year=70;s.wday=4;}
  out->sec=s.sec;out->min=s.min;out->hour=s.hour;out->mday=s.mday;out->mon=s.mon;out->year=s.year;out->wday=s.wday;out->yday=s.yday;
}
/* The glasses' language (decision D11a): stock I18nManager's current code; Chinese for zh-CN, zh-HK, zh-TW, else (NULL too)
 * English. Never tio_lang(), which is TurboIO's own setting. */
static uint8_t board_lang(void){
  void *m=i18n_manager();
  const char *code=m?i18n_current_code(m):NULL;
  return code&&i18n_is_chinese(code)?TLG_ZH:TLG_EN;
}
static int64_t local_now(void){
  void *m=nav_monitors(),*s=m?fm_system(m):NULL;
  return s?fm_local_time(s):0;
}
static int battery_level(void){
  void *m=nav_monitors(),*b=m?fm_battery_monitor(m):NULL;
  return b?fm_battery_level(b):-1;
}
static bool battery_charging(void){
  void *m=nav_monitors(),*b=m?fm_battery_monitor(m):NULL;
  return b&&fm_battery_charging(b);
}
/* Stage 3a: stock's OTA byte (A6, "OTA rule"): nonzero while an OTA forces synchronous preference saves. */
static bool ota_running(void){return stock_pref_force_sync!=0;}
static const uint8_t *strip_get(void);
static void context(TBTail *t,TBCtx *x){
  const uint8_t *strip=strip_get();
  /* stage 4b: the layer, Main's selection (set by the page's own context, page_ctx) and the last stop's name (B5) */
  x->layer=t->layer;
  x->msel=TB_MSEL_NONE;
  x->more=tb_strip_has_l2(strip);
  x->edge=t->edge;
  x->bright=t->edge_level;
  x->ota=ota_running();
  x->autob=false;
  x->tail=t;
  x->main_style=strip?strip[TB_REC_MAIN_CLOCK]:TB_STYLE_PIXEL;
  x->rec=strip;   /* stage 4c */
  x->lay=NULL;
  x->grp=NULL;
  x->sel.level=x->sel.group=x->sel.item=0;
  x->mode=TB_SEL_COLUMN;
  x->msg=t->msg_ms!=0;
  x->lang=t->lang;
  x->now=local_now();
  tb_gmtime(x->now,&x->today);
  x->level=battery_level();
  x->charging=battery_charging();
}

/* ---- read-only views of stock data (pure functions, host-tested in tests/board_v2_test.c) ---- */
/* libc++ std::string, 12 bytes: byte 0 bit 0 set = long form (size and data pointer words, board.h TB_STD_STRING_LONG_*),
 * else size = byte0 >> 1 and the bytes follow at TB_STD_STRING_SHORT_DATA. */
void board_copy_string(const uint8_t *s,char *out,size_t cap){
  size_t n=0,i;
  const char *d=NULL;
  if(s){
    if(s[0]&1u){n=*(const uint32_t *)(s+TB_STD_STRING_LONG_SIZE);d=(const char *)BOARD_PTR(*(const uint32_t *)(s+TB_STD_STRING_LONG_DATA));}
    else{n=s[0]>>1;d=(const char *)s+TB_STD_STRING_SHORT_DATA;}
  }
  bool cut=false;
  if(!d||cap==0)n=0;
  if(cap&&n>cap-1){cut=cap>=sizeof TB_ELLIPSIS;n=cut?cap-sizeof TB_ELLIPSIS:cap-1;}
  while(n&&((uint8_t)d[n]&0xC0u)==0x80u)n--; /* never cut inside a UTF-8 sequence */
  for(i=0;i<n;i++)out[i]=(uint8_t)d[i]<0x20u?' ':d[i];
  /* A title cut here is marked: it ends with the ellipsis, so tb_fit never shows a cut title as whole. */
  if(cut)for(i=0;i<sizeof TB_ELLIPSIS;i++)out[n+i]=TB_ELLIPSIS[i];
  else if(cap)out[n]=0;
}
/* A stock vector is {begin, end, cap}; elements are `stride` bytes. */
uint32_t board_vec_count(const uint8_t *v,uint32_t stride){
  uint32_t b,e,n;
  if(!v||!stride)return 0;
  b=*(const uint32_t *)v;
  e=*(const uint32_t *)(v+TB_STD_VECTOR_END);
  if(!b||e<b)return 0;
  n=(e-b)/stride;
  return n>64u?64u:n;
}
void board_read_rows(const uint8_t *v,uint32_t stride,uint32_t count,char rows[][TB_TXT]){
  uint32_t b=v?*(const uint32_t *)v:0;
  for(uint32_t i=0;i<TB_ROWS;i++){
    rows[i][0]=0;
    if(i<count&&b)board_copy_string(BOARD_PTR(b+i*stride)+TB_STOCK_ROW_TITLE,rows[i],TB_TXT);
  }
}
/* The times of the first `max` schedule elements: start, end, offset and the tomorrow byte (board.h TB_STOCK_SCHED_*). */
void board_read_times(const uint8_t *v,uint32_t count,TBEventTime *t,uint32_t max){
  uint32_t b=v?*(const uint32_t *)v:0;
  for(uint32_t i=0;i<max;i++){
    TBEventTime *o=&t[i];
    o->start=o->end=0;o->offset=0;o->tomorrow=0;
    if(i>=count||!b)continue;
    const uint8_t *e=BOARD_PTR(b+i*TB_STOCK_SCHEDULE_STRIDE);
    o->start=*(const uint32_t *)(e+TB_STOCK_SCHED_START);
    o->end=*(const uint32_t *)(e+TB_STOCK_SCHED_END);
    o->offset=*(const int32_t *)(e+TB_STOCK_SCHED_OFFSET);
    o->tomorrow=*(e+TB_STOCK_SCHED_TOMORROW)?1:0;
  }
}
/* The title of schedule element i (the caller keeps i below the vector's count). */
void board_read_title(const uint8_t *v,uint32_t i,char *out){
  uint32_t b=v?*(const uint32_t *)v:0;
  out[0]=0;
  if(b)board_copy_string(BOARD_PTR(b+i*TB_STOCK_SCHEDULE_STRIDE)+TB_STOCK_ROW_TITLE,out,TB_TXT);
}
/* Which titles to copy: the list's first three, then up to eight candidates for Main's next event, earliest local start
 * first among the elements whose local end is after now. title_of[i] gets the slot, or TB_NO_TITLE; *slots the count. */
void board_pick_titles(const TBEventTime *t,uint32_t n,int64_t now,uint8_t *title_of,uint32_t *slots){
  uint32_t k=0;
  for(uint32_t i=0;i<TB_SCHED_MAX;i++)title_of[i]=TB_NO_TITLE;
  if(n>TB_SCHED_MAX)n=TB_SCHED_MAX;
  for(uint32_t i=0;i<n&&i<TB_ROWS;i++)title_of[i]=(uint8_t)k++;
  for(uint32_t c=0;c<TB_EV_CANDIDATES;c++){
    int best=-1;
    int64_t best_start=0;
    for(uint32_t i=0;i<n;i++){
      int64_t s=tb_local(t[i].start,t[i].offset);
      if(title_of[i]!=TB_NO_TITLE||tb_local(t[i].end,t[i].offset)<=now)continue;
      if(best<0||s<best_start){best=(int)i;best_start=s;}
    }
    if(best<0)break;
    title_of[best]=(uint8_t)k++;
  }
  *slots=k;
}
static uint32_t sig_text(uint32_t h,const char *s){while(*s)h=h*33u+(uint8_t)*s++;return h*33u;}
uint32_t board_data_sig(const TBData *d){
  uint32_t h=d->todoN*31u+d->schedN*17u+7u;
  /* Stage 4c: the weather copy and the unit are data too (a weather push alone updates Main). */
  h=h*37u+(uint32_t)d->wx_temp;h=h*37u+(uint32_t)d->wx_icon;h=h*37u+d->wx_gen;h=h*37u+d->wx_have;h=h*37u+d->wx_unit;
  h=sig_text(h,d->wx_place);
  for(uint32_t r=0;r<TB_ROWS;r++)h=sig_text(h,d->todo[r]);
  for(uint32_t r=0;r<d->schedN&&r<TB_SCHED_MAX;r++){
    const TBEventTime *e=&d->times[r];
    h=sig_text(h,tb_event_title(d,r));
    h=h*37u+e->start;h=h*37u+e->end;h=h*37u+(uint32_t)e->offset;h=h*37u+e->tomorrow;
  }
  /* REVIEW-1 S2: while the schedule list shows, every title it holds counts (an event whose title the data copy does not
   * keep, say an ended one past row 3, is renamed only in the list). The build hashes the shown data, which carries the
   * list, so the apply hook compares like with like; a closed list's next build hashes without it. */
  if(d->list)for(uint32_t r=0;r<d->schedN&&r<TB_SCHED_MAX;r++)h=sig_text(h*41u,d->list->title[r]);
  return h;
}
/* DashboardManager::getSnapshot fills TB_STOCK_SNAPSHOT_BYTES of plain words: pointers into the live service and copied
 * bytes, no owned objects. Words 8 and 9 point at the todo and the schedule vector, which are live: they are walked only
 * here, from applyDashboardUpdate and from a build (show, a page step), all on the LVGL thread. The tick never walks them
 * itself; it may start a build that does, on the same LVGL thread, only when Main's next event has no copied title (at most
 * once per eight titled events ended). */
static void data_clear(TBData *d){for(size_t i=0;i<sizeof *d;i++)((volatile uint8_t *)d)[i]=0;}
/* Stage 4c (C4): the weather copy from snapshot word 4 (a pointer into the live service, read here only: the apply hook and a
 * build) and the generation word; at most 24 bytes of the place are read. */
void board_read_weather(const uint32_t *snap,TBData *d){
  d->wx_temp=d->wx_icon=0;d->wx_place[0]=0;d->wx_have=0;
  d->wx_gen=snap[TB_STOCK_SNAPSHOT_WX_GEN];
  if(!snap[TB_STOCK_SNAPSHOT_WEATHER])return;
  const uint8_t *w=BOARD_PTR(snap[TB_STOCK_SNAPSHOT_WEATHER]),*s=w+TB_STOCK_WX_PLACE;
  size_t n;
  const char *src;
  if(s[0]&1u){n=*(const uint32_t *)(s+TB_STD_STRING_LONG_SIZE);src=(const char *)BOARD_PTR(*(const uint32_t *)(s+TB_STD_STRING_LONG_DATA));}
  else{n=s[0]>>1;src=(const char *)s+TB_STD_STRING_SHORT_DATA;}
  if(!src)n=0;
  tb_wx_place(d->wx_place,src,n);
  d->wx_temp=*(const int32_t *)(w+TB_STOCK_WX_TEMP);
  d->wx_icon=*(const int32_t *)(w+TB_STOCK_WX_ICON);
  d->wx_have=tb_wx_have(d->wx_place,d->wx_icon)?1u:0u;
}
extern void *stock_units_get(void);
extern int stock_units_temp(void *);
static void load_into(TBData *d){
  uint32_t snap[TB_STOCK_SNAPSHOT_BYTES/4u];
  void *mgr=dashboard_manager();
  data_clear(d);
  if(!mgr)return;
  for(uint32_t i=0;i<TB_STOCK_SNAPSHOT_BYTES/4u;i++)snap[i]=0;
  if(!dashboard_snapshot(mgr,snap))return;
  d->todoN=board_vec_count(BOARD_PTR(snap[TB_STOCK_SNAPSHOT_TODO]),TB_STOCK_TODO_STRIDE);
  d->schedN=board_vec_count(BOARD_PTR(snap[TB_STOCK_SNAPSHOT_SCHEDULE]),TB_STOCK_SCHEDULE_STRIDE);
  board_read_rows(BOARD_PTR(snap[TB_STOCK_SNAPSHOT_TODO]),TB_STOCK_TODO_STRIDE,d->todoN,d->todo);
  board_read_times(BOARD_PTR(snap[TB_STOCK_SNAPSHOT_SCHEDULE]),d->schedN,d->times,TB_SCHED_MAX);
  uint32_t slots=0;
  board_pick_titles(d->times,d->schedN,local_now(),d->title_of,&slots);
  for(uint32_t i=0;i<d->schedN&&i<TB_SCHED_MAX;i++)
    if(d->title_of[i]<slots)board_read_title(BOARD_PTR(snap[TB_STOCK_SNAPSHOT_SCHEDULE]),i,d->titles[d->title_of[i]]);
  /* Stage 4c (C4): the weather copy, and the unit with it (never from the tick: its first call can read a file). */
  board_read_weather(snap,d);
  if(d->wx_have){void *u=stock_units_get();d->wx_unit=(uint8_t)(u?stock_units_temp(u):0);}
}
/* Stage 4b (B3, B7): the schedule list's copy of every event's title, read from the snapshot (the times are the copy's own).
 * NULL when the heap is out (the list then shows the titles the copy holds). */
static TBList *list_load(const TBData *d){
  TBList *l=TB_INJ(8)?NULL:stream_memalign(8,sizeof *l);
  uint32_t snap[TB_STOCK_SNAPSHOT_BYTES/4u];
  void *mgr=dashboard_manager();
  if(!l){trace(163,2);return NULL;}
  for(uint32_t i=0;i<TB_SCHED_MAX;i++)l->title[i][0]=0;
  for(uint32_t i=0;i<TB_STOCK_SNAPSHOT_BYTES/4u;i++)snap[i]=0;
  if(mgr&&dashboard_snapshot(mgr,snap))
    for(uint32_t i=0;i<d->schedN&&i<TB_SCHED_MAX;i++)board_read_title(BOARD_PTR(snap[TB_STOCK_SNAPSHOT_SCHEDULE]),i,l->title[i]);
  return l;
}
/* A new heap copy of the shown data, or NULL when the heap is out (the board then draws empty lists). Stage 4b: with list
 * (the schedule list shows), the copy carries the list's titles too (B3). */
static TBData *data_get(bool list){
  TBData *d=TB_INJ(7)?NULL:stream_memalign(8,sizeof *d);
  if(!d){trace(163,1);return NULL;}
  load_into(d);
  d->list=list?list_load(d):NULL;
  return d;
}
static TBData *data_load(void){return data_get(false);}
/* Every place that frees a TBData frees it here, its list copy first (B3). */
static void data_free(TBData *d){if(!d)return;if(d->list)stream_free(d->list);stream_free(d);}
/* The list copy alone, when the list closes (the data copy stays). */
static void list_free(TBData *d){if(d&&d->list){stream_free(d->list);d->list=NULL;}}
/* What the board draws when the heap was out: one read-only empty copy (a const object, so .rodata, never .bss), so no
 * TBData-sized buffer sits on the LVGL thread's stack. */
static const TBData tb_empty;   /* list NULL */
static const TBData *data_or_empty(const TBData *d){return d?d:&tb_empty;}

/* ---- the view ---- */
/* Stage 4a (A3, A5, A6): the record comes from the getter (remote_native.c tio_board_record). A stored record was checked by
 * the store before it became active and is not checked again. The built-in record is checked here with TB_CHECK_BUILTIN;
 * if that ever fails the board draws nothing (fill traces it), as stage 3 did. The getter's default is its own translation
 * unit's copy of tb_strip_default's array, so the built-in case is told apart by the pointer or, failing that, the bytes. */
static bool is_builtin(const uint8_t *p,size_t n){
  size_t dn;
  const uint8_t *d=tb_strip_default(&dn);
  if(p==d)return true;
  if(n!=dn)return false;
  for(size_t i=0;i<n;i++)if(p[i]!=d[i])return false;
  return true;
}
static const uint8_t *strip_get(void){
  size_t n=0;
  uint32_t serial;
  const uint8_t *p=tio_board_record(&n,&serial);
  if(!p)return NULL;
  if(is_builtin(p,n))return tb_record_check(p,n,TB_CHECK_BUILTIN,NULL)==TB_CHK_OK?p:NULL;
  return p;
}
static int page_lo(const uint8_t *s){int n=s?-(int)s[TB_REC_NLEFT]:0;return n<TB_PAGE_MIN?TB_PAGE_MIN:n;}
static int page_hi(const uint8_t *s){int n=s?(int)s[TB_REC_NRIGHT]:0;return n>TB_PAGE_MAX?TB_PAGE_MAX:n;}
/* Stage 4b: Main of the strip (layer 0, page 0), automatic (mode 0) or hand-made (mode 1). */
static bool on_main(const TBTail *t){return t->layer==0&&t->page==0;}
static bool main_auto(const TBTail *t,const uint8_t *strip){return on_main(t)&&!(strip&&strip[TB_REC_MAIN_MODE]);}
/* The page record shown, for every page drawn as a side page: a side page, a second-layer page (B4) or a hand-made Main
 * (B5). False on the automatic Main or without a strip. */
static bool cur_page(const TBTail *t,const uint8_t *strip,TBPage *pg){
  if(!strip)return false;
  if(t->layer)return tb_strip_l2(strip,t->page,pg);
  if(t->page==0)return tb_strip_main(strip,pg);
  return tb_strip_side(strip,t->page,pg);
}
static TBSel tail_sel(const TBTail *t){TBSel s={t->sel_level,t->sel_group,t->sel_item};return s;}
static void sel_store(TBTail *t,const TBSel *s){t->sel_level=s->level;t->sel_group=s->group;t->sel_item=s->item;}
/* Everything that clears a selection also clears the edge stop (A3) and the level a quick action showed. */
static void sel_clear(TBTail *t){t->sel_level=t->sel_group=t->sel_item=0;t->edge=0;t->edge_level=0;t->stop=0;}   /* 4b: the last stop too */
/* The page shown as a side page (cur_page), its selection mode and its groups. False on the automatic Main or without a
 * strip. */
static bool side_groups(const TBTail *t,const uint8_t *strip,TBPage *pg,TBGroups *g,unsigned *mode){
  if(!cur_page(t,strip,pg)){g->n=g->total=0;g->start[0]=0;*mode=TB_SEL_COLUMN;return false;}
  *mode=tb_page_mode(strip[TB_REC_FLAGS],pg);
  tb_groups(pg,*mode,g);
  return true;
}
/* Stage 3a: the beyond action of an edge side (TB_EDGE_LEFT or TB_EDGE_RIGHT): kind and arg from the record's header.
 * Stage 4b (B4): on the second layer, beyond_l2 (its stop is at the right end only). */
static unsigned beyond_at(const TBTail *t,unsigned side){return t->layer?TB_REC_BEYOND_L2:side==TB_EDGE_LEFT?TB_REC_BEYOND_L:TB_REC_BEYOND_R;}
static unsigned beyond_kind(const TBTail *t,const uint8_t *strip,unsigned side){return strip[beyond_at(t,side)];}
static unsigned beyond_arg(const TBTail *t,const uint8_t *strip,unsigned side){return strip[beyond_at(t,side)+1];}
/* The drawing context of a page drawn as a side page: its groups, the tail's selection (dropped when it no longer exists),
 * the mode, and on a hand-made Main whether Main is in selection or on its last stop (B5). The build and the in-place update
 * draw from the same context, so they draw the same objects at the same levels. */
static void page_ctx(TBTail *t,TBCtx *x,const uint8_t *strip,TBGroups *g,unsigned mode){
  x->grp=g;
  x->sel=tail_sel(t);
  if(!tb_sel_valid(&x->sel,g)){sel_clear(t);x->sel=tail_sel(t);}
  if(t->stop&&!g->total)t->stop=0;
  x->mode=(uint8_t)mode;
  x->msel=!on_main(t)?TB_MSEL_NONE:t->stop?TB_MSEL_LAST:x->sel.level!=TB_LV_PAGE?TB_MSEL_ON:TB_MSEL_NONE;
  (void)strip;
}
/* Stage 4b: the side-page signature the tick watches (B8): a next-event block's pick, so the page is rebuilt when it changes. */
static bool page_has(const TBPage *pg,unsigned type){
  for(unsigned i=0;i<pg->n;i++){TBBlock b=tb_block(pg,i);if(b.type==type)return true;}
  return false;
}
static void fill(TBTail *t,void *root,const TBData *d){
  TBCtx x;
  TBCur c={root,0,false,true,t};
  const uint8_t *strip=TB_INJ(5)?NULL:strip_get();
  TBPage pg;
  TBGroups g;
  unsigned mode;
  context(t,&x);
  t->minute=tb_minute_of(x.now);
  t->level=(int8_t)(x.level<0||x.level>100?-1:x.level);
  t->charging=x.charging?1:0;
  if(!strip){trace(162,4);return;}
  if(t->list){
    /* Stage 4b (B7): the schedule's own list, a state of the page: no pager. Never walked in place. */
    tb_list_page(t,&c,d,&x);
    t->dyn=TB_DYN_PARTIAL;
    if(!c.ok)trace(162,5);
    return;
  }
  if(t->edge){
    /* Stage 3a: the edge stop, drawn over the last page of its side (page stays there). Never walked in place. Stage 4b:
     * the second layer's stop has the second layer's pager. */
#if TB_BRIGHT_AUTO_HINT
    x.autob=!t->layer&&tb_stop_type(beyond_kind(t,strip,t->edge),beyond_arg(t,strip,t->edge))==TB_STOP_BRIGHT&&stock_auto_brightness();
#endif
    if(t->layer)tb_pager_l2(&c,strip,t->page,TB_PAGER_Y,t->edge);
    else tb_pager(&c,strip,t->page,TB_PAGER_Y,t->edge);
    tb_edge_page(t,&c,strip,&x);
    t->dyn=TB_DYN_PARTIAL;
    if(!c.ok)trace(162,5);
    return;
  }
  if(main_auto(t,strip)){
    tb_pager(&c,strip,0,TB_PAGER_Y,TB_EDGE_OFF);
    tb_main_page(t,&c,strip,d,&x);
  }else if(side_groups(t,strip,&pg,&g,&mode)){
    page_ctx(t,&x,strip,&g,mode);
    int py=tb_frame_pager_y(tb_page_frame(&pg));
    if(t->layer)tb_pager_l2(&c,strip,t->page,py,TB_EDGE_OFF);
    else tb_pager(&c,strip,t->page,py,TB_EDGE_OFF);   /* a hand-made Main at position 0, at its frame's y (B5) */
    tb_status_side(t,&c,&pg,&x);
    t->dyn=(uint8_t)c.k;
    tb_side_page(t,&c,&pg,d,&x,false);
    if(page_has(&pg,TB_BLK_EVENT))t->lines=(uint32_t)(tb_event_pick(d,x.now,NULL)+1);   /* B8: the pick the tick compares */
  }
  if(!c.ok||TB_INJ(6)){t->dyn=TB_DYN_PARTIAL;trace(162,5);}
}
/* Hide every child of the stock root except ours (v1). add_flag(HIDDEN) invalidates the object's area every time, so objects
 * that are already hidden are skipped. */
static void cover(void *bv){
  TBTail *t=tb_tail(bv);
  void *parent=stock_root(bv);
  if(!t||!alive(bv)||!t->root||t->parent!=parent)return;
  uint8_t *sa=ptr(parent,TIO_STOCK_OBJ_SPEC_ATTR);
  if(!sa)return;
  void **kids=ptr(sa,TIO_STOCK_SPEC_CHILDREN);
  uint32_t n=*(volatile uint16_t *)(sa+TIO_STOCK_SPEC_CHILD_CNT);
  if(!kids)return;
  for(uint32_t i=0;i<n;i++){
    void *k=kids[i];
    if(k&&k!=t->root&&!native_has_flag(k,TIO_STOCK_OBJ_FLAG_HIDDEN))tio_lv_obj_add_flag(k,TIO_STOCK_OBJ_FLAG_HIDDEN);
  }
}
static void forget(TBTail *t){t->root=t->clock=t->batt_icon=t->batt_text=t->date=NULL;}
/* Our root's DELETE callback (user data = the board): stock deleted the stock root (board destructor, page unload), or build
 * deleted our old root. Free the root's clocks and own fonts (tb_clocks_release: the clock labels and an edge stop's 48 px
 * icon leave our fonts first; root's DELETE event comes before LVGL deletes root's children), forget the objects, free the
 * data copy and stop the tick with them. */
static void root_deleted(void *e){
  TBTail *t=tb_tail(stream_event_user(e));
  if(!t)return;
  tb_clocks_release(t);
  forget(t);
  if(t->data){data_free(t->data);t->data=NULL;}   /* stage 4b: its list copy first (B3) */
  if(t->timer){stream_timer_delete(t->timer);t->timer=NULL;}
  /* The probe dies with the root too (a rebuild detaches it first, so it lives on across a selection step). */
  bool open_lost=t->fire!=0;
  if(t->probe){stream_timer_delete(t->probe);t->probe=NULL;t->launch_ms=t->msg_ms=0;open_lost=true;TLOG("[TurboBoard] probe stop=root");}
  if(t->fire){TLOG("[TurboBoard] fire dropped=root app=%u",t->fire);t->fire=0;}   /* fix round 2 (REVIEW-2 N1): traced */
  /* TMG23 (risk R4a): a hold's open that dies here (its fire dropped, or its watch gone with the probe) is decided as not
   * started: hold back to idle, the memory as it is. A rebuild that keeps the probe keeps a watched open's hold. */
  if(open_lost&&t->hold==TB_HOLD_OPENING)t->hold=TB_HOLD_IDLE;
}
static void tick(void *timer);
static bool launcher_on_top(void);
static void probe_tick(void *timer);
static void probe_cancel(TBTail *t,unsigned why);
/* A kept probe that cannot be handed to a new root dies with its watch and message. */
static void drop_kept(TBTail *t,TBData *d,void *keep,void *keep_probe){
  data_free(d);
  if(keep)stream_timer_delete(keep);
  if(keep_probe){stream_timer_delete(keep_probe);if(t){t->launch_ms=t->msg_ms=0;}}
}
/* Build our view under the current stock root on t->page. d (heap, may be NULL) becomes the root's data copy. keep: the tick's
 * own timer when it is kept (the tick itself rebuilding, or a selection step), else NULL; keep_probe: the probe timer, kept
 * the same way (detached from the tail by the caller), else NULL. */
static void build(void *bv,TBData *d,void *keep,void *keep_probe){
  TBTail *t=tb_tail(bv);
  void *parent=stock_root(bv),*r;
  if(!t||!alive(bv)){drop_kept(t,d,keep,keep_probe);return;}
  if(t->root)tio_lv_obj_delete(t->root);   /* root_deleted forgets the objects, frees the old data and stops the old timers */
  forget(t);
  t->parent=parent;
  r=TB_INJ(2)?NULL:box_new(parent,0,0,TB_W,TB_H,0);
  if(!r){drop_kept(t,d,keep,keep_probe);trace(162,1);return;}
  if(TB_INJ(3)||!stream_add_event(r,root_deleted,TIO_STOCK_EVENT_DELETE,bv)){
    tio_lv_obj_delete(r);drop_kept(t,d,keep,keep_probe);trace(162,2);return;
  }
  t->root=r;
  if(keep_probe)t->probe=keep_probe;
  t->data=d;
  t->lang=board_lang();
  t->screen=focus_screen_on()?1:0;
  const TBData *shown_data=data_or_empty(d);
  t->sig=board_data_sig(shown_data);
  fill(t,r,shown_data);
  cover(bv);
  if(keep)t->timer=keep;
  if(!t->timer){t->timer=TB_INJ(4)?NULL:stream_timer_create(tick,TB_TICK_MS,bv);if(!t->timer)trace(162,3);}
}
/* Rebuild with data d, keeping the tick and the probe (detached first: root_deleted must not delete a running or kept timer). */
static void rebuild_with(void *bv,TBTail *t,TBData *d){
  void *timer=t->timer,*probe=t->probe;
  t->timer=NULL;
  t->probe=NULL;
  build(bv,d,timer,probe);
}
/* Rebuild from the data the root already holds (the tick: language, wake, an app on top; a selection step; the probe's
 * message). The snapshot is not read. */
static void rebuild_kept(void *bv,TBTail *t){
  TBData *d=t->data;
  t->data=NULL;
  rebuild_with(bv,t,d);
}
/* Stage 4a (A6): the sync, first in every reader that holds the record (the apply hook, the tick, the probe, the key path,
 * the show). It compares the getter's serial with the tail's; on a change the board lands on Main, layer 0, nothing
 * selected: the selection, the edge stop, a deferred edge fire and "Did not open" are dropped; a launch being watched (its
 * time and the probe), `opened` and `from_board` are kept. Then it rebuilds at once (data read again), also behind a stock
 * app or a TurboIO page; the show passes build false because it builds itself right after. The tick and the probe keep
 * their timers across the rebuild. True when the record changed. */
static bool record_sync(void *bv,TBTail *t,const char *by,bool rebuild){
  size_t n=0;
  uint32_t serial=0;
  const uint8_t *p=tio_board_record(&n,&serial);
  if(serial==t->serial)return false;
  /* Fix round 1 (REVIEW-1 N1): the new serial is stored only when the page is built from it here or by the caller (the
   * show); a reader that cannot rebuild (the view dying) leaves the old one, so the next reader syncs and builds again. */
  bool build_now=rebuild&&alive(bv);
  if(!rebuild||build_now)t->serial=serial;
  t->page=0;
  t->layer=t->hold=t->list=t->stop=0;   /* stage 4b: Main, layer 0, no list, no armed hold, nothing selected (B3) */
  sel_clear(t);
  t->edge_ms=t->edge_key_ms=0;
  /* REVIEW-1 N2: "Did not open" dropped with no launch watched and the launcher on top: the launch `opened` belonged to is
   * over, as probe_cancel says. */
  if(t->msg_ms&&!t->launch_ms&&t->opened&&launcher_on_top()){t->opened=0;TLOG("[TurboBoard] opened cleared by=record");}
  t->msg_ms=0;
  if(t->fire){TLOG("[TurboBoard] fire dropped=record app=%u",t->fire);t->fire=0;}
  TLOG("[TurboBoard] record sync serial=%u len=%u rgen=%u by=%s launch=%u opened=%u from_board=%u tid=%d",(unsigned)serial,
       (unsigned)n,p&&n>=TB_REC_MIN?(unsigned)(p[TB_REC_GENERATION]|p[TB_REC_GENERATION+1]<<8|p[TB_REC_GENERATION+2]<<16|
       (uint32_t)p[TB_REC_GENERATION+3]<<24):0u,by,t->launch_ms?1u:0u,(unsigned)t->opened,(unsigned)t->from_board,td_gettid());
  if(!build_now)return true;
  if(t->root)rebuild_with(bv,t,data_load());   /* root_deleted frees the old copy; the timers are kept */
  else build(bv,data_load(),NULL,NULL);
  return true;
}
/* Data update in place (section 7): Main changes its two lines; a side page with data blocks changes its texts when every
 * count is the same and is rebuilt when a count changed; a page of tiles only changes nothing. d is a new heap copy. Stage 2:
 * a page that holds both data blocks and tiles is rebuilt rather than walked (the selection levels and marks it draws are
 * not walked), and every rebuild here keeps the tick and the probe; the selection is kept, and dropped to the page level
 * only if its group or item no longer exists (fill checks it). */
static bool page_has_data(const TBPage *pg){
  for(unsigned i=0;i<pg->n;i++){
    TBBlock b=tb_block(pg,i);
    if(b.type!=TB_BLK_SHORTCUT&&b.type!=TB_BLK_ACTION&&b.type!=TB_BLK_CLOCK)return true;
  }
  return false;
}
/* Stage 3b: a clock is driven by the tick, not by the data, so a page of clocks only changes nothing on a data update; a
 * page with clocks and data blocks is rebuilt (its clocks are never walked). */
static bool page_has_clocks(const TBPage *pg){
  for(unsigned i=0;i<pg->n;i++){TBBlock b=tb_block(pg,i);if(b.type==TB_BLK_CLOCK)return true;}
  return false;
}
static bool page_has_tiles(const TBPage *pg){
  for(unsigned i=0;i<pg->n;i++){TBBlock b=tb_block(pg,i);if(tb_is_tile(b.type))return true;}
  return false;
}
static void update_data(void *bv,TBTail *t,TBData *d){
  const uint8_t *strip=strip_get();
  if(t->edge){   /* stage 3a: an edge stop shows no data; the page under it is rebuilt when the stop is left */
    data_free(t->data);
    t->data=d;
    t->sig=board_data_sig(d);
    cover(bv);
    return;
  }
  /* Stage 4b (B3): while the schedule list shows, a data update always rebuilds (d carries the new list copy); during the
   * rebuild the old and the new copy both exist. */
  if(t->list){rebuild_with(bv,t,d);return;}
  TBPage pg;
  TBCtx x;
  TBGroups g;
  unsigned mode=TB_SEL_COLUMN;
  uint32_t todo_was=t->data?t->data->todoN:0u,sched_was=t->data?t->data->schedN:0u;
  bool side=!main_auto(t,strip)&&side_groups(t,strip,&pg,&g,&mode)&&page_has_data(&pg);
  bool counts=side&&(todo_was!=d->todoN||sched_was!=d->schedN);
  /* Stage 4b: a next-event block whose pick changed is rebuilt too (its objects are fixed, its time column may empty). */
  context(t,&x);
  bool pick=side&&page_has(&pg,TB_BLK_EVENT)&&(uint32_t)(tb_event_pick(d,x.now,NULL)+1)!=t->lines;
  if(counts||pick||t->dyn==TB_DYN_PARTIAL||(side&&(page_has_tiles(&pg)||page_has_clocks(&pg)))){   /* rebuild: a count changed,
                                                     a partial page, a page with tiles or clocks besides data */
    if(t->data){data_free(t->data);t->data=NULL;}
    rebuild_with(bv,t,d);
    return;
  }
  data_free(t->data);
  t->data=d;
  t->sig=board_data_sig(d);
  if(main_auto(t,strip)){
    /* Stage 4c: Main laid out again from the new copy; new objects rebuild it (the timers kept), new texts walk it. */
    if(tb_main_data(t,strip,d,&x)==TB_MAIN_REBUILD){rebuild_kept(bv,t);cover(bv);return;}
    if(t->dyn==TB_DYN_PARTIAL||TB_INJ(9))trace(164,1);
  }else if(side){
    TBCur c={t->root,t->dyn,true,true,t};
    page_ctx(t,&x,strip,&g,mode);   /* stage 4b: the same selection levels as the build (B7) */
    tb_side_page(t,&c,&pg,d,&x,true);
    if(!c.ok||TB_INJ(10)){t->dyn=TB_DYN_PARTIAL;trace(164,2);}
  }
  cover(bv);
}
#if TB_WAKE_TO_MAIN
/* Stage 4b: back to Main of the strip, nothing selected: layer 0, no list (its copy freed), no armed hold, no last stop. Only
 * the screen-off rule uses it (TB_WAKE_TO_MAIN 0 keeps the board where it was, the list and layer included). */
static void to_main(TBTail *t){
  t->page=0;
  t->layer=0;
  t->list=0;
  t->hold=TB_HOLD_IDLE;
  list_free(t->data);
  sel_clear(t);
}
#endif
/* Stage 4b (B8): on a page drawn as a side page, the tick rebuilds it from the copy when a date block's day, a battery block's
 * level or charging, or a next-event block's pick changes; it never walks such a page in place. A pick with no copied title
 * reads the snapshot again, as Main's line does. True when it rebuilt. */
static bool side_tick(void *bv,TBTail *t,const uint8_t *strip,bool minute,bool new_day){
  TBPage pg;
  if(t->edge||t->list||main_auto(t,strip)||!cur_page(t,strip,&pg))return false;
  bool redo=new_day&&page_has(&pg,TB_BLK_DATE);
  if(page_has(&pg,TB_BLK_BATTERY)){
    int lv=battery_level();
    uint8_t ch=battery_charging()?1:0;
    if(lv<0||lv>100)lv=-1;
    if(lv!=t->level||ch!=t->charging)redo=true;
  }
  if(minute&&page_has(&pg,TB_BLK_EVENT)){
    bool un=false;
    int e=tb_event_pick(data_or_empty(t->data),local_now(),&un);
    if(un&&t->data){TBData *fresh=data_load();if(fresh){rebuild_with(bv,t,fresh);return true;}}
    if((uint32_t)(e+1)!=t->lines)redo=true;
  }
  if(redo){TLOG("[TurboBoard] side rebuild page=%d layer=%u",t->page,(unsigned)t->layer);rebuild_kept(bv,t);}
  return redo;
}
/* The tick (user data = the board), once a second. It lives exactly as long as our root (root_deleted deletes it). */
static void tick(void *timer){
  void *bv=ptr(timer,TIO_STOCK_TIMER_USER);
  TBTail *t=tb_tail(bv);
  if(!t||t->timer!=timer){stream_timer_delete(timer);return;}   /* not ours any more (belt and braces, as v1) */
#if TB_COVER_IN_TICK
  cover(bv);
#endif
  if(!t->root)return;
  if(record_sync(bv,t,"tick",true))return;   /* stage 4a: the next run does the minute and battery work on the new root */
#if TB_WAKE_TO_MAIN
  /* Wake lands on Main: a tick that sees the screen off puts the board on Main; a change from off to on rebuilds it. The
   * selection is cleared either way (section 5: screen off -> Main, PAGE). */
  uint8_t on=focus_screen_on()?1:0,was=t->screen;
  t->screen=on;
  /* Stage 4b: Main, layer 0, no list, no armed hold, no last stop (B4, B7). */
  if((!on&&(t->page!=0||t->layer||t->list||t->stop||t->hold||t->sel_level||t->probe||t->msg_ms||t->edge))||(on&&!was)){
    to_main(t);probe_cancel(t,4);rebuild_kept(bv,t);return;
  }
#endif
  /* Stage 4b (B6): an armed hold with no release within 10 s is cleared and does nothing. */
  if(t->hold==TB_HOLD_ARMED&&(uint32_t)(stream_tick()-t->hold_ms)>=TB_HOLD_WAIT_MS){t->hold=TB_HOLD_IDLE;TLOG("[TurboBoard] hold cleared=timeout");}
  if(board_lang()!=t->lang){sel_clear(t);rebuild_kept(bv,t);return;}
  /* Nothing times out (owner 2026-12-05, OQ1 closed): the page and the selection stay until the screen goes off (above).
   * Stage 3a, R3 (TB_KEEP_SEL_FOREIGN): only the board's own launch returns the board to the page level. A stock app the
   * board opened is on top and no launch is watched (an open slower than the probe's 1.5 s, or a probe that could not
   * start): the selection is cleared here, behind the app; the probe's "opened" does the same. An app the board did not
   * open keeps the selection. With the switch at 0, stage 2: any app on top clears it.
   * A message whose probe could not run is cleared here (2 to 3 s). */
  {
    uint32_t ms=stream_tick();
    bool redo=false;
#if TB_KEEP_SEL_FOREIGN
    if(t->opened&&!t->probe&&!launcher_on_top()){
      t->opened=0;
      if(t->sel_level||t->edge){sel_clear(t);redo=true;TLOG("[TurboBoard] sel cleared=opened_app");}
    }
#else
    if(!t->probe&&!launcher_on_top()){
      t->opened=0;
      if(t->sel_level||t->edge){sel_clear(t);redo=true;TLOG("[TurboBoard] sel cleared=app_on_top");}
    }
#endif
    if(t->msg_ms&&!t->probe&&(uint32_t)(ms-t->msg_ms)>=TB_MSG_MS){t->msg_ms=0;redo=true;if(launcher_on_top())t->opened=0;}
    /* A refusal waiting for the show keeps its time for the message's 2 s, then is dropped here (review 2, N1), so it can
     * neither eat tile clicks ("launch busy") nor have a much later show draw a stale "Did not open". */
    if(t->from_board==TB_FROM_BOARD_REFUSED&&(!t->launch_ms||(uint32_t)(ms-t->launch_ms)>=TB_MSG_MS)){
      TLOG("[TurboBoard] refusal dropped by=tick");
      t->from_board=TB_FROM_BOARD_NONE;
      t->launch_ms=0;
    }
    if(!t->probe&&t->from_board!=TB_FROM_BOARD_REFUSED)t->launch_ms=0;
    if(redo){rebuild_kept(bv,t);return;}
  }
  int64_t now=local_now();
  uint32_t minute=tb_minute_of(now);
  const uint8_t *tstrip=strip_get();
  bool new_minute=minute!=t->minute,day=new_minute&&minute/TB_MINUTES_PER_DAY!=t->minute/TB_MINUTES_PER_DAY;
  if(new_minute){
    t->minute=minute;
    TLOG("[TurboBoard] tid where=tick tid=%d minute=%u",td_gettid(),(unsigned)minute);   /* stage 4a, A11.3: once a minute */
    tb_clock_set(t,now);
  }
  if(side_tick(bv,t,tstrip,new_minute,day))return;   /* stage 4b (B8) */
  if(new_minute){
    if(main_auto(t,tstrip)&&!t->edge&&!t->list){   /* stage 4b: the automatic Main only (B5) */
      const uint8_t *strip=tstrip;
      TBCtx x;
      const TBData *d=data_or_empty(t->data);
      context(t,&x);
      /* The next event and the tomorrow rule depend on now: recheck them from the copy (never the snapshot). */
      if(tb_main_untitled(strip,d,&x)&&t->data){
        /* The next event's title was not copied (12+ events, the eight titled ones ended): build the page again, which
         * reads the snapshot and copies the titles for the events not ended now, so the pick has its title. It cannot
         * repeat every tick: a fresh copy titles the pick for at least its next eight events. When no copy can be made
         * (the heap is out; data_load reads no snapshot then), the old copy stays and the lines change in place below:
         * row A kept, row B empty. The timers are kept, not deleted inside their own callback. */
        TBData *fresh=data_load();
        if(fresh){
          rebuild_with(bv,t,fresh);
          return;
        }
      }
    }
  }
  /* Stage 4c (C4, C8): the automatic Main every second: the live status, the recorder (while its item is on), the layout;
   * new objects rebuild Main (the timers kept), new texts walk it, the running timer sets its one label. Never the snapshot.
   * Stage 4b: not on a hand-made Main, an edge stop or the schedule list. */
  if(main_auto(t,tstrip)&&!t->edge&&!t->list){
    TBCtx x;
    context(t,&x);
    if(tb_main_tick(t,tstrip,data_or_empty(t->data),&x,new_minute,day)==TB_MAIN_REBUILD){rebuild_kept(bv,t);return;}
  }
  if(main_auto(t,tstrip)&&!t->edge&&!t->list&&t->batt_text){
    int lv=battery_level();
    uint8_t ch=battery_charging()?1:0;
    if(lv<0||lv>100)lv=-1;
    if(lv!=t->level||ch!=t->charging){
      TBCtx x;
      t->level=(int8_t)lv;
      t->charging=ch;
      context(t,&x);
      x.level=lv;
      x.charging=ch;
      tb_main_batt(t,&x);
    }
  }
}

/* ---- opening (stage 2, section 7) ---- */
/* The view manager whose board this is, or NULL (the launcher's manager, checked against its BoardView word). */
static void *board_vm(void *bv){
  void *vm=tio_view_manager();
  return vm&&ptr(vm,TB_STOCK_MANAGER_BOARD)==bv?vm:NULL;
}
static bool launcher_on_top(void){
  static const char launcher[]="com.rayneo.liteos.launcher";
  const char *top=nav_top_app();
  if(!top)return true;
  for(unsigned i=0;i<sizeof launcher;i++)if(top[i]!=launcher[i])return false;
  return true;
}
/* Stops a watched launch and the message (1 a show, 2 a page step, 3 a key ended the message, 4 screen off / wake): the
 * probe timer is deleted outside its own callback. */
static void probe_cancel(TBTail *t,unsigned why){
  if(t->probe){stream_timer_delete(t->probe);t->probe=NULL;TLOG("[TurboBoard] probe stop=%u",why);}
  /* Fix round 2 (REVIEW-2 S1): no launch watched (only "Did not open" was running, or nothing) and the launcher on top:
   * the launch `opened` belonged to is over, as when its message runs out. Covers a key (3) and a screen-off (4) that cut
   * the message short; a show (1) and a page step (2) clear it themselves. */
  if(!t->launch_ms&&t->opened&&launcher_on_top()){t->opened=0;TLOG("[TurboBoard] opened cleared by=cancel why=%u",why);}
  t->launch_ms=t->msg_ms=0;
  if(t->fire){TLOG("[TurboBoard] fire dropped=cancel app=%u",t->fire);t->fire=0;}   /* a deferred wheel fire dies with the probe */
  if(t->hold==TB_HOLD_OPENING)t->hold=TB_HOLD_IDLE;   /* stage 4b: the hold's open with it, the memory unchanged */
}
static void probe_start(void *bv,TBTail *t){
  if(t->probe)return;
  /* Review fix 2: the probe lives with our root (root_deleted deletes it). If the open just tore the root down, no timer
   * is made: nothing would own it. A message then waits for nothing and is cleared at the next show or tick. */
  if(!t->root||!alive(bv)){t->launch_ms=0;TLOG("[TurboBoard] probe none=no_root");return;}
  t->probe=TB_INJ(13)?NULL:stream_timer_create(probe_tick,TB_PROBE_MS,bv);
  if(!t->probe){t->launch_ms=0;trace(166,1);}   /* no watch; a message is then cleared by the tick */
}
/* The probe (user data = the board), every 250 ms while a stock launch is watched, "Did not open" shows or (stage 3a) an
 * edge stop shows. It deletes itself when none is left (as the other modules' timers do); a redraw from here keeps it
 * attached. */
static void launch(void *bv,TBTail *t,void *vm,unsigned app);
static void probe_tick(void *timer){
  void *bv=ptr(timer,TIO_STOCK_TIMER_USER);
  TBTail *t=tb_tail(bv);
  if(!t||t->probe!=timer){stream_timer_delete(timer);return;}
  if(record_sync(bv,t,"probe",true))return;   /* stage 4a: this run ends; the timer stays while a launch is watched */
  uint32_t now=stream_tick();
  bool redraw=false;
  /* Fix round 1 (REVIEW-1 S3): a wheel step that fires an edge stop is opened here, on the probe's next run, never inside
   * the BoardView key handler's event dispatch (a click fires at once, from the setState site, as a tile does). */
  if(t->fire){
    unsigned app=t->fire;
    t->fire=0;
    /* Fix round 2 (REVIEW-2 N2): open only if nothing else opened in the meantime: no launch watched, and the board's view
     * manager still in board state. */
    void *vm=board_vm(bv);
    /* TMG23 (risk R4b): and the launcher still on top with the screen on, so a page stock pushed in the 250 ms since the
     * key (a call, the OTA page, a notification) or a screen-off never gets an app opened over it. */
    if(t->launch_ms||!vm||word(vm,TIO_STOCK_MANAGER_STATE)!=TB_STOCK_STATE_BOARD||!t->root||!alive(bv)||!launcher_on_top()||
       !focus_screen_on()){
      TLOG("[TurboBoard] fire dropped=state app=%u launch=%u",app,t->launch_ms?1u:0u);
      t->hold=TB_HOLD_IDLE;   /* stage 4b: a hold's open that did not start leaves the memory as it is */
    }
    else{TLOG("[TurboBoard] fire deferred app=%u hold=%u",app,(unsigned)t->hold);launch(bv,t,vm,app);}
    if(t->hold==TB_HOLD_OPENING&&!t->launch_ms)t->hold=TB_HOLD_IDLE;   /* a TurboIO page's open is decided in launch() */
    if(!t->launch_ms&&!t->msg_ms&&!t->edge&&t->probe==timer){t->probe=NULL;stream_timer_delete(timer);}
    return;
  }
  if(t->launch_ms){
    void *vm=board_vm(bv);
    unsigned r=tb_probe_step(now-t->launch_ms,launcher_on_top(),vm&&word(vm,TIO_STOCK_MANAGER_STATE)==TB_STOCK_STATE_BOARD);
    if(r!=TB_PROBE_WAIT){
      TLOG("[TurboBoard] probe result=%u ms=%u",r,(unsigned)(now-t->launch_ms));
      t->launch_ms=0;
      /* The selection stays: a second click tries again. Stage 4a (A6): on Main (a new record landed the board there while
       * the launch was watched; every page step cancels a watch) the failure is traced and no message is shown. Main draws
       * no message in stage 3 either. */
      /* Stage 4b (B6): the remembered app's open refused clears the memory; an open that worked remembers the app on top
       * (a stock entry is remembered when the probe reports that it opened; the setter refuses what is never remembered). */
      if(r==TB_PROBE_REFUSED&&t->hold==TB_HOLD_OPENING){tio_board_last_app_set(TB_APP_NONE);TLOG("[TurboBoard] memory cleared=refused");}
      if(r==TB_PROBE_OPENED){unsigned app=tb_note_app(nav_top_app());TLOG("[TurboBoard] memory app=%u now=%u",app,tio_board_last_app());}
      if(r!=TB_PROBE_WAIT)t->hold=TB_HOLD_IDLE;
      /* REVIEW-1 S3: only the automatic Main (page 0, mode 0) draws no message; a hand-made Main shows "Did not open" as a
       * side page does, for its own tile and after a record change that landed on it mid-launch. */
      if(r==TB_PROBE_REFUSED&&main_auto(t,strip_get())&&!t->edge){
        TLOG("[TurboBoard] probe refused msg=none page=main");
        if(t->opened){t->opened=0;TLOG("[TurboBoard] opened cleared by=refused");}   /* REVIEW-1 N2: that launch is over */
      }
      else if(r==TB_PROBE_REFUSED){t->msg_ms=stamp();redraw=true;}
      /* Opened (emulator finding, acceptance item 7): stock returns from an app by restoring the board state, which it skips
       * as a same-state re-enter, so no board show runs and the show's clear never happens. The board goes back to the page
       * level here, while the app is in front: selection and message cleared, the page rebuilt from the root's copy (no
       * snapshot read, as a data update may also do behind an app). The timer is never deleted inside the rebuild: it is
       * detached (or deleted just below, before the rebuild) first. */
      if(r==TB_PROBE_OPENED&&(t->sel_level||t->msg_ms||t->edge||t->stop)){sel_clear(t);t->msg_ms=0;redraw=true;TLOG("[TurboBoard] sel cleared=opened");}
      if(r==TB_PROBE_OPENED)t->opened=0;   /* R3: done; a stock app's return runs no show that would clear it */
    }
  }else if(t->opened&&!launcher_on_top()){
    /* Fix round 1 (REVIEW-1 S1): the slow open. The probe already said "Did not open" and runs on for the message; the
     * board's app came up after all. As the "opened" branch above: selection, message and opened cleared, page level. */
    t->opened=0;
    (void)tb_note_app(nav_top_app());   /* stage 4b (B6): it opened after all (an unmapped app leaves the memory) */
    if(t->sel_level||t->msg_ms||t->edge||t->stop){sel_clear(t);t->msg_ms=0;redraw=true;TLOG("[TurboBoard] sel cleared=opened_late");}
  }else if(t->msg_ms&&(uint32_t)(now-t->msg_ms)>=TB_MSG_MS){
    t->msg_ms=0;redraw=true;
    t->opened=0;   /* fix round 1 (REVIEW-1 S2): the message ended with the launcher on top: that launch is over */
  }
  /* Stage 3a: the edge stop's 3 s return (A6): 3.0 to 3.25 s after its last key. An app on top (one the board did not
   * open) also ends it: the stop is never a landing place. */
  if(t->edge){
    bool idle=(uint32_t)(now-t->edge_key_ms)>=tb_edge_idle_ms(strip_get()),app=!idle&&!launcher_on_top();   /* both layers */
    if(idle||app){t->edge=0;t->edge_level=0;redraw=true;TLOG("[TurboBoard] edge leave=%s ms=%u",idle?"idle":"app",(unsigned)(now-t->edge_key_ms));}
  }
  if(!t->launch_ms&&!t->msg_ms&&!t->edge&&!t->fire){t->probe=NULL;stream_timer_delete(timer);}
  if(redraw&&t->root&&alive(bv))rebuild_kept(bv,t);
}
/* "Did not open" now: shown at once, for 2 s, by the probe timer. */
static void show_refusal(void *bv,TBTail *t){
  t->msg_ms=stamp();
  probe_start(bv,t);
  rebuild_kept(bv,t);
}
/* Opens a board app id. Stock entries: activity report, then stock's open-by-name (it reports no refusal: the probe
 * watches); TurboIO pages: their own open function (false = refused: the message at once); the app list: stock setState 1.
 * Nothing on this path keeps a buffer on the stack (section 7: stock's own open is deep). */
/* Stage 3a (A6): one brightness step, from a key only (the edge stop's wheel step, a quick-action tile's click), never
 * from the tick or the probe. 1: during an OTA nothing (stock's OTA byte). 2: read the level with stock's getter. Fix
 * round 1 (REVIEW-BRIGHT S1): a value outside 1..17 is an unknown level (the getter returns 255 when the display device
 * cannot be opened or its ioctl fails; 0 is no level either): no call, as during an OTA, the raw value logged. 3: the new
 * level = level + dir, clamped to 1..17 (never 0: the stock setter accepts it). 4: no call when the level would not change.
 * 5: stock's setter with (new level, trigger 2). 6: read the level again for the screen; a re-read outside 1..17 shows the
 * level just set. Returns the level to draw (1..17), or 0 when no level is known (an OTA or a failed read: the caller keeps
 * the level it drew). The setter applies the level at once, counts as user activity, saves the preference in RAM and
 * reports to the phone (stock's behaviour, confirmed-static). */
static bool level_known(int v){return v>=TB_BRIGHT_MIN&&v<=TB_BRIGHT_MAX;}
static int tb_brightness_step(int dir){
  if(ota_running()){TLOG("[TurboBoard] bright dir=%d ota=1 call=0",dir);return 0;}
  int got=stock_brightness_get();
  if(!level_known(got)){TLOG("[TurboBoard] bright dir=%d got=%d unknown=1 call=0",dir,got);return 0;}
  int next=tb_bright_next(false,got,dir);
  if(!next){TLOG("[TurboBoard] bright dir=%d got=%d call=0",dir,got);return got;}
  stock_brightness_set(next,TB_BRIGHT_TRIGGER);
  int now=stock_brightness_get();
  TLOG("[TurboBoard] bright dir=%d got=%d set=%d now=%d",dir,got,next,now);
  return level_known(now)?now:next;
}
/* The level an edge stop or a quick action shows when no step was made: stock's getter (read during an OTA too: the level
 * and the bar are still shown); 0 when the value is outside 1..17 (unknown: the stop draws "--/17" and no fill). */
static int brightness_now(void){int v=stock_brightness_get();if(!level_known(v)){TLOG("[TurboBoard] bright read=%d unknown=1",v);return 0;}return v;}
#if TB_TEST_STRIP
/* The Late test tile (A4): the real open, 2 s after the click, from a one-shot timer that deletes itself. It carries no
 * board pointer (user data NULL), so a board destroyed in between leaves nothing dangling. */
static void late_open(void *timer){
  stream_timer_delete(timer);
  int r=stock_app_open(tb_open_package(TB_APP_PROMPTER));
  TLOG("[TurboBoard] late open result=%d",r);
}
#endif
__attribute__((noinline)) static void launch(void *bv,TBTail *t,void *vm,unsigned app){
  unsigned kind=tb_open_kind(app);
  if(kind==TB_OPEN_SCHEDULE){
    /* Stage 4b (B7): the schedule's own list, a state of the page: the selection stays as it was (the block still selected,
     * or the page level when N3 opened it), the data read again with every event's title (B3). No probe, never remembered. */
    t->list=1;
    t->hold=TB_HOLD_IDLE;
    TLOG("[TurboBoard] list open page=%d layer=%u level=%u",t->page,(unsigned)t->layer,(unsigned)t->sel_level);
    if(t->root)rebuild_with(bv,t,data_get(true));
    return;
  }
  if(kind==TB_OPEN_ACTION){
    /* Stage 3a: a quick-action tile steps the brightness; the selection stays and the name row shows the level. */
    int lv=tb_brightness_step(app==TB_ACT_BRIGHTER?1:-1);
    if(!lv)lv=t->edge_level?t->edge_level:brightness_now();
    t->edge_level=(uint8_t)lv;
    TLOG("[TurboBoard] launch kind=%u app=%u level=%d",kind,app,lv);
    rebuild_kept(bv,t);
    return;
  }
  if(kind==TB_OPEN_STOCK){
    const char *pkg=tb_open_package(app);
    native_report_activity();
    int r=stock_app_open(pkg);
    t->launch_ms=stamp();
    t->opened=1;
    probe_start(bv,t);
    TLOG("[TurboBoard] launch kind=%u app=%u result=%d",kind,app,r);
#if TB_TEST_STRIP
  }else if(kind==TB_OPEN_LATE){
    native_report_activity();
    void *late=stream_timer_create(late_open,TB_LATE_MS,NULL);
    t->launch_ms=stamp();
    t->opened=1;
    probe_start(bv,t);
    TLOG("[TurboBoard] launch kind=%u app=%u late=%u",kind,app,late?1u:0u);
#endif
  }else if(kind==TB_OPEN_TURBO){
    bool ok=vm&&tn_board_open(vm,app);
    bool left=vm&&word(vm,TIO_STOCK_MANAGER_STATE)!=TB_STOCK_STATE_BOARD;
    TLOG("[TurboBoard] launch kind=%u app=%u result=%u left_board=%u",kind,app,ok?1u:0u,left?1u:0u);
    /* Stage 4b (B6): a TurboIO page is remembered when its open returns true and the view has left the board; the remembered
     * page's open refused clears the memory. */
    if(ok&&left)tio_board_last_app_set(app);
    if(!ok&&t->hold==TB_HOLD_OPENING){tio_board_last_app_set(TB_APP_NONE);TLOG("[TurboBoard] memory cleared=refused");}
    t->hold=TB_HOLD_IDLE;
    if(ok){t->from_board=TB_FROM_BOARD_OPEN;t->opened=1;return;}
    if(!left){show_refusal(bv,t);return;}
    /* Review fix 3: the open function switched to the app-list state and then refused. Stock's own return step first
     * (1 in the return word, state 0); the show that follows draws "Did not open" (from_board = REFUSED, launch_ms = the
     * refusal time: shown only if the show comes within the message's 2 s, else dropped and logged). Nothing is drawn
     * here: the board may not be back until that show. */
    t->from_board=TB_FROM_BOARD_REFUSED;
    t->opened=1;   /* R3: the board's own launch left board state; the show that follows returns at page level */
    t->launch_ms=stamp();
    *(volatile uint32_t *)((uint8_t *)vm+TIO_STOCK_MANAGER_RETURN_HOME)=1u;
    nav_set_state(vm,TB_STOCK_STATE_BOARD);
  }else if(kind==TB_OPEN_LIST&&vm){
    TLOG("[TurboBoard] launch kind=%u app=%u result=1",kind,app);
    t->opened=1;
    nav_set_state(vm,TB_STOCK_MANAGER_STATE_LIST);
  }
}

/* ---- keys ---- */
/* A page step (the wheel at the page level, or a hold back to Main): the selection and any watched launch end; the page
 * is built afresh (the snapshot is read). */
static void page_step(void *bv,TBTail *t,int next,uint32_t now){
  t->page=(int8_t)next;
  t->hold=TB_HOLD_IDLE;   /* stage 4b */
  t->step_ms=now?now:1u;
  sel_clear(t);
  t->opened=0;   /* fix round 1 (REVIEW-1 S2): a page step ends whatever launch `opened` belonged to */
  probe_cancel(t,2);
  build(bv,data_load(),NULL,NULL);
}
/* One board key: the wheel (0x13/0x14), the 1 s hold (0x3b) or the click (0x3a). True when the board used it. The wheel and
 * the hold are always used while our view exists; the click is not on Main (stock opens the app list). Any key clears "Did
 * not open" first and is then handled normally. A click that opens a tile leaves its app id in *open (else TB_APP_NONE):
 * the caller opens it after this frame (the groups, the page) is gone, so nothing of the selection logic sits on the stack
 * under stock's deep open call (section 7). */
/* Enter the edge stop of a side (A6): page stays on the last page, the selection level is 0 (it is), the settle lock and
 * the 3 s count start, the view is rebuilt (no snapshot read) and the probe timer runs while the stop shows. */
static void edge_enter(void *bv,TBTail *t,const uint8_t *strip,unsigned side,uint32_t now){
  unsigned kind=beyond_kind(t,strip,side),stop=tb_stop_type(kind,beyond_arg(t,strip,side));
  if(kind==TB_BEYOND_DIAL)TLOG("[TurboBoard] dial as=%s side=%u",tb_bright_dir(kind,side)<0?"down":"up",side);   /* stage 4b (B4) */
  t->edge=(uint8_t)side;
  t->edge_ms=t->edge_key_ms=stamp();
  t->step_ms=now?now:1u;
  t->edge_level=(uint8_t)(stop==TB_STOP_BRIGHT?brightness_now():0);
  rebuild_kept(bv,t);
  probe_start(bv,t);
  TLOG("[TurboBoard] edge enter side=%u stop=%u level=%u page=%d layer=%u",side,stop,t->edge_level,t->page,(unsigned)t->layer);
}
/* One key at the edge stop (the table of A6, tb_edge_key). True when the board used it; *open gets the app to open after
 * the stop is left (a fire). Every key that reaches the board here restarts the 3 s count, a dropped one too. */
static bool edge_key(void *bv,TBTail *t,const uint8_t *strip,unsigned key,uint32_t now,unsigned *open){
  unsigned side=t->edge,kind=beyond_kind(t,strip,side),arg=beyond_arg(t,strip,side),stop=tb_stop_type(kind,arg);
  unsigned outward=side==TB_EDGE_LEFT?TB_KEY_PREV:TB_KEY_NEXT;
  unsigned r=tb_edge_key(stop,key,outward,now-t->edge_ms,tb_edge_settle_ms(strip));
  t->edge_key_ms=stamp();
  TLOG("[TurboBoard] edge key=%u side=%u stop=%u do=%u ms=%u",key,side,stop,r,(unsigned)(now-t->edge_ms));
  if(r==TB_EG_STOCK)return false;
  if(r==TB_EG_DROP)return true;
  if(r==TB_EG_STEP){
    int dir=tb_bright_dir(kind,side);   /* stage 4b (B4): the dial's direction from its side */
    if(kind==TB_BEYOND_DIAL)TLOG("[TurboBoard] dial as=%s side=%u",dir<0?"down":"up",side);
    int lv=tb_brightness_step(dir);
    if(lv&&lv!=t->edge_level){t->edge_level=(uint8_t)lv;rebuild_kept(bv,t);}
    return true;
  }
  /* Leave, or fire: leave first (the board is back on its last page, nothing selected), then open as a tile does. */
  t->edge=0;
  t->edge_level=0;
  rebuild_kept(bv,t);
  if(r==TB_EG_FIRE){
    unsigned app=tb_beyond_app(kind,arg);
    if(t->launch_ms){TLOG("[TurboBoard] launch busy app=%u ms=%u",app,(unsigned)(now-t->launch_ms));return true;}
    if(key==TB_KEY_CLICK){*open=app;return true;}
    /* A wheel fire (fix round 1, REVIEW-1 S3): deferred to the probe's next run (the probe still runs: it served the stop). */
    t->fire=(uint8_t)app;
    probe_start(bv,t);
    if(!t->probe){t->fire=0;TLOG("[TurboBoard] fire dropped app=%u",app);}
  }
  return true;
}
/* Stage 4b (B6): the remembered app's open, deferred as 3a's wheel fire is: nothing opens inside the BoardView key handler;
 * fire holds the app and the probe's next run opens it through launch() with its usual checks. hold stays TB_HOLD_OPENING
 * until that open is decided, so a refusal clears the memory. With no probe the fire is dropped and traced. */
static void hold_fire(void *bv,TBTail *t,unsigned app){
  t->hold=TB_HOLD_IDLE;
  if(!app)return;
  if(t->launch_ms){TLOG("[TurboBoard] launch busy app=%u hold=1",app);return;}
  t->hold=TB_HOLD_OPENING;
  t->fire=(uint8_t)app;
  probe_start(bv,t);
  if(!t->probe){t->fire=0;t->hold=TB_HOLD_IDLE;TLOG("[TurboBoard] fire dropped app=%u hold=1",app);return;}
  TLOG("[TurboBoard] hold fire app=%u",app);
}
/* How far one wheel step goes over a list of `stops` positions: 1, or more while a fast turn is kept up (common-v1/knob_fast.h). The
 * board gets stock's ready-made steps, not raw counts. Without a data copy there is no state and a step is one. */
static unsigned knob_steps(TBTail *t,unsigned key,uint32_t now,unsigned stops){
  return tkf_steps(t->data?&t->data->knob:NULL,key==TB_KEY_NEXT,now,stops<TKF_LONG?TKF_OFF:tio_knob_fast(now),stops);
}
/* Stage 4b (B7): one key in the schedule list. A wheel step scrolls one row, with the page-step lock, a fast turn two or
 * three without it, and the list stops at both ends;
 * a click does nothing; the 1 s hold closes the list (its copy freed) and goes back to the page in the state it was opened
 * from (the tail's selection was never changed by the list). Other keys are stock's. */
static bool list_key(void *bv,TBTail *t,unsigned key,uint32_t now,bool redraw){
  if(key==TB_KEY_NEXT||key==TB_KEY_PREV){
    uint32_t n=t->data?(t->data->schedN<TB_SCHED_MAX?t->data->schedN:TB_SCHED_MAX):0u,first=t->list-1u;
    /* REVIEW-1 S1: the drawing writes its clamp back; clamp here too, so a step never starts beyond the last full view. */
    if(n<=TB_SLIST_ROWS)first=0;else if(first>n-TB_SLIST_ROWS)first=n-TB_SLIST_ROWS;
    t->list=(uint8_t)(first+1u);
    const uint32_t down=n>TB_SLIST_ROWS?n-TB_SLIST_ROWS-first:0u,left=key==TB_KEY_NEXT?down:first;   /* rows to the end this step goes to */
    uint32_t rows=knob_steps(t,key,now,first+down+1u);
    bool locked=rows<2u&&t->step_ms&&(uint32_t)(now-t->step_ms)<TIO_WHEEL_LOCK_PAGE_MS;   /* the lock drops an unwanted second step; a fast turn wants it */
    if(rows>left)rows=left;
    bool moved=!locked&&rows;
    if(moved){t->list=(uint8_t)(key==TB_KEY_NEXT?first+rows+1u:first-rows+1u);t->step_ms=now?now:1u;}
    if(moved||redraw)rebuild_kept(bv,t);
    if(moved)TLOG("[TurboBoard] list first=%u n=%u",(unsigned)(t->list-1u),(unsigned)n);
    return true;
  }
  if(key==TB_KEY_CLICK){if(redraw)rebuild_kept(bv,t);return true;}
  if(key==TB_KEY_HOLD){
    t->list=0;
    list_free(t->data);
    TLOG("[TurboBoard] list close page=%d level=%u",t->page,(unsigned)t->sel_level);
    rebuild_kept(bv,t);
    return true;
  }
  if(redraw)rebuild_kept(bv,t);
  return false;
}
/* Stage 4 combined (C6.1, C6.2): the automatic Main's stops for board_key, in their own frame (the context and the layout
 * are not carried on the key path). */
__attribute__((noinline)) static void auto_stops(TBTail *t,const uint8_t *strip,TBGroups *g,uint8_t *target){
  TBCtx x;
  context(t,&x);
  (void)tb_main_stops(t,strip,data_or_empty(t->data),&x,g,target);
}
__attribute__((noinline)) static bool board_key(void *bv,TBTail *t,unsigned key,unsigned *open){
  const uint8_t *strip=strip_get();
  uint32_t now=stream_tick();
  TBPage pg;
  TBGroups g;
  unsigned mode;
  bool rec=side_groups(t,strip,&pg,&g,&mode),redraw=t->msg_ms!=0,main=on_main(t),autom=main_auto(t,strip);
  uint8_t target[TB_ML_STOPS_MAX];
  *open=TB_APP_NONE;
  TBSel s=tail_sel(t);
  uint8_t stop=t->stop;
  if(key==TB_KEY_HOLD)t->hold_ms=stamp();
  if(t->msg_ms){t->msg_ms=0;if(!t->launch_ms&&!t->edge)probe_cancel(t,3);}
  if(t->list)return list_key(bv,t,key,now,redraw);   /* stage 4b (B7) */
  if(t->edge&&strip){
    bool used=edge_key(bv,t,strip,key,now,open);
    if(!used&&redraw)rebuild_kept(bv,t);
    return used;
  }
  /* Stage 4b (B6): the hold setting. A 1 s hold at the page level (nothing selected, not on the last stop) with an app
   * remembered arms (the app opens at the release) or, with TB_HOLD_ON_RELEASE 0, opens it now; with nothing remembered
   * the hold goes back one level as built. Inside a selection, at an edge stop and in the list it is "back" as built. */
  if(key==TB_KEY_HOLD&&strip&&(strip[TB_REC_FLAGS]&TB_FLAG_HOLD_APP)&&s.level==TB_LV_PAGE&&!stop){
    unsigned app=tio_board_last_app();
    if(app){
      if(redraw)rebuild_kept(bv,t);
#if TB_HOLD_ON_RELEASE
      t->hold=TB_HOLD_ARMED;
      TLOG("[TurboBoard] hold armed app=%u page=%d layer=%u",app,t->page,(unsigned)t->layer);
#else
      hold_fire(bv,t,app);
#endif
      return true;
    }
  }
  /* Stage 4a (A6): a click on Main while a launch is watched opens nothing (stock's app list included), as on a side page
   * (review fix 4): a new record lands the board on Main with the watch kept. Stage 4b (manager, 4a difference 9 kept): this
   * holds for every Main, the hand-made grid included, at any level: the click selects nothing, opens nothing, enters no
   * second layer and fires no last stop. Steps and the hold go on. */
  if(main&&key==TB_KEY_CLICK&&t->launch_ms){
    if(redraw)rebuild_kept(bv,t);
    TLOG("[TurboBoard] launch busy app=main ms=%u",(unsigned)(now-t->launch_ms));
    return true;
  }
  /* Stage 4 combined (C6.1, C6.2): the automatic Main's stops are its drawn slot blocks (tb_auto_stops), grouped from their
   * rectangles (tb_rect_groups) in the header's mode; B5's click rule 1 asks whether there is one (in stage 4c alone the
   * click always opened the app list). Asked here only for a key that is not consumed above (the watched launch's click). */
  if(autom&&!t->edge&&!t->list)auto_stops(t,strip,&g,target);
  /* A fast turn inside a long selection moves several stops and halts at the last one, its slower last steps too (tkf_was_fast):
   * leaving the selection takes a new turn, after a pause. Page steps, the brightness stops and short selections never ask. Any
   * other key ends the turn. */
  const bool step=key==TB_KEY_NEXT||key==TB_KEY_PREV,fwd=key==TB_KEY_NEXT;
  unsigned go=1;
  if(step&&(stop||s.level!=TB_LV_PAGE)){
    go=knob_steps(t,key,now,tb_sel_stops(&s,stop,&g,main));
    if(t->data&&tkf_was_fast(&t->data->knob)&&tb_sel_leaves(&s,stop,&g,main,fwd)){if(redraw)rebuild_kept(bv,t);return true;}
  }else if(t->data)tkf_stop(&t->data->knob);
  TBDo d=main?tb_main_key(&s,&stop,&g,key):tb_sel_key(&s,&g,!rec,key);
  if(d.act==TB_DO_REDRAW&&go>1)tb_sel_more(&s,&g,fwd,go-1u);
  if(d.act==TB_DO_PAGE){
    int next=t->page+(key==TB_KEY_NEXT?1:-1);
    if(t->step_ms&&(uint32_t)(now-t->step_ms)<TIO_WHEEL_LOCK_PAGE_MS){if(redraw)rebuild_kept(bv,t);return true;}
    if(t->layer){
      /* Stage 4b (B4): one step left from the first second-layer page is Main (no edge stop, no settle lock); past the last
       * page the second layer's edge stop when beyond_l2 is set, else nothing. */
      if(next<1){t->layer=0;page_step(bv,t,0,now);TLOG("[TurboBoard] layer leave=step");return true;}
      if(next<=(int)tb_strip_l2_count(strip)){page_step(bv,t,next,now);return true;}
      if(tb_stop_type(beyond_kind(t,strip,TB_EDGE_RIGHT),beyond_arg(t,strip,TB_EDGE_RIGHT))!=TB_STOP_NONE){edge_enter(bv,t,strip,TB_EDGE_RIGHT,now);return true;}
      if(redraw)rebuild_kept(bv,t);
      return true;
    }
    if(next>=page_lo(strip)&&next<=page_hi(strip)){page_step(bv,t,next,now);return true;}
    /* Stage 3a: past the last page, the edge stop of that side when its beyond action is not "none". */
    unsigned edge=next<page_lo(strip)?TB_EDGE_LEFT:TB_EDGE_RIGHT;
    if(strip&&tb_stop_type(beyond_kind(t,strip,edge),beyond_arg(t,strip,edge))!=TB_STOP_NONE){edge_enter(bv,t,strip,edge,now);return true;}
    if(redraw)rebuild_kept(bv,t);
    return true;   /* the end: consumed, no wrap */
  }
  if(d.act==TB_DO_MAIN){   /* the hold at the page level of a side page or of the second layer: Main */
    if(t->layer)TLOG("[TurboBoard] layer leave=hold");
    t->layer=0;
    page_step(bv,t,0,now);
    return true;
  }
  if(d.act==TB_DO_LAST){
    /* Stage 4b (B5): rule 2, the second layer; rule 3, the stock app list: from the last stop the board opens it (as a tile
     * opens the list: the show that follows returns at the page level), from a Main without selectable blocks stock does,
     * exactly as before. */
    if(tb_strip_has_l2(strip)){t->layer=1;page_step(bv,t,1,now);TLOG("[TurboBoard] layer enter=click stop=%u",(unsigned)stop);return true;}
    if(!stop){if(redraw)rebuild_kept(bv,t);return false;}
    if(redraw)rebuild_kept(bv,t);
    if(t->launch_ms){TLOG("[TurboBoard] launch busy app=%u ms=%u",TB_APP_LIST,(unsigned)(now-t->launch_ms));return true;}
    *open=TB_APP_LIST;
    return true;
  }
  if(d.act==TB_DO_STOCK){if(redraw)rebuild_kept(bv,t);return false;}
  if(d.act==TB_DO_REDRAW){
    sel_store(t,&s);
    t->stop=stop;
    t->edge_level=0;   /* stage 3a: a quick action's level leaves the name row when the selection moves */
    rebuild_kept(bv,t);
    TLOG("[TurboBoard] sel page=%d level=%u group=%u item=%u stop=%u layer=%u key=%u t0=%u t1=%u",t->page,s.level,s.group,s.item,
         (unsigned)stop,(unsigned)t->layer,key,(unsigned)now,(unsigned)stream_tick());
    return true;
  }
  if(redraw)rebuild_kept(bv,t);
  if(d.act==TB_DO_OPEN&&autom){
    /* Stage 4 combined: an automatic Main's stop opens its target, with the side page's watched-launch rule. */
    unsigned app=d.block<g.total?target[d.block]:TB_APP_NONE,kind=tb_open_kind(app);
    if(app==TB_APP_NONE)return true;
    if(t->launch_ms&&kind!=TB_OPEN_ACTION&&kind!=TB_OPEN_SCHEDULE){TLOG("[TurboBoard] launch busy app=%u ms=%u",app,(unsigned)(now-t->launch_ms));return true;}
    *open=app;
    return true;
  }
  if(d.act==TB_DO_OPEN&&d.block<pg.n){
    TBBlock b=tb_block(&pg,d.block);
    /* Review fix 4: while a stock launch is watched, a click on a tile is consumed and opens nothing (Recorder and Captions
     * start work on open; a second open must not land on the first). Stage 4b: the schedule list opens nothing either. */
    unsigned app=tb_block_app(&b),kind=tb_open_kind(app);
    if(t->launch_ms&&kind!=TB_OPEN_ACTION&&kind!=TB_OPEN_SCHEDULE){TLOG("[TurboBoard] launch busy app=%u ms=%u",app,(unsigned)(now-t->launch_ms));return true;}
    *open=app;
  }
  return true;   /* TB_DO_NOTHING or TB_DO_OPEN */
}
/* board_key, then the open it asked for. */
static bool board_key_open(void *bv,TBTail *t,void *vm,unsigned key){
  unsigned app;
  TLOG("[TurboBoard] tid where=key key=%u tid=%d",key,td_gettid());
  /* Stage 4a (A6): a key that finds a new record is consumed and does nothing else (a click on Main included). */
  if(record_sync(bv,t,"key",true)){TLOG("[TurboBoard] key consumed=record key=%u",key);return true;}
  bool used=board_key(bv,t,key,&app);
  if(app!=TB_APP_NONE)launch(bv,t,vm,app);
  return used;
}
/* The board key hook's keys (section 4): the wheel and the 1 s hold while our view exists; the release is logged with the
 * time since the last 1 s hold and left to stock; every other key is stock's. */
static bool page_key(void *bv,void *event){
  TBTail *t=tb_tail(bv);
  if(!t||!t->root||!alive(bv)||!event||native_event_code(event)!=TIO_STOCK_EVENT_KEY)return false;
  unsigned key=native_event_key(event);
  if(key==TB_KEY_RELEASE){
    uint32_t ms=t->hold_ms?(uint32_t)(stream_tick()-t->hold_ms):0xffffffffu;
    TLOG("[TurboBoard] release ms_since_hold=%u hold=%u",(unsigned)ms,(unsigned)t->hold);
#if TB_HOLD_ON_RELEASE
    /* Stage 4b (B6): the release of an armed hold opens the remembered app (deferred to the probe), within 10 s. */
    if(t->hold==TB_HOLD_ARMED){
      if(record_sync(bv,t,"key",true))return true;   /* a new record clears the arm (A6) */
      if(ms<TB_HOLD_WAIT_MS){hold_fire(bv,t,tio_board_last_app());return true;}
      t->hold=TB_HOLD_IDLE;
    }
#endif
    return false;
  }
  /* Stage 4b (B6): a longer hold cancels the arm; stock keeps its meaning for those keys. */
  if((key==TB_KEY_HOLD3||key==TB_KEY_HOLD5||key==TB_KEY_HOLD8)&&t->hold==TB_HOLD_ARMED){
    t->hold=TB_HOLD_IDLE;
    TLOG("[TurboBoard] hold cancelled key=%u",key);
  }
  if(key==TB_KEY_HOLD)TLOG("[TurboBoard] page_key key=%u page=%d level=%u",key,t->page,t->sel_level);
  if(key!=TB_KEY_NEXT&&key!=TB_KEY_PREV&&key!=TB_KEY_HOLD)return false;
  return board_key_open(bv,t,board_vm(bv),key);   /* stage 3a: a wheel step at an edge stop can fire its action */
}

/* ---- patch-site entry points (v1) ---- */
/* Replaces exactly mov.w r0,#0x2c0 + BL operator new in ensureBoardView (8 bytes: bl + two nops). The caller resumes at
 * mov r6,r0 with its own NULL path. The block is the stock object plus the tail (TB_ALLOC_BYTES 0x330: 0x2c0 + the 112-byte
 * TBTail), pre-filled for the check. */
void *port_allocate_board(void){
  void *bv=port_stock_new(TB_TAIL_END);
  if(bv)tail_fill(bv);
  return bv;
}
/* Retargets the BL to the stock constructor; all five words are forwarded. The fill past the stock object is intact -> arm
 * the tail; otherwise the board stays plain stock. */
void *m8_hook_board_ctor(void *bv,uint32_t a,uint32_t b,uint32_t c,uint32_t d){
  stock_board_ctor(bv,a,b,c,d);
  if(TB_INJ(1)||!tail_fill_intact(bv)){trace(161,1);return bv;}
  if(!tb_guard_allow())return bv;   /* TMG23 boot guard (tb_guard.c): the board stays plain stock this boot */
  tail_arm(bv);
#if TIO_EMU_ONLY
  native_log(1,0,0,0,"[TurboBoard] %s",tb_notice);
#endif
  TLOG("[TurboBoard] event=%u result=%u",160u,0u);   /* the tail armed: a trace line (TB_TRACE only) */
  return bv;
}
/* BoardView::show: stock first, then our view over it, on the page it had unless the stock root is new (then Main). Returning
 * from the app list or an app comes here, so the board comes back on its page (v1's behaviour), at the page level: the
 * selection, a watched launch and the back-to-board flag end here (stage 2). */
void m8_hook_board_show(void *bv){
  stock_board_show(bv);
  TBTail *t=tb_tail(bv);
  void *parent=stock_root(bv);
  if(!t)return;
  /* Stage 4a (A5, A6): prepare (the only board path that may create the controller and load the files), then the sync; the
   * show goes on and builds below, which is the sync's rebuild. */
#if TB_CFG_EARLY_CONTROL
  tio_board_record_prepare();
#endif
  (void)record_sync(bv,t,"show",false);
  TLOG("[TurboBoard] tid where=show tid=%d serial=%u",td_gettid(),(unsigned)t->serial);
  /* from_board is cleared in every case, a dead stock root too. A refusal waiting for this show (review fix 3) is drawn
   * if the show comes within the message's 2 s of it. */
  uint8_t from=t->from_board;
  uint32_t refused=t->launch_ms;
  if(from)TLOG("[TurboBoard] show from_board=%u cleared",from);
  t->from_board=TB_FROM_BOARD_NONE;
  if(!alive(bv))return;
  /* Stage 3a, R3 (TB_KEEP_SEL_FOREIGN): only a launch the board made (opened) returns the board to the page level here; a
   * show for anything else (the return from an app the board did not open, the app list opened from Main) keeps the
   * selection. The edge stop is never a landing place: it ends at every show. */
  uint8_t opened=t->opened;
  t->opened=0;
  t->hold=TB_HOLD_IDLE;   /* stage 4b: an armed hold ends at a show */
  if(t->parent!=parent){t->page=0;t->layer=0;t->list=0;}   /* stage 4b: a new stock root: Main of the strip */
#if TB_KEEP_SEL_FOREIGN
  if(opened||t->parent!=parent)sel_clear(t);
  else{t->edge=0;t->edge_level=0;}
  if(opened)TLOG("[TurboBoard] show opened cleared");
#else
  (void)opened;
  sel_clear(t);
#endif
  probe_cancel(t,1);
  build(bv,data_get(t->list!=0),NULL,NULL);   /* stage 4b: with the list's copy while the list shows */
  if(from==TB_FROM_BOARD_REFUSED){
    uint32_t ms=stream_tick()-refused;
    if(refused&&ms<TB_MSG_MS&&t->root)show_refusal(bv,t);
    else if(refused)TLOG("[TurboBoard] refusal dropped ms=%u",(unsigned)ms);
    else TLOG("[TurboBoard] refusal dropped ms=-");   /* its time was already cleared (a page step, screen off, wake) */
  }
}
/* The BoardView key handler, after stock's Do Not Disturb overlay, wake and screen gates. Nonzero: the caller stops the event. */
bool m8_hook_board_event(void *bv,void *event){
  return page_key(bv,event)||stock_board_event(bv,event);
}
/* applyDashboardUpdate(out, manager, configDirty, layoutMask, dataMask): wraps stock and never touches stock's 12-byte result
 * record. Then, once our view has been built under the current stock root: reload the data; if it changed, update the page
 * in place (or rebuild it, section 7); re-cover either way. */
void *m8_hook_board_apply(void *out,void *vm,uint32_t dirty,uint32_t layout,uint32_t data){
  void *result=stock_board_apply(out,vm,dirty,layout,data);
  void *bv=ptr(vm,TB_STOCK_MANAGER_BOARD);
  TBTail *t=tb_tail(bv);
  if(t&&alive(bv)&&t->parent==stock_root(bv)){
    TLOG("[TurboBoard] tid where=apply tid=%d",td_gettid());
    (void)record_sync(bv,t,"apply",true);   /* stage 4a: first, before data_load; the hook goes on against the new root */
    TBData *d=data_get(t->list!=0);         /* stage 4b: the list's copy is renewed here while the list shows (B7) */
    if(!t->root)build(bv,d,NULL,NULL);
    else if(!d)cover(bv);
    else if(board_data_sig(d)==t->sig){data_free(d);cover(bv);}
    else update_data(bv,t,d);
  }
  return result;
}
/* Stage 2, the click site (section 4): replaces the stock view manager's call to its setState in the key handler. Stock
 * reaches it after all of its gates, with state 1 for a click in board state and state 0 for a hold in the app list (its
 * return word already set). A click in board state with our view goes to the board first; when the board used it, stock's
 * call is not made (the caller stops the event either way and reads no result). Everything else, state 0 always, is
 * forwarded untouched. With TB_CLICK_IN_VM_CHAIN the click is taken in tb_vm_event and this only forwards. */
void m8_hook_vm_set_state(void *vm,unsigned state){
#if !TB_CLICK_IN_VM_CHAIN
  if(state==TB_STOCK_MANAGER_STATE_LIST&&vm&&word(vm,TIO_STOCK_MANAGER_STATE)==TB_STOCK_STATE_BOARD){
    void *bv=ptr(vm,TB_STOCK_MANAGER_BOARD);
    TBTail *t=tb_tail(bv);
    bool view=t&&t->root&&alive(bv),used=view&&board_key_open(bv,t,vm,TB_KEY_CLICK);
    TLOG("[TurboBoard] vm_set_state state=%u view=%u used=%u",state,view?1u:0u,used?1u:0u);
    if(used)return;
  }else TLOG("[TurboBoard] vm_set_state state=%u view=- used=0",state);
#endif
  /* Review nit: the app-list hold (state 0) passing here means no TurboIO page took the hold, so a flag left by a page that
   * closed for another reason ends now; a page opened later from the app list then closes into the list as stock does. */
  if(state==TB_STOCK_STATE_BOARD&&vm){
    TBTail *t=tb_tail(ptr(vm,TB_STOCK_MANAGER_BOARD));
    if(t&&t->from_board){TLOG("[TurboBoard] vm_set_state from_board=%u cleared",t->from_board);t->from_board=TB_FROM_BOARD_NONE;}
  }
  nav_set_state(vm,state);
}
/* Stage 2, back to the board (section 7): after a TurboIO page handler, or the navigation page's own branch, consumed a 1 s
 * hold while the app list state holds and the board opened that page: clear the flag, store 1 in the view manager's return
 * word and set state 0, as stock does for a hold in the app list. The board's show hook then rebuilds the board on its page. */
void tb_page_hold(void *event,bool closed){
#if TB_BACK_TO_BOARD
  if(!event||native_event_code(event)!=TIO_STOCK_EVENT_KEY||native_event_key(event)!=TB_KEY_HOLD)return;
  void *vm=stream_event_user(event);
  if(!vm||word(vm,TIO_STOCK_MANAGER_STATE)!=TB_STOCK_MANAGER_STATE_LIST)return;
  TBTail *t=tb_tail(ptr(vm,TB_STOCK_MANAGER_BOARD));
  if(!t||t->from_board!=TB_FROM_BOARD_OPEN)return;
  /* Review fix 1: a hold the page used without closing (the camera waking the screen or cancelling its countdown, a My
   * apps sub-page going back) keeps the page and the flag. */
  if(!closed){TLOG("[TurboBoard] back_to_board kept=page_open");return;}
  t->from_board=0;
  *(volatile uint32_t *)((uint8_t *)vm+TIO_STOCK_MANAGER_RETURN_HOME)=1u;
  TLOG("[TurboBoard] back_to_board");
  nav_set_state(vm,TB_STOCK_STATE_BOARD);
#else
  (void)event;(void)closed;
#endif
}
#if TB_KEYS_IN_VM_CHAIN||TB_CLICK_IN_VM_CHAIN
/* Stock focus mode's overlay root (manager -> overlay -> LVGL root, as lock-v1/lock_native.c reads it), shown or not. The
 * Do Not Disturb check of the fallback click path: an approximation of stock's own gate (inferred). */
static bool dnd_overlay_up(void){
  void *m=tio_focus_manager,*o=ptr(m,TIO_STOCK_FOCUS_MGR_OVERLAY),*r=ptr(o,TIO_STOCK_FOCUS_OVERLAY_ROOT);
  return r&&!native_has_flag(r,TIO_STOCK_OBJ_FLAG_HIDDEN);
}
#endif
/* m8_hook_vm_event's chain entry. Off (default): false; the wheel and the hold reach m8_hook_board_event behind stock's
 * gates and the click reaches m8_hook_vm_set_state. TB_KEYS_IN_VM_CHAIN (owner decision D1, v1): the wheel and the hold
 * are taken here in board state. TB_CLICK_IN_VM_CHAIN (stage 2's click fallback): the click is taken here in board state.
 * Both only after three checks: the screen is on (focus_screen_on, stock's screen gate), no wake overlay, no Do Not
 * Disturb overlay; when any fails, or the board did not use the key (a click on Main), stock handles it. */
bool tb_vm_event(void *event){
#if TB_KEYS_IN_VM_CHAIN||TB_CLICK_IN_VM_CHAIN
  void *vm=stream_event_user(event);
  if(!vm||word(vm,TIO_STOCK_MANAGER_STATE)!=TB_STOCK_STATE_BOARD||native_event_code(event)!=TIO_STOCK_EVENT_KEY)return false;
  unsigned key=native_event_key(event);
  bool want=false;
#if TB_CLICK_IN_VM_CHAIN
  want=want||key==TB_KEY_CLICK;
#endif
#if TB_KEYS_IN_VM_CHAIN
  want=want||key==TB_KEY_NEXT||key==TB_KEY_PREV||key==TB_KEY_HOLD;
#endif
  if(!want)return false;
  if(!focus_screen_on()||native_wake_overlay()||dnd_overlay_up())return false;
  void *bv=ptr(vm,TB_STOCK_MANAGER_BOARD);
  TBTail *t=tb_tail(bv);
  if(!t||!t->root||!alive(bv))return false;
  bool used=board_key_open(bv,t,vm,key);
  TLOG("[TurboBoard] vm_chain key=%u used=%u",key,used?1u:0u);
  if(!used)return false;
  nav_stop_event(event);
  return true;
#else
  (void)event;
  return false;
#endif
}
