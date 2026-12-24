/* Glasses PIN lock: the stock bindings (docs/lock-design.md §5-§8). Everything that changes the lock state runs on the
 * LVGL/UI thread: the key and wheel read hooks, the 250 ms tick, the TLK: message (LauncherThreadMsgHandler), boot (the
 * first of those calls) and the factory-reset worker (an LVGL timer). Other threads (the screen gate under the screen
 * controller mutex, the assistant and microphone gates) only read bytes this file keeps current; the screen gate also
 * reads the PMU clock and the stock fold state and writes two of those bytes.
 * Fail-closed rule: a dark panel is the failure state; nothing here can stop the phone link or an OTA. */
#include "lock_service.h"
#include "../media-v1/media_native.h"
#include "../dump-v1/dump_native.h"
#include "../shell-v1/shell_native.h"
#include "../notif-v1/notif_gone.h"
#include "../recovery-v1/refresh.h"
#include "lock_view.h"
#include "lock_anchor.h"
#if defined(TIO_EMU_ONLY) && TIO_EMU_ONLY && TD_STOCK_10722
#include "../recovery-v1/observe.h"
#endif
#include "../battery-v1/battery_hold.h"
#include "../common-v1/knob_detent.h"
#include "../common-v1/tio_ui.h"
#include "../navigation-runtime-v1/nav_lvgl.h"
#include <stddef.h>
#include <string.h>
extern void *tap_fs_fopen(const char *,const char *);
extern size_t tap_fs_fread(void *,size_t,size_t,void *),tap_fs_fwrite(const void *,size_t,size_t,void *);
extern int tap_fs_ferror(void *),tap_fs_feof(void *),tap_fs_fflush(void *),tap_fs_fileno(void *),tap_fs_fclose(void *);
extern int tap_fs_fsync(int),*tap_fs_errno(void),tap_fs_statfs(const char *,void *);
extern void native_log(unsigned,unsigned,unsigned,unsigned,const char *,...);
#include "lock_files.inc"
extern void *stream_memalign(size_t,size_t),stream_free(void *),*stream_timer_create(void (*)(void *),uint32_t,void *);
extern uint32_t stream_tick(void),tap_random(void);
extern int td_gettid(void);
extern int32_t tio_lv_obj_get_width(void *),tio_lv_obj_get_height(void *);
extern void *nav_monitors(void),*nav_input(void *),*nav_link(void *),*fm_system(void *),*fm_battery_monitor(void *);
extern int64_t fm_local_time(void *);
extern int fm_battery_level(void *);
extern void menu_text_align(void *,int,uint32_t),stream_invalidate(void *);
extern unsigned tgr_ota_status(void *);
extern bool nav_bonded(void *),nav_folded(void *),focus_screen_on(void);
extern int nav_connection(unsigned),tdp_rnlink_send(unsigned,const uint8_t *,unsigned,void *),nav_force_off(void);
extern void nav_screen_on(bool),*tgr_indev_driver(void *),*stream_display_next(void *);
extern void *tio_lv_obj_create_ex(void *,uint32_t);
extern void tio_lv_obj_delete(void *),tio_lv_obj_set_size(void *,int,int),tio_lv_obj_add_flag(void *,uint32_t),tio_lv_obj_remove_flag(void *,uint32_t);
extern void tio_lv_obj_move_to_index(void *,int32_t);
extern uint32_t nav_always_on(const char *);
extern void nav_release_always_on(const char *,uint32_t);
/* Stock focus mode ("Do Not Disturb"): the manager singleton pointer (RAM word; NULL until stock creates it). Read
 * directly, never through stock's getter, which allocates the manager when the pointer is NULL. */
extern void *volatile tio_focus_manager;
extern void tio_lv_obj_set_style_border_width(void *,int32_t,uint32_t),tio_lv_obj_set_style_radius(void *,int32_t,uint32_t);
extern void tio_lv_obj_set_style_pad_top(void *,int32_t,uint32_t),tio_lv_obj_set_style_pad_bottom(void *,int32_t,uint32_t);
extern void tio_lv_obj_set_style_pad_left(void *,int32_t,uint32_t),tio_lv_obj_set_style_pad_right(void *,int32_t,uint32_t);
extern void tio_lv_obj_set_style_bg_color(void *,uint32_t,uint32_t),tio_lv_obj_set_style_bg_opa(void *,uint8_t,uint32_t),native_align(void *,int,int,int);
extern unsigned tio_lang_stored(void);
#include "../lock_stock.h"   /* pmu_rtc_epoch, kws_enable/disable, key_queue_flush, ots_topic_read, neck_send, the gate prototypes */
#include "lock_motion_wire.h"
/* The wheel hold: the shared card predicate
 * tio_card_up (stage 1 loads, then the off switch G = the board guard's decision, then the stock calls) and the card
 * features' one test switch TIO_HOLD_FAULT_TEST, both from this header. */
#include "notif-v1/notif_card_up.h"
#include "stock_layout.h"
#include "font-v1/font_test.h"   /* tft_page_font16 and tft_text_covered, for the PIN screen's pixel font (pin_font below) */
extern void menu_text_font(void *,void *,uint32_t);
extern void native_report_activity(void);
/* global-remote-v1/remote_native.c, LVGL thread: one find(); cancels an ACTIVE phone-started knob calibration session (the
 * hold withholds its raw counts) and returns the live detent D (300..600), as tio_knob_detent() does. */
extern unsigned tgr_knob_held(uint32_t now);
/* Entry trampolines of the two patched stock read callbacks. */
extern void stock_key_read(void *,void *),stock_wheel_read(void *,void *);

/* TIO_LOCK_TRACE: emulator trace builds only (never a release); the two boot lines below are always logged. */
#ifdef TIO_LOCK_TRACE
#define TR(...) native_log(1,0,0,0,__VA_ARGS__)
#else
#define TR(...) ((void)0)
#endif
#define LOCK_MAGIC 0x544c4b31u   /* "TLK1" */
#define LOCK_TICK_MS 250u
#define KWS_REPEAT_MS 60000u
#define KEY_FACTORY_CONFIRM 0x3du   /* five presses + 3 s hold: always to stock */
#define KEY_REBOND 0x44u            /* the 5 s hold: always to stock */
#define KEY_RELEASED 0x49u
/* A valid PMU reading is a UTC time from 2024 to 2099; a failed PMU read converts to year 63636 (far future). */
#define PMU_MIN 1704067200ll
#define PMU_MAX 4102444800ll

