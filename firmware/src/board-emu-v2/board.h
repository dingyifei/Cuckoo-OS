#ifndef TIO_BOARD_EMU_H
#define TIO_BOARD_EMU_H
/* The board system, stages 1, 2, 3a and 3b (private notes,
 * dirty/emu/dashboard-redesign-1/BUILD-STAGE1.md revision 3, BUILD-STAGE2.md and BUILD-STAGE3.md Parts A and B; the design
 * is DESIGN.md beside them). Stage 3a's switches are in tb_switches.h.
 * Stage 2 adds the click and the 1 s hold, selection on side pages (tb_select.h), opening apps from a tile, the
 * back-to-board step for TurboIO pages and a six-page compiled-in strip. Stage 3b (BUILD-STAGE3.md Part B, tb_clock.c) adds
 * the clock in seven styles at four sizes, on Main and as a block, and the clock test strips. It keeps BOARD2's five
 * stock 1.0.6.11 patch sites, its tail behind the stock BoardView, its cover step and its readers of the stock dashboard
 * snapshot (src/board-emu-v1, the reference), and replaces BOARD2's three fixed pages with a strip of pages (stage 1: Left 1,
 * Main, Right 1; stage 2: Left 2 to Right 3) drawn from a version 2 record (tb_strip.h) on a grid engine (tb_layout.h). board.c refuses to compile
 * unless firmware_profile.h says TIO_BOARD 1. In an emuOnly tree (TIO_EMU_ONLY=1, TIO_RELEASE_LABEL = the EMU-ONLY-<NAME>
 * label of RELEASE) it also has the stored record (TIO_BOARD_STORE), the test strips, the trace lines and the notice; a
 * device tree (TMG23) has the built-in record only.
 * Stage 4a (BUILD-STAGE4.md Part A) stores the record; stage 4c (Part C) lays the automatic Main out from it (tb_mainlay.h,
 * tb_live.h, tb_main.c): item switches, chips and lines, clock positions and format, two slots and the live items.
 *
 * Stock BoardView layout on 1.0.6.11. These stay board-local on purpose, as in v1: src/stock_layout.h admits only values
 * with two witnesses in tests/stock_layout_witnesses.json, and these have not been through that process (the private
 * notes list the instructions each one was read from). Stock addresses are in link.ld and build-inputs.json (emuOverlay). */
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include "tb_switches.h"
#include "tb_layout.h"
#include "tb_text.h"
#include "tb_strip.h"
#include "tb_select.h"
#include "../common-v1/knob_fast.h"
#include "tb_check.h"
#include "tb_mainlay.h"
#include "../focus-v1/tile_live.h"
/* Stock base (port to 1.0.7.22). TD_STOCK_10722 (build.py stock_defines) selects the 1.0.7.22 values beside the 1.0.6.11
 * ones below; undefined or 0 keeps every 1.0.6.11 value. Each 1.0.7.22 value was read from both AP images (private notes,
 * port-1/board-emu-v2/PORT.md). */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
#define TB_STOCK_BOARD_BYTES 0x2c8u         /* 1.0.7.22: ensureBoardView mov.w r0,#0x2c8 */
#else
#define TB_STOCK_BOARD_BYTES 0x2c0u      /* ensureBoardView allocates the stock BoardView with mov.w r0,#0x2c0 */
#endif
#define TB_STOCK_BOARD_ROOT 0x18u        /* BoardView: its LVGL root (init stores it, show and the destructor read it) */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
#define TB_STOCK_BOARD_DEAD 0x221u         /* 1.0.7.22: the key handler gate reads +0x221 (and +0x220, +0x240) */
#else
#define TB_STOCK_BOARD_DEAD 0x219u       /* BoardView byte: 1 = destroying or root deleted (destructor, root DELETE callback), 0 after init */
#endif
#define TB_STOCK_MANAGER_BOARD 0x4u      /* view manager: the BoardView, created lazily by ensureBoardView */
#define TB_STOCK_STATE_BOARD 0u          /* view manager state while the board is the launcher's view */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
#define TB_STOCK_SNAPSHOT_BYTES 0x15cu        /* 1.0.7.22: getSnapshot clears and fills 0x15c bytes */
#else
#define TB_STOCK_SNAPSHOT_BYTES 0xf8u    /* DashboardManager getSnapshot clears and fills this many bytes */
#endif
#if defined(TD_STOCK_10722) && TD_STOCK_10722
#define TB_STOCK_SNAPSHOT_TODO 9u         /* 1.0.7.22: the data copy starts at +0x10: todo vector (ds+0x120) */
#else
#define TB_STOCK_SNAPSHOT_TODO 8u        /* snapshot word: address of the todo vector (data snapshot +0x14) */
#endif
#if defined(TD_STOCK_10722) && TD_STOCK_10722
#define TB_STOCK_SNAPSHOT_SCHEDULE 10u        /* 1.0.7.22: schedule vector (ds+0x150) */
#else
#define TB_STOCK_SNAPSHOT_SCHEDULE 9u    /* snapshot word: address of the schedule vector (data snapshot +0x18) */
#endif
#define TB_STOCK_TODO_STRIDE 0x38u       /* todo element size */
#define TB_STOCK_SCHEDULE_STRIDE 0x40u   /* schedule element size (SchedulePersistence_Save walks it with lsl #6) */
#define TB_STOCK_ROW_TITLE 0x8u          /* the title string inside an element (libc++ std::string) */
/* Stage 4c (C4; feasibility/data.md (c), confirmed-static): snapshot word 4 points at the current weather (ds+0x48): the
 * place (libc++ std::string) at +0, the temperature (int32, as stock stores it) at +0xc, the icon code (int32) at +0x10; the
 * weather status record's generation is the snapshot word at +0xe4. */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
