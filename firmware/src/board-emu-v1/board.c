/* EMU-ONLY custom board (emulator only, never a release, never a device): the P3e board of the 1.0.5.12 emulator prototype,
 * ported to stock 1.0.6.11 with the menu-tail hook pattern of the AppListView (music-runtime-v1/menu10.c, port_allocate.c).
 *
 * What it does, as P3e did: when the stock BoardView is shown, one opaque 540x220 child is added to the BoardView root and
 * every other child of that root is hidden ("cover"), so the stock board keeps running underneath (DashboardManager pushes,
 * the stock data path) while only our view shows. Three pages: 1 = clock with seconds and battery percent, 2 = up to three
 * todo titles, 3 = up to three schedule titles (read-only views of the stock DashboardManager snapshot). The wheel keys step
 * the pages (no wrap); every other key is stock's. Our view is a child of the stock root, so whatever hides that root (the
 * view manager hides every view before it enters a state, so opening the app list or an app) hides ours with it, and the
 * stock show that follows the return to the board rebuilds ours on the page it had.
 *
 * What changed from P3e (DESIGN.md): the stock sites are 1.0.6.11's; the 100 ms timer no longer hides stock children or reloads
 * the data, applyDashboardUpdate does both (wrapping stock, whose result record is never touched), and the timer only ticks the
 * clock and the battery text; the tail is pre-filled, checked and armed like the menu tail; the timer lives exactly as long as
 * our root (root DELETE callback), so it never outlives the board; nothing of ours runs on a board whose root stock has deleted.
 *
 * Patch sites (build-inputs.json edits, each also listed in emuOverlay): the BoardView allocation (port_allocate_board), the
 * constructor call (m8_hook_board_ctor), BoardView::show (m8_hook_board_show), the BoardView key handler (m8_hook_board_event)
 * and applyDashboardUpdate (m8_hook_board_apply). The ViewManager event chain entry is tb_vm_event (nav_service.c). */
#include "board.h"
#include "../dashboard-v1/card.h"
#if !TIO_EMU_ONLY
#error "board-emu-v1 is EMU-ONLY: build.py defines TIO_EMU_ONLY=1 only for an emuOnly tree; a release tree must not compile it"
#endif
#ifndef TIO_RELEASE_LABEL
#error "build.py defines TIO_RELEASE_LABEL (the EMU-ONLY-<NAME> label of RELEASE) for an emuOnly tree"
#endif
#ifndef BOARD_PTR /* the host test maps 32-bit guest words into an arena */
#define BOARD_PTR(x) ((const uint8_t *)(uintptr_t)(x))
#endif
/* The build identity in the image itself: the module carries this text, so the AP says what it is. */
__attribute__((used)) static const char tb_notice[]="TurboIO " TIO_RELEASE_LABEL " custom board: EMULATOR ONLY - NOT FOR DEVICE";

extern void *port_stock_new(size_t);
extern void stock_board_ctor(void *,uint32_t,uint32_t,uint32_t,uint32_t);   /* link.ld: the stock BoardView constructor */
extern void stock_board_show(void *);                                       /* trampolines.S: stock prologue, then stock */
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
extern void *nav_monitors(void),*fm_system(void *),*fm_battery_monitor(void *);
extern int64_t fm_local_time(void *);
extern int fm_battery_level(void *);
extern void *dashboard_manager(void);                                       /* link.ld: DashboardManager singleton getter */
extern int dashboard_snapshot(void *,void *);                               /* link.ld: getSnapshot(manager, buffer) */
extern void native_log(unsigned,unsigned,unsigned,unsigned,const char *,...);
#if TB_KEYS_IN_VM_CHAIN
extern void nav_stop_event(void *);
extern bool focus_screen_on(void),native_wake_overlay(void);
extern void *volatile tio_focus_manager;
#endif
_Static_assert(TB_STOCK_SNAPSHOT_BYTES%4u==0u,"the snapshot buffer is whole words");

