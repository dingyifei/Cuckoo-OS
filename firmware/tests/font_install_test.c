/* Host test for font test 1's install path (src/font-v1/font_test.c) against stubbed stock: the preloader's state reset
 * runs first, once; then, per size, the punctuation wrapper is requested while the node still holds its stock font, and
 * the 20 px and 24 px default-chain nodes (route EN, regular) get Latin -> CJK -> their own stock font, from one LVGL
 * heap block per size. The 20 px pair has the built-in font's glyph descriptor callback and the module's bitmap callback;
 * the 24 px pair uses the same two tables with the module's two doubling callbacks (text24; what they draw is
 * tests/font_double_test.c). A missing
 * node, a node with no font, no wrapper (the request returns the stock font) or a failed allocation leaves that size
 * exactly as stock; nothing else is written. The bitmap callback (TMG22) returns NULL without calling stock when it gets
 * no draw buffer, as the teleprompter precache passes, and otherwise calls the built-in font's callback with the same
 * three arguments and returns its result (20 px), or draws without a stock call (24 px). The board label's font request (TMG22, tft_board_font) passes its four
 * arguments to stock and returns stock's font; a stock font whose fallback is pair[1] gets the displaced font's own
 * fallback, one whose fallback is pair[0] gets the displaced font, and our font, a stock fallback and NULL are left
 * alone. The board's clock font (board3, tft_clock_font_new) is one heap lv_font_t: the clk72 template (line height 72,
 * base 12, digits and colon only) with the built-in font's descriptor callback, the module's bitmap callback and no
 * fallback; NULL with a failed allocation or a built-in font without callbacks, and the font nodes are untouched.
 * Built with the tree's base flags. */
#include "font-v1/font_test.h"
#include "font-v1/font_abi.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

typedef struct { uint8_t bytes[TIO_STOCK_FONT_NODE_FONT + sizeof(void *)]; } Node;
static Node node20, node24, before20, before24;
static TFTFont roboto20, roboto24, cn20, cn24, wrap20, wrap24;
static int reset_calls, find_calls, alloc_calls, fail_alloc, missing_size, no_wrapper_size, wrapper_calls, board_calls;
static int wrapper_sizes[4];
static int board_args[4];
static const TFTFont *board_result;
static _Alignas(8) unsigned char heap[256];
static size_t heap_used;

static void glyph_dsc_cb(void) {}
static int bitmap_calls;
static const void *bitmap_glyph, *bitmap_buf;
static uint32_t bitmap_letter;
static const void *glyph_bitmap_cb(const void *glyph, uint32_t letter, void *draw_buf)
{
  bitmap_calls++;
  bitmap_glyph = glyph;
  bitmap_letter = letter;
  bitmap_buf = draw_buf;
  return draw_buf;   /* as the fmt_txt callback does */
}
const TFTFont tio_lv_font_builtin = {glyph_dsc_cb, (void (*)(void))glyph_bitmap_cb, NULL, 16, 3, 0, -1, 1, NULL, NULL,
                                     NULL};

void font_preload_reset(void) { reset_calls++; }
void *font_find_node(int route, int size, int style, void **first)
{
  assert(reset_calls == 1);   /* the stock reset has run before any lookup */
  assert(route == TFT_ABI_FONT_ROUTE_EN && style == TIO_STOCK_FONT_STYLE_REGULAR);
  find_calls++;
  if (first) *first = NULL;
  if (size == missing_size) return NULL;
  if (size == TIO_STOCK_FONT_SIZE_TEXT) return &node20;
  if (size == TIO_STOCK_FONT_SIZE_TITLE) return &node24;
  assert(!"the module asks for the 20 and 24 px nodes only");
  return NULL;
}
static const TFTFont *font_of(const Node *n);
const TFTFont *app_font_get(int size, int pixel, int kind, int style)
{
  if (kind == TFT_ABI_FONT_KIND_PUNCT) {   /* the shim's wrapper request: once per size, before the pair goes in */
    assert(reset_calls == 1 && pixel == 0 && style == 0 && wrapper_calls < 4);
    wrapper_sizes[wrapper_calls++] = size;
    const Node *n = size == TIO_STOCK_FONT_SIZE_TEXT ? &node20 : &node24;
    const TFTFont *stock = size == TIO_STOCK_FONT_SIZE_TEXT ? &roboto20 : &roboto24;
    assert(font_of(n) == stock);   /* the node still holds the stock font */
    if (size == no_wrapper_size) return stock;   /* stock made no wrapper: the request returns the default font */
    return size == TIO_STOCK_FONT_SIZE_TEXT ? &wrap20 : &wrap24;
  }
  board_calls++;
  board_args[0] = size;
  board_args[1] = pixel;
  board_args[2] = kind;
  board_args[3] = style;
  return board_result;
}
/* The size each caller must ask for (round 1 FN1): the boot pair (install) is one block of two fonts; the board's clock
 * font is one font. The clock-font section sets this before it calls tft_clock_font_new, and reset() puts the pair back. */
