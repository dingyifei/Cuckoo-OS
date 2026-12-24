/* Host test for the font module's install path and the text size (src/font-v1/font_test.c) against stubbed stock.
 * Start: the preloader's state reset runs first, once; then, per size, the punctuation wrapper is requested while the node still holds its
 * stock font, and the 18, 20 and 24 px default-chain nodes (route EN, regular) get the Medium font: turbo-px16 -> their own stock font at 18
 * and 20 px, Latin -> CJK -> Extended -> stock at 24 px, from one LVGL heap block per size. The 12 px tables and turbo-px16 have the built-in font's glyph
 * descriptor callback and the module's bitmap callback; the 24 px pair uses the 12 px tables with the module's two doubling callbacks (text24;
 * what they draw is tests/font_double_test.c). A missing node, a node with no font, no wrapper (the request returns the stock font) or a failed
 * allocation leaves that size exactly as stock; nothing else is written, and the start asks stock for no font but the wrappers.
 * The pair below is these three fonts. The text size: Small puts the 12 px pair at 16, 18 and 20 px and turbo-px16 at 24 px, Medium puts back what the start put in, and
 * our own pages' 16 px font at 16 px (stock's font with -DTIO_STOCK16_PIXEL=0, the second build). A change writes one pointer per node, allocates nothing
 * and leaves every font as it was, so a page that is open keeps its fonts. Either size asks stock for a 16 px font (Medium not in the second build),
 * only when there is none and only when the heap gives more room than it needs. Before the start has put
 * the fonts in, a size changes nothing and says so. Our own pages' fonts (tft_page_font) are the same at both sizes: turbo-px16 at 20 px, the font
 * tft_page_font16 gives too (that one is NULL before the start and while the 20 px node stays stock), and the pair at 24 px. At 16 and 18 px it is
 * turbo-px16 with the line height and the base line of stock's font of that size, which is behind it. tft_row_font gives a row the page font when the
 * tables hold its text and it fits the width asked, and stock's font of the size otherwise, from whichever of the two the label has.
 * The bitmap callback (TMG22) returns NULL without calling stock when it gets no draw buffer, as the teleprompter precache passes, and otherwise
 * calls the built-in font's callback with the same three arguments and returns its result (12 and 16 px), or draws without a stock call (24 px).
 * The board label's font request (TMG22, tft_board_font) passes its four arguments to stock and returns stock's font; a stock font whose
 * fallback is the pair's second font gets the displaced font's own fallback, one whose fallback is its first gets the displaced font, and our
 * font, a stock fallback and NULL are left alone. The board's clock font (tft_clock_font_new) is one heap lv_font_t: the clk72 template
 * (line height 72, base 12, digits and colon only) with the built-in font's descriptor callback, the module's bitmap callback and no fallback;
 * NULL with a failed allocation or a built-in font without callbacks, and the font nodes are untouched.
 * The enlarged letters of a large label (tft_big_font) are one constant font a size, not in the LVGL heap; a label of 26, 28, 32 or 48 px gets it by its text.
 * Stock's Simplified Chinese error and Do Not Disturb pages (tft_zh_font) get the node's font too, and stock's punctuation wrapper where a size is
 * stock's. In Traditional Chinese they keep the wrapper at both sizes.
 * Built with the tree's base flags. */
#include "font-v1/font_test.h"
#include "font-v1/font_abi.h"
#include "firmware_profile.h"   /* TIO_STOCK16_PIXEL */
#include <assert.h>
#include <stdio.h>
#include <string.h>

typedef struct { uint8_t bytes[TIO_STOCK_FONT_NODE_FONT + sizeof(void *)]; } Node;
enum { N16, N18, N20, N24, NODES };
static const int px[NODES] = {16, 18, 20, 24};
static Node node[NODES], before[NODES];
static TFTFont roboto[NODES], cn[NODES], wrap[NODES];
static int has16;   /* stock has made its 16 px font */
static int reset_calls, find_calls, alloc_calls, frees, fail_alloc, no_room, missing_size, no_wrapper_size, wrapper_calls, board_calls, asked16;
static int wrapper_sizes[4];
static int board_args[4], board_request;
static const TFTFont *board_result;
static _Alignas(8) unsigned char heap[2048];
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
static const TFTFont *font_of(int n)
{
  const TFTFont *f;
  memcpy(&f, node[n].bytes + TIO_STOCK_FONT_NODE_FONT, sizeof f);
  return f;
}
static void set_font(int n, const TFTFont *f) { memcpy(node[n].bytes + TIO_STOCK_FONT_NODE_FONT, &f, sizeof f); }
/* Stock's fonts of 26, 28, 32 and 48 px: nodes that our fonts never go into, asked for by a page. */
enum { BIGS = 4 };
static const int big_px[BIGS] = {26, 28, 32, 48};
/* The line height and the base line of RayNeo's Roboto Condensed at these sizes, as its running firmware has them: FreeType rounds the whole height,
   not its two parts. */
