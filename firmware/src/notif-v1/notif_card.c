/* TMG23: the notification card at 16 px (decomp dirty/emu/tmg23-notif: static/STATIC.md, design/DESIGN.md, size16/SIZE16.md;
   build lane u16), under the board guard (paging/CARD-GUARD.md).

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

   The guard (CARD-GUARD.md; the manager's ruling: "guard tripped or off = TMG22 behaviour for everything TMG23 adds, the
   card's look included"). G = notif_card_on() (notif_card.h), the board guard's per-boot decision. A fault in card
   drawing that comes with a notification soon after every boot would otherwise repeat on a tripped boot too, with
   nothing switching the card back. With G false every card site makes stock's call alone and writes nothing, so a
   tripped, off or pre-decision boot draws TMG22's card.

   Two stock calls are retargeted, both inside card-only functions:
   - 'Call site notif_label_font': the label style function's long-mode call (DOT), which runs once for each of the four
     labels when the card is built (the function's four callers are all in the card build, which runs once per card
     object). It goes to notif_card_long_mode, which makes that stock call and nothing else. (Until the guard, it also set
     the label's font; a font chosen there is chosen once per card object, so a card built before the guard's decision
     would have kept stock's font all boot. The font moved to the layout's call below.)
   - 'Call site notif_layout_font': the card layout's layout pass on its page root, which comes after the layout has
     loaded its measuring font (the 20 px font) into r6 and before r6 is first read; r4 holds the page there. It goes to
     notif_card_layout_thunk (notif_card_thunk.S), which makes that stock call, then sets r6 to
     notif_card_measure_font(page, r6). That function reads G once and from that one read sets both the measuring font it
     returns and the four labels' font, before the body measure and both header widths read r6; nothing else sets those
     labels' font after the build. So at every draw the labels hold the font the last layout measured with, in all four
     combinations of G and "the card font exists". The layout runs at every show (show_item's fill) and at a language
     change. The register contract was read on the stock bytes of the layout (tests/notif_card_image_test.py pins them).

   The card font (the boot-loop rules of TMG21; decomp si/recovery-tmg21):
   - It is made at the first layout pass with G true, on the LVGL thread; never at boot and never on a boot whose guard
     is off. It is a heap lv_font_t that no font chain holds and no stock font falls back into; only the card's four labels
     (their text style) and the layout's r6 ever point at it. Its bitmap callback is the module's NULL-buffer-safe one.
   - Where it lives: the module has no .data or .bss, so its pointer is kept in the lock's heap state (LockCtl, lock-v1),
     next to the charge hold that battery-v1 keeps there for the same reason: the lock finds that block again with no
     allocation (stock's input-interceptor list head, then the timer list). An LVGL timer of our own, the pattern
     focus-v1 uses, was not taken: stock's lv_timer_create asserts when its allocation fails.
   - It is kept for the rest of the boot and never freed: the card's labels outlive any one notification (the card is
     built once per page root and refilled for every item), the language callback re-runs the layout at any time, and
     the font must outlive every label that points at it. One 36-byte block per boot; a second card, a rebuilt page root
     and the layout all get the same font, so nothing can point at freed memory.
   - Fallback: when there is no lock state, the built-in font has no callbacks or the heap is out, the labels and the
     measure get stock's 20 px font (the pointer they already hold, so no new style property) and the card is stock's; the
     next pass tries again. A heap failure gives NULL and nothing else (lv_malloc does not assert). A code point the table
     lacks (emoji, a hanzi outside the list) falls through to the first stock font of the 20 px default chain
     (font_test.c tft_card16_fallback).

   The look moves in one pass (CARD-GUARD.md check (d)): the geometry, pitch 18 and the lift (notif_geom.c) apply only
   when G is true and this card's labels already carry the card font (notif_card_font_on), so an align step that runs
   after the decision but before the card's next layout (an onShow re-show of an item laid out before the decision) keeps
   stock, and the next layout pass moves the font and the look together. */
#include "notif-v1/notif_card.h"
#include "notif-v1/notif_card_up.h"   /* TIO_HOLD_FAULT_TEST (its default and emuOnly fence): fault point 3 below */
#include "notif-v1/notif_stock.h"
#include "notif-v1/notif_page.h"
#include "font-v1/font_test.h"

/* lock-v1/lock_native.c: the card font's slot in the lock's heap state, UI thread; NULL before the lock exists. */
extern const void **lock_card_font_slot(void);
#if TIO_HOLD_FAULT_TEST == 3
extern void native_log(unsigned, unsigned, unsigned, unsigned, const char *, ...);
#endif

