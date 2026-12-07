#ifndef NOTIF_STOCK_H
#define NOTIF_STOCK_H
/* Stock 1.0.6.11 functions the notification card hook (notif-v1) calls. tio_lv_label_set_long_mode is a link.ld symbol
   that entered the tree through the rebase table (REVIEWED_UNIVERSE_CHANGES addLinkld in tools/rebase_derive.py, with its
   1.0.5.12 counterpart); menu_text_font is the text_font setter the menu and navigation code already bind. Static
   evidence only (decomp dirty/emu/tmg23-notif static/STATIC.md and design/DESIGN.md); nothing here was checked on a
   device. The fonts come from font-v1/font_stock.h (app_font_get, tio_lv_font_builtin). */
#include <stdint.h>

/* lv_label_set_long_mode (label, mode): stops the label's scroll animations, stores the mode and refreshes the text.
   The card's label style function calls it once per label with mode 1 (DOT): that call is 'Call site notif_label_font'.
   The address is the one link.ld also names dc_text_mode; it has a name of its own here because a call site's callee
   must be a reviewed addLinkld row. */
extern void tio_lv_label_set_long_mode(void *label, uint32_t mode);

/* lv_obj_set_style_text_font (obj, font, selector), the setter stock's label style function itself calls for the card's
   20 px font. */
extern void menu_text_font(void *obj, void *font, uint32_t selector);
#endif