#define TB_STOCK_SNAPSHOT_WEATHER 5u         /* 1.0.7.22: current weather (ds+0x48) */
#else
#define TB_STOCK_SNAPSHOT_WEATHER 4u     /* snapshot word: address of the current weather */
#endif
#if defined(TD_STOCK_10722) && TD_STOCK_10722
#define TB_STOCK_SNAPSHOT_WX_GEN 80u         /* 1.0.7.22: +0x140: record 0x64 (ds+0x30) moved from +0xd8 to +0x134 */
#else
#define TB_STOCK_SNAPSHOT_WX_GEN 57u     /* snapshot word +0xe4: the weather generation (ds+0x38) */
#endif
#define TB_STOCK_WX_PLACE 0x0u           /* the place string inside the current weather */
#define TB_STOCK_WX_TEMP 0xcu            /* the temperature */
#define TB_STOCK_WX_ICON 0x10u           /* the icon code */
/* Schedule element fields (TodoProtocol schedule parser and SchedulePersistence_Save; feasibility/data.md (b)). That the
 * snapshot's schedule vector holds this element type is inferred, not shown. */
#define TB_STOCK_SCHED_START 0x18u       /* startTime: u32 seconds since 1970, UTC */
#define TB_STOCK_SCHED_END 0x1cu         /* endTime: u32 seconds since 1970, UTC */
#define TB_STOCK_SCHED_OFFSET 0x2cu      /* localTimeOffset: int32 seconds east of UTC */
#define TB_STOCK_SCHED_TOMORROW 0x30u    /* isTomorrowSchedule: byte */
/* 1.0.7.22: the same WX_*, SCHED_*, stride and title values (port-1 DESIGN-BOARD-F9: the weather parser, stock's own
 * snapshot reader, the slots' clear and assign). The weather member grew at its end; the slots keep the vector at +0 */
/* The 32-bit libc++ layouts the stock data uses (named here for tools/check_layout.py, which refuses literal offsets). */
#define TB_STD_STRING_SHORT_DATA 1u      /* std::string short form: byte 0 = size << 1, the bytes follow */
#define TB_STD_STRING_LONG_SIZE 4u       /* std::string long form (byte 0 bit 0 set): the size word */
#define TB_STD_STRING_LONG_DATA 8u       /* std::string long form: the data pointer word */
#define TB_STD_VECTOR_END 4u             /* std::vector {begin, end, cap}: the end pointer word */
/* Stock gmtime_r's struct tm (newlib/NuttX order, as stock's setRtc and schedule card read it: minute +4, hour +8, day +0xc,
 * month +0x10, year since 1900 +0x14, weekday +0x18, day of year +0x1c). The board passes a larger zeroed buffer. */
typedef struct {
  int32_t sec, min, hour, mday, mon, year, wday, yday, isdst;
  int32_t spare[7];
} TBStockTm;
#define TB_TM_MIN 0x4u
#define TB_TM_HOUR 0x8u
#define TB_TM_MDAY 0xcu
#define TB_TM_MON 0x10u
#define TB_TM_YEAR 0x14u
#define TB_TM_WDAY 0x18u
#define TB_TM_YDAY 0x1cu
_Static_assert(offsetof(TBStockTm, min) == TB_TM_MIN && offsetof(TBStockTm, hour) == TB_TM_HOUR &&
               offsetof(TBStockTm, mday) == TB_TM_MDAY && offsetof(TBStockTm, mon) == TB_TM_MON &&
               offsetof(TBStockTm, year) == TB_TM_YEAR && offsetof(TBStockTm, wday) == TB_TM_WDAY &&
               offsetof(TBStockTm, yday) == TB_TM_YDAY, "stock struct tm fields");

/* Stage 1 constants (section 4). */
#define TB_ROWS 3u                       /* list rows shown */
#define TB_SCHED_MAX 64u                 /* schedule elements whose times are copied: all of them (board_vec_count caps at 64) */
#define TB_EV_TITLES 11u                 /* schedule titles copied: the list's first three and eight next-event candidates */
#define TB_EV_CANDIDATES 8u
#define TB_NO_TITLE 0xffu
#define TB_TXT 64u                       /* one title: a full-width line is 38 letters or 19 hanzi (57 bytes) */
#ifndef TB_TICK_MS
#define TB_TICK_MS 1000u                 /* the tick; the clock label changes once a minute */
#endif
#define TB_PAGE_MIN (-3)                 /* the record's limits (TB_REC_SIDE_MAX); the strip's own counts are within them */
#define TB_PAGE_MAX 3
/* The clock: 1 (default) draws it with the 6x pixel digit table (font-v1 tft_clock_font_new); 0 uses the spec's fallback,
 * the stock 48 px font at (219, 170), level full. A run that sees the 6x table not draw falls back on its own. */
