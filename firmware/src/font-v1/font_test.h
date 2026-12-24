#ifndef TFT_FONT_TEST_H
#define TFT_FONT_TEST_H
#include "font_abi.h"
/* The target of 'Call site font_preload' (build-inputs.json), in place of the preloader's state reset.
   Runs the reset, then, per size, makes the punctuation wrapper and puts the Medium font ahead of Roboto on the 18, 20
   and 24 px default-chain nodes. */
void tft_preload_shim(void);
/* The text size of RayNeo's pages (font_test.c has the table). Swaps the fonts at the nodes, so a page takes the new size
   when it is next opened. 0 when the shim has not put the fonts in (yet); nothing is changed then. LVGL thread only, and
   never in the start: either size makes stock's 16 px font when no page has asked for it before (Medium not with TIO_STOCK16_PIXEL 0). */
enum { TFT_TEXT_SMALL, TFT_TEXT_MEDIUM };   /* menu_config.h TML_TEXT_* */
int tft_text_size(unsigned size);
/* The target of 'Call site font_board_bold', in place of the board label's app_font_get: the same request, and a
   stock font that falls back into the pixel tables gets the fallback stock gives it. */
const TFTFont *tft_board_font(int size, int pixel, int kind, int style);
/* The target of 'Call site font_zh': the font of stock's Chinese error and Do Not Disturb pages. In Simplified Chinese ("zh-CN") they
   follow the text size as in every other language; a size that is stock's keeps stock's punctuation wrapper. Traditional Chinese
   ("zh-HK", "zh-TW") always keeps the wrapper: our tables lack some of its characters, so a line would mix two fonts. language is the
   one stock's getter was asked with, still in r1 at the call and never NULL there. The teleprompter doesn't ask here. */
const TFTFont *tft_zh_font(int size, const char *language);
/* The font of a size (regular) for our own pages: the dashboard, navigation, music, the lock and the other pages of this module. Their
   boxes are fixed, so their fonts don't follow the text size the wearer chose for RayNeo's pages (tft_text_size): turbo-px16 at 16, 18
   and 20 px, the 12 px tables doubled at 24 px, stock's at every other size. At 16 and 18 px turbo-px16 has the line height and the base
   line of stock's font of that size, at 20 px its own (18, the font tft_page_font16 gives). Before the start has put the fonts in, and
   where a size stayed stock's, it is stock's font. A character the tables lack comes from stock's font of the size: a page whose text is
   not its own asks tft_row_font too. LVGL thread only. */
void *tft_page_font(int size);
/* Stock's own regular font of a size, whatever stands at its node. LVGL thread only. */
const TFTFont *tft_stock_font(int size);
/* The font for a row of text in a label of our own pages, so that no row mixes two fonts. now is the label's font: a tft_page_font of 16, 18,
   20 or 24 px, or stock's font of that size. The answer is the page font when the tables hold every character (tft_text_covered) and, with
   a width other than 0, the widest row fits width px; else stock's font of the size. For any other font, and for an empty text, it is now.
   So a label made before the start put the fonts in gets them with its next text. Nothing is allocated or written, and stock is asked
   for no font. LVGL thread only. */
const TFTFont *tft_row_font(const TFTFont *now, const char *utf8, unsigned width);
/* The font for a row of text in a large label of our own pages, whose font now is stock's font of 26, 28, 32 or 48 px or what an earlier call
   gave: our letters enlarged when they hold every character and the widest row fits width px (0: any width), else stock's font of the size, so
   no row mixes two fonts. 32 px text is turbo-px16 doubled, 48 px the 12 px table four times (Latin only), 26 and 28 px the letters of 24 px
   text. Each has the line height and the base line of stock's font of the size. A label opts in by asking here with every text; tft_page_font and
   tft_row_font leave these sizes to stock. Any other font is tft_row_font's. Before the start has put the fonts in it is stock's font, so such a
   label changes with its next text. Nothing is allocated or written, and stock is asked for no font. LVGL thread only. */
const TFTFont *tft_big_font(const TFTFont *now, const char *utf8, unsigned width);
/* turbo-px16 (tft_uni16, line height 18, base line 3) for our own pages, whatever the text size: the 16 px font the start
   made in the 20 px node's block (install), which Medium puts at that node too. Its fallback is the node's stock
   font (Roboto 20), so callers check their text with tft_text_covered first, which sees turbo-px16 alone. NULL while the 20 px node
   holds a stock font (the start has not put the fonts in, as on 1.0.7.22 before the first frame, or that size stayed stock). One
   font request (the 20 px node's), no allocation, nothing written. LVGL thread only. The PIN screen (lock-v1/lock_native.c pin_font)
   draws its band T labels in it. */
