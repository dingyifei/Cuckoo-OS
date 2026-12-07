#ifndef NOTIF_CARD_H
#define NOTIF_CARD_H
#include <stdint.h>
#include "font-v1/font_abi.h"
/* TMG23: the notification card draws its text with the 24 px default-chain font (notif_card.c). */

/* The card's 24 px font: app_font_get(24, 0, 0, regular), or NULL when that request gives NULL or LVGL's built-in font,
   in which case the card keeps stock's 20 px font. */
const TFTFont *notif_card_font(void);

/* The target of 'Call site notif_label_font', in place of the label style function's long-mode call: the stock call
   with the same arguments first, then the label's font set to notif_card_font() when it is not NULL. */
void notif_card_long_mode(void *label, uint32_t mode);
#endif
