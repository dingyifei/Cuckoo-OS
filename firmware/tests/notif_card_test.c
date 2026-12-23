/* Host test for the notification card's 16 px font (TMG23, src/notif-v1/notif_card.c with src/font-v1/font_test.c) against
 * stubbed stock: a 20 px and a 24 px default-chain node holding Roboto, which the shim gives our fonts, the LVGL
 * heap, the built-in font and the lock's card-font slot. Each block below is one rule for the font:
 * - R1, card-only, never at boot: the boot path (the shim) makes the nodes' fonts and nothing of the card's; the card font is
 *   made at the first card call, in LVGL heap, and after it every node slot, stock font, wrapper, node font and the
 *   built-in font hold exactly the bytes they held before, so no chain holds it and nothing falls back into it;
 * - R2, the bitmap callback: the card font's bitmap callback answers a call with no draw buffer with NULL and never
 *   reaches stock's fmt_txt callback; with a buffer it is that callback with the same three arguments; its glyph
 *   descriptor callback is the built-in font's; a code point it lacks falls back to the first stock font of the 20 px
 *   default chain (Roboto 20, past the pair), and the walk there is bounded (a chain of the module's own fonts that loops
 *   ends in NULL, under an alarm);
 * - R3, reuse: every later call (a second label, a second card, the layout) gets the same font with no new allocation;
 *   nothing in the module frees it (no free function is linked here);
 * - R4, failures: a heap failure, a built-in font without callbacks or no lock state give NULL; the layout pass then
 *   measures with stock's 20 px font and gives the labels that same pointer (the one they already hold); nothing is
 *   allocated unless it is kept;
 * - the guard: the label site is the stock long-mode call
 *   alone, with its arguments unchanged (no font request, no allocation, no text_font); the font is made and set by the
 *   layout pass (notif_card_measure_font, the thunk's C call) only when G reads true, and one pass gives the four labels
 *   the font it returns (r6); with G false no font is made and nothing is set.
 * The layout thunk (notif_card_thunk.S) is Arm code and is checked on the built image (tests/notif_card_image_test.py);
 * the guard's other cases are tests/notif_card_guard_test.c. Built with the tree's base flags. */
/* The headers declare the built-in font const; here it is defined writable (the R4 block takes its callbacks away), so
   their declaration is renamed away for this file only. font_test.c reads it as declared. */
#define tio_lv_font_builtin tio_lv_font_builtin_as_declared
#include "notif-v1/notif_card.h"
#include "notif-v1/notif_stock.h"
#include "notif-v1/notif_page.h"   /* the card's page fields, per stock base */
#include "font-v1/font_test.h"
#undef tio_lv_font_builtin
#include <assert.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

typedef struct { uint8_t bytes[TIO_STOCK_FONT_NODE_FONT + sizeof(void *)]; } Node;
static Node node20, node24;
static TFTFont roboto20, roboto24, cn20, cn24, wrap20, wrap24;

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
  return draw_buf;   /* as the fmt_txt callback does: it writes into the buffer */
}
static void stock_bitmap_cb(void) {}   /* Roboto's (FreeType's) callback: anything but the module's */
TFTFont tio_lv_font_builtin = {
    glyph_dsc_cb, (void (*)(void))glyph_bitmap_cb, NULL, 16, 3, 0, -1, 1, NULL, NULL, NULL};

static _Alignas(8) unsigned char heap[1024];
static size_t heap_used;
static int alloc_calls, fail_alloc, card_allocs;
static const void *lock_slot;
static int lock_present;
static const TFTFont *default20;   /* what app_font_get(20, 0, 0, regular) answers, when set; else the node's font */
static int set_default20;
static int card_font_requests;
static int mode_calls, text_font_calls, calls, order[4];
static void *mode_obj, *font_obj, *font_set;
static uint32_t mode_value, font_selector;
static int guard = 1, guard_reads;   /* G (tb_guard_on): the board guard's decision for this boot */
bool tb_guard_on(void) { guard_reads++; return guard; }

