/* EMU-ONLY board system, stages 1 and 2 (emulator only, never a release, never a device): the pager, a side page's status row
 * and one draw function per block kind, by rectangle size (BUILD-STAGE1.md sections 5 and 6; BUILD-STAGE2.md section 6:
 * the full and name-row frames, the wide and icon-only tile shapes, the selection levels, caret and group bar, the name row
 * and "Did not open"). Positions come from tb_layout.h;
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

/* The pager (every page): one mark per page of the strip, the current one high, the others track, at y (30 under a status
 * row, 26 under a name row, 16 on a full-frame page). Stage 3a (A5): an arrow head (chev-left / chev-right, 6x10) at each
 * side whose beyond action is not "none", at track; on an edge stop (edge: its side) that side's arrow head is high and no
 * page mark is the current one. */
void tb_pager(TBCur *c,const uint8_t *strip,int page,int y,unsigned edge){
  int nl=strip[TB_REC_NLEFT],nr=strip[TB_REC_NRIGHT];
  if(nl>-TB_PAGE_MIN)nl=-TB_PAGE_MIN;
  if(nr>TB_PAGE_MAX)nr=TB_PAGE_MAX;
  for(int p=-nl;p<=nr;p++){
    int w,x=tb_pager_x(nl,nr,p,&w);
    (void)tb_box(c,x,y,w,TB_PAGER_DOT,p==page&&!edge?TIO_LENS_HIGH:TIO_LENS_TRACK,true);
  }
  /* Stage 4a: a head only where the side has an edge stop (tb_stop_type): the same as "kind not none" for kinds 1 to 4; the
   * dial (kind 5) has no stop in 4a and so no head. */
  if(tb_stop_type(strip[TB_REC_BEYOND_L],strip[TB_REC_BEYOND_L+1])!=TB_STOP_NONE)
    (void)tb_label_in(c,tb_chev_left_x(nl,nr),y-TB_CHEV_DY,TB_CHEV_W,TB_CHEV_H,edge==TB_EDGE_LEFT?TIO_LENS_HIGH:TIO_LENS_TRACK,
                      TB_MARK_CHEV_LEFT_U8,NULL);
  if(tb_stop_type(strip[TB_REC_BEYOND_R],strip[TB_REC_BEYOND_R+1])!=TB_STOP_NONE)
    (void)tb_label_in(c,tb_chev_right_x(nl,nr),y-TB_CHEV_DY,TB_CHEV_W,TB_CHEV_H,edge==TB_EDGE_RIGHT?TIO_LENS_HIGH:TIO_LENS_TRACK,
                      TB_MARK_CHEV_RIGHT_U8,NULL);
}
unsigned tb_page_frame(const TBPage *pg){
  TBGridDef g;
  return tb_grid_def(pg->grid,&g)?g.frame:TB_FRAME_STATUS;
}
static uint32_t level_color(unsigned l){return l==TB_LVL_FULL?TIO_LENS_FULL:l==TB_LVL_HIGH?TIO_LENS_HIGH:TIO_LENS_MID;}
static unsigned title_key(unsigned title){
  static const uint16_t key[TB_TITLES]={TT_COUNT,TT_BOARD_TOOLS,TT_BOARD_TODAY,TT_BOARD_QUICK,TT_BOARD_APPS,TT_BOARD_MEDIA,
                                        TT_BOARD_WORK,TT_BOARD_HOME,TT_BOARD_MORE};   /* stage 4b (B8a): titles 5 to 8 */
  return title<TB_TITLES?key[title]:TT_COUNT;
}
/* A tile's name and icon, by target (an app id, or a quick action: stage 3a). My apps has the `recent` icon (stage 3a). The
 * two test tiles (test strip only) have plain Latin names in both languages. */