static const int big_line[BIGS] = {30, 33, 38, 56}, big_base[BIGS] = {7, 7, 8, 12};
static Node big_node[BIGS];
static TFTFont big_stock[BIGS];
static int no_big;   /* no page has asked stock for a font of these sizes */
static int index_of(int size)
{
  for (int n = 0; n < NODES; n++) if (px[n] == size) return n;
  assert(!"the module asks for the 16, 18, 20 and 24 px fonts only");
  return -1;
}
void *font_find_node(int route, int size, int style, void **first)
{
  assert(reset_calls <= 1);
  assert(route == TFT_ABI_FONT_ROUTE_EN && style == TIO_STOCK_FONT_STYLE_REGULAR);
  find_calls++;
  if (first) *first = NULL;
  for (int i = 0; i < BIGS; i++) if (size == big_px[i]) return no_big ? NULL : &big_node[i];
  int n = index_of(size);
  return size == missing_size || (n == N16 && !has16) ? NULL : &node[n];
}
const TFTFont *app_font_get(int size, int pixel, int kind, int style)
{
  if (board_request) {
    board_calls++;
    board_args[0] = size;
    board_args[1] = pixel;
    board_args[2] = kind;
    board_args[3] = style;
    return board_result;
  }
  for (int i = 0; i < BIGS; i++) if (size == big_px[i] && !kind) return &big_stock[i];
  int n = index_of(size);
  assert(pixel == 0 && style == 0);
  if (kind == TFT_ABI_FONT_KIND_PUNCT) {   /* the wrapper request: once per size, before our fonts go in */
    assert(reset_calls == 1 && wrapper_calls < 4 && (n != N16 || has16));
    wrapper_sizes[wrapper_calls++] = size;
    assert(font_of(n) == &roboto[n]);   /* the node still holds the stock font */
    return size == no_wrapper_size ? &roboto[n] : &wrap[n];   /* stock made no wrapper: the request returns the default font */
  }
  assert(kind == 0);
  if (n == N16 && !has16) {   /* stock makes the font at the first request, and stands still without heap */
    assert(!no_room && !fail_alloc);
    asked16++;
    has16 = 1;
  }
  return font_of(n);
}
const TFTFont *stock_punct_font(int size) { return &wrap[index_of(size)]; }
static size_t alloc_font;   /* the one size the clock font asks for; 0 in the start and the text size */
void *tio_lv_malloc(size_t bytes)
{
  alloc_calls++;
  if (alloc_font) assert(bytes == alloc_font);
  if (fail_alloc || (no_room && bytes > 1024)) return NULL;
  if (bytes > 1024) return heap;   /* the room asked for before a 16 px font: freed at once */
  assert(heap_used + bytes <= sizeof heap);
  void *p = heap + heap_used;
  heap_used += (bytes + 7u) & ~(size_t)7u;
  return p;
}
void tio_lv_free(void *p) { assert(p == heap); frees++; }

static void reset(void)
{
  alloc_font = 0;
  for (int n = 0; n < NODES; n++) {
    memset(&node[n], 0x3c + n, sizeof node[n]);
    set_font(n, &roboto[n]);
    before[n] = node[n];
    memset(&roboto[n], 0, sizeof roboto[n]);
    roboto[n].fallback = &cn[n];   /* the stock chain: Roboto -> CN subset */
    roboto[n].line_height = px[n] + 3 + n;
    roboto[n].base_line = 4 + n / 2;
  }
  for (int i = 0; i < BIGS; i++) {
    const TFTFont *f = &big_stock[i];
    memset(&big_stock[i], 0, sizeof big_stock[i]);
    big_stock[i].line_height = big_line[i];
    big_stock[i].base_line = big_base[i];
    big_stock[i].fallback = &cn[N24];
    memset(&big_node[i], 0x51 + i, sizeof big_node[i]);
    memcpy(big_node[i].bytes + TIO_STOCK_FONT_NODE_FONT, &f, sizeof f);
  }
  no_big = 0;
  has16 = 0;
  reset_calls = find_calls = alloc_calls = frees = fail_alloc = no_room = missing_size = no_wrapper_size = wrapper_calls = board_calls = 0;
  asked16 = board_request = 0;
  memset(wrapper_sizes, 0, sizeof wrapper_sizes);
  memset(heap, 0, sizeof heap);
  heap_used = 0;
}
static int is_stock(int n) { return memcmp(&node[n], &before[n], sizeof node[n]) == 0; }

