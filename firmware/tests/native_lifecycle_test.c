#include "music-runtime-v1/menu_tiles.h"
#include "navigation-runtime-v1/menu9.h"
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <assert.h>
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
typedef struct {void *camera,*apps,*focus,*music;} Slot;
static Slot nav;
static M8NativeTail storage;
static bool unarmed;   /* tail() is NULL: the menu's size check failed, its canary was overwritten, or it is being destroyed */
/* the stock menu object plus the module tail, as port_allocate_menu allocates it */
_Alignas(16) static uint32_t words[TIO_TAIL_END/sizeof(uint32_t)];
static bool calibrated;
static unsigned canceled;
void tgr_knob_cancel(void *app,uint32_t now){assert(app==words&&now==100);calibrated=false;canceled++;}
static uint32_t stream_tick(void){return 100;}
static void *camera_slot(void *p){(void)p;return NULL;}
static void *focus(void *p){(void)p;return NULL;}
static void *music(void *p){(void)p;return NULL;}
static void *apps(void *p){(void)p;return NULL;}
static Slot *slot(void *p){(void)p;return unarmed?NULL:&nav;}
static M8NativeTail *tail(void *p){(void)p;return unarmed?NULL:&storage;}
/* every module call the hooks make, and the stock trampolines they reach, counted */
static unsigned module,stock_hides,stock_destroys,forgets;
#define NOOP(name) static void name(void *p){(void)p;module++;}
NOOP(tc_slot_hidden) NOOP(tap_service_hidden) NOOP(fm_hide) NOOP(native_unregister_wheel) NOOP(retire) NOOP(tf_slot_hidden) NOOP(tm_slot_hidden) NOOP(tn_slot_hidden) NOOP(tc_slot_destroy) NOOP(fm_destroy) NOOP(tap_menu_destroy) NOOP(tf_slot_destroy) NOOP(tm_slot_destroy) NOOP(td_slot_destroy) NOOP(tn_slot_destroy) NOOP(native_snap)
static void stock_hide(void *p){assert(p==words);stock_hides++;}
static void stock_destroy(void *p){assert(p==words);stock_destroys++;}
static void fm_tiles_forget(void *p){assert(p==words);forgets++;}
static unsigned native_event_code(void *p){(void)p;return TIO_STOCK_EVENT_KEY;}
static unsigned native_event_key(void *p){(void)p;return TIO_STOCK_KEY_CONFIRM;}
/* which route the press took: stock (stock_event) or one module tile (its open function) */
static unsigned stock_events,opened,opens;
static bool stock_event(void *p,void *e){(void)p;(void)e;stock_events++;return true;}
static bool tc_native_visible(void *p){(void)p;return false;}
static bool tap_service_visible(void *p){(void)p;return false;}
static bool tm_slot_visible(void *p){(void)p;return false;}
static bool tf_back_blocked(void *p,uint32_t now){(void)p;(void)now;return false;}
static uint32_t *word(void *p,unsigned off){return (uint32_t *)((uint8_t *)p+off);}
static bool eligible(void *p){(void)p;return true;}
static unsigned fm_tile_count(void){return TIO_MENU_ITEMS;}
static unsigned fm_tile_id(unsigned id){return id;}
static void trace(unsigned op,unsigned result){(void)op;(void)result;}
static unsigned tc_slot_open(void *p){(void)p;opened=TIO_TILE_CAMERA;opens++;return 1;}
static unsigned tap_service_open(void *p){(void)p;opened=TIO_TILE_APPS;opens++;return 1;}
static unsigned tf_slot_open(void *p){(void)p;opened=TIO_TILE_FOCUS;opens++;return 1;}
static unsigned tm_slot_open(void *p){(void)p;opened=TIO_TILE_MUSIC;opens++;return 1;}
static unsigned tn_slot_open(void *p){(void)p;opened=TIO_TILE_NAVIGATION;opens++;return 1;}
static void *ptr(void *p,unsigned off){(void)p;(void)off;return words;}
static void *m8_page_open(void *p,uint32_t sid,M8Page **out){(void)p;(void)sid;(void)out;opened=TIO_TILE_DISPLAY;opens++;return words;}
static void native_report_activity(void){}
static unsigned knob_presses,knob_wheels;static void *knob_page;
static void m8_page_knob(void *page,int32_t delta,bool press){knob_page=page;if(press)knob_presses++;else if(delta)knob_wheels++;}
/* TMG23: the board's list-launch note in m8_hook_event (TIO_BOARD, on by default since tmg23(1)), gated by the guard's
 * predicate (R2). Stubbed: this test checks the menu lifecycle, not the board memory (board_v2_test and
 * board_guard_gate_test.py do). */