static unsigned app_name_key(unsigned app){
  static const uint16_t key[TB_TARGETS]={TT_COUNT,TT_BOARD_APP_RECORDER,TT_BOARD_APP_CAPTIONS,TT_BOARD_APP_ASSIST,
    TT_BOARD_APP_PROMPTER,TT_BOARD_APP_FOCUS,TT_BOARD_APP_NAVIGATE,TT_BOARD_APP_MUSIC,TT_BOARD_APP_CAMERA,TT_BOARD_TODO,
    TT_BOARD_APP_MEMORY,TT_BOARD_APP_MAPS,TT_BOARD_APP_MYAPPS,TT_BOARD_APPS,
#if TB_TEST_STRIP
    TT_COUNT,TT_COUNT,
#endif
    TT_BOARD_DIMMER,TT_BOARD_BRIGHTER};
  return app<TB_TARGETS?key[app]:TT_COUNT;
}
const char *tb_target_name(unsigned app,unsigned lang){
#if TB_TEST_STRIP
  if(app==TB_APP_TEST_MISSING)return "Missing";
  if(app==TB_APP_TEST_LATE)return "Late";
#endif
  return tb_str(app_name_key(app),lang);
}
static const char *app_icon(unsigned app){
  static const char *const icon[TB_TARGETS]={"",TB_ICON_MIC_U8,TB_ICON_CAPTIONS_U8,TB_ICON_ASSIST_U8,TB_ICON_PROMPTER_U8,
    TB_ICON_FOCUS_U8,TB_ICON_NAVIGATE_U8,TB_ICON_MUSIC_U8,TB_ICON_CAMERA_U8,TB_ICON_TODO_U8,TB_ICON_MEMORY_U8,TB_ICON_MAP_U8,
    TB_ICON_RECENT_U8,TB_ICON_APPS_U8,
#if TB_TEST_STRIP
    TB_ICON_LINK_LOST_U8,TB_ICON_PROMPTER_U8,
#endif
    TB_ICON_SUN_U8,TB_ICON_SUN_U8};
  return app<TB_TARGETS?icon[app]:"";
}
/* The block drawn as the selected item, or -1. */
static int sel_block(const TBCtx *x){
  int pos=x->grp?tb_sel_item_pos(&x->sel,x->grp):-1;
  return pos<0?-1:x->grp->block[pos];
}
/* A side page's status row (status and name-row frames; a full-frame page has none): the left label at x 40 (at most
 * 180 px) and the time right-aligned to x 500. The left label is the page title (mid); on a name-row page with an item
 * selected, that item's name (full; a hanzi name high); while "Did not open" shows, the message (high). */