/* One of our fonts: its table's metrics and callbacks, and where it falls back. */
static void check_font(const TFTFont *f, int line, int base, const TFTFont *fallback)
{
  const int twice = line == 24;
  const unsigned char *at = (const void *)f;
  assert(at >= heap && at + sizeof *f <= heap + heap_used);
  assert(f->get_glyph_dsc && (f->get_glyph_dsc == glyph_dsc_cb) == !twice);
  assert(f->get_glyph_bitmap && f->get_glyph_bitmap != tio_lv_font_builtin.get_glyph_bitmap);
  assert(f->release_glyph == NULL && f->user_data == NULL && f->subpx_kerning == 0);
  assert(f->line_height == line && f->base_line == base && f->fallback == fallback);
  const TFTDsc *d = f->dsc;
  assert(d && d->glyph_bitmap && d->glyph_dsc && d->cmaps && d->kern_dsc == NULL && d->kern_scale == 0);
  assert((d->bits & ~TFT_ABI_FMT_TXT_BITFIELD_BPP1) > 0 && (d->cmaps[0].range_start == 0x20 || d->cmaps[0].range_start == 0x100));
}
/* The pair: Latin, CJK, Extended, then the stock font. Polish, Romanian, Greek and Russian letters are its own; IPA is stock's. */
static void check_pair(const TFTFont *f, int line, const TFTFont *stock)
{
  check_font(f, line, line / 6, f + 1);
  check_font(f + 1, line, line / 6, f + 2);
  check_font(f + 2, line, line / 6, stock);
  assert(f->dsc != f[1].dsc && f[1].dsc != f[2].dsc && ((const TFTDsc *)f[2].dsc)->cmaps[0].range_start == 0x100);
  assert(f->get_glyph_bitmap == f[1].get_glyph_bitmap && f->get_glyph_bitmap == f[2].get_glyph_bitmap);
  assert(tft_text_covered(f, "Zażółć gęślą jaźń") && tft_text_covered(f, "Țară și") && tft_text_covered(f, "Ωραία") && tft_text_covered(f, "Съешь 中"));
  assert(!tft_text_covered(f, "\xc9\x99"));   /* U+0259 */
}
/* A node's head: the pair (line 12, or 24 when doubled) or turbo-px16 (line 18), then the node's own stock font. */
static void check_head(int n, int line)
{
  const TFTFont *f = font_of(n);
  if (line == 18) check_font(f, 18, 3, &roboto[n]);
  else check_pair(f, line, &roboto[n]);
  assert(memcmp(node[n].bytes, before[n].bytes, TIO_STOCK_FONT_NODE_FONT) == 0);   /* only the font word changed */
}
/* A page's 16 or 18 px font: turbo-px16 where stock's letters stood. */
static void check_page(int size)
{
  const int n = index_of(size);
  const TFTFont *f = tft_page_font(size);
  check_font(f, roboto[n].line_height, roboto[n].base_line, &roboto[n]);
  assert(f->dsc == ((const TFTFont *)tft_page_font(20))->dsc && f != tft_page_font(20) && (f != font_of(n) || size == 16));
}
/* The font of a row, in whichever of the two fonts its label was: ours for a text that our tables hold and that fits, else stock's. */
static void check_rows(void)
{
  static const int sizes[] = {16, 18, 20, 24};
  for (unsigned i = 0; i < 4; i++) {
    const TFTFont *ours = tft_page_font(sizes[i]), *theirs = tft_stock_font(sizes[i]);
    const unsigned letter = sizes[i] == 24 ? 12 : 8;
    assert(ours != theirs && theirs == &roboto[index_of(sizes[i])]);
    for (int k = 0; k < 2; k++) {
      const TFTFont *now = k ? ours : theirs;
      assert(tft_row_font(now, "Market St", 0) == ours && tft_row_font(now, "进入匝道 — 120 m", 0) == ours);
      assert(tft_row_font(now, "Market 東路", 0) == theirs && tft_row_font(now, "bad \xff", 0) == theirs);
      assert(tft_row_font(now, "", 0) == now && tft_row_font(now, NULL, 0) == now);
      assert(tft_row_font(now, "Market St", 9 * letter) == ours && tft_row_font(now, "Market St", 9 * letter - 1) == theirs);
      assert(tft_row_font(now, "ab\n右转", 4 * letter) == ours && tft_row_font(now, "ab\n右转", 4 * letter - 1) == theirs);   /* the widest row counts */
    }
  }
  TFTFont other = roboto[N20];
  assert(tft_row_font(&other, "Market St", 0) == &other && tft_row_font(NULL, "Market St", 0) == NULL);   /* any other font stays */
}
static void medium(void) { check_head(N18, 18); check_head(N20, 18); check_head(N24, 24); }
/* The 16 px node at Medium: our pages' 16 px font, with the line height and the base line of stock's and only stock's 16 px font behind it. */
static void medium16(void)
{
  if (!TIO_STOCK16_PIXEL) { assert(font_of(N16) == &roboto[N16]); return; }
  check_font(font_of(N16), roboto[N16].line_height, roboto[N16].base_line, &roboto[N16]);
  assert(font_of(N16) == tft_page_font(16) && tft_text_covered(font_of(N16), "Side Chat 进入匝道"));
  assert(memcmp(node[N16].bytes, before[N16].bytes, TIO_STOCK_FONT_NODE_FONT) == 0 && tft_stock_font(16) == &roboto[N16]);
}
/* Medium when no page has asked for 16 px: from the heap's room alone, once, and never by the start. */
static void medium_first(void)
{
  const int made = TIO_STOCK16_PIXEL;
  reset();
  tft_preload_shim();
  assert(!asked16 && !has16 && wrapper_calls == 3);
  const int allocs = alloc_calls;
  assert(tft_text_size(TFT_TEXT_MEDIUM) && asked16 == made && alloc_calls == allocs + made && frees == made && wrapper_calls == 3 + made);
  medium();
  if (made) medium16();
  assert(tft_text_size(TFT_TEXT_MEDIUM) && asked16 == made && alloc_calls == allocs + made);   /* the same again */
  check_page(16);
  check_rows();
  assert(tft_text_size(TFT_TEXT_SMALL) && asked16 == 1);
  check_head(N16, 12);
  assert(tft_text_size(TFT_TEXT_MEDIUM));
  medium16();
  /* No room: stock is not asked, and its font stays. */
  reset();
  tft_preload_shim();
  no_room = 1;
  assert(tft_text_size(TFT_TEXT_MEDIUM) && !asked16 && !frees && is_stock(N16));
  medium();
  /* No wrapper: 16 px stays stock's. */
  reset();
  no_wrapper_size = 16;
  tft_preload_shim();
  assert(tft_text_size(TFT_TEXT_MEDIUM) && is_stock(N16));
  /* A page of stock's, or of ours, asked for 16 px first. */
  for (int ours = 0; ours < 2; ours++) {
    reset();
    tft_preload_shim();
    if (ours) check_page(16);
    else has16 = 1;
    assert(is_stock(N16) && tft_text_size(TFT_TEXT_MEDIUM) && asked16 == ours);
    medium16();
    check_rows();
  }
  /* The 20 px node stayed stock: there is no block for the 16 px fonts. */
  reset();
  no_wrapper_size = 20;
  tft_preload_shim();
  assert(tft_text_size(TFT_TEXT_MEDIUM) && !asked16 && is_stock(N16));
}