static bool tb_guard_on(void){return true;}
static unsigned board_notes;
static unsigned tb_note_app(const char *name){(void)name;board_notes++;return 0;}
const char *m8_hook_app_id(int index){(void)index;return "";}
#include "menu_lifecycle.inc"
int main(void){
 storage.canary=1u;   /* any value: this model's tail() decides armed or not; an armed destroy must clear it */
 calibrated=true;m8_hook_hide(words);assert(!calibrated&&canceled==1&&stock_hides==1);
 calibrated=true;unsigned before_module=module;m8_hook_destroy(words);assert(!calibrated&&canceled==2&&stock_destroys==1&&forgets==1&&module>before_module);
 assert(storage.canary==0);   /* armed destroy: the module teardown ran, then the canary was cleared before stock_destroy */
 /* The launch target comes from the selected index: the label index holds a different item each time, so a hook
    that read it instead would route at least one press to the wrong tile or to stock. */
 for(unsigned id=0;id<TIO_MENU_ITEMS;id++){*word(words,TIO_STOCK_MENU_SELECTED)=id;*word(words,TIO_STOCK_MENU_LABEL_INDEX)=(id+6u)%TIO_MENU_ITEMS;calibrated=true;unsigned before=canceled,stock_before=stock_events,opens_before=opens;opened=UINT32_MAX;assert(m8_hook_event(words,NULL));assert(!calibrated&&canceled==before+1);
  if(id<TIO_STOCK_ITEMS)assert(stock_events==stock_before+1&&opens==opens_before&&opened==UINT32_MAX);
  else assert(stock_events==stock_before&&opens==opens_before+1&&opened==id);}
 /* On 1.0.6.11 rank 7 is stock's eighth tile (Do Not Disturb) and rank 8 the module's first (Turbo Display). */
 {unsigned s=stock_events,o=opens;*word(words,TIO_STOCK_MENU_SELECTED)=7;opened=UINT32_MAX;assert(m8_hook_event(words,NULL));assert(stock_events==s+1&&opens==o&&opened==UINT32_MAX);}
 {unsigned s=stock_events,o=opens;*word(words,TIO_STOCK_MENU_SELECTED)=8;opened=UINT32_MAX;assert(m8_hook_event(words,NULL));assert(stock_events==s&&opens==o+1&&opened==TIO_TILE_DISPLAY);}
 /* TMG11: with a page open the press is still swallowed (the hook returns true) and goes to that page. */
 storage.page=(void *)words;*word(words,TIO_STOCK_MENU_SELECTED)=0;calibrated=true;assert(m8_hook_event(words,NULL));assert(knob_presses==1&&knob_wheels==0&&knob_page==words);storage.page=NULL;
 /* F4: an unarmed menu is stock's. Each hook calls its stock trampoline once and nothing of the module; hide and destroy
    still cancel the knob, and destroy forgets the menu's tile references, which read no tail. */
 unarmed=true;
 {unsigned m=module,h=stock_hides,c=canceled;m8_hook_hide(words);assert(stock_hides==h+1&&module==m&&canceled==c+1);}
 {unsigned m=module,d=stock_destroys,f=forgets,c=canceled;m8_hook_destroy(words);assert(stock_destroys==d+1&&forgets==f+1&&module==m&&canceled==c+1);}
 for(unsigned id=0;id<TIO_MENU_ITEMS;id++){unsigned m=module,s=stock_events,o=opens,c=canceled;*word(words,TIO_STOCK_MENU_SELECTED)=id;
  assert(m8_hook_event(words,NULL));assert(stock_events==s+1&&opens==o&&module==m&&canceled==c);}
 unarmed=false;
 puts("PASS native menu lifecycle: hide/destroy and every activation cancel before rapid leave-return can stitch a measurement; an open page gets the press");
}
#else
/* ---- 1.0.7.22 (port-1 steps 4b-4d): stock's list launches by id. native_ui_host_test.py slices menu10.c's records reader
 * (records, tile_of, m8_page_up), the tile hook (plain, rect, glyph, m8_hook_tile), m8_hook_launch_id, the lifecycle hooks
 * and m8_hook_event, unchanged. The menu object here is
 * in host words (stock_words_host.h), its records vector built by the records hook's helper (menu_records.h) over synthetic stock
 * ids. Launch: a module record's id opens that module's page, then fm_sync hides the grid at once (RD10); any other id goes to
 * stock's launch. Event: stock's list handler gets every key but, while a module page is up, the keys other than confirm and back. */
