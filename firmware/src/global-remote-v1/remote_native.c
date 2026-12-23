/* STRIX 1.0.5.5 TMG4; stock dependencies rechecked on 1.0.6.11 and 1.0.7.22 (link.ld rows, stock_layout.h values).
 * Executed by LauncherThreadMsgHandler on the UI thread.
 * No button-driver simulation: that path blocks and includes reset/pair events.
 * Current native input interceptors retain ownership of global input policy.
 */
#include "remote.h"
#include "language_state.h"
#include "../common-v1/knob_detent.h"
#include "../common-v1/knob_fast.h"
#include "../common-v1/stock_lang.h"
#include "../diagnostics-v1/runtime_native.h"
extern void fm_language_changed(void),fm_sync(void *);
#include "../menu-grid-v2/menu_config.c"
#include "../menu-grid-v2/menu_files.inc"
#include "../menu-grid-v2/tile_native.h"
#include "../menu-grid-v2/tile_files.inc"
#include "lang_files.inc"
#include "../image-upload-test/native_file_bridge.h"
#include "../navigation-runtime-v1/menu9.h"
/* The shared card predicate
 * tio_card_up and the indev walk tio_indev_of_type (notif-v1/notif_card_up.c). */
#include "notif-v1/notif_card_up.h"
#include "font-v1/font_test.h"   /* tft_text_size */
#include <stddef.h>
#include <string.h>
#if TIO_BOARD_STORE
/* The board's stored record: its block, its two exports, its file I/O and the board message family. Everything of it in this
 * file sits inside #if TIO_BOARD_STORE, which also marks the code that runs while the boot guard has the board off: a layout
 * can then still be read and removed (tests/board_guard_gate_test.py lists its places). */
#include "../board-emu-v2/tb_cfg.h"
/* The store's trace lines, as board.c's TLOG: with TB_TRACE 0 they are compiled out, text and all, and nothing of the store is
 * logged. A failed send reaches the phone as its result code. */
#if TB_TRACE
#define BLOG(...) native_log(1,0,0,0,__VA_ARGS__)
#else
#define BLOG(...) do{if(0)native_log(1,0,0,0,__VA_ARGS__);}while(0)
#endif
#endif
extern void *stream_memalign(size_t,size_t),stream_free(void *),*stream_timer_next(void *),*stream_timer_create(void (*)(void *),uint32_t,void *);
extern uint32_t stream_tick(void),tap_random(void);
extern void *nav_monitors(void),*nav_input(void *),*nav_link(void *);
extern void *fm_system(void *);
#if TIO_BOARD
extern bool tb_guard_on(void);   /* board-emu-v2/tb_guard.c: this boot's guard decision exists and is on */
#endif
extern bool lock_on_ui_thread(void);   /* lock-v1/lock_native.c: the caller is on the LVGL thread */
extern unsigned tgr_ota_status(void *);
extern bool nav_bonded(void *),nav_folded(void *),focus_screen_on(void);
extern int nav_connection(unsigned),tdp_rnlink_send(unsigned,const uint8_t *,unsigned,void *);
extern const char *nav_top_app(void);
extern bool lock_native_locked(void),lock_native_message(const uint8_t *,unsigned);
extern bool battery_native_message(const uint8_t *,unsigned);
extern bool dump_native_message(const uint8_t *,unsigned);
extern bool shell_native_message(const uint8_t *,unsigned);   /* shell-v1/shell_native.h */
extern void *lock_media_ui(void);
extern bool media_native_message(void *,const uint8_t *,unsigned,bool);
extern void lock_boot_early(void);
extern void nav_screen_on(bool),native_report_activity(void);
extern void *tgr_indev_next(void *),*tgr_indev_group(void *),*tgr_indev_driver(void *);
extern unsigned tgr_indev_type(void *);
extern bool tgr_intercept(void *);
extern unsigned tgr_group_send(void *,uint32_t);
extern void tgr_raw_wheel(const void *),tgr_sim_wheel(int);
typedef struct {uint32_t magic;void *timer;TGRGate gate;TMLState menu;TLGLanguageState language;TTState tiles;TTVisible active;void *menu_app;bool settings_loaded,pending,applying,text_due,text_read;TKState knob;unsigned synthetic_depth;
 uint32_t remote_ms;bool remote_step;   /* when the phone remote last turned the knob (tio_knob_fast) */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
 bool failed,held;   /* held: a rebuild of stock's waits for the open module page (fm_tiles_hold) */
 TKFast fast;   /* the app list's knob turn (tio_knob_counts) */
 TKFEnd end;   /* the same turn, for the list's joined ends (tio_knob_wrap) */
#endif
#if TIO_BOARD_STORE
 TBCfgBlock *board;   /* the stored record's block (heap, made once, never freed); NULL until the board or its family needs it */
#endif
} Control;
static void tick(void *);
#if TIO_BOARD_STORE
extern void native_log(unsigned,unsigned,unsigned,unsigned,const char *,...);
static void board_tick(Control *c);
#endif
/* The top page's package name when the remote may act at all (no OTA running, bonded, phone connected, not folded),
 * else NULL. Both gates below start here, so neither admits anything while one of these conditions fails. */
static const char *gate_top(void){
 void *m=nav_monitors(),*i=m?nav_input(m):NULL,*l=m?nav_link(m):NULL;
 void *sys=m?fm_system(m):NULL;
 if(!i||!l||!sys||tgr_ota_status(sys)!=0||!nav_bonded(l)||!nav_connection(TIO_STOCK_LINK_CONNECTED)||nav_folded(i))return NULL;
 if(lock_native_locked())return NULL;   /* PIN lock: while locked no remote input, knob lease or settings family is admitted */
 return nav_top_app();
}
static bool listed(const char *top){
 /* Positive list. OTA, payment, factory/MMI and unknown native apps excluded.
  * Custom music/read/navigation/focus/app views share the launcher package. */
 static const char *const names[]={"com.rayneo.liteos.launcher","com.rayneo.liteos.recorder","com.rayneo.liteos.prompter","com.rayneo.liteos.aiSubtitle","com.rayneo.liteos.conversationAssist","com.rayneo.liteos.assistant","com.rayneo.liteos.todo","com.rayneo.liteos.notification"};
 for(unsigned j=0;j<sizeof names/sizeof *names;j++)if(!strcmp(top,names[j]))return true;
 return false;
}
/* The settings, diagnostics and knob-lease gate: the listed apps only. */
static bool allowed(void){const char *top=gate_top();return top&&listed(top);}
/* The remote's knob and crown input gate: the listed apps and stock Navigation (input
 * only). The name is the one stock's launcher app table gives its Navigation entry; tests/remote_app_name_test.py reads
 * that entry from the stock image and compares it with the one string literal in this function. */
