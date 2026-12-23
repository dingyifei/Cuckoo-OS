/* Host test for the TMG25 Do Not Disturb overlay hooks (src/dnd-v1/dnd_overlay.c) and font-v1's tft_text_covered, against
 * stubbed stock and the module's real pixel tables (font_tables.inc, installed by the real tft_preload_shim on a model of
 * the 20 and 24 px font nodes, as tests/font_install_test.c does).
 *
 * The overlay view is a byte model of stock's object; its fields are read at the stock_layout.h offsets. Checked:
 *  - the lottie load: guard off (and before any decision) gives stock's loader its own name and size pointer and returns
 *    its result untouched; guard on returns our JSON (the text dnd_lottie.inc holds, NUL-terminated) with the size the
 *    pack loader would give, the length plus the NUL, and calls no stock;
 *  - the covered-language rule: with the guard on, only en-US, zh-CN, es-ES, fr-FR and it-IT
 *    give our lottie; de-DE, pl-PL, ja-JP, ko-KR, zh-TW, zh-HK, codes that merely start like a covered one, an empty
 *    code, no code and no I18nManager give stock's loader its own arguments and its result untouched, and on such an
 *    overlay the refresh is the stock call alone; on our overlay a switch to an uncovered language keeps the places and
 *    leaves the labels in the font stock's refresh set (no font asked for or set), and a switch back gives ours again;
 *  - the refresh: the stock refresh first, always, with the same view (NULL included); on a view whose lottie data is
 *    stock's (or NULL) nothing else; on our view each existing label gets the 24 px default-chain font exactly when its
 *    whole text is in our tables (ASCII and our own CJK sentences yes; one code point the tables lack, such as U+64FE,
 *    U+1EBF, U+2039, kana or Hangul, no; malformed, empty or over-long text no), and stock's font stays otherwise; every
 *    label is centred on band B's centre row (CENTER, 0, +32); the lottie, when it exists, is put at TOP_MID 0, 54; NULL
 *    labels and a NULL lottie are skipped; two runs make the same calls with the same values;
 *  - the only font asked for is tft_page_font(24) (one app_font_get of the 24 px default chain) and the only font set is its result (the pixel pair's head), never the
 *    punctuation wrapper or another size;
 *  - geometry: a centred label of one or two lines of the real 24 px table's line height, 444 px wide (stock's width),
 *    lies in band B and in the core; three lines would not; the lottie box is band M's centre and the ring's ink lies in
 *    band M.
 * Built with the tree's base flags. */
#include "dnd-v1/dnd_overlay.h"
#include "dnd-v1/dnd_stock.h"
#include "font-v1/font_test.h"
#include "font-v1/font_abi.h"
#include "font-v1/font_stock.h"
#include "common-v1/tio_ui.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

/* ---- the font model (as tests/font_install_test.c) ---- */
typedef struct { uint8_t bytes[TIO_STOCK_FONT_NODE_FONT + sizeof(void *)]; } Node;
static Node node20, node24;
static TFTFont roboto20, roboto24, cn20, cn24, wrap20, wrap24;
static _Alignas(8) unsigned char heap[1024];
static size_t heap_used;
static int font_calls;
static const TFTFont *node_font(const Node *n);
static void glyph_dsc_cb(void) {}
static const void *glyph_bitmap_cb(const void *glyph, uint32_t letter, void *draw_buf) { (void)glyph; (void)letter; return draw_buf; }
const TFTFont tio_lv_font_builtin = {glyph_dsc_cb, (void (*)(void))glyph_bitmap_cb, NULL, 16, 3, 0, -1, 1, NULL, NULL, NULL};
void font_preload_reset(void) {}
void *font_find_node(int route, int size, int style, void **first)
{
  (void)route; (void)style;
  if (first) *first = NULL;
  return size == TIO_STOCK_FONT_SIZE_TEXT ? (void *)&node20 : size == TIO_STOCK_FONT_SIZE_TITLE ? (void *)&node24 : NULL;
}
const TFTFont *app_font_get(int size, int pixel, int kind, int style)
{
  if (kind == TFT_ABI_FONT_KIND_PUNCT) return size == TIO_STOCK_FONT_SIZE_TEXT ? &wrap20 : &wrap24;
  font_calls++;
  assert(size == 24 && pixel == 0 && kind == 0 && style == 0);   /* the 24 px default chain, never another size */
  return node_font(&node24);
}
void *tio_lv_malloc(size_t bytes)
{
  assert(heap_used + bytes <= sizeof heap);
  void *p = heap + heap_used;
  heap_used += (bytes + 7u) & ~(size_t)7u;
  return p;
}
void tio_lv_free(void *p) { (void)p; assert(!"nothing is freed here"); }
const TFTFont *stock_punct_font(int size) { (void)size; assert(!"no Chinese stock page in this test"); return NULL; }
static const TFTFont *node_font(const Node *n)
{
  const TFTFont *f;
  memcpy(&f, n->bytes + TIO_STOCK_FONT_NODE_FONT, sizeof f);
  return f;
}