#include <stdlib.h>
#include <string.h>
#include "music-runtime-v1/menu_records.h"
#include "stock_words_host.h"
typedef struct {void *camera,*apps,*focus,*music;} Slot;
static Slot nav;
static M8NativeTail storage;
static bool unarmed;
_Alignas(16) static uint8_t words[TIO_HOST_MENU_BYTES];   /* the stock menu object, one host word per target word */
static void *menu;   /* the view manager's menu (manager_menu()) */
static bool calibrated;
static unsigned canceled;
void tgr_knob_cancel(void *app,uint32_t now){assert(app==words&&now==100);calibrated=false;canceled++;}
static uint32_t stream_tick(void){return 100;}
static void *camera_slot(void *p){(void)p;return &nav.camera;}
static void *focus(void *p){(void)p;return &nav.focus;}
static void *music(void *p){(void)p;return &nav.music;}
static void *apps(void *p){(void)p;return &nav.apps;}
static Slot *slot(void *p){(void)p;return unarmed?NULL:&nav;}
static M8NativeTail *tail(void *p){return p&&!unarmed?&storage:NULL;}
static void *manager_menu(void){return menu;}
static unsigned tuner_hidden,module,stock_hides,stock_destroys,forgets;
#define NOOP(name) static void name(void *p){(void)p;module++;}
void tu_service_hidden(void *p){(void)p;module++;tuner_hidden++;}
NOOP(tc_slot_hidden) NOOP(tap_service_hidden) NOOP(fm_hide) NOOP(native_unregister_wheel) NOOP(retire) NOOP(tf_slot_hidden) NOOP(tm_slot_hidden) NOOP(tn_slot_hidden) NOOP(tc_slot_destroy) NOOP(fm_destroy) NOOP(tap_menu_destroy) NOOP(tf_slot_destroy) NOOP(tm_slot_destroy) NOOP(td_slot_destroy) NOOP(tn_slot_destroy)
static void stock_hide(void *p){assert(p==words);stock_hides++;}
static void stock_destroy(void *p){assert(p==words);stock_destroys++;}
static void fm_tiles_forget(void *p){assert(p==words);forgets++;}
static unsigned event_code=TIO_STOCK_EVENT_KEY,event_key=TIO_STOCK_KEY_CONFIRM;
static unsigned native_event_code(void *p){(void)p;return event_code;}
static unsigned native_event_key(void *p){(void)p;return event_key;}
static unsigned stock_events;
static bool stock_event(void *p,void *e){assert(p==words);(void)e;stock_events++;return true;}
static bool camera_up,apps_up,focus_up,tuner_up,music_up,nav_up,back_blocked;
static bool tc_native_visible(void *p){assert(p==words);return camera_up;}
static bool tap_service_visible(void *p){assert(p==words);return apps_up;}
bool tu_service_visible(void *p){assert(p==words);return tuner_up;}
static bool tm_slot_visible(void *p){assert(p==&nav.music);return music_up;}
static bool tf_slot_visible(void *p){assert(p==&nav.focus);return focus_up;}
static bool tn_slot_visible(Slot *p){assert(p==&nav||!p);return p&&nav_up;}
static bool tf_back_blocked(void *p,uint32_t now){(void)p;(void)now;return back_blocked;}
static unsigned traces,last_trace,last_result;
static void trace(unsigned op,unsigned result){traces++;last_trace=op;last_result=result;}
/* which route a launch took: stock's launch (stock_launch_id) or one module tile (its open function), then fm_sync */
static unsigned stock_launches,opened=UINT32_MAX,opens,syncs,synced_after;static const char *stock_launched;
static bool stock_launch_id(const char *id){stock_launches++;stock_launched=id;return true;}
static void fm_sync(void *p){assert(p==words);syncs++;synced_after=opens;}
static unsigned tc_slot_open(void *p){assert(p==&nav.camera);opened=TIO_TILE_CAMERA;opens++;return 1;}
static unsigned tap_service_open(void *p){assert(p==words);opened=TIO_TILE_APPS;opens++;return 1;}
bool tu_service_open(void *p){assert(p==words);opened=TIO_TILE_TUNER;opens++;return true;}
static unsigned tf_slot_open(void *p){assert(p==&nav.focus);opened=TIO_TILE_FOCUS;opens++;return 1;}
static unsigned tm_slot_open(void *p){assert(p==&nav.music);opened=TIO_TILE_MUSIC;opens++;return 1;}
static unsigned tn_slot_open(Slot *p){assert(p==&nav);opened=TIO_TILE_NAVIGATION;opens++;return 1;}
static int menu_root;
static void *ptr(void *p,unsigned off){void *v;memcpy(&v,(uint8_t *)p+off,sizeof v);return v;}
static void *m8_page_open(void *parent,uint32_t sid,M8Page **out){assert(parent==&menu_root&&sid);opened=TIO_TILE_DISPLAY;opens++;*out=(M8Page *)(void *)words;return words;}
static unsigned reports;static void native_report_activity(void){reports++;}
static unsigned knob_presses,knob_wheels;static void *knob_page;
static void m8_page_knob(void *page,int32_t delta,bool press){knob_page=page;if(press)knob_presses++;else if(delta)knob_wheels++;}
static bool guard_on=true;static bool tb_guard_on(void){return guard_on;}
static unsigned board_notes;static const char *board_note;
static unsigned tb_note_app(const char *name){board_notes++;board_note=name;return 0;}
/* m8_hook_tile and the glyph it draws (plain, rect, glyph): stock's per-tile builder and every LVGL call, recorded. Each
 * created object is one cell of `made`, with its parent kept. */