/* The card's page: the four text labels at their stock offsets, as 32-bit handles (the glasses' pointers), and each
   label's text font as set by menu_text_font (what lv_obj_get_style_prop then reads). */
enum { L_APP, L_TITLE, L_SUB, L_BODY, N_LABELS };
static const uint32_t label_off[N_LABELS] = {NOTIF_PAGE_APPNAME, NOTIF_PAGE_TITLE, NOTIF_PAGE_SUBTITLE, NOTIF_PAGE_BODY};
static _Alignas(8) uint8_t page[0x300];
_Static_assert(NOTIF_PAGE_REPLY + 4 <= sizeof page, "the model page holds every card field of this base (notif_page.h)");
static const void *label_font[N_LABELS];
enum { HANDLE_BASE = 0x1000, HANDLE_STEP = 0x10 };
static void *L(unsigned i)
{
  uintptr_t v = HANDLE_BASE + HANDLE_STEP * (uintptr_t)i;
  return (void *)v;
}
static int label_of(const void *o)
{
  for (unsigned i = 0; i < N_LABELS; i++)
    if (o == L(i)) return (int)i;
  return -1;
}
static void page_reset(void)
{
  memset(page, 0, sizeof page);
  for (unsigned i = 0; i < N_LABELS; i++) {
    uint32_t h = (uint32_t)(uintptr_t)L(i);
    memcpy(page + label_off[i], &h, sizeof h);
    label_font[i] = NULL;
  }
}
const void *tio_lv_obj_get_style_prop(void *obj, uint32_t part, uint32_t prop)
{
  int i = label_of(obj);
  assert(i >= 0 && part == 0 && prop == 0x5a);
  return label_font[i];
}

static const TFTFont *font_of(const Node *n)
{
  const TFTFont *f;
  memcpy(&f, n->bytes + TIO_STOCK_FONT_NODE_FONT, sizeof f);
  return f;
}
static void set_font(Node *n, const TFTFont *f) { memcpy(n->bytes + TIO_STOCK_FONT_NODE_FONT, &f, sizeof f); }

void font_preload_reset(void) {}
void *font_find_node(int route, int size, int style, void **first)
{
  assert(route == TFT_ABI_FONT_ROUTE_EN && style == TIO_STOCK_FONT_STYLE_REGULAR);
  if (first) *first = NULL;
  return size == TIO_STOCK_FONT_SIZE_TEXT ? &node20 : size == TIO_STOCK_FONT_SIZE_TITLE ? &node24 : NULL;
}
const TFTFont *app_font_get(int size, int pixel, int kind, int style)
{
  if (kind == TFT_ABI_FONT_KIND_PUNCT) {   /* the shim's wrapper request, at boot */
    assert(pixel == 0 && style == 0);
    return size == TIO_STOCK_FONT_SIZE_TEXT ? &wrap20 : &wrap24;
  }
  /* the card's one request: the 20 px default chain, regular, never the pixel route, Iosevka or a wrapper */
  assert(size == TIO_STOCK_FONT_SIZE_TEXT && pixel == 0 && kind == 0 && style == TIO_STOCK_FONT_STYLE_REGULAR);
  card_font_requests++;
  return set_default20 ? default20 : font_of(&node20);
}
void *tio_lv_malloc(size_t bytes)
{
  if (bytes > sizeof heap) return NULL;   /* no room for a 16 px font (tft_text_size): the 16 px node is not this test's */
  alloc_calls++;
  if (fail_alloc) return NULL;
  assert(bytes == sizeof(TFTFont) * 8 || bytes == sizeof(TFTFont) * 4 || bytes == sizeof(TFTFont));   /* the 20 and the 24 px node's fonts at boot, the card font */
  if (bytes == sizeof(TFTFont)) card_allocs++;
  assert(heap_used + bytes <= sizeof heap);
  void *p = heap + heap_used;
  heap_used += (bytes + 7) & ~(size_t)7;
  return p;
}
void tio_lv_free(void *p) { (void)p; assert(!"nothing is freed here"); }
const TFTFont *stock_punct_font(int size) { (void)size; assert(!"no Chinese stock page in this test"); return NULL; }
const void **lock_card_font_slot(void) { return lock_present ? &lock_slot : NULL; }
void tio_lv_label_set_long_mode(void *label, uint32_t mode)
{
  mode_calls++;
  mode_obj = label;
  mode_value = mode;
  if (calls < 4) order[calls] = 1;
  calls++;
}
void menu_text_font(void *obj, void *font, uint32_t selector)
{
  int i = label_of(obj);
  if (i >= 0) label_font[i] = font;
  text_font_calls++;
  font_obj = obj;
  font_set = font;
  font_selector = selector;
  if (calls < 4) order[calls] = 3;
  calls++;
}
void tio_lv_obj_update_layout(void *obj) { (void)obj; assert(!"only the thunk calls the layout pass"); }