static size_t alloc_want = sizeof(TFTFont) * 2;
void *tio_lv_malloc(size_t bytes)
{
  alloc_calls++;
  assert(bytes == alloc_want);
  if (fail_alloc) return NULL;
  assert(heap_used + bytes <= sizeof heap);
  void *p = heap + heap_used;
  heap_used += (bytes + 7u) & ~(size_t)7u;
  return p;
}

static const TFTFont *font_of(const Node *n)
{
  const TFTFont *f;
  memcpy(&f, n->bytes + TIO_STOCK_FONT_NODE_FONT, sizeof f);
  return f;
}
static void set_font(Node *n, const TFTFont *f) { memcpy(n->bytes + TIO_STOCK_FONT_NODE_FONT, &f, sizeof f); }

static void reset(void)
{
  alloc_want = sizeof(TFTFont) * 2;
  memset(&node20, 0xa5, sizeof node20);
  memset(&node24, 0x3c, sizeof node24);
  set_font(&node20, &roboto20);
  set_font(&node24, &roboto24);
  before20 = node20;
  before24 = node24;
  memset(&roboto20, 0, sizeof roboto20);
  memset(&roboto24, 0, sizeof roboto24);
  roboto20.fallback = &cn20;   /* the stock chain: Roboto -> CN subset */
  roboto24.fallback = &cn24;
  reset_calls = find_calls = alloc_calls = fail_alloc = missing_size = no_wrapper_size = wrapper_calls = board_calls = 0;
  memset(wrapper_sizes, 0, sizeof wrapper_sizes);
  memset(heap, 0, sizeof heap);
  heap_used = 0;
}

static void check_pair(const Node *n, const Node *before, const TFTFont *stock, int line, int base)
{
  int twice = line == 24;
  const TFTFont *lat = font_of(n);
  assert(lat && lat != stock);
  assert((const unsigned char *)lat >= heap && (const unsigned char *)lat < heap + sizeof heap);
  const TFTFont *cjk = lat->fallback;
  assert(cjk == lat + 1);
  assert(cjk->fallback == stock);
  assert(lat->get_glyph_bitmap == cjk->get_glyph_bitmap);
  for (const TFTFont *f = lat; f != stock; f = f->fallback) {
    assert(f->get_glyph_dsc && (f->get_glyph_dsc == glyph_dsc_cb) == !twice && f->get_glyph_dsc == lat->get_glyph_dsc);
    assert(f->get_glyph_bitmap && f->get_glyph_bitmap != tio_lv_font_builtin.get_glyph_bitmap);
    assert(f->release_glyph == NULL && f->user_data == NULL && f->subpx_kerning == 0);
    assert(f->line_height == line && f->base_line == base);
    const TFTDsc *d = f->dsc;
    assert(d && d->glyph_bitmap && d->glyph_dsc && d->cmaps && d->kern_dsc == NULL && d->kern_scale == 0);
    assert((d->bits & ~TFT_ABI_FMT_TXT_BITFIELD_BPP1) > 0 && d->cmaps[0].range_start == 0x20);
  }
  assert(lat->dsc != cjk->dsc);
  /* Only the font word changed. */
  assert(memcmp(n->bytes, before->bytes, TIO_STOCK_FONT_NODE_FONT) == 0);
}