#ifndef TB_PIXEL_CLOCK
#define TB_PIXEL_CLOCK 1
#endif
/* Wake lands on Main (section 7). 0 keeps v1's page across sleep, and then nothing clears a selection at screen off (there
 * is no highlight timer): 0 is not a supported stage 2 build. */
#ifndef TB_WAKE_TO_MAIN
#define TB_WAKE_TO_MAIN 1
#endif
/* Owner decision D1 (BOARD2): where the board's wheel keys are taken. 0 (default): at the stock BoardView key handler
 * (m8_hook_board_event), after stock's gates. 1: first, in m8_hook_vm_event's module chain (tb_vm_event). */
#ifndef TB_KEYS_IN_VM_CHAIN
#define TB_KEYS_IN_VM_CHAIN 0
#endif
/* Owner decision D5 (BOARD2): 1 puts P3e's cover step back into the tick. 0 (default): cover only at show, at
 * applyDashboardUpdate and at a page change. Stage 1 keeps 0 (the tick does not re-hide stock content). */
#ifndef TB_COVER_IN_TICK
#define TB_COVER_IN_TICK 0
#endif
/* Stage 2, section 4 "Fallback for the click": 0 (default) takes the click at the retargeted stock setState call
 * (m8_hook_vm_set_state). 1 takes it in m8_hook_vm_event's chain instead (tb_vm_event, behind the screen, wake overlay and
 * Do Not Disturb checks), and m8_hook_vm_set_state then only forwards. For the emulator lane when the site is not reached. */
#ifndef TB_CLICK_IN_VM_CHAIN
#define TB_CLICK_IN_VM_CHAIN 0
#endif
/* Stage 2, section 7 "Back to the board": 1 (default) runs the back-to-board step after a TurboIO page consumed a hold
 * that the board opened it for (tb_page_hold, from nav_service.c). 0 leaves the page to close into the app list as before. */
#ifndef TB_BACK_TO_BOARD
#define TB_BACK_TO_BOARD 1
#endif
/* Stage 2 trace lines ([TurboBoard] in the native log): 1 logs the click hook, holds, releases, selection steps, launches,
 * the probe, the back-to-board step and event 160 (the tail armed); 0 logs only the failure events (161 to 166). The default
 * is 1 in an emuOnly tree and 0 in a device tree (TMG23), which refuses 1. */
#ifndef TB_TRACE
#if TIO_EMU_ONLY
#define TB_TRACE 1
#else
#define TB_TRACE 0
#endif
#endif
#if TB_TRACE && !TIO_EMU_ONLY
#error "TB_TRACE 1 is for an EMU-ONLY tree only: a device tree logs no board trace line"
#endif
#define TB_STOCK_MANAGER_STATE_LIST 1u   /* view manager state while the app list (and every TurboIO page in it) is up */

/* The module's tail behind the stock BoardView (the module has no RAM of its own: link.ld refuses .data and .bss). As in
 * v1: port_allocate_board pre-fills it, m8_hook_board_ctor checks the fill after the stock constructor and arms it; every
 * access goes through tb_tail, which is NULL unless armed. The canary comes first. 112 bytes (stage 1's 64, stage 2's 24,
 * stage 3a's 8, stage 4a's 8 and stage 4c's 8); the allocation is 0x330. Stage 3b adds no byte: the word at offset 16 that held stage 1's clock font (and
 * stage 3a's clock or icon font) is `clocks`, the root's list of every font, clock object and face buffer it made. */
