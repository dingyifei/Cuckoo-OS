/* EMU-ONLY board system, stage 1 (emulator only, never a release, never a device): the pager, a side page's status row and
 * one draw function per block kind, by rectangle size (BUILD-STAGE1.md sections 5 and 6). Positions come from tb_layout.h;
 * every text is a 24 px pixel-table label placed at a computed x (no LVGL alignment). Stage 1 draws the kinds its strip uses
 * (shortcut tiles in a 2x4 cell, the to-do and schedule lists in a 1x2 cell); the other kinds come with later stages and draw
 * nothing yet. */
#include "board.h"
#include "tb_icons.h"
#include "../common-v1/tio_ui.h"
#include "../common-v1/tio_text.h"
#if !TIO_EMU_ONLY
#error "board-emu-v2 is EMU-ONLY: build.py defines TIO_EMU_ONLY=1 only for an emuOnly tree; a release tree must not compile it"
#endif

/* The pager (every page): one mark per page of the strip, the current one high, the others track. No arrow heads in stage 1. */
void tb_pager(TBCur *c,const uint8_t *strip,int page){
  int nl=strip[TB_REC_NLEFT],nr=strip[TB_REC_NRIGHT];
  if(nl>-TB_PAGE_MIN)nl=-TB_PAGE_MIN;
  if(nr>TB_PAGE_MAX)nr=TB_PAGE_MAX;
  for(int p=-nl;p<=nr;p++){
    int w,x=tb_pager_x(nl,nr,p,&w);
    (void)tb_box(c,x,TB_PAGER_Y,w,TB_PAGER_DOT,p==page?TIO_LENS_HIGH:TIO_LENS_TRACK,true);
  }
}
static unsigned title_key(unsigned title){
  return title==TB_TITLE_TOOLS?TT_BOARD_TOOLS:title==TB_TITLE_TODAY?TT_BOARD_TODAY:TT_COUNT;
}
/* A side page's status row: the title at x 40 (at most 180 px), the time right-aligned to x 500, both mid. */
void tb_status_side(TBTail *t,TBCur *c,const TBPage *pg,const TBCtx *x){
  char hhmm[6];
  if(pg->title!=TB_TITLE_NONE)(void)tb_text_fit(c,TB_CORE_X0,TB_STATUS_Y,TB_TITLE_W,TIO_LENS_MID,tb_str(title_key(pg->title),x->lang));
  if(pg->status==TB_STATUS_TIME){
    tb_clock_text(hhmm,x->now);
    t->clock=tb_label(c,TB_CORE_X1-tb_text_px(hhmm),TB_STATUS_Y,TB_TIME_W,TIO_LENS_MID,hhmm);
  }
}
/* Shortcut tile, 2x4 cell (106 x 74): the icon at (x+41, y+7), mid; its name centred in (x, y+37, 106, 28), high. An icon is
 * one character of the lat24 run at U+E000 (tb_icons.h); its 24x24 cell is the label's line box, so the label goes at the
 * icon's top-left. */
static void tile(TBCur *c,const TBBlock *b,const TBRect *r,const TBCtx *x){
  static const char *const icon[TB_APPS]={"",TB_ICON_MIC_U8,TB_ICON_CAPTIONS_U8,TB_ICON_ASSIST_U8,TB_ICON_PROMPTER_U8,
                                          TB_ICON_FOCUS_U8,TB_ICON_NAVIGATE_U8,TB_ICON_MUSIC_U8,TB_ICON_CAMERA_U8};
  char label[TB_TXT];
  unsigned app=b->arg<TB_APPS?b->arg:TB_APP_NONE;
  if(app==TB_APP_NONE)return;
  TBRect ir=tb_tile_icon(*r),lr=tb_tile_label(*r);
  (void)tb_label(c,ir.x,ir.y,TB_ICON_PX,TIO_LENS_MID,icon[app]);
  int w=tb_fit(tb_str(TT_BOARD_APP_RECORDER+app-TB_APP_RECORDER,x->lang),lr.w,label,sizeof label);
  (void)tb_label(c,lr.x+(lr.w-w)/2,lr.y,w,TIO_LENS_HIGH,label);
}
_Static_assert(TT_BOARD_APP_CAMERA-TT_BOARD_APP_RECORDER==TB_APP_CAMERA-TB_APP_RECORDER,
               "tile names follow the app ids");