/* ---- the stock model ---- */
enum { CALLS_MAX = 64 };
typedef struct { const char *text; void *font; int align, x, y, aligned, font_sets; } Obj;
static Obj labels[6], lottie;
static _Alignas(8) uint8_t view[0x8c];
static int guard, guard_reads, refreshed, refresh_calls, pack_calls, writes;
static void *refresh_arg;
static const char *pack_name;
static uint32_t *pack_size;
static const char stock_blob[] = "stock lottie";
bool tb_guard_on(void) { guard_reads++; return guard; }
static const char *lang_code = "en-US";
static int manager_null, manager_obj;
void *i18n_manager(void) { return manager_null ? NULL : &manager_obj; }
const char *i18n_current_code(void *m) { assert(m == &manager_obj); return lang_code; }
void stock_dnd_refresh(void *v)
{
  refresh_calls++;
  refreshed = 1;
  refresh_arg = v;
  /* stock sets each label's font for the language (here: the 24 px wrapper, as for Chinese) */
  for (int i = 0; i < 6; i++) labels[i].font = &wrap24;
}
const void *stock_pack_load(const char *name, uint32_t *size)
{
  pack_calls++;
  pack_name = name;
  pack_size = size;
  if (size) *size = sizeof stock_blob;
  return stock_blob;
}
/* The view holds 32-bit pointers 4 bytes apart, as on the glasses: each object has a 32-bit handle here, and the stubs map
   a handle back to its object (as tests/notif_geom_test.c). */
enum { HANDLE_BASE = 0x1000, HANDLE_STEP = 0x10 };
static uint32_t handle(const Obj *o) { return o == &lottie ? HANDLE_BASE + 6u * HANDLE_STEP : HANDLE_BASE + (uint32_t)(o - labels) * HANDLE_STEP; }
static Obj *obj_of(void *o)
{
  for (int i = 0; i < 6; i++) if ((uintptr_t)o == handle(&labels[i])) return &labels[i];
  if ((uintptr_t)o == handle(&lottie)) return &lottie;
  assert(!"a write to an object that is not the overlay's");
  return NULL;
}
void menu_text_font(void *obj, void *font, uint32_t selector)
{
  Obj *o = obj_of(obj);
  assert(o != &lottie && selector == 0 && refreshed);   /* after the stock refresh */
  assert(font == node_font(&node24) && font != &wrap24 && font != &wrap20);
  o->font = font;
  o->font_sets++;
  writes++;
}
void native_align(void *obj, int align, int x, int y)
{
  Obj *o = obj_of(obj);
  assert(refreshed);   /* after the stock refresh */
  o->align = align; o->x = x; o->y = y; o->aligned++;
  writes++;
}
const char *tio_lv_label_get_text(void *label) { return obj_of(label)->text; }

static void put(uint32_t off, uint32_t v) { memcpy(view + off, &v, sizeof v); }
static const uint32_t slots[6] = {
  TIO_STOCK_FOCUS_OVERLAY_LABEL_ON, TIO_STOCK_FOCUS_OVERLAY_LABEL_WAKE, TIO_STOCK_FOCUS_OVERLAY_LABEL_PHONE,
  TIO_STOCK_FOCUS_OVERLAY_LABEL_HOLD, TIO_STOCK_FOCUS_OVERLAY_LABEL_REMOTE, TIO_STOCK_FOCUS_OVERLAY_LABEL_OFF,
};
static void model(const void *data, int with_lottie, int null_label)
{
  memset(view, 0, sizeof view);
  memset(&lottie, 0, sizeof lottie);
  for (int i = 0; i < 6; i++) {
    memset(&labels[i].font, 0, sizeof labels[i] - offsetof(Obj, font));
    put(slots[i], i == null_label ? 0u : handle(&labels[i]));
  }
  put(TIO_STOCK_FOCUS_OVERLAY_LOTTIE, with_lottie ? handle(&lottie) : 0u);
  put(TIO_STOCK_FOCUS_OVERLAY_LOTTIE_DATA, (uint32_t)(uintptr_t)data);   /* the module address as the glasses store it */
  writes = refresh_calls = font_calls = refreshed = 0;
}