typedef struct TBData TBData;
typedef struct TBClocks TBClocks;   /* tb_clock.c: every clock object of a root (stage 3b) */
typedef struct {
  uint32_t canary;              /* TB_TAIL_MAGIC ^ the board's address once armed; anything else means unarmed */
  void *root, *parent;          /* our 540x220 child of the stock root, and the stock root it was built under */
  void *timer;                  /* the tick; lives exactly as long as root (deleted from root's DELETE callback) */
  TBClocks *clocks;             /* stage 3b: the root's clock list (LVGL heap) with its table fonts and face buffers, and
                                   stage 3a's 48 px icon font on an edge stop, freed with the root (tb_clocks_release).
                                   Stages 1 and 2 kept the one 6x clock font here, stage 3a the clock or the icon font */
  TBData *data;                 /* the copy of the shown data (heap, owned by root: freed when root is deleted) */
  void *clock;                  /* the label that changes once a minute: Main's clock, a side page's time */
  void *batt_icon, *batt_text;  /* Main's battery chip: the icon and the value */
  void *date;                   /* Main's date */
  uint32_t sig;                 /* the data signature shown */
  uint32_t lines;               /* Main's two lines as shown (a signature), so a minute that changes nothing redraws nothing */
  uint32_t minute;              /* the local minute shown (minutes since 1970); its day is minute / 1440 */
  uint32_t step_ms;             /* stream_tick() of the last page step: the next one waits TIO_WHEEL_LOCK_PAGE_MS */
  int8_t page;                  /* the page shown: -2 Left 2 .. 0 Main .. 3 Right 3 (the strip's own counts) */
  int8_t level;                 /* the battery level shown, -1 unknown */
  uint8_t charging;             /* the charging state shown */
  uint8_t lang;                 /* the language shown: TLG_EN or TLG_ZH */
  uint8_t dyn;                  /* index of root's first child that a data update changes in place; TB_DYN_PARTIAL: never */
  uint8_t screen;               /* the screen state the last tick saw: 1 on, 0 off */
  uint8_t fallback_clock;       /* 1 while Main shows the stock 48 px clock (the 6x font could not be made, or TB_PIXEL_CLOCK 0) */
  uint8_t font_used;            /* 1 while a label of this root uses one of the root's own fonts (listed in clocks): a clock
                                   table font (stage 3b), or the edge stop's 48 px icon font (stage 3a, its label t->batt_icon) */
  /* stage 2 (BUILD-STAGE2.md section 3) */
  uint8_t sel_level;            /* TB_LV_PAGE, TB_LV_GROUP, TB_LV_ITEM */
  uint8_t sel_group;            /* the selected group on this page */
  uint8_t sel_item;             /* the item inside it */
  uint8_t from_board;           /* TB_FROM_BOARD_OPEN: a TurboIO page opened from the board has not closed yet;
                                   TB_FROM_BOARD_REFUSED: a refused open left board state, "Did not open" waits for the show */
  uint32_t edge_ms;             /* stage 3a: stream_tick() when the edge stop appeared (was spare0) */
  uint32_t msg_ms;              /* start of the "Did not open" message; 0 = none */
  uint32_t launch_ms;           /* start of a stock launch being watched; 0 = none */
  void *probe;                  /* the 250 ms timer, alive only while a launch is watched or the message shows */
  uint32_t hold_ms;             /* stream_tick() of the last 1 s hold (the spec's spare word; for the release trace) */
  /* stage 3a (BUILD-STAGE3.md section A3) */
  uint32_t edge_key_ms;         /* stream_tick() of the last key at the edge stop (for the 3 s return) */
  uint8_t edge;                 /* TB_EDGE_OFF, TB_EDGE_LEFT, TB_EDGE_RIGHT: the edge stop shown on page (that side's last) */
  uint8_t edge_level;           /* the brightness level last drawn, 0 = not read. Off an edge stop: the level a quick-action
                                   tile set, shown in the name row in place of the tile's name until the selection moves */
  uint8_t opened;               /* 1 while a launch the board made is the reason an app is on top (section A7, R3) */
  uint8_t fire;                 /* fix round 1: an edge stop's wheel fire waiting for the probe's next run (an app id), 0 none
                                   (the spec's spare byte, zero when nothing waits) */
  /* stage 4a (BUILD-STAGE4.md A6): 8 bytes after stage 3's last field */
  uint32_t serial;              /* the record serial (tio_board_record) the view follows; record_sync resets the state and
                                   rebuilds when the getter's serial differs */
  uint8_t layer;                /* stage 4b (B3): 0 the strip, 1 the second layer (page is then 1..n_layer2) */
  uint8_t hold;                 /* stage 4b (B6): TB_HOLD_ARMED while a 1 s hold waits for its release; TB_HOLD_OPENING
                                   while the remembered app's open is under way (fire set or its launch watched), so a
                                   refused open clears the memory; 0 otherwise */
  uint8_t list;                 /* stage 4b (B7): 0, or 1 + the first row shown while the schedule list is up */
  uint8_t stop;                 /* stage 4b (B5): 1 while Main's selection is on its last stop */
  /* stage 4c (BUILD-STAGE4.md C8): 8 bytes after stage 4a's, at the same offsets with or without 4b */
  uint32_t live_sig;            /* a hash of what Main's live items show (texts, levels and places; the timer's minutes and
                                   seconds are not in it: they change through timer_child) */
  uint16_t live_set;            /* Main's lines and chips placed now (tb_mainlay.h TB_ML_LINE_BIT / TB_ML_CHIP_BIT) */
  uint8_t timer_child;          /* the timer's time label among the root's children, 0xff = none */
  uint8_t rec_s;                /* fix round (S4): the second (low byte) of the tick's last recorder read: at most one a
                                   second, also with a 250 ms tick (TB_SCREEN_OFF_FAST) */
} TBTail;
enum { TB_HOLD_IDLE, TB_HOLD_ARMED, TB_HOLD_OPENING };   /* the tail byte `hold` (B6) */
#define TB_HOLD_WAIT_MS 10000u           /* stage 4b (B6): an armed hold with no release this long is cleared */
#define TB_TAIL_OFFSET ((TB_STOCK_BOARD_BYTES+_Alignof(TBTail)-1u)&~(_Alignof(TBTail)-1u))
#define TB_TAIL_END (TB_TAIL_OFFSET+sizeof(TBTail))
#define TB_TAIL_BYTES 112u
#if defined(TD_STOCK_10722) && TD_STOCK_10722
#define TB_ALLOC_BYTES 0x338u         /* 1.0.7.22: 0x2c8 + the 112-byte tail; edit '816-byte board allocation' */
#else
#define TB_ALLOC_BYTES 0x330u            /* build-inputs.json edit '816-byte board allocation' (0x328 in stage 4a, 0x320 in stage 3, 0x318 in stage 2, 0x300 in stage 1, 0x2e8 with BOARD2) */
#endif
#define TB_TIMER_CHILD_NONE 0xffu
#if UINTPTR_MAX==0xffffffffu
_Static_assert(TB_TAIL_OFFSET==TB_STOCK_BOARD_BYTES&&sizeof(TBTail)==TB_TAIL_BYTES&&TB_TAIL_END==TB_ALLOC_BYTES,
               "32-bit target: 112-byte tail right after the stock BoardView (0x2c0, 1.0.7.22 0x2c8), allocation 0x330 (0x338)");
