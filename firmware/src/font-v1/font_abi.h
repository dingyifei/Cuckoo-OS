#ifndef TFT_FONT_ABI_H
#define TFT_FONT_ABI_H
/* The stock LVGL font ABI that font test 1 writes (read on 1.0.6.11; on 1.0.7.22 the fmt_txt glyph descriptor callback,
   the bitmap callback and the cmap lookup are the same instructions once branch targets and literal addresses are
   masked, so the one-reader constants below carry over): the lv_font_t header, the fmt_txt descriptor and its cmaps.
   The structs below are asserted against src/stock_layout.h names where stock has two readers of the field, which
   tests/stock_layout_test.py proves from the stock image. The rest are read by one stock function only (this LVGL build
   has one fmt_txt reader per field: the cmap lookup, the glyph descriptor callback or the bitmap callback), so the rule
   of two witnesses cannot hold; they are this module's own constants (TFT_ABI_*), each with its one reader, read on the
   stock bytes (decomp si/future-surveys/font-test-1/ABI.md), and the emulator render of the tables is their
   second check. The glyph entries are two words each, packed by tools/font_tables.py. */
#include <stddef.h>
#include <stdint.h>
#include "font_stock.h"

/* Read by one stock function each, on 1.0.6.11 (ABI.md lists the instructions; stock addresses are not written here,
   because the rebase checks read every address under src/ as a site to carry between bases). */
#define TFT_ABI_FONT_ROUTE_EN 2u             /* the English route: set only by the font manager init, at +0x2e of its route-2 template nodes (ABI.md section 9) */
#define TFT_ABI_FONT_KIND_PUNCT 2u           /* app_font_get's kind for the punctuation wrapper: its one compare of the kind word (recovery-tmg21/fallback-census) */
#define TFT_ABI_FMT_TXT_BYTES 0x14u          /* fmt_txt descriptor size: only in the data (Montserrat's dsc, then its kern table at +0x14; section 3) */
#define TFT_ABI_FMT_TXT_BITMAP 0x0u          /* glyph_bitmap: the bitmap callback (section 3) */
#define TFT_ABI_FMT_TXT_CMAPS 0x8u           /* cmaps: the cmap lookup (section 3) */
#define TFT_ABI_FMT_TXT_BITFIELD_BPP1 0x200u /* bpp 1 in bits 9..12: a ubfx in the glyph descriptor callback, a compare in the bitmap callback (section 3) */
#define TFT_ABI_CMAP_BYTES 0x14u             /* cmap stride: the cmap lookup (section 6) */
#define TFT_ABI_CMAP_UNICODE_LIST 0x8u       /* the cmap lookup (section 6) */
#define TFT_ABI_CMAP_LIST_LENGTH 0x10u       /* the cmap lookup (section 6) */
#define TFT_ABI_CMAP_TYPE 0x12u              /* the cmap lookup; a value above 3 finds nothing (section 6) */
#define TFT_ABI_CMAP_FORMAT0_TINY 2u         /* glyph id = glyph_id_start + offset (section 6) */
#define TFT_ABI_CMAP_SPARSE_TINY 3u          /* glyph id = glyph_id_start + index in unicode_list (section 6) */
#define TFT_ABI_GLYPH_OFS_Y 0x7u             /* ofs_y, a signed byte: the glyph descriptor callback (section 4) */

/* The bitmap callback as stock calls it: lv_font_get_glyph_bitmap passes its three arguments through unchanged to the
   resolved font's callback, and the fmt_txt callback reads the code point from the second and the draw buffer from the
   third, then returns the buffer (ABI.md; the precache's call with no buffer is decomp si/recovery-tmg21/Q7-crash-path.md). */
typedef const void *(*TFTGlyphBitmap)(const void *glyph_dsc, uint32_t letter, void *draw_buf);

typedef struct TFTFont TFTFont;
struct TFTFont {
  void (*get_glyph_dsc)(void);
  void (*get_glyph_bitmap)(void);
  void (*release_glyph)(void);
  int32_t line_height;
  int32_t base_line;
  uint8_t subpx_kerning;
  int8_t underline_position;
  int8_t underline_thickness;
  const void *dsc;
  const TFTFont *fallback;
  void *user_data;
};

typedef struct {
  uint32_t range_start;
  uint16_t range_length;
  uint16_t glyph_id_start;
  const uint16_t *unicode_list;
  const void *glyph_id_ofs_list;
  uint16_t list_length;
  uint8_t type;
} TFTCmap;

typedef struct {
  const uint8_t *glyph_bitmap;
  const uint32_t *glyph_dsc;
  const TFTCmap *cmaps;
  const void *kern_dsc;
  uint16_t kern_scale;
  uint16_t bits;
} TFTDsc;