static void world(int boot)
{
  memset(heap, 0xa5, sizeof heap);
  heap_used = 0;
  alloc_calls = fail_alloc = card_allocs = card_font_requests = 0;
  lock_slot = NULL;
  lock_present = 1;
  set_default20 = 0;
  default20 = NULL;
  bitmap_calls = 0;
  guard = 1;
  guard_reads = 0;
  page_reset();
  roboto20 = (TFTFont){glyph_dsc_cb, stock_bitmap_cb, NULL, 24, 5, 0, -2, 1, NULL, &cn20, NULL};
  roboto24 = (TFTFont){glyph_dsc_cb, stock_bitmap_cb, NULL, 28, 6, 0, -2, 1, NULL, &cn24, NULL};
  cn20 = (TFTFont){glyph_dsc_cb, stock_bitmap_cb, NULL, 26, 5, 0, -2, 1, NULL, NULL, NULL};
  cn24 = (TFTFont){glyph_dsc_cb, stock_bitmap_cb, NULL, 30, 6, 0, -2, 1, NULL, NULL, NULL};
  wrap20 = (TFTFont){glyph_dsc_cb, stock_bitmap_cb, NULL, 24, 5, 0, -2, 1, NULL, &roboto20, NULL};
  wrap24 = (TFTFont){glyph_dsc_cb, stock_bitmap_cb, NULL, 28, 6, 0, -2, 1, NULL, &roboto24, NULL};
  memset(&node20, 0, sizeof node20);
  memset(&node24, 0, sizeof node24);
  set_font(&node20, &roboto20);
  set_font(&node24, &roboto24);
  if (boot) tft_preload_shim();
}
static void label_reset(void)
{
  mode_calls = text_font_calls = calls = 0;
  memset(order, 0, sizeof order);
  mode_obj = font_obj = font_set = NULL;
  mode_value = font_selector = 0xffffffffu;
}
/* The card layout's pass through its thunk (Arm code; this is its C call): r6 = notif_card_measure_font(page, r6), r6
   being stock's 20 px default-chain font. Every pass: the four labels hold what it returns once it wrote them. */
static const TFTFont *layout(void)
{
  const TFTFont *stock = font_of(&node20), *r6 = notif_card_measure_font(page, stock);
  if (text_font_calls)
    for (unsigned i = 0; i < N_LABELS; i++) assert(label_font[i] == r6);
  return r6;
}

/* Everything outside the card font that a font chain can reach, as bytes. */
typedef struct {
  Node n20, n24;
  TFTFont r20, r24, c20, c24, w20, w24, builtin;
  unsigned char heap[1024];
} Snapshot;
static void snap(Snapshot *s, size_t heap_bytes)
{
  memset(s, 0, sizeof *s);
  s->n20 = node20, s->n24 = node24, s->r20 = roboto20, s->r24 = roboto24, s->c20 = cn20, s->c24 = cn24;
  s->w20 = wrap20, s->w24 = wrap24;
  memcpy(&s->builtin, &tio_lv_font_builtin, sizeof s->builtin);
  memcpy(s->heap, heap, heap_bytes);
}
static int falls_into(const TFTFont *start, const TFTFont *target)
{
  for (int i = 0; start && i < 16; i++, start = start->fallback)
    if (start->fallback == target || start == target) return 1;
  return 0;
}

