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
   Ownership: the caller (the board) owns the font and frees it with LVGL's free (tio_lv_free), never twice, and only
   when no label still uses it: the board frees it in its root's DELETE event after moving the clock label to another
   font. LVGL thread only (lv_malloc takes no lock). */
const TFTFont *tft_clock_font_new(void);
/* board5a (EMU-only board, stage 3a): the 48 px icon font, the 46 TurboIO icons at U+E000.. four times (tft_ico48 in
   font_tables.inc; a 12x12 icon is a 48x48 cell, advance 48). Made, owned and freed exactly as tft_clock_font_new's font:
   the board makes it for an edge stop's root and frees it with that root. */
const TFTFont *tft_icon48_font_new(void);
/* TMG23 (R1, board off = TMG22): the board's 24 px icons and marks, the 46 TurboIO icons at U+E000.. twice and the 6 marks
   at U+E02E..U+E033 (tft_tbi24 in font_tables.inc; line height 24 and base line 4, as the lat24 table). On the board branch
   before TMG23 they sat in lat24 and lat12, which tft_preload_shim installs in the default chains at every boot (released
   TMG22's tables never held them); no default-chain font holds them now. Made, owned and freed exactly as tft_clock_font_new's font: the board makes one per root, only on building a
   view (after its guard armed it), and frees it with that root. No fallback: a label in it draws only icons and marks. */
const TFTFont *tft_icon24_font_new(void);
/* Board stage 3b (EMU-only board): the clock digit tables of font_tables.inc ('0'..'9' and ':' only), by id. The pixel
   tables are the lat12 glyphs 2, 4, 6 and 8 times (clk24, clk48, clk72, clk96; all four with the plain zero of
   assets/fonts/clock-digits.txt while font_tables.py's CLOCK_PLAIN_ZERO is on); the segment and dot-matrix tables are
   TurboIO drawings at the sizes M, L and XL (seg34, seg51, seg68, dot28, dot49, dot63). */
enum { TFT_DIGITS_PX2, TFT_DIGITS_PX4, TFT_DIGITS_PX6, TFT_DIGITS_PX8, TFT_DIGITS_SEG_M, TFT_DIGITS_SEG_L,
       TFT_DIGITS_SEG_XL, TFT_DIGITS_DOT_M, TFT_DIGITS_DOT_L, TFT_DIGITS_DOT_XL, TFT_DIGITS_COUNT };
/* A new lv_font_t in LVGL heap for table id (TFT_DIGITS_*), made and owned exactly as tft_clock_font_new's (which is
   tft_digit_font_new(TFT_DIGITS_PX6)). NULL for an unknown id, without the built-in callbacks or when the heap is out. */
const TFTFont *tft_digit_font_new(unsigned table);
#endif
