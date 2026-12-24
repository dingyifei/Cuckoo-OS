#ifndef NOTIF_CARD_UP_H
#define NOTIF_CARD_UP_H
/* Is a plain notification card up, and does
   it own the knob? One test for the knob paging callback (notif_scroll.c), the wheel hold (lock-v1 wheel_read_open) and the
   remote's inject (global-remote-v1). LVGL thread only: every caller runs on it, and a caller off that
   thread must get onto it first (tb_guard_allow makes its block findable before it stores the decision).

   This header also holds the card features' one test switch, TIO_HOLD_FAULT_TEST: its default 0 and both
   #error fences, defined nowhere else (tests/board_release_switches_test.py). Every file that tests the switch includes
   this header. */
#include <stdbool.h>
#include <stdint.h>
#include "stock_layout.h"

/* The card features' test switch (emulator proof runs only): 1 = a fault in the wheel hold's held branch, 2 = a fault in
   the paging callback right after its gate, 3 = a fault in the notification card's layout font site right after G reads
   true (notif_card.c notif_card_measure_font). Each is a log line, then a read of address 0x10 (a MemManage fault). */
#ifndef TIO_HOLD_FAULT_TEST
#define TIO_HOLD_FAULT_TEST 0
#endif
#if TIO_HOLD_FAULT_TEST && !TIO_EMU_ONLY
#error "TIO_HOLD_FAULT_TEST is an emulator test switch: refused unless the tree is emuOnly"
#endif
#if TIO_HOLD_FAULT_TEST != 0 && TIO_HOLD_FAULT_TEST != 1 && TIO_HOLD_FAULT_TEST != 2 && TIO_HOLD_FAULT_TEST != 3
#error "TIO_HOLD_FAULT_TEST is 0, 1, 2 or 3"
#endif

/* The Notification singleton (a 0x3a0-byte heap object on 1.0.6.11, 0x5dc on 1.0.7.22, the card's page): RAM word written only by getInstance, after the
   constructor, with the object or NULL; never freed or replaced (link.ld row, rebase table addLinkld RAM). */
extern void *volatile tio_notif_page;

/* Stage 1, loads only, no call: a shown kind-1 card with no reply bar. */
static inline bool tio_card_shown(void)
{
  const uint8_t *p = tio_notif_page;
  if (!p) return false;                                                                           /* no page object */
  if (!p[TIO_STOCK_NOTIF_CARD_VALID] || p[TIO_STOCK_NOTIF_CARD_KIND] != 1u) return false;         /* no item, or not kind 1 */
  return p[TIO_STOCK_NOTIF_CARD_SHOWN] && !p[TIO_STOCK_NOTIF_CARD_REPLY];                         /* shown, no reply bar */
}

/* A card of any kind stands on the display: a message with or without the reply bar, a suggestion, a Muse card, with the
   board guard on or off. For the pages of ours behind it (menu10.c, music_service.c, nav_service.c), which must leave the
   knob and the panel to it. Loads only, native_has_flag's included (one load of the object's flags); on the LVGL thread,
   as the root is an LVGL object.
   The item is not looked at: stock empties the page's copy (CARD_VALID) as the slide-out begins and clears CARD_SHOWN only
   at its end, right after it hides the root. The root is looked at as well, so a CARD_SHOWN left set over a hidden root is
   no card. Not a test for who owns the knob: that is tio_card_up. */
extern bool native_has_flag(void *obj, uint32_t flag);
static inline bool tio_card_on_screen(void)
{
  const uint8_t *p = tio_notif_page;
  void *root;
  if (!p || !p[TIO_STOCK_NOTIF_CARD_SHOWN]) return false;
  __builtin_memcpy(&root, p + TIO_STOCK_NOTIF_CARD_ROOT, sizeof root);
  return root && !native_has_flag(root, TIO_STOCK_OBJ_FLAG_HIDDEN);
}

/* Stage 1, then the off switch G (tb_guard_on: the board guard's per-boot decision), then every other input (the screen,
   the display timer, focus and editing, the page root shown, no wake overlay, no OTA). False means stock runs unchanged.
   tio_card_up: the caller has the encoder indev (the wheel hold, the remote). tio_card_up_any: the same test, finding the
   encoder indev itself after G (the paging callback). */
bool tio_card_up(void *encoder);
bool tio_card_up_any(void);
/* V: the card's content container is shown (the fill hides it for kind != 1 and for smartflight). The paging callback
   only (a smartflight card is held, never paged). Call after tio_card_up_any. */
bool tio_card_content_shown(void);
/* The first LVGL input device of this type (4 = the encoder), as the remote's device() finds it: at most 16 steps. */
void *tio_indev_of_type(unsigned type);
#endif
