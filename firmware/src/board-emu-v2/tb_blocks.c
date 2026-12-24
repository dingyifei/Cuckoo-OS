/* Board system: the pager, a side page's status row
 * and one draw function per block kind, by rectangle size:
 * the full and name-row frames, the wide and icon-only tile shapes, the selection levels, caret and group bar, the name row
 * and "Did not open". Positions come from tb_layout.h;
 * every text is a 24 px pixel-table label placed at a computed x (no LVGL alignment).
 *
 * Also here:
 *
 * The second layer's pager, the dial's direction from its side, a hand-made
 * Main's last stop (status row, name row, plate), the selected data blocks' levels and caret, the date, battery, next
 * event, top to-do, weather and notification count blocks, and the schedule's own list. */
#include "board.h"
#include "tb_icons.h"
#include "tb_live.h"                         /* the weather block's icon, Fahrenheit and value text */
#include "../common-v1/tio_ui.h"
#include "../common-v1/tio_text.h"
#include "../global-remote-v1/lang_flag.h"   /* TLG_ZH (the date block's short form) */
#if !TIO_BOARD
#error "board-emu-v2 is the board system: firmware_profile.h TIO_BOARD 1 compiles it"
#endif

/* The pager (every page): one mark per page of the strip, the current one high, the others track, at y (30 under a status
 * row, 26 under a name row, 16 on a full-frame page). An arrow head (chev-left / chev-right, 6x10) at each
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
  /* A head only where the side has an edge stop (tb_stop_type): every kind but "none" (the dial, kind 5, too). */
  if(tb_stop_type(strip[TB_REC_BEYOND_L],strip[TB_REC_BEYOND_L+1])!=TB_STOP_NONE)
    (void)tb_icon_label(c,tb_chev_left_x(nl,nr),y-TB_CHEV_DY,TB_CHEV_W,TB_CHEV_H,edge==TB_EDGE_LEFT?TIO_LENS_HIGH:TIO_LENS_TRACK,
                      TB_MARK_CHEV_LEFT_U8);
  if(tb_stop_type(strip[TB_REC_BEYOND_R],strip[TB_REC_BEYOND_R+1])!=TB_STOP_NONE)
    (void)tb_icon_label(c,tb_chev_right_x(nl,nr),y-TB_CHEV_DY,TB_CHEV_W,TB_CHEV_H,edge==TB_EDGE_RIGHT?TIO_LENS_HIGH:TIO_LENS_TRACK,
                      TB_MARK_CHEV_RIGHT_U8);
}
/* The second layer's pager, centred on x 270 at y: the up arrow head (track), the first page as the double bar,
 * each further page a 4x4 dot at a 12 px pitch, the current one high and the rest track (none current on the edge stop),
 * and the right arrow head when the second layer has an edge stop (high on it). */
void tb_pager_l2(TBCur *c,const uint8_t *strip,int page,int y,unsigned edge){
  int n=(int)tb_strip_l2_count(strip),w;
  if(n<1)return;
  (void)tb_icon_label(c,tb_pager_x(0,n-1,0,&w)-TB_CHEV_UP_DX,y-TB_CHEV_UP_DY,TB_CHEV_UP_W,TB_CHEV_UP_H,TIO_LENS_TRACK,TB_MARK_CHEV_UP_U8);
  for(int q=1;q<=n;q++){
    int x=tb_pager_x(0,n-1,q-1,&w);
    uint32_t col=q==page&&!edge?TIO_LENS_HIGH:TIO_LENS_TRACK;
    if(q==1)(void)tb_icon_label(c,x,y-TB_LAYER_BAR_DY,TB_LAYER_BAR_W,TB_LAYER_BAR_H,col,TB_MARK_LAYER_BAR_U8);
    else (void)tb_box(c,x,y,w,TB_PAGER_DOT,col,true);
  }
  if(tb_stop_type(strip[TB_REC_BEYOND_L2],strip[TB_REC_BEYOND_L2+1])!=TB_STOP_NONE)
    (void)tb_icon_label(c,tb_chev_right_x(0,n-1),y-TB_CHEV_DY,TB_CHEV_W,TB_CHEV_H,edge==TB_EDGE_RIGHT?TIO_LENS_HIGH:TIO_LENS_TRACK,
                      TB_MARK_CHEV_RIGHT_U8);
}
unsigned tb_page_frame(const TBPage *pg){
  TBGridDef g;
  return tb_grid_def(pg->grid,&g)?g.frame:TB_FRAME_STATUS;
}
static uint32_t level_color(unsigned l){return l==TB_LVL_FULL?TIO_LENS_FULL:l==TB_LVL_HIGH?TIO_LENS_HIGH:TIO_LENS_MID;}
static unsigned title_key(unsigned title){
  static const uint16_t key[TB_TITLES]={TT_COUNT,TT_BOARD_TOOLS,TT_BOARD_TODAY,TT_BOARD_QUICK,TT_BOARD_APPS,TT_BOARD_MEDIA,
                                        TT_BOARD_WORK,TT_BOARD_HOME,TT_BOARD_MORE};   /* titles 5 to 8 */
  return title<TB_TITLES?key[title]:TT_COUNT;
}
/* A tile's name and icon, by target (an app id, or a quick action). My apps has the `recent` icon. The
 * two test tiles (test strip only) have plain Latin names in both languages. */