typedef struct {
 uint32_t magic;void *timer;
 TLKService svc;
 /* Bytes read from other threads. */
 volatile uint8_t dark;          /* the screen gate refuses "on" */
 volatile uint8_t locked;        /* the assistant and microphone gates refuse */
 volatile uint8_t lock_request;  /* set by the screen and wake gates when the idle or fold time has passed; applied by the tick */
 volatile uint8_t cover_wake;    /* set by the screen gate at every "on" that stock asks for, taken by cover_settle: the display was dark */
 volatile uint32_t gate_fold_s;  /* PMU seconds the screen gate first saw the panel go off while folded */
 /* UI thread only. */
 void *cover;TLKView view;bool view_open;uint32_t view_ms;uint8_t lang;   /* view: 64-byte aligned canvas buffers (lock_view.h) */
 int64_t local;int battery;uint32_t status_ms;bool status_read;   /* band T, read at most once a second per cover */
 bool kws_off;uint32_t kws_ms;
 int32_t wheel_acc;uint32_t wheel_ms;
 bool was_folded;
 volatile uint32_t motion_rx;   /* "motion seen" messages counted by lock_motion_rx (RPMsg receive path, the only writer) */
 uint32_t motion_seen;          /* motion_rx at the last tick; the times DIAG reports are in svc.log */
 volatile uint32_t rx_ms;       /* stream_tick of the latest report, written by lock_motion_rx before it counts */
 bool pending;      /* storage not mounted yet: the record is unknown, so dark and gated with no input (§7 boot) */
 uint32_t load_ms;  /* stream_tick of the last mount check */
 uint8_t tr_state;  /* the last state sync saw (trace builds) */
 uint32_t hold;     /* the stock type-3 wake lock "turbo_lock_v1" while a time-limited lock screen is lit; 0 = none */
 TBHold charge_hold;   /* the charge hold (battery-v1/battery_hold.h): kept here only because this is the module's one
                          heap state that any thread can find; zeroed at boot with the rest, never touched by the lock */
 const void *card_font;   /* the notification card's 16 px font (notif-v1/notif_card.c), UI thread only: kept here for the
                             same reason; NULL from boot until the first card makes it, never freed, never touched by the lock */
 /* The wheel hold (wheel_read_held below), UI thread only: the kept remainder of a held knob gesture, in
  * raw counts, |card_acc| <= HOLD_KEEP * 600; card_d is the detent it was counted against, card_ms the time of the last
  * sample that moved it. Zeroed at boot with the rest. Never a gate: read only inside the held read, after the whole card
  * predicate (G included) is true at that call; cleared on the first stock poll after a hold. */
 int32_t card_acc;uint32_t card_ms;uint16_t card_d;
 /* Knob paging (notif-v1/notif_scroll.c), UI thread only, kept here for the same reason; zeroed at boot with the rest,
  * never touched by the lock. Neither can turn paging on: the paging callback reaches them only after its whole gate. */
 uint8_t card_step;   /* the step record (1; 2 for a remainder-only step): set by the wheel hold's held read when it makes this poll's step, cleared at the
                         next open wheel read and by lock_notif_held_slot (one-shot); it can only refuse a page */
 int ui_tid;          /* the task id of the held wheel read, which LVGL's indev timer runs (the LVGL thread); 0 until
                         the first held read. lock_on_ui_thread compares the remote's inject with it before the card predicate,
                         so G (tb_guard_on) is never read off the LVGL thread there (tb_guard.c's store order needs that) */
 uint16_t knob_d;     /* the knob detent D (and above its 12 bits the fast-turn level) kept by global-remote-v1/remote_native.c detent_of before the menu loaded the
                         settings (the first readable load), 0 = none; dropped by every menu file write (menu_files.inc). UI thread
                         only, zeroed at boot with the rest, never touched by the lock */
 void *media;         /* music from any app (media-v1/media_native.h): its heap block, allocated at lock_boot next to
                         this state and never freed, so the AMS wrappers on the bt client thread find it through the anchor */
 void *dump;          /* the flash dump and the screenshot (dump-v1/dump_native.c): one heap block, NULL until the first HELLO or SHOT of this boot, then never
                         freed, so rnlink's threads find it through the anchor; never touched by the lock */
 void *notif_ctl;     /* the paging control block: allocated by the paging callback at the first gated, held KEY of this
                         LockCtl, reused for every later card (a rebuilt card included), never freed */
 NotifGone notif_gone;   /* the last notifications removed on the phone (notif-v1/notif_gone.h): kept here for the same reason,
                            zeroed at boot with the rest, never touched by the lock */
 void *wear;          /* the wear-chip probe's word (diagnostics-v1/wear_probe.c): NULL until the first status query that runs
                         the pass, then never freed, so the boot has one answer; UI thread only, never touched by the lock */
 void *refresh;       /* the backup refresh (recovery-v1/hooks.c): its heap block, bound by the update service's init through the
                         anchor and never freed (a worker may hold it); NULL until then, and for a LockCtl made later, which so
                         never starts a worker. The tick polls it; never touched by the lock */
 void *shell;         /* the glasses shell (shell-v1/shell_native.c): its heap block, NULL until the first OPEN of this boot, then
                         never freed (a job on rnlink's control thread holds it); never touched by the lock */
 uint32_t cover_frame;bool cover_drawn,cover_dark;   /* the screenshot (dump-v1/dump_shot.c): the last frame that can still show a
                         cover that went, whether the display may still hold it, and whether the panel has been dark since;
                         UI thread, never read by the lock */
#if defined(TIO_EMU_ONLY) && TIO_EMU_ONLY && TD_STOCK_10722
 REObservation *recovery;   /* observation only, valid for the published block’s lifetime */
#endif
} LockCtl;
#define PENDING_UNTIL_MS 60000u   /* also the window in which the assistant and microphone gates refuse without a lock */
#define PENDING_EVERY_MS 1000u
#define NAND_DATA "/mnt/nand_data"
#define LFS_MAGIC 0x0a732923u     /* NuttX LITTLEFS_SUPER_MAGIC, statfs f_type */
static TLKLoad load_kind(const TLKService *s){return s->lock.damaged?TLK_LOAD_DAMAGED:s->stored.generation?TLK_LOAD_GOOD:TLK_LOAD_NONE;}

static uint32_t now_s(void){int64_t t=pmu_rtc_epoch();return t>=PMU_MIN&&t<PMU_MAX?(uint32_t)t:0;}

/* ---------------------------------------------------------------- head motion (docs/lock-design.md §7) */
/* Head motion needs the Bluetooth core's module (bth-v1). build.py passes -DTIO_BTH_MODULE=0 to a tree whose
 * build-inputs.json has no bth block (the 1.0.5.x bases; a 1.0.7.22 tree that ships without the module): then no
 * "motion seen" ever arrives and head motion is not offered: the status leaves TLK_F_MOTION_SUPPORTED clear and
 * MOTION_ON is refused with nothing sent, so the phone says head motion is not supported. With a bth block (1.0.6.11
 * since TMG14, 1.0.7.22 since TMG27) the define is absent and head motion is offered. Host compiles get 1 unless they
 * pass the define. */
#ifndef TIO_BTH_MODULE
#define TIO_BTH_MODULE 1
#endif
#define LOCK_MOTION TIO_BTH_MODULE
/* One "motion seen" from the Bluetooth core, called by lock_hook_neck_rx (trampolines.S) in the RPMsg receive path:
 * finds the state through the any-thread anchor and counts; the tick reads the count. Before the lock exists, or while
 * the anchor is displaced, the message is dropped (the tick puts the anchor back). */
void lock_motion_rx(void){LockCtl *c=lock_anchor_any();if(c&&c->magic==LOCK_MAGIC){c->rx_ms=stream_tick();__atomic_fetch_add(&c->motion_rx,1u,__ATOMIC_RELEASE);}}
/* "Motion on" to the Bluetooth core's hook, fire-and-forget: stock's neck envelope, a timed send that never waits for
 * room, no ACK wait. Called for the phone's MOTION_ON (UI thread). The core's enable word is zero after every boot, so
 * the phone sends this after each connection; a repeat is harmless. */
static bool motion_start(void){
 uint8_t *m=stream_memalign(8,TIO_NECK_MSG_BYTES);if(!m)return false;
 memset(m,0,TIO_NECK_MSG_BYTES);
 uint16_t type=TIO_MOTION_ON_TYPE;uint32_t w[3]={TIO_MOTION_ON_LEN,TIO_MOTION_ON_MAGIC,1};
 memcpy(m,&type,2);memcpy(m+4,w,sizeof w);
 if(neck_send(m,0)!=0){stream_free(m);TR("[TurboLock] motion on not queued");return false;}
 TR("[TurboLock] motion on queued");return true;
}

/* ---------------------------------------------------------------- display */
static void *slot(void *d,uint32_t off){void *p;memcpy(&p,(uint8_t *)d+off,sizeof p);return p;}
/* Only the top layer is hidden under the cover: it is a permanent display object, so the one that was hidden is the one
 * shown again. The active screen is left alone (stock may load or delete screens while the cover is up; a screen hidden
 * here and replaced would stay black after unlock); the opaque full-page cover on the sys layer hides it. */
static void layers_hidden(bool hidden){
 void *d=stream_display_next(NULL);if(!d)return;
 void *top=slot(d,TIO_STOCK_DISPLAY_TOP);if(!top)return;
 if(hidden)tio_lv_obj_add_flag(top,TIO_STOCK_OBJ_FLAG_HIDDEN);else tio_lv_obj_remove_flag(top,TIO_STOCK_OBJ_FLAG_HIDDEN);
}
/* The wake lock keeps stock's auto-off and focus mode's 3 s turn-off from turning the panel off under a lock screen; the
 * lock's own timeouts (PIN entry 30 s after the last input, waiting 30 s, wrong PIN and use phone 2 s, "Unlocked" 4-5 s)
 * end every such screen in cover_drop. Taken once per lit screen and released once (the token is cleared). */
#define HOLD_NAME "turbo_lock_v1"
static void hold_release(LockCtl *c){if(c->hold){nav_release_always_on(HOLD_NAME,c->hold);c->hold=0;TR("[TurboLock] hold released");}}
static void cover_drop(LockCtl *c){
 hold_release(c);
 if(c->view_open){tlv_close(&c->view);c->view_open=false;}
 if(c->cover){TDNFrames f;tio_lv_obj_delete(c->cover);c->cover=NULL;layers_hidden(false);__atomic_store_n(&c->cover_wake,0,__ATOMIC_RELEASE);dump_native_frames(&f);c->cover_frame=f.last;c->cover_drawn=true;c->cover_dark=!f.panel;}   /* a wake before this one was the cover's own */
 c->status_read=false;
}
/* The PIN screen's band T labels (hint, time, battery) in our pixel font. They are lens-label (18 px), drawn
 * in turbo-px16, tft_page_font16 (font-v1/font_test.c): the 16 px Unifont cell, line height 18, from the 20 px node's block, at
 * Small and at Medium alike, so the text size the wearer chose for RayNeo's pages doesn't change them. Only when lock_view.c's tlv_pin_text_covered says that font is one of the
 * module's tables and holds every text the three labels can show in this cover's language; otherwise (the fonts not installed
 * yet, as on 1.0.7.22 before the first frame, or a text it lacks) all three keep stock's 18 px font. Each label keeps
 * its box's x and width; its height becomes the font's line and it moves down by half the difference, so the 18 px line (ink in
 * its rows 1 to 16) sits 2 px down, on the centre of the 22 px lens-label box (tio_hint_rect, TLV_STATUS_W). Widths at 8 px per
 * Latin cell and 16 px per hanzi: hint 208 px (English) and 200 px (Chinese) of 460, time 40 and battery at most 32 of 64.
 * UI thread, right after tlv_open (the labels are new with every cover). */
