#ifndef NOTIF_CARD_H
#define NOTIF_CARD_H
#include <stdint.h>
#include "font-v1/font_abi.h"
/* TMG23: the notification card draws and measures its text with a card-only 16 px font (notif_card.c). */

/* The card's 16 px font: made at the first call (font-v1 tft_card16_font_new) and kept in the lock's heap state for the
   rest of the boot, so every later call returns the same font. NULL when there is no lock state, the font could not be
   made (no built-in callbacks, heap out) or was not made yet for those reasons; the card then keeps stock's 20 px font.
   LVGL thread only. */
const TFTFont *notif_card_font(void);

/* The target of 'Call site notif_label_font', in place of the label style function's long-mode call: the stock call
   with the same arguments first, then the label's font set to notif_card_font() when it is not NULL. */
void notif_card_long_mode(void *label, uint32_t mode);

/* The target of 'Call site notif_layout_font' (notif_card_thunk.S), in place of the card layout's layout pass on its
   page root: the stock call with the same argument and the same result, and the layout's measuring font, held in the
   caller's r6, set to notif_card_font() when it is not NULL. Not callable from C. */
void notif_card_layout_thunk(void *root);
#endif