_Static_assert(offsetof(TBTail,live_sig)==104u&&offsetof(TBTail,live_set)==108u&&offsetof(TBTail,timer_child)==110u&&
               offsetof(TBTail,rec_s)==111u,"32-bit target: stage 4c fields (section C8)");
_Static_assert(offsetof(TBTail,serial)==96u&&offsetof(TBTail,layer)==100u&&offsetof(TBTail,hold)==101u&&
               offsetof(TBTail,list)==102u&&offsetof(TBTail,stop)==103u,"32-bit target: stage 4a fields (section A6)");
_Static_assert(offsetof(TBTail,sel_level)==64u&&offsetof(TBTail,edge_ms)==68u&&offsetof(TBTail,probe)==80u&&
               offsetof(TBTail,hold_ms)==84u,"32-bit target: stage 2 fields after stage 1's 64 bytes");
_Static_assert(offsetof(TBTail,edge_key_ms)==88u&&offsetof(TBTail,edge)==92u&&offsetof(TBTail,edge_level)==93u&&
               offsetof(TBTail,opened)==94u&&offsetof(TBTail,fire)==95u,"32-bit target: stage 3a fields (section A3)");
_Static_assert(offsetof(TBTail,clocks)==16u&&sizeof(((TBTail *)0)->clocks)==4u,
               "32-bit target: stage 3b's clocks word is stage 1's font word (offset 16, 4 bytes)");
#endif
/* tail dyn of a partial view: a build that could not make every object (a failed label, the stock 24 px font missing) leaves
 * root's children out of the walk order, so the page is never updated in place by index; it is rebuilt instead. */
#define TB_DYN_PARTIAL 0xffu
enum { TB_FROM_BOARD_NONE, TB_FROM_BOARD_OPEN, TB_FROM_BOARD_REFUSED };
#define TB_TAIL_MAGIC 0x54494f42u  /* "TIOB" */
#define TB_TAIL_FILL  0x5a17b0a7u  /* pre-fill written by port_allocate_board; never a canary the check accepts */
_Static_assert(TB_STOCK_BOARD_BYTES%4u==0u,"the fill and its check walk 32-bit words from the end of the stock object");

/* Read-only data the board shows, copied out of the stock DashboardManager snapshot (never written back). */
/* The times of every schedule element (up to 64) are copied, so Main's next-event pick sees them all, also from the tick.
 * Titles are copied for the list's first three and for the eight elements that start earliest among those not yet ended
 * when the copy is made: the pick moves forward through those as time passes. The pick reaches an element without a copied
 * title only when the snapshot holds 12 or more events and all eight titled candidates have ended (or the local time
 * jumped back). Main then never draws a time without its title: the tick builds the page again, which reads the snapshot
 * (section 8 allows it at a build) and copies the titles afresh; until then, and if no title can be had, row B stays
 * empty. 2,008 bytes (the knob turn is 16 of them). */
/* Stage 4b (B3, B7): `list`, the schedule list's copy of every event's title (4,096 bytes on the heap, owned with the
 * TBData: board.c data_free frees it first), NULL while no list shows. */