void tb_status_side(TBTail *t,TBCur *c,const TBPage *pg,const TBCtx *x){
  char hhmm[6];
  int y=tb_frame_label_y(tb_page_frame(pg)),item=sel_block(x);
  if(y<0)return;
  if(x->msg)(void)tb_text_fit(c,TB_CORE_X0,y,TB_TITLE_W,TIO_LENS_HIGH,tb_str(TT_BOARD_NOT_OPEN,x->lang));
  else if(tb_page_frame(pg)==TB_FRAME_NAME&&item>=0&&(unsigned)item<pg->n){
    TBBlock b=tb_block(pg,(unsigned)item);
    unsigned app=tb_block_app(&b);
    char lv[TB_TXT];
    const char *name=tb_target_name(app,x->lang);
    /* Stage 3a: after a quick-action click, "Brightness 6/17" in place of the tile's name until the selection moves. */
    if(x->bright&&tb_open_kind(app)==TB_OPEN_ACTION){
      tb_level_text(lv,sizeof lv,tb_str(TT_BOARD_BRIGHTNESS,x->lang),x->bright,TB_BRIGHT_MAX);
      /* "Brightness 10/17" and up is 192 px, past the 180 px left label (the pager's arrow head starts at x 220): the
       * level then goes without "/17" ("Brightness 12"), rather than being cut to "Brightness 1…". */
      if(tb_text_px(lv)>TB_TITLE_W){size_t k=tb_put(lv,0,sizeof lv,tb_str(TT_BOARD_BRIGHTNESS,x->lang));k=tb_put(lv,k,sizeof lv," ");(void)tb_put_uint(lv,k,sizeof lv,x->bright);}
      name=lv;
    }
    (void)tb_text_fit(c,TB_CORE_X0,y,TB_TITLE_W,level_color(tb_name_level(TB_ST_ITEM,name)),name);
  }
#if TB_NAME_ROW_EMPTY
  /* Stage 3a, R2: on a name-row page, empty while a column (a group of two or more) is selected and no item. */
  else if(tb_page_frame(pg)==TB_FRAME_NAME&&x->grp&&tb_sel_group_mark(&x->sel,x->grp)){}
#endif
  else if(pg->title!=TB_TITLE_NONE)(void)tb_text_fit(c,TB_CORE_X0,y,TB_TITLE_W,TIO_LENS_MID,tb_str(title_key(pg->title),x->lang));
  if(TB_STATUS_LABEL(pg->status)==TB_STATUS_TIME){
    tb_clock_text(hhmm,x->now);
    t->clock=tb_label(c,TB_CORE_X1-tb_text_px(hhmm),y,TB_TIME_W,TIO_LENS_MID,hhmm);
  }
}
/* Shortcut tile, by cell size (tb_tile_shape): the icon (one character of the lat24 run at U+E000, tb_icons.h, its 24x24 cell
 * being the label's line box, so the label goes at the icon's top-left) and the name, at the levels of its selection state.
 * The 2x4 name is centred in (x, y+37, 106, 28); the wide name starts at x+34 (at most 190 px); an icon-only tile has no
 * name. On a full-frame page "Did not open" replaces the selected tile's own name, at high. Returns the objects made. */
static unsigned tile_objects(const TBRect *r){return tb_tile_shape(*r).named?2u:1u;}
static void tile(TBCur *c,const TBBlock *b,const TBRect *r,const TBCtx *x,unsigned st,bool msg){
  char label[TB_TXT];
  unsigned app=tb_block_app(b);
  if(app==TB_APP_NONE||!tb_is_tile(b->type))return;
  TBTileShape sh=tb_tile_shape(*r);
  (void)tb_label(c,sh.icon.x,sh.icon.y,TB_ICON_PX,level_color(tb_icon_level(st)),app_icon(app));
  if(!sh.named)return;
  const char *name=msg?tb_str(TT_BOARD_NOT_OPEN,x->lang):tb_target_name(app,x->lang);
  uint32_t color=msg?TIO_LENS_HIGH:level_color(tb_name_level(st,name));
  int w=tb_fit(name,sh.name.w,label,sizeof label);
  (void)tb_label(c,sh.centred?sh.name.x+(sh.name.w-w)/2:sh.name.x,sh.name.y,sh.centred?w:sh.name.w,color,label);
}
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
    case TB_BLK_SHORTCUT: case TB_BLK_ACTION: tile(c,b,r,x,TB_ST_REST,false); break;
    case TB_BLK_TODO_LIST: todo_list(c,r,d,x); break;
    case TB_BLK_SCHED_LIST: sched_list(c,r,d,x); break;
    case TB_BLK_CLOCK: tb_clock_block(c,b,r,x); break;   /* stage 3b (tb_clock.c) */
    default: break;   /* date, battery, next event, top to-do, weather, count: later stages */
  }
}
/* The selection marks, drawn after every block (so a data update's walk over the blocks never reaches them): the caret
 * (24 x 3, full) under the selected tile, or the group's bar (full) while a group of two or more is selected and no item.
 * The to-do list block, the only selectable block on its page in this strip, is never drawn selected (N3); a list block
 * selected on another page would get no mark (none is specified). */