static void text_size(void)
{
  /* Before the start has put the fonts in: nothing is changed, asked for or allocated, and the caller is told. */
  reset();
  assert(!tft_text_size(TFT_TEXT_SMALL) && !tft_text_size(TFT_TEXT_MEDIUM));
  for (int n = 0; n < NODES; n++) assert(is_stock(n));
  assert(!alloc_calls && !asked16 && !wrapper_calls);
  assert(tft_page_font16() == NULL);   /* pinfont(3): no turbo-px16 before the start */
  assert(tft_page_font(18) == &roboto[N18] && tft_row_font(&roboto[N18], "Market St", 0) == &roboto[N18]);
  /* Our own pages' fonts: turbo-px16 at 16, 18 and 20 px, the pair at 24 px, at either size. */
  tft_preload_shim();
  medium();
  const TFTFont *const own20 = tft_page_font(20), *const own24 = tft_page_font(24);
  assert(own24 == font_of(N24));
  check_page(18);
  assert(tft_row_font(&roboto[N16], "Market St", 0) == &roboto[N16]);   /* no page has asked for 16 px yet: stock is not asked for a font here */
  check_font(own20, 18, 3, &roboto[N20]);
  /* pinfont(3): turbo-px16 from the 20 px block, the node's head at Medium, then Roboto 20. */
  const TFTFont *const own16 = tft_page_font16();
  assert(own16 == font_of(N20) && own20 == own16);   /* a page's 20 px text and the PIN screen's 16 px text: one font */
  check_font(own16, 18, 3, &roboto[N20]);
  const int allocs = alloc_calls;
  /* Small. */
  assert(tft_text_size(TFT_TEXT_SMALL));
  assert(asked16 == 1 && alloc_calls == allocs + 1 && frees == 1);   /* the room, given back, then stock's font and its wrapper */
  assert(wrapper_calls == 4 && wrapper_sizes[3] == 16);
  assert(tft_text_size(TFT_TEXT_SMALL) && asked16 == 1 && alloc_calls == allocs + 1);   /* the same again */
  check_head(N16, 12);
  check_head(N18, 12);
  check_head(N20, 12);
  check_head(N24, 18);
  const TFTFont *const page16 = tft_page_font(16), *const page18 = tft_page_font(18);
  check_page(16);
  check_page(18);
  check_rows();
  assert(tft_page_font(20) == own20 && tft_page_font(24) == own24 && tft_stock_font(16) == &roboto[N16]);
  assert(tft_page_font16() == own16 && font_of(N20) != own16);   /* the same turbo-px16 at Small, where no node holds it */
  check_font(own16, 18, 3, &roboto[N20]);
  check_font(own20, 18, 3, &roboto[N20]);
  check_pair(own24, 24, &roboto[N24]);   /* our own pages find the Extended font at Small too */
  /* Changes while a page is open: the fonts handed out before stay as they are, and the same ones come back. */
  unsigned char kept[sizeof heap];
  memcpy(kept, heap, sizeof heap);
  const TFTFont *small[NODES], *mid[NODES];
  for (int n = 0; n < NODES; n++) small[n] = font_of(n);
  for (int k = 0; k < 20; k++) {
    assert(tft_text_size(TFT_TEXT_MEDIUM));
    medium16();
    medium();
    assert(tft_page_font(16) == page16 && tft_page_font(18) == page18 && tft_page_font(20) == own20 && tft_page_font(24) == own24 && tft_page_font16() == own16);
    for (int n = 0; n < NODES; n++) { assert(!k || mid[n] == font_of(n)); mid[n] = font_of(n); }
    assert(tft_text_size(TFT_TEXT_SMALL));
    for (int n = 0; n < NODES; n++) assert(small[n] == font_of(n));
  }
  assert(alloc_calls == allocs + 1 && asked16 == 1 && wrapper_calls == 4 && memcmp(kept, heap, sizeof heap) == 0);
  for (int n = 0; n < NODES; n++) assert(roboto[n].fallback == &cn[n]);
  /* A page of ours asks for 16 px at Medium, before any Small: stock makes its font once, ours is made once, without an allocation. */
  reset();
  tft_preload_shim();
  check_page(16);
  check_rows();
  assert(asked16 == 1 && alloc_calls == 3 && tft_page_font(16) == tft_page_font(16) && is_stock(N16));
  assert(tft_text_size(TFT_TEXT_SMALL));
  check_head(N16, 12);
  check_page(16);
  /* A page of stock's asked for 16 px first. */
  reset();
  tft_preload_shim();
  has16 = 1;
  assert(tft_text_size(TFT_TEXT_SMALL) && !asked16 && wrapper_calls == 4);
  check_head(N16, 12);
  /* Stock makes no 16 px wrapper: 16 px stays stock's, or a wrapper made later would fall back into our fonts. */
  reset();
  no_wrapper_size = 16;
  tft_preload_shim();
  assert(tft_text_size(TFT_TEXT_SMALL) && is_stock(N16));
  check_head(N18, 12);
  /* Without the room stock is not asked: 16 px stays stock's, the other sizes follow. */
  reset();
  tft_preload_shim();
  no_room = 1;
  assert(tft_text_size(TFT_TEXT_SMALL) && !asked16 && !frees && is_stock(N16));
  check_head(N18, 12);
  check_head(N20, 12);
  check_head(N24, 18);
  /* A size that stayed stock at the start stays stock; the others follow. */
  reset();
  no_wrapper_size = 18;
  tft_preload_shim();
  assert(is_stock(N18) && tft_text_size(TFT_TEXT_SMALL) && is_stock(N18) && tft_page_font(18) == &roboto[N18]);
  check_head(N20, 12);
  check_font(tft_page_font16(), 18, 3, &roboto[N20]);   /* pinfont(3): the 18 px node is stock, turbo-px16 comes from the 20 px block */
  /* Stock's Simplified Chinese error pages follow the size as well; a size that is stock's keeps the punctuation wrapper, and so does
     every size in Traditional Chinese, whose characters our tables don't all hold. */
  for (int k = 0; k < 2; k++) {
    assert(tft_text_size(k ? TFT_TEXT_MEDIUM : TFT_TEXT_SMALL));
    assert(tft_zh_font(20, "zh-CN") == font_of(N20) && tft_zh_font(24, "zh-CN") == font_of(N24) && tft_zh_font(18, "zh-CN") == &wrap[N18]);
    for (int n = N18; n < NODES; n++) assert(tft_zh_font(px[n], "zh-HK") == &wrap[n] && tft_zh_font(px[n], "zh-TW") == &wrap[n]);
  }
  /* The 20 px node stayed stock: no turbo-px16 for our pages, at either size, though the 18 px node has one; their 20 px text is stock's. */
  reset();
  no_wrapper_size = 20;
  tft_preload_shim();
  for (int k = 0; k < 2; k++) assert(tft_text_size(k ? TFT_TEXT_MEDIUM : TFT_TEXT_SMALL) && is_stock(N20) && tft_page_font16() == NULL && tft_page_font(20) == &roboto[N20]);
  assert(tft_page_font(16) == &roboto[N16]);
  check_font(tft_page_font(18), roboto[N18].line_height, roboto[N18].base_line, &roboto[N18]);
  /* Every font the text size can show has no bitmap without a draw buffer (TMG21's restart). */
  reset();
  tft_preload_shim();
  for (int k = 0; k < 2; k++) {
    assert(tft_text_size(k ? TFT_TEXT_SMALL : TFT_TEXT_MEDIUM));
    for (int n = k || TIO_STOCK16_PIXEL ? N16 : N18; n < NODES; n++)
      for (const TFTFont *f = font_of(n); f != &roboto[n]; f = f->fallback) {
        unsigned char glyph[24];
        bitmap_calls = 0;
        assert(((TFTGlyphBitmap)f->get_glyph_bitmap)(glyph, 'A', NULL) == NULL && bitmap_calls == 0);
      }
  }
}

