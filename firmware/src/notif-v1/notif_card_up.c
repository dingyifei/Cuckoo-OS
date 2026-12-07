/* TMG23: the one shared predicate of the card features (decomp dirty/emu/tmg23-notif/paging DESIGN-R2.md rev 2.3.2,
   section 3; static evidence for every input is in that section's table). LVGL thread only.

   Order matters (section 3.1):
   - Stage 1 (tio_card_shown, notif_card_up.h) is five byte and word loads from the never-freed Notification singleton, with
     no call. It fails first with no card, between cards, and over a reply-bar or suggestion card.
   - Stage 2 is G, tb_guard_on() (board-emu-v2/tb_guard.c), read through notif_card_on() (notif_card.h): a walk of at most 512 LVGL timers to the board guard's timer,
     then its per-boot decision byte; no file, no allocation, no write. It runs only after stage 1 passes. G is the card
     features' off switch: it can only force stock. False before this boot's guard decision, on a tripped, off or failed
     boot, and in a tree without TIO_BOARD.
   - Stage 3 (every call into stock and every pointer chain) runs only when G is true. In tio_card_up_any that includes the
     walk for the encoder indev.
   Any input false, NULL or unreadable gives false, and false always means stock runs unchanged. */
#include "notif-v1/notif_card.h"   /* G: notif_card_on(), the card code's one G function (tb_guard_on under TIO_BOARD). It
                                      includes firmware_profile.h first and holds the one TIO_BOARD #error, so a host or
                                      other compile cannot read #if TIO_BOARD as 0 and build stock silently, and a profile
                                      without TIO_BOARD (main's) stops there. */
#include <stddef.h>
#include <string.h>
#include "notif-v1/notif_card_up.h"

extern bool focus_screen_on(void), native_wake_overlay(void), native_has_flag(void *obj, uint32_t flag);
extern void *tgr_indev_group(void *indev), *tgr_indev_next(void *indev);
extern unsigned tgr_indev_type(void *indev);
extern void *nav_monitors(void), *fm_system(void *monitors);
extern unsigned tgr_ota_status(void *system);
/* LVGL lv_group_get_focused (group) and lv_group_get_editing (group): link.ld rows (rebase table addLinkld). */
extern void *tio_lv_group_get_focused(void *group);
extern bool tio_lv_group_get_editing(void *group);
/* G, stage 2: the off switch. It can only force stock: false here means every caller runs stock unchanged. It is the
   card code's one G function, notif_card_on() (notif_card.h: tb_guard_on() under TIO_BOARD, false with TIO_BOARD 0),
   which the notification card's own sites (tmg23n(9): the layout's font, the geometry, the lift) read too, so the card's
   look and the knob features follow one decision (tests/card_gate_source_test.py rule 7). */
static bool guard(void)
{
  return notif_card_on();
}

static void *word_at(const uint8_t *base, uint32_t off)
{
  void *p;
  memcpy(&p, base + off, sizeof p);
  return p;
}

/* Stage 3: every call into stock and every pointer chain. Reached only after stage 1 and G. */
static bool card_rest(void *encoder)
{
  const uint8_t *p = tio_notif_page;
  if (!p || !encoder || !focus_screen_on()) return false;                                          /* I10 */
  const uint8_t *svc = word_at(p, TIO_STOCK_NOTIF_CARD_SERVICE);
  if (!svc || !word_at(svc, TIO_STOCK_NOTIF_SVC_DISPLAY_TIMER)) return false;                     /* I5 */
  void *obj = word_at(p, TIO_STOCK_NOTIF_CARD_OBJ), *g = tgr_indev_group(encoder);
  if (!obj || !g || tio_lv_group_get_focused(g) != obj || !tio_lv_group_get_editing(g)) return false;   /* I6 I7 I8 */
  void *root = word_at(p, TIO_STOCK_NOTIF_CARD_ROOT);                                               /* the card's parent */
  if (!root || native_has_flag(root, TIO_STOCK_OBJ_FLAG_HIDDEN)) return false;                     /* I9 */
  if (native_wake_overlay()) return false;                                                          /* I11 */
  void *m = nav_monitors(), *sys = m ? fm_system(m) : NULL;
  return sys && tgr_ota_status(sys) == 0;                                                           /* I12 */
}

bool tio_card_up(void *encoder)
{
  return tio_card_shown() && guard() && card_rest(encoder);
}

bool tio_card_up_any(void)
{
  return tio_card_shown() && guard() && card_rest(tio_indev_of_type(4u));   /* the indev walk comes after G */
}

bool tio_card_content_shown(void)
{
  const uint8_t *p = tio_notif_page;
  if (!p) return false;
  void *box = word_at(p, TIO_STOCK_NOTIF_CARD_CONTENT);
  return box && !native_has_flag(box, TIO_STOCK_OBJ_FLAG_HIDDEN);                                   /* V */
}

void *tio_indev_of_type(unsigned type)
{
  void *p = NULL;
  for (unsigned j = 0; j < 16; j++) {
    p = tgr_indev_next(p);
    if (!p) return NULL;
    if (tgr_indev_type(p) == type) return p;
  }
  return NULL;
}
