#ifndef TIO_BOARD_EMU_H
#define TIO_BOARD_EMU_H
/* EMU-ONLY (emulator only, never a release, never a device): the P3e custom board (1.0.5.12 emulator prototype) ported to
 * stock 1.0.6.11. Our own 540x220 view sits over the stock BoardView inside the stock ViewManager; the stock BoardView keeps
 * running underneath, so DashboardManager pushes and the stock data path keep working. board.c refuses to compile unless
 * build.py says the tree is emuOnly (TIO_EMU_ONLY=1, TIO_RELEASE_LABEL = the EMU-ONLY-<NAME> label of RELEASE). Design,
 * evidence and the owner's open decisions: DESIGN.md and OWNER-DECISIONS.md in the private board notes (not in the repo).
 *
 * Stock BoardView layout on 1.0.6.11 and 1.0.7.22. These stay board-local on purpose: src/stock_layout.h admits only values
 * with two witnesses in tests/stock_layout_witnesses.json, and these have not been through that process (DESIGN.md lists the
 * instructions each one was read from on 1.0.6.11; the 1.0.7.22 column was read from the same instructions in the 1.0.7.22
 * AP, port-1 lane board-emu-v1-dashboard PORT.md). Stock addresses are in link.ld and build-inputs.json (emuOverlay), not
 * here. The base comes from build.py's TD_STOCK_* defines; TD_STOCK_10722 is not defined until build.py knows that base. */
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#if defined(TD_STOCK_10722) && TD_STOCK_10722
#define TB_STOCK_BOARD_BYTES 0x2c8u      /* ensureBoardView allocates the stock BoardView with mov.w r0,#0x2c8 */
#define TB_STOCK_BOARD_DEAD 0x221u       /* BoardView byte: 1 = destroying or root deleted, 0 after init */
#define TB_STOCK_SNAPSHOT_BYTES 0x15cu   /* DashboardManager getSnapshot fills this many bytes (memset/copy of 0x15c) */
#define TB_STOCK_SNAPSHOT_TODO 9u        /* snapshot word: address of the todo vector (data snapshot at +0x10, its +0x14) */
#define TB_STOCK_SNAPSHOT_SCHEDULE 10u   /* snapshot word: address of the schedule vector (data snapshot at +0x10, its +0x18) */
#else
#define TB_STOCK_BOARD_BYTES 0x2c0u      /* ensureBoardView allocates the stock BoardView with mov.w r0,#0x2c0 */
#define TB_STOCK_BOARD_DEAD 0x219u       /* BoardView byte: 1 = destroying or root deleted (destructor, root DELETE callback), 0 after init */
#define TB_STOCK_SNAPSHOT_BYTES 0xf8u    /* DashboardManager getSnapshot clears and fills this many bytes */
#define TB_STOCK_SNAPSHOT_TODO 8u        /* snapshot word: address of the todo vector (data snapshot +0x14) */
#define TB_STOCK_SNAPSHOT_SCHEDULE 9u    /* snapshot word: address of the schedule vector (data snapshot +0x18) */
#endif
/* The same on both bases (read from both APs). */
#define TB_STOCK_BOARD_ROOT 0x18u        /* BoardView: its LVGL root (init stores it, show and the destructor read it) */
#define TB_STOCK_MANAGER_BOARD 0x4u      /* view manager: the BoardView, created lazily by ensureBoardView */
#define TB_STOCK_STATE_BOARD 0u          /* view manager state while the board is the launcher's view */
#define TB_STOCK_TODO_STRIDE 0x38u       /* todo element size */
#define TB_STOCK_SCHEDULE_STRIDE 0x40u   /* schedule element size */
#define TB_STOCK_ROW_TITLE 0x8u          /* the title string inside an element (libc++ std::string) */
#define TB_KEY_NEXT 0x13u                /* encoder step +1, as the stock board key handler reads it (+1 page) */
#define TB_KEY_PREV 0x14u                /* encoder step -1 (-1 page) */
/* The 32-bit libc++ layouts the stock data uses (named here for tools/check_layout.py, which refuses literal offsets). */
#define TB_STD_STRING_SHORT_DATA 1u      /* std::string short form: byte 0 = size << 1, the bytes follow */
#define TB_STD_STRING_LONG_SIZE 4u       /* std::string long form (byte 0 bit 0 set): the size word */
#define TB_STD_STRING_LONG_DATA 8u       /* std::string long form: the data pointer word */
#define TB_STD_VECTOR_END 4u             /* std::vector {begin, end, cap}: the end pointer word */

/* P3e's board, unchanged: three pages (1 clock and battery, 2 todo titles, 3 schedule titles), up to three rows of up to
 * 39 bytes each, a 100 ms UI tick for the clock seconds and the battery text. */