int main(void)
{
  int label_a, label_b, label_c;
  alarm(10);   /* an unbounded walk down a looping chain fails the test instead of hanging it */

  /* R1: the boot path makes the nodes' fonts and nothing of the card's; the node holds a font of its own on the card font's table */
  world(1);
  const TFTFont *pair = font_of(&node20);
  assert(pair != &roboto20 && pair->fallback == &roboto20);   /* turbo-px16 -> Roboto (Medium) */
  assert(alloc_calls == 2 && card_allocs == 0 && lock_slot == NULL && card_font_requests == 0);
  size_t boot_heap = heap_used;
  Snapshot before, after;
  snap(&before, boot_heap);

  /* the first card: the label style function's long-mode call is the stock call alone (no font request, no allocation,
     no text_font, no G read); then the layout pass with G true makes the font and gives it to r6 and the four labels */
  label_reset();
  notif_card_long_mode(&label_a, 1);
  assert(mode_calls == 1 && mode_obj == &label_a && mode_value == 1 && calls == 1 && order[0] == 1);
  assert(text_font_calls == 0 && card_font_requests == 0 && alloc_calls == 2 && guard_reads == 0 && lock_slot == NULL);
  label_reset();
  const TFTFont *f = layout();
  assert(f == lock_slot && f && card_allocs == 1 && alloc_calls == 3 && card_font_requests == 1 && guard_reads == 1);
  assert((const unsigned char *)f >= heap + boot_heap && (const unsigned char *)f < heap + heap_used);   /* LVGL heap */
  assert(mode_calls == 0 && text_font_calls == 4 && font_set == f && font_selector == 0);
  assert(notif_card_font_on(page) && guard_reads == 1);   /* the labels carry it; the check reads no G */
  /* R1: nothing outside the card font changed, no node holds it, no stock font or pair font falls back into it */
  snap(&after, boot_heap);
  assert(memcmp(&before, &after, sizeof before) == 0);
  assert(font_of(&node20) == pair && font_of(&node24) != f);
  const TFTFont *universe[] = {&roboto20, &roboto24, &cn20, &cn24, &wrap20, &wrap24, &tio_lv_font_builtin, pair,
                               pair->fallback, font_of(&node24), font_of(&node24)->fallback};
  for (size_t i = 0; i < sizeof universe / sizeof universe[0]; i++) assert(!falls_into(universe[i], f));

  /* the font itself: the uni16 template (line 18, base 3, underline -2 / 1), 1 bpp fmt_txt with 21 cmaps */
  assert(f->line_height == 18 && f->base_line == 3 && f->underline_position == -2 && f->underline_thickness == 1);
  assert(f->dsc && ((const TFTDsc *)f->dsc)->bits == TFT_DSC_BITS(21) && f->release_glyph == NULL && f->user_data == NULL);
  /* R2: descriptor callback from the built-in font; bitmap callback the pair's (TMG22's tft_glyph_bitmap), not stock's */
  assert(f->get_glyph_dsc == tio_lv_font_builtin.get_glyph_dsc);
  assert(f->get_glyph_bitmap != tio_lv_font_builtin.get_glyph_bitmap && f->get_glyph_bitmap == pair->get_glyph_bitmap);
  int glyph = 0, buf = 0;
  bitmap_calls = 0;
  assert(((TFTGlyphBitmap)f->get_glyph_bitmap)(&glyph, 0x4e2d, NULL) == NULL && bitmap_calls == 0);
  assert(((TFTGlyphBitmap)f->get_glyph_bitmap)(&glyph, 0x4e2d, &buf) == &buf && bitmap_calls == 1);
  assert(bitmap_glyph == &glyph && bitmap_letter == 0x4e2d && bitmap_buf == &buf);
  /* R2: a code point the table lacks goes to Roboto 20, past our own fonts; never to one of them, never to NULL */
  assert(f->fallback == &roboto20);
  /* the same when the first card comes at the Small text size, whose 20 px node holds the 12 px pair */
  assert(tft_text_size(TFT_TEXT_SMALL) && font_of(&node20)->fallback->fallback->fallback == &roboto20);
  const TFTFont *at_small = tft_card16_font_new();
  assert(at_small && at_small->fallback == &roboto20);
  assert(tft_text_size(TFT_TEXT_MEDIUM) && font_of(&node20) == pair);
  card_allocs--, alloc_calls--, card_font_requests--;
  const TFTFont proto = *f;   /* a font with the module's bitmap callback, for the chains below (world() wipes the heap) */

  /* R3: a second card, the language callback's layout: the same font, nothing allocated */
  label_reset();
  notif_card_long_mode(&label_b, 1);
  assert(mode_obj == &label_b && text_font_calls == 0 && card_allocs == 1);
  label_reset();
  notif_card_long_mode(&label_c, 3);   /* another mode passes through as it is */
  assert(mode_obj == &label_c && mode_value == 3 && text_font_calls == 0 && order[0] == 1);
  label_reset();
  assert(layout() == f && layout() == f && text_font_calls == 8 && card_allocs == 1);
  for (int i = 0; i < 1000; i++) assert(notif_card_font() == f);
  assert(card_allocs == 1 && alloc_calls == 3 && card_font_requests == 1);
  snap(&after, boot_heap);
  assert(memcmp(&before, &after, sizeof before) == 0);

  /* R4: the heap is out at the first card: NULL, the label keeps stock's font, the slot stays empty; the next card tries
     again and gets the font */
  world(1);
  fail_alloc = 1;
  label_reset();
  const TFTFont *stock20 = font_of(&node20);
  assert(layout() == stock20 && text_font_calls == 4 && font_set == stock20);   /* measured and drawn with stock's font */
  assert(lock_slot == NULL && notif_card_font() == NULL && card_allocs == 0 && !notif_card_font_on(page));
  fail_alloc = 0;
  label_reset();
  const TFTFont *again = layout();
  assert(again == lock_slot && again && font_set == again && card_allocs == 1 && notif_card_font_on(page));
  /* R4: no lock state: NULL, nothing allocated; the layout and the labels keep stock's font */
  world(1);
  lock_present = 0;
  label_reset();
  assert(layout() == font_of(&node20) && card_allocs == 0 && notif_card_font() == NULL && !notif_card_font_on(page));
  /* The guard off (G false: tripped, off, or before the decision): no font is made, nothing is set, r6 stays stock */
  world(1);
  guard = 0;
  label_reset();
  assert(layout() == font_of(&node20) && text_font_calls == 0 && card_font_requests == 0 && card_allocs == 0);
  assert(lock_slot == NULL && guard_reads == 1 && !notif_card_font_on(page));
  /* R4: the built-in font has no callbacks: NULL and no allocation (nothing to free) */
  world(0);
  TFTFont *builtin = &tio_lv_font_builtin, saved = *builtin;
  builtin->get_glyph_dsc = NULL;
  assert(notif_card_font() == NULL && alloc_calls == 0 && lock_slot == NULL);
  *builtin = saved;
  builtin->get_glyph_bitmap = NULL;
  assert(notif_card_font() == NULL && alloc_calls == 0 && lock_slot == NULL);
  *builtin = saved;

  /* R2: the fallback without the pair (the shim did not install it): the node's own font */
  world(0);
  assert(notif_card_font() && ((const TFTFont *)lock_slot)->fallback == &roboto20);
  /* stock gives the built-in font (its answer for a missing font): that, a stock font */
  world(0);
  set_default20 = 1;
  default20 = &tio_lv_font_builtin;
  assert(notif_card_font() && ((const TFTFont *)lock_slot)->fallback == &tio_lv_font_builtin);
  /* stock gives NULL: no fallback (LVGL's end of chain) */
  world(0);
  set_default20 = 1;
  default20 = NULL;
  assert(notif_card_font() && ((const TFTFont *)lock_slot)->fallback == NULL);
  /* a chain of the module's own fonts that loops: the walk stops and gives NULL */
  world(0);
  TFTFont loop = proto;
  loop.fallback = &loop;
  set_default20 = 1;
  default20 = &loop;
  assert(notif_card_font() && ((const TFTFont *)lock_slot)->fallback == NULL);
  /* a chain longer than the bound: never one of the module's fonts */
  world(0);
  TFTFont chain[6];
  for (int i = 0; i < 6; i++) {
    chain[i] = proto;
    chain[i].fallback = i < 5 ? &chain[i + 1] : &roboto20;
  }
  set_default20 = 1;
  default20 = &chain[0];
  const TFTFont *fb = notif_card_font()->fallback;
  assert(fb == NULL || fb == &roboto20);
  for (int i = 0; i < 6; i++) assert(fb != &chain[i]);

  /* TMG24: tft_card16_covers agrees with the table: 5,022 code points in plane 0 (4,294 + Latin Extended-A, Greek,
     Cyrillic and IPA + 42 by name), ASCII and Latin-1 in, the GB2312 level 1 hanzi in, traditional forms and emoji out (the music page
     draws such a row in stock's 16 px font). */
  {
    unsigned n = 0;
    for (uint32_t c = 0; c < 0x10000; c++) n += tft_card16_covers(c) ? 1u : 0u;
    assert(n == 5022);
    assert(tft_card16_covers(0x2014) && tft_card16_covers(0x2212) && tft_card16_covers(0x8046) && tft_card16_covers(0x5608));   /* — − 聆 嘈 */
    assert(tft_card16_covers(0x2121) && tft_card16_covers(0x25ba) && tft_card16_covers(0x2661) && tft_card16_covers(0x2717));   /* ℡ ► ♡ ✗ */
    assert(tft_card16_covers(0x0142) && tft_card16_covers(0x03b8) && tft_card16_covers(0x0416) && tft_card16_covers(0x0259));   /* l-stroke theta zhe schwa */
    assert(tft_card16_covers(0x02c8) && tft_card16_covers(0x02d0) && !tft_card16_covers(0x0301) && !tft_card16_covers(0x0483));   /* stress, length in; combining marks out */
    assert(tft_card16_covers(' ') && tft_card16_covers('i') && tft_card16_covers('~') && !tft_card16_covers(0x7f) && !tft_card16_covers(0x1f));
    assert(tft_card16_covers(0x4e00) && tft_card16_covers(0x6211) && tft_card16_covers(0x2026) && tft_card16_covers(0xff01));   /* 一 我 … ！ */
    assert(!tft_card16_covers(0x5011) && !tft_card16_covers(0x9019) && !tft_card16_covers(0x8aaa) && !tft_card16_covers(0x1f600));   /* 們 這 說 😀 */
  }
  printf("PASS notif card 16 px: the boot path makes only the nodes' fonts; the card font is made at the first card in LVGL heap, "
         "kept in the lock slot and reused with no new allocation (1000 calls); no node, stock font, wrapper, pair or "
         "built-in byte changes and nothing falls back into it; bitmap callback NULL for no buffer without reaching stock, "
         "stock's with the same arguments otherwise; descriptor callback the built-in font's; fallback Roboto 20 past the "
         "pair (node font without the pair, bounded walk to NULL on module-only chains); heap out, no lock state or no "
         "built-in callbacks give NULL and the layout keeps stock's font; the label site is the stock call alone; the layout "
         "pass with G true gives r6 and the four labels the same font (selector 0), with G false nothing\n");
  return 0;
}
