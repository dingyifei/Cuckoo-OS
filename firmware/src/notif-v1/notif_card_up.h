#ifndef NOTIF_CARD_UP_H
#define NOTIF_CARD_UP_H
/* TMG23 (decomp dirty/emu/tmg23-notif/paging DESIGN-R2.md rev 2.3.2, section 3): is a plain notification card up, and does
   it own the knob? One test for the knob paging callback (notif_scroll.c), the wheel hold (lock-v1 wheel_read_open) and the
   remote's inject (global-remote-v1). LVGL thread only: every caller runs on it (section 7.1), and a caller off that
   thread needs the board lane first (tb_guard_allow makes its block findable before it stores the decision).

   This header also holds the card features' one test switch, TIO_HOLD_FAULT_TEST (section 7.2): its default 0 and both
   #error fences, defined nowhere else (tests/board_release_switches_test.py). Every file that tests the switch includes
   this header. */
#include <stdbool.h>
#include <stdint.h>
#include "stock_layout.h"

/* The card features' test switch (emulator proof runs only): 1 = a fault in the wheel hold's held branch, 2 = a fault in
   the paging callback right after its gate, 3 = a fault in the notification card's layout font site right after G reads
   true (notif_card.c notif_card_measure_font; tmg23n(9)'s Gfault-card run, decomp dirty/emu/tmg23-notif/paging
   CARD-GUARD.md sections 4 and 5). Each is a log line, then a read of address 0x10, TMG21's MemManage. */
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

/* Stage 1, loads only, no call: a shown kind-1 card with no reply bar (inputs I1, I2, I3, I4, I13). */
static inline bool tio_card_shown(void)
{
  const uint8_t *p = tio_notif_page;
  if (!p) return false;                                                                           /* I1 */
  if (!p[TIO_STOCK_NOTIF_CARD_VALID] || p[TIO_STOCK_NOTIF_CARD_KIND] != 1u) return false;         /* I2 I3 */
  return p[TIO_STOCK_NOTIF_CARD_SHOWN] && !p[TIO_STOCK_NOTIF_CARD_REPLY];                         /* I4 I13 */
}

/* Stage 1, then the off switch G (tb_guard_on: the board guard's per-boot decision), then every other input (the screen,
   the display timer, focus and editing, the page root shown, no wake overlay, no OTA). False means stock runs unchanged.
   tio_card_up: the caller has the encoder indev (the wheel hold, the remote). tio_card_up_any: the same test, finding the
   encoder indev itself after G (the paging callback). */
bool tio_card_up(void *encoder);
bool tio_card_up_any(void);
/* V: the card's content container is shown (the fill hides it for kind != 1 and for smartflight). The paging callback
   only (owner answer 2: a smartflight card is held, never paged). Call after tio_card_up_any. */
bool tio_card_content_shown(void);
/* The first LVGL input device of this type (4 = the encoder), as the remote's device() finds it: at most 16 steps. */
void *tio_indev_of_type(unsigned type);
#endif