typedef struct { char title[TB_SCHED_MAX][TB_TXT]; } TBList;
struct TBData {
  uint32_t todoN, schedN;                  /* the counts in the snapshot (at most 64) */
  char todo[TB_ROWS][TB_TXT];
  TBEventTime times[TB_SCHED_MAX];         /* schedN of them */
  uint8_t title_of[TB_SCHED_MAX];          /* index into titles, or TB_NO_TITLE */
  char titles[TB_EV_TITLES][TB_TXT];
  TBList *list;                            /* stage 4b: the schedule list's titles, or NULL */
  /* Stage 4c (C4, C6 (c)): the weather copy, made in the apply hook and at a build from stock's snapshot word 4 (never from
   * the tick): temperature (as stock stores it, Celsius), icon code, at most 24 bytes of the place, the snapshot's weather
   * generation (+0xe4) and whether the snapshot has weather (tb_wx_have: stock's has_data, an icon code not negative, and a place or an
   * icon code that is not 0). wx_unit: stock's
   * temperature unit (stock_units_temp; 2 = Fahrenheit) as read with that copy or at the last build of Main. Stage 4b's
   * weather block reads the same fields once 4c is merged. */
  int32_t wx_temp, wx_icon;
  char wx_place[25];
  uint32_t wx_gen;
  uint8_t wx_have;
  uint8_t wx_unit;
  TKFast knob;   /* the knob turn under way in a selection or in the schedule list (common-v1/knob_fast.h); a new copy starts a new turn */
};
_Static_assert(sizeof(TBList)==4096u,"B7: 64 events of 64 bytes");
_Static_assert(TB_EV_TITLES==TB_ROWS+TB_EV_CANDIDATES,"one title slot for each list row and each next-event candidate");
static inline bool tb_event_titled(const TBData *d,uint32_t i)
{
  return i<d->schedN&&i<TB_SCHED_MAX&&d->title_of[i]<TB_EV_TITLES;
}
static inline const char *tb_event_title(const TBData *d,uint32_t i)
{
  return i<d->schedN&&i<TB_SCHED_MAX&&d->title_of[i]<TB_EV_TITLES?d->titles[d->title_of[i]]:"";
}

/* Patch-site entry points (build-inputs.json edits). stock_board_event and stock_board_apply are trampolines in
 * trampolines.S; stock_board_ctor and stock_board_show are link.ld symbols, the stock entries themselves. */
void *port_allocate_board(void);
void *m8_hook_board_ctor(void *board,uint32_t a,uint32_t b,uint32_t c,uint32_t d);
void m8_hook_board_show(void *board);
bool m8_hook_board_event(void *board,void *event);
void *m8_hook_board_apply(void *out,void *manager,uint32_t dirty,uint32_t layout,uint32_t data);
/* m8_hook_vm_event's chain entry (navigation-runtime-v1/nav_service.c); false unless TB_KEYS_IN_VM_CHAIN or
 * TB_CLICK_IN_VM_CHAIN. */
bool tb_vm_event(void *event);
/* Stage 2: replaces the stock view manager's setState call in its key handler (build-inputs.json edit 'vm setState call for
 * click'). Stock reaches it with state 1 for a click in board state and state 0 for a hold in the app list. */
void m8_hook_vm_set_state(void *vm,unsigned state);
/* Stage 2: nav_service.c calls this after a TurboIO page handler (or its navigation branch) consumed a key event; closed:
 * that page went away (tb_hold_closed). For a 1 s hold that closed a page the board opened, it returns the launcher to the
 * board (stock's own app-list hold step). */
void tb_page_hold(void *event,bool closed);
/* Stage 2, provided by navigation-runtime-v1/nav_service.c: open the TurboIO page of a board app id (TB_APP_FOCUS,
 * TB_APP_NAVIGATE, TB_APP_MUSIC, TB_APP_CAMERA, TB_APP_MYAPPS) through its own open function, making the menu object first
 * when the view manager has none. False when the page cannot open. */
bool tn_board_open(void *vm,unsigned app);
/* Pure readers of the stock data, host-tested in tests/board_v2_test.c (BOARD_PTR maps guest words there). */
void board_copy_string(const uint8_t *s,char *out,size_t cap);
uint32_t board_vec_count(const uint8_t *v,uint32_t stride);
void board_read_rows(const uint8_t *v,uint32_t stride,uint32_t count,char rows[][TB_TXT]);
void board_read_times(const uint8_t *v,uint32_t count,TBEventTime *t,uint32_t max);
void board_read_title(const uint8_t *v,uint32_t i,char *out);
void board_pick_titles(const TBEventTime *t,uint32_t n,int64_t now,uint8_t *title_of,uint32_t *slots);
uint32_t board_data_sig(const TBData *d);

/* ---- drawing, shared by board.c, tb_blocks.c and tb_main.c (LVGL; host-modelled in tests/board_v2_test.c) ---- */
/* A cursor over root's children: in build mode every call makes a new object; in update mode (a data change on the same
 * page) it takes root's next child instead and changes its text, colour, place and visibility. Both walks run the same
 * code, so the order matches. */