/* A large label's font: ours in the place of stock's, by the text. */
static void big_fonts(void)
{
  static const struct { int scale, letter; const char *text; } big[BIGS] = {
    {2, 12, "100.0x"}, {2, 12, "下一班 14:05"}, {2, 16, "还可以试 3 次"}, {4, 24, "25:00"}};
  reset();
  /* The fonts are not in yet: stock's, whatever the text, and nothing is made. */
  for (int i = 0; i < BIGS; i++) assert(tft_big_font(&big_stock[i], big[i].text, 0) == &big_stock[i]);
  assert(!alloc_calls);
  tft_preload_shim();
  medium();
  const int allocs = alloc_calls;
  Node kept[BIGS];
  memcpy(kept, big_node, sizeof kept);
  void (*const x2)(void) = ((const TFTFont *)tft_page_font(24))->get_glyph_bitmap;
  const TFTFont *ours[BIGS];
  for (int i = 0; i < BIGS; i++) {
    const TFTFont *theirs = &big_stock[i], *f = ours[i] = tft_big_font(theirs, big[i].text, 0);   /* the label's next text after the start */
    assert(f != theirs && ((const unsigned char *)f < heap || (const unsigned char *)f >= heap + sizeof heap));
    assert(f->line_height == theirs->line_height && f->base_line == theirs->base_line && !f->user_data && !f->release_glyph);
    assert((f->get_glyph_bitmap == x2) == (big[i].scale == 2) && f->get_glyph_bitmap != tio_lv_font_builtin.get_glyph_bitmap);
    assert(f->get_glyph_dsc && f->get_glyph_dsc != glyph_dsc_cb && ((TFTGlyphBitmap)f->get_glyph_bitmap)(heap, 'A', NULL) == NULL);
    assert(f->dsc == (big_px[i] == 32 ? ((const TFTFont *)tft_page_font(20))->dsc : ((const TFTFont *)tft_page_font(24))->dsc));
    /* 26 and 28 px text finds the Chinese and the Extended letters of 24 px text, 48 px text has none; no chain reaches stock's fonts. */
    const TFTFont *own = tft_page_font(24);
    for (const TFTFont *g = f->fallback; g; g = g->fallback) assert((own = own->fallback)->dsc == g->dsc && g->get_glyph_dsc == f->get_glyph_dsc && g->get_glyph_bitmap == x2);
    assert(own->fallback == (big_px[i] < 32 ? &roboto[N24] : ((const TFTFont *)tft_page_font(24))->fallback));
    assert((tft_big_font(f, "右转", 0) == f) == (big_px[i] != 48));
    for (int k = 0; k < 2; k++) {
      const TFTFont *now = k ? f : theirs;
      assert(tft_big_font(now, big[i].text, 0) == f && tft_big_font(now, "12:0", 4 * big[i].letter) == f);
      assert(tft_big_font(now, "12:0", 4 * big[i].letter - 1) == theirs);                              /* too wide for its box */
      assert(tft_big_font(now, "12 東", 0) == theirs && tft_big_font(now, "bad \xff", 0) == theirs);   /* a character our tables lack: the whole row */
      assert(tft_big_font(now, "", 0) == now && tft_big_font(now, NULL, 0) == now);
      assert(tft_row_font(now, "12:0", 0) == now && tft_row_font(now, "12 東", 0) == now);   /* a label that does not ask for these letters */
    }
    assert(tft_page_font(big_px[i]) == theirs && tft_stock_font(big_px[i]) == theirs);
  }
  /* The text size of RayNeo's pages doesn't touch them. */
  for (int k = 0; k < 2; k++) {
    assert(tft_text_size(k ? TFT_TEXT_MEDIUM : TFT_TEXT_SMALL));
    for (int i = 0; i < BIGS; i++) assert(tft_big_font(&big_stock[i], big[i].text, 0) == ours[i]);
  }
  assert(alloc_calls == allocs + 1 && memcmp(kept, big_node, sizeof kept) == 0);   /* the one is Small's room for 16 px */
  /* Any other label: the same answer as for a row. */
  const TFTFont *const own20 = tft_page_font(20);
  TFTFont other = roboto[N20];
  assert(tft_big_font(&roboto[N20], "Market St", 0) == own20 && tft_big_font(own20, "東路", 0) == &roboto[N20]);
  assert(tft_big_font(&other, "Market St", 0) == &other && tft_big_font(NULL, "Market St", 0) == NULL);
  /* No page has asked stock for such a font: stock is not asked here either. */
  no_big = 1;
  assert(tft_big_font(&other, "Market St", 0) == &other);
  /* 24 px stayed stock's, or the start found no heap: so do these. */
  for (int k = 0; k < 2; k++) {
    reset();
    if (k) fail_alloc = 1; else no_wrapper_size = 24;
    tft_preload_shim();
    for (int i = 0; i < BIGS; i++) assert(tft_big_font(&big_stock[i], big[i].text, 0) == &big_stock[i]);
  }
}