#define TB_PAGES 3u
#define TB_ROWS 3u
#define TB_TXT 40u
#ifndef TB_TICK_MS
#define TB_TICK_MS 100u                  /* owner decision D2: P3e's 100 ms */
#endif
#define TB_W 540
#define TB_H 220

/* Owner decision D1 (OWNER-DECISIONS.md): where the board's wheel keys are taken. 0 (default, P3e): at the stock BoardView key
 * handler (m8_hook_board_event), after stock's Do Not Disturb overlay, wake and screen gates. 1: first, in m8_hook_vm_event's
 * module chain (tb_vm_event), before those gates; tb_vm_event then reproduces the first two gates only. */
#ifndef TB_KEYS_IN_VM_CHAIN
#define TB_KEYS_IN_VM_CHAIN 0
#endif
/* Owner decision D5: 1 puts P3e's cover step back into the tick, as a safety net for stock children that appear outside
 * show and applyDashboardUpdate. 0 (default, the goal): cover only at show, at applyDashboardUpdate and at a page change. */
#ifndef TB_COVER_IN_TICK
#define TB_COVER_IN_TICK 0
#endif

/* The module's tail behind the stock BoardView (the module has no RAM of its own: link.ld refuses .data and .bss). Cloned from
 * the menu tail (navigation-runtime-v1/menu9.h): port_allocate_board pre-fills it, m8_hook_board_ctor checks the fill after the
 * stock constructor and arms it; every access goes through tb_tail, which is NULL unless armed. The canary comes first, so an
 * overrun from the stock object hits it first. */
typedef struct {
  uint32_t canary;              /* TB_TAIL_MAGIC ^ the board's address once armed; anything else means unarmed */
  void *root, *parent;          /* our 540x220 child of the stock root, and the stock root it was built under */
  void *timer;                  /* the tick; lives exactly as long as root (deleted from root's DELETE callback) */
  void *clock, *batt;           /* page 1's two labels that the tick updates */
  uint32_t page, sec, sig;      /* the page shown (0..2), the second of day shown, the data signature shown */
  int32_t level;                /* the battery level shown, -1 unknown */
} TBTail;
#define TB_TAIL_OFFSET ((TB_STOCK_BOARD_BYTES+_Alignof(TBTail)-1u)&~(_Alignof(TBTail)-1u))
#define TB_TAIL_END (TB_TAIL_OFFSET+sizeof(TBTail))
#if UINTPTR_MAX==0xffffffffu
_Static_assert(TB_TAIL_OFFSET==TB_STOCK_BOARD_BYTES&&sizeof(TBTail)==40&&TB_TAIL_END==TB_STOCK_BOARD_BYTES+40u,
               "32-bit target: 40-byte tail right after the stock BoardView (allocation 0x2e8 on 1.0.6.11, 0x2f0 on 1.0.7.22)");
#endif
#define TB_TAIL_MAGIC 0x54494f42u  /* "TIOB" */
#define TB_TAIL_FILL  0x5a17b0a7u  /* pre-fill written by port_allocate_board; never a canary the check accepts */
_Static_assert(TB_STOCK_BOARD_BYTES%4u==0u,"the fill and its check walk 32-bit words from the end of the stock object");

/* Read-only data the board shows, copied out of the stock DashboardManager snapshot (never written back). */
typedef struct {
  uint32_t todoN, schedN;
  char todo[TB_ROWS][TB_TXT], sched[TB_ROWS][TB_TXT];
} TBData;

/* Patch-site entry points (build-inputs.json edits; the stock_board_* trampolines are in trampolines.S). */
void *port_allocate_board(void);
void *m8_hook_board_ctor(void *board,uint32_t a,uint32_t b,uint32_t c,uint32_t d);
void m8_hook_board_show(void *board);
bool m8_hook_board_event(void *board,void *event);
void *m8_hook_board_apply(void *out,void *manager,uint32_t dirty,uint32_t layout,uint32_t data);
/* m8_hook_vm_event's chain entry (navigation-runtime-v1/nav_service.c); false unless TB_KEYS_IN_VM_CHAIN. */
bool tb_vm_event(void *event);
/* Pure readers of the stock data, host-tested in tests/board_emu_test.c (BOARD_PTR maps guest words there). */
void board_copy_string(const uint8_t *s,char *out,size_t cap);
uint32_t board_vec_count(const uint8_t *v,uint32_t stride);
void board_read_rows(const uint8_t *v,uint32_t stride,uint32_t count,char rows[][TB_TXT]);
uint32_t board_data_sig(const TBData *d);
void board_clock_text(char *out,uint32_t day_seconds);
void board_batt_text(char *out,int level);
uint32_t board_put_count(char *out,uint32_t k,const char *label,uint32_t n);
#endif