static void marks(TBCur *c,const TBPage *pg,const TBCtx *x){
  int item=sel_block(x);
  if(item>=0&&(unsigned)item<pg->n){
    TBBlock b=tb_block(pg,(unsigned)item);
    TBRect r;
    if(tb_is_tile(b.type)&&tb_span(pg->grid,b.row,b.col,b.rows,b.cols,&r)){
      TBRect k=tb_tile_shape(r).caret;
      (void)tb_box(c,k.x,k.y,k.w,k.h,TIO_LENS_FULL,true);
    }
    return;
  }
  if(!x->grp||!tb_sel_group_mark(&x->sel,x->grp))return;
  TBBlock b=tb_block(pg,x->grp->block[x->grp->start[x->sel.group]]);
  TBRect cell,k;
  if(x->mode==TB_SEL_ROW){if(!tb_span(pg->grid,b.row,0,1,1,&cell))return;k=tb_row_bar(cell);}
  else{if(!tb_span(pg->grid,0,b.col,1,1,&cell))return;k=tb_column_bar(cell);}
  (void)tb_box(c,k.x,k.y,k.w,k.h,TIO_LENS_FULL,true);
}
/* A side page's blocks on its grid (the grid engine: tb_span), in record order, then the selection marks. update: change
 * the existing labels' texts (same counts, so the same objects in the same order); tiles carry no data and are skipped
 * when updating, by exactly the objects tile() made. */
void tb_side_page(TBTail *t,TBCur *c,const TBPage *pg,const TBData *d,const TBCtx *x,bool update){
  (void)t;
  int item=sel_block(x);
  bool full=tb_page_frame(pg)==TB_FRAME_FULL;
  for(unsigned i=0;i<pg->n;i++){
    TBBlock b=tb_block(pg,i);
    TBRect r;
    if(!tb_span(pg->grid,b.row,b.col,b.rows,b.cols,&r))continue;
    if(tb_is_tile(b.type)){
      if(update){if(tb_block_app(&b)!=TB_APP_NONE)c->k+=tile_objects(&r);continue;}
      tile(c,&b,&r,x,tb_block_state(&x->sel,x->grp,i),x->msg&&full&&(int)i==item);
      continue;
    }
    /* Every other kind goes through tb_block_draw in both modes, so the build and the update walk the same objects. */
    tb_block_draw(c,&b,&r,d,x);
  }
  if(!update)marks(c,pg,x);
}

/* ---- stage 3a: the edge stops (BUILD-STAGE3.md A5) ---- */
/* The 48 px icon (the 4x table, its own font object, listed with the root's clock fonts and freed with the root): its label
 * is t->batt_icon, and tb_clocks_release moves it off the font before the font is freed. When the font cannot be made, the
 * icon is left out. */
