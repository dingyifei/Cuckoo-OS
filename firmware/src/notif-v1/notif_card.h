#ifndef NOTIF_CARD_H
#define NOTIF_CARD_H
#include <stdbool.h>
#include <stdint.h>
#include "firmware_profile.h"   /* TIO_BOARD. build.py force-includes it in firmware builds; it is included here too so that
                                   a host or other compile cannot read #if TIO_BOARD as 0 and build the card as stock
                                   silently. A profile without TIO_BOARD (main's) stops at the #error below. */
#include "font-v1/font_abi.h"
/* TMG23: the notification card draws and measures its text with a card-only 16 px font (notif_card.c), and every TMG23
   card value (the 16 px font, the geometry, pitch 18, the 6 px lift) is applied only on a boot whose board guard is on
   (notif_card_on). With the guard off or not decided yet, each card site makes stock's call alone and writes nothing:
   the card is TMG22's. */
#ifndef TIO_BOARD
#error "TIO_BOARD must be defined here (firmware_profile.h): without it the card guard compiles to stock silently"
#endif

#if TIO_BOARD
extern bool tb_guard_on(void);   /* board-emu-v2/tb_guard.c: this boot's guard decision exists and is on */
#endif
/* G, the card's off switch: the board guard's per-boot decision (tb_guard_on: a walk of at most 512 LVGL timers to the
   guard's timer, then two loads; no file, no allocation). False before this boot's decision (about 29.5 s into an
   emulator boot), on a tripped, off or failed boot, and in a tree without the board (TIO_BOARD 0). It can only force
   stock: every card site tests it after its stock call and its loads, and writes nothing of TMG23's when it is false. It
   cannot go from true to false within a boot except at the guard walk's 512-timer cap (decomp dirty/emu/tmg23-notif/paging
   CARD-GUARD.md section 2). LVGL thread only: tb_guard_allow makes its block findable before it stores the decision, so a
   caller off that thread could read "on" too early. Every caller is a card site inside stock's Notification page
   functions, or notif_card_font_guarded, called only from the music page's rows_font when the page is built
   (music_service.c enter, from the launcher message handler or a menu key event); all of these run on the LVGL thread. */
static inline bool notif_card_on(void)
{
#if TIO_BOARD
  return tb_guard_on();
#else
  return false;   /* no board guard in this tree: the card is stock */
#endif
}

/* The card's 16 px font: made at the first call (font-v1 tft_card16_font_new) and kept in the lock's heap state for the
   rest of the boot, so every later call returns the same font. NULL when there is no lock state, the font could not be
   made (no built-in callbacks, heap out) or was not made yet for those reasons; the card then keeps stock's 20 px font.
   Called only by notif_card_measure_font and notif_card_font_guarded, each after G read true. LVGL thread only. */
const TFTFont *notif_card_font(void);

/* TMG24: the music page's next-lyric and track rows (music-runtime-v1/music_service.c) in the card font. G true: notif_card_font() (made
   here when the page opens before any card this boot; NULL when it cannot be made); G false: NULL, nothing made or written. The page then
   keeps stock's 16 px font. LVGL thread only (the music page is built on it). */
const TFTFont *notif_card_font_guarded(void);

/* The target of 'Call site notif_label_font', in place of the label style function's long-mode call: the stock call with
   the same arguments, and nothing else. The labels' font is set at every layout pass by notif_card_measure_font, from the
   same G read that sets the layout's measuring font, so measure and draw agree on every show. */
void notif_card_long_mode(void *label, uint32_t mode);

/* Called by notif_card_layout_thunk after the stock layout pass on the page root, with the card's page (the layout's r4)
   and the layout's measuring font (its r6, stock's 20 px default-chain font); returns the font the layout measures with
   from here on (the thunk puts it in r6). One G read decides both outputs:
   - G true: the card font (made here at the first such pass), or stock's font when it cannot be made; the four text
     labels (app name, title, subtitle, body) that exist get the same font;
   - G false and no card font made this boot (a tripped, off or pre-decision boot): stock's font, and nothing is written;
   - G false with a card font made earlier this boot (only past the guard walk's cap): stock's font, set on the labels too.
   A NULL page, or a page with none of the four labels, gives stock's font with no G read and no write. */
const TFTFont *notif_card_measure_font(const uint8_t *page, const TFTFont *stock);

/* Whether this card's text labels carry the card font: the font exists, at least one of the four labels exists, and every
   one that exists has it as its text font (main part, as stock's getter reads it). The geometry, pitch 18 and the lift
   apply only then, so the card's look moves from stock to TMG23 in the one layout pass that sets the font
   (notif_card_measure_font), never half: an align step after the guard's decision but before this card's next layout
   keeps stock. Read only: one lock lookup with no allocation, then stock's lv_obj_get_style_prop on each label that
   exists, stopping at the first label without the card font. Call it after G. 0 for a NULL page.
   Cost per call, on top of G: the lock lookup (normally its head node, a few loads; at most a 64-node list walk and the
   512-step timer scan, as the lock's card-font slot lookup in lock-v1) and at most 4 getter calls. Each getter call scans the label's own style
   array only: stock's label style function gives each of the four labels a local text font at the build, so the getter
   finds one on the label itself and does not walk the parents. With G false the function is not called. */
int notif_card_font_on(const uint8_t *page);

/* TMG24 F2 (notif_geom.c took_geometry): whether this boot has made the card font, i.e. a G-true layout pass ran or the music page opened
   with G true (notif_card_font_guarded; took_geometry then still needs the icon's opa 0x77, which only a geometry card has). One slot
   lookup (the lock's heap state, UI thread), read only: no font is made and nothing is written. 0 with no lock state. */
int notif_card_font_made(void);

/* The target of 'Call site notif_layout_font' (notif_card_thunk.S), in place of the card layout's layout pass on its
   page root: the stock call with the same argument, then r6 = notif_card_measure_font(page = r4, stock = r6). Not
   callable from C. */
void notif_card_layout_thunk(void *root);
#endif