static int pin_covered(const void *font,const char *utf8){return tft_text_covered((const TFTFont *)font,utf8);}
static void pin_font(LockCtl *c){
 const TFTFont *f=(const TFTFont *)tft_page_font16();
 if(!tlv_pin_text_covered(f,c->lang,pin_covered))return;
 const int line=(int)f->line_height;if(line<8||line>TIO_LINE(TIO_FONT_LABEL))return;
 static const unsigned ids[]={TLV_HINT,TLV_TIME,TLV_BATT};
 for(unsigned i=0;i<sizeof ids/sizeof ids[0];i++){
  void *o=c->view.labels[ids[i]];const TIORect r=tlv_label_rect(ids[i]);
  menu_text_font(o,(void *)f,0);tio_lv_obj_set_size(o,r.w,line);native_align(o,1,r.x,r.y+(r.h-line)/2);
 }
 TR("[TurboLock] pin labels in the pixel font");
}
/* The cover: one black object on the sys layer with the top layer hidden, and the lock view created on it. The view's
 * root takes the cover's size, which LVGL applies at its next layout pass, so the view opens on a later call (the next
 * key, wheel step or 250 ms tick). Returns 1 ready, 0 waiting for the layout, -1 failed (the caller keeps the panel dark). */
#define VIEW_WAIT_MS 2000u
static int cover_make(LockCtl *c){
 if(c->cover&&c->view_open)return 1;
 void *d=stream_display_next(NULL),*sys=d?slot(d,TIO_STOCK_DISPLAY_SYS):NULL;if(!sys){TR("[TurboLock] cover no sys d=%p",d);return -1;}
 if(!c->cover){
  void *o=tio_lv_obj_create_ex(sys,0);if(!o){TR("[TurboLock] cover create failed");return -1;}
  tio_lv_obj_set_size(o,TIO_PAGE_W,TIO_MENU_H);tio_lv_obj_set_style_bg_color(o,0,0);tio_lv_obj_set_style_bg_opa(o,255,0);
  tio_lv_obj_set_style_border_width(o,0,0);tio_lv_obj_set_style_radius(o,0,0);native_align(o,1,0,0);   /* no theme outline */
  /* Stock's theme gives a new object 16 px of padding on each side. With it the view's page would sit 16 px right of and below its
   * place and, being as wide as the cover, reach past its edge, for which stock draws a scroll bar. */
  tio_lv_obj_set_style_pad_top(o,0,0);tio_lv_obj_set_style_pad_bottom(o,0,0);tio_lv_obj_set_style_pad_left(o,0,0);tio_lv_obj_set_style_pad_right(o,0,0);
  c->cover=o;c->view_ms=stream_tick();c->lang=(uint8_t)tio_lang_stored();layers_hidden(true);   /* language read once per cover */
 }
 if(tio_lv_obj_get_width(c->cover)<TIO_PAGE_W||tio_lv_obj_get_height(c->cover)<TIO_MENU_H){
  if((uint32_t)(stream_tick()-c->view_ms)>VIEW_WAIT_MS){TR("[TurboLock] cover never laid out");cover_drop(c);return -1;}
  return 0;
 }
 TNWidgets w=tn_lvgl_widgets();if(!tlv_open(&c->view,&w,NULL,c->cover)){TR("[TurboLock] view open failed");cover_drop(c);return -1;}
 pin_font(c);
 menu_text_align(c->view.labels[TLV_BATT],3,0);   /* battery right-aligned to the core edge, as on the launcher menu */
 menu_text_align(c->view.labels[TLV_M],2,0);menu_text_align(c->view.labels[TLV_B],2,0);   /* the message lines centred */
 c->view_open=true;return 1;
}
/* The cover must stay the last child of the sys layer, the one drawn on top. A child stock adds later (a call view, a
 * toast, the assistant view) or one it brings to the front would draw over the lock screen; the caller then closes the
 * lock screen and goes dark, and the next press opens it again on top. Unreadable counts as covered (fail closed). */
static void **sys_children(uint16_t *n){
 void *d=stream_display_next(NULL),*sys=d?slot(d,TIO_STOCK_DISPLAY_SYS):NULL;if(!sys)return NULL;
 void *sa=slot(sys,TIO_STOCK_OBJ_SPEC_ATTR);if(!sa)return NULL;
 memcpy(n,(uint8_t *)sa+TIO_STOCK_SPEC_CHILD_CNT,sizeof *n);
 void **children=slot(sa,TIO_STOCK_SPEC_CHILDREN);return *n&&children?children:NULL;
}
static void *child(void **children,uint16_t i){void *o;memcpy(&o,&children[i],sizeof o);return o;}
static bool cover_last(const LockCtl *c){uint16_t n;void **ch=sys_children(&n);return ch&&child(ch,n-1u)==c->cover;}
/* After a cover went: is what the display shows now without it? Frames are drawn on this thread, so one that was handed over later
 * has no cover, and the first of them redraws all that the cover hid. While such a frame is in the display's first slot, the
 * answer is yes.
 * It is yes for good only once such a frame was drawn into the first of LVGL's two memories. When the panel wakes while a frame still
 * waits, stock clears its slots and composes the whole picture from that memory, which until then can hold the cover; and later
 * frames bring only their own changes, so the rest of the cover would stay. So after a dark panel or a cleared slot (0) the
 * whole display is drawn once more, and only a frame after that counts.
 * The 250 ms tick may stand still while the display is dark, so a dark time is not only looked for: the screen gate marks every
 * "on" (cover_wake). Stock runs the gate before the panel gets power, and its worker clears the slots before the panel's byte says on.
 * So a mark that is taken with the panel on is taken after the clearing, and the frame asked for then is not dropped. */
static bool cover_settle(LockCtl *c){
 if(c->cover)return false;
 if(!c->cover_drawn)return true;
 const bool wake=__atomic_exchange_n(&c->cover_wake,0,__ATOMIC_ACQ_REL);   /* before the look at the display */
 TDNFrames f;dump_native_frames(&f);
 if(wake||!f.shown||!f.panel)c->cover_dark=true;
 if(c->cover_dark){
  if(!f.panel)return false;
  void *d=stream_display_next(NULL),*sys=d?slot(d,TIO_STOCK_DISPLAY_SYS):NULL;if(!sys)return false;
  stream_invalidate(sys);c->cover_frame=f.last;c->cover_dark=false;return false;   /* the sys layer is as large as the display */
 }
 if((int32_t)(f.shown-c->cover_frame)<=0)return false;
 if(f.first)c->cover_drawn=false;
 return true;
}
/* Stock focus mode's overlay root (manager -> overlay -> LVGL root), NULL at any missing step. */
static void *focus_root(void){
 void *m=tio_focus_manager;if(!m)return NULL;
 void *o=slot(m,TIO_STOCK_FOCUS_MGR_OVERLAY);return o?slot(o,TIO_STOCK_FOCUS_OVERLAY_ROOT):NULL;
}
/* The one known exception to the covered rule: focus mode moves its overlay to the top of the sys layer when its 3 s
 * timer runs out (and asks the panel off, which the wake lock blocks). When the top child is exactly that overlay's root
 * and the cover is still in the list, the cover is moved back on top and redrawn. Anything else: false. */
static bool cover_raise_over_focus(LockCtl *c){
 uint16_t n;void **ch=sys_children(&n);if(!ch||n<2u)return false;
 void *f=focus_root();if(!f||child(ch,n-1u)!=f)return false;
 bool in=false;for(uint16_t i=0;i+1u<n;i++)if(child(ch,i)==c->cover)in=true;
 if(!in)return false;
 tio_lv_obj_move_to_index(c->cover,(int32_t)n-1);stream_invalidate(c->cover);
 return cover_last(c);
}
static void go_dark(LockCtl *c){c->dark=1;cover_drop(c);(void)nav_force_off();}