typedef struct { void *root; uint32_t k; bool update; bool ok; TBTail *t; } TBCur;   /* t: the tail (build mode; TMG23 icons) */
void *tb_label(TBCur *c,int x,int y,int w,uint32_t color,const char *s);
void *tb_box(TBCur *c,int x,int y,int w,int h,uint32_t color,bool shown);
void *tb_text_fit(TBCur *c,int x,int y,int w,uint32_t color,const char *s);   /* truncated to w by columns, then tb_label */
void tb_place_label(void *o,int x,int y,int w);
/* Stage 3a: a label h px high in font f (NULL: the 24 px pixel table), and a box with rounded corners. */
void *tb_label_in(TBCur *c,int x,int y,int w,int h,uint32_t color,const char *s,void *f);
void *tb_bar(TBCur *c,int x,int y,int w,int h,int radius,uint32_t color);
/* TMG23 (R1): a label of the board's icons and marks (tb_icons.h; "" for an empty icon slot), h px high, in the root's own
 * 24 px icon font (font-v1 tft_icon24_font_new, made on the first icon label of a build and listed with the root's clock
 * fonts in tb_clock.c), never in a default-chain font (no default-chain table holds the icons; on the board branch before TMG23 lat24 did). Build mode needs c->t; update mode
 * changes the text of the label built there, which keeps its font. Fails (c->ok false, no label) without the font. A label
 * that cannot be found among root's first 256 children (so release could not move it) sets c->ok false: its text is
 * cleared and it moves to the stock 24 px font, and NULL is returned (no handle to it; round 4 R4-F1); if that font is
 * missing too, it stays in the icon font and is returned, and the root's fonts are then kept past the root as when
 * release finds no 24 px font (round 2 R2-C2, round 3 C3-N2, C3-N3). */
void *tb_icon_label(TBCur *c,int x,int y,int w,int h,uint32_t color,const char *s);
void *tb_child_at(void *root,uint32_t i);   /* root's child i, or NULL */
/* What a page draws from, prepared by board.c. */
typedef struct {
  unsigned lang;                /* TLG_EN or TLG_ZH */
  int64_t now;                  /* local seconds (fm_local_time) */
  TBTm today;                   /* gmtime_r of now */
  int level;                    /* battery, -1 unknown */
  bool charging;
  /* stage 2: the selection a side page is drawn with (grp NULL: none), and the "Did not open" message */
  const TBGroups *grp;
  TBSel sel;
  uint8_t mode;                 /* the page's selection mode (TB_SEL_COLUMN, TB_SEL_ROW, TB_SEL_ITEM) */
  bool msg;
  /* stage 3a: the edge stop shown (TB_EDGE_OFF: none), the brightness level to draw (0: none), an OTA running, auto on */
  uint8_t edge;
  uint8_t bright;
  bool ota, autob;
  /* stage 3b: the clock block's owner and Main's clock style (a block's style 0) */
  uint8_t main_style;
  TBTail *tail;
  /* stage 4b: the layer (the edge stop's beyond action), Main's selection on a hand-made Main (TB_MSEL_*), and whether the
   * last stop says More (flags bit 4 and a second-layer page) or Apps */
  uint8_t layer;
  uint8_t msel;
  bool more;
  /* stage 4c: the record the caller's reader got (Main's clock format for a clock block's 12-hour text), and the layout an
   * automatic Main is drawn with (NULL: tb_main_lines lays it out from the data alone, nothing live, the link up) */
  const uint8_t *rec;
  const TBMainLay *lay;
} TBCtx;
enum { TB_MSEL_NONE, TB_MSEL_ON, TB_MSEL_LAST };   /* Main not in selection; in selection; the last stop selected */
const char *tb_str(unsigned key,unsigned lang);    /* tio_text with the board's language */
void tb_gmtime(int64_t t,TBTm *out);               /* stock gmtime_r on the full 64-bit value */
/* tb_blocks.c */
void tb_pager(TBCur *c,const uint8_t *strip,int page,int y,unsigned edge);
void tb_edge_page(TBTail *t,TBCur *c,const uint8_t *strip,const TBCtx *x);   /* stage 3a: the edge stop */
const char *tb_target_name(unsigned app,unsigned lang);                      /* a tile's or a beyond action's name */
unsigned tb_page_frame(const TBPage *pg);
void tb_status_side(TBTail *t,TBCur *c,const TBPage *pg,const TBCtx *x);
void tb_block_draw(TBCur *c,const TBBlock *b,const TBRect *r,const TBData *d,const TBCtx *x,unsigned st);   /* st: TB_ST_* */
void tb_pager_l2(TBCur *c,const uint8_t *strip,int page,int y,unsigned edge);   /* stage 4b (B4): the second layer's pager */
void tb_list_page(TBTail *t,TBCur *c,const TBData *d,const TBCtx *x);         /* stage 4b (B7): the schedule list */
int tb_event_pick(const TBData *d,int64_t now,bool *untitled);              /* stage 4b (B8): the next-event block's event */
void tb_side_page(TBTail *t,TBCur *c,const TBPage *pg,const TBData *d,const TBCtx *x,bool update);
/* Stage 4 combined (C6.2): the automatic Main's last stop in the status row, and the caret under a selected slot stop. */
void tb_last_stop_status(TBCur *c,const TBCtx *x);
void tb_sel_caret(TBCur *c,const TBBlock *b,const TBRect *r);
/* tb_main.c */
void tb_main_page(TBTail *t,TBCur *c,const uint8_t *strip,const TBData *d,const TBCtx *x);
/* The two lines; returns their signature. *untitled (may be NULL) is set when the next event has no copied title (row B
 * is then left empty and the caller builds the page again from the snapshot). Stage 4a (A6): strip is the record the
 * caller's reader got (strip_get: checked); NULL reads as the built-in default's four items with Main's pixel L clock. */