static unsigned app_name_key(unsigned app){
  static const uint16_t key[TB_TARGETS]={TT_COUNT,TT_BOARD_APP_RECORDER,TT_BOARD_APP_CAPTIONS,TT_BOARD_APP_ASSIST,
    TT_BOARD_APP_PROMPTER,TT_BOARD_APP_FOCUS,TT_BOARD_APP_NAVIGATE,TT_BOARD_APP_MUSIC,TT_BOARD_APP_CAMERA,TT_BOARD_TODO,
    TT_BOARD_APP_MEMORY,TT_BOARD_APP_MAPS,TT_BOARD_APP_MYAPPS,TT_BOARD_APPS,
#if TB_TEST_STRIP
    TT_COUNT,TT_COUNT,
#endif
    TT_BOARD_DIMMER,TT_BOARD_BRIGHTER,TT_BOARD_SCHEDULE};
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
    TB_ICON_SUN_U8,TB_ICON_SUN_U8,TB_ICON_CALENDAR_U8};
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
/* The last stop's icon and name: the layers icon and "More" when the click goes to the second layer, else the
 * apps icon and "Apps". */
static const char *last_icon(const TBCtx *x){return x->more?TB_ICON_LAYERS_U8:TB_ICON_APPS_U8;}
static const char *last_name(const TBCtx *x){return tb_str(x->more?TT_BOARD_MORE:TT_BOARD_APPS,x->lang);}
/* The icon at ix and the name 6 px after its cell, at y, at the level of the last stop (mid in selection, full or high when
 * it is the selected stop), and, when selected and `caret`, the caret under the name (the status row and the plate; a name
 * row shows the name as it shows a selected item's, with no caret). */
static void last_stop(TBCur *c,int ix,int y,int name_w,const TBCtx *x,bool caret){
  bool sel=x->msel==TB_MSEL_LAST;
  const char *name=last_name(x);
  int nx=ix+TB_ICON_PX+TB_LAST_GAP;
  (void)tb_icon_label(c,ix,y,TB_ICON_PX,TB_TEXT_H,sel?TIO_LENS_FULL:TIO_LENS_MID,last_icon(x));
  (void)tb_text_fit(c,nx,y,name_w,sel?level_color(tb_name_level(TB_ST_ITEM,name)):TIO_LENS_MID,name);
  if(sel&&caret)(void)tb_box(c,nx,y+TB_CARET_UNDER,TB_CARET_W,TB_CARET_H,TIO_LENS_FULL,true);
}
/* The automatic Main's last stop in its status row, at x 40, while Main is in
 * selection (the date and the left chips are hidden then). */