/* Our own test sentences: ASCII, and CJK from code points the cjk24 table holds (U+52FF U+6270 U+6A21 U+5F0F: the menu
 * tile's own name, then U+5DF2 U+5F00 U+542F). */
static const char en1[] = "Quiet mode is on", en2[] = "Hold the knob down for three seconds to leave quiet mode now";
static const char zh1[] = "勿扰模式已开启";
static const char miss_hant[] = "勿擾模式", miss_latin[] = "Tiếng Việt", miss_quote[] = "〝Fokus〞";
static const char ext_latin[] = "Tryb wątku", ext_greek[] = "Λειτουργία", ext_cyrillic[] = "Не беспокоить";   /* ext24's scripts */
static const char miss_kana[] = "フォーカス", miss_hangul[] = "방해";
static const char bad_utf8[] = "ok \xc3", overlong[] = "\xc0\xaf", surrogate[] = "\xed\xa0\x80";

static void check_geometry(void)
{
  const TFTFont *f = node_font(&node24);
  assert(f->line_height == DND_FONT_PX && f->fallback->line_height == DND_FONT_PX);
  for (int lines = 1; lines <= 3; lines++) {
    int h = lines * (int)f->line_height, w = 444;   /* stock's label width */
    TIORect r = {(TIO_PAGE_W - w) / 2, DND_SCREEN_CY + DND_LINE_DY - h / 2, w, h};
    int in = tio_rect_in_band(TIO_SURFACE_PAGE, TIO_BAND_B, r) && tio_rect_in_core(r);
    assert(lines <= DND_LINES_MAX ? in : !in);
  }
  TIORect box = {(TIO_PAGE_W - DND_LOTTIE_PX) / 2, DND_LOTTIE_Y, DND_LOTTIE_PX, DND_LOTTIE_PX};
  assert(box.y + box.h / 2 == (TIO_PAGE_T1 + TIO_PAGE_M1) / 2);
  int ink_top = DND_LOTTIE_Y * 10 + DND_LOTTIE_PX * 5 - DND_RING_R_X10 - DND_RING_STROKE_X10 / 2;
  int ink_bottom = DND_LOTTIE_Y * 10 + DND_LOTTIE_PX * 5 + DND_RING_R_X10 + DND_RING_STROKE_X10 / 2;
  assert(ink_top >= TIO_PAGE_T1 * 10 && ink_bottom <= TIO_PAGE_M1 * 10);
  assert(DND_LINE_DY == 32 && DND_LOTTIE_Y == 54);
}

static void check_covered(void)
{
  const TFTFont *f = node_font(&node24);
  assert(tft_text_covered(f, en1) && tft_text_covered(f, en2) && tft_text_covered(f, zh1));
  assert(tft_text_covered(f, "a\nb") && tft_text_covered(f, "„Fokus“ — 5"));
  assert(tft_text_covered(f, "‹21°› −3 ≈ €9 ₩5 ₹8 ￥1 ① ✓ ✗ ⚠ ♥ ♡ ► ℡") && tft_text_covered(f, "≠ ≤ ≥ ∞ √ ∑ ∆"));
  assert(!tft_text_covered(f, miss_hant) && !tft_text_covered(f, miss_latin) && !tft_text_covered(f, miss_quote));
  assert(!tft_text_covered(f, miss_kana) && !tft_text_covered(f, miss_hangul));
  assert(!tft_text_covered(f, bad_utf8) && !tft_text_covered(f, overlong) && !tft_text_covered(f, surrogate));
  assert(!tft_text_covered(f, "") && !tft_text_covered(f, NULL));
  assert(!tft_text_covered(&roboto24, en1) && !tft_text_covered(&wrap24, en1) && !tft_text_covered(NULL, en1));
  assert(tft_text_covered(f->fallback, zh1) && !tft_text_covered(f->fallback->fallback, en1));
  assert(tft_text_covered(f, ext_latin) && tft_text_covered(f, ext_greek) && tft_text_covered(f, ext_cyrillic));
  assert(tft_text_covered(f->fallback->fallback, "ąΛЖ") && !tft_text_covered(f->fallback->fallback->fallback, "ą"));
  char long_text[TFT_TEXT_MAX + 2];
  memset(long_text, 'a', sizeof long_text - 1);
  long_text[sizeof long_text - 1] = 0;
  assert(!tft_text_covered(f, long_text));
  long_text[TFT_TEXT_MAX] = 0;
  assert(tft_text_covered(f, long_text));
}

