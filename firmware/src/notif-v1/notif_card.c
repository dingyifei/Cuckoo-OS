/* TMG23: the notification card at 24 px (decomp dirty/emu/tmg23-notif: static/STATIC.md, design/DESIGN.md layout A).

   TMG22 put 12 px pixel tables ahead of Roboto on the 20 px default-chain font. The card asks for that font for its four
   text labels (app name, subtitle, title, body) and measures with it, so on TMG22 it draws 12 px text in rows sized
   for 26 px: two lines per header row and five in a three-line body. Here the card draws with the 24 px default-chain
   font instead, TMG22's doubled tables (lat24, then cjk24, then stock Roboto 24). Nothing else changes: no font object,
   fallback, callback or global is written, and every other caller of every font sees what it sees on TMG22.

   Why the card stays inside its box (DESIGN.md section 4). The layout floors every row at 26 px (the line height of the
   measuring font, at least 26), so with a 24 px font the card's geometry is exactly stock's: a 26 px header row holds
   one 24 px line, and a body of n lines (32n - 6 px, pitch 30) holds exactly n, and DOT long mode cuts the rest with
   "...". The layout still measures with the 20 px font (the 12 px tables), so it gives the body about half the lines a
   short or medium text needs at 24 px: the body is cut early, never drawn past its box.

   One stock call is retargeted, inside a card-only function:
   - 'Call site notif_label_font': the label style function's long-mode call (DOT), which runs once for each of the four
     labels when the card is built (the function's four callers are all in the card build). It goes to
     notif_card_long_mode, which makes that stock call, then sets the label's text_font to the 24 px font. The style
     function set the 20 px font a few calls earlier, so the 24 px font replaces it; the label's text is set after it.
     The earlier calls of the style function (its font request, its text_font and line-space calls) are not used,
     because their call-site windows do not pair between the two stock bases under both rebase tools' rules.

   Fallback: when app_font_get gives NULL or LVGL's built-in font, nothing is set and the card is stock's (the labels
   keep the 20 px font). app_font_get(24, 0, 0, regular) takes the getter's default-chain branch, the same font as the
   regular 24 px request stock itself makes for the card's flight widget when it creates the card; it takes no lock
   (LVGL thread, like the card). */
#include "notif-v1/notif_card.h"
#include "notif-v1/notif_stock.h"

const TFTFont *notif_card_font(void)
{
  const TFTFont *f = app_font_get(TIO_STOCK_FONT_SIZE_TITLE, 0, 0, TIO_STOCK_FONT_STYLE_REGULAR);
  if (!f || f == &tio_lv_font_builtin) return NULL;
  return f;
}

void notif_card_long_mode(void *label, uint32_t mode)
{
  tio_lv_label_set_long_mode(label, mode);
  const TFTFont *f = notif_card_font();
  if (f) menu_text_font(label, (void *)f, 0);   /* selector 0 (main part, default state), as stock's own font call */
}