/* Brings the panel, the cover and the gates in line with the lock state. UI thread only, called only by sync below. */
static void sync_state(LockCtl *c,uint32_t now_ms){
 TLK *t=&c->svc.lock;
 if(t->state!=c->tr_state){TR("[TurboLock] state %u->%u ms=%u dark=%u cover=%u",c->tr_state,t->state,now_ms,c->dark,c->cover!=NULL);c->tr_state=(uint8_t)t->state;}
 c->locked=tlk_locked(t)?1:0;
 if(c->locked)c->lock_request=0;   /* a gate's request is met; never carried over an unlock */
 if(t->state==TLK_DARK){if(!c->dark)go_dark(c);}
 else if(t->state==TLK_OFF||t->state==TLK_UNLOCKED){
  c->dark=0;cover_drop(c);
 }else if(t->state==TLK_NOTICE&&t->notice_dark){   /* the notice went dark untouched: once dark, the panel stays off */
  if(c->cover){cover_drop(c);(void)nav_force_off();native_log(1,0,0,0,"[TurboLock] notice dark ms=%u",now_ms);}
 }else{   /* a lock screen (PIN, wrong, waiting, use phone) or the failure notice */
  if(c->cover&&!cover_last(c)){
   if(cover_raise_over_focus(c))native_log(1,0,0,0,"[TurboLock] cover raised over focus overlay state=%u ms=%u",t->state,now_ms);
   else if(tlk_locked(t)){   /* something else drawn over the lock screen: close it, dark */
    native_log(1,0,0,0,"[TurboLock] covered: lock screen closed state=%u ms=%u",t->state,now_ms);
    tlk_close_screen(t);go_dark(c);return;
   }
  }
  int k=cover_make(c);
  if(k<0){t->state=tlk_locked(t)?TLK_DARK:t->state;go_dark(c);c->locked=tlk_locked(t)?1:0;return;}   /* backstop: dark */
  /* k==0: the black cover is created but LVGL has not laid it out (so not drawn) yet. The panel stays as it is (dark
   * stays dark and gated) until a later sync finds it laid out: turning it on now would light the panel on the last
   * frame stock drew under it (seen in the emulator: one dashboard frame, 45-90 ms, before the cover).
   * On 1.0.7.22 laid out does not mean drawn right after a start: stock switches drawing on only when its plug-in scan
   * has ended, 0.3 to 0.7 s after the input loop starts (emulator logs; not measured on glasses). A press in that time
   * can light the panel on the last picture before the PIN screen is drawn; the entry grace (TLK_ENTRY_GRACE_MS) drops
   * the input of about that long. */
  if(k>0){
   bool was=c->dark;c->dark=0;
   TLVScene s;tlv_snapshot(&s,t,now_s(),now_ms);
   if(t->state==TLK_ENTRY){   /* band T: time and battery from the same stock getters as the launcher menu, once a second
                               * (stock's time getter logs each failed clock read) */
    if(!c->status_read||(uint32_t)(now_ms-c->status_ms)>=1000u){
     void *mon=nav_monitors(),*sys=mon?fm_system(mon):NULL,*bat=mon?fm_battery_monitor(mon):NULL;
     c->local=sys?fm_local_time(sys):0;c->battery=bat?fm_battery_level(bat):-1;c->status_ms=now_ms;c->status_read=true;
    }
    s.local=c->local;s.battery=c->battery;
   }
   (void)tlv_draw(&c->view,&s,c->lang);
   /* Panel on: redraw the whole cover, so nothing the panel held from before the dark is left around the labels. */
   if(was||!focus_screen_on()){nav_screen_on(true);stream_invalidate(c->cover);}
   /* Every lit screen but the notice holds the panel on (time-limited by the lock's own timers, released in cover_drop). */
   if(t->state!=TLK_NOTICE){if(!c->hold){c->hold=nav_always_on(HOLD_NAME);TR("[TurboLock] hold taken=%u",c->hold!=0);}}
   else hold_release(c);
   /* The PIN screen is up and the panel asked on: input counts after the grace from here; what queued before is dropped. */
   if(t->state==TLK_ENTRY)tlk_entry_lit(t,now_ms);
   else if(t->state==TLK_UNLOCKED_MSG)tlk_unlocked_lit(t,now_ms);   /* "Unlocked" shows from here */
   else if(t->state==TLK_NOTICE)tlk_notice_lit(t,now_ms);          /* its untouched timeout runs from here */
  }
 }
 if(t->flush_input){t->flush_input=false;key_queue_flush();c->wheel_acc=0;}
 /* Wake word: off while locked and unfolded (stock turns it on at every return to running); back on at unlock. */
 if(c->locked&&!c->was_folded){if(!c->kws_off||(uint32_t)(now_ms-c->kws_ms)>=KWS_REPEAT_MS){kws_disable();c->kws_off=true;c->kws_ms=now_ms;}}
 else if(!c->locked&&c->kws_off){c->kws_off=false;if(!c->was_folded)kws_enable();}
}
/* 1.0.7.22: a Muse voice turn that is still running ends when the lock engages (docs/lock-design.md §6a), as it does in
 * stock when its page goes: cancelled, then the recorder off (lock_stock.h has why in this order). A turn that still waits
 * for the microphone is cancelled too, so it never starts. The Muse page stays open under the dark. */
static void muse_end(void){
 if(!stock_muse_running())return;
 TR("[TurboLock] muse end");stock_muse_cancel();stock_muse_mic_stop();
}
/* sync_state, then once per lock: a Live Rewind and a Muse voice turn that are still running end (docs/lock-design.md §6a).
 * Every way into a lock comes through here with c->locked going 0 to 1 (the phone, the idle and fold rules, a locked or
 * Pending boot). Both ends are stock's own (lock_stock.h), Live Rewind's the one a press on the Recall page takes, on the
 * thread stock runs them on. They come last: the state, the gates and the dark panel (or, after a press, the PIN screen's
 * cover) are already in place, and the gates already refuse a new round or turn. With no round open stock's call only closes
 * what is closed; with no turn running Muse is left alone. */
static void sync_by(LockCtl *c,uint32_t now_ms,bool self){   /* self: a lock taken here is the glasses' own (idle or fold), for DIAG */
 bool was=c->locked;
 sync_state(c,now_ms);
 if(c->locked&&!was&&self)tlk_log_lock(&c->svc.log,now_ms,now_s(),c->motion_rx!=c->motion_seen);
 if(c->locked&&!was){TR("[TurboLock] recall end");stock_recall_exit(stock_recall_controller(),1,0);muse_end();}
}
static void sync(LockCtl *c,uint32_t now_ms){sync_by(c,now_ms,true);}
/* The end of a tick for DIAG, after sync: at a lock taken in this tick its reports still counted as waiting, the previous tick as the
 * last one, and a lock that a report itself set off keeps the gap before that report. seen: motion_rx as the tick read it. */
static void tick_done(LockCtl *c,uint32_t seen,uint32_t ms,uint32_t s){
 if(seen!=c->motion_seen){c->motion_seen=seen;tlk_log_motion(&c->svc.log,ms,s);}
 tlk_log_tick(&c->svc.log,ms,s);
}
/* A report that came before the tick could count it (the head-up race): when exactly one is waiting and motion is on, the latest
 * time it can have arrived, PMU seconds; 0 for none. stream_tick may stand still in deep sleep, so ms only bound how recent the
 * report is: it came no later than now_s - (now_ms - its ms)/1000. It counts as use there only if that is still inside the idle
 * time after the last use. Two or more waiting, a read torn by a report arriving meanwhile (the count is read twice), no
 * valid clock, a clock set back past the last use: 0, the rule as before. */
static uint32_t rescue(const LockCtl *c,const TLK *t,uint32_t s){
 const uint32_t n=__atomic_load_n(&c->motion_rx,__ATOMIC_ACQUIRE),at=c->rx_ms,back=(stream_tick()-at)/1000u,idle=(uint32_t)t->rec.idle_min*60u;
 if(!c->svc.motion_on||n-c->motion_seen!=1u||__atomic_load_n(&c->motion_rx,__ATOMIC_ACQUIRE)!=n||back>=idle)return 0;
 const uint32_t r=s-back;return t->last_use_s&&r-t->last_use_s<idle?r:0;   /* unsigned: no valid clock (s 0), or r before the last use, wraps and fails */
}
static void tick(void *);
static LockCtl *any(void){LockCtl *c=lock_anchor_any();return c&&c->magic==LOCK_MAGIC?c:NULL;}
/* The charge hold's state for battery-v1 (UI thread and the gauge work queue): NULL before the lock exists or while its
 * anchor is displaced, and then no hold runs (battery_hold_skip lets stock feed). */