/* What the module's 24 px callbacks (font_test.c tft_glyph_dsc_x2, tft_glyph_bitmap_x2) write and read besides the font:
   the glyph descriptor a font's descriptor callback fills, and the draw buffer LVGL makes for the glyph. Many stock
   functions read both; the readers that matter here, read on 1.0.7.22 (decomp drain-20261215/features/text24/RESULT.md):
   the letter placement and the draw buffer reshape in LVGL's label code, the fmt_txt callbacks, and the GPU's letter
   callback. */
#define TFT_ABI_GLYPH_OUT_FONT 0x0u     /* the font that answered: the chain walk writes it; a wrapper font puts its own base font there before it calls the base's bitmap callback */
#define TFT_ABI_GLYPH_OUT_ADV_W 0x4u    /* whole px, u16 */
#define TFT_ABI_GLYPH_OUT_BOX_W 0x6u    /* u16; LVGL makes the draw buffer box_w x box_h */
#define TFT_ABI_GLYPH_OUT_BOX_H 0x8u    /* u16 */
#define TFT_ABI_GLYPH_OUT_OFS_X 0xau    /* s16 */
#define TFT_ABI_GLYPH_OUT_OFS_Y 0xcu    /* s16 */
#define TFT_ABI_DRAW_BUF_STRIDE 0x8u    /* u16, bytes per row */
#define TFT_ABI_DRAW_BUF_DATA 0x10u     /* the pixels: one byte each (A8) */
typedef struct {
  const TFTFont *resolved_font;
  uint16_t adv_w, box_w, box_h;
  int16_t ofs_x, ofs_y;
} TFTGlyph;   /* the fields at the front; the callbacks touch nothing after them */
typedef struct {
  uint8_t magic, cf;
  uint16_t flags, w, h, stride, reserved;
  uint32_t data_size;
  uint8_t *data;
} TFTDrawBuf;
/* The descriptor callback as stock calls it: (font, descriptor to fill, letter, next letter or 0); 0 when the font lacks
   the letter. */
typedef int (*TFTGlyphDescribe)(const TFTFont *font, TFTGlyph *out, uint32_t letter, uint32_t letter_next);