void *tft_page_font16(void);
/* The board: the 72 px pixel clock, digits '0'..'9' and ':' (tft_clk72 in font_tables.inc, the lat12 glyphs
   six times; digit box 30x48, advance 36). Returns a new lv_font_t in LVGL heap: a copy of the clk72 template with the
   built-in font's glyph descriptor callback and the module's bitmap callback, and no fallback (a code point outside the
   table draws nothing). NULL if the built-in font has no callbacks or the heap is out. Not installed in any font chain.
   Ownership: the caller (the board) owns the font and frees it with LVGL's free (tio_lv_free), never twice, and only
   when no label still uses it: the board frees it in its root's DELETE event after moving the clock label to another
   font. LVGL thread only (lv_malloc takes no lock). */
const TFTFont *tft_clock_font_new(void);
/* The board: the 48 px icon font, the 46 TurboIO icons at U+E000.. four times (tft_ico48 in
   font_tables.inc; a 12x12 icon is a 48x48 cell, advance 48). Made, owned and freed exactly as tft_clock_font_new's font:
   the board makes it for an edge stop's root and frees it with that root. */
const TFTFont *tft_icon48_font_new(void);
/* The board's 24 px icons and marks, the 46 TurboIO icons at U+E000.. twice and the 6 marks
   at U+E02E..U+E033 (tft_tbi24 in font_tables.inc; line height 24 and base line 4, as the lat24 table).
   They are not in lat24 or lat12, which tft_preload_shim installs in the default chains at every boot,
   so no default-chain font holds them and a boot with the board off is not changed by them. Made, owned and freed exactly as tft_clock_font_new's font: the board makes one per root, only on building a
   view (after its guard armed it), and frees it with that root. No fallback: a label in it draws only icons and marks. */
const TFTFont *tft_icon24_font_new(void);
/* The board: the clock digit tables of font_tables.inc ('0'..'9' and ':' only), by id. The pixel
   tables are the lat12 glyphs 2, 4, 6 and 8 times (clk24, clk48, clk72, clk96; all four with the plain zero of
   assets/fonts/clock-digits.txt while font_tables.py's CLOCK_PLAIN_ZERO is on); the segment and dot-matrix tables are
   TurboIO drawings at the sizes M, L and XL (seg34, seg51, seg68, dot28, dot49, dot63). */
enum { TFT_DIGITS_PX2, TFT_DIGITS_PX4, TFT_DIGITS_PX6, TFT_DIGITS_PX8, TFT_DIGITS_SEG_M, TFT_DIGITS_SEG_L,
       TFT_DIGITS_SEG_XL, TFT_DIGITS_DOT_M, TFT_DIGITS_DOT_L, TFT_DIGITS_DOT_XL, TFT_DIGITS_COUNT };
/* A new lv_font_t in LVGL heap for table id (TFT_DIGITS_*), made and owned exactly as tft_clock_font_new's (which is
   tft_digit_font_new(TFT_DIGITS_PX6)). NULL for an unknown id, without the built-in callbacks or when the heap is out. */
const TFTFont *tft_digit_font_new(unsigned table);
/* The notification card's 16 px font, turbo-px16, derived from GNU Unifont 18.0.02 (tft_uni16 in font16_tables.inc, generated by
   tools/font16_tables.py; line height 18, base line 3). Returns a new lv_font_t in LVGL heap: a copy of the uni16 template
   with the built-in font's glyph descriptor callback, the module's bitmap callback (tft_glyph_bitmap, which draws nothing
   when a caller passes no draw buffer) and, as its fallback, the first stock font of the 20 px default chain (Roboto 20,
   past the pair; see tft_card16_fallback). NULL, with nothing allocated, when the built-in font has no
   callbacks; NULL when the heap is out (lv_malloc returns NULL; it does not assert). It is put in no font chain and no
   stock font falls back into it. Ownership: the caller keeps it for the rest of the boot and never frees it
   (notif-v1/notif_card.c makes one, at the first card, and keeps its pointer in the lock's heap state). LVGL thread only
   (lv_malloc takes no lock). */
const TFTFont *tft_card16_font_new(void);
/* 1 when turbo-px16's table holds code point c, else 0 (const reads only, any thread). The music page uses it per row
   (music_service.c text_px16): a row whose text holds a code point the table lacks draws in stock's 16 px font instead, because turbo-px16
   would draw that code point from its fallback, the 20 px default chain. */
int tft_card16_covers(uint32_t c);
/* 1 when font is one of the module's pixel tables (it carries the module's bitmap callback) and every code point of the
   NUL-terminated UTF-8 text is in the cmaps of one of the module's tables on font's chain (font, then its fallbacks while they
   are the module's, at most TFT_CHAIN_MAX steps), so LVGL draws the whole text from them; a line break counts as drawn.
   0 for a NULL or empty text, malformed UTF-8 (a stray continuation byte, an overlong form, a surrogate, a code point past
   U+10FFFF or a cut sequence), a text longer than TFT_TEXT_MAX bytes, or a font that is not the module's. Const reads of the
   module's own tables only: no stock call, any thread. The Do Not Disturb overlay (dnd-v1) uses it per label with
   tft_page_font(24): a label whose text the tables lack in part keeps stock's font, so no line mixes the two. */
#define TFT_TEXT_MAX 512u
#define TFT_CHAIN_MAX 4u
int tft_text_covered(const TFTFont *font, const char *utf8);
#endif