TBHold *lock_hold_any(void){LockCtl *c=any();return c?&c->charge_hold:NULL;}
/* Music from any app (media-v1): any thread through the anchor head, NULL while displaced; lock_media_ui on the UI thread. */
void *lock_media_any(void){LockCtl *c=any();return c?c->media:NULL;}
/* Any thread: the removed notifications (notif-v1/notif_gone.c), NULL before the lock exists or while its anchor is
 * displaced; the cards then show as in stock. */
NotifGone *lock_notif_gone_any(void){LockCtl *c=any();return c?&c->notif_gone:NULL;}
#if defined(TIO_EMU_ONLY) && TIO_EMU_ONLY && TD_STOCK_10722
const REObservation *lock_recovery_head(void){LockCtl *c=any();return c?c->recovery:NULL;}
#endif
/* UI thread: the head node (two loads) first, then our node anywhere in the list, then the timer scan. */
static LockCtl *ui(void){
 LockCtl *c=any();if(c)return c;
 c=lock_anchor_find();if(c&&c->magic==LOCK_MAGIC)return c;
 c=lock_anchor_ui(tick);return c&&c->magic==LOCK_MAGIC?c:NULL;
}
/* The notification card's font slot (notif-v1/notif_card.c), UI thread: found as the lock finds itself, with no
 * allocation; NULL before the lock exists (then the card keeps stock's font). */
const void **lock_card_font_slot(void){LockCtl *c=ui();return c?&c->card_font:NULL;}
/* Is the caller on the LVGL thread? True only when the lock state exists, a held wheel read has recorded the LVGL
 * thread's id and the caller's id is that one. Any thread (the anchor only). False means: treat the card as not up, which
 * is stock's behaviour, and read no G. Used by remote_native.c inject before its card predicate. */
bool lock_on_ui_thread(void){const LockCtl *c=any();return c&&c->ui_tid&&td_gettid()==c->ui_tid;}
/* The kept knob detent's slot (LockCtl knob_d) for remote_native.c detent_of and menu_files.inc, UI thread (every
 * caller is: the launcher message path, LVGL timers and the indev read): found as the lock finds itself (ui(): the anchor's
 * two loads first, then the list walk and the timer scan while the anchor is displaced), so a menu-file write in a displaced
 * tick still drops the kept D. NULL only before the lock exists; the detent is then read from the files. */
uint16_t *lock_knob_detent_slot(void){LockCtl *c=ui();return c?&c->knob_d:NULL;}
/* Knob paging (notif-v1/notif_scroll.c), UI thread, called only by the paging callback after its gate (the shared
 * predicate and V). Did this poll's held wheel read make the step behind this KEY? One-shot: the record is cleared here, so
 * one held step pages at most once. Then the control block's slot, found as the lock finds itself, with no allocation.
 * NULL means: refuse this KEY (no lock state, or the step was not the held read's: stock's waking read, a second KEY). It
 * can only refuse. *remainder (when not NULL) tells whether the step came from the kept remainder alone. */
void **lock_notif_held_slot(bool *remainder){LockCtl *c=ui();if(!c||!c->card_step)return NULL;if(remainder)*remainder=c->card_step==2;c->card_step=0;return &c->notif_ctl;}
/* Before the first write of a boot that read no generation (no file, or Off after the Pending cap), take the stored
 * generation if a record has appeared since, so the new record is written above it and wins at the next boot. */
static void stored_refresh(LockCtl *c){
 if(c->svc.stored.generation)return;TLKRecord r;TLRStored st;
 if(tlr_load(&tlr_io,&r,&st)==TLK_LOAD_GOOD&&st.generation)c->svc.stored=st;
}
static void persist(LockCtl *c){if(c->svc.lock.dirty)stored_refresh(c);(void)tlk_service_persist(&c->svc,&tlr_io);}

/* ---------------------------------------------------------------- boot record */
static bool folded_now(void){void *m=nav_monitors(),*i=m?nav_input(m):NULL;return i&&nav_folded(i);}
/* The fold edge (UI thread). Run by the tick and also at every launcher message (ours runs before stock's handler, and the
 * input monitor stores the hall state before it posts the hall message), at every key event and at every knob step, so
 * the fold lock is taken before stock handles the unfold or the first input after it. Returns the fold state. */
static bool fold_edge(LockCtl *c,uint32_t s){
 TLK *t=&c->svc.lock;bool folded=folded_now();
 if(folded&&!c->was_folded)tlk_fold(t,c->gate_fold_s?c->gate_fold_s:s);
 else if(!folded&&c->was_folded)tlk_unfold(t,s);
 else if(!folded&&c->gate_fold_s){tlk_fold(t,c->gate_fold_s);tlk_unfold(t,s);}   /* a fold only the gate saw (the tick slept through it) */
 if(!folded)c->gate_fold_s=0;
 c->was_folded=folded;
 return folded;
}
/* fold_edge outside the tick: a lock it takes is applied at once (dark before the caller goes on). */
static void fold_edge_now(LockCtl *c){
 if(c->pending)return;   /* the Pending settle applies the fold state itself */
 TLKState before=c->svc.lock.state;(void)fold_edge(c,now_s());
 if(c->svc.lock.state!=before){uint32_t ms=stream_tick();sync(c,ms);persist(c);}
}
/* /mnt/nand_data is mounted when statfs on it reports the littlefs type with a nonzero size. Before the mount the path
 * does not resolve to that filesystem, and a record read there cannot tell "no file" from "not mounted yet". */
static bool store_mounted(void){uint32_t w[16]={0};return !tap_fs_statfs(NAND_DATA,w)&&w[0]==LFS_MAGIC&&w[2]&&w[4];}
/* Ends the Pending state (once per boot; it is never entered again) with the service read just now. Leaving Pending
 * unlocked brings back the panel the Pending dark turned off; the wake word is left to stock (Pending turned it off,
 * stock turns it on at its next return to running), so a user who keeps it off does not get it switched on. */
static void adopt(LockCtl *c,const TLKService *n,bool mounted,bool folded){
 const TLKMotionLog log=c->svc.log;c->pending=false;c->svc=*n;c->svc.log=log;c->svc.motion_supported=LOCK_MOTION;c->svc.motion_start=LOCK_MOTION?motion_start:NULL;
 if(folded)tlk_fold(&c->svc.lock,now_s());
 native_log(1,0,0,0,"[TurboLock] settle mounted=%u load=%u state=%u ms=%u",mounted,load_kind(&c->svc),c->svc.lock.state,stream_tick());
 if(!tlk_locked(&c->svc.lock)){c->kws_off=false;if(!folded){c->dark=0;cover_drop(c);nav_screen_on(true);}}
}
/* A Pending check. Mounted: the read settles the boot by the start-up table. statfs can also fail on a mounted volume
 * (littlefs walks the whole volume to report its size), so the record is read anyway: a CRC-good record cannot come from
 * an unmounted path and settles at once. At the cap (final) a good record locks and anything else is Off: storage never
 * shown mounted within the first minute (the stated limit, docs/lock-design.md §7). */
static void pending_check(LockCtl *c,bool folded,bool final){
 bool mounted=store_mounted();TLKService n;tlk_service_boot(&n,&tlr_io);TLKLoad k=load_kind(&n);
 if(mounted||k==TLK_LOAD_GOOD)adopt(c,&n,mounted,folded);
 else if(final){tlk_boot(&n.lock,TLK_LOAD_NONE,NULL);n.stored=(TLRStored){0,1};adopt(c,&n,false,folded);}
}

/* ---------------------------------------------------------------- tick */
static void tick(void *timer){
 LockCtl *c;memcpy(&c,(uint8_t *)timer+TIO_STOCK_TIMER_USER,sizeof c);if(!c||c->magic!=LOCK_MAGIC)return;
 /* The cross-thread anchor must stay at the head of the interceptor list; if it was displaced, go dark while locked
  * (the gates on other threads cannot see the lock meanwhile) and put it back. */
 bool anchored=lock_anchor_present(c);   /* sampled before the reinstall: media must see a displacement (media_native.c) */
#if defined(TIO_EMU_ONLY) && TIO_EMU_ONLY && TD_STOCK_10722
 re_observe_tick(c->recovery,anchored);
#endif
 if(!anchored){TR("[TurboLock] anchor displaced locked=%u",c->locked);if(c->locked)go_dark(c);c->cover_dark=true;(void)lock_anchor_install(c);}   /* cover_dark: the screen gate had no c to mark */
 br_hook_tick(__atomic_load_n(&c->refresh,__ATOMIC_ACQUIRE));   /* the backup refresh's poll: returns at once without its block */
 TLK *t=&c->svc.lock;uint32_t ms=stream_tick(),s=now_s();
 bool folded=fold_edge(c,s);
 t->screen_on=focus_screen_on();
 const uint32_t seen=c->motion_rx;
 if(c->pending){   /* storage not mounted at boot: check once a second; the first mounted read settles the boot */
  if(ms>=PENDING_UNTIL_MS)pending_check(c,folded,true);
  else if((uint32_t)(ms-c->load_ms)>=PENDING_EVERY_MS){c->load_ms=ms;pending_check(c,folded,false);}
  if(c->pending){sync(c,ms);tick_done(c,seen,ms,s);return;}
 }
 if(c->lock_request){c->lock_request=0;if(!tlk_locked(t)&&t->state!=TLK_OFF)(void)tlk_phone_lock(t);}
 if(seen!=c->motion_seen){TR("[TurboLock] motion seen=%u on=%u state=%u",seen,c->svc.motion_on,t->state);if(c->svc.motion_on){const uint32_t at=rescue(c,t,s);tlk_motion(t,at?at:s);}}
 tlk_tick(t,s,ms);
 sync(c,ms);persist(c);
 tick_done(c,seen,ms,s);
 (void)cover_settle(c);   /* two compares unless a cover has just gone */
 dump_native_tick(c->dump);   /* the flash dump and the screenshot: returns at once unless one is open */
 shell_native_tick(c->shell);   /* the glasses shell: returns at once unless a session is open */
 media_tick(c->media,anchored);   /* music from any app: guard-gated install, timeout, uplink (media_native.c) */
}