void tb_last_stop_status(TBCur *c,const TBCtx *x){last_stop(c,TB_LAST_ICON_X,TB_STATUS_Y,TB_LAST_NAME_W,x,true);}
void tb_status_side(TBTail *t,TBCur *c,const TBPage *pg,const TBCtx *x){
  char hhmm[6];
  int y=tb_frame_label_y(tb_page_frame(pg)),item=sel_block(x);
  unsigned frame=tb_page_frame(pg);
  if(y<0)return;
  if(x->msg)(void)tb_text_fit(c,TB_CORE_X0,y,TB_TITLE_W,TIO_LENS_HIGH,tb_str(TT_BOARD_NOT_OPEN,x->lang));
  /* A hand-made Main in selection: the status row's left label gives way to the last stop (mid, or selected);
   * a name row shows it only while it is the selected stop. */
  else if(x->msel==TB_MSEL_LAST||(x->msel==TB_MSEL_ON&&frame==TB_FRAME_STATUS))last_stop(c,TB_LAST_ICON_X,y,TB_LAST_NAME_W,x,frame==TB_FRAME_STATUS);
  else if(tb_page_frame(pg)==TB_FRAME_NAME&&item>=0&&(unsigned)item<pg->n){
    TBBlock b=tb_block(pg,(unsigned)item);
    unsigned app=tb_block_app(&b);
    char lv[TB_TXT];
    const char *name=tb_target_name(app,x->lang);
    /* After a quick-action click, "Brightness 6/17" in place of the tile's name until the selection moves. */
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
  /* On a name-row page, empty while a column (a group of two or more) is selected and no item. */
  else if(tb_page_frame(pg)==TB_FRAME_NAME&&x->grp&&tb_sel_group_mark(&x->sel,x->grp)){}
#endif
  else if(pg->title!=TB_TITLE_NONE)(void)tb_text_fit(c,TB_CORE_X0,y,TB_TITLE_W,TIO_LENS_MID,tb_str(title_key(pg->title),x->lang));
  if(TB_STATUS_LABEL(pg->status)==TB_STATUS_TIME){
    tb_clock_text(hhmm,x->now);
    t->clock=tb_label(c,TB_CORE_X1-tb_text_px(hhmm),y,TB_TIME_W,TIO_LENS_MID,hhmm);
  }
}
/* Shortcut tile, by cell size (tb_tile_shape): the icon (one character of the run at U+E000 in the board's 24 px icon font, tbi24; tb_icons.h, its 24x24 cell
 * being the label's line box, so the label goes at the icon's top-left) and the name, at the levels of its selection state.
 * The 2x4 name is centred in (x, y+37, 106, 28); the wide name starts at x+34 (at most 190 px); an icon-only tile has no
 * name. On a full-frame page "Did not open" replaces the selected tile's own name, at high. Returns the objects made. */
static unsigned tile_objects(const TBRect *r){return tb_tile_shape(*r).named?2u:1u;}
static void tile(TBCur *c,const TBBlock *b,const TBRect *r,const TBCtx *x,unsigned st,bool msg){
  char label[TB_TXT];
  unsigned app=tb_block_app(b);
  if(app==TB_APP_NONE||!tb_is_tile(b->type))return;
  TBTileShape sh=tb_tile_shape(*r);
  (void)tb_icon_label(c,sh.icon.x,sh.icon.y,TB_ICON_PX,TB_TEXT_H,level_color(tb_icon_level(st)),app_icon(app));
  if(!sh.named)return;
  const char *name=msg?tb_str(TT_BOARD_NOT_OPEN,x->lang):tb_target_name(app,x->lang);
  uint32_t color=msg?TIO_LENS_HIGH:level_color(tb_name_level(st,name));
  int w=tb_fit(name,sh.name.w,label,sizeof label);
  (void)tb_label(c,sh.centred?sh.name.x+(sh.name.w-w)/2:sh.name.x,sh.name.y,sh.centred?w:sh.name.w,color,label);
}
/* ---- data blocks: the lists, the selection levels and the other kinds ---- */
/* The levels of a data block by its selection state: at rest the label mid, the values high and
 * the minor parts (a time, a tomorrow title, the to-do square) mid; selected (an item) the label high, the values full and
 * the minor parts high; in a selected group of two or more the label and values high, minor mid; another group selected,
 * everything mid. A value with hanzi tops out at high (cap). */
typedef struct { uint32_t label, value, minor; } TBLevels;
static TBLevels ink_of(unsigned st){
  TBLevels k={TIO_LENS_MID,TIO_LENS_HIGH,TIO_LENS_MID};
  if(st==TB_ST_ITEM){k.label=TIO_LENS_HIGH;k.value=TIO_LENS_FULL;k.minor=TIO_LENS_HIGH;}
  else if(st==TB_ST_GROUP){k.label=TIO_LENS_HIGH;k.value=TIO_LENS_HIGH;}
  else if(st==TB_ST_DIM)k.value=TIO_LENS_MID;
  return k;
}
static uint32_t cap(uint32_t color,const char *s){return color==TIO_LENS_FULL&&tb_has_hanzi(s)?TIO_LENS_HIGH:color;}
static void *fit_cap(TBCur *c,int x,int y,int w,uint32_t color,const char *s){return tb_text_fit(c,x,y,w,cap(color,s),s);}
/* The list title ("To-do 4") at y+4. A full to-do snapshot can stand for more rows than it holds: "To-do 18+". */
static void list_title(TBCur *c,const TBRect *r,unsigned key,uint32_t n,const TBCtx *x,uint32_t color){
  char s[TB_TXT];
  const bool full=key==TT_BOARD_TODO&&n>=TB_STOCK_TODO_ROWS;
  size_t k=tb_count_text(s,sizeof s,tb_str(key,x->lang),full?TB_STOCK_TODO_ROWS:n);
  if(full)(void)tb_put(s,k,sizeof s,"+");
  (void)tb_text_fit(c,r->x,r->y+TB_LIST_TITLE_DY,r->w,color,s);
}
/* How many rows a list of this height has: at most three, and none that would stand in the grid row below. */
static uint32_t list_rows(const TBRect *r){
  int n=(r->h+TB_VGUT-TB_LIST_ROW0_DY-TB_TEXT_H)/TB_LIST_PITCH+1;
  return n<TB_LIST_ROWS?(uint32_t)n:TB_LIST_ROWS;
}
/* To-do list, 1x2 cell and up (224 x 156): title, then up to three rows (list_rows): a 4x4 square at (x+2, row+12) and the title at
 * x+16 (at most w-16 px). Empty: "No to-dos", mid, at y+44. */
static void todo_list(TBCur *c,const TBRect *r,const TBData *d,const TBCtx *x,unsigned st){
  TBLevels k=ink_of(st);
  list_title(c,r,TT_BOARD_TODO,d->todoN,x,k.label);
  if(!d->todoN){(void)tb_text_fit(c,r->x,r->y+TB_LIST_ROW0_DY,r->w,TIO_LENS_MID,tb_str(TT_BOARD_NO_TODOS,x->lang));return;}
  for(uint32_t i=0;i<d->todoN&&i<list_rows(r);i++){
    int y=r->y+TB_LIST_ROW0_DY+TB_LIST_PITCH*(int)i;
    (void)tb_box(c,r->x+TB_LIST_MARK_DX,y+TB_TODO_MARK_DY,TB_TODO_MARK,TB_TODO_MARK,k.minor,true);
    (void)fit_cap(c,r->x+TB_LIST_TODO_DX,y,r->w-TB_LIST_TODO_DX,k.value,d->todo[i]);
  }
}
/* An event's title with the language's day marker before it for a "tomorrow" event (tb_day_title). */
static const char *day_title(char *out,size_t cap,const char *title,bool tm,const TBCtx *x){
  return tb_day_title(out,cap,title,tm,tb_str(TT_NAV_TOMORROW,x->lang));
}
/* One event's time column text and whether it is a "tomorrow" event. */
static bool event_time(const TBEventTime *e,const TBCtx *x,char hhmm[6]){
  TBTm st;
  tb_gmtime(tb_local(e->start,e->offset),&st);
  tb_event_time_text(hhmm,e,&st);
  return tb_tomorrow(e,&st,&x->today);
}
/* Schedule list, 1x2 cell and up: title, then the first three events in the snapshot's order: the start time at x (60 px,
 * empty for a whole-day event), the title at x+72 (at most w-72 px), one level dimmer for a "tomorrow" event. Empty:
 * "No events". */
static void sched_list(TBCur *c,const TBRect *r,const TBData *d,const TBCtx *x,unsigned st){
  TBLevels k=ink_of(st);
  list_title(c,r,TT_BOARD_SCHEDULE,d->schedN,x,k.label);
  if(!d->schedN){(void)tb_text_fit(c,r->x,r->y+TB_LIST_ROW0_DY,r->w,TIO_LENS_MID,tb_str(TT_BOARD_NO_EVENTS,x->lang));return;}
  for(uint32_t i=0;i<d->schedN&&i<list_rows(r);i++){
    int y=r->y+TB_LIST_ROW0_DY+TB_LIST_PITCH*(int)i;
    char hhmm[6],t[TB_TXT+TB_DAY_MARK_MAX];
    bool tm=event_time(&d->times[i],x,hhmm);
    (void)tb_label(c,r->x,y,TB_LIST_TIME_W,k.minor,hhmm);
    (void)fit_cap(c,r->x+TB_LIST_EVENT_DX,y,r->w-TB_LIST_EVENT_DX,tm?k.minor:k.value,day_title(t,sizeof t,tb_event_title(d,i),tm,x));
  }
}
/* The next-event block's event: the same pick as Main's next-event line (the earliest local start among the events not
 * ended, from the copy) with tb_main_lines' untitled rule: an event without a copied title is not drawn (*untitled set; the
 * tick then reads the snapshot again). -1: none. */
int tb_event_pick(const TBData *d,int64_t now,bool *untitled){
  uint32_t n=d->schedN<TB_SCHED_MAX?d->schedN:TB_SCHED_MAX;
  int e=tb_next_event(d->times,n,now);
  bool un=e>=0&&!tb_event_titled(d,(uint32_t)e);
  if(untitled)*untitled=un;
  return un?-1:e;
}
static bool two_line(const TBRect *r){return r->w>=TB_TWO_LINE_W&&r->h>=TB_TWO_LINE_H;}
static int mid_y(const TBRect *r){return r->y+(r->h-TB_TEXT_H)/2;}
/* A text centred in the block (both ways), w px wide at most. */
static void centred_in(TBCur *c,const TBRect *r,uint32_t color,const char *s){
  char fit[TB_TXT+4];
  int w=tb_fit(s,r->w,fit,sizeof fit);
  (void)tb_label(c,r->x+(r->w-w)/2,mid_y(r),w,color,fit);
}
/* An icon and a value, centred together in the block: the icon (24 px) at the icon level, 4 px, the value. */
static void icon_value(TBCur *c,const TBRect *r,const char *icon,uint32_t icolor,const char *v,uint32_t vcolor){
  char fit[TB_TXT+4];
  int w=tb_fit(v,r->w-TB_ICON_PX-TB_CHIP_ICON_GAP,fit,sizeof fit),all=TB_ICON_PX+TB_CHIP_ICON_GAP+w,x0=r->x+(r->w-all)/2,y=mid_y(r);
  (void)tb_icon_label(c,x0,y+TB_CHIP_ICON_DY,TB_ICON_PX,TB_TEXT_H,icolor,icon);
  (void)tb_label(c,x0+TB_ICON_PX+TB_CHIP_ICON_GAP,y,w,vcolor,fit);
}
/* A one-line block's text for "nothing there": the full wording, or the shorter one where that does not fit in w px. */
static const char *none_text(unsigned full,unsigned less,int w,const TBCtx *x){
  const char *s=tb_str(full,x->lang);
  return tb_text_px(s)<=w?s:tb_str(less,x->lang);
}
/* Next event: M and wider, the label "Next" at y+4 and the line (time, title) at y+40; a row cell, the line alone; below
 * that, the one-line form "13:47 Title" cut by columns to the rectangle. No event: "No events", or
 * "No event" where that does not fit. The objects are the same for every event of one rectangle (3, 2 or 1 labels), so the
 * walk never depends on the data. */
static void event_block(TBCur *c,const TBRect *r,const TBData *d,const TBCtx *x,unsigned st){
  TBLevels k=ink_of(st);
  int e=tb_event_pick(d,x->now,NULL);
  char hhmm[6]="",line[TB_TXT+TB_DAY_MARK_MAX+8],t[TB_TXT+TB_DAY_MARK_MAX];
  bool tm=e>=0&&event_time(&d->times[e],x,hhmm);
  const char *title=e>=0?day_title(t,sizeof t,tb_event_title(d,(uint32_t)e),tm,x)
                         :none_text(TT_BOARD_NO_EVENTS,TT_BOARD_NO_EVENT,r->w>=TB_TWO_LINE_W?r->w-TB_LIST_EVENT_DX:r->w,x);
  uint32_t tcolor=e<0?TIO_LENS_MID:tm?k.minor:k.value;
  if(r->w>=TB_TWO_LINE_W){
    int y=two_line(r)?r->y+TB_BLOCK_LINE_DY:mid_y(r);
    if(two_line(r))(void)tb_text_fit(c,r->x,r->y+TB_LIST_TITLE_DY,r->w,k.label,tb_str(TT_BOARD_NEXT,x->lang));
    (void)tb_label(c,r->x,y,TB_LIST_TIME_W,k.minor,hhmm);
    (void)fit_cap(c,r->x+TB_LIST_EVENT_DX,y,r->w-TB_LIST_EVENT_DX,tcolor,title);
    return;
  }
  size_t n=0;
  if(hhmm[0]){n=tb_put(line,0,sizeof line,hhmm);n=tb_put(line,n,sizeof line," ");}
  (void)tb_put(line,n,sizeof line,title);
  (void)fit_cap(c,r->x,mid_y(r),r->w,tcolor,line);
}
/* Top to-do: M and wider, the label "To-do n" at y+4 and the first title at y+40 after the to-do square; below that,
 * the first title cut to the rectangle. None: "No to-dos", or "No to-do" where that does not fit.
 * Fixed objects per rectangle (label, square, title; or one). */
static void todo1_block(TBCur *c,const TBRect *r,const TBData *d,const TBCtx *x,unsigned st){
  TBLevels k=ink_of(st);
  bool any=d->todoN>0;
  const char *title=any?d->todo[0]:none_text(TT_BOARD_NO_TODOS,TT_BOARD_NO_TODO,r->w,x);
  uint32_t color=any?k.value:TIO_LENS_MID;
  if(two_line(r)){
    int y=r->y+TB_BLOCK_LINE_DY;
    list_title(c,r,TT_BOARD_TODO,d->todoN,x,k.label);
    (void)tb_box(c,r->x+TB_LIST_MARK_DX,y+TB_TODO_MARK_DY,TB_TODO_MARK,TB_TODO_MARK,k.minor,any);
    (void)fit_cap(c,any?r->x+TB_LIST_TODO_DX:r->x,y,any?r->w-TB_LIST_TODO_DX:r->w,color,title);
    return;
  }
  (void)fit_cap(c,r->x,mid_y(r),r->w,color,title);
}
/* Date: "Fri 4 Dec" / "12月4日 周五" centred, high; where that does not fit (a 106 px cell) the short form "4 Dec" /
 * "12/4"; cut by columns below that. */
static void date_block(TBCur *c,const TBRect *r,const TBCtx *x,unsigned st){
  char s[TB_TXT];
  const char *wd[7],*mon[12];
  for(unsigned i=0;i<7u;i++)wd[i]=tb_str(TT_BOARD_WD_0+i,x->lang);
  for(unsigned i=0;i<12u;i++)mon[i]=tb_str(TT_BOARD_MON_0+i,x->lang);
  (void)tb_date_text(s,sizeof s,&x->today,tb_str(TT_BOARD_DATE,x->lang),wd,mon);
  if(tb_text_px(s)>r->w){
    if(x->lang==TLG_ZH){size_t k=tb_put_uint(s,0,sizeof s,(uint32_t)(x->today.mon+1));k=tb_put(s,k,sizeof s,"/");(void)tb_put_uint(s,k,sizeof s,(uint32_t)x->today.mday);}
    else (void)tb_date_text(s,sizeof s,&x->today,"{d} {m}",wd,mon);
  }
  centred_in(c,r,st==TB_ST_DIM?TIO_LENS_MID:TIO_LENS_HIGH,s);
}
static const char *batt_icon_of(unsigned i){
  static const char *const icon[TB_BATT_CHARGE+1]={TB_ICON_BATT_0_U8,TB_ICON_BATT_1_U8,TB_ICON_BATT_2_U8,TB_ICON_BATT_3_U8,
                                                  TB_ICON_BATT_4_U8,TB_ICON_BATT_CHARGE_U8};
  return icon[i<=TB_BATT_CHARGE?i:TB_BATT_0];
}
/* Battery: the icon for the level (the charging icon while charging, as Main's chip), never above mid, and "80%". */
static void battery_block(TBCur *c,const TBRect *r,const TBCtx *x,unsigned st){
  char v[6];
  tb_batt_text(v,x->level);
  icon_value(c,r,batt_icon_of(tb_batt_icon(x->level,x->charging)),TIO_LENS_MID,v,st==TB_ST_DIM?TIO_LENS_MID:TIO_LENS_HIGH);
}
/* Weather: the icon of the copy's code and the temperature in the copy's unit ("18°",
 * "64°"; three columns at most, as Main's chip: tb_wx_text), centred together, the icon mid, the value high (mid while dim).
 * No weather (wx_have 0): "--" centred, and the icon label empty. Always two labels, so a data walk never depends on the
 * weather. */
static void weather_block(TBCur *c,const TBRect *r,const TBData *d,unsigned st){
  char v[24],fit[24];
  uint32_t vcolor=st==TB_ST_DIM?TIO_LENS_MID:TIO_LENS_HIGH;
  if(!d->wx_have){
    int w=tb_fit("--",r->w,fit,sizeof fit);
    (void)tb_icon_label(c,r->x+(r->w-w)/2,mid_y(r)+TB_CHIP_ICON_DY,TB_ICON_PX,TB_TEXT_H,TIO_LENS_MID,"");
    (void)tb_label(c,r->x+(r->w-w)/2,mid_y(r),w,TIO_LENS_MID,fit);
    return;
  }
  tb_wx_text(v,sizeof v,tb_wx_temp(d->wx_temp,d->wx_unit));
  icon_value(c,r,tb_wx_icon(d->wx_icon),TIO_LENS_MID,v,vcolor);
}
void tb_block_draw(TBCur *c,const TBBlock *b,const TBRect *r,const TBData *d,const TBCtx *x,unsigned st){
  switch(b->type){
    case TB_BLK_SHORTCUT: case TB_BLK_ACTION: tile(c,b,r,x,st,false); break;
    case TB_BLK_TODO_LIST: todo_list(c,r,d,x,st); break;
    case TB_BLK_SCHED_LIST: sched_list(c,r,d,x,st); break;
    case TB_BLK_CLOCK: tb_clock_block(c,b,r,x); break;

    case TB_BLK_EVENT: event_block(c,r,d,x,st); break;
    case TB_BLK_TODO1: todo1_block(c,r,d,x,st); break;
    case TB_BLK_DATE: date_block(c,r,x,st); break;
    case TB_BLK_BATTERY: battery_block(c,r,x,st); break;
    /* Weather: the weather copy; "--" with no weather. The count has no source: the bell and "--". */
    case TB_BLK_WEATHER: weather_block(c,r,d,st); break;
    case TB_BLK_COUNT: icon_value(c,r,TB_ICON_BELL_U8,TIO_LENS_MID,"--",TIO_LENS_MID); break;
    default: break;
  }
}
/* The data blocks a selection can rest on (they are drawn with a caret under their label, or under their one
 * line), and where that caret goes in a rectangle. */
static bool data_selectable(unsigned type){
  return type==TB_BLK_TODO_LIST||type==TB_BLK_SCHED_LIST||type==TB_BLK_EVENT||type==TB_BLK_TODO1;
}
static TBRect data_caret(const TBBlock *b,const TBRect *r){
  int ty=r->y+TB_LIST_TITLE_DY;   /* the label's text box (lists, and the two-line forms) */
  bool label=b->type==TB_BLK_TODO_LIST||b->type==TB_BLK_SCHED_LIST||two_line(r);
  int y=(label?ty:mid_y(r))+TB_DATA_CARET_DY;
  if(y+TB_CARET_H>r->y+r->h)y=r->y+r->h-TB_CARET_H;
  TBRect k={r->x,(int16_t)y,TB_CARET_W,TB_CARET_H};
  return k;
}
/* The caret under a selected stop of the automatic Main, drawn in its slot rectangle as on a side
 * page: under a tile's name (or icon), or under a data block's label or line. */
void tb_sel_caret(TBCur *c,const TBBlock *b,const TBRect *r){
  if(!tb_is_tile(b->type)&&!data_selectable(b->type))return;
  TBRect k=tb_is_tile(b->type)?tb_tile_shape(*r).caret:data_caret(b,r);
  (void)tb_box(c,k.x,k.y,k.w,k.h,TIO_LENS_FULL,true);
}
/* The selection marks, drawn after every block (so a data update's walk over the blocks never reaches them): the caret
 * (24 x 3, full) under the selected tile or data block, or the group's bar (full) while a group of two or more is
 * selected and no item. On a full-frame hand-made Main whose last stop is selected, the black plate with the
 * last stop's icon, name and caret, over the whole board. The same plate takes "Did not open" on a full-frame
 * page with no tile selected. */
static void marks(TBCur *c,const TBPage *pg,const TBCtx *x){
  if(x->msel==TB_MSEL_LAST){
    if(tb_page_frame(pg)==TB_FRAME_FULL){
      const char *name=last_name(x);
      int w=TB_ICON_PX+TB_LAST_GAP+tb_text_px(name);
      if(w>TB_PLATE_W)w=TB_PLATE_W;
      (void)tb_box(c,TB_PLATE_X,TB_PLATE_Y,TB_PLATE_W,TB_PLATE_H,0,true);
      last_stop(c,TB_PLATE_X+(TB_PLATE_W-w)/2,TB_PLATE_Y+(TB_PLATE_H-TB_TEXT_H)/2,TB_PLATE_W-TB_ICON_PX-TB_LAST_GAP,x,true);
    }
    return;
  }
  int item=sel_block(x);
  /* "Did not open" on a full-frame page (it has no status row) with no tile selected to show it in place of its name. */
  if(x->msg&&tb_page_frame(pg)==TB_FRAME_FULL&&(item<0||!tb_is_tile(tb_block(pg,(unsigned)item).type))){
    TBRect p={TB_PLATE_X,TB_PLATE_Y,TB_PLATE_W,TB_PLATE_H};
    (void)tb_box(c,p.x,p.y,p.w,p.h,0,true);
    centred_in(c,&p,TIO_LENS_HIGH,tb_str(TT_BOARD_NOT_OPEN,x->lang));
    return;
  }
  if(item>=0&&(unsigned)item<pg->n){
    TBBlock b=tb_block(pg,(unsigned)item);
    TBRect r;
    if(tb_span(pg->grid,b.row,b.col,b.rows,b.cols,&r)&&(tb_is_tile(b.type)||data_selectable(b.type))){
      TBRect k=tb_is_tile(b.type)?tb_tile_shape(r).caret:data_caret(&b,&r);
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
 * when updating, by exactly the objects tile() made. Every block gets its selection state (data blocks too),
 * and every block is dim while a hand-made Main's last stop is selected. */
void tb_side_page(TBTail *t,TBCur *c,const TBPage *pg,const TBData *d,const TBCtx *x,bool update){
  (void)t;
  int item=sel_block(x);
  bool full=tb_page_frame(pg)==TB_FRAME_FULL;
  for(unsigned i=0;i<pg->n;i++){
    TBBlock b=tb_block(pg,i);
    TBRect r;
    if(!tb_span(pg->grid,b.row,b.col,b.rows,b.cols,&r))continue;
    unsigned st=x->msel==TB_MSEL_LAST?TB_ST_DIM:tb_block_state(&x->sel,x->grp,i);
    if(tb_is_tile(b.type)){
      if(update){if(tb_block_app(&b)!=TB_APP_NONE)c->k+=tile_objects(&r);continue;}
      tile(c,&b,&r,x,st,x->msg&&full&&(int)i==item);
      continue;
    }
    /* Every other kind goes through tb_block_draw in both modes, so the build and the update walk the same objects. */
    tb_block_draw(c,&b,&r,d,x,st);
  }
  if(!update)marks(c,pg,x);
}

/* ---- the schedule's own list ---- */
/* The status row ("Schedule n" at x 40, the time at the right, no pager), four rows from the first one shown (tail list - 1):
 * the start time in a 60 px column at x 40, mid (empty for a whole-day event), the title from x 112 to x 500, high, or mid
 * for a "tomorrow" event; with more than four events the track bar at x 506 and its thumb. No events: "No events" in the
 * first row. The titles come from the list's own copy (TBData list), else from the titles the data copy holds. */
void tb_list_page(TBTail *t,TBCur *c,const TBData *d,const TBCtx *x){
  char s[TB_TXT],hhmm[6];
  uint32_t n=d->schedN<TB_SCHED_MAX?d->schedN:TB_SCHED_MAX,first=t->list?t->list-1u:0u;
  if(n<=TB_SLIST_ROWS)first=0;
  else if(first>n-TB_SLIST_ROWS)first=n-TB_SLIST_ROWS;
  if(t->list)t->list=(uint8_t)(first+1u);   /* The clamped position is the one the keys step from */
  (void)tb_count_text(s,sizeof s,tb_str(TT_BOARD_SCHEDULE,x->lang),n);
  (void)tb_text_fit(c,TB_CORE_X0,TB_STATUS_Y,TB_TITLE_W,TIO_LENS_MID,s);
  tb_clock_text(hhmm,x->now);
  t->clock=tb_label(c,TB_CORE_X1-tb_text_px(hhmm),TB_STATUS_Y,TB_TIME_W,TIO_LENS_MID,hhmm);
  if(!n){(void)tb_text_fit(c,TB_CORE_X0,TB_SLIST_Y0,TB_CORE_W,TIO_LENS_MID,tb_str(TT_BOARD_NO_EVENTS,x->lang));return;}
  for(uint32_t i=0;i<TB_SLIST_ROWS&&first+i<n;i++){
    uint32_t e=first+i;
    int y=TB_SLIST_Y0+TB_SLIST_PITCH*(int)i;
    char t[TB_TXT+TB_DAY_MARK_MAX];
    bool tm=event_time(&d->times[e],x,hhmm);
    (void)tb_label(c,TB_CORE_X0,y,TB_LIST_TIME_W,TIO_LENS_MID,hhmm);
    (void)tb_text_fit(c,TB_SLIST_TITLE_X,y,TB_CORE_X1-TB_SLIST_TITLE_X,tm?TIO_LENS_MID:TIO_LENS_HIGH,
                      day_title(t,sizeof t,d->list?d->list->title[e]:tb_event_title(d,e),tm,x));
  }
  if(n>TB_SLIST_ROWS){
    int h=(TB_SLIST_BAR_Y1-TB_SLIST_BAR_Y0)*TB_SLIST_ROWS/(int)n;
    if(h<TB_SLIST_THUMB_MIN)h=TB_SLIST_THUMB_MIN;
    int y=TB_SLIST_BAR_Y0+(TB_SLIST_BAR_Y1-TB_SLIST_BAR_Y0-h)*(int)first/(int)(n-TB_SLIST_ROWS);
    (void)tb_box(c,TB_SLIST_BAR_X,TB_SLIST_BAR_Y0,TB_SLIST_BAR_W,TB_SLIST_BAR_Y1-TB_SLIST_BAR_Y0,TIO_LENS_TRACK,true);
    (void)tb_box(c,TB_SLIST_BAR_X,y,TB_SLIST_BAR_W,h,TIO_LENS_MID,true);
  }
}

/* ---- the edge stops ---- */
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
  /* The second layer's stop takes beyond_l2. */
  unsigned side=x->edge,at=x->layer?TB_REC_BEYOND_L2:side==TB_EDGE_LEFT?TB_REC_BEYOND_L:TB_REC_BEYOND_R;
  unsigned kind=strip[at],arg=strip[at+1],stop=tb_stop_type(kind,arg);
  int ax=side==TB_EDGE_LEFT?TB_EDGE_ARROW_LX:TB_EDGE_ARROW_RX;
  const char *arrow=side==TB_EDGE_LEFT?TB_MARK_EDGE_LEFT_U8:TB_MARK_EDGE_RIGHT_U8;
  if(stop==TB_STOP_BRIGHT){
    char lv[8];
    const char *label=tb_str(TT_BOARD_BRIGHTNESS,x->lang);
    int level=x->bright;   /* 0: unknown (stock's getter read outside 1..17): "--/17" and no fill */
    /* During an OTA the hint is not drawn (steps change nothing); the level and the bar still are. */
    /* The direction from tb_bright_dir (the dial's from its side). */
    if(!x->ota)centred(c,TB_EDGE_HINT_Y,TIO_LENS_HIGH,tb_str(tb_bright_dir(kind,side)<0?TT_BOARD_EDGE_DIM:TT_BOARD_EDGE_BRIGHTEN,x->lang));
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
    (void)tb_icon_label(c,ax,TB_EDGE_ARROW_Y,TB_EDGE_ARROW_W,TB_EDGE_ARROW_H,TIO_LENS_HIGH,arrow);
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
  (void)tb_icon_label(c,ax,TB_EDGE_ARROW_Y,TB_EDGE_ARROW_W,TB_EDGE_ARROW_H,click?TIO_LENS_MID:TIO_LENS_HIGH,arrow);
}
