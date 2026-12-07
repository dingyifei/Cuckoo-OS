/* TMG23: the notification card at 16 px (decomp dirty/emu/tmg23-notif: static/STATIC.md, design/DESIGN.md, size16/SIZE16.md;
   build lane u16).

   TMG22 put 12 px pixel tables ahead of Roboto on the 20 px default-chain font. The card asks for that font for its four
   text labels (app name, subtitle, title, body) and measures with it, so on TMG22 it draws 12 px text in rows sized
   for 26 px: two lines per header row and five in a three-line body. Here the card draws and measures with a card-only
   16 px font, turbo-px16, derived from GNU Unifont 18.0.02 (font-v1 tft_card16_font_new; table in font16_tables.inc, line height 18). Every other
   caller of every font sees what it sees on TMG22.

   Why the card stays inside its box (SIZE16.md section 1, floor 26). The layout floors every row at 26 px (the line
   height of the measuring font, at least 26), so with an 18 px line the card's geometry is exactly stock's: a 26 px
   header row holds one line (DOT puts the dots on line 0: 26 < 2 * 18), and a body of n stock lines (32n - 6 px) holds
   floor(32n / 24) lines of pitch 24 (line space 6), the last of which ends inside the box. The layout measures the body
   with the same font, so the line count it gives the body box is computed with the label's own glyph widths, and DOT
   cuts the rest with "...". Header widths are measured with it too.

   Two stock calls are retargeted, both inside card-only functions:
   - 'Call site notif_label_font': the label style function's long-mode call (DOT), which runs once for each of the four
     labels when the card is built (the function's four callers are all in the card build). It goes to
     notif_card_long_mode, which makes that stock call, then sets the label's text_font to the card font. The style
     function set the 20 px font a few calls earlier, so the card font replaces it; the label's text is set after it.
   - 'Call site notif_layout_font': the card layout's layout pass on its page root, which comes after the layout has
     loaded its measuring font (the 20 px font) into r6 and before r6 is first read. It goes to notif_card_layout_thunk
     (notif_card_thunk.S), which makes that stock call, then sets r6 to the card font. The register contract was read
     on the stock bytes of the layout (tests/notif_card_image_test.py pins them).

   The card font (the boot-loop rules of TMG21; decomp si/recovery-tmg21):
   - It is made at the first card, by the first of these two calls that runs, on the LVGL thread; never at boot. It is a
     heap lv_font_t that no font chain holds and no stock font falls back into; only the card's four labels (their text
     style) and the layout's r6 ever point at it. Its bitmap callback is the module's NULL-buffer-safe one.
   - Where it lives: the module has no .data or .bss, so its pointer is kept in the lock's heap state (LockCtl, lock-v1),
     next to the charge hold that battery-v1 keeps there for the same reason: the lock finds that block again with no
     allocation (stock's input-interceptor list head, then the timer list). An LVGL timer of our own, the pattern
     focus-v1 uses, was not taken: stock's lv_timer_create asserts when its allocation fails.
   - It is kept for the rest of the boot and never freed: the card's labels outlive any one notification (the card is
     built once per page root and refilled for every item), the language callback re-runs the layout at any time, and
     the font must outlive every label that points at it. One 36-byte block per boot; a second card, a rebuilt page root
     and the layout all get the same font, so nothing can point at freed memory.
   - Fallback: when there is no lock state, the built-in font has no callbacks or the heap is out, nothing is set and the
     card is stock's (the labels and the measure keep the 20 px font); the next call tries again. A heap failure gives
     NULL and nothing else (lv_malloc does not assert). A code point the table lacks (emoji, a hanzi outside the list)
     falls through to the first stock font of the 20 px default chain (font_test.c tft_card16_fallback). */
#include "notif-v1/notif_card.h"
#include "notif-v1/notif_stock.h"
#include "font-v1/font_test.h"

/* lock-v1/lock_native.c: the card font's slot in the lock's heap state, UI thread; NULL before the lock exists. */
extern const void **lock_card_font_slot(void);

const TFTFont *notif_card_font(void)
{
  const void **slot = lock_card_font_slot();
  if (!slot) return NULL;
  if (!*slot) *slot = tft_card16_font_new();   /* the first card; NULL again when it could not be made */
  return *slot;
}

void notif_card_long_mode(void *label, uint32_t mode)
{
  tio_lv_label_set_long_mode(label, mode);
  const TFTFont *f = notif_card_font();
  if (f) menu_text_font(label, (void *)f, 0);   /* selector 0 (main part, default state), as stock's own font call */
}