/* ---------------------------------------------------------------- boot */
/* The lock starts at the first of: the launcher's link-callback shim (before the first content frame), a launcher message,
 * a keypad or wheel read, a TLK: message. All run on the launcher's LVGL thread (emulator trace: one thread id), so the
 * timer, the cover and nav_force_off are called from the thread that owns them. ui() finds the state again on every
 * later call, so this runs once per boot. */
static LockCtl *lock_boot(void){
 LockCtl *c=stream_memalign(64,sizeof *c);if(!c)return NULL;memset(c,0,sizeof *c);c->magic=LOCK_MAGIC;   /* 64: the view's canvas buffers */
 bool mounted=store_mounted();
 tlk_service_boot(&c->svc,&tlr_io);
 if(!mounted&&load_kind(&c->svc)!=TLK_LOAD_GOOD){   /* Pending: dark, no record (a good record is taken even if statfs failed) */
  c->pending=true;tlk_boot(&c->svc.lock,TLK_LOAD_DAMAGED,NULL);c->svc.lock.damaged=false;c->svc.stored=(TLRStored){0,1};
 }
 c->svc.motion_supported=LOCK_MOTION;c->svc.motion_start=LOCK_MOTION?motion_start:NULL;c->motion_seen=c->motion_rx;
 c->load_ms=stream_tick();
 c->media=media_boot();   /* music from any app: NULL leaves the feature off for this boot */
#if defined(TIO_EMU_ONLY) && TIO_EMU_ONLY && TD_STOCK_10722
 c->recovery=stream_memalign(8,sizeof *c->recovery);
 re_observe_boot(c->recovery);
#endif
 native_log(1,0,0,0,"[TurboLock] boot mounted=%u load=%u state=%u ms=%u",mounted,load_kind(&c->svc),c->svc.lock.state,c->load_ms);
 c->timer=stream_timer_create(tick,LOCK_TICK_MS,c);
 /* Without a tick the lock cannot run its screens; a locked boot still goes dark and the phone can unlock. */
 tlk_log_tick(&c->svc.log,c->load_ms,now_s());
 c->svc.log.unsure=!c->timer||c->load_ms>=PENDING_UNTIL_MS;   /* no tick to time reports, or a state made this late may be the second: DIAG says unavailable */
 c->was_folded=folded_now();if(c->was_folded&&!c->pending)tlk_fold(&c->svc.lock,now_s());
 bool anchored=lock_anchor_install(c);TR("[TurboLock] boot anchor=%u timer=%p tid=%d",anchored,c->timer,td_gettid());
 if(!anchored&&!c->timer){
#if defined(TIO_EMU_ONLY) && TIO_EMU_ONLY && TD_STOCK_10722
  if(c->recovery)stream_free(c->recovery);
#endif
  if(c->media)stream_free(c->media);
  c->magic=0;stream_free(c);return NULL;}   /* not findable again: retry next poll. The media block
  * goes too: no tick ran, so no AMS hook holds it and nothing else can reach it (its 'never freed' is for a published block). */
 sync_by(c,stream_tick(),false);
 return c;
}
static LockCtl *ui_or_boot(void){LockCtl *c=ui();return c?c:lock_boot();}
/* The flash dump (dump-v1): its state's slot on the UI thread (NULL before the lock exists), its state on any thread (NULL
 * while displaced), and whether the lock is open: a settled boot, no PIN or unlocked. No lock state counts as not open. */
void **lock_dump_slot(void){LockCtl *c=ui();return c?&c->dump:NULL;}
void **lock_wear_slot(void){LockCtl *c=ui();return c?&c->wear:NULL;}   /* the wear-chip probe (wear_probe.c), UI thread */
void *lock_dump_any(void){LockCtl *c=any();return c?__atomic_load_n(&c->dump,__ATOMIC_ACQUIRE):NULL;}
/* The glasses shell (shell-v1): its state's slot on the UI thread (NULL before the lock exists). */
void **lock_shell_slot(void){LockCtl *c=ui();return c?&c->shell:NULL;}
/* The backup refresh (recovery-v1/refresh.h): its slot and its block, both through the anchor head only, so the update
 * service's init (any task) never scans UI data. NULL before the lock exists and while the anchor is displaced. */
void **lock_refresh_slot(void){LockCtl *c=any();return c?&c->refresh:NULL;}
void *lock_refresh_any(void){LockCtl *c=any();return c?__atomic_load_n(&c->refresh,__ATOMIC_ACQUIRE):NULL;}
bool lock_native_open(void){const LockCtl *c=ui();return c&&!c->pending&&!c->locked&&!tlk_locked(&c->svc.lock);}
/* The screenshot, UI thread: is a lock screen drawn (the "Unlocked" notice too, for which the lock is already open)? And, once
 * none is, can the display's memory still hold one? No lock state counts as drawn. */
bool lock_cover_up(void){const LockCtl *c=ui();return !c||c->cover;}
bool lock_cover_gone(void){LockCtl *c=ui();return c&&cover_settle(c);}
void *lock_media_ui(void){LockCtl *c=ui();return c?c->media:NULL;}
/* The early start: the launcher's link-callback registration (stream_register_shim, about 1.3 s before the first content
 * frame) and every launcher message. Both are on the launcher's UI thread, the one that polls the keypad (trace builds
 * log the thread id at each entry to show it). Idempotent: after the first call it only finds the state again. */
void lock_boot_early(void){LockCtl *c=ui();if(c){fold_edge_now(c);return;}TR("[TurboLock] early tid=%d ms=%u",td_gettid(),stream_tick());(void)lock_boot();}

/* ---------------------------------------------------------------- input */
static TLKInput key_input(uint32_t key){return key==TIO_STOCK_KEY_CONFIRM?TLK_IN_PRESS:key==TIO_STOCK_KEY_BACK?TLK_IN_BACK:TLK_IN_OTHER;}
/* The keypad read callback (patched entry). Stock reads first, so the button hub always drains; while locked the key is
 * handed to the lock and blanked, so no interceptor, group or app sees it. */