int main(void)
{
  memset(&roboto24, 0, sizeof roboto24);
  roboto24.fallback = &cn24;
  roboto20.fallback = &cn20;
  memcpy(node20.bytes + TIO_STOCK_FONT_NODE_FONT, &(const TFTFont *){&roboto20}, sizeof(void *));
  memcpy(node24.bytes + TIO_STOCK_FONT_NODE_FONT, &(const TFTFont *){&roboto24}, sizeof(void *));
  tft_preload_shim();
  assert(node_font(&node24) != &roboto24 && node_font(&node24)->fallback->fallback->fallback == &roboto24);
  check_geometry();
  check_covered();

  /* The lottie load. */
  uint32_t size = 7;
  guard = 0;
  const void *got = dnd_lottie_load("dnd-name", &size);
  assert(got == stock_blob && pack_calls == 1 && size == sizeof stock_blob && pack_size == &size && strcmp(pack_name, "dnd-name") == 0);
  guard = 1;
  pack_calls = 0;
  size = 7;
  got = dnd_lottie_load("dnd-name", &size);
#include "dnd-v1/dnd_lottie.inc"
  assert(got && pack_calls == 0 && strcmp((const char *)got, dnd_lottie_json) == 0);
  assert(size == DND_LOTTIE_BYTES + 1u && size == sizeof dnd_lottie_json && strlen((const char *)got) == DND_LOTTIE_BYTES);
  const void *ours = got;
  int reads = guard_reads;

  /* The refresh on a stock overlay and on NULL: the stock call alone. */
  const char *texts[6] = {en1, en2, zh1, miss_hant, miss_quote, miss_kana};
  for (int i = 0; i < 6; i++) labels[i].text = texts[i];
  model(stock_blob, 1, -1);
  dnd_refresh(view);
  assert(refresh_calls == 1 && refresh_arg == view && writes == 0 && font_calls == 0);
  model(NULL, 1, -1);
  dnd_refresh(view);
  assert(refresh_calls == 1 && writes == 0);
  dnd_refresh(NULL);
  assert(refresh_calls == 2 && refresh_arg == NULL && writes == 0);
  assert(!dnd_overlay_ours(NULL) && !dnd_overlay_ours(view));

  /* Our overlay: twice, the same calls. */
  Obj first[6], first_lottie;
  for (int run = 0; run < 2; run++) {
    if (!run) model(ours, 1, -1);
    else { writes = refresh_calls = refreshed = 0; }
    assert(dnd_overlay_ours(view));
    dnd_refresh(view);
    assert(refresh_calls == 1 && refresh_arg == view);
    for (int i = 0; i < 6; i++) {
      int covered = i < 3;
      assert(labels[i].font == (covered ? (void *)node_font(&node24) : (void *)&wrap24));
      assert(labels[i].align == DND_LV_ALIGN_CENTER && labels[i].x == 0 && labels[i].y == DND_LINE_DY);
      if (!run) { first[i] = labels[i]; continue; }
      assert(labels[i].font_sets == 2 * first[i].font_sets && labels[i].aligned == 2 && labels[i].y == first[i].y);
    }
    assert(lottie.align == DND_LV_ALIGN_TOP_MID && lottie.x == 0 && lottie.y == DND_LOTTIE_Y && lottie.aligned == run + 1);
    assert(lottie.font_sets == 0);
    if (!run) first_lottie = lottie;
    else assert(lottie.y == first_lottie.y);
  }
  assert(guard_reads == reads);   /* the refresh never reads the guard */

  /* Guard off after an overlay became ours: still ours (decided at the load). */
  guard = 0;
  model(ours, 1, -1);
  dnd_refresh(view);
  assert(labels[0].font == node_font(&node24) && lottie.aligned == 1);

  /* The covered-language rule: the restyle only in en-US, zh-CN, es-ES, fr-FR and it-IT. */
  static const char *const covered[] = {"en-US", "zh-CN", "es-ES", "fr-FR", "it-IT"};
  static const char *const uncovered[] = {"de-DE", "pl-PL", "ja-JP", "ko-KR", "zh-TW", "zh-HK", "en-GB", "en", "en-US-x",
                                          "EN-US", "zh-CNx", "", NULL};
  guard = 1;
  for (size_t i = 0; i < sizeof covered / sizeof covered[0]; i++) {
    lang_code = covered[i];
    pack_calls = 0;
    size = 7;
    assert(dnd_lottie_load("dnd-name", &size) == ours && pack_calls == 0 && size == DND_LOTTIE_BYTES + 1u);
  }
  for (int nomanager = 0; nomanager < 2; nomanager++)
    for (size_t i = 0; i < sizeof uncovered / sizeof uncovered[0]; i++) {
      manager_null = nomanager;
      lang_code = uncovered[i];
      pack_calls = 0;
      pack_name = NULL;
      size = 7;
      got = dnd_lottie_load("dnd-name", &size);
      assert(got == stock_blob && pack_calls == 1 && size == sizeof stock_blob && pack_size == &size && strcmp(pack_name, "dnd-name") == 0);
      model(got, 1, -1);
      dnd_refresh(view);
      assert(refresh_calls == 1 && refresh_arg == view && writes == 0 && font_calls == 0);
    }
  manager_null = 0;
  /* A stock overlay opened in de-DE, then a switch to a covered language while it is up: it stays stock's. */
  lang_code = "de-DE";
  model(dnd_lottie_load("dnd-name", &size), 1, -1);
  static const char *const later[] = {"de-DE", "en-US", "zh-CN"};
  for (size_t i = 0; i < sizeof later / sizeof later[0]; i++) {
    lang_code = later[i];
    refresh_calls = refreshed = 0;
    dnd_refresh(view);
    assert(refresh_calls == 1 && refresh_arg == view && writes == 0 && font_calls == 0);
  }
  /* Our overlay, then a switch to an uncovered language while it is up, then back. */
  for (int i = 0; i < 6; i++) labels[i].text = texts[i];
  lang_code = "en-US";
  model(ours, 1, -1);
  dnd_refresh(view);
  assert(labels[0].font == node_font(&node24) && labels[0].font_sets == 1 && font_calls == 1);
  for (size_t u = 0; u < 5; u++) {
    lang_code = uncovered[u];
    writes = refresh_calls = refreshed = font_calls = 0;
    dnd_refresh(view);
    assert(refresh_calls == 1 && font_calls == 0);
    for (int i = 0; i < 6; i++) assert(labels[i].font_sets == (i < 3 ? 1 : 0));   /* no font set in the new language */
    for (int i = 0; i < 6; i++) assert(labels[i].font == &wrap24 && labels[i].aligned == 2 + (int)u && labels[i].y == DND_LINE_DY);
    assert(lottie.aligned == 2 + (int)u && lottie.y == DND_LOTTIE_Y);
    assert(writes == 7);   /* six labels and the lottie placed again, no font set */
  }
  lang_code = "zh-CN";
  dnd_refresh(view);
  assert(labels[0].font == node_font(&node24) && labels[3].font == &wrap24);
  lang_code = "en-US";

  /* NULL labels and a NULL lottie are skipped. */
  for (int k = 0; k < 6; k++) {
    model(ours, 0, k);
    dnd_refresh(view);
    for (int i = 0; i < 6; i++) assert(i == k ? labels[i].aligned == 0 && labels[i].font_sets == 0 : labels[i].aligned == 1);
    assert(lottie.aligned == 0);
  }

  /* Every other text: malformed, empty and Latin with a missing letter keep stock's font, still placed. */
  const char *odd[6] = {bad_utf8, "", miss_latin, miss_hangul, overlong, surrogate};
  for (int i = 0; i < 6; i++) labels[i].text = odd[i];
  model(ours, 1, -1);
  dnd_refresh(view);
  for (int i = 0; i < 6; i++) assert(labels[i].font == &wrap24 && labels[i].font_sets == 0 && labels[i].aligned == 1);

  printf("PASS dnd overlay: loader stock/ours by the guard and the language (ours only in en-US, zh-CN, es-ES, fr-FR, "
         "it-IT; de-DE, pl-PL, ja-JP, ko-KR, zh-TW, zh-HK and 7 other codes give stock's loader and refresh untouched; size = "
         "length + NUL %u), refresh = stock call then 6 labels (24 px pixel font iff the language and the text are covered, "
         "CENTER 0,%d) and the lottie (TOP_MID 0,%d) on our overlay only, a language switch keeps the places, idempotent, NULLs "
         "skipped; 1-%d lines of %d px in band B and the core; tft_text_covered on ASCII, CJK, misses, malformed and "
         "over-long text\n", (unsigned)(DND_LOTTIE_BYTES + 1u), DND_LINE_DY, DND_LOTTIE_Y, DND_LINES_MAX, DND_FONT_PX);
  return 0;
}