static void trace(unsigned e,unsigned r){native_log(1,0,0,0,"[TurboBoard] event=%u result=%u",e,r);}
static void *ptr(void *p,unsigned off){return p?*(void **)((uint8_t *)p+off):NULL;}
#if TB_KEYS_IN_VM_CHAIN
static uint32_t word(void *p,unsigned off){return p?*(uint32_t *)((uint8_t *)p+off):0u;}
#endif
static void *stock_root(void *bv){return ptr(bv,TB_STOCK_BOARD_ROOT);}
/* The stock board has a live root: not being destroyed, root not deleted (both set TB_STOCK_BOARD_DEAD), root present. */
static bool alive(void *bv){return bv&&!*(volatile uint8_t *)((uint8_t *)bv+TB_STOCK_BOARD_DEAD)&&stock_root(bv);}

/* ---- the tail (cloned from menu9.h) ---- */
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
  t->canary=tail_key(bv);
}

/* ---- drawing helpers (P3e, unchanged) ---- */
static void place(void *o,int x,int y,int w,int h){tio_lv_obj_set_size(o,w,h);native_align(o,1,x,y);}
static void *box(void *parent,int x,int y,int w,int h,uint32_t color,int radius){
  void *o=tio_lv_obj_create_ex(parent,0);
  if(!o)return NULL;
  dc_remove_style(o);
  tio_lv_obj_remove_flag(o,2|16);
  place(o,x,y,w,h);
  tio_lv_obj_set_style_bg_color(o,color,0);
  tio_lv_obj_set_style_bg_opa(o,255,0);
  tio_lv_obj_set_style_radius(o,radius,0);
  return o;
}
static void *text(void *parent,int x,int y,int w,int h,int size,uint32_t color,const char *s){
  void *f=menu_font(size,0),*o;
  if(!f)return NULL;
  o=native_label_create(parent);
  if(!o)return NULL;
  dc_remove_style(o);
  menu_text_font(o,f,0);
  native_text_color(o,color,0);
  dc_text_mode(o,4); /* clip, never scroll */
  native_label_text(o,s);
  place(o,x,y,w,h);
  return o;
}

/* ---- read-only views of stock data (pure functions, host-tested in tests/board_emu_test.c) ---- */
/* libc++ std::string, 12 bytes: byte 0 bit 0 set = long form (size and data pointer words, board.h TB_STD_STRING_LONG_*),
 * else size = byte0 >> 1 and the bytes follow at TB_STD_STRING_SHORT_DATA. */