int main(void)
{
  reset();
  tft_preload_shim();
  assert(reset_calls == 1 && find_calls == 2 && alloc_calls == 2 && board_calls == 0);
  assert(wrapper_calls == 2 && wrapper_sizes[0] == TIO_STOCK_FONT_SIZE_TEXT && wrapper_sizes[1] == TIO_STOCK_FONT_SIZE_TITLE);
  check_pair(&node20, &before20, &roboto20, 12, 2);
  check_pair(&node24, &before24, &roboto24, 24, 4);
  /* both sizes use the same two tables; the bitmap callbacks tell them apart */
  assert(font_of(&node20)->dsc == font_of(&node24)->dsc && font_of(&node20)->fallback->dsc == font_of(&node24)->fallback->dsc);
  assert(font_of(&node20)->get_glyph_bitmap != font_of(&node24)->get_glyph_bitmap);
  /* the stock fonts themselves are untouched */
  assert(roboto20.fallback == &cn20 && roboto24.fallback == &cn24 && !wrap20.fallback && !wrap24.fallback);

  reset();
  missing_size = TIO_STOCK_FONT_SIZE_TITLE;
  tft_preload_shim();
  check_pair(&node20, &before20, &roboto20, 12, 2);
  assert(memcmp(&node24, &before24, sizeof node24) == 0 && alloc_calls == 1 && wrapper_calls == 1);

  reset();
  set_font(&node20, NULL);
  before20 = node20;
  tft_preload_shim();
  assert(memcmp(&node20, &before20, sizeof node20) == 0 && alloc_calls == 1);
  assert(wrapper_calls == 1 && wrapper_sizes[0] == TIO_STOCK_FONT_SIZE_TITLE);
  check_pair(&node24, &before24, &roboto24, 24, 4);

  reset();
  no_wrapper_size = TIO_STOCK_FONT_SIZE_TEXT;   /* no wrapper for 20 px: that size stays stock */
  tft_preload_shim();
  assert(memcmp(&node20, &before20, sizeof node20) == 0 && alloc_calls == 1 && wrapper_calls == 2);
  check_pair(&node24, &before24, &roboto24, 24, 4);

  reset();
  fail_alloc = 1;
  tft_preload_shim();
  assert(reset_calls == 1 && alloc_calls == 2 && wrapper_calls == 2);
  assert(memcmp(&node20, &before20, sizeof node20) == 0 && memcmp(&node24, &before24, sizeof node24) == 0);

  /* The bitmap callback: no draw buffer, no stock call and NULL; a buffer, at 20 px the stock callback with the same
     arguments, at 24 px the glyph itself: blocks of four lit bytes and no stock call. */
  reset();
  tft_preload_shim();
  for (int n = 0; n < 2; n++) {
    const TFTFont *f = font_of(n ? &node24 : &node20);
    TFTGlyphBitmap bitmap = (TFTGlyphBitmap)f->get_glyph_bitmap;
    unsigned char glyph[24], buf[32];
    bitmap_calls = 0;
    assert(bitmap(glyph, 'A', NULL) == NULL && bitmap_calls == 0);
    assert(bitmap(glyph, 0x4e2d, NULL) == NULL && bitmap_calls == 0);
    if (n) {
      static uint8_t pixels[24 * 24];
      TFTGlyph g = {.resolved_font = f};
      TFTDrawBuf b = {.w = 24, .h = 24, .stride = 24, .data = pixels};
      unsigned lit = 0;
      assert(bitmap(&g, 'A', &b) == &b && bitmap_calls == 0);
      for (unsigned i = 0; i < sizeof pixels; i++) lit += pixels[i] == 0xff;
      assert(lit && lit % 4 == 0);
      continue;
    }
    assert(bitmap(glyph, 'A', buf) == buf && bitmap_calls == 1);
    assert(bitmap_glyph == glyph && bitmap_letter == 'A' && bitmap_buf == buf);
  }

  /* The board label's font request. */
  reset();
  tft_preload_shim();
  const TFTFont *p20 = font_of(&node20), *p24 = font_of(&node24);
  TFTFont bold20, bold24, other, other_fb;
  const TFTFont *results[2];
  memset(&bold20, 0, sizeof bold20);
  bold20.fallback = p20->fallback;   /* a bold clone made after the pair: the regular font's fallback, pair[1] */
  board_result = &bold20;
  assert(tft_board_font(TIO_STOCK_FONT_SIZE_TEXT, 0, 0, 2) == &bold20 && board_calls == 1);
  assert(board_args[0] == TIO_STOCK_FONT_SIZE_TEXT && board_args[1] == 0 && board_args[2] == 0 && board_args[3] == 2);
  assert(bold20.fallback == &cn20);   /* Roboto's own fallback, as on TMG20 */
  assert(tft_board_font(TIO_STOCK_FONT_SIZE_TEXT, 0, 0, 2) == &bold20 && bold20.fallback == &cn20);   /* stays */
  memset(&bold24, 0, sizeof bold24);
  bold24.fallback = p24->fallback;
  board_result = &bold24;
  assert(tft_board_font(TIO_STOCK_FONT_SIZE_TITLE, 7, 5, 2) == &bold24 && bold24.fallback == &cn24);
  assert(board_args[0] == TIO_STOCK_FONT_SIZE_TITLE && board_args[1] == 7 && board_args[2] == 5 && board_args[3] == 2);
  bold20.fallback = p20;   /* a font that took the node font itself gets the displaced font */
  board_result = &bold20;
  assert(tft_board_font(TIO_STOCK_FONT_SIZE_TEXT, 0, 0, 2) == &bold20 && bold20.fallback == &roboto20);
  /* our own font (the regular request), a stock fallback and NULL are left alone */
  TFTFont p20_before = *p20, p20_next = *p20->fallback;
  board_result = p20;
  results[0] = tft_board_font(TIO_STOCK_FONT_SIZE_TEXT, 0, 0, 0);
  assert(results[0] == p20 && memcmp(p20, &p20_before, sizeof p20_before) == 0);
  assert(memcmp(p20->fallback, &p20_next, sizeof p20_next) == 0);
  memset(&other, 0, sizeof other);
  other.fallback = &other_fb;
  board_result = &other;
  results[1] = tft_board_font(18, 0, 0, 2);
  assert(results[1] == &other && other.fallback == &other_fb);
  board_result = NULL;
  assert(tft_board_font(TIO_STOCK_FONT_SIZE_TEXT, 0, 0, 2) == NULL);
  assert(roboto20.fallback == &cn20 && roboto24.fallback == &cn24);

  /* The board's clock font. */
  reset();
  alloc_want = sizeof(TFTFont);
  const TFTFont *clk = tft_clock_font_new();
  assert(clk && alloc_calls == 1 && find_calls == 0 && reset_calls == 0 && wrapper_calls == 0 && board_calls == 0);
  assert((const unsigned char *)clk >= heap && (const unsigned char *)clk + sizeof *clk <= heap + sizeof heap);
  assert(clk->get_glyph_dsc == glyph_dsc_cb && clk->fallback == NULL && clk->release_glyph == NULL && clk->user_data == NULL);
  assert(clk->get_glyph_bitmap && clk->get_glyph_bitmap != tio_lv_font_builtin.get_glyph_bitmap);
  assert(clk->line_height == 72 && clk->base_line == 12 && clk->underline_position == -12 && clk->underline_thickness == 6);
  const TFTDsc *cd = clk->dsc;
  assert(cd && cd->glyph_bitmap && cd->glyph_dsc && cd->kern_dsc == NULL && (cd->bits & ~TFT_ABI_FMT_TXT_BITFIELD_BPP1) == 1);
  assert(cd->cmaps[0].range_start == 0x30 && cd->cmaps[0].range_length == 11 && cd->cmaps[0].type == TFT_ABI_CMAP_FORMAT0_TINY);
  assert(memcmp(&node20, &before20, sizeof node20) == 0 && memcmp(&node24, &before24, sizeof node24) == 0);
  {
    unsigned char glyph[24];
    bitmap_calls = 0;
    assert(((TFTGlyphBitmap)clk->get_glyph_bitmap)(glyph, '1', NULL) == NULL && bitmap_calls == 0);
  }
  const TFTFont *clk2 = tft_clock_font_new();
  assert(clk2 && clk2 != clk && alloc_calls == 2);   /* a new font each call */
  reset();
  alloc_want = sizeof(TFTFont);
  fail_alloc = 1;
  assert(tft_clock_font_new() == NULL && alloc_calls == 1);

  printf("PASS font install: the preloader's reset first, once; the punctuation wrapper requested per size while the "
         "node holds stock; 20 and 24 px nodes get Latin -> CJK -> stock from one heap block each over the same two tables, "
         "the 20 px pair with the built-in font's descriptor callback and the module's bitmap callback, the 24 px pair "
         "with the module's doubling callbacks, only the font word written; a missing node, an "
         "empty node, no wrapper or a failed allocation leaves that size stock; the bitmap callback returns NULL without "
         "calling stock when it gets no draw buffer and otherwise forwards to stock (20 px) or draws the glyph (24 px); the board label's request passes "
         "its arguments through and gives a stock font that falls back into the pair the fallback stock gives it; the "
         "clock font is a new heap copy of the clk72 table with the same callbacks and no fallback, NULL when the "
         "allocation fails\n");
  return 0;
}
