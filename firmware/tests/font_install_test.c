/* Host test for font test 1's install path (src/font-v1/font_test.c) against stubbed stock: the preloader's state reset
 * runs first, once; then the 20 px and 24 px default-chain nodes (route EN, regular) get Latin -> CJK -> their own stock
 * font, from one LVGL heap block per size, with the built-in font's glyph descriptor callback and the module's bitmap
 * callback; a missing node, a node with no font or a failed allocation leaves that size exactly as stock; nothing else
 * is written. The bitmap callback (TMG22) returns NULL without calling stock when it gets no draw buffer, as the
 * teleprompter precache passes, and otherwise calls the built-in font's callback with the same three arguments and
 * returns its result. Built with the tree's base flags. */
#include "font-v1/font_test.h"
#include "font-v1/font_abi.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

typedef struct { uint8_t bytes[TIO_STOCK_FONT_NODE_FONT + sizeof(void *)]; } Node;
static Node node20, node24, before20, before24;
static TFTFont roboto20, roboto24;
static int reset_calls, find_calls, alloc_calls, fail_alloc, missing_size;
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
void *tio_lv_malloc(size_t bytes)
{
  alloc_calls++;
  assert(bytes == sizeof(TFTFont) * 2);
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
  memset(&node20, 0xa5, sizeof node20);
  memset(&node24, 0x3c, sizeof node24);
  set_font(&node20, &roboto20);
  set_font(&node24, &roboto24);
  before20 = node20;
  before24 = node24;
  reset_calls = find_calls = alloc_calls = fail_alloc = missing_size = 0;
  memset(heap, 0, sizeof heap);
  heap_used = 0;
}

static void check_pair(const Node *n, const Node *before, const TFTFont *stock, int line, int base)
{
  const TFTFont *lat = font_of(n);
  assert(lat && lat != stock);
  assert((const unsigned char *)lat >= heap && (const unsigned char *)lat < heap + sizeof heap);
  const TFTFont *cjk = lat->fallback;
  assert(cjk == lat + 1);
  assert(cjk->fallback == stock);
  assert(lat->get_glyph_bitmap == cjk->get_glyph_bitmap);
  for (const TFTFont *f = lat; f != stock; f = f->fallback) {
    assert(f->get_glyph_dsc == glyph_dsc_cb);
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
  assert(reset_calls == 1 && find_calls == 2 && alloc_calls == 2);
  check_pair(&node20, &before20, &roboto20, 12, 2);
  check_pair(&node24, &before24, &roboto24, 24, 4);
  assert(roboto20.fallback == NULL && roboto24.fallback == NULL);   /* the stock fonts themselves are untouched */

  reset();
  missing_size = TIO_STOCK_FONT_SIZE_TITLE;
  tft_preload_shim();
  check_pair(&node20, &before20, &roboto20, 12, 2);
  assert(memcmp(&node24, &before24, sizeof node24) == 0 && alloc_calls == 1);

  reset();
  set_font(&node20, NULL);
  before20 = node20;
  tft_preload_shim();
  assert(memcmp(&node20, &before20, sizeof node20) == 0 && alloc_calls == 1);
  check_pair(&node24, &before24, &roboto24, 24, 4);

  reset();
  fail_alloc = 1;
  tft_preload_shim();
  assert(reset_calls == 1 && alloc_calls == 2);
  assert(memcmp(&node20, &before20, sizeof node20) == 0 && memcmp(&node24, &before24, sizeof node24) == 0);

  /* The bitmap callback: no draw buffer, no stock call and NULL; a buffer, the stock callback with the same arguments. */
  reset();
  tft_preload_shim();
  for (int n = 0; n < 2; n++) {
    const TFTFont *f = font_of(n ? &node24 : &node20);
    TFTGlyphBitmap bitmap = (TFTGlyphBitmap)f->get_glyph_bitmap;
    unsigned char glyph[24], buf[32];
    bitmap_calls = 0;
    assert(bitmap(glyph, 'A', NULL) == NULL && bitmap_calls == 0);
    assert(bitmap(glyph, 0x4e2d, NULL) == NULL && bitmap_calls == 0);
    assert(bitmap(glyph, 'A', buf) == buf && bitmap_calls == 1);
    assert(bitmap_glyph == glyph && bitmap_letter == 'A' && bitmap_buf == buf);
  }

  printf("PASS font install: the preloader's reset first, once; 20 and 24 px nodes get Latin -> CJK -> stock from one "
         "heap block each, with the built-in font's descriptor callback and the module's bitmap callback, only the font "
         "word written; a missing node, an empty node or a failed allocation leaves that size stock; the bitmap "
         "callback returns NULL without calling stock when it gets no draw buffer and otherwise forwards to stock\n");
  return 0;
}