void board_copy_string(const uint8_t *s,char *out,size_t cap){
  size_t n=0,i;
  const char *d=NULL;
  if(s){
    if(s[0]&1u){n=*(const uint32_t *)(s+TB_STD_STRING_LONG_SIZE);d=(const char *)BOARD_PTR(*(const uint32_t *)(s+TB_STD_STRING_LONG_DATA));}
    else{n=s[0]>>1;d=(const char *)s+TB_STD_STRING_SHORT_DATA;}
  }
  if(!d||cap==0)n=0;
  if(cap&&n>cap-1)n=cap-1;
  while(n&&((uint8_t)d[n]&0xC0u)==0x80u)n--; /* never cut inside a UTF-8 sequence */
  for(i=0;i<n;i++)out[i]=(uint8_t)d[i]<0x20u?' ':d[i];
  if(cap)out[n]=0;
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
/* DashboardManager::getSnapshot fills TB_STOCK_SNAPSHOT_BYTES of plain words: pointers into the live service and copied
 * bytes, no owned objects (so nothing to release). Words TB_STOCK_SNAPSHOT_TODO and _SCHEDULE (8 and 9 on 1.0.6.11, 9 and
 * 10 on 1.0.7.22) point at the todo and the schedule vector. P3e's buffer was 240 bytes; 1.0.6.11 fills 248 and 1.0.7.22
 * fills 348 (0x15c), so the buffer follows the constant: a buffer sized for an older base is overrun on the stack. */
static void load_data(TBData *d){
  uint32_t snap[TB_STOCK_SNAPSHOT_BYTES/4u];
  void *mgr=dashboard_manager();
  d->todoN=d->schedN=0;
  for(uint32_t i=0;i<TB_ROWS;i++)d->todo[i][0]=d->sched[i][0]=0;
  if(!mgr)return;
  for(uint32_t i=0;i<TB_STOCK_SNAPSHOT_BYTES/4u;i++)snap[i]=0;
  if(!dashboard_snapshot(mgr,snap))return;
  d->todoN=board_vec_count(BOARD_PTR(snap[TB_STOCK_SNAPSHOT_TODO]),TB_STOCK_TODO_STRIDE);
  d->schedN=board_vec_count(BOARD_PTR(snap[TB_STOCK_SNAPSHOT_SCHEDULE]),TB_STOCK_SCHEDULE_STRIDE);
  board_read_rows(BOARD_PTR(snap[TB_STOCK_SNAPSHOT_TODO]),TB_STOCK_TODO_STRIDE,d->todoN,d->todo);
  board_read_rows(BOARD_PTR(snap[TB_STOCK_SNAPSHOT_SCHEDULE]),TB_STOCK_SCHEDULE_STRIDE,d->schedN,d->sched);
}
uint32_t board_data_sig(const TBData *d){
  uint32_t h=d->todoN*31u+d->schedN*17u+7u;
  for(uint32_t r=0;r<TB_ROWS;r++)
    for(uint32_t i=0;d->todo[r][i];i++)h=h*33u+(uint8_t)d->todo[r][i];
  for(uint32_t r=0;r<TB_ROWS;r++)
    for(uint32_t i=0;d->sched[r][i];i++)h=h*33u+(uint8_t)d->sched[r][i];
  return h;
}
static void two(char *p,uint32_t v){p[0]=(char)('0'+(v/10)%10);p[1]=(char)('0'+v%10);}
static uint32_t now_seconds(void){
  void *m=nav_monitors(),*s=m?fm_system(m):NULL;
  return s?(uint32_t)fm_local_time(s)%86400u:0u;
}
static int battery_level(void){
  void *m=nav_monitors(),*b=m?fm_battery_monitor(m):NULL;
  return b?fm_battery_level(b):-1;
}
void board_clock_text(char *out,uint32_t d){ /* "HH:MM:SS" */
  two(out,d/3600u);
  out[2]=':';
  two(out+3,(d/60u)%60u);
  out[5]=':';
  two(out+6,d%60u);
  out[8]=0;
}
void board_batt_text(char *out,int level){ /* "80%", "--" when unknown */
  uint32_t n=0;
  if(level<0||level>100){out[0]='-';out[1]='-';out[2]=0;return;}
  if(level>=100)out[n++]='1';
  if(level>=10)out[n++]=(char)('0'+(level/10)%10);
  out[n++]=(char)('0'+level%10);
  out[n++]='%';
  out[n]=0;
}
uint32_t board_put_count(char *out,uint32_t k,const char *label,uint32_t n){
  while(*label)out[k++]=*label++;
  out[k++]=' ';
  if(n>=10)out[k++]=(char)('0'+(n/10)%10);
  out[k++]=(char)('0'+n%10);
  out[k]=0;
  return k;
}

/* ---- the view (P3e layout, unchanged) ---- */
static void fill(TBTail *t,void *root,uint32_t page,const TBData *d){
  static const char *const name[TB_PAGES]={"BOARD 1/3","BOARD 2/3","BOARD 3/3"};
  char note[TB_TXT];
  t->clock=t->batt=NULL;
  (void)text(root,8,6,300,24,20,DC_MID,name[page]);
  if(page==0){
    char clk[9],bat[6];
    uint32_t k;
    t->sec=now_seconds();
    t->level=battery_level();
    board_clock_text(clk,t->sec);
    board_batt_text(bat,t->level);
    t->batt=text(root,440,6,92,24,20,DC_HIGH,bat);
    t->clock=text(root,0,56,540,104,90,DC_FULL,clk); /* its invalidated area (label +- 26 rows) starts below the header text */
    k=board_put_count(note,0,"TODO",d->todoN);
    (void)board_put_count(note,k,"   SCHEDULE",d->schedN);
  }else{
    const char (*rows)[TB_TXT]=page==1?d->todo:d->sched;
    uint32_t n=page==1?d->todoN:d->schedN;
    for(uint32_t i=0;i<TB_ROWS;i++)
      if(rows[i][0])(void)text(root,8,44+(int)i*40,524,36,32,DC_FULL,rows[i]);
    if(n==0)(void)text(root,8,80,524,40,32,DC_MID,page==1?"no todos":"no schedule");
    (void)board_put_count(note,0,page==1?"TODO":"SCHEDULE",n);
  }
  (void)text(root,8,176,524,26,20,DC_MID,note);
  for(uint32_t i=0;i<TB_PAGES;i++)(void)box(root,256+(int)i*12,210,4,4,i==page?DC_HIGH:DC_TRACK,1);
}
/* Hide every child of the stock root except ours. add_flag(HIDDEN) invalidates the object's area every time, so objects that
 * are already hidden are skipped (P3e's finding). LVGL 9 child list: stock_layout.h TIO_STOCK_OBJ_SPEC_ATTR and the two
 * TIO_STOCK_SPEC_* fields. */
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
/* The UI tick (user data = the board). It lives exactly as long as our root: root_deleted deletes it, and our root is
 * always deleted while the board is still allocated (the stock destructor deletes the stock root, our root's parent, before
 * the board is freed). It ticks the clock seconds and the battery text on page 1, as P3e's tick did; P3e's cover and data
 * reload moved to applyDashboardUpdate (TB_COVER_IN_TICK, owner decision D5, puts the cover back). */
static void tick(void *timer){
  void *bv=ptr(timer,TIO_STOCK_TIMER_USER);
  TBTail *t=tb_tail(bv);
  if(!t||t->timer!=timer){stream_timer_delete(timer);return;}   /* not ours any more (belt and braces, see above) */
#if TB_COVER_IN_TICK
  cover(bv);
#endif
  if(!t->root||t->page!=0u)return;
  uint32_t s=now_seconds();
  int lv=battery_level();
  if(s!=t->sec&&t->clock){
    char clk[9];
    t->sec=s;
    board_clock_text(clk,s);
    native_label_text(t->clock,clk);
  }
  if(lv!=t->level&&t->batt){
    char bat[6];
    t->level=lv;
    board_batt_text(bat,lv);
    native_label_text(t->batt,bat);
  }
}
/* Our root's DELETE callback (user data = the board): stock deleted the stock root (board destructor, page unload), or build
 * deleted our old root. Forget the objects and stop the tick with them. */
static void root_deleted(void *e){
  TBTail *t=tb_tail(stream_event_user(e));
  if(!t)return;
  t->root=t->clock=t->batt=NULL;
  if(t->timer){stream_timer_delete(t->timer);t->timer=NULL;}
}
static void build(void *bv,const TBData *d){
  TBTail *t=tb_tail(bv);
  void *parent=stock_root(bv),*r;
  if(!t||!alive(bv))return;
  if(t->root)tio_lv_obj_delete(t->root);   /* root_deleted clears root, clock, batt and the tick */
  t->root=t->clock=t->batt=NULL;
  t->parent=parent;
  t->sig=board_data_sig(d);
  r=box(parent,0,0,TB_W,TB_H,0,0);
  if(!r){trace(162,1);return;}
  if(!stream_add_event(r,root_deleted,TIO_STOCK_EVENT_DELETE,bv)){tio_lv_obj_delete(r);trace(162,2);return;}
  t->root=r;
  fill(t,r,t->page,d);
  cover(bv);
  if(!t->timer){t->timer=stream_timer_create(tick,TB_TICK_MS,bv);if(!t->timer)trace(162,3);}
}
/* P3e's wheel rule: whenever our view exists, 0x13/0x14 are ours (also at either end: no wrap, and stock never switches its
 * hidden pages); a changed page rebuilds the view. */
static bool page_key(void *bv,void *event){
  TBTail *t=tb_tail(bv);
  if(!t||!t->root||!alive(bv)||!event||native_event_code(event)!=TIO_STOCK_EVENT_KEY)return false;
  unsigned key=native_event_key(event);
  if(key!=TB_KEY_NEXT&&key!=TB_KEY_PREV)return false;
  uint32_t next=key==TB_KEY_NEXT?t->page+1u:t->page-1u;
  if(next<TB_PAGES&&next!=t->page){
    TBData d;
    t->page=next;
    load_data(&d);
    build(bv,&d);
  }
  return true;
}

/* ---- patch-site entry points ---- */
/* Replaces exactly mov.w r0,#0x2c0 + BL operator new in ensureBoardView (8 bytes: bl + two nops). The caller resumes at
 * mov r6,r0 with its own NULL path. The block is the stock object plus the tail, pre-filled for the constructor check. */
void *port_allocate_board(void){
  void *bv=port_stock_new(TB_TAIL_END);
  if(bv)tail_fill(bv);
  return bv;
}
/* Retargets the BL to the stock constructor. Stock passes the board and a 16-byte struct by value (r1-r3 and one stack word),
 * so all five words are forwarded. Then: the fill past the stock object is intact (the constructor wrote nothing there) ->
 * arm the tail; otherwise the board stays plain stock (every hook below sees no tail and does nothing of its own). */
void *m8_hook_board_ctor(void *bv,uint32_t a,uint32_t b,uint32_t c,uint32_t d){
  stock_board_ctor(bv,a,b,c,d);
  if(!tail_fill_intact(bv)){trace(161,1);return bv;}
  tail_arm(bv);
  native_log(1,0,0,0,"[TurboBoard] %s",tb_notice);
  trace(160,0);
  return bv;
}
/* BoardView::show (its one caller is onEnterState, state 0, right after the optional applyDashboardUpdate). Stock first (it
 * unhides the stock root and opens pending AI widgets), then our view over it, on the page it had unless the stock root is
 * new (then page 1, as P3e). */
void m8_hook_board_show(void *bv){
  stock_board_show(bv);
  TBTail *t=tb_tail(bv);
  void *parent=stock_root(bv);
  if(!t||!alive(bv))return;
  if(t->parent!=parent)t->page=0;
  TBData d;
  load_data(&d);
  build(bv,&d);
}
/* The BoardView key handler (stock: wheel keys switch its pages). Reached from the ViewManager eventHandler's state-0 arm,
 * after stock's Do Not Disturb overlay, wake and screen gates, as P3e's site was on 1.0.5.12. Nonzero: the caller stops the
 * event. */
bool m8_hook_board_event(void *bv,void *event){
  return page_key(bv,event)||stock_board_event(bv,event);
}
/* applyDashboardUpdate(out, manager, configDirty, layoutMask, dataMask): wraps stock and never touches the 12-byte result
 * record stock fills (byte 0 = applied), so the hook reports success exactly when stock does and the callers' retry and
 * pending-mask logic sees stock's own answer. Then, once our view has been built under the current stock root: re-cover
 * (this replaces P3e's 100 ms hide timer), and rebuild when the data changed or our root is gone. */
void *m8_hook_board_apply(void *out,void *vm,uint32_t dirty,uint32_t layout,uint32_t data){
  void *result=stock_board_apply(out,vm,dirty,layout,data);
  void *bv=ptr(vm,TB_STOCK_MANAGER_BOARD);
  TBTail *t=tb_tail(bv);
  if(t&&alive(bv)&&t->parent==stock_root(bv)){
    TBData d;
    load_data(&d);
    if(!t->root||board_data_sig(&d)!=t->sig)build(bv,&d);
    else cover(bv);
  }
  return result;
}
#if TB_KEYS_IN_VM_CHAIN
/* Stock focus mode's overlay root (manager -> overlay -> LVGL root, as lock-v1/lock_native.c reads it), shown or not. */
static bool dnd_overlay_up(void){
  void *m=tio_focus_manager,*o=ptr(m,TIO_STOCK_FOCUS_MGR_OVERLAY),*r=ptr(o,TIO_STOCK_FOCUS_OVERLAY_ROOT);
  return r&&!native_has_flag(r,TIO_STOCK_OBJ_FLAG_HIDDEN);
}
#endif
/* m8_hook_vm_event's chain entry (owner decision D1). Off (default, P3e): false, the keys reach m8_hook_board_event behind
 * stock's gates. On: in board state, the wheel keys are taken here, before stock's gates; the wake (dark panel or the wake
 * overlay) and the Do Not Disturb overlay are left to stock. Stock's third gate (a screen check behind nav_monitors) is not
 * reproduced. */
bool tb_vm_event(void *event){
#if TB_KEYS_IN_VM_CHAIN
  void *vm=stream_event_user(event);
  if(!vm||word(vm,TIO_STOCK_MANAGER_STATE)!=TB_STOCK_STATE_BOARD)return false;
  if(!focus_screen_on()||native_wake_overlay()||dnd_overlay_up())return false;
  if(!page_key(ptr(vm,TB_STOCK_MANAGER_BOARD),event))return false;
  nav_stop_event(event);
  return true;
#else
  (void)event;
  return false;
#endif
}