void lock_hook_key_read(void *indev,void *data){
 LockCtl *c=ui_or_boot();
 if(!c||c->svc.lock.state==TLK_OFF){stock_key_read(indev,data);return;}   /* first branch: no lock, nothing touched */
 /* LVGL pre-fills data.key with the last key on every poll, and stock's read leaves it alone when the hub is empty, so
  * an unchanged key is not an event. Blank it before the read: still 0 afterwards means no event this poll; the
  * previous value is put back so LVGL sees exactly what stock would have left. */
 uint8_t *d=data;uint32_t prev=*(uint32_t *)(d+TIO_STOCK_INDEV_DATA_KEY);
 *(uint32_t *)(d+TIO_STOCK_INDEV_DATA_KEY)=0;
 stock_key_read(indev,data);
 uint32_t key=*(uint32_t *)(d+TIO_STOCK_INDEV_DATA_KEY);
 if(!key){*(uint32_t *)(d+TIO_STOCK_INDEV_DATA_KEY)=prev;return;}
 if(key==KEY_FACTORY_CONFIRM||key==KEY_REBOND)return;
 if(c->pending){*(uint32_t *)(d+TIO_STOCK_INDEV_DATA_KEY)=0;d[TIO_STOCK_INDEV_DATA_STATE]=0;return;}   /* no record yet: nothing to enter */
 fold_edge_now(c);
 TLK *t=&c->svc.lock;uint32_t ms=stream_tick();t->screen_on=focus_screen_on();
 bool consumed;
 if(key==KEY_RELEASED)consumed=tlk_locked(t)||t->state==TLK_NOTICE||t->state==TLK_UNLOCKED_MSG;
 else consumed=tlk_input(t,key_input(key),0,now_s(),ms);
 TR("[TurboLock] key 0x%x state=%u consumed=%u tid=%d",key,t->state,consumed,td_gettid());
 if(consumed){*(uint32_t *)(d+TIO_STOCK_INDEV_DATA_KEY)=0;d[TIO_STOCK_INDEV_DATA_STATE]=0;}
 if(consumed||t->dirty||tlk_locked(t)||t->flush_input){sync(c,ms);persist(c);}
}
/* One record of the wheel topic: {u64 timestamp; i32 x; i32 y} (topic meta 'timestamp:%llu,x:%li,y:%li'). */
typedef struct {uint64_t ts;int32_t x,y;} WheelSample;
_Static_assert(sizeof(WheelSample)==16,"sensor_ots record");
/* Reads and discards everything queued on the wheel topic; returns the summed x. */
static int32_t wheel_drain(void *indev){
 uint8_t *ctx=tgr_indev_driver(indev);if(!ctx)return 0;int fd=*(int *)(ctx+TIO_STOCK_WHEEL_FD);
 WheelSample buf[8];int32_t sum=0;
 for(unsigned round=0;round<4;round++){
  int n=ots_topic_read(fd,buf,sizeof buf);if(n<(int)sizeof(WheelSample))break;
  for(int i=0;i<n/(int)sizeof(WheelSample);i++)sum+=buf[i].x;
 }
 *(int16_t *)(ctx+TIO_STOCK_ENCODER_STEP)=0;return sum;
}
/* ---------------------------------------------------------------- the wheel hold
 * While a plain notification card owns the knob (tio_card_up: a shown kind-1 card with no reply bar, the board guard's
 * decision on, the card focused in editing mode, the screen on, no wake overlay, no OTA), a knob turn pages the card and
 * the screen behind it stays still: the topic is read here and only the LVGL step goes on, so stock's raw broadcast (the
 * launcher's menu, the TIO pages, the board, the screen-off wake) gets nothing. Every other poll is stock's, exactly. */
#define HOLD_READS 4u        /* at most 4 held topic reads (512 B, 32 samples) per call */
#define HOLD_KEEP 4          /* the kept remainder is capped at 4 detents: at most 4 steps from one burst, 1 on the call that
                                carries the last motion and at most 3 after it */
#define HOLD_IDLE_MS 250u    /* a remainder older than this, counted from the last sample, is dropped */
#define HOLD_NOISE 8         /* the TIO noise floor, as wr_input_wheel: a sum within +-8 moves nothing */
/* The held read: the card owns the knob (tio_card_up was true at this call). No raw broadcast. At most one step and one
 * activity call per call; whole detents beyond it are kept in c->card_acc and come out one per call.
 * Returns false when stock must run this poll instead (a malformed read before any sample); the caller then clears the remainder and calls
 * stock in tail position. Out of line, so that buf is never on the stack under stock's raw-wheel chain. */
static __attribute__((noinline)) bool wheel_read_held(LockCtl *c,uint8_t *ctx,uint8_t *d){
#if TIO_HOLD_FAULT_TEST == 1
 native_log(1,0,0,0,"[TurboHold] test fault");(void)*(volatile uint32_t *)(uintptr_t)0x10u;   /* emulator proof run only (notif_card_up.h) */
#endif
 {const int tid=td_gettid();if(c->ui_tid!=tid)c->ui_tid=tid;}   /* the LVGL thread's id, a store only on a change */
 const int fd=*(int *)(ctx+TIO_STOCK_WHEEL_FD);
 WheelSample buf[8];int64_t sum=0;unsigned got=0;bool fed=false;   /* 64-bit: 32 samples of any int32 x cannot overflow it; fed: this poll's samples moved card_acc */
 for(unsigned r=0;r<HOLD_READS;r++){
  int n=ots_topic_read(fd,buf,sizeof buf);
  if(n<=0)break;                                           /* 0 or < 0: no data now (stock's signed test) */
  if(n>(int)sizeof buf||n%(int)sizeof(WheelSample)){       /* malformed */
   if(!got)return false;    /* on the first read with samples to come: stock this poll */
   break;                   /* after samples were read, they are held (stock could not see them any more) */
  }
  for(int i=0;i<n/(int)sizeof(WheelSample);i++)sum+=buf[i].x;
  got+=(unsigned)n/sizeof(WheelSample);
  if(n<(int)sizeof buf)break;                              /* queue empty */
 }
 const uint32_t now=stream_tick();
 if(c->card_acc&&(uint32_t)(now-c->card_ms)>HOLD_IDLE_MS)c->card_acc=0;          /* stale: the gesture has ended */
 if(got){                                                  /* knob samples withheld from the raw path */
  const int64_t det=(int64_t)tgr_knob_held(now);           /* also cancels a phone-started calibration session */
  if(sum>HOLD_NOISE||sum<-HOLD_NOISE){
   if(c->card_acc&&((c->card_acc>0)!=(sum>0)))c->card_acc=0;          /* reversal: drop the old direction */
   const int64_t cap=HOLD_KEEP*det,t=(int64_t)c->card_acc+sum;
   c->card_acc=(int32_t)(t>cap?cap:t<-cap?-cap:t);c->card_d=(uint16_t)det;c->card_ms=now;fed=true;   /* |card_acc| <= 4*600 */
  }
 }
 int32_t diff=0;const int32_t dt=c->card_d;uint8_t record=1;
 if(dt&&(c->card_acc>=dt||c->card_acc<=-dt)){              /* one step per call, the rest kept: no loop */
  const int s=c->card_acc>0?1:-1;c->card_acc-=s*dt;
  diff=ctx[TIO_STOCK_ENCODER_REVERSE]?s:-s;native_report_activity();   /* stock's direction rule; one activity call */
  if(!fed)record=2;          /* a step of the kept remainder alone (no sample, or only noise within +-8, fed card_acc this poll) */
 }else if(!got){diff=*(int16_t *)(ctx+TIO_STOCK_ENCODER_STEP);*(int16_t *)(ctx+TIO_STOCK_ENCODER_STEP)=0;}   /* stock's no-sample path */
 if(diff)c->card_step=record; /* this poll's step is the held read's (a remainder step or the remote's pending step); 2 marks a
                                 remainder-only step, which may page only the card whose pages it continues (notif_scroll.c) */
 *(int16_t *)(d+TIO_STOCK_INDEV_DATA_ENC_DIFF)=(int16_t)diff;
 return true;
}
/* The not-locked wheel read (TLK_OFF and TLK_UNLOCKED): the held read while a plain card owns the knob, else stock exactly.
 * Out of line too, so its stock exit is a tail call that leaves no frame of ours under stock's raw-wheel chain. */
static __attribute__((noinline)) void wheel_read_open(LockCtl *c,void *indev,void *data){
 uint8_t *ctx;
 if(c->card_step)c->card_step=0;   /* a step record lives for one poll only: one load, a store only when set */
 if(tio_card_up(indev)&&(ctx=tgr_indev_driver(indev))!=NULL&&*(int *)(ctx+TIO_STOCK_WHEEL_FD)>=0
    &&wheel_read_held(c,ctx,data))return;
 if(c->card_acc)c->card_acc=0;      /* no remainder outlives a hold, a NULL ctx, fd < 0 (defensive) or a malformed read */
 stock_wheel_read(indev,data);      /* tail position */
}
/* The wheel read callback (patched entry). While a lock screen or the dark lock is up, stock is never called: the topic
 * is drained here, so neither the LVGL step nor the raw broadcast (launcher carousel, screen-off knob wake) runs and
 * nothing is left to replay at unlock. With no PIN set (TLK_OFF) and unlocked, the read is wheel_read_open's: the card
 * hold, else stock exactly. */