static void icon48(TBTail *t,TBCur *c,int x,int y,uint32_t color,const char *icon){
  const void *f=tb_icon48_font(t);
  if(!f){c->ok=false;return;}
  t->batt_icon=tb_label_in(c,x,y,TB_ICON48,TB_ICON48,color,icon,(void *)f);
  tb_icon48_used(t,t->batt_icon);
}
/* A text centred in the core at y (fit to the core's width). */
static void centred(TBCur *c,int y,uint32_t color,const char *s){
  char fit[TB_TXT+4];
  int w=tb_fit(s,TB_CORE_W,fit,sizeof fit);
  (void)tb_label(c,tb_core_centre_x(w),y,w,color,fit);
}
/* The edge stop of t->edge over the pager (drawn by the caller): no status row, no title, no time. */
void tb_edge_page(TBTail *t,TBCur *c,const uint8_t *strip,const TBCtx *x){
  unsigned side=x->edge,kind=strip[side==TB_EDGE_LEFT?TB_REC_BEYOND_L:TB_REC_BEYOND_R];
  unsigned arg=strip[(side==TB_EDGE_LEFT?TB_REC_BEYOND_L:TB_REC_BEYOND_R)+1],stop=tb_stop_type(kind,arg);
  int ax=side==TB_EDGE_LEFT?TB_EDGE_ARROW_LX:TB_EDGE_ARROW_RX;
  const char *arrow=side==TB_EDGE_LEFT?TB_MARK_EDGE_LEFT_U8:TB_MARK_EDGE_RIGHT_U8;
  if(stop==TB_STOP_BRIGHT){
    char lv[8];
    const char *label=tb_str(TT_BOARD_BRIGHTNESS,x->lang);
    int level=x->bright;   /* 0: unknown (stock's getter read outside 1..17): "--/17" and no fill (fix round 1) */
    /* During an OTA the hint is not drawn (steps change nothing); the level and the bar still are. */
    if(!x->ota)centred(c,TB_EDGE_HINT_Y,TIO_LENS_HIGH,tb_str(kind==TB_BEYOND_DOWN?TT_BOARD_EDGE_DIM:TT_BOARD_EDGE_BRIGHTEN,x->lang));
    icon48(t,c,TB_EDGE_SUN_X,TB_EDGE_SUN_Y,TIO_LENS_HIGH,TB_ICON_SUN_U8);
    int lw=tb_text_px(label),vx=TB_EDGE_LABEL_X+lw+TB_EDGE_GAP;
    (void)tb_label(c,TB_EDGE_LABEL_X,TB_EDGE_LABEL_Y,lw,TIO_LENS_HIGH,label);
    if(level)tb_level_text(lv,sizeof lv,"",(unsigned)level,TB_BRIGHT_MAX);
    else{size_t k=tb_put(lv,0,sizeof lv,"--/");(void)tb_put_uint(lv,k,sizeof lv,TB_BRIGHT_MAX);}
    int vw=tb_text_px(lv);
    (void)tb_label(c,vx,TB_EDGE_LABEL_Y,vw,TIO_LENS_FULL,lv);
    (void)tb_bar(c,TB_EDGE_LABEL_X,TB_EDGE_BAR_Y,TB_BAR_W,TB_EDGE_BAR_H,TB_EDGE_BAR_R,TIO_LENS_TRACK);
    if(level)(void)tb_bar(c,TB_EDGE_LABEL_X,TB_EDGE_BAR_Y,tb_bar_fill(level),TB_EDGE_BAR_H,TB_EDGE_BAR_R,TIO_LENS_FULL);
    if(x->autob){   /* TB_BRIGHT_AUTO_HINT only (board.c sets autob) */
      const char *a=tb_str(TT_BOARD_AUTO,x->lang);
      (void)tb_label(c,vx+vw+TB_EDGE_GAP,TB_EDGE_LABEL_Y,tb_text_px(a),TIO_LENS_MID,a);
      centred(c,TB_EDGE_AUTO_Y,TIO_LENS_MID,tb_str(TT_BOARD_AUTO_HOLDS,x->lang));
    }
    (void)tb_label_in(c,ax,TB_EDGE_ARROW_Y,TB_EDGE_ARROW_W,TB_EDGE_ARROW_H,TIO_LENS_HIGH,arrow,NULL);
    return;
  }
  if(stop==TB_STOP_NONE)return;
  unsigned app=tb_beyond_app(kind,arg);
  bool click=stop==TB_STOP_CLICK;
  const char *name=tb_target_name(app,x->lang);
  centred(c,TB_EDGE_HINT_Y,TIO_LENS_HIGH,tb_str(click?TT_BOARD_EDGE_CLICK:TT_BOARD_EDGE_OPEN,x->lang));
  icon48(t,c,TB_EDGE_ICON_X,click?TB_EDGE_CLICK_ICON_Y:TB_EDGE_OPEN_ICON_Y,TIO_LENS_HIGH,app_icon(app));
  centred(c,click?TB_EDGE_CLICK_NAME_Y:TB_EDGE_OPEN_NAME_Y,level_color(tb_name_level(TB_ST_ITEM,name)),name);
  /* Turning further does nothing at a click-only stop: its arrow head is mid. */
  (void)tb_label_in(c,ax,TB_EDGE_ARROW_Y,TB_EDGE_ARROW_W,TB_EDGE_ARROW_H,click?TIO_LENS_MID:TIO_LENS_HIGH,arrow,NULL);
}
