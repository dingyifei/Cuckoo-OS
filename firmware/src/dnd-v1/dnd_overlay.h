#ifndef DND_OVERLAY_H
#define DND_OVERLAY_H
/* TMG25: stock focus mode's full-screen overlay ("Do Not Disturb" on the glasses) in our art style and font
   (decomp dirty/tmg24-music: TMG25-DND-RESTYLE-SCOPE-20261214.md options (i) and (ii); owner decisions 8 to 10 of
   2026-12-14). Stock's own wording stays, in every language: no label's text is written here. The restyle applies only
   in a language whose every overlay label our pixel tables draw: en-US, zh-CN, es-ES, fr-FR and it-IT (owner ruling of
   2026-12-14, "hold restyle for those languages for now"); in any other language the overlay is stock's untouched.

   Two parts, three BL call sites ('Call site dnd_lottie' and 'Call site dnd_refresh_ensure' are edits of the rebase table,
   'Call site dnd_refresh_lang' is a build-inputs.json newOnly edit):
   - Art: 'Call site dnd_lottie', the overlay's lottie data load, goes to dnd_lottie_load. With the board guard on it
     hands stock our lottie (dnd_lottie.inc, made by tools/dnd_lottie.py from assets/dnd: our moon, a hold ring and the
     off form, greens only, 60x60, 30 fps, 90 frames, so the hold still takes 3 s) while the glasses' language is a
     covered one; otherwise stock's own.
   - Text and place: 'Call site dnd_refresh_ensure' and 'Call site dnd_refresh_lang', the two calls of the overlay's text
     refresh, go to dnd_refresh. It makes the stock call, then, only on an overlay whose lottie is ours, puts each label
     whose whole text our pixel tables draw in the 24 px default-chain font (our 12 px glyphs doubled, Latin and CJK), and
     every label in band B and the moon in band M.

   The guard and the language. The look is decided once per overlay lifetime, at the first successful lottie load, from the board guard's
   per-boot decision (tb_guard_on: false before the decision, about 30 s after a start, and on a tripped or off boot;
   false in a tree without the board) and the current language. An overlay made with the guard off or in an uncovered
   language keeps stock's art and text until stock deletes it (at the end of the off page), even if the guard decides on
   or the language changes meanwhile; the next overlay follows the guard and language of its own load. (When stock's pack
   load fails, stock keeps nothing and loads again at the next show, so the look is decided again then.) An overlay made
   ours keeps our art and places until it closes; if the language changes to an uncovered one while it is up, its labels
   keep the font stock's refresh sets (ours again after a change back). The guard is read only in dnd_lottie_load.

   What stays stock's: the root on the sys layer, its hidden flag and z-order (the PIN lock raises its cover over it, the
   board reads its hidden flag), the pages and when each is shown, the timers, the label texts, width (444 px, inside the
   core 40..500 when centred) and colour (0x00ff00, which is lens-full), the lottie's size and buffer, and when it plays.
   The release of the lottie data by name finds no cache entry for our pointer and frees nothing (the pack loader never
   saw it); our JSON is const in module flash and stock copies it into ThorVG (the data setter's copy flag is 1). */
#include <stdbool.h>
#include <stdint.h>
#include "firmware_profile.h"   /* TIO_BOARD, as in notif-v1/notif_card.h */
#include "common-v1/tio_ui.h"

#ifndef TIO_BOARD
#error "TIO_BOARD must be defined here (firmware_profile.h): without it the overlay guard compiles to stock silently"
#endif

/* LVGL's lv_align_t values the overlay uses (lv_obj_align's second argument). */
#define DND_LV_ALIGN_TOP_MID 2
#define DND_LV_ALIGN_CENTER 9

/* The sys layer is the whole 540x220 display; the overlay's pages fill it, and a page band is a row range of it (the
   PIN lock's cover uses the same rows, lock-v1/lock_view.h). A label is centred on band B's centre row: LVGL centres it
   with its height of the moment, so one or two lines of the 24 px font (line height 24) stay inside band B. */
#define DND_SCREEN_CY (TIO_MENU_H / 2)
#define DND_LINE_CY ((TIO_PAGE_M1 + TIO_PAGE_B1) / 2)
#define DND_LINE_DY (DND_LINE_CY - DND_SCREEN_CY)
#define DND_FONT_PX TIO_FONT_TITLE                  /* lens-title: tft_page_font(24) */
#define DND_LINES_MAX 2                             /* two wrapped lines fit band B; a third would not */
_Static_assert(DND_FONT_PX == 24, "the overlay text is the 24 px default-chain font (owner decision 9)");
_Static_assert(DND_LINE_CY - DND_LINES_MAX * DND_FONT_PX / 2 >= TIO_PAGE_M1 &&
               DND_LINE_CY + DND_LINES_MAX * DND_FONT_PX / 2 <= TIO_PAGE_B1, "two 24 px lines centred on band B stay in band B");
_Static_assert(DND_LINE_CY - (DND_LINES_MAX + 1) * DND_FONT_PX / 2 < TIO_PAGE_M1, "DND_LINES_MAX is band B's limit");

/* The lottie object: stock sizes it 60x60, the art canvas (assets/dnd, checked by tests/dnd_lottie_test.py). Its box is
   centred on band M's centre row; the drawn ring (radius 25.0 px, stroke 2.6 px, centred on the canvas) then spans rows
   3.7 to 56.3 of the canvas, inside band M. Tenths of a pixel keep the check integer. */
#define DND_LOTTIE_PX 60
#define DND_LOTTIE_Y ((TIO_PAGE_T1 + TIO_PAGE_M1) / 2 - DND_LOTTIE_PX / 2)
#define DND_RING_R_X10 250
#define DND_RING_STROKE_X10 26
_Static_assert(DND_LOTTIE_Y * 10 + DND_LOTTIE_PX * 5 - DND_RING_R_X10 - DND_RING_STROKE_X10 / 2 >= TIO_PAGE_T1 * 10 &&
               DND_LOTTIE_Y * 10 + DND_LOTTIE_PX * 5 + DND_RING_R_X10 + DND_RING_STROKE_X10 / 2 <= TIO_PAGE_M1 * 10,
               "the ring's ink lies inside band M");

/* The target of 'Call site dnd_lottie' (the overlay's lottie data load), in place of stock_pack_load (name, size). Guard
   on: *size = the JSON's length plus its NUL, as the pack loader counts, and our JSON is returned (name is not read).
   Guard off, undecided or no board, or a language other than en-US, zh-CN, es-ES, fr-FR and it-IT (or none):
   stock_pack_load(name, size) and its result, untouched. LVGL thread (the overlay's). */
const void *dnd_lottie_load(const char *name, uint32_t *size);

/* The target of 'Call site dnd_refresh_ensure' and 'Call site dnd_refresh_lang', in place of stock_dnd_refresh (view).
   stock_dnd_refresh(view) first, always. Then nothing more unless view is non-NULL and its lottie data is ours. On our
   overlay, for each of the six labels that exists: the 24 px default-chain font when the current language is a covered
   one and every code point of the label's current text is drawn by the module's pixel tables (font-v1
   tft_text_covered; in a covered language every stock label is, tests/dnd_coverage_test.py), else stock's font as the
   stock call just set it; then centred on band B's centre row. Then the lottie object, when it exists, at the top centre of band M. Idempotent:
   the same calls with the same values on every run. LVGL thread. */
void dnd_refresh(void *view);

/* Whether this overlay view's look is ours: its lottie data pointer is our JSON (read only; false for NULL). */
bool dnd_overlay_ours(const void *view);
#endif