enum {
  PAGE_TITLE = NOTIF_PAGE_TITLE,         /* the card's four text labels in the stock page (the label style function's four */
  PAGE_SUBTITLE = NOTIF_PAGE_SUBTITLE,   /* callers in the card build store them here; the layout reads them from here); */
  PAGE_APPNAME = NOTIF_PAGE_APPNAME,     /* notif_geom.c names the same fields; the offsets are stock_layout.h's, */
  PAGE_BODY = NOTIF_PAGE_BODY,           /* through notif_page.h */
};
#define SEL_MAIN 0u               /* selector 0 (main part, default state), as stock's own font call */
#define PART_MAIN 0u              /* the part stock's getter is asked for: main (it adds the label's state itself) */
#define STYLE_TEXT_FONT 0x5au     /* the text_font style property: the value the setter menu_text_font passes to
                                     lv_obj_set_local_style_prop (tests/notif_card_image_test.py pins it) */
static const uint32_t labels[] = {PAGE_APPNAME, PAGE_TITLE, PAGE_SUBTITLE, PAGE_BODY};

/* a pointer field of the stock page: a 32-bit word (the glasses' pointers; the fields are 4 bytes apart) */
static void *field(const uint8_t *page, uint32_t off)
{
  return (void *)(uintptr_t)*(const uint32_t *)(const void *)(page + off);
}

const TFTFont *notif_card_font(void)
{
  const void **slot = lock_card_font_slot();
  if (!slot) return NULL;
  if (!*slot) *slot = tft_card16_font_new();   /* the first card; NULL again when it could not be made */
  return *slot;
}

/* TMG24: the music page's two 16 px rows (music-runtime-v1/music_service.c rows_font). G read once: true gives the card font, made here
   if no card made it yet (the same slot, so the card and the page share the one font kept for the boot); false gives NULL and the page
   keeps stock's 16 px font. Nothing else is written. */
const TFTFont *notif_card_font_guarded(void)
{
  return notif_card_on() ? notif_card_font() : NULL;
}

void notif_card_long_mode(void *label, uint32_t mode)
{
  tio_lv_label_set_long_mode(label, mode);   /* stock's call alone: no font here (see the file comment) */
}

const TFTFont *notif_card_measure_font(const uint8_t *page, const TFTFont *stock)
{
  if (!page) return stock;
  void *l[sizeof labels / sizeof labels[0]];
  int any = 0;
  for (unsigned i = 0; i < sizeof labels / sizeof labels[0]; i++) any |= (l[i] = field(page, labels[i])) != NULL;
  if (!any) return stock;                    /* the loads first: no label, no G read and nothing written */
  const TFTFont *f = NULL;
  if (notif_card_on()) {                     /* G, read once: it decides r6 and the labels together */
#if TIO_HOLD_FAULT_TEST == 3
    native_log(1, 0, 0, 0, "[TurboCard] test fault");
    (void)*(volatile uint32_t *)(uintptr_t)0x10u;   /* emulator proof run only (notif_card_up.h): Gfault-card */
#endif
    f = notif_card_font();                   /* made at the first G-true pass; kept for the boot */
    if (!f) f = stock;                       /* not made: the labels and the measure keep stock's font */
  } else {
    const void **slot = lock_card_font_slot();   /* G false: write only if a card font exists (the cap; section 2) */
    if (slot && *slot) f = stock;
  }
  if (!f) return stock;                      /* G false and no card font this boot: nothing written, TMG22's pass */
  for (unsigned i = 0; i < sizeof labels / sizeof labels[0]; i++)
    if (l[i]) menu_text_font(l[i], (void *)f, SEL_MAIN);
  return f;
}

int notif_card_font_made(void)
{
  const void **slot = lock_card_font_slot();
  return slot && *slot;
}

int notif_card_font_on(const uint8_t *page)
{
  if (!page) return 0;
  const void **slot = lock_card_font_slot();
  const void *f = slot ? *slot : NULL;
  if (!f) return 0;                          /* no card font this boot: no label can carry it */
  int any = 0;
  for (unsigned i = 0; i < sizeof labels / sizeof labels[0]; i++) {
    void *l = field(page, labels[i]);
    if (!l) continue;                        /* a NULL label is never passed to the getter (it asserts on NULL) */
    any = 1;
    if (tio_lv_obj_get_style_prop(l, PART_MAIN, STYLE_TEXT_FONT) != f) return 0;
  }
  return any;
}