uint32_t tb_main_lines(TBCur *c,const uint8_t *strip,const TBData *d,const TBCtx *x,bool *untitled);
/* Stage 4a (A5): the record getter and its prepare call, in global-remote-v1/remote_native.c. */
const uint8_t *tio_board_record(size_t *len,uint32_t *serial);
void tio_board_record_prepare(void);
/* Stage 4b (B6, B9): the last-app memory, in the controller's block (store) or the controller itself (device tree;
 * remote_native.c): never creates either; with none the getter returns 0 and the setter does nothing. The setter refuses what tb_app_rememberable refuses; 0 clears. */
unsigned tio_board_last_app(void);
void tio_board_last_app_set(unsigned app);
/* The failure events 161 to 166 (board.c): one log line per (event, result) per boot. tio_board_log_first (tb_guard.c) is
 * the latch, in the guard's per-boot block: true the first time a bit is asked for in this boot, else false; before the
 * guard's decision only bit 0 (161/1) is true. */
void tb_fail_event(unsigned e,unsigned r);
/* TMG23 (risk R2): the board is on this boot (board-emu-v2/tb_guard.c); every board entry point outside the BoardView hooks
 * checks it. */
bool tb_guard_on(void);
bool tio_board_log_first(unsigned bit);
void tb_main_batt(TBTail *t,const TBCtx *x);                      /* the chip's icon, text and level in place */
/* Stage 4c (C3, C4, C8): Main's tick and data update. Each lays Main out from what is relevant now; a change of the objects
 * Main holds asks the caller to rebuild (TB_MAIN_REBUILD); a change of what they show is a walk in place from t->dyn; the
 * timer's text changes alone through t->timer_child. On the minute an untitled next event asks for a fresh copy (board.c,
 * tb_main_untitled: stage 1's rule). The tick reads the live status (fm_board_live) and the recorder (at most once a
 * second); neither reads the snapshot or the unit setting. */
enum { TB_MAIN_KEEP, TB_MAIN_REBUILD };
unsigned tb_main_tick(TBTail *t,const uint8_t *strip,const TBData *d,const TBCtx *x,bool minute,bool new_day);
unsigned tb_main_data(TBTail *t,const uint8_t *strip,const TBData *d,const TBCtx *x);
bool tb_main_untitled(const uint8_t *strip,const TBData *d,const TBCtx *x);   /* stage 4c: the next event has no title */
/* Stage 4 combined (C6.1, C6.2): the automatic Main's selection stops for the key code, grouped in the header's mode, with
 * each stop's target; returns their number (0: the click goes to the second layer or the app list, B5 rules 2 and 3). */
unsigned tb_main_stops(TBTail *t,const uint8_t *strip,const TBData *d,const TBCtx *x,TBGroups *g,uint8_t *target);
/* Stage 4c (C4): the weather copy from the snapshot's word 4 and its generation, and the unit; pure over guest words (host-
 * tested). snap: the snapshot's words. */
void board_read_weather(const uint32_t *snap,TBData *d);
void tb_main_date(TBTail *t,const TBCtx *x);                      /* the date text in place */
void tb_clock_set(TBTail *t,int64_t now);                         /* the clock or time label's text, then every clock */
/* tb_clock.c (stage 3b) */
void *tb_clock_main(TBTail *t,TBCur *c,const uint8_t *strip,const TBCtx *x);   /* Main's clock; the label t->clock */
/* Stage 4c: Main's clock box for the layout (tb_mainlay.h TBMLBox, ctx = the tail): the widest-time box of a drawn pair as
 * the clock will be drawn (a vector font measured, a hollow clock's outline included, a face's ink), *p changed to pixel of
 * the size when the pair cannot be drawn. */
bool tb_clock_main_box(void *tail,TBClockPick *p,int *w,int *h);
bool tb_clock_owns(TBTail *t,const void *label);                  /* a label of one of the root's clocks */
bool tb_clock_main_drawn(TBTail *t,TBClockPick *p,int *w,int *h);  /* Main's clock as laid out on this root (the tick's layout) */
bool tb_clock_main_date(TBTail *t,unsigned *at);                  /* where this root's build put the date (TB_ML_DATE_*) */
void tb_clock_block(TBCur *c,const TBBlock *b,const TBRect *r,const TBCtx *x);
void tb_clocks_minute(TBTail *t,int64_t now,void *skip);         /* every clock of the root but skip */
void tb_clocks_release(TBTail *t);                                /* the root is being deleted */
/* Stage 3a's edge stop: the root's 48 px icon font (tft_icon48_font_new), made on first use, listed with the clock fonts
 * and freed with the root; NULL when it cannot be made. tb_icon48_used names the label that uses it (the stop's icon,
 * t->batt_icon), which tb_clocks_release moves off the font before the font is freed. */
const void *tb_icon48_font(TBTail *t);
void tb_icon48_used(TBTail *t,void *label);
#endif