/* The list title ("To-do 4"), mid, at y+4. */
static void list_title(TBCur *c,const TBRect *r,unsigned key,uint32_t n,const TBCtx *x){
  char s[TB_TXT];
  (void)tb_count_text(s,sizeof s,tb_str(key,x->lang),n);
  (void)tb_text_fit(c,r->x,r->y+TB_LIST_TITLE_DY,r->w,TIO_LENS_MID,s);
}
/* To-do list, 1x2 cell and up (224 x 156): title, then up to three rows: a 4x4 square at (x+2, row+12) mid and the title at
 * x+16 (at most w-16 px), high. Empty: "No to-dos", mid, at y+44. */
static void todo_list(TBCur *c,const TBRect *r,const TBData *d,const TBCtx *x){
  list_title(c,r,TT_BOARD_TODO,d->todoN,x);
  if(!d->todoN){(void)tb_text_fit(c,r->x,r->y+TB_LIST_ROW0_DY,r->w,TIO_LENS_MID,tb_str(TT_BOARD_NO_TODOS,x->lang));return;}
  for(uint32_t i=0;i<d->todoN&&i<TB_LIST_ROWS;i++){
    int y=r->y+TB_LIST_ROW0_DY+TB_LIST_PITCH*(int)i;
    (void)tb_box(c,r->x+TB_LIST_MARK_DX,y+TB_TODO_MARK_DY,TB_TODO_MARK,TB_TODO_MARK,TIO_LENS_MID,true);
    (void)tb_text_fit(c,r->x+TB_LIST_TODO_DX,y,r->w-TB_LIST_TODO_DX,TIO_LENS_HIGH,d->todo[i]);
  }
}
/* Schedule list, 1x2 cell and up: title, then the first three events in the snapshot's order: the start time at x (60 px),
 * mid (empty for a whole-day event), the title at x+72 (at most w-72 px), high, or mid for a "tomorrow" event. Empty:
 * "No events". */
static void sched_list(TBCur *c,const TBRect *r,const TBData *d,const TBCtx *x){
  list_title(c,r,TT_BOARD_SCHEDULE,d->schedN,x);
  if(!d->schedN){(void)tb_text_fit(c,r->x,r->y+TB_LIST_ROW0_DY,r->w,TIO_LENS_MID,tb_str(TT_BOARD_NO_EVENTS,x->lang));return;}
  for(uint32_t i=0;i<d->schedN&&i<TB_LIST_ROWS;i++){
    const TBEventTime *e=&d->times[i];
    int y=r->y+TB_LIST_ROW0_DY+TB_LIST_PITCH*(int)i;
    TBTm st;
    char hhmm[6];
    tb_gmtime(tb_local(e->start,e->offset),&st);
    tb_event_time_text(hhmm,e,&st);
    (void)tb_label(c,r->x,y,TB_LIST_TIME_W,TIO_LENS_MID,hhmm);
    (void)tb_text_fit(c,r->x+TB_LIST_EVENT_DX,y,r->w-TB_LIST_EVENT_DX,tb_tomorrow(e,&st,&x->today)?TIO_LENS_MID:TIO_LENS_HIGH,
                      tb_event_title(d,i));
  }
}
void tb_block_draw(TBCur *c,const TBBlock *b,const TBRect *r,const TBData *d,const TBCtx *x){
  switch(b->type){
    case TB_BLK_SHORTCUT: tile(c,b,r,x); break;
    case TB_BLK_TODO_LIST: todo_list(c,r,d,x); break;
    case TB_BLK_SCHED_LIST: sched_list(c,r,d,x); break;
    default: break;   /* clock, date, battery, next event, top to-do, weather, count, quick action: later stages */
  }
}
/* A side page's blocks on its grid (the grid engine: tb_span), in record order. update: change the existing labels' texts
 * (same counts, so the same objects in the same order). Tiles carry no data and are skipped when updating. */
void tb_side_page(TBTail *t,TBCur *c,const TBPage *pg,const TBData *d,const TBCtx *x,bool update){
  (void)t;
  for(unsigned i=0;i<pg->n;i++){
    TBBlock b=tb_block(pg,i);
    TBRect r;
    if(!tb_span(pg->grid,b.row,b.col,b.rows,b.cols,&r))continue;
    if(update&&b.type==TB_BLK_SHORTCUT){
      /* skip the tile's two labels (icon, name) without touching them: exactly what tile() makes */
      if(b.arg>TB_APP_NONE&&b.arg<TB_APPS)c->k+=2u;
      continue;
    }
    /* Every other kind goes through tb_block_draw in both modes, so the build and the update walk the same objects (an
     * action block, a later stage's, makes none in either). */
    tb_block_draw(c,&b,&r,d,x);
  }
}