#if UINTPTR_MAX == 0xffffffffu   /* the stock layout is 32-bit; the host tests run 64-bit */
_Static_assert(offsetof(TFTGlyph, resolved_font) == TFT_ABI_GLYPH_OUT_FONT, "glyph descriptor font");
_Static_assert(offsetof(TFTGlyph, adv_w) == TFT_ABI_GLYPH_OUT_ADV_W, "glyph descriptor adv_w");
_Static_assert(offsetof(TFTGlyph, box_w) == TFT_ABI_GLYPH_OUT_BOX_W, "glyph descriptor box_w");
_Static_assert(offsetof(TFTGlyph, box_h) == TFT_ABI_GLYPH_OUT_BOX_H, "glyph descriptor box_h");
_Static_assert(offsetof(TFTGlyph, ofs_x) == TFT_ABI_GLYPH_OUT_OFS_X, "glyph descriptor ofs_x");
_Static_assert(offsetof(TFTGlyph, ofs_y) == TFT_ABI_GLYPH_OUT_OFS_Y, "glyph descriptor ofs_y");
_Static_assert(offsetof(TFTDrawBuf, stride) == TFT_ABI_DRAW_BUF_STRIDE, "draw buffer stride");
_Static_assert(offsetof(TFTDrawBuf, data) == TFT_ABI_DRAW_BUF_DATA, "draw buffer data");
_Static_assert(sizeof(TFTFont) == TIO_STOCK_LV_FONT_BYTES, "lv_font_t size");
_Static_assert(offsetof(TFTFont, get_glyph_dsc) == TIO_STOCK_LV_FONT_GET_GLYPH_DSC, "lv_font_t get_glyph_dsc");
_Static_assert(offsetof(TFTFont, get_glyph_bitmap) == TIO_STOCK_LV_FONT_GET_GLYPH_BITMAP, "lv_font_t get_glyph_bitmap");
_Static_assert(offsetof(TFTFont, release_glyph) == TIO_STOCK_LV_FONT_RELEASE_GLYPH, "lv_font_t release_glyph");
_Static_assert(offsetof(TFTFont, line_height) == TIO_STOCK_LV_FONT_LINE_HEIGHT, "lv_font_t line_height");
_Static_assert(offsetof(TFTFont, base_line) == TIO_STOCK_LV_FONT_BASE_LINE, "lv_font_t base_line");
_Static_assert(offsetof(TFTFont, subpx_kerning) == TIO_STOCK_LV_FONT_FLAGS, "lv_font_t subpixel and kerning-off bits");
_Static_assert(offsetof(TFTFont, underline_position) == TIO_STOCK_LV_FONT_UNDERLINE_POSITION, "lv_font_t underline_position");
_Static_assert(offsetof(TFTFont, underline_thickness) == TIO_STOCK_LV_FONT_UNDERLINE_THICKNESS, "lv_font_t underline_thickness");
_Static_assert(offsetof(TFTFont, dsc) == TIO_STOCK_LV_FONT_DSC, "lv_font_t dsc");
_Static_assert(offsetof(TFTFont, fallback) == TIO_STOCK_LV_FONT_FALLBACK, "lv_font_t fallback");
_Static_assert(offsetof(TFTFont, user_data) == TIO_STOCK_LV_FONT_USER_DATA, "lv_font_t user_data");
_Static_assert(sizeof(TFTDsc) == TFT_ABI_FMT_TXT_BYTES, "fmt_txt descriptor size");
_Static_assert(offsetof(TFTDsc, glyph_bitmap) == TFT_ABI_FMT_TXT_BITMAP, "fmt_txt glyph_bitmap");
_Static_assert(offsetof(TFTDsc, glyph_dsc) == TIO_STOCK_FMT_TXT_GLYPH_DSC, "fmt_txt glyph_dsc");
_Static_assert(offsetof(TFTDsc, cmaps) == TFT_ABI_FMT_TXT_CMAPS, "fmt_txt cmaps");
_Static_assert(offsetof(TFTDsc, bits) == TIO_STOCK_FMT_TXT_BITFIELD, "fmt_txt bitfield");
_Static_assert(sizeof(TFTCmap) == TFT_ABI_CMAP_BYTES, "cmap size");
_Static_assert(offsetof(TFTCmap, unicode_list) == TFT_ABI_CMAP_UNICODE_LIST, "cmap unicode_list");
_Static_assert(offsetof(TFTCmap, list_length) == TFT_ABI_CMAP_LIST_LENGTH, "cmap list_length");
_Static_assert(offsetof(TFTCmap, type) == TFT_ABI_CMAP_TYPE, "cmap type");
#endif
/* A glyph entry: word 0 = bitmap_index | adv_w << 20, word 1 = box_w, box_h, ofs_x, ofs_y as bytes, low byte first. */
_Static_assert(TIO_STOCK_FMT_TXT_GLYPH_BYTES == sizeof(uint32_t) * 2, "glyph entry size");
_Static_assert(TIO_STOCK_FMT_TXT_GLYPH_BOX_W == sizeof(uint32_t), "glyph box_w is the low byte of word 1");
_Static_assert(TIO_STOCK_FMT_TXT_GLYPH_BOX_H == sizeof(uint32_t) + sizeof(uint8_t), "glyph box_h is the second byte of word 1");
_Static_assert(TFT_ABI_GLYPH_OFS_Y == sizeof(uint32_t) * 2 - sizeof(uint8_t), "glyph ofs_y is the high byte of word 1");

/* The descriptor's bitfield: cmap count in the low bits, then bpp 1, no kern classes, plain bitmaps. */
#define TFT_DSC_BITS(cmaps) ((uint16_t)((cmaps) | TFT_ABI_FMT_TXT_BITFIELD_BPP1))
#define TFT_DSC(bitmap, glyph, cmaps, n) {(const uint8_t *)(bitmap), (glyph), (cmaps), NULL, 0, TFT_DSC_BITS(n)}
#define TFT_CMAP_RUN(start, length, gid) {(start), (length), (gid), NULL, NULL, 0, TFT_ABI_CMAP_FORMAT0_TINY}
#define TFT_CMAP_SPARSE(start, length, gid, list, n) {(start), (length), (gid), (list), NULL, (n), TFT_ABI_CMAP_SPARSE_TINY}
/* A font template: font_test.c copies it to LVGL heap and fills in the two callbacks: LVGL's built-in descriptor callback
   and tft_glyph_bitmap, or for the 24 px pair tft_glyph_dsc_x2 and tft_glyph_bitmap_x2. */
#define TFT_FONT(dsc, line, base, under_pos, under_thick) \
  {NULL, NULL, NULL, (line), (base), 0, (under_pos), (under_thick), (dsc), NULL, NULL}
/* The copyright and licence notice, kept in the image next to the tables (OFL notice; see LICENSES/). */
#define TFT_NOTICE(text) __attribute__((used)) static const char tft_notice[] = text;
#endif