static unsigned stock_tiles,hides,deletes;static int stock_tile_i=-1;static void *hidden_obj;
/* Stock's per-tile builder makes tile i's object and image and stores them in the menu's tile vector: here the stub stores
 * stock_obj[i] and stock_img[i] (NULL for a part it does not make). The tests empty tile i before each call, so a read of
 * the tile before stock's builder runs sees NULL. */
enum {STOCK_TILES=16};static void *stock_obj[STOCK_TILES],*stock_img[STOCK_TILES];
static void stock_tile(void *p,int i){assert(p==words&&i>=0&&i<STOCK_TILES);stock_tiles++;stock_tile_i=i;
 uint8_t *begin;memcpy(&begin,(uint8_t *)p+TIO_STOCK_MENU_TILE_BEGIN,sizeof begin);assert(begin);
 uint8_t *t=begin+(size_t)i*TIO_STOCK_MENU_TILE_BYTES;
 memcpy(t+TIO_STOCK_MENU_TILE_OBJ,&stock_obj[i],sizeof stock_obj[i]);memcpy(t+TIO_STOCK_MENU_TILE_IMAGE,&stock_img[i],sizeof stock_img[i]);}
enum {MADE_MAX=32};static int made[MADE_MAX];static void *made_parent[MADE_MAX];static unsigned creates;
static void *tio_lv_obj_create_ex(void *parent,uint32_t flags){assert(parent&&!flags&&creates<MADE_MAX);made_parent[creates]=parent;return &made[creates++];}
static void menu_remove_styles(void *o){assert(o);}
static void tio_lv_obj_remove_flag(void *o,uint32_t f){assert(o&&f);}
static void tio_lv_obj_set_size(void *o,int w,int h){assert(o&&w>0&&h>0);}
static void tio_lv_obj_set_style_bg_color(void *o,uint32_t c,uint32_t s){assert(o&&!s);(void)c;}
static void tio_lv_obj_set_style_bg_opa(void *o,uint8_t a,uint32_t s){assert(o&&!s);(void)a;}
static void native_align(void *o,int a,int x,int y){assert(o);(void)a;(void)x;(void)y;}
static void tio_lv_obj_delete(void *o){assert(o);deletes++;}
static void tio_lv_obj_add_flag(void *o,uint32_t f){assert(f==TIO_STOCK_OBJ_FLAG_HIDDEN);hides++;hidden_obj=o;}
#include "menu_lifecycle.inc"
static void put(void *p,unsigned off,void *v){memcpy((uint8_t *)p+off,&v,sizeof v);}
static M8Records *vec(void){return (M8Records *)(void *)(words+TIO_STOCK_MENU_RECORDS);}
enum {RECORD_TEXT=sizeof(uint8_t)};   /* a short-form record: its length byte, then the text */
static const char *record_text[16];   /* the id stock passes for record i: that record's string text */
static const char *off_boundary;enum {RECORD_TWO=2};
int main(void){
 storage.canary=1u;menu=words;{void *root=&menu_root;memcpy(words+TIO_STOCK_MENU_ROOT,&root,sizeof root);}
 /* Lifecycle, as on 1.0.6.11: hide and destroy cancel the knob first; an armed destroy tears the module down, then clears the canary. */
 calibrated=true;m8_hook_hide(words);assert(!calibrated&&canceled==1&&stock_hides==1&&tuner_hidden==1);
 calibrated=true;unsigned before_module=module;m8_hook_destroy(words);assert(!calibrated&&canceled==2&&stock_destroys==1&&forgets==1&&module>before_module&&tuner_hidden==2&&storage.canary==0);
 /* stock's records: nine synthetic ids, then the module's seven in the adopted order (the records hook's helper) */
 static const uint8_t ids[]={6,3,0,2,4,1,5};
 {M8Records *v=vec();v->begin=calloc(9,M8_RECORD_BYTES);assert(v->begin);v->end=v->cap=v->begin+9*M8_RECORD_BYTES;
  for(unsigned i=0;i<9;i++){char s[8];snprintf(s,sizeof s,"fx%u",i);size_t n=strlen(s);v->begin[i*M8_RECORD_BYTES]=(uint8_t)(2*n);memcpy(v->begin+i*M8_RECORD_BYTES+1,s,n+1);}
  assert(m8_records_append(v,ids,7,malloc,free)==7&&m8_records_count(v)==16);
  for(unsigned i=0;i<16;i++){const uint8_t *r=v->begin+(size_t)i*M8_RECORD_BYTES;record_text[i]=(const char *)r+RECORD_TEXT;}
  /* Stock record 2 also holds, after its own id, bytes that read as a module record (Camera's): a pointer to them is inside the
   * vector but off a record boundary. */
  uint8_t *r2=v->begin+(size_t)RECORD_TWO*M8_RECORD_BYTES;const char *cam=m8_record_ids[TIO_TILE_CAMERA];size_t n2=m8_id_len((const char *)r2+RECORD_TEXT),nc=strlen(cam);
  uint8_t *fake=r2+RECORD_TEXT+n2+1;assert(fake+RECORD_TEXT+nc+1<=r2+M8_RECORD_BYTES);fake[0]=(uint8_t)(nc<<1);memcpy(fake+RECORD_TEXT,cam,nc+1);   /* short form: length << 1, the text, its NUL */
  off_boundary=(const char *)fake+RECORD_TEXT;assert(m8_record_tile(fake)==TIO_TILE_CAMERA&&tile_of(words,RECORD_TWO)<0);}
 for(int i=-1;i<18;i++)assert(tile_of(words,i)==(i>=9&&i<16?ids[i-9]:-1));
 /* The tile hook: a vector of 16 tiles at TIO_STOCK_MENU_TILE_BEGIN, each emptied before its call and filled by stock's
  * builder (the stub above) with its own object and image, so the hook can only read them after that call. A stock
  * record's tile is stock's alone. A module record's tile gets its image hidden and the glyph drawn as a child of the tile
  * object, each rect a child of the glyph. A tile with no object gets nothing more; one with no image gets only the glyph;
  * an unarmed menu's tiles are stock's. This checks our code's use of TIO_STOCK_MENU_TILE_OBJ and
  * TIO_STOCK_MENU_TILE_IMAGE against this host model only, not that stock keeps the object and the image at those
  * offsets: TIO_STOCK_MENU_TILE_OBJ has its two stock witnesses in tests/stock_layout_test.py, and
  * TIO_STOCK_MENU_TILE_IMAGE has one there and a run-time second witness from the emulator read E4. */
 {enum {TILES=16};_Alignas(16) static uint8_t tiles[TILES*TIO_STOCK_MENU_TILE_BYTES];static int objects[TILES],images[TILES];uint8_t *at[TILES];
  _Static_assert(TILES==STOCK_TILES,"one stub entry per tile");
  for(unsigned i=0;i<TILES;i++){at[i]=tiles+i*TIO_STOCK_MENU_TILE_BYTES;stock_obj[i]=&objects[i];stock_img[i]=&images[i];}
  put(words,TIO_STOCK_MENU_TILE_BEGIN,tiles);put(words,TIO_STOCK_MENU_TILE_END,tiles+sizeof tiles);
  for(int i=0;i<TILES;i++){unsigned s=stock_tiles,h=hides;creates=0;hidden_obj=NULL;memset(at[i],0,TIO_STOCK_MENU_TILE_BYTES);
   m8_hook_tile(words,i);assert(stock_tiles==s+1&&stock_tile_i==i&&deletes==0);
   if(i<9){assert(hides==h&&creates==0);continue;}
   assert(hides==h+1&&hidden_obj==&images[i]&&creates>1&&made_parent[0]==&objects[i]);
   for(unsigned k=1;k<creates;k++)assert(made_parent[k]==&made[0]);}
  stock_obj[12]=NULL;memset(at[12],0,TIO_STOCK_MENU_TILE_BYTES);{unsigned s=stock_tiles,h=hides;creates=0;m8_hook_tile(words,12);assert(stock_tiles==s+1&&hides==h&&creates==0);}
  stock_obj[12]=&objects[12];
  stock_img[13]=NULL;memset(at[13],0,TIO_STOCK_MENU_TILE_BYTES);{unsigned s=stock_tiles,h=hides;creates=0;m8_hook_tile(words,13);assert(stock_tiles==s+1&&hides==h&&creates>1&&made_parent[0]==&objects[13]);}
  stock_img[13]=&images[13];
  unarmed=true;memset(at[9],0,TIO_STOCK_MENU_TILE_BYTES);{unsigned s=stock_tiles,h=hides;creates=0;m8_hook_tile(words,9);assert(stock_tiles==s+1&&hides==h&&creates==0);}unarmed=false;
  put(words,TIO_STOCK_MENU_TILE_BEGIN,NULL);put(words,TIO_STOCK_MENU_TILE_END,NULL);}
 /* Launch by id: a stock record goes to stock's launch with its own id; a module record opens that module, after the knob cancel, and
  * fm_sync runs after the page opened (the grid hides in the same event). The board notes the launch (its guard on). */
 for(unsigned i=0;i<16;i++){unsigned sl=stock_launches,o=opens,s=syncs,c=canceled,b=board_notes;opened=UINT32_MAX;
  assert(m8_hook_launch_id(record_text[i]));assert(board_notes==b+1);
  if(i<9)assert(stock_launches==sl+1&&stock_launched==record_text[i]&&opens==o&&syncs==s&&canceled==c&&board_note==record_text[i]);
  else assert(stock_launches==sl&&opens==o+1&&opened==ids[i-9]&&syncs==s+1&&synced_after==opens&&canceled==c+1&&!strncmp(board_note,"Turbo",5));}
 assert(storage.page==(M8Page *)(void *)words&&storage.last_session==100&&reports==1&&last_trace==90);   /* the Display page opened once, session 100 */
 /* Not a record of the list: the same text elsewhere, a pointer off a record boundary, NULL: stock's launch. Unarmed, no menu, or the
  * board guard off: no module launch beyond the guard's rule. */
 {char copy[16];strcpy(copy,record_text[14]);unsigned sl=stock_launches,o=opens;
  assert(m8_hook_launch_id(copy)&&m8_hook_launch_id(record_text[14]+1)&&m8_hook_launch_id(off_boundary)&&m8_hook_launch_id(NULL));assert(stock_launches==sl+4&&opens==o&&stock_launched==NULL);}
 unarmed=true;{unsigned sl=stock_launches,o=opens,b=board_notes;assert(m8_hook_launch_id(record_text[12]));assert(stock_launches==sl+1&&opens==o&&board_notes==b);}unarmed=false;
 menu=NULL;{unsigned sl=stock_launches,o=opens;assert(m8_hook_launch_id(record_text[12]));assert(stock_launches==sl+1&&opens==o);}menu=words;
 guard_on=false;{unsigned o=opens,b=board_notes;assert(m8_hook_launch_id(record_text[12])&&opens==o+1&&board_notes==b);}guard_on=true;
 /* The Display page needs a fresh session id: a wrapped one opens nothing (trace 38). */
 storage.page=NULL;storage.last_session=UINT32_MAX;{unsigned o=opens;assert(m8_hook_launch_id(record_text[9+2]));assert(opens==o&&last_trace==38&&!storage.page);}storage.last_session=0;
 /* m8_page_up: any module page, service or tail page is up. */
 assert(!m8_page_up(words));{bool *up[]={&camera_up,&apps_up,&focus_up,&music_up,&nav_up,&tuner_up};for(unsigned k=0;k<6;k++){*up[k]=true;assert(m8_page_up(words));*up[k]=false;}}
 storage.page=(M8Page *)(void *)words;assert(m8_page_up(words));storage.page=NULL;unarmed=true;camera_up=true;assert(!m8_page_up(words));camera_up=false;unarmed=false;
 /* Event: with no page up every key and every confirm goes to stock's list handler (which launches by id); a confirm while a module
  * service shows is swallowed, and with a page open the press goes to that page. */
 {unsigned s=stock_events,c=canceled;calibrated=true;assert(m8_hook_event(words,NULL));assert(stock_events==s+1&&!calibrated&&canceled==c+1);}
 {bool *up[]={&camera_up,&apps_up,&music_up,&tuner_up};for(unsigned k=0;k<4;k++){unsigned s=stock_events;*up[k]=true;assert(m8_hook_event(words,NULL));assert(stock_events==s);*up[k]=false;}}
 back_blocked=true;{unsigned s=stock_events;assert(m8_hook_event(words,NULL)&&stock_events==s);}back_blocked=false;
 storage.page=(void *)words;{unsigned s=stock_events;assert(m8_hook_event(words,NULL));assert(knob_presses==1&&knob_wheels==0&&knob_page==words&&stock_events==s);}
 /* A page up: a key other than confirm and back never reaches stock's list (it would move the list under the page); back does. */
 event_key=TIO_STOCK_KEY_CONFIRM^TIO_STOCK_KEY_BACK;{unsigned s=stock_events,c=canceled;assert(m8_hook_event(words,NULL));assert(stock_events==s&&canceled==c);}
 event_key=TIO_STOCK_KEY_BACK;{unsigned s=stock_events;assert(m8_hook_event(words,NULL));assert(stock_events==s+1);}
 storage.page=NULL;event_key=TIO_STOCK_KEY_CONFIRM^TIO_STOCK_KEY_BACK;{unsigned s=stock_events;assert(m8_hook_event(words,NULL));assert(stock_events==s+1);}   /* no page: stock's */
 nav_up=true;{unsigned s=stock_events;assert(m8_hook_event(words,NULL));assert(stock_events==s);}nav_up=false;
 event_code=TIO_STOCK_EVENT_KEY^TIO_STOCK_EVENT_DELETE;storage.page=(void *)words;{unsigned s=stock_events;assert(m8_hook_event(words,NULL));assert(stock_events==s+1);}storage.page=NULL;   /* not a key: stock's */
 event_code=TIO_STOCK_EVENT_KEY;event_key=TIO_STOCK_KEY_CONFIRM;
 /* F4: an unarmed menu is stock's: each hook calls stock once and nothing of the module; hide and destroy still cancel the knob. */
 unarmed=true;
 {unsigned m=module,h=stock_hides,c=canceled;m8_hook_hide(words);assert(stock_hides==h+1&&module==m&&canceled==c+1);}
 {unsigned m=module,d=stock_destroys,f=forgets,c=canceled;m8_hook_destroy(words);assert(stock_destroys==d+1&&forgets==f+1&&module==m&&canceled==c+1);}
 camera_up=true;{unsigned s=stock_events,c=canceled;assert(m8_hook_event(words,NULL));assert(stock_events==s+1&&canceled==c);}camera_up=false;
 unarmed=false;free(vec()->begin);
 puts("PASS native menu lifecycle 1.0.7.22: hide/destroy cancel the knob and an armed destroy disarms; a module record's tile hides its image and gets the glyph on its object, stock tiles and object-less tiles stay stock's; launch by id: stock ids to stock, module records open their page then fm_sync, off-list ids to stock; a page up keeps stock's list from every key but confirm and back; an unarmed menu is stock's");
}
#endif
