#ifndef TFT_FONT_STOCK_H
#define TFT_FONT_STOCK_H
/* Stock functions and data font test 1 (font-v1) calls or reads. Each name is a link.ld symbol that entered the
   tree through the rebase table (REVIEWED_UNIVERSE_CHANGES addLinkld in tools/rebase_derive.py). Static evidence only
   (decomp si/future-surveys/font-test-1/SITES.md and ABI.md, 05b-font-firmware-fit.md, 09a-latin-routing.md; for
   1.0.7.22, port-1 font-v1 PORT.md: the four functions below are the same instructions on
   both bases once branch targets and literal addresses are masked); nothing here was checked on a device. */
#include <stddef.h>

typedef struct TFTFont TFTFont;

/* The glyph preloader's state reset (gap_1079ddcc): takes no arguments, clears the preloader's counters and stamps the
   tick. Its one call, in the preloader start (lv_rayneo_fonts_preload_batch), is the patched call site 'Call site
   font_preload'. It runs once per boot. On 1.0.6.11 the preloader start's one caller is the end of the font manager's
   init. On 1.0.7.22 the init instead registers a one-shot callback for the first rendered frame on the default display;
   that callback removes itself and schedules the preloader start through LVGL's async call (LVGL thread). So the reset,
   and the shim with it, runs after the first frame, and does not run at all when there is no display or the callback or
   the async call cannot be set up (stock then logs one of its three lines saying the preload was skipped or could
   not be set up): the fonts stay stock. */
extern void font_preload_reset(void);

/* rayneo_font_find_node (ap.f_c4e6b5e4): the manager node with this route, size and style, or NULL; it also records the
   first route and style match in *first when first is not NULL. A lookup only: it creates nothing. */
extern void *font_find_node(int route, int size, int style, void **first);

/* lv_malloc (ap.f_5dac437b): LVGL heap. It takes no lock: LVGL thread only (the font manager init runs there). */
extern void *tio_lv_malloc(size_t bytes);

/* lv_free of a block of tio_lv_malloc. LVGL thread only. */
extern void tio_lv_free(void *block);

/* LVGL's built-in font (Montserrat 14, RAM): the one lv_font_t that stores the fmt_txt callbacks
   (lv_font_get_glyph_dsc_fmt_txt, lv_font_get_bitmap_fmt_txt). The module copies those two words from it: nothing
   calls them by address, so the rebase table cannot carry them as symbols of their own. */
extern const TFTFont tio_lv_font_builtin;

/* The app font getter (TMG22; decomp si/recovery-tmg21/fallback-census): (size, pixel, kind, style). pixel != 0 is the
   pixel route; kind 1 is the teleprompter's Latin font; kind 2 (TFT_ABI_FONT_KIND_PUNCT) is the Chinese punctuation
   wrapper of that size, made on its first request and found by size after that; any other kind is the font of that
   size and style (regular is the default chain). A NULL from any of them becomes the built-in font. It takes no lock
   (LVGL thread). The shim calls it, and it is the callee of 'Call site font_board_bold'. */
extern const TFTFont *app_font_get(int size, int pixel, int kind, int style);

/* The punctuation wrapper of a size (what app_font_get answers for kind 2). The callee of 'Call site font_zh', in stock's
   getter (size, language), which the error pages and Do Not Disturb ask: for Chinese, Traditional too, it took this, for any other
   language the default font. */
extern const TFTFont *stock_punct_font(int size);
#endif