int main(void)
{
  reset();
  tft_preload_shim();
  assert(reset_calls == 1 && find_calls == 3 && alloc_calls == 3 && board_calls == 0 && !asked16 && is_stock(N16));
  assert(wrapper_calls == 3 && wrapper_sizes[0] == 20 && wrapper_sizes[1] == 24 && wrapper_sizes[2] == 18);
  medium();
  /* the stock fonts themselves are untouched */
  for (int n = 0; n < NODES; n++) assert(roboto[n].fallback == &cn[n] && !wrap[n].fallback);

  for (int n = N18; n <= N24; n++) {   /* one size fails: it stays stock, the other two are put in */
    reset();
    missing_size = px[n];
    tft_preload_shim();
    assert(is_stock(n) && alloc_calls == 2 && wrapper_calls == 2);
    reset();
    set_font(n, NULL);
    before[n] = node[n];
    tft_preload_shim();
    assert(is_stock(n) && alloc_calls == 2 && wrapper_calls == 2);
    reset();
    no_wrapper_size = px[n];
    tft_preload_shim();
    assert(is_stock(n) && alloc_calls == 2 && wrapper_calls == 3);
    for (int m = N18; m <= N24; m++) if (m != n) check_head(m, m == N24 ? 24 : 18);
  }

  reset();
  fail_alloc = 1;
  tft_preload_shim();
  assert(reset_calls == 1 && alloc_calls == 3 && wrapper_calls == 3);
  for (int n = 0; n < NODES; n++) assert(is_stock(n));

  text_size();
  medium_first();
  big_fonts();

  /* The bitmap callback: no draw buffer, no stock call and NULL; a buffer, at 20 px the stock callback with the same
     arguments, at 24 px the glyph itself: blocks of four lit bytes and no stock call. */
  reset();
  tft_preload_shim();
  for (int n = 0; n < 2; n++) {
    const TFTFont *f = font_of(n ? N24 : N20);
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
  assert(tft_text_size(TFT_TEXT_SMALL));   /* the size at which the 20 px node holds the pair */
  const TFTFont *p20 = font_of(N20), *p24 = tft_page_font(24);
  board_request = 1;
  TFTFont bold20, bold24, other, other_fb;
  const TFTFont *results[2];
  memset(&bold20, 0, sizeof bold20);
  bold20.fallback = p20->fallback;   /* a bold clone made after the pair: the regular font's fallback, pair[1] */
  board_result = &bold20;
  assert(tft_board_font(TIO_STOCK_FONT_SIZE_TEXT, 0, 0, 2) == &bold20 && board_calls == 1);
  assert(board_args[0] == TIO_STOCK_FONT_SIZE_TEXT && board_args[1] == 0 && board_args[2] == 0 && board_args[3] == 2);
  assert(bold20.fallback == &cn[N20]);   /* Roboto's own fallback, as on TMG20 */
  assert(tft_board_font(TIO_STOCK_FONT_SIZE_TEXT, 0, 0, 2) == &bold20 && bold20.fallback == &cn[N20]);   /* stays */
  memset(&bold24, 0, sizeof bold24);
  bold24.fallback = p24->fallback;
  board_result = &bold24;
  assert(tft_board_font(TIO_STOCK_FONT_SIZE_TITLE, 7, 5, 2) == &bold24 && bold24.fallback == &cn[N24]);
  assert(board_args[0] == TIO_STOCK_FONT_SIZE_TITLE && board_args[1] == 7 && board_args[2] == 5 && board_args[3] == 2);
  bold20.fallback = p20;   /* a font that took the node font itself gets the displaced font */
  board_result = &bold20;
  assert(tft_board_font(TIO_STOCK_FONT_SIZE_TEXT, 0, 0, 2) == &bold20 && bold20.fallback == &roboto[N20]);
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
  /* at Medium a bold clone made after the start falls back to Roboto: stock's font already, left alone */
  board_request = 0;
  assert(tft_text_size(TFT_TEXT_MEDIUM));
  bold20.fallback = font_of(N20)->fallback;
  board_request = 1;
  board_result = &bold20;
  assert(tft_board_font(TIO_STOCK_FONT_SIZE_TEXT, 0, 0, 2) == &bold20 && bold20.fallback == &roboto[N20]);
  board_result = NULL;
  assert(tft_board_font(TIO_STOCK_FONT_SIZE_TEXT, 0, 0, 2) == NULL);
  assert(roboto[N20].fallback == &cn[N20] && roboto[N24].fallback == &cn[N24]);

  /* The board's clock font. */
  reset();
  alloc_font = sizeof(TFTFont);
  const TFTFont *clk = tft_clock_font_new();
  assert(clk && alloc_calls == 1 && find_calls == 0 && reset_calls == 0 && wrapper_calls == 0 && board_calls == 0);
  assert((const unsigned char *)clk >= heap && (const unsigned char *)clk + sizeof *clk <= heap + sizeof heap);
  assert(clk->get_glyph_dsc == glyph_dsc_cb && clk->fallback == NULL && clk->release_glyph == NULL && clk->user_data == NULL);
  assert(clk->get_glyph_bitmap && clk->get_glyph_bitmap != tio_lv_font_builtin.get_glyph_bitmap);
  assert(clk->line_height == 72 && clk->base_line == 12 && clk->underline_position == -12 && clk->underline_thickness == 6);
  const TFTDsc *cd = clk->dsc;
  assert(cd && cd->glyph_bitmap && cd->glyph_dsc && cd->kern_dsc == NULL && (cd->bits & ~TFT_ABI_FMT_TXT_BITFIELD_BPP1) == 1);
  assert(cd->cmaps[0].range_start == 0x30 && cd->cmaps[0].range_length == 11 && cd->cmaps[0].type == TFT_ABI_CMAP_FORMAT0_TINY);
  for (int n = 0; n < NODES; n++) assert(is_stock(n));
  {
    unsigned char glyph[24];
    bitmap_calls = 0;
    assert(((TFTGlyphBitmap)clk->get_glyph_bitmap)(glyph, '1', NULL) == NULL && bitmap_calls == 0);
  }
  const TFTFont *clk2 = tft_clock_font_new();
  assert(clk2 && clk2 != clk && alloc_calls == 2);   /* a new font each call */
  reset();
  alloc_font = sizeof(TFTFont);
  fail_alloc = 1;
  assert(tft_clock_font_new() == NULL && alloc_calls == 1);

  printf("PASS font install: the preloader's reset first, once; the punctuation wrapper requested per size while the node holds stock; the start puts "
         "Medium in at 18, 20 and 24 px from one heap block each, only the font word written, and asks stock for no other font; a missing node, an empty "
         "node, no wrapper or a failed allocation leaves that size stock; Small and Medium swap one pointer per node, 20 changes allocate nothing and "
         "change no font, 16 px is made only outside the start and only with room, Medium has our 16 px font there or, built without it, stock's, and our own pages keep their fonts; no bitmap without a draw buffer; "
         "a large label that asks gets its letters enlarged, else stock's font; the "
         "board label's request passes its arguments through and gives a stock font that falls back into the pair the fallback stock gives it; the "
         "clock font is a new heap copy of the clk72 table, NULL when the allocation fails\n");
  return 0;
}
