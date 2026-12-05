#ifndef TFT_FONT_TEST_H
#define TFT_FONT_TEST_H
#include "font_abi.h"
/* Font test 1: the target of 'Call site font_preload' (build-inputs.json), in place of the preloader's state reset.
   Runs the reset, then, per size, makes the punctuation wrapper and puts the pixel tables ahead of Roboto on the 20 px
   and 24 px default-chain nodes. */
void tft_preload_shim(void);
/* TMG22: the target of 'Call site font_board_bold', in place of the board label's app_font_get: the same request, and a
   stock font that falls back into the pixel tables gets the fallback stock gives it. */
const TFTFont *tft_board_font(int size, int pixel, int kind, int style);
/* board3 (EMU-only board): the 72 px pixel clock, digits '0'..'9' and ':' (tft_clk72 in font_tables.inc, the lat12 glyphs
   six times; digit box 30x48, advance 36). Returns a new lv_font_t in LVGL heap: a copy of the clk72 template with the
   built-in font's glyph descriptor callback and the module's bitmap callback, and no fallback (a code point outside the
   table draws nothing). NULL if the built-in font has no callbacks or the heap is out. Not installed in any font chain.
   Ownership: the caller (the board) owns the font. It frees it with LVGL's free (tio_lv_free) when the root of the view
   that uses it is deleted, after the labels set to it are gone, and never frees it twice. LVGL thread only (lv_malloc
   takes no lock). */
const TFTFont *tft_clock_font_new(void);
#endif