static bool input_allowed(void){const char *top=gate_top();return top&&(listed(top)||!strcmp(top,"com.rayneo.liteos.navigation"));}
#if TIO_BOARD_STORE
static Control *control_by(bool board){
#else
static Control *control(void){
#endif
 void *t=NULL;for(unsigned j=0;j<512;j++){t=stream_timer_next(t);if(!t)break;if(*(void(**)(void*))((uint8_t*)t+TIO_STOCK_TIMER_CB)==tick){Control *c=*(Control**)((uint8_t*)t+TIO_STOCK_TIMER_USER);return c&&c->magic==0x54475231&&c->timer==t?c:NULL;}if(j==511)return NULL;}
 Control *c=stream_memalign(8,sizeof *c);if(!c)return NULL;memset(c,0,sizeof *c);c->magic=0x54475231;c->timer=stream_timer_create(tick,1000,c);if(!c->timer){stream_free(c);return NULL;}c->menu.stored=(TMLStored){.rows=3,.bank=1,.readable=true};tt_default(&c->tiles.stored.config);c->tiles.stored.bank=1;c->tiles.stored.readable=true;tt_compact(&c->tiles.stored.config,&c->active);c->text_due=true;
#if TIO_BOARD_STORE
 BLOG("[TurboBoard] control made by=%s",board?"board":"other");   /* who made the controller */
#endif
 return c;
}
#if TIO_BOARD_STORE
static Control *control(void){return control_by(false);}
#endif
/* Read-only scan used by label renderers: never create a controller here. */
static Control *find(void){
 void *t=NULL;for(unsigned j=0;j<512;j++){t=stream_timer_next(t);if(!t)return NULL;
  if(*(void(**)(void*))((uint8_t*)t+TIO_STOCK_TIMER_CB)==tick){Control *c=*(Control**)((uint8_t*)t+TIO_STOCK_TIMER_USER);return c&&c->magic==0x54475231&&c->timer==t?c:NULL;}}
 return NULL;
}
/* The live knob detent D (knob_detent.h): the D of the stored menu record. Once the menu has loaded the settings that record is in the control state;
 * before that (no control state yet, or one the first menu show has not filled) it is read from the same two-bank file through the same loader the menu
 * uses (tml_load), so the status, the wheel inputs and the remote step answer the same before the menu is first shown as after. It is 400 only when nothing
 * readable is stored. No control state is created and nothing is written. The D of the first load in which both banks read
 * without an I/O error is kept in the lock's heap state (lock_knob_detent_slot) until the next write through tml_io (menu_files.inc), so
 * the held knob path (tgr_knob_held) does not read the files on every read. A load with a read error is not kept and is read again
 * next time; with no lock state (slot NULL) every read loads. */
/* The kept word is the D in its low KNOB_D_BITS bits and the fast-turn level above them, as 1 + the level (0 reads as the default). */
enum {KNOB_D_BITS=12};
_Static_assert(TML_DETENT_MAX<(1<<KNOB_D_BITS)&&(TML_FAST_LEVELS<<KNOB_D_BITS)<=UINT16_MAX,"D and the level fit the kept word");
_Static_assert((int)TML_FAST_LEVELS==(int)TKF_LEVELS&&(int)TML_FAST_DEFAULT==(int)TKF_LEVEL_DEFAULT,"the record and the rule share the levels");
static unsigned knob_word(Control *c){
 TMLStored stored;uint16_t *kept=NULL;
 if(c&&c->settings_loaded)stored=c->menu.stored;
 else{kept=lock_knob_detent_slot();if(kept&&*kept)return *kept;stored=tml_load(&tml_io);}
 unsigned d=tml_detent(&stored);d=tml_detent_valid(d)?d:TML_DETENT_DEFAULT;
 const unsigned word=d|(tml_fast(&stored)+1u)<<KNOB_D_BITS;
 if(kept&&stored.readable)*kept=(uint16_t)word;   /* D is 300..600: never 0 */
 return word;
}
static unsigned detent_of(Control *c){return knob_word(c)&((1u<<KNOB_D_BITS)-1u);}
unsigned tio_knob_detent(void){return detent_of(find());}
/* The fast-turn level (knob_fast.h) for a knob event at `now`: the stored setting, and TKF_OFF while a step of the phone remote is on its
 * way to the page, because the remote sends whole steps and each must stay one item. No control state is created and nothing is written. */
#define REMOTE_STEP_MS 150u   /* the LVGL half of a remote step comes with a later knob poll */
static unsigned fast_of(Control *c,uint32_t now){
 if(c&&c->remote_step){if((uint32_t)(now-c->remote_ms)<REMOTE_STEP_MS)return TKF_OFF;c->remote_step=false;}
 const unsigned level=knob_word(c)>>KNOB_D_BITS;return level?level-1u:TKF_LEVEL_DEFAULT;
}
unsigned tio_knob_fast(uint32_t now){return fast_of(find(),now);}
#if defined(TD_STOCK_10722) && TD_STOCK_10722
/* Raw counts over the app list (menu10.c m8_hook_knob): the extra counts for a fast turn, 0 without a control state. The turn's state is
 * here and not in the grid's controller because the list also runs without the grid. */
int32_t tio_knob_counts(int32_t delta,int index,int count,uint32_t now){
 Control *c=find();if(!c)return 0;
 const unsigned level=fast_of(c,now);   /* this also ends an old remote step */
 if(c->remote_step)tkf_end_stop(&c->end);else tkf_end_turn(&c->end,delta,now,index);
 return tkf_counts(&c->fast,delta,now,count<TKF_LONG?TKF_OFF:level,index,count);
}
/* Stock's sum of this turn went past an end of the app list (menu10.c m8_hook_knob): true when the list goes on at the other end, false when
 * a fast turn brought it here (knob_fast.h tkf_end_held) or there is no control state. When it goes on, both turns start over there. */
bool tio_knob_wrap(void){
 Control *c=find();if(!c||tkf_end_held(&c->end))return false;
 tkf_stop(&c->fast);tkf_end_stop(&c->end);return true;
}
#endif
/* The card hold (lock-v1 wheel_read_held, its only caller), LVGL thread, called on each held wheel read that read at least
 * one knob sample. The hold withholds the knob's raw counts from m8_hook_wheel, so a phone-started calibration session would
 * end FINISHED with a short count: an ACTIVE session is cancelled here instead (the phone reports "canceled", as for an
 * open detail view). One find(); the live detent is returned exactly as tio_knob_detent() returns it. */
unsigned tgr_knob_held(uint32_t now){Control *c=find();if(c&&c->knob.state==TK_ACTIVE)tk_cancel(&c->knob,now);return detent_of(c);}
/* The language of our pages: RayNeo's for the glasses (stock_lang.h). The value a phone stored with a TLG message is used only while
 * RayNeo has none. */
unsigned tio_lang(void){const unsigned own=tio_stock_lang();if(own!=TIO_LANG_NONE)return own;Control *c=find();return c?c->language.lang:TLG_EN;}
/* The same for a page drawn before the launcher menu loaded the settings (the PIN lock at boot): RayNeo's language first. Only when there
 * is none, the loaded value, or else a read of the stored record with no side effects. */
unsigned tio_lang_stored(void){const unsigned own=tio_stock_lang();if(own!=TIO_LANG_NONE)return own;Control *c=find();if(c&&c->settings_loaded)return c->language.lang;TLSStored st=tls_load(&tls_io);return st.lang==TLG_ZH?TLG_ZH:TLG_EN;}
unsigned fm_menu_rows(void){Control *c=control();if(c&&!c->settings_loaded){
 c->menu.stored=tml_load(&tml_io);c->tiles.stored=tt_load(&tt_io);if(tlg_state_load(&c->language,&tls_io))fm_language_changed();c->tiles.loaded=true;c->settings_loaded=true;c->pending=true;c->text_due=true;
 }return c?c->menu.stored.rows:3;} /* 1 carousel, 2 or 3 grid rows; tml_load only returns those */
void fm_tile_snapshot(TTVisible *out){Control *c=find();if(c){*out=c->active;return;}TTConfig defaults;tt_default(&defaults);(void)tt_compact(&defaults,out);}
unsigned fm_tile_count(void){Control *c=find();return c?c->active.count:TT_ITEMS;}
unsigned fm_tile_id(unsigned rank){Control *c=find();if(c)return rank<c->active.count?c->active.ids[rank]:255;return rank<TT_ITEMS?rank:255;}
unsigned fm_tile_rank(unsigned id){Control *c=find();if(c)return id<TT_ITEMS?c->active.rank[id]:255;return id<TT_ITEMS?id:255;}
bool fm_tiles_busy(void){Control *c=find();return c&&c->applying;}
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
extern void native_snap(void *);
/* Writes stock's selected index, motion count and shown frame, so only to a menu whose constructor check armed the
 * module's tail (menu9.h m8_tail): an unarmed menu stays stock's and this writes nothing. */
bool fm_tiles_apply(void *app){
 if(!m8_tail(app))return false;
 Control *c=find();if(!c||!app||!c->settings_loaded||c->applying||(!c->pending&&c->menu_app==app))return false;
 TTVisible next;if(!tt_compact(&c->tiles.stored.config,&next))return false;
 unsigned selected=*(uint32_t *)((uint8_t *)app+TIO_STOCK_MENU_SELECTED);unsigned id=selected<c->active.count?c->active.ids[selected]:TT_CAMERA;
 c->applying=true;native_snap(app); /* old map/count: stop old motion first */
 unsigned rank=id<TT_ITEMS?next.rank[id]:255;if(rank==255)rank=next.rank[TT_CAMERA];
 c->active=next;c->menu_app=app;c->pending=false;
 *(uint32_t *)((uint8_t *)app+TIO_STOCK_MENU_MOTION+TIO_STOCK_MOTION_COUNT)=next.count;*(uint32_t *)((uint8_t *)app+TIO_STOCK_MENU_SELECTED)=rank;*(uint32_t *)((uint8_t *)app+TIO_STOCK_MENU_FRAME)=UINT32_MAX;
 native_snap(app);c->applying=false;return true;
}
#else
/* 1.0.7.22: stock builds the menu's list and has no
 * native_snap. The records hook (menu10.c m8_hook_records) adopts the stored order and hide mask for an armed menu and
 * appends the visible module tiles; a later change reaches stock's list through stock's own rebuild, which runs the
 * records hook again. Nothing here writes to the menu object. */
bool fm_tiles_adopt(void *app,TTVisible *out){
 Control *c=find();if(!m8_tail(app)||!c||!c->settings_loaded)return false;
 TTVisible next;if(!tt_compact(&c->tiles.stored.config,&next))return false;
 c->active=next;c->menu_app=app;c->pending=false;*out=next;return true;
}
/* Keep the stored order pending after a failed append. Retry once per plain show, not on each sync. */
void fm_tiles_unadopt(void *app){Control *c=find();if(c&&c->menu_app==app){c->pending=true;c->failed=true;}}
void fm_tiles_retry(void *app){Control *c=find();if(c&&(!c->menu_app||c->menu_app==app))c->failed=false;}
/* Stock's own rebuild, asked at its start (menu10.c m8_hook_rebuild_held). With no page up it runs now, and an older one
 * that still waited is done with it. Without loaded settings fm_tiles_apply would never run it, so it runs now as well. */
bool fm_tiles_hold(void *app,bool page_up){
 Control *c=find();if(!m8_tail(app)||!c||!c->settings_loaded)return false;
 c->held=page_up;return page_up;
}
extern bool fm_menu_plain(void *);
/* Only over a plain menu (shown, no module page up, screen on): stock's rebuild deletes and redraws every tile. A held
 * rebuild of stock's runs here too, once: the mark goes first, and it does not wait for the next show after a failed append. */
bool fm_tiles_apply(void *app){
 if(!m8_tail(app)||!fm_menu_plain(app))return false;
 Control *c=find();if(!c||!c->settings_loaded||c->applying||(!c->held&&(c->failed||(!c->pending&&c->menu_app==app))))return false;
 c->held=false;c->applying=true;m8_menu_rebuild(app);c->applying=false;return true;
}
#endif
#if defined(TD_STOCK_10722) && TD_STOCK_10722
void fm_tiles_forget(void *app){Control *c=find();if(c&&c->menu_app==app){tk_cancel(&c->knob,stream_tick());c->failed=c->held=false;c->menu_app=NULL;c->pending=true;TTConfig defaults;tt_default(&defaults);tt_compact(&defaults,&c->active);}}
#else
void fm_tiles_forget(void *app){Control *c=find();if(c&&c->menu_app==app){tk_cancel(&c->knob,stream_tick());c->menu_app=NULL;c->pending=true;TTConfig defaults;tt_default(&defaults);tt_compact(&defaults,&c->active);}}
#endif

extern bool fm_menu_plain(void *);
bool tgr_runtime_allowed(void){return allowed();}
unsigned tgr_knob_command(void *app,const TDCommand *q,uint32_t now){
 if(!q)return TK_UNAVAILABLE;bool ok=allowed()&&app&&fm_menu_plain(app);Control *c=control();if(!c)return TK_UNAVAILABLE;
 if(!ok){tk_cancel(&c->knob,now);return TK_BLOCKED;}if(c->menu_app!=app||!c->settings_loaded)return TK_UNAVAILABLE;
 if(q->op==TDQ_KNOB_START)return tk_start(&c->knob,q->session,q->sequence,q->lease_ms,now,true);
 if(q->op==TDQ_KNOB_STOP)return tk_stop(&c->knob,q->session,q->sequence,now,true);return TK_UNAVAILABLE;
}
/* Lifecycle hooks must not allocate or load settings before first show. */
void tgr_knob_cancel(void *app,uint32_t now){Control *c=find();if(c&&app&&c->menu_app==app)tk_cancel(&c->knob,now);}
void tgr_knob_observe(void *app,int32_t delta,uint32_t now){Control *c=find();if(!c||c->knob.state!=TK_ACTIVE)return;bool ok=c->menu_app==app&&allowed()&&fm_menu_plain(app);tk_observe(&c->knob,delta,now,ok,c->synthetic_depth!=0);}
#if TIO_BOARD
_Static_assert(!(TD_CAPS_SENT&TD_CAP_BOARD_STORE)||TIO_BOARD_STORE,"glasses that say they take a layout have the store");
#endif
void tgr_runtime_snapshot(TDSample *s){
 if(!s)return;s->caps=TD_CAPS_SENT;s->detent=tio_knob_detent(); /* the persisted D (400 when none is stored), with or without a control state */
 s->extension_valid&=TD_EXT_NAND;s->tile_generation=s->settings_flags=0;s->language=s->language_source=0;
 s->calibration_state=0;s->calibration_window=s->calibration_elapsed=s->calibration_samples=s->calibration_sequence=0;s->calibration_net=0;s->calibration_absolute=0;
 /* The language our pages use: RayNeo's, known with or without a control state, or else the stored one once it is loaded. */
 const unsigned own=tio_stock_lang();
 if(own!=TIO_LANG_NONE){s->extension_valid|=TD_EXT_LANGUAGE;s->language=(uint8_t)own;s->language_source=TLG_SOURCE_GLASSES;}
 Control *c=find();if(!c)return;
 if(c->settings_loaded){s->extension_valid|=TD_EXT_TILES|TD_EXT_LANGUAGE;s->tile_generation=c->tiles.stored.generation;if(own==TIO_LANG_NONE){s->language=c->language.lang;s->language_source=c->language.source;}s->settings_flags=(c->tiles.stored.readable?1u:0u)|(c->language.stored.readable?2u:0u)|(c->pending?4u:0u);}
 tk_poll(&c->knob,stream_tick(),allowed()&&c->menu_app&&fm_menu_plain(c->menu_app));
 if(c->knob.window){s->extension_valid|=TD_EXT_CALIBRATION;s->calibration_state=c->knob.state;s->calibration_window=c->knob.window;s->calibration_elapsed=c->knob.elapsed;s->calibration_samples=c->knob.samples;s->calibration_net=c->knob.net;s->calibration_absolute=c->knob.absolute;s->calibration_sequence=c->knob.sequence;}
}
/* The stored text size goes to the fonts of RayNeo's pages here, from this file's own timer on the LVGL thread, and not
 * where the record is read: that can be in the start, before the fonts are in. It waits for the board guard's decision,
 * about 30 s after a start, so a start that keeps failing stays at the size the font module puts in by itself.
 * Stock makes the menu, whose first list loads the settings, only at the first press on the board or for a page of ours:
 * without it the record is read here, once. The board's show makes the controller right after the guard's decision, so
 * this timer runs by then. */
static void text_tick(Control *c){
 _Static_assert((int)TFT_TEXT_SMALL==(int)TML_TEXT_SMALL&&(int)TFT_TEXT_MEDIUM==(int)TML_TEXT_MEDIUM,"one numbering of the text sizes");
#if TIO_BOARD
 if(!c->text_due||!tb_guard_on())return;
 if(!c->settings_loaded&&!c->text_read){c->menu.stored=tml_load(&tml_io);c->text_read=true;}
 if(tft_text_size(tml_text(&c->menu.stored)))c->text_due=false;
#else
 (void)c;
#endif
}
static void tick(void *t){Control *c=*(Control**)((uint8_t*)t+TIO_STOCK_TIMER_USER);
#if TIO_BOARD_STORE
 if(c)board_tick(c);   /* the token's expiry, and the 10 s load retry while the store is not ready */
#endif
 if(c){bool ok=allowed();tk_poll(&c->knob,stream_tick(),ok&&c->menu_app&&fm_menu_plain(c->menu_app));if(!input_allowed()||(uint32_t)(stream_tick()-c->gate.seen)>15000)memset(&c->gate,0,sizeof c->gate);if(!ok||(uint32_t)(stream_tick()-c->menu.issued)>120000)c->menu.token=0;if(!ok||(uint32_t)(stream_tick()-c->tiles.issued)>120000)c->tiles.token=0;text_tick(c);}
#if defined(TD_STOCK_10722) && TD_STOCK_10722
 /* A held rebuild when the page has closed: the grid's own timer is quicker, but the carousel layout has none, and most
  * pages close without an fm_sync. fm_sync runs it only over a plain menu. */
 if(c&&c->held&&c->menu_app)fm_sync(c->menu_app);
#endif
}
/* The input device of an LVGL type (2 = the keypad, 4 = the encoder) is tio_indev_of_type (notif-v1/notif_card_up.c), the
 * 16-step walk that the knob paging callback uses too. */
/* Raw counts for one remote step. In the launcher it is D, the live detent (tio_knob_detent), 300 to 600. On 1.0.7.22 stock's app list takes 295
 * to 882 counts from rest as one app, so D is one app there, past an end too; the TIO pages (wheel_input.h, music_input.h) take D as one step.
 * In stock apps the simulated encoder step moves one item; the raw counts feed the input service's accumulator (threshold 900, path not
 * decoded); 600 (TK_DETENT_LEGACY) is the detent of older firmware. */
static unsigned inject_counts(void){const char *top=nav_top_app();return top&&!strcmp(top,"com.rayneo.liteos.launcher")?tio_knob_detent():TK_DETENT_LEGACY;}
static unsigned inject(unsigned op){
 if(!input_allowed())return TGR_BLOCKED;
 Control *c=find();if(c)tk_cancel(&c->knob,stream_tick());
 if(!focus_screen_on()){native_report_activity();nav_screen_on(true);return TGR_WAKE_ONLY;}
 if(op==TGR_PREVIOUS||op==TGR_NEXT){
  void *d=tio_indev_of_type(4);if(!d)return TGR_UNAVAILABLE;uint8_t *driver=tgr_indev_driver(d);if(!driver)return TGR_UNAVAILABLE;
  if(*(int16_t*)(driver+TIO_STOCK_ENCODER_STEP))return TGR_BUSY; /* Never overwrite a pending step. */
  int step=op==TGR_NEXT?1:-1;
  /* Mirror hardware: raw listener first, then LVGL detent. Native raw input
   * struct is {int32 x,y; uint64 time_us}, seen in rayneo_wheel_read. Stock steps
   * by driver[TIO_STOCK_ENCODER_REVERSE] ? sign(x) : -sign(x), so this x gives back step. */
  const int counts=(int)inject_counts();
  struct raw_sample {int32_t x,y;uint64_t time;} raw={driver[TIO_STOCK_ENCODER_REVERSE]?step*counts:-step*counts,0,(uint64_t)stream_tick()*1000};
  _Static_assert(offsetof(struct raw_sample,time)==8&&sizeof raw==16,"raw wheel sample {int32 x,y; uint64 time_us}");
  /* Over a plain notification card that owns the knob (the wheel hold's predicate) only the
   * LVGL step goes on, as the hold does for the real knob; the card pages and the screen behind it stays still.
   * The predicate reads G (tb_guard_on), which is safe only on the LVGL thread (tb_guard.c's store order); this file's
   * "UI thread" rule is checked first (lock_on_ui_thread: the held wheel read's task id), and off that thread, or before a
   * held read recorded it, the card counts as not up: the raw sample goes out and G is not read. */
  if(c){c->remote_ms=stream_tick();c->remote_step=true;}
  native_report_activity();if(c)c->synthetic_depth++;if(!(lock_on_ui_thread()&&tio_card_up(d)))tgr_raw_wheel(&raw);tgr_sim_wheel(step);if(c)c->synthetic_depth--;return TGR_OK;
 }
 void *d=tio_indev_of_type(2),*group=d?tgr_indev_group(d):NULL;if(!group)return TGR_UNAVAILABLE;
 uint32_t key=op==TGR_PRESS?TIO_STOCK_KEY_CONFIRM:TIO_STOCK_KEY_BACK;
 /* ABI copied from native rayneo_indev_keypad_proc, not a guessed LVGL type. */
 struct key_event {void *current,*original;uint32_t code;void *user,*parameter,*previous;uint32_t flags;} event={0};
 _Static_assert(sizeof event==28&&offsetof(struct key_event,code)==TIO_STOCK_EVENT_CODE&&offsetof(struct key_event,parameter)==TIO_STOCK_EVENT_PARAM,"32-bit pinned event ABI");
 event.code=TIO_STOCK_EVENT_KEY;event.parameter=&key;
 native_report_activity();if(!tgr_intercept(&event)){
  /* Interception can change pages/groups. Re-resolve instead of using stale. */
  d=tio_indev_of_type(2);group=d?tgr_indev_group(d):NULL;if(!group)return TGR_UNAVAILABLE;
  (void)tgr_group_send(group,key);
 }return TGR_OK;
}
void tgr_native_message(const TIONativeMessage *m){
 /* Preserve original handler + original payload disposal for EVERY message.
  * This function never takes ownership and never changes the message bytes. */
 lock_boot_early();   /* PIN lock: a launcher message also starts the lock if the early call was skipped */
 if(!m||m->id!=TIO_STOCK_MESSAGE_RNLINK||m->bytes!=74||!m->data)return;
 if(lock_native_message(m->data,m->bytes))return;   /* TLK: (PIN lock) has its own gate and answers while locked */
 if(battery_native_message(m->data,m->bytes))return;   /* TBQ: (battery readout, read-only) has its own gate and answers while locked */
 if(dump_native_message(m->data,m->bytes))return;   /* TDQ: (flash dump, read-only) has its own gate and refuses while locked */
 if(shell_native_message(m->data,m->bytes))return;   /* TSQ: (glasses shell, read-only) has its own gate and refuses while locked */
 if(media_native_message(lock_media_ui(),m->data,m->bytes,allowed()))return;   /* TMS: (the music switch); "off" needs no gate */
 uint8_t raw[32];TMLCommand layout;
 if(tml_uncarrier(m->data,m->bytes,raw,false)){
  if(!tml_decode(raw,sizeof raw,&layout))return;
  Control *c=control();if(!c)return;
  unsigned r=tml_accept(&c->menu,&layout,stream_tick(),layout.op==TML_QUERY?tap_random():0,allowed(),&tml_io);
  /* IO failure may have committed a valid inactive bank: reconcile actual state,
   * but never report success until flush/fsync/readback all passed. */
  fm_relayout(c->menu.stored.rows);
  if(r==TML_OK)c->text_due=true;   /* a query reads the record too */
  uint8_t out[74];tml_reply(raw,&c->menu,&layout,r);tml_carrier(out,raw,true);
  (void)tdp_rnlink_send(TIO_STOCK_RNLINK_BUSINESS,out,sizeof out,NULL);return;
 }
 if(tt_uncarrier(m->data,m->bytes,raw,false)){
  TTCommand q;if(!tt_decode(raw,sizeof raw,&q))return;Control *c=control();if(!c)return;
  uint32_t generation=c->tiles.stored.generation;
  unsigned r=tt_accept(&c->tiles,&q,stream_tick(),q.op==TT_QUERY?tap_random():0,allowed(),&tt_io);
  if(c->tiles.stored.readable&&c->tiles.stored.generation!=generation)c->pending=true;
  if(c->menu_app)fm_sync(c->menu_app);
  uint8_t out[74];tt_reply(raw,&c->tiles,&q,r);tt_carrier(out,raw,true);(void)tdp_rnlink_send(TIO_STOCK_RNLINK_BUSINESS,out,sizeof out,NULL);return;
 }
 if(tlg_uncarrier(m->data,m->bytes,raw,false)){
  TLGCommand flag;if(!tlg_decode(raw,sizeof raw,&flag))return;
  Control *c=control();if(!c)return;TLGReply reply;
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
  if(tlg_state_accept(&c->language,&flag,allowed(),&tls_io,&reply))fm_language_changed();
#else
  if(tlg_state_accept(&c->language,&flag,allowed(),&tls_io,&reply)){fm_language_changed();m8_menu_relabel();}   /* 1.0.7.22: stock relabels the module tiles */
#endif
  uint8_t out[74];tlg_reply_encode(raw,&reply);tlg_carrier(out,raw,true);
  (void)tdp_rnlink_send(TIO_STOCK_RNLINK_BUSINESS,out,sizeof out,NULL);return;
 }
 TGRCommand q;if(!tgr_uncarrier(m->data,m->bytes,raw,false)||!tgr_decode(raw,sizeof raw,&q))return;
 Control *c=control();if(!c)return;uint32_t now=stream_tick();
 unsigned r=tgr_accept(&c->gate,&q,now,q.op==TGR_HELLO?tap_random():0,input_allowed());
 if(r==TGR_OK&&q.op>=TGR_PREVIOUS&&q.op<=TGR_BACK)r=inject(q.op);
 uint8_t out[74];tgr_reply(raw,&c->gate,&q,r,stream_tick());tgr_carrier(out,raw,true);(void)tdp_rnlink_send(TIO_STOCK_RNLINK_BUSINESS,out,sizeof out,NULL);
}
#if TIO_BOARD_STORE
/* ---- the board's stored record ----
 * The block (tb_cfg.h TBCfgBlock, about 2,870 bytes) hangs off the controller: allocated once, by the first caller that
 * needs it (the board's show through tio_board_record_prepare, or a board message), never freed. The two exports serve the
 * board; tb_cfg_message is called from menu10.c's m8_hook_message after tc_native_message and before tgr_native_message. */
extern int td_gettid(void);
extern volatile uint8_t stock_pref_force_sync;   /* link.ld: RAM byte, nonzero while an OTA runs */
static const char *const tb_board_paths[]={"/mnt/nand_data/turbo_board_v1_0.cfg","/mnt/nand_data/turbo_board_v1_1.cfg"};
static void *board_alloc(void *ctx,size_t n){(void)ctx;return stream_memalign(8,n);}
static void board_release(void *ctx,void *p){(void)ctx;stream_free(p);}
/* "No such file" says that nothing is stored only when the volume is there: before the mount, stock's path search gives the
 * same error. As recovery-v1/target_io.c on_mounted: stock's lstat gives a mounted littlefs root mode 0777, a bare mount
 * directory 0444. statfs, which walks the volume, is asked only when that does not answer. Two functions, so that their
 * buffers are never on the stack together. */
#define BOARD_VOLUME "/mnt/nand_data"
#define BOARD_LFS_MAGIC 0x0a732923u
extern int re_lstat(const char *,void *),tap_fs_statfs(const char *,void *);
__attribute__((noinline)) static bool board_root_mounted(void){uint32_t st[40]={0};return !re_lstat(BOARD_VOLUME,st)&&(st[2]&0xf000u)==0x4000u&&(st[2]&0222u);}
__attribute__((noinline)) static bool board_statfs_mounted(void){uint32_t w[16]={0};return !tap_fs_statfs(BOARD_VOLUME,w)&&w[0]==BOARD_LFS_MAGIC&&w[2]&&w[4];}
static bool board_mounted(void){return board_root_mounted()||board_statfs_mounted();}
/* As tml_file_read, for up to TB_FILE_READ bytes: the bytes read, TB_IO_ABSENT for "no such file" on a mounted volume,
 * TB_IO_ERROR otherwise. The mount can finish between the open and the look at the volume, so only a second open, once the
 * volume is there, says that there is no file. */
static int board_file_read(void *ctx,unsigned bank,uint8_t *p,size_t cap){
 (void)ctx;if(bank>1||cap!=TB_FILE_READ)return TB_IO_ERROR;void *f=tap_fs_fopen(tb_board_paths[bank],"rb");
 if(!f){if(*tap_fs_errno()!=2||!board_mounted())return TB_IO_ERROR;f=tap_fs_fopen(tb_board_paths[bank],"rb");if(!f)return *tap_fs_errno()==2?TB_IO_ABSENT:TB_IO_ERROR;}
 size_t used=0;bool ok=true;while(used<cap){size_t n=tap_fs_fread(p+used,1,cap-used,f);if(n>cap-used||tap_fs_ferror(f)){ok=false;break;}used+=n;if(tap_fs_feof(f))break;if(!n){ok=false;break;}}
 if(tap_fs_fclose(f))ok=false;return ok?(int)used:TB_IO_ERROR;
}
/* As tml_file_write: the exact length, flush, fsync, close. */
static bool board_file_write(void *ctx,unsigned bank,const uint8_t *p,size_t n){
 (void)ctx;if(bank>1||!n||n>TB_FILE_MAX)return false;void *f=tap_fs_fopen(tb_board_paths[bank],"wb");if(!f)return false;
 size_t used=0;bool ok=true;while(used<n){size_t k=tap_fs_fwrite(p+used,1,n-used,f);if(!k||k>n-used||tap_fs_ferror(f)){ok=false;break;}used+=k;}
 if(ok&&tap_fs_fflush(f))ok=false;if(ok){int fd=tap_fs_fileno(f);if(fd<0||tap_fs_fsync(fd))ok=false;}if(tap_fs_fclose(f))ok=false;return ok;
}
/* A save whose read-back failed: the bank's magic overwritten with zeros, flushed and fsynced, so a load finds it bad. No
 * file at all is as good (nothing on disk to mistake). */
static bool board_file_kill(void *ctx,unsigned bank){
 (void)ctx;if(bank>1)return false;void *f=tap_fs_fopen(tb_board_paths[bank],"r+b");if(!f)return *tap_fs_errno()==2;
 static const uint8_t zero[4]={0,0,0,0};bool ok=tap_fs_fwrite(zero,1,4,f)==4&&!tap_fs_ferror(f);
 if(ok&&tap_fs_fflush(f))ok=false;if(ok){int fd=tap_fs_fileno(f);if(fd<0||tap_fs_fsync(fd))ok=false;}if(tap_fs_fclose(f))ok=false;return ok;
}
static const TBCfgIO board_io={NULL,board_file_read,board_file_write,board_file_kill,board_alloc,board_release};
/* The trace of every change of the active record (written here, where the block's file_gen is known). */
static void board_changed(const TBCfgBlock *b,const char *by){
 size_t n=tb_cfg_active_len(b);uint32_t rgen=n?tb_cfg_rd32(b->slot[b->active]+TB_FILE_HEAD+TB_REC_GENERATION):0u;
 BLOG("[TurboBoard] record serial=%u len=%u fgen=%u rgen=%u active=%u newest=%u ready=%u by=%s",(unsigned)b->serial,(unsigned)n,(unsigned)b->file_gen,(unsigned)rgen,(unsigned)b->active,(unsigned)b->newest,(unsigned)b->ready,by);
}
/* The boot guard for the store (tb_cfg.h TBCfgGuard), made new for each use: the decision can fall between two of them. */
static unsigned board_guard_layout(void *ctx){(void)ctx;return tb_guard_layout();}
static bool board_guard_put(void *ctx,unsigned lay){(void)ctx;return tb_guard_layout_put(lay);}
static bool board_guard_reset(void *ctx){(void)ctx;return tb_guard_reset();}
static TBCfgGuard board_guard(void){
 uint32_t r=tb_guard_report();
 return (TBCfgGuard){NULL,!(r&TBG_REP_NOT_ON),!(r&TBG_REP_UNKNOWN),r,board_guard_layout,board_guard_put,board_guard_reset};
}
static void board_load(TBCfgBlock *b,const char *by){
 uint8_t st[2];const TBCfgGuard g=board_guard();bool changed=tb_cfg_open(b,&board_io,&g,st);
 BLOG("[TurboBoard] store load by=%s bank0=%u bank1=%u ready=%u hold=%u",by,(unsigned)st[0],(unsigned)st[1],(unsigned)b->ready,(unsigned)b->hold);
 if(changed)board_changed(b,by);
}
/* The block of a controller, made when there is none. No file is opened. */
static TBCfgBlock *board_make(Control *c){
 if(!c)return NULL;
 if(!c->board){TBCfgBlock *b=stream_memalign(8,sizeof *b);if(!b){BLOG("[TurboBoard] store block none=heap");return NULL;}tb_cfg_init(b);c->board=b;}
 return c->board;
}
/* The same, loaded once. */
static TBCfgBlock *board_block(Control *c,const char *by){
 TBCfgBlock *b=board_make(c);
 if(b&&!b->loaded)board_load(b,by);
 return b;
}
/* Getter: never allocates, never loads (find(), not control()). */
const uint8_t *tio_board_record(size_t *len,uint32_t *serial){
 Control *c=find();size_t dn;const uint8_t *def=tb_strip_default(&dn);
 return tb_cfg_record(c?c->board:NULL,len,serial,def,dn);
}
/* The board's show only: may create the controller, allocate the block, run the first load. With the layout set aside the
 * layout files are not opened, so nothing in them can harm that start. The block is made all the same, for the last-app
 * memory. A message that came before the guard's decision has loaded without the check (hold 2): load again. */
void tio_board_record_prepare(void){
 TBCfgBlock *b=board_make(control_by(true));
 if(b&&tb_guard_layout()!=TBG_LAY_SUSPENDED&&(!b->loaded||b->hold==2))board_load(b,"prepare");
}
/* The last-app memory, one byte in the block. Both use find() and never
 * control(): with no controller or no block the getter returns 0 and the setter does nothing. The setter refuses the apps
 * that start work when they open (Recorder, Live captions, Live assist, Lifelog), the app list, quick actions, the schedule
 * list and the test ids (tb_app_rememberable); 0 clears. */
unsigned tio_board_last_app(void){Control *c=find();return c&&c->board?c->board->last_app:0u;}
void tio_board_last_app_set(unsigned app){Control *c=find();if(!c||!c->board||!tb_app_rememberable(app))return;c->board->last_app=(uint8_t)app;}
static void board_tick(Control *c){
 TBCfgBlock *b=c->board;if(!b)return;
 tb_cfg_expire(b,stream_tick());
 if(b->loaded&&!b->ready&&++b->retry>=TB_CFG_RETRY_TICKS)board_load(b,"retry");
}
/* Sends a reply built in raw (cap rawcap) and wire (cap wirecap). */
static void board_emit(const TBCfgPacket *a,uint8_t *raw,size_t rawcap,uint8_t *wire,size_t wirecap){
 size_t n=tb_cfg_packet(raw,rawcap,a,true);if(n)n=tb_cfg_wrap(wire,wirecap,raw,n,true);
 if(n)(void)tdp_rnlink_send(TIO_STOCK_RNLINK_BUSINESS,wire,(unsigned)n,NULL);
}
#if TB_CFG_GATE && TB_TRACE
/* gate_ota= is the gate's OTA status (tgr_ota_status); ota_byte= is the force-sync byte that blocks BEGIN, COMMIT and RESET
 * inside an open gate.
 * Trace only: when the gate refuses a board op, the first of gate_top()'s conditions that fails, read
 * again in gate_top()'s order right after the refusal (a condition can change between the two reads; the line then says
 * refused=none). The names: monitors (no monitor, input, link or system object), ota (tgr_ota_status nonzero), bonded,
 * connection (nav_connection(TIO_STOCK_LINK_CONNECTED) false), folded, pin (the PIN lock), top (no top app, or one not
 * on the positive list). */
static void board_gate_trace(const TBCfgPacket *q){
 void *m=nav_monitors(),*i=m?nav_input(m):NULL,*l=m?nav_link(m):NULL,*sys=m?fm_system(m):NULL;
 const char *top=NULL,*why;unsigned ota=0;
 if(!i||!l||!sys)why="monitors";
 else if((ota=tgr_ota_status(sys))!=0)why="ota";
 else if(!nav_bonded(l))why="bonded";
 else if(!nav_connection(TIO_STOCK_LINK_CONNECTED))why="connection";
 else if(nav_folded(i))why="folded";
 else if(lock_native_locked())why="pin";
 else if(!(top=nav_top_app())||!listed(top))why="top";
 else why="none";
 BLOG("[TurboBoard] cfg gate refused=%s gate_ota=%u ota_byte=%u top=%s op=%u seq=%u tid=%d",why,ota,(unsigned)stock_pref_force_sync,top?top:"-",(unsigned)q->op,(unsigned)q->seq,td_gettid());
}
#else
#define board_gate_trace(q) ((void)(q))
#endif
#if TB_TRACE
static void board_trace(const TBCfgPacket *q,const TBCfgPacket *a){
 BLOG("[TurboBoard] cfg op=%u sid=%08x seq=%u r=%u a=%u b=%u len=%u tid=%d",(unsigned)q->op,(unsigned)a->sid,(unsigned)q->seq,(unsigned)a->result,(unsigned)a->a,(unsigned)a->b,(unsigned)q->length,td_gettid());
 /* A GET reply's bytes, 32 to a line; 65 bytes on the stack. */
 static const char hex[]="0123456789abcdef";
 for(size_t at=0;at<a->length;at+=32){char line[65];size_t k=a->length-at<32?a->length-at:32;
  for(size_t i=0;i<k;i++){line[2*i]=hex[a->data[at+i]>>4];line[2*i+1]=hex[a->data[at+i]&15];}line[2*k]=0;
  BLOG("[TurboBoard] cfg get off=%u data=%s",(unsigned)(q->a+at),line);}
}
#else
#define board_trace(q,a) ((void)(q),(void)(a))
#endif
/* A reply that carries no data (BLOCKED or STORAGE before there is a block): 32 + 74 bytes on the stack. */
static void board_emit_small(const TBCfgPacket *q,unsigned result){
 TBCfgPacket a={.op=q->op,.result=(uint8_t)result,.sid=q->sid,.seq=q->seq};uint8_t raw[TB_CFG_HEAD],wire[TB_CFG_WIRE_MIN];
 board_trace(q,&a);board_emit(&a,raw,sizeof raw,wire,sizeof wire);
}
/* A message with the board's tag. Its own function, so that these buffers (about 380 bytes) are not on the stack while the PIN
 * lock starts or saves its state in tb_cfg_message. */
__attribute__((noinline)) static void board_message(const TIONativeMessage *m){
 uint8_t raw[TB_CFG_RAW_MAX];size_t n=tb_cfg_unwrap(m->data,m->bytes,raw,sizeof raw,false);if(!n)return;   /* not a whole packet */
 TBCfgPacket q;if(!tb_cfg_decode(raw,n,&q,false)){BLOG("[TurboBoard] cfg refused=codec bytes=%u",(unsigned)n);return;}
#if TB_CFG_GATE
 if(!tgr_runtime_allowed()){
  board_gate_trace(&q);
  Control *c=find();TBCfgBlock *b=c?c->board:NULL;
  if(!b){board_emit_small(&q,TB_R_BLOCKED);return;}
  TBCfgPacket a={.op=q.op,.result=TB_R_BLOCKED,.sid=q.sid,.seq=q.seq};board_trace(&q,&a);
  board_emit(&a,b->reply,TB_CFG_RAW_MAX,b->reply+TB_CFG_RAW_MAX,TB_CFG_WIRE_MAX);return;
 }
#endif
 TBCfgBlock *b=board_block(control(),"message");
 if(!b){board_emit_small(&q,TB_R_STORAGE);return;}
 uint32_t serial=b->serial;
 const TBCfgGuard g=board_guard();TBCfgEnv env={stream_tick(),0,true,stock_pref_force_sync!=0,&g};
#if TB_CFG_TEST_TOKEN
 if(q.op==TB_OP_QUERY)env.token=tb_cfg_test_token(q.c);
#else
 if(q.op==TB_OP_QUERY){env.token=tap_random();if(!env.token)env.token=1;}
#endif
 TBCfgPacket a;tb_cfg_handle(b,&q,&env,&board_io,&a);
 board_trace(&q,&a);
 if(b->serial!=serial)board_changed(b,"message");
 board_emit(&a,b->reply,TB_CFG_RAW_MAX,b->reply+TB_CFG_RAW_MAX,TB_CFG_WIRE_MAX);
}
/* Every message of the launcher comes by here (menu10.c m8_hook_message). The tag follows the text's length, one or two bytes. */
void tb_cfg_message(const TIONativeMessage *m){
 if(!m||m->id!=TIO_STOCK_MESSAGE_RNLINK||!m->data||m->bytes<TB_CFG_WIRE_MIN||m->bytes>TB_CFG_WIRE_MAX)return;
 if(memcmp(m->data+(m->data[5]&128?7:6),"TBS:",4))return;   /* not ours */
 lock_boot_early();   /* as tgr_native_message: the PIN lock is running before the gate is asked */
 board_message(m);
}
#endif