void lock_hook_wheel_read(void *indev,void *data){
 LockCtl *c=ui_or_boot();
 if(!c){stock_wheel_read(indev,data);return;}   /* first branch: no lock state, nothing touched */
 if(c->svc.lock.state==TLK_OFF){wheel_read_open(c,indev,data);return;}   /* no PIN set: the card hold runs here too */
 TLK *t=&c->svc.lock;uint8_t *d=data;
 if(t->state==TLK_UNLOCKED)fold_edge_now(c);   /* before stock sees the step */
 /* The idle rule before stock too (docs/lock-design.md §2a: the glasses lock first and the input is then handled as
  * locked input). Stock's read runs the raw broadcast itself, and on 1.0.7.22 its screen-off crown wake starts Live
  * Rewind or a crown-chosen app inside that read, before any check after it could see the step. */
 if(t->state==TLK_UNLOCKED){
  t->screen_on=focus_screen_on();
  if(tlk_idle_check(t,now_s())){uint32_t ms=stream_tick();TR("[TurboLock] wheel: idle lock before stock");sync(c,ms);persist(c);}
 }
 if(t->state==TLK_UNLOCKED){
  wheel_read_open(c,indev,data);
  if(*(int16_t *)(d+TIO_STOCK_INDEV_DATA_ENC_DIFF)){
   uint32_t ms=stream_tick();t->screen_on=focus_screen_on();
   if(tlk_input(t,TLK_IN_OTHER,0,now_s(),ms)){   /* idle passed: locked now */
    *(int16_t *)(d+TIO_STOCK_INDEV_DATA_ENC_DIFF)=0;
    if(c->card_step)c->card_step=0;   /* the zeroed step takes its step record along (the locked polls never clear it) */
    sync(c,ms);
   }
  }
  return;
 }
 int32_t sum=wheel_drain(indev);*(int16_t *)(d+TIO_STOCK_INDEV_DATA_ENC_DIFF)=0;
 if(!sum||c->pending)return;
 TR("[TurboLock] wheel sum=%d state=%u",sum,t->state);
 uint32_t ms=stream_tick();if((uint32_t)(ms-c->wheel_ms)>250u)c->wheel_acc=0;c->wheel_ms=ms;c->wheel_acc+=sum;
 const int32_t detent=(int32_t)tio_knob_detent();
 uint8_t *ctx=tgr_indev_driver(indev);bool reverse=ctx&&ctx[TIO_STOCK_ENCODER_REVERSE];
 bool changed=false;
 while(c->wheel_acc>=detent||c->wheel_acc<=-detent){
  int sign=c->wheel_acc>0?1:-1;c->wheel_acc-=sign*detent;
  (void)tlk_input(t,TLK_IN_STEP,reverse?sign:-sign,now_s(),ms);changed=true;   /* stock's own direction rule */
 }
 if(changed)sync(c,ms);
}

/* ---------------------------------------------------------------- gates read from other threads */
/* No lock found (not started yet at boot, or the anchor displaced for one tick): refuse during the first minute of
 * uptime, the Pending window; after that a lock that never started must not keep the assistant off for good. */
/* Unlocked, but the fold delay has passed since a fold not yet seen by the UI thread (between stock's unfold and our next
 * fold edge), or the idle time has passed: the next UI-thread step locks. Read only (any thread). */
static bool fold_passed(const LockCtl *c,const TLK *t,uint32_t s){
 return t->folded?tlk_fold_due(t,s):(c->gate_fold_s&&!folded_now()&&(!s||s<c->gate_fold_s||s-c->gate_fold_s>=(uint32_t)t->rec.fold_min*60u));
}
bool lock_refuse_can_wakeup(void){
 LockCtl *c=any();if(!c)return stream_tick()<PENDING_UNTIL_MS;
 if(c->locked)return true;
 const TLK *t=&c->svc.lock;if(t->state!=TLK_UNLOCKED&&t->state!=TLK_NOTICE)return false;
 uint32_t s=now_s();
 if(fold_passed(c,t,s)||(tlk_idle_due(t,s)&&!rescue(c,t,s))){c->lock_request=1;return true;}
 return false;
}
bool lock_refuse_open_remote_audio(void){return lock_refuse_can_wakeup();}
bool lock_refuse_open_recorder(void){return lock_refuse_can_wakeup();}
/* 1.0.7.22 Live Rewind (trampolines.S lock_hook_recall_trigger): the crown-started round that sends the last seconds of
 * audio to the phone. Refused exactly when the assistant is. */
bool lock_refuse_recall(void){bool r=lock_refuse_can_wakeup();if(r)TR("[TurboLock] recall refused");return r;}
/* 1.0.7.22 MuseChat's recorder start (its one call, in the capture timer). Refused exactly when the assistant is, so no turn
 * gets the microphone while locked, whatever opened it; the lock itself has already cancelled the one that was running. */
int lock_hook_muse_start(void *recorder,unsigned type,void *callback){
 if(lock_refuse_can_wakeup()){TR("[TurboLock] muse start refused");return 0;}
 return stock_recorder_start(recorder,type,callback);
}
/* The assistant's second recorder, at its one call (lock_stock.h): the same answer as the gate on the first, openRecorder. */
void lock_hook_normal_recorder(void){if(!lock_refuse_open_recorder())stock_normal_recorder();}
/* screen_state_update(new_state, source), with the screen controller mutex held. It reads the lock's bytes, the PMU
 * clock and stock's fold state (MonitorManager getter, the input monitor's hall read, which logs), writes gate_fold_s,
 * lock_request and cover_wake, and calls no screen, nav or LVGL function. */
bool lock_refuse_screen(uint32_t state,uint32_t source){
 (void)source;LockCtl *c=any();if(!c)return false;
 const TLK *t=&c->svc.lock;
 if(state!=1){   /* going off: remember when the panel went off folded, for the fold delay */
  if(!c->gate_fold_s&&folded_now())c->gate_fold_s=now_s();
  return false;
 }
 __atomic_store_n(&c->cover_wake,1,__ATOMIC_RELEASE);   /* for the screenshot only (cover_settle) */
 if(c->dark){TR("[TurboLock] screen on refused (dark) src=%u",source);return true;}
 if(t->state!=TLK_UNLOCKED&&t->state!=TLK_NOTICE)return false;
 uint32_t s=now_s();
 if((tlk_idle_passed(t,s)&&!rescue(c,t,s))||fold_passed(c,t,s)){c->lock_request=1;return true;}
 return false;
}
/* The stock factory-reset worker (patched entry, an LVGL timer callback; stock arms it only after its refusal checks
 * passed and the reset was accepted; stock always runs afterwards). Both banks are rewritten as the same "lock off"
 * record with a generation above the stored one, so whichever write lands wins over the old record; the running lock
 * is switched Off too, so a later write cannot bring the old record back if stock does not reboot. Best effort. */
void lock_on_factory_reset(void){
 TLKRecord old;TLRStored st={0};(void)tlr_load(&tlr_io,&old,&st);
 LockCtl *c=ui();if(c&&c->svc.stored.generation>st.generation)st.generation=c->svc.stored.generation;
 uint32_t gen=st.generation+1;
 TLKRecord r;tlk_record_default(&r);uint8_t raw[TLR_BYTES];tlr_encode(raw,&r,gen);
 for(unsigned b=0;b<2;b++)(void)tlr_file_write(NULL,b,raw,sizeof raw);
 if(c){tlk_boot(&c->svc.lock,TLK_LOAD_NONE,NULL);c->svc.stored.generation=gen;c->svc.stored.bank=1;c->pending=false;sync(c,stream_tick());}
}

/* ---------------------------------------------------------------- phone */
bool lock_native_locked(void){LockCtl *c=ui();return c&&c->locked;}   /* UI thread (remote gate) */
/* TLK: gate: no OTA running, bonded, connected. Not the fold state and not the top app. */
static bool tlk_allowed(void){
 void *m=nav_monitors(),*l=m?nav_link(m):NULL,*sys=m?fm_system(m):NULL;
 return l&&sys&&tgr_ota_status(sys)==0&&nav_bonded(l)&&nav_connection(TIO_STOCK_LINK_CONNECTED);
}
/* Returns true when the message was a TLK: command (answered or dropped). UI thread. */
bool lock_native_message(const uint8_t *data,unsigned bytes){
 uint8_t raw[32];if(!tlk_uncarrier(data,bytes,raw,false))return false;
 TLKCommand q;if(!tlk_decode(raw,sizeof raw,&q))return true;
 LockCtl *c=ui_or_boot();if(!c||c->magic!=LOCK_MAGIC)return true;
 const bool diag=q.op==TLK_OP_DIAG;   /* only reads: none of the steps below that can change the lock, the record or the screen */
 if(c->pending){if(!diag)pending_check(c,folded_now(),false);if(c->pending)return true;}   /* no record yet: no answer, the phone asks again */
 if(!diag)stored_refresh(c);
 uint8_t salt[TLK_SALT_LEN];uint32_t a=tap_random(),b=tap_random();memcpy(salt,&a,4);memcpy(salt+4,&b,4);
 uint32_t ms=stream_tick();TLKReply r;
 if(!diag)c->svc.lock.screen_on=focus_screen_on();
 (void)tlk_service_command(&c->svc,&q,&r,ms,now_s(),q.op==TLK_OP_QUERY?tap_random():0,salt,tlk_allowed(),&tlr_io);
 if(!diag)sync_by(c,ms,q.op!=TLK_OP_LOCK_NOW);
 uint8_t out[74];tlk_reply_encode(raw,&r);tlk_carrier(out,raw,true);(void)tdp_rnlink_send(TIO_STOCK_RNLINK_BUSINESS,out,sizeof out,NULL);
 return true;
}
